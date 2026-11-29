import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Observation

/// Passive, listen-only global keystroke monitor (KeyCastr-style) with automatic password exclusion
/// via `IsSecureEventInputEnabled()`. Active ONLY while Show Keystrokes is enabled (0% idle CPU when off).
@MainActor
@Observable
final class KeystrokeMonitor {
    private(set) var hasPermission: Bool = CGPreflightListenEventAccess()
    private(set) var isRunning: Bool = false

    @ObservationIgnored private var eventTap: CFMachPort?
    @ObservationIgnored private var runLoopSource: CFRunLoopSource?
    @ObservationIgnored private var localMonitor: Any?
    @ObservationIgnored private var onKeystroke: (@MainActor (String) -> Void)?
    @ObservationIgnored private var lastEventTimestamp: TimeInterval = -1

    private static weak var activeInstance: KeystrokeMonitor?

    func refreshPermissionStatus() {
        hasPermission = CGPreflightListenEventAccess()
        if hasPermission && isRunning && eventTap == nil {
            installGlobalEventTap()
        }
    }

    func requestPermissionAndOpenSettings() {
        _ = CGRequestListenEventAccess()
        refreshPermissionStatus()
        if !hasPermission,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func start(promptIfNeeded: Bool, onKeystroke: @escaping @MainActor (String) -> Void) {
        stop()
        self.onKeystroke = onKeystroke
        Self.activeInstance = self

        refreshPermissionStatus()
        if !hasPermission && promptIfNeeded {
            _ = CGRequestListenEventAccess()
            refreshPermissionStatus()
        }

        // Local monitor captures keystrokes while ScreenScribble windows are active even before global permission.
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.processNSEvent(event)
            return event
        }

        // Passive listen-only global event tap captures keystrokes across all apps.
        installGlobalEventTap()
        isRunning = true
    }

    private func installGlobalEventTap() {
        guard eventTap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, cgEvent, _ -> Unmanaged<CGEvent>? in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    Task { @MainActor in
                        if let activeTap = KeystrokeMonitor.activeInstance?.eventTap {
                            CGEvent.tapEnable(tap: activeTap, enable: true)
                        }
                    }
                    return Unmanaged.passUnretained(cgEvent)
                }

                guard type == .keyDown else {
                    return Unmanaged.passUnretained(cgEvent)
                }

                // Never capture or display keystrokes while macOS Secure Input (password fields, sudo, Keychain) is active.
                if IsSecureEventInputEnabled() {
                    return Unmanaged.passUnretained(cgEvent)
                }

                if let nsEvent = NSEvent(cgEvent: cgEvent) {
                    let keyCode = nsEvent.keyCode
                    let modifiers = nsEvent.modifierFlags
                    let chars = nsEvent.characters
                    let charsNoMods = nsEvent.charactersIgnoringModifiers
                    let timestamp = nsEvent.timestamp

                    Task { @MainActor in
                        KeystrokeMonitor.activeInstance?.emitIfNotDuplicate(
                            timestamp: timestamp,
                            keyCode: keyCode,
                            modifiers: modifiers,
                            characters: chars,
                            charactersIgnoringModifiers: charsNoMods
                        )
                    }
                }

                return Unmanaged.passUnretained(cgEvent)
            },
            userInfo: nil
        )

        if let tap {
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            self.eventTap = tap
            self.runLoopSource = source
            self.hasPermission = true
        }
    }

    func stop() {
        isRunning = false
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
            self.eventTap = nil
        }
        onKeystroke = nil
        lastEventTimestamp = -1
    }

    private func processNSEvent(_ event: NSEvent) {
        guard !IsSecureEventInputEnabled() else { return }
        emitIfNotDuplicate(
            timestamp: event.timestamp,
            keyCode: event.keyCode,
            modifiers: event.modifierFlags,
            characters: event.characters,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers
        )
    }

    private func emitIfNotDuplicate(
        timestamp: TimeInterval,
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        characters: String?,
        charactersIgnoringModifiers: String?
    ) {
        // Deduplicate events seen by both the local monitor and the global session event tap.
        guard abs(timestamp - lastEventTimestamp) > 0.0001 else { return }
        lastEventTimestamp = timestamp

        guard !IsSecureEventInputEnabled() else { return }
        guard let formatted = KeystrokeFormatter.format(
            keyCode: keyCode,
            modifiers: modifiers,
            characters: characters,
            charactersIgnoringModifiers: charactersIgnoringModifiers
        ) else {
            return
        }
        onKeystroke?(formatted)
    }
}
