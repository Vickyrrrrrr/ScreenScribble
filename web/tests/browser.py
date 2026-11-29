import os
from playwright.sync_api import expect, sync_playwright

with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=os.getenv("SCREEN_SCRIBBLE_CHROMIUM"))
    page = browser.new_page(viewport={"width": 1100, "height": 760}, accept_downloads=True)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.goto(os.getenv("SCREEN_SCRIBBLE_URL", "http://127.0.0.1:3000"))
    canvas = page.locator("#ink")
    bounds = canvas.bounding_box()
    assert bounds
    x, y = bounds["x"] + 110, bounds["y"] + 140

    def button(name):
        return page.get_by_role("button", name=name, exact=True)

    def draw(dx=0):
        page.mouse.move(x + dx, y)
        page.mouse.down()
        page.mouse.move(x + 140 + dx, y, steps=8)
        page.mouse.up()

    def pixel(layer="ink"):
        return page.locator(f"#{layer}").evaluate(
            "(canvas) => Array.from(canvas.getContext('2d').getImageData(160, 140, 1, 1).data)"
        )

    expect(button("Undo")).to_be_disabled()
    button("Tool options").click()
    button("Azure").click()
    button("Bold").click()
    draw()
    expect(button("Undo")).to_be_enabled()
    assert pixel() == [36, 143, 255, 255]
    page.keyboard.press("Control+z")
    expect(button("Redo")).to_be_enabled()
    assert pixel()[3] == 0
    button("Redo").click()
    assert pixel()[3] == 255
    page.keyboard.press("e")
    draw()
    assert pixel()[3] == 0
    button("Undo").click()
    assert pixel()[3] == 255

    page.mouse.move(x + 50, y)
    page.mouse.down()
    page.keyboard.press("p")
    page.mouse.up()
    assert pixel()[3] == 0
    button("Undo").click()
    assert pixel()[3] == 255

    button("Board").click()
    button("Blackboard").click()
    expect(page.locator("#surface")).to_have_attribute("data-board", "black")
    page.keyboard.press("f")
    button("Tool options").click()
    page.get_by_role("slider", name="Radius").fill("200")
    page.mouse.move(x, y)
    expect(page.locator("#focus")).to_be_visible()

    button("Settings").click()
    expect(page.get_by_role("dialog")).to_be_visible()
    page.get_by_role("slider", name="Sharpie fade").fill("1.7")
    button("Done").click()
    expect(page.get_by_role("dialog")).to_be_hidden()
    button("Clear").click()
    page.keyboard.press("s")
    button("Tool options").click()
    button("Persistent").click()
    draw()
    page.wait_for_function("document.querySelector('#fade').getContext('2d').getImageData(160,140,1,1).data[3] > 0")
    expect(button("Clear")).to_be_disabled(timeout=4500)
    assert pixel("fade")[3] == 0

    draw()
    with page.expect_download() as event:
        button("Export PNG").click()
    assert event.value.suggested_filename == "screenscribble.png"
    with open(event.value.path(), "rb") as png:
        assert png.read(8) == b"\x89PNG\r\n\x1a\n"
    assert not errors, errors
    browser.close()
    print("Passed drawing, color, history, erasing, board, focus, settings, fade, and PNG export.")
