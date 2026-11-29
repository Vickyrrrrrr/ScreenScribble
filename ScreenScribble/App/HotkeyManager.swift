import Carbon.HIToolbox
import Foundation

/// Zero-overhead global hotkey registration using Carbon's RegisterEventHotKey.
/// Supports multiple independent global shortcuts (e.g. Toggle Overlay and Toggle Keystrokes)
/// without requiring Accessibility permissions and with 0% idle CPU.
@MainActor
final class HotkeyManager {
    private static let signature: OSType = 0x53534352 // 'SSCR'

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: @MainActor () -> Void] = [:]

    private static weak var activeInstance: HotkeyManager?

    func register(id: UInt32 = 1, shortcut: KeyShortcut, onTrigger: @escaping @MainActor () -> Void) {
        ensureHandlerInstalled()
        unregister(id: id)

        handlers[id] = onTrigger
        let hkID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hkID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs[id] = ref
        }
    }

    func unregister(id: UInt32) {
        if let ref = hotKeyRefs.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
        }
        handlers.removeValue(forKey: id)
    }

    func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        handlers.removeAll()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func ensureHandlerInstalled() {
        guard eventHandlerRef == nil else { return }
        Self.activeInstance = self

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, eventRef, _ -> OSStatus in
                var hkID = EventHotKeyID()
                let err = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard err == noErr, hkID.signature == HotkeyManager.signature else {
                    return OSStatus(eventNotHandledErr)
                }

                let triggerID = hkID.id
                Task { @MainActor in
                    HotkeyManager.activeInstance?.handlers[triggerID]?()
                }
                return noErr
            },
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )
    }
}
