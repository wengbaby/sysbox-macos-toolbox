#!/usr/bin/env bash
# v1.0.0 Batch1 静态契约（AU2-01/02/03/NR-01 + 范围红线）。只读检查，不改代码。
# 判据编号对齐 docs/2026-12-21-sysbox-v100-acceptance.md。
# 用法：bash docs/qa-v100/scripts/static-checks-batch1.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CORE="$ROOT/Sources/MacToolboxCore"
CMD="$CORE/Core/SystemCommand.swift"
VALIDATOR="$CORE/Core/InputValidator.swift"
NETSVC="$CORE/Services/NetworkInfoService.swift"
PARSER="$CORE/Services/PingOutputParser.swift"
NETVIEW="$ROOT/Sources/MacToolboxApp/Features/Network/NetworkView.swift"
DIAGVIEW="$ROOT/Sources/MacToolboxApp/Features/Network/NetworkDiagnosticsTab.swift"
ROOTVIEW="$ROOT/Sources/MacToolboxApp/Shell/RootView.swift"
ACTIONS="$CORE/State/ToolboxStore+Actions.swift"
STORE="$CORE/State/ToolboxStore.swift"
ROUTESVIEW="$ROOT/Sources/MacToolboxApp/Features/Network/NetworkRoutesConnections.swift"
BASELINE="${BASELINE_COMMIT:-054f71a}"
FINAL_MODE="${FINAL_MODE:-0}"  # 1 = v1.0.0 全量回归：Batch2/3 已合法交付 ND/NR 文件，跳过 Batch1 范围红线

PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'PASS %-58s %s\n' "$1" "${2:-}"; }
no(){ FAIL=$((FAIL+1)); printf 'FAIL %-58s %s\n' "$1" "${2:-}"; }
has(){ grep -Eq -- "$2" "$1"; }

PRIV_BLOCK="$(sed -n '/static let privilegedAllowed/,/]/p' "$CMD")"

# ================= AU2-01 =================
if has "$CMD" 'case ping6[[:space:]]*=[[:space:]]*"/sbin/ping6"'; then ok "AU2-01.1 SystemTool.ping6=/sbin/ping6"; else no "AU2-01.1 SystemTool.ping6"; fi
if printf '%s' "$PRIV_BLOCK" | grep -q '\.ping6'; then no "AU2-01.6 ping6 不在 privilegedAllowed" "found .ping6"; else ok "AU2-01.6 ping6 只读（不在 privilegedAllowed）"; fi
if grep -Rn 'runPrivileged(.*\.ping6' "$ROOT/Sources" >/dev/null 2>&1; then no "AU2-01.6 全仓无 runPrivileged(.ping6" "$(grep -Rn 'runPrivileged(.*\.ping6' "$ROOT/Sources" | head -3)"; else ok "AU2-01.6 全仓无 runPrivileged(.ping6"; fi
PING_BODY="$(sed -n '/public func ping(/,/^    }/p' "$NETSVC")"
if printf '%s' "$PING_BODY" | grep -q '\.ping6'; then ok "AU2-01.1 ping 路由到 .ping6"; else no "AU2-01.1 ping 路由 .ping6"; fi
if printf '%s' "$PING_BODY" | grep -q 'isValidIPv6'; then ok "AU2-01 复用 isValidIPv6"; else no "AU2-01 复用 isValidIPv6"; fi
IPV6_ARGS="$(printf '%s' "$PING_BODY" | grep -oE 'isIPv6[[:space:]]*\?[[:space:]]*\[[^]]*\]' | head -1)"
if [[ -n "$IPV6_ARGS" ]]; then
  if printf '%s' "$IPV6_ARGS" | grep -q '\-W'; then no "AU2-01.2 ping6 参数不含 -W" "$IPV6_ARGS"; else ok "AU2-01.2 ping6 参数不含 -W" "$IPV6_ARGS"; fi
else no "AU2-01.2 未定位 IPv6 参数表达式"; fi
if printf '%s' "$PING_BODY" | grep -q '"-W", "1000"'; then ok "AU2-01.3 IPv4 保留 -W 1000"; else no "AU2-01.3 IPv4 -W 1000"; fi
DEF_TIMEOUT="$(printf '%s' "$PING_BODY" | grep -oE 'timeout: TimeInterval = [0-9.]+' | head -1 | grep -oE '[0-9.]+$')"
if [[ -n "$DEF_TIMEOUT" ]] && awk -v t="$DEF_TIMEOUT" 'BEGIN{exit !(t<=15)}'; then ok "AU2-01.2 执行器 timeout 默认 ≤15s" "${DEF_TIMEOUT}s"; else no "AU2-01.2 执行器 timeout" "${DEF_TIMEOUT:-未解析}"; fi
if grep -q 'line.hasPrefix("round-trip")' "$PARSER"; then ok "AU2-01.4 解析器兼容 round-trip std-dev"; else no "AU2-01.4 解析器 std-dev 兼容"; fi

# ================= AU2-02 =================
WUE_LINES="$(grep -n 'waitUntilExit' "$CMD" | grep -v '//' || true)"
WUE_COUNT=$(printf '%s' "$WUE_LINES" | grep -c . || true)
if [[ "$WUE_COUNT" -eq 1 ]]; then
  LN=$(printf '%s' "$WUE_LINES" | cut -d: -f1)
  START=$((LN-8)); [[ $START -lt 1 ]] && START=1
  if sed -n "${START},$((LN))p" "$CMD" | grep -q 'exited.wait'; then ok "AU2-02.4 waitUntilExit 唯一且被 exited.wait 守卫" "L$LN"; else no "AU2-02.4 waitUntilExit 未被守卫" "L$LN"; fi
else no "AU2-02.4 waitUntilExit 出现次数应为 1" "$WUE_COUNT 次：$(printf '%s' "$WUE_LINES" | tr '\n' ' ')"; fi
if grep -q 'DispatchQueue(label: "sysbox.runner' "$CMD" && grep -q 'outQueue.sync' "$CMD" && grep -q 'errQueue.sync' "$CMD"; then ok "AU2-02.5 读写同一串行队列（out/err 各自 sync 排空）"; else no "AU2-02.5 串行队列排水"; fi
if grep -q 'abandoned' "$CMD" && grep -q 'if !abandoned { process.waitUntilExit() }' "$CMD"; then ok "AU2-02.4 SIGKILL 未确认即放弃并跳过 waitUntilExit"; else no "AU2-02.4 abandoned 分支"; fi
if grep -qE '^ *func runForTesting' "$CMD" && ! grep -qE '^ *public func runForTesting' "$CMD"; then ok "AU2-02.10 runForTesting 仍为 internal 接缝"; else no "AU2-02.10 runForTesting 可见性"; fi
SEAMS=$(grep -cE 'func [A-Za-z0-9_]*ForTesting' "$CMD" || true)
if [[ "$SEAMS" -le 2 ]]; then ok "AU2-02.10 测试接缝 ≤2 处" "$SEAMS"; else no "AU2-02.10 测试接缝 ≤2" "$SEAMS"; fi

# ================= AU2-03 =================
for f in "$NETVIEW" "$ROOTVIEW"; do
  if grep -q 'refreshRoutes()' "$f"; then no "AU2-03.2 $(basename "$f") 无 refreshRoutes()" "$(grep -n 'refreshRoutes()' "$f" | tr '\n' ' ')"; else ok "AU2-03.2 $(basename "$f") 无重复 refreshRoutes()"; fi
done
if sed -n '/public func refreshNetwork()/,/^    }/p' "$STORE" | grep -q 'routes()'; then ok "AU2-03.1 refreshNetwork 内含 routes()"; else no "AU2-03.1 refreshNetwork 内含 routes()"; fi
# 相邻重复扫描：refreshNetwork 之后 5 行内出现 refreshRoutes 即命中
NEAR="$(python3 - "$ROOT/Sources" <<'PY'
import re,sys,os
root=sys.argv[1]; hits=[]
for base,_,files in os.walk(root):
    for name in files:
        if not name.endswith('.swift'): continue
        p=os.path.join(base,name)
        lines=open(p,encoding='utf-8',errors='replace').read().splitlines()
        for i,l in enumerate(lines):
            if 'refreshNetwork()' in l:
                window='\n'.join(lines[i+1:i+6])
                if 'refreshRoutes()' in window:
                    hits.append(f"{p}:{i+1}")
print('\n'.join(hits))
PY
)"
if [[ -z "$NEAR" ]]; then ok "AU2-03.2 全仓相邻重复 refreshNetwork→refreshRoutes = 0"; else no "AU2-03.2 全仓相邻重复" "$(echo "$NEAR" | tr '\n' ' ')"; fi
CONN="$(sed -n '/public func runConnectivityChecks/,/^    }/p' "$ACTIONS")"
if printf '%s' "$CONN" | grep -Eq 'async let|withTaskGroup|withThrowingTaskGroup'; then ok "AU2-03.3 连通性并发（async let / TaskGroup）"; else no "AU2-03.3 连通性并发"; fi
if printf '%s' "$CONN" | grep -q 'isTestingConnectivity'; then ok "AU2-03.9 连通性运行态有复位路径"; else no "AU2-03.9 isTestingConnectivity 复位"; fi
if grep -q '取消' "$DIAGVIEW"; then ok "AU2-03.5/.7 诊断页存在取消入口"; else no "AU2-03.5/.7 取消入口"; fi
if grep -qE '\.cancel\(\)' "$DIAGVIEW"; then ok "AU2-03.5 取消调用 Task.cancel()"; else no "AU2-03.5 Task.cancel()"; fi
if grep -qE 'isCancelled' "$DIAGVIEW"; then ok "AU2-03.6 迟到结果按 isCancelled 丢弃"; else no "AU2-03.6 isCancelled 丢弃"; fi
SLEEPS="$(git -C "$ROOT" diff -U0 "$BASELINE" -- "$DIAGVIEW" "$NETVIEW" "$ACTIONS" "$STORE" | grep -E '^\+' | grep -E 'Task\.sleep|usleep' || true)"
if [[ -z "$SLEEPS" ]]; then ok "AU2-03.10 新增诊断路径无 Task.sleep/usleep"; else no "AU2-03.10 新增 sleep" "$(echo "$SLEEPS" | head -3)"; fi
if grep -q 'refreshRoutes()' "$ROUTESVIEW"; then ok "AU2-03 路由页自有 refreshRoutes 保留" "$(grep -c 'refreshRoutes()' "$ROUTESVIEW")"; else no "AU2-03 路由页自有 refreshRoutes 被误删"; fi

# ================= NR-01 =================
if has "$CMD" 'case ipconfig[[:space:]]*=[[:space:]]*"/usr/sbin/ipconfig"'; then ok "NR-01.2 SystemTool.ipconfig"; else no "NR-01.2 SystemTool.ipconfig"; fi
DELTA="$(python3 - "$ROOT" "$BASELINE" <<'PY'
import re,subprocess,sys
root,baseline=sys.argv[1],sys.argv[2]
cur=open(f"{root}/Sources/MacToolboxCore/Core/SystemCommand.swift",encoding='utf-8').read()
old=subprocess.run(["git","-C",root,"show",f"{baseline}:Sources/MacToolboxCore/Core/SystemCommand.swift"],capture_output=True,text=True).stdout
def priv(t):
    m=re.search(r'privilegedAllowed[^=]*=\s*\[(.*?)\]',t,re.S)
    return set(re.findall(r'\.([a-zA-Z0-9_]+)',m.group(1))) if m else set()
a,b=priv(cur),priv(old)
print("added="+",".join(sorted(a-b))+" removed="+",".join(sorted(b-a)))
PY
)"
if [[ "$DELTA" == "added=ipconfig,route removed=" ]]; then ok "NR-01.10 privilegedAllowed 增量恰为 {ipconfig, route}" "$DELTA"; else no "NR-01.10 privilegedAllowed 增量" "$DELTA"; fi
if printf '%s' "$PRIV_BLOCK" | grep -q 'killall'; then ok "NR-01.6 killall 仍在提权白名单"; else no "NR-01.6 killall 提权"; fi
if sed -n '/public static func validatePrivileged/,/MARK: 环境与执行/p' "$CMD" | grep -q 'case .ipconfig'; then ok "NR-01 ipconfig 校验分支"; else no "NR-01 ipconfig 校验分支"; fi
if sed -n '/public static func validatePrivileged/,/MARK: 环境与执行/p' "$CMD" | grep -q 'case .route'; then ok "NR-01 route 校验分支"; else no "NR-01 route 校验分支"; fi
KILLALL_POS=$(grep -c '"-HUP", "mDNSResponder"\|"-TERM", "mDNSResponder"\|"-TERM", "configd"' "$CMD" || true)
if [[ "$KILLALL_POS" -ge 3 ]]; then ok "NR-01.6 killall 三组封闭参数" "$KILLALL_POS 处"; else no "NR-01.6 killall 三组" "$KILLALL_POS"; fi
if grep -q 'setnetworkserviceenabled' "$CMD"; then ok "NR-01.8 networksetup -setnetworkserviceenabled"; else no "NR-01.8 setnetworkserviceenabled"; fi
if grep -qE '\\\\Aen\[0-9\]\{1,2\}\\\\z' "$CMD" "$VALIDATOR"; then ok "NR-01.3 enX 整串锚定"; else no "NR-01.3 enX 整串锚定"; fi
if grep -qE '\\\\Autun\[0-9\]\{1,2\}\\\\z' "$CMD" "$VALIDATOR"; then ok "NR-01.5 utunX 整串锚定"; else no "NR-01.5 utunX 整串锚定"; fi
if grep -q 'repairRouteCIDRs' "$VALIDATOR" && grep -q 'isRepairRouteCIDR' "$CMD" && grep -q '0.0.0.0/1' "$VALIDATOR" && grep -q '198.18.0.0/16' "$VALIDATOR" && grep -q 'Set<String>' "$VALIDATOR"; then ok "NR-01.4 CIDR 封闭集合（4 项 Set 等值）"; else no "NR-01.4 CIDR 封闭集合"; fi
if grep -qE 'SystemTool' "$CMD" && ! sed -n '/public enum SystemTool/,/privilegedAllowed/p' "$CMD" | grep -qE 'case (sh|bash|zsh|osascript|python3?) ='; then ok "NR-01.10 未新增任意执行工具（sh/bash/osascript）"; else no "NR-01.10 任意执行工具"; fi

# ================= 范围红线（Batch2/3 不得提前落位；v1.0.0 FINAL_MODE 跳过） =================
if [[ "$FINAL_MODE" == "1" ]]; then
  printf 'SKIP %-60s %s\n' "X5 范围红线（5 项）" "v1.0.0 FINAL_MODE：Batch2/3 已合法交付 ND/NR 文件与 dnsQuery 扩展"
else
for f in NetworkDiagnosticsService.swift NetworkRepairService.swift NetworkRepairSection.swift NetworkDiagnosticsModels.swift; do
  if [[ -e "$CORE/Services/$f" || -e "$ROOT/Sources/MacToolboxApp/Features/Network/$f" ]]; then no "X5 范围红线：不得存在 $f"; else ok "X5 范围红线：无 $f"; fi
done
if grep -q 'func dnsQuery(_ target: String, type: String)' "$NETSVC"; then ok "X5 dnsQuery 签名未被 ND-02 提前改"; else no "X5 dnsQuery 签名"; fi
if grep -q 'let target = "223.5.5.5"' "$NETSVC" && grep -q 'network.dnsQuery("apple.com", type: "A")' "$NETSVC"; then ok "X5 testPublicDNS 口径未被 ND-01 提前改"; else no "X5 testPublicDNS 口径"; fi
fi
if grep -qE '\.package\(' "$ROOT/Package.swift"; then no "R4 零第三方依赖" "Package.swift 含外部 package"; else ok "R4 零第三方依赖"; fi
echo
echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]]
