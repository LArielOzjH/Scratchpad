import AppKit
import Observation
import ScratchpadCore
import SwiftUI

public enum PanelAnchor {
    case menuBar(NSRect?)
    case hudUpperCenter
}

/// Transparent stage margins surrounding the visual Scratchpad card so 120Hz GPU shadows
/// and spring overshoots never clip against window bounds while keeping the top seam flush
/// with the macOS Menu Bar.
public enum PanelStageMetrics {
    public static let horizontalPad: CGFloat = 36
    public static let menuBarTopGap: CGFloat = 6
    public static let centerTopPad: CGFloat = 24
    public static let bottomPad: CGFloat = 48
}

/// Observable GPU presentation state driving 120Hz Core Animation / SwiftUI spring motion.
@MainActor
@Observable
public final class PanelPresentationState {
    public var isPresented: Bool = false
    public var isMenuBarAnchored: Bool = true
    /// Normalized horizontal origin (0.12 ... 0.88) aligned with the exact Menu Bar icon center.
    public var anchorX: CGFloat = 0.5
    public var cardWidth: CGFloat = 392
    public var cardHeight: CGFloat = 320

    public init(cardWidth: CGFloat = 392, cardHeight: CGFloat = 320) {
        self.cardWidth = cardWidth
        self.cardHeight = cardHeight
    }
}

/// Custom `NSHostingView` subclass that forwards clicks inside the transparent outer shadow
/// halo (outside the visual Scratchpad card) to auto-dismiss seamlessly without dead zones.
@MainActor
public final class StageHostingView<Content: View>: NSHostingView<Content> {
    public var cardHitRectProvider: ((NSView) -> NSRect)?
    public var onClickOutsideCard: (() -> Void)?

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let cardRect = cardHitRectProvider?(self), !cardRect.contains(point) {
            onClickOutsideCard?()
            return
        }
        super.mouseDown(with: event)
    }
}

/// Borderless transparent stage `NSPanel` engineered for full-screen Spaces, instant Vim keyboard
/// focus, and 120Hz GPU-accelerated origin-aware menu-bar emerge/retract spring physics.
@MainActor
public final class FloatingPanel: NSPanel {
    public let presentation: PanelPresentationState
    public var onResignKeyAutoDismiss: (() -> Void)?
    public var onVisibilityChanged: ((Bool, Bool) -> Void)?
    public private(set) var isDismissing: Bool = false

    private var previousApp: NSRunningApplication?
    private var animationGeneration: UInt64 = 0
    private var resizeGeneration: UInt64 = 0
    private var lastMenuBarButtonRect: NSRect?

    public init(contentRect: NSRect, presentation: PanelPresentationState) {
        self.presentation = presentation
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        // Shadow is rendered on the GPU directly on the scaling card so it blooms and retracts
        // in lockstep at 120fps without detached WindowServer box-shadow artifacts.
        hasShadow = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        animationBehavior = .none

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidResignKey),
            name: NSWindow.didResignKeyNotification,
            object: self
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }

    /// Allow the invisible transparent shadow stage margins to overhang screen edges cleanly
    /// while the visual card itself remains strictly clamped inside `visibleFrame`.
    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    @objc private func handleDidResignKey() {
        guard !isDismissing else { return }
        onResignKeyAutoDismiss?()
    }

    /// Computes the visual card's hit rect inside `view`'s coordinate space (respecting `isFlipped`).
    public func cardHitRect(in view: NSView) -> NSRect {
        let topPad = presentation.isMenuBarAnchored
            ? PanelStageMetrics.menuBarTopGap
            : PanelStageMetrics.centerTopPad
        let cardX = (view.bounds.width - presentation.cardWidth) / 2
        let cardY = view.isFlipped
            ? topPad
            : (view.bounds.height - topPad - presentation.cardHeight)
        return NSRect(x: cardX, y: cardY, width: presentation.cardWidth, height: presentation.cardHeight)
    }

    /// Positions the transparent GPU stage instantaneously and launches a 120Hz origin-aware
    /// spring emerge directly from the Menu Bar icon (or poised upper-center HUD).
    public func present(anchor: PanelAnchor, width: CGFloat, height: CGFloat) {
        animationGeneration &+= 1
        resizeGeneration &+= 1
        let gen = animationGeneration
        let wasInterruptingDismiss = isVisible && isDismissing
        isDismissing = false

        // Capture previous frontmost app to restore focus cleanly on Esc dismiss
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        }

        let targetW = round(width)
        let targetH = round(height)
        let placement = computeStagePlacement(anchor: anchor, cardWidth: targetW, cardHeight: targetH)

        presentation.isMenuBarAnchored = placement.isMenuBarAnchored
        presentation.anchorX = placement.anchorX
        presentation.cardWidth = targetW
        presentation.cardHeight = targetH
        if case .menuBar(let rect) = anchor {
            lastMenuBarButtonRect = rect
        } else {
            lastMenuBarButtonRect = nil
        }

        if !wasInterruptingDismiss {
            // Guarantee frame 0 is actually rendered & committed in the collapsed/tucked state
            // so SwiftUI never coalesces the initial open transaction on cold summon.
            presentation.isPresented = false
            setFrame(placement.stageFrame, display: true)
            contentView?.layoutSubtreeIfNeeded()
        } else {
            setFrame(placement.stageFrame, display: false)
        }

        alphaValue = 1.0
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        onVisibilityChanged?(true, placement.isMenuBarAnchored)

        if wasInterruptingDismiss {
            // Interruptible physics: immediately reverse the retracting spring mid-flight
            presentation.isPresented = true
        } else {
            // 10ms (~1 frame) guarantees Core Animation has committed the collapsed start frame
            // before launching the 120Hz spring emerge.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(10))
                guard let self, self.animationGeneration == gen else { return }
                self.presentation.isPresented = true
            }
        }
    }

    /// Hands keyboard focus back at 0ms and retracts the card smoothly back into the Menu Bar icon
    /// (or lifts softly in HUD Center) entirely on the GPU at 120Hz.
    public func dismiss(restorePreviousApp: Bool) {
        guard isVisible, !isDismissing else { return }
        isDismissing = true
        animationGeneration &+= 1
        resizeGeneration &+= 1
        let gen = animationGeneration

        let appToRestore = restorePreviousApp ? previousApp : nil
        previousApp = nil

        // Restore previous app focus immediately at 0ms so fast typists never drop a keystroke
        if let prev = appToRestore, !prev.isTerminated {
            prev.activate(options: [])
        }

        // If the user manually dragged a menu-bar-anchored panel down into the middle of the screen,
        // use the floating unclipped dismiss curve instead of clipping into mid-air.
        if presentation.isMenuBarAnchored {
            let visibleMaxY = (screen ?? NSScreen.main)?.visibleFrame.maxY ?? frame.maxY
            if abs(frame.maxY - visibleMaxY) > 16 {
                presentation.isMenuBarAnchored = false
            }
        }

        let isMenuBar = presentation.isMenuBarAnchored
        onVisibilityChanged?(false, isMenuBar)
        presentation.isPresented = false

        let dismissDelayMs = isMenuBar ? 205 : 165
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(dismissDelayMs))
            guard let self, self.animationGeneration == gen else { return }
            self.orderOut(nil)
            self.isDismissing = false
        }
    }

    /// Updates card width/height with 120Hz GPU SwiftUI spring motion while keeping the top edge
    /// pinned stationary — zero `NSWindow.animator().setFrame()` IPC stutter.
    public func updateCardSize(width: CGFloat? = nil, height: CGFloat, animated: Bool = true) {
        guard !isDismissing else { return }
        let targetW = round(width ?? presentation.cardWidth)
        let targetH = round(height)
        guard abs(presentation.cardWidth - targetW) > 0.5 || abs(presentation.cardHeight - targetH) > 0.5 else {
            return
        }

        resizeGeneration &+= 1
        let rGen = resizeGeneration

        let topPad = presentation.isMenuBarAnchored
            ? PanelStageMetrics.menuBarTopGap
            : PanelStageMetrics.centerTopPad
        let desiredStageW = targetW + PanelStageMetrics.horizontalPad * 2
        let desiredStageH = topPad + targetH + PanelStageMetrics.bottomPad

        let visible = screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let oldTop = frame.maxY
        let oldMidX = frame.midX

        // Keep visual card horizontally inside screen bounds if width changed
        let clampedCardX = max(
            visible.minX + 10,
            min(visible.maxX - targetW - 10, oldMidX - targetW / 2)
        )
        let finalStageX = round(clampedCardX - PanelStageMetrics.horizontalPad)
        let finalStageY = round(oldTop - desiredStageH)
        let finalStage = NSRect(x: finalStageX, y: finalStageY, width: round(desiredStageW), height: round(desiredStageH))

        if presentation.isMenuBarAnchored, let rect = lastMenuBarButtonRect {
            let rawAnchor = (rect.midX - clampedCardX) / targetW
            presentation.anchorX = min(0.88, max(0.12, rawAnchor))
        }

        if !animated || !isVisible {
            setFrame(finalStage, display: false)
            presentation.cardWidth = targetW
            presentation.cardHeight = targetH
            return
        }

        // Expand transparent backing stage instantaneously if growing so GPU spring never clips;
        // defer trimming if shrinking until the 120Hz spring settles.
        let immediateW = max(frame.width, finalStage.width)
        let immediateH = max(frame.height, finalStage.height)
        let immediateX = width != nil ? finalStage.origin.x : frame.origin.x
        let immediateY = round(oldTop - immediateH)
        let immediateStage = NSRect(x: immediateX, y: immediateY, width: immediateW, height: immediateH)

        if abs(frame.width - immediateStage.width) > 0.5
            || abs(frame.height - immediateStage.height) > 0.5
            || abs(frame.origin.x - immediateStage.origin.x) > 0.5
            || abs(frame.origin.y - immediateStage.origin.y) > 0.5 {
            setFrame(immediateStage, display: false)
        }

        presentation.cardWidth = targetW
        presentation.cardHeight = targetH

        if abs(immediateStage.width - finalStage.width) > 0.5
            || abs(immediateStage.height - finalStage.height) > 0.5 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(320))
                guard let self,
                      self.resizeGeneration == rGen,
                      !self.isDismissing,
                      self.isVisible else { return }
                let pinnedTop = self.frame.maxY
                let trimmed = NSRect(
                    x: round(self.frame.midX - finalStage.width / 2),
                    y: round(pinnedTop - finalStage.height),
                    width: finalStage.width,
                    height: finalStage.height
                )
                self.setFrame(trimmed, display: false)
            }
        }
    }

    // MARK: - Stage Geometry Calculation

    private struct StagePlacement {
        let stageFrame: NSRect
        let isMenuBarAnchored: Bool
        let anchorX: CGFloat
    }

    private func computeStagePlacement(
        anchor: PanelAnchor,
        cardWidth: CGFloat,
        cardHeight: CGFloat
    ) -> StagePlacement {
        let margin: CGFloat = 10
        let stageW = cardWidth + PanelStageMetrics.horizontalPad * 2

        switch anchor {
        case .menuBar(let buttonRect):
            let targetScreen = screenContaining(rect: buttonRect) ?? activeMouseScreen() ?? NSScreen.main
            let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

            var cardX: CGFloat
            if let rect = buttonRect {
                cardX = rect.midX - cardWidth / 2
            } else {
                cardX = visible.maxX - cardWidth - margin
            }
            cardX = max(visible.minX + margin, min(visible.maxX - cardWidth - margin, cardX))

            let anchorX: CGFloat = {
                guard let rect = buttonRect, cardWidth > 0 else { return 0.5 }
                return min(0.88, max(0.12, (rect.midX - cardX) / cardWidth))
            }()

            // Top edge of transparent stage sits flush against the macOS Menu Bar bottom edge
            // (`visible.maxY`), giving a razor-clean physical menu-bar slot clip line.
            let stageTopY = visible.maxY
            let stageH = PanelStageMetrics.menuBarTopGap + cardHeight + PanelStageMetrics.bottomPad
            let stageFrame = NSRect(
                x: round(cardX - PanelStageMetrics.horizontalPad),
                y: round(stageTopY - stageH),
                width: round(stageW),
                height: round(stageH)
            )
            return StagePlacement(stageFrame: stageFrame, isMenuBarAnchored: true, anchorX: anchorX)

        case .hudUpperCenter:
            let targetScreen = activeMouseScreen() ?? NSScreen.main
            let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let cardX = visible.midX - cardWidth / 2
            let topOffset = min(140, visible.height * 0.14)
            let cardTopY = visible.maxY - topOffset
            let stageTopY = cardTopY + PanelStageMetrics.centerTopPad
            let stageH = PanelStageMetrics.centerTopPad + cardHeight + PanelStageMetrics.bottomPad
            let stageFrame = NSRect(
                x: round(cardX - PanelStageMetrics.horizontalPad),
                y: round(stageTopY - stageH),
                width: round(stageW),
                height: round(stageH)
            )
            return StagePlacement(stageFrame: stageFrame, isMenuBarAnchored: false, anchorX: 0.5)
        }
    }

    private func screenContaining(rect: NSRect?) -> NSScreen? {
        guard let rect else { return nil }
        let mid = NSPoint(x: rect.midX, y: rect.midY)
        return NSScreen.screens.first { $0.frame.contains(mid) }
    }

    private func activeMouseScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouse) }
    }
}
