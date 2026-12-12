import Foundation

public enum Horizon: String, Codable, CaseIterable, Sendable {
    case today
    case longTerm

    public var label: String {
        switch self {
        case .today: return "Present"
        case .longTerm: return "Horizon"
        }
    }

    public var cacheBadge: String {
        switch self {
        case .today: return "L1"
        case .longTerm: return "L2"
        }
    }
}

public enum Priority: Int, Codable, Comparable, CaseIterable, Sendable {
    case none = 0
    case p1 = 1
    case p2 = 2
    case p3 = 3

    public static func < (lhs: Priority, rhs: Priority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var token: String? {
        switch self {
        case .none: return nil
        case .p1: return "!1"
        case .p2: return "!2"
        case .p3: return "!3"
        }
    }

    public var label: String? {
        switch self {
        case .none: return nil
        case .p1: return "P1"
        case .p2: return "P2"
        case .p3: return "P3"
        }
    }

    public var next: Priority {
        switch self {
        case .none: return .p1
        case .p1: return .p2
        case .p2: return .p3
        case .p3: return .none
        }
    }
}

public enum MarkerColor: String, Codable, CaseIterable, Sendable {
    case cobalt
    case indigo
    case teal
    case amber
    case coral
    case sage

    public var displayName: String {
        rawValue.capitalized
    }

    public static func next(after current: MarkerColor?) -> MarkerColor? {
        guard let current else { return allCases.first }
        guard let idx = allCases.firstIndex(of: current) else { return nil }
        let nextIdx = idx + 1
        return nextIdx < allCases.count ? allCases[nextIdx] : nil
    }
}

public enum LinkKind: String, Codable, Sendable {
    case web
    case file
}

public struct LinkToken: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let rawText: String
    public let label: String
    public let target: String
    public let kind: LinkKind

    public init(rawText: String, label: String, target: String, kind: LinkKind) {
        self.id = "\(kind.rawValue)::\(target)::\(label)"
        self.rawText = rawText
        self.label = label
        self.target = target
        self.kind = kind
    }

    public var expandedURL: URL? {
        switch kind {
        case .web:
            return URL(string: target)
        case .file:
            if target.hasPrefix("file://") {
                return URL(string: target)
            }
            let unescaped = target
                .trimmingCharacters(in: CharacterSet(charactersIn: "<>'\""))
                .replacingOccurrences(of: "\\ ", with: " ")
            let expanded = (unescaped as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded)
        }
    }
}

public struct ParsedTaskText: Equatable, Sendable {
    public let displayTitle: String
    public let tags: [String]
    public let priority: Priority
    public let isPrefetchedToday: Bool
    public let markerColor: MarkerColor?
    public let links: [LinkToken]
    /// True when the raw task text contained only link(s) and no custom title prose.
    public let isBareLinkOnly: Bool

    public init(
        displayTitle: String,
        tags: [String],
        priority: Priority,
        isPrefetchedToday: Bool,
        markerColor: MarkerColor?,
        links: [LinkToken],
        isBareLinkOnly: Bool = false
    ) {
        self.displayTitle = displayTitle
        self.tags = tags
        self.priority = priority
        self.isPrefetchedToday = isPrefetchedToday
        self.markerColor = markerColor
        self.links = links
        self.isBareLinkOnly = isBareLinkOnly
    }
}

public struct SubTodo: Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var rawText: String
    public var isDone: Bool

    public init(id: UUID = UUID(), rawText: String, isDone: Bool = false) {
        self.id = id
        self.rawText = rawText
        self.isDone = isDone
    }

    public var parsed: ParsedTaskText {
        TaskTextParser.parse(rawText)
    }

    public var displayTitle: String { parsed.displayTitle }
    public var tags: [String] { parsed.tags }
    public var priority: Priority { parsed.priority }
    public var isPrefetchedToday: Bool { parsed.isPrefetchedToday }
    public var markerColor: MarkerColor? { parsed.markerColor }
    public var links: [LinkToken] { parsed.links }
}

public struct TodoItem: Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var rawText: String
    public var isDone: Bool
    public var notes: [String]
    public var subTodos: [SubTodo]

    public init(
        id: UUID = UUID(),
        rawText: String,
        isDone: Bool = false,
        notes: [String] = [],
        subTodos: [SubTodo] = []
    ) {
        self.id = id
        self.rawText = rawText
        self.isDone = isDone
        self.notes = notes
        self.subTodos = subTodos
    }

    public var parsed: ParsedTaskText {
        TaskTextParser.parse(rawText)
    }

    public var displayTitle: String { parsed.displayTitle }
    public var tags: [String] { parsed.tags }
    public var priority: Priority { parsed.priority }
    public var isPrefetchedToday: Bool { parsed.isPrefetchedToday }
    public var markerColor: MarkerColor? { parsed.markerColor }
    public var titleLinks: [LinkToken] { parsed.links }

    public var noteLinks: [LinkToken] {
        notes.flatMap { LinkParser.extractLinks(from: $0) }
    }

    /// All links accessible via `gx` from this task (title links first, then note links, deduplicated).
    public var allLinks: [LinkToken] {
        var seen = Set<String>()
        var result: [LinkToken] = []
        for link in titleLinks + noteLinks {
            if seen.insert(link.target).inserted {
                result.append(link)
            }
        }
        return result
    }

    /// All links across title, notes, and sub-tasks (deduplicated, preserving visual order).
    public var allLinksIncludingSubTodos: [LinkToken] {
        var seen = Set<String>()
        var result: [LinkToken] = []
        for link in titleLinks + noteLinks + subTodos.flatMap(\.links) {
            if seen.insert(link.target).inserted {
                result.append(link)
            }
        }
        return result
    }

    public var completedSubCount: Int {
        subTodos.filter(\.isDone).count
    }

    public var totalSubCount: Int {
        subTodos.count
    }

    public var subProgressRatio: Double {
        guard !subTodos.isEmpty else { return isDone ? 1.0 : 0.0 }
        return Double(completedSubCount) / Double(subTodos.count)
    }

    public var hasDetails: Bool {
        !subTodos.isEmpty || !notes.isEmpty
    }

    public var noteBody: String {
        notes.joined(separator: "\n")
    }

    /// True when this Horizon item itself or any active sub-task inside it is prefetched into Present (L1).
    public var hasPrefetchedPresence: Bool {
        (isPrefetchedToday && !isDone) || subTodos.contains { $0.isPrefetchedToday && !$0.isDone }
    }
}
