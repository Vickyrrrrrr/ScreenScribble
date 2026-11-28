import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Orchestrates per-display CanvasPanels, the opt-in floating Liquid Glass ToolbarPanel,
/// global hotkey binding, keyboard shortcuts, and zero-CPU idle sleep on hide.
@MainActor
final class OverlayWindowManager {
    let state: SessionState
    private let hotkeyManager = HotkeyManager()
    private let fnKeyMonitor = FnKeyMonitor()

    private var canvasPanels: [CGDirectDisplayID: (panel: CanvasPanel, view: AnnotationCanvasView)] = [:]
    private var toolbarPanel: ToolbarPanel?
    private var lastActiveDisplayID: CGDirectDisplayID?
    private var screenObserver: NSObjectProtocol?

    init(state: SessionState) {
        self.state = state
        wireStateCallbacks()
        observeScreenChanges()
        hotkeyManager.register(shortcut: state.globalHotkey) { [weak self] in
            self?.toggleOverlay()
        }
    }

    isolated deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    // MARK: - Wiring

    private func wireStateCallbacks() {
        state.onToggleOverlay = { [weak self] in self?.toggleOverlay() }
        state.onShowOverlay = { [weak self] in self?.showOverlay() }
        state.onHideOverlay = { [weak self] in self?.hideOverlay(suppressAutoClear: false) }
        state.onClearCanvas = { [weak self] in self?.clearAllCanvases() }
        state.onUndo = { [weak self] in self?.undoActiveCanvas() }
        state.onRedo = { [weak self] in self?.redoActiveCanvas() }
        state.onPassThroughChanged = { [weak self] in self?.syncPassThrough() }
        state.onToolbarVisibilityChanged = { [weak self] in self?.syncToolbarVisibility() }
        state.onToolOrBoardChanged = { [weak self] in self?.syncAllCanvases() }
        state.onVisualConfigChanged = { [weak self] in self?.syncVisualConfig() }
        state.onHotkeyChanged = { [weak self] shortcut in
            self?.hotkeyManager.register(shortcut: shortcut) { [weak self] in
                self?.toggleOverlay()
            }
        }
    }

    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reconcileScreens()
            }
        }
    }

    // MARK: - Show / Hide Lifecycle

    func toggleOverlay() {
        if state.isOverlayVisible {
            hideOverlay(suppressAutoClear: false)
        } else {
            showOverlay()
        }
    }

    func showOverlay() {
        reconcileScreens()

        state.isOverlayVisible = true
        fnKeyMonitor.start(needsGlobalFallback: state.effectivePassThrough) { [weak self] pressed in
            self?.state.setFnKeyPressed(pressed)
        }

        let mouseScreen = screenContainingCursor() ?? NSScreen.main ?? NSScreen.screens.first
        let cursorLocation = NSEvent.mouseLocation
        let passThrough = state.effectivePassThrough

        for (displayID, entry) in canvasPanels {
            entry.panel.ignoresMouseEvents = passThrough
            entry.view.syncBoardMode()
            entry.view.syncVisualConfig()
            entry.view.syncToolAndFocusState(cursorScreenPoint: cursorLocation)

            if passThrough {
                entry.panel.orderFrontRegardless()
            } else if let mouseScreen, displayID == Self.displayID(for: mouseScreen) {
                lastActiveDisplayID = displayID
                entry.panel.makeKeyAndOrderFront(nil)
            } else {
                entry.panel.orderFrontRegardless()
            }
        }

        // Toolbar stays hidden on activation unless explicitly toggled on.
        syncToolbarVisibility()
    }

    func hideOverlay(suppressAutoClear: Bool = false) {
        guard state.isOverlayVisible else { return }
        state.isOverlayVisible = false
        fnKeyMonitor.stop()
        state.isFnKeyPressed = false
        let shouldClear = !suppressAutoClear && state.autoClearOnHide

        for entry in canvasPanels.values {
            entry.view.prepareForHide(autoClear: shouldClear)
            entry.panel.orderOut(nil)
        }
        toolbarPanel?.orderOut(nil)
        refreshHistoryState()
    }

    // MARK: - Multi-Display Reconciliation

    private func reconcileScreens() {
        let currentScreens = NSScreen.screens
        var activeIDs = Set<CGDirectDisplayID>()

        for screen in currentScreens {
            let id = Self.displayID(for: screen)
            activeIDs.insert(id)

            if let existing = canvasPanels[id] {
                if existing.panel.frame != screen.frame {
                    existing.panel.setFrame(screen.frame, display: state.isOverlayVisible)
                }
            } else {
                let panel = CanvasPanel(screenFrame: screen.frame)
                let canvasView = AnnotationCanvasView(
                    frame: NSRect(origin: .zero, size: screen.frame.size),
                    state: state
                )
                canvasView.autoresizingMask = [.width, .height]
                canvasView.onHistoryStateChanged = { [weak self] in
                    self?.lastActiveDisplayID = id
                    self?.refreshHistoryState()
                }
                panel.contentView = canvasView
                panel.onKeyDown = { [weak self] event in
                    self?.handleCanvasKeyEvent(event, on: id) ?? false
                }
                canvasPanels[id] = (panel, canvasView)
            }
        }

        for (id, entry) in canvasPanels where !activeIDs.contains(id) {
            entry.view.prepareForHide(autoClear: true)
            entry.panel.orderOut(nil)
            entry.panel.contentView = nil
            entry.panel.close()
            canvasPanels.removeValue(forKey: id)
        }
    }

    private func ensureToolbarPanel() {
        guard toolbarPanel == nil else { return }
        toolbarPanel = ToolbarPanel(state: state)
    }

    // MARK: - Synchronization

    private func syncToolbarVisibility() {
        guard state.isOverlayVisible && state.isToolbarVisible else {
            toolbarPanel?.orderOut(nil)
            return
        }

        ensureToolbarPanel()
        guard let toolbarPanel else { return }
        if !toolbarPanel.isVisible,
           let screen = screenContainingCursor() ?? NSScreen.main ?? NSScreen.screens.first {
            toolbarPanel.positionAtBottomCenter(of: screen)
        }
        toolbarPanel.orderFrontRegardless()
    }

    private func syncPassThrough() {
        guard state.isOverlayVisible else { return }
        let passThrough = state.effectivePassThrough
        fnKeyMonitor.updateFallbackNeeded(passThrough)

        let cursorLocation = NSEvent.mouseLocation
        for (displayID, entry) in canvasPanels {
            if passThrough {
                entry.view.finishActiveGestureIfNeeded()
            }
            entry.panel.ignoresMouseEvents = passThrough
            entry.view.syncToolAndFocusState(cursorScreenPoint: cursorLocation)
            if !passThrough, let screen = screenContainingCursor(), displayID == Self.displayID(for: screen) {
                entry.panel.makeKeyAndOrderFront(nil)
            }
        }
        if state.isToolbarVisible {
            toolbarPanel?.orderFrontRegardless()
        }
    }

    private func syncAllCanvases() {
        let cursorLocation = NSEvent.mouseLocation
        for entry in canvasPanels.values {
            entry.view.syncBoardMode()
            entry.view.syncToolAndFocusState(cursorScreenPoint: cursorLocation)
        }
        if state.isOverlayVisible && state.isToolbarVisible {
            toolbarPanel?.orderFrontRegardless()
        }
    }

    private func syncVisualConfig() {
        for entry in canvasPanels.values {
            entry.view.syncVisualConfig()
        }
    }

    // MARK: - Canvas Commands

    private func clearAllCanvases() {
        for entry in canvasPanels.values {
            entry.view.clearAll(recordUndo: true)
        }
        refreshHistoryState()
    }

    private func undoActiveCanvas() {
        if let target = activeCanvasView(), target.canUndo {
            target.undo()
        } else if let anyUndoable = canvasPanels.values.first(where: { $0.view.canUndo })?.view {
            anyUndoable.undo()
        }
        refreshHistoryState()
    }

    private func redoActiveCanvas() {
        if let target = activeCanvasView(), target.canRedo {
            target.redo()
        } else if let anyRedoable = canvasPanels.values.first(where: { $0.view.canRedo })?.view {
            anyRedoable.redo()
        }
        refreshHistoryState()
    }

    private func activeCanvasView() -> AnnotationCanvasView? {
        if let id = lastActiveDisplayID, let entry = canvasPanels[id] {
            return entry.view
        }
        if let screen = screenContainingCursor(), let entry = canvasPanels[Self.displayID(for: screen)] {
            return entry.view
        }
        return canvasPanels.values.first?.view
    }

    private func refreshHistoryState() {
        state.hasStrokes = canvasPanels.values.contains { $0.view.hasStrokes }
        state.canUndo = canvasPanels.values.contains { $0.view.canUndo }
        state.canRedo = canvasPanels.values.contains { $0.view.canRedo }
    }

    // MARK: - Keyboard Shortcuts on Active Overlay

    private func handleCanvasKeyEvent(_ event: NSEvent, on displayID: CGDirectDisplayID) -> Bool {
        lastActiveDisplayID = displayID
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // 1. Check user-configured shortcuts first so custom bindings always win.
        if state.shortcut(for: .openSettings).matches(event: event) {
            state.onOpenSettings?()
            return true
        }
        if state.shortcut(for: .quit).matches(event: event) {
            NSApplication.shared.terminate(nil)
            return true
        }
        if state.shortcut(for: .pen).matches(event: event) {
            state.selectTool(.pen)
            return true
        }
        if state.shortcut(for: .sharpie).matches(event: event) {
            state.selectTool(.sharpie)
            return true
        }
        if state.shortcut(for: .eraser).matches(event: event) {
            state.selectTool(.eraser)
            return true
        }
        if state.shortcut(for: .focus).matches(event: event) {
            state.selectTool(.focus)
            return true
        }
        if state.shortcut(for: .toggleBoard).matches(event: event) {
            state.toggleBoardMode()
            return true
        }
        if state.shortcut(for: .toggleToolbar).matches(event: event) {
            state.toggleToolbar()
            return true
        }
        if state.shortcut(for: .togglePassThrough).matches(event: event) {
            state.togglePassThrough()
            return true
        }
        if state.shortcut(for: .clearCanvas).matches(event: event) {
            clearAllCanvases()
            return true
        }

        // 2. Built-in standard controls (Undo/Redo, Escape, Delete/Backspace clear, Focus resize, 1-5 quick keys).
        if flags.contains(.command) {
            guard let chars = event.charactersIgnoringModifiers?.lowercased() else { return false }
            if chars == "z" {
                if flags.contains(.shift) {
                    redoActiveCanvas()
                } else {
                    undoActiveCanvas()
                }
                return true
            }
            return false
        }

        if event.keyCode == UInt16(kVK_Escape) {
            hideOverlay(suppressAutoClear: false)
            return true
        }

        if event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
            clearAllCanvases()
            return true
        }

        // Pen width +/- (including = without Shift and numpad +/-)
        if event.keyCode == UInt16(kVK_ANSI_Equal) || event.keyCode == UInt16(kVK_ANSI_KeypadPlus) {
            state.increasePenWidth()
            return true
        }
        if event.keyCode == UInt16(kVK_ANSI_Minus) || event.keyCode == UInt16(kVK_ANSI_KeypadMinus) {
            state.decreasePenWidth()
            return true
        }

        guard flags.isEmpty || flags == .shift,
              let key = event.charactersIgnoringModifiers?.lowercased() else {
            return false
        }

        // Number keys 1–7 cycle/select Pen colors (1–4 for Sharpie when Sharpie is active)
        if let digit = Int(key), (1...9).contains(digit) {
            return state.selectColor(numberKey: digit)
        }

        switch key {
        case "+", "=":
            state.increasePenWidth()
            return true
        case "-", "_":
            state.decreasePenWidth()
            return true
        case "[":
            if state.activeTool == .focus {
                state.adjustFocusRadius(by: -18)
                return true
            }
            return false
        case "]":
            if state.activeTool == .focus {
                state.adjustFocusRadius(by: 18)
                return true
            }
            return false
        default:
            return false
        }
    }

    // MARK: - Screen Utilities

    private func screenContainingCursor() -> NSScreen? {
        let pt = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(pt, $0.frame, false) }
    }

    private static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
