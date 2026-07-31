import CoreImage
import CoreMedia
import Foundation
import ScreenCaptureKit

struct CapturedFrame: @unchecked Sendable {
    let image: CGImage
    /// ScreenCaptureKit 每帧报告的实际窗口内容尺寸；不同于启动时固定的输出画布尺寸。
    let contentWidth: Int
    let contentHeight: Int
}

/// M6：SCStream 帧流捕获，锁定目标窗口，产出 CGImage 流（像素空间，Retina 全分辨率）
@MainActor
final class FrameCapture: NSObject {
    typealias FrameStream = AsyncThrowingStream<CapturedFrame, any Error>

    /// continuation 会被 MainActor、SCStream delegate 和输出队列共同访问。
    private final class ContinuationBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: FrameStream.Continuation?

        func install(_ continuation: FrameStream.Continuation) {
            lock.lock()
            self.continuation = continuation
            lock.unlock()
        }

        func yield(_ frame: CapturedFrame) {
            lock.lock()
            let continuation = self.continuation
            lock.unlock()
            continuation?.yield(frame)
        }

        func finish(throwing error: (any Error)? = nil) {
            lock.lock()
            let continuation = self.continuation
            self.continuation = nil
            lock.unlock()
            if let error {
                continuation?.finish(throwing: error)
            } else {
                continuation?.finish()
            }
        }
    }

    private nonisolated let box = ContinuationBox()
    private var stream: SCStream?
    private let outputQueue = DispatchQueue(label: "screenshot.framecapture")
    private nonisolated static let ciContext = CIContext()

    /// 开始捕获；返回帧流（约 10fps）。只保留最新两帧，处理短暂落后时不无限积压。
    func start(window: WindowInfo) async throws -> FrameStream {
        guard stream == nil else {
            throw CocoaError(.featureUnsupported)
        }
        let filter = SCContentFilter(desktopIndependentWindow: window.scWindow)
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.minimumFrameInterval = CMTime(value: 1, timescale: 10)
        config.queueDepth = 4
        config.showsCursor = false

        let frames = FrameStream(bufferingPolicy: .bufferingNewest(2)) {
            self.box.install($0)
        }
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)

        self.stream = stream
        do {
            try await stream.startCapture()
            return frames
        } catch {
            if self.stream === stream {
                self.stream = nil
            }
            box.finish(throwing: error)
            throw error
        }
    }

    func stop() async throws {
        guard let stream else {
            box.finish()
            return
        }
        self.stream = nil
        do {
            try await stream.stopCapture()
            box.finish()
        } catch {
            box.finish(throwing: error)
            throw error
        }
    }
}

extension FrameCapture: SCStreamOutput {
    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer,
                createIfNecessary: false
              ) as? [[SCStreamFrameInfo: Any]],
              let attachments = attachmentsArray.first,
              let statusRawValue = attachments[.status] as? Int,
              SCFrameStatus(rawValue: statusRawValue) == .complete,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let image = FrameCapture.ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
        let contentSize: (width: Int, height: Int)
        if let contentRectDictionary = attachments[.contentRect] as? NSDictionary,
           let contentRect = CGRect(
            dictionaryRepresentation: contentRectDictionary as CFDictionary
           )
        {
            contentSize = (
                width: Int(contentRect.width.rounded()),
                height: Int(contentRect.height.rounded())
            )
        } else {
            contentSize = (width: image.width, height: image.height)
        }

        // 串行 outputQueue 直接 yield，保证帧序；经 Task 跳转 MainActor 可能乱序
        box.yield(
            CapturedFrame(
                image: image,
                contentWidth: contentSize.width,
                contentHeight: contentSize.height
            )
        )
    }
}

extension FrameCapture: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        box.finish(throwing: error)
    }
}
