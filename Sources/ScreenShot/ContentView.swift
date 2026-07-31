import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var catalog = WindowCatalog()
    @State private var selection: WindowInfo?
    @State private var sessionWindow: WindowInfo?

    var body: some View {
        Group {
            if let sessionWindow {
                CaptureSessionView(window: sessionWindow) {
                    self.sessionWindow = nil
                    Task { await catalog.refresh() }
                }
            } else {
                pickerView
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 480)
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await catalog.refresh() }
        }
        .onChange(of: catalog.windows) { _, windows in
            guard let selection else { return }
            if !windows.contains(where: { $0.id == selection.id }) {
                self.selection = nil
            }
        }
    }

    private var pickerView: some View {
        VStack(spacing: 16) {
            WindowPickerView(catalog: catalog, selection: $selection)

            HStack {
                if let selection {
                    Label("已选：\(selection.appName) — \(selection.title.isEmpty ? "（无标题）" : selection.title)",
                          systemImage: "checkmark.circle.fill")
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
                    .disabled(selection == nil)
                    .help("进入捕获会话：滚动目标窗口，实时拼接长图")
            }
        }
        .task { await catalog.refresh() }
    }
}
