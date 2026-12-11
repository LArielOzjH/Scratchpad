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

public enum InsertTarget: Equatable, Sendable {
    case newRoot(horizon: Horizon, index: Int)
    case editRoot(itemID: UUID, horizon: Horizon)
    case newSub(parentID: UUID, horizon: Horizon, index: Int)
    case editSub(parentID: UUID, subID: UUID, horizon: Horizon)
}

public enum VimMode: Equatable, Sendable {
    case normal
    case insert(InsertTarget)
    case filter
    case noteEdit
    case commandPalette
    case appearance
    case cheatsheet

    public var badgeText: String {
        switch self {
        case .normal: return "NORMAL"
        case .insert: return "INSERT"
        case .filter: return "FILTER"
        case .noteEdit: return "NOTE"
        case .commandPalette: return "CMD"
        case .appearance: return "STYLE"
        case .cheatsheet: return "KEYS"
        }
    }

    public var isTextEntry: Bool {
        switch self {
        case .insert, .filter, .noteEdit, .commandPalette:
            return true
        case .normal, .appearance, .cheatsheet:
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
    public var subCursor: Int = 0
    public var expandedInlineIDs: Set<UUID> = []
    public var showCompletedInPresent: Bool = false

    public var filterQuery: String = ""
    public var composerText: String = ""
    public var noteEditorText: String = ""
    public var commandQuery: String = ""
    public var commandCursor: Int = 0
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

    public let workspace: WorkspaceStore

    private var undoStack: [StateSnapshot] = []
    private var redoStack: [StateSnapshot] = []
    private let maxUndoDepth = 50
    private var toastClearTask: Task<Void, Never>?
    private var chordClearTask: Task<Void, Never>?

    public init(workspace: WorkspaceStore = WorkspaceStore(), startWatching: Bool = true) {
        self.workspace = workspace
        reloadFromDisk()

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
            subCursor = 0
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

    public func onPanelSummoned() {
        // Ensure crisp NORMAL mode entry when summoned
        pendingChord = nil
        if case .insert = mode {
            cancelInsert()
        } else if mode == .noteEdit {
            commitNoteEdit()
        } else if mode == .commandPalette || mode == .appearance || mode == .cheatsheet {
            mode = .normal
        }
        clampCursors()
    }

    // MARK: - Key Handling (Vim State Machine)

    /// Returns `true` if the key event was handled by the Vim engine; `false` to pass through to native text input.
    @discardableResult
    public func handleKey(_ input: KeyInput) -> Bool {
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
                    popSubPage()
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
        case .appearance, .cheatsheet:
            mode = .normal
            return true
        case .normal:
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
        case KeyInput.returnCode, KeyInput.enterCode, KeyInput.rightArrowCode:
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
                popSubPage()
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

    public func switchHorizon(_ target: Horizon) {
        activeParent = nil
        horizon = target
        mode = .normal
        clampCursors()
    }

    public func moveCursor(delta: Int) {
        if activeParent != nil {
            let count = activeSubTodos.count
            guard count > 0 else { subCursor = 0; return }
            subCursor = max(0, min(count - 1, subCursor + delta))
        } else {
            let count = rootRows.count
            guard count > 0 else { rootCursor = 0; return }
            rootCursor = max(0, min(count - 1, rootCursor + delta))
        }
    }

    public func jumpToTop() {
        if activeParent != nil {
            subCursor = 0
        } else {
            rootCursor = 0
        }
    }

    public func jumpToBottom() {
        if activeParent != nil {
            subCursor = max(0, activeSubTodos.count - 1)
        } else {
            rootCursor = max(0, rootRows.count - 1)
        }
    }

    public func drillIntoFocused() {
        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        drillInto(row: rows[rootCursor])
    }

    public func drillInto(row: RootRow) {
        switch row {
        case .native(let item, let h):
            activeParent = ParentRef(id: item.id, horizon: h)
            subCursor = 0
        case .prefetchedParent(let item):
            activeParent = ParentRef(id: item.id, horizon: .longTerm)
            subCursor = 0
        case .prefetchedSub(let parent, let sub):
            activeParent = ParentRef(id: parent.id, horizon: .longTerm)
            subCursor = parent.subTodos.firstIndex(where: { $0.id == sub.id }) ?? 0
        case .inlineSub(let parent, let h, let sub):
            activeParent = ParentRef(id: parent.id, horizon: h)
            subCursor = parent.subTodos.firstIndex(where: { $0.id == sub.id }) ?? 0
        }
        mode = .normal
    }

    public func popSubPage() {
        activeParent = nil
        mode = .normal
        clampCursors()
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
            guard subCursor >= 0, subCursor < activeSubTodos.count else { return }
            let subID = activeSubTodos[subCursor].id
            toggleSubTodo(parentRef: ref, subID: subID)
            return
        }

        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return }
        toggleRootRow(rows[rootCursor])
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
            showToast("Completed · u to undo")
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
        composerText = ""
        if let ref = activeParent {
            let count = activeSubTodos.count
            let idx = atTop ? 0 : (count == 0 ? 0 : min(count, subCursor + 1))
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
        guard let ref = activeParent, let item = activeParentItem else { return }
        composerText = item.rawText
        mode = .insert(.editRoot(itemID: ref.id, horizon: ref.horizon))
    }

    public func beginEditFocused() {
        if let ref = activeParent {
            if subCursor >= 0, subCursor < activeSubTodos.count {
                let sub = activeSubTodos[subCursor]
                composerText = sub.rawText
                mode = .insert(.editSub(parentID: ref.id, subID: sub.id, horizon: ref.horizon))
            } else {
                // Inside a sub-page with no sub-tasks, `i`/`r` conveniently renames the parent task itself
                beginEditParentTitle()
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
            if continueAdding {
                composerText = ""
                mode = .insert(.newRoot(horizon: h, index: clamped + 1))
                return
            }

        case .editRoot(let itemID, let h):
            mutateItem(id: itemID, horizon: h) { $0.rawText = trimmed }
            persistAll()

        case .newSub(let parentID, let h, let idx):
            let newSub = SubTodo(rawText: trimmed)
            var insertedIdx = 0
            mutateItem(id: parentID, horizon: h) { item in
                let clamped = max(0, min(item.subTodos.count, idx))
                item.subTodos.insert(newSub, at: clamped)
                insertedIdx = clamped
            }
            if activeParent != nil {
                subCursor = insertedIdx
            } else if let rowIdx = rootRows.firstIndex(where: {
                if case .inlineSub(let p, _, let s) = $0 { return p.id == parentID && s.id == newSub.id }
                return false
            }) {
                rootCursor = rowIdx
            }
            persistAll()
            if continueAdding {
                composerText = ""
                mode = .insert(.newSub(parentID: parentID, horizon: h, index: insertedIdx + 1))
                return
            }

        case .editSub(let parentID, let subID, let h):
            mutateSubTodo(parentID: parentID, subID: subID, horizon: h) { $0.rawText = trimmed }
            persistAll()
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
            guard subCursor >= 0, subCursor < activeSubTodos.count else { return }
            let subID = activeSubTodos[subCursor].id
            pushUndoSnapshot()
            mutateItem(id: ref.id, horizon: ref.horizon) { item in
                item.subTodos.removeAll { $0.id == subID }
            }
            persistAll()
            clampCursors()
            showToast("Sub-task deleted · u to undo")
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
            guard subCursor >= 0, subCursor < activeSubTodos.count else { return }
            let targetIdx = subCursor + delta
            guard targetIdx >= 0, targetIdx < activeSubTodos.count else { return }
            pushUndoSnapshot()
            mutateItem(id: ref.id, horizon: ref.horizon) { item in
                let moved = item.subTodos.remove(at: subCursor)
                item.subTodos.insert(moved, at: targetIdx)
            }
            subCursor = targetIdx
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
            guard subCursor >= 0, subCursor < activeSubTodos.count else { return }
            let sub = activeSubTodos[subCursor]
            let nextState = !sub.isPrefetchedToday
            pushUndoSnapshot()
            mutateSubTodo(parentID: ref.id, subID: sub.id, horizon: .longTerm) {
                $0.rawText = TaskTextParser.settingPrefetchedToday(nextState, in: $0.rawText)
            }
            persistAll()
            showToast(nextState ? "Prefetched to Present" : "Evicted to Horizon")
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
            guard subCursor >= 0, subCursor < activeSubTodos.count else { return }
            let sub = activeSubTodos[subCursor]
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
            guard subCursor >= 0, subCursor < activeSubTodos.count else { return }
            let sub = activeSubTodos[subCursor]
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
        if activeParent == nil {
            drillIntoFocused()
        }
        guard let item = activeParentItem else { return }
        noteEditorText = item.noteBody
        mode = .noteEdit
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
        let links = focusedLinks()
        guard let first = links.first else {
            showToast("No link or file on this item")
            return
        }
        onOpenLink?(first)
        showToast("Opening \(first.label)")
    }

    public func revealFocusedFile() {
        let links = focusedLinks()
        guard let fileLink = links.first(where: { $0.kind == .file }) else {
            showToast("No local file path on this item")
            return
        }
        onRevealFile?(fileLink)
        showToast("Revealing \(fileLink.label)")
    }

    private func focusedLinks() -> [LinkToken] {
        if let parent = activeParentItem {
            if subCursor >= 0, subCursor < parent.subTodos.count {
                let subLinks = parent.subTodos[subCursor].links
                if !subLinks.isEmpty { return subLinks }
            }
            return parent.allLinks
        }
        let rows = rootRows
        guard rootCursor >= 0, rootCursor < rows.count else { return [] }
        return rows[rootCursor].linksForOpen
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
        [
            PaletteCommand(
                id: "toggle-pin",
                title: isPinned ? "Unpin Panel" : "Pin Panel on Top",
                subtitle: "Keep Scratchpad floating while you work",
                shortcut: "⌘⇧P",
                icon: isPinned ? "pin.slash" : "pin",
                run: { [weak self] in self?.togglePin(); self?.mode = .normal }
            ),
            PaletteCommand(
                id: "archive-done",
                title: "Archive Completed in \(horizon.label)",
                subtitle: "Move done items to ~/.scratchpad/archive.md",
                shortcut: nil,
                icon: "archivebox",
                run: { [weak self] in self?.mode = .normal; self?.archiveCompletedInCurrentHorizon() }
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
        ]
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
        subCursor = sCount == 0 ? 0 : max(0, min(sCount - 1, subCursor))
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
