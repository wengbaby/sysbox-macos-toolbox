#!/usr/bin/env bash
# v1.0.0 Batch2 静态契约（ND-01~04 / NR-02~03 + B1/B3 红线）。只读检查，不改代码。
# 判据编号对齐 docs/2026-12-21-sysbox-v100-batch2-acceptance.md。
# 用法：bash docs/qa-v100/scripts/static-checks-batch2.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CORE="$ROOT/Sources/MacToolboxCore"
APP="$ROOT/Sources/MacToolboxApp"
DIAG="$CORE/Services/NetworkDiagnosticsService.swift"
REPAIR="$CORE/Services/NetworkRepairService.swift"
MODELS="$CORE/Models/NetworkDiagnosticsModels.swift"
NETSVC="$CORE/Services/NetworkInfoService.swift"
TAB="$APP/Features/Network/NetworkDiagnosticsTab.swift"
SECTION="$APP/Features/Network/NetworkRepairSection.swift"
DNSVIEW="$APP/Features/Network/NetworkDiagnosticsDNSSection.swift"
IPVIEW="$APP/Features/Network/NetworkPublicIPChannelsCard.swift"
REPORT="$APP/Features/Network/NetworkDiagnosticsReport.swift"
STORE="$CORE/State/ToolboxStore.swift"
ACTIONS="$CORE/State/ToolboxStore+Actions.swift"
CMD="$CORE/Core/SystemCommand.swift"
BASELINE_COMMIT="${BASELINE_COMMIT:-867e66d}"

PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'PASS %-60s %s\n' "$1" "${2:-}"; }
no(){ FAIL=$((FAIL+1)); printf 'FAIL %-60s %s\n' "$1" "${2:-}"; }
has(){ grep -Eq -- "$2" "$1"; }

# ================= ND-01 =================
[[ -f "$DIAG" ]] && ok "ND-01 NetworkDiagnosticsService.swift 存在" || no "ND-01 服务文件"
INIT_BLOCK="$(sed -n '/public init(/,/)/p' "$DIAG" | head -20)"
for dep in executor portProbe fetcher; do
  printf '%s' "$INIT_BLOCK" | grep -q "$dep" && ok "ND-01.1 注入 $dep" || no "ND-01.1 注入 $dep"
done
if grep -q 'runPrivileged' "$DIAG"; then no "B3 诊断服务无 runPrivileged" "$(grep -n 'runPrivileged' "$DIAG" | head -2)"; else ok "B3 诊断服务无 runPrivileged"; fi
LAYERS=$(grep -cE '^\s*case (interfaceAndAddress|routeAndTunnel|proxyChain|dns|gatewayAndHTTPS|rootCause)' "$MODELS" || true)
[[ "$LAYERS" -ge 6 ]] && ok "ND-01.13 六层模型" "$LAYERS" || no "ND-01.13 六层模型" "$LAYERS"
has "$MODELS" 'recommendedRepair' && ok "ND-01.13 recommendedRepair" || no "ND-01.13 recommendedRepair"
has "$MODELS" 'enum NetworkHealthOverall' && ok "ND-01.13 状态枚举" || no "ND-01.13 状态枚举"
if has "$DIAG" 'fe80'; then no "ND-01.2 不使用 link-local 探测" "$(grep -n 'fe80' "$DIAG" | head -2)"; else ok "ND-01.2 不使用 link-local 探测"; fi
has "$DIAG" 'isCancelled|CancellationError|Task.checkCancellation' && ok "ND-01.14 取消检查" || no "ND-01.14 取消检查"
has "$DIAG" 'LocalPortProbing' && ok "ND-01.6 本机端口探活可注入" || no "ND-01.6 端口探活接口"
has "$DIAG" '223.5.5.5' && has "$DIAG" '1.1.1.1' && ok "ND-01.9 双公共 DNS 探测" || no "ND-01.9 双公共 DNS"
if grep -q 'systemResolve' "$DIAG" || grep -q 'dscacheutil' "$NETSVC"; then ok "ND-01.9 系统真实解析"; else no "ND-01.9 系统解析"; fi
has "$DIAG" 'directFetcher' && ok "ND-01.11 直连 HTTPS 探测" || no "ND-01.11 直连探测"

# ================= ND-02 =================
has "$NETSVC" 'func dnsQuery\([^)]*server:' && ok "ND-02.1 dnsQuery(server:)" || no "ND-02.1 dnsQuery(server:)"
if sed -n '/func dnsQuery(/,/^    }/p' "$NETSVC" | grep -q 'isValidDNSServer'; then ok "ND-02.3 server 经 isValidDNSServer"; else no "ND-02.3 server 校验"; fi
if sed -n '/func dnsQuery(/,/^    }/p' "$NETSVC" | grep -Eq '"@"|@\\\('; then ok "ND-02.1 @server 参数拼接"; else no "ND-02.1 @server 拼接"; fi
if grep -Rq -- 'runPrivileged(.dscacheutil' "$CORE"; then no "ND-02.6 dscacheutil 走只读"; else ok "ND-02.6 dscacheutil 只读"; fi
if sed -n '/case .dscacheutil:/,/case .mv:/p' "$CMD" | grep -q 'flushcache'; then ok "ND-02.6 提权 dscacheutil 仍限 -flushcache"; else no "ND-02.6 提权 dscacheutil 形状"; fi
if grep -qE 'SBDNSUpstream|DNS 服务器' "$DNSVIEW" || grep -qE 'SBDNSUpstream|DNS 服务器' "$TAB"; then ok "ND-02 UI 上游选择器"; else no "ND-02 UI 上游选择器"; fi
if grep -qE '系统解析|mDNSResponder' "$DNSVIEW" || grep -qE '系统解析|mDNSResponder' "$TAB"; then ok "ND-02.5 UI 系统解析行"; else no "ND-02.5 UI 系统解析行"; fi

# ================= ND-03 =================
SRC_COUNT=$(sed -n '/public static let sources:/,/]/p' "$NETSVC" | grep -cE 'url:' || true)
[[ "$SRC_COUNT" -ge 2 ]] && ok "ND-03.1 多源 ≥2" "$SRC_COUNT" || no "ND-03.1 多源 ≥2" "$SRC_COUNT"
has "$NETSVC" 'connectionProxyDictionary = \[:\]' && ok "ND-03.4 直连会话显式清空代理" || no "ND-03.4 直连会话"
has "$NETSVC" 'queryDirectAndProxied|directFetcher' && ok "ND-03.4 双栏查询 API" || no "ND-03.4 双栏 API"
if grep -nE 'Timer|\.task \{|onAppear' "$TAB" | grep -q 'publicIP\|queryPublicIP'; then no "ND-03.3 无自动查询" "$(grep -nE 'Timer|\.task|onAppear' "$TAB" | head -3)"; else ok "ND-03.3 无自动查询"; fi
has "$NETSVC" 'SysBox/1.0 \(manual public IP query\)' && ok "ND-03.8 UA 口径" || no "ND-03.8 UA 口径"

# ================= ND-04 =================
[[ -f "$REPORT" ]] && ok "ND-04 报告生成文件存在" || no "ND-04 报告文件"
for kw in '采集时间' '接口' '路由' '代理' 'DNS' '6 层|六层'; do
  grep -qE "$kw" "$REPORT" && ok "ND-04.3 报告节: $kw" || no "ND-04.3 报告节: $kw"
done
has "$REPORT" 'redactURLsForLog' && ok "ND-04.4 复用脱敏" || no "ND-04.4 脱敏"
if grep -rq 'NSSavePanel' "$ROOT/Sources"; then no "ND-04.2 无 NSSavePanel" "$(grep -rn 'NSSavePanel' "$ROOT/Sources" | head -2)"; else ok "ND-04.2 无 NSSavePanel"; fi
if grep -q 'SBPreviewPayload' "$TAB" || grep -q 'SBPreviewPayload' "$REPORT"; then ok "ND-04.2 预览 sheet 范式"; else no "ND-04.2 预览范式"; fi
if grep -rnE 'write\(to:.*(Desktop|Downloads|/tmp)' "$ROOT/Sources" | grep -q .; then no "ND-04.2 无静默写盘"; else ok "ND-04.2 无静默写盘"; fi

# ================= NR-02 =================
[[ -f "$REPAIR" ]] && ok "NR-02 NetworkRepairService.swift 存在" || no "NR-02 服务文件"
BATCH_CALLS=$(grep -c 'runPrivilegedBatch(' "$REPAIR" || true)
[[ "$BATCH_CALLS" -eq 2 ]] && ok "NR-02.3/.11 每路径单批次（2 处调用：一键/动作）" "$BATCH_CALLS" || no "NR-02.3/.11 runPrivilegedBatch 调用数" "$BATCH_CALLS"
if grep -qE 'runPrivileged\(' "$REPAIR"; then no "NR-02.11 无单条 runPrivileged" "$(grep -n 'runPrivileged(' "$REPAIR" | head -2)"; else ok "NR-02.11 无单条 runPrivileged"; fi
if grep -qE 'clearAll|applyBatch|resetDNSToDHCP|flushDNSCache\(\)' "$REPAIR"; then no "B1 不串行既有写入方法" "$(grep -nE 'clearAll|applyBatch|resetDNSToDHCP|flushDNSCache\(\)' "$REPAIR" | head -3)"; else ok "B1 不串行既有写入方法"; fi
has "$REPAIR" 'ProxySnapshot' && grep -qE 'appendSnapshot|saveSnapshots' "$REPAIR" && ok "NR-02.2 快照持久化" || no "NR-02.2 快照持久化"
TUNNEL_TEXT="$(sed -n '/case .tunnelExit:/,/case .renewDHCP:/p' "$REPAIR")"
L_PROXY=$(printf '%s' "$TUNNEL_TEXT" | grep -n 'appendProxyClear' | head -1 | cut -d: -f1)
L_DNS=$(printf '%s' "$TUNNEL_TEXT" | grep -n 'dnsArguments(servers: \[\]' | head -1 | cut -d: -f1)
L_ROUTE=$(printf '%s' "$TUNNEL_TEXT" | grep -n 'PrivilegedCommand(tool: .route' | head -1 | cut -d: -f1)
L_FLUSH=$(printf '%s' "$TUNNEL_TEXT" | grep -n 'appendDNSFlush' | head -1 | cut -d: -f1)
ORDER_OK=1
[[ -n "$L_PROXY" && -n "$L_DNS" && -n "$L_ROUTE" && -n "$L_FLUSH" ]] || ORDER_OK=0
if [[ "$ORDER_OK" -eq 1 ]] && (( L_PROXY < L_DNS && L_DNS < L_ROUTE && L_ROUTE < L_FLUSH )); then ok "NR-02.4 批次顺序 代理→DNS→route→flush" "L$L_PROXY<$L_DNS<$L_ROUTE<$L_FLUSH"; else no "NR-02.4 批次顺序" "proxy=$L_PROXY dns=$L_DNS route=$L_ROUTE flush=$L_FLUSH"; fi
has "$REPAIR" 'allowsFailure: true' && ok "NR-02.4 route allowsFailure" || no "NR-02.4 route allowsFailure"
has "$REPAIR" 'authorizationCancelled' && ok "NR-02.6 取消分支" || no "NR-02.6 取消分支"
has "$REPAIR" 'diagnose\(\)|NetworkDiagnosticsService' && ok "NR-02.8 复测复用同体检" || no "NR-02.8 复测复用"
has "$REPAIR" 'sleep|waitFor|clock' && ok "NR-02.8 可注入等待" || no "NR-02.8 可注入等待"
has "$REPAIR" 'audit|cancelled' && ok "NR-02.9 审计" || no "NR-02.9 审计"
# 一键（tunnelExit）不得含 L3/L4 命令
TUNNEL_BLOCK="$(sed -n '/case .tunnelExit:/,/case .renewDHCP:/p' "$REPAIR")"
if printf '%s' "$TUNNEL_BLOCK" | grep -qE 'killall.*configd|ipconfig'; then no "NR-03.11 一键不重启 configd/不续租"; else ok "NR-03.11 一键不重启 configd/不续租"; fi

# ================= F1/F2 增量（t15 复验） =================
# NR-02.1：冲突提醒必须进入预确认面板（impactItems 组装处引用 conflictWarning）
IMPACT_BLOCK="$(sed -n '/private func impactItems/,/^    }/p' "$SECTION")"
if printf '%s' "$IMPACT_BLOCK" | grep -q 'conflictWarning'; then ok "NR-02.1 确认 Sheet 影响清单含冲突提醒"; else no "NR-02.1 确认 Sheet 冲突提醒"; fi
# ND-03.4：公网 IP 双栏（直连 / 当前通道）
if grep -q '直连' "$IPVIEW" && grep -q '当前通道' "$IPVIEW" && grep -q 'PublicIPChannelsCard' "$TAB"; then ok "ND-03.4 UI 双栏文案"; else no "ND-03.4 UI 双栏文案"; fi
if grep -qE 'publicIPChannels|queryPublicIPChannels|directIP' "$STORE" "$ACTIONS" "$TAB" 2>/dev/null; then ok "ND-03.4 双通道状态/查询接线"; else no "ND-03.4 双通道接线"; fi
# ND-03.5：两值比较提示
if grep -qE '经代理|出口相同|≠|isExitDifferent' "$IPVIEW"; then ok "ND-03.5 两值对比提示"; else no "ND-03.5 两值对比提示"; fi

# ================= NR-03 =================
[[ -f "$SECTION" ]] && ok "NR-03.12 NetworkRepairSection.swift 存在" || no "NR-03.12 NetworkRepairSection.swift"
TAB_LINES=$(wc -l < "$TAB" | tr -d ' ')
[[ "$TAB_LINES" -le 420 ]] && ok "NR-03.12 NetworkDiagnosticsTab ≤420" "$TAB_LINES" || no "NR-03.12 NetworkDiagnosticsTab ≤420" "$TAB_LINES"
has "$TAB" 'case repair|网络修复' && ok "B7 第 4 分段「网络修复」" || no "B7 第 4 分段"
ACTIONS_COUNT=$(grep -cE '^\s*case (clearDeadProxy|flushDNSCache|tunnelExit|renewDHCP|restartNetworkStack)' "$REPAIR" || true)
[[ "$ACTIONS_COUNT" -ge 5 ]] && ok "NR-03.1 五个动作入口" "$ACTIONS_COUNT" || no "NR-03.1 五动作" "$ACTIONS_COUNT"
for kw in 'destructive' 'confirmCheckTitle' 'SSH' 'launchd'; do
  if grep -qE "$kw" "$SECTION" || grep -qE "$kw" "$REPAIR"; then ok "NR-03.3 L4 确认项: $kw"; else no "NR-03.3 L4 确认项: $kw"; fi
done
# L1 文案不得含 L4 级措辞
L1_BLOCK="$(sed -n '/case .l1:/,/case .l2:/p' "$REPAIR")"
if printf '%s' "$L1_BLOCK" | grep -q '全网中断'; then no "NR-03.4 L1 无全网中断措辞"; else ok "NR-03.4 L1 无全网中断措辞"; fi
has "$REPAIR" '风险|riskText' && ok "NR-03.2 风险徽章文案" || no "NR-03.2 风险徽章"
has "$SECTION" '命令|preview' && ok "NR-03.2 命令预览" || no "NR-03.2 命令预览"
if grep -q 'demoBlocked' "$STORE" || grep -q 'demoBlocked' "$ACTIONS"; then ok "NR-03.8 Demo 拦截"; else no "NR-03.8 Demo 拦截"; fi
has "$REPAIR" 'cancelled' && ok "NR-03.9 取消审计" || no "NR-03.9 取消审计"

# ================= 范围红线 =================
if grep -rnE 'pfctl\s+-(d|f|e)' "$ROOT/Sources" | grep -q .; then no "PRD §四 PF 不写入"; else ok "PRD §四 PF 不写入"; fi
if grep -rn 'preferences.plist' "$ROOT/Sources" | grep -q 'removeItem|unlink'; then no "PRD §四 不重置 preferences.plist"; else ok "PRD §四 不重置 preferences.plist"; fi
if grep -rnE 'Timer\.scheduled|NSBackgroundActivity|DispatchSourceTimer' "$ROOT/Sources/MacToolboxCore" | grep -qE 'repair|diagnos'; then no "PRD §四 无后台自愈"; else ok "PRD §四 无后台自愈"; fi
has "$ROOT/Package.swift" '\.package\(' && no "零第三方依赖" || ok "零第三方依赖"

echo
echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]]
