import AppKit
import ScratchpadCore
import SwiftUI

/// Native macOS 15 Sequoia translucent frosted glass backdrop.
public struct VisualEffectBackground: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode

    public init(
        material: NSVisualEffectView.Material = .popover,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    ) {
        self.material = material
        self.blendingMode = blendingMode
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

/// Calibrated Linear × Things 3 Slate surface ladder for macOS 15 Sequoia (Light & Dark).
/// Light: crisp `#F5F5F7` outer frame -> pure luminous `#FFFFFF` inner card -> `#F6F6F8` hover -> `#EFEFF2` selected.
/// Dark:  deep `#121316` outer frame -> elevated `#1A1B1F` inner card -> `#222328` hover -> `#292B31` selected.
public struct ResolvedTheme {
    public let config: AppConfig
    public let colorScheme: ColorScheme

    public init(config: AppConfig, colorScheme: ColorScheme) {
        self.config = config
        self.colorScheme = colorScheme
    }

    public var isDark: Bool {
        switch config.appearanceMode {
        case .auto: return colorScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

    public var enforcedColorScheme: ColorScheme? {
        switch config.appearanceMode {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    public var visualEffectMaterial: NSVisualEffectView.Material {
        isDark ? .hudWindow : .popover
    }

    /// Outer frame surface (Things 3 / Linear `#F5F5F7` light canvas; `#121316` deep obsidian dark canvas).
    public var glassTintVeil: Color {
        isDark
            ? Color(red: 0.071, green: 0.075, blue: 0.086).opacity(0.98)
            : Color(red: 0.961, green: 0.961, blue: 0.969).opacity(0.985)
    }

    /// Top & bottom architectural chrome band fill (Scheme B — Raycast / Things 3 tonal base).
    /// Also paints the native NSPopover top arrow seamlessly via `hasFullSizeContent`.
    public var chromeBandFill: Color {
        isDark
            ? Color(red: 0.075, green: 0.078, blue: 0.090) // #131417
            : Color(red: 0.961, green: 0.963, blue: 0.971) // #F5F6F8
    }

    /// Full-width luminous main content canvas seated between the top & bottom chrome bands.
    public var contentCanvasFill: Color {
        isDark
            ? Color(red: 0.106, green: 0.110, blue: 0.125) // #1B1C20
            : Color.white                                  // #FFFFFF
    }

    /// Crisp 0.5pt architectural hairline separating top/bottom chrome bands from main content.
    public var chromeHairline: Color {
        isDark
            ? Color.white.opacity(0.082)
            : Color.black.opacity(0.072)
    }

    /// Lifted crisp surface for text inputs inside the top/bottom chrome bands.
    public var inputFieldFill: Color {
        isDark
            ? Color(red: 0.129, green: 0.133, blue: 0.153) // #212227
            : Color.white                                  // #FFFFFF
    }

    /// Pure architectural Slate surface gradient for Preferences grouped backdrop.
    public var panelFrameGradient: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [
                    Color(red: 0.075, green: 0.078, blue: 0.090), // #131417
                    Color(red: 0.067, green: 0.071, blue: 0.082)  // #111215
                ]
                : [
                    Color(red: 0.961, green: 0.963, blue: 0.971), // #F5F6F8
                    Color(red: 0.953, green: 0.955, blue: 0.963)  // #F3F4F6
                ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Unified frameless Things 3 / Linear single-canvas surface (crisp `#FFFFFF` light,
    /// elevated `#18191D` graphite dark) bleeding cleanly into native NSPopover body & arrow.
    public var unifiedCanvasGradient: LinearGradient {
        LinearGradient(
            colors: isDark
                ? [
                    Color(red: 0.098, green: 0.102, blue: 0.118), // #191A1E
                    Color(red: 0.082, green: 0.086, blue: 0.100)  // #15161A
                ]
                : [
                    Color.white,                                   // #FFFFFF
                    Color(red: 0.992, green: 0.992, blue: 0.996)  // #FDFDFE
                ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Subtle inner top specular highlight giving macOS Control Center / Linear physical edge crispness.
    public var panelTopHighlight: Color {
        isDark ? Color.white.opacity(0.10) : Color.white.opacity(0.85)
    }

    /// Tight contact shadow defining the card silhouette against bright or dark wallpapers.
    public var panelContactShadow: Color {
        isDark ? Color.black.opacity(0.42) : Color.black.opacity(0.085)
    }

    /// Soft ambient macOS daylight / obsidian elevation shadow scaling in lockstep at 120fps.
    public var panelAmbientShadow: Color {
        isDark ? Color.black.opacity(0.54) : Color.black.opacity(0.155)
    }

    /// Lifted card fill for Preferences grouped cards (pure crisp `#FFFFFF` light / `#1B1C20` dark).
    public var contentSheetFill: Color {
        isDark
            ? Color(red: 0.106, green: 0.110, blue: 0.125) // #1B1C20
            : Color.white
    }

    /// Crisp 0.5pt architectural border separating inner card from outer frame (Linear `#E6E6EA` light / `white @ 9%` dark).
    public var contentSheetRim: LinearGradient {
        LinearGradient(
            colors: [
                isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.065),
                isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.085)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Tight, subtle macOS daylight micro-shadow under the inner card.
    public var contentSheetShadow: Color {
        isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.04)
    }

    /// Outer window hairline rim.
    public var glassRimGradient: LinearGradient {
        LinearGradient(
            colors: [
                isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.08),
                isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.13)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - Ink & Interactive Ladder

    public var primaryText: Color {
        isDark
            ? Color(red: 0.925, green: 0.933, blue: 0.949) // #ECEEF2
            : Color(red: 0.086, green: 0.090, blue: 0.102) // #16171A
    }

    public var secondaryText: Color {
        isDark
            ? Color(red: 0.565, green: 0.584, blue: 0.624) // #90959F
            : Color(red: 0.412, green: 0.427, blue: 0.459) // #696D75
    }

    public var mutedText: Color {
        isDark
            ? Color(red: 0.412, green: 0.431, blue: 0.471) // #696E78
            : Color(red: 0.557, green: 0.573, blue: 0.608) // #8E929B
    }

    public var faintGlyph: Color {
        isDark ? Color.white.opacity(0.32) : Color.black.opacity(0.30)
    }

    /// Refined checkbox circle stroke (lighter slate-grey so typography stays primary hero, like Things 3 & Linear).
    public var checkboxStroke: Color {
        isDark
            ? Color.white.opacity(0.34)
            : Color(red: 0.620, green: 0.635, blue: 0.675) // #9EA2AC
    }

    /// Whisper-soft mouse hover surface (`#F5F6F8` on `#FFFFFF` light / subtle lift on dark).
    public var rowHoverFill: Color {
        isDark
            ? Color.white.opacity(0.045)
            : Color(red: 0.961, green: 0.965, blue: 0.973) // #F5F6F8
    }

    /// Ultra-light accent-tinted Vim cursor / selected row wash — independently calibrated per accent
    /// across Light & Dark so selection reads effortlessly without overpowering typography.
    public var rowSelectedFill: Color {
        switch config.accent {
        case .amber:
            return horizonGold.opacity(isDark ? 0.15 : 0.105)
        case .coral:
            return horizonGold.opacity(isDark ? 0.145 : 0.088)
        case .indigo:
            return horizonGold.opacity(isDark ? 0.16 : 0.095)
        case .teal:
            return horizonGold.opacity(isDark ? 0.155 : 0.095)
        case .graphite:
            return isDark
                ? Color.white.opacity(0.085)
                : Color(red: 0.933, green: 0.937, blue: 0.949) // #EEEFF2
        }
    }

    public var elevatedSurface: Color {
        isDark
            ? Color.white.opacity(0.068)
            : Color.black.opacity(0.046)
    }

    public var hairlineBorder: Color {
        isDark
            ? Color.white.opacity(0.11)
            : Color.black.opacity(0.09)
    }

    public var divider: Color {
        isDark
            ? Color.white.opacity(0.08)
            : Color.black.opacity(0.07)
    }

    /// Restrained single semantic accent (< 2% screen area: active tab hairline, write-mode focus,
    /// prefetch dot, pin, progress bar, and subtle link glyph). Independently calibrated for Light & Dark.
    public var horizonGold: Color {
        Self.accentSwatch(config.accent, isDark: isDark)
    }

    public static func accentSwatch(_ accent: AccentID, isDark: Bool) -> Color {
        switch accent {
        case .amber:
            // Silicon Copper / Warm Amber (matches the curved Horizon arc in AppIcon)
            return isDark
                ? Color(red: 0.851, green: 0.655, blue: 0.369) // #D9A75E
                : Color(red: 0.714, green: 0.482, blue: 0.180) // #B67B2E
        case .coral:
            // Braun Signal Vermilion (Dieter Rams / ET66 industrial spark)
            return isDark
                ? Color(red: 0.890, green: 0.408, blue: 0.275) // #E36846
                : Color(red: 0.800, green: 0.294, blue: 0.149) // #CC4B26
        case .indigo:
            // Quiet Indigo (Linear / Things 3 rational slate blue)
            return isDark
                ? Color(red: 0.435, green: 0.569, blue: 0.910) // #6F91E8
                : Color(red: 0.243, green: 0.388, blue: 0.722) // #3E63B8
        case .teal:
            // Oxide Pine (quiet laboratory / fountain-pen ink green)
            return isDark
                ? Color(red: 0.322, green: 0.682, blue: 0.545) // #52AE8B
                : Color(red: 0.180, green: 0.478, blue: 0.365) // #2E7A5D
        case .graphite:
            // Pure achromatic Slate
            return isDark
                ? Color(red: 0.840, green: 0.850, blue: 0.890)
                : Color(red: 0.180, green: 0.190, blue: 0.220)
        }
    }

    // MARK: - Curated Typography (SF Pro & Avenir)

    public func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch config.fontStyle {
        case .systemSans:
            return .system(size: size, weight: weight, design: .default)
        case .avenir:
            switch weight {
            case .medium, .semibold, .bold:
                return .custom("Avenir-Medium", size: size)
            default:
                return .custom("Avenir-Book", size: size)
            }
        }
    }

    public var titleFont: Font {
        font(size: 13, weight: .regular)
    }

    public var titleBoldFont: Font {
        font(size: 14.5, weight: .medium)
    }

    public var noteFont: Font {
        font(size: 12, weight: .regular)
    }

    public var rowVerticalPadding: CGFloat { 6.5 }

    // MARK: - AppKit Font & Color Bridges (for deterministic AutoFocusTextField)

    public func nsFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        switch config.fontStyle {
        case .systemSans:
            return NSFont.systemFont(ofSize: size, weight: weight)
        case .avenir:
            let name = (weight.rawValue >= NSFont.Weight.medium.rawValue) ? "Avenir-Medium" : "Avenir-Book"
            return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
        }
    }

    public var nsPrimaryText: NSColor {
        isDark
            ? NSColor(srgbRed: 0.925, green: 0.933, blue: 0.949, alpha: 1.0)
            : NSColor(srgbRed: 0.086, green: 0.090, blue: 0.102, alpha: 1.0)
    }

    public var nsMutedText: NSColor {
        isDark
            ? NSColor(srgbRed: 0.412, green: 0.431, blue: 0.471, alpha: 1.0)
            : NSColor(srgbRed: 0.557, green: 0.573, blue: 0.608, alpha: 1.0)
    }
}
