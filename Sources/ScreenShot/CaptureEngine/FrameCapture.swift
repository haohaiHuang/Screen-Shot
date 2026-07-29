import CoreImage
import CoreMedia
import Foundation
import ScreenCaptureKit

/// M6：SCStream 帧流捕获，锁定目标窗口，产出 CGImage 流（像素空间，Retina 全分辨率）
@MainActor
final class FrameCapture: NSObject {
    /// AsyncStream continuation 的跨隔离传递盒。
    /// 写发生在 MainActor（start/stop），读只发生在串行 outputQueue，
    /// 且 start 完成后才可能有帧到达，无并发写竞争
    private final class ContinuationBox: @unchecked Sendable {
        var continuation: AsyncStream<CGImage>.Continuation?
    }

    private nonisolated let box = ContinuationBox()
    private var stream: SCStream?
    private let outputQueue = DispatchQueue(label: "screenshot.framecapture")
    private nonisolated static let ciContext = CIContext()

    /// 开始捕获；返回帧流（约 10fps）。stop() 后流结束
    func start(window: WindowInfo) async throws -> AsyncStream<CGImage> {
        let filter = SCContentFilter(desktopIndependentWindow: window.scWindow)
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        config.queueDepth = 4
        config.showsCursor = false

        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)

        let frames = AsyncStream<CGImage> { box.continuation = $0 }
        try await stream.startCapture()
        self.stream = stream
        return frames
    }

    func stop() async {
        if let stream {
            try? await stream.stopCapture()
        }
        stream = nil
        box.continuation?.finish()
        box.continuation = nil
    }
}

extension FrameCapture: SCStreamOutput {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let image = FrameCapture.ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        // 串行 outputQueue 直接 yield，保证帧序；经 Task 跳转 MainActor 可能乱序
        box.continuation?.yield(image)
    }
}
