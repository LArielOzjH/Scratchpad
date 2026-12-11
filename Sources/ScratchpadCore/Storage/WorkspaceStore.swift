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
    private var lastWriteTimestamp: Date = .distantPast
    private var debounceWorkItem: DispatchWorkItem?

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
        let config = loadConfig()

        return (
            MarkdownCodec.parse(todayText),
            MarkdownCodec.parse(longText),
            config
        )
    }

    public func saveToday(_ items: [TodoItem]) throws {
        let md = MarkdownCodec.serialize(items, heading: "Today")
        markInternalWrite()
        try md.write(to: todayURL, atomically: true, encoding: .utf8)
    }

    public func saveLongTerm(_ items: [TodoItem]) throws {
        let md = MarkdownCodec.serialize(items, heading: "Long-Term")
        markInternalWrite()
        try md.write(to: longTermURL, atomically: true, encoding: .utf8)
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
        markInternalWrite()
        try updated.write(to: archiveURL, atomically: true, encoding: .utf8)
    }

    public func loadConfig() -> AppConfig {
        guard let data = try? Data(contentsOf: configURL),
              let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return AppConfig()
        }
        return decoded
    }

    public func saveConfig(_ config: AppConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        markInternalWrite()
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
            // Ignore events triggered right after our own atomic writes
            if Date().timeIntervalSince(self.lastWriteTimestamp) < 0.45 {
                return
            }
            self.debounceWorkItem?.cancel()
            let work = DispatchWorkItem {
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

    private func markInternalWrite() {
        lastWriteTimestamp = Date()
    }
}
