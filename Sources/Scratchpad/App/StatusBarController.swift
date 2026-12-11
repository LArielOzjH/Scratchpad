import AppKit
import ScratchpadCore

/// Owns the macOS menu bar `NSStatusItem` with the custom "Silicon Die × Folded Note" vector icon.
@MainActor
public final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let onLeftClick: (NSRect?) -> Void
    private let onOpenAppearance: () -> Void
    private let onTogglePin: () -> Void
    private let onOpenDataFolder: () -> Void
    private let onQuit: () -> Void

    private var currentHotkeyLabel: String = "⌥ ?"
    private var isPinned: Bool = false

    public init(
        onLeftClick: @escaping (NSRect?) -> Void,
        onOpenAppearance: @escaping () -> Void,
        onTogglePin: @escaping () -> Void,
        onOpenDataFolder: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.onLeftClick = onLeftClick
        self.onOpenAppearance = onOpenAppearance
        self.onTogglePin = onTogglePin
        self.onOpenDataFolder = onOpenDataFolder
        self.onQuit = onQuit
        super.init()

        if let button = statusItem.button {
            button.image = Self.makeDieNoteIcon()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(handleButtonClick(_:))
            // Trigger left click on mouseDown (matching native macOS menu bar popovers & ToDoBar)
            // so transient NSPopover never closes on mouseDown and accidentally re-opens on mouseUp.
            button.sendAction(on: [.leftMouseDown, .rightMouseUp])
            button.toolTip = "Scratchpad"
        }
    }

    public var statusButton: NSStatusBarButton? {
        statusItem.button
    }

    public var buttonScreenRect: NSRect? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        let frameInWindow = button.convert(button.bounds, to: nil)
        return window.convertToScreen(frameInWindow)
    }

    /// Mirrors native macOS Control Center / FluidMenuBarExtra behavior by highlighting the
    /// menu bar icon pill while the panel is open beneath it, then clearing cleanly on retract.
    public func setHighlighted(_ highlighted: Bool) {
        guard let button = statusItem.button else { return }
        DispatchQueue.main.async { [weak button] in
            button?.highlight(highlighted)
        }
    }

    public func updateDisplay(showCount: Bool, count: Int, hotkeyLabel: String, isPinned: Bool) {
        self.currentHotkeyLabel = hotkeyLabel
        self.isPinned = isPinned

        guard let button = statusItem.button else { return }
        if showCount && count > 0 {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            ]
            button.attributedTitle = NSAttributedString(string: " \(count)", attributes: attrs)
        } else {
            button.title = ""
        }
        button.toolTip = "Scratchpad (\(hotkeyLabel))"
    }

    @objc private func handleButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            onLeftClick(buttonScreenRect)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            onLeftClick(buttonScreenRect)
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let openItem = NSMenuItem(
            title: "Toggle Scratchpad (\(currentHotkeyLabel))",
            action: #selector(menuToggle),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let pinItem = NSMenuItem(
            title: isPinned ? "Unpin Floating Panel" : "Pin Floating Panel",
            action: #selector(menuTogglePin),
            keyEquivalent: ""
        )
        pinItem.target = self
        menu.addItem(pinItem)

        menu.addItem(.separator())

        let styleItem = NSMenuItem(
            title: "Preferences & Hotkey…",
            action: #selector(menuAppearance),
            keyEquivalent: ""
        )
        styleItem.target = self
        menu.addItem(styleItem)

        let folderItem = NSMenuItem(
            title: "Open ~/.scratchpad/ in Finder",
            action: #selector(menuOpenFolder),
            keyEquivalent: ""
        )
        folderItem.target = self
        menu.addItem(folderItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Scratchpad",
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuToggle() { onLeftClick(buttonScreenRect) }
    @objc private func menuTogglePin() { onTogglePin() }
    @objc private func menuAppearance() { onOpenAppearance() }
    @objc private func menuOpenFolder() { onOpenDataFolder() }
    @objc private func menuQuit() { onQuit() }

    // MARK: - Custom Vector Icon ("Capsule Tonal Step · TODO Register")

    /// Draws an 18×18pt Retina-sharp monochrome template icon matching the App Icon 1:1:
    /// 3 sleek receding-opacity -45° capsules + bold active TODO bullet-capsule (`• —`).
    public static func makeDieNoteIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.translateBy(x: 9.0, y: 9.0)
            ctx.rotate(by: -45.0 * .pi / 180.0)

            let h: CGFloat = 1.56
            let r: CGFloat = h / 2
            let specs: [(y: CGFloat, x: CGFloat, w: CGFloat, alpha: CGFloat)] = [
                ( 4.65, -5.6,  9.0, 0.48),
                ( 1.55, -3.7, 10.1, 0.74),
                (-1.55, -6.4, 10.1, 1.00)
            ]
            for b in specs {
                ctx.setFillColor(NSColor.black.withAlphaComponent(b.alpha).cgColor)
                let rect = CGRect(x: b.x, y: b.y - h / 2, width: b.w, height: h)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
                ctx.fillPath()
            }

            ctx.setFillColor(NSColor.black.cgColor)
            let h4: CGFloat = 1.72
            let rect4 = CGRect(x: -2.9, y: -4.65 - h4 / 2, width: 6.5, height: h4)
            ctx.addPath(CGPath(roundedRect: rect4, cornerWidth: h4 / 2, cornerHeight: h4 / 2, transform: nil))
            ctx.fillPath()

            let d: CGFloat = 1.85
            let dotRect = CGRect(x: -5.25 - d / 2, y: -4.65 - d / 2, width: d, height: d)
            ctx.addEllipse(in: dotRect)
            ctx.fillPath()

            return true
        }
        image.isTemplate = true
        return image
    }
}
