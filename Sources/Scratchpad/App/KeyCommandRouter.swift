import AppKit
import ScratchpadCore

/// Deterministic AppKit local `keyDown` monitor routing Vim modal navigation, multi-key chords
/// (`gg`, `dd`, `gx`, `gf`), and IME-safe `Esc`/`Return` transitions directly into `ScratchpadStore`.
@MainActor
public final class KeyCommandRouter {
    nonisolated(unsafe) private var monitor: Any?
    private let activeWindowProvider: () -> NSWindow?
    private let secondaryWindowProvider: (() -> NSWindow?)?
    private weak var store: ScratchpadStore?

    public init(
        activeWindowProvider: @escaping () -> NSWindow?,
        secondaryWindowProvider: (() -> NSWindow?)? = nil,
        store: ScratchpadStore
    ) {
        self.activeWindowProvider = activeWindowProvider
        self.secondaryWindowProvider = secondaryWindowProvider
        self.store = store
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    public func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.process(event)
        }
    }

    public func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func process(_ event: NSEvent) -> NSEvent? {
        guard let window = activeWindowProvider(),
              let store,
              window.isVisible else {
            return event
        }
        let secondaryWindow = secondaryWindowProvider?()
        let matchesHost = event.window === window
        let matchesSecondary = (secondaryWindow != nil && event.window === secondaryWindow)
        guard matchesHost || matchesSecondary else {
            return event
        }

        // IME Guard: if the user is mid-composition in Chinese/Japanese Pinyin IME,
        // let AppKit handle Return/Escape/Arrows cleanly without exiting Insert mode.
        if store.mode.isTextEntry,
           let textView = window.firstResponder as? NSTextView,
           textView.hasMarkedText() {
            return event
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isCommand = flags.contains(.command)
        let isControl = flags.contains(.control)
        let isOption = flags.contains(.option)
        let isShift = flags.contains(.shift)

        // Allow standard macOS copy/paste/cut/select-all inside text fields
        if store.mode.isTextEntry && isCommand && !isControl && !isOption {
            let key = (event.charactersIgnoringModifiers ?? "").lowercased()
            if ["c", "v", "x", "a", "z"].contains(key) {
                return event
            }
        }

        let char: String
        if isCommand || isControl || isOption {
            char = event.charactersIgnoringModifiers ?? ""
        } else {
            char = event.characters ?? event.charactersIgnoringModifiers ?? ""
        }

        let input = KeyInput(
            character: char,
            keyCode: event.keyCode,
            isCommand: isCommand,
            isControl: isControl,
            isOption: isOption,
            isShift: isShift
        )

        let handled = store.handleKey(input)
        return handled ? nil : event
    }
}
