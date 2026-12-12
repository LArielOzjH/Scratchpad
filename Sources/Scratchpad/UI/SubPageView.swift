import AppKit
import ScratchpadCore
import SwiftUI

/// Clean monochrome 1-level Sub-Page seamlessly continuing the frosted canvas.
public struct SubPageView: View {
    @Bindable public var store: ScratchpadStore
    public let parentRef: ParentRef
    public let item: TodoItem
    public let theme: ResolvedTheme

    @State private var isTitleHovered: Bool = false
    @State private var isNoteHovered: Bool = false

    private var isEditingParentTitle: Bool {
        if case .insert(.editRoot(let id, _)) = store.mode {
            return id == item.id
        }
        return false
    }

    private var isTitleFocused: Bool {
        store.mode == .normal && store.subPageFocus == .title
    }

    private var isNoteFocused: Bool {
        store.mode == .normal && store.subPageFocus == .note
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 11) {
                    // Parent title (navigate with k/↑ + i/r/↵, press R anytime, or single-click) + progress line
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
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isTitleFocused ? theme.rowSelectedFill : (isTitleHovered ? theme.rowHoverFill : .clear))
                                )
                                .padding(.horizontal, -8)
                                .contentShape(Rectangle())
                                .onHover { isTitleHovered = $0 }
                                .onTapGesture {
                                    store.beginEditParentTitle()
                                }
                                .contextMenu {
                                    Button("Edit Title") { store.beginEditParentTitle() }
                                    Button("Edit Notes") { store.beginNoteEdit() }
                                    Button(item.isDone ? "Mark Undone" : "Mark Done") {
                                        store.toggleParentDone(parentRef)
                                    }
                                }
                                .help("Click, press i/r/↵ when selected, or press R anytime")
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
                    .id("subpage-title")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)

                    // Plain Markdown note area (navigate with j/k + i/r/↵, press e anytime, or single-click)
                    Group {
                        if store.mode == .noteEdit {
                            VStack(alignment: .trailing, spacing: 3) {
                                AutoFocusTextView(
                                    text: $store.noteEditorText,
                                    placeholder: "Write notes, paste URLs, or drop files…",
                                    font: theme.nsFont(size: 12, weight: .regular),
                                    textColor: theme.nsPrimaryText,
                                    placeholderColor: theme.nsMutedText,
                                    onCommit: {
                                        store.commitNoteEdit()
                                    },
                                    onEndEditingOutside: {
                                        if store.mode == .noteEdit {
                                            store.commitNoteEdit()
                                        }
                                    }
                                )
                                .frame(minHeight: 74, maxHeight: 144)

                                Text("Esc / ⌘↵ to save")
                                    .font(theme.font(size: 9.5))
                                    .foregroundStyle(theme.mutedText)
                                    .padding(.trailing, 4)
                            }
                            .padding(.horizontal, 7)
                            .padding(.top, 5)
                            .padding(.bottom, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(theme.inputFieldFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(theme.horizonGold.opacity(0.62), lineWidth: 0.85)
                            )
                            .padding(.horizontal, 8)
                        } else if !item.notes.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(Array(item.notes.enumerated()), id: \.offset) { _, line in
                                    NoteLineView(
                                        line: line,
                                        theme: theme,
                                        onOpenLink: { store.onOpenLink?($0) },
                                        onRevealFile: { store.onRevealFile?($0) },
                                        onTapProse: { store.beginNoteEdit() }
                                    )
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isNoteFocused ? theme.rowSelectedFill : (isNoteHovered ? theme.rowHoverFill : .clear))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        store.beginNoteEdit()
                                    }
                            )
                            .padding(.horizontal, 4)
                            .onHover { isNoteHovered = $0 }
                            .contextMenu {
                                Button("Edit Notes") { store.beginNoteEdit() }
                                Divider()
                                Button("Clear Notes", role: .destructive) { store.clearActiveNotes() }
                            }
                            .help("Click text, press i/r/↵ when selected, or press e anytime")
                        } else {
                            Button {
                                store.beginNoteEdit()
                            } label: {
                                Text("Add note…")
                                    .font(theme.font(size: 11.5))
                                    .foregroundStyle(isNoteFocused || isNoteHovered ? theme.secondaryText : theme.mutedText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(isNoteFocused ? theme.rowSelectedFill : (isNoteHovered ? theme.rowHoverFill : .clear))
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 4)
                            .onHover { isNoteHovered = $0 }
                            .help("Click, press i/r/↵ when selected, or press e anytime")
                        }
                    }
                    .id("subpage-note")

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
                                        parentRef: parentRef,
                                        sub: sub,
                                        isSelected: store.mode == .normal && store.subPageFocus == .subTodo(index),
                                        isLongTermParent: parentRef.horizon == .longTerm,
                                        store: store,
                                        theme: theme,
                                        onSelect: {
                                            store.selectSubPageFocus(.subTodo(index))
                                        },
                                        onToggleDone: {
                                            store.selectSubPageFocus(.subTodo(index))
                                            store.toggleSubTodo(parentRef: parentRef, subID: sub.id)
                                        },
                                        onEdit: {
                                            store.selectSubPageFocus(.subTodo(index))
                                            store.beginEditFocused()
                                        },
                                        onTogglePrefetch: {
                                            store.selectSubPageFocus(.subTodo(index))
                                            store.togglePrefetchForFocused()
                                        },
                                        onDelete: {
                                            store.selectSubPageFocus(.subTodo(index))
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
            .onChange(of: store.subPageFocus) { _, newFocus in
                withAnimation(.easeOut(duration: 0.12)) {
                    switch newFocus {
                    case .title:
                        proxy.scrollTo("subpage-title", anchor: .top)
                    case .note:
                        proxy.scrollTo("subpage-note", anchor: nil)
                    case .subTodo(let newIdx):
                        let subs = store.activeSubTodos
                        if newIdx >= 0 && newIdx < subs.count {
                            proxy.scrollTo(subs[newIdx].id, anchor: nil)
                        }
                    }
                }
            }
        }
    }
}

private struct SubTodoRowView: View {
    let parentRef: ParentRef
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

    @Environment(LinkHoverCoordinator.self) private var hoverCoordinator: LinkHoverCoordinator?
    @State private var isHovered = false

    private var singleBareLink: LinkToken? {
        let parsed = sub.parsed
        return (parsed.isBareLinkOnly && parsed.links.count == 1) ? parsed.links.first : nil
    }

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
                if let bare = singleBareLink {
                    HStack(spacing: 5) {
                        Image(systemName: bare.kind == .file ? "doc.text" : "arrow.up.right")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(theme.horizonGold.opacity(sub.isDone ? 0.45 : 0.88))
                        Text(sub.displayTitle)
                            .font(theme.titleFont)
                            .foregroundStyle(sub.isDone ? theme.mutedText : theme.primaryText)
                            .strikethrough(sub.isDone, color: theme.mutedText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if store.loadingMetadataTargets.contains(bare.target) {
                            Text("Fetching…")
                                .font(theme.font(size: 10))
                                .foregroundStyle(theme.mutedText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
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
        .onTapGesture(count: 2) { onEdit() }
        .onTapGesture(count: 1) { onSelect() }
        .onHover { inside in
            isHovered = inside
            if let bare = singleBareLink {
                hoverCoordinator?.handleHover(inside, token: bare)
            }
        }
        .contextMenu {
            Button("Edit Title") { onEdit() }
            if TaskTextParser.bareWebURLToUnfurl(in: sub.rawText) != nil {
                Button("Fetch Title") {
                    store.fetchTitleForSubTodo(parentID: parentRef.id, subID: sub.id, horizon: parentRef.horizon)
                }
            }
            if let firstLink = sub.links.first {
                Button(firstLink.kind == .file ? "Open File" : "Open Link") {
                    store.onOpenLink?(firstLink)
                }
            }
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
