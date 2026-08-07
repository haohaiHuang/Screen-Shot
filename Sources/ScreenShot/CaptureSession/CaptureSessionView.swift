import CaptureLifecycle
import SwiftUI

/// M6：实时拼接预览 — 显示长图预览、引擎状态与统计，结束按钮产出最终长图
struct CaptureSessionView: View {
    @StateObject private var session: StitchSession
    @State private var isLeaving = false
    @State private var showingInsetEditor = false
    let onBack: () async -> Void

    init(window: WindowInfo, onBack: @escaping () async -> Void) {
        _session = StateObject(wrappedValue: StitchSession(window: window))
        self.onBack = onBack
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("\(session.window.appName) — \(session.window.title.isEmpty ? "（无标题）" : session.window.title)",
                      systemImage: "macwindow")
                    .lineLimit(1)
                Spacer()
                Text(session.engineName)
                    .foregroundStyle(.tint)
            }
            .font(.callout)

            statusBar

            if let warning = session.qualityWarning {
                Label(
                    session.state == .capturing
                        ? "\(warning.message)（连续 \(session.consecutiveQualityFailureCount) 帧）"
                        : "\(warning.message) 当前结果可能不完整，建议重新截取。",
                    systemImage: "exclamationmark.triangle.fill"
                )
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(3)
                    .padding(10)
                    .glassEffect(
                        .regular.tint(.orange.opacity(0.12)),
                        in: .rect(cornerRadius: 12)
                    )
            }

            ZStack {
                if let preview = session.preview {
                    ScrollView {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ContentUnavailableView("等待画面", systemImage: "rectangle.dashed",
                                           description: Text("正在启动捕获…"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                if let message = session.stateMessage {
                    Label(
                        message,
                        systemImage: session.state.isFailure
                            ? "exclamationmark.triangle.fill"
                            : "info.circle"
                    )
                        .foregroundStyle(session.state.isFailure ? .orange : .secondary)
                        .lineLimit(2)
                }
                if let exportMessage = session.exportMessage {
                    Label(
                        exportMessage,
                        systemImage: session.exportFeedbackIsFailure
                            ? "xmark.circle.fill"
                            : "checkmark.circle.fill"
                    )
                        .foregroundStyle(session.exportFeedbackIsFailure ? .orange : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button("返回") {
                    isLeaving = true
                    Task {
                        await session.cancel()
                        await onBack()
                    }
                }
                    .buttonStyle(.glass)
                    .disabled(isLeaving || session.state == .finishing)
                if session.state.canFinish {
                    Button("调整固定栏") { showingInsetEditor = true }
                        .buttonStyle(.glass)
                        .help("手动指定顶部/底部/左侧/右侧固定栏区域")
                    Button("结束截屏") { Task { await session.finish() } }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                } else if session.canExport {
                    Button("复制到剪贴板") { session.copyToPasteboard() }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .disabled(session.isSaving)
                        .help("复制最终长图，可直接粘贴到其他应用")
                    Button {
                        Task { await session.save() }
                    } label: {
                        if session.isSaving {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("保存中…")
                            }
                        } else {
                            Text("保存 PNG…")
                        }
                    }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .disabled(session.isSaving)
                        .help("选择位置保存最终长图")
                }
            }
        }
        .padding(20)
        .task { await session.start() }
        .onDisappear {
            Task { await session.cancel() }
        }
        .sheet(isPresented: $showingInsetEditor) {
            InsetEditorView(session: session) { showingInsetEditor = false }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 16) {
            Label("\(session.totalHeight) px", systemImage: "arrow.down.to.line")
                .help("当前长图高度")
            Label("\(session.appendedCount)", systemImage: "plus.rectangle.on.rectangle")
                .help("已追加段数")
            Label("\(session.discardedCount)", systemImage: "minus.rectangle")
                .help("丢弃帧数（未滚动/重复）")
            if session.lowConfidenceCount > 0 {
                Label("\(session.lowConfidenceCount)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .help("低置信度帧数（未追加）")
            }
            if session.verificationFailedCount > 0 {
                Label("\(session.verificationFailedCount)", systemImage: "xmark.rectangle")
                    .foregroundStyle(.orange)
                    .help("重叠区校验失败帧数（疑似周期内容误匹配，未追加）")
            }
            if session.insufficientOverlapCount > 0 {
                Label("\(session.insufficientOverlapCount)", systemImage: "arrow.down.circle")
                    .foregroundStyle(.orange)
                    .help("滚动过快导致重叠不足的帧数（未追加）")
            }
            if session.unexpectedMotionCount > 0 {
                Label("\(session.unexpectedMotionCount)", systemImage: "arrow.up.circle")
                    .foregroundStyle(.orange)
                    .help("异常反向位移帧数（可能是向上滚动、快速滚动或动态内容干扰）")
            }
            if session.unstableContentCount > 0 {
                Label("\(session.unstableContentCount)", systemImage: "play.rectangle.on.rectangle")
                    .foregroundStyle(.orange)
                    .help("动态内容占比过高的帧数（视频/GIF/大面积动画，未追加，画面稳定后自动恢复）")
            }
            Spacer()
            if let confidence = session.lastConfidence {
                Text(String(format: "置信度 %.2f", confidence))
                    .foregroundStyle(.secondary)
            }
            Text(session.state.statusText)
                .foregroundStyle(session.state == .capturing ? .green : .secondary)
        }
        .font(.caption)
        .monospacedDigit()
    }
}

private extension CapturePhase {
    var isFailure: Bool {
        if case .failed = self {
            true
        } else {
            false
        }
    }
}

/// 固定栏手动调整编辑器：四边可拖拽手柄 + 半透明遮罩预览
struct InsetEditorView: View {
    @ObservedObject var session: StitchSession
    let onDismiss: () -> Void

    @State private var topInset: CGFloat = 0
    @State private var bottomInset: CGFloat = 0
    @State private var leftInset: CGFloat = 0
    @State private var rightInset: CGFloat = 0
    @State private var previewSize: CGSize = .zero

    var body: some View {
        VStack(spacing: 16) {
            Text("调整固定栏区域")
                .font(.headline)

            Text("拖拽四边的线条调整固定栏边界，蓝色区域为将被裁掉的部分。")
                .font(.caption)
                .foregroundStyle(.secondary)

            GeometryReader { geometry in
                ZStack {
                    // 预览图
                    if let preview = session.preview {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(GeometryReader { geo in
                                Color.clear.onAppear { previewSize = geo.size }
                            })
                    }

                    // 半透明遮罩
                    if previewSize.width > 0 {
                        let scale = previewSize.width / max(CGFloat(session.sourceWidth), 1)
                        let top = topInset * scale
                        let bottom = bottomInset * scale
                        let left = leftInset * scale
                        let right = rightInset * scale

                        // 顶部遮罩
                        Rectangle()
                            .fill(.blue.opacity(0.25))
                            .frame(width: previewSize.width, height: top)
                            .position(x: previewSize.width / 2, y: top / 2)

                        // 底部遮罩
                        Rectangle()
                            .fill(.blue.opacity(0.25))
                            .frame(width: previewSize.width, height: bottom)
                            .position(x: previewSize.width / 2, y: previewSize.height - bottom / 2)

                        // 左侧遮罩
                        Rectangle()
                            .fill(.blue.opacity(0.25))
                            .frame(width: left, height: previewSize.height - top - bottom)
                            .position(x: left / 2, y: (top + previewSize.height - bottom) / 2)

                        // 右侧遮罩
                        Rectangle()
                            .fill(.blue.opacity(0.25))
                            .frame(width: right, height: previewSize.height - top - bottom)
                            .position(x: previewSize.width - right / 2, y: (top + previewSize.height - bottom) / 2)

                        // 顶部拖拽线
                        DragLine(orientation: .horizontal)
                            .position(x: previewSize.width / 2, y: top)
                            .gesture(
                                DragGesture(minimumDistance: 1)
                                    .onChanged { value in
                                        topInset = max(0, min(value.location.y, previewSize.height - bottomInset - 20))
                                    }
                            )

                        // 底部拖拽线
                        DragLine(orientation: .horizontal)
                            .position(x: previewSize.width / 2, y: previewSize.height - bottomInset)
                            .gesture(
                                DragGesture(minimumDistance: 1)
                                    .onChanged { value in
                                        bottomInset = max(0, min(previewSize.height - value.location.y, previewSize.height - topInset - 20))
                                    }
                            )

                        // 左侧拖拽线
                        DragLine(orientation: .vertical)
                            .position(x: leftInset * scale / max(scale, 0.01), y: previewSize.height / 2)
                            .gesture(
                                DragGesture(minimumDistance: 1)
                                    .onChanged { value in
                                        leftInset = max(0, min(value.location.x / scale, CGFloat(session.sourceWidth) - rightInset - 20))
                                    }
                            )

                        // 右侧拖拽线
                        DragLine(orientation: .vertical)
                            .position(x: previewSize.width - rightInset * scale / max(scale, 0.01), y: previewSize.height / 2)
                            .gesture(
                                DragGesture(minimumDistance: 1)
                                    .onChanged { value in
                                        rightInset = max(0, min((previewSize.width - value.location.x) / scale, CGFloat(session.sourceWidth) - leftInset - 20))
                                    }
                            )
                    }
                }
            }
            .frame(maxHeight: 300)

            // 数值显示
            HStack(spacing: 20) {
                VStack { Text("顶部"); Text("\(Int(topInset)) px").monospacedDigit() }
                VStack { Text("底部"); Text("\(Int(bottomInset)) px").monospacedDigit() }
                VStack { Text("左侧"); Text("\(Int(leftInset)) px").monospacedDigit() }
                VStack { Text("右侧"); Text("\(Int(rightInset)) px").monospacedDigit() }
            }
            .font(.caption)

            HStack {
                Button("清除") {
                    topInset = 0; bottomInset = 0; leftInset = 0; rightInset = 0
                    session.setUserInsets()
                }
                .buttonStyle(.glass)

                Spacer()

                Button("取消") { onDismiss() }
                    .buttonStyle(.glass)

                Button("确认") {
                    session.setUserInsets(
                        top: Int(topInset),
                        bottom: Int(bottomInset),
                        left: Int(leftInset),
                        right: Int(rightInset)
                    )
                    onDismiss()
                }
                .buttonStyle(.glassProminent)
            }
        }
        .padding(20)
    }
}

/// 可拖拽的指示线
private struct DragLine: View {
    enum Orientation { case horizontal, vertical }
    let orientation: Orientation

    var body: some View {
        Group {
            switch orientation {
            case .horizontal:
                Rectangle().frame(height: 3)
            case .vertical:
                Rectangle().frame(width: 3)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 2)
        .contentShape(Rectangle().size(width: 20, height: 20))
    }
}
