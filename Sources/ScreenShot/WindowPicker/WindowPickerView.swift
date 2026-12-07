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
            } else if let error = catalog.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(UITokens.Feedback.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
            } else if catalog.windows.isEmpty && catalog.errorMessage == nil {
                ContentUnavailableView(
                    "没有可用窗口", systemImage: "macwindow.on.rectangle", description: Text("请确认其他应用有打开的窗口，然后点击刷新"))
            } else {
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
            Label {
                Text("需要屏幕录制权限才能读取并截取其他应用窗口。")
            } icon: {
                Image(systemName: "rectangle.inset.filled.and.person.filled")
                    .foregroundStyle(UITokens.Feedback.warning)
            }
            .font(.callout)

            Text(
                catalog.hasRequestedPermission
                    ? "请在系统设置中允许本应用，然后点击“退出并重新打开”使权限生效。"
                    : "首次使用可点击“请求权限”。如果系统不再弹出提示，请前往系统设置开启。"
            )
            .font(.caption)

            if let error = catalog.errorMessage {
                Label {
                    Text(error)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(UITokens.Feedback.warning)
                }
                .font(.caption)
            }
            if let feedback = catalog.permissionFeedback {
                Label(feedback, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
