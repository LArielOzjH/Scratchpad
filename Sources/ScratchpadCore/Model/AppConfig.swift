import Foundation

public enum AppearanceMode: String, Codable, CaseIterable, Sendable {
    case auto
    case light
    case dark

    public var displayName: String {
        switch self {
        case .auto: return "Auto"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum ThemeID: String, Codable, CaseIterable, Sendable {
    case frostedNative
    case warmPaper
    case siliconDark
    case nordFrost
    case monochromeInk

    public var displayName: String {
        switch self {
        case .frostedNative: return "Frosted Native"
        case .warmPaper: return "Warm Paper"
        case .siliconDark: return "Silicon Dark"
        case .nordFrost: return "Nord Frost"
        case .monochromeInk: return "Monochrome Ink"
        }
    }

    public var subtitle: String {
        switch self {
        case .frostedNative: return "macOS vibrancy, adapts to Light/Dark"
        case .warmPaper: return "Editorial cream notepad & ink"
        case .siliconDark: return "Obsidian dark with crisp hairlines"
        case .nordFrost: return "Calm slate blue developer theme"
        case .monochromeInk: return "High-contrast Swiss minimal"
        }
    }
}

public enum AccentID: String, Codable, CaseIterable, Sendable {
    case amber
    case coral
    case indigo
    case teal
    case graphite
    case cobalt

    public static let curated: [AccentID] = [.amber, .coral, .indigo, .teal, .graphite]

    public var displayName: String {
        switch self {
        case .amber: return "Copper"
        case .coral: return "Vermilion"
        case .indigo, .cobalt: return "Indigo"
        case .teal: return "Pine"
        case .graphite: return "Slate"
        }
    }
}

public enum FontStyle: String, Codable, CaseIterable, Sendable {
    case systemSans
    case avenir

    public var displayName: String {
        switch self {
        case .systemSans: return "SF Pro"
        case .avenir: return "Avenir"
        }
    }

    public var next: FontStyle {
        switch self {
        case .systemSans: return .avenir
        case .avenir: return .systemSans
        }
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if raw == "avenir" || raw == "avenirNext" {
            self = .avenir
        } else {
            self = .systemSans
        }
    }
}

public enum Density: String, Codable, CaseIterable, Sendable {
    case compact
    case comfortable

    public var displayName: String {
        rawValue.capitalized
    }
}

public enum MarkerStyle: String, Codable, CaseIterable, Sendable {
    case leftBar
    case dot

    public var displayName: String {
        switch self {
        case .leftBar: return "Left Bar"
        case .dot: return "Color Dot"
        }
    }
}

public enum SummonPosition: String, Codable, CaseIterable, Sendable {
    case hudUpperCenter
    case menuBarAnchored

    public var displayName: String {
        switch self {
        case .hudUpperCenter: return "Center"
        case .menuBarAnchored: return "Menu Bar"
        }
    }
}

public enum HotKeyPreset: String, Codable, CaseIterable, Sendable {
    case optionQuestion
    case optionSpace
    case controlShiftX
    case controlShiftS
    case optionShiftSpace

    public var displayName: String {
        switch self {
        case .optionQuestion: return "⌥ ?"
        case .optionSpace: return "⌥ Space"
        case .controlShiftX: return "⌃ ⇧ X"
        case .controlShiftS: return "⌃ ⇧ S"
        case .optionShiftSpace: return "⌥ ⇧ Space"
        }
    }

    /// Carbon (keyCode, modifiers) bindings registered for this preset.
    /// For `⌥ ?`, registers both `⌥ /` and `⌥ ⇧ /` so either press summons Scratchpad seamlessly.
    public var carbonBindings: [(keyCode: UInt32, modifiers: UInt32)] {
        switch self {
        case .optionQuestion:
            // kVK_ANSI_Slash = 44; optionKey = 2048; shiftKey = 512
            return [(44, 2048), (44, 2048 | 512)]
        case .optionSpace:
            return [(49, 2048)]
        case .controlShiftX:
            return [(7, 4096 | 512)]
        case .controlShiftS:
            return [(1, 4096 | 512)]
        case .optionShiftSpace:
            return [(49, 2048 | 512)]
        }
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var appearanceMode: AppearanceMode
    public var theme: ThemeID
    public var accent: AccentID
    public var fontStyle: FontStyle
    public var density: Density
    public var markerStyle: MarkerStyle
    public var showMenuBarCount: Bool
    public var hotkeySummonPosition: SummonPosition
    public var hotkeyPreset: HotKeyPreset
    public var panelWidth: Double
    public var panelOpacity: Double
    public var tagColors: [String: MarkerColor]

    public init(
        appearanceMode: AppearanceMode = .auto,
        theme: ThemeID = .frostedNative,
        accent: AccentID = .amber,
        fontStyle: FontStyle = .systemSans,
        density: Density = .comfortable,
        markerStyle: MarkerStyle = .dot,
        showMenuBarCount: Bool = false,
        hotkeySummonPosition: SummonPosition = .hudUpperCenter,
        hotkeyPreset: HotKeyPreset = .optionQuestion,
        panelWidth: Double = 392,
        panelOpacity: Double = 0.96,
        tagColors: [String: MarkerColor] = [:]
    ) {
        self.appearanceMode = appearanceMode
        self.theme = theme
        self.accent = accent
        self.fontStyle = fontStyle
        self.density = density
        self.markerStyle = markerStyle
        self.showMenuBarCount = showMenuBarCount
        self.hotkeySummonPosition = hotkeySummonPosition
        self.hotkeyPreset = hotkeyPreset
        self.panelWidth = panelWidth
        self.panelOpacity = panelOpacity
        self.tagColors = tagColors
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appearanceMode = try c.decodeIfPresent(AppearanceMode.self, forKey: .appearanceMode) ?? .auto
        theme = try c.decodeIfPresent(ThemeID.self, forKey: .theme) ?? .frostedNative
        accent = try c.decodeIfPresent(AccentID.self, forKey: .accent) ?? .amber
        fontStyle = try c.decodeIfPresent(FontStyle.self, forKey: .fontStyle) ?? .systemSans
        density = try c.decodeIfPresent(Density.self, forKey: .density) ?? .comfortable
        markerStyle = try c.decodeIfPresent(MarkerStyle.self, forKey: .markerStyle) ?? .dot
        showMenuBarCount = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarCount) ?? false
        hotkeySummonPosition = try c.decodeIfPresent(SummonPosition.self, forKey: .hotkeySummonPosition) ?? .hudUpperCenter
        hotkeyPreset = try c.decodeIfPresent(HotKeyPreset.self, forKey: .hotkeyPreset) ?? .optionQuestion
        panelWidth = try c.decodeIfPresent(Double.self, forKey: .panelWidth) ?? 316
        panelOpacity = try c.decodeIfPresent(Double.self, forKey: .panelOpacity) ?? 0.96
        tagColors = try c.decodeIfPresent([String: MarkerColor].self, forKey: .tagColors) ?? [:]
    }

    public func color(forTag tag: String) -> MarkerColor {
        let key = tag.lowercased()
        if let mapped = tagColors[key] {
            return mapped
        }
        // Deterministic pleasant color for unmapped tags
        let all = MarkerColor.allCases
        var hash = 5381
        for byte in key.utf8 {
            hash = ((hash << 5) &+ hash) &+ Int(byte)
        }
        return all[abs(hash) % all.count]
    }
}
