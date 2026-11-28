# ScreenScribble

A minimal, ultra-snappy, low-CPU native screen annotation app for **macOS 27**.

Built with **Swift 6**, **AppKit + Core Animation (`CALayer`)** for locked 120Hz ProMotion responsiveness with 0% idle CPU, and **SwiftUI Liquid Glass** for the floating toolbar and Settings window. Zero third-party dependencies, zero Screen Recording or Accessibility permissions required.

## Features

- **Pen** (`1` / `P`) — Smooth freehand ink with O(1) incremental quadratic midpoint curves, 7 high-contrast colors, and 3 stroke widths (Fine / Medium / Bold).
- **Laser Pointer** (`2` / `L`) — Glowing pointer and fading beam trail driven by an on-demand `CADisplayLink` that pauses automatically when faded.
- **Eraser** (`3` / `E`) — Fast bounding-box-culled object eraser (click or drag across strokes to remove).
- **Focus Spotlight** (`4` / `F`) — Continuous cursor-following circular highlight that dims everything outside, powered by a 5-layer GPU cutout with zero per-frame rasterization. Resize on the fly with the scroll wheel or `[` / `]`.
- **Board Mode** (`5` / `W`) — Instantly switch between **Transparent** screen overlay, **Whiteboard (Light)**, and **Blackboard (Dark)** backdrops.
- **Clear & Undo/Redo** (`C`, `⌘Z` / `⌘⇧Z`) — Instant one-click wipe with Undo support.
- **Menu Bar First** — Lives unobtrusively in the macOS menu bar (`LSUIElement`) with quick access to all tools, Board Mode, Pass-Through (`Tab`), **Auto-Clear on Hide** toggle, and a native **macOS 27 Liquid Glass Settings** window (`⌘,`).
- **Retained Drawings by Default** — Hiding the overlay (`Esc` or global hotkey `⌘⇧A`) preserves your strokes until cleared, with an optional **Auto-Clear on Hide** switch.

## Keyboard Shortcuts

| Action | Shortcut |
| :--- | :--- |
| Toggle Overlay (Global, customizable in Settings) | `⌘⇧A` |
| Pen Tool | `1` or `P` |
| Laser Pointer | `2` or `L` |
| Eraser Tool | `3` or `E` |
| Focus Spotlight | `4` or `F` |
| Resize Focus Circle | Scroll or `[` / `]` |
| Cycle Board Mode (Screen / White / Black) | `5` or `W` |
| Clear Canvas | `C` |
| Undo / Redo | `⌘Z` / `⌘⇧Z` |
| Toggle Pass-Through Mode | `Tab` |
| Hide Overlay | `Esc` |

## Requirements

- **macOS 27.0+** (Apple Silicon or Intel)
- **Xcode 27+** (Swift 6)

## Installing from GitHub Releases

1. Download the latest `.dmg` (or `.zip`) from [Releases](https://github.com/pyjamacafe/ScreenScribble/releases).
2. Drag **ScreenScribble.app** into `/Applications`.
3. Because prebuilt releases are ad-hoc signed (not Apple-notarized), clear the macOS quarantine attribute so Gatekeeper doesn't block first launch:

```bash
xattr -cr /Applications/ScreenScribble.app
```

## Building & Running

Open `ScreenScribble.xcodeproj` in Xcode and press `⌘R`, or build and test from the command line:

```bash
# Run unit tests
xcodebuild -project ScreenScribble.xcodeproj -scheme ScreenScribble -destination 'platform=macOS' test

# Build Release app
xcodebuild -project ScreenScribble.xcodeproj -scheme ScreenScribble -configuration Release -destination 'platform=macOS' build
```

## Releases (GitHub Actions on macOS 27)

ScreenScribble includes automated **macOS 27 (`xcode-27`)** CI and Release workflows:

- **CI (`.github/workflows/ci.yml`):** Runs unit tests and verifies Release builds on every push and pull request.
- **Release (`.github/workflows/release.yml`):** Automatically runs tests, builds the macOS 27 `arm64` `.app`, packages `.dmg`, `.zip`, and SHA-256 checksums, tags `v<version>`, and publishes a GitHub Release whenever the version is bumped on `main` (or when a `v*.*.*` tag is pushed).

To publish a new release:

```bash
./scripts/bump-version.sh 1.1.0
git add VERSION ScreenScribble.xcodeproj/project.pbxproj
git commit -m "Bump version to v1.1.0"
git push origin main
```

Pre-release SemVer versions (such as `1.1.0-beta.1`) are automatically marked as pre-releases on GitHub.

## Architecture Highlights

- **Zero-Rasterization Focus Spotlight (`FocusSpotlightLayer`):** Surrounds a single pre-rendered `2R × 2R` anti-aliased cutout tile with 4 solid `CALayer` strips; cursor movement only updates 5 GPU layer frames.
- **Tight-Framed Immutable Strokes (`StrokeModel` + `AnnotationCanvasView`):** Committed strokes live in tight-bounded `CAShapeLayer`s and are never re-rasterized when drawing new strokes.
- **On-Demand Laser `CADisplayLink` (`LaserTrailLayer`):** Renders strictly within the trail's tight bounding rect and pauses immediately once faded.
- **Zero-Permission Global Hotkey (`HotkeyManager`):** Uses Carbon `RegisterEventHotKey` so `⌘⇧A` works system-wide with 0% idle CPU and no Accessibility prompt.

## License

MIT License — see [LICENSE](LICENSE) for details.
