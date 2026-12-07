import SwiftUI

enum StatusMessageSeverity {
    case information
    case warning
    case error
    case success

    var accessibilityName: String {
        switch self {
        case .information: "信息"
        case .warning: "警告"
        case .error: "错误"
        case .success: "成功"
        }
    }

    var symbol: String {
        switch self {
        case .information: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        case .success: "checkmark.circle.fill"
        }
    }

    func color(in appearance: ColorScheme) -> Color {
        let colors =
            switch self {
            case .information: UITokens.Feedback.informationIcon
            case .warning: UITokens.Feedback.warningIcon
            case .error: UITokens.Feedback.errorIcon
            case .success: UITokens.Feedback.successIcon
            }
        return appearance == .dark ? colors.dark : colors.light
    }
}

struct StatusMessageRow: View {
    @Environment(\.colorScheme) private var appearance
    let severity: StatusMessageSeverity
    let title: String
    let detail: String?

    init(_ severity: StatusMessageSeverity, _ title: String, _ detail: String? = nil) {
        self.severity = severity
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: UITokens.Feedback.iconSpacing) {
            Image(systemName: severity.symbol)
                .foregroundStyle(severity.color(in: appearance))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: UITokens.Feedback.detailSpacing) {
                Text(title)
                    .fontWeight(.semibold)
                if let detail {
                    Text(verbatim: detail)
                        .textSelection(.enabled)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([severity.accessibilityName, title, detail].compactMap { $0 }.joined(separator: "。"))
    }
}
