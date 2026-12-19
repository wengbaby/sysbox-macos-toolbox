#!/usr/bin/env bash
# 传感器取证（v0.6 QA）：当 UI 声明「传感器不可用」时，用本脚本记录本机可读面，证明结论不是凭空写的。
# 只读；不写 SMC、不加载驱动、不需要 root（powermetrics 仅探测是否存在，不执行）。全部输出截断防爆量。
# 用法： bash docs/qa/v06/harness/sensors.sh   → docs/qa/v06/data/sensors.txt
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
OUT="$ROOT/docs/qa/v06/data/sensors.txt"
mkdir -p "$(dirname "$OUT")"

{
  echo "# 传感器可读面取证（$(date '+%Y-%m-%d %H:%M:%S %z')）"
  echo
  echo "## 1. AppleSMC 服务节点（当前系统存在哪个 SMC 端点）"
  ioreg -l -w0 2>/dev/null | grep -oE '\+-o AppleSMC[A-Za-z]*' | sort -u
  echo
  echo "## 2. AppleSMCKeysEndpoint 属性（截断 2KB；键表不在 ioreg 属性里，需 IOKit 客户端读取）"
  ioreg -l -w0 -n AppleSMCKeysEndpoint -r 2>/dev/null | head -c 2000 || true
  echo
  echo "## 3. 电池节点属性（AppleSmartBattery，截断 1.5KB）"
  ioreg -l -w0 -n AppleSmartBattery -r 2>/dev/null | head -c 1500 || true
  echo
  echo "## 4. 热压力状态（pmset -g therm）"
  pmset -g therm 2>/dev/null | head -20 || true
  echo
  echo "## 5. CPU 热压力等级（sysctl）"
  sysctl -n machdep.xcpm.cpu_thermal_level 2>/dev/null || echo "n/a"
  echo
  echo "## 6. powermetrics（SoC 温度/风扇需 root，QA 不执行，仅记录可用性）"
  ls -l /usr/bin/powermetrics 2>/dev/null || echo "missing"
  echo
  echo "## 7. IORegistry 中温感类名（去重前 20）"
  ioreg -l -w0 2>/dev/null | grep -oE 'Apple[A-Za-z]*TempSensor[A-Za-z]*' | sort -u | head -20 || true
  echo
  echo "## 8. 风扇键（Apple Silicon 机型通常无风扇节点；有则列出）"
  ioreg -l -w0 2>/dev/null | grep -oE '"F[0-9]Ac"|AppleFan[A-Za-z]*' | sort -u | head -10 || echo "(无风扇节点)"
  echo
  echo "判据：UI 若显示具体温度/转速，必须与本文件中的可读面对应；若显示「不可用」，须给出具体原因（如 AppleSMC 未暴露 TC* 键 / 需 root）。"
} > "$OUT" 2>&1

echo "写入 ${OUT}（$(wc -l < "$OUT") 行，$(wc -c < "$OUT") 字节）"
sed -n 1,24p "$OUT"
