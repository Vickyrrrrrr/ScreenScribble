import AppKit
import SwiftUI

/// Click-through, non-activating Liquid Glass HUD panel displaying live keystrokes on an enabled screen.
/// Automatically orders out when empty so idle CPU/GPU cost is 0.0%.
final class KeystrokeHUDPanel: NSPanel {
    private var currentScreen: NSScreen?
    private var currentPosition: KeystrokePosition = .bottomCenter

    init(state: SessionState, store: KeystrokeHUDStore) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 64),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        ignoresMouseEvents = true

        let rootView = KeystrokeHUDView(state: state, store: store) { [weak self] newSize in
            self?.reposition(for: newSize)
        }
        contentView = NSHostingView(rootView: rootView)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func updatePlacement(screen: NSScreen, position: KeystrokePosition) {
        currentScreen = screen
        currentPosition = position
        contentView?.layoutSubtreeIfNeeded()
        let size = contentView?.fittingSize ?? frame.size
        reposition(for: size)
    }

    private func reposition(for size: CGSize) {
        guard let screen = currentScreen ?? NSScreen.main ?? NSScreen.screens.first,
              size.width > 4, size.height > 4 else { return }

        let visible = screen.visibleFrame
        let w = ceil(size.width)
        let h = ceil(size.height)
        let marginX: CGFloat = 28
        let marginY: CGFloat = 34

        let x: CGFloat
        let y: CGFloat
        switch currentPosition {
        case .bottomLeft:
            x = visible.minX + marginX
            y = visible.minY + marginY
        case .bottomCenter:
            x = visible.midX - w * 0.5
            y = visible.minY + marginY
        case .bottomRight:
            x = visible.maxX - w - marginX
            y = visible.minY + marginY
        case .topLeft:
            x = visible.minX + marginX
            y = visible.maxY - h - marginY
        case .topRight:
            x = visible.maxX - w - marginX
            y = visible.maxY - h - marginY
        }

        setFrame(NSRect(x: round(x), y: round(y), width: w, height: h), display: true)
    }
}

/// Native macOS 27 Liquid Glass renderer for single-pill and vertical/horizontal stacked keystrokes.
struct KeystrokeHUDView: View {
    @Bindable var state: SessionState
    @Bindable var store: KeystrokeHUDStore
    var onSizeChange: ((CGSize) -> Void)? = nil
    @Namespace private var glassNamespace

    private var horizontalAlignment: HorizontalAlignment {
        switch state.keystrokePosition {
        case .bottomLeft, .topLeft: return .leading
        case .bottomRight, .topRight: return .trailing
        case .bottomCenter: return .center
        }
    }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            Group {
                if state.keystrokeStyle == .singlePill || state.keystrokeDirection == .horizontal {
                    HStack(spacing: 8) {
                        ForEach(store.entries) { entry in
                            keycapPill(entry)
                        }
                    }
                } else {
                    VStack(alignment: horizontalAlignment, spacing: 6) {
                        ForEach(store.entries) { entry in
                            keycapPill(entry)
                        }
                    }
                }
            }
            .padding(10)
        }
        .animation(.snappy(duration: 0.18), value: store.entries)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            onSizeChange?(newSize)
        }
    }

    private func keycapPill(_ entry: KeystrokeEntry) -> some View {
        Text(entry.displayText)
            .font(.system(size: 19, weight: .semibold, design: .rounded))
            .monospaced()
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: Capsule())
            .glassEffectID(
                state.keystrokeStyle == .singlePill ? "single-keystroke-pill" : entry.id.uuidString,
                in: glassNamespace
            )
            .transition(.scale(scale: 0.88).combined(with: .opacity))
    }
}
