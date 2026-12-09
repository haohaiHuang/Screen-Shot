import SwiftUI

struct InsetSetupView: View {
    @ObservedObject var session: StitchSession
    let onBack: () -> Void

    @State private var selection = InsetSelection()
    @State private var includeFixedRegions = true
    @State private var hoveredCanvasEdge: InsetEdge?
    @State private var hoveredReadout: InsetEdge?
    @State private var drag: InsetDrag?
    @FocusState private var focusedEdge: InsetEdge?

    private var hoveredEdge: InsetEdge? { hoveredCanvasEdge ?? hoveredReadout }

    var body: some View {
        VStack(spacing: UITokens.Spacing.section) {
            Text("框选固定区域")
                .font(.headline)
            Text("拖动边线，或按 Tab 选择边界。↑ / → 增加固定区域，↓ / ← 减少。按住 Shift 每次调整 10 px。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let frame = session.setupFrame {
                InsetSelectionCanvas(
                    image: frame, selection: $selection, hoveredEdge: $hoveredCanvasEdge,
                    drag: $drag, hoveredReadout: hoveredReadout, focusedEdge: focusedEdge
                )
            } else {
                ContentUnavailableView(
                    "等待首帧", systemImage: "rectangle.dashed",
                    description: Text("正在捕获窗口画面…")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack(spacing: UITokens.Canvas.readoutSpacing) {
                ForEach(InsetEdge.allCases, id: \.self) { edge in
                    readout(edge)
                }
            }

            Toggle("最终长图包含固定区域（只截取一次）", isOn: $includeFixedRegions)
                .toggleStyle(.checkbox)
                .help("包含：固定区域取首帧拼一次；不包含：长图只保留滚动的活动区域")

            ActionBar {
                Button("返回", action: onBack)
                    .buttonStyle(.glass)
                Button("清除") { selection = InsetSelection() }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                Spacer()
                Button("跳过设置") { session.skipSetup() }
                    .buttonStyle(.glass)
                    .help("不手动指定，全部使用自动检测")
                Button("开始拼接") {
                    session.beginCapture(
                        top: selection[.top], bottom: selection[.bottom],
                        left: selection[.left], right: selection[.right],
                        includeFixedRegions: includeFixedRegions
                    )
                }
                .buttonStyle(.glassProminent)
                .disabled(session.setupFrame == nil)
            }
        }
    }

    private func readout(_ edge: InsetEdge) -> some View {
        let enabled = session.setupFrame != nil
        let hovered = hoveredEdge == edge
        let focused = focusedEdge == edge
        let dragging = drag?.edge == edge
        let highlighted = hovered || dragging
        return HStack(spacing: UITokens.Canvas.readoutLabelGap) {
            Text(edge.label)
                .fixedSize()
            Text(verbatim: "\(selection[edge]) px")
                .monospacedDigit()
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(UITokens.Canvas.minimumReadoutScale)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.caption)
        .padding(.horizontal, UITokens.Canvas.readoutPadding)
        .frame(width: UITokens.Canvas.readoutWidth, height: UITokens.Canvas.readoutHeight)
        .foregroundStyle(enabled ? Color.primary : Color.secondary)
        .background {
            RoundedRectangle(cornerRadius: UITokens.Canvas.cornerRadius)
                .fill(highlighted ? UITokens.Canvas.activeReadout : UITokens.Canvas.readoutSurface)
        }
        .overlay {
            RoundedRectangle(cornerRadius: UITokens.Canvas.cornerRadius)
                .strokeBorder(highlighted ? Color.accentColor : UITokens.Canvas.readoutBorder)
        }
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: UITokens.Canvas.cornerRadius)
                    .strokeBorder(Color.accentColor, lineWidth: UITokens.Canvas.focusWidth)
                    .padding(-UITokens.Canvas.focusOutset)
            }
        }
        .contentShape(Rectangle())
        .onHover { inside in
            if inside, enabled {
                hoveredReadout = edge
            } else if hoveredReadout == edge {
                hoveredReadout = nil
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(edge.label)固定区域")
        .accessibilityValue("\(selection[edge]) 源像素")
        .accessibilityRepresentation {
            let maximum =
                session.setupFrame.map {
                    selection.limit(for: edge, width: $0.width, height: $0.height)
                } ?? 0
            Slider(
                value: Binding(get: { Double(selection[edge]) }, set: { set(Int($0.rounded()), for: edge) }),
                in: 0...Double(max(1, maximum)), step: 1
            ) {
                Text("\(edge.label)固定区域")
            }
            .accessibilityValue("\(selection[edge]) 源像素")
            .disabled(!enabled || maximum == 0)
        }
        .focusable(enabled, interactions: .edit)
        .focused($focusedEdge, equals: edge)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .rightArrow, .downArrow, .leftArrow]) { press in
            guard press.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
            let increases = press.key == .upArrow || press.key == .rightArrow
            let step = press.modifiers.contains(.shift) ? 10 : 1
            adjust(edge, by: increases ? step : -step)
            return .handled
        }
        .disabled(!enabled)
    }

    private func adjust(_ edge: InsetEdge, by step: Int) {
        set(selection[edge] + step, for: edge)
    }

    private func set(_ value: Int, for edge: InsetEdge) {
        guard let frame = session.setupFrame else { return }
        selection.set(value, for: edge, width: frame.width, height: frame.height)
    }
}

private struct InsetDrag {
    let edge: InsetEdge
    let initialInset: Int
}

private struct InsetSelectionCanvas: View {
    let image: CGImage
    @Binding var selection: InsetSelection
    @Binding var hoveredEdge: InsetEdge?
    @Binding var drag: InsetDrag?
    let hoveredReadout: InsetEdge?
    let focusedEdge: InsetEdge?
    @GestureState private var gestureActive = false

    var body: some View {
        GeometryReader { geometry in
            let canvas = InsetCanvasGeometry(
                imageSize: CGSize(width: image.width, height: image.height),
                in: geometry.size, clearance: UITokens.Canvas.previewClearance
            )
            ZStack(alignment: .topLeading) {
                UITokens.Canvas.hitSurface
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: canvas.imageRect.width, height: canvas.imageRect.height)
                    .position(x: canvas.imageRect.midX, y: canvas.imageRect.midY)
                masks(in: canvas)
                ForEach(InsetEdge.hitOrder.reversed(), id: \.self) { edge in
                    boundary(edge, in: canvas)
                        .zIndex(boundaryLayer(edge))
                }
                if let drag {
                    dragValue(for: drag.edge, in: canvas)
                        .zIndex(4)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    hoveredEdge = canvas.hitEdge(at: point, selection: selection, preferredHandle: focusedEdge)
                case .ended:
                    hoveredEdge = nil
                }
            }
            .pointerStyle(pointerStyle)
            .gesture(dragGesture(in: canvas))
            .onChange(of: gestureActive) { _, active in
                if !active { drag = nil }
            }
        }
        .accessibilityHidden(true)
    }

    private var pointerStyle: PointerStyle? {
        if drag != nil { return .grabActive }
        return hoveredEdge.map { $0.isHorizontal ? .rowResize : .columnResize }
    }

    private func isHighlighted(_ edge: InsetEdge) -> Bool {
        (hoveredEdge ?? hoveredReadout) == edge || focusedEdge == edge || drag?.edge == edge
    }

    private func boundaryLayer(_ edge: InsetEdge) -> Double {
        if drag?.edge == edge { return 3 }
        if focusedEdge == edge { return 2 }
        return isHighlighted(edge) ? 1 : 0
    }

    private func masks(in canvas: InsetCanvasGeometry) -> some View {
        let rect = canvas.imageRect
        let top = canvas.boundary(.top, selection: selection)
        let bottom = canvas.boundary(.bottom, selection: selection)
        let left = canvas.boundary(.left, selection: selection)
        let right = canvas.boundary(.right, selection: selection)
        return Path { mask in
            mask.addRect(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: top - rect.minY))
            mask.addRect(CGRect(x: rect.minX, y: bottom, width: rect.width, height: rect.maxY - bottom))
            mask.addRect(CGRect(x: rect.minX, y: top, width: left - rect.minX, height: bottom - top))
            mask.addRect(CGRect(x: right, y: top, width: rect.maxX - right, height: bottom - top))
        }
        .fill(UITokens.Canvas.mask)
    }

    private func boundary(_ edge: InsetEdge, in canvas: InsetCanvasGeometry) -> some View {
        let rect = canvas.imageRect
        let horizontal = edge.isHorizontal
        let coordinate = canvas.boundary(edge, selection: selection)
        let handle = canvas.handleRect(for: edge, selection: selection)
        let focused = focusedEdge == edge
        let dragging = drag?.edge == edge
        let hovered = (hoveredEdge ?? hoveredReadout) == edge
        let highlighted = isHighlighted(edge)
        let width =
            dragging
            ? UITokens.Canvas.dragBoundaryWidth
            : (highlighted ? UITokens.Canvas.activeBoundaryWidth : UITokens.Canvas.boundaryWidth)

        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(highlighted ? Color.accentColor : UITokens.Canvas.boundary)
                .frame(width: horizontal ? rect.width : width, height: horizontal ? width : rect.height)
                .background {
                    if highlighted {
                        Rectangle()
                            .fill(UITokens.Canvas.boundary)
                            .padding(-UITokens.Canvas.outlineWidth)
                    }
                }
                .shadow(color: UITokens.Canvas.boundaryShadow, radius: UITokens.Canvas.boundaryShadowRadius)
                .position(x: horizontal ? rect.midX : coordinate, y: horizontal ? coordinate : rect.midY)

            Capsule()
                .fill(dragging ? UITokens.Canvas.dragHandle : UITokens.Canvas.boundary)
                .overlay {
                    Capsule()
                        .strokeBorder(
                            dragging ? UITokens.Canvas.boundary : UITokens.Canvas.handleInk,
                            lineWidth: hovered && !dragging
                                ? UITokens.Canvas.hoverOutlineWidth : UITokens.Canvas.outlineWidth
                        )
                }
                .overlay {
                    Capsule()
                        .fill(dragging ? UITokens.Canvas.boundary : UITokens.Canvas.handleInk)
                        .frame(
                            width: horizontal ? UITokens.Canvas.handleShort : UITokens.Canvas.boundaryWidth,
                            height: horizontal ? UITokens.Canvas.boundaryWidth : UITokens.Canvas.handleShort
                        )
                }
                .overlay {
                    if focused {
                        Capsule()
                            .strokeBorder(UITokens.Canvas.boundary, lineWidth: UITokens.Canvas.outlineWidth)
                            .padding(-UITokens.Canvas.outlineWidth)
                        Capsule()
                            .strokeBorder(UITokens.Canvas.dragHandle, lineWidth: UITokens.Canvas.focusWidth)
                            .padding(-UITokens.Canvas.focusOutset)
                    }
                }
                .frame(width: handle.width, height: handle.height)
                .shadow(color: UITokens.Canvas.boundaryShadow, radius: UITokens.Canvas.outlineWidth)
                .position(x: handle.midX, y: handle.midY)
        }
    }

    private func dragValue(for edge: InsetEdge, in canvas: InsetCanvasGeometry) -> some View {
        let handle = canvas.handleRect(for: edge, selection: selection)
        let rect = canvas.imageRect
        let x = handle.midX + (edge.isHorizontal ? 0 : (edge == .left ? 1 : -1) * UITokens.Canvas.valueOffsetX)
        let y = handle.midY + (edge.isHorizontal ? (edge == .top ? 1 : -1) * UITokens.Canvas.valueOffsetY : 0)
        let xInset = min(rect.width / 2, UITokens.Canvas.valueOffsetX)
        let yInset = min(rect.height / 2, UITokens.Canvas.valueOffsetY)
        return Text(verbatim: "\(edge.label) \(selection[edge]) px")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(UITokens.Canvas.boundary)
            .padding(.horizontal, UITokens.Canvas.readoutPadding)
            .padding(.vertical, UITokens.Canvas.valueVerticalPadding)
            .background(UITokens.Canvas.handleInk, in: .rect(cornerRadius: UITokens.Canvas.cornerRadius))
            .fixedSize()
            .position(
                x: min(max(x, rect.minX + xInset), rect.maxX - xInset),
                y: min(max(y, rect.minY + yInset), rect.maxY - yInset)
            )
    }

    private func dragGesture(in canvas: InsetCanvasGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($gestureActive) { _, active, _ in active = true }
            .onChanged { value in
                if drag == nil,
                    let edge = canvas.hitEdge(
                        at: value.startLocation, selection: selection, preferredHandle: focusedEdge)
                {
                    drag = InsetDrag(edge: edge, initialInset: selection[edge])
                }
                updateDrag(value.translation, in: canvas)
            }
            .onEnded { value in
                updateDrag(value.translation, in: canvas)
                drag = nil
                hoveredEdge = canvas.hitEdge(at: value.location, selection: selection, preferredHandle: focusedEdge)
            }
    }

    private func updateDrag(_ translation: CGSize, in canvas: InsetCanvasGeometry) {
        guard let drag else { return }
        selection.set(
            drag.initialInset + canvas.sourceInsetDelta(translation, edge: drag.edge),
            for: drag.edge, width: image.width, height: image.height
        )
    }
}

package enum InsetEdge: CaseIterable {
    case top, right, bottom, left

    static let hitOrder: [Self] = [.top, .bottom, .left, .right]

    var isHorizontal: Bool { self == .top || self == .bottom }
    var isTrailing: Bool { self == .bottom || self == .right }

    var label: String {
        switch self {
        case .top: "上边"
        case .right: "右边"
        case .bottom: "下边"
        case .left: "左边"
        }
    }

    var opposite: Self {
        switch self {
        case .top: .bottom
        case .right: .left
        case .bottom: .top
        case .left: .right
        }
    }
}

package struct InsetSelection {
    private static let minimumActive = 20
    private var values: [InsetEdge: Int] = [:]

    package init() {}

    package subscript(edge: InsetEdge) -> Int { values[edge, default: 0] }

    func limit(for edge: InsetEdge, width: Int, height: Int) -> Int {
        let span = edge.isHorizontal ? height : width
        return max(0, span - self[edge.opposite] - Self.minimumActive)
    }

    package mutating func set(_ value: Int, for edge: InsetEdge, width: Int, height: Int) {
        values[edge] = max(0, min(value, limit(for: edge, width: width, height: height)))
    }
}

package struct InsetCanvasGeometry {
    package let imageRect: CGRect
    package let pointsPerPixel: CGFloat

    package init(imageSize: CGSize, in container: CGSize, clearance: CGFloat = 0) {
        let availableWidth = container.width - 2 * clearance
        let availableHeight = container.height - 2 * clearance
        guard imageSize.width > 0, imageSize.height > 0, availableWidth > 0, availableHeight > 0 else {
            imageRect = .zero
            pointsPerPixel = 0
            return
        }
        let scale = min(availableWidth / imageSize.width, availableHeight / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        imageRect = CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width, height: size.height
        )
        pointsPerPixel = scale
    }

    package func sourcePixel(at imageLocalPoint: CGPoint) -> (x: Int, y: Int) {
        guard pointsPerPixel > 0 else { return (0, 0) }
        return (
            Int((imageLocalPoint.x / pointsPerPixel).rounded()),
            Int((imageLocalPoint.y / pointsPerPixel).rounded())
        )
    }

    package func sourceInsetDelta(_ translation: CGSize, edge: InsetEdge) -> Int {
        let (x, y) = sourcePixel(at: CGPoint(x: translation.width, y: translation.height))
        return (edge.isHorizontal ? y : x) * (edge.isTrailing ? -1 : 1)
    }

    func boundary(_ edge: InsetEdge, selection: InsetSelection) -> CGFloat {
        let coordinate = CGFloat(selection[edge]) * pointsPerPixel
        if edge.isHorizontal {
            return edge.isTrailing ? imageRect.maxY - coordinate : imageRect.minY + coordinate
        }
        return edge.isTrailing ? imageRect.maxX - coordinate : imageRect.minX + coordinate
    }

    package func handleRect(for edge: InsetEdge, selection: InsetSelection) -> CGRect {
        let coordinate = boundary(edge, selection: selection)
        let leading = UITokens.Canvas.handleLeadingFraction
        let along = edge == .top || edge == .right ? leading : 1 - leading
        let long = UITokens.Canvas.handleLong
        let short = UITokens.Canvas.handleShort
        if edge.isHorizontal {
            return CGRect(
                x: imageRect.minX + imageRect.width * along - long / 2,
                y: coordinate - short / 2, width: long, height: short
            )
        }
        return CGRect(
            x: coordinate - short / 2, y: imageRect.minY + imageRect.height * along - long / 2,
            width: short, height: long
        )
    }

    package func hitEdge(at point: CGPoint, selection: InsetSelection, preferredHandle: InsetEdge? = nil) -> InsetEdge?
    {
        guard pointsPerPixel > 0 else { return nil }
        if let preferredHandle, handleRect(for: preferredHandle, selection: selection).contains(point) {
            return preferredHandle
        }
        if let handle = InsetEdge.hitOrder.first(where: { handleRect(for: $0, selection: selection).contains(point) }) {
            return handle
        }
        guard point.x >= imageRect.minX, point.x <= imageRect.maxX,
            point.y >= imageRect.minY, point.y <= imageRect.maxY
        else { return nil }
        let candidates = InsetEdge.hitOrder.map { edge in
            let axis = edge.isHorizontal ? point.y : point.x
            return (edge, abs(axis - boundary(edge, selection: selection)))
        }
        guard let nearest = candidates.min(by: { $0.1 < $1.1 }), nearest.1 <= UITokens.Canvas.grabDistance else {
            return nil
        }
        return nearest.0
    }
}
