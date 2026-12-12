import AppKit
import ScratchpadCore
import SwiftUI
import UniformTypeIdentifiers

/// Allows dragging the floating HUD panel smoothly from the top header bar.
private struct HeaderDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DragNSView { DragNSView() }
    func updateNSView(_ nsView: DragNSView, context: Context) {}

    final class DragNSView: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

public struct SidePreviewRequest: Equatable {
    public let token: LinkToken
    public let isKeyboardMode: Bool
    public let siblingIndex: Int
    public let siblingCount: Int
    public let metadataReady: Bool
    public let thumbnailReady: Bool
    public let summaryLength: Int
}

public struct RootContainerView: View {
    @Bindable public var store: ScratchpadStore
    @Bindable public var presentation: PanelPresentationState
    public let hoverCoordinator: LinkHoverCoordinator
    public let isHostedInPopover: Bool
    public var onDesiredHeightChanged: ((CGFloat) -> Void)?
    public var onSyncSidePreview: ((SidePreviewRequest?) -> Void)?

    @Environment(\.colorScheme) private var systemColorScheme
    @State private var isDropTargeted = false
    @State private var isCmdKeyHovered = false
    @State private var isAddRowHovered = false
    @State private var isBackHovered = false
    @State private var isBrandMarkHovered = false
    @Namespace private var tabNamespace

    public init(
        store: ScratchpadStore,
        presentation: PanelPresentationState,
        hoverCoordinator: LinkHoverCoordinator = LinkHoverCoordinator(),
        isHostedInPopover: Bool = false,
        onDesiredHeightChanged: ((CGFloat) -> Void)? = nil,
        onSyncSidePreview: ((SidePreviewRequest?) -> Void)? = nil
    ) {
        self.store = store
        self.presentation = presentation
        self.hoverCoordinator = hoverCoordinator
        self.isHostedInPopover = isHostedInPopover
        self.onDesiredHeightChanged = onDesiredHeightChanged
        self.onSyncSidePreview = onSyncSidePreview
    }

    private var theme: ResolvedTheme {
        ResolvedTheme(config: store.config, colorScheme: systemColorScheme)
    }

    private var isAddingInBottomBar: Bool {
        switch store.mode {
        case .insert(.newRoot), .insert(.newSub):
            return true
        default:
            return false
        }
    }

    /// Only animate full-overlay switches (`⌘K`, `⌘,`, `?`) — never wrap inline `.insert` edits
    /// in an implicit transition that could delay `NSTextField` mounting/focus.
    private var overlayScreenKey: Int {
        switch store.mode {
        case .commandPalette: return 1
        case .appearance: return 2
        case .cheatsheet: return 3
        case .linkPicker: return 4
        default: return 0
        }
    }

    // MARK: - Floating HUD Center Motion (used strictly when `Opens At: Center`)

    private var presentationAnchor: UnitPoint {
        presentation.isMenuBarAnchored
            ? UnitPoint(x: presentation.anchorX, y: 0.0)
            : UnitPoint(x: 0.5, y: 0.14)
    }

    private var collapsedScaleX: CGFloat {
        presentation.isMenuBarAnchored ? 0.80 : 0.95
    }

    private var collapsedScaleY: CGFloat {
        presentation.isMenuBarAnchored ? 0.72 : 0.95
    }

    private var collapsedOffsetY: CGFloat {
        presentation.isMenuBarAnchored ? -22 : -8
    }

    private var geometryAnimation: Animation {
        if presentation.isPresented {
            return .spring(duration: 0.26, bounce: 0.08)
        } else {
            return .timingCurve(0.40, 0.0, 0.80, 1.0, duration: 0.14)
        }
    }

    private var opacityAnimation: Animation {
        if presentation.isPresented {
            return .easeOut(duration: 0.14)
        } else {
            return .easeIn(duration: 0.11)
        }
    }

    private var activeSidePreviewRequest: SidePreviewRequest? {
        if store.mode == .linkPicker,
           let picker = store.linkPickerState,
           picker.showPreview,
           let tok = picker.selectedLink {
            let meta = store.linkMetadataCache[tok.target]
            return SidePreviewRequest(
                token: tok,
                isKeyboardMode: true,
                siblingIndex: picker.cursor,
                siblingCount: picker.links.count,
                metadataReady: meta != nil,
                thumbnailReady: hoverCoordinator.thumbnails[tok.target] != nil,
                summaryLength: meta?.summary?.count ?? 0
            )
        }
        if store.mode == .normal,
           let tok = store.keyboardPreviewLink ?? hoverCoordinator.hoveredLink {
            let isKeyboard = store.keyboardPreviewLink != nil
            let meta = store.linkMetadataCache[tok.target]
            return SidePreviewRequest(
                token: tok,
                isKeyboardMode: isKeyboard,
                siblingIndex: store.keyboardPreviewIndex,
                siblingCount: store.keyboardPreviewSiblingCount,
                metadataReady: meta != nil,
                thumbnailReady: hoverCoordinator.thumbnails[tok.target] != nil,
                summaryLength: meta?.summary?.count ?? 0
            )
        }
        return nil
    }

    public var body: some View {
        let targetHeight = CGFloat(store.desiredPanelHeight)
        let sidePreviewReq = activeSidePreviewRequest

        Group {
            if isHostedInPopover {
                // Native NSPopover host (ToDoBar motion) + Scheme B architectural chrome bands.
                // `chromeBandFill.ignoresSafeArea()` seamlessly paints the top popover arrow to
                // match the top header band, while the middle task sheet stays full-width luminous.
                mainContentStack
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.chromeBandFill.ignoresSafeArea())
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(theme.horizonGold.opacity(isDropTargeted ? 0.75 : 0), lineWidth: 1.5)
                            .padding(3)
                            .allowsHitTesting(false)
                    )
                    .animation(.spring(duration: 0.24, bounce: 0.04), value: store.activeParent)
                    .animation(.spring(duration: 0.26, bounce: 0.12), value: store.horizon)
                    .animation(.easeOut(duration: 0.12), value: overlayScreenKey)
                    .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                        handleFileDrop(providers)
                    }
            } else {
                let topPadding = presentation.isMenuBarAnchored
                    ? PanelStageMetrics.menuBarTopGap
                    : PanelStageMetrics.centerTopPad

                ZStack(alignment: .top) {
                    Color.clear

                    panelCard
                        .padding(.top, topPadding)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
            }
        }
        .environment(hoverCoordinator)
        .preferredColorScheme(theme.enforcedColorScheme)
        .onAppear {
            hoverCoordinator.store = store
        }
        .onChange(of: store.mode) { _, newMode in
            if newMode != .normal {
                hoverCoordinator.clearHover()
            }
        }
        .onChange(of: store.activeParent) { _, _ in
            hoverCoordinator.clearHover()
        }
        .onChange(of: store.keyboardPreviewLink) { _, newToken in
            if let newToken {
                hoverCoordinator.store = store
                store.ensureMetadataLoaded(for: newToken)
                if newToken.kind == .file {
                    hoverCoordinator.ensureThumbnail(for: newToken)
                }
            }
        }
        .onChange(of: sidePreviewReq) { _, newReq in
            onSyncSidePreview?(newReq)
        }
        .onChange(of: targetHeight) { _, newHeight in
            onDesiredHeightChanged?(newHeight)
        }
    }

    private var mainContentStack: some View {
        VStack(spacing: 0) {
            if store.mode == .commandPalette {
                CommandPaletteView(store: store, theme: theme)
            } else if store.mode == .linkPicker {
                LinkPickerView(store: store, theme: theme)
            } else if store.mode == .appearance {
                AppearanceView(store: store, theme: theme)
            } else if store.mode == .cheatsheet {
                CheatsheetView(store: store, theme: theme)
            } else {
                quietTopBar

                Rectangle()
                    .fill(theme.chromeHairline)
                    .frame(height: 0.5)

                // Scheme B: Full-width pure luminous main canvas seated between top/bottom chrome bands
                // (Link preview floats cleanly beside the window via `LinkPreviewPanelController` — zero obstruction!)
                ZStack {
                    if store.activeParent == nil {
                        TaskListView(store: store, theme: theme)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    } else if let ref = store.activeParent, let parentItem = store.activeParentItem {
                        SubPageView(
                            store: store,
                            parentRef: ref,
                            item: parentItem,
                            theme: theme
                        )
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.contentCanvasFill)
                .clipped()

                Rectangle()
                    .fill(theme.chromeHairline)
                    .frame(height: 0.5)

                bottomInputBar
            }
        }
        .coordinateSpace(name: "scratchpadHost")
    }

    private var panelCard: some View {
        ZStack {
            Rectangle()
                .fill(theme.chromeBandFill)

            mainContentStack
        }
        .frame(width: presentation.cardWidth, height: presentation.cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [theme.panelTopHighlight, Color.clear],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.18)
                    ),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    isDropTargeted
                        ? AnyShapeStyle(theme.horizonGold.opacity(0.8))
                        : AnyShapeStyle(theme.glassRimGradient),
                    lineWidth: isDropTargeted ? 1.5 : 0.8
                )
                .allowsHitTesting(false)
        )
        .shadow(color: theme.panelContactShadow, radius: 2.5, x: 0, y: 1)
        .shadow(color: theme.panelAmbientShadow, radius: 20, x: 0, y: 10)
        .animation(
            presentation.isPresented ? .spring(duration: 0.28, bounce: 0.06) : nil,
            value: presentation.cardHeight
        )
        .animation(
            presentation.isPresented ? .spring(duration: 0.28, bounce: 0.06) : nil,
            value: presentation.cardWidth
        )
        .animation(.spring(duration: 0.26, bounce: 0.05), value: store.activeParent)
        .animation(.spring(duration: 0.28, bounce: 0.14), value: store.horizon)
        .animation(.easeOut(duration: 0.12), value: overlayScreenKey)
        .animation(geometryAnimation) { view in
            view
                .scaleEffect(
                    x: presentation.isPresented ? 1.0 : collapsedScaleX,
                    y: presentation.isPresented ? 1.0 : collapsedScaleY,
                    anchor: presentationAnchor
                )
                .offset(y: presentation.isPresented ? 0 : collapsedOffsetY)
        }
        .animation(opacityAnimation) { view in
            view.opacity(presentation.isPresented ? 1.0 : 0.0)
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers)
        }
    }

    // MARK: - Scheme B Architectural Top Bar (Tonal Band + Baseline-Flush Tab Indicator)

    private var quietTopBar: some View {
        ZStack {
            if !isHostedInPopover {
                HeaderDragHandle()
            }

            HStack(spacing: 18) {
                if let ref = store.activeParent, let item = store.activeParentItem {
                    Button {
                        store.popSubPage()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 9.5, weight: .medium))
                            Text(ref.horizon.label)
                                .font(theme.font(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(isBackHovered ? theme.horizonGold : theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .onHover { isBackHovered = $0 }

                    Spacer()

                    if !item.subTodos.isEmpty || store.isPinned {
                        HStack(spacing: 10) {
                            if !item.subTodos.isEmpty {
                                Text("\(item.completedSubCount)/\(item.totalSubCount)")
                                    .font(theme.font(size: 10).monospacedDigit())
                                    .foregroundStyle(theme.mutedText)
                            }
                            if store.isPinned {
                                pinIndicatorButton
                            }
                        }
                    }
                } else {
                    horizonTextTab(.today)
                    horizonTextTab(.longTerm)
                    Spacer()

                    HStack(spacing: 10) {
                        if store.isPinned {
                            pinIndicatorButton
                        }
                        brandEmblemButton
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 39)
        .background(theme.chromeBandFill)
    }

    private var pinIndicatorButton: some View {
        Button {
            store.togglePin()
        } label: {
            Image(systemName: "pin.fill")
                .font(.system(size: 10))
                .foregroundStyle(theme.horizonGold)
        }
        .buttonStyle(.plain)
        .help("Unpin (⌘⇧P)")
    }

    /// Quiet 1:1 vector Scratchpad brand mark (`3 receding capsules + active TODO bullet-dash`)
    /// seated cleanly on the right of the home header bar; clicks through to Preferences (`⌘,`).
    private var brandEmblemButton: some View {
        Button {
            store.mode = .appearance
        } label: {
            ScratchpadBrandMark(theme: theme)
                .frame(width: 17, height: 17)
                .opacity(isBrandMarkHovered ? 1.0 : 0.84)
                .scaleEffect(isBrandMarkHovered ? 1.04 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isBrandMarkHovered)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isBrandMarkHovered = $0 }
        .help("Scratchpad · Preferences (⌘,)")
    }

    private func horizonTextTab(_ target: Horizon) -> some View {
        let active = store.horizon == target
        return Button {
            withAnimation(.spring(duration: 0.26, bounce: 0.12)) {
                store.switchHorizon(target)
            }
        } label: {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(target.label)
                    .font(theme.font(size: 12.5, weight: active ? .medium : .regular))
                    .foregroundStyle(active ? theme.primaryText : theme.mutedText)
                Spacer(minLength: 0)

                // Active underline rests flush along the top bar's bottom hairline
                ZStack {
                    Color.clear.frame(height: 1.5)
                    if active {
                        Capsule(style: .continuous)
                            .fill(theme.horizonGold)
                            .frame(height: 1.5)
                            .matchedGeometryEffect(id: "horizon-underline", in: tabNamespace)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Scheme B Tonal Footer Bar (Calm at rest, crisp lifted white/charcoal input in Insert / Filter)

    private var bottomInputBar: some View {
        HStack(spacing: 8) {
            if store.mode == .filter {
                HStack(spacing: 7) {
                    Text("/")
                        .font(theme.font(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.horizonGold)
                        .frame(width: 13)

                    AutoFocusTextField(
                        text: Binding(
                            get: { store.filterQuery },
                            set: { newVal in
                                store.filterQuery = newVal
                                store.clampCursors()
                            }
                        ),
                        placeholder: "Filter tasks…",
                        font: theme.nsFont(size: 13, weight: .regular),
                        textColor: theme.nsPrimaryText,
                        placeholderColor: theme.nsMutedText,
                        onCommit: {
                            store.mode = .normal
                            store.clampCursors()
                        },
                        onCancel: {
                            store.filterQuery = ""
                            store.mode = .normal
                            store.clampCursors()
                        },
                        onEndEditingOutside: {
                            if store.mode == .filter {
                                store.mode = .normal
                                store.clampCursors()
                            }
                        }
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 19)
                }
                .padding(.horizontal, 9)
                .frame(height: 29)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(theme.inputFieldFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(theme.horizonGold.opacity(0.55), lineWidth: 0.85)
                )
            } else if isAddingInBottomBar {
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.horizonGold)

                    AutoFocusTextField(
                        text: $store.composerText,
                        placeholder: {
                            if case .insert(.newSub) = store.mode { return "Type a sub-task and press ↵" }
                            return store.activeParent == nil ? "Type a task and press ↵" : "Type a sub-task and press ↵"
                        }(),
                        font: theme.nsFont(size: 13, weight: .regular),
                        textColor: theme.nsPrimaryText,
                        placeholderColor: theme.nsMutedText,
                        onCommit: {
                            store.commitInsert(continueAdding: false)
                        },
                        onCancel: {
                            store.cancelInsert()
                        },
                        onEndEditingOutside: {
                            if isAddingInBottomBar {
                                store.commitInsert(continueAdding: false)
                            }
                        }
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 19)
                }
                .padding(.horizontal, 9)
                .frame(height: 29)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(theme.inputFieldFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(theme.horizonGold.opacity(0.55), lineWidth: 0.85)
                )
            } else {
                // NORMAL mode: quiet, receding affordance resting on the tonal footer band
                Button {
                    store.beginAddItem(atTop: false)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(isAddRowHovered ? theme.secondaryText : theme.faintGlyph)

                        if let chord = store.pendingChord {
                            Text("\(String(chord))…")
                                .font(theme.font(size: 11.5, weight: .medium))
                                .foregroundStyle(theme.horizonGold)
                        } else if let toast = store.toastMessage {
                            Text(toast)
                                .font(theme.font(size: 11.5))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(1)
                        } else if !store.filterQuery.isEmpty {
                            Text("Filtered: \(store.filterQuery)  (Esc)")
                                .font(theme.font(size: 11.5))
                                .foregroundStyle(theme.horizonGold)
                                .lineLimit(1)
                        } else {
                            Text(store.activeParent == nil ? "Add task…" : "Add sub-task…")
                                .font(theme.font(size: 12))
                                .foregroundStyle(isAddRowHovered ? theme.secondaryText : theme.mutedText)
                        }

                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isAddRowHovered = $0 }
            }

            // Quiet borderless-at-rest `⌘` emblem for Command Palette
            Button {
                store.toggleCommandPalette()
            } label: {
                Image(systemName: "command")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(isCmdKeyHovered ? theme.primaryText : theme.mutedText)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isCmdKeyHovered ? theme.elevatedSurface : .clear)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isCmdKeyHovered = $0 }
            .help("Command Palette (⌘K or :)")
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(theme.chromeBandFill)
    }

    // MARK: - Finder File Drop

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    Task { @MainActor in
                        store.appendFileLinkToFocusedOrActive(url)
                    }
                }
            }
        }
        return accepted
    }
}

/// 1:1 vector Scratchpad emblem matching the App Icon & Menu Bar mark:
/// 3 receding tonal-slate diagonal capsules + 1 accent-tinted active TODO bullet-dash (`• —`).
private struct ScratchpadBrandMark: View {
    let theme: ResolvedTheme

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 18.0
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            // Top-down Canvas +45° clockwise matches CoreGraphics -45° App Icon geometry 1:1
            context.rotate(by: .degrees(45))

            let barH: CGFloat = 1.56
            let barR: CGFloat = barH / 2
            let neutralBars: [(y: CGFloat, x: CGFloat, w: CGFloat, alpha: Double)] = [
                (-4.65, -5.6,  9.0, theme.isDark ? 0.24 : 0.22),
                (-1.55, -3.7, 10.1, theme.isDark ? 0.46 : 0.44),
                ( 1.55, -6.4, 10.1, theme.isDark ? 0.76 : 0.74)
            ]

            for bar in neutralBars {
                let rect = CGRect(x: bar.x, y: bar.y - barH / 2, width: bar.w, height: barH)
                let path = Path(roundedRect: rect, cornerRadius: barR)
                context.fill(path, with: .color(theme.primaryText.opacity(bar.alpha)))
            }

            // Active TODO register (`• —`) harmonized with the current semantic accent
            let heroH: CGFloat = 1.72
            let heroRect = CGRect(x: -2.9, y: 4.65 - heroH / 2, width: 6.5, height: heroH)
            context.fill(
                Path(roundedRect: heroRect, cornerRadius: heroH / 2),
                with: .color(theme.horizonGold.opacity(0.95))
            )

            let dotD: CGFloat = 1.88
            let dotRect = CGRect(x: -5.25 - dotD / 2, y: 4.65 - dotD / 2, width: dotD, height: dotD)
            context.fill(
                Path(ellipseIn: dotRect),
                with: .color(theme.horizonGold.opacity(0.95))
            )
        }
    }
}
