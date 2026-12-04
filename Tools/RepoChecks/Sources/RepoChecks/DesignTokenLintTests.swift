import Foundation

enum DesignTokenLintTests {
    static func run() throws {
        let cases: [(name: String, source: String, lines: [Int])] = [
            (
                "multiline padding, spacing, fixed frame, fonts and corner radii",
                """
                VStack(spacing: 12) {
                    Circle()
                        .padding(
                            .horizontal,
                            20
                        )
                        .frame(width: CGFloat(40 + 12), height: UITokens.iconHeight)
                        .font(.system(size: 18))
                        .clipShape(.rect(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 2))
                }
                """,
                [1, 5, 7, 8, 9, 10, 10]
            ),
            (
                "nested glass, named palette, direct constructors and mixed ternary",
                """
                Text("status")
                    .glassEffect(flag ? .regular.tint(.accentColor.opacity(0.2)) : .regular,
                                 in: .rect(cornerRadius: 16))
                    .glassEffect(.regular.tint(.orange.opacity(0.12)), in: .capsule)
                    .foregroundStyle(failed ? .red : .secondary)
                    .fill(.blue.opacity(0.25))
                    .shadow(color: Color.black.opacity(0.6), radius: 2)
                    .background(SwiftUI.Color(red: 0.1, green: 0.2, blue: 0.3))
                    .background(Color("Blue"))
                """,
                [2, 3, 4, 4, 5, 6, 6, 7, 7, 7, 8, 9]
            ),
            (
                "local literal aliases and ternary dimensions",
                """
                var body: some View {
                    let corner = 12.0
                    let warning: Color = .orange
                    RoundedRectangle(cornerRadius: corner)
                        .fill(warning)
                        .padding(isCompact ? 4 : UITokens.regularPadding)
                }
                """,
                [2, 3, 6]
            ),
            (
                "tokens, system roles, geometry and unrelated numbers",
                """
                var body: some View {
                    let minActive = 20
                    let message = ".padding(20) .foregroundStyle(.red)"
                    // Circle().fill(.blue).padding(20)
                    VStack(spacing: UITokens.sectionSpacing) {
                        Image(decorative: image, scale: 1)
                        Text(message)
                            .font(.headline)
                            .font(.system(size: UITokens.symbolSize))
                            .foregroundStyle(.tint)
                            .foregroundStyle(flag ? .primary : .secondary)
                            .background(Color(nsColor: .windowBackgroundColor))
                            .glassEffect(.regular.tint(UITokens.selectionTint),
                                         in: .rect(cornerRadius: UITokens.cornerRadius))
                            .frame(width: rect.width, height: max(h - t - b, 0))
                            .frame(minWidth: UITokens.minWidth, maxWidth: .infinity)
                            .opacity(flag ? 1 : 0)
                            .lineLimit(2)
                    }
                }
                """,
                []
            ),
            (
                "grid, edge insets, default window size and semantic token opacity",
                """
                let columns = [GridItem(.adaptive(minimum: 180), spacing: 16)]
                let rows = [GridItem(.fixed(36))]
                WindowGroup {
                    Text("title").padding(EdgeInsets(top: 4, leading: UITokens.leading,
                                                    bottom: 4, trailing: UITokens.trailing))
                        .background(UITokens.selectedColor.opacity(0.5))
                }.defaultSize(width: 720, height: 560)
                """,
                [1, 1, 2, 4, 5, 6, 7, 7]
            ),
            (
                "enclosing member constants and captured local constants",
                """
                struct Picker: View {
                    let dynamic: CGFloat
                    var body: some View {
                        let contentSpacing: CGFloat = 18
                        return VStack {
                            Text("one").padding(cardSpacing)
                            Text("two").padding(self.cardInset)
                            Text("three").padding(contentSpacing)
                            Text("dynamic").padding(dynamic)
                        }
                    }
                    private let cardSpacing: CGFloat = 12
                    private let cardInset: CGFloat = 14
                }
                """,
                [4, 12, 13]
            ),
            (
                "local shadowing, function parameters and closure parameters",
                """
                struct Picker: View {
                    private let padding: CGFloat = 12
                    func label(inset padding: CGFloat) -> some View {
                        VStack {
                            Text("parameter").padding(padding)
                        }
                    }
                    var body: some View {
                        let width: CGFloat = 80
                        return VStack {
                            let width = model.width
                            Text("local").frame(width: width)
                            ForEach(model.items) { (padding: CGFloat) in
                                Text("typed").padding(padding)
                            }
                            ForEach(model.items) { padding in
                                Text("shorthand").padding(padding)
                            }
                            ForEach(model.items) { [padding = model.inset] item in
                                Text("capture").padding(padding)
                            }
                        }
                    }
                }
                """,
                []
            ),
            (
                "inferred colors and literal bridged colors",
                """
                struct Picker: View {
                    private let color: Color = .init(red: 1, green: 0.5, blue: 0)
                    var body: some View {
                        Text("title").foregroundStyle(Color(nsColor: .orange))
                            .background(Color(nsColor: .windowBackgroundColor))
                            .tint(.init(white: 1))
                    }
                }
                """,
                [2, 4, 6]
            )
        ]

        for example in cases {
            let findings = DesignTokenLint.inspect("import SwiftUI\n" + example.source)
            guard findings.map({ $0.line - 1 }) == example.lines else {
                let actual = findings.map { "\($0.line - 1):\($0.column) \($0.message)" }.joined(separator: "\n")
                throw LintTestError.failed("\(example.name) 预期行 \(example.lines)，实际：\n\(actual)")
            }
        }
        try checkFileScope()
        try checkImportScope()
        print("设计变量 lint 自测通过（\(cases.count + 2) 组）")
    }

    private static func checkImportScope() throws {
        let source = """
            import AppKit
            Encoder.frame(width: 8, height: 4)
            let color = NSColor.orange
            let appearance = NSColor.windowBackgroundColor
            let exact = AppKit.NSColor(red: 1, green: 0.5, blue: 0, alpha: 1)
            """
        guard DesignTokenLint.inspect(source).map(\.line) == [3, 5] else {
            throw LintTestError.failed("未导入 SwiftUI 时只应检查明确的颜色类型")
        }
    }

    private static func checkFileScope() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sources = directory.appending(path: "Sources")
        do {
            _ = try DesignTokenLint.check(sources: sources)
            throw LintTestError.failed("缺少源目录时必须失败")
        } catch let error as NSError where error.domain == NSCocoaErrorDomain {
            // Foundation reports an unreadable or missing source directory.
        }

        let tokenFile = sources.appending(path: "ScreenShot/UITokens.swift")
        try FileManager.default.createDirectory(
            at: tokenFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "import SwiftUI\nlet attention = Color.orange".write(to: tokenFile, atomically: true, encoding: .utf8)
        do {
            _ = try DesignTokenLint.check(sources: sources)
            throw LintTestError.failed("只有 token 声明文件时必须失败")
        } catch LintError.noSources {
        }

        let viewFile = sources.appending(path: "ScreenShot/View.swift")
        try "import SwiftUI\nCircle().foregroundStyle(.red)".write(to: viewFile, atomically: true, encoding: .utf8)
        let result = try DesignTokenLint.check(sources: sources)
        guard result.files == 1, result.findings.count == 1,
            result.findings[0].hasPrefix("Sources/ScreenShot/View.swift:2:")
        else {
            throw LintTestError.failed("只应排除 token 声明文件，并为其他源文件提供位置")
        }
    }
}

private enum LintTestError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}
