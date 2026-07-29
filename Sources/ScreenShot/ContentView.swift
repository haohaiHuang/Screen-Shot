import SwiftUI

struct ContentView: View {
    @StateObject private var catalog = WindowCatalog()
    @State private var selection: WindowInfo?
    @State private var isCapturing = false
    @State private var captureMessage: String?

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
                if let captureMessage {
                    Text(captureMessage)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Button("开始截屏") { captureAndSave() }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .disabled(selection == nil || isCapturing)
                    .help("对选中窗口静态截图并保存 PNG")
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 480)
        .task { await catalog.refresh() }
    }

    private func captureAndSave() {
        guard let window = selection, !isCapturing else { return }
        isCapturing = true
        captureMessage = nil
        Task {
            defer { isCapturing = false }
            do {
                let image = try await WindowCapture.capture(window: window)
                let name = "\(window.appName) \(window.title)".trimmingCharacters(in: .whitespaces)
                if let url = try await WindowCapture.savePNG(image, suggestedName: name) {
                    captureMessage = "已保存：\(url.lastPathComponent)（\(image.width)×\(image.height)px）"
                }
            } catch {
                captureMessage = "截屏失败：\(error.localizedDescription)"
            }
        }
    }
}
