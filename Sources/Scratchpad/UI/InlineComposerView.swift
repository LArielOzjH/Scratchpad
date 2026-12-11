import ScratchpadCore
import SwiftUI

/// Deterministic native AppKit inline row editor used when renaming a task or sub-task
/// (`i` / `r` / context menu). Guarantees focus inside `NSPopover` and cleanly commits on blur.
public struct InlineComposerView: View {
    @Bindable public var store: ScratchpadStore
    public let theme: ResolvedTheme
    public let placeholder: String

    public var body: some View {
        HStack(spacing: 9) {
            Circle()
                .strokeBorder(theme.horizonGold.opacity(0.82), lineWidth: 1.25)
                .frame(width: 15, height: 15)

            AutoFocusTextField(
                text: $store.composerText,
                placeholder: placeholder,
                font: theme.nsFont(size: 13, weight: .regular),
                textColor: theme.nsPrimaryText,
                placeholderColor: theme.nsMutedText,
                onCommit: {
                    store.commitInsert(continueAdding: false)
                },
                onCancel: {
                    store.cancelInsert()
                },
                onEndEditingOutside: {
                    if case .insert(.editRoot) = store.mode {
                        store.commitInsert(continueAdding: false)
                    } else if case .insert(.editSub) = store.mode {
                        store.commitInsert(continueAdding: false)
                    }
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: 19)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, theme.rowVerticalPadding)
        .background(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(theme.inputFieldFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .strokeBorder(theme.horizonGold.opacity(0.62), lineWidth: 0.85)
        )
    }
}
