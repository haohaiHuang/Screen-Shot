import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "scroll")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Screen-Shot")
                .font(.largeTitle.bold())
            Text("macOS 长截屏工具")
                .foregroundStyle(.secondary)
            Button("选择窗口") {}
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(true)
                .help("M2 里程碑可用")
        }
        .padding(32)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .frame(minWidth: 420, minHeight: 280)
    }
}
