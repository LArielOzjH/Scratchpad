import Foundation
import Observation

public struct ParentRef: Equatable, Hashable, Sendable {
    public let id: UUID
    public let horizon: Horizon

    public init(id: UUID, horizon: Horizon) {
        self.id = id
        self.horizon = horizon
    }
}

/// Unified vertical cursor inside a 1-level Sub-Page:
/// `j`/`k` and `↑`/`↓` walk seamlessly across Title → Note → Sub-tasks,
/// so `i`/`r`/`↵` always edit whichever region is currently focused.
public enum SubPageFocus: Equatable, Hashable, Sendable {
    case title
    case note
    case subTodo(Int)

    public var subTodoIndex: Int? {
        if case .subTodo(let idx) = self { return idx }
        return nil
    }
}

public enum InsertTarget: Equatable, Sendable {
    case newRoot(horizon: Horizon, index: Int)
    case editRoot(itemID: UUID, horizon: Horizon)
    case newSub(parentID: UUID, horizon: Horizon, index: Int)
    case editSub(parentID: UUID, subID: UUID, horizon: Horizon)
}

public enum LinkAction: Equatable, Sendable {
    case open
    case reveal

    public var heading: String {
        switch self {
        case .open: return "Open Link"
        case .reveal: return "Reveal in Finder"
        }
    }
}

public struct LinkPickerState: Equatable, Sendable {
    public let action: LinkAction
    public let links: [LinkToken]
    public var cursor: Int
    public var showPreview: Bool

    public init(action: LinkAction, links: [LinkToken], cursor: Int = 0, showPreview: Bool = false) {
        self.action = action
        self.links = links
        self.cursor = cursor
        self.showPreview = showPreview
    }

    public var selectedLink: LinkToken? {
        guard cursor >= 0, cursor < links.count else { return nil }
        return links[cursor]
    }
}

public enum VimMode: Equatable, Sendable {
    case normal
    case insert(InsertTarget)
    case filter
    case noteEdit
    case commandPalette
    case linkPicker
    case appearance
    case cheatsheet

    public var badgeText: String {
        switch self {
        case .normal: return "NORMAL"
        case .insert: return "INSERT"
        case .filter: return "FILTER"
        case .noteEdit: return "NOTE"
        case .commandPalette: return "CMD"
        case .linkPicker: return "LINK"
        case .appearance: return "STYLE"
        case .cheatsheet: return "KEYS"
        }
    }

    public var isTextEntry: Bool {
        switch self {
        case .insert, .filter, .noteEdit, .commandPalette:
            return true
        case .normal, .linkPicker, .appearance, .cheatsheet:
            return false
        }
    }
}

public enum RootRow: Identifiable, Equatable, Sendable {
    case native(item: TodoItem, horizon: Horizon)
    case prefetchedParent(item: TodoItem)
    case prefetchedSub(parent: TodoItem, sub: SubTodo)
    case inlineSub(parent: TodoItem, parentHorizon: Horizon, sub: SubTodo)

    public var id: String {
        switch self {
        case .native(let item, let h):
            return "native-\(h.rawValue)-\(item.id.uuidString)"
        case .prefetchedParent(let item):
            return "prefetch-parent-\(item.id.uuidString)"
        case .prefetchedSub(let parent, let sub):
            return "prefetch-sub-\(parent.id.uuidString)-\(sub.id.uuidString)"
        case .inlineSub(let parent, let h, let sub):
            return "inline-sub-\(h.rawValue)-\(parent.id.uuidString)-\(sub.id.uuidString)"
        }
    }

    public var isDone: Bool {
        switch self {
        case .native(let item, _), .prefetchedParent(let item):
            return item.isDone
        case .prefetchedSub(_, let sub), .inlineSub(_, _, let sub):
            return sub.isDone
        }
    }

    public var displayTitle: String {
        switch self {
        case .native(let item, _), .prefetchedParent(let item):
            return item.displayTitle
        case .prefetchedSub(_, let sub), .inlineSub(_, _, let sub):
            return sub.displayTitle
        }
    }

    public var parsed: ParsedTaskText {
        switch self {
        case .native(let item, _), .prefetchedParent(let item):
            return item.parsed
        case .prefetchedSub(_, let sub), .inlineSub(_, _, let sub):
            return sub.parsed
        }
    }

    public var linksForOpen: [LinkToken] {
        switch self {
        case .native(let item, _), .prefetchedParent(let item):
            return item.allLinks
        case .prefetchedSub(let parent, let sub), .inlineSub(let parent, _, let sub):
            var seen = Set<String>()
            var result: [LinkToken] = []
            for link in sub.links + parent.allLinks {
                if seen.insert(link.target).inserted {
                    result.append(link)
                }
            }
            return result
        }
    }

    public var isPrefetched: Bool {
        switch self {
        case .native, .inlineSub: return false
        case .prefetchedParent, .prefetchedSub: return true
        }
    }

    public var isInlineSub: Bool {
        if case .inlineSub = self { return true }
        return false
    }
}

public struct KeyInput: Equatable, Sendable {
    public let character: String
    public let keyCode: UInt16
    public let isCommand: Bool
    public let isControl: Bool
    public let isOption: Bool
    public let isShift: Bool

    public init(
        character: String = "",
        keyCode: UInt16 = 0,
        isCommand: Bool = false,
        isControl: Bool = false,
        isOption: Bool = false,
        isShift: Bool = false
    ) {
        self.character = character
        self.keyCode = keyCode
        self.isCommand = isCommand
        self.isControl = isControl
        self.isOption = isOption
        self.isShift = isShift
    }

    public static let escapeCode: UInt16 = 53
    public static let returnCode: UInt16 = 36
    public static let enterCode: UInt16 = 76
    public static let tabCode: UInt16 = 48
    public static let spaceCode: UInt16 = 49
    public static let deleteCode: UInt16 = 51
    public static let leftArrowCode: UInt16 = 123
    public static let rightArrowCode: UInt16 = 124
    public static let downArrowCode: UInt16 = 125
    public static let upArrowCode: UInt16 = 126
}

public enum ScrollAction: Equatable, Sendable {
    case down(Double)
    case up(Double)
    case top
    case bottom
}

public struct ScrollCommand: Equatable, Sendable {
    public let id: UUID
    public let action: ScrollAction

    public init(action: ScrollAction) {
        self.id = UUID()
        self.action = action
    }
}

private struct StateSnapshot: Equatable {
    let todayItems: [TodoItem]
    let longTermItems: [TodoItem]
}

@MainActor
@Observable
public final class ScratchpadStore {
    public var todayItems: [TodoItem] = []
    public var longTermItems: [TodoItem] = []
    public var config: AppConfig = AppConfig()

    public var horizon: Horizon = .today
    public var mode: VimMode = .normal
    public var activeParent: ParentRef? = nil

    public var rootCursor: Int = 0
    public var subPageFocus: SubPageFocus = .title
    public var expandedInlineIDs: Set<UUID> = []
    public var showCompletedInPresent: Bool = false

    public var filterQuery: String = ""
    public var composerText: String = ""
    public var noteEditorText: String = ""
    public var commandQuery: String = ""
    public var commandCursor: Int = 0
    public var linkPickerState: LinkPickerState? = nil
    public var keyboardPreviewLink: LinkToken? = nil
    public var keyboardPreviewIndex: Int = 0
    public var linkMetadataCache: [String: LinkPreviewMetadata] = [:]
    public var loadingMetadataTargets: Set<String> = []
    public var cheatsheetScrollCommand: ScrollCommand? = nil

    public var pendingChord: Character? = nil
    public var toastMessage: String? = nil
    public var isPinned: Bool = false

    // Callbacks wired by AppKit host
    public var onDismissPanel: (() -> Void)?
    public var onOpenLink: ((LinkToken) -> Void)?
    public var onRevealFile: ((LinkToken) -> Void)?
    public var onConfigChanged: ((AppConfig) -> Void)?
    public var onPinChanged: ((Bool) -> Void)?
    public var onOpenDataFolder: (() -> Void)?
    public var onQuit: (() -> Void)?

    /// Optional choreography hooks wired by AppDelegate so returning from a Sub-Page (or switching
    /// horizon / drilling in) cleanly retracts an open side preview card before Scratchpad resizes.
    /// Defaults to `0` so headless unit tests stay synchronous unless explicitly testing choreography.
    public var navigationRetractDelayMs: UInt64 = 0
    public var hasVisibleSidePreview: (() -> Bool)?
    public var onRetractSidePreviewForNavigation: (() -> Void)?

    public let workspace: WorkspaceStore
    public let metadataFetcher: LinkMetadataFetcher
    public var autoUnfurlLinks: Bool
    /// Optional test/override hook for deterministic offline metadata resolution.
    public var metadataResolverOverride: (@Sendable (LinkToken) async -> LinkPreviewMetadata?)?

    private var undoStack: [StateSnapshot] = []
    private var redoStack: [StateSnapshot] = []
    private let maxUndoDepth = 50
    private var toastClearTask: Task<Void, Never>?
    private var chordClearTask: Task<Void, Never>?
    @ObservationIgnored private var pendingNavigationTask: Task<Void, Never>?
    @ObservationIgnored private var pendingNavigationAction: (() -> Void)?

    public init(
        workspace: WorkspaceStore = WorkspaceStore(),
        startWatching: Bool = true,
        autoUnfurlLinks: Bool = true
    ) {
        self.workspace = workspace
        self.autoUnfurlLinks = autoUnfurlLinks
        self.metadataFetcher = LinkMetadataFetcher(
            cacheURL: workspace.rootURL.appendingPathComponent(".link-cache.json")
        )
        reloadFromDisk()

        Task { [weak self] in
            guard let self else { return }
            let diskCache = await self.metadataFetcher.allCachedMetadata()
            if !diskCache.isEmpty {
                for (k, v) in diskCache where self.linkMetadataCache[k] == nil {
                    self.linkMetadataCache[k] = v
                }
            }
        }

        if startWatching {
            workspace.startWatching { [weak self] in
                Task { @MainActor [weak self] in
                    self?.reloadFromDisk(preserveUI: true)
                }
            }
        }
    }

    // MARK: - Persistence

    public func reloadFromDisk(preserveUI: Bool = false) {
        let loaded = workspace.loadAll()
        if preserveUI {
            // Parsing mints fresh UUIDs; carry the old ones over so the open sub-page,
            // cursor, and any in-progress rename keep pointing at the same tasks.
            todayItems = Self.reconcileIDs(new: loaded.today, old: todayItems)
            longTermItems = Self.reconcileIDs(new: loaded.longTerm, old: longTermItems)
        } else {
            todayItems = loaded.today
            longTermItems = loaded.longTerm
        }
        config = loaded.config

        if !preserveUI {
            rootCursor = 0
            subPageFocus = .title
            activeParent = nil
        } else {
            // Re-anchor activeParent if still present; otherwise pop cleanly
            if let ref = activeParent, item(for: ref) == nil {
                activeParent = nil
            }
            clampCursors()
        }
        onConfigChanged?(config)
    }

    private func persistAll() {
        let backups = [
            try? workspace.saveToday(todayItems),
            try? workspace.saveLongTerm(longTermItems)
        ].compactMap { $0 }
        if !backups.isEmpty {
            showToast("Edited elsewhere too · copy kept in .conflicts")
        }
    }

    /// Matches freshly parsed items to previous ones (exact text first, then same position)
    /// and reuses their IDs. Unmatched items keep their new IDs.
    static func reconcileIDs(new: [TodoItem], old: [TodoItem]) -> [TodoItem] {
        var result = new
        var usedOld = Set<Int>()
        var matched = [Int?](repeating: nil, count: new.count)

        for (i, item) in new.enumerated() {
            if let j = old.indices.first(where: { !usedOld.contains($0) && old[$0].rawText == item.rawText }) {
                matched[i] = j
                usedOld.insert(j)
            }
        }
        for i in new.indices where matched[i] == nil {
            if i < old.count, !usedOld.contains(i) {
                matched[i] = i
                usedOld.insert(i)
            }
        }
        for i in new.indices {
            guard let j = matched[i] else { continue }
            result[i].id = old[j].id
            result[i].subTodos = reconcileSubIDs(new: new[i].subTodos, old: old[j].subTodos)
        }
        return result
    }

    private static func reconcileSubIDs(new: [SubTodo], old: [SubTodo]) -> [SubTodo] {
        var result = new
        var usedOld = Set<Int>()
        var matched = [Int?](repeating: nil, count: new.count)
        for (i, sub) in new.enumerated() {
            if let j = old.indices.first(where: { !usedOld.contains($0) && old[$0].rawText == sub.rawText }) {
                matched[i] = j
                usedOld.insert(j)
            }
        }
        for i in new.indices where matched[i] == nil {
            if i < old.count, !usedOld.contains(i) {
                matched[i] = i
                usedOld.insert(i)
            }
        }
        for i in new.indices {
            if let j = matched[i] { result[i].id = old[j].id }
        }
        return result
    }

    public func updateConfig(_ mutate: (inout AppConfig) -> Void) {
        mutate(&config)
        try? workspace.saveConfig(config)
        onConfigChanged?(config)
    }

    // MARK: - Derived Projections

    /// All top-level rows in the current horizon prior to expanding inline sub-tasks or folding completed items.
    private var topLevelHorizonRows: [RootRow] {
        var rows: [RootRow] = []

        switch horizon {
        case .today:
            for item in todayItems {
                rows.append(.native(item: item, horizon: .today))
            }
            for lt in longTermItems {
                if lt.isPrefetchedToday {
                    rows.append(.prefetchedParent(item: lt))
                }
                for sub in lt.subTodos where sub.isPrefetchedToday {
                    rows.append(.prefetchedSub(parent: lt, sub: sub))
                }
            }
        case .longTerm:
            for item in longTermItems {
                rows.append(.native(item: item, horizon: .longTerm))
            }
        }

        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return rows }

        return rows.filter { row in
            switch row {
            case .native(let item, _), .prefetchedParent(let item):
                return matchesQuery(item: item, query: q)
            case .prefetchedSub(let parent, let sub), .inlineSub(let parent, _, let sub):
                return sub.rawText.lowercased().contains(q)
                    || parent.displayTitle.lowercased().contains(q)
            }
        }
    }

    /// Expands any parent row whose ID is in `expandedInlineIDs` into navigable `.inlineSub` rows directly beneath it.
    private func expandingInlineSubs(_ baseRows: [RootRow]) -> [RootRow] {
        var out: [RootRow] = []
        for row in baseRows {
            out.append(row)
            switch row {
            case .native(let item, let h) where expandedInlineIDs.contains(item.id):
                for sub in item.subTodos {
                    out.append(.inlineSub(parent: item, parentHorizon: h, sub: sub))
                }
            case .prefetchedParent(let item) where expandedInlineIDs.contains(item.id):
                for sub in item.subTodos {
                    out.append(.inlineSub(parent: item, parentHorizon: .longTerm, sub: sub))
                }
            default:
                break
            }
        }
        return out
    }

    /// Active (incomplete) rows in Present (with expanded inline sub-tasks); in Horizon, all rows in original sequence.
    public var activePresentRows: [RootRow] {
        guard horizon == .today else { return expandingInlineSubs(topLevelHorizonRows) }
        return expandingInlineSubs(topLevelHorizonRows.filter { !$0.isDone })
    }

    /// Count of top-level completed tasks in Present (for the quiet `Completed · N` disclosure).
    public var completedPresentTopCount: Int {
        guard horizon == .today else { return 0 }
        return topLevelHorizonRows.filter(\.isDone).count
    }

    /// Completed rows in Present (kept neatly separated from the active L1 working set).
    public var completedPresentRows: [RootRow] {
        guard horizon == .today else { return [] }
        return expandingInlineSubs(topLevelHorizonRows.filter(\.isDone))
    }

    /// Navigable visible rows in Root View.
    /// In Present, active items appear first; completed items fold cleanly underneath until toggled (`z`).
    public var rootRows: [RootRow] {
        guard horizon == .today else { return expandingInlineSubs(topLevelHorizonRows) }
        if showCompletedInPresent || !filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return activePresentRows + completedPresentRows
        }
        return activePresentRows
    }

    public var activeParentItem: TodoItem? {
        guard let ref = activeParent else { return nil }
        return item(for: ref)
    }

    public var activeSubTodos: [SubTodo] {
        activeParentItem?.subTodos ?? []
    }

    public var todayRemainingCount: Int {
        let nativeOpen = todayItems.filter { !$0.isDone }.count
        let prefetchedParentOpen = longTermItems.filter { $0.isPrefetchedToday && !$0.isDone }.count
        let prefetchedSubOpen = longTermItems.reduce(0) { acc, item in
            acc + item.subTodos.filter { $0.isPrefetchedToday && !$0.isDone }.count
        }
        return nativeOpen + prefetchedParentOpen + prefetchedSubOpen
    }

    public var longTermCount: Int {
        longTermItems.filter { !$0.isDone }.count
    }

    /// Clamped adaptive panel height with poised, generous breathing room across all states.
    public var desiredPanelHeight: Double {
        switch mode {
        case .commandPalette:
            let rows = max(1, filteredCommands.count)
            return min(480, max(350, 92 + Double(rows) * 46))
        case .linkPicker:
            let count = max(1, linkPickerState?.links.count ?? 1)
            return min(460, max(260, 96 + Double(count) * 46))
        case .appearance:
            return 398
        case .cheatsheet:
            return 490
        case .normal, .insert, .filter, .noteEdit:
            if let item = activeParentItem {
                let noteEst: Double = (mode == .noteEdit)
                    ? 130
                    : (item.notes.isEmpty ? 32 : min(150, Double(item.notes.count) * 26 + 18))
                let subsEst = Double(item.subTodos.count) * 34
                return min(560, max(360, 146 + noteEst + subsEst))
            } else {
                var contentHeight: Double = 0
                for row in rootRows {
                    switch row {
                    case .inlineSub:
                        contentHeight += 28
                    case .prefetchedSub:
                        contentHeight += 48
                    default:
                        contentHeight += 35
                    }
                }
                if horizon == .today && !completedPresentRows.isEmpty {
                    contentHeight += 36
                }
                return min(560, max(340, 118 + max(120, contentHeight)))
            }
        }
    }

    public var allKnownTags: [String] {
        var set = Set<String>()
        var ordered: [String] = []
        for item in todayItems + longTermItems {
            for tag in item.tags {
                let lower = tag.lowercased()
                if set.insert(lower).inserted { ordered.append(tag) }
            }
            for sub in item.subTodos {
                for tag in sub.tags {
                    let lower = tag.lowercased()
                    if set.insert(lower).inserted { ordered.append(tag) }
                }
            }
        }
        return ordered
    }

    // MARK: - Panel Lifecycle

    /// Commits any in-progress inline edit or note edit cleanly so switching focus
    /// or closing the popover never loses typed text.
    public func commitActiveEditIfNeeded() {
        switch mode {
        case .noteEdit:
            commitNoteEdit()
        case .insert:
            commitInsert(continueAdding: false)
        default:
            break
        }
    }

    public func onPanelSummoned() {
        flushPendingNavigation()
        // Ensure crisp NORMAL mode entry when summoned
        pendingChord = nil
        keyboardPreviewLink = nil
        linkPickerState = nil
        if case .insert = mode {
            commitInsert(continueAdding: false)
        } else if mode == .noteEdit {
            commitNoteEdit()
        } else if mode == .commandPalette || mode == .linkPicker || mode == .appearance || mode == .cheatsheet {
            mode = .normal
        }
        clampCursors()
    }

    // MARK: - Key Handling (Vim State Machine)

    /// Returns `true` if the key event was handled by the Vim engine; `false` to pass through to native text input.
    @discardableResult
    public func handleKey(_ input: KeyInput) -> Bool {
        // Fast-typist safety: if a staged preview-retract navigation (e.g. `←` -> pop) is in flight,
        // complete it immediately before handling the follow-up key so zero keystrokes are ever dropped.
        flushPendingNavigation()

        // Global in-panel shortcuts (work regardless of mode)
        if input.isCommand && !input.isControl && !input.isOption {
            let lower = input.character.lowercased()
            if lower == "k" && !input.isShift {
                toggleCommandPalette()
                return true
            }
            if lower == "p" && input.isShift {
                togglePin()
                return true
            }
            if lower == "," && !input.isShift {
                mode = (mode == .appearance) ? .normal : .appearance
                return true
            }
            if lower == "f" && !input.isShift {
                if activeParent != nil {
                    popSubPage(immediate: true)
                }
                mode = .filter
                return true
            }
        }

        // Ctrl+R for Redo in Normal mode
        if input.isControl && !input.isCommand && input.character.lowercased() == "r" && mode == .normal {
            redo()
            return true
        }

        // Escape handling per mode
        if input.keyCode == KeyInput.escapeCode {
            return handleEscape()
        }

        switch mode {
        case .insert:
            // Let TextField handle text; intercept Return / Shift+Return cleanly
            if input.keyCode == KeyInput.returnCode || input.keyCode == KeyInput.enterCode {
                commitInsert(continueAdding: input.isShift)
                return true
            }
            return false

        case .filter:
            if input.keyCode == KeyInput.returnCode || input.keyCode == KeyInput.enterCode {
                mode = .normal
                clampCursors()
                return true
            }
            if input.keyCode == KeyInput.downArrowCode {
                moveCursor(delta: 1)
                return true
            }
            if input.keyCode == KeyInput.upArrowCode {
                moveCursor(delta: -1)
                return true
            }
            return false

        case .noteEdit:
            // Cmd+Enter commits note as well as Esc
            if input.isCommand && (input.keyCode == KeyInput.returnCode || input.keyCode == KeyInput.enterCode) {
                commitNoteEdit()
                return true
            }
            return false

        case .commandPalette:
            if input.keyCode == KeyInput.downArrowCode || (input.isControl && input.character.lowercased() == "j") {
                let count = filteredCommands.count
                if count > 0 { commandCursor = (commandCursor + 1) % count }
                return true
            }
            if input.keyCode == KeyInput.upArrowCode || (input.isControl && input.character.lowercased() == "k") {
                let count = filteredCommands.count
                if count > 0 { commandCursor = (commandCursor - 1 + count) % count }
                return true
            }
            if input.keyCode == KeyInput.returnCode || input.keyCode == KeyInput.enterCode {
                executeSelectedCommand()
                return true
            }
            return false

        case .linkPicker:
            return handleLinkPickerKey(input)

        case .appearance:
            return true

        case .cheatsheet:
            if input.character == "?" {
                mode = .normal
                return true
            }
            if input.isControl && !input.isCommand {
                let lower = input.character.lowercased()
                if lower == "d" {
                    cheatsheetScrollCommand = ScrollCommand(action: .down(150))
                    return true
                }
                if lower == "u" {
                    cheatsheetScrollCommand = ScrollCommand(action: .up(150))
                    return true
                }
            }
            if input.keyCode == KeyInput.downArrowCode || input.character == "j" {
                cheatsheetScrollCommand = ScrollCommand(action: .down(52))
                return true
            }
            if input.keyCode == KeyInput.upArrowCode || input.character == "k" {
                cheatsheetScrollCommand = ScrollCommand(action: .up(52))
                return true
            }
            if input.keyCode == KeyInput.spaceCode {
                cheatsheetScrollCommand = ScrollCommand(action: .down(150))
                return true
            }
            if input.character == "g" {
                cheatsheetScrollCommand = ScrollCommand(action: .top)
                return true
            }
            if input.character == "G" {
                cheatsheetScrollCommand = ScrollCommand(action: .bottom)
                return true
            }
            return true

        case .normal:
            return handleNormalModeKey(input)
        }
    }

    private func handleEscape() -> Bool {
        if pendingChord != nil {
            clearPendingChord()
            return true
        }

        switch mode {
        case .insert:
            cancelInsert()
            return true
        case .filter:
            filterQuery = ""
            mode = .normal
            clampCursors()
            return true
        case .noteEdit:
            commitNoteEdit()
            return true
        case .commandPalette:
            commandQuery = ""
            mode = .normal
            return true
        case .linkPicker:
            linkPickerState = nil
            mode = .normal
            return true
        case .appearance, .cheatsheet:
            mode = .normal
            return true
        case .normal:
            if keyboardPreviewLink != nil {
                keyboardPreviewLink = nil
                return true
            }
            if activeParent != nil {
                popSubPage()
                return true
            }
            if !filterQuery.isEmpty {
                filterQuery = ""
                clampCursors()
                showToast("Filter cleared")
                return true
            }
            onDismissPanel?()
            return true
        }
    }

    private func handleNormalModeKey(_ input: KeyInput) -> Bool {
        // Option + Up/Down reorder support
        if input.isOption && !input.isCommand {
            if input.keyCode == KeyInput.downArrowCode {
                reorderFocused(delta: 1)
                return true
            }
            if input.keyCode == KeyInput.upArrowCode {
                reorderFocused(delta: -1)
                return true
            }
        }

        // Ignore unhandled Command / Control combos
        if input.isCommand || input.isControl {
            return false
        }

        // Pending 2-key chords (gg, gx, gf, dd)
        if let pending = pendingChord {
            clearPendingChord()
            let ch = input.character
            switch (pending, ch) {
            case ("g", "g"):
                jumpToTop()
                return true
            case ("g", "x"):
                openFocusedLink()
                return true
            case ("g", "f"):
                revealFocusedFile()
                return true
            case ("g", "p"):
                toggleKeyboardPreview()
                return true
            case ("d", "d"):
                deleteFocused()
                return true
            default:
                // Fall through if second key wasn't a valid chord partner
                break
            }
        }

        // Special keyCodes first
        switch input.keyCode {
        case KeyInput.downArrowCode:
            moveCursor(delta: 1)
            return true
        case KeyInput.upArrowCode:
            moveCursor(delta: -1)
            return true
        case KeyInput.returnCode, KeyInput.enterCode:
            if let previewed = keyboardPreviewLink {
                executeLinkAction(.open, token: previewed)
                keyboardPreviewLink = nil
                return true
            }
            if activeParent == nil {
                drillIntoFocused()
            } else {
                beginEditFocused()
            }
            return true
        case KeyInput.rightArrowCode:
            if activeParent == nil {
                drillIntoFocused()
            }
            return true
        case KeyInput.leftArrowCode:
            if activeParent != nil {
                popSubPage()
            }
            return true
        case KeyInput.tabCode:
            if keyboardPreviewLink != nil {
                cycleKeyboardPreviewLink()
                return true
            }
            if activeParent == nil {
                toggleInlinePreviewForFocused()
            }
            return true
        case KeyInput.spaceCode:
            toggleDoneForFocused()
            return true
        default:
            break
        }

        // Character commands
        switch input.character {
        case "j":
            moveCursor(delta: 1)
            return true
        case "k":
            moveCursor(delta: -1)
            return true
        case "J":
            reorderFocused(delta: 1)
            return true
        case "K":
            reorderFocused(delta: -1)
            return true
        case "G":
            jumpToBottom()
            return true
        case "g":
            setPendingChord("g")
            return true
        case "d":
            setPendingChord("d")
            return true
        case "x":
            toggleDoneForFocused()
            return true
        case "a", "o":
            beginAddItem(atTop: false)
            return true
        case "O":
            beginAddItem(atTop: true)
            return true
        case "i", "r":
            beginEditFocused()
            return true
        case "R":
            if activeParent != nil {
                beginEditParentTitle()
            } else {
                beginEditFocused()
            }
            return true
        case "l":
            if activeParent == nil {
                drillIntoFocused()
            }
            return true
        case "h":
            if activeParent != nil {
                popSubPage()
            }
            return true
        case "1":
            switchHorizon(.today)
            return true
        case "2":
            switchHorizon(.longTerm)
            return true
        case "p":
            togglePrefetchForFocused()
            return true
        case "m":
            moveFocusedBetweenHorizons()
            return true
        case "z":
            if activeParent == nil && horizon == .today && !completedPresentRows.isEmpty {
                toggleCompletedFold()
            }
            return true
        case "e":
            beginNoteEdit()
            return true
        case "u":
            undo()
            return true
        case "/":
            if activeParent != nil {
                popSubPage(immediate: true)
            }
            mode = .filter
            return true
        case ":":
            toggleCommandPalette()
            return true
        case "?":
            cheatsheetScrollCommand = nil
            mode = .cheatsheet
            return true
        default:
            return true // Swallow stray keys in NORMAL mode to prevent system beep
        }
    }

    // MARK: - Navigation & Horizon

    private var shouldStagePreviewRetractBeforeNavigation: Bool {
        guard navigationRetractDelayMs > 0 else { return false }
        return keyboardPreviewLink != nil || (hasVisibleSidePreview?() == true)
    }

    /// Completes any deferred post-retract navigation immediately (fast-typist or dismiss safety).
    public func flushPendingNavigation() {
        pendingNavigationTask?.cancel()
        pendingNavigationTask = nil
        if let action = pendingNavigationAction {
            pendingNavigationAction = nil
            action()
        }
    }

    private func performAfterPreviewRetract(immediate: Bool = false, _ action: @escaping () -> Void) {
        flushPendingNavigation()
        guard !immediate && shouldStagePreviewRetractBeforeNavigation else {
            keyboardPreviewLink = nil
            onRetractSidePreviewForNavigation?()
            action()
            return
        }

        // Stage 1 (T = 0ms): Immediately tuck the side preview back behind Scratchpad at 120fps
        // without contending against Scratchpad's own view transition or NSPopover height resize.
        keyboardPreviewLink = nil
        onRetractSidePreviewForNavigation?()

        let delayMs = navigationRetractDelayMs
        pendingNavigationAction = action
        pendingNavigationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self else { return }
            self.pendingNavigationTask = nil
            if let pending = self.pendingNavigationAction {
                self.pendingNavigationAction = nil
                pending()
            }
        }
    }

    public func switchHorizon(_ target: Horizon, immediate: Bool = false) {
        performAfterPreviewRetract(immediate: immediate) { [weak self] in
            guard let self else { return }
            self.activeParent = nil
            self.keyboardPreviewLink = nil
            self.horizon = target
            self.mode = .normal
            self.clampCursors()
        }
    }

    public func moveCursor(delta: Int) {
        if activeParent != nil {
            let slots = subPageFocusSlots
            guard !slots.isEmpty else { subPageFocus = .title; return }
            let currentIdx = slots.firstIndex(of: subPageFocus) ?? 0
            let nextIdx = max(0, min(slots.count - 1, currentIdx + delta))
            subPageFocus = slots[nextIdx]
        } else {
            let count = rootRows.count
            guard count > 0 else { rootCursor = 0; return }
            rootCursor = max(0, min(count - 1, rootCursor + delta))
        }
        syncKeyboardPreviewIfActive()
    }

    public func jumpToTop() {
        if activeParent != nil {
            subPageFocus = .title
        } else {
            rootCursor = 0
        }
        syncKeyboardPreviewIfActive()
    }

    public func jumpToBottom() {
        if activeParent != nil {
            let count = activeSubTodos.count
            subPageFocus = count > 0 ? .subTodo(count - 1) : .note
        } else {
            rootCursor = max(0, rootRows.count - 1)
        }
        syncKeyboardPreviewIfActive()
    }

    private var subPageFocusSlots: [SubPageFocus] {
        var slots: [SubPageFocus] = [.title, .note]
        for idx in activeSubTodos.indices {
            slots.append(.subTodo(idx))
        }
        return slots
    }

    public func selectSubPageFocus(_ focus: SubPageFocus) {
        commitActiveEditIfNeeded()
        subPageFocus = focus
        mode = .normal
        clampCursors()
    }

    public func drillIntoFocused() {
        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        drillInto(row: rows[rootCursor])
    }

    public func drillInto(row: RootRow, immediate: Bool = false) {
        performAfterPreviewRetract(immediate: immediate) { [weak self] in
            guard let self else { return }
            switch row {
            case .native(let item, let h):
                self.activeParent = ParentRef(id: item.id, horizon: h)
                self.subPageFocus = item.subTodos.isEmpty ? .title : .subTodo(0)
            case .prefetchedParent(let item):
                self.activeParent = ParentRef(id: item.id, horizon: .longTerm)
                self.subPageFocus = item.subTodos.isEmpty ? .title : .subTodo(0)
            case .prefetchedSub(let parent, let sub):
                self.activeParent = ParentRef(id: parent.id, horizon: .longTerm)
                let idx = parent.subTodos.firstIndex(where: { $0.id == sub.id }) ?? 0
                self.subPageFocus = parent.subTodos.isEmpty ? .title : .subTodo(idx)
            case .inlineSub(let parent, let h, let sub):
                self.activeParent = ParentRef(id: parent.id, horizon: h)
                let idx = parent.subTodos.firstIndex(where: { $0.id == sub.id }) ?? 0
                self.subPageFocus = parent.subTodos.isEmpty ? .title : .subTodo(idx)
            }
            self.mode = .normal
        }
    }

    public func popSubPage(immediate: Bool = false) {
        commitActiveEditIfNeeded()
        performAfterPreviewRetract(immediate: immediate) { [weak self] in
            guard let self else { return }
            self.keyboardPreviewLink = nil
            self.activeParent = nil
            self.mode = .normal
            self.clampCursors()
        }
    }

    public func toggleInlinePreviewForFocused() {
        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        switch rows[rootCursor] {
        case .native(let item, _), .prefetchedParent(let item):
            guard !item.subTodos.isEmpty else { return }
            if expandedInlineIDs.contains(item.id) {
                expandedInlineIDs.remove(item.id)
            } else {
                expandedInlineIDs.insert(item.id)
            }
            clampCursors()
        case .inlineSub(let parent, _, _):
            // Pressing Tab on an expanded inline sub-task collapses its parent and restores cursor cleanly to the parent
            expandedInlineIDs.remove(parent.id)
            if let parentRowIdx = rootRows.firstIndex(where: {
                switch $0 {
                case .native(let it, _), .prefetchedParent(let it): return it.id == parent.id
                default: return false
                }
            }) {
                rootCursor = parentRowIdx
            } else {
                clampCursors()
            }
        case .prefetchedSub:
            break
        }
    }

    // MARK: - Task Mutations

    public func toggleDoneForFocused() {
        if let ref = activeParent {
            switch subPageFocus {
            case .title:
                toggleParentDone(ref)
            case .note:
                return
            case .subTodo(let idx):
                guard idx >= 0, idx < activeSubTodos.count else { return }
                let subID = activeSubTodos[idx].id
                toggleSubTodo(parentRef: ref, subID: subID)
            }
            return
        }

        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        toggleRootRow(rows[rootCursor])
    }

    public func toggleParentDone(_ ref: ParentRef) {
        pushUndoSnapshot()
        mutateItem(id: ref.id, horizon: ref.horizon) { $0.isDone.toggle() }
        persistAll()
    }

    public func toggleRootRow(_ row: RootRow) {
        let wasDone = row.isDone
        let isTopLevel = !row.isInlineSub
        pushUndoSnapshot()
        switch row {
        case .native(let item, let h):
            mutateItem(id: item.id, horizon: h) { $0.isDone.toggle() }
        case .prefetchedParent(let item):
            mutateItem(id: item.id, horizon: .longTerm) { $0.isDone.toggle() }
        case .prefetchedSub(let parent, let sub):
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: .longTerm) { $0.isDone.toggle() }
        case .inlineSub(let parent, let h, let sub):
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: h) { $0.isDone.toggle() }
        }
        persistAll()
        clampCursors()
        if horizon == .today && isTopLevel && !wasDone && !showCompletedInPresent {
            showToast("Completed · z to view · u undo")
        }
    }

    public func toggleCompletedFold() {
        showCompletedInPresent.toggle()
        clampCursors()
    }

    public func toggleSubTodo(parentRef: ParentRef, subID: UUID) {
        pushUndoSnapshot()
        mutateSubTodo(parentID: parentRef.id, subID: subID, horizon: parentRef.horizon) {
            $0.isDone.toggle()
        }
        persistAll()
    }

    public func beginAddItem(atTop: Bool) {
        commitActiveEditIfNeeded()
        composerText = ""
        if let ref = activeParent {
            let count = activeSubTodos.count
            let idx: Int
            if atTop || count == 0 {
                idx = 0
            } else if case .subTodo(let cur) = subPageFocus {
                idx = min(count, cur + 1)
            } else {
                idx = count
            }
            mode = .insert(.newSub(parentID: ref.id, horizon: ref.horizon, index: idx))
        } else {
            // If cursor is on an expanded inline sub-task, `a`/`o` adds a sibling sub-task inline!
            let rows = rootRows
            if !atTop, rootCursor >= 0, rootCursor < rows.count,
               case .inlineSub(let parent, let h, let sub) = rows[rootCursor],
               let sIdx = parent.subTodos.firstIndex(where: { $0.id == sub.id }) {
                mode = .insert(.newSub(parentID: parent.id, horizon: h, index: sIdx + 1))
                return
            }

            let list = items(in: horizon)
            let idx: Int
            if atTop || list.isEmpty {
                idx = 0
            } else {
                // Insert right after focused native item if applicable, else end of native list
                if rootCursor >= 0, rootCursor < rows.count,
                   case .native(let focused, _) = rows[rootCursor],
                   let nativeIdx = list.firstIndex(where: { $0.id == focused.id }) {
                    idx = nativeIdx + 1
                } else {
                    idx = list.count
                }
            }
            mode = .insert(.newRoot(horizon: horizon, index: idx))
        }
    }

    public func beginEditParentTitle() {
        commitActiveEditIfNeeded()
        guard let ref = activeParent, let item = activeParentItem else { return }
        subPageFocus = .title
        composerText = item.rawText
        mode = .insert(.editRoot(itemID: ref.id, horizon: ref.horizon))
    }

    public func beginEditFocused() {
        commitActiveEditIfNeeded()
        if let ref = activeParent {
            switch subPageFocus {
            case .title:
                beginEditParentTitle()
            case .note:
                beginNoteEdit()
            case .subTodo(let idx):
                if idx >= 0, idx < activeSubTodos.count {
                    let sub = activeSubTodos[idx]
                    composerText = sub.rawText
                    mode = .insert(.editSub(parentID: ref.id, subID: sub.id, horizon: ref.horizon))
                } else {
                    beginEditParentTitle()
                }
            }
            return
        }

        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        switch rows[rootCursor] {
        case .native(let item, let h):
            composerText = item.rawText
            mode = .insert(.editRoot(itemID: item.id, horizon: h))
        case .prefetchedParent(let item):
            composerText = item.rawText
            mode = .insert(.editRoot(itemID: item.id, horizon: .longTerm))
        case .prefetchedSub(let parent, let sub):
            composerText = sub.rawText
            mode = .insert(.editSub(parentID: parent.id, subID: sub.id, horizon: .longTerm))
        case .inlineSub(let parent, let h, let sub):
            composerText = sub.rawText
            mode = .insert(.editSub(parentID: parent.id, subID: sub.id, horizon: h))
        }
    }

    public func commitInsert(continueAdding: Bool = false) {
        guard case .insert(let target) = mode else { return }
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            cancelInsert()
            return
        }

        pushUndoSnapshot()

        switch target {
        case .newRoot(let h, let idx):
            let newItem = TodoItem(rawText: trimmed)
            let clamped = max(0, min(items(in: h).count, idx))
            insertItem(newItem, at: clamped, horizon: h)
            // Focus newly created item
            if let rowIdx = rootRows.firstIndex(where: {
                if case .native(let it, _) = $0 { return it.id == newItem.id }
                return false
            }) {
                rootCursor = rowIdx
            }
            persistAll()
            if autoUnfurlLinks, let bareToken = TaskTextParser.bareWebURLToUnfurl(in: trimmed) {
                scheduleUnfurlRoot(id: newItem.id, horizon: h, expectedRawText: trimmed, token: bareToken)
            }
            if continueAdding {
                composerText = ""
                mode = .insert(.newRoot(horizon: h, index: clamped + 1))
                return
            }

        case .editRoot(let itemID, let h):
            mutateItem(id: itemID, horizon: h) { $0.rawText = trimmed }
            persistAll()
            if autoUnfurlLinks, let bareToken = TaskTextParser.bareWebURLToUnfurl(in: trimmed) {
                scheduleUnfurlRoot(id: itemID, horizon: h, expectedRawText: trimmed, token: bareToken)
            }

        case .newSub(let parentID, let h, let idx):
            let newSub = SubTodo(rawText: trimmed)
            var insertedIdx = 0
            mutateItem(id: parentID, horizon: h) { item in
                let clamped = max(0, min(item.subTodos.count, idx))
                item.subTodos.insert(newSub, at: clamped)
                insertedIdx = clamped
            }
            if activeParent != nil {
                subPageFocus = .subTodo(insertedIdx)
            } else if let rowIdx = rootRows.firstIndex(where: {
                if case .inlineSub(let p, _, let s) = $0 { return p.id == parentID && s.id == newSub.id }
                return false
            }) {
                rootCursor = rowIdx
            }
            persistAll()
            if autoUnfurlLinks, let bareToken = TaskTextParser.bareWebURLToUnfurl(in: trimmed) {
                scheduleUnfurlSub(parentID: parentID, subID: newSub.id, horizon: h, expectedRawText: trimmed, token: bareToken)
            }
            if continueAdding {
                composerText = ""
                mode = .insert(.newSub(parentID: parentID, horizon: h, index: insertedIdx + 1))
                return
            }

        case .editSub(let parentID, let subID, let h):
            mutateSubTodo(parentID: parentID, subID: subID, horizon: h) { $0.rawText = trimmed }
            persistAll()
            if autoUnfurlLinks, let bareToken = TaskTextParser.bareWebURLToUnfurl(in: trimmed) {
                scheduleUnfurlSub(parentID: parentID, subID: subID, horizon: h, expectedRawText: trimmed, token: bareToken)
            }
        }

        composerText = ""
        mode = .normal
        clampCursors()
    }

    public func cancelInsert() {
        composerText = ""
        mode = .normal
    }

    public func deleteFocused() {
        if let ref = activeParent {
            switch subPageFocus {
            case .title:
                showToast("Press Esc to exit sub-page before deleting task")
            case .note:
                clearActiveNotes()
            case .subTodo(let idx):
                guard idx >= 0, idx < activeSubTodos.count else { return }
                let subID = activeSubTodos[idx].id
                pushUndoSnapshot()
                mutateItem(id: ref.id, horizon: ref.horizon) { item in
                    item.subTodos.removeAll { $0.id == subID }
                }
                persistAll()
                clampCursors()
                showToast("Sub-task deleted · u to undo")
            }
            return
        }

        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        let row = rows[rootCursor]

        pushUndoSnapshot()
        switch row {
        case .native(let item, let h):
            removeItem(id: item.id, horizon: h)
            showToast("Deleted · u to undo")
        case .prefetchedParent(let item):
            // Safe eviction from Present instead of destroying the Horizon track
            mutateItem(id: item.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPrefetchedToday(false, in: $0.rawText)
            }
            showToast("Evicted from Present · u to undo")
        case .prefetchedSub(let parent, let sub):
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPrefetchedToday(false, in: $0.rawText)
            }
            showToast("Evicted from Present · u to undo")
        case .inlineSub(let parent, let h, let sub):
            mutateItem(id: parent.id, horizon: h) { item in
                item.subTodos.removeAll { $0.id == sub.id }
            }
            showToast("Sub-task deleted · u to undo")
        }
        persistAll()
        clampCursors()
    }

    public func reorderFocused(delta: Int) {
        if let ref = activeParent {
            guard case .subTodo(let cur) = subPageFocus,
                  cur >= 0, cur < activeSubTodos.count else { return }
            let targetIdx = cur + delta
            guard targetIdx >= 0, targetIdx < activeSubTodos.count else { return }
            pushUndoSnapshot()
            mutateItem(id: ref.id, horizon: ref.horizon) { item in
                let moved = item.subTodos.remove(at: cur)
                item.subTodos.insert(moved, at: targetIdx)
            }
            subPageFocus = .subTodo(targetIdx)
            persistAll()
            return
        }

        let rows = rootRows
        guard filterQuery.isEmpty, rootCursor >= 0, rootCursor < rows.count else { return }

        // Support J/K reordering for expanded inline sub-tasks too!
        if case .inlineSub(let parent, let h, let sub) = rows[rootCursor] {
            guard let sIdx = parent.subTodos.firstIndex(where: { $0.id == sub.id }) else { return }
            let targetIdx = sIdx + delta
            guard targetIdx >= 0, targetIdx < parent.subTodos.count else { return }
            pushUndoSnapshot()
            mutateItem(id: parent.id, horizon: h) { item in
                let moved = item.subTodos.remove(at: sIdx)
                item.subTodos.insert(moved, at: targetIdx)
            }
            rootCursor += delta
            persistAll()
            return
        }

        guard case .native(let item, let h) = rows[rootCursor] else { return }
        let targetRowIdx = rootCursor + delta
        guard targetRowIdx >= 0, targetRowIdx < rows.count,
              case .native(let neighbor, let nh) = rows[targetRowIdx],
              nh == h else { return }

        let list = items(in: h)
        guard let srcIdx = list.firstIndex(where: { $0.id == item.id }),
              let dstIdx = list.firstIndex(where: { $0.id == neighbor.id }) else { return }

        pushUndoSnapshot()
        moveItem(from: srcIdx, to: dstIdx, horizon: h)
        rootCursor = targetRowIdx
        persistAll()
    }

    // MARK: - L2 -> L1 Prefetch & Horizon Moves

    public func togglePrefetchForFocused() {
        if let ref = activeParent {
            guard ref.horizon == .longTerm else {
                showToast("Prefetch applies to Horizon items")
                return
            }
            switch subPageFocus {
            case .title:
                guard let parent = activeParentItem else { return }
                let nextState = !parent.isPrefetchedToday
                pushUndoSnapshot()
                mutateItem(id: ref.id, horizon: .longTerm) {
                    $0.rawText = TaskTextParser.settingPrefetchedToday(nextState, in: $0.rawText)
                }
                persistAll()
                showToast(nextState ? "Prefetched to Present" : "Evicted to Horizon")
            case .note:
                return
            case .subTodo(let idx):
                guard idx >= 0, idx < activeSubTodos.count else { return }
                let sub = activeSubTodos[idx]
                let nextState = !sub.isPrefetchedToday
                pushUndoSnapshot()
                mutateSubTodo(parentID: ref.id, subID: sub.id, horizon: .longTerm) {
                    $0.rawText = TaskTextParser.settingPrefetchedToday(nextState, in: $0.rawText)
                }
                persistAll()
                showToast(nextState ? "Prefetched to Present" : "Evicted to Horizon")
            }
            return
        }

        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        switch rows[rootCursor] {
        case .native(let item, .longTerm):
            let nextState = !item.isPrefetchedToday
            pushUndoSnapshot()
            mutateItem(id: item.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPrefetchedToday(nextState, in: $0.rawText)
            }
            persistAll()
            showToast(nextState ? "Prefetched to Present" : "Evicted to Horizon")

        case .native(_, .today):
            showToast("Press m to move to Horizon")

        case .prefetchedParent(let item):
            pushUndoSnapshot()
            mutateItem(id: item.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPrefetchedToday(false, in: $0.rawText)
            }
            persistAll()
            clampCursors()
            showToast("Evicted to Horizon")

        case .prefetchedSub(let parent, let sub):
            pushUndoSnapshot()
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPrefetchedToday(false, in: $0.rawText)
            }
            persistAll()
            clampCursors()
            showToast("Evicted to Horizon")

        case .inlineSub(let parent, let h, let sub):
            guard h == .longTerm else {
                showToast("Prefetch applies to Horizon items")
                return
            }
            let nextState = !sub.isPrefetchedToday
            pushUndoSnapshot()
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPrefetchedToday(nextState, in: $0.rawText)
            }
            persistAll()
            showToast(nextState ? "Prefetched to Present" : "Evicted to Horizon")
        }
    }

    public func moveFocusedBetweenHorizons() {
        guard activeParent == nil else { return }
        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        guard case .native(let item, let h) = rows[rootCursor] else {
            showToast("Prefetched item lives in Horizon")
            return
        }

        pushUndoSnapshot()
        removeItem(id: item.id, horizon: h)
        var moved = item
        if h == .longTerm {
            moved.rawText = TaskTextParser.settingPrefetchedToday(false, in: moved.rawText)
        }
        let dest: Horizon = (h == .today) ? .longTerm : .today
        insertItem(moved, at: 0, horizon: dest)
        persistAll()
        clampCursors()
        showToast("Moved to \(dest.label)")
    }

    // MARK: - Priority, Color Marker, Notes & Links

    public func cyclePriorityForFocused() {
        if let ref = activeParent {
            guard case .subTodo(let idx) = subPageFocus, idx >= 0, idx < activeSubTodos.count else { return }
            let sub = activeSubTodos[idx]
            let next = sub.priority.next
            pushUndoSnapshot()
            mutateSubTodo(parentID: ref.id, subID: sub.id, horizon: ref.horizon) {
                $0.rawText = TaskTextParser.settingPriority(next, in: $0.rawText)
            }
            persistAll()
            return
        }

        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        pushUndoSnapshot()
        switch rows[rootCursor] {
        case .native(let item, let h):
            let next = item.priority.next
            mutateItem(id: item.id, horizon: h) {
                $0.rawText = TaskTextParser.settingPriority(next, in: $0.rawText)
            }
        case .prefetchedParent(let item):
            let next = item.priority.next
            mutateItem(id: item.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPriority(next, in: $0.rawText)
            }
        case .prefetchedSub(let parent, let sub):
            let next = sub.priority.next
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPriority(next, in: $0.rawText)
            }
        case .inlineSub(let parent, let h, let sub):
            let next = sub.priority.next
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: h) {
                $0.rawText = TaskTextParser.settingPriority(next, in: $0.rawText)
            }
        }
        persistAll()
    }

    public func cycleColorMarkerForFocused() {
        if let ref = activeParent {
            guard case .subTodo(let idx) = subPageFocus, idx >= 0, idx < activeSubTodos.count else { return }
            let sub = activeSubTodos[idx]
            let next = MarkerColor.next(after: sub.markerColor)
            pushUndoSnapshot()
            mutateSubTodo(parentID: ref.id, subID: sub.id, horizon: ref.horizon) {
                $0.rawText = TaskTextParser.settingMarkerColor(next, in: $0.rawText)
            }
            persistAll()
            return
        }

        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        pushUndoSnapshot()
        switch rows[rootCursor] {
        case .native(let item, let h):
            let next = MarkerColor.next(after: item.markerColor)
            mutateItem(id: item.id, horizon: h) {
                $0.rawText = TaskTextParser.settingMarkerColor(next, in: $0.rawText)
            }
        case .prefetchedParent(let item):
            let next = MarkerColor.next(after: item.markerColor)
            mutateItem(id: item.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingMarkerColor(next, in: $0.rawText)
            }
        case .prefetchedSub(let parent, let sub):
            let next = MarkerColor.next(after: sub.markerColor)
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingMarkerColor(next, in: $0.rawText)
            }
        case .inlineSub(let parent, let h, let sub):
            let next = MarkerColor.next(after: sub.markerColor)
            mutateSubTodo(parentID: parent.id, subID: sub.id, horizon: h) {
                $0.rawText = TaskTextParser.settingMarkerColor(next, in: $0.rawText)
            }
        }
        persistAll()
    }

    public func beginNoteEdit() {
        commitActiveEditIfNeeded()
        if activeParent == nil {
            drillIntoFocused()
        }
        guard let item = activeParentItem else { return }
        subPageFocus = .note
        noteEditorText = item.noteBody
        mode = .noteEdit
    }

    public func clearActiveNotes() {
        guard let ref = activeParent, let item = activeParentItem, !item.notes.isEmpty else { return }
        pushUndoSnapshot()
        mutateItem(id: ref.id, horizon: ref.horizon) { $0.notes = [] }
        persistAll()
        showToast("Notes cleared · u to undo")
    }

    public func commitNoteEdit() {
        guard mode == .noteEdit, let ref = activeParent else {
            mode = .normal
            return
        }
        let cleanedLines = noteEditorText
            .components(separatedBy: .newlines)
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }

        // Trim leading/trailing empty lines only
        var trimmed = cleanedLines
        while trimmed.first?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            trimmed.removeFirst()
        }
        while trimmed.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            trimmed.removeLast()
        }

        if activeParentItem?.notes != trimmed {
            pushUndoSnapshot()
            mutateItem(id: ref.id, horizon: ref.horizon) {
                $0.notes = trimmed
            }
            persistAll()
        }
        mode = .normal
    }

    public func appendFileLinkToFocusedOrActive(_ fileURL: URL) {
        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        let path: String
        if fileURL.path.hasPrefix(homePath) {
            path = "~" + fileURL.path.dropFirst(homePath.count)
        } else {
            path = fileURL.path
        }

        let name = fileURL.lastPathComponent
        let needsAngles = path.contains(" ") || path.contains("(") || path.contains(")")
        let mdLink = needsAngles ? "[\(name)](<\(path)>)" : "[\(name)](\(path))"

        if let ref = activeParent {
            pushUndoSnapshot()
            mutateItem(id: ref.id, horizon: ref.horizon) {
                $0.notes.append(mdLink)
            }
            persistAll()
            showToast("Attached \(name)")
            return
        }

        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        pushUndoSnapshot()
        switch rows[rootCursor] {
        case .native(let item, let h):
            mutateItem(id: item.id, horizon: h) { $0.notes.append(mdLink) }
        case .prefetchedParent(let item):
            mutateItem(id: item.id, horizon: .longTerm) { $0.notes.append(mdLink) }
        case .prefetchedSub(let parent, _):
            mutateItem(id: parent.id, horizon: .longTerm) { $0.notes.append(mdLink) }
        case .inlineSub(let parent, let h, _):
            mutateItem(id: parent.id, horizon: h) { $0.notes.append(mdLink) }
        }
        persistAll()
        showToast("Attached \(name)")
    }

    public func openFocusedLink() {
        if let previewed = keyboardPreviewLink {
            keyboardPreviewLink = nil
            executeLinkAction(.open, token: previewed)
            return
        }
        let links = focusedLinks()
        guard !links.isEmpty else {
            showToast("No link or file on this item")
            return
        }
        if links.count == 1 {
            executeLinkAction(.open, token: links[0])
        } else {
            openLinkPicker(action: .open, links: links)
        }
    }

    public func revealFocusedFile() {
        let fileLinks = focusedLinks().filter { $0.kind == .file }
        guard !fileLinks.isEmpty else {
            showToast("No local file path on this item")
            return
        }
        if fileLinks.count == 1 {
            keyboardPreviewLink = nil
            executeLinkAction(.reveal, token: fileLinks[0])
        } else {
            openLinkPicker(action: .reveal, links: fileLinks)
        }
    }

    public func toggleKeyboardPreview() {
        if keyboardPreviewLink != nil {
            keyboardPreviewLink = nil
            return
        }
        let links = previewableLinks()
        guard let first = links.first else {
            showToast("No link or file on this item")
            return
        }
        keyboardPreviewIndex = 0
        keyboardPreviewLink = first
        ensureMetadataLoaded(for: first)
    }

    public func cycleKeyboardPreviewLink() {
        let links = previewableLinks()
        guard links.count > 1 else { return }
        keyboardPreviewIndex = (keyboardPreviewIndex + 1) % links.count
        let next = links[keyboardPreviewIndex]
        keyboardPreviewLink = next
        ensureMetadataLoaded(for: next)
    }

    public var keyboardPreviewSiblingCount: Int {
        previewableLinks().count
    }

    private func syncKeyboardPreviewIfActive() {
        guard keyboardPreviewLink != nil else { return }
        let links = previewableLinks()
        if let first = links.first {
            keyboardPreviewIndex = 0
            keyboardPreviewLink = first
            ensureMetadataLoaded(for: first)
        } else {
            keyboardPreviewLink = nil
        }
    }

    /// Strict scope for `gp` keyboard preview: ONLY links directly visible on the focused row/slot.
    /// Never reaches into hidden sub-pages from the root list, and never borrows sub-task links when focused on Title or Note.
    public func previewableLinks() -> [LinkToken] {
        if let parent = activeParentItem {
            switch subPageFocus {
            case .title:
                return parent.titleLinks
            case .note:
                return parent.noteLinks
            case .subTodo(let idx):
                guard idx >= 0, idx < parent.subTodos.count else { return [] }
                return parent.subTodos[idx].links
            }
        }
        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return [] }
        switch rows[rootCursor] {
        case .native(let item, _), .prefetchedParent(let item):
            return item.titleLinks
        case .prefetchedSub(_, let sub), .inlineSub(_, _, let sub):
            return sub.links
        }
    }

    public func openLinkPicker(action: LinkAction, links: [LinkToken]) {
        keyboardPreviewLink = nil
        linkPickerState = LinkPickerState(action: action, links: links, cursor: 0, showPreview: false)
        mode = .linkPicker
        for token in links {
            ensureMetadataLoaded(for: token)
        }
    }

    public func executeLinkPickerSelection(at index: Int? = nil) {
        guard let picker = linkPickerState else {
            mode = .normal
            return
        }
        let idx = index ?? picker.cursor
        guard idx >= 0, idx < picker.links.count else { return }
        let chosen = picker.links[idx]
        let action = picker.action
        linkPickerState = nil
        mode = .normal
        executeLinkAction(action, token: chosen)
    }

    private func executeLinkAction(_ action: LinkAction, token: LinkToken) {
        switch action {
        case .open:
            onOpenLink?(token)
            showToast("Opening \(token.label)")
        case .reveal:
            onRevealFile?(token)
            showToast("Revealing \(token.label)")
        }
    }

    private func handleLinkPickerKey(_ input: KeyInput) -> Bool {
        guard var picker = linkPickerState else {
            mode = .normal
            return true
        }

        // Direct 1-9 jump keys
        if !input.isCommand && !input.isControl && !input.isOption,
           let ch = input.character.first,
           let digit = ch.wholeNumberValue,
           (1...9).contains(digit) {
            let idx = digit - 1
            if idx < picker.links.count {
                executeLinkPickerSelection(at: idx)
            }
            return true
        }

        if input.keyCode == KeyInput.downArrowCode || input.character == "j" {
            if !picker.links.isEmpty {
                picker.cursor = (picker.cursor + 1) % picker.links.count
                linkPickerState = picker
                if let selected = picker.selectedLink {
                    ensureMetadataLoaded(for: selected)
                }
            }
            return true
        }
        if input.keyCode == KeyInput.upArrowCode || input.character == "k" {
            if !picker.links.isEmpty {
                picker.cursor = (picker.cursor - 1 + picker.links.count) % picker.links.count
                linkPickerState = picker
                if let selected = picker.selectedLink {
                    ensureMetadataLoaded(for: selected)
                }
            }
            return true
        }
        if input.keyCode == KeyInput.returnCode || input.keyCode == KeyInput.enterCode || input.keyCode == KeyInput.spaceCode {
            executeLinkPickerSelection()
            return true
        }
        if input.character == "p" {
            picker.showPreview.toggle()
            linkPickerState = picker
            if picker.showPreview, let selected = picker.selectedLink {
                ensureMetadataLoaded(for: selected)
            }
            return true
        }
        return true
    }

    public func focusedLinks() -> [LinkToken] {
        if let parent = activeParentItem {
            switch subPageFocus {
            case .title:
                if !parent.titleLinks.isEmpty { return parent.titleLinks }
                if !parent.allLinks.isEmpty { return parent.allLinks }
                return parent.allLinksIncludingSubTodos
            case .note:
                if !parent.noteLinks.isEmpty { return parent.noteLinks }
                if !parent.allLinks.isEmpty { return parent.allLinks }
                return parent.allLinksIncludingSubTodos
            case .subTodo(let idx):
                if idx >= 0, idx < parent.subTodos.count {
                    let subLinks = parent.subTodos[idx].links
                    if !subLinks.isEmpty { return subLinks }
                }
                return parent.allLinks
            }
        }
        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return [] }
        let row = rows[rootCursor]
        let direct = row.linksForOpen
        if !direct.isEmpty { return direct }
        switch row {
        case .native(let item, _), .prefetchedParent(let item):
            return item.allLinksIncludingSubTodos
        case .prefetchedSub, .inlineSub:
            return []
        }
    }

    // MARK: - Link Metadata & Automatic Title Unfurling

    public func ensureMetadataLoaded(for token: LinkToken, forceRefresh: Bool = false) {
        if !forceRefresh, let cached = linkMetadataCache[token.target], cached.isUseful, token.kind == .web {
            return
        }
        if loadingMetadataTargets.contains(token.target) {
            return
        }
        loadingMetadataTargets.insert(token.target)
        Task { [weak self] in
            guard let self else { return }
            let meta = await self.resolveMetadata(for: token, forceRefresh: forceRefresh)
            self.loadingMetadataTargets.remove(token.target)
            if let meta, meta.isUseful {
                self.linkMetadataCache[token.target] = meta
            }
        }
    }

    private func resolveMetadata(for token: LinkToken, forceRefresh: Bool = false) async -> LinkPreviewMetadata? {
        if let override = metadataResolverOverride {
            return await override(token)
        }
        return await metadataFetcher.fetch(for: token, forceRefresh: forceRefresh)
    }

    private func scheduleUnfurlRoot(id: UUID, horizon: Horizon, expectedRawText: String, token: LinkToken) {
        loadingMetadataTargets.insert(token.target)
        Task { [weak self] in
            guard let self else { return }
            let meta = await self.resolveMetadata(for: token)
            self.loadingMetadataTargets.remove(token.target)
            if let meta, meta.isUseful {
                self.linkMetadataCache[token.target] = meta
            }
            guard let title = meta?.title, !title.isEmpty else { return }
            let list = self.items(in: horizon)
            guard let current = list.first(where: { $0.id == id }),
                  current.rawText == expectedRawText else {
                return
            }
            let updated = TaskTextParser.prependingTitle(title, to: expectedRawText)
            self.mutateItem(id: id, horizon: horizon) { $0.rawText = updated }
            self.persistAll()
        }
    }

    private func scheduleUnfurlSub(parentID: UUID, subID: UUID, horizon: Horizon, expectedRawText: String, token: LinkToken) {
        loadingMetadataTargets.insert(token.target)
        Task { [weak self] in
            guard let self else { return }
            let meta = await self.resolveMetadata(for: token)
            self.loadingMetadataTargets.remove(token.target)
            if let meta, meta.isUseful {
                self.linkMetadataCache[token.target] = meta
            }
            guard let title = meta?.title, !title.isEmpty else { return }
            guard let parent = self.items(in: horizon).first(where: { $0.id == parentID }),
                  let sub = parent.subTodos.first(where: { $0.id == subID }),
                  sub.rawText == expectedRawText else {
                return
            }
            let updated = TaskTextParser.prependingTitle(title, to: expectedRawText)
            self.mutateSubTodo(parentID: parentID, subID: subID, horizon: horizon) { $0.rawText = updated }
            self.persistAll()
        }
    }

    public func fetchTitleForRootItem(id: UUID, horizon: Horizon) {
        guard let item = items(in: horizon).first(where: { $0.id == id }),
              let token = TaskTextParser.bareWebURLToUnfurl(in: item.rawText) else {
            showToast("Item already has a title")
            return
        }
        showToast("Fetching title…")
        scheduleUnfurlRoot(id: id, horizon: horizon, expectedRawText: item.rawText, token: token)
    }

    public func fetchTitleForSubTodo(parentID: UUID, subID: UUID, horizon: Horizon) {
        guard let parent = items(in: horizon).first(where: { $0.id == parentID }),
              let sub = parent.subTodos.first(where: { $0.id == subID }),
              let token = TaskTextParser.bareWebURLToUnfurl(in: sub.rawText) else {
            showToast("Sub-task already has a title")
            return
        }
        showToast("Fetching title…")
        scheduleUnfurlSub(parentID: parentID, subID: subID, horizon: horizon, expectedRawText: sub.rawText, token: token)
    }

    /// Backfills human-readable paper/page titles for all bare web URLs across Present & Horizon.
    public func fetchAllMissingLinkTitles() {
        var rootJobs: [(UUID, Horizon, String, LinkToken)] = []
        var subJobs: [(UUID, UUID, Horizon, String, LinkToken)] = []

        for h in [Horizon.today, Horizon.longTerm] {
            for item in items(in: h) {
                if let token = TaskTextParser.bareWebURLToUnfurl(in: item.rawText) {
                    rootJobs.append((item.id, h, item.rawText, token))
                }
                for sub in item.subTodos {
                    if let token = TaskTextParser.bareWebURLToUnfurl(in: sub.rawText) {
                        subJobs.append((item.id, sub.id, h, sub.rawText, token))
                    }
                }
            }
        }

        let total = rootJobs.count + subJobs.count
        guard total > 0 else {
            showToast("No bare URLs to resolve")
            return
        }

        showToast("Fetching \(total) title\(total == 1 ? "" : "s")…")
        Task { [weak self] in
            guard let self else { return }
            var resolvedCount = 0

            for (id, h, expectedRaw, token) in rootJobs {
                self.loadingMetadataTargets.insert(token.target)
                let meta = await self.resolveMetadata(for: token)
                self.loadingMetadataTargets.remove(token.target)
                if let meta, meta.isUseful { self.linkMetadataCache[token.target] = meta }
                if let title = meta?.title, !title.isEmpty,
                   let current = self.items(in: h).first(where: { $0.id == id }),
                   current.rawText == expectedRaw {
                    self.mutateItem(id: id, horizon: h) { $0.rawText = TaskTextParser.prependingTitle(title, to: expectedRaw) }
                    resolvedCount += 1
                }
            }

            for (parentID, subID, h, expectedRaw, token) in subJobs {
                self.loadingMetadataTargets.insert(token.target)
                let meta = await self.resolveMetadata(for: token)
                self.loadingMetadataTargets.remove(token.target)
                if let meta, meta.isUseful { self.linkMetadataCache[token.target] = meta }
                if let title = meta?.title, !title.isEmpty,
                   let parent = self.items(in: h).first(where: { $0.id == parentID }),
                   let sub = parent.subTodos.first(where: { $0.id == subID }),
                   sub.rawText == expectedRaw {
                    self.mutateSubTodo(parentID: parentID, subID: subID, horizon: h) {
                        $0.rawText = TaskTextParser.prependingTitle(title, to: expectedRaw)
                    }
                    resolvedCount += 1
                }
            }

            if resolvedCount > 0 {
                self.persistAll()
                self.showToast("Resolved \(resolvedCount) of \(total) title\(total == 1 ? "" : "s")")
            } else {
                self.showToast("Could not resolve titles (offline?)")
            }
        }
    }

    // MARK: - Archive Completed

    public func archiveCompletedInCurrentHorizon() {
        let current = items(in: horizon)
        let doneNative = current.filter(\.isDone)
        let donePrefetchedCount: Int = {
            guard horizon == .today else { return 0 }
            let pParents = longTermItems.filter { $0.isPrefetchedToday && $0.isDone }.count
            let pSubs = longTermItems.reduce(0) { acc, lt in
                acc + lt.subTodos.filter { $0.isPrefetchedToday && $0.isDone }.count
            }
            return pParents + pSubs
        }()
        let totalCleared = doneNative.count + donePrefetchedCount
        guard totalCleared > 0 else {
            showToast("No completed items to archive")
            return
        }
        pushUndoSnapshot()
        if !doneNative.isEmpty {
            try? workspace.appendArchive(doneNative, sourceLabel: horizon.label)
        }
        switch horizon {
        case .today:
            todayItems.removeAll(where: \.isDone)
            // Also evict completed prefetched items from Present while keeping them done in Horizon
            for idx in longTermItems.indices {
                if longTermItems[idx].isPrefetchedToday && longTermItems[idx].isDone {
                    longTermItems[idx].rawText = TaskTextParser.settingPrefetchedToday(false, in: longTermItems[idx].rawText)
                }
                for sIdx in longTermItems[idx].subTodos.indices {
                    if longTermItems[idx].subTodos[sIdx].isPrefetchedToday && longTermItems[idx].subTodos[sIdx].isDone {
                        longTermItems[idx].subTodos[sIdx].rawText = TaskTextParser.settingPrefetchedToday(
                            false,
                            in: longTermItems[idx].subTodos[sIdx].rawText
                        )
                    }
                }
            }
            showCompletedInPresent = false
        case .longTerm:
            longTermItems.removeAll(where: \.isDone)
        }
        persistAll()
        clampCursors()
        showToast("Archived \(totalCleared) completed item\(totalCleared == 1 ? "" : "s")")
    }

    // MARK: - Undo / Redo

    public func undo() {
        guard let prev = undoStack.popLast() else {
            showToast("Nothing to undo")
            return
        }
        redoStack.append(StateSnapshot(todayItems: todayItems, longTermItems: longTermItems))
        todayItems = prev.todayItems
        longTermItems = prev.longTermItems
        persistAll()
        if let ref = activeParent, item(for: ref) == nil {
            activeParent = nil
        }
        clampCursors()
        showToast("Undone")
    }

    public func redo() {
        guard let next = redoStack.popLast() else {
            showToast("Nothing to redo")
            return
        }
        undoStack.append(StateSnapshot(todayItems: todayItems, longTermItems: longTermItems))
        todayItems = next.todayItems
        longTermItems = next.longTermItems
        persistAll()
        clampCursors()
        showToast("Redone")
    }

    private func pushUndoSnapshot() {
        undoStack.append(StateSnapshot(todayItems: todayItems, longTermItems: longTermItems))
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    // MARK: - Command Palette

    public struct PaletteCommand: Identifiable {
        public let id: String
        public let title: String
        public let subtitle: String
        public let shortcut: String?
        public let icon: String
        public let run: @MainActor () -> Void
    }

    /// Command Palette (`⌘K` / `:`): strictly session verbs, workspace actions, and top-level gateways.
    /// Durable configuration choices live cleanly inside Preferences (`⌘,`) with direct 1-click selectors.
    public var allCommands: [PaletteCommand] {
        var cmds: [PaletteCommand] = [
            PaletteCommand(
                id: "toggle-pin",
                title: isPinned ? "Unpin Panel" : "Pin Panel on Top",
                subtitle: "Keep Scratchpad floating while you work",
                shortcut: "⌘⇧P",
                icon: isPinned ? "pin.slash" : "pin",
                run: { [weak self] in self?.togglePin(); self?.mode = .normal }
            )
        ]

        if horizon == .today && completedPresentTopCount > 0 {
            cmds.append(
                PaletteCommand(
                    id: "toggle-completed",
                    title: showCompletedInPresent ? "Hide Completed" : "Show Completed (\(completedPresentTopCount))",
                    subtitle: "Fold or reveal finished items in Present",
                    shortcut: "z",
                    icon: showCompletedInPresent ? "checkmark.circle.fill" : "checkmark.circle",
                    run: { [weak self] in self?.toggleCompletedFold(); self?.mode = .normal }
                )
            )
        }

        cmds.append(contentsOf: [
            PaletteCommand(
                id: "archive-done",
                title: "Archive Completed in \(horizon.label)",
                subtitle: "Move done items to ~/.scratchpad/archive.md",
                shortcut: nil,
                icon: "archivebox",
                run: { [weak self] in self?.mode = .normal; self?.archiveCompletedInCurrentHorizon() }
            ),
            PaletteCommand(
                id: "fetch-link-titles",
                title: "Fetch Missing Link Titles",
                subtitle: "Resolve bare arXiv / alphaXiv / web URLs to paper titles",
                shortcut: nil,
                icon: "sparkles",
                run: { [weak self] in self?.mode = .normal; self?.fetchAllMissingLinkTitles() }
            ),
            PaletteCommand(
                id: "open-folder",
                title: "Reveal ~/.scratchpad/ in Finder",
                subtitle: "Edit Markdown files directly or sync via Git",
                shortcut: nil,
                icon: "folder",
                run: { [weak self] in self?.mode = .normal; self?.onOpenDataFolder?() }
            ),
            PaletteCommand(
                id: "reload-disk",
                title: "Reload from Disk",
                subtitle: "Refresh today.md and long-term.md immediately",
                shortcut: nil,
                icon: "arrow.clockwise",
                run: { [weak self] in
                    self?.reloadFromDisk(preserveUI: true)
                    self?.mode = .normal
                    self?.showToast("Reloaded from ~/.scratchpad/")
                }
            ),
            PaletteCommand(
                id: "preferences",
                title: "Preferences…",
                subtitle: "Appearance, hotkey, summon position, typeface & width",
                shortcut: "⌘,",
                icon: "slider.horizontal.3",
                run: { [weak self] in self?.mode = .appearance }
            ),
            PaletteCommand(
                id: "cheatsheet",
                title: "Keyboard Shortcuts",
                subtitle: "Vim modal keymap reference",
                shortcut: "?",
                icon: "keyboard",
                run: { [weak self] in
                    self?.cheatsheetScrollCommand = nil
                    self?.mode = .cheatsheet
                }
            ),
            PaletteCommand(
                id: "quit",
                title: "Quit Scratchpad",
                subtitle: "Exit menu bar utility cleanly",
                shortcut: nil,
                icon: "power",
                run: { [weak self] in self?.onQuit?() }
            )
        ])
        return cmds
    }

    public var filteredCommands: [PaletteCommand] {
        let q = commandQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return allCommands }
        return allCommands.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q)
        }
    }

    public func toggleCommandPalette() {
        if mode == .commandPalette {
            mode = .normal
            commandQuery = ""
        } else {
            commandQuery = ""
            commandCursor = 0
            mode = .commandPalette
        }
    }

    public func executeSelectedCommand() {
        let list = filteredCommands
        guard !list.isEmpty else { mode = .normal; return }
        let idx = max(0, min(list.count - 1, commandCursor))
        let cmd = list[idx]
        commandQuery = ""
        cmd.run()
    }

    public func togglePin() {
        isPinned.toggle()
        onPinChanged?(isPinned)
        showToast(isPinned ? "Pinned on top" : "Unpinned (auto-dismiss)")
    }

    // MARK: - Internal Helpers

    public func showToast(_ message: String) {
        toastMessage = message
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    private func setPendingChord(_ ch: Character) {
        pendingChord = ch
        chordClearTask?.cancel()
        chordClearTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            self?.pendingChord = nil
        }
    }

    private func clearPendingChord() {
        pendingChord = nil
        chordClearTask?.cancel()
        chordClearTask = nil
    }

    public func clampCursors() {
        let rCount = rootRows.count
        rootCursor = rCount == 0 ? 0 : max(0, min(rCount - 1, rootCursor))
        let sCount = activeSubTodos.count
        if case .subTodo(let idx) = subPageFocus {
            if sCount == 0 {
                subPageFocus = .note
            } else {
                subPageFocus = .subTodo(max(0, min(sCount - 1, idx)))
            }
        }
    }

    private func items(in h: Horizon) -> [TodoItem] {
        switch h {
        case .today: return todayItems
        case .longTerm: return longTermItems
        }
    }

    private func item(for ref: ParentRef) -> TodoItem? {
        items(in: ref.horizon).first { $0.id == ref.id }
    }

    private func insertItem(_ item: TodoItem, at idx: Int, horizon h: Horizon) {
        switch h {
        case .today: todayItems.insert(item, at: idx)
        case .longTerm: longTermItems.insert(item, at: idx)
        }
    }

    private func removeItem(id: UUID, horizon h: Horizon) {
        switch h {
        case .today: todayItems.removeAll { $0.id == id }
        case .longTerm: longTermItems.removeAll { $0.id == id }
        }
    }

    private func moveItem(from src: Int, to dst: Int, horizon h: Horizon) {
        switch h {
        case .today:
            let moved = todayItems.remove(at: src)
            todayItems.insert(moved, at: dst)
        case .longTerm:
            let moved = longTermItems.remove(at: src)
            longTermItems.insert(moved, at: dst)
        }
    }

    private func mutateItem(id: UUID, horizon h: Horizon, _ mutate: (inout TodoItem) -> Void) {
        switch h {
        case .today:
            if let idx = todayItems.firstIndex(where: { $0.id == id }) {
                mutate(&todayItems[idx])
            }
        case .longTerm:
            if let idx = longTermItems.firstIndex(where: { $0.id == id }) {
                mutate(&longTermItems[idx])
            }
        }
    }

    private func mutateSubTodo(parentID: UUID, subID: UUID, horizon h: Horizon, _ mutate: (inout SubTodo) -> Void) {
        mutateItem(id: parentID, horizon: h) { parent in
            if let sIdx = parent.subTodos.firstIndex(where: { $0.id == subID }) {
                mutate(&parent.subTodos[sIdx])
            }
        }
    }

    private func matchesQuery(item: TodoItem, query: String) -> Bool {
        if item.rawText.lowercased().contains(query) { return true }
        if item.notes.contains(where: { $0.lowercased().contains(query) }) { return true }
        if item.subTodos.contains(where: { $0.rawText.lowercased().contains(query) }) { return true }
        return false
    }
}
