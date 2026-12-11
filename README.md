# Scratchpad

> **便笺 × Scratchpad Memory** — A lightweight, keyboard-first native macOS menu-bar todo utility backed by plain-text Markdown.

## Highlights

- **Native macOS 14+ / 15 Sequoia AppKit + SwiftUI**: Zero Dock icon (`LSUIElement`), native `NSPopover` Menu Bar summon (plus optional HUD Center mode), instant focus restoration to your previous app on `Esc`, and zero Accessibility permissions required (Carbon `RegisterEventHotKey`).
- **Two-Tier Horizon Model**:
  - **Present (`L1`)**: Active working set (`~/.scratchpad/today.md`), with collapsible Completed drawer (`z`).
  - **Horizon (`L2`)**: Long-term reading, research, and project tracks (`~/.scratchpad/long-term.md`) with 1-level sub-tasks and progress tracking.
  - **Prefetch (`p`)**: Project any Horizon task or sub-task into Present (`@today`) with single-source-of-truth completion sync.
- **Strict 1-Level Sub-Pages + `Tab` Inline Tree**:
  - Press `Tab` at the root list to expand sub-tasks inline and navigate/toggle/edit them directly (`j/k/x/i/a/dd/p/gx`).
  - Press `Enter` or `l` to slide into the task's 1-level sub-page (sub-TODOs + Markdown notes) inside the same panel.
- **Clean Link & Local File Chips**: Hides raw `https://` and long paths in view mode; formats `[Label](url)`, arXiv/GitHub links, and local paths (including macOS paths with spaces) into middle-truncated clickable chips. Open with `gx`, reveal in Finder with `gf`, or drag-and-drop files straight from Finder.
- **Vim Modal Engine + Chinese IME Protection**: Summons directly into `NORMAL` mode (`j/k/x/a/o/O/i/r/R/dd/u/⌃R/J/K/Tab/1/2/p/m/z/gx/gf///⌘K/:/⌘,/?`), with native AppKit `AutoFocusTextField` and IME `hasMarkedText()` protection.
- **Restrained Slate Aesthetic**: Auto / Light / Dark synced onto native `NSPopover`, Scheme B tonal header/footer bands, curated **SF Pro / Avenir** typography, and 5 restrained semantic accents (`Copper`, `Vermilion`, `Indigo`, `Pine`, `Slate`).
- **Plain-Text Markdown Storage**: Lives in `~/.scratchpad/` (`today.md`, `long-term.md`, `archive.md`, `config.json`) with live file watching for external Neovim / VS Code edits.

## Install

### Homebrew (Recommended)

```bash
brew tap LArielOzjH/tap
brew trust LArielOzjH/tap   # Required on Homebrew 7+
brew install --cask --no-quarantine scratchpad
```

Upgrade later with:

```bash
brew upgrade --cask --no-quarantine scratchpad
```

### Direct DMG Download

Download the latest Universal (`arm64` Apple Silicon + `x86_64` Intel, macOS 14.0+) `.dmg` from [GitHub Releases](https://github.com/LArielOzjH/Scratchpad/releases/latest), drag `Scratchpad.app` into `/Applications`, and if macOS Gatekeeper flags the unsigned open-source build on first launch, clear quarantine once:

```bash
xattr -cr /Applications/Scratchpad.app
```

## Build from Source & Release

```bash
make test                  # Run Swift Testing suite
make run                   # Build release dist/Scratchpad.app and launch
make install               # Install into /Applications/Scratchpad.app and launch
make dmg                   # Build Universal (arm64 + x86_64) dist/Scratchpad-0.1.0-universal.dmg
./scripts/release.sh 0.2.0 # Build DMG, publish GitHub Release, and update LArielOzjH/homebrew-tap
```

*(If you have a paid Apple Developer ID certificate, pass `SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" make dmg` and notarize with `xcrun notarytool`.)*

## Core Vim Keymap

| Key | Action |
|---|---|
| `⌥ ?` *(⌥/ or ⌥⇧/, configurable in `⌘,`)* | Summon / Dismiss Scratchpad |
| Click Menu Bar Icon | Toggle native Menu Bar popover |
| `j` / `k`, `gg` / `G` | Navigate list |
| `x` / `Space` | Toggle done |
| `a` / `o` / `O` | Add task or sub-task below / at top |
| `i` / `r` | Rename focused task or sub-task inline |
| `R` | Rename parent task title inside sub-page |
| `dd` | Delete item (or safely evict prefetched item from Present) |
| `u` / `⌃R` | Undo / Redo |
| `J` / `K` or `⌥↓` / `⌥↑` | Reorder item |
| `Enter` / `l` / `→` | Open 1-level sub-page |
| `h` / `←` / `Esc` | Pop back / Dismiss panel |
| `Tab` | Expand / collapse sub-tasks inline |
| `1` / `2` | Switch `Present (L1)` / `Horizon (L2)` |
| `p` / `m` | Prefetch `Horizon ↔ Present` / Move `Present ↔ Horizon` |
| `z` | Fold / unfold completed items in `Present` |
| `e` | Edit Markdown notes inside sub-page |
| `gx` / `gf` | Open attached link/file / Reveal file in Finder |
| `/` · `⌘K` / `:` · `⌘,` · `⌘⇧P` · `?` | Filter · Command Palette · Preferences · Pin · Shortcuts |
