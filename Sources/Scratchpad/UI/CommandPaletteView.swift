import ScratchpadCore
import SwiftUI

/// `⌘K` Scheme B monochrome command palette: tonal search header band + full-width luminous list
/// + quiet tonal footer strip, with deterministic AppKit search focus and synced hover/keyboard highlight.
public struct CommandPaletteView: View {
    @Bindable public var store: ScratchpadStore
    public let theme: ResolvedTheme

    @State private var hoveredID: String?

    public var body: some View {
        let commands = store.filteredCommands

        VStack(alignment: .leading, spacing: 0) {
            // Top tonal search band
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.mutedText)

                AutoFocusTextField(
                    text: Binding(
                        get: { store.commandQuery },
                        set: { newVal in
                            store.commandQuery = newVal
                            store.commandCursor = 0
                        }
                    ),
                    placeholder: "Command…",
                    font: theme.nsFont(size: 13, weight: .regular),
                    textColor: theme.nsPrimaryText,
                    placeholderColor: theme.nsMutedText,
                    onCommit: {
                        store.executeSelectedCommand()
                    },
                    onCancel: {
                        store.commandQuery = ""
                        store.mode = .normal
                    }
                )
                .frame(maxWidth: .infinity)
                .frame(height: 19)

                Button {
                    store.commandQuery = ""
                    store.mode = .normal
                } label: {
                    Text("Esc")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 5.5)
                        .frame(minWidth: 19, minHeight: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(theme.inputFieldFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .strokeBorder(theme.hairlineBorder, lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .frame(height: 41)
            .background(theme.chromeBandFill)

            Rectangle()
                .fill(theme.chromeHairline)
                .frame(height: 0.5)

            // Full-width luminous command list
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    if commands.isEmpty {
                        Text("No matching commands")
                            .font(theme.noteFont)
                            .foregroundStyle(theme.mutedText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                    } else {
                        ForEach(Array(commands.enumerated()), id: \.element.id) { idx, cmd in
                            let selected = idx == min(store.commandCursor, commands.count - 1)
                            let hovered = hoveredID == cmd.id
                            Button {
                                store.commandCursor = idx
                                store.executeSelectedCommand()
                            } label: {
                                HStack(spacing: 9.5) {
                                    Image(systemName: cmd.icon)
                                        .font(.system(size: 11.5, weight: .regular))
                                        .foregroundStyle((selected || hovered) ? theme.primaryText : theme.secondaryText)
                                        .frame(width: 15)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(cmd.title)
                                            .font(theme.font(size: 12, weight: .regular))
                                            .foregroundStyle(theme.primaryText)
                                            .lineLimit(1)
                                        Text(cmd.subtitle)
                                            .font(theme.font(size: 10.5))
                                            .foregroundStyle(theme.mutedText)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 6)

                                    if let sc = cmd.shortcut {
                                        Text(sc)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(theme.secondaryText)
                                            .padding(.horizontal, 5.5)
                                            .frame(minWidth: 19, minHeight: 18)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                                    .fill(theme.elevatedSurface)
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                                    .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                                            )
                                    }
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .background(
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .fill(selected ? theme.rowSelectedFill : (hovered ? theme.rowHoverFill : .clear))
                                )
                            }
                            .buttonStyle(.plain)
                            .onHover { inside in
                                if inside {
                                    hoveredID = cmd.id
                                    store.commandCursor = idx
                                } else if hoveredID == cmd.id {
                                    hoveredID = nil
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(theme.contentCanvasFill)

            Rectangle()
                .fill(theme.chromeHairline)
                .frame(height: 0.5)

            // Quiet tonal footer bar anchoring the palette cleanly
            HStack(spacing: 12) {
                Text("↑↓ Navigate")
                    .font(theme.font(size: 10.5))
                    .foregroundStyle(theme.mutedText)
                Text("↵ Run")
                    .font(theme.font(size: 10.5))
                    .foregroundStyle(theme.mutedText)
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 29)
            .background(theme.chromeBandFill)
        }
    }
}
