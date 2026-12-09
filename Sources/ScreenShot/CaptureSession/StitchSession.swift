import CaptureLifecycle
import CoreGraphics
import Foundation
import ImageExport
import ImageIO
import Stitching
import UniformTypeIdentifiers

package enum CapturePresentationPhase: Equatable {
    case waitingForFirstFrame
    case selectingRegion
    case stitching
    case finishing
    case completed(CaptureCompletionReason)
    case failed
}

/// M6：捕获会话状态机 — 帧流 → VisionStitcher → 实时预览与引擎状态
@MainActor
package final class StitchSession: ObservableObject {
    @Published package private(set) var state: CapturePhase = .starting
    /// 小尺寸预览图（捕获中实时刷新，结束后为全分辨率最终图）
    @Published package private(set) var preview: CGImage?
    @Published package private(set) var appendedCount = 0
    @Published package private(set) var discardedCount = 0
    @Published private(set) var lowConfidenceCount = 0
    @Published package private(set) var verificationFailedCount = 0
    @Published private(set) var insufficientOverlapCount = 0
    @Published private(set) var unexpectedMotionCount = 0
    @Published private(set) var unstableContentCount = 0
    @Published private(set) var consecutiveQualityFailureCount = 0
    @Published private(set) var qualityWarning: StitchQualityWarning?
    @Published private(set) var lastConfidence: Float?
    @Published private(set) var exportOperation = ExportOperationState()
    /// 截取前设置：首帧到达后暂存供用户框选固定区域，确认前的帧不进入拼接
    @Published package private(set) var setupFrame: CGImage?
    @Published package private(set) var isAwaitingSetup = true

    /// 引擎标识（未来若启用 Ollama 候选能力，可能变为「Vision + Ollama 增强」）
    let engineName = "Vision 主引擎"

    let appName: String
    let windowTitle: String
    private let stitcher = VisionStitcher()
    private let capture: any CaptureFrameSource
    private var lifecycle = CaptureLifecycle()
    private var windowSizeValidator = CaptureFrameSizeValidator()
    private var bitmapSizeValidator = CaptureFrameSizeValidator()
    private var captureTask: Task<Void, Never>?

    private enum Ending: Equatable {
        case complete(CaptureCompletionReason)
        case failure(CaptureFailure)
    }

    private var ending: Ending?
    private var qualityTracker = StitchQualityTracker()
    /// 结束后缓存的全分辨率长图
    private var finalImage: CGImage?
    package private(set) var tailIncomplete = false

    package var totalHeight: Int { finalImage?.height ?? stitcher.usedHeight }
    package var presentationPhase: CapturePresentationPhase {
        switch state {
        case .starting, .capturing:
            if isAwaitingSetup {
                return setupFrame == nil ? .waitingForFirstFrame : .selectingRegion
            }
            return preview == nil ? .waitingForFirstFrame : .stitching
        case .finishing:
            return .finishing
        case .finished(let reason):
            return .completed(reason)
        case .failed:
            return .failed
        }
    }
    var maximumHeight: Int { stitcher.maxTotalHeight }
    var sourceWidth: Int { stitcher.sourceWidth }
    package var canExport: Bool { state.canExport && finalImage != nil }
    var isSaving: Bool { exportOperation.isSaving }

    /// 设置用户手动指定的固定栏边界（像素）。nil 表示清除，回退到自动检测。
    func setUserInsets(top: Int = 0, bottom: Int = 0, left: Int = 0, right: Int = 0) {
        if top > 0 || bottom > 0 || left > 0 || right > 0 {
            stitcher.userDefinedInsets = VisionStitcher.UserInsets(top: top, bottom: bottom, left: left, right: right)
        } else {
            stitcher.userDefinedInsets = nil
        }
    }

    /// 确认固定区域设置，开始正式拼接（insets 全 0 等价于跳过）
    package func beginCapture(
        top: Int = 0, bottom: Int = 0, left: Int = 0, right: Int = 0,
        includeFixedRegions: Bool = false
    ) {
        guard isAwaitingSetup, state == .starting || state == .capturing else { return }
        setUserInsets(top: top, bottom: bottom, left: left, right: right)
        stitcher.includeFixedRegions = includeFixedRegions
        let firstFrame = setupFrame
        setupFrame = nil
        isAwaitingSetup = false
        if let firstFrame {
            append(firstFrame)
        }
    }

    /// 跳过设置，直接以自动检测开始拼接
    package func skipSetup() {
        beginCapture()
    }

    convenience init(window: WindowInfo) {
        self.init(appName: window.appName, windowTitle: window.title, capture: FrameCapture(window: window))
    }

    package init(appName: String, windowTitle: String, capture: any CaptureFrameSource, maxTotalHeight: Int = 40_000) {
        self.appName = appName
        self.windowTitle = windowTitle
        self.capture = capture
        // 依照源像素裁掉静态侧栏，并在底部留出安全区。
        stitcher.cropsStaticSides = true
        stitcher.preservesStaticSides = true
        stitcher.staticSideContentPadding = 24
        stitcher.bottomSafetyInset = 72
        stitcher.maxTotalHeight = maxTotalHeight
    }

    package func start() async {
        guard state == .starting, captureTask == nil else { return }
        let task = Task { await runCapture() }
        captureTask = task
        await task.value
        captureTask = nil
    }

    /// 封闭生产端后，由同一个消费任务排空缓冲区、停止捕获并生成结果。
    package func finish() async {
        guard state.canFinish, !isAwaitingSetup else { return }
        requestEnd(.complete(.user))
        await captureTask?.value
    }

    /// 取消会跳过缓冲帧和合成，等待启动与停止顺序完成。
    package func cancel() async {
        if state == .starting || state == .capturing {
            requestEnd(.complete(.cancelled))
            if captureTask == nil {
                complete(.cancelled)
            }
        }
        await captureTask?.value
    }

    private func runCapture() async {
        if ending == nil {
            do {
                let frames = try await capture.start()
                if lifecycle.didStart() {
                    state = lifecycle.phase
                    for try await frame in frames {
                        guard ending == nil || ending == .complete(.user) else { break }
                        ingest(frame)
                        guard ending == nil || ending == .complete(.user) else { break }
                    }
                }
            } catch {
                let detail = error.localizedDescription
                requestEnd(.failure(state == .starting ? .start(detail) : .stream(detail)))
            }
        }
        if ending == nil {
            requestEnd(.failure(.streamEnded))
        }
        guard let ending else { return }

        do {
            try await capture.stop()
        } catch {
            // 已有捕获错误时，保留触发停止的原始错误。
            if case .complete = ending {
                fail(.stopping(error.localizedDescription))
                return
            }
        }
        switch ending {
        case .complete(let reason):
            complete(reason)
        case .failure(let failure):
            fail(failure)
        }
    }

    private func requestEnd(_ requestedEnding: Ending) {
        // 主动结束期间消费的尾帧仍可报告真实失败或高度上限。
        if ending == .complete(.user) {
            ending = requestedEnding
            return
        }
        guard lifecycle.beginFinishing() else { return }
        ending = requestedEnding
        capture.closeFrames()
        setupFrame = nil
        isAwaitingSetup = false
        state = lifecycle.phase
    }

    private func complete(_ reason: CaptureCompletionReason) {
        if reason != .cancelled {
            guard let (image, tailIncomplete) = stitcher.stitchedResult() else {
                fail(stitcher.usedHeight > 0 ? .stitching("无法生成最终长图") : .noFrames)
                return
            }
            self.tailIncomplete = tailIncomplete
            finalImage = image
            preview = image
        }
        let completionReason: CaptureCompletionReason =
            finalImage?.height == stitcher.maxTotalHeight ? .heightLimit : reason
        _ = lifecycle.didFinish(reason: completionReason)
        state = lifecycle.phase
    }

    private func fail(_ failure: CaptureFailure) {
        guard lifecycle.fail(failure) else { return }
        preview = nil
        state = lifecycle.phase
    }

    /// 保存最终长图（复用 M3 的 NSSavePanel + PNG 编码）
    func save() async {
        guard canExport, let image = finalImage, exportOperation.beginSaving() else { return }
        do {
            let name = "\(appName) \(windowTitle) 长图".trimmingCharacters(in: .whitespaces)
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

    private func ingest(_ frame: CapturedFrame) {
        if let width = frame.contentWidth, let height = frame.contentHeight,
            let failure = windowSizeValidator.validate(width: width, height: height)
        {
            requestEnd(.failure(failure))
            return
        }
        if bitmapSizeValidator.validate(width: frame.image.width, height: frame.image.height) != nil {
            requestEnd(.failure(.bitmapSizeChanged))
            return
        }

        // 框选设置始终以用户看见的第一张有效帧为准。
        if isAwaitingSetup {
            if setupFrame == nil {
                setupFrame = frame.image
            }
            return
        }
        append(frame.image)
    }

    private func append(_ image: CGImage) {
        do {
            let event = try stitcher.appendFrame(image)
            debugDump(frame: image, event: event)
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
                if stitcher.isAtHeightLimit {
                    requestEnd(.complete(.heightLimit))
                }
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
                requestEnd(.complete(.heightLimit))
            }
        } catch StitchError.firstFrameExceedsHeightLimit(let limit) {
            requestEnd(.failure(.firstFrameExceedsHeightLimit(limit: limit)))
        } catch {
            requestEnd(.failure(.stitching(error.localizedDescription)))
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
