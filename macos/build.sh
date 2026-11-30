#!/usr/bin/env bash
# Compila o Scouter e monta macos/build/Scouter.app.
# Uso: ./build.sh              arquitetura desta maquina
#      ./build.sh --universal  arm64 + x86_64 (usado no CI)
set -euo pipefail

PACKAGE_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$PACKAGE_DIR/build/Scouter.app"
EXECUTABLE_NAME="Scouter"
BUNDLE_ID="io.github.otaviofachin.scouter"
VERSION="1.1.0"
MINIMUM_MACOS="13.0"

release_binary_path() {
    swift build --package-path "$PACKAGE_DIR" -c release "$@" >&2
    echo "$(swift build --package-path "$PACKAGE_DIR" -c release "$@" --show-bin-path)/$EXECUTABLE_NAME"
}

write_info_plist() {
    cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>Scouter</string>
    <key>CFBundleExecutable</key><string>$EXECUTABLE_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>$MINIMUM_MACOS</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
}

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"

if [[ "${1:-}" == "--universal" ]]; then
    arm64_binary="$(release_binary_path --arch arm64)"
    x86_64_binary="$(release_binary_path --arch x86_64)"
    lipo -create "$arm64_binary" "$x86_64_binary" -output "$APP_DIR/Contents/MacOS/$EXECUTABLE_NAME"
else
    cp "$(release_binary_path)" "$APP_DIR/Contents/MacOS/$EXECUTABLE_NAME"
fi

write_info_plist
codesign --force --sign - "$APP_DIR" >/dev/null
echo "Montado em $APP_DIR ($(lipo -archs "$APP_DIR/Contents/MacOS/$EXECUTABLE_NAME"))"
