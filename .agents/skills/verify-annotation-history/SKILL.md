---
name: verify-annotation-history
description: Check erase, interruption, and undo ordering when editing ScreenScribble's native or browser gesture history.
---

# Verify annotation history

- A retained canvas keeps an interrupted erasure in Undo history. Run the check when changing gesture finalization or the handling of pass-through, tool switches, or canvas hiding.
- Undo restores the exact stacking order. Each recorded index is relative to the canvas at the time of removal. Restore the removals in reverse order.
- Scope covers every erase order of three distinct visible strokes, one gesture, and any Undo/Redo cycles. It omits geometry, fading, display routing, and the native event loop. The browser tests compare the production history implementation with independent snapshots through eight actions.

Run `scripts/check-annotation-history.sh` and `node --test web/tests/history.test.mjs`. The first command checks the bounded model with TLC from TLA+ 1.7.4. Use Pstack's `/statechart` skill to view its transitions and shortest failure paths. Run the native Xcode suite and browser suite to check their event wiring.

`restoreForward` and `dropPending` are negative controls in the model. In a scratch copy of the config, select each mode and check that TLC reports a violation. In production, the corresponding failures are two overlapping strokes restored in the wrong order and a stroke erased before an interrupted gesture that Undo cannot recover.

The model covers `AnnotationCanvasView.finishActiveGestureIfNeeded()`, `eraseStrokes(from:to:)`, `undo()`, and `redo()`, the gesture-finalization calls in `OverlayWindowManager`, and the matching operations in `web/history.mjs`. Recheck the mapping after changing any of them.

First verified against the working tree based on `150a796`. Covered source blobs at that check:

- `ScreenScribble/Canvas/AnnotationCanvasView.swift` at `3975ccf544f31bd6ee00982fbbe8dba7c4b3a4f6`
- `ScreenScribble/Windows/OverlayWindowManager.swift` at `2fe66e6ac0067102b80a7867bf9d7890a4f6ebbd`
- `web/history.mjs` at `4047a677e9cea8793f735fae7e4f3b77bb712ce8`
