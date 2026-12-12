import AppKit
import ScratchpadCore
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var store: ScratchpadStore!
    private var presentation: PanelPresentationState!
    private var hoverCoordinator: LinkHoverCoordinator!
    private var previewController: LinkPreviewPanelController!
    private var popover: NSPopover!
    private var panel: FloatingPanel!
    private var statusBar: StatusBarController!
    private var hotKeyManager: GlobalHotKeyManager!
    private var keyRouter: KeyCommandRouter!

    private var lastAppliedHotKey: HotKeyPreset?
    private var previousAppForPopover: NSRunningApplication?
    private var lastPopoverCloseTime: ContinuousClock.Instant?
    private var lastSidePreviewRequest: SidePreviewRequest?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMainMenu()

        store = ScratchpadStore()
        hoverCoordinator = LinkHoverCoordinator(store: store)
        previewController = LinkPreviewPanelController(store: store, hoverCoordinator: hoverCoordinator)

        let initialWidth = CGFloat(store.config.panelWidth)
        let initialHeight = CGFloat(store.desiredPanelHeight)
        presentation = PanelPresentationState(cardWidth: initialWidth, cardHeight: initialHeight)

        // 1. Native macOS NSPopover for Menu Bar summon (matching ToDoBar's crisp native animation,
        //    with `hasFullSizeContent = true` so our exact Slate palette fills both body & arrow seamlessly).
        popover = NSPopover()
        popover.animates = true
        popover.behavior = .transient
        popover.hasFullSizeContent = true
        popover.delegate = self

        let popoverRootView = RootContainerView(
            store: store,
            presentation: presentation,
            hoverCoordinator: hoverCoordinator,
            isHostedInPopover: true,
            onDesiredHeightChanged: { [weak self] newHeight in
                self?.syncPopoverSize(height: newHeight)
            },
            onSyncSidePreview: { [weak self] req in
                self?.syncSidePreview(req)
            }
        )
        let popoverController = NSHostingController(rootView: popoverRootView)
        popoverController.sizingOptions = []
        popoverController.view.wantsLayer = true
        popoverController.view.layer?.backgroundColor = NSColor.clear.cgColor
        popover.contentViewController = popoverController
        popover.contentSize = NSSize(width: initialWidth, height: initialHeight + Self.popoverArrowInset)

        // 2. Floating HUD NSPanel strictly for optional `Opens At: Center` mode.
        let stageWidth = initialWidth + PanelStageMetrics.horizontalPad * 2
        let stageHeight = PanelStageMetrics.centerTopPad + initialHeight + PanelStageMetrics.bottomPad
        let initialRect = NSRect(x: 0, y: 0, width: stageWidth, height: stageHeight)
        panel = FloatingPanel(contentRect: initialRect, presentation: presentation)

        let hudRootView = RootContainerView(
            store: store,
            presentation: presentation,
            hoverCoordinator: hoverCoordinator,
            isHostedInPopover: false,
            onDesiredHeightChanged: { [weak self] newHeight in
                guard let self, self.panel.isVisible else { return }
                self.panel.updateCardSize(height: newHeight, animated: true)
            },
            onSyncSidePreview: { [weak self] req in
                self?.syncSidePreview(req)
            }
        )
        let hostingView = StageHostingView(rootView: hudRootView)
        hostingView.sizingOptions = []
        hostingView.cardHitRectProvider = { [weak self] view in
            self?.panel.cardHitRect(in: view) ?? .zero
        }
        hostingView.onClickOutsideCard = { [weak self] in
            guard let self else { return }
            if !self.store.isPinned {
                self.hideSidePreview(animated: false)
                self.panel.dismiss(restorePreviousApp: false)
            }
        }
        panel.contentView = hostingView

        panel.onResignKeyAutoDismiss = { [weak self] in
            guard let self else { return }
            if !self.store.isPinned {
                self.hideSidePreview(animated: false)
                self.panel.dismiss(restorePreviousApp: false)
            }
        }

        // Route Vim modal keystrokes to whichever presentation host (NSPopover or HUD NSPanel) is active
        keyRouter = KeyCommandRouter(
            activeWindowProvider: { [weak self] in
                guard let self else { return nil }
                if self.popover.isShown {
                    return self.popover.contentViewController?.view.window
                }
                if self.panel.isVisible {
                    return self.panel
                }
                return nil
            },
            store: store
        )
        keyRouter.start()

        hotKeyManager = GlobalHotKeyManager()

        statusBar = StatusBarController(
            onLeftClick: { [weak self] _ in
                self?.togglePopoverFromStatusItem()
            },
            onOpenAppearance: { [weak self] in
                guard let self else { return }
                self.showPopover()
                self.store.mode = .appearance
            },
            onTogglePin: { [weak self] in
                self?.store.togglePin()
            },
            onOpenDataFolder: { [weak self] in
                self?.revealDataFolder()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )

        wireStoreCallbacks()
        applyConfig(store.config)
    }

    public func applicationWillTerminate(_ notification: Notification) {
        keyRouter?.stop()
        hotKeyManager?.unregister()
        store?.workspace.stopWatching()
    }

    // MARK: - NSPopoverDelegate

    public func popoverDidShow(_ notification: Notification) {
        statusBar?.setHighlighted(true)
    }

    public func popoverWillClose(_ notification: Notification) {
        store?.flushPendingNavigation()
        hideSidePreview(animated: false)
    }

    public func popoverDidClose(_ notification: Notification) {
        store?.flushPendingNavigation()
        hideSidePreview(animated: false)
        store.commitActiveEditIfNeeded()
        lastPopoverCloseTime = ContinuousClock.now
        statusBar?.setHighlighted(false)
    }

    // MARK: - Companion Side Preview Panel

    private func syncSidePreview(_ request: SidePreviewRequest?) {
        lastSidePreviewRequest = request
        guard let request else {
            previewController?.hide(animated: true)
            return
        }

        guard let (hostWindow, hostCardScreenRect, preferLeft) = activeHostCardScreenAnchor() else {
            previewController?.hide(animated: false)
            return
        }

        previewController?.sync(
            token: request.token,
            isKeyboardMode: request.isKeyboardMode,
            siblingIndex: request.siblingIndex,
            siblingCount: request.siblingCount,
            hostWindow: hostWindow,
            hostCardScreenRect: hostCardScreenRect,
            preferLeft: preferLeft
        )
    }

    private func hideSidePreview(animated: Bool) {
        lastSidePreviewRequest = nil
        hoverCoordinator?.clearHover()
        store?.keyboardPreviewLink = nil
        previewController?.hide(animated: animated)
    }

    private func activeHostCardScreenAnchor() -> (NSWindow, NSRect, Bool)? {
        if popover.isShown,
           let contentView = popover.contentViewController?.view,
           let popWindow = contentView.window,
           popWindow.isVisible {
            let visibleCardRect = contentView.safeAreaRect.width > 50 ? contentView.safeAreaRect : contentView.bounds
            let screenRect = popWindow.convertToScreen(contentView.convert(visibleCardRect, to: nil))
            let visibleMidX = (popWindow.screen ?? NSScreen.main)?.visibleFrame.midX ?? 720
            let preferLeft = screenRect.midX >= visibleMidX
            return (popWindow, screenRect, preferLeft)
        }

        if panel.isVisible, !panel.isDismissing, let contentView = panel.contentView {
            let cardRect = panel.cardHitRect(in: contentView)
            let screenRect = panel.convertToScreen(contentView.convert(cardRect, to: nil))
            return (panel, screenRect, false)
        }

        return nil
    }

    // MARK: - Callbacks & Config Sync

    private func wireStoreCallbacks() {
        store.onDismissPanel = { [weak self] in
            self?.dismissActiveHost(restorePreviousApp: true)
        }

        store.onOpenLink = { [weak self] token in
            guard let url = token.expandedURL else { return }
            if token.kind == .file && !FileManager.default.fileExists(atPath: url.path) {
                self?.store.showToast("File not found")
                return
            }
            NSWorkspace.shared.open(url)
            if self?.store.isPinned == false {
                self?.dismissActiveHost(restorePreviousApp: false)
            }
        }

        store.onRevealFile = { token in
            guard let url = token.expandedURL else { return }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }

        store.onOpenDataFolder = { [weak self] in
            self?.revealDataFolder()
        }

        store.onPinChanged = { [weak self] isPinned in
            guard let self else { return }
            self.popover.behavior = isPinned ? .applicationDefined : .transient
            self.syncStatusBar()
        }

        store.onQuit = {
            NSApp.terminate(nil)
        }

        store.onConfigChanged = { [weak self] config in
            self?.applyConfig(config)
        }

        // Choreographed 2-stage exit: when navigating back / switching horizons while a side preview
        // card is visible, tuck the card smoothly behind Scratchpad first (180ms, matching CA close) before resizing.
        store.navigationRetractDelayMs = 180
        store.hasVisibleSidePreview = { [weak self] in
            self?.previewController?.isShown == true
        }
        store.onRetractSidePreviewForNavigation = { [weak self] in
            self?.hoverCoordinator?.clearHover()
            self?.previewController?.hide(animated: true)
        }
    }

    private func applyConfig(_ config: AppConfig) {
        let appearance: NSAppearance? = {
            switch config.appearanceMode {
            case .auto: return nil
            case .light: return NSAppearance(named: .aqua)
            case .dark: return NSAppearance(named: .darkAqua)
            }
        }()

        // Sync appearance onto native NSPopover, HUD NSPanel, and side preview panel
        popover.appearance = appearance
        panel.appearance = appearance
        previewController?.applyAppearance(appearance)

        if lastAppliedHotKey != config.hotkeyPreset {
            lastAppliedHotKey = config.hotkeyPreset
            hotKeyManager.register(preset: config.hotkeyPreset) { [weak self] in
                self?.handleGlobalHotKey()
            }
        }

        if popover.isShown {
            syncPopoverSize(width: CGFloat(config.panelWidth), height: CGFloat(store.desiredPanelHeight))
        }

        if panel.isVisible && abs(presentation.cardWidth - CGFloat(config.panelWidth)) > 1 {
            panel.updateCardSize(
                width: CGFloat(config.panelWidth),
                height: CGFloat(store.desiredPanelHeight),
                animated: true
            )
        }

        syncStatusBar()
    }

    private static let popoverArrowInset: CGFloat = 13

    private func syncPopoverSize(width: CGFloat? = nil, height: CGFloat) {
        guard popover.isShown else { return }
        let targetW = round(width ?? CGFloat(store.config.panelWidth))
        let targetH = round(height + Self.popoverArrowInset)
        if abs(popover.contentSize.width - targetW) > 0.5
            || abs(popover.contentSize.height - targetH) > 0.5 {
            popover.contentSize = NSSize(width: targetW, height: targetH)
            if let activeReq = lastSidePreviewRequest {
                DispatchQueue.main.async { [weak self] in
                    self?.syncSidePreview(activeReq)
                }
            }
        }
    }

    private func syncStatusBar() {
        statusBar?.updateDisplay(
            hotkeyLabel: store.config.hotkeyPreset.displayName,
            isPinned: store.isPinned
        )
    }

    // MARK: - Summon & Dismiss

    private func handleGlobalHotKey() {
        switch store.config.hotkeySummonPosition {
        case .menuBarAnchored:
            togglePopover()
        case .hudUpperCenter:
            toggleHUDPanel()
        }
    }

    private func togglePopoverFromStatusItem() {
        // Guard against AppKit's transient close firing immediately on mouseDown right before our handler
        if let lastClose = lastPopoverCloseTime,
           ContinuousClock.now - lastClose < .milliseconds(140) {
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        if popover.isShown {
            closePopover(restorePreviousApp: true)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        if panel.isVisible {
            panel.dismiss(restorePreviousApp: false)
        }

        guard let button = statusBar.statusButton,
              button.window != nil else {
            showHUDPanel()
            return
        }

        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousAppForPopover = front
        }

        store.onPanelSummoned()
        syncStatusBar()

        popover.behavior = store.isPinned ? .applicationDefined : .transient
        popover.contentSize = NSSize(
            width: round(CGFloat(store.config.panelWidth)),
            height: round(CGFloat(store.desiredPanelHeight) + Self.popoverArrowInset)
        )

        // Exact ToDoBar summon sequence: native NSPopover show -> activate -> key focus
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate()
        if let popWindow = popover.contentViewController?.view.window {
            popWindow.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
            popWindow.makeKey()
        }
        statusBar.setHighlighted(true)
    }

    private func closePopover(restorePreviousApp: Bool) {
        hideSidePreview(animated: false)
        let appToRestore = restorePreviousApp ? previousAppForPopover : nil
        previousAppForPopover = nil

        popover.performClose(nil)
        statusBar.setHighlighted(false)

        if let prev = appToRestore, !prev.isTerminated {
            prev.activate(options: [])
        }
    }

    private func toggleHUDPanel() {
        if popover.isShown {
            closePopover(restorePreviousApp: false)
        }
        if panel.isVisible && !panel.isDismissing {
            panel.dismiss(restorePreviousApp: true)
        } else {
            showHUDPanel()
        }
    }

    private func showHUDPanel() {
        if popover.isShown {
            closePopover(restorePreviousApp: false)
        }
        store.onPanelSummoned()
        syncStatusBar()
        panel.present(
            anchor: .hudUpperCenter,
            width: CGFloat(store.config.panelWidth),
            height: CGFloat(store.desiredPanelHeight)
        )
    }

    private func dismissActiveHost(restorePreviousApp: Bool) {
        store.flushPendingNavigation()
        hideSidePreview(animated: false)
        store.commitActiveEditIfNeeded()
        if popover.isShown {
            closePopover(restorePreviousApp: restorePreviousApp)
        } else if panel.isVisible {
            panel.dismiss(restorePreviousApp: restorePreviousApp)
        }
    }

    private func revealDataFolder() {
        try? store.workspace.ensureInitialized(seedSamples: true)
        NSWorkspace.shared.open(store.workspace.rootURL)
    }

    /// Standard invisible Edit menu so `⌘C`/`⌘V`/`⌘X`/`⌘A`/`⌘Z` work reliably in `LSUIElement` text fields.
    private func installEditMainMenu() {
        let mainMenu = NSMenu()
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }
}
