#!/usr/bin/env bash
# SysBox 构建脚本：编译 Swift Package 并组装 .app（含 Info.plist / Asset Catalog / 隐私清单 / ad-hoc 签名）。
# 用法：
#   scripts/build_app.sh            # release 构建 → build/MacToolbox.app
#   CONFIG=debug scripts/build_app.sh
#   CODESIGN_IDENTITY="Developer ID Application: ..." scripts/build_app.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIG:-release}"
APP_NAME="MacToolbox"
APP_BUNDLE="$ROOT/build/$APP_NAME.app"
EXECUTABLE_NAME="MacToolboxApp"
IDENTITY="${CODESIGN_IDENTITY:--}"

echo "==> [1/5] swift build -c $CONFIG"
swift build -c "$CONFIG" --product "$EXECUTABLE_NAME"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN_PATH="$BIN_DIR/$EXECUTABLE_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "构建产物不存在：$BIN_PATH" >&2
  exit 1
fi

echo "==> [2/5] 组装 $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$EXECUTABLE_NAME"
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"
cp "$ROOT/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
/usr/bin/plutil -lint "$APP_BUNDLE/Contents/Info.plist" >/dev/null

# 版本信息可由环境变量覆盖（默认取 Info.plist）
VERSION="${APP_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || echo 0.5.0)}"
BUILD_NUMBER="${APP_BUILD:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || echo 1)}"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP_BUNDLE/Contents/Info.plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP_BUNDLE/Contents/Info.plist" >/dev/null 2>&1 || true

echo "==> [3/5] 编译 Asset Catalog（若存在）"
ASSETS="$ROOT/Resources/Assets.xcassets"
if [[ -d "$ASSETS" ]] && xcrun --find actool >/dev/null 2>&1; then
  TMP_DIR="$(mktemp -d)"
  if xcrun actool "$ASSETS" \
      --compile "$APP_BUNDLE/Contents/Resources" \
      --platform macosx \
      --minimum-deployment-target 14.0 \
      --app-icon AppIcon \
      --output-partial-info-plist "$TMP_DIR/asset_info.plist" >"$TMP_DIR/actool.log" 2>&1; then
    echo "    Asset Catalog 已编译"
    if [[ -f "$TMP_DIR/asset_info.plist" ]]; then
      /usr/libexec/PlistBuddy -c "Merge $TMP_DIR/asset_info.plist" "$APP_BUNDLE/Contents/Info.plist" >/dev/null 2>&1 || true
    fi
    /usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon" "$APP_BUNDLE/Contents/Info.plist" >/dev/null 2>&1 || true
  else
    echo "    警告：actool 编译失败（不阻塞构建），详见 $TMP_DIR/actool.log" >&2
    tail -n 5 "$TMP_DIR/actool.log" >&2 || true
  fi
  rm -rf "$TMP_DIR"
else
  echo "    未发现 Resources/Assets.xcassets，跳过图标编译"
fi

echo "==> [4/5] 生成隐私清单 PrivacyInfo.xcprivacy"
cat > "$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>NSPrivacyTracking</key>
	<false/>
	<key>NSPrivacyTrackingDomains</key>
	<array/>
	<key>NSPrivacyCollectedDataTypes</key>
	<array/>
	<key>NSPrivacyAccessedAPITypes</key>
	<array>
		<dict>
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategoryUserDefaults</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array><string>CA92.1</string></array>
		</dict>
		<dict>
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategoryDiskSpace</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array><string>E174.1</string><string>85F4.1</string></array>
		</dict>
		<dict>
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategorySystemBootTime</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array><string>35F9.1</string></array>
		</dict>
		<dict>
			<key>NSPrivacyAccessedAPIType</key>
			<string>NSPrivacyAccessedAPICategoryFileTimestamp</string>
			<key>NSPrivacyAccessedAPITypeReasons</key>
			<array><string>C617.1</string></array>
		</dict>
	</array>
</dict>
</plist>
PLIST
/usr/bin/plutil -lint "$APP_BUNDLE/Contents/Resources/PrivacyInfo.xcprivacy" >/dev/null

echo "==> [5/5] 代码签名（identity: ${IDENTITY}）"
if [[ "$IDENTITY" == "-" ]]; then
  /usr/bin/codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || echo "    警告：ad-hoc 签名失败（不影响本机运行）" >&2
else
  /usr/bin/codesign --force --deep --options runtime --timestamp --sign "$IDENTITY" "$APP_BUNDLE"
fi
if /usr/bin/codesign --verify --deep --strict "$APP_BUNDLE" >/dev/null 2>&1; then
  echo "    签名校验通过"
else
  echo "    警告：codesign --verify 未通过（ad-hoc 环境可忽略；分发前需 Developer ID 签名与公证）" >&2
fi

echo "✅ 构建完成：$APP_BUNDLE"
echo "   启动：open \"$APP_BUNDLE\""
