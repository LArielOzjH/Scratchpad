import Foundation
import Testing
@testable import ScratchpadCore

@MainActor
@Suite("ScratchpadStore Vim & Prefetch Tests")
struct ScratchpadStoreTests {
    private func makeIsolatedStore() -> (ScratchpadStore, URL) {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("scratchpad-test-\(UUID().uuidString)", isDirectory: true)
        let ws = WorkspaceStore(rootURL: tmp)
        try? ws.ensureInitialized(seedSamples: false)
        let store = ScratchpadStore(workspace: ws, startWatching: false)
        return (store, tmp)
    }

    @Test("Vim Normal -> Insert -> Esc -> SubPage -> Esc -> Dismiss lifecycle")
    func vimLifecycleAndNavigation() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        var dismissed = false
        store.onDismissPanel = { dismissed = true }

        // Add an item via `a`
        store.handleKey(KeyInput(character: "a"))
        #expect(store.mode != .normal)
        store.composerText = "Build ROB simulator #arch !1"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))
        #expect(store.mode == .normal)
        #expect(store.todayItems.count == 1)
        #expect(store.todayItems[0].displayTitle == "Build ROB simulator")

        // Drill into 1-level Sub-Page via `l`
        store.handleKey(KeyInput(character: "l"))
        #expect(store.activeParent != nil)

        // Add sub-todo inside Sub-Page
        store.handleKey(KeyInput(character: "a"))
        store.composerText = "Implement freelist recovery"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))
        #expect(store.activeSubTodos.count == 1)

        // Check off sub-todo via `x`
        store.handleKey(KeyInput(character: "x"))
        #expect(store.activeSubTodos[0].isDone == true)

        // Pop back via Esc (should NOT dismiss panel)
        store.handleKey(KeyInput(keyCode: KeyInput.escapeCode))
        #expect(store.activeParent == nil)
        #expect(dismissed == false)

        // Second Esc at root dismisses panel
        store.handleKey(KeyInput(keyCode: KeyInput.escapeCode))
        #expect(dismissed == true)
    }

    @Test("Long-Term L2 -> Today L1 Prefetch stays single-source-of-truth")
    func prefetchSyncWorkflow() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Switch to Long-Term (`2`), add a book with 2 chapters
        store.handleKey(KeyInput(character: "2"))
        #expect(store.horizon == .longTerm)

        store.handleKey(KeyInput(character: "a"))
        store.composerText = "Superscalar RISC-V Processor Design #arch"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))

        // Drill in and add 2 sub-tasks
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))
        store.handleKey(KeyInput(character: "a"))
        store.composerText = "Ch.1 Pipelining"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))

        store.handleKey(KeyInput(character: "a"))
        store.composerText = "Ch.4 Register Renaming"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))

        // Cursor is on Ch.4; press `p` to Prefetch into Today (L1)
        store.handleKey(KeyInput(character: "p"))
        #expect(store.longTermItems[0].subTodos[1].isPrefetchedToday == true)
        #expect(store.longTermItems[0].hasPrefetchedPresence == true)

        // Switch to Present (`1`): Ch.4 should appear as prefetchedSub
        store.handleKey(KeyInput(character: "1"))
        #expect(store.rootRows.count == 1)
        guard case .prefetchedSub(let parent, let sub) = store.rootRows[0] else {
            Issue.record("Expected prefetchedSub row in Present")
            return
        }
        #expect(parent.displayTitle == "Superscalar RISC-V Processor Design")
        #expect(sub.displayTitle == "Ch.4 Register Renaming")

        // Mark done in Present -> automatically updates Horizon sub-todo and folds into Completed drawer
        store.handleKey(KeyInput(character: "x"))
        #expect(store.longTermItems[0].subTodos[1].isDone == true)
        #expect(store.longTermItems[0].completedSubCount == 1)
        #expect(store.rootRows.isEmpty)
        #expect(store.completedPresentRows.count == 1)

        // Press `z` to expand Completed drawer -> row becomes navigable again
        store.handleKey(KeyInput(character: "z"))
        #expect(store.rootRows.count == 1)

        // `dd` on prefetched row in Present safely evicts instead of deleting from Horizon
        store.handleKey(KeyInput(character: "d"))
        store.handleKey(KeyInput(character: "d"))
        #expect(store.rootRows.isEmpty)
        #expect(store.longTermItems[0].subTodos.count == 2)
        #expect(store.longTermItems[0].subTodos[1].isDone == true)
        #expect(store.longTermItems[0].subTodos[1].isPrefetchedToday == false)

        // Undo (`u`) restores the prefetch immediately
        store.handleKey(KeyInput(character: "u"))
        #expect(store.rootRows.count == 1)
    }

    @Test("Removed invisible keys (! and c) do not silently mutate tasks")
    func removedDeadKeysAreInert() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.todayItems = [TodoItem(rawText: "Read paper")]
        store.handleKey(KeyInput(character: "!"))
        store.handleKey(KeyInput(character: "c"))
        #expect(store.todayItems[0].rawText == "Read paper")
    }

    @Test("gx opens attached link from notes even at root list")
    func gxOpensAttachedLink() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.todayItems = [
            TodoItem(
                rawText: "Read architecture book #arch",
                notes: ["[RISC-V PDF](~/Books/Superscalar_RISCV.pdf)"]
            )
        ]

        var opened: LinkToken?
        store.onOpenLink = { opened = $0 }

        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "x"))
        #expect(opened?.label == "RISC-V PDF")
        #expect(opened?.kind == .file)
    }

    @Test("Cheatsheet scroll emits strictly monotonic scroll actions")
    func cheatsheetScrollCommands() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.handleKey(KeyInput(character: "?"))
        #expect(store.mode == .cheatsheet)

        store.handleKey(KeyInput(character: "j"))
        #expect(store.cheatsheetScrollCommand?.action == .down(52))

        store.handleKey(KeyInput(character: "k"))
        #expect(store.cheatsheetScrollCommand?.action == .up(52))

        store.handleKey(KeyInput(character: "G"))
        #expect(store.cheatsheetScrollCommand?.action == .bottom)

        store.handleKey(KeyInput(character: "g"))
        #expect(store.cheatsheetScrollCommand?.action == .top)
    }

    @Test("Tab inline expansion allows full Vim navigation, toggling done, and collapsing")
    func tabInlineSubTaskKeyboardControl() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.todayItems = [
            TodoItem(
                rawText: "RISC-V Out-of-Order Core",
                subTodos: [SubTodo(rawText: "SIMT"), SubTodo(rawText: "SIMD")]
            )
        ]

        // Press Tab on parent -> expands 2 navigable inline sub-task rows directly underneath
        store.handleKey(KeyInput(keyCode: KeyInput.tabCode))
        #expect(store.rootRows.count == 3)
        #expect(store.rootRows[1].isInlineSub == true)
        #expect(store.rootRows[1].displayTitle == "SIMT")

        // Press j -> moves cursor onto SIMT; press x -> marks SIMT done in place!
        store.handleKey(KeyInput(character: "j"))
        #expect(store.rootCursor == 1)
        store.handleKey(KeyInput(character: "x"))
        #expect(store.todayItems[0].subTodos[0].isDone == true)
        #expect(store.todayItems[0].completedSubCount == 1)

        // Press Tab while on inline sub-task -> collapses parent and restores cursor cleanly to parent
        store.handleKey(KeyInput(keyCode: KeyInput.tabCode))
        #expect(store.rootRows.count == 1)
        #expect(store.rootCursor == 0)
    }

    @Test("Renaming works on root tasks, inline sub-tasks, and sub-page parent titles")
    func renameTasksEverywhere() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.todayItems = [TodoItem(rawText: "Old Name")]

        // 1. Rename root task via `r`
        store.handleKey(KeyInput(character: "r"))
        #expect(store.composerText == "Old Name")
        store.composerText = "New Name"
        store.commitInsert()
        #expect(store.todayItems[0].displayTitle == "New Name")

        // 2. Drill into empty sub-page -> `i` falls back to renaming parent title; `R` always renames parent
        store.drillIntoFocused()
        store.handleKey(KeyInput(character: "i"))
        #expect(store.composerText == "New Name")
        store.composerText = "Renamed In SubPage"
        store.commitInsert()
        #expect(store.todayItems[0].displayTitle == "Renamed In SubPage")

        // 3. Even when sub-page has sub-tasks, `R` still renames the parent title
        store.todayItems[0].subTodos = [SubTodo(rawText: "Child")]
        store.handleKey(KeyInput(character: "R"))
        #expect(store.composerText == "Renamed In SubPage")
        store.composerText = "Parent Renamed Via Shift-R"
        store.commitInsert()
        #expect(store.todayItems[0].displayTitle == "Parent Renamed Via Shift-R")
    }

    @Test("External edits keep the open sub-page and an in-progress rename on target")
    func externalEditPreservesContext() throws {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.handleKey(KeyInput(character: "a"))
        store.composerText = "Read Shen & Lipasti"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))
        store.handleKey(KeyInput(character: "a"))
        store.composerText = "Tomasulo notes"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))
        store.rootCursor = 0
        store.drillIntoFocused()
        let parentID = try #require(store.activeParent?.id)

        // Start renaming the parent, then an editor appends a task to today.md behind our back.
        store.handleKey(KeyInput(character: "R"))
        let ws = store.workspace
        let disk = try String(contentsOf: ws.todayURL, encoding: .utf8)
        try (disk + "- [ ] Added in Neovim\n").write(to: ws.todayURL, atomically: true, encoding: .utf8)
        #expect(ws.hasExternalChanges())
        store.reloadFromDisk(preserveUI: true)

        #expect(store.activeParent?.id == parentID)
        #expect(store.todayItems.count == 3)

        store.composerText = "Read Shen & Lipasti (ch. 4)"
        store.commitInsert()
        #expect(store.todayItems.first(where: { $0.id == parentID })?.displayTitle == "Read Shen & Lipasti (ch. 4)")
        // Both the external addition and our rename survive on disk.
        let final = try String(contentsOf: ws.todayURL, encoding: .utf8)
        #expect(final.contains("Added in Neovim"))
        #expect(final.contains("(ch. 4)"))
        #expect(!ws.hasExternalChanges())
    }

    @Test("Writing over an unloaded external edit keeps a copy in .conflicts")
    func conflictBackup() throws {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }
        let ws = store.workspace

        store.handleKey(KeyInput(character: "a"))
        store.composerText = "Ours"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))

        try "# Today\n\n- [ ] Theirs\n".write(to: ws.todayURL, atomically: true, encoding: .utf8)
        // Mutate without reloading first (simulates the watcher not having fired yet).
        store.handleKey(KeyInput(character: "x"))

        let backups = try FileManager.default.contentsOfDirectory(at: ws.conflictsURL, includingPropertiesForKeys: nil)
        #expect(backups.count == 1)
        let saved = try String(contentsOf: backups[0], encoding: .utf8)
        #expect(saved.contains("Theirs"))
    }
}

@Suite("AppConfig migration")
struct AppConfigMigrationTests {
    @Test("Legacy keys are dropped, user values kept, cobalt maps to indigo")
    func migratesLegacyConfig() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("scratchpad-cfg-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let ws = WorkspaceStore(rootURL: tmp)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let legacy = """
        {"accent":"cobalt","appearanceMode":"dark","density":"compact","fontStyle":"avenir",
         "hotkeyPreset":"optionSpace","hotkeySummonPosition":"hudUpperCenter","markerStyle":"dot",
         "panelOpacity":0.96,"panelWidth":452,"showMenuBarCount":true,"tagColors":{},"theme":"warmPaper"}
        """
        try legacy.write(to: ws.configURL, atomically: true, encoding: .utf8)

        let cfg = ws.loadConfig()
        #expect(cfg.accent == .indigo)
        #expect(cfg.appearanceMode == .dark)
        #expect(cfg.fontStyle == .avenir)
        #expect(cfg.hotkeyPreset == .optionSpace)
        #expect(cfg.hotkeySummonPosition == .hudUpperCenter)
        #expect(cfg.panelWidth == 452)
        #expect(cfg.schemaVersion == AppConfig.currentSchemaVersion)

        let rewritten = try String(contentsOf: ws.configURL, encoding: .utf8)
        for dead in ["theme", "density", "markerStyle", "panelOpacity", "tagColors", "showMenuBarCount", "cobalt"] {
            #expect(!rewritten.contains(dead))
        }
        #expect(rewritten.contains("\"schemaVersion\" : 2"))
    }
}
