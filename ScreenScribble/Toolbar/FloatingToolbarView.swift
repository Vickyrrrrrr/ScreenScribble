import SwiftUI

struct FloatingToolbarView: View {
    private enum Drawer: Equatable {
        case tool(AnnotationTool)
        case board
    }

    @Bindable var state: SessionState
    var onSizeChange: ((CGSize) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawer: Drawer?

    var body: some View {
        VStack(spacing: 8) {
            if let drawer {
                drawerContent(drawer)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .scale(scale: 0.96, anchor: .bottom).combined(with: .opacity)
                    )
            }

            toolbar
                .padding(6)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 17))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Annotation toolbar")
        }
        .padding(8)
        .fixedSize()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: drawer)
        .onChange(of: state.activeTool) { _, tool in
            if case .tool(let displayedTool)? = drawer, displayedTool != tool {
                drawer = nil
            }
        }
        .onChange(of: state.isToolbarVisible) { _, visible in
            if !visible { drawer = nil }
        }
        .onChange(of: state.isOverlayVisible) { _, visible in
            if !visible { drawer = nil }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { onSizeChange?($0) }
    }

    private var toolbar: some View {
        HStack(spacing: 2) {
            ForEach(AnnotationTool.allCases) { tool in
                control(
                    "tool-\(tool.id)", tool.title,
                    symbol: tool.symbolName,
                    caption: tool.title,
                    selected: !state.effectivePassThrough && state.activeTool == tool,
                    shortcut: ShortcutAction.action(for: tool)
                ) {
                    state.selectTool(tool)
                }
            }

            control(
                "ink-options", "Tool Options", symbol: "slider.horizontal.3",
                selected: drawer == .tool(state.activeTool)
            ) {
                toggleDrawer(.tool(state.activeTool))
            }
            .disabled(state.activeTool == .eraser)

            separator

            control(
                "board", "Board", symbol: state.boardMode.symbolName,
                caption: "Board",
                selected: drawer == .board || state.boardMode != .transparent,
                shortcut: .toggleBoard
            ) {
                toggleDrawer(.board)
            }
            .accessibilityValue(state.boardMode.title)

            separator

            control("undo", "Undo", symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", action: state.undo)
                .disabled(!state.canUndo)
            control("redo", "Redo", symbol: "arrow.uturn.forward", help: "Redo (⌘⇧Z)", action: state.redo)
                .disabled(!state.canRedo)
            control("clear", "Clear Canvas", symbol: "trash", shortcut: .clearCanvas, action: state.clearCanvas)
                .disabled(!state.hasStrokes)

            separator

            control(
                "pass-through", "Pass-Through", symbol: "cursorarrow",
                selected: state.effectivePassThrough, shortcut: .togglePassThrough,
                action: state.togglePassThrough
            )
            .accessibilityValue(state.effectivePassThrough ? "On" : "Off")

            control("hide-toolbar", "Hide Toolbar", symbol: "xmark", shortcut: .toggleToolbar) {
                state.setToolbarVisible(false)
            }
        }
    }

    private var separator: some View {
        Divider().frame(height: 22).padding(.horizontal, 4)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func drawerContent(_ drawer: Drawer) -> some View {
        HStack(spacing: 10) {
            switch drawer {
            case .tool(.pen):
                Text("Color").foregroundStyle(.secondary)
                InkPalette(selection: $state.penColor, title: \.title, color: \.swiftUIColor)
                separator
                ForEach(PenWidth.allCases) { width in
                    control("width-\(width.id)", "\(width.title) Width", caption: width.title, selected: state.penWidth == width) {
                        state.penWidth = width
                    }
                }
            case .tool(.sharpie):
                Text("Color").foregroundStyle(.secondary)
                InkPalette(selection: $state.sharpieColor, title: \.title, color: \.swiftUIColor)
                separator
                control(
                    "sharpie-persistence", "Sharpie Persistence",
                    symbol: state.sharpiePersistent ? "pin" : "timer",
                    caption: state.sharpiePersistent ? "Persistent" : "Auto-Fade",
                    selected: state.sharpiePersistent
                ) {
                    state.sharpiePersistent.toggle()
                }
                .accessibilityValue(state.sharpiePersistent ? "Persistent" : "Auto-Fade")
            case .tool(.focus):
                Slider(value: $state.focusRadius, in: SessionState.focusRadiusRange, step: 5) {
                    Text("Radius").foregroundStyle(.secondary)
                }
                .frame(width: 210)
                .accessibilityIdentifier("focus-radius")
                Text("\(Int(state.focusRadius)) pt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 48, alignment: .trailing)
                    .accessibilityHidden(true)
            case .tool(.eraser):
                EmptyView()
            case .board:
                ForEach(BoardMode.allCases) { mode in
                    control("board-\(mode.id)", mode.title, symbol: mode.symbolName, caption: mode.shortTitle, selected: state.boardMode == mode) {
                        state.setBoardMode(mode)
                        self.drawer = nil
                    }
                }
            }
        }
        .font(.system(size: 12, weight: .medium))
    }

    private func toggleDrawer(_ target: Drawer) {
        drawer = drawer == target ? nil : target
    }

    private func control(
        _ id: String,
        _ label: String,
        symbol: String? = nil,
        caption: String? = nil,
        selected: Bool = false,
        shortcut: ShortcutAction? = nil,
        help: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .medium))
                }
                if let caption {
                    Text(caption)
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .padding(.horizontal, caption == nil ? 0 : 8)
        }
        .buttonStyle(ToolbarControlStyle(selected: selected))
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(help ?? shortcut.map { "\(label) (\(state.shortcut(for: $0).displayString))" } ?? label)
    }
}

private struct ToolbarControlStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        Surface(configuration: configuration, selected: selected)
    }

    private struct Surface: View {
        let configuration: Configuration
        let selected: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorSchemeContrast) private var contrast
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10)
            configuration.label
                .frame(minWidth: 32, minHeight: 32)
                .foregroundStyle(.primary)
                .background {
                    shape.fill(Color.primary.opacity(selected ? 0.15 : hovered && isEnabled ? 0.09 : 0))
                }
                .overlay {
                    if selected {
                        shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.7 : 0.18))
                    }
                }
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.35)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
                .onHover { hovered = $0 }
        }
    }
}

struct InkPalette<Ink>: View where Ink: CaseIterable & Identifiable & Hashable {
    @Binding var selection: Ink
    let title: KeyPath<Ink, String>
    let color: KeyPath<Ink, Color>

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(Ink.allCases)) { ink in
                let name = ink[keyPath: title]
                Button {
                    selection = ink
                } label: {
                    Circle()
                        .fill(ink[keyPath: color])
                        .overlay { Circle().strokeBorder(.primary.opacity(0.22)) }
                        .frame(width: 15, height: 15)
                }
                .buttonStyle(ToolbarControlStyle(selected: selection == ink))
                .accessibilityLabel(name)
                .accessibilityIdentifier("ink-\(name)")
                .accessibilityAddTraits(selection == ink ? .isSelected : [])
                .help(name)
            }
        }
    }
}
