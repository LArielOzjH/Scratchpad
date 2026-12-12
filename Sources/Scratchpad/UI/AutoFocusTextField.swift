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

/// Native AppKit multi-line `NSTextView` inside an `NSScrollView` engineered for `NSPopover` & `NSPanel`.
/// Guarantees deterministic focus for Sub-Page notes (replacing flaky SwiftUI `TextEditor` + `@FocusState`),
/// protects Markdown/file paths from smart-quote mangling, preserves Chinese/Japanese IME composition,
/// and commits automatically when focus moves elsewhere so `.noteEdit` can never get stuck.
public struct AutoFocusTextView: NSViewRepresentable {
    @Binding public var text: String
    public let placeholder: String
    public let font: NSFont
    public let textColor: NSColor
    public let placeholderColor: NSColor
    public var onCommit: (() -> Void)?
    public var onEndEditingOutside: (() -> Void)?

    public init(
        text: Binding<String>,
        placeholder: String,
        font: NSFont,
        textColor: NSColor,
        placeholderColor: NSColor,
        onCommit: (() -> Void)? = nil,
        onEndEditingOutside: (() -> Void)? = nil
    ) {
        self._text = text
        self.placeholder = placeholder
        self.font = font
        self.textColor = textColor
        self.placeholderColor = placeholderColor
        self.onCommit = onCommit
        self.onEndEditingOutside = onEndEditingOutside
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let tv = FocusTextView(frame: .zero, textContainer: textContainer)
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.drawsBackground = false
        tv.allowsUndo = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 64)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainerInset = NSSize(width: 2, height: 4)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.font = font
        tv.textColor = textColor
        tv.insertionPointColor = textColor
        tv.typingAttributes = [
            .font: font,
            .foregroundColor: textColor
        ]
        tv.placeholderText = placeholder
        tv.placeholderColor = placeholderColor
        tv.string = text
        tv.delegate = context.coordinator

        tv.onMovedToWindow = { [weak coordinator = context.coordinator, weak tv] in
            guard let coordinator, let tv else { return }
            coordinator.scheduleFocus(for: tv)
        }

        scrollView.documentView = tv
        context.coordinator.textView = tv
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = context.coordinator.textView else { return }
        tv.font = font
        tv.textColor = textColor
        tv.insertionPointColor = textColor
        tv.typingAttributes = [
            .font: font,
            .foregroundColor: textColor
        ]
        tv.placeholderText = placeholder
        tv.placeholderColor = placeholderColor

        if tv.hasMarkedText() {
            return
        }
        if tv.string != text {
            tv.string = text
            let end = tv.string.utf16.count
            tv.setSelectedRange(NSRange(location: end, length: 0))
            tv.needsDisplay = true
        }
    }

    public final class FocusTextView: NSTextView {
        var placeholderText: String = ""
        var placeholderColor: NSColor = .placeholderTextColor
        var onMovedToWindow: (() -> Void)?

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil {
                onMovedToWindow?()
            }
        }

        public override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            if string.isEmpty && !placeholderText.isEmpty {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font ?? NSFont.systemFont(ofSize: 12),
                    .foregroundColor: placeholderColor
                ]
                let padding = textContainer?.lineFragmentPadding ?? 5
                let origin = textContainerOrigin
                let rect = NSRect(
                    x: origin.x + padding,
                    y: origin.y,
                    width: bounds.width - (origin.x + padding) * 2,
                    height: bounds.height - origin.y
                )
                (placeholderText as NSString).draw(in: rect, withAttributes: attrs)
            }
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: AutoFocusTextView
        weak var textView: FocusTextView?
        private var mountedAt: ContinuousClock.Instant = .now
        private var hasAcquiredFocus = false

        init(parent: AutoFocusTextView) {
            self.parent = parent
        }

        func scheduleFocus(for tv: FocusTextView) {
            mountedAt = .now
            hasAcquiredFocus = false
            attemptFocus(tv)

            let delays: [Double] = [0.0, 0.03, 0.09, 0.16]
            for delay in delays {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak tv] in
                    guard let self, let tv else { return }
                    self.attemptFocus(tv)
                }
            }
        }

        private func attemptFocus(_ tv: FocusTextView) {
            guard let window = tv.window, window.isVisible else { return }
            if window.firstResponder === tv {
                hasAcquiredFocus = true
                return
            }
            if !window.isKeyWindow {
                NSApp.activate()
                window.makeKey()
            }
            if window.makeFirstResponder(tv) {
                hasAcquiredFocus = true
                let end = tv.string.utf16.count
                tv.setSelectedRange(NSRange(location: end, length: 0))
            }
        }

        public func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            let newValue = tv.string
            if parent.text != newValue {
                parent.text = newValue
            }
            tv.needsDisplay = true
        }

        public func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if textView.hasMarkedText() {
                return false
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCommit?()
                return true
            }
            return false
        }

        public func textDidEndEditing(_ notification: Notification) {
            guard hasAcquiredFocus, ContinuousClock.now - mountedAt > .milliseconds(160) else {
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.parent.onEndEditingOutside?()
            }
        }
    }
}
