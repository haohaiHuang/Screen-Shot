import CoreGraphics
import Foundation
import ImageExport
import ImageIO
import Stitching
import UniformTypeIdentifiers

/// M6：捕获会话状态机 — 帧流 → VisionStitcher → 实时预览与引擎状态
@MainActor
final class StitchSession: ObservableObject {
    enum State: Equatable {
        case capturing
        case finished
        case failed(String)
    }

    @Published private(set) var state: State = .capturing
    /// 小尺寸预览图（捕获中实时刷新，结束后为全分辨率最终图）
    @Published private(set) var preview: CGImage?
    @Published private(set) var appendedCount = 0
    @Published private(set) var discardedCount = 0
    @Published private(set) var lowConfidenceCount = 0
    @Published private(set) var verificationFailedCount = 0
    @Published private(set) var lastConfidence: Float?
    @Published private(set) var exportMessage: String?

    /// 引擎标识（M5 后可能变为「Vision + Ollama 增强」）
    let engineName = "Vision 主引擎"

    let window: WindowInfo
    private let stitcher: VisionStitcher = {
        let stitcher = VisionStitcher()
        // 浏览器侧栏/窗口边框不会随页面滚动；静态底栏上方还可能有链接预览、悬浮按钮
        // 或渐变层。中间区域单独拼接，最终恢复完整窗口宽度且侧栏只保留一次；
        // 在实测底栏之上额外留出安全区。
        stitcher.cropsStaticSides = true
        stitcher.preservesStaticSides = true
        stitcher.staticSideContentPadding = 24
        stitcher.bottomSafetyInset = 72
        return stitcher
    }()
    private let capture = FrameCapture()
    /// 结束后缓存的全分辨率长图
    private var finalImage: CGImage?

    var totalHeight: Int { stitcher.usedHeight }

    init(window: WindowInfo) {
        self.window = window
    }

    func start() async {
        do {
            let frames = try await capture.start(window: window)
            for await frame in frames {
                ingest(frame)
            }
        } catch {
            state = .failed("捕获启动失败：\(error.localizedDescription)。请确认屏幕录制权限仍有效。")
        }
    }

    /// 结束捕获并合成最终长图
    func finish() async {
        guard state == .capturing else { return }
        await capture.stop()
        finalImage = stitcher.stitchedImage()
        preview = finalImage ?? preview
        state = .finished
    }

    /// 保存最终长图（复用 M3 的 NSSavePanel + PNG 编码）
    func save() async {
        guard let image = finalImage else { return }
        do {
            let name = "\(window.appName) \(window.title) 长图".trimmingCharacters(in: .whitespaces)
            if let url = try await WindowCapture.savePNG(image, suggestedName: name) {
                exportMessage = "已保存：\(url.lastPathComponent)（\(image.width)×\(image.height)px）"
            }
        } catch {
            exportMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    /// 将最终长图复制到系统剪贴板
    func copyToPasteboard() {
        guard let image = finalImage else { return }
        if ImageClipboard.copy(image) {
            exportMessage = "已复制到剪贴板（\(image.width)×\(image.height)px）"
        } else {
            exportMessage = "复制失败：系统剪贴板未接受图像"
        }
    }

    private func ingest(_ frame: CGImage) {
        guard state == .capturing else { return }
        do {
            let event = try stitcher.appendFrame(frame)
            debugDump(frame: frame, event: event)
            switch event {
            case .firstFrame:
                preview = stitcher.previewImage()
            case .appended(_, let confidence):
                appendedCount += 1
                lastConfidence = confidence
                // 预览画布很小，随帧刷新开销可忽略
                preview = stitcher.previewImage()
            case .discarded:
                discardedCount += 1
            case .lowConfidence(_, let confidence):
                lowConfidenceCount += 1
                lastConfidence = confidence
            case .verificationFailed:
                verificationFailedCount += 1
            case .limitReached:
                Task { await finish() }
            }
        } catch {
            state = .failed("拼接失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 调试转储（SCREENSHOT_DEBUG_DUMP=1 时启用）

    /// 调试：把每帧与每次判定落盘，用于离线分析拼接问题
    private let debugDumpDir: URL? = {
        guard ProcessInfo.processInfo.environment["SCREENSHOT_DEBUG_DUMP"] == "1" else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "HHmmss"
        let dir = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ScreenShot-Debug-\(formatter.string(from: Date()))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private var debugFrameIndex = 0

    private func debugDump(frame: CGImage, event: StitchEvent) {
        guard let dir = debugDumpDir else { return }
        let index = debugFrameIndex
        debugFrameIndex += 1
        let url = dir.appendingPathComponent(String(format: "frame-%04d.png", index))
        if let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(destination, frame, nil)
            CGImageDestinationFinalize(destination)
        }
        let line = "\(index)\t\(event)\t\(frame.width)x\(frame.height)\n"
        let logURL = dir.appendingPathComponent("log.txt")
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: logURL)
        }
    }
}
