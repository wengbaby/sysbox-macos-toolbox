#!/usr/bin/env bash
# 构建 SysBox.app 并打包 DMG（ad-hoc 本地分发）。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo 0.5.0)"
APP_NAME="SysBox"
VOL_NAME="SysBox ${VERSION}"
DMG_PATH="$ROOT/dist/${APP_NAME}-${VERSION}.dmg"

bash "$ROOT/scripts/build_app.sh"
mkdir -p "$ROOT/dist" "$ROOT/.dmg-staging"
rm -rf "$ROOT/.dmg-staging/$APP_NAME.app" "$DMG_PATH"
cp -R "$ROOT/build/MacToolbox.app" "$ROOT/.dmg-staging/$APP_NAME.app"

if command -v create-dmg >/dev/null 2>&1; then
  create-dmg \
    --volname "$VOL_NAME" \
    --window-pos 200 120 \
    --window-size 640 400 \
    --icon-size 112 \
    --icon "$APP_NAME.app" 160 190 \
    --hide-extension "$APP_NAME.app" \
    --app-drop-link 470 190 \
    --no-internet-enable \
    "$DMG_PATH" "$ROOT/.dmg-staging" || {
      # create-dmg 在无图形会话/已存在挂载点时可能返回非 0；回退 hdiutil。
      rm -f "$DMG_PATH"
      hdiutil create -volname "$VOL_NAME" -srcfolder "$ROOT/.dmg-staging" -ov -format UDZO "$DMG_PATH"
    }
else
  hdiutil create -volname "$VOL_NAME" -srcfolder "$ROOT/.dmg-staging" -ov -format UDZO "$DMG_PATH"
fi

rm -rf "$ROOT/.dmg-staging"
echo "✅ DMG: $DMG_PATH"
hdiutil verify "$DMG_PATH" >/dev/null && echo "✅ DMG 校验通过"
