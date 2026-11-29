import XCTest

final class AnnotationWorkflowTests: XCTestCase {
    @MainActor
    func testDrawEraseAndRecoverCanvasHistory() {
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
        drawStroke(in: app)
        assertEnabled(clear)
        assertEnabled(undo)
        capture("Pen and ink options")

        app.buttons["tool-eraser"].click()
        drawStroke(in: app)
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
    func testBoardFocusAndPassThrough() {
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
        radius.adjust(toNormalizedSliderPosition: 0.65)
        XCTAssertNotEqual(String(describing: radius.value), originalRadius)
        canvas(in: app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).click()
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
        XCTAssertTrue(app.windows["Annotation Canvas"].exists)
    }

    @MainActor
    func testSharpiePersistentAndAutoFade() {
        let app = launchApp(arguments: ["-sharpieFadeDuration", "3"])
        let clear = app.buttons["clear"]
        chooseBoard("whiteboard", in: app)

        app.buttons["tool-sharpie"].click()
        app.buttons["ink-options"].click()
        let persistence = app.buttons["sharpie-persistence"]
        XCTAssertTrue(persistence.waitForExistence(timeout: 3))
        XCTAssertEqual(persistence.value as? String, "Persistent")

        drawStroke(in: app)
        assertEnabled(app.buttons["undo"])
        assertEnabled(clear)
        clear.click()
        assertEnabled(clear, false)

        persistence.click()
        XCTAssertEqual(persistence.value as? String, "Auto-Fade")
        drawStroke(in: app)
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
    private func canvas(in app: XCUIApplication) -> XCUIElement {
        let canvas = app.windows["Annotation Canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 3))
        return canvas
    }

    @MainActor
    private func drawStroke(in app: XCUIApplication) {
        let canvas = canvas(in: app)
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.36, dy: 0.42))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.64, dy: 0.51))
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
