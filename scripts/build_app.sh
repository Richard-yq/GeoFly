#!/bin/bash
# Builds dist/GeoFly.app with its own Python inside. Needs Xcode, uv and Rust.
set -euo pipefail
cd "$(dirname "$0")/.."
PY=3.13
APP=dist/GeoFly.app
RUNTIME=.build/python-runtime
STAMP="$PY $(cat backend/requirements.txt)"

# Keep this Mac's folder names out of the finished app.
swift build -c release -Xswiftc -gnone

# The iPhone app's engine: skipped while its source has not changed.
CORE=ios/build/iphoneos/libgeofly_core.a
if [ ! -f "$CORE" ] || [ ! -f ios/build/macos/geofly-probe ] || [ -n "$(find ios/core/src ios/core/Cargo.* ios/scripts -newer "$CORE")" ]; then
    ios/scripts/build_core.sh
fi

# The Python runtime is slow to assemble, so keep it until the requirements change.
if [ "$(cat "$RUNTIME/.stamp" 2>/dev/null || true)" != "$STAMP" ]; then
    uv python install --no-bin "$PY"
    rm -rf "$RUNTIME"
    cp -R "$(cd "$(dirname "$(uv python find --managed-python "$PY")")/.." && pwd -P)" "$RUNTIME"
    rm -f "$RUNTIME/lib/python$PY/EXTERNALLY-MANAGED"
    uv pip install --python "$RUNTIME/bin/python$PY" -r backend/requirements.txt
    rm -rf "$RUNTIME/lib/python$PY/test" "$RUNTIME/include" "$RUNTIME/share"
    # Command-line launchers contain absolute paths and are not needed.
    find "$RUNTIME/bin" -type f ! -name "python$PY" -delete
    find "$RUNTIME" -type l ! -exec test -e {} \; -delete  # links to those launchers; codesign rejects them
    install_name_tool -id "@rpath/libpython$PY.dylib" "$RUNTIME/lib/libpython$PY.dylib" 2>/dev/null
    grep -rlI "$HOME" "$RUNTIME/lib/python$PY" --include='*.py' --include=Makefile --include='*.json' \
        | while IFS= read -r f; do sed -i '' "s|$HOME|/opt|g" "$f"; done || true
    find "$RUNTIME/lib" -name direct_url.json -delete
    find "$RUNTIME/lib" -name __pycache__ -type d -prune -exec rm -rf {} +
    "$RUNTIME/bin/python$PY" -m compileall -q -j 0 -s "$PWD/$RUNTIME" "$PWD/$RUNTIME/lib" || true  # some packages ship test files that do not compile
    printf '%s' "$STAMP" > "$RUNTIME/.stamp"
fi

if [ ! -f .build/GeoFly.icns ] || [ scripts/make_icon.swift -nt .build/GeoFly.icns ]; then
    swift scripts/make_icon.swift .build/GeoFly.iconset
    iconutil -c icns .build/GeoFly.iconset -o .build/GeoFly.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/GeoFly "$APP/Contents/MacOS/"
strip -S -x "$APP/Contents/MacOS/GeoFly"
cp -R "$RUNTIME" "$APP/Contents/Resources/python"
rm "$APP/Contents/Resources/python/.stamp"
cp backend/geofly_helper.py backend/install_iphone.py .build/GeoFly.icns ios/build/macos/geofly-probe "$APP/Contents/Resources/"
# The iPhone app travels as source: every Mac signs it with its own Apple ID.
IPHONE="$APP/Contents/Resources/iphone"
mkdir -p "$IPHONE/ios/build/iphoneos" "$IPHONE/ios/core" "$IPHONE/ios/GeoFly.xcodeproj" "$IPHONE/Sources/GeoFlyCore" "$IPHONE/Sources/GeoFly"
cp -R ios/GeoFly ios/Info.plist "$IPHONE/ios/"
cp ios/GeoFly.xcodeproj/project.pbxproj "$IPHONE/ios/GeoFly.xcodeproj/"
cp ios/core/geofly_core.h "$IPHONE/ios/core/"
cp "$CORE" "$IPHONE/ios/build/iphoneos/"
cp Sources/GeoFlyCore/Geo.swift "$IPHONE/Sources/GeoFlyCore/"
cp Sources/GeoFly/Glass.swift "$IPHONE/Sources/GeoFly/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleName</key><string>GeoFly</string>
    <key>CFBundleIdentifier</key><string>app.geofly.mac</string>
    <key>CFBundleExecutable</key><string>GeoFly</string>
    <key>CFBundleIconFile</key><string>GeoFly</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.3.0</string>
    <key>CFBundleVersion</key><string>4</string>
    <key>CFBundleDevelopmentRegion</key><string>zh-Hant</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSLocalNetworkUsageDescription</key><string>GeoFly 需要使用區域網路，才能透過 Wi‑Fi 連接你的 iPhone。</string>
    <key>NSBonjourServices</key><array><string>_apple-mobdev2._tcp</string></array>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP" 2>/dev/null
codesign --verify --deep --strict "$APP"
ditto -c -k --keepParent "$APP" dist/GeoFly-mac-arm64.zip
echo "完成：$APP ($(du -sh "$APP" | cut -f1))"
