import AppKit
import ScratchpadCore
import SwiftUI

public struct TaskListView: View {
    @Bindable public var store: ScratchpadStore
    public let theme: ResolvedTheme

    public var body: some View {
        let rows = store.rootRows
        let activeCount = store.activePresentRows.count
        let completedTopCount = store.completedPresentTopCount
        let showingCompletedInline = store.horizon == .today && completedTopCount > 0

        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 1) {
                    if rows.isEmpty && !showingCompletedInline {
                        emptyState
                    } else {
                        if store.horizon == .today && activeCount == 0 && completedTopCount > 0 {
                            Text("All done for now")
                                .font(theme.font(size: 12))
                                .foregroundStyle(theme.mutedText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                        }

                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if showingCompletedInline && index == activeCount {
                                completedDrawerHeader(count: completedTopCount)
                            }

                            if isEditingRow(row) {
                                InlineComposerView(
                                    store: store,
                                    theme: theme,
                                    placeholder: row.isInlineSub ? "Edit sub-task…" : "Edit task…"
                                )
                                .padding(.leading, row.isInlineSub ? 20 : 0)
                                .id(row.id)
                            } else if case .inlineSub(let parent, let parentHorizon, let sub) = row {
                                InlineSubRowView(
                                    parent: parent,
                                    parentHorizon: parentHorizon,
                                    sub: sub,
                                    isSelected: store.mode == .normal && store.rootCursor == index,
                                    store: store,
                                    theme: theme,
                                    onSelect: {
                                        store.rootCursor = index
                                        store.mode = .normal
                                    },
                                    onToggleDone: {
                                        store.rootCursor = index
                                        store.toggleRootRow(row)
                                    },
                                    onDrillIn: {
                                        store.rootCursor = index
                                        store.drillInto(row: row)
                                    },
                                    onEdit: {
                                        store.rootCursor = index
                                        store.beginEditFocused()
                                    },
                                    onTogglePrefetch: {
                                        store.rootCursor = index
                                        store.togglePrefetchForFocused()
                                    },
                                    onDelete: {
                                        store.rootCursor = index
                                        store.deleteFocused()
                                    }
                                )
                                .id(row.id)
                            } else {
                                TaskRowView(
                                    row: row,
                                    isSelected: store.mode == .normal && store.rootCursor == index,
                                    isExpanded: isRowExpanded(row),
                                    store: store,
                                    theme: theme,
                                    onSelect: {
                                        store.rootCursor = index
                                        store.mode = .normal
                                    },
                                    onToggleDone: {
                                        store.rootCursor = index
                                        store.toggleRootRow(row)
                                    },
                                    onDrillIn: {
                                        store.rootCursor = index
                                        store.drillInto(row: row)
                                    },
                                    onEdit: {
                                        store.rootCursor = index
                                        store.beginEditFocused()
                                    },
                                    onDelete: {
                                        store.rootCursor = index
                                        store.deleteFocused()
                                    }
                                )
                                .id(row.id)
                            }
                        }

                        if showingCompletedInline && !store.showCompletedInPresent && store.filterQuery.isEmpty {
                            completedDrawerHeader(count: completedTopCount)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onChange(of: store.rootCursor) { _, newIdx in
                let currentRows = store.rootRows
                if newIdx >= 0 && newIdx < currentRows.count {
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(currentRows[newIdx].id, anchor: nil)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func completedDrawerHeader(count: Int) -> some View {
        CompletedDrawerBar(
            count: count,
            isExpanded: store.showCompletedInPresent || !store.filterQuery.isEmpty,
            theme: theme,
            onToggle: { store.toggleCompletedFold() },
            onArchive: { store.archiveCompletedInCurrentHorizon() }
        )
    }

    private func isEditingRow(_ row: RootRow) -> Bool {
        switch store.mode {
        case .insert(.editRoot(let id, _)):
            switch row {
            case .native(let item, _), .prefetchedParent(let item):
                return item.id == id
            case .prefetchedSub, .inlineSub:
                return false
            }
        case .insert(.editSub(let parentID, let subID, _)):
            switch row {
            case .prefetchedSub(let parent, let sub), .inlineSub(let parent, _, let sub):
                return parent.id == parentID && sub.id == subID
            default:
                return false
            }
        default:
            return false
        }
    }

    private func isRowExpanded(_ row: RootRow) -> Bool {
        switch row {
        case .native(let item, _), .prefetchedParent(let item):
            return store.expandedInlineIDs.contains(item.id)
        case .prefetchedSub, .inlineSub:
            return false
        }
    }

    private var emptyState: some View {
        VStack(spacing: 5) {
            Text(store.filterQuery.isEmpty
                 ? (store.horizon == .today ? "No tasks" : "Nothing on the horizon")
                 : "No matches")
                .font(theme.titleFont)
                .foregroundStyle(theme.mutedText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 92)
    }
}

private struct CompletedDrawerBar: View {
    let count: Int
    let isExpanded: Bool
    let theme: ResolvedTheme
    let onToggle: () -> Void
    let onArchive: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onToggle) {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text("Completed · \(count)")
                        .font(theme.font(size: 10.5, weight: .medium).monospacedDigit())
                }
                .foregroundStyle(isHovered ? theme.secondaryText : theme.mutedText)
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Hide completed (z)" : "Show completed (z)")

            Spacer()

            if isHovered || isExpanded {
                Button("Archive", action: onArchive)
                    .buttonStyle(.plain)
                    .font(theme.font(size: 10.5))
                    .foregroundStyle(theme.mutedText)
                    .help("Move completed items to ~/.scratchpad/archive.md")
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .onHover { isHovered = $0 }
    }
}

/// First-class keyboard-navigable inline sub-task row expanded via `Tab`.
private struct InlineSubRowView: View {
    let parent: TodoItem
    let parentHorizon: Horizon
    let sub: SubTodo
    let isSelected: Bool
    let store: ScratchpadStore
    let theme: ResolvedTheme
    let onSelect: () -> Void
    let onToggleDone: () -> Void
    let onDrillIn: () -> Void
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
                            sub.isDone ? theme.mutedText.opacity(0.65) : theme.checkboxStroke,
                            lineWidth: 1.15
                        )
                        .frame(width: 13.5, height: 13.5)

                    if sub.isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7.5, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                if let bare = singleBareLink {
                    HStack(spacing: 4.5) {
                        Image(systemName: bare.kind == .file ? "doc.text" : "arrow.up.right")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(theme.horizonGold.opacity(sub.isDone ? 0.45 : 0.88))
                        Text(sub.displayTitle)
                            .font(theme.font(size: 12))
                            .foregroundStyle(sub.isDone ? theme.mutedText : theme.secondaryText)
                            .strikethrough(sub.isDone, color: theme.mutedText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if store.loadingMetadataTargets.contains(bare.target) {
                            Text("Fetching…")
                                .font(theme.font(size: 9.5))
                                .foregroundStyle(theme.mutedText)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(sub.displayTitle)
                        .font(theme.font(size: 12))
                        .foregroundStyle(sub.isDone ? theme.mutedText : theme.secondaryText)
                        .strikethrough(sub.isDone, color: theme.mutedText)
                        .lineLimit(2)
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

            if parentHorizon == .longTerm && sub.isPrefetchedToday {
                Circle()
                    .fill(theme.horizonGold.opacity(sub.isDone ? 0.35 : 0.9))
                    .frame(width: 4, height: 4)
                    .help("Active in Present (p)")
            }
        }
        .padding(.leading, 28)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? theme.rowSelectedFill : (isHovered ? theme.rowHoverFill : .clear))
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onDrillIn() }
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
                    store.fetchTitleForSubTodo(parentID: parent.id, subID: sub.id, horizon: parentHorizon)
                }
            }
            if let firstLink = sub.links.first {
                Button(firstLink.kind == .file ? "Open File" : "Open Link") {
                    store.onOpenLink?(firstLink)
                }
            }
            Button(sub.isDone ? "Mark Undone" : "Mark Done") { onToggleDone() }
            Button("Open Parent Sub-Page") { onDrillIn() }
            if parentHorizon == .longTerm {
                Button(sub.isPrefetchedToday ? "Evict from Present" : "Prefetch to Present") {
                    onTogglePrefetch()
                }
            }
            Divider()
            Button("Delete", role: .destructive) { onDelete() }
        }
    }
}

private struct TaskRowView: View {
    let row: RootRow
    let isSelected: Bool
    let isExpanded: Bool
    let store: ScratchpadStore
    let theme: ResolvedTheme
    let onSelect: () -> Void
    let onToggleDone: () -> Void
    let onDrillIn: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(LinkHoverCoordinator.self) private var hoverCoordinator: LinkHoverCoordinator?
    @State private var isHovered = false

    private var singleBareLink: LinkToken? {
        let parsed = row.parsed
        return (parsed.isBareLinkOnly && parsed.links.count == 1) ? parsed.links.first : nil
    }

    private var canFetchBareTitle: Bool {
        switch row {
        case .native(let item, _), .prefetchedParent(let item):
            return TaskTextParser.bareWebURLToUnfurl(in: item.rawText) != nil
        case .prefetchedSub(_, let sub), .inlineSub(_, _, let sub):
            return TaskTextParser.bareWebURLToUnfurl(in: sub.rawText) != nil
        }
    }

    private var parentItemIfAny: TodoItem? {
        switch row {
        case .native(let item, _), .prefetchedParent(let item):
            return item
        case .prefetchedSub, .inlineSub:
            return nil
        }
    }

    private var prefetchedParentLabel: String? {
        switch row {
        case .prefetchedSub(let parent, _):
            return parent.displayTitle
        case .prefetchedParent:
            return "Horizon"
        case .native, .inlineSub:
            return nil
        }
    }

    private var visibleLinks: [LinkToken] {
        switch row {
        case .native(let item, _), .prefetchedParent(let item):
            return item.titleLinks
        case .prefetchedSub(_, let sub), .inlineSub(_, _, let sub):
            return sub.links
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            // Clean monochrome circular checkbox
            Button(action: onToggleDone) {
                ZStack {
                    Circle()
                        .strokeBorder(
                            row.isDone ? theme.mutedText.opacity(0.7) : theme.checkboxStroke,
                            lineWidth: 1.3
                        )
                        .frame(width: 16, height: 16)

                    if row.isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)

            // Pure single-column text
            VStack(alignment: .leading, spacing: 2) {
                if let bare = singleBareLink {
                    HStack(spacing: 5) {
                        Image(systemName: bare.kind == .file ? "doc.text" : "arrow.up.right")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(theme.horizonGold.opacity(row.isDone ? 0.45 : 0.88))
                        Text(row.displayTitle)
                            .font(theme.titleFont)
                            .foregroundStyle(row.isDone ? theme.mutedText : theme.primaryText)
                            .strikethrough(row.isDone, color: theme.mutedText)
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
                    Text(row.displayTitle)
                        .font(theme.titleFont)
                        .foregroundStyle(row.isDone ? theme.mutedText : theme.primaryText)
                        .strikethrough(row.isDone, color: theme.mutedText)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let parentTitle = prefetchedParentLabel {
                    HStack(spacing: 4.5) {
                        Circle()
                            .fill(theme.horizonGold.opacity(row.isDone ? 0.35 : 0.85))
                            .frame(width: 4, height: 4)
                        Text(parentTitle)
                            .font(theme.font(size: 10))
                            .foregroundStyle(theme.mutedText)
                            .lineLimit(1)
                    }
                }

                if singleBareLink == nil && !visibleLinks.isEmpty {
                    ChipFlowLayout(spacing: 5, lineSpacing: 3) {
                        ForEach(visibleLinks) { link in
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

            // Quiet right-hand micro state (strictly zero layout shift on hover or cursor move)
            HStack(spacing: 5.5) {
                if let item = parentItemIfAny {
                    if store.horizon == .longTerm && item.hasPrefetchedPresence {
                        Circle()
                            .fill(theme.horizonGold)
                            .frame(width: 4.5, height: 4.5)
                            .help("Active in Present")
                    }

                    if !item.subTodos.isEmpty {
                        Text("\(item.completedSubCount)/\(item.totalSubCount)")
                            .font(theme.font(size: 10).monospacedDigit())
                            .foregroundStyle(theme.mutedText)
                    }
                }

                // Fixed-width chevron slot toggled solely via opacity -> 0px horizontal reflow ever
                Button(action: onDrillIn) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(theme.mutedText)
                        .frame(width: 10, height: 14)
                }
                .buttonStyle(.plain)
                .opacity(((parentItemIfAny?.hasDetails ?? false) || isSelected || isHovered) ? 1 : 0)
                .allowsHitTesting((parentItemIfAny?.hasDetails ?? false) || isSelected || isHovered)
                .help("Open sub-page (↵) · Tab to expand inline")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, theme.rowVerticalPadding)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? theme.rowSelectedFill : (isHovered ? theme.rowHoverFill : .clear))
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onDrillIn() }
        .onTapGesture(count: 1) { onSelect() }
        .onHover { inside in
            isHovered = inside
            if let bare = singleBareLink {
                hoverCoordinator?.handleHover(inside, token: bare)
            }
        }
        .contextMenu {
            Button("Edit Title") { onEdit() }
            if canFetchBareTitle {
                Button("Fetch Title") {
                    switch row {
                    case .native(let item, let h):
                        store.fetchTitleForRootItem(id: item.id, horizon: h)
                    case .prefetchedParent(let item):
                        store.fetchTitleForRootItem(id: item.id, horizon: .longTerm)
                    case .prefetchedSub(let parent, let sub):
                        store.fetchTitleForSubTodo(parentID: parent.id, subID: sub.id, horizon: .longTerm)
                    case .inlineSub(let parent, let h, let sub):
                        store.fetchTitleForSubTodo(parentID: parent.id, subID: sub.id, horizon: h)
                    }
                }
            }
            Button("Open Sub-Page") { onDrillIn() }
            Button(row.isDone ? "Mark Undone" : "Mark Done") { onToggleDone() }
            if store.horizon == .longTerm || row.isPrefetched {
                Button(row.isPrefetched ? "Evict from Present" : "Prefetch to Present") {
                    onSelect()
                    store.togglePrefetchForFocused()
                }
            }
            Divider()
            Button("Delete", role: .destructive) { onDelete() }
        }
    }
}
