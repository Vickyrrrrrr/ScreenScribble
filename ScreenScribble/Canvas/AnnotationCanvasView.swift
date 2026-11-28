import AppKit
import QuartzCore

/// Layer-backed AppKit canvas hosting the 5-layer Core Animation stack:
/// 1. BoardLayer (Transparent / Whiteboard / Blackboard)
/// 2. CommittedStrokesLayer (Tight-framed immutable CAShapeLayers)
/// 3. ActiveStrokeLayer (O(1) incremental CGMutablePath)
/// 4. FocusSpotlightLayer (5-layer GPU-only cutout)
/// 5. LaserTrailLayer (Auto-pausing CADisplayLink trail)
@MainActor
final class AnnotationCanvasView: NSView {
    private enum UndoAction {
        case addStroke(CommittedStroke)
        case eraseStrokes([(stroke: CommittedStroke, index: Int)])
        case clearAll([CommittedStroke])
    }

    private let state: SessionState

    // 5-Layer Core Animation stack
    private let boardLayer = CALayer()
    private let committedStrokesLayer = CALayer()
    private let activeStrokeLayer = CAShapeLayer()
    private let focusSpotlightLayer = FocusSpotlightLayer()
    private let laserTrailLayer = LaserTrailLayer()

    // Stroke storage + Undo/Redo stacks
    private var strokes: [CommittedStroke] = []
    private var undoStack: [UndoAction] = []
    private var redoStack: [UndoAction] = []

    // Active drag state
    private var strokeBuilder = IncrementalStrokeBuilder()
    private var isDrawingPen: Bool = false
    private var isErasing: Bool = false
    private var lastEraserPoint: CGPoint?
    private var pendingErasedBatch: [(stroke: CommittedStroke, index: Int)] = []

    // Tracking area enabled ONLY when Focus tool is active and visible (0 idle events otherwise)
    private var focusTrackingArea: NSTrackingArea?

    var onHistoryStateChanged: (() -> Void)?

    var hasStrokes: Bool { !strokes.isEmpty }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    init(frame: NSRect, state: SessionState) {
        self.state = state
        super.init(frame: frame)
        wantsLayer = true
        setupLayerStack()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayerStack() {
        guard let root = layer else { return }
        root.actions = ["bounds": NSNull(), "frame": NSNull()]

        // 1. Board backdrop layer
        boardLayer.actions = ["backgroundColor": NSNull(), "opacity": NSNull(), "frame": NSNull()]
        boardLayer.opacity = 0
        root.addSublayer(boardLayer)

        // 2. Committed strokes container
        committedStrokesLayer.actions = ["sublayers": NSNull(), "frame": NSNull()]
        root.addSublayer(committedStrokesLayer)

        // 3. Active stroke layer
        activeStrokeLayer.actions = ["path": NSNull(), "strokeColor": NSNull(), "lineWidth": NSNull(), "frame": NSNull()]
        activeStrokeLayer.fillColor = nil
        activeStrokeLayer.lineCap = .round
        activeStrokeLayer.lineJoin = .round
        root.addSublayer(activeStrokeLayer)

        // 4. Focus spotlight layer (5-layer GPU cutout)
        root.addSublayer(focusSpotlightLayer)

        // 5. Laser pointer layer
        laserTrailLayer.attach(to: self)
        root.addSublayer(laserTrailLayer)

        layoutLayers()
    }

    override func layout() {
        super.layout()
        layoutLayers()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2.0
        activeStrokeLayer.contentsScale = scale
        if state.activeTool == .focus && state.isOverlayVisible && !state.isPassThrough {
            focusSpotlightLayer.updateAppearance(
                radius: state.focusRadius,
                dimOpacity: state.focusDimOpacity,
                scale: scale
            )
        }
    }

    private func layoutLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        boardLayer.frame = bounds
        committedStrokesLayer.frame = bounds
        activeStrokeLayer.frame = bounds
        focusSpotlightLayer.frame = bounds
        CATransaction.commit()
    }

    // MARK: - Synchronization with SessionState

    func syncBoardMode() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch state.boardMode {
        case .transparent:
            boardLayer.opacity = 0
        case .whiteboard, .blackboard:
            boardLayer.backgroundColor = state.boardMode.cgColor
            boardLayer.opacity = 1
        }
        CATransaction.commit()
    }

    func syncVisualConfig() {
        laserTrailLayer.configure(color: state.laserColor.cgColor, fadeDuration: state.laserFadeDuration)
        let scale = window?.backingScaleFactor ?? 2.0
        focusSpotlightLayer.updateAppearance(
            radius: state.focusRadius,
            dimOpacity: state.focusDimOpacity,
            scale: scale
        )
    }

    func syncToolAndFocusState(cursorScreenPoint: NSPoint) {
        let shouldShowFocus = state.isOverlayVisible && !state.isPassThrough && state.activeTool == .focus
        updateFocusTrackingArea(enabled: shouldShowFocus)

        if shouldShowFocus {
            let localPoint = localPointFromScreen(cursorScreenPoint)
            let isCursorOnThisDisplay = bounds.contains(localPoint)
            let scale = window?.backingScaleFactor ?? 2.0
            focusSpotlightLayer.setActive(
                isCursorOnThisDisplay,
                center: localPoint,
                radius: state.focusRadius,
                dimOpacity: state.focusDimOpacity,
                scale: scale
            )
        } else {
            focusSpotlightLayer.setActive(false, center: .zero, radius: state.focusRadius, dimOpacity: state.focusDimOpacity, scale: 2.0)
        }

        if state.activeTool != .laser {
            laserTrailLayer.stopAndClear()
        }

        window?.invalidateCursorRects(for: self)
    }

    func prepareForHide(autoClear: Bool) {
        // Cancel any in-flight gestures cleanly
        isDrawingPen = false
        isErasing = false
        lastEraserPoint = nil
        pendingErasedBatch.removeAll()
        activeStrokeLayer.path = nil

        // Stop active GPU/display-link/tracking work so CPU returns to 0.0%
        laserTrailLayer.stopAndClear()
        updateFocusTrackingArea(enabled: false)
        focusSpotlightLayer.setActive(false, center: .zero, radius: state.focusRadius, dimOpacity: state.focusDimOpacity, scale: 2.0)

        if autoClear {
            clearAll(recordUndo: false)
        }
    }

    // MARK: - Clear / Undo / Redo

    func clearAll(recordUndo: Bool = true) {
        guard !strokes.isEmpty else { return }
        if recordUndo {
            undoStack.append(.clearAll(strokes))
            redoStack.removeAll()
        } else {
            undoStack.removeAll()
            redoStack.removeAll()
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for stroke in strokes {
            stroke.layer.removeFromSuperlayer()
        }
        strokes.removeAll(keepingCapacity: true)
        activeStrokeLayer.path = nil
        CATransaction.commit()

        onHistoryStateChanged?()
    }

    func undo() {
        guard let action = undoStack.popLast() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch action {
        case .addStroke(let stroke):
            stroke.layer.removeFromSuperlayer()
            if let idx = strokes.lastIndex(where: { $0.id == stroke.id }) {
                strokes.remove(at: idx)
            }
        case .eraseStrokes(let items):
            // Restore in ascending index order
            for item in items.sorted(by: { $0.index < $1.index }) {
                let insertIdx = min(item.index, strokes.count)
                strokes.insert(item.stroke, at: insertIdx)
                committedStrokesLayer.insertSublayer(item.stroke.layer, at: UInt32(insertIdx))
            }
        case .clearAll(let previous):
            for stroke in previous {
                strokes.append(stroke)
                committedStrokesLayer.addSublayer(stroke.layer)
            }
        }
        CATransaction.commit()

        redoStack.append(action)
        onHistoryStateChanged?()
    }

    func redo() {
        guard let action = redoStack.popLast() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch action {
        case .addStroke(let stroke):
            strokes.append(stroke)
            committedStrokesLayer.addSublayer(stroke.layer)
        case .eraseStrokes(let items):
            let ids = Set(items.map(\.stroke.id))
            for item in items {
                item.stroke.layer.removeFromSuperlayer()
            }
            strokes.removeAll { ids.contains($0.id) }
        case .clearAll:
            for stroke in strokes {
                stroke.layer.removeFromSuperlayer()
            }
            strokes.removeAll(keepingCapacity: true)
        }
        CATransaction.commit()

        undoStack.append(action)
        onHistoryStateChanged?()
    }

    // MARK: - Pointer & Scroll Events

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        guard !state.isPassThrough else { return }
        switch state.activeTool {
        case .pen:
            addCursorRect(bounds, cursor: .crosshair)
        case .eraser:
            addCursorRect(bounds, cursor: .disappearingItem)
        case .laser:
            addCursorRect(bounds, cursor: .crosshair)
        case .focus:
            addCursorRect(bounds, cursor: .arrow)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        switch state.activeTool {
        case .pen:
            isDrawingPen = true
            strokeBuilder.begin(at: pt)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            activeStrokeLayer.contentsScale = window?.backingScaleFactor ?? 2.0
            activeStrokeLayer.strokeColor = state.penColor.cgColor
            activeStrokeLayer.lineWidth = state.penWidth.points
            activeStrokeLayer.path = strokeBuilder.path
            CATransaction.commit()

        case .laser:
            laserTrailLayer.configure(color: state.laserColor.cgColor, fadeDuration: state.laserFadeDuration)
            laserTrailLayer.beginTrail(at: pt)

        case .eraser:
            isErasing = true
            lastEraserPoint = pt
            pendingErasedBatch.removeAll(keepingCapacity: true)
            eraseStrokes(from: pt, to: pt)

        case .focus:
            updateFocus(at: pt)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        switch state.activeTool {
        case .pen:
            guard isDrawingPen else { return }
            if strokeBuilder.append(pt) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                activeStrokeLayer.path = strokeBuilder.path
                CATransaction.commit()
            }

        case .laser:
            laserTrailLayer.extendTrail(to: pt)

        case .eraser:
            guard isErasing else { return }
            let start = lastEraserPoint ?? pt
            eraseStrokes(from: start, to: pt)
            lastEraserPoint = pt

        case .focus:
            updateFocus(at: pt)
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch state.activeTool {
        case .pen:
            guard isDrawingPen else { return }
            isDrawingPen = false
            strokeBuilder.finish()

            let committed = CommittedStroke(
                points: strokeBuilder.points,
                lineWidth: state.penWidth.points,
                color: state.penColor.cgColor,
                contentsScale: window?.backingScaleFactor ?? 2.0
            )

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            strokes.append(committed)
            committedStrokesLayer.addSublayer(committed.layer)
            activeStrokeLayer.path = nil
            CATransaction.commit()

            undoStack.append(.addStroke(committed))
            redoStack.removeAll()
            onHistoryStateChanged?()

        case .laser:
            laserTrailLayer.endTrail()

        case .eraser:
            isErasing = false
            lastEraserPoint = nil
            if !pendingErasedBatch.isEmpty {
                undoStack.append(.eraseStrokes(pendingErasedBatch))
                redoStack.removeAll()
                pendingErasedBatch.removeAll(keepingCapacity: true)
                onHistoryStateChanged?()
            }

        case .focus:
            break
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard state.activeTool == .focus, state.isOverlayVisible, !state.isPassThrough else { return }
        let pt = convert(event.locationInWindow, from: nil)
        updateFocus(at: pt)
    }

    override func mouseEntered(with event: NSEvent) {
        guard state.activeTool == .focus, state.isOverlayVisible, !state.isPassThrough else { return }
        let pt = convert(event.locationInWindow, from: nil)
        updateFocus(at: pt)
    }

    override func mouseExited(with event: NSEvent) {
        guard state.activeTool == .focus else { return }
        // Hide spotlight on this monitor when the cursor moves onto another monitor.
        focusSpotlightLayer.setActive(false, center: .zero, radius: state.focusRadius, dimOpacity: state.focusDimOpacity, scale: 2.0)
    }

    override func scrollWheel(with event: NSEvent) {
        guard state.activeTool == .focus, !state.isPassThrough else {
            super.scrollWheel(with: event)
            return
        }
        let delta = event.scrollingDeltaY
        guard abs(delta) > 0.01 else { return }
        let step = event.hasPreciseScrollingDeltas ? delta * 0.65 : delta * 8.0
        state.adjustFocusRadius(by: step)
        let pt = convert(event.locationInWindow, from: nil)
        updateFocus(at: pt)
    }

    // MARK: - Helpers

    private func updateFocus(at localPoint: CGPoint) {
        let scale = window?.backingScaleFactor ?? 2.0
        if focusSpotlightLayer.isHidden {
            focusSpotlightLayer.setActive(
                true,
                center: localPoint,
                radius: state.focusRadius,
                dimOpacity: state.focusDimOpacity,
                scale: scale
            )
        } else {
            focusSpotlightLayer.updateCursor(
                to: localPoint,
                radius: state.focusRadius,
                dimOpacity: state.focusDimOpacity,
                scale: scale
            )
        }
    }

    private func eraseStrokes(from start: CGPoint, to end: CGPoint) {
        let eraserRadius: CGFloat = 14.0
        var hitIndices: [Int] = []

        for idx in strokes.indices {
            let stroke = strokes[idx]
            if StrokeGeometry.hitsPolylineAlongSegment(
                points: stroke.points,
                boundingBox: stroke.boundingBox,
                strokeWidth: stroke.lineWidth,
                from: start,
                to: end,
                eraserRadius: eraserRadius
            ) {
                hitIndices.append(idx)
            }
        }

        guard !hitIndices.isEmpty else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Remove in reverse order so indices remain valid.
        for idx in hitIndices.reversed() {
            let removed = strokes.remove(at: idx)
            removed.layer.removeFromSuperlayer()
            pendingErasedBatch.append((stroke: removed, index: idx))
        }
        CATransaction.commit()
        onHistoryStateChanged?()
    }

    private func updateFocusTrackingArea(enabled: Bool) {
        if let existing = focusTrackingArea {
            removeTrackingArea(existing)
            focusTrackingArea = nil
        }
        window?.acceptsMouseMovedEvents = enabled

        guard enabled else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        focusTrackingArea = area
    }

    private func localPointFromScreen(_ screenPoint: NSPoint) -> CGPoint {
        guard let window else { return .zero }
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        return convert(windowPoint, from: nil)
    }
}
