import SwiftUI

/// Compact, draggable macOS 27 Liquid Glass floating toolbar for the 6 core controls:
/// Pen, Laser Pointer, Eraser, Focus, Board Mode (Transparent / Whiteboard / Blackboard), and Clear.
struct FloatingToolbarView: View {
    @Bindable var state: SessionState
    var onSizeChange: ((CGSize) -> Void)? = nil
    @Namespace private var glassNamespace
    @State private var showPenOptions: Bool = false
    @State private var showBoardOptions: Bool = false

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 8) {
                if showPenOptions && state.activeTool == .pen {
                    penOptionsDrawer
                        .glassEffectID("pen-drawer", in: glassNamespace)
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                } else if showBoardOptions {
                    boardOptionsDrawer
                        .glassEffectID("board-drawer", in: glassNamespace)
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                }

                mainCapsule
                    .glassEffectID("main-toolbar", in: glassNamespace)
            }
            .padding(10)
        }
        .animation(.snappy(duration: 0.22), value: showPenOptions)
        .animation(.snappy(duration: 0.22), value: showBoardOptions)
        .animation(.snappy(duration: 0.18), value: state.activeTool)
        .animation(.snappy(duration: 0.18), value: state.boardMode)
        .animation(.snappy(duration: 0.18), value: state.isPassThrough)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            onSizeChange?(newSize)
        }
    }

    // MARK: - Primary Capsule

    private var mainCapsule: some View {
        HStack(spacing: 4) {
            // 1–4: Pen, Laser, Eraser, Focus
            ForEach(AnnotationTool.allCases) { tool in
                toolButton(for: tool)
            }

            Divider()
                .frame(height: 20)
                .padding(.horizontal, 4)

            // 5: Board Mode (Transparent / Whiteboard / Blackboard)
            boardModeButton

            // 6: Clear Canvas
            actionButton(
                symbol: "trash",
                help: "Clear Canvas (C)",
                isDisabled: !state.hasStrokes
            ) {
                state.clearCanvas()
            }

            Divider()
                .frame(height: 20)
                .padding(.horizontal, 4)

            // Pass-Through toggle (keep drawings visible while clicking underlying apps)
            Button {
                state.togglePassThrough()
            } label: {
                Image(systemName: state.isPassThrough ? "cursorarrow.click.badge.clock" : "cursorarrow")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .foregroundStyle(state.isPassThrough ? .orange : .primary)
                    .background {
                        if state.isPassThrough {
                            Circle().fill(.orange.opacity(0.18))
                        }
                    }
            }
            .buttonStyle(.plain)
            .help(state.isPassThrough ? "Pass-Through Active (Tab to Draw)" : "Pass-Through Mode (Tab)")

            // Hide Overlay
            actionButton(
                symbol: "xmark",
                help: state.autoClearOnHide ? "Hide & Clear (Esc)" : "Hide Overlay & Retain Drawings (Esc)",
                isDisabled: false
            ) {
                state.hideOverlay()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular.interactive(), in: Capsule())
    }

    // MARK: - Tool Buttons

    private func toolButton(for tool: AnnotationTool) -> some View {
        let isSelected = !state.isPassThrough && state.activeTool == tool
        return Button {
            if tool == .pen {
                if state.activeTool == .pen && !state.isPassThrough {
                    showPenOptions.toggle()
                    showBoardOptions = false
                } else {
                    state.selectTool(.pen)
                    showBoardOptions = false
                }
            } else {
                showPenOptions = false
                showBoardOptions = false
                state.selectTool(tool)
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: tool.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 34, height: 32)
                    .foregroundStyle(toolTint(for: tool, isSelected: isSelected))
                    .background {
                        if isSelected {
                            Capsule().fill(toolAccent(for: tool).opacity(0.20))
                        }
                    }

                // Subtle color indicator dot on Pen
                if tool == .pen {
                    Circle()
                        .fill(state.penColor.swiftUIColor)
                        .stroke(.primary.opacity(0.35), lineWidth: 0.75)
                        .frame(width: 8, height: 8)
                        .offset(x: -4, y: -4)
                }
            }
        }
        .buttonStyle(.plain)
        .help("\(tool.title) (\(tool.shortcutBadge))\(tool == .pen ? " — Click again for color & size" : "")")
    }

    private var boardModeButton: some View {
        let isBoardActive = state.boardMode != .transparent
        return Button {
            showPenOptions = false
            showBoardOptions.toggle()
        } label: {
            Image(systemName: state.boardMode.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 34, height: 32)
                .foregroundStyle(isBoardActive ? .primary : .secondary)
                .background {
                    if isBoardActive {
                        Capsule().fill(Color.accentColor.opacity(0.20))
                    }
                }
        }
        .buttonStyle(.plain)
        .help("Board Mode: \(state.boardMode.title) (5 / W)")
    }

    private func actionButton(
        symbol: String,
        help: String,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(isDisabled ? .tertiary : .primary)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(help)
    }

    // MARK: - Morphing Liquid Glass Drawers

    private var penOptionsDrawer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(PenColor.allCases) { color in
                    Button {
                        state.penColor = color
                    } label: {
                        Circle()
                            .fill(color.swiftUIColor)
                            .frame(width: 18, height: 18)
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        state.penColor == color ? Color.primary : Color.primary.opacity(0.22),
                                        lineWidth: state.penColor == color ? 2.2 : 0.75
                                    )
                            }
                            .scaleEffect(state.penColor == color ? 1.12 : 1.0)
                    }
                    .buttonStyle(.plain)
                    .help(color.title)
                }
            }

            Divider().frame(height: 18)

            HStack(spacing: 4) {
                ForEach(PenWidth.allCases) { width in
                    Button {
                        state.penWidth = width
                    } label: {
                        Circle()
                            .fill(state.penWidth == width ? state.penColor.swiftUIColor : .primary.opacity(0.65))
                            .frame(width: width.points + 3, height: width.points + 3)
                            .frame(width: 24, height: 24)
                            .background {
                                if state.penWidth == width {
                                    Circle().fill(Color.primary.opacity(0.14))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .help("\(width.title) Pen")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .glassEffect(.regular.interactive(), in: Capsule())
    }

    private var boardOptionsDrawer: some View {
        HStack(spacing: 6) {
            ForEach(BoardMode.allCases) { mode in
                Button {
                    state.setBoardMode(mode)
                    showBoardOptions = false
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 12, weight: .semibold))
                        Text(mode.shortTitle)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background {
                        if state.boardMode == mode {
                            Capsule().fill(Color.accentColor.opacity(0.22))
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .glassEffect(.regular.interactive(), in: Capsule())
    }

    // MARK: - Helpers

    private func toolAccent(for tool: AnnotationTool) -> Color {
        switch tool {
        case .pen: return state.penColor.swiftUIColor
        case .laser: return state.laserColor.swiftUIColor
        case .eraser: return .pink
        case .focus: return .indigo
        }
    }

    private func toolTint(for tool: AnnotationTool, isSelected: Bool) -> Color {
        isSelected ? toolAccent(for: tool) : .primary
    }
}
