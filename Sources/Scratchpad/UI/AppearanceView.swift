import ScratchpadCore
import SwiftUI

/// Refined macOS 15 Inset-Grouped Preferences (`⌘,`):
/// Two crisp lifted cards matching the main Scratchpad sheet, with clean Label-Left / Control-Right rows,
/// tactile sliding segmented controls, and a native dropdown picker for Global Hotkey.
public struct AppearanceView: View {
    @Bindable public var store: ScratchpadStore
    public let theme: ResolvedTheme

    /// Read from the system each time Preferences opens (it can be changed in System Settings too).
    @State private var loginState: LoginItem.State = LoginItem.state

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Matching 36pt top bar on the outer frame
            HStack {
                Text("Preferences")
                    .font(theme.font(size: 12, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Button {
                    store.mode = .normal
                } label: {
                    Text("Esc")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 5.5)
                        .frame(minWidth: 19, minHeight: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .fill(theme.inputFieldFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .strokeBorder(theme.hairlineBorder, lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .frame(height: 40)

            VStack(spacing: 10) {
                // Card 1: Visual & Window
                groupedCard {
                    formRow("Appearance") {
                        SegmentedControlPill(
                            options: AppearanceMode.allCases.map { ($0, $0.displayName) },
                            selection: store.config.appearanceMode,
                            theme: theme
                        ) { val in
                            store.updateConfig { $0.appearanceMode = val }
                        }
                    }

                    rowDivider

                    formRow("Accent") {
                        AccentSwatchPicker(
                            selection: store.config.accent,
                            theme: theme
                        ) { val in
                            store.updateConfig { $0.accent = val }
                        }
                    }

                    rowDivider

                    formRow("Typeface") {
                        SegmentedControlPill(
                            options: FontStyle.allCases.map { ($0, $0.displayName) },
                            selection: store.config.fontStyle,
                            theme: theme
                        ) { val in
                            store.updateConfig { $0.fontStyle = val }
                        }
                    }

                    rowDivider

                    formRow("Width") {
                        SegmentedControlPill(
                            options: [
                                (340.0, "S"),
                                (392.0, "M"),
                                (452.0, "L")
                            ],
                            selection: normalizedWidth(store.config.panelWidth),
                            theme: theme
                        ) { val in
                            store.updateConfig { $0.panelWidth = val }
                        }
                    }
                }

                // Card 2: Summon & Storage
                groupedCard {
                    formRow("Hotkey") {
                        Menu {
                            ForEach(HotKeyPreset.allCases, id: \.self) { preset in
                                Button {
                                    store.updateConfig { $0.hotkeyPreset = preset }
                                } label: {
                                    if store.config.hotkeyPreset == preset {
                                        Label(preset.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(preset.displayName)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(store.config.hotkeyPreset.displayName)
                                    .font(theme.font(size: 11, weight: .medium))
                                    .foregroundStyle(theme.primaryText)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(theme.mutedText)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .fill(theme.elevatedSurface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .strokeBorder(theme.hairlineBorder, lineWidth: 0.6)
                            )
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }

                    rowDivider

                    formRow("Opens At") {
                        SegmentedControlPill(
                            options: SummonPosition.allCases.map { ($0, $0.displayName) },
                            selection: store.config.hotkeySummonPosition,
                            theme: theme
                        ) { val in
                            store.updateConfig { $0.hotkeySummonPosition = val }
                        }
                    }

                    rowDivider

                    formRow("Launch at Login") {
                        if loginState == .requiresApproval {
                            Button {
                                LoginItem.openSystemSettings()
                            } label: {
                                HStack(spacing: 3.5) {
                                    Text("Allow in Settings")
                                        .font(theme.font(size: 11))
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9, weight: .medium))
                                }
                                .foregroundStyle(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                        } else {
                            MiniSwitch(isOn: loginState == .enabled, theme: theme) { on in
                                loginState = LoginItem.setEnabled(on)
                            }
                        }
                    }

                    rowDivider

                    formRow("Data") {
                        RevealFolderButton(theme: theme) {
                            store.onOpenDataFolder?()
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)

            Spacer(minLength: 0)
        }
        .onAppear { loginState = LoginItem.state }
    }

    private func normalizedWidth(_ w: Double) -> Double {
        if w < 366 { return 340 }
        if w > 422 { return 452 }
        return 392
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(theme.contentSheetFill)
                .shadow(color: theme.contentSheetShadow, radius: 2.5, x: 0, y: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .strokeBorder(theme.contentSheetRim, lineWidth: 0.55)
        )
    }

    private func formRow<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(theme.font(size: 12))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
            Spacer(minLength: 6)
            control()
        }
        .padding(.horizontal, 14)
        .frame(height: 41)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(theme.divider)
            .frame(height: 0.5)
            .padding(.leading, 14)
    }
}

/// Tactile macOS-style segmented track with smooth sliding elevated thumb.
private struct SegmentedControlPill<Value: Hashable>: View {
    let options: [(Value, String)]
    let selection: Value
    let theme: ResolvedTheme
    let onSelect: (Value) -> Void

    @Namespace private var thumbNamespace
    @State private var hoveredValue: Value?

    var body: some View {
        HStack(spacing: 1) {
            ForEach(options, id: \.0) { value, title in
                let isSelected = selection == value
                let isHovered = hoveredValue == value
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        onSelect(value)
                    }
                } label: {
                    Text(title)
                        .font(theme.font(size: 10.5, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? theme.primaryText : (isHovered ? theme.primaryText.opacity(0.8) : theme.secondaryText))
                        .padding(.horizontal, 7.5)
                        .frame(height: 20)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(theme.isDark ? Color.white.opacity(0.13) : Color.white)
                                    .shadow(
                                        color: Color.black.opacity(theme.isDark ? 0.25 : 0.08),
                                        radius: 1.5,
                                        x: 0,
                                        y: 0.5
                                    )
                                    .matchedGeometryEffect(id: "seg-thumb", in: thumbNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hoveredValue = value } else if hoveredValue == value { hoveredValue = nil }
                }
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(theme.isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.055))
        )
    }
}

/// Restrained 5-dot micro-swatch picker (`Copper`, `Vermilion`, `Indigo`, `Pine`, `Slate`).
private struct AccentSwatchPicker: View {
    let selection: AccentID
    let theme: ResolvedTheme
    let onSelect: (AccentID) -> Void

    @State private var hovered: AccentID?

    var body: some View {
        HStack(spacing: 8) {
            ForEach(AccentID.curated, id: \.self) { accent in
                let isSelected = selection == accent
                let isHovered = hovered == accent
                let swatch = ResolvedTheme.accentSwatch(accent, isDark: theme.isDark)

                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        onSelect(accent)
                    }
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(
                                isSelected ? swatch.opacity(0.85) : (isHovered ? theme.hairlineBorder : .clear),
                                lineWidth: 1.25
                            )
                            .frame(width: 17, height: 17)

                        Circle()
                            .fill(swatch)
                            .frame(width: 11, height: 11)
                    }
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hovered = accent } else if hovered == accent { hovered = nil }
                }
                .help(accent.displayName)
            }
        }
    }
}

/// Compact boolean switch sized to sit beside the segmented pills (track uses the same
/// neutral fill; the on-state is one of the few sanctioned places for the accent).
private struct MiniSwitch: View {
    let isOn: Bool
    let theme: ResolvedTheme
    let onChange: (Bool) -> Void

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) { onChange(!isOn) }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn
                          ? theme.horizonGold
                          : (theme.isDark ? Color.black.opacity(0.28) : Color.black.opacity(0.09)))
                    .frame(width: 28, height: 16)
                Circle()
                    .fill(theme.isDark && !isOn ? Color.white.opacity(0.78) : Color.white)
                    .shadow(color: Color.black.opacity(theme.isDark ? 0.3 : 0.14), radius: 1.2, x: 0, y: 0.5)
                    .frame(width: 12, height: 12)
                    .padding(.horizontal, 2)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Launch at Login")
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

private struct RevealFolderButton: View {
    let theme: ResolvedTheme
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Text("~/.scratchpad")
                    .font(theme.font(size: 11))
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .medium))
            }
            .foregroundStyle(isHovered ? theme.primaryText : theme.secondaryText)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(isHovered ? theme.rowHoverFill : .clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
