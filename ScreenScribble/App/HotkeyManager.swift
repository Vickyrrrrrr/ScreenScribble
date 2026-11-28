import Carbon.HIToolbox
import Foundation

/// Zero-overhead global hotkey registration using Carbon's RegisterEventHotKey.
/// Requires no Accessibility permission and consumes 0% CPU while waiting.
@MainActor
final class HotkeyManager {
    private static let signature: OSType = 0x53534352 // 'SSCR'
    private static let hotKeyID: UInt32 = 1

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef: EventHotKeyRef?
    private var handler: (@MainActor () -> Void)?

    // Weak bridge for the C callback
    private static weak var activeInstance: HotkeyManager?

    func register(shortcut: HotkeyShortcut, onTrigger: @escaping @MainActor () -> Void) {
        unregister()
        handler = onTrigger
        Self.activeInstance = self

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let status = InstallEventHandler(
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
                guard err == noErr,
                      hkID.signature == HotkeyManager.signature,
                      hkID.id == HotkeyManager.hotKeyID else {
                    return OSStatus(eventNotHandledErr)
                }

                Task { @MainActor in
                    HotkeyManager.activeInstance?.handler?()
                }
                return noErr
            },
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )

        guard status == noErr else { return }

        let id = EventHotKeyID(signature: Self.signature, id: Self.hotKeyID)
        RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    deinit {
        // Hotkey cleanup happens explicitly on app termination or re-registration.
    }
}
