#!/usr/bin/env bash
set -euo pipefail

# One-command release publisher:
#   ./scripts/release.sh 0.2.0
# Builds Universal DMG, tags & publishes GitHub Release on LArielOzjH/Scratchpad,
# and updates Casks/scratchpad.rb in LArielOzjH/homebrew-tap automatically.

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <version>  (e.g. $0 0.2.0)" >&2
  exit 1
fi

VERSION="${1#v}"
TAG="v${VERSION}"
OWNER="LArielOzjH"
REPO="Scratchpad"
TAP_REPO="homebrew-tap"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

# ---- Pre-flight guards -------------------------------------------------------
fail() { echo "Error: $*" >&2; exit 1; }

# Published versions are immutable: never move a tag or replace a released DMG
# (Homebrew users who already fetched it would hit a checksum mismatch).
if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null \
   || git ls-remote --exit-code --tags origin "refs/tags/${TAG}" >/dev/null 2>&1 \
   || gh release view "$TAG" --repo "${OWNER}/${REPO}" >/dev/null 2>&1; then
  fail "${TAG} already exists. Bump the version instead (e.g. $0 <next-version>)."
fi

[[ -z "$(git status --porcelain)" ]] || fail "working tree has uncommitted changes; commit them first."

# Icon assets must be regenerated after any change to the generator (run: make icon).
for asset in Assets/AppIcon.icns Assets/icon-hero.png; do
  [[ -f "$asset" ]] || fail "$asset is missing; run 'make icon'."
  [[ "$asset" -nt scripts/generate_icon.swift ]] \
    || fail "$asset is older than scripts/generate_icon.swift; run 'make icon' and commit."
done
# ------------------------------------------------------------------------------

echo "==> Running tests..."
swift test

echo "==> Building Universal DMG for ${TAG}..."
VERSION="$VERSION" "$ROOT_DIR/scripts/make_dmg.sh"

DMG_PATH="$ROOT_DIR/dist/Scratchpad-${VERSION}-universal.dmg"
SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"

echo "==> Tagging and publishing GitHub Release ${TAG}..."
git tag -a "$TAG" -m "Scratchpad ${TAG}"
git push origin HEAD "refs/tags/${TAG}"

RELEASE_NOTES="Universal macOS build (Apple Silicon \`arm64\` + Intel \`x86_64\`, macOS 14.0+).

### Install via Homebrew
\`\`\`bash
brew tap ${OWNER}/tap
brew trust ${OWNER}/tap
brew install --cask --no-quarantine scratchpad
\`\`\`

### SHA-256
\`${SHA256}\`"

gh release create "$TAG" "$DMG_PATH" \
  --repo "${OWNER}/${REPO}" \
  --title "Scratchpad ${TAG}" \
  --notes "$RELEASE_NOTES"

echo "==> Updating ${OWNER}/${TAP_REPO} cask..."
TMP_TAP="$(mktemp -d "${TMPDIR:-/tmp}/scratchpad-tap.XXXXXX")"
trap 'rm -rf "$TMP_TAP"' EXIT

gh repo clone "${OWNER}/${TAP_REPO}" "$TMP_TAP" -- --depth 1
mkdir -p "$TMP_TAP/Casks"

cat > "$TMP_TAP/Casks/scratchpad.rb" <<RUBY
cask "scratchpad" do
  version "${VERSION}"
  sha256 "${SHA256}"

  url "https://github.com/${OWNER}/${REPO}/releases/download/v#{version}/Scratchpad-#{version}-universal.dmg"
  name "Scratchpad"
  desc "Lightweight, keyboard-first macOS menu-bar todo utility backed by Markdown"
  homepage "https://github.com/${OWNER}/${REPO}"

  depends_on macos: :sonoma

  app "Scratchpad.app"

  zap trash: [
    "~/Library/Preferences/com.scratchpad.macos.plist",
    "~/.scratchpad",
  ]

  caveats <<~EOS
    Scratchpad is an unsigned open-source build. If macOS Gatekeeper blocks first launch, run:
      xattr -cr /Applications/Scratchpad.app
    (Or install with: brew install --cask --no-quarantine ${OWNER}/tap/scratchpad)
  EOS
end
RUBY

git -C "$TMP_TAP" add Casks/scratchpad.rb
if ! git -C "$TMP_TAP" diff --cached --quiet; then
  git -C "$TMP_TAP" commit -m "scratchpad ${VERSION}"
  git -C "$TMP_TAP" push origin HEAD
fi

echo "==> Released ${TAG} and updated Homebrew tap!"
