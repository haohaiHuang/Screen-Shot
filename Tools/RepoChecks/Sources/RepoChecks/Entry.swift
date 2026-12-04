import Foundation

@main
enum RepoChecks {
    static func main() {
        do {
            switch Array(CommandLine.arguments.dropFirst()) {
            case ["self-test"]:
                try DesignTokenLintTests.run()
            case ["design-tokens"]:
                let sources = URL(filePath: FileManager.default.currentDirectoryPath).appending(path: "Sources")
                let result = try DesignTokenLint.check(sources: sources)
                guard result.findings.isEmpty else {
                    for finding in result.findings { writeError(finding) }
                    exit(EXIT_FAILURE)
                }
                print("设计变量 lint 通过（\(result.files) 个 Swift 文件）")
            default:
                writeError("用法：RepoChecks {self-test|design-tokens}")
                exit(EXIT_FAILURE)
            }
        } catch {
            writeError(error.localizedDescription)
            exit(EXIT_FAILURE)
        }
    }

    private static func writeError(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }
}
