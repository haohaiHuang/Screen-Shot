import SwiftUI

/// V1-T06 重做：截取前固定区域框选 — 在捕获流真实首帧上拖拽框选四边固定区域。
/// insets 一律以源像素存储；视图坐标 ↔ 源像素只在 InsetSelectionCanvas 的
/// scale 一处换算，避免双重缩放与容器尺寸误判。
struct InsetSetupView: View {
    @ObservedObject var session: StitchSession
    /// 放弃本次截取，返回窗口选择
    let onBack: () -> Void

    @State private var topInset = 0
    @State private var bottomInset = 0
    @State private var leftInset = 0
    @State private var rightInset = 0
    @State private var includeFixedRegions = true

    var body: some View {
        VStack(spacing: 12) {
            Text("框选固定区域")
                .font(.headline)
            Text("拖拽画面四边的边界线，框出标题栏、底栏、侧栏等不随滚动移动的区域；不需要则直接跳过或开始。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let frame = session.setupFrame {
                InsetSelectionCanvas(
                    image: frame,
                    top: $topInset, bottom: $bottomInset,
                    left: $leftInset, right: $rightInset
                )
            } else {
                ContentUnavailableView(
                    "等待首帧", systemImage: "rectangle.dashed",
                    description: Text("正在捕获窗口画面…")
                )
            }

            HStack(spacing: 20) {
                Text("顶 \(topInset)")
                Text("底 \(bottomInset)")
                Text("左 \(leftInset)")
                Text("右 \(rightInset)")
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)

            Toggle("最终长图包含固定区域（只截取一次）", isOn: $includeFixedRegions)
                .toggleStyle(.checkbox)
                .help("包含：固定区域取首帧拼一次；不包含：长图只保留滚动的活动区域")

            HStack {
                Button("返回", action: onBack)
                    .buttonStyle(.glass)
                Button("清除") {
                    topInset = 0
                    bottomInset = 0
                    leftInset = 0
                    rightInset = 0
                }
                .buttonStyle(.glass)
                Spacer()
                Button("跳过设置") { session.skipSetup() }
                    .buttonStyle(.glass)
                    .help("不手动指定，全部使用自动检测")
                Button("开始截屏") {
                    session.beginCapture(
                        top: topInset, bottom: bottomInset,
                        left: leftInset, right: rightInset,
                        includeFixedRegions: includeFixedRegions
                    )
                }
                .buttonStyle(.glassProminent)
                .disabled(session.setupFrame == nil)
            }
        }
    }
}

/// 固定区域框选画布：容器级单个 GeometryReader，aspect-fit 矩形由代码计算。
/// 手势挂在整个画布上（局部坐标系 = 画布坐标），按起点距离最近的边界线决定
/// 拖拽哪一条，避免把 DragGesture 挂在小视图上导致坐标系错乱。
private struct InsetSelectionCanvas: View {
    let image: CGImage
    @Binding var top: Int
    @Binding var bottom: Int
    @Binding var left: Int
    @Binding var right: Int

    private enum Edge { case top, bottom, left, right }
    @State private var activeEdge: Edge?

    /// 边界线的可抓取范围（视图点）
    private let grabThreshold: CGFloat = 24
    /// 活动区域最小尺寸（源像素）
    private let minActive = 20

    var body: some View {
        GeometryReader { geometry in
            let rect = aspectFit(
                imageSize: CGSize(width: image.width, height: image.height),
                in: geometry.size
            )
            // 视图点 / 源像素，唯一换算点
            let scale = rect.width / max(CGFloat(image.width), 1)
            ZStack(alignment: .topLeading) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: rect.width, height: rect.height)
                masks(scale: scale)
                boundaryLines(scale: scale)
            }
            .frame(width: rect.width, height: rect.height)
            // contentShape/gesture 必须在 position 之前：
            // position 之后视图占满容器，手势坐标系会变成容器坐标，
            // 横向 letterbox 时左/右边界判定线会落进留白里导致无法抓取
            .contentShape(Rectangle())
            .gesture(dragGesture(scale: scale))
            .position(x: rect.midX, y: rect.midY)
        }
    }

    /// 四边固定区域的半透明遮罩（蓝色 = 将被裁掉的部分）
    @ViewBuilder
    private func masks(scale s: CGFloat) -> some View {
        let w = CGFloat(image.width) * s
        let h = CGFloat(image.height) * s
        let t = CGFloat(top) * s
        let b = CGFloat(bottom) * s
        let l = CGFloat(left) * s
        let r = CGFloat(right) * s
        Rectangle()
            .fill(.blue.opacity(0.25))
            .frame(width: w, height: t)
            .position(x: w / 2, y: t / 2)
        Rectangle()
            .fill(.blue.opacity(0.25))
            .frame(width: w, height: b)
            .position(x: w / 2, y: h - b / 2)
        Rectangle()
            .fill(.blue.opacity(0.25))
            .frame(width: l, height: max(h - t - b, 0))
            .position(x: l / 2, y: (t + h - b) / 2)
        Rectangle()
            .fill(.blue.opacity(0.25))
            .frame(width: r, height: max(h - t - b, 0))
            .position(x: w - r / 2, y: (t + h - b) / 2)
    }

    /// 四条边界指示线（纯展示，不各自挂手势）
    @ViewBuilder
    private func boundaryLines(scale s: CGFloat) -> some View {
        let w = CGFloat(image.width) * s
        let h = CGFloat(image.height) * s
        line(width: w, height: 2)
            .position(x: w / 2, y: CGFloat(top) * s)
        line(width: w, height: 2)
            .position(x: w / 2, y: h - CGFloat(bottom) * s)
        line(width: 2, height: h)
            .position(x: CGFloat(left) * s, y: h / 2)
        line(width: 2, height: h)
            .position(x: w - CGFloat(right) * s, y: h / 2)
    }

    private func line(width: CGFloat, height: CGFloat) -> some View {
        Rectangle()
            .fill(.white)
            .shadow(color: .black.opacity(0.6), radius: 2)
            .frame(width: width, height: height)
    }

    private func dragGesture(scale s: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if activeEdge == nil {
                    activeEdge = nearestEdge(to: value.startLocation, scale: s)
                }
                guard let activeEdge else { return }
                let x = Int((value.location.x / s).rounded())
                let y = Int((value.location.y / s).rounded())
                switch activeEdge {
                case .top:
                    top = max(0, min(y, image.height - bottom - minActive))
                case .bottom:
                    bottom = max(0, min(image.height - y, image.height - top - minActive))
                case .left:
                    left = max(0, min(x, image.width - right - minActive))
                case .right:
                    right = max(0, min(image.width - x, image.width - left - minActive))
                }
            }
            .onEnded { _ in activeEdge = nil }
    }

    /// 起点距离最近的边界线（在可抓取范围内才返回）
    private func nearestEdge(to point: CGPoint, scale s: CGFloat) -> Edge? {
        let w = CGFloat(image.width) * s
        let h = CGFloat(image.height) * s
        let candidates: [(Edge, CGFloat)] = [
            (.top, abs(point.y - CGFloat(top) * s)),
            (.bottom, abs(point.y - (h - CGFloat(bottom) * s))),
            (.left, abs(point.x - CGFloat(left) * s)),
            (.right, abs(point.x - (w - CGFloat(right) * s)))
        ]
        if let best = candidates.min(by: { $0.1 < $1.1 }), best.1 <= grabThreshold {
            return best.0
        }
        return nil
    }

    /// 代码计算的 aspect-fit 矩形：不依赖 Image 的实际布局反馈，
    /// 从容器尺寸与图片像素尺寸直接推导，根除 letterbox 误判
    private func aspectFit(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
            container.width > 0, container.height > 0
        else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width, height: size.height
        )
    }
}
