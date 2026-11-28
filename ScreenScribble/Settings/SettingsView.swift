import SwiftUI

/// Native macOS 27 Liquid Glass Settings / Preferences window with tabs on top.
/// Unloaded completely when closed so idle memory and CPU remain minimal.
struct SettingsView: View {
    @Bindable var state: SessionState

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsPane(state: state)
            }

            Tab("Tools & Board", systemImage: "paintbrush.pointed") {
                ToolsSettingsPane(state: state)
            }

            Tab("Shortcuts", systemImage: "keyboard") {
                ShortcutsSettingsPane(state: state)
            }
        }
        .frame(width: 520, height: 470)
    }
}

// MARK: - General Pane

private struct GeneralSettingsPane: View {
    @Bindable var state: SessionState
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
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLogin = state.launchAtLogin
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

    private struct ShortcutRow: Identifiable {
        let id = UUID()
        let action: String
        let keys: String
    }

    private var rows: [ShortcutRow] {
        [
            ShortcutRow(action: "Toggle Overlay (Global)", keys: state.globalHotkey.displayString),
            ShortcutRow(action: "Pen Tool", keys: "1 or P"),
            ShortcutRow(action: "Sharpie Tool", keys: "2 or S"),
            ShortcutRow(action: "Eraser Tool (Pen & Sharpie)", keys: "3 or E"),
            ShortcutRow(action: "Focus Spotlight", keys: "4 or F"),
            ShortcutRow(action: "Resize Focus Circle", keys: "Scroll or [ / ]"),
            ShortcutRow(action: "Toggle Whiteboard / Board Backdrop", keys: "5 or W"),
            ShortcutRow(action: "Toggle Floating Toolbar", keys: "T"),
            ShortcutRow(action: "Clear Canvas", keys: "C or ⌫"),
            ShortcutRow(action: "Undo / Redo", keys: "⌘Z / ⌘⇧Z"),
            ShortcutRow(action: "Toggle Pass-Through", keys: "Tab"),
            ShortcutRow(action: state.fnKeyMode.title, keys: "Hold Fn"),
            ShortcutRow(action: "Hide Overlay", keys: "Esc")
        ]
    }

    var body: some View {
        Form {
            Section("Keyboard Controls") {
                ForEach(rows) { row in
                    HStack {
                        Text(row.action)
                        Spacer()
                        Text(row.keys)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospaced()
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .glassEffect(.regular, in: Capsule())
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
