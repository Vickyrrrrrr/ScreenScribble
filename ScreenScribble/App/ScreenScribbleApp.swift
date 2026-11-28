import AppKit
import SwiftUI

@MainActor
final class AppController {
    let state: SessionState
    let windowManager: OverlayWindowManager

    init() {
        let session = SessionState()
        self.state = session
        self.windowManager = OverlayWindowManager(state: session)
    }
}

@main
struct ScreenScribbleApp: App {
    @State private var controller = AppController()
    @Environment(\.openSettings) private var openSettings

    var body: some Scene {
        MenuBarExtra("ScreenScribble", systemImage: controller.state.menuBarSymbolName) {
            menuBarContent
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(state: controller.state)
        }
    }

    @ViewBuilder
    private var menuBarContent: some View {
        let state = controller.state

        Button(state.isOverlayVisible ? "Hide Overlay  (\(state.globalHotkey.displayString))" : "Start Annotating  (\(state.globalHotkey.displayString))") {
            state.toggleOverlay()
        }

        Divider()

        Menu("Tool: \(state.activeTool.title)") {
            ForEach(AnnotationTool.allCases) { tool in
                Button {
                    state.selectTool(tool, ensureVisible: true)
                } label: {
                    HStack {
                        Image(systemName: tool.symbolName)
                        Text(tool.title)
                        if state.activeTool == tool {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }

        Menu("Board: \(state.boardMode.title)") {
            ForEach(BoardMode.allCases) { mode in
                Button {
                    state.setBoardMode(mode, ensureVisible: true)
                } label: {
                    HStack {
                        Image(systemName: mode.symbolName)
                        Text(mode.title)
                        if state.boardMode == mode {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }

        Toggle("Show Floating Toolbar  (T)", isOn: Binding(
            get: { state.isToolbarVisible },
            set: { state.setToolbarVisible($0) }
        ))

        Toggle("Pass-Through Mode", isOn: Binding(
            get: { state.effectivePassThrough },
            set: { newValue in
                if state.fnKeyMode == .draw {
                    // Switching out of pass-through from menu switches Fn back to Pass-Through mode.
                    state.setFnKeyMode(newValue ? .draw : .passThrough)
                } else if state.isPassThrough != newValue {
                    state.togglePassThrough()
                }
            }
        ))
        .disabled(!state.isOverlayVisible)

        Menu("Fn Key: Hold to \(state.fnKeyMode.shortTitle)") {
            ForEach(FnKeyMode.allCases) { mode in
                Button {
                    state.setFnKeyMode(mode)
                } label: {
                    HStack {
                        Text(mode.title)
                        if state.fnKeyMode == mode {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }

        Button("Clear Canvas") {
            state.clearCanvas()
        }
        .disabled(!state.hasStrokes)

        Divider()

        Toggle("Sharpie: Persistent Strokes", isOn: Binding(
            get: { state.sharpiePersistent },
            set: { state.sharpiePersistent = $0 }
        ))

        Toggle("Auto-Clear on Hide", isOn: Binding(
            get: { state.autoClearOnHide },
            set: { state.autoClearOnHide = $0 }
        ))

        Divider()

        Button("Settings…") {
            // Hide overlay temporarily without triggering auto-clear so the Settings window is never obscured.
            controller.windowManager.hideOverlay(suppressAutoClear: true)
            NSApplication.shared.activate()
            openSettings()
        }
        .keyboardShortcut(",", modifiers: .command)

        Button("Quit ScreenScribble") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}
