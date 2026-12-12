<div align="center">

<img src="Assets/icon-hero.png" width="128" height="128" alt="Scratchpad App Icon" />

# Scratchpad

**便笺 × Scratchpad Memory** — A lightweight, keyboard-first native macOS menu-bar todo utility backed by plain-text Markdown.

<p>
  <a href="https://github.com/LArielOzjH/Scratchpad/releases/latest">
    <img src="https://img.shields.io/github/v/release/LArielOzjH/Scratchpad?style=flat&color=2E63F1&labelColor=1B1D23&label=release" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-2E63F1?style=flat&logo=apple&logoColor=white&labelColor=1B1D23" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/arch-Apple%20Silicon%20%7C%20Intel-484E5C?style=flat&labelColor=1B1D23" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/Swift-6%20%C2%B7%20AppKit%20%2B%20SwiftUI-1B1D23?style=flat&logo=swift&logoColor=F05138&labelColor=1B1D23" alt="Swift 6" />
  <a href="https://github.com/LArielOzjH/homebrew-tap">
    <img src="https://img.shields.io/badge/Homebrew-LArielOzjH%2Ftap-C67236?style=flat&logo=homebrew&logoColor=white&labelColor=1B1D23" alt="Homebrew Tap" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/license-MIT-484E5C?style=flat&labelColor=1B1D23" alt="MIT License" />
  </a>
</p>

<p>
  <a href="#install">Install</a> •
  <a href="#philosophy">Philosophy</a> •
  <a href="#highlights">Highlights</a> •
  <a href="#keymap">Keymap</a> •
  <a href="#plain-text-storage">Storage</a> •
  <a href="#build--release">Build & Release</a>
</p>

</div>

---

## Philosophy

Inspired by **on-chip Scratchpad Memory (SPM)** in computer architecture and ultra-minimal menu-bar tools like [ToDoBar](https://github.com/menubar-apps/ToDoBar), Scratchpad separates your focus into two clean tiers without deadlines, Pomodoro timers, or visual clutter:

- **Present (`L1`)** — Your tight, active working set (`~/.scratchpad/today.md`), with a collapsible Completed fold (`z`).
- **Horizon (`L2`)** — Multi-week research tracks, books, and papers (`~/.scratchpad/long-term.md`) with 1-level sub-tasks and progress tracking.
- **Prefetch (`p`)** — Project any Horizon item or sub-task straight into Present (`@today`) while keeping a single source of truth for completion status.

## Highlights

- **Featherweight Native macOS Utility (`~2.8 MB` Universal DMG)** — Pure Swift 6 + AppKit + SwiftUI, zero Dock icon (`LSUIElement`), native `NSPopover` Menu Bar summon (plus optional HUD Center mode), instant focus restoration to your previous app on `Esc`, and **zero Accessibility permissions** required (Carbon `RegisterEventHotKey`).
- **Strict 1-Level Sub-Pages + `Tab` Inline Tree** — Press `Tab` at the root list to expand sub-tasks inline and navigate/toggle/rename them directly; press `Enter` or `l` to slide into a focused 1-level sub-page with unified vertical focus (`j`/`k` walks Title → Note → Sub-tasks, single-click or `i`/`r`/`↵` edits in place with lossless auto-commit).
- **Auto-Unfurl Papers, Multi-Link Picker & 120Hz Side Preview (`gp`)** — Pasting bare `arXiv`, `alphaXiv`, HuggingFace Papers, or web URLs automatically fetches and writes clean paper titles (with LaTeX cleanup) into Markdown and caches abstracts locally. Press `gx`/`gf` to open or pick (`1`–`9`) among multiple links, or press `gp` / hover to slide out a 120Hz Core Animation companion inspector card beside Scratchpad showing paper abstracts, code excerpts, or QuickLook PDF thumbnails.
- **Vim Modal Engine + Chinese IME Protection** — Summons directly into `NORMAL` mode with deterministic AppKit text focus and full `hasMarkedText()` protection for Chinese/Japanese IME composition.
- **Restrained Slate Craft** — Auto / Light / Dark synced onto native `NSPopover`, tonal header/footer bands, curated **SF Pro / Avenir** typography, calibrated ultra-light accent-tinted selection rows, and 5 restrained semantic accents (`Copper`, `Vermilion`, `Indigo`, `Pine`, `Slate`).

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

Download the latest Universal (`arm64` Apple Silicon + `x86_64` Intel, macOS 14.0+) `.dmg` from [GitHub Releases](https://github.com/LArielOzjH/Scratchpad/releases/latest) and drag `Scratchpad.app` into `/Applications`.

> [!NOTE]
> Scratchpad is an unsigned open-source build (no paid Apple Developer ID notarization). If macOS Gatekeeper flags it on first launch after downloading from the internet, clear the quarantine attribute once in Terminal:
> ```bash
> xattr -cr /Applications/Scratchpad.app
> ```

## Keymap

| Category | Key | Action |
| :--- | :--- | :--- |
| **Summon** | `⌥ ?` *(⌥/ or ⌥⇧/, configurable)* | Toggle Scratchpad globally |
| | Click Menu Bar Icon | Toggle native Menu Bar popover |
| **Navigate** | `j` / `k` · `gg` / `G` | Move cursor · Jump to top / bottom |
| | `1` / `2` | Switch `Present (L1)` / `Horizon (L2)` |
| | `Tab` | Expand / collapse sub-tasks inline |
| | `Enter` / `l` / `→` | Open 1-level sub-page |
| | `h` / `←` / `Esc` | Pop back / Dismiss panel (restores previous app) |
| **Edit** | `x` / `Space` | Toggle done |
| | `a` / `o` / `O` | Add task or sub-task below / at top |
| | `i` / `r` · `R` | Rename focused item inline · Rename parent in sub-page |
| | `e` | Edit Markdown scratch notes in sub-page |
| | `dd` | Delete item (or safely evict prefetched item from Present) |
| | `u` / `⌃R` | Undo / Redo |
| | `J` / `K` or `⌥↓` / `⌥↑` | Reorder item |
| **Memory** | `p` / `m` | Prefetch `Horizon ↔ Present` / Move `Present ↔ Horizon` |
| | `z` | Fold / unfold completed items in `Present` |
| **Tools** | `gx` / `gf` | Open link or file (`1`–`9` picker if multiple) / Reveal file in Finder |
| | `gp` | Toggle 120Hz side preview card (abstract, snippet, PDF thumbnail) |
| | `/` · `⌘K` / `:` | Filter list · Command Palette |
| | `⌘,` · `⌘⇧P` · `?` | Preferences · Pin on top · Keyboard Shortcuts |

## Plain-Text Storage

Everything lives locally as clean, human-readable Markdown inside `~/.scratchpad/` (`today.md`, `long-term.md`, `archive.md`, `config.json`) with live file watching when edited externally in Neovim or VS Code:

```markdown
- [ ] Superscalar RISC-V Processor Design
  > Reference notes & [Architecture Spec](~/Research/Hardware Lab/RISC-V-Spec.pdf)
  - [x] Ch. 1–2 Instruction Fetch & Branch Prediction
  - [ ] Ch. 3 Register Renaming & Reorder Buffer @today
```

## Build & Release

Requires macOS 14.0+ and Apple Command Line Tools (`swift` 6.0+; no full Xcode installation needed):

```bash
make test                  # Run Swift Testing suite
make run                   # Build release dist/Scratchpad.app and launch
make install               # Install into /Applications/Scratchpad.app and launch
make dmg                   # Build Universal (arm64 + x86_64) dist/Scratchpad-0.1.0-universal.dmg
./scripts/release.sh 0.2.0 # Test, build Universal DMG, publish GitHub Release & update Homebrew Tap
```

*(If you have a paid Apple Developer ID certificate, pass `SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" make dmg` and notarize via `xcrun notarytool`.)*

## License

[MIT](LICENSE) © 2026 [LArielOzjH](https://github.com/LArielOzjH)
