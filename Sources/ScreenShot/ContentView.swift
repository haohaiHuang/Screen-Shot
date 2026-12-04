import SwiftUI

package struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var catalog = WindowCatalog()
    @State private var selection: WindowInfo?
    @State private var sessionWindow: WindowInfo?

    package init() {}

    package var body: some View {
        Group {
            if let sessionWindow {
                CaptureSessionView(window: sessionWindow) {
                    await catalog.refresh()
                    selection = catalog.windows.first(where: { $0.id == sessionWindow.id })
                    self.sessionWindow = nil
                }
            } else {
                pickerView
            }
        }
        .padding(UITokens.Window.contentPadding)
        .frame(minWidth: UITokens.Window.minimumWidth, minHeight: UITokens.Window.minimumHeight)
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await catalog.refresh() }
        }
        .onReceive(catalog.$windows) { windows in
            guard let selection else { return }
            self.selection = windows.first(where: { $0.id == selection.id })
        }
    }

    private var pickerView: some View {
        VStack(spacing: UITokens.Spacing.group) {
            WindowPickerView(catalog: catalog, selection: $selection)

            HStack {
                if let selection {
                    Label(
                        "已选：\(selection.appName) — \(selection.title.isEmpty ? "（无标题）" : selection.title)",
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                } else {
                    Text("未选择窗口")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("开始截屏") { sessionWindow = selection }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .disabled(selection == nil || catalog.isLoading)
                    .help("进入捕获会话：滚动目标窗口，实时拼接长图")
            }
        }
        .task { await catalog.refresh() }
    }
}
