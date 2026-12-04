import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 只有暂存的 PNG 完整可解码时，才更新目标文件。
public enum PNGExport {
    public static func write(_ image: CGImage, to url: URL) throws {
        try write(image, to: url, encode: encodePNG)
    }

    package static func write(
        _ image: CGImage,
        to url: URL,
        encode: (CGImage, URL) throws -> Void
    ) throws {
        guard url.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }

        let fileManager = FileManager.default
        let stagingDirectory = url.deletingLastPathComponent()
            .appendingPathComponent(".ScreenShot-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(
            at: stagingDirectory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? fileManager.removeItem(at: stagingDirectory) }

        let stagedPNG = stagingDirectory.appendingPathComponent("export.png")
        try encode(image, stagedPNG)
        try validatePNG(at: stagedPNG, matching: image)

        // 同卷 rename 原子提交，新建和覆盖共用同一条路径。
        try stagedPNG.withUnsafeFileSystemRepresentation { stagedPath in
            try url.withUnsafeFileSystemRepresentation { targetPath in
                guard let stagedPath, let targetPath else {
                    throw CocoaError(.fileWriteInvalidFileName)
                }
                guard Darwin.rename(stagedPath, targetPath) == 0 else {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSURLErrorKey: url])
                }
            }
        }
    }

    private static func encodePNG(_ image: CGImage, to url: URL) throws {
        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.png.identifier as CFString, 1, nil
            )
        else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    private static func validatePNG(at url: URL, matching image: CGImage) throws {
        // ImageIO 能解码缺少结尾的 PNG。额外检查长度为零的 IEND chunk 及其 CRC。
        let iend = Data([0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let end = try file.seekToEnd()
        guard end >= UInt64(iend.count) else { throw CocoaError(.fileReadCorruptFile) }
        try file.seek(toOffset: end - UInt64(iend.count))

        guard try file.read(upToCount: iend.count) == iend,
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            CGImageSourceGetType(source) as String? == UTType.png.identifier,
            CGImageSourceGetStatus(source) == .statusComplete,
            let decoded = CGImageSourceCreateImageAtIndex(source, 0, nil),
            decoded.width == image.width, decoded.height == image.height,
            decoded.dataProvider?.data != nil,
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else {
            throw CocoaError(.fileReadCorruptFile)
        }
    }
}
