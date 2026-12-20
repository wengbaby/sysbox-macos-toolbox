#!/usr/bin/env bash
# AU-01~AU-10 静态契约断言（只读源码，不构建、不改代码）。
# 判据来源：docs/2026-12-20-sysbox-v081-acceptance.md §4（89 条）。
# 退出码：0 = 全部 PASS；1 = 存在 FAIL。INFO 行不计入 PASS/FAIL。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QA="$ROOT/docs/qa-v081"
LOGD="$QA/logs"
REGION=(python3 "$QA/scripts/lib/swift_region.py")
mkdir -p "$LOGD"

CORE="$ROOT/Sources/MacToolboxCore"
APP="$ROOT/Sources/MacToolboxApp"

PASS=0
FAIL=0
ROWS=()

pass() { PASS=$((PASS + 1)); local line; printf -v line '%-4s %-58s %s' 'PASS' "$1" "$2"; ROWS+=("$line"); }
fail() { FAIL=$((FAIL + 1)); local line; printf -v line '%-4s %-58s %s' 'FAIL' "$1" "$2"; ROWS+=("$line"); }
info() { local line; printf -v line '%-4s %-58s %s' 'INFO' "$1" "$2"; ROWS+=("$line"); }

body() { "${REGION[@]}" "$1" "$2" 2>/dev/null; }

# grep_evidence ID CMD... —— 把代码审查类判据的检索命令与输出落 logs/grep-<ID>.txt
grep_evidence() {
  local id="$1"; shift
  {
    printf '$ %s\n' "$*"
    "$@" 2>&1 || printf '(无命中)\n'
  } > "$LOGD/grep-$id.txt"
}

# method_scan_evidence ID FILE METHOD... —— 逐方法体检索 CoreWLAN/XPC 触碰，落 logs/grep-<ID>.txt
method_scan_evidence() {
  local id="$1" file="$2" pattern="$3"; shift 3
  {
    printf '$ region scan %s  (pattern: %s)\n' "$file" "$pattern"
    for fn in "$@"; do
      printf '\n--- %s ---\n' "$fn"
      python3 "$QA/scripts/lib/swift_region.py" "$file" "$fn" 2>/dev/null \
        | grep -En "$pattern" || printf '(无命中)\n'
    done
  } > "$LOGD/grep-$id.txt"
}

# assert_region_present FILE REGION ERE DESC
assert_region_present() {
  local b; b="$(body "$1" "$2")" || { fail "$3" "region $2 不存在"; return; }
  if printf '%s' "$b" | grep -Eq "$3"; then pass "$3" "命中 /$3/"; else fail "$3" "未命中 /$3/"; fi
}

# assert_region_absent FILE REGION ERE DESC
assert_region_absent() {
  local b; b="$(body "$1" "$2")" || { fail "$3" "region $2 不存在"; return; }
  if printf '%s' "$b" | grep -Eq "$3"; then fail "$3" "仍命中 /$3/"; else pass "$3" "0 命中"; fi
}

# assert_region_count FILE REGION ERE WANT DESC
assert_region_count() {
  local want="$4" b n
  b="$(body "$1" "$2")" || { fail "$5" "region $2 不存在"; return; }
  n=$(printf '%s' "$b" | grep -Eoc "$3" || true)
  if [[ "$n" == "$want" ]]; then pass "$5" "count=$n"; else fail "$5" "count=$n (期望 $want)"; fi
}

# assert_file_absent FILE ERE DESC —— 含注释的零引用判定（acceptance 原文口径）
assert_file_absent() {
  if grep -REq "$2" "$1"; then fail "$3" "命中 $(grep -REn "$2" "$1" | head -2 | tr '\n' ' ')"; else pass "$3" "0 命中"; fi
}

# assert_code_absent FILE ERE DESC —— 忽略纯注释行（注释里提到旧字段不算代码引用）
assert_code_absent() {
  local hits
  hits=$(grep -REn "$2" "$1" 2>/dev/null | grep -Ev ':[0-9]+:[[:space:]]*(//|/\*|\*)' || true)
  if [[ -n "$hits" ]]; then fail "$3" "$(printf '%s' "$hits" | head -2 | tr '\n' ' ')"; else pass "$3" "0 代码引用"; fi
}

# assert_file_present FILE ERE DESC
assert_file_present() {
  if grep -REq "$2" "$1"; then pass "$3" "$(grep -REn "$2" "$1" | head -1)"; else fail "$3" "未命中 /$2/"; fi
}

# assert_region_branch_order FILE REGION IF_ERE CALL_ERE DESC —— 区域内 IF 之后 400 字符内出现 CALL
assert_region_branch_order() {
  local f="$1" region="$2" ifre="$3" callre="$4" desc="$5" b out
  b="$(body "$f" "$region")" || { fail "$desc" "region $region 不存在"; return; }
  out=$(python3 - "$ifre" "$callre" "$b" <<'PY'
import re, sys
src = sys.argv[3]
ifre, callre = sys.argv[1], sys.argv[2]
m = re.search(ifre, src)
if not m:
    print("NO_BRANCH")
else:
    window = src[m.end():m.end() + 400]
    print("OK" if re.search(callre, window) else "NO_CALL")
PY
)
  case "$out" in
    OK) pass "$desc" "分支内已回滚" ;;
    NO_BRANCH) fail "$desc" "区域内未找到分支 /$ifre/" ;;
    *) fail "$desc" "分支内未见 /$callre/" ;;
  esac
}

# assert_region_cancel_clean FILE REGION DESC —— 区域内 authorizationCancelled → default 之间无回滚调用
assert_region_cancel_clean() {
  local f="$1" region="$2" desc="$3" b out
  b="$(body "$f" "$region")" || { fail "$desc" "region $region 不存在"; return; }
  out=$(python3 - "$b" <<'PY'
import re, sys
src = sys.argv[1]
m = re.search(r'case \.authorizationCancelled', src)
if not m:
    print("NO_CASE"); raise SystemExit(0)
rest = src[m.end():]
d = rest.find('default:')
seg = rest[:d] if d >= 0 else rest[:200]
print("UNEXPECTED_CALL" if re.search(r'tryRestore\(|restoreDNS\(', seg) else "OK")
PY
)
  case "$out" in
    OK) pass "$desc" "取消分支无回滚调用" ;;
    NO_CASE) fail "$desc" "区域内未见 authorizationCancelled 分支" ;;
    *) fail "$desc" "取消分支出现了回滚调用" ;;
  esac
}

echo "== SysBox v0.8.1 Batch1 静态检查（只读，判据 acceptance §4）=="
echo "root: $ROOT"
echo

# ---------- AU-01（AU01.3 代码审查类）------------
assert_region_absent "$CORE/Audit/AuditLogger.swift" load \
  'String\(data:.*encoding: \.utf8\)' 'AU01.3 load() 不再用可失败 UTF-8 解码'
assert_region_present "$CORE/Audit/AuditLogger.swift" load \
  'String\(decoding:' 'AU01.3 load() 用 String(decoding:as: UTF8.self)'
assert_region_present "$CORE/Audit/AuditLogger.swift" load \
  '(startsMidLine|size > readSize)' 'AU01.2 截断判定（窗口是否从行中间开始）'
assert_region_present "$CORE/Audit/AuditLogger.swift" load \
  '(removeFirst\(\)|dropFirst|firstIndex\(of: *0x0A|firstIndex\(of: *"\\n")' 'AU01.2 丢弃首条残行'
grep_evidence 'AU01.3' bash -c "exec python3 '$QA/scripts/lib/swift_region.py' '$CORE/Audit/AuditLogger.swift' load"

# ---------- AU-02 ----------
assert_region_absent "$CORE/Core/SystemCommand.swift" validatePrivileged \
  'hasPrefix\("/Users/"\)' 'AU02.4 移除 /Users/ 宽前缀'
assert_region_absent "$CORE/Core/SystemCommand.swift" validatePrivileged \
  'contains\("/\.Trash/"\)' 'AU02.5 移除 contains(/.Trash/) 宽校验'
assert_region_present "$CORE/Core/SystemCommand.swift" validatePrivileged \
  'resolvingSymlinksInPath' 'AU02.6 解析软链父目录'
assert_region_present "$CORE/Core/SystemCommand.swift" validatePrivileged \
  'trashRoot' 'AU02.10 显式 trashRoot 唯一真值'
assert_region_present "$CORE/Core/SystemCommand.swift" validatePrivileged \
  'lastPathComponent' 'AU02.9 目标文件名（最后一段）校验'

# ---------- AU-03 ----------
assert_region_branch_order "$CORE/Services/ProxyService.swift" applyBatch \
  'if result\.timedOut' 'tryRestore\(' 'AU03.1 代理超时分支先回滚'
assert_region_branch_order "$CORE/Services/NetworkInfoService.swift" setDNSServers \
  'if result\.timedOut' 'restoreDNS\(' 'AU03.5 DNS 超时分支先回滚'
assert_file_present "$CORE/Services/ProxyService.swift" '回滚' 'AU03.2 代理错误文案含回滚结果'
assert_file_present "$CORE/Services/NetworkInfoService.swift" '回滚|恢复' 'AU03.6 DNS 错误文案含回滚结果'

# ---------- AU-04 ----------
assert_file_absent "$CORE/Services/LaunchItemService.swift" \
  'static let [A-Za-z]*DateFormatter|DateFormatter\(\)' 'AU04.4 无共享 static DateFormatter'
grep_evidence 'AU04.4' grep -REn 'DateFormatter' "$CORE/Services/LaunchItemService.swift"
assert_region_present "$CORE/Services/LaunchItemService.swift" trashDestination \
  '(UUID|uuidString|shortID|batchIndex|sequence)' 'AU04.1 废纸篓目标名带唯一后缀'

# ---------- AU-05 ----------
assert_file_present "$APP/Features/Tools/ToolsView.swift" \
  'withTaskCancellationHandler' 'AU05.4 取消经 withTaskCancellationHandler 桥接'
assert_file_present "$CORE/Services/DiskScanSupport.swift" \
  'noteSkipped' 'AU05.6 跳过计数在 Core（DiskScanControl.noteSkipped）'
assert_file_present "$CORE/Services/DiskScanSupport.swift" \
  'skip(ped)?Count \+= 1' 'AU05.6 跳过计数累加（Core 单一实现）'
assert_file_present "$APP/Features/Tools/ToolsView.swift" '跳过' 'AU05.6 摘要展示跳过数'
assert_file_present "$APP/Features/Tools/ToolsView.swift" \
  'noteSkipped|errorHandler' 'AU05.6 errorHandler 与 resourceValues 两处计入'
assert_file_absent "$APP/Features/Tools/ToolsView.swift" \
  '(class|struct|var|let) ScanFlag' 'AU05.4 旧 App 本地 ScanFlag 已移除'

# ---------- AU-06 ----------
du_ok=$(python3 - "$CORE/Services/DiskCleanupService.swift" "$QA/scripts/lib/swift_region.py" <<'PY'
import subprocess, sys
path, helper = sys.argv[1], sys.argv[2]
body = subprocess.run([sys.executable, helper, path, "parseDuSizes"],
                      capture_output=True, text=True).stdout
if not body:
    print("NO_REGION"); raise SystemExit(0)
idx = body.find('canonicalPath(of: URL(fileURLWithPath:')
h = body.find('hasPrefix(')
print("OK" if 0 <= idx < h else f"ORDER_FAIL(canon={idx}, hasPrefix={h})")
PY
)
if [[ "$du_ok" == OK ]]; then pass 'AU06.1 parseDuSizes 先规范化路径再比前缀' '规范化在 hasPrefix 之前'; else fail 'AU06.1 parseDuSizes 先规范化路径再比前缀' "$du_ok"; fi

# ---------- AU-07 ----------
for fn in join disconnect setPower; do
  assert_region_absent "$CORE/Services/WiFiService.swift" "$fn" \
    'CWWiFiClient|CWInterface' "AU07.1 $fn 主线程不碰 CoreWLAN"
  assert_region_present "$CORE/Services/WiFiService.swift" "$fn" \
    'hardware\.perform' "AU07.3 $fn 走 CoreWLANSession"
done
assert_region_absent "$CORE/Services/WiFiService.swift" requestLocationAuthorization \
  'authorizationStatus' 'AU07.2 定位授权不再同步读 XPC'
method_scan_evidence 'AU07.1' "$CORE/Services/WiFiService.swift" 'CWWiFiClient|CWInterface' join disconnect setPower readCurrent
{
  printf '$ grep -n authorizationStatus %s\n' "$CORE/Services/WiFiService.swift"
  grep -n 'authorizationStatus' "$CORE/Services/WiFiService.swift"
  printf '\n--- requestLocationAuthorization（必须 0 命中）---\n'
  python3 "$QA/scripts/lib/swift_region.py" "$CORE/Services/WiFiService.swift" requestLocationAuthorization \
    | grep -En 'authorizationStatus' || printf '(无命中)\n'
} > "$LOGD/grep-AU07.2.txt"

# ---------- AU-08 ----------
assert_code_absent "$ROOT/Sources" '(menuBarShowCPU|menuBarShowThroughput|historyRetentionDays)' \
  'AU08.1 三个假设置字段/控件零代码引用'
grep_evidence 'AU08.1' grep -REn 'menuBarShowCPU|menuBarShowThroughput|historyRetentionDays' "$ROOT/Sources"
assert_file_present "$CORE/Services/DiskScanSupport.swift" 'SensorFormatting' 'AU08.5 温度格式化下沉 Core（SensorFormatting）'
assert_file_present "$CORE/Services/DiskScanSupport.swift" 'temperatureText' 'AU08.5 温度单一格式化实现'
assert_file_absent "$APP/Features/Tools/ToolsView.swift" 'func sbTemperatureText' 'AU08.5 旧 App 私有格式化已移除'
assert_region_present "$APP/Features/Tools/ToolsView.swift" sensorText \
  '(temperatureUnit|SensorFormatting)' 'AU08.4 传感器文案按设置单位格式化'
assert_region_absent "$APP/Features/Tools/ToolsView.swift" sensorRow \
  'Text\(reading\.displayText\)' 'AU08.4 传感器行不再直接打印恒 °C 文案'

# ---------- AU-09 ----------
assert_file_present "$CORE/Services/ProxyService.swift" 'func applyBatch' 'AU09.1 存在多服务批处理接口 applyBatch'
assert_region_count "$CORE/Services/ProxyService.swift" applyBatch \
  'runPrivilegedBatch\(' 1 'AU09.1 单次提权批处理'
assert_region_count "$CORE/State/ToolboxStore+Actions.swift" applyProxy \
  'proxyService\.apply\(' 1 'AU09.1 applyProxy 只调用一次代理应用'
assert_region_absent "$CORE/State/ToolboxStore+Actions.swift" applyProxy \
  'for .* in services' 'AU09.1 无逐服务循环'
assert_region_cancel_clean "$CORE/Services/ProxyService.swift" applyBatch 'AU09.2 取消授权分支零回滚/零写入'

# ---------- AU-10 ----------
assert_file_absent "$CORE/Core/SystemCommand.swift" 'usleep' 'AU10.1 全文件无 usleep'
grep_evidence 'AU10.1' grep -REn 'usleep' "$CORE/Core/SystemCommand.swift"
assert_region_present "$CORE/Core/SystemCommand.swift" execute \
  'terminationHandler' 'AU10.2 用 terminationHandler 等退出'
assert_region_present "$CORE/Core/SystemCommand.swift" execute \
  'DispatchSemaphore' 'AU10.2 用 DispatchSemaphore 带超时等待'
assert_region_present "$CORE/Core/SystemCommand.swift" execute \
  '(drainRemaining|readDataToEndOfFile)' 'AU10.2 退出后排空剩余缓冲区'

# ---------- 单测清单（INFO，最终以 G2 swift test 为准） ----------
for kw in 'audit|4MB|truncat' 'Trash|trash' 'timedOut|applyTimedOut' 'plist|collision' 'cancel|取消' 'symlink|软链' 'MainActor|WiFi' 'temperatureUnit|fahrenheit' 'batch|批量' '2 ?MB|terminationHandler|largeOutput'; do
  files=$(grep -REl "$kw" "$ROOT/Tests" 2>/dev/null | sed "s|$ROOT/||" | tr '\n' ',')
  info "tests:$kw" "${files:-<未找到>}"
done

for row in "${ROWS[@]}"; do
  printf '%s\n' "$row"
done
echo
echo "PASS=${PASS} FAIL=${FAIL}（INFO 不计入）"
[[ "$FAIL" -eq 0 ]]
