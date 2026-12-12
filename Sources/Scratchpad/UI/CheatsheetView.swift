import AppKit
import ScratchpadCore
import SwiftUI

/// Bridges directly to the enclosing `NSScrollView` for strictly monotonic, trackpad-synced keyboard scrolling.
private struct ScrollViewControllerBridge: NSViewRepresentable {
    let command: ScrollCommand?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let command, command.id != context.coordinator.lastHandledID else { return }
        context.coordinator.lastHandledID = command.id

        guard let scrollView = nsView.enclosingScrollView,
              let docView = scrollView.documentView else { return }

        let clipView = scrollView.contentView
        let docHeight = docView.frame.height
        let clipHeight = clipView.bounds.height
        let maxY = max(0, docHeight - clipHeight)
        let curY = clipView.bounds.origin.y
        let isFlipped = docView.isFlipped

        let targetY: CGFloat
        switch command.action {
        case .down(let delta):
            targetY = isFlipped
                ? min(maxY, curY + CGFloat(delta))
                : max(0, curY - CGFloat(delta))
        case .up(let delta):
            targetY = isFlipped
                ? max(0, curY - CGFloat(delta))
                : min(maxY, curY + CGFloat(delta))
        case .top:
            targetY = isFlipped ? 0 : maxY
        case .bottom:
            targetY = isFlipped ? maxY : 0
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.11
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            clipView.animator().setBoundsOrigin(NSPoint(x: clipView.bounds.origin.x, y: round(targetY)))
        }
        scrollView.reflectScrolledClipView(clipView)
    }

    final class Coordinator {
        var lastHandledID: UUID?
    }
}

/// `?` Crisp, perfectly aligned macOS-native keyboard shortcuts sheet with monotonic Vim scrolling (`j`/`k`, `↑`/`↓`, `⌃D`/`⌃U`, `g`/`G`).
public struct CheatsheetView: View {
    @Bindable public var store: ScratchpadStore
    public let theme: ResolvedTheme

    private struct ShortcutRow: Identifiable {
        let id: Int
        let label: String
        let keys: [String]
        let isChord: Bool
    }

    private struct ShortcutSection: Identifiable {
        let id: String
        let title: String
        let rows: [ShortcutRow]
    }

    private let sections: [ShortcutSection] = [
        ShortcutSection(
            id: "nav",
            title: "Navigation",
            rows: [
                ShortcutRow(id: 0, label: "Move down / up", keys: ["j", "k"], isChord: false),
                ShortcutRow(id: 1, label: "Jump to top", keys: ["g", "g"], isChord: true),
                ShortcutRow(id: 2, label: "Jump to bottom", keys: ["G"], isChord: false),
                ShortcutRow(id: 3, label: "Present / Horizon", keys: ["1", "2"], isChord: false),
                ShortcutRow(id: 4, label: "Open sub-page", keys: ["↵"], isChord: false),
                ShortcutRow(id: 5, label: "Back / Close", keys: ["Esc"], isChord: false),
                ShortcutRow(id: 6, label: "Peek sub-tasks", keys: ["Tab"], isChord: false)
            ]
        ),
        ShortcutSection(
            id: "tasks",
            title: "Tasks",
            rows: [
                ShortcutRow(id: 7, label: "Toggle done", keys: ["x"], isChord: false),
                ShortcutRow(id: 8, label: "New task", keys: ["a"], isChord: false),
                ShortcutRow(id: 9, label: "Rename item", keys: ["i", "r"], isChord: false),
                ShortcutRow(id: 23, label: "Rename parent (sub-page)", keys: ["R"], isChord: false),
                ShortcutRow(id: 10, label: "Edit notes", keys: ["e"], isChord: false),
                ShortcutRow(id: 11, label: "Delete item", keys: ["d", "d"], isChord: true),
                ShortcutRow(id: 12, label: "Undo / Redo", keys: ["u", "⌃R"], isChord: false),
                ShortcutRow(id: 13, label: "Reorder item", keys: ["J", "K"], isChord: false),
                ShortcutRow(id: 14, label: "Prefetch to Present", keys: ["p"], isChord: false),
                ShortcutRow(id: 15, label: "Move Present ↔ Horizon", keys: ["m"], isChord: false),
                ShortcutRow(id: 16, label: "Toggle completed fold", keys: ["z"], isChord: false)
            ]
        ),
        ShortcutSection(
            id: "tools",
            title: "Tools",
            rows: [
                ShortcutRow(id: 17, label: "Open link / picker", keys: ["g", "x"], isChord: true),
                ShortcutRow(id: 18, label: "Reveal file in Finder", keys: ["g", "f"], isChord: true),
                ShortcutRow(id: 24, label: "Preview link / abstract", keys: ["g", "p"], isChord: true),
                ShortcutRow(id: 19, label: "Filter list", keys: ["/"], isChord: false),
                ShortcutRow(id: 20, label: "Command palette", keys: ["⌘K", ":"], isChord: false),
                ShortcutRow(id: 21, label: "Pin panel on top", keys: ["⌘⇧P"], isChord: false),
                ShortcutRow(id: 22, label: "Preferences", keys: ["⌘,"], isChord: false)
            ]
        )
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top tonal header band
            HStack {
                Text("Keyboard Shortcuts")
                    .font(theme.font(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Button {
                    store.mode = .normal
                } label: {
                    keyCap("Esc", onChromeBand: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .frame(height: 39)
            .background(theme.chromeBandFill)

            Rectangle()
                .fill(theme.chromeHairline)
                .frame(height: 0.5)

            // Full-width luminous shortcuts canvas
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(section.title)
                                .font(theme.font(size: 10.5, weight: .medium))
                                .foregroundStyle(theme.mutedText)
                                .padding(.bottom, 1)

                            ForEach(section.rows) { row in
                                HStack(alignment: .center, spacing: 8) {
                                    Text(row.label)
                                        .font(theme.font(size: 11.5))
                                        .foregroundStyle(theme.primaryText)
                                        .lineLimit(1)

                                    Spacer(minLength: 8)

                                    HStack(spacing: row.isChord ? 2 : 4) {
                                        ForEach(Array(row.keys.enumerated()), id: \.offset) { _, key in
                                            keyCap(key)
                                        }
                                    }
                                }
                                .frame(height: 20)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(ScrollViewControllerBridge(command: store.cheatsheetScrollCommand))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(theme.contentCanvasFill)

            Rectangle()
                .fill(theme.chromeHairline)
                .frame(height: 0.5)

            // Matching quiet tonal footer strip
            HStack(spacing: 12) {
                Text("j / k Scroll")
                    .font(theme.font(size: 10.5))
                    .foregroundStyle(theme.mutedText)
                Text("? Close")
                    .font(theme.font(size: 10.5))
                    .foregroundStyle(theme.mutedText)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 29)
            .background(theme.chromeBandFill)
        }
    }

    private func keyCap(_ text: String, onChromeBand: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .default))
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 5.5)
            .frame(minWidth: 19, minHeight: 18)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(onChromeBand ? theme.inputFieldFill : theme.elevatedSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(theme.hairlineBorder, lineWidth: 0.6)
            )
    }
}
