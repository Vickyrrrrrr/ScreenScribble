import AppKit
import Foundation

/// Cleanly restarts the running ScreenScribble.app bundle via a detached shell helper.
@MainActor
enum AppRelauncher {
    static func relaunch() {
        let appPath = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier

        let script = """
        PID="$1"
        APP="$2"
        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 100 ]; do
          sleep 0.1
          i=$((i + 1))
        done
        /usr/bin/open -n "$APP"
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = ["/bin/sh", "-c", script, "relaunch", "\(pid)", appPath]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            NSApplication.shared.terminate(nil)
        } catch {
            // Fallback: attempt direct open if spawning helper fails
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
