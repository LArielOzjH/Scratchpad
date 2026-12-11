import AppKit
import SwiftUI

/// Native AppKit single-line `NSTextField` engineered for `NSPopover` & floating `NSPanel`.
/// Solves macOS SwiftUI `@FocusState` focus failures inside `ScrollView`/`NSPopover` and right
/// after `NSMenu` context-menu teardown, preserves full Chinese/Japanese IME composition, and
/// cleanly exits edit mode if focus moves away so the Vim engine can never get stuck in `.insert`.
public struct AutoFocusTextField: NSViewRepresentable {
    @Binding public var text: String
    public let placeholder: String
    public let font: NSFont
    public let textColor: NSColor
    public let placeholderColor: NSColor
    public var onCommit: (() -> Void)?
    public var onCancel: (() -> Void)?
    public var onEndEditingOutside: (() -> Void)?

    public init(
        text: Binding<String>,
        placeholder: String,
        font: NSFont,
        textColor: NSColor,
        placeholderColor: NSColor,
        onCommit: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil,
        onEndEditingOutside: (() -> Void)? = nil
    ) {
        self._text = text
        self.placeholder = placeholder
        self.font = font
        self.textColor = textColor
        self.placeholderColor = placeholderColor
        self.onCommit = onCommit
        self.onCancel = onCancel
        self.onEndEditingOutside = onEndEditingOutside
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> FocusTextField {
        let tf = FocusTextField()
        tf.isBordered = false
        tf.isBezeled = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.usesSingleLineMode = true
        tf.cell?.wraps = false
        tf.cell?.isScrollable = true
        tf.lineBreakMode = .byTruncatingTail
        tf.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tf.setContentHuggingPriority(.required, for: .vertical)
        tf.delegate = context.coordinator
        tf.font = font
        tf.textColor = textColor
        tf.stringValue = text
        tf.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.font: font, .foregroundColor: placeholderColor]
        )
        tf.onMovedToWindow = { [weak coordinator = context.coordinator, weak tf] in
            guard let coordinator, let tf else { return }
            coordinator.scheduleFocus(for: tf)
        }
        return tf
    }

    public func updateNSView(_ tf: FocusTextField, context: Context) {
        context.coordinator.parent = self
        tf.font = font
        tf.textColor = textColor
        tf.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [.font: font, .foregroundColor: placeholderColor]
        )
        // Never disrupt active Chinese/Japanese IME composition
        if let editor = tf.currentEditor() as? NSTextView, editor.hasMarkedText() {
            return
        }
        if tf.stringValue != text {
            tf.stringValue = text
            if let editor = tf.currentEditor() as? NSTextView {
                let end = tf.stringValue.utf16.count
                editor.selectedRange = NSRange(location: end, length: 0)
            }
        }
    }

    public final class FocusTextField: NSTextField {
        var onMovedToWindow: (() -> Void)?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                onMovedToWindow?()
            }
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AutoFocusTextField
        private var mountedAt: ContinuousClock.Instant = .now
        private var hasAcquiredFocus = false

        init(parent: AutoFocusTextField) {
            self.parent = parent
        }

        func scheduleFocus(for tf: NSTextField) {
            mountedAt = .now
            hasAcquiredFocus = false
            attemptFocus(tf)

            // Retry across SwiftUI layout + NSMenu context-menu teardown window
            let delays: [Double] = [0.0, 0.03, 0.09, 0.16]
            for delay in delays {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak tf] in
                    guard let self, let tf else { return }
                    self.attemptFocus(tf)
                }
            }
        }

        private func attemptFocus(_ tf: NSTextField) {
            guard let window = tf.window, window.isVisible else { return }
            if let editor = tf.currentEditor(), window.firstResponder === editor {
                hasAcquiredFocus = true
                return
            }
            if !window.isKeyWindow {
                NSApp.activate()
                window.makeKey()
            }
            if window.makeFirstResponder(tf) {
                hasAcquiredFocus = true
                if let editor = tf.currentEditor() as? NSTextView {
                    let end = tf.stringValue.utf16.count
                    editor.selectedRange = NSRange(location: end, length: 0)
                }
            }
        }

        public func controlTextDidChange(_ obj: Notification) {
            guard let tf = obj.object as? NSTextField else { return }
            let newValue = tf.stringValue
            if parent.text != newValue {
                parent.text = newValue
            }
        }

        public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if textView.hasMarkedText() {
                return false
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onCommit?()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel?()
                return true
            }
            return false
        }

        public func controlTextDidEndEditing(_ obj: Notification) {
            // Ignore transient resignations during initial NSMenu dismissal window
            guard hasAcquiredFocus, ContinuousClock.now - mountedAt > .milliseconds(160) else {
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.parent.onEndEditingOutside?()
            }
        }
    }
}
