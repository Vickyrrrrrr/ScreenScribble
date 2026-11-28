import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Lightweight native hotkey capture pill for customizing the global toggle shortcut in Settings.
struct HotkeyRecorderView: View {
    @Binding var shortcut: HotkeyShortcut
    @State private var isRecording: Bool = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                Text(isRecording ? "Press Shortcut…" : shortcut.displayString)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospaced()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .frame(minWidth: 96)
                    .glassEffect(
                        isRecording ? .regular.tint(.accentColor).interactive() : .regular.interactive(),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)

            if shortcut != .defaultToggle {
                Button("Reset") {
                    stopRecording()
                    shortcut = .defaultToggle
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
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
            let carbonMods = HotkeyShortcut.carbonModifiers(from: flags)
            // Require at least one modifier key so normal typing is never hijacked.
            guard carbonMods != 0 else { return nil }

            shortcut = HotkeyShortcut(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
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
