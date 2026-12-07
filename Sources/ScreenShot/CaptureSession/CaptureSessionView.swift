import CaptureLifecycle
import SwiftUI

/// M6：实时拼接预览 — 显示长图预览、引擎状态与统计，结束按钮产出最终长图
struct CaptureSessionView: View {
    @StateObject private var session: StitchSession
    @State private var isLeaving = false
    @Environment(\.colorScheme) private var appearance
    let onBack: () async -> Void
    private var windowTitle: String { session.windowTitle.isEmpty ? "（无标题）" : session.windowTitle }

    init(window: WindowInfo, onBack: @escaping () async -> Void) {
        _session = StateObject(wrappedValue: StitchSession(window: window))
        self.onBack = onBack
    }

    var body: some View {
        Group {
            if case .failed(let failure) = session.state {
                failureView(failure.message)
            } else {
                captureContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await session.start() }
        .onDisappear {
            Task { await session.cancel() }
        }
    }

    private var captureContent: some View {
        VStack(spacing: UITokens.Spacing.section) {
            HStack {
                Label(
                    "\(session.appName) — \(windowTitle)",
                    systemImage: "macwindow"
                )
                .lineLimit(1)
                .help(windowTitle)
                Spacer()
                Text(session.engineName)
                    .foregroundStyle(.tint)
            }
            .font(.callout)

            statusBar

            if session.qualityWarning != nil {
                StatusMessageRow(
                    .warning,
                    session.state.canExport
                        ? "拼接质量告警尚未恢复"
                        : "拼接质量告警 · 连续 \(session.consecutiveQualityFailureCount) 帧",
                    session.state.canExport
                        ? "当前结果可能不完整。需要完整内容时，返回选窗后重新截取。"
                        : "请放慢滚动；如果页面包含视频、GIF 或动画，请暂停后继续。"
                )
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

            if !session.isAwaitingSetup {
                if session.state == .finished(.heightLimit) || session.tailIncomplete
                    || session.exportOperation.feedback != nil
                {
                    FitFeedbackHeight {
                        resultFeedback.fixedSize(horizontal: false, vertical: true)
                            .hidden()
                            .accessibilityHidden(true)
                    }
                    .overlay(alignment: .topLeading) {
                        ViewThatFits(in: .vertical) {
                            resultFeedback.fixedSize(horizontal: false, vertical: true)
                            VStack(alignment: .leading, spacing: UITokens.Feedback.scrollHintSpacing) {
                                Text("滚动查看完整反馈")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ScrollView { resultFeedback }
                            }
                        }
                    }
                }
                captureActions
            }
        }
    }

    private var resultFeedback: some View {
        VStack(alignment: .leading, spacing: UITokens.Spacing.section) {
            if session.state == .finished(.heightLimit) {
                let limit = session.maximumHeight.formatted()
                StatusMessageRow(
                    .information, "已因高度上限结束",
                    session.totalHeight < session.maximumHeight
                        ? "继续追加会超过 \(limit) px。可导出当前结果。"
                        : "已达到 \(limit) px。可导出当前结果。")
            }
            if session.tailIncomplete {
                StatusMessageRow(.warning, "末尾可能不完整", "已保留可确认的正文。")
            }
            if let feedback = session.exportOperation.feedback {
                switch feedback {
                case .saved(let name, let width, let height):
                    StatusMessageRow(.success, "已保存 PNG · \(width) × \(height) px", name)
                case .copied(let width, let height):
                    StatusMessageRow(.success, "已复制到剪贴板 · \(width) × \(height) px")
                case .saveFailure(let reason):
                    StatusMessageRow(.error, "保存失败", reason)
                case .copyFailure(let reason):
                    StatusMessageRow(.error, "复制失败", reason)
                }
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func failureView(_ message: String) -> some View {
        ViewThatFits(in: .vertical) {
            ContentUnavailableView {
                failureTitle
            } description: {
                Text(message)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            } actions: {
                failureRecovery
            }
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: UITokens.Spacing.section) {
                ContentUnavailableView {
                    failureTitle
                }
                .fixedSize(horizontal: false, vertical: true)

                ScrollView {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: UITokens.Capture.failureDetailWidth)
                        .frame(maxWidth: .infinity)
                }

                failureRecovery
            }
        }
    }

    private var failureTitle: some View {
        Label {
            Text("捕获失败")
                .accessibilityLabel("错误。捕获失败")
        } icon: {
            Image(systemName: StatusMessageSeverity.error.symbol)
                .foregroundStyle(StatusMessageSeverity.error.color(in: appearance))
                .accessibilityHidden(true)
        }
    }

    private var failureRecovery: some View {
        Button("返回", action: goBack)
            .buttonStyle(.glass)
            .controlSize(.large)
            .disabled(isLeaving)
    }

    private var captureActions: some View {
        ActionBar {
            Button("返回", action: goBack)
                .buttonStyle(.glass)
                .fixedSize()
                .disabled(isLeaving || session.state == .finishing)

            Spacer()

            if session.state.canFinish {
                Button("结束截屏") { Task { await session.finish() } }
                    .buttonStyle(.glassProminent)
                    .fixedSize()
            } else if session.canExport {
                HStack(spacing: UITokens.Spacing.section) {
                    Button("复制到剪贴板") { session.copyToPasteboard() }
                        .buttonStyle(.glass)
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
                    .disabled(session.isSaving)
                    .help("选择位置保存最终长图")
                }
                .fixedSize()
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

/// 先按全文高度给反馈分配空间，再由外层在原文与滚动正文之间选择。
private struct FitFeedbackHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let natural = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: natural.width, height: min(natural.height, UITokens.Capture.resultFeedbackMaxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
