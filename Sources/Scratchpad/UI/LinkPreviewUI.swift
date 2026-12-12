import AppKit
import Observation
import QuickLookThumbnailing
import ScratchpadCore
import SwiftUI

/// Coordinates debounced hover preview and native macOS QuickLook file thumbnails
/// with zero row-tracking overhead or scroll jitter.
@MainActor
@Observable
public final class LinkHoverCoordinator {
    public var hoveredLink: LinkToken? = nil
    public var thumbnails: [String: NSImage] = [:]

    @ObservationIgnored public weak var store: ScratchpadStore?
    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var closeTask: Task<Void, Never>?
    @ObservationIgnored private var thumbnailInFlight: Set<String> = []

    public init(store: ScratchpadStore? = nil) {
        self.store = store
    }

    public func handleHover(_ isHovering: Bool, token: LinkToken) {
        if isHovering {
            closeTask?.cancel()
            closeTask = nil
            openTask?.cancel()

            // Warm metadata & thumbnail immediately on enter
            store?.ensureMetadataLoaded(for: token)
            if token.kind == .file {
                ensureThumbnail(for: token)
            }

            if hoveredLink?.target == token.target {
                return
            }

            // Gentle dwell on cold open so brushing past links never flashes the side card;
            // snappy switch once the side inspector is already open.
            let delayMs: UInt64 = hoveredLink == nil ? 240 : 35
            openTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled, let self else { return }
                self.hoveredLink = token
            }
        } else {
            openTask?.cancel()
            openTask = nil
            closeTask?.cancel()
            closeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled, let self else { return }
                if self.hoveredLink?.target == token.target {
                    self.hoveredLink = nil
                }
            }
        }
    }

    public func clearHover() {
        openTask?.cancel()
        openTask = nil
        closeTask?.cancel()
        closeTask = nil
        hoveredLink = nil
    }

    public func ensureThumbnail(for token: LinkToken) {
        guard token.kind == .file,
              thumbnails[token.target] == nil,
              !thumbnailInFlight.contains(token.target),
              let url = token.expandedURL,
              FileManager.default.fileExists(atPath: url.path) else {
            return
        }

        // Plain text/code files render a sharper text excerpt rather than a tiny page thumbnail
        let textExts: Set<String> = [
            "md", "markdown", "txt", "tex", "bib", "json", "yaml", "yml", "toml",
            "swift", "py", "rs", "c", "cc", "cpp", "h", "hpp", "v", "sv", "sh", "zsh", "csv", "log"
        ]
        if textExts.contains(url.pathExtension.lowercased()) {
            return
        }

        thumbnailInFlight.insert(token.target)
        let targetKey = token.target
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 280, height: 220),
            scale: NSScreen.main?.backingScaleFactor ?? 2.0,
            representationTypes: .thumbnail
        )

        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            let image = rep?.nsImage
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.thumbnailInFlight.remove(targetKey)
                if let image {
                    self.thumbnails[targetKey] = image
                }
            }
        }
    }
}

/// Architectural Scheme B twin companion inspector card (`280pt` wide):
/// - Exact `39pt` top tonal header band + `0.5pt` hairline matching Scratchpad's own top bar sightline
/// - Persistent chrome frame with 100ms in-place content cross-dissolve on `j`/`k` (zero chrome flicker)
/// - Generous luminous reading canvas, zero footer bloat, mathematically bounded heights so text never clips
public struct LinkPreviewCardView: View {
    public let token: LinkToken
    public let metadata: LinkPreviewMetadata?
    public let thumbnail: NSImage?
    public let isLoading: Bool
    public let isKeyboardMode: Bool
    public let siblingIndex: Int
    public let siblingCount: Int
    public let theme: ResolvedTheme

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. Twin Scheme B top tonal chrome band (exact 39pt height aligned with Scratchpad's header)
            ZStack(alignment: .leading) {
                HStack(spacing: 6) {
                    Image(systemName: token.kind == .file ? "doc.text" : "arrow.up.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(theme.horizonGold)

                    Text(headerBadge)
                        .font(theme.font(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 8)

                    if isLoading {
                        Text("Fetching…")
                            .font(theme.font(size: 10))
                            .foregroundStyle(theme.mutedText)
                    } else if isKeyboardMode && siblingCount > 1 {
                        Text("\(siblingIndex + 1) / \(siblingCount)")
                            .font(theme.font(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.secondaryText)
                    } else if let year = extractedYear {
                        Text(year)
                            .font(theme.font(size: 10).monospacedDigit())
                            .foregroundStyle(theme.mutedText)
                    }
                }
                .id(token.target)
                .transition(.opacity)
            }
            .animation(.easeOut(duration: 0.10), value: token.target)
            .padding(.horizontal, 14)
            .frame(height: 39)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.chromeBandFill)

            // Crisp architectural 0.5pt hairline matching Scratchpad's header divider pixel-for-pixel
            Rectangle()
                .fill(theme.chromeHairline)
                .frame(height: 0.5)

            // 2. Pure luminous reading / document canvas (ZStack ensures pure in-place crossfade, zero vertical jump)
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 9) {
                    if let thumbnail {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                .fill(theme.chromeBandFill)
                            Image(nsImage: thumbnail)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: 224, maxHeight: 134)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(theme.hairlineBorder, lineWidth: 0.5)
                                )
                                .shadow(
                                    color: Color.black.opacity(theme.isDark ? 0.34 : 0.10),
                                    radius: 4,
                                    x: 0,
                                    y: 2
                                )
                                .padding(.vertical, 6)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 148)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(resolvedTitle)
                            .font(theme.font(size: 12.5, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(thumbnail != nil ? 2 : 3)
                            .lineSpacing(1.6)
                            .fixedSize(horizontal: false, vertical: true)

                        if let cleanSub = displaySubtitle {
                            Text(cleanSub)
                                .font(theme.font(size: 10.5))
                                .foregroundStyle(theme.mutedText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else if metadata?.summary == nil && thumbnail == nil {
                            Text(abbreviatedTarget)
                                .font(theme.font(size: 10.5))
                                .foregroundStyle(theme.mutedText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    if let summary = metadata?.summary, !summary.isEmpty {
                        if token.kind == .file {
                            Text(summary)
                                .font(theme.font(size: 10))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(7)
                                .lineSpacing(1.8)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(theme.chromeBandFill)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(theme.chromeHairline, lineWidth: 0.5)
                                )
                        } else {
                            Text(summary)
                                .font(theme.font(size: 11))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(7)
                                .lineSpacing(2.2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .id(token.target)
                .transition(.opacity)
            }
            .animation(.easeOut(duration: 0.10), value: token.target)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.contentCanvasFill)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
    }

    private var headerBadge: String {
        if let badge = metadata?.sourceBadge, !badge.isEmpty {
            return badge
        }
        return token.label
    }

    private var resolvedTitle: String {
        if let t = metadata?.title, !t.isEmpty {
            return t
        }
        return token.label
    }

    private var extractedYear: String? {
        guard token.kind == .web, let sub = metadata?.subtitle else { return nil }
        let parts = sub.components(separatedBy: " · ")
        if let last = parts.last, last.count == 4, last.allSatisfy(\.isNumber) {
            return last
        }
        return nil
    }

    private var displaySubtitle: String? {
        guard let sub = metadata?.subtitle, !sub.isEmpty else {
            return nil
        }
        // If year is already lifted into the top-right header badge, trim redundant trailing " · YYYY"
        if let year = extractedYear, sub.hasSuffix(" · \(year)") {
            let trimmed = String(sub.dropLast(year.count + 3)).trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : trimmed
        }
        return sub
    }

    private var abbreviatedTarget: String {
        if token.kind == .file {
            return token.target
        }
        return token.target
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
    }
}

/// Multi-link `gx` / `gf` numbered picker (`1`–`9` direct jump, `j`/`k`, `p` live preview, `Esc` cancel).
public struct LinkPickerView: View {
    @Bindable public var store: ScratchpadStore
    public let theme: ResolvedTheme
    @Environment(LinkHoverCoordinator.self) private var hoverCoordinator: LinkHoverCoordinator?

    @State private var hoveredIndex: Int? = nil

    public var body: some View {
        let picker = store.linkPickerState ?? LinkPickerState(action: .open, links: [])
        let links = picker.links

        VStack(alignment: .leading, spacing: 0) {
            // Top tonal header band
            HStack(spacing: 8) {
                Image(systemName: picker.action == .reveal ? "folder" : "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.horizonGold)

                Text(picker.action.heading)
                    .font(theme.font(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.primaryText)

                Text("· \(links.count)")
                    .font(theme.font(size: 11).monospacedDigit())
                    .foregroundStyle(theme.mutedText)

                Spacer()

                Button {
                    store.linkPickerState = nil
                    store.mode = .normal
                } label: {
                    keyCap("Esc", onChromeBand: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .frame(height: 39)
            .background(theme.chromeBandFill)

            Rectangle()
                .fill(theme.chromeHairline)
                .frame(height: 0.5)

            // Numbered link list
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(links.enumerated()), id: \.offset) { idx, token in
                        let selected = idx == picker.cursor
                        let hovered = hoveredIndex == idx
                        let meta = store.linkMetadataCache[token.target]
                        let primaryLabel = (meta?.title?.isEmpty == false) ? meta!.title! : token.label
                        let secondaryLabel: String = {
                            if let title = meta?.title, !title.isEmpty {
                                if let sub = meta?.subtitle, !sub.isEmpty {
                                    return "\(token.label) · \(sub)"
                                }
                                return token.label
                            }
                            return token.target
                                .replacingOccurrences(of: "https://", with: "")
                                .replacingOccurrences(of: "http://", with: "")
                        }()

                        Button {
                            store.executeLinkPickerSelection(at: idx)
                        } label: {
                            HStack(spacing: 9) {
                                if idx < 9 {
                                    keyCap("\(idx + 1)", highlighted: selected)
                                } else {
                                    Image(systemName: token.kind == .file ? "doc.text" : "arrow.up.right")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(theme.mutedText)
                                        .frame(width: 19)
                                }

                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(primaryLabel)
                                        .font(theme.font(size: 12, weight: .regular))
                                        .foregroundStyle(theme.primaryText)
                                        .lineLimit(1)

                                    HStack(spacing: 4) {
                                        Image(systemName: token.kind == .file ? "doc.text" : "arrow.up.right")
                                            .font(.system(size: 8.5, weight: .medium))
                                            .foregroundStyle(theme.horizonGold.opacity(0.85))
                                        Text(secondaryLabel)
                                            .font(theme.font(size: 10.5))
                                            .foregroundStyle(theme.mutedText)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }

                                Spacer(minLength: 4)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .background(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(selected ? theme.rowSelectedFill : (hovered ? theme.rowHoverFill : .clear))
                            )
                        }
                        .buttonStyle(.plain)
                        .onHover { inside in
                            if inside {
                                hoveredIndex = idx
                                store.linkPickerState?.cursor = idx
                                store.ensureMetadataLoaded(for: token)
                                if token.kind == .file {
                                    hoverCoordinator?.ensureThumbnail(for: token)
                                }
                            } else if hoveredIndex == idx {
                                hoveredIndex = nil
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(theme.contentCanvasFill)

            // Quiet tonal footer strip (side preview opens cleanly beside the window when `p` is toggled)
            Rectangle()
                .fill(theme.chromeHairline)
                .frame(height: 0.5)

            HStack(spacing: 12) {
                Text("1–\(min(9, links.count)) Select")
                Text("j / k Move")
                Text("p Preview")
                Spacer()
                Text("↵ \(picker.action == .reveal ? "Reveal" : "Open")")
            }
            .font(theme.font(size: 10.5))
            .foregroundStyle(theme.mutedText)
            .padding(.horizontal, 16)
            .frame(height: 29)
            .background(theme.chromeBandFill)
        }
        .onAppear {
            for token in links where token.kind == .file {
                hoverCoordinator?.ensureThumbnail(for: token)
            }
        }
    }

    private func keyCap(_ text: String, onChromeBand: Bool = false, highlighted: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(highlighted ? theme.horizonGold : theme.secondaryText)
            .padding(.horizontal, 5.5)
            .frame(minWidth: 19, minHeight: 18)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(onChromeBand ? theme.inputFieldFill : theme.elevatedSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(highlighted ? theme.horizonGold.opacity(0.55) : theme.hairlineBorder, lineWidth: 0.6)
            )
    }
}
