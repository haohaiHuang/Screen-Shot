import CoreGraphics

/// 持续动态区域（视频/GIF/窗口动画）检测器。
///
/// 帧被划分为 tileSize 见方的图块。每一对可按 dy 对齐的相邻帧在重叠区
/// （previous 行 [dy, H) 与 current 行 [0, H-dy)，两者是同一页面内容）逐图块
/// 比较平均像素差：持续超过阈值的图块判定为动态并冻结；观测到一次静止立即清零
/// 连续计数。因此冻结集合只反映「当前仍在动」的图块——视频随页面滚走后，原位置
/// 图块在下一次观测自动解冻。
///
/// 用途：重叠校验前排除冻结图块（动态像素对齐后必然不一致，不遮蔽会反复误判
/// 丢帧）；冻结占比过高时由 VisionStitcher 转为 .unstableContent 等待画面稳定。
/// 注意：冻结图块不用于遮蔽 Vision 配准输入——冻结集合以 current 帧坐标记录，
/// previous 帧中的动态区域有 dy 行偏移，同坐标遮蔽会误毁静态配准证据
/// （实测 dy 由 150 劣化为 288）。
public struct DynamicRegionTracker: Sendable {
    public let tileSize: Int
    /// 连续多少次观测为动态后冻结（冷启动期允许少量校验失败换取检测置信）
    public let freezeThreshold: Int
    public let columns: Int
    public let rows: Int
    public private(set) var frozenTiles: Set<Int> = []
    private var consecutiveDynamic: [Int]

    public init(width: Int, height: Int, tileSize: Int = 32, freezeThreshold: Int = 2) {
        precondition(width > 0 && height > 0 && tileSize > 0 && freezeThreshold > 0)
        self.tileSize = tileSize
        self.freezeThreshold = freezeThreshold
        self.columns = (width + tileSize - 1) / tileSize
        self.rows = (height + tileSize - 1) / tileSize
        self.consecutiveDynamic = [Int](repeating: 0, count: columns * rows)
    }

    /// 冻结图块占整帧比例；接近 1 表示整帧都在动（如镜像视频流），无法可靠配准
    public var frozenFraction: Double {
        Double(frozenTiles.count) / Double(columns * rows)
    }

    public func isFrozen(x: Int, y: Int) -> Bool {
        let column = x / tileSize
        let row = y / tileSize
        guard column >= 0, column < columns, row >= 0, row < rows else { return false }
        return frozenTiles.contains(row * columns + column)
    }

    /// 记录一对已按 dy 对齐的帧的重叠区比较。current 底部 dy 行是新内容、
    /// 无对齐参照，对应图块本轮不观测（既不计数也不清零）。
    public mutating func recordAlignedOverlap(
        previous: CGImage,
        current: CGImage,
        dy: Int,
        tolerance: Double = 20
    ) {
        guard dy > 0, dy < previous.height,
            previous.width == current.width, previous.height == current.height,
            let previousData = TranslationMeasurer.tightPixels(previous),
            let currentData = TranslationMeasurer.tightPixels(current)
        else { return }
        let width = previous.width
        let overlapHeight = previous.height - dy
        let bpr = width * 4

        previousData.withUnsafeBytes { previousBuffer in
            currentData.withUnsafeBytes { currentBuffer in
                guard let previousBytes = previousBuffer.bindMemory(to: UInt8.self).baseAddress,
                    let currentBytes = currentBuffer.bindMemory(to: UInt8.self).baseAddress
                else { return }
                for tileRow in 0..<rows {
                    let y0 = tileRow * tileSize
                    let y1 = min(y0 + tileSize, overlapHeight)
                    guard y0 < y1 else { continue }  // 整图块都在新内容区，本轮不观测
                    for tileColumn in 0..<columns {
                        let x0 = tileColumn * tileSize
                        let x1 = min(x0 + tileSize, width)
                        var total = 0.0
                        var count = 0
                        // 隔行隔列抽样，控制每帧开销
                        for y in stride(from: y0, to: y1, by: 2) {
                            let currentRow = y * bpr
                            let previousRow = (y + dy) * bpr
                            for x in stride(from: x0, to: x1, by: 2) {
                                let currentIndex = currentRow + x * 4
                                let previousIndex = previousRow + x * 4
                                for channel in 0..<3 {
                                    total += abs(
                                        Double(previousBytes[previousIndex + channel])
                                            - Double(currentBytes[currentIndex + channel])
                                    )
                                    count += 1
                                }
                            }
                        }
                        guard count > 0 else { continue }
                        let index = tileRow * columns + tileColumn
                        if total / Double(count) > tolerance {
                            consecutiveDynamic[index] += 1
                            if consecutiveDynamic[index] >= freezeThreshold {
                                frozenTiles.insert(index)
                            }
                        } else {
                            consecutiveDynamic[index] = 0
                            frozenTiles.remove(index)
                        }
                    }
                }
            }
        }
    }
}
