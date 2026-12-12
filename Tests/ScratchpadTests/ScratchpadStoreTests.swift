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
        let store = ScratchpadStore(workspace: ws, startWatching: false, autoUnfurlLinks: false)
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

    @Test("Sub-Page j/k navigates Title, Note, and Sub-tasks so i/r/Return edit whichever is focused")
    func subPageUnifiedFocusNavigationAndEditing() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.todayItems = [
            TodoItem(
                rawText: "Original Title",
                notes: ["Initial note"],
                subTodos: [SubTodo(rawText: "First child"), SubTodo(rawText: "Second child")]
            )
        ]

        // Drill in -> lands on first sub-task when sub-tasks exist
        store.drillIntoFocused()
        #expect(store.subPageFocus == .subTodo(0))

        // Press k -> moves UP to Note; pressing i edits Note directly!
        store.handleKey(KeyInput(character: "k"))
        #expect(store.subPageFocus == .note)
        store.handleKey(KeyInput(character: "i"))
        #expect(store.mode == .noteEdit)
        #expect(store.noteEditorText == "Initial note")
        store.noteEditorText = "Line 1\nLine 2"
        store.handleKey(KeyInput(keyCode: KeyInput.escapeCode))
        #expect(store.mode == .normal)
        #expect(store.todayItems[0].notes == ["Line 1", "Line 2"])

        // Press k again -> moves UP to Title; pressing r edits Parent Title directly!
        store.handleKey(KeyInput(character: "k"))
        #expect(store.subPageFocus == .title)
        store.handleKey(KeyInput(character: "r"))
        #expect(store.composerText == "Original Title")
        store.composerText = "Updated Title"
        // Switching straight to Note edit commits the unsaved Title edit automatically!
        store.beginNoteEdit()
        #expect(store.todayItems[0].displayTitle == "Updated Title")
        #expect(store.mode == .noteEdit)
        store.commitNoteEdit()

        // Pressing Return on Title or Note also enters edit mode; pressing x on Title toggles parent done
        store.handleKey(KeyInput(character: "k"))
        #expect(store.subPageFocus == .title)
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))
        #expect(store.mode == .insert(.editRoot(itemID: store.todayItems[0].id, horizon: .today)))
        store.cancelInsert()

        store.handleKey(KeyInput(character: "x"))
        #expect(store.todayItems[0].isDone == true)
        store.handleKey(KeyInput(character: "x"))
        #expect(store.todayItems[0].isDone == false)

        // Move down to Note -> dd clears notes, u restores them
        store.handleKey(KeyInput(character: "j"))
        #expect(store.subPageFocus == .note)
        store.handleKey(KeyInput(character: "d"))
        store.handleKey(KeyInput(character: "d"))
        #expect(store.todayItems[0].notes.isEmpty)
        store.handleKey(KeyInput(character: "u"))
        #expect(store.todayItems[0].notes == ["Line 1", "Line 2"])

        // Move down to sub-task 0 -> r edits First child
        store.handleKey(KeyInput(character: "j"))
        #expect(store.subPageFocus == .subTodo(0))
        store.handleKey(KeyInput(character: "r"))
        #expect(store.composerText == "First child")
        store.composerText = "Renamed child"
        store.commitInsert()
        #expect(store.todayItems[0].subTodos[0].displayTitle == "Renamed child")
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

    @Test("Multi-link gx opens numbered picker (1-9), gp toggles live keyboard preview, and bare URLs auto-unfurl")
    func multiLinkPickerKeyboardPreviewAndUnfurl() async throws {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.autoUnfurlLinks = true
        store.metadataResolverOverride = { token in
            LinkPreviewMetadata(
                target: token.target,
                title: "Paper Title for \(token.label)",
                subtitle: "Author et al. · 2026",
                summary: "Abstract snippet for \(token.label)",
                sourceBadge: token.label
            )
        }

        // 1. Pasting a bare alphaXiv URL auto-unfurls into a readable title
        store.handleKey(KeyInput(character: "a"))
        store.composerText = "https://www.alphaxiv.org/abs/2612.09494"
        store.handleKey(KeyInput(keyCode: KeyInput.returnCode))
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.todayItems[0].displayTitle == "Paper Title for alphaXiv:2612.09494")
        #expect(store.todayItems[0].titleLinks.first?.target == "https://www.alphaxiv.org/abs/2612.09494")

        // 2. Add a second paper inside notes so this task has 2 links -> `gx` opens numbered Link Picker!
        store.todayItems[0].notes = ["https://www.alphaxiv.org/abs/2612.04175"]
        var opened: LinkToken?
        store.onOpenLink = { opened = $0 }

        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "x"))
        #expect(store.mode == .linkPicker)
        #expect(store.linkPickerState?.links.count == 2)

        // Press `2` -> opens the second paper immediately and returns to Normal mode
        store.handleKey(KeyInput(character: "2"))
        #expect(store.mode == .normal)
        #expect(opened?.target == "https://www.alphaxiv.org/abs/2612.04175")

        // 3. `gp` previews only direct links on the focused row; `Tab` cycles when a row has multiple direct links
        store.todayItems[0].rawText += " https://www.alphaxiv.org/abs/2612.07388"
        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "p"))
        #expect(store.keyboardPreviewLink?.target == "https://www.alphaxiv.org/abs/2612.09494")

        store.handleKey(KeyInput(keyCode: KeyInput.tabCode))
        #expect(store.keyboardPreviewLink?.target == "https://www.alphaxiv.org/abs/2612.07388")

        store.handleKey(KeyInput(keyCode: KeyInput.escapeCode))
        #expect(store.keyboardPreviewLink == nil)
    }

    @Test("gp never reaches into sub-pages from root list, and closes cleanly on plain Sub-Page title/note")
    func gpStrictScopeRules() {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }

        store.todayItems = [
            TodoItem(
                rawText: "Memory Centric Computing Papers",
                notes: [],
                subTodos: [
                    SubTodo(rawText: "Paper A https://www.alphaxiv.org/abs/2612.09494")
                ]
            )
        ]

        // At root list: parent itself has no direct link -> `gp` must NOT preview sub-page links
        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "p"))
        #expect(store.keyboardPreviewLink == nil)

        // Drill into Sub-Page -> lands on subTodo(0) which has a link -> `gp` previews it
        store.drillIntoFocused()
        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "p"))
        #expect(store.keyboardPreviewLink?.target == "https://www.alphaxiv.org/abs/2612.09494")

        // Press k -> moves up to empty Note -> preview closes automatically, and `gp` does nothing on Note or Title
        store.handleKey(KeyInput(character: "k"))
        #expect(store.subPageFocus == .note)
        #expect(store.keyboardPreviewLink == nil)
        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "p"))
        #expect(store.keyboardPreviewLink == nil)

        store.handleKey(KeyInput(character: "k"))
        #expect(store.subPageFocus == .title)
        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "p"))
        #expect(store.keyboardPreviewLink == nil)
    }

    @Test("Left arrow from Sub-Page with preview open retracts preview first, then pops cleanly (and flushes on fast follow-up key)")
    func choreographedPopAfterPreviewRetract() async {
        let (store, tmp) = makeIsolatedStore()
        defer { try? FileManager.default.removeItem(at: tmp) }
        store.todayItems = [
            TodoItem(
                rawText: "Reading List",
                notes: [],
                subTodos: [
                    SubTodo(rawText: "Paper A https://www.alphaxiv.org/abs/2612.09494")
                ]
            ),
            TodoItem(rawText: "Second Root Task")
        ]
        store.navigationRetractDelayMs = 45

        // 1. Open Sub-Page + `gp` preview, then press Left Arrow -> preview clears at T=0, pop completes after retract
        store.drillIntoFocused()
        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "p"))
        #expect(store.keyboardPreviewLink != nil)

        store.handleKey(KeyInput(keyCode: KeyInput.leftArrowCode))
        #expect(store.keyboardPreviewLink == nil)
        #expect(store.activeParent != nil) // Still waiting for retract animation beat

        try? await Task.sleep(for: .milliseconds(80))
        #expect(store.activeParent == nil)

        // 2. Fast-typist check: press Left Arrow then immediately `j` mid-retract -> flushes pop & moves cursor in root list
        store.rootCursor = 0
        store.drillIntoFocused()
        store.handleKey(KeyInput(character: "g"))
        store.handleKey(KeyInput(character: "p"))
        #expect(store.keyboardPreviewLink != nil)

        store.handleKey(KeyInput(keyCode: KeyInput.leftArrowCode))
        #expect(store.activeParent != nil)
        store.handleKey(KeyInput(character: "j"))
        #expect(store.activeParent == nil)
        #expect(store.rootCursor == 1)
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
