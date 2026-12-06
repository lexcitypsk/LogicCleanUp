#!/bin/bash
# Собирает LogicCleanUp.app рядом с исходниками.
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${1:-release}"

echo "Сборка ($CONFIG)…"
swift build -c "$CONFIG" --product LogicCleanUp
swift build -c "$CONFIG" --product lcx

APP="LogicCleanUp.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp ".build/$CONFIG/LogicCleanUp" "$APP/Contents/MacOS/LogicCleanUp"
cp ".build/$CONFIG/lcx" "$APP/Contents/MacOS/lcx"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleExecutable</key>
    <string>LogicCleanUp</string>
    <key>CFBundleIdentifier</key>
    <string>local.logiccleanup</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Logic CleanUp</string>
    <key>CFBundleDisplayName</key>
    <string>Logic CleanUp</string>
    <key>CFBundleIconFile</key>
    <string>LogicCleanUp.icns</string>
    <key>CFBundleIconSize</key>
    <integer>512</integer>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSAccessibilityUsageDescription</key>
    <string>Logic CleanUp управляет меню и диалогами Logic Pro, чтобы очищать проекты.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Logic CleanUp открывает проекты в Logic Pro.</string>
</dict>
</plist>
PLIST

cp /Users/436d/Develop/LogicCleanUp/LogicCleanUp.icns "$APP/Contents/Resources/" 2>/dev/null || true

# Подпись стабильным самоподписанным сертификатом: у ad-hoc подписи designated
# requirement привязан к cdhash, поэтому после каждой пересборки macOS считает
# приложение новым и разрешения Accessibility/Automation приходится выдавать заново.
SIGN_ID="${SIGN_ID:-LogicCleanUp Local Codesign}"
if security find-identity -v -p codesigning 2>/dev/null | grep -qF "$SIGN_ID"; then
    codesign --force --sign "$SIGN_ID" "$APP/Contents/MacOS/lcx" >/dev/null 2>&1
    codesign --force --sign "$SIGN_ID" --identifier "local.logiccleanup" "$APP" >/dev/null 2>&1 || \
        echo "Предупреждение: подпись сертификатом не удалась"
else
    echo "Сертификат «$SIGN_ID» не найден — подписываю ad-hoc (разрешения сбросятся при пересборке)"
    codesign --force --sign - --identifier "local.logiccleanup" "$APP" >/dev/null 2>&1 || \
        echo "Предупреждение: ad-hoc подпись не удалась"
fi

echo "Готово: $PWD/$APP"
echo "Запуск: open \"$PWD/$APP\""
