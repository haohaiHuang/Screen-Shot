import CapturePermission
import SwiftUI

/// 窗口选择器：缩略图网格，点选目标窗口
struct WindowPickerView: View {
    @ObservedObject var catalog: WindowCatalog
    @Binding var selection: WindowInfo?

    private let columns = [
        GridItem(.adaptive(minimum: UITokens.Picker.gridColumnMinimum), spacing: UITokens.Spacing.group)
    ]

    var body: some View {
        VStack(spacing: UITokens.Spacing.section) {
            HStack(alignment: .firstTextBaseline) {
                Text("选择要长截屏的窗口")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await catalog.refresh() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(catalog.isLoading || !catalog.permissionState.canEnumerateWindows)
            }

            if catalog.permissionState == .denied {
                permissionRequiredView
            }

            if catalog.isLoading || catalog.permissionState == .checking {
                ProgressView(
                    catalog.permissionState == .checking
                        ? "正在检查屏幕录制权限…"
                        : "正在枚举窗口…"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if catalog.permissionState == .denied {
                Spacer()
            } else if case .enumerationFailed(let reason) = catalog.issue {
                ViewThatFits(in: .vertical) {
                    directoryFailure(reason)
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView { directoryFailure(reason) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if catalog.windows.isEmpty {
                ContentUnavailableView(
                    "没有可用窗口", systemImage: "macwindow.on.rectangle",
                    description: Text("请打开要截取的应用窗口，再点右上角「刷新」。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if case .thumbnailCaptureFailed = catalog.issue {
                    StatusMessageRow(.warning, "缩略图暂不可用", "窗口列表已读取。可以继续选择窗口，或点右上角「刷新」重试。")
                }
                ScrollView {
                    LazyVGrid(columns: columns, spacing: UITokens.Spacing.group) {
                        ForEach(catalog.windows) { window in
                            WindowCard(
                                window: window,
                                thumbnail: catalog.thumbnails[window.id],
                                isSelected: selection?.id == window.id
                            )
                            .onTapGesture { selection = window }
                        }
                    }
                    .padding(UITokens.Picker.gridPadding)
                }
            }
        }
    }

    private func directoryFailure(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: UITokens.Spacing.section) {
            StatusMessageRow(.error, "无法读取窗口列表", reason)
            StatusMessageRow(.information, "点右上角「刷新」重试")
        }
    }

    private var permissionRequiredView: some View {
        VStack(alignment: .leading, spacing: UITokens.Picker.permissionSpacing) {
            ViewThatFits(in: .vertical) {
                permissionDetails.fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    permissionDetails
                }
            }

            HStack(spacing: UITokens.Spacing.section) {
                if catalog.hasRequestedPermission {
                    Button("退出并重新打开") {
                        catalog.relaunchApplication()
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(catalog.isLoading)

                    Button("重新检查状态") {
                        Task { await catalog.recheckPermission() }
                    }
                    .buttonStyle(.glass)
                    .disabled(catalog.isLoading)
                } else {
                    Button("请求权限") {
                        Task { await catalog.requestPermission() }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(catalog.isLoading)
                }

                Button("打开屏幕录制设置") {
                    guard
                        let url = URL(
                            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
                        )
                    else { return }
                    NSWorkspace.shared.open(url)
                }
                .buttonStyle(.glass)
            }
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var permissionDetails: some View {
        VStack(alignment: .leading, spacing: UITokens.Picker.permissionSpacing) {
            StatusMessageRow(
                .warning,
                "未获得屏幕录制权限",
                catalog.hasRequestedPermission
                    ? "请在系统设置中允许本应用访问屏幕录制，然后退出并重新打开。"
                    : "需要屏幕录制权限才能读取并截取其他应用窗口。首次使用可点「请求权限」。"
            )
            if case .relaunchFailed(let detail) = catalog.issue {
                StatusMessageRow(.error, "重新打开失败", detail)
            }
            if let feedback = catalog.permissionFeedback {
                StatusMessageRow(.information, "权限检查结果", feedback)
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WindowCard: View {
    let window: WindowInfo
    let thumbnail: CGImage?
    let isSelected: Bool

    var body: some View {
        let title = window.title.isEmpty ? "（无标题）" : window.title
        VStack(spacing: UITokens.Picker.cardSpacing) {
            Group {
                if let thumbnail {
                    Image(decorative: thumbnail, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "macwindow")
                        .font(.system(size: UITokens.Picker.placeholderSize))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: UITokens.Picker.thumbnailHeight)

            VStack(spacing: UITokens.Picker.metadataSpacing) {
                Text(window.appName)
                    .font(.callout.bold())
                    .lineLimit(1)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(UITokens.Picker.cardPadding)
        .glassEffect(
            isSelected ? .regular.tint(UITokens.Picker.selectionGlassTint) : .regular,
            in: .rect(cornerRadius: UITokens.Picker.cardRadius)
        )
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: UITokens.Picker.cardRadius)
                    .strokeBorder(.tint, lineWidth: UITokens.Picker.selectionBorderWidth)
            }
        }
        .help(title)
    }
}
