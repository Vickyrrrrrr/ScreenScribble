import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Lightweight native shortcut capture pill supporting both modifier combos (e.g. ⌘⇧A, ⌘,)
/// and single-key canvas shortcuts (e.g. P, S, E, F, W, T, C, Tab, ⌫).
struct HotkeyRecorderView: View {
    @Binding var shortcut: KeyShortcut
    var defaultShortcut: KeyShortcut = .defaultToggle
    var requiresModifier: Bool = true

    @State private var isRecording: Bool = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                Text(isRecording ? (requiresModifier ? "Press Combo…" : "Press Key…") : shortcut.displayString)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospaced()
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4)
                    .frame(minWidth: 74)
                    .glassEffect(
                        isRecording ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)

            if shortcut != defaultShortcut {
                Button {
                    stopRecording()
                    shortcut = defaultShortcut
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Reset to default (\(defaultShortcut.displayString))")
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }

            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let carbonMods = KeyShortcut.carbonModifiers(from: flags)
            if requiresModifier && carbonMods == 0 {
                return nil
            }

            shortcut = KeyShortcut(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
    }
}
