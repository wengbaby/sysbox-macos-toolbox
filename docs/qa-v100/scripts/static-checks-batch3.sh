#!/usr/bin/env bash
# v1.0.0 Batch3 静态契约（NR-04 / NR-05 / AU2-05）+ 拆分/复用红线。只读检查。
# 用法：bash docs/qa-v100/scripts/static-checks-batch3.sh
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
APP="$ROOT/Sources/MacToolboxApp"
CORE="$ROOT/Sources/MacToolboxCore"
TOOLS="$APP/Features/Tools"
TESTS="$ROOT/Tests/MacToolboxCoreTests"
PASS=0; FAIL=0
ok(){ PASS=$((PASS+1)); printf 'PASS %-60s %s\n' "$1" "${2:-}"; }
no(){ FAIL=$((FAIL+1)); printf 'FAIL %-60s %s\n' "$1" "${2:-}"; }

# ================= AU2-05：ToolsView 拆分 =================
for f in ToolsView QuickActionsTab DiskToolsTab BatterySensorsTabs; do
  p="$TOOLS/$f.swift"
  if [[ -f "$p" ]]; then
    n=$(wc -l < "$p" | tr -d ' ')
    LIM=350; [[ "$f" == "ToolsView" ]] && LIM=120
    [[ "$n" -le "$LIM" ]] && ok "AU2-05 $f.swift ≤$LIM" "lines=$n" || no "AU2-05 $f.swift ≤$LIM" "lines=$n"
  else no "AU2-05 $f.swift 存在" MISSING; fi
done
if grep -q 'QuickActionsTab\|DiskToolsTab\|BatterySensorsTabs' "$TOOLS/ToolsView.swift"; then ok "AU2-05 ToolsView 引用 3 个子文件"; else no "AU2-05 ToolsView 子文件引用"; fi
# 4 个 Tab 内容仍在（关键字）
grep -q '快捷\|QuickAction' "$TOOLS/QuickActionsTab.swift" && ok "AU2-05 QuickActions 内容" || no "AU2-05 QuickActions 内容"
grep -q '磁盘\|Disk' "$TOOLS/DiskToolsTab.swift" && ok "AU2-05 Disk 内容" || no "AU2-05 Disk 内容"
grep -qE '电池|传感器|Battery|Sensor' "$TOOLS/BatterySensorsTabs.swift" && ok "AU2-05 电池/传感器内容" || no "AU2-05 电池/传感器内容"

# ================= AU2-05：WiFiService 行为单测 + 注入接缝 =================
if [[ -f "$TESTS/WiFiServiceBehaviorTests.swift" ]]; then
  n=$(grep -c 'func test' "$TESTS/WiFiServiceBehaviorTests.swift" || true)
  [[ "$n" -ge 5 ]] && ok "AU2-05 WiFiService 行为用例 ≥5" "$n" || no "AU2-05 WiFiService 用例 ≥5" "$n"
  for kw in '无接口|noInterface|hardware' '电源|powerOff|power' '隐藏|hidden|SSID' '排序|sort' '失败|error'; do
    grep -qE "$kw" "$TESTS/WiFiServiceBehaviorTests.swift" && ok "AU2-05 覆盖: $kw" || no "AU2-05 覆盖: $kw"
  done
else no "AU2-05 WiFiServiceBehaviorTests.swift 存在" MISSING; fi
grep -q 'protocol WiFiHardwareProviding' "$CORE/Services/WiFiService.swift" && ok "AU2-05 WiFi 硬件注入接缝" || no "AU2-05 WiFi 注入接缝"
grep -q 'init(hardware:' "$CORE/Services/WiFiService.swift" && ok "AU2-05 WiFi 注入 init" || no "AU2-05 WiFi 注入 init"
[[ -f "$TESTS/WiFiNamingTests.swift" ]] && ok "AU2-05 既有 WiFiNamingTests 保留" || no "AU2-05 既有 WiFiNamingTests"

# ================= NR-05：诊断/修复测试套件 =================
NR05="$TESTS/NetworkDiagnosticsAndRepairTests.swift"
if [[ -f "$NR05" ]]; then
  n=$(grep -c 'func test' "$NR05" || true)
  [[ "$n" -ge 10 ]] && ok "NR-05 套件用例 ≥10" "$n" || no "NR-05 套件用例 ≥10" "$n"
  for kw in 'NetworkHealthEvaluator|NetworkDiagnosticsService' 'NetworkRepairService' 'validatePrivileged|SafeProcessRunner'; do
    grep -qE "$kw" "$NR05" && ok "NR-05 复用: $kw" || no "NR-05 复用: $kw"
  done
  # 不得重写第二套白名单常量
  if grep -qE 'repairRouteCIDRs|allowedKillallArguments\s*=' "$NR05"; then no "NR-05 未重写白名单常量"; else ok "NR-05 未重写白名单常量"; fi
else no "NR-05 套件文件存在" MISSING; fi

# ================= NR-04：网络 UI 整合 =================
CARD="$APP/Features/Network/NetworkDiagnosticsHealthCard.swift"
grep -q 'recommendedRepair\|recommendations' "$CARD" && ok "NR-04 体检卡展示推荐修复" || no "NR-04 体检卡推荐修复"
grep -qE 'onRepair|repairAction|focusAction|networkTab = .diagnostics' "$CARD" "$APP/Features/Network/NetworkDiagnosticsTab.swift" 2>/dev/null && ok "NR-04 推荐 → 修复联动" || no "NR-04 推荐修复联动"
grep -qE '网络诊断与修复' "$TOOLS/QuickActionsTab.swift" "$TOOLS/ToolsView.swift" 2>/dev/null && ok "NR-04 快捷工具入口" || no "NR-04 快捷工具入口"
grep -qE 'pendingNetworkTab' "$APP/Shell/AppModel.swift" "$APP/Shell/RootView.swift" "$TOOLS/QuickActionsTab.swift" 2>/dev/null && ok "NR-04 入口跳转（pendingNetworkTab）" || no "NR-04 入口跳转"
# 响应式：新增加固不应引入固定大宽度（>1000）frame
if grep -RqE '\.frame\(width: *[0-9]{4,}' "$APP/Features/Network" "$APP/Features/Tools" 2>/dev/null; then no "NR-04 无超大固定宽度"; else ok "NR-04 无超大固定宽度"; fi

# ================= REG.3 五项补齐 =================
# ① F3：测试代码不得再有并发可变捕获（var requests/requested）
if grep -qE 'var (requests|requested)\b' "$TESTS/V100DiagnosticsTests.swift"; then no "REG.3 F3 测试并发捕获已消除"; else ok "REG.3 F3 测试并发捕获已消除"; fi
# ② F5：Core 侧报告纯函数 builder + App 侧调用层
if grep -Rq 'NetworkDiagnosticsReportBuilder' "$CORE" 2>/dev/null; then ok "REG.3 F5 Core 报告 builder"; else no "REG.3 F5 Core 报告 builder"; fi
if [[ -f "$APP/Features/Network/NetworkDiagnosticsReport.swift" ]]; then ok "REG.3 F5 App 侧报告文件保留"; else no "REG.3 F5 App 侧报告文件保留"; fi
# ③ O-1：出口对比为单按钮 + 文案含「两栏」，且两栏结果独立
IP="$APP/Features/Network/NetworkPublicIPChannelsCard.swift"
BTN=$(grep -c 'SBButton(title:' "$IP" || true)
if [[ "$BTN" -eq 1 ]] && grep -q '查询两栏' "$IP"; then ok "REG.3 O-1 单按钮两栏" "buttons=$BTN"; else no "REG.3 O-1 单按钮两栏" "buttons=$BTN"; fi
grep -q 'publicip-channel-proxied' "$IP" && grep -q 'publicip-channel-direct' "$IP" && ok "O-1 两栏结果独立渲染" || no "O-1 两栏结果独立渲染"
# ④ 六入口：动作枚举 6 个 + 修复卡 6 张
ACT=$(grep -cE '^\s*case (clearDeadProxy|flushDNSCache|tunnelExit|renewDHCP|restartNetworkService|restartNetworkStack)' "$CORE/Services/NetworkRepairService.swift" || true)
[[ "$ACT" -ge 6 ]] && ok "REG.3 六入口枚举" "$ACT" || no "REG.3 六入口枚举" "$ACT"
if grep -Fq 'repair-run-\(action.rawValue)' "$APP/Features/Network/NetworkRepairSection.swift"; then
  ok "REG.3 六入口卡片（allCases 动态生成）"
else
  CARDS=$(grep -c 'repair-run-' "$APP/Features/Network/NetworkRepairSection.swift" || true)
  [[ "$CARDS" -ge 6 ]] && ok "REG.3 六入口卡片" "$CARDS" || no "REG.3 六入口卡片" "$CARDS"
fi
# ⑤ 结转三例映射（测试方法/注释需可定位）
for tag in 'ND-02.8' 'ND-03.6' 'ND-04.6'; do
  if grep -Rq "$tag" "$TESTS"; then ok "REG.3 结转映射 $tag"; else no "REG.3 结转映射 $tag"; fi
done

# ================= 版本与范围 =================
V=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist" 2>/dev/null || echo '?')
[[ "$V" == "1.0.0" ]] && ok "版本 1.0.0" || no "版本 1.0.0" "$V"
grep -q '\.package(' "$ROOT/Package.swift" && no "零第三方依赖" || ok "零第三方依赖"

echo
echo "PASS=$PASS FAIL=$FAIL"
[[ "$FAIL" -eq 0 ]]
