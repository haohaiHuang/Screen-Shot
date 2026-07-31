import CaptureLifecycle
import SwiftUI

/// M6：实时拼接预览 — 显示长图预览、引擎状态与统计，结束按钮产出最终长图
struct CaptureSessionView: View {
    @StateObject private var session: StitchSession
    @State private var isLeaving = false
    let onBack: () -> Void

    init(window: WindowInfo, onBack: @escaping () -> Void) {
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
                    Text(exportMessage)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button("返回") {
                    isLeaving = true
                    Task {
                        await session.cancel()
                        onBack()
                    }
                }
                    .buttonStyle(.glass)
                    .disabled(isLeaving || session.state == .finishing)
                if session.state.canFinish {
                    Button("结束截屏") { Task { await session.finish() } }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                } else if session.state.canExport {
                    Button("复制到剪贴板") { session.copyToPasteboard() }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .help("复制最终长图，可直接粘贴到其他应用")
                    Button("保存 PNG…") { Task { await session.save() } }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .help("选择位置保存最终长图")
                }
            }
        }
        .padding(20)
        .task { await session.start() }
        .onDisappear {
            Task { await session.cancel() }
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
