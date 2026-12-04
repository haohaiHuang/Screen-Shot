import Foundation
import SwiftParser
import SwiftSyntax

struct StyleFinding: Hashable {
    let line: Int
    let column: Int
    let message: String
}

enum DesignTokenLint {
    private static let tokenPath = "ScreenShot/UITokens.swift"

    static func check(sources: URL) throws -> (files: Int, findings: [String]) {
        let styleFiles = try swiftFiles(in: sources).filter { $0.relativePath != tokenPath }
        guard !styleFiles.isEmpty else {
            throw LintError.noSources(sources.path)
        }

        let findings = try styleFiles.flatMap { file in
            let source = try String(contentsOf: file.url, encoding: .utf8)
            return inspect(source).map { finding in
                "Sources/\(file.relativePath):\(finding.line):\(finding.column): error: \(finding.message) — 使用 UITokens"
            }
        }
        return (styleFiles.count, findings)
    }

    static func inspect(_ source: String) -> [StyleFinding] {
        let tree = Parser.parse(source: source)
        let bindings = LocalBindings()
        bindings.walk(tree)
        let lint = StyleVisitor(tree: tree, bindings: bindings)
        lint.walk(tree)
        return lint.findings.sorted {
            ($0.line, $0.column, $0.message) < ($1.line, $1.column, $1.message)
        }
    }

    private static func swiftFiles(in directory: URL, prefix: String = "") throws -> [(url: URL, relativePath: String)]
    {
        let files = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey])
        return try files.sorted { $0.path < $1.path }.flatMap { file in
            let type = try file.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            let path = prefix + file.lastPathComponent
            if type.isDirectory == true { return try swiftFiles(in: file, prefix: path + "/") }
            if type.isRegularFile == true && file.pathExtension == "swift" { return [(file, path)] }
            return []
        }
    }
}

enum LintError: LocalizedError {
    case noSources(String)

    var errorDescription: String? {
        switch self {
        case .noSources(let path):
            return "未在 \(path) 找到待检查的 Swift 源文件"
        }
    }
}

private final class LocalBindings: SyntaxVisitor {
    private struct Binding {
        let availableAfter: AbsolutePosition
        let value: ExprSyntax?
    }

    private var values: [SyntaxIdentifier: [String: [Binding]]] = [:]
    private(set) var imports: Set<String> = []

    init() {
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
        if let name = node.path.first?.name.text { imports.insert(name) }
        return .skipChildren
    }

    override func visit(_ node: PatternBindingSyntax) -> SyntaxVisitorContinueKind {
        if let variable = node.parent?.parent?.as(VariableDeclSyntax.self), let scope = owningScope(of: Syntax(node)) {
            let names = boundNames(in: node.pattern)
            let value =
                variable.bindingSpecifier.tokenKind == .keyword(.let)
                    && node.pattern.is(IdentifierPatternSyntax.self) ? node.initializer?.value : nil
            for name in names {
                addBinding(name, in: scope, after: node.endPositionBeforeTrailingTrivia, value: value)
            }
        }
        return .visitChildren
    }

    override func visit(_ node: GuardStmtSyntax) -> SyntaxVisitorContinueKind {
        if let scope = owningScope(of: Syntax(node)) {
            for name in boundNames(in: node.conditions) {
                addBinding(name, in: scope, after: node.endPositionBeforeTrailingTrivia, value: nil)
            }
        }
        return .visitChildren
    }

    func initializer(for expression: ExprSyntax) -> ExprSyntax? {
        let name: String
        let memberOnly: Bool
        if let reference = expression.as(DeclReferenceExprSyntax.self) {
            name = reference.baseName.text
            memberOnly = false
        } else if let member = expression.as(MemberAccessExprSyntax.self),
            member.base?.as(DeclReferenceExprSyntax.self)?.baseName.text == "self"
        {
            name = member.declName.baseName.text
            memberOnly = true
        } else {
            return nil
        }

        let position = expression.positionAfterSkippingLeadingTrivia
        var child = Syntax(expression)
        var inStoredPropertyInitializer = false
        while let scope = child.parent {
            defer { child = scope }
            if scope.is(PatternBindingSyntax.self), child.is(InitializerClauseSyntax.self),
                owningScope(of: scope)?.is(MemberBlockSyntax.self) == true
            {
                inStoredPropertyInitializer = true
            }
            if scope.is(MemberBlockSyntax.self) {
                // Limit stored-property analysis to values used from a body. Initializers do not form an alias graph.
                guard !inStoredPropertyInitializer else { return nil }
                let candidates = values[scope.id]?[name] ?? []
                return candidates.count == 1 ? candidates[0].value : nil
            }
            if memberOnly { continue }
            if scope.is(CodeBlockItemListSyntax.self) {
                let candidates = values[scope.id]?[name]?.filter { $0.availableAfter <= position } ?? []
                if !candidates.isEmpty { return candidates.count == 1 ? candidates[0].value : nil }
            }
            if shadows(name, at: scope, from: child) { return nil }
        }
        return nil
    }

    private func addBinding(_ name: String, in scope: Syntax, after position: AbsolutePosition, value: ExprSyntax?) {
        values[scope.id, default: [:]][name, default: []].append(Binding(availableAfter: position, value: value))
    }

    private func owningScope(of node: Syntax) -> Syntax? {
        var ancestor = node.parent
        while let current = ancestor {
            if current.is(CodeBlockItemListSyntax.self) || current.is(MemberBlockSyntax.self) { return current }
            ancestor = current.parent
        }
        return nil
    }

    private func shadows(_ name: String, at scope: Syntax, from child: Syntax) -> Bool {
        if let closure = scope.as(ClosureExprSyntax.self), let signature = closure.signature {
            if signature.capture?.items.contains(where: { $0.name.text == name }) == true { return true }
            switch signature.parameterClause {
            case .simpleInput(let parameters):
                return parameters.contains { $0.name.text == name }
            case .parameterClause(let clause):
                return clause.parameters.contains { ($0.secondName ?? $0.firstName).text == name }
            case nil:
                return false
            }
        }

        let parameters =
            scope.as(FunctionDeclSyntax.self)?.signature.parameterClause.parameters
            ?? scope.as(InitializerDeclSyntax.self)?.signature.parameterClause.parameters
            ?? scope.as(SubscriptDeclSyntax.self)?.parameterClause.parameters
        if let parameters {
            return parameters.contains { ($0.secondName ?? $0.firstName).text == name }
        }
        if let loop = scope.as(ForStmtSyntax.self), child.id == loop.body.id {
            return boundNames(in: loop.pattern).contains(name)
        }
        if let condition = scope.as(IfExprSyntax.self), child.id == condition.body.id {
            return boundNames(in: condition.conditions).contains(name)
        }
        if let loop = scope.as(WhileStmtSyntax.self), child.id == loop.body.id {
            return boundNames(in: loop.conditions).contains(name)
        }
        // Case and catch patterns can introduce bindings nested inside expressions.
        return scope.is(SwitchCaseSyntax.self) || scope.is(CatchClauseSyntax.self)
    }

    private func boundNames(in conditions: ConditionElementListSyntax) -> [String] {
        conditions.flatMap { condition in
            switch condition.condition {
            case .optionalBinding(let binding): return boundNames(in: binding.pattern)
            case .matchingPattern(let binding): return boundNames(in: binding.pattern)
            default: return []
            }
        }
    }

    private func boundNames(in pattern: PatternSyntax) -> [String] {
        if let identifier = pattern.as(IdentifierPatternSyntax.self) { return [identifier.identifier.text] }
        if let tuple = pattern.as(TuplePatternSyntax.self) {
            return tuple.elements.flatMap { boundNames(in: $0.pattern) }
        }
        if let binding = pattern.as(ValueBindingPatternSyntax.self) {
            return boundNames(in: binding.pattern)
        }
        return []
    }
}

private final class StyleVisitor: SyntaxVisitor {
    private static let palette: Set<String> = [
        "black", "blue", "brown", "clear", "cyan", "gray", "green", "indigo", "mint", "orange",
        "pink", "purple", "red", "teal", "white", "yellow"
    ]
    private static let colorTypes: Set<String> = [
        "Color", "SwiftUI.Color", "NSColor", "AppKit.NSColor", "UIColor", "UIKit.UIColor"
    ]
    private static let numericTypes: Set<String> = ["CGFloat", "Double", "Float", "Int"]
    private static let dimensions: Set<String> = [
        "width", "height", "minWidth", "idealWidth", "maxWidth", "minHeight", "idealHeight", "maxHeight"
    ]
    private let converter: SourceLocationConverter
    private let bindings: LocalBindings
    private(set) var findings: Set<StyleFinding> = []

    init(tree: SourceFileSyntax, bindings: LocalBindings) {
        converter = SourceLocationConverter(fileName: "", tree: tree)
        self.bindings = bindings
        super.init(viewMode: .sourceAccurate)
    }

    override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
        let name = callableName(node.calledExpression)
        if isColorConstructor(node.calledExpression) { inspectColorConstructor(node) }
        guard bindings.imports.contains("SwiftUI") else { return .visitChildren }
        for argument in node.arguments {
            let label = argument.label?.text ?? ""
            if let message = numericRule(for: name, label: label) {
                inspectNumber(argument.expression, message)
            }
            if isStyleArgument(of: name, label: label) {
                inspectStyle(argument.expression)
            }
        }
        return .visitChildren
    }

    override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
        if let base = node.base, isColorType(base), isPaletteColor(node.declName.baseName.text) {
            report(node, "直接使用了固定颜色")
        }
        return .visitChildren
    }

    override func visit(_ node: PatternBindingSyntax) -> SyntaxVisitorContinueKind {
        if let type = node.typeAnnotation?.type, isColorType(type.trimmedDescription),
            let value = node.initializer?.value
        {
            inspectStyle(value)
        }
        return .visitChildren
    }

    private func numericRule(for call: String, label: String) -> String? {
        switch call {
        case "VStack", "HStack", "LazyVStack", "LazyHStack", "LazyVGrid", "LazyHGrid", "Grid", "safeAreaInset":
            if ["spacing", "horizontalSpacing", "verticalSpacing"].contains(label) {
                return "直接指定了布局间距"
            }
        case "Spacer":
            if label == "minLength" { return "直接指定了布局间距" }
        case "lineSpacing", "listRowSpacing", "kerning", "tracking":
            if label.isEmpty { return "直接指定了文本或行间距" }
        case "padding", "safeAreaPadding", "contentMargins":
            if label.isEmpty { return "直接指定了内边距" }
        case "EdgeInsets", "EdgeInsets3D":
            if ["top", "leading", "bottom", "trailing", "front", "back"].contains(label) {
                return "直接指定了内边距"
            }
        case "frame", "defaultSize":
            if Self.dimensions.contains(label) { return "直接指定了视图尺寸" }
        case "GridItem":
            if label == "spacing" { return "直接指定了网格间距" }
        case "adaptive", "flexible", "fixed":
            if ["minimum", "maximum"].contains(label) || (call == "fixed" && label.isEmpty) {
                return "直接指定了网格尺寸"
            }
        case "RoundedRectangle", "UnevenRoundedRectangle", "RectangleCornerRadii", "rect", "cornerRadius":
            if [
                "cornerRadius", "topLeadingRadius", "bottomLeadingRadius", "bottomTrailingRadius",
                "topTrailingRadius"
            ].contains(label) || (call == "cornerRadius" && label.isEmpty) {
                return "直接指定了圆角"
            }
        case "system", "custom":
            if ["size", "fixedSize"].contains(label) { return "直接指定了字体大小" }
        case "border", "stroke", "strokeBorder", "StrokeStyle":
            if ["width", "lineWidth"].contains(label) { return "直接指定了描边宽度" }
        case "shadow", "drop", "inner":
            if ["radius", "x", "y"].contains(label) { return "直接指定了阴影尺寸或偏移" }
        default:
            break
        }
        return nil
    }

    private func isStyleArgument(of call: String, label: String) -> Bool {
        switch call {
        case "background", "backgroundStyle", "border", "fill", "foregroundColor", "foregroundStyle",
            "listRowBackground",
            "stroke", "strokeBorder", "tint", "AnyShapeStyle":
            return label.isEmpty
        case "shadow", "drop", "inner", "Stop":
            return label == "color"
        case "Gradient", "LinearGradient", "RadialGradient", "AngularGradient", "EllipticalGradient", "linearGradient",
            "radialGradient", "angularGradient", "ellipticalGradient":
            return label == "colors" || label == "stops"
        default:
            return false
        }
    }

    private func inspectNumber(_ expression: ExprSyntax, _ message: String) {
        let value = resolve(expression)
        if let branches = ternaryBranches(value) {
            for branch in branches { inspectNumber(branch, message) }
        } else if isLiteralNumber(value) {
            report(value, message)
        }
    }

    private func isLiteralNumber(_ expression: ExprSyntax) -> Bool {
        let value = resolve(expression)
        if value.is(IntegerLiteralExprSyntax.self) || value.is(FloatLiteralExprSyntax.self) { return true }
        if let prefix = value.as(PrefixOperatorExprSyntax.self) {
            return ["+", "-"].contains(prefix.operator.text) && isLiteralNumber(prefix.expression)
        }
        if let sequence = value.as(SequenceExprSyntax.self) {
            return sequence.elements.allSatisfy { element in
                if let operation = element.as(BinaryOperatorExprSyntax.self) {
                    return ["+", "-", "*", "/", "%"].contains(operation.operator.text)
                }
                return isLiteralNumber(element)
            }
        }
        if let call = value.as(FunctionCallExprSyntax.self),
            Self.numericTypes.contains(call.calledExpression.trimmedDescription),
            call.arguments.count == 1, let argument = call.arguments.first, argument.label == nil
        {
            return isLiteralNumber(argument.expression)
        }
        return false
    }

    private func inspectStyle(_ expression: ExprSyntax) {
        let value = resolve(expression)
        if let branches = ternaryBranches(value) {
            for branch in branches { inspectStyle(branch) }
        } else if let member = value.as(MemberAccessExprSyntax.self) {
            if member.base == nil && isPaletteColor(member.declName.baseName.text) {
                report(member, "直接使用了固定颜色")
            } else if let base = member.base, member.declName.baseName.text == "gradient" {
                inspectStyle(base)
            }
        } else if let call = value.as(FunctionCallExprSyntax.self),
            let member = call.calledExpression.as(MemberAccessExprSyntax.self)
        {
            if member.base == nil && member.declName.baseName.text == "init" {
                inspectColorConstructor(call)
            } else if let base = member.base {
                switch member.declName.baseName.text {
                case "opacity":
                    inspectStyle(base)
                    for argument in call.arguments {
                        inspectNumber(argument.expression, "直接指定了颜色透明度")
                    }
                case "blendMode", "shadow":
                    inspectStyle(base)
                default:
                    break
                }
            }
        } else if let array = value.as(ArrayExprSyntax.self) {
            for element in array.elements { inspectStyle(element.expression) }
        }
    }

    private func inspectColorConstructor(_ call: FunctionCallExprSyntax) {
        if call.arguments.contains(where: isLiteralColorArgument) {
            report(call, "直接构造了固定颜色")
        }
        for argument in call.arguments where ["nsColor", "uiColor", "cgColor"].contains(argument.label?.text ?? "") {
            inspectStyle(argument.expression)
        }
    }

    private func isLiteralColorArgument(_ argument: LabeledExprSyntax) -> Bool {
        let value = resolve(argument.expression)
        if argument.label == nil && value.is(StringLiteralExprSyntax.self) { return true }
        let components: Set<String> = [
            "red", "green", "blue", "white", "hue", "saturation", "brightness", "opacity",
            "alpha", "calibratedWhite", "calibratedRed", "srgbRed", "displayP3Red"
        ]
        return components.contains(argument.label?.text ?? "") && isLiteralNumber(value)
    }

    private func isColorConstructor(_ expression: ExprSyntax) -> Bool {
        if isColorType(expression) { return true }
        guard let member = expression.as(MemberAccessExprSyntax.self),
            member.declName.baseName.text == "init", let base = member.base
        else { return false }
        return isColorType(base)
    }

    private func isColorType(_ expression: ExprSyntax) -> Bool {
        isColorType(expression.trimmedDescription)
    }

    private func isColorType(_ name: String) -> Bool {
        switch name {
        case "Color":
            return bindings.imports.contains("SwiftUI")
        case "NSColor":
            return !bindings.imports.isDisjoint(with: ["AppKit", "Cocoa", "SwiftUI"])
        case "UIColor":
            return !bindings.imports.isDisjoint(with: ["UIKit", "SwiftUI"])
        default:
            return Self.colorTypes.contains(name)
        }
    }

    private func isPaletteColor(_ name: String) -> Bool {
        Self.palette.contains(name)
            || (name.hasPrefix("system") && Self.palette.contains(name.dropFirst(6).lowercased()))
    }

    private func callableName(_ expression: ExprSyntax) -> String {
        if let reference = expression.as(DeclReferenceExprSyntax.self) { return reference.baseName.text }
        return expression.as(MemberAccessExprSyntax.self)?.declName.baseName.text ?? ""
    }

    private func resolve(_ expression: ExprSyntax) -> ExprSyntax {
        if let initializer = bindings.initializer(for: expression) {
            return resolve(initializer)
        }
        if let tuple = expression.as(TupleExprSyntax.self), tuple.elements.count == 1,
            let element = tuple.elements.first, element.label == nil
        {
            return resolve(element.expression)
        }
        return expression
    }

    private func ternaryBranches(_ expression: ExprSyntax) -> [ExprSyntax]? {
        if let ternary = expression.as(TernaryExprSyntax.self) {
            return [ternary.thenExpression, ternary.elseExpression]
        }
        // SwiftParser leaves operators unfurled. Ignore the condition and inspect the branches.
        if let sequence = expression.as(SequenceExprSyntax.self),
            let ternary = sequence.elements.first(where: { $0.is(UnresolvedTernaryExprSyntax.self) })?
                .as(UnresolvedTernaryExprSyntax.self),
            let last = sequence.elements.last
        {
            return [ternary.thenExpression, last]
        }
        return nil
    }

    private func report(_ node: some SyntaxProtocol, _ message: String) {
        let location = converter.location(for: node.positionAfterSkippingLeadingTrivia)
        findings.insert(StyleFinding(line: location.line, column: location.column, message: message))
    }
}
