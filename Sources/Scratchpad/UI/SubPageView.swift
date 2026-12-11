import ScratchpadCore
import SwiftUI

/// Clean monochrome 1-level Sub-Page seamlessly continuing the frosted canvas.
public struct SubPageView: View {
    @Bindable public var store: ScratchpadStore
    public let parentRef: ParentRef
    public let item: TodoItem
    public let theme: ResolvedTheme

    @FocusState private var isNoteEditorFocused: Bool
    @State private var isTitleHovered: Bool = false

    private var isEditingParentTitle: Bool {
        if case .insert(.editRoot(let id, _)) = store.mode {
            return id == item.id
        }
        return false
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    // Parent title (click or press R to rename inline) + ultra-subtle progress line
                    VStack(alignment: .leading, spacing: 7) {
                        if isEditingParentTitle {
                            AutoFocusTextField(
                                text: $store.composerText,
                                placeholder: "Task title…",
                                font: theme.nsFont(size: 14.5, weight: .medium),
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
                                    }
                                }
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: 21)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(theme.inputFieldFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(theme.horizonGold.opacity(0.62), lineWidth: 0.85)
                            )
                        } else {
                            Text(item.displayTitle)
                                .font(theme.titleBoldFont)
                                .foregroundStyle(item.isDone ? theme.mutedText : theme.primaryText)
                                .strikethrough(item.isDone, color: theme.mutedText)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(isTitleHovered ? theme.rowHoverFill : .clear)
                                )
                                .padding(.horizontal, -4)
                                .contentShape(Rectangle())
                                .onHover { isTitleHovered = $0 }
                                .onTapGesture {
                                    store.beginEditParentTitle()
                                }
                                .help("Click or press R to rename")
                        }

                        if !item.subTodos.isEmpty {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(theme.divider)
                                    Capsule()
                                        .fill(theme.horizonGold.opacity(0.88))
                                        .frame(width: max(0, geo.size.width * item.subProgressRatio))
                                }
                            }
                            .frame(height: 1.5)
                        }

                        if !item.titleLinks.isEmpty {
                            ChipFlowLayout(spacing: 6, lineSpacing: 3) {
                                ForEach(item.titleLinks) { link in
                                    LinkChipView(
                                        token: link,
                                        theme: theme,
                                        onOpen: { store.onOpenLink?($0) },
                                        onRevealFile: { store.onRevealFile?($0) }
                                    )
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)

                    // Plain Markdown note area (quiet when empty)
                    if store.mode == .noteEdit {
                        TextEditor(text: $store.noteEditorText)
                            .font(theme.noteFont)
                            .foregroundStyle(theme.primaryText)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 72, maxHeight: 140)
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(theme.elevatedSurface)
                            )
                            .focused($isNoteEditorFocused)
                            .onAppear {
                                DispatchQueue.main.async { isNoteEditorFocused = true }
                            }
                            .padding(.horizontal, 12)
                    } else if !item.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(item.notes.enumerated()), id: \.offset) { _, line in
                                NoteLineView(
                                    line: line,
                                    theme: theme,
                                    onOpenLink: { store.onOpenLink?($0) },
                                    onRevealFile: { store.onRevealFile?($0) }
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { store.beginNoteEdit() }
                    } else {
                        Button {
                            store.beginNoteEdit()
                        } label: {
                            Text("Add note…")
                                .font(theme.font(size: 11.5))
                                .foregroundStyle(theme.mutedText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 12)
                    }

                    if !item.subTodos.isEmpty {
                        Rectangle()
                            .fill(theme.divider)
                            .frame(height: 0.75)
                            .padding(.horizontal, 12)

                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(item.subTodos.enumerated()), id: \.element.id) { index, sub in
                                if case .insert(.editSub(let pID, let sID, _)) = store.mode,
                                   pID == parentRef.id, sID == sub.id {
                                    InlineComposerView(
                                        store: store,
                                        theme: theme,
                                        placeholder: "Edit sub-task…"
                                    )
                                    .id(sub.id)
                                } else {
                                    SubTodoRowView(
                                        sub: sub,
                                        isSelected: store.mode == .normal && store.subCursor == index,
                                        isLongTermParent: parentRef.horizon == .longTerm,
                                        store: store,
                                        theme: theme,
                                        onSelect: {
                                            store.subCursor = index
                                            store.mode = .normal
                                        },
                                        onToggleDone: {
                                            store.subCursor = index
                                            store.toggleSubTodo(parentRef: parentRef, subID: sub.id)
                                        },
                                        onEdit: {
                                            store.subCursor = index
                                            store.beginEditFocused()
                                        },
                                        onTogglePrefetch: {
                                            store.subCursor = index
                                            store.togglePrefetchForFocused()
                                        },
                                        onDelete: {
                                            store.subCursor = index
                                            store.deleteFocused()
                                        }
                                    )
                                    .id(sub.id)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onChange(of: store.subCursor) { _, newIdx in
                let subs = store.activeSubTodos
                if newIdx >= 0 && newIdx < subs.count {
                    withAnimation(.easeOut(duration: 0.10)) {
                        proxy.scrollTo(subs[newIdx].id, anchor: .center)
                    }
                }
            }
        }
    }
}

private struct SubTodoRowView: View {
    let sub: SubTodo
    let isSelected: Bool
    let isLongTermParent: Bool
    let store: ScratchpadStore
    let theme: ResolvedTheme
    let onSelect: () -> Void
    let onToggleDone: () -> Void
    let onEdit: () -> Void
    let onTogglePrefetch: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 8.5) {
            Button(action: onToggleDone) {
                ZStack {
                    Circle()
                        .strokeBorder(
                            sub.isDone ? theme.mutedText.opacity(0.7) : theme.checkboxStroke,
                            lineWidth: 1.3
                        )
                        .frame(width: 15, height: 15)

                    if sub.isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7.5, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2.5) {
                Text(sub.displayTitle)
                    .font(theme.titleFont)
                    .foregroundStyle(sub.isDone ? theme.mutedText : theme.primaryText)
                    .strikethrough(sub.isDone, color: theme.mutedText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !sub.links.isEmpty {
                    ChipFlowLayout(spacing: 5, lineSpacing: 3) {
                        ForEach(sub.links) { link in
                            LinkChipView(
                                token: link,
                                theme: theme,
                                onOpen: { store.onOpenLink?($0) },
                                onRevealFile: { store.onRevealFile?($0) }
                            )
                        }
                    }
                }
            }

            // Strictly zero hover buttons & zero layout shift:
            // Only shows a quiet 4.5pt dot when already prefetched into Present (toggle anytime with `p` or right-click).
            if isLongTermParent && sub.isPrefetchedToday {
                Circle()
                    .fill(theme.horizonGold.opacity(sub.isDone ? 0.35 : 0.90))
                    .frame(width: 4.5, height: 4.5)
                    .help("Active in Present (p to toggle)")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(isSelected ? theme.rowSelectedFill : (isHovered ? theme.rowHoverFill : .clear))
        )
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Edit Title") { onEdit() }
            Button(sub.isDone ? "Mark Undone" : "Mark Done") { onToggleDone() }
            if isLongTermParent {
                Button(sub.isPrefetchedToday ? "Evict from Present" : "Prefetch to Present") {
                    onTogglePrefetch()
                }
            }
            Divider()
            Button("Delete", role: .destructive) { onDelete() }
        }
    }
}
