import SwiftUI

/// 窗口选择器：缩略图网格，点选目标窗口
struct WindowPickerView: View {
    @ObservedObject var catalog: WindowCatalog
    @Binding var selection: WindowInfo?

    private let columns = [GridItem(.adaptive(minimum: 180), spacing: 16)]

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("选择要长截屏的窗口")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await catalog.refresh() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .disabled(catalog.isLoading)
            }

            if let error = catalog.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("打开屏幕录制设置") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
                .buttonStyle(.glass)
            }

            if catalog.isLoading {
                ProgressView("正在枚举窗口…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if catalog.windows.isEmpty && catalog.errorMessage == nil {
                ContentUnavailableView("没有可用窗口", systemImage: "macwindow.on.rectangle", description: Text("请确认其他应用有打开的窗口，然后点击刷新"))
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(catalog.windows) { window in
                            WindowCard(
                                window: window,
                                thumbnail: catalog.thumbnails[window.id],
                                isSelected: selection?.id == window.id
                            )
                            .onTapGesture { selection = window }
                        }
                    }
                    .padding(4)
                }
            }
        }
    }
}

private struct WindowCard: View {
    let window: WindowInfo
    let thumbnail: CGImage?
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if let thumbnail {
                    Image(decorative: thumbnail, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "macwindow")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 110)

            VStack(spacing: 2) {
                Text(window.appName)
                    .font(.callout.bold())
                    .lineLimit(1)
                Text(window.title.isEmpty ? "（无标题）" : window.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .glassEffect(isSelected ? .regular.tint(.accentColor.opacity(0.2)) : .regular, in: .rect(cornerRadius: 16))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(.tint, lineWidth: 2)
            }
        }
    }
}
