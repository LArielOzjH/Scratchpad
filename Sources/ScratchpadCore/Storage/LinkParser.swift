import Foundation

/// Represents a segment of a note line for rich inline rendering (prose + clean link chips).
public enum NoteSegment: Equatable, Sendable {
    case text(String)
    case link(LinkToken)
}

/// Extracts Markdown links, bare URLs, and local file paths, formatting them into concise,
/// scheme-free display labels so raw `https://...` or `/Users/...` never clutters the UI.
public enum LinkParser {
    // Matches:
    // 1) Markdown link: [label](target) or [label](<target with spaces/parens>)
    // 2) Bare web URL: https://... or http://...
    // 3) Quoted local file path: '/Users/.../Hardware lab/file.pdf' or "~/..."
    // 4) Unquoted local file URL or path (supports backslash-escaped `\ ` spaces!)
    private static let markdownLinkPattern = #"\[([^\]]+)\]\((?:<([^>\r\n]+)>|([^)\r\n]+))\)"#
    private static let bareURLPattern = #"https?://[^\s<>()\[\]\"']+"#
    private static let quotedPathPattern = #"['\"]((?:~/|/(?:Users|Volumes|Applications|Library|System|opt|tmp|var|etc)/)[^'\"\r\n]+)['\"]"#
    private static let localPathPattern = #"(?:file://[^\s<>()\[\]\"']+|(?:~/|/(?:Users|Volumes|Applications|Library|System|opt|tmp|var|etc)/)(?:\\ |[^\s<>()\[\]\"'])+)"#

    private static let combinedRegex: NSRegularExpression = {
        let pattern = "\(markdownLinkPattern)|\(bareURLPattern)|\(quotedPathPattern)|\(localPathPattern)"
        return try! NSRegularExpression(pattern: pattern, options: [])
    }()

    public static func extractLinks(from text: String) -> [LinkToken] {
        matches(in: text).map(\.token)
    }

    public static func parseNoteLine(_ line: String) -> [NoteSegment] {
        let ns = line as NSString
        let found = matches(in: line)
        guard !found.isEmpty else {
            return line.isEmpty ? [] : [.text(line)]
        }

        var segments: [NoteSegment] = []
        var cursor = 0
        for item in found {
            if item.range.location > cursor {
                let prefix = ns.substring(with: NSRange(location: cursor, length: item.range.location - cursor))
                if !prefix.isEmpty {
                    segments.append(.text(prefix))
                }
            }
            segments.append(.link(item.token))
            cursor = item.range.location + item.range.length
        }
        if cursor < ns.length {
            let suffix = ns.substring(from: cursor)
            if !suffix.isEmpty {
                segments.append(.text(suffix))
            }
        }
        return segments
    }

    public struct MatchResult: Sendable {
        public let range: NSRange
        public let token: LinkToken
    }

    public static func matches(in text: String) -> [MatchResult] {
        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        let rawMatches = combinedRegex.matches(in: text, options: [], range: fullRange)

        var results: [MatchResult] = []
        for match in rawMatches {
            if match.range(at: 1).location != NSNotFound {
                // Markdown link [label](<target>) or [label](target)
                let label = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                let targetRange = match.range(at: 2).location != NSNotFound ? match.range(at: 2) : match.range(at: 3)
                guard targetRange.location != NSNotFound else { continue }
                let rawTarget = ns.substring(with: targetRange).trimmingCharacters(in: .whitespaces)
                let target = rawTarget.replacingOccurrences(of: "\\ ", with: " ")
                let raw = ns.substring(with: match.range)
                let kind: LinkKind = isWebTarget(target) ? .web : .file
                let displayLabel = label.isEmpty ? formatTargetLabel(target, kind: kind) : label
                results.append(MatchResult(
                    range: match.range,
                    token: LinkToken(rawText: raw, label: displayLabel, target: target, kind: kind)
                ))
            } else if match.range(at: 4).location != NSNotFound {
                // Quoted local file path: '/Users/.../Hardware lab/file.pdf'
                let target = ns.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespaces)
                let raw = ns.substring(with: match.range)
                let label = formatTargetLabel(target, kind: .file)
                results.append(MatchResult(
                    range: match.range,
                    token: LinkToken(rawText: raw, label: label, target: target, kind: .file)
                ))
            } else {
                var matchedStr = ns.substring(with: match.range)
                var adjustedRange = match.range
                // Trim trailing punctuation commonly adjacent to bare URLs/paths in prose
                while let last = matchedStr.last, ".,;:!?)".contains(last) {
                    matchedStr.removeLast()
                    adjustedRange.length -= 1
                }
                guard !matchedStr.isEmpty else { continue }
                let kind: LinkKind = isWebTarget(matchedStr) ? .web : .file
                let cleanTarget = kind == .file ? matchedStr.replacingOccurrences(of: "\\ ", with: " ") : matchedStr
                let label = formatTargetLabel(cleanTarget, kind: kind)
                results.append(MatchResult(
                    range: adjustedRange,
                    token: LinkToken(rawText: matchedStr, label: label, target: cleanTarget, kind: kind)
                ))
            }
        }
        return results
    }

    public static func isWebTarget(_ target: String) -> Bool {
        let lower = target.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://")
    }

    private static let arxivModernIDRegex = try! NSRegularExpression(pattern: #"\b(\d{4}\.\d{4,5}(?:v\d+)?)\b"#)

    /// Extracts an arXiv paper identifier from `arxiv.org`, `alphaxiv.org`, `ar5iv`, or HuggingFace Papers URLs.
    public static func extractArxivID(from urlString: String) -> String? {
        guard let url = URL(string: urlString), var host = url.host?.lowercased() else {
            return nil
        }
        if host.hasPrefix("www.") {
            host.removeFirst(4)
        }
        let isArxivMirror =
            host == "arxiv.org"
            || host == "alphaxiv.org"
            || host == "ar5iv.labs.arxiv.org"
            || host == "ar5iv.org"
            || host == "huggingface.co"
            || host == "hf.co"
        guard isArxivMirror else { return nil }

        let path = url.path
        if (host == "huggingface.co" || host == "hf.co") && !path.hasPrefix("/papers/") {
            return nil
        }
        let ns = path as NSString
        if let m = arxivModernIDRegex.firstMatch(in: path, range: NSRange(location: 0, length: ns.length)) {
            return ns.substring(with: m.range(at: 1))
        }
        // Legacy arXiv format (e.g. /abs/cs/0102034)
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if (host == "arxiv.org" || host == "alphaxiv.org"), parts.count >= 3,
           ["abs", "pdf", "html", "overview"].contains(parts[0].lowercased()) {
            let legacy = "\(parts[1])/\(parts[2].replacingOccurrences(of: ".pdf", with: ""))"
            return legacy
        }
        return nil
    }

    /// Formats raw URLs & file paths into concise, readable chip labels without `https://` or full home directories.
    public static func formatTargetLabel(_ target: String, kind: LinkKind) -> String {
        switch kind {
        case .file:
            if target.hasPrefix("file://"), let url = URL(string: target) {
                let name = url.lastPathComponent
                return name.isEmpty ? "File" : name
            }
            let trimmed = target.hasSuffix("/") && target.count > 1 ? String(target.dropLast()) : target
            let last = (trimmed as NSString).lastPathComponent
            return last.isEmpty ? trimmed : last

        case .web:
            guard let url = URL(string: target), var host = url.host?.lowercased() else {
                return stripScheme(target)
            }
            if host.hasPrefix("www.") {
                host.removeFirst(4)
            }

            let pathComponents = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }

            // Special clean formatters for research & dev links
            if host == "arxiv.org", let arxivID = extractArxivID(from: target) {
                return "arXiv:\(arxivID)"
            }
            if host == "alphaxiv.org", let arxivID = extractArxivID(from: target) {
                return "alphaXiv:\(arxivID)"
            }
            if (host == "huggingface.co" || host == "hf.co"), let arxivID = extractArxivID(from: target) {
                return "HF · \(arxivID)"
            }
            if host == "openreview.net" {
                return "OpenReview"
            }
            if host == "github.com", pathComponents.count >= 2 {
                let repo = pathComponents[1]
                if pathComponents.count >= 4, pathComponents[2] == "issues" || pathComponents[2] == "pull" {
                    let prefix = pathComponents[2] == "pull" ? "PR" : "#"
                    return "github · \(repo) \(prefix)\(pathComponents[3])"
                }
                return "github · \(repo)"
            }
            if host == "zhuanlan.zhihu.com" || host == "zhihu.com" {
                return "zhihu"
            }
            if host == "dl.acm.org" || host == "ieeexplore.ieee.org" {
                return host == "dl.acm.org" ? "ACM DL" : "IEEE Xplore"
            }

            if pathComponents.isEmpty {
                return host
            }
            let tail = pathComponents.last ?? ""
            let cleanTail = tail.removingPercentEncoding ?? tail
            let combined = "\(host)/\(cleanTail)"
            if combined.count <= 28 {
                return combined
            }
            return String(combined.prefix(27)) + "…"
        }
    }

    private static func stripScheme(_ text: String) -> String {
        text
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
    }
}

/// Parses inline task tokens (`#tag`, `!1`/`!2`/`!3`, `@today`, `@c:color`) and clean link display text.
public enum TaskTextParser {
    private static let tagRegex = try! NSRegularExpression(pattern: #"(?:^|\s)#([\p{L}\p{N}_\-]+)"#)
    private static let priorityRegex = try! NSRegularExpression(pattern: #"(?:^|\s)!([123])(?=\s|$)"#)
    private static let todayRegex = try! NSRegularExpression(pattern: #"(?:^|\s)@today(?=\s|$)"#, options: [.caseInsensitive])
    private static let colorRegex = try! NSRegularExpression(pattern: #"(?:^|\s)@c:([a-zA-Z]+)(?=\s|$)"#)

    public static func parse(_ rawText: String) -> ParsedTaskText {
        let linkMatches = LinkParser.matches(in: rawText)
        let links = linkMatches.map(\.token)

        // Mask out link ranges with spaces when scanning metadata tokens so `#fragment` inside URLs is never parsed as a tag
        let masked = maskRanges(in: rawText, ranges: linkMatches.map(\.range))
        let maskedNS = masked as NSString
        let fullRange = NSRange(location: 0, length: maskedNS.length)

        var tags: [String] = []
        var seenTags = Set<String>()
        for m in tagRegex.matches(in: masked, range: fullRange) {
            let tag = maskedNS.substring(with: m.range(at: 1))
            let lower = tag.lowercased()
            if seenTags.insert(lower).inserted {
                tags.append(tag)
            }
        }

        var priority: Priority = .none
        if let m = priorityRegex.firstMatch(in: masked, range: fullRange),
           let num = Int(maskedNS.substring(with: m.range(at: 1))),
           let p = Priority(rawValue: num) {
            priority = p
        }

        let isPrefetchedToday = todayRegex.firstMatch(in: masked, range: fullRange) != nil

        var markerColor: MarkerColor? = nil
        if let m = colorRegex.firstMatch(in: masked, range: fullRange) {
            let name = maskedNS.substring(with: m.range(at: 1)).lowercased()
            markerColor = MarkerColor(rawValue: name)
        }

        // Build clean displayTitle:
        // 1) Replace link ranges: if a link is trailing (no non-meta prose after it), drop it so it displays purely as a crisp chip;
        //    if mid-sentence, replace with its clean label (never raw http:// or /Users/...).
        // 2) Strip metadata tokens (#tag, !1-!3, @today, @c:color).
        var mutable = rawText
        // Strip metadata tokens only outside link ranges by operating from right to left across all spans
        var removals: [(NSRange, String)] = []

        for m in tagRegex.matches(in: masked, range: fullRange) {
            removals.append((m.range, " "))
        }
        for m in priorityRegex.matches(in: masked, range: fullRange) {
            removals.append((m.range, " "))
        }
        for m in todayRegex.matches(in: masked, range: fullRange) {
            removals.append((m.range, " "))
        }
        for m in colorRegex.matches(in: masked, range: fullRange) {
            removals.append((m.range, " "))
        }

        // Determine if there is prose after each link (ignoring metadata tokens & whitespace)
        var nonMetaOnly = masked
        for (range, rep) in removals.sorted(by: { $0.0.location > $1.0.location }) {
            if let swiftRange = Range(range, in: nonMetaOnly) {
                nonMetaOnly.replaceSubrange(swiftRange, with: rep)
            }
        }
        let rawNS = rawText as NSString
        for lm in linkMatches {
            let afterLoc = lm.range.location + lm.range.length
            let tailMasked = afterLoc < maskedNS.length ? maskedNS.substring(from: afterLoc) : ""
            let strippedTail = stripMetadata(tailMasked).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let beforeMasked = lm.range.location > 0 ? maskedNS.substring(to: lm.range.location) : ""
            let strippedBefore = stripMetadata(beforeMasked).trimmingCharacters(in: .whitespacesAndNewlines)

            if !strippedBefore.isEmpty && !strippedTail.isEmpty {
                // Mid-sentence link: substitute clean readable label
                removals.append((lm.range, lm.token.label))
            } else {
                // Leading/trailing standalone link: show as chip instead of raw URL
                removals.append((lm.range, " "))
            }
        }

        // Apply non-overlapping replacements from end to start
        let sorted = removals.sorted { lhs, rhs in
            if lhs.0.location != rhs.0.location { return lhs.0.location > rhs.0.location }
            return lhs.0.length > rhs.0.length
        }
        var lastStart = Int.max
        let resultNS = rawNS.mutableCopy() as! NSMutableString
        for (range, replacement) in sorted {
            let end = range.location + range.length
            guard end <= lastStart, end <= resultNS.length else { continue }
            resultNS.replaceCharacters(in: range, with: replacement)
            lastStart = range.location
        }

        mutable = (resultNS as String)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Fallback if the entire task was only a URL / file path
        let isBareLinkOnly = mutable.isEmpty && !links.isEmpty
        if mutable.isEmpty, let firstLink = links.first {
            mutable = firstLink.label
        }

        return ParsedTaskText(
            displayTitle: mutable,
            tags: tags,
            priority: priority,
            isPrefetchedToday: isPrefetchedToday,
            markerColor: markerColor,
            links: links,
            isBareLinkOnly: isBareLinkOnly
        )
    }

    /// Returns the single bare web URL token when a task/sub-task has no custom title yet
    /// (so background metadata unfurling can safely populate a human-readable paper/page title).
    public static func bareWebURLToUnfurl(in rawText: String) -> LinkToken? {
        let parsed = parse(rawText)
        guard parsed.isBareLinkOnly,
              parsed.links.count == 1,
              let token = parsed.links.first,
              token.kind == .web,
              !token.rawText.hasPrefix("[") else {
            return nil
        }
        return token
    }

    /// Prepends a fetched paper/page title ahead of a bare URL while preserving all metadata tokens (`@today`, `#tag`, etc.).
    public static func prependingTitle(_ title: String, to rawText: String) -> String {
        let sanitized = title
            .replacingOccurrences(of: #"[\r\n\t]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sanitized.isEmpty else { return rawText }
        let capped = sanitized.count > 140 ? String(sanitized.prefix(139)).trimmingCharacters(in: .whitespaces) + "…" : sanitized
        let trimmedRaw = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(capped) \(trimmedRaw)"
    }

    // MARK: - Token mutation helpers (keeps Markdown pristine)

    public static func settingPriority(_ priority: Priority, in rawText: String) -> String {
        let linkMatches = LinkParser.matches(in: rawText)
        let masked = maskRanges(in: rawText, ranges: linkMatches.map(\.range))
        let fullRange = NSRange(location: 0, length: (masked as NSString).length)
        let mutable = (rawText as NSString).mutableCopy() as! NSMutableString
        for m in priorityRegex.matches(in: masked, range: fullRange).reversed() {
            mutable.replaceCharacters(in: m.range, with: "")
        }
        var cleaned = (mutable as String)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if let token = priority.token {
            cleaned = cleaned.isEmpty ? token : "\(cleaned) \(token)"
        }
        return cleaned
    }

    public static func settingPrefetchedToday(_ enabled: Bool, in rawText: String) -> String {
        let linkMatches = LinkParser.matches(in: rawText)
        let masked = maskRanges(in: rawText, ranges: linkMatches.map(\.range))
        let fullRange = NSRange(location: 0, length: (masked as NSString).length)
        let mutable = (rawText as NSString).mutableCopy() as! NSMutableString
        for m in todayRegex.matches(in: masked, range: fullRange).reversed() {
            mutable.replaceCharacters(in: m.range, with: "")
        }
        var cleaned = (mutable as String)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if enabled {
            cleaned = cleaned.isEmpty ? "@today" : "\(cleaned) @today"
        }
        return cleaned
    }

    public static func settingMarkerColor(_ color: MarkerColor?, in rawText: String) -> String {
        let linkMatches = LinkParser.matches(in: rawText)
        let masked = maskRanges(in: rawText, ranges: linkMatches.map(\.range))
        let fullRange = NSRange(location: 0, length: (masked as NSString).length)
        let mutable = (rawText as NSString).mutableCopy() as! NSMutableString
        for m in colorRegex.matches(in: masked, range: fullRange).reversed() {
            mutable.replaceCharacters(in: m.range, with: "")
        }
        var cleaned = (mutable as String)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if let color {
            let token = "@c:\(color.rawValue)"
            cleaned = cleaned.isEmpty ? token : "\(cleaned) \(token)"
        }
        return cleaned
    }

    public static func togglingTag(_ tag: String, in rawText: String) -> String {
        let normalized = tag.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard !normalized.isEmpty else { return rawText }
        let linkMatches = LinkParser.matches(in: rawText)
        let masked = maskRanges(in: rawText, ranges: linkMatches.map(\.range))
        let maskedNS = masked as NSString
        let fullRange = NSRange(location: 0, length: maskedNS.length)

        var removed = false
        let mutable = (rawText as NSString).mutableCopy() as! NSMutableString
        for m in tagRegex.matches(in: masked, range: fullRange).reversed() {
            let found = maskedNS.substring(with: m.range(at: 1))
            if found.caseInsensitiveCompare(normalized) == .orderedSame {
                mutable.replaceCharacters(in: m.range, with: "")
                removed = true
            }
        }
        var cleaned = (mutable as String)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if !removed {
            cleaned = cleaned.isEmpty ? "#\(normalized)" : "\(cleaned) #\(normalized)"
        }
        return cleaned
    }

    private static func maskRanges(in text: String, ranges: [NSRange]) -> String {
        guard !ranges.isEmpty else { return text }
        let mutable = (text as NSString).mutableCopy() as! NSMutableString
        for r in ranges {
            if r.location + r.length <= mutable.length {
                let spaces = String(repeating: " ", count: r.length)
                mutable.replaceCharacters(in: r, with: spaces)
            }
        }
        return mutable as String
    }

    private static func stripMetadata(_ text: String) -> String {
        var result = text
        for regex in [tagRegex, priorityRegex, todayRegex, colorRegex] {
            let full = NSRange(location: 0, length: (result as NSString).length)
            result = regex.stringByReplacingMatches(in: result, range: full, withTemplate: " ")
        }
        return result
    }
}
