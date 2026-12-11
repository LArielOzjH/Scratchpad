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

public enum AccentID: String, Codable, CaseIterable, Sendable {
    case amber
    case coral
    case indigo
    case teal
    case graphite

    public static let curated: [AccentID] = [.amber, .coral, .indigo, .teal, .graphite]

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        // Legacy `cobalt` (pre-v2) was a duplicate of Indigo.
        self = AccentID(rawValue: raw) ?? (raw == "cobalt" ? .indigo : .amber)
    }

    public var displayName: String {
        switch self {
        case .amber: return "Copper"
        case .coral: return "Vermilion"
        case .indigo: return "Indigo"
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
    /// Bump when fields are added/removed so older `config.json` files get rewritten cleanly.
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var appearanceMode: AppearanceMode
    public var accent: AccentID
    public var fontStyle: FontStyle
    public var hotkeySummonPosition: SummonPosition
    public var hotkeyPreset: HotKeyPreset
    public var panelWidth: Double

    public init(
        appearanceMode: AppearanceMode = .auto,
        accent: AccentID = .amber,
        fontStyle: FontStyle = .systemSans,
        hotkeySummonPosition: SummonPosition = .menuBarAnchored,
        hotkeyPreset: HotKeyPreset = .optionQuestion,
        panelWidth: Double = 392
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.appearanceMode = appearanceMode
        self.accent = accent
        self.fontStyle = fontStyle
        self.hotkeySummonPosition = hotkeySummonPosition
        self.hotkeyPreset = hotkeyPreset
        self.panelWidth = panelWidth
    }

    /// Tolerant decoding: unknown legacy keys (`theme`, `density`, `markerStyle`, `panelOpacity`,
    /// `tagColors`, `showMenuBarCount`) are ignored; missing keys fall back to defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppConfig()
        // Files written before versioning existed are treated as schema 1.
        schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        appearanceMode = (try? c.decodeIfPresent(AppearanceMode.self, forKey: .appearanceMode)) ?? defaults.appearanceMode
        accent = (try? c.decodeIfPresent(AccentID.self, forKey: .accent)) ?? defaults.accent
        fontStyle = (try? c.decodeIfPresent(FontStyle.self, forKey: .fontStyle)) ?? defaults.fontStyle
        hotkeySummonPosition = (try? c.decodeIfPresent(SummonPosition.self, forKey: .hotkeySummonPosition)) ?? defaults.hotkeySummonPosition
        hotkeyPreset = (try? c.decodeIfPresent(HotKeyPreset.self, forKey: .hotkeyPreset)) ?? defaults.hotkeyPreset
        panelWidth = (try? c.decodeIfPresent(Double.self, forKey: .panelWidth)) ?? defaults.panelWidth
    }

    public var needsMigration: Bool { schemaVersion < Self.currentSchemaVersion }

    public func migrated() -> AppConfig {
        var copy = self
        copy.schemaVersion = Self.currentSchemaVersion
        return copy
    }
}
