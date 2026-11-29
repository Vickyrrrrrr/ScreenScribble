# ScreenScribble for Linux

ScreenScribble is a native X11 desktop overlay built with C++ and Cairo. It opens over your running applications and accepts mouse or tablet input as pointer events.

## Try the build

Extract the Linux x86-64 archive, open a terminal in the extracted folder, and run:

```sh
./screenscribble
```

Use an X11 desktop with compositing enabled, such as an Xfce X11 session with **Window Manager Tweaks → Compositor** enabled. The CI build targets Ubuntu 22.04 or newer and uses system X11 and Cairo libraries. On Debian or Ubuntu, install `libx11-6 libxext6 libxrender1 libcairo2` if your system is missing any of them. A Wayland session does not provide this app with a desktop-wide overlay. Use `./screenscribble --board` for an opaque drawing board on X11 or XWayland without an X11 compositor.

To test the actual overlay, leave another app open, start ScreenScribble, and draw across that window. Click **Click through** and check that you can interact with the underlying app while your ink stays visible. Click **Click through** again to resume drawing. **Ctrl+Shift+A** hides or restores the overlay and retained ink.

| Action | Control |
| --- | --- |
| Show or hide | Ctrl+Shift+A |
| Hide | Esc |
| Select Pen, Sharpie, Eraser or Focus | P, S, E or F |
| Open color, width or radius controls | Ink |
| Change color | 1–7 |
| Cycle Screen, Whiteboard and Blackboard | W |
| Clear | C |
| Undo or redo | Ctrl+Z or Ctrl+Shift+Z |
| Click through | Tab while drawing, or click the toolbar control |
| Close | Close |

Place the executable in a directory on your `PATH` and copy `ScreenScribble.desktop` to `~/.local/share/applications/` to launch it from your app menu.

## Build and test

```sh
sudo apt install g++ make pkg-config libx11-dev libxext-dev libxrender-dev libcairo2-dev
make -C linux -j2 all check
linux/build/check --benchmark
```

The benchmark compares the exact eraser implementation with a sampled sweep on a fixed 256-point stroke. It measures geometry per query. The UI test runs the native app over a separate X11 window and verifies transparency, input routing, drawing, history, erasing, the spotlight, board switching, and the global hotkey.

```sh
sudo apt install xvfb xauth xcompmgr libxtst6
xvfb-run -a -s '-screen 0 1100x700x24' python3 linux/test_overlay.py linux/build/screenscribble
```
