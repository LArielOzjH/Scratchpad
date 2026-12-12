import AppKit
import ScratchpadCore
import SwiftUI

/// Horizontal wrapping flow layout for understated inline link chips.
public struct ChipFlowLayout: Layout {
    public var spacing: CGFloat = 6
    public var lineSpacing: CGFloat = 4

    public init(spacing: CGFloat = 6, lineSpacing: CGFloat = 4) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            let clampedW = min(size.width, maxWidth)
            if x > 0 && x + clampedW > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += clampedW + spacing
            totalWidth = max(totalWidth, min(maxWidth, x - spacing))
        }

        return CGSize(width: totalWidth, height: y + rowHeight)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height)
            )
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}

/// Pure monochrome, borderless scheme-free clickable chip (`↗ arXiv:...` / `📄 Book.pdf`).
public struct LinkChipView: View {
    public let token: LinkToken
    public let theme: ResolvedTheme
    public let onOpen: (LinkToken) -> Void
    public let onRevealFile: (LinkToken) -> Void

    @Environment(LinkHoverCoordinator.self) private var hoverCoordinator: LinkHoverCoordinator?
    @State private var isHovered = false

    public var body: some View {
        Button {
            hoverCoordinator?.clearHover()
            onOpen(token)
        } label: {
            HStack(spacing: 3.5) {
                Image(systemName: token.kind == .file ? "doc.text" : "arrow.up.right")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(theme.horizonGold.opacity(isHovered ? 1.0 : 0.82))
                Text(token.label)
                    .font(theme.font(size: 11))
                    .foregroundStyle(isHovered ? theme.primaryText : theme.secondaryText)
                    .underline(isHovered)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(isHovered ? theme.rowSelectedFill : theme.elevatedSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(isHovered ? theme.horizonGold.opacity(0.32) : .clear, lineWidth: 0.6)
            )
        }
        .buttonStyle(.plain)
        .onHover { inside in
            isHovered = inside
            hoverCoordinator?.handleHover(inside, token: token)
        }
        .contextMenu {
            Button(token.kind == .file ? "Open File" : "Open URL") {
                onOpen(token)
            }
            if token.kind == .file {
                Button("Reveal in Finder") {
                    onRevealFile(token)
                }
            }
            Button("Copy Target") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(token.target, forType: .string)
            }
        }
    }
}

/// Renders a note line cleanly: prose flows naturally alongside monochrome clickable chips, never showing raw `https://`.
public struct NoteLineView: View {
    public let line: String
    public let theme: ResolvedTheme
    public let onOpenLink: (LinkToken) -> Void
    public let onRevealFile: (LinkToken) -> Void
    public var onTapProse: (() -> Void)? = nil

    public var body: some View {
        let segments = LinkParser.parseNoteLine(line)
        if segments.isEmpty {
            Color.clear
                .frame(height: 5)
                .contentShape(Rectangle())
                .onTapGesture { onTapProse?() }
        } else {
            let linksOnly = segments.compactMap { seg -> LinkToken? in
                if case .link(let token) = seg { return token }
                return nil
            }
            let prosePieces = segments.compactMap { seg -> String? in
                if case .text(let str) = seg {
                    let trimmed = str.trimmingCharacters(in: CharacterSet(charactersIn: " ·|"))
                    return trimmed.isEmpty ? nil : str
                }
                return nil
            }

            if prosePieces.isEmpty && !linksOnly.isEmpty {
                ChipFlowLayout(spacing: 6, lineSpacing: 4) {
                    ForEach(linksOnly) { link in
                        LinkChipView(
                            token: link,
                            theme: theme,
                            onOpen: onOpenLink,
                            onRevealFile: onRevealFile
                        )
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    let cleanText = segments.map { seg -> String in
                        switch seg {
                        case .text(let s): return s
                        case .link(let tok): return tok.label
                        }
                    }.joined()

                    Text(cleanText)
                        .font(theme.noteFont)
                        .foregroundStyle(theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { onTapProse?() }

                    if !linksOnly.isEmpty {
                        ChipFlowLayout(spacing: 6, lineSpacing: 4) {
                            ForEach(linksOnly) { link in
                                LinkChipView(
                                    token: link,
                                    theme: theme,
                                    onOpen: onOpenLink,
                                    onRevealFile: onRevealFile
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
