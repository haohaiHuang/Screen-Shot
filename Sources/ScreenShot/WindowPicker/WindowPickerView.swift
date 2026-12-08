import CapturePermission
import SwiftUI

enum WindowPickerFocus: Hashable {
    case refresh
    case window(CGWindowID)
    case continueAction
}

/// 窗口选择器：缩略图网格，点选目标窗口
struct WindowPickerView: View {
    @ObservedObject var catalog: WindowCatalog
    @Binding var selection: WindowInfo?
    let focus: FocusState<WindowPickerFocus?>.Binding

    var body: some View {
        VStack(spacing: UITokens.Spacing.section) {
            HStack(alignment: .firstTextBaseline) {
                Text("选择要长截屏的窗口")
                    .font(.headline)
                Spacer()
                Button {
                    let restoreFocus = focus.wrappedValue == .refresh
                    Task {
                        await catalog.refresh()
                        if restoreFocus && focus.wrappedValue == nil {
                            focus.wrappedValue = .refresh
                        }
                    }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .focused(focus, equals: .refresh)
                .disabled(catalog.isLoading || !catalog.permissionState.canEnumerateWindows)
            }

            if catalog.permissionState == .denied {
                permissionRequiredView
            }

            if catalog.isLoading || catalog.permissionState == .checking {
                ProgressView(
                    catalog.permissionState == .checking
                        ? "正在检查屏幕录制权限…"
                        : "正在枚举窗口…"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if catalog.permissionState == .denied {
                Spacer()
            } else if case .enumerationFailed(let reason) = catalog.issue {
                ViewThatFits(in: .vertical) {
                    directoryFailure(reason)
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView { directoryFailure(reason) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if catalog.windows.isEmpty {
                ContentUnavailableView(
                    "没有可用窗口", systemImage: "macwindow.on.rectangle",
                    description: Text("请打开要截取的应用窗口，再点右上角「刷新」。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if case .thumbnailCaptureFailed = catalog.issue {
                    StatusMessageRow(.warning, "缩略图暂不可用", "窗口列表已读取。可以继续选择窗口，或点右上角「刷新」重试。")
                }
                WindowGrid(
                    windows: catalog.windows,
                    thumbnails: catalog.thumbnails,
                    selection: $selection,
                    focus: focus
                )
            }
        }
    }

    private func directoryFailure(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: UITokens.Spacing.section) {
            StatusMessageRow(.error, "无法读取窗口列表", reason)
            StatusMessageRow(.information, "点右上角「刷新」重试")
        }
    }

    private var permissionRequiredView: some View {
        VStack(alignment: .leading, spacing: UITokens.Picker.permissionSpacing) {
            ViewThatFits(in: .vertical) {
                permissionDetails.fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    permissionDetails
                }
            }

            HStack(spacing: UITokens.Spacing.section) {
                if catalog.hasRequestedPermission {
                    Button("退出并重新打开") {
                        catalog.relaunchApplication()
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(catalog.isLoading)

                    Button("重新检查状态") {
                        Task { await catalog.recheckPermission() }
                    }
                    .buttonStyle(.glass)
                    .disabled(catalog.isLoading)
                } else {
                    Button("请求权限") {
                        Task { await catalog.requestPermission() }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(catalog.isLoading)
                }

                Button("打开屏幕录制设置") {
                    guard
                        let url = URL(
                            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
                        )
                    else { return }
                    NSWorkspace.shared.open(url)
                }
                .buttonStyle(.glass)
            }
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var permissionDetails: some View {
        VStack(alignment: .leading, spacing: UITokens.Picker.permissionSpacing) {
            StatusMessageRow(
                .warning,
                "未获得屏幕录制权限",
                catalog.hasRequestedPermission
                    ? "请在系统设置中允许本应用访问屏幕录制，然后退出并重新打开。"
                    : "需要屏幕录制权限才能读取并截取其他应用窗口。首次使用可点「请求权限」。"
            )
            if case .relaunchFailed(let detail) = catalog.issue {
                StatusMessageRow(.error, "重新打开失败", detail)
            }
            if let feedback = catalog.permissionFeedback {
                StatusMessageRow(.information, "权限检查结果", feedback)
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WindowGrid: View {
    let windows: [WindowInfo]
    let thumbnails: [CGWindowID: CGImage]
    @Binding var selection: WindowInfo?
    let focus: FocusState<WindowPickerFocus?>.Binding

    @State private var preferredColumn: Int?
    @State private var navigationTarget: CGWindowID?
    @State private var pressedWindow: CGWindowID?

    private var focusedWindow: CGWindowID? {
        if case .window(let id) = focus.wrappedValue { return id }
        return nil
    }

    private var entryWindow: CGWindowID? { selection?.id ?? windows.first?.id }
    private var cellPadding: CGFloat { UITokens.Picker.gridPadding }
    private var cellSpacing: CGFloat { UITokens.Spacing.group - 2 * cellPadding }

    var body: some View {
        GeometryReader { geometry in
            let columnCount = max(
                1,
                Int((geometry.size.width + cellSpacing) / (UITokens.Picker.gridColumnMinimum + UITokens.Spacing.group))
            )
            let columnWidth = (geometry.size.width + cellSpacing) / CGFloat(columnCount) - UITokens.Spacing.group
            ScrollViewReader { scroll in
                ScrollView {
                    Grid(alignment: .leading, horizontalSpacing: cellSpacing, verticalSpacing: cellSpacing) {
                        ForEach(Array(stride(from: 0, to: windows.count, by: columnCount)), id: \.self) { rowStart in
                            GridRow {
                                ForEach(windows[rowStart..<min(rowStart + columnCount, windows.count)]) { window in
                                    card(for: window, width: columnWidth, columns: columnCount)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: focusedWindow) { _, window in
                    pressedWindow = nil
                    if let window {
                        // The scroll target includes the complete focus ring.
                        scroll.scrollTo(window)
                        if navigationTarget == window { navigationTarget = nil }
                    } else {
                        preferredColumn = nil
                        if let entryWindow { scroll.scrollTo(entryWindow) }
                    }
                }
                .onChange(of: entryWindow, initial: true) { _, entry in
                    if focusedWindow == nil, let entry { scroll.scrollTo(entry) }
                }
                .onChange(of: navigationTarget) { _, target in
                    guard let target else { return }
                    // Enable the destination before transferring the native focus.
                    scroll.scrollTo(target)
                    focus.wrappedValue = .window(target)
                }
                .onChange(of: columnCount) { preferredColumn = nil }
            }
        }
    }

    private func card(for window: WindowInfo, width: CGFloat, columns: Int) -> some View {
        WindowCard(
            window: window,
            thumbnail: thumbnails[window.id],
            width: max(0, width),
            isSelected: selection?.id == window.id,
            isFocused: focusedWindow == window.id,
            isKeyPressed: pressedWindow == window.id
        ) {
            if NSApp.currentEvent?.type == .leftMouseUp || NSApp.currentEvent?.type == .leftMouseDown {
                focus.wrappedValue = nil
            }
            selection = window
        }
        .focusable(
            focusedWindow == window.id || (navigationTarget ?? (focusedWindow == nil ? entryWindow : nil)) == window.id,
            interactions: .activate
        )
        .focused(focus, equals: .window(window.id))
        .focusEffectDisabled()
        .onKeyPress(.space, phases: [.down, .up]) { press in
            guard press.modifiers.intersection([.command, .control, .option, .shift]).isEmpty else {
                return .ignored
            }
            if press.phase == .down {
                pressedWindow = window.id
            } else if pressedWindow == window.id {
                pressedWindow = nil
                selection = window
            }
            return .handled
        }
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .return]) { press in
            guard press.modifiers.intersection([.command, .control, .option, .shift]).isEmpty else {
                return .ignored
            }
            if press.key != .return, let index = windows.firstIndex(where: { $0.id == window.id }) {
                move(press.key, from: index, columns: columns)
            }
            return .handled
        }
        .padding(cellPadding)
        .id(window.id)
    }

    private func move(_ key: KeyEquivalent, from index: Int, columns: Int) {
        let column = index % columns
        let rowStart = index - column
        let destination: Int
        switch key {
        case .leftArrow, .rightArrow:
            preferredColumn = nil
            let next = index + (key == .leftArrow ? -1 : 1)
            guard next >= rowStart, next < min(rowStart + columns, windows.count) else { return }
            destination = next
        case .upArrow, .downArrow:
            let targetColumn = preferredColumn ?? column
            preferredColumn = targetColumn
            let nextRow = rowStart + (key == .upArrow ? -columns : columns)
            guard windows.indices.contains(nextRow) else { return }
            destination = min(nextRow + targetColumn, windows.count - 1)
        default:
            return
        }
        navigationTarget = windows[destination].id
    }
}

private struct WindowCard: View {
    let window: WindowInfo
    let thumbnail: CGImage?
    let width: CGFloat
    let isSelected: Bool
    let isFocused: Bool
    let isKeyPressed: Bool
    let select: () -> Void

    @State private var isHovered = false

    var body: some View {
        let title = window.title.isEmpty ? "（无标题）" : window.title
        let name = "\(window.appName) — \(title)"
        VStack(spacing: UITokens.Picker.cardSpacing) {
            RoundedRectangle(cornerRadius: UITokens.Picker.thumbnailRadius)
                .fill(UITokens.Picker.thumbnailSurface)
                .frame(height: UITokens.Picker.thumbnailHeight)
                .overlay {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    } else {
                        Image(systemName: "macwindow")
                            .font(.system(size: UITokens.Picker.placeholderSize))
                            .foregroundStyle(.secondary)
                    }
                }

            VStack(spacing: UITokens.Picker.metadataSpacing) {
                Text(window.appName)
                    .font(.callout.bold())
                    .lineLimit(1)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(UITokens.Picker.cardPadding)
        .frame(width: width, height: UITokens.Picker.cardHeight)
        .modifier(
            WindowCardSurface(
                width: width,
                isSelected: isSelected,
                isFocused: isFocused,
                isHovered: isHovered,
                isKeyPressed: isKeyPressed,
                select: select
            )
        )
        .onHover { isHovered = $0 }
        // The representation exports the native button without a second keyboard stop.
        .accessibilityRepresentation {
            Button(name, action: select)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .help(name)
        }
        .help(name)
    }
}

private struct WindowCardSurface: ViewModifier {
    let width: CGFloat
    let isSelected: Bool
    let isFocused: Bool
    let isHovered: Bool
    let isKeyPressed: Bool
    let select: () -> Void

    @GestureState private var isPressed = false

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: UITokens.Picker.cardRadius) }
    private var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: UITokens.Picker.cardHeight) }

    func body(content: Content) -> some View {
        content
            .glassEffect(
                isSelected ? .regular.tint(UITokens.Picker.selectionGlassTint) : .regular,
                in: shape
            )
            .overlay {
                if isPressed || isKeyPressed {
                    shape.fill(UITokens.Picker.pressedSurface).allowsHitTesting(false)
                } else if isHovered {
                    shape.fill(UITokens.Picker.hoverSurface).allowsHitTesting(false)
                }
            }
            .overlay {
                if isSelected {
                    shape.strokeBorder(.tint, lineWidth: UITokens.Picker.selectionBorderWidth)
                        .allowsHitTesting(false)
                } else if isPressed || isKeyPressed {
                    shape.strokeBorder(UITokens.Picker.pressedBorder, lineWidth: UITokens.Picker.pressedBorderWidth)
                        .allowsHitTesting(false)
                } else if isHovered {
                    shape.strokeBorder(UITokens.Picker.hoverBorder, lineWidth: UITokens.Picker.hoverBorderWidth)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: UITokens.Picker.selectionMarkSize, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(UITokens.Picker.selectionMarkInk, Color.accentColor)
                        .padding(UITokens.Picker.cardPadding)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: UITokens.Picker.cardRadius + UITokens.Picker.gridPadding)
                        .strokeBorder(UITokens.Picker.focusColor, lineWidth: UITokens.Picker.focusBorderWidth)
                        .padding(-UITokens.Picker.gridPadding)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(.interaction, shape)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressed) { value, pressed, _ in
                        pressed = shape.path(in: bounds).contains(value.location)
                    }
                    .onEnded { value in
                        if shape.path(in: bounds).contains(value.location) {
                            select()
                        }
                    }
            )
    }
}
