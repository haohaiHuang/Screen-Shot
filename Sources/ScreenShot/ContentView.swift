import SwiftUI

package struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var catalog = WindowCatalog()
    @State private var selection: WindowInfo?
    @State private var sessionWindow: WindowInfo?
    @FocusState private var pickerFocus: WindowPickerFocus?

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
            WindowPickerView(catalog: catalog, selection: $selection, focus: $pickerFocus)

            ActionBar {
                if let selection {
                    let title = selection.title.isEmpty ? "（无标题）" : selection.title
                    Label(
                        "已选：\(selection.appName) — \(title)",
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                    .help(title)
                } else {
                    Text("未选择窗口")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("设置固定区域", action: enterSetup)
                    .buttonStyle(.glassProminent)
                    .fixedSize()
                    .focused($pickerFocus, equals: .continueAction)
                    .onKeyPress(.return, phases: .down) { _ in
                        enterSetup()
                        return .handled
                    }
                    .disabled(selection == nil || catalog.isLoading)
                    .help("进入固定区域框选并等待窗口首帧")
            }
        }
        .task { await catalog.refresh() }
    }

    private func enterSetup() {
        guard !catalog.isLoading, let selection else { return }
        sessionWindow = selection
    }
}
