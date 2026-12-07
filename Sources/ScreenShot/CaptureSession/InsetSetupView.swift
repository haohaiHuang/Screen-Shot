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
        VStack(spacing: UITokens.Spacing.section) {
            Text("框选固定区域")
                .font(.headline)
            Text("拖拽画面四边的边界线，框出标题栏、底栏、侧栏等不随滚动移动的区域；不需要则可以跳过设置。")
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack(spacing: UITokens.Canvas.insetLabelSpacing) {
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

            ActionBar {
                Button("返回", action: onBack)
                    .buttonStyle(.glass)
                Button("清除") {
                    topInset = 0
                    bottomInset = 0
                    leftInset = 0
                    rightInset = 0
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                Spacer()
                Button("跳过设置") { session.skipSetup() }
                    .buttonStyle(.glass)
                    .help("不手动指定，全部使用自动检测")
                Button("开始拼接") {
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

    /// 活动区域最小尺寸（源像素）
    private let minActive = 20

    var body: some View {
        GeometryReader { geometry in
            let canvas = InsetCanvasGeometry(
                imageSize: CGSize(width: image.width, height: image.height),
                in: geometry.size
            )
            let rect = canvas.imageRect
            let scale = canvas.pointsPerPixel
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
            .gesture(dragGesture(canvas: canvas))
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
            .fill(UITokens.Canvas.mask)
            .frame(width: w, height: t)
            .position(x: w / 2, y: t / 2)
        Rectangle()
            .fill(UITokens.Canvas.mask)
            .frame(width: w, height: b)
            .position(x: w / 2, y: h - b / 2)
        Rectangle()
            .fill(UITokens.Canvas.mask)
            .frame(width: l, height: max(h - t - b, 0))
            .position(x: l / 2, y: (t + h - b) / 2)
        Rectangle()
            .fill(UITokens.Canvas.mask)
            .frame(width: r, height: max(h - t - b, 0))
            .position(x: w - r / 2, y: (t + h - b) / 2)
    }

    /// 四条边界指示线（纯展示，不各自挂手势）
    @ViewBuilder
    private func boundaryLines(scale s: CGFloat) -> some View {
        let w = CGFloat(image.width) * s
        let h = CGFloat(image.height) * s
        line(width: w, height: UITokens.Canvas.boundaryWidth)
            .position(x: w / 2, y: CGFloat(top) * s)
        line(width: w, height: UITokens.Canvas.boundaryWidth)
            .position(x: w / 2, y: h - CGFloat(bottom) * s)
        line(width: UITokens.Canvas.boundaryWidth, height: h)
            .position(x: CGFloat(left) * s, y: h / 2)
        line(width: UITokens.Canvas.boundaryWidth, height: h)
            .position(x: w - CGFloat(right) * s, y: h / 2)
    }

    private func line(width: CGFloat, height: CGFloat) -> some View {
        Rectangle()
            .fill(UITokens.Canvas.boundary)
            .shadow(color: UITokens.Canvas.boundaryShadow, radius: UITokens.Canvas.boundaryShadowRadius)
            .frame(width: width, height: height)
    }

    private func dragGesture(canvas: InsetCanvasGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if activeEdge == nil {
                    activeEdge = nearestEdge(to: value.startLocation, scale: canvas.pointsPerPixel)
                }
                guard let activeEdge else { return }
                let (x, y) = canvas.sourcePixel(at: value.location)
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
        if let best = candidates.min(by: { $0.1 < $1.1 }), best.1 <= UITokens.Canvas.grabDistance {
            return best.0
        }
        return nil
    }
}

package struct InsetCanvasGeometry {
    package let imageRect: CGRect
    package let pointsPerPixel: CGFloat

    package init(imageSize: CGSize, in container: CGSize) {
        guard imageSize.width > 0, imageSize.height > 0,
            container.width > 0, container.height > 0
        else {
            imageRect = .zero
            pointsPerPixel = 0
            return
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        imageRect = CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width, height: size.height
        )
        pointsPerPixel = imageRect.width / imageSize.width
    }

    package func sourcePixel(at imageLocalPoint: CGPoint) -> (x: Int, y: Int) {
        guard pointsPerPixel > 0 else { return (0, 0) }
        return (
            Int((imageLocalPoint.x / pointsPerPixel).rounded()),
            Int((imageLocalPoint.y / pointsPerPixel).rounded())
        )
    }
}
