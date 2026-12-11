import Foundation

/// Pure, lossless parser and serializer between clean human-readable Markdown and `[TodoItem]`.
public enum MarkdownCodec {
    private static let topTaskRegex = try! NSRegularExpression(pattern: #"^- \[([ xX])\] ?(.*)$"#)
    private static let subTaskRegex = try! NSRegularExpression(pattern: #"^[ \t]+- \[([ xX])\] ?(.*)$"#)
    private static let noteLineRegex = try! NSRegularExpression(pattern: #"^[ \t]+> ?(.*)$"#)

    public static func parse(_ markdown: String) -> [TodoItem] {
        var items: [TodoItem] = []
        let lines = markdown.components(separatedBy: .newlines)

        for rawLine in lines {
            // Strip CR if CRLF
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Skip top-level headings and blank lines
            if trimmed.isEmpty || (trimmed.hasPrefix("#") && !line.hasPrefix(" ") && !line.hasPrefix("\t")) {
                continue
            }

            let ns = line as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            // 1) Top-level task: "- [ ] text"
            if let m = topTaskRegex.firstMatch(in: line, range: fullRange) {
                let mark = ns.substring(with: m.range(at: 1))
                let text = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                items.append(TodoItem(rawText: text, isDone: mark.lowercased() == "x"))
                continue
            }

            // 2) Indented 1-level sub-task: "  - [ ] text"
            if let m = subTaskRegex.firstMatch(in: line, range: fullRange), !items.isEmpty {
                let mark = ns.substring(with: m.range(at: 1))
                let text = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                items[items.count - 1].subTodos.append(
                    SubTodo(rawText: text, isDone: mark.lowercased() == "x")
                )
                continue
            }

            // 3) Indented note line: "  > note text"
            if let m = noteLineRegex.firstMatch(in: line, range: fullRange), !items.isEmpty {
                let noteText = ns.substring(with: m.range(at: 1))
                items[items.count - 1].notes.append(noteText)
                continue
            }

            // 4) Graceful fallback: plain indented line under a task -> preserve as note line
            if (line.hasPrefix("  ") || line.hasPrefix("\t")), !items.isEmpty {
                items[items.count - 1].notes.append(trimmed)
                continue
            }
        }

        return items
    }

    public static func serialize(_ items: [TodoItem], heading: String) -> String {
        var out: [String] = ["# \(heading)", ""]

        for (idx, item) in items.enumerated() {
            let check = item.isDone ? "x" : " "
            out.append("- [\(check)] \(item.rawText)")

            for note in item.notes {
                if note.isEmpty {
                    out.append("  >")
                } else {
                    out.append("  > \(note)")
                }
            }

            for sub in item.subTodos {
                let subCheck = sub.isDone ? "x" : " "
                out.append("  - [\(subCheck)] \(sub.rawText)")
            }

            // Add breathing room after items with notes/sub-todos or before the next rich item
            let isRich = item.hasDetails
            let nextIsRich = (idx + 1 < items.count) ? items[idx + 1].hasDetails : false
            if (isRich || nextIsRich) && idx + 1 < items.count {
                out.append("")
            }
        }

        return out.joined(separator: "\n") + "\n"
    }

    public static func defaultTodayMarkdown() -> String {
        """
        # Today

        - [ ] Try Vim keys (j/k, x, a, Enter, ?)
          > Press `e` to edit notes, `⌘K` for themes & commands, `gx` to open links.
          > [ToDoBar](https://github.com/menubar-apps/ToDoBar)
          - [ ] Press Tab on the list to peek sub-tasks
          - [ ] Press gx to open the attached link
        - [ ] Edit ~/.scratchpad/today.md in Neovim
        """
    }

    public static func defaultLongTermMarkdown() -> String {
        """
        # Long-Term

        - [ ] Superscalar RISC-V Processor Design #arch !1
          > Reading notes & architecture tradeoffs for out-of-order execution.
          > https://github.com/riscv/riscv-isa-manual
          - [x] Ch.1 Pipelining & Instruction Fetch
          - [x] Ch.2 Branch Prediction & BTB
          - [ ] Ch.3 Decode & Dispatch
          - [ ] Ch.4 Register Renaming (PRF vs ROB) @today
          - [ ] Ch.5 Issue Queue & Wakeup/Select
        """
    }
}
