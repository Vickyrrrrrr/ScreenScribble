import AppKit
import SwiftUI

struct PermissionOnboardingView: View {
    @Bindable var state: SessionState
    @Bindable var keystrokeMonitor: KeystrokeMonitor
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "scribble.variable")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 54, height: 54)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("ScreenScribble")
                        .font(.title2.weight(.semibold))
                    Text("Start annotating with \(state.shortcut(for: .toggleOverlay).displayString).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Optional Permissions")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

                permissionRow(
                    title: "Input Monitoring",
                    subtitle: "Show keystrokes across apps. Password fields are excluded.",
                    granted: keystrokeMonitor.hasInputMonitoring,
                    buttonTitle: "Open…"
                ) {
                    keystrokeMonitor.openInputMonitoringSettings()
                }

                permissionRow(
                    title: "Accessibility",
                    subtitle: "Use the Fn key to switch modes across apps.",
                    granted: keystrokeMonitor.hasAccessibility,
                    buttonTitle: "Open…"
                ) {
                    keystrokeMonitor.openAccessibilitySettings()
                }
            }

            if !keystrokeMonitor.hasInputMonitoring || !keystrokeMonitor.hasAccessibility {
                Text("Add ScreenScribble in System Settings, then restart the app.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(spacing: 10) {
                Button("Reveal App") {
                    keystrokeMonitor.revealAppInFinder()
                }
                .buttonStyle(.bordered)

                Button("Restart App") {
                    state.hasCompletedOnboarding = true
                    AppRelauncher.relaunch()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Continue") {
                    state.hasCompletedOnboarding = true
                    onDismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 490)
        .task {
            keystrokeMonitor.refreshPermissionStatus()
            while !keystrokeMonitor.hasInputMonitoring || !keystrokeMonitor.hasAccessibility {
                do {
                    try await Task.sleep(for: .seconds(1.2))
                } catch {
                    return
                }
                keystrokeMonitor.refreshPermissionStatus()
            }
        }
    }

    private func permissionRow(
        title: String,
        subtitle: String,
        granted: Bool,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(granted ? .green : .orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            if granted {
                Text("Granted")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            } else {
                Button(buttonTitle, action: action)
                    .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

@MainActor
final class PermissionOnboardingWindowController {
    private var window: NSWindow?

    func present(state: SessionState, keystrokeMonitor: KeystrokeMonitor) {
        if let existing = window {
            NSApplication.shared.activate()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let contentView = PermissionOnboardingView(
            state: state,
            keystrokeMonitor: keystrokeMonitor
        ) { [weak self] in
            self?.close()
        }

        let hosting = NSHostingController(rootView: contentView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "ScreenScribble Setup"
        win.styleMask = [.titled, .closable, .fullSizeContentView]
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.center()
        win.level = .floating
        self.window = win

        NSApplication.shared.activate()
        win.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
        window = nil
    }
}
