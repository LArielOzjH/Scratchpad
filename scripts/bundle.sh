#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Scratchpad"
APP_VERSION="${VERSION:-0.1.0}"
UNIVERSAL="${UNIVERSAL:-0}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

BUILD_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
ICON_ICNS="$ROOT_DIR/Assets/AppIcon.icns"

cd "$ROOT_DIR"

if [[ ! -f "$ICON_ICNS" ]]; then
  echo "==> Generating AppIcon.icns..."
  mkdir -p "$ROOT_DIR/Assets"
  swift "$ROOT_DIR/scripts/generate_icon.swift" "$ROOT_DIR/Assets/AppIcon.iconset"
  iconutil -c icns "$ROOT_DIR/Assets/AppIcon.iconset" -o "$ICON_ICNS"
  rm -rf "$ROOT_DIR/Assets/AppIcon.iconset"
fi

if [[ "$UNIVERSAL" == "1" ]]; then
  echo "==> Building $APP_NAME (universal release: arm64 + x86_64 via SwiftPM + lipo)..."
  swift build -c release --triple arm64-apple-macosx14.0
  swift build -c release --triple x86_64-apple-macosx14.0
  ARM64_BIN="$(swift build -c release --triple arm64-apple-macosx14.0 --show-bin-path)/$APP_NAME"
  X86_64_BIN="$(swift build -c release --triple x86_64-apple-macosx14.0 --show-bin-path)/$APP_NAME"
  if [[ ! -f "$ARM64_BIN" || ! -f "$X86_64_BIN" ]]; then
    echo "Error: expected universal slice binaries not found." >&2
    exit 1
  fi
  mkdir -p "$BUILD_DIR"
  BIN_PATH="$BUILD_DIR/.${APP_NAME}-universal-bin"
  /usr/bin/lipo -create "$ARM64_BIN" "$X86_64_BIN" -output "$BIN_PATH"
else
  echo "==> Building $APP_NAME (release)..."
  swift build -c release
  BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: release binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
if [[ "$UNIVERSAL" == "1" ]]; then
  rm -f "$BIN_PATH"
fi
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ICON_ICNS" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Scratchpad</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.scratchpad.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Scratchpad</string>
    <key>CFBundleDisplayName</key>
    <string>Scratchpad</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "==> Ad-hoc signing $APP_BUNDLE..."
  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
else
  echo "==> Signing $APP_BUNDLE with identity: $SIGN_IDENTITY..."
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

touch "$APP_BUNDLE"
/usr/bin/lipo -info "$MACOS_DIR/$APP_NAME" || true
echo "==> Done: $APP_BUNDLE"
