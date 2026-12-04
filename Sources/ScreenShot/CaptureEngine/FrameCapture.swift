import CoreImage
import CoreMedia
import Foundation
import ScreenCaptureKit

package struct CapturedFrame: @unchecked Sendable {
    package let image: CGImage
    /// 每帧报告的窗口点尺寸。附件缺失时为 nil，输出位图另以像素计量。
    package let contentWidth: Int?
    package let contentHeight: Int?

    package init(image: CGImage, contentWidth: Int? = nil, contentHeight: Int? = nil) {
        self.image = image
        self.contentWidth = contentWidth
        self.contentHeight = contentHeight
    }
}

@MainActor
package protocol CaptureFrameSource {
    func start() async throws -> FrameCapture.FrameStream
    func closeFrames()
    func stop() async throws
}

/// M6：SCStream 帧流捕获，锁定目标窗口，产出 CGImage 流（像素空间，Retina 全分辨率）
@MainActor
package final class FrameCapture: NSObject, CaptureFrameSource {
    package typealias FrameStream = AsyncThrowingStream<CapturedFrame, any Error>

    private nonisolated let frames = FrameCapture.makeFrameStream()
    private var hasStarted = false
    private var stream: SCStream?
    private let outputQueue = DispatchQueue(label: "screenshot.framecapture")
    private nonisolated static let ciContext = CIContext()
    private let window: WindowInfo

    init(window: WindowInfo) {
        self.window = window
    }

    package nonisolated static func makeFrameStream() -> (stream: FrameStream, continuation: FrameStream.Continuation) {
        FrameStream.makeStream(bufferingPolicy: .bufferingNewest(2))
    }

    /// 从 ScreenCaptureKit 启动采集，向会话提供有界帧流。
    package func start() async throws -> FrameStream {
        guard !hasStarted else {
            throw CocoaError(.featureUnsupported)
        }
        hasStarted = true
        let filter = SCContentFilter(desktopIndependentWindow: window.scWindow)
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        config.queueDepth = 4
        config.showsCursor = false

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)
        try await stream.startCapture()
        self.stream = stream
        return frames.stream
    }

    /// 立即封闭生产端，保留缓冲区中的帧供正常结束时顺序消费。
    package func closeFrames() {
        frames.continuation.finish()
    }

    package func stop() async throws {
        guard let stream else { return }
        self.stream = nil
        try await stream.stopCapture()
    }
}

extension FrameCapture: SCStreamOutput {
    package nonisolated func stream(
        _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType
    ) {
        guard type == .screen, let frame = Self.decode(sampleBuffer) else { return }
        // 串行 outputQueue 直接 yield，保证帧序；经 Task 跳转 MainActor 可能乱序
        frames.continuation.yield(frame)
    }

    package nonisolated static func decode(_ sampleBuffer: CMSampleBuffer) -> CapturedFrame? {
        guard sampleBuffer.isValid,
            CMSampleBufferDataIsReady(sampleBuffer),
            let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer,
                createIfNecessary: false
            ) as? [[SCStreamFrameInfo: Any]],
            let attachments = attachmentsArray.first,
            let statusRawValue = attachments[.status] as? Int,
            let status = SCFrameStatus(rawValue: statusRawValue),
            status == .complete || status == .started,
            let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return nil }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let image = FrameCapture.ciContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        // 输出位图在窗口 resize 时可能保持原尺寸，screenRect 则使用实际屏幕点。
        // 附件缺失意味着本帧的窗口尺寸未知。
        guard let dictionary = attachments[.screenRect] as? NSDictionary,
            let rect = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
            let width = Int(exactly: rect.width.rounded()),
            let height = Int(exactly: rect.height.rounded()),
            width > 0, height > 0
        else { return CapturedFrame(image: image) }
        return CapturedFrame(image: image, contentWidth: width, contentHeight: height)
    }
}

extension FrameCapture: SCStreamDelegate {
    package nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        frames.continuation.finish(throwing: error)
    }
}
