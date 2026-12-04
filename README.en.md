# Screen-Shot

> English · [中文](README.md)

A native macOS 26+ tool for capturing long screenshots (scrolling captures). Pick
any visible app window, scroll its content manually, and the app captures the frame
stream via ScreenCaptureKit and stitches the frames into one long image in real time
using Vision-based registration.

The current public release is [v1.0.0](https://github.com/haohaiHuang/Screen-Shot/releases/tag/v1.0.0) (MIT licensed).
Features include window selection, Retina capture, live stitching preview, PNG export and clipboard copy, permission
recovery, stitch-quality warnings, export state handling with error recovery, dynamic
region masking (video/GIF/animation), iPhone Mirroring window compatibility,
automatic bottom-content recovery, and manual fixed-region selection (title bar /
bottom bar / sidebars) before capture. Ollama remains a future candidate capability,
not yet integrated.

## Requirements

- macOS 26+
- Apple Swift 6.2+ (Command Line Tools is enough)
- Screen Recording permission

Full Xcode is not required for the current SwiftPM workflow. The project uses a
framework-free assertion runner because only Command Line Tools are installed, so
neither XCTest nor swift-testing modules are available.

## Install the v1.0.1 Release Candidate

The `main` branch contains the 1.0.1 (10) candidate source for Apple Silicon Macs
running macOS 26 or later. The packaging command below puts the DMG and its checksum
file in `.build/app/`. Run this command from that directory to verify the DMG.

```bash
shasum -a 256 -c Screen-Shot-1.0.1.dmg.sha256
```

Once the checksum passes, open the DMG and drag Screen-Shot into Applications. The
local candidate is ad-hoc signed and passed `codesign --verify --deep --strict`.
Developer ID signing, notarization, and installation with default Gatekeeper settings
on a clean Mac are tracked under V1-T04.

## Build & Run

```bash
./init.sh
swift run ScreenShot
```

`./init.sh` builds the app with Apple Swift and runs the four test suites.
Launch the app with `swift run ScreenShot`.

For development, run `npm run check` with Node.js 22 or later. GitHub Actions uses
the same command to validate task metadata, documentation links, Swift formatting,
Swift 6 language mode, and SwiftUI design tokens before building and testing the app.
The first check downloads SwiftSyntax. The npm scripts use Node's built-in modules,
so `npm install` is unnecessary. Run `npm run format` to apply Swift formatting.
Before releasing, run `npm run check:packaging` to test artifact rollback under injected failures.

Build a Release `.app` with a stable app identity:

```bash
./scripts/package-app.sh
open .build/app/Screen-Shot.app
```

The standard artifact is `.build/app/Screen-Shot.app` — display name `Screen-Shot`,
bundle ID `com.huanghaohai.screenshot`. Local builds use ad-hoc signing; Developer ID
signing and notarization (V1-T04) are deferred to the distribution phase.

On first capture, macOS asks for Screen Recording permission. After granting it, click
"Re-check status" to try restoring the window list directly; if the system still has
not activated the current process, click "Quit and reopen".

## Usage

1. Launch the app and refresh the window list.
2. Select a target window and click "Start capture".
3. Optionally, to manually specify fixed regions (title bar / bottom bar / sidebars
   that do not move with the content), drag the four edge lines on the shown first
   frame, and choose whether the final long image should include the fixed regions;
   otherwise click "Skip setup" to use automatic detection.
4. Scroll the target window manually; the app shows the live long-image preview and
   stitching statistics.
5. Click "End capture".
6. Click "Copy to clipboard" to paste elsewhere, or "Save PNG…" to choose an output
   location.

If several consecutive frames cannot be stitched reliably, the app suggests slowing
down; for pages with video, GIFs, or animation, pause them first. Unrecovered quality
warnings persist on the finish screen, hinting the result may be incomplete.

The save panel will not be triggered twice while open; cancelling a save shows no
failure and does not overwrite the previous success message. After a failed save or
copy you can retry directly; a success message shows the file name and the final
image's pixel dimensions.

Scrolling content is stitched separately from fixed sidebars; on finish the full
window width is restored — the top window bar and left/right fixed bars appear once,
with background extended below; fixed bottom layers are excluded so browser link
previews, floating buttons, or window corner radii do not repeat at every seam. For
pages where a fixed top, sidebars, or a dense dotted background locks full-window
registration at zero displacement, the engine falls back to a two-level displacement
check using moving pixels.

## Debugging & Frame Replay

Enable per-frame dump:

```bash
SCREENSHOT_DEBUG_DUMP=1 swift run ScreenShot
```

The app creates `ScreenShot-Debug-HHmmss/` on the Desktop containing per-frame PNGs
and a `log.txt`. These directories are not part of the source tree and can be deleted
after diagnosis.

Replay one real capture:

```bash
STITCH_REPLAY_DIR="$HOME/Desktop/ScreenShot-Debug-HHmmss" \
STITCH_REPLAY_OUTPUT="/tmp/ScreenShot-Replay.png" \
swift run StitchingTests
```

Without `STITCH_REPLAY_OUTPUT`, the output defaults to `/tmp/ScreenShot-Replay.png`.

## Project Structure

```text
Sources/ScreenShot/
├── WindowPicker/       window enumeration, thumbnails, selection UI
├── Capture/            single-window static capture and PNG export
├── CaptureEngine/      SCStream real-time frame stream
└── CaptureSession/     capture state machine and live preview
Sources/ImageExport/        save/clipboard export operation state
Sources/CapturePermission/  screen recording permission state and error classification
Sources/Stitching/          Vision registration and incremental long-image canvas
Tests/CapturePermissionTests/  permission state and recheck-coordination tests
Tests/ExportTests/           export state and clipboard write-read-back tests
Tests/StitchingTests/        synthetic sequence tests and optional real-frame replay
```

## Documentation

- [Project plan](docs/PLAN.md): product scope, tech choices, roadmap (Chinese)
- [M9 wrap-up tasks](docs/M9_TASKS.md): v0.8.0 productization order and acceptance (Chinese)
- [v1.0 capability plan](docs/V1_PLAN.md): clean branch, task renumbering, candidate boundaries (Chinese)
- [Architecture](docs/ARCHITECTURE.md): data flow, stitching algorithm, constraints (Chinese)
- [UI consistency plan](docs/UI_IMPROVEMENT_PLAN.md) (Chinese)
- [Changelog](CHANGELOG.md) (Chinese)

## Known Limitations

- Manual downward scrolling only.
- Long-image height is capped at 40,000 px.
- Stable bottom content inside the 72 px safety margin is recovered automatically at
  the end of capture (V1-T02); if floating elements are present the recovery is
  skipped and the very bottom of the page may still be missing ~72 px.
- The app automatically detects and masks regions with video, GIFs, or animation.
  Vision estimates displacement from the original frames, and overlap verification
  skips masked tiles in current-frame coordinates. Large dynamic regions may trigger
  a prompt to slow down.
- Extremely low-texture pages (uniform background) may have bottom content
  over-cropped (V1-T03 partial).

## License

[MIT](LICENSE) © 2026 HHHBeWater
