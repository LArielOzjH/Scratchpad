#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Scratchpad"
APP_VERSION="${VERSION:-0.1.0}"
UNIVERSAL="${UNIVERSAL:-1}"

DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
ICON_ICNS="$ROOT_DIR/Assets/AppIcon.icns"

ARCH_TAG="universal"
if [[ "$UNIVERSAL" != "1" ]]; then
  ARCH_TAG="$(uname -m)"
fi

DMG_FINAL="$DIST_DIR/${APP_NAME}-${APP_VERSION}-${ARCH_TAG}.dmg"
DMG_RW="$DIST_DIR/.${APP_NAME}-rw.dmg"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/scratchpad-dmg-stage.XXXXXX")"
MOUNT_DIR=""

cleanup() {
  if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
    hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
  fi
  rm -rf "$STAGE_DIR" "$DMG_RW"
}
trap cleanup EXIT

cd "$ROOT_DIR"

# 1. Build universal (arm64 + x86_64) release bundle
UNIVERSAL="$UNIVERSAL" VERSION="$APP_VERSION" "$ROOT_DIR/scripts/bundle.sh"

# 2. Populate clean drag-to-Applications DMG staging directory
echo "==> Staging DMG contents..."
cp -R "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/Install Note.txt" <<'TXT'
Scratchpad — Install Instructions
=================================

1. Drag Scratchpad.app into the Applications folder.
2. Open Scratchpad from Applications (it lives quietly in your top Menu Bar).
   Default global hotkey: Option + / (⌥ ?)

Note for other Macs (macOS Gatekeeper / unsigned open-source build):
If macOS says "Scratchpad is damaged" or blocks opening after downloading from
the internet, remove the quarantine attribute once in Terminal:

  xattr -cr /Applications/Scratchpad.app

Then open Scratchpad normally. Your tasks are stored as plain Markdown in:
  ~/.scratchpad/
TXT

if [[ -f "$ICON_ICNS" ]]; then
  cp "$ICON_ICNS" "$STAGE_DIR/.VolumeIcon.icns"
fi

# 3. Create temporary read-write DMG, attach custom volume icon flag, then compress to UDZO
rm -f "$DMG_FINAL" "$DMG_RW"
echo "==> Creating compressed disk image..."
hdiutil create \
  -srcfolder "$STAGE_DIR" \
  -volname "$APP_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -ov \
  "$DMG_RW" >/dev/null

# Attach silently (nobrowse) to mark custom volume icon bit cleanly
ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen -nobrowse "$DMG_RW")"
MOUNT_DIR="$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [[ -n "$MOUNT_DIR" && -f "$MOUNT_DIR/.VolumeIcon.icns" && -x /usr/bin/SetFile ]]; then
  /usr/bin/SetFile -a C "$MOUNT_DIR" || true
  /usr/bin/SetFile -a V "$MOUNT_DIR/.VolumeIcon.icns" || true
fi

if [[ -n "$MOUNT_DIR" ]]; then
  sync
  hdiutil detach "$MOUNT_DIR" -quiet
  MOUNT_DIR=""
fi

hdiutil convert "$DMG_RW" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -ov \
  -o "$DMG_FINAL" >/dev/null

rm -f "$DMG_RW"

# Optional codesign on DMG itself if a Developer ID identity is supplied
if [[ "${SIGN_IDENTITY:--}" != "-" ]]; then
  echo "==> Signing DMG with identity: $SIGN_IDENTITY..."
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_FINAL"
fi

SIZE_H="$(du -h "$DMG_FINAL" | awk '{print $1}')"
SHA256="$(shasum -a 256 "$DMG_FINAL" | awk '{print $1}')"

echo "==> DMG ready: $DMG_FINAL ($SIZE_H)"
echo "==> SHA-256:   $SHA256"
