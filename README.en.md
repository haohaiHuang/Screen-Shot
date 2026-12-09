# Screen-Shot

English · [中文](README.md)

Screen-Shot is a native macOS app for long screenshots. Scroll an app window by hand and preview the stitched image as you go. Save the result at full Retina resolution as a PNG or copy it to the clipboard.

## Requirements

- An Apple silicon Mac running macOS 26 or later.
- Screen Recording permission for capture.

## Install

### Public release · v1.0.0

Download and open the DMG, then drag Screen-Shot into Applications. [Download DMG](https://github.com/haohaiHuang/Screen-Shot/releases/download/v1.0.0/Screen-Shot.dmg) · [Release notes and checksum](https://github.com/haohaiHuang/Screen-Shot/releases/tag/v1.0.0)

The public release and local builds are ad hoc signed. If macOS blocks the first launch, verify the download source, then choose **Open Anyway** in **System Settings → Privacy & Security**. [Apple’s instructions](https://support.apple.com/en-us/102445)

### Latest interface · v1.0.1 release candidate

Building from `main` requires Apple Swift 6.2 or later. The Xcode Command Line Tools are sufficient.

```bash
git clone https://github.com/haohaiHuang/Screen-Shot.git
cd Screen-Shot
./scripts/package-app.sh
open .build/app/Screen-Shot-1.0.1.dmg
```

Drag Screen-Shot from the DMG into Applications. The checksum file is next to the DMG in `.build/app/`.

## Usage

The diagram follows the v1.0.1 candidate. The app uses Chinese labels. In v1.0.0, the window picker button reads **开始截屏** (Start capture).

```mermaid
flowchart TD
    A["On first use, click 请求权限 (Request permission)<br/>Grant Screen Recording permission in macOS"] --> B["Select a window → 设置固定区域 (Set fixed regions)"]
    B --> C{"Mark fixed bars or sidebars by hand?"}
    C -->|Yes| D["Drag the edges around the scrolling area<br/>Optionally keep fixed regions once → 开始拼接 (Start stitching)"]
    C -->|Auto-detect| E["跳过设置 (Skip setup)"]
    D --> F["Scroll down slowly in the target window<br/>Watch the live preview"]
    E --> F
    F --> G["结束截屏 (End capture)"]
    G --> H["保存 PNG… (Save PNG…)"]
    G --> I["复制到剪贴板 (Copy to clipboard)"]
```

If the window list stays empty after you grant permission, click **重新检查状态** (Recheck status). If the list still doesn’t appear, click **退出并重新打开** (Quit and reopen).

## Limits

| Area | Behavior |
| --- | --- |
| Capture scope | Capture one visible window at a time, at least 200 × 150 pt, including iPhone Mirroring windows. If the window closes or changes size during capture, select a window again. |
| Scrolling and height | Scroll down by hand. The final image is capped at 40,000 px. |
| Moving content | The app can mask areas with video, GIFs, or animation. Large changes or fast scrolling can interrupt stitching. Try slowing down or pausing animations. |
| Page bottom | The app restores only continuous content it can verify. Large areas of solid color or floating elements can leave the bottom incomplete. |
| Quality warnings | A warning that persists at the end of capture means the result may be incomplete. |

[Architecture and development checks](docs/ARCHITECTURE.md) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
