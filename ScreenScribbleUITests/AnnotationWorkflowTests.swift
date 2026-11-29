import AppKit
import XCTest

final class AnnotationWorkflowTests: XCTestCase {
    @MainActor
    func testDrawEraseAndRecoverCanvasHistory() throws {
        let app = launchApp()
        let clear = app.buttons["clear"]
        let undo = app.buttons["undo"]
        let redo = app.buttons["redo"]
        XCTAssertFalse(clear.isEnabled)
        XCTAssertFalse(undo.isEnabled)
        chooseBoard("whiteboard", in: app)

        app.buttons["ink-options"].click()
        let azure = app.buttons["ink-Azure"]
        XCTAssertTrue(azure.waitForExistence(timeout: 3))
        azure.click()
        app.buttons["width-thick"].click()
        try drawStroke(in: app)
        assertEnabled(clear)
        assertEnabled(undo)
        capture("Pen and ink options")

        app.buttons["tool-eraser"].click()
        try drawStroke(in: app)
        assertEnabled(clear, false)

        undo.click()
        assertEnabled(clear)
        redo.click()
        assertEnabled(clear, false)

        undo.click()
        assertEnabled(clear)
        clear.click()
        assertEnabled(clear, false)
        undo.click()
        assertEnabled(clear)
    }

    @MainActor
    func testBoardFocusAndPassThrough() throws {
        let app = launchApp()
        let board = app.buttons["board"]
        chooseBoard("whiteboard", in: app)
        XCTAssertEqual(board.value as? String, "Whiteboard (Light)")

        chooseBoard("blackboard", in: app)
        XCTAssertEqual(board.value as? String, "Blackboard (Dark)")

        app.buttons["tool-focus"].click()
        app.buttons["ink-options"].click()
        let radius = app.sliders["focus-radius"]
        XCTAssertTrue(radius.waitForExistence(timeout: 3))
        let originalRadius = String(describing: radius.value)
        radius.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).click()
        XCTAssertNotEqual(String(describing: radius.value), originalRadius)
        try canvasCoordinate(x: 0.5, y: 0.45, in: app).click()
        capture("Focus on blackboard")

        let passThrough = app.buttons["pass-through"]
        passThrough.click()
        XCTAssertEqual(passThrough.value as? String, "On")
        passThrough.click()
        XCTAssertEqual(passThrough.value as? String, "Off")

        chooseBoard("transparent", in: app)
        XCTAssertEqual(board.value as? String, "Transparent")

        app.buttons["hide-toolbar"].click()
        XCTAssertTrue(board.waitForNonExistence(timeout: 3))
        XCTAssertNotNil(visibleCanvasBounds())
    }

    @MainActor
    func testSharpiePersistentAndAutoFade() throws {
        let app = launchApp(arguments: ["-sharpieFadeDuration", "3"])
        let clear = app.buttons["clear"]
        chooseBoard("whiteboard", in: app)

        app.buttons["tool-sharpie"].click()
        app.buttons["ink-options"].click()
        let persistence = app.buttons["sharpie-persistence"]
        XCTAssertTrue(persistence.waitForExistence(timeout: 3))
        XCTAssertEqual(persistence.value as? String, "Persistent")

        try drawStroke(in: app)
        assertEnabled(app.buttons["undo"])
        assertEnabled(clear)
        clear.click()
        assertEnabled(clear, false)

        persistence.click()
        XCTAssertEqual(persistence.value as? String, "Auto-Fade")
        try drawStroke(in: app)
        assertEnabled(clear)
        assertEnabled(clear, false, timeout: 5)
    }

    @MainActor
    private func launchApp(arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["tool-pen"].waitForExistence(timeout: 8))
        return app
    }

    @MainActor
    private func chooseBoard(_ name: String, in app: XCUIApplication) {
        app.buttons["board"].click()
        let mode = app.buttons["board-\(name)"]
        XCTAssertTrue(mode.waitForExistence(timeout: 3))
        mode.click()
    }

    @MainActor
    private func visibleCanvasBounds() -> CGRect? {
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.screenscribble.app").first
        guard let processID = app?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return nil }

        for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == processID {
            guard window[kCGWindowLayer as String] as? Int == NSWindow.Level.mainMenu.rawValue,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rectangle = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { continue }
            return rectangle
        }
        return nil
    }

    @MainActor
    private func canvasCoordinate(x: CGFloat, y: CGFloat, in app: XCUIApplication) throws -> XCUICoordinate {
        let bounds = try XCTUnwrap(visibleCanvasBounds(), "The annotation canvas should cover a display.")
        let anchor = app.buttons["tool-pen"]
        let frame = anchor.frame
        return anchor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: bounds.minX + x * bounds.width - frame.minX,
            dy: bounds.minY + y * bounds.height - frame.minY
        ))
    }

    @MainActor
    private func drawStroke(in app: XCUIApplication) throws {
        let start = try canvasCoordinate(x: 0.36, y: 0.42, in: app)
        let end = try canvasCoordinate(x: 0.64, y: 0.51, in: app)
        start.click(forDuration: 0.1, thenDragTo: end)
    }

    @MainActor
    private func assertEnabled(
        _ element: XCUIElement,
        _ enabled: Bool = true,
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            element.wait(for: \.isEnabled, toEqual: enabled, timeout: timeout),
            "Expected \(element.identifier) to be \(enabled ? "enabled" : "disabled")",
            file: file,
            line: line
        )
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
