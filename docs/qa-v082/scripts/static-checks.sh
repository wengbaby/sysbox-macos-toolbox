#!/usr/bin/env bash
# AU-11~AU-18 静态契约断言（只读源码；实现前为基线红灯，实现后应全 PASS）。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
QA="$ROOT/docs/qa-v082"
LOGD="$QA/logs"
REGION=(python3 "$QA/scripts/lib/swift_region.py")
mkdir -p "$LOGD"

CORE="$ROOT/Sources/MacToolboxCore"
APP="$ROOT/Sources/MacToolboxApp"

PASS=0
FAIL=0
ROWS=()

pass() { PASS=$((PASS + 1)); local l; printf -v l '%-4s %-56s %s' 'PASS' "$1" "$2"; ROWS+=("$l"); }
fail() { FAIL=$((FAIL + 1)); local l; printf -v l '%-4s %-56s %s' 'FAIL' "$1" "$2"; ROWS+=("$l"); }
info() { local l; printf -v l '%-4s %-56s %s' 'INFO' "$1" "$2"; ROWS+=("$l"); }

body() { "${REGION[@]}" "$1" "$2" 2>/dev/null; }

grep_evidence() {
  local id="$1"; shift
  { printf '$ %s\n' "$*"; "$@" 2>&1 || printf '(无命中)\n'; } > "$LOGD/grep-$id.txt"
}

assert_region_present() {
  local b; b="$(body "$1" "$2")" || { fail "$3" "region $2 不存在"; return; }
  if printf '%s' "$b" | grep -Eq "$3"; then pass "$3" "命中 /$3/"; else fail "$3" "未命中 /$3/"; fi
}
assert_region_absent() {
  local b; b="$(body "$1" "$2")" || { fail "$3" "region $2 不存在"; return; }
  if printf '%s' "$b" | grep -Eq "$3"; then fail "$3" "仍命中 /$3/"; else pass "$3" "0 命中"; fi
}
assert_region_count() {
  local want="$4" b n
  b="$(body "$1" "$2")" || { fail "$5" "region $2 不存在"; return; }
  n=$(printf '%s' "$b" | grep -Eoc "$3" || true)
  [[ "$n" == "$want" ]] && pass "$5" "count=$n" || fail "$5" "count=$n (期望 $want)"
}
assert_file_absent() {
  if grep -REq "$2" "$1"; then fail "$3" "命中 $(grep -REn "$2" "$1" | head -2 | tr '\n' ' ')"; else pass "$3" "0 命中"; fi
}
assert_file_present() {
  if grep -REq "$2" "$1"; then pass "$3" "$(grep -REn "$2" "$1" | head -1)"; else fail "$3" "未命中 /$2/"; fi
}

echo "== SysBox v0.8.2 Batch2 静态检查（只读）=="
echo "root: $ROOT"
echo

# ---------- AU-11 权限徽章同源 ----------
ROOTVIEW="$APP/Shell/RootView.swift"
assert_region_present "$ROOTVIEW" accessBadge '(requiresAttention|permissionSummary)' 'AU11.1 accessBadge 使用共享判定'
assert_region_absent "$ROOTVIEW" accessBadge '!= \.likelyGranted' 'AU11.1 accessBadge 不再用 != likelyGranted'
assert_region_present "$ROOTVIEW" needsAttention '(requiresAttention|permissionSummary)' 'AU11.1 needsAttention 使用共享判定'
assert_region_absent "$ROOTVIEW" needsAttention '== \.likelyDenied' 'AU11.1 needsAttention 不再单独判 denied'
grep_evidence AU11.1 grep -REn 'requiresAttention|permissionSummary|fullDiskAccess' "$ROOTVIEW"

# ---------- AU-12 已退出 PID 清理 ----------
STORE="$CORE/State/ToolboxStore.swift"
assert_region_present "$STORE" refreshProcesses 'pruneSuspendedPIDs\(' 'AU12.1 refreshProcesses 调用 pruneSuspendedPIDs'
assert_region_present "$STORE" pruneSuspendedPIDs '(formIntersection|intersection|filter)' 'AU12.1 pruneSuspendedPIDs 保留运行中 PID'
grep_evidence AU12.1 grep -nE 'suspendedPIDs|formIntersection' "$STORE"

# ---------- AU-13 URLSession 释放 ----------
NET="$CORE/Services/NetworkInfoService.swift"
assert_file_present "$NET" '(finishTasksAndInvalidate|static let .*[Ss]ession)' 'AU13.1 临时会话有释放或复用静态会话'
api_ok=$(python3 - "$NET" "$QA/scripts/lib/swift_region.py" <<'PY'
import subprocess, sys
path, helper = sys.argv[1], sys.argv[2]
src = open(path, encoding="utf-8").read()
if "URLSession(configuration:" not in src:
    print("NO_TEMP_SESSION"); raise SystemExit(0)
ok = True
for fn in ("query", "testHTTPS"):
    out = subprocess.run([sys.executable, helper, path, fn], capture_output=True, text=True).stdout
    if out and "URLSession(configuration:" in out and "invalidate" not in out and "sharedSession" not in out:
        ok = False
print("OK" if ok else "LEAK_RISK")
PY
)
[[ "$api_ok" == OK ]] && pass 'AU13.1 每次新建会话均已释放' '会话区含 invalidate 或复用' || fail 'AU13.1 每次新建会话均已释放' "$api_ok"
grep_evidence AU13.1 grep -nE 'URLSession|invalidate|sharedSession' "$NET"

# ---------- AU-14 ⌘R 当前页 + refreshAll 并发 ----------
APPFILE="$APP/Shell/SysBoxApp.swift"
assert_file_present "$APPFILE" 'refreshToken' 'AU14.1 ⌘R 走 refreshToken'
cmdr_ok=$(python3 - "$APPFILE" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
m = re.search(r'keyboardShortcut\("r", modifiers: \.command\)', src)
print("NO_CMDR" if not m else ("BLOCK_LEAK" if re.search(r'refreshAll\(', src[max(0,m.start()-320):m.start()]) else "OK"))
PY
)
[[ "$cmdr_ok" == OK ]] && pass 'AU14.1 ⌘R 块内不调用 refreshAll' '仅刷新当前页' || fail 'AU14.1 ⌘R 块内不调用 refreshAll' "$cmdr_ok"
assert_file_present "$APPFILE" '全部刷新' 'AU14.4 保留显式全部刷新入口'
assert_file_present "$APPFILE" 'modifiers: \[\.command, \.shift\]' 'AU14.4 全部刷新使用 ⇧⌘R'
assert_region_present "$STORE" refreshAll '(withTaskGroup|async let)' 'AU14.3 refreshAll 并发刷新'
grep_evidence AU14 grep -nE 'refreshToken|refreshAll|keyboardShortcut\("r"' "$APPFILE" "$STORE"

# ---------- AU-15 回滚单条审计 + 按 id 出栈 ----------
ACT="$CORE/State/ToolboxStore+Actions.swift"
au15_ok=$(python3 - "$ACT" "$QA/scripts/lib/swift_region.py" <<'PY'
import subprocess, sys
path, helper = sys.argv[1], sys.argv[2]
body = subprocess.run([sys.executable, helper, path, "rollbackToSnapshot"], capture_output=True, text=True).stdout
if not body:
    print("NO_REGION"); raise SystemExit(0)
success = body.split("} catch", 1)[0]
print("OK" if success.count("recordAudit(") == 1 else f"SUCCESS_AUDITS={success.count('recordAudit(')}")
PY
)
[[ "$au15_ok" == OK ]] && pass 'AU15.1 回滚成功路径仅 1 条审计' 'success branch=1' || fail 'AU15.1 回滚成功路径仅 1 条审计' "$au15_ok"
assert_region_count "$ACT" rollbackLastProxyChange 'recordAudit\(' 0 'AU15.1 rollbackLastProxyChange 不再重复审计'
assert_region_present "$ACT" rollbackLastProxyChange '(filter \{ \$0\.id !=|removeAll \{ \$0\.id ==)' 'AU15.2 按 id 移除快照'
assert_region_absent "$ACT" rollbackLastProxyChange 'dropLast\(\)' 'AU15.2 不再用旧数组 dropLast 覆盖'
grep_evidence AU15.1 grep -nE 'rollbackLastProxyChange|recordAudit|dropLast|proxySnapshots' "$ACT"

# ---------- AU-16 600 裁剪 + 0600 rename ----------
AUDIT="$CORE/Audit/AuditLogger.swift"
assert_file_present "$AUDIT" 'trimThreshold' 'AU16.2 平摊裁剪阈值存在'
assert_file_present "$AUDIT" '600' 'AU16.2 阈值 600'
assert_region_present "$AUDIT" compact 'rename\(' 'AU16.3 原子 rename 替换'
assert_region_present "$AUDIT" compact '0o600' 'AU16.3 临时文件 0600'
grep_evidence AU16 grep -nE 'maxEntries|600|rename|0o600|chmod' "$AUDIT"

# ---------- AU-17 三组单测 ----------
T="$ROOT/Tests/MacToolboxCoreTests"
for f in QuickActionServiceTests WiFiNamingTests PublicIPServiceTests; do
  if [[ -f "$T/$f.swift" ]]; then pass "AU17 $f 存在" "$(grep -c 'func test' "$T/$f.swift") 例"; else fail "AU17 $f 存在" '文件不存在'; fi
done
assert_file_present "$T" '(URLProtocol|HTTPFetcher|fetcher)' 'AU17 测试不依赖真实网络'
grep_evidence AU17 grep -REl 'QuickAction|WiFi|PublicIP' "$T"

# ---------- AU-18 死代码零引用 ----------
for sym in 'deletePrivilegedItem\(' 'togglePrivilegedItem\(' 'deletionNotAvailableInTransitionState' 'setStateCommand' 'defaultRouteIPv6'; do
  if grep -REq "$sym" "$ROOT/Sources"; then fail "AU18 ${sym%\(} 零引用" "仍命中 $(grep -REn "$sym" "$ROOT/Sources" | head -1)"; else pass "AU18 ${sym%\(} 零引用" '0 命中'; fi
done
grep_evidence AU18 grep -REn 'deletePrivilegedItem|togglePrivilegedItem|deletionNotAvailableInTransitionState|setStateCommand|defaultRouteIPv6' "$ROOT/Sources"

for row in "${ROWS[@]}"; do printf '%s\n' "$row"; done
echo
echo "PASS=${PASS} FAIL=${FAIL}（INFO 不计入）"
[[ "$FAIL" -eq 0 ]]
