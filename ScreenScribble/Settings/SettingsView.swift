import SwiftUI

/// Native macOS 27 Liquid Glass Settings / Preferences window with tabs on top.
/// Unloaded completely when closed so idle memory and CPU remain minimal.
struct SettingsView: View {
    @Bindable var state: SessionState
    @Bindable var updateManager: UpdateManager

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsPane(state: state, updateManager: updateManager)
            }

            Tab("Tools & Board", systemImage: "paintbrush.pointed") {
                ToolsSettingsPane(state: state)
            }

            Tab("Shortcuts", systemImage: "keyboard") {
                ShortcutsSettingsPane(state: state)
            }
        }
        .frame(width: 530, height: 540)
    }
}

// MARK: - General Pane

private struct GeneralSettingsPane: View {
    @Bindable var state: SessionState
    @Bindable var updateManager: UpdateManager
    @State private var launchAtLogin: Bool = false

    var body: some View {
        Form {
            Section("Activation") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Global Toggle Shortcut")
                        Text("Show or hide the annotation overlay from any app or Space.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HotkeyRecorderView(shortcut: $state.globalHotkey)
                }

                Toggle(isOn: $launchAtLogin) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch at Login")
                        Text("Keep ScreenScribble ready in the menu bar when you sign in.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onChange(of: launchAtLogin) { _, newValue in
                    state.launchAtLogin = newValue
                }
            }

            Section("Canvas & Toolbar") {
                Toggle(isOn: $state.autoClearOnHide) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto-Clear on Hide")
                        Text(
                            state.autoClearOnHide
                                ? "Drawings clear automatically whenever the overlay is hidden."
                                : "Drawings are retained across hide/show until you click Clear."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: Binding(
                    get: { state.isToolbarVisible },
                    set: { state.setToolbarVisible($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show Floating Toolbar")
                        Text("Off by default on activation. Toggle anytime with T or the menu bar.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Picker("Fn Key Action", selection: Binding(
                    get: { state.fnKeyMode },
                    set: { state.setFnKeyMode($0) }
                )) {
                    ForEach(FnKeyMode.allCases) { mode in
                        Text("Hold Fn to \(mode.shortTitle)").tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(state.fnKeyMode.descriptionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("Default Board Backdrop", selection: $state.preferredBoardStyle) {
                    Text("Whiteboard (Light)").tag(BoardMode.whiteboard)
                    Text("Blackboard (Dark)").tag(BoardMode.blackboard)
                }
                .pickerStyle(.segmented)
            }

            Section("Updates") {
                Toggle("Check for Updates Automatically", isOn: $updateManager.checkAutomatically)

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Current Version: v\(updateManager.currentVersionString) (build \(updateManager.currentBuildString))")
                        updateStatusLabel
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    if updateManager.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }

                    if let release = updateManager.availableRelease {
                        Button("View") {
                            updateManager.openReleasesPage()
                        }
                        .buttonStyle(.bordered)

                        Button("Install \(release.tagName)") {
                            Task {
                                await updateManager.installAndRelaunch(release)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(updateManager.isBusy)
                    } else {
                        Button(updateManager.isInstalling ? "Installing…" : (updateManager.isChecking ? "Checking…" : "Check Now")) {
                            Task {
                                await updateManager.checkForUpdates(userInitiated: true)
                            }
                        }
                        .disabled(updateManager.isBusy)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLogin = state.launchAtLogin
        }
    }

    @ViewBuilder
    private var updateStatusLabel: some View {
        switch updateManager.status {
        case .idle:
            Text("Checks GitHub Releases on launch (at most once every 24 hours).")
        case .checking:
            Text("Checking GitHub Releases…")
        case .upToDate(let version):
            Text("You're up to date (v\(version)).")
        case .justUpdated(let version):
            Text("Successfully updated to v\(version).")
                .foregroundStyle(.green)
        case .updateAvailable(let release):
            Text("New release \(release.tagName) is ready to install.")
                .foregroundStyle(.green)
        case .installing(let step):
            Text(step)
        case .failed(let message):
            Text(message)
                .foregroundStyle(.orange)
        }
    }
}

// MARK: - Tools & Board Pane

private struct ToolsSettingsPane: View {
    @Bindable var state: SessionState

    var body: some View {
        Form {
            Section("Pen") {
                HStack {
                    Text("Default Color")
                    Spacer()
                    HStack(spacing: 8) {
                        ForEach(PenColor.allCases) { color in
                            Button {
                                state.penColor = color
                            } label: {
                                Circle()
                                    .fill(color.swiftUIColor)
                                    .frame(width: 20, height: 20)
                                    .overlay {
                                        Circle()
                                            .strokeBorder(
                                                state.penColor == color ? Color.primary : Color.primary.opacity(0.22),
                                                lineWidth: state.penColor == color ? 2.2 : 0.75
                                            )
                                    }
                            }
                            .buttonStyle(.plain)
                            .help(color.title)
                        }
                    }
                }

                Picker("Stroke Width", selection: $state.penWidth) {
                    ForEach(PenWidth.allCases) { width in
                        Text(width.title).tag(width)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("Preview")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Capsule()
                        .fill(state.penColor.swiftUIColor)
                        .frame(width: 140, height: state.penWidth.points)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassEffect(.regular, in: Capsule())
                }
            }

            Section("Sharpie") {
                Picker("Stroke Persistence", selection: $state.sharpiePersistent) {
                    Text("Persistent").tag(true)
                    Text("Auto-Fade Timeout").tag(false)
                }
                .pickerStyle(.segmented)

                Text(
                    state.sharpiePersistent
                        ? "Sharpie strokes remain on screen and can be selectively removed with the Eraser."
                        : "Sharpie strokes smoothly fade away after the timeout below."
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Picker("Glow Color", selection: $state.sharpieColor) {
                    ForEach(SharpieColor.allCases) { color in
                        Label(color.title, systemImage: "circle.fill")
                            .tint(color.swiftUIColor)
                            .tag(color)
                    }
                }

                if !state.sharpiePersistent {
                    HStack {
                        Text("Fade Timeout")
                        Slider(value: $state.sharpieFadeDuration, in: 0.4...3.0, step: 0.1)
                        Text("\(state.sharpieFadeDuration, specifier: "%.1f")s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            }

            Section("Focus Spotlight") {
                HStack {
                    Text("Circle Radius")
                    Slider(
                        value: Binding(
                            get: { Double(state.focusRadius) },
                            set: { state.focusRadius = CGFloat($0) }
                        ),
                        in: Double(SessionState.focusRadiusRange.lowerBound)...Double(SessionState.focusRadiusRange.upperBound),
                        step: 5
                    )
                    Text("\(Int(state.focusRadius)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }

                HStack {
                    Text("Dim Outside")
                    Slider(value: $state.focusDimOpacity, in: 0.25...0.85, step: 0.05)
                    Text("\(Int(state.focusDimOpacity * 100))%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }

                Text("Borderless soft spotlight. Scroll or press [ / ] while Focus is active to resize live.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Shortcuts Pane

private struct ShortcutsSettingsPane: View {
    @Bindable var state: SessionState

    private let appActions: [ShortcutAction] = [.toggleOverlay, .openSettings, .quit]
    private let toolActions: [ShortcutAction] = [
        .pen, .sharpie, .eraser, .focus,
        .toggleBoard, .toggleToolbar, .togglePassThrough, .clearCanvas
    ]

    private var duplicateShortcuts: Set<KeyShortcut> {
        var seen = Set<KeyShortcut>()
        var duplicates = Set<KeyShortcut>()
        for action in ShortcutAction.allCases {
            let s = state.shortcut(for: action)
            if !seen.insert(s).inserted {
                duplicates.insert(s)
            }
        }
        return duplicates
    }

    var body: some View {
        Form {
            Section("Global & App") {
                ForEach(appActions) { action in
                    shortcutEditorRow(for: action)
                }
            }

            Section("Tools & Canvas") {
                ForEach(toolActions) { action in
                    shortcutEditorRow(for: action)
                }
            }

            Section("Built-In Controls") {
                readOnlyRow(action: "Select Pen Color (1–7) / Sharpie Color (1–4)", keys: "1 – 7")
                readOnlyRow(action: "Increase / Decrease Pen Width", keys: "+ / -")
                readOnlyRow(action: "Clear Canvas (Alternate)", keys: "⌫ / ⌦")
                readOnlyRow(action: "Resize Focus Circle", keys: "Scroll or [ / ]")
                readOnlyRow(action: "Undo / Redo", keys: "⌘Z / ⌘⇧Z")
                readOnlyRow(action: state.fnKeyMode.title, keys: "Hold Fn")
                readOnlyRow(action: "Hide Overlay", keys: "Esc")
            }

            if state.hasCustomShortcuts {
                Section {
                    HStack {
                        Spacer()
                        Button("Reset All Shortcuts to Defaults") {
                            state.resetAllShortcuts()
                        }
                        Spacer()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutEditorRow(for action: ShortcutAction) -> some View {
        let current = state.shortcut(for: action)
        let isDuplicate = duplicateShortcuts.contains(current)

        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(action.title)
                if isDuplicate {
                    Text("Conflicts with another shortcut")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            HotkeyRecorderView(
                shortcut: Binding(
                    get: { state.shortcut(for: action) },
                    set: { state.setShortcut($0, for: action) }
                ),
                defaultShortcut: action.defaultShortcut,
                requiresModifier: action.requiresModifier
            )
        }
    }

    private func readOnlyRow(action: String, keys: String) -> some View {
        HStack {
            Text(action)
            Spacer()
            Text(keys)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospaced()
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .glassEffect(.regular, in: Capsule())
        }
    }
}
