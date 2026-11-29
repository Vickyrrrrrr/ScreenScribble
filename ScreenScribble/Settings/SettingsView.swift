import SwiftUI

struct SettingsView: View {
    @Bindable var state: SessionState
    @Bindable var updateManager: UpdateManager
    @Bindable var keystrokeMonitor: KeystrokeMonitor

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsPane(state: state, updateManager: updateManager)
            }

            Tab("Tools", systemImage: "paintbrush.pointed") {
                ToolsSettingsPane(state: state)
            }

            Tab("Keystrokes", systemImage: "command.square") {
                KeystrokesSettingsPane(state: state, monitor: keystrokeMonitor)
            }

            Tab("Shortcuts", systemImage: "keyboard") {
                ShortcutsSettingsPane(state: state)
            }
        }
        .frame(width: 560, height: 560)
    }
}

private struct GeneralSettingsPane: View {
    @Bindable var state: SessionState
    @Bindable var updateManager: UpdateManager
    @State private var launchAtLogin = false

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { launchAtLogin },
                    set: {
                        state.launchAtLogin = $0
                        launchAtLogin = state.launchAtLogin
                    }
                ))
            }

            Section("Annotation") {
                Toggle("Show Floating Toolbar", isOn: Binding(
                    get: { state.isToolbarVisible },
                    set: { state.setToolbarVisible($0) }
                ))
                Toggle("Clear Drawings on Hide", isOn: $state.autoClearOnHide)

                Picker("Hold Fn To", selection: Binding(
                    get: { state.fnKeyMode },
                    set: { state.setFnKeyMode($0) }
                )) {
                    ForEach(FnKeyMode.allCases) { mode in
                        Text(mode.shortTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Default Board", selection: $state.preferredBoardStyle) {
                    Text("Whiteboard").tag(BoardMode.whiteboard)
                    Text("Blackboard").tag(BoardMode.blackboard)
                }
                .pickerStyle(.segmented)
            }

            Section("Displays") {
                ForEach(state.connectedDisplays) { display in
                    Toggle(isOn: Binding(
                        get: { state.isDisplayEnabled(display.id) },
                        set: { state.setDisplayEnabled($0, for: display.id) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(display.name)
                            Text(display.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Updates") {
                Toggle("Check Automatically", isOn: $updateManager.checkAutomatically)
                LabeledContent {
                    updateActions
                } label: {
                    Text("Version \(updateManager.currentVersionString) (\(updateManager.currentBuildString))")
                    if let updateStatus {
                        Text(updateStatus)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            launchAtLogin = state.launchAtLogin
            state.refreshConnectedDisplays()
        }
    }

    private var updateStatus: String? {
        switch updateManager.status {
        case .idle: nil
        case .checking: "Checking…"
        case .upToDate: "Up to date"
        case .justUpdated: "Update installed"
        case .updateAvailable: "Update available"
        case .installing(let step): step
        case .failed(let message): message
        }
    }

    private var updateActions: some View {
        HStack(spacing: 8) {
            if updateManager.isBusy {
                ProgressView().controlSize(.small)
            }

            if let release = updateManager.availableRelease {
                Button("Release Notes") { updateManager.openReleasesPage() }
                Button("Install \(release.tagName)") {
                    Task { await updateManager.installAndRelaunch(release) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(updateManager.isBusy)
            } else {
                Button("Check Now") {
                    Task { await updateManager.checkForUpdates(userInitiated: true) }
                }
                .disabled(updateManager.isBusy)
            }
        }
    }
}

private struct ToolsSettingsPane: View {
    @Bindable var state: SessionState

    var body: some View {
        Form {
            Section("Pen") {
                LabeledContent("Color") {
                    InkPalette(selection: $state.penColor, title: \.title, color: \.swiftUIColor)
                }

                Picker("Width", selection: $state.penWidth) {
                    ForEach(PenWidth.allCases) { width in
                        Text(width.title).tag(width)
                    }
                }
                .pickerStyle(.segmented)

                LabeledContent("Preview") {
                    Capsule()
                        .fill(state.penColor.swiftUIColor)
                        .frame(width: 100, height: state.penWidth.points)
                        .frame(height: 24)
                        .accessibilityHidden(true)
                }
            }

            Section("Sharpie") {
                LabeledContent("Color") {
                    InkPalette(selection: $state.sharpieColor, title: \.title, color: \.swiftUIColor)
                }

                Picker("Behavior", selection: $state.sharpiePersistent) {
                    Text("Persistent").tag(true)
                    Text("Auto-Fade").tag(false)
                }
                .pickerStyle(.segmented)

                if !state.sharpiePersistent {
                    SettingsSlider("Fade After", value: $state.sharpieFadeDuration, in: 0.4...3.0, step: 0.1) {
                        Text("\(state.sharpieFadeDuration, specifier: "%.1f") s")
                    }
                }
            }

            Section("Focus") {
                SettingsSlider("Radius", value: $state.focusRadius, in: SessionState.focusRadiusRange, step: 5) {
                    Text("\(Int(state.focusRadius)) pt")
                }

                SettingsSlider("Dimming", value: $state.focusDimOpacity, in: 0.25...0.85, step: 0.05) {
                    Text(state.focusDimOpacity, format: .percent.precision(.fractionLength(0)))
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct KeystrokesSettingsPane: View {
    @Bindable var state: SessionState
    @Bindable var monitor: KeystrokeMonitor

    var body: some View {
        Form {
            Section("Keystroke Display") {
                Toggle("Show Keystrokes", isOn: $state.showKeystrokes)

                LabeledContent("Global Capture", value: monitor.hasPermission ? "Allowed" : "Permission required")

                if !monitor.hasPermission {
                    Text("Add ScreenScribble in Input Monitoring or Accessibility, then restart the app.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Button("Input Monitoring…") { monitor.openInputMonitoringSettings() }
                        Button("Accessibility…") { monitor.openAccessibilitySettings() }
                        Button("Reveal App") { monitor.revealAppInFinder() }
                        Button("Restart") { AppRelauncher.relaunch() }
                    }
                }
            }

            Section("Appearance") {
                Picker("Style", selection: $state.keystrokeStyle) {
                    ForEach(KeystrokeVisualStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                if state.keystrokeStyle == .stack {
                    Picker("Direction", selection: $state.keystrokeDirection) {
                        ForEach(KeystrokeLayoutDirection.allCases) { direction in
                            Text(direction.title).tag(direction)
                        }
                    }
                    .pickerStyle(.segmented)

                    Stepper(value: $state.keystrokeMaxCount, in: 1...10) {
                        LabeledContent("Keystrokes Shown", value: "\(state.keystrokeMaxCount)")
                    }
                }

                SettingsSlider("Duration", value: $state.keystrokeDuration, in: 0.5...5, step: 0.1) {
                    Text("\(state.keystrokeDuration, specifier: "%.1f") s")
                }

                Picker("Position", selection: $state.keystrokePosition) {
                    ForEach(KeystrokePosition.allCases) { position in
                        Text(position.title).tag(position)
                    }
                }
            }

            Section("Preview") {
                preview.frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
        .task {
            monitor.refreshPermissionStatus()
            while !monitor.hasPermission {
                do {
                    try await Task.sleep(for: .seconds(1.5))
                } catch {
                    return
                }
                monitor.refreshPermissionStatus()
            }
        }
    }

    private var preview: some View {
        let single = state.keystrokeStyle == .singlePill
        let layout = state.keystrokeDirection == .vertical
            ? AnyLayout(VStackLayout(spacing: 7))
            : AnyLayout(HStackLayout(spacing: 8))
        let tokens = ["⌘⇧P", "G", "↩"].prefix(single ? 1 : state.keystrokeMaxCount)
        return GlassEffectContainer(spacing: 8) {
            layout {
                ForEach(tokens, id: \.self) { token in
                    KeystrokeKeycap(text: token)
                }
            }
        }
    }
}

private struct ShortcutsSettingsPane: View {
    @Bindable var state: SessionState

    private let appActions: [ShortcutAction] = [.toggleOverlay, .toggleKeystrokes, .openSettings, .quit]
    private let toolActions: [ShortcutAction] = [
        .pen, .sharpie, .eraser, .focus, .toggleBoard, .toggleToolbar, .togglePassThrough, .clearCanvas
    ]

    private var conflicts: Set<KeyShortcut> {
        let groups = Dictionary(grouping: ShortcutAction.allCases, by: state.shortcut(for:))
        return Set(groups.compactMap { $0.value.count > 1 ? $0.key : nil })
    }

    var body: some View {
        let conflicts = conflicts
        Form {
            Section("App") {
                ForEach(appActions) { action in
                    shortcutRow(action, conflicts: conflicts)
                }
            }

            Section("Annotation") {
                ForEach(toolActions) { action in
                    shortcutRow(action, conflicts: conflicts)
                }
            }

            Section("Built-In") {
                LabeledContent("Pen / Sharpie Color", value: "1–7 / 1–4")
                LabeledContent("Pen Width", value: "+ / −")
                LabeledContent("Clear Canvas", value: "⌫ / ⌦")
                LabeledContent("Focus Radius", value: "Scroll or [ / ]")
                LabeledContent("Undo / Redo", value: "⌘Z / ⌘⇧Z")
                LabeledContent(state.fnKeyMode.title, value: "Hold Fn")
                LabeledContent("Hide Overlay", value: "Esc")
            }

            if state.hasCustomShortcuts {
                Button("Reset All Shortcuts") { state.resetAllShortcuts() }
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutRow(_ action: ShortcutAction, conflicts: Set<KeyShortcut>) -> some View {
        LabeledContent {
            HotkeyRecorderView(
                shortcut: Binding(
                    get: { state.shortcut(for: action) },
                    set: { state.setShortcut($0, for: action) }
                ),
                defaultShortcut: action.defaultShortcut,
                requiresModifier: action.requiresModifier,
                title: action.title
            )
        } label: {
            Text(action.title)
            if conflicts.contains(state.shortcut(for: action)) {
                Text("Shortcut conflict").foregroundStyle(.orange)
            }
        }
    }
}

private struct SettingsSlider<Value: BinaryFloatingPoint>: View where Value.Stride: BinaryFloatingPoint {
    let title: String
    @Binding var value: Value
    let bounds: ClosedRange<Value>
    let step: Value.Stride
    let reading: Text

    init(_ title: String, value: Binding<Value>, in bounds: ClosedRange<Value>, step: Value.Stride, reading: () -> Text) {
        self.title = title
        self._value = value
        self.bounds = bounds
        self.step = step
        self.reading = reading()
    }

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $value, in: bounds, step: step) {
                Text(title)
            }
            reading
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}
