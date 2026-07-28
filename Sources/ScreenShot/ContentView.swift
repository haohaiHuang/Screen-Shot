import SwiftUI

struct ContentView: View {
    @StateObject private var catalog = WindowCatalog()
    @State private var selection: WindowInfo?

    var body: some View {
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
                Button("开始截屏") {}
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .disabled(selection == nil)
                    .help("M3/M4 里程碑可用")
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 480)
        .task { await catalog.refresh() }
    }
}
