import AppKit
import Observation
import QuartzCore
import ScratchpadCore
import SwiftUI

/// Fixed transparent stage geometry surrounding the side inspector card.
/// The backing `NSPanel` keeps constant dimensions while open so `j`/`k` browsing runs
/// with zero AppKit `NSWindow.setFrame` resize jitter, and open/close runs purely on a
/// dedicated `CALayer` inside WindowServer (`QuartzCore`) at locked 120Hz.
private enum SidePreviewStageMetrics {
    static let cardWidth: CGFloat = 280
    static let gap: CGFloat = 7
    /// Generous outer shadow room on the side facing away from Scratchpad.
    static let outerShadowPad: CGFloat = 26
    /// Overlap on the Scratchpad-facing side: extends `tuckOverlapPad - gap` (53pt) physically
    /// *behind* Scratchpad (`ordered: .below`) so the card glides a full 42pt cleanly out of
    /// and back behind Scratchpad's bezel without ever clipping shadows or edges.
    static let tuckOverlapPad: CGFloat = 60
    static let topShadowPad: CGFloat = 14
    static let bottomShadowPad: CGFloat = 32
    static let maxStageCardHeight: CGFloat = 356

    static let stageWidth: CGFloat = outerShadowPad + cardWidth + tuckOverlapPad
    static let stageHeight: CGFloat = topShadowPad + maxStageCardHeight + bottomShadowPad
    static let slideDistance: CGFloat = 42
}

/// Live observable content model hosted inside the single persistent `NSHostingView`.
/// Presentation transform & opacity are driven directly on the outer `cardMotionView.layer`
/// via Core Animation so open/close never triggers SwiftUI layout or shadow re-rasterization.
@MainActor
@Observable
private final class SidePreviewViewModel {
    var docksOnLeft: Bool = true
    var maxCardHeight: CGFloat = 340
    var allowHeightAnimation: Bool = false

    var token: LinkToken? = nil
    var metadata: LinkPreviewMetadata? = nil
    var thumbnail: NSImage? = nil
    var isLoading: Bool = false
    var isKeyboardMode: Bool = false
    var siblingIndex: Int = 0
    var siblingCount: Int = 0
    var config: AppConfig = AppConfig()

    var layoutSignature: String {
        "\(token?.target ?? "")|\(metadata?.title?.count ?? 0)|\(metadata?.summary?.count ?? 0)|\(thumbnail != nil)|\(isLoading)"
    }
}

/// Non-activating, click-through transparent `NSPanel` attached as a child window directly
/// *behind* Scratchpad (`ordered: .below`).
@MainActor
private final class CompanionPreviewPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Manages Scratchpad's Fixed-Anchor 120Hz Sliding Companion Inspector Card:
/// - Flush-top aligned with Scratchpad (`39pt` twin header sightline, `7pt` tight architectural gap)
/// - Open (`gp` / hover): genuine hardware `CASpringAnimation` emerging smoothly from behind Scratchpad
/// - Close (`gp` / `Esc` / `←`): silky ease-out `CABasicAnimation` tucking back behind Scratchpad with
///   exact `CATransaction.setCompletionBlock` (zero premature cut-off, zero frame-drop stutter)
/// - Mid-flight reversals pick up smoothly from `layer.presentation()` at exact sub-pixel coordinates
@MainActor
public final class LinkPreviewPanelController {
    private static let transformAnimKey = "sidePreviewTransform"
    private static let opacityAnimKey = "sidePreviewOpacity"

    private let store: ScratchpadStore
    private let hoverCoordinator: LinkHoverCoordinator
    private let viewModel = SidePreviewViewModel()
    private let panel: CompanionPreviewPanel
    private let stageRootView: NSView
    /// Plain AppKit layer container strictly owned by Core Animation (SwiftUI never overwrites its transform/opacity).
    private let cardMotionView: NSView
    private let hostingView: NSHostingView<SidePreviewStageView>

    private weak var attachedHostWindow: NSWindow?
    private var animationGeneration: UInt64 = 0
    private var isDismissing: Bool = false

    public init(store: ScratchpadStore, hoverCoordinator: LinkHoverCoordinator) {
        self.store = store
        self.hoverCoordinator = hoverCoordinator
        self.viewModel.config = store.config

        let stageBounds = NSRect(
            x: 0,
            y: 0,
            width: SidePreviewStageMetrics.stageWidth,
            height: SidePreviewStageMetrics.stageHeight
        )
        self.panel = CompanionPreviewPanel(contentRect: stageBounds)

        self.stageRootView = NSView(frame: stageBounds)
        self.stageRootView.wantsLayer = true
        self.stageRootView.layer?.backgroundColor = NSColor.clear.cgColor
        self.stageRootView.layer?.masksToBounds = false

        self.cardMotionView = NSView(frame: stageBounds)
        self.cardMotionView.wantsLayer = true
        self.cardMotionView.layer?.backgroundColor = NSColor.clear.cgColor
        self.cardMotionView.layer?.masksToBounds = false
        self.cardMotionView.autoresizingMask = [.width, .height]

        self.hostingView = NSHostingView(rootView: SidePreviewStageView(model: viewModel))
        self.hostingView.sizingOptions = []
        self.hostingView.frame = stageBounds
        self.hostingView.autoresizingMask = [.width, .height]
        self.hostingView.wantsLayer = true
        self.hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        self.cardMotionView.addSubview(self.hostingView)
        self.stageRootView.addSubview(self.cardMotionView)
        self.panel.contentView = self.stageRootView
    }

    public var isShown: Bool {
        panel.isVisible && !isDismissing
    }

    public func applyAppearance(_ appearance: NSAppearance?) {
        panel.appearance = appearance
        viewModel.config = store.config
    }

    public func sync(
        token: LinkToken?,
        isKeyboardMode: Bool,
        siblingIndex: Int,
        siblingCount: Int,
        hostWindow: NSWindow?,
        hostCardScreenRect: NSRect?,
        preferLeft: Bool
    ) {
        guard let token,
              let hostWindow,
              hostWindow.isVisible,
              let hostCardScreenRect,
              hostCardScreenRect.width > 50 else {
            hide(animated: true)
            return
        }

        store.ensureMetadataLoaded(for: token)
        if token.kind == .file {
            hoverCoordinator.ensureThumbnail(for: token)
        }

        let placement = computeStagePlacement(
            hostCardScreen: hostCardScreenRect,
            preferLeft: preferLeft,
            screen: hostWindow.screen ?? NSScreen.main
        )

        let wasInterruptingDismiss = panel.isVisible && isDismissing
        let isAlreadyVisible = panel.isVisible && !isDismissing && attachedHostWindow === hostWindow

        // Populate live `@Observable` model in place (zero SwiftUI hierarchy teardown)
        viewModel.allowHeightAnimation = isAlreadyVisible
        viewModel.docksOnLeft = placement.docksOnLeft
        viewModel.maxCardHeight = placement.maxCardHeight
        viewModel.token = token
        viewModel.metadata = store.linkMetadataCache[token.target]
        viewModel.thumbnail = hoverCoordinator.thumbnails[token.target]
        viewModel.isLoading = store.loadingMetadataTargets.contains(token.target)
        viewModel.isKeyboardMode = isKeyboardMode
        viewModel.siblingIndex = siblingIndex
        viewModel.siblingCount = siblingCount
        viewModel.config = store.config

        // Fast path: already docked cleanly beside this host -> 0 window moves on `j`/`k`!
        if isAlreadyVisible {
            if abs(panel.frame.origin.x - placement.stageFrame.origin.x) > 0.5
                || abs(panel.frame.origin.y - placement.stageFrame.origin.y) > 0.5 {
                panel.setFrame(placement.stageFrame, display: false)
            }
            return
        }

        animationGeneration &+= 1
        let gen = animationGeneration
        isDismissing = false

        if wasInterruptingDismiss && attachedHostWindow === hostWindow {
            // Interruptible physics: cancel close completion and reverse smoothly from exact live presentationLayer
            if abs(panel.frame.origin.x - placement.stageFrame.origin.x) > 0.5
                || abs(panel.frame.origin.y - placement.stageFrame.origin.y) > 0.5 {
                panel.setFrame(placement.stageFrame, display: false)
            }
            animateOpen(docksOnLeft: placement.docksOnLeft, fromLivePresentation: true, generation: gen)
            return
        }

        // Cold open: pre-layout SwiftUI card & snap motionLayer to tucked/0-opacity state before ordering on screen
        detachFromHostIfNeeded()
        panel.appearance = hostWindow.appearance ?? panel.appearance
        panel.level = hostWindow.level
        panel.setFrame(placement.stageFrame, display: true)
        hostingView.layoutSubtreeIfNeeded()

        if let layer = cardMotionView.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAllAnimations()
            layer.transform = Self.tuckedTransform(docksOnLeft: placement.docksOnLeft)
            layer.opacity = 0.0
            CATransaction.commit()
        }

        panel.order(.below, relativeTo: hostWindow.windowNumber)
        hostWindow.addChildWindow(panel, ordered: .below)
        attachedHostWindow = hostWindow

        // Commit initial hidden/tucked frame to WindowServer (1 display frame so SwiftUI renders the
        // card texture into `hostingView` at opacity 0 before the 120Hz spring emerges cleanly).
        CATransaction.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [weak self] in
            guard let self, self.animationGeneration == gen else { return }
            self.animateOpen(docksOnLeft: placement.docksOnLeft, fromLivePresentation: false, generation: gen)
        }
    }

    public func hide(animated: Bool) {
        if animated && isDismissing {
            return
        }
        animationGeneration &+= 1
        let gen = animationGeneration

        guard panel.isVisible else {
            isDismissing = false
            detachFromHostIfNeeded()
            viewModel.allowHeightAnimation = false
            viewModel.token = nil
            return
        }

        if !animated {
            isDismissing = false
            viewModel.allowHeightAnimation = false
            if let layer = cardMotionView.layer {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.removeAllAnimations()
                layer.opacity = 0.0
                CATransaction.commit()
            }
            detachAndOrderOut()
            viewModel.token = nil
            return
        }

        isDismissing = true
        viewModel.allowHeightAnimation = false
        animateClose(docksOnLeft: viewModel.docksOnLeft, generation: gen)
    }

    // MARK: - Core Animation 120Hz Motion Engine

    private func animateOpen(docksOnLeft: Bool, fromLivePresentation: Bool, generation: UInt64) {
        guard let layer = cardMotionView.layer else { return }

        let startTransform: CATransform3D
        let startOpacity: Float
        if fromLivePresentation, let pres = layer.presentation() {
            startTransform = pres.transform
            startOpacity = pres.opacity
        } else {
            startTransform = Self.tuckedTransform(docksOnLeft: docksOnLeft)
            startOpacity = 0.0
        }

        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.animationGeneration == generation, !self.isDismissing else { return }
            self.viewModel.allowHeightAnimation = true
        }

        let spring = CASpringAnimation(keyPath: "transform")
        spring.mass = 1.0
        spring.stiffness = 420
        spring.damping = 35
        spring.initialVelocity = 2.0
        spring.fromValue = NSValue(caTransform3D: startTransform)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.duration = spring.settlingDuration
        spring.fillMode = .backwards

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.duration = 0.15
        fade.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        fade.fromValue = startOpacity
        fade.toValue = Float(1.0)
        fade.fillMode = .backwards

        // Commit final model values without implicit CA overrides before attaching explicit animations
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = CATransform3DIdentity
        layer.opacity = 1.0
        CATransaction.commit()

        layer.add(spring, forKey: Self.transformAnimKey)
        layer.add(fade, forKey: Self.opacityAnimKey)
        CATransaction.commit()
    }

    private func animateClose(docksOnLeft: Bool, generation: UInt64) {
        guard let layer = cardMotionView.layer else {
            detachAndOrderOut()
            isDismissing = false
            viewModel.token = nil
            return
        }

        let startTransform = layer.presentation()?.transform ?? layer.transform
        let startOpacity = layer.presentation()?.opacity ?? layer.opacity
        let targetTransform = Self.tuckedTransform(docksOnLeft: docksOnLeft)

        layer.removeAnimation(forKey: Self.transformAnimKey)
        layer.removeAnimation(forKey: Self.opacityAnimKey)

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.animationGeneration == generation else { return }
            self.detachAndOrderOut()
            self.isDismissing = false
            self.viewModel.token = nil
        }

        // Fast-launch ease-out tuck: reacts on Frame 0 with zero sticky hesitation and glides
        // weightlessly behind Scratchpad's bezel until Core Animation completes every single frame.
        let slideOut = CABasicAnimation(keyPath: "transform")
        slideOut.duration = 0.175
        slideOut.timingFunction = CAMediaTimingFunction(controlPoints: 0.20, 0.92, 0.32, 1.0)
        slideOut.fromValue = NSValue(caTransform3D: startTransform)
        slideOut.toValue = NSValue(caTransform3D: targetTransform)
        slideOut.fillMode = .backwards

        let fadeOut = CABasicAnimation(keyPath: "opacity")
        fadeOut.duration = 0.145
        fadeOut.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.0, 0.72, 1.0)
        fadeOut.fromValue = startOpacity
        fadeOut.toValue = Float(0.0)
        fadeOut.fillMode = .backwards

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.transform = targetTransform
        layer.opacity = 0.0
        CATransaction.commit()

        layer.add(slideOut, forKey: Self.transformAnimKey)
        layer.add(fadeOut, forKey: Self.opacityAnimKey)
        CATransaction.commit()
    }

    /// Computes a smooth tucked transform anchored to the Scratchpad-facing vertical edge
    /// along the shared `39pt` header sightline so the card unfolds/tucks horizontally with zero vertical wobble.
    private static func tuckedTransform(docksOnLeft: Bool) -> CATransform3D {
        let tx = docksOnLeft
            ? SidePreviewStageMetrics.slideDistance
            : -SidePreviewStageMetrics.slideDistance
        let pivotX = docksOnLeft
            ? (SidePreviewStageMetrics.outerShadowPad + SidePreviewStageMetrics.cardWidth)
            : SidePreviewStageMetrics.tuckOverlapPad
        let pivotY = SidePreviewStageMetrics.stageHeight - SidePreviewStageMetrics.topShadowPad - 39

        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, tx, 0, 0)
        t = CATransform3DTranslate(t, pivotX, pivotY, 0)
        t = CATransform3DScale(t, 0.94, 0.985, 1.0)
        t = CATransform3DTranslate(t, -pivotX, -pivotY, 0)
        return t
    }

    // MARK: - Child Window Management

    private func detachFromHostIfNeeded() {
        if let host = attachedHostWindow {
            host.removeChildWindow(panel)
            attachedHostWindow = nil
        }
    }

    private func detachAndOrderOut() {
        detachFromHostIfNeeded()
        panel.orderOut(nil)
    }

    // MARK: - Fixed-Anchor Flush-Top Stage Geometry

    private struct StagePlacement {
        let stageFrame: NSRect
        let docksOnLeft: Bool
        let maxCardHeight: CGFloat
    }

    private func computeStagePlacement(
        hostCardScreen: NSRect,
        preferLeft: Bool,
        screen: NSScreen?
    ) -> StagePlacement {
        let visible = screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let neededWidth = SidePreviewStageMetrics.cardWidth + SidePreviewStageMetrics.gap + 8
        let leftSpace = hostCardScreen.minX - visible.minX
        let rightSpace = visible.maxX - hostCardScreen.maxX

        let docksOnLeft: Bool
        if preferLeft {
            docksOnLeft = leftSpace >= neededWidth || leftSpace >= rightSpace
        } else {
            docksOnLeft = !(rightSpace >= neededWidth || rightSpace >= leftSpace)
        }

        let cardMinX: CGFloat
        let stageMinX: CGFloat
        if docksOnLeft {
            cardMinX = round(hostCardScreen.minX - SidePreviewStageMetrics.gap - SidePreviewStageMetrics.cardWidth)
            stageMinX = cardMinX - SidePreviewStageMetrics.outerShadowPad
        } else {
            cardMinX = round(hostCardScreen.maxX + SidePreviewStageMetrics.gap)
            stageMinX = cardMinX - SidePreviewStageMetrics.tuckOverlapPad
        }

        // Flush-top alignment with Scratchpad's visible top bezel (exact twin 39pt header sightline)
        let cardMaxY = round(min(hostCardScreen.maxY, visible.maxY))
        let stageTopY = cardMaxY + SidePreviewStageMetrics.topShadowPad
        let stageOriginY = stageTopY - SidePreviewStageMetrics.stageHeight

        let maxCardHeight = round(
            min(
                SidePreviewStageMetrics.maxStageCardHeight,
                max(288, hostCardScreen.height)
            )
        )

        return StagePlacement(
            stageFrame: NSRect(
                x: stageMinX,
                y: stageOriginY,
                width: SidePreviewStageMetrics.stageWidth,
                height: SidePreviewStageMetrics.stageHeight
            ),
            docksOnLeft: docksOnLeft,
            maxCardHeight: maxCardHeight
        )
    }
}

/// Static SwiftUI surface hosted inside `cardMotionView`.
/// Presentation transform & opacity live on Core Animation's `CALayer`, so SwiftUI only handles
/// crisp editorial rendering and in-place crossfades when switching items via `j`/`k`.
private struct SidePreviewStageView: View {
    @Bindable var model: SidePreviewViewModel
    @Environment(\.colorScheme) private var systemColorScheme

    private var theme: ResolvedTheme {
        ResolvedTheme(config: model.config, colorScheme: systemColorScheme)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear

            if let token = model.token {
                cardContainer(for: token)
                    .padding(
                        .leading,
                        model.docksOnLeft
                            ? SidePreviewStageMetrics.outerShadowPad
                            : SidePreviewStageMetrics.tuckOverlapPad
                    )
                    .padding(.top, SidePreviewStageMetrics.topShadowPad)
            }
        }
        .frame(
            width: SidePreviewStageMetrics.stageWidth,
            height: SidePreviewStageMetrics.stageHeight,
            alignment: .topLeading
        )
        .preferredColorScheme(theme.enforcedColorScheme)
        .allowsHitTesting(false)
    }

    private func cardContainer(for token: LinkToken) -> some View {
        LinkPreviewCardView(
            token: token,
            metadata: model.metadata,
            thumbnail: model.thumbnail,
            isLoading: model.isLoading,
            isKeyboardMode: model.isKeyboardMode,
            siblingIndex: model.siblingIndex,
            siblingCount: model.siblingCount,
            theme: theme
        )
        .frame(width: SidePreviewStageMetrics.cardWidth, alignment: .topLeading)
        .frame(maxHeight: model.maxCardHeight, alignment: .topLeading)
        .background(theme.contentCanvasFill)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [theme.panelTopHighlight, Color.clear],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.18)
                    ),
                    lineWidth: 0.75
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.glassRimGradient, lineWidth: 0.8)
        )
        .shadow(color: theme.panelContactShadow, radius: 2.5, x: 0, y: 1)
        .shadow(color: theme.panelAmbientShadow, radius: 16, x: 0, y: 8)
        .animation(
            model.allowHeightAnimation ? .spring(duration: 0.18, bounce: 0.0) : nil,
            value: model.layoutSignature
        )
    }
}
