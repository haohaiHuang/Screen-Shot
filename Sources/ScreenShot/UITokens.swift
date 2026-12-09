import SwiftUI

package enum UITokens {
    package enum Window {
        package static let defaultWidth: CGFloat = 720
        package static let defaultHeight: CGFloat = 560
        static let minimumWidth: CGFloat = 640
        static let minimumHeight: CGFloat = 480
        static let contentPadding: CGFloat = 20
    }

    enum Spacing {
        static let section: CGFloat = 12
        static let group: CGFloat = 16
    }

    enum Feedback {
        static let warning: Color = .orange
        static let capturing: Color = .green
        static let warningGlassTint = warning.opacity(0.12)
        static let warningRadius: CGFloat = 12
        static let warningPadding: CGFloat = 10
        static let iconSpacing: CGFloat = 8
        static let detailSpacing: CGFloat = 2
        static let scrollHintSpacing: CGFloat = 4

        static let informationIcon = (
            light: Color(red: 0.13, green: 0.36, blue: 0.66),
            dark: Color(red: 0.49, green: 0.71, blue: 1)
        )
        static let warningIcon = (
            light: Color(red: 0.55, green: 0.30, blue: 0.06),
            dark: Color(red: 1, green: 0.72, blue: 0.30)
        )
        static let errorIcon = (
            light: Color(red: 0.70, green: 0.18, blue: 0.17),
            dark: Color(red: 1, green: 0.59, blue: 0.58)
        )
        static let successIcon = (
            light: Color(red: 0.13, green: 0.44, blue: 0.23),
            dark: Color(red: 0.45, green: 0.84, blue: 0.59)
        )
    }

    enum Picker {
        static let gridColumnMinimum: CGFloat = 180
        static let gridPadding: CGFloat = 4
        static let permissionSpacing: CGFloat = 10
        static let cardSpacing: CGFloat = 8
        static let metadataSpacing: CGFloat = 2
        static let placeholderSize: CGFloat = 32
        static let thumbnailHeight: CGFloat = 110
        static let thumbnailRadius: CGFloat = 8
        static let cardHeight: CGFloat = 170
        static let cardPadding: CGFloat = 10
        static let cardRadius: CGFloat = 16
        static let selectionBorderWidth: CGFloat = 2
        static let selectionMarkSize: CGFloat = 19
        static let selectionMarkInk = Color.white
        static let selectionGlassTint = Color.accentColor.opacity(0.2)
        static let focusBorderWidth: CGFloat = 2
        static let focusColor = Color.accentColor.mix(with: .primary, by: 0.35)
        static let thumbnailSurface = Color.primary.opacity(0.06)
        static let hoverSurface = Color.accentColor.opacity(0.10)
        static let hoverBorder = Color.accentColor.opacity(0.45)
        static let hoverBorderWidth: CGFloat = 1
        static let pressedSurface = Color.accentColor.opacity(0.20)
        static let pressedBorder = Color.accentColor.opacity(0.65)
        static let pressedBorderWidth: CGFloat = 2
    }

    enum Capture {
        static let resultFeedbackMaxHeight: CGFloat = 96
        static let failureDetailWidth: CGFloat = 350
        static let saveProgressSpacing: CGFloat = 6
        static let statisticDetailSpacing: CGFloat = 4
        static let statisticLineSpacing: CGFloat = 5
        static let statisticLabelOpacity = 0.82
        static let phaseIndicatorSize: CGFloat = 13
        static let phaseFocusWidth: CGFloat = 2
        static let phaseFocusOutset: CGFloat = 3
        static let phaseFocusRadius: CGFloat = 3
        static let previewScrollStep: CGFloat = 24
    }

    enum Canvas {
        static let previewClearance: CGFloat = 6
        static let hitSurface = Color.clear
        static let readoutSpacing: CGFloat = 8
        static let readoutLabelGap: CGFloat = 4
        static let readoutPadding: CGFloat = 7
        static let readoutWidth: CGFloat = 80
        static let readoutHeight: CGFloat = 24
        static let minimumReadoutScale: CGFloat = 0.8
        static let cornerRadius: CGFloat = 6
        static let readoutSurface = Color.primary.opacity(0.045)
        static let readoutBorder = Color.primary.opacity(0.15)
        static let activeReadout = Color.accentColor.opacity(0.14)
        static let grabDistance: CGFloat = 24
        static let mask = Color.blue.opacity(0.25)
        static let boundaryWidth: CGFloat = 2
        static let activeBoundaryWidth: CGFloat = 3
        static let dragBoundaryWidth: CGFloat = 4
        static let focusWidth: CGFloat = 2
        static let focusOutset: CGFloat = 3
        static let outlineWidth: CGFloat = 1
        static let hoverOutlineWidth: CGFloat = 2
        static let handleLeadingFraction: CGFloat = 0.39
        static let handleLong: CGFloat = 24
        static let handleShort: CGFloat = 10
        static let handleInk = Color(red: 0.10, green: 0.14, blue: 0.19)
        static let dragHandle = Color.accentColor.mix(with: .black, by: 0.40)
        static let valueOffsetX: CGFloat = 54
        static let valueOffsetY: CGFloat = 20
        static let valueVerticalPadding: CGFloat = 4
        static let boundary: Color = .white
        static let boundaryShadow = Color.black.opacity(0.6)
        static let boundaryShadowRadius: CGFloat = 2
    }
}
