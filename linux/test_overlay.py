"""Exercise the native Linux overlay and an independent X11 window on a composited display."""
import argparse
import ctypes as c
from ctypes.util import find_library
import os
from pathlib import Path
import subprocess
import time

parser = argparse.ArgumentParser()
parser.add_argument("binary")
parser.add_argument("--screenshot")
args = parser.parse_args()
x11 = c.CDLL(find_library("X11"))
xtest = c.CDLL(find_library("Xtst"))
display = c.c_void_p
window = c.c_ulong


def bind(lib, name, result, *params):
    function = getattr(lib, name)
    function.restype = result
    function.argtypes = params
    return function


open_display = bind(x11, "XOpenDisplay", display, c.c_char_p)
root_window = bind(x11, "XDefaultRootWindow", window, display)
create = bind(x11, "XCreateSimpleWindow", window, display, window, c.c_int, c.c_int,
              c.c_uint, c.c_uint, c.c_uint, c.c_ulong, c.c_ulong)
select = bind(x11, "XSelectInput", c.c_int, display, window, c.c_long)
show = bind(x11, "XMapRaised", c.c_int, display, window)
focus = bind(x11, "XSetInputFocus", c.c_int, display, window, c.c_int, c.c_ulong)
store_name = bind(x11, "XStoreName", c.c_int, display, window, c.c_char_p)
flush = bind(x11, "XFlush", c.c_int, display)
sync = bind(x11, "XSync", c.c_int, display, c.c_int)
check_event = bind(x11, "XCheckWindowEvent", c.c_int, display, window, c.c_long, c.c_void_p)
get_image = bind(x11, "XGetImage", c.c_void_p, display, window, c.c_int, c.c_int, c.c_uint, c.c_uint, c.c_ulong, c.c_int)
get_pixel = bind(x11, "XGetPixel", c.c_ulong, c.c_void_p, c.c_int, c.c_int)
destroy_image = bind(x11, "XDestroyImage", c.c_int, c.c_void_p)
motion = bind(xtest, "XTestFakeMotionEvent", c.c_int, display, c.c_int, c.c_int, c.c_int, c.c_ulong)
button = bind(xtest, "XTestFakeButtonEvent", c.c_int, display, c.c_uint, c.c_int, c.c_ulong)
key_event = bind(xtest, "XTestFakeKeyEvent", c.c_int, display, c.c_uint, c.c_int, c.c_ulong)
keysym = bind(x11, "XStringToKeysym", c.c_ulong, c.c_char_p)
keycode = bind(x11, "XKeysymToKeycode", c.c_ubyte, display, c.c_ulong)
atom = bind(x11, "XInternAtom", c.c_ulong, display, c.c_char_p, c.c_int)
owner = bind(x11, "XGetSelectionOwner", window, display, c.c_ulong)
get_width = bind(x11, "XDisplayWidth", c.c_int, display, c.c_int)
get_height = bind(x11, "XDisplayHeight", c.c_int, display, c.c_int)
set_foreground = bind(x11, "XSetForeground", c.c_int, display, c.c_void_p, c.c_ulong)
create_gc = bind(x11, "XCreateGC", c.c_void_p, display, window, c.c_ulong, c.c_void_p)
draw_text = bind(x11, "XDrawString", c.c_int, display, window, c.c_void_p, c.c_int, c.c_int, c.c_char_p, c.c_int)
fill = bind(x11, "XFillRectangle", c.c_int, display, window, c.c_void_p, c.c_int, c.c_int, c.c_uint, c.c_uint)

conn = open_display(None)
assert conn, "Run this test in Xvfb or a disposable X11 session"
root = root_window(conn)
width, height = get_width(conn, 0), get_height(conn, 0)
assert width >= 900 and height >= 600
fixture = create(conn, root, 40, 35, width - 80, height - 85, 0, 0, 0x223454)
store_name(conn, fixture, b"ScreenScribble test document")
select(conn, fixture, 1 << 2)
show(conn, fixture)
focus(conn, fixture, 1, 0)
sync(conn, 0)


def rgb(x, y):
    image = get_image(conn, root, x, y, 1, 1, c.c_ulong(-1).value, 2)
    assert image
    try:
        return get_pixel(image, 0, 0) & 0xffffff
    finally:
        destroy_image(image)


def wait(predicate, message, timeout=4):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.015)
    raise AssertionError(message)


def key(*names):
    codes = [keycode(conn, keysym(name.encode())) for name in names]
    for code in codes:
        key_event(conn, code, 1, 0)
    for code in reversed(codes):
        key_event(conn, code, 0, 0)
    sync(conn, 0)


def click(x, y):
    motion(conn, 0, x, y, 0)
    button(conn, 1, 1, 0)
    button(conn, 1, 0, 0)
    sync(conn, 0)


def drag(x, y):
    motion(conn, 0, x - 100, y, 0)
    button(conn, 1, 1, 0)
    for delta in range(-90, 101, 10):
        motion(conn, 0, x + delta, y, 0)
    button(conn, 1, 0, 0)
    sync(conn, 0)


def new_click():
    event = c.create_string_buffer(192)
    return check_event(conn, fixture, 1 << 2, c.byref(event))


def fixture_content():
    gc = create_gc(conn, fixture, 0, None)
    set_foreground(conn, gc, 0x304665)
    fill(conn, fixture, gc, 40, 65, width - 160, 34)
    set_foreground(conn, gc, 0xecf2ff)
    for x, y, content in [(54, 35, b"Sample document"), (55, 86, b"Native Linux annotation overlay"),
                           (55, 190, b"Review    -    Approve    -    Share")]:
        draw_text(conn, fixture, gc, x, y, content, len(content))
    flush(conn)


def screenshot(path):
    from PIL import Image
    image = get_image(conn, root, 0, 0, width, height, c.c_ulong(-1).value, 2)
    try:
        pixels = bytearray()
        for y in range(height):
            for x in range(width):
                p = get_pixel(image, x, y)
                pixels.extend(((p >> 16) & 255, (p >> 8) & 255, p & 255))
        Image.frombytes("RGB", (width, height), bytes(pixels)).save(path)
    finally:
        destroy_image(image)


compositor = subprocess.Popen([os.environ.get("SCREEN_SCRIBBLE_COMPOSITOR", "xcompmgr"), "-n"])
app = None
try:
    selection = atom(conn, b"_NET_WM_CM_S0", 0)
    wait(lambda: owner(conn, selection) != 0, "compositor did not start")
    fixture_content()
    x, y = width // 2, height // 3
    wait(lambda: rgb(x, y) == 0x223454, "compositor did not paint the test document")
    background = rgb(x, y)
    toolbar_x = int((width - 730) / 2)
    toolbar_y = height - 42
    toolbar_background = rgb(toolbar_x + 40, toolbar_y)
    app = subprocess.Popen([str(Path(args.binary).resolve())])
    wait(lambda: rgb(toolbar_x + 40, toolbar_y) != toolbar_background, "toolbar did not appear")
    wait(lambda: rgb(x, y) == background, "the unmarked screen is not transparent")

    drag(x, y)
    wait(lambda: rgb(x, y) != background, "pen stroke was not rendered")
    assert not new_click(), "drawing click reached the underlying app"
    key("Control_L", "z")
    wait(lambda: rgb(x, y) == background, "undo did not clear the stroke")
    key("Control_L", "Shift_L", "z")
    wait(lambda: rgb(x, y) != background, "redo did not restore the stroke")
    key("e")
    drag(x, y)
    wait(lambda: rgb(x, y) == background, "eraser did not remove the stroke")
    key("Control_L", "z")
    wait(lambda: rgb(x, y) != background, "undo did not restore erased ink")

    key("Tab")
    time.sleep(0.08)
    click(x, y + 45)
    wait(new_click, "click-through failed to deliver a click to the underlying app")
    click(toolbar_x + 610, toolbar_y)
    time.sleep(0.08)
    click(x, y + 45)
    assert not new_click(), "drawing mode let the click reach the underlying app"

    key("f")
    motion(conn, 0, x, y, 0)
    sync(conn, 0)
    wait(lambda: rgb(x - 220, y) != background, "focus did not dim outside the spotlight")
    key("w")
    wait(lambda: rgb(x - 220, y) != background, "board did not switch")
    key("p")
    wait(lambda: rgb(x - 220, y) > 0xf0f0f0, "whiteboard did not render")
    key("w")
    key("w")
    wait(lambda: rgb(x - 220, y) == background, "transparent board did not return")

    key("Control_L", "Shift_L", "a")
    wait(lambda: rgb(x, y) == background, "global hotkey did not hide the canvas")
    key("Control_L", "Shift_L", "a")
    wait(lambda: rgb(x, y) != background, "global hotkey did not restore retained ink")

    key("s")
    click(toolbar_x + 280, toolbar_y)
    click(width // 2 + 100, height - 96)
    drawn_at = time.monotonic()
    drag(x, y + 80)
    wait(lambda: rgb(x, y + 80) != background, "transient sharpie did not render")
    wait(lambda: time.monotonic() - drawn_at >= 1.15 and rgb(x, y + 80) == background,
         "transient sharpie did not fade", timeout=3)

    if args.screenshot:
        screenshot(args.screenshot)
    print("Passed Linux X11 compositing, drawing, erasing, history, click-through, focus, boards, Sharpie fade, and global hotkey.")
finally:
    if app is not None:
        app.terminate()
        app.wait(timeout=5)
    compositor.terminate()
    compositor.wait(timeout=5)
