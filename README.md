# Screen-Shot

中文 · [English](README.en.md)

Screen-Shot 是 macOS 原生长截图工具。手动滚动一个应用窗口，应用会实时拼接并预览长图，保留 Retina 分辨率，可保存为 PNG 或复制到剪贴板。

## 系统要求

- 搭载 Apple 芯片的 Mac，运行 macOS 26 或更新版本。
- 截图需要系统的屏幕录制权限。

## 安装

### 公开版 v1.0.0

下载并打开 DMG，将 Screen-Shot 拖入「应用程序」。[下载 DMG](https://github.com/haohaiHuang/Screen-Shot/releases/download/v1.0.0/Screen-Shot.dmg) · [发布说明与校验值](https://github.com/haohaiHuang/Screen-Shot/releases/tag/v1.0.0)

公开版和本地构建均采用 ad-hoc 签名。若 macOS 拦截首次启动，请确认下载来源，再前往「系统设置 → 隐私与安全性」选择「仍要打开」。[Apple 打开指引](https://support.apple.com/zh-cn/102445)

### 最新界面 · v1.0.1 候选版

从 `main` 构建需要 Apple Swift 6.2 或更新版本，安装 Xcode 命令行工具即可。

```bash
git clone https://github.com/haohaiHuang/Screen-Shot.git
cd Screen-Shot
./scripts/package-app.sh
open .build/app/Screen-Shot-1.0.1.dmg
```

将 DMG 中的 Screen-Shot 拖入「应用程序」。校验文件与 DMG 同在 `.build/app/`。

## 使用

下图对应 v1.0.1 候选版。v1.0.0 的选窗按钮为「开始截屏」。

```mermaid
flowchart TD
    A["首次使用点「请求权限」<br/>在系统中授予屏幕录制权限"] --> B["选择窗口 → 设置固定区域"]
    B --> C{"标题栏、底栏或侧栏需要手动框选？"}
    C -->|需要| D["拖动边界框出滚动区<br/>可勾选保留固定区域一次 → 开始拼接"]
    C -->|自动检测| E["跳过设置"]
    D --> F["在目标窗口缓慢向下滚动<br/>查看实时拼接预览"]
    E --> F
    F --> G["结束截屏"]
    G --> H["保存 PNG…"]
    G --> I["复制到剪贴板"]
```

授权后若窗口列表仍为空，点「重新检查状态」。如果仍未恢复，点「退出并重新打开」。

## 能力边界

| 场景 | 行为 |
| --- | --- |
| 捕获范围 | 每次捕获一个可见窗口，至少 200 × 150 pt，支持 iPhone 镜像窗口。捕获中若窗口关闭或改变尺寸，需重新选窗。 |
| 滚动与长度 | 仅支持手动向下滚动，长图最高 40,000 px。 |
| 动态内容 | 局部视频、GIF 和动画可自动遮罩。大面积变化或滚动过快可能使拼接暂停，可放慢滚动或暂停动画。 |
| 页面末尾 | 只补回可核验的连续内容。大片纯色区域或浮动元素可能导致末尾缺失。 |
| 质量告警 | 若结束时告警仍在，结果可能不完整。 |

[架构与开发验证](docs/ARCHITECTURE.md) · [版本记录](CHANGELOG.md) · [MIT 许可证](LICENSE)
