import Foundation

/// Manages `~/.scratchpad/` plain-text Markdown storage, atomic writes, config JSON,
/// and live external-edit watching (e.g. when the user edits `today.md` in Neovim).
public final class WorkspaceStore: @unchecked Sendable {
    public let rootURL: URL
    public var todayURL: URL { rootURL.appendingPathComponent("today.md") }
    public var longTermURL: URL { rootURL.appendingPathComponent("long-term.md") }
    public var archiveURL: URL { rootURL.appendingPathComponent("archive.md") }
    public var configURL: URL { rootURL.appendingPathComponent("config.json") }

    private let fileManager = FileManager.default
    private let ioQueue = DispatchQueue(label: "com.scratchpad.workspace.io", qos: .utility)
    private var dirDescriptor: CInt = -1
    private var dirSource: DispatchSourceFileSystemObject?
    private var debounceWorkItem: DispatchWorkItem?

    /// Last content we read from or wrote to each watched file. External changes are detected by
    /// comparing disk content against this (no timing heuristics), and writes that would clobber an
    /// unabsorbed external edit back the external version up first.
    private var lastKnownContent: [String: String] = [:]
    private let knownLock = NSLock()

    public var conflictsURL: URL { rootURL.appendingPathComponent(".conflicts", isDirectory: true) }

    public init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.rootURL = home.appendingPathComponent(".scratchpad", isDirectory: true)
        }
    }

    deinit {
        stopWatching()
    }

    public func ensureInitialized(seedSamples: Bool = true) throws {
        if !fileManager.fileExists(atPath: rootURL.path) {
            try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        }
        if !fileManager.fileExists(atPath: todayURL.path) {
            let initial = seedSamples ? MarkdownCodec.defaultTodayMarkdown() : "# Today\n\n"
            try initial.write(to: todayURL, atomically: true, encoding: .utf8)
        }
        if !fileManager.fileExists(atPath: longTermURL.path) {
            let initial = seedSamples ? MarkdownCodec.defaultLongTermMarkdown() : "# Long-Term\n\n"
            try initial.write(to: longTermURL, atomically: true, encoding: .utf8)
        }
        if !fileManager.fileExists(atPath: configURL.path) {
            try saveConfig(AppConfig())
        }
    }

    public func loadAll() -> (today: [TodoItem], longTerm: [TodoItem], config: AppConfig) {
        try? ensureInitialized(seedSamples: true)

        let todayText = (try? String(contentsOf: todayURL, encoding: .utf8)) ?? "# Today\n\n"
        let longText = (try? String(contentsOf: longTermURL, encoding: .utf8)) ?? "# Long-Term\n\n"
        remember(todayText, for: todayURL)
        remember(longText, for: longTermURL)
        let config = loadConfig()

        return (
            MarkdownCodec.parse(todayText),
            MarkdownCodec.parse(longText),
            config
        )
    }

    /// Returns the backup URL if the file had an external edit that had not been loaded yet
    /// (that version is preserved under `.conflicts/` before being overwritten).
    @discardableResult
    public func saveToday(_ items: [TodoItem]) throws -> URL? {
        try writeGuarded(MarkdownCodec.serialize(items, heading: "Today"), to: todayURL)
    }

    @discardableResult
    public func saveLongTerm(_ items: [TodoItem]) throws -> URL? {
        try writeGuarded(MarkdownCodec.serialize(items, heading: "Long-Term"), to: longTermURL)
    }

    private func writeGuarded(_ content: String, to url: URL) throws -> URL? {
        let onDisk = try? String(contentsOf: url, encoding: .utf8)
        if let onDisk, onDisk == content {
            remember(content, for: url)
            return nil
        }
        var backup: URL?
        if let onDisk, let known = known(for: url), onDisk != known {
            backup = try? backupConflict(onDisk, for: url)
        }
        remember(content, for: url)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return backup
    }

    private func backupConflict(_ content: String, for url: URL) throws -> URL {
        try fileManager.createDirectory(at: conflictsURL, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stem = url.deletingPathExtension().lastPathComponent
        let dest = conflictsURL.appendingPathComponent("\(stem)-\(formatter.string(from: Date())).md")
        try content.write(to: dest, atomically: true, encoding: .utf8)
        return dest
    }

    /// True when any watched file differs from what we last read or wrote.
    public func hasExternalChanges() -> Bool {
        for url in [todayURL, longTermURL, configURL] {
            let disk = try? String(contentsOf: url, encoding: .utf8)
            if disk != known(for: url) { return true }
        }
        return false
    }

    private func remember(_ content: String, for url: URL) {
        knownLock.lock(); defer { knownLock.unlock() }
        lastKnownContent[url.lastPathComponent] = content
    }

    private func known(for url: URL) -> String? {
        knownLock.lock(); defer { knownLock.unlock() }
        return lastKnownContent[url.lastPathComponent]
    }

    public func appendArchive(_ items: [TodoItem], sourceLabel: String) throws {
        guard !items.isEmpty else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let dateStr = formatter.string(from: Date())

        var sectionLines = ["## \(dateStr) · \(sourceLabel)", ""]
        for item in items {
            sectionLines.append("- [x] \(item.rawText)")
            for note in item.notes {
                sectionLines.append(note.isEmpty ? "  >" : "  > \(note)")
            }
            for sub in item.subTodos {
                let mark = sub.isDone ? "x" : " "
                sectionLines.append("  - [\(mark)] \(sub.rawText)")
            }
        }
        sectionLines.append("")

        let block = sectionLines.joined(separator: "\n") + "\n"
        let existing = (try? String(contentsOf: archiveURL, encoding: .utf8)) ?? "# Archive\n\n"
        let updated = existing.hasSuffix("\n") ? existing + block : existing + "\n" + block
        try updated.write(to: archiveURL, atomically: true, encoding: .utf8)
    }

    public func loadConfig() -> AppConfig {
        if let text = try? String(contentsOf: configURL, encoding: .utf8) {
            remember(text, for: configURL)
        }
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return AppConfig()
        }
        if decoded.needsMigration {
            // Rewrite once so legacy keys disappear; user-chosen values are preserved.
            let upgraded = decoded.migrated()
            try? saveConfig(upgraded)
            return upgraded
        }
        return decoded
    }

    public func saveConfig(_ config: AppConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        if let text = String(data: data, encoding: .utf8) {
            remember(text, for: configURL)
        }
        try data.write(to: configURL, options: .atomic)
    }

    public func startWatching(onExternalChange: @escaping @Sendable () -> Void) {
        stopWatching()
        try? ensureInitialized(seedSamples: true)

        let fd = open(rootURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        dirDescriptor = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend, .attrib],
            queue: ioQueue
        )

        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.debounceWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                // Our own writes leave disk == lastKnown, so they are ignored by content, not timing.
                guard let self, self.hasExternalChanges() else { return }
                onExternalChange()
            }
            self.debounceWorkItem = work
            self.ioQueue.asyncAfter(deadline: .now() + 0.18, execute: work)
        }

        source.setCancelHandler { [fd] in
            close(fd)
        }

        dirSource = source
        source.resume()
    }

    public func stopWatching() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        dirSource?.cancel()
        dirSource = nil
        dirDescriptor = -1
    }
}
