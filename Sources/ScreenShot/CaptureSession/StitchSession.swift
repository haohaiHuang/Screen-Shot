import CaptureLifecycle
import CoreGraphics
import Foundation
import ImageExport
import ImageIO
import Stitching
import UniformTypeIdentifiers

/// M6：捕获会话状态机 — 帧流 → VisionStitcher → 实时预览与引擎状态
@MainActor
final class StitchSession: ObservableObject {
    @Published private(set) var state: CapturePhase = .starting
    /// 小尺寸预览图（捕获中实时刷新，结束后为全分辨率最终图）
    @Published private(set) var preview: CGImage?
    @Published private(set) var appendedCount = 0
    @Published private(set) var discardedCount = 0
    @Published private(set) var lowConfidenceCount = 0
    @Published private(set) var verificationFailedCount = 0
    @Published private(set) var insufficientOverlapCount = 0
    @Published private(set) var unexpectedMotionCount = 0
    @Published private(set) var unstableContentCount = 0
    @Published private(set) var consecutiveQualityFailureCount = 0
    @Published private(set) var qualityWarning: StitchQualityWarning?
    @Published private(set) var lastConfidence: Float?
    @Published private(set) var exportOperation = ExportOperationState()
    /// 截取前设置：首帧到达后暂存供用户框选固定区域，确认前的帧不进入拼接
    @Published private(set) var setupFrame: CGImage?
    @Published private(set) var isAwaitingSetup = true

    /// 引擎标识（未来若启用 Ollama 候选能力，可能变为「Vision + Ollama 增强」）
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
    private var lifecycle = CaptureLifecycle()
    private var frameSizeValidator = CaptureFrameSizeValidator()
    private var qualityTracker = StitchQualityTracker()
    /// 结束后缓存的全分辨率长图
    private var finalImage: CGImage?

    var totalHeight: Int { stitcher.usedHeight }
    var sourceWidth: Int { stitcher.sourceWidth }
    var canExport: Bool { state.canExport && finalImage != nil }
    var isSaving: Bool { exportOperation.isSaving }
    var exportMessage: String? { exportOperation.feedback?.message }
    var exportFeedbackIsFailure: Bool { exportOperation.feedback?.isFailure == true }
    var stateMessage: String? {
        switch state {
        case .failed(let failure):
            failure.message
        case .finished(.heightLimit):
            "已达到 40,000px 长图高度上限并自动结束，可导出当前结果。"
        default:
            nil
        }
    }

    /// 设置用户手动指定的固定栏边界（像素）。nil 表示清除，回退到自动检测。
    func setUserInsets(top: Int = 0, bottom: Int = 0, left: Int = 0, right: Int = 0) {
        if top > 0 || bottom > 0 || left > 0 || right > 0 {
            stitcher.userDefinedInsets = VisionStitcher.UserInsets(top: top, bottom: bottom, left: left, right: right)
        } else {
            stitcher.userDefinedInsets = nil
        }
    }

    /// 确认固定区域设置，开始正式拼接（insets 全 0 等价于跳过）
    func beginCapture(top: Int = 0, bottom: Int = 0, left: Int = 0, right: Int = 0,
                      includeFixedRegions: Bool = false) {
        guard isAwaitingSetup else { return }
        setUserInsets(top: top, bottom: bottom, left: left, right: right)
        stitcher.includeFixedRegions = includeFixedRegions
        isAwaitingSetup = false
        print("[V1T06-DIAG] beginCapture top=\(top) bottom=\(bottom) left=\(left) right=\(right) include=\(includeFixedRegions)")
    }

    /// 跳过设置，直接以自动检测开始拼接
    func skipSetup() {
        guard isAwaitingSetup else { return }
        isAwaitingSetup = false
    }

    init(window: WindowInfo) {
        self.window = window
    }

    func start() async {
        guard state == .starting else { return }
        do {
            let frames = try await capture.start(window: window)
            guard lifecycle.didStart() else {
                try? await capture.stop()
                return
            }
            state = lifecycle.phase

            for try await frame in frames {
                await ingest(frame)
            }
            if state == .capturing {
                await fail(.streamEnded)
            }
        } catch {
            guard state == .starting || state == .capturing else { return }
            let failure: CaptureFailure = state == .starting
                ? .start(error.localizedDescription)
                : .stream(error.localizedDescription)
            await fail(failure)
        }
    }

    /// 结束捕获并合成最终长图
    func finish(reason: CaptureCompletionReason = .user) async {
        guard lifecycle.beginFinishing() else { return }
        state = lifecycle.phase
        do {
            try await capture.stop()
        } catch {
            _ = lifecycle.fail(.stopping(error.localizedDescription))
            state = lifecycle.phase
            return
        }
        guard let image = stitcher.stitchedImage() else {
            _ = lifecycle.fail(.noFrames)
            state = lifecycle.phase
            return
        }
        print("[V1T06-DIAG] finish image=\(image.width)x\(image.height) insets=\(String(describing: stitcher.userDefinedInsets)) include=\(stitcher.includeFixedRegions)")
        finalImage = image
        preview = image
        _ = lifecycle.didFinish(reason: reason)
        state = lifecycle.phase
    }

    /// 离开捕获页时只停止并释放帧流，不生成可导出结果。
    func cancel() async {
        guard lifecycle.beginFinishing() else { return }
        state = lifecycle.phase
        do {
            try await capture.stop()
            _ = lifecycle.didFinish(reason: .cancelled)
        } catch {
            _ = lifecycle.fail(.stopping(error.localizedDescription))
        }
        state = lifecycle.phase
    }

    /// 保存最终长图（复用 M3 的 NSSavePanel + PNG 编码）
    func save() async {
        guard canExport, let image = finalImage, exportOperation.beginSaving() else { return }
        do {
            let name = "\(window.appName) \(window.title) 长图".trimmingCharacters(in: .whitespaces)
            if let url = try await WindowCapture.savePNG(image, suggestedName: name) {
                exportOperation.finishSaving(
                    .success(
                        fileName: url.lastPathComponent,
                        width: image.width,
                        height: image.height
                    )
                )
            } else {
                exportOperation.finishSaving(.cancelled)
            }
        } catch {
            exportOperation.finishSaving(.failure(error.localizedDescription))
        }
    }

    /// 将最终长图复制到系统剪贴板
    func copyToPasteboard() {
        guard canExport, !isSaving, let image = finalImage else { return }
        if ImageClipboard.copy(image) {
            exportOperation.recordCopy(.success(width: image.width, height: image.height))
        } else {
            exportOperation.recordCopy(.failure("系统剪贴板未接受图像"))
        }
    }

    private func ingest(_ frame: CapturedFrame) async {
        guard state == .capturing else { return }
        if let failure = frameSizeValidator.validate(
            width: frame.contentWidth,
            height: frame.contentHeight
        ) {
            await fail(failure)
            return
        }

        // 截取前设置阶段：暂存首帧供框选固定区域，确认前的帧不进入拼接
        if isAwaitingSetup {
            if setupFrame == nil {
                setupFrame = frame.image
            }
            return
        }

        do {
            let event = try stitcher.appendFrame(frame.image)
            debugDump(frame: frame.image, event: event)
            qualityTracker.record(event)
            consecutiveQualityFailureCount = qualityTracker.consecutiveFailureCount
            qualityWarning = qualityTracker.warning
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
            case .unexpectedMotion:
                unexpectedMotionCount += 1
            case .insufficientOverlap:
                insufficientOverlapCount += 1
            case .lowConfidence(_, let confidence):
                lowConfidenceCount += 1
                lastConfidence = confidence
            case .verificationFailed:
                verificationFailedCount += 1
            case .unstableContent:
                unstableContentCount += 1
            case .limitReached:
                await finish(reason: .heightLimit)
            }
        } catch {
            await fail(.stitching(error.localizedDescription))
        }
    }

    private func fail(_ failure: CaptureFailure) async {
        guard lifecycle.fail(failure) else { return }
        state = lifecycle.phase
        try? await capture.stop()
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
