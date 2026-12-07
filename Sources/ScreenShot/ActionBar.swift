import SwiftUI

struct ActionBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: UITokens.Spacing.section) {
            content
        }
        .controlSize(.large)
    }
}
