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
                .onAppear {
                    wireSettingsAction()
                }
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(state: controller.state)
        }
    }

    private func wireSettingsAction() {
        controller.state.onOpenSettings = { [controller, openSettings] in
            controller.windowManager.hideOverlay(suppressAutoClear: true)
            NSApplication.shared.activate()
            openSettings()
        }
    }

    @ViewBuilder
    private var menuBarContent: some View {
        let state = controller.state

        Button(state.isOverlayVisible ? "Hide Overlay" : "Start Annotating") {
            state.toggleOverlay()
        }
        .menuKeyboardShortcut(state.shortcut(for: .toggleOverlay))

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
                .menuKeyboardShortcut(state.shortcut(for: ShortcutAction.action(for: tool)))
            }
        }

        Menu("Board: \(state.boardMode.title)") {
            Button(state.boardMode == .transparent ? "Enable \(state.preferredBoardStyle.title)" : "Hide Board (Transparent)") {
                if !state.isOverlayVisible {
                    state.setBoardMode(state.preferredBoardStyle, ensureVisible: true)
                } else {
                    state.toggleBoardMode()
                }
            }
            .menuKeyboardShortcut(state.shortcut(for: .toggleBoard))

            Divider()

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

        Toggle("Show Floating Toolbar", isOn: Binding(
            get: { state.isToolbarVisible },
            set: { state.setToolbarVisible($0) }
        ))
        .menuKeyboardShortcut(state.shortcut(for: .toggleToolbar))

        Toggle("Pass-Through Mode", isOn: Binding(
            get: { state.effectivePassThrough },
            set: { newValue in
                if state.fnKeyMode == .draw {
                    state.setFnKeyMode(newValue ? .draw : .passThrough)
                } else if state.isPassThrough != newValue {
                    state.togglePassThrough()
                }
            }
        ))
        .disabled(!state.isOverlayVisible)
        .menuKeyboardShortcut(state.shortcut(for: .togglePassThrough))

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
        .menuKeyboardShortcut(state.shortcut(for: .clearCanvas))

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
            wireSettingsAction()
            state.onOpenSettings?()
        }
        .menuKeyboardShortcut(state.shortcut(for: .openSettings))

        Button("Quit ScreenScribble") {
            NSApplication.shared.terminate(nil)
        }
        .menuKeyboardShortcut(state.shortcut(for: .quit))
    }
}
