#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="MacTemp"
APP_BUNDLE="$PROJECT_DIR/$APP_NAME.app"
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
ICONSET_DIR="$PROJECT_DIR/AppIcon.iconset"

echo "Generating AppIcon.icns..."
rm -rf "$ICONSET_DIR"
swiftc -swift-version 5 -sdk "$SDK_PATH" "$PROJECT_DIR/Scripts/generate_icon.swift" -o "$PROJECT_DIR/.gen_icon"
"$PROJECT_DIR/.gen_icon" "$ICONSET_DIR"
rm -f "$PROJECT_DIR/.gen_icon"

echo "Building $APP_NAME..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

swiftc -swift-version 5 \
  -O \
  -sdk "$SDK_PATH" \
  -parse-as-library \
  -framework SwiftUI \
  -framework AppKit \
  -framework IOKit \
  -framework CoreWLAN \
  -framework ServiceManagement \
  "$PROJECT_DIR"/Sources/*.swift \
  -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cat << 'PLIST' > "$APP_BUNDLE/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>MacTemp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.rizko.MacTemp</string>
    <key>CFBundleName</key>
    <string>MacTemp</string>
    <key>CFBundleDisplayName</key>
    <string>MacTemp</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.1.0</string>
    <key>CFBundleVersion</key>
    <string>4</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "Installing to /Applications/$APP_NAME.app..."
rm -rf "/Applications/$APP_NAME.app"
cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"

echo "Built & installed successfully: /Applications/$APP_NAME.app"
