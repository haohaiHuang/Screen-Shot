import CaptureLifecycle
import SwiftUI

/// M6：实时拼接预览 — 显示长图预览、引擎状态与统计，结束按钮产出最终长图
struct CaptureSessionView: View {
    @StateObject private var session: StitchSession
    @State private var isLeaving = false
    let onBack: () async -> Void

    init(window: WindowInfo, onBack: @escaping () async -> Void) {
        _session = StateObject(wrappedValue: StitchSession(window: window))
        self.onBack = onBack
    }

    var body: some View {
        Group {
            if case .failed(let failure) = session.state {
                ContentUnavailableView {
                    Label("捕获失败", systemImage: "exclamationmark.triangle.fill")
                } description: {
                    Text(failure.message)
                } actions: {
                    Button("返回", action: goBack)
                        .buttonStyle(.glass)
                        .disabled(isLeaving)
                }
            } else {
                captureContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(UITokens.Capture.contentPadding)
        .task { await session.start() }
        .onDisappear {
            Task { await session.cancel() }
        }
    }

    private var captureContent: some View {
        VStack(spacing: UITokens.Spacing.section) {
            HStack {
                Label(
                    "\(session.appName) — \(session.windowTitle.isEmpty ? "（无标题）" : session.windowTitle)",
                    systemImage: "macwindow"
                )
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
                .foregroundStyle(UITokens.Feedback.warning)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(3)
                .padding(UITokens.Feedback.warningPadding)
                .glassEffect(
                    .regular.tint(UITokens.Feedback.warningGlassTint),
                    in: .rect(cornerRadius: UITokens.Feedback.warningRadius)
                )
            }

            ZStack {
                if session.isAwaitingSetup {
                    InsetSetupView(session: session, onBack: goBack)
                } else if let preview = session.preview {
                    ScrollView {
                        Image(decorative: preview, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ProgressView(session.state == .finishing ? "正在结束…" : "正在等待画面…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                if let message = session.stateMessage {
                    Label(message, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if let exportMessage = session.exportMessage {
                    Label(
                        exportMessage,
                        systemImage: session.exportFeedbackIsFailure
                            ? "xmark.circle.fill"
                            : "checkmark.circle.fill"
                    )
                    .foregroundStyle(session.exportFeedbackIsFailure ? UITokens.Feedback.warning : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                }
                Spacer()
                // 设置阶段的"返回"在 InsetSetupView 按钮行内（跳过设置左侧）
                if !session.isAwaitingSetup {
                    Button("返回", action: goBack)
                        .buttonStyle(.glass)
                        .disabled(isLeaving || session.state == .finishing)
                }
                if session.state.canFinish && !session.isAwaitingSetup {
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
                            HStack(spacing: UITokens.Capture.saveProgressSpacing) {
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
    }

    private func goBack() {
        guard !isLeaving else { return }
        isLeaving = true
        let wasActive = session.state.isActive
        Task {
            await session.cancel()
            if wasActive, case .failed = session.state {
                isLeaving = false
                return
            }
            await onBack()
        }
    }

    private var statusBar: some View {
        HStack(spacing: UITokens.Spacing.group) {
            Label("\(session.totalHeight) px", systemImage: "arrow.down.to.line")
                .help("当前长图高度")
            Label("\(session.appendedCount)", systemImage: "plus.rectangle.on.rectangle")
                .help("已追加段数")
            Label("\(session.discardedCount)", systemImage: "minus.rectangle")
                .help("丢弃帧数（未滚动/重复）")
            if session.lowConfidenceCount > 0 {
                Label("\(session.lowConfidenceCount)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(UITokens.Feedback.warning)
                    .help("低置信度帧数（未追加）")
            }
            if session.verificationFailedCount > 0 {
                Label("\(session.verificationFailedCount)", systemImage: "xmark.rectangle")
                    .foregroundStyle(UITokens.Feedback.warning)
                    .help("重叠区校验失败帧数（疑似周期内容误匹配，未追加）")
            }
            if session.insufficientOverlapCount > 0 {
                Label("\(session.insufficientOverlapCount)", systemImage: "arrow.down.circle")
                    .foregroundStyle(UITokens.Feedback.warning)
                    .help("滚动过快导致重叠不足的帧数（未追加）")
            }
            if session.unexpectedMotionCount > 0 {
                Label("\(session.unexpectedMotionCount)", systemImage: "arrow.up.circle")
                    .foregroundStyle(UITokens.Feedback.warning)
                    .help("异常反向位移帧数（可能是向上滚动、快速滚动或动态内容干扰）")
            }
            if session.unstableContentCount > 0 {
                Label("\(session.unstableContentCount)", systemImage: "play.rectangle.on.rectangle")
                    .foregroundStyle(UITokens.Feedback.warning)
                    .help("动态内容占比过高的帧数（视频/GIF/大面积动画，未追加，画面稳定后自动恢复）")
            }
            Spacer()
            if let confidence = session.lastConfidence {
                Text(String(format: "置信度 %.2f", confidence))
                    .foregroundStyle(.secondary)
            }
            Text(session.state.statusText)
                .foregroundStyle(session.state == .capturing ? UITokens.Feedback.capturing : .secondary)
        }
        .font(.caption)
        .monospacedDigit()
    }
}
