#!/bin/bash
# 編譯狀態列 App（不需 Xcode 專案，只要有 Command Line Tools）
set -euo pipefail
cd "$(dirname "$0")"

APP="豆包額度.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

/usr/bin/swiftc -O -o "$APP/Contents/MacOS/QuotaBar" src/QuotaBar.swift

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>豆包額度</string>
	<key>CFBundleDisplayName</key><string>豆包額度</string>
	<key>CFBundleIdentifier</key><string>com.chenhaowei.quotabar</string>
	<key>CFBundleExecutable</key><string>QuotaBar</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSMinimumSystemVersion</key><string>12.0</string>
	<key>LSUIElement</key><true/>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

/usr/bin/codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "已編譯：$(pwd)/$APP"
