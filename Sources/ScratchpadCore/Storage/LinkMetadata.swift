import Foundation

/// Cached preview & title metadata for a web URL (arXiv/alphaXiv paper, GitHub, article) or local file.
public struct LinkPreviewMetadata: Codable, Equatable, Sendable {
    public let target: String
    public let title: String?
    public let subtitle: String?
    public let summary: String?
    public let sourceBadge: String?
    public let fetchedAt: Date

    public init(
        target: String,
        title: String? = nil,
        subtitle: String? = nil,
        summary: String? = nil,
        sourceBadge: String? = nil,
        fetchedAt: Date = Date()
    ) {
        self.target = target
        self.title = title
        self.subtitle = subtitle
        self.summary = summary
        self.sourceBadge = sourceBadge
        self.fetchedAt = fetchedAt
    }

    public var isUseful: Bool {
        let hasTitle = !(title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasSummary = !(summary?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasSub = !(subtitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasTitle || hasSummary || hasSub
    }
}

/// Lightweight, dependency-free metadata resolver with:
/// - Fast path for arXiv / alphaXiv / HuggingFace Papers via the official arXiv Atom API (title, authors, year, abstract)
/// - Generic HTML `<meta>` (`citation_title`, `og:title`, `<title>`, `og:description`) fallback
/// - Zero-network local file inspection (size, modified date, path, and first lines of UTF-8 text/Markdown/code files)
/// - Coalesced in-flight requests and disk persistence in `~/.scratchpad/.link-cache.json`
public actor LinkMetadataFetcher {
    private let cacheURL: URL?
    private let session: URLSession
    private var cache: [String: LinkPreviewMetadata] = [:]
    private var inFlight: [String: Task<LinkPreviewMetadata?, Never>] = [:]
    private var didLoadDiskCache = false

    public init(cacheURL: URL? = nil, session: URLSession? = nil) {
        self.cacheURL = cacheURL
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 7
            cfg.timeoutIntervalForResource = 10
            cfg.waitsForConnectivity = false
            self.session = URLSession(configuration: cfg)
        }
    }

    public func cachedMetadata(for target: String) -> LinkPreviewMetadata? {
        ensureDiskCacheLoaded()
        return cache[target]
    }

    public func allCachedMetadata() -> [String: LinkPreviewMetadata] {
        ensureDiskCacheLoaded()
        return cache
    }

    public func fetch(for token: LinkToken, forceRefresh: Bool = false) async -> LinkPreviewMetadata? {
        ensureDiskCacheLoaded()

        if token.kind == .file {
            let meta = Self.inspectLocalFile(token: token)
            if let meta {
                cache[token.target] = meta
            }
            return meta
        }

        if !forceRefresh, let existing = cache[token.target], existing.isUseful {
            return existing
        }

        if let running = inFlight[token.target] {
            return await running.value
        }

        let task = Task<LinkPreviewMetadata?, Never> {
            await self.resolveWebMetadata(for: token)
        }
        inFlight[token.target] = task
        let result = await task.value
        inFlight[token.target] = nil

        if let result, result.isUseful {
            cache[token.target] = result
            saveDiskCache()
        }
        return result
    }

    // MARK: - Web Resolution

    private func resolveWebMetadata(for token: LinkToken) async -> LinkPreviewMetadata? {
        // 1. Fast path for arXiv / alphaXiv / HuggingFace Papers -> official arXiv Atom API
        if let arxivID = LinkParser.extractArxivID(from: token.target) {
            if let arxivMeta = await fetchFromArxivAPI(arxivID: arxivID, originalTarget: token.target) {
                return arxivMeta
            }
        }

        // 2. Fallback: fetch lightweight HTML head/meta tags directly from target URL
        if let htmlMeta = await fetchFromWebHTML(target: token.target, fallbackBadge: token.label) {
            return htmlMeta
        }

        return nil
    }

    private func fetchFromArxivAPI(arxivID: String, originalTarget: String) async -> LinkPreviewMetadata? {
        let encoded = arxivID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? arxivID
        guard let apiURL = URL(string: "https://export.arxiv.org/api/query?id_list=\(encoded)") else {
            return nil
        }
        var req = URLRequest(url: apiURL)
        req.setValue("Scratchpad-macOS/1.0 (+https://github.com/LArielOzjH/Scratchpad)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }

        return Self.parseArxivAtomXML(data, originalTarget: originalTarget, arxivID: arxivID)
    }

    private func fetchFromWebHTML(target: String, fallbackBadge: String) async -> LinkPreviewMetadata? {
        guard let url = URL(string: target) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        req.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }

        // Inspect at most the first 128 KB so giant HTML pages never allocate heavily
        let capped = data.count > 131_072 ? data.prefix(131_072) : data
        let html = String(data: capped, encoding: .utf8) ?? String(data: capped, encoding: .isoLatin1) ?? ""
        guard !html.isEmpty else { return nil }

        return Self.parseHTMLMetadata(html, target: target, fallbackBadge: fallbackBadge)
    }

    // MARK: - Pure Parsers (directly unit-testable)

    public static func parseArxivAtomXML(_ data: Data, originalTarget: String, arxivID: String) -> LinkPreviewMetadata? {
        let delegate = ArxivAtomParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()

        guard let rawTitle = delegate.title else { return nil }
        let cleanTitle = cleanArxivText(normalizeWhitespace(rawTitle))
        guard !cleanTitle.isEmpty, cleanTitle.lowercased() != "error" else { return nil }

        let authorLine: String? = {
            let authors = delegate.authors.map { normalizeWhitespace($0) }.filter { !$0.isEmpty }
            if authors.isEmpty { return nil }
            if authors.count == 1 { return authors[0] }
            if authors.count == 2 { return "\(authors[0]) & \(authors[1])" }
            return "\(authors[0]) et al."
        }()

        let year: String? = {
            guard let pub = delegate.published, pub.count >= 4 else { return nil }
            let y = String(pub.prefix(4))
            return y.allSatisfy(\.isNumber) ? y : nil
        }()

        let subtitleParts = [authorLine, year].compactMap { $0 }
        let subtitle = subtitleParts.isEmpty ? nil : subtitleParts.joined(separator: " · ")

        let cleanSummary = delegate.summary
            .map { cleanArxivText(normalizeWhitespace($0)) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let badge = LinkParser.formatTargetLabel(originalTarget, kind: .web)

        return LinkPreviewMetadata(
            target: originalTarget,
            title: cleanTitle,
            subtitle: subtitle,
            summary: cleanSummary,
            sourceBadge: badge.isEmpty ? "arXiv:\(arxivID)" : badge
        )
    }

    public static func parseHTMLMetadata(_ html: String, target: String, fallbackBadge: String) -> LinkPreviewMetadata? {
        let metaTags = extractMetaTags(from: html)

        let rawTitle =
            metaTags["citation_title"]
            ?? metaTags["og:title"]
            ?? metaTags["twitter:title"]
            ?? extractTitleTag(from: html)

        let cleanTitle = rawTitle.map { cleanSiteTitle(decodeHTMLEntities(normalizeWhitespace($0))) }
            .flatMap { $0.isEmpty ? nil : $0 }

        let rawSummary =
            metaTags["citation_abstract"]
            ?? metaTags["og:description"]
            ?? metaTags["twitter:description"]
            ?? metaTags["description"]

        let cleanSummary = rawSummary.map { decodeHTMLEntities(normalizeWhitespace($0)) }
            .flatMap { $0.isEmpty ? nil : $0 }

        var hostLabel: String? = nil
        if let url = URL(string: target), var host = url.host?.lowercased() {
            if host.hasPrefix("www.") { host.removeFirst(4) }
            hostLabel = host
        }

        let subtitle: String? = {
            if let author = metaTags["citation_author"], !author.isEmpty {
                let cleanAuthor = decodeHTMLEntities(normalizeWhitespace(author))
                if let date = metaTags["citation_publication_date"] ?? metaTags["citation_date"], date.count >= 4 {
                    return "\(cleanAuthor) · \(date.prefix(4))"
                }
                return cleanAuthor
            }
            return hostLabel
        }()

        let meta = LinkPreviewMetadata(
            target: target,
            title: cleanTitle,
            subtitle: subtitle,
            summary: cleanSummary,
            sourceBadge: fallbackBadge
        )
        return meta.isUseful ? meta : nil
    }

    // MARK: - Local File Inspection (zero network)

    public static func inspectLocalFile(token: LinkToken) -> LinkPreviewMetadata? {
        guard let url = token.expandedURL else { return nil }
        let fm = FileManager.default
        let path = url.path
        let displayPath = abbreviateHomePath(path)

        guard fm.fileExists(atPath: path) else {
            return LinkPreviewMetadata(
                target: token.target,
                title: url.lastPathComponent,
                subtitle: "File not found · \(displayPath)",
                summary: nil,
                sourceBadge: "Missing"
            )
        }

        let attrs = try? fm.attributesOfItem(atPath: path)
        let isDir = (attrs?[.type] as? FileAttributeType) == .typeDirectory
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let modDate = attrs?[.modificationDate] as? Date

        let ext = url.pathExtension.uppercased()
        let sizeStr = isDir ? "Folder" : ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
        let dateStr: String? = modDate.map {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: $0)
        }

        let badge = isDir ? "Folder" : (ext.isEmpty ? sizeStr : "\(ext) · \(sizeStr)")
        let subtitle = [displayPath, dateStr].compactMap { $0 }.joined(separator: " · ")

        var snippet: String? = nil
        if !isDir && isPreviewableTextExtension(url.pathExtension.lowercased()) {
            snippet = readTextSnippet(from: url)
        }

        return LinkPreviewMetadata(
            target: token.target,
            title: url.lastPathComponent,
            subtitle: subtitle,
            summary: snippet,
            sourceBadge: badge
        )
    }

    private static let textExtensions: Set<String> = [
        "md", "markdown", "txt", "tex", "bib", "json", "yaml", "yml", "toml",
        "swift", "py", "rs", "c", "cc", "cpp", "h", "hpp", "v", "sv", "scala",
        "sh", "zsh", "bash", "csv", "log", "org", "rst", "ini", "cfg"
    ]

    private static func isPreviewableTextExtension(_ ext: String) -> Bool {
        textExtensions.contains(ext)
    }

    private static func readTextSnippet(from url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 2048),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }
        return lines.prefix(6).joined(separator: "\n")
    }

    private static func abbreviateHomePath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    // MARK: - HTML Extraction Helpers

    private static let metaTagRegex = try! NSRegularExpression(pattern: #"<meta\b[^>]*>"#, options: [.caseInsensitive])
    private static let attrRegex = try! NSRegularExpression(
        pattern: #"([a-zA-Z0-9_:\-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
        options: []
    )
    private static let titleTagRegex = try! NSRegularExpression(
        pattern: #"<title[^>]*>([\s\S]*?)</title>"#,
        options: [.caseInsensitive]
    )

    private static func extractMetaTags(from html: String) -> [String: String] {
        var map: [String: String] = [:]
        let ns = html as NSString
        let matches = metaTagRegex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for m in matches {
            let tagStr = ns.substring(with: m.range)
            let tagNS = tagStr as NSString
            let attrMatches = attrRegex.matches(in: tagStr, range: NSRange(location: 0, length: tagNS.length))
            var key: String?
            var content: String?
            for am in attrMatches {
                let attrName = tagNS.substring(with: am.range(at: 1)).lowercased()
                let valRange = am.range(at: 2).location != NSNotFound ? am.range(at: 2) : am.range(at: 3)
                guard valRange.location != NSNotFound else { continue }
                let val = tagNS.substring(with: valRange)
                if attrName == "property" || attrName == "name" {
                    key = val.lowercased()
                } else if attrName == "content" {
                    content = val
                }
            }
            if let k = key, let c = content, !c.isEmpty, map[k] == nil {
                map[k] = c
            }
        }
        return map
    }

    private static func extractTitleTag(from html: String) -> String? {
        let ns = html as NSString
        guard let m = titleTagRegex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return ns.substring(with: m.range(at: 1))
    }

    private static func cleanSiteTitle(_ title: String) -> String {
        var result = title.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading arXiv ID prefix like "[2612.09494] Real Title"
        if let range = result.range(of: #"^\[\d{4}\.\d{4,5}(?:v\d+)?\]\s*"#, options: .regularExpression) {
            result.removeSubrange(range)
        }
        let suffixes = [
            " | alphaXiv", " - alphaXiv", " · alphaXiv",
            " | arXiv", " - arXiv",
            " | OpenReview", " - OpenReview",
            " · GitHub", " - GitHub",
            " - Hugging Face", " | Hugging Face"
        ]
        for suffix in suffixes {
            if result.lowercased().hasSuffix(suffix.lowercased()) {
                result = String(result.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return result
    }

    private static func normalizeWhitespace(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let latexUnicodeRegex = try! NSRegularExpression(
        pattern: #"\$?\s*\\unicode\{(?:x([0-9a-fA-F]+)|(\d+))\}\s*\$?"#
    )
    private static let latexTextWrapperRegex = try! NSRegularExpression(
        pattern: #"\\(?:textbf|textit|emph|text|mathrm|texttt)\{([^{}]*)\}"#
    )

    /// Cleans common arXiv Atom XML LaTeX artifacts (e.g. `GPU$\unicode{x2013}$HBM`, `---`, `\%`, `\emph{...}`)
    /// into crisp Unicode prose suitable for preview cards.
    public static func cleanArxivText(_ text: String) -> String {
        var out = text

        // 1. Replace `$\unicode{x2013}$` / `\unicode{x2014}` / decimal `\unicode{8211}`
        let ns = out as NSString
        let unicodeMatches = latexUnicodeRegex.matches(in: out, range: NSRange(location: 0, length: ns.length))
        if !unicodeMatches.isEmpty {
            let mutable = ns.mutableCopy() as! NSMutableString
            for m in unicodeMatches.reversed() {
                let hexRange = m.range(at: 1)
                let decRange = m.range(at: 2)
                let scalarVal: UInt32?
                if hexRange.location != NSNotFound {
                    scalarVal = UInt32(ns.substring(with: hexRange), radix: 16)
                } else if decRange.location != NSNotFound {
                    scalarVal = UInt32(ns.substring(with: decRange), radix: 10)
                } else {
                    scalarVal = nil
                }
                if let v = scalarVal, let scalar = UnicodeScalar(v) {
                    mutable.replaceCharacters(in: m.range, with: String(scalar))
                }
            }
            out = mutable as String
        }

        // 2. Unwrap common inline formatting macros like `\emph{foo}`, `\textbf{bar}`, `\text{baz}`
        for _ in 0..<2 {
            let curNS = out as NSString
            let matches = latexTextWrapperRegex.matches(in: out, range: NSRange(location: 0, length: curNS.length))
            guard !matches.isEmpty else { break }
            let mutable = curNS.mutableCopy() as! NSMutableString
            for m in matches.reversed() {
                let inner = curNS.substring(with: m.range(at: 1))
                mutable.replaceCharacters(in: m.range, with: inner)
            }
            out = mutable as String
        }

        // 3. Typographic dashes, quotes, and standard LaTeX escapes
        out = out
            .replacingOccurrences(of: "---", with: "—")
            .replacingOccurrences(of: "--", with: "–")
            .replacingOccurrences(of: "``", with: "“")
            .replacingOccurrences(of: "''", with: "”")
            .replacingOccurrences(of: #"\%"#, with: "%")
            .replacingOccurrences(of: #"\&"#, with: "&")
            .replacingOccurrences(of: #"\_"#, with: "_")
            .replacingOccurrences(of: #"\$"#, with: "$")
            .replacingOccurrences(of: "\\#", with: "#")
            .replacingOccurrences(of: #"(?<=[A-Za-z\.])~(?=[0-9A-Za-z])"#, with: " ", options: .regularExpression)

        return normalizeWhitespace(out)
    }

    private static let numericEntityRegex = try! NSRegularExpression(pattern: #"&#(x[0-9a-fA-F]+|\d+);"#)

    public static func decodeHTMLEntities(_ text: String) -> String {
        var out = text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")

        let ns = out as NSString
        let matches = numericEntityRegex.matches(in: out, range: NSRange(location: 0, length: ns.length))
        if !matches.isEmpty {
            let mutable = ns.mutableCopy() as! NSMutableString
            for m in matches.reversed() {
                let body = ns.substring(with: m.range(at: 1))
                let scalarVal: UInt32?
                if body.hasPrefix("x") || body.hasPrefix("X") {
                    scalarVal = UInt32(body.dropFirst(), radix: 16)
                } else {
                    scalarVal = UInt32(body, radix: 10)
                }
                if let v = scalarVal, let scalar = UnicodeScalar(v) {
                    mutable.replaceCharacters(in: m.range, with: String(scalar))
                }
            }
            out = mutable as String
        }
        return out
    }

    // MARK: - Disk Cache (web entries only; local files are inspected fresh)

    private func ensureDiskCacheLoaded() {
        guard !didLoadDiskCache else { return }
        didLoadDiskCache = true
        guard let cacheURL,
              let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: LinkPreviewMetadata].self, from: data) else {
            return
        }
        // Retroactively clean any cached arXiv entries that contained raw LaTeX sequences
        var cleaned: [String: LinkPreviewMetadata] = [:]
        cleaned.reserveCapacity(decoded.count)
        for (key, meta) in decoded {
            if LinkParser.extractArxivID(from: key) != nil {
                cleaned[key] = LinkPreviewMetadata(
                    target: meta.target,
                    title: meta.title.map { Self.cleanArxivText($0) },
                    subtitle: meta.subtitle,
                    summary: meta.summary.map { Self.cleanArxivText($0) },
                    sourceBadge: meta.sourceBadge,
                    fetchedAt: meta.fetchedAt
                )
            } else {
                cleaned[key] = meta
            }
        }
        cache = cleaned
    }

    private func saveDiskCache() {
        guard let cacheURL else { return }
        let webOnly = cache.filter { LinkParser.isWebTarget($0.key) }
        // Cap disk cache at 400 most recently fetched entries so it stays tiny
        let trimmed: [String: LinkPreviewMetadata]
        if webOnly.count > 400 {
            let newest = webOnly.sorted { $0.value.fetchedAt > $1.value.fetchedAt }.prefix(400)
            trimmed = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        } else {
            trimmed = webOnly
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(trimmed) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }
}

private final class ArxivAtomParserDelegate: NSObject, XMLParserDelegate {
    var title: String?
    var summary: String?
    var published: String?
    var authors: [String] = []

    private var inEntry = false
    private var inAuthor = false
    private var currentElement = ""
    private var buffer = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        buffer = ""
        if elementName == "entry" {
            inEntry = true
        } else if inEntry && elementName == "author" {
            inAuthor = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inEntry {
            buffer += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard inEntry else { return }
        switch elementName {
        case "title":
            if title == nil { title = buffer }
        case "summary":
            if summary == nil { summary = buffer }
        case "published":
            if published == nil { published = buffer }
        case "name":
            if inAuthor { authors.append(buffer) }
        case "author":
            inAuthor = false
        case "entry":
            inEntry = false
            parser.abortParsing()
        default:
            break
        }
        buffer = ""
    }
}
