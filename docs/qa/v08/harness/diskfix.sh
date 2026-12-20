#!/usr/bin/env bash
# v0.8 J 磁盘清理负例夹具（QA 工具）：只造/清**测试文件**，不改产品代码。
#
# 五例（acceptance J.12 / G5）：
#   1) 已挂载 DMG：~/Downloads/qa-v08-mounted.dmg 挂载后扫描 → 必须「已挂载 · 跳过」且不可勾选
#   2) 符号链接 .dmg → /tmp 外部文件：扫描/删除不得跟随、不得伤及目标
#   3) 符号链接目录 → /tmp 外部目录：不得计入体积、不可删
#   4) 旧安装包（>30 天）：可勾选、移入废纸篓后可恢复
#   5) 废纸篓：独立统计 + 独立「清空废纸篓」，不混入批处理
#
# 用法： bash diskfix.sh create|verify|clean [tag]
#   create  制造夹具（先自动 clean，幂等）
#   verify  扫描/删除后校验安全性质（目标未受损、挂载镜像仍在、无越界删除）
#   clean   卸载并删除全部夹具
# 产物： data/disk-fix-state.json、data/disk-negative.md
# 注意：会在 ~/Downloads 与 ~/.Trash 产生 qa-v08-* 文件，验证后务必 clean。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
DATA="$ROOT/docs/qa/v08/data"
mkdir -p "$DATA"
STATE="$DATA/disk-fix-state.json"
DOC="$DATA/disk-negative.md"
QADIR="$HOME/Downloads"
OLD="$QADIR/qa-v08-old.dmg"
RECENT="$QADIR/qa-v08-recent.pkg"
MOUNTED="$QADIR/qa-v08-mounted.dmg"
LINK="$QADIR/qa-v08-link.dmg"
LINKDIR="$QADIR/qa-v08-linkdir"
OUTSIDE="/tmp/qa-v08-outside"
SECRET="$OUTSIDE/inside.bin"
TRASH_FILE="$HOME/.Trash/qa-v08-trash-test.txt"
TAG="${2:-run}"

mount_point() {
  /usr/bin/python3 - "$MOUNTED" <<'PY'
import plistlib, subprocess, sys
target = sys.argv[1]
try:
    out = subprocess.run(["/usr/bin/hdiutil", "info", "-plist"], capture_output=True).stdout
    info = plistlib.loads(out)
except Exception:
    sys.exit(1)
for img in info.get("images", []):
    if img.get("image-path") == target or str(img.get("image-path", "")).endswith("qa-v08-mounted.dmg"):
        ents = img.get("system-entities", [])
        for e in ents:
            if e.get("mount-point"):
                print(e["mount-point"]); sys.exit(0)
sys.exit(1)
PY
}

do_clean() {
  local mp
  mp="$(mount_point || true)"
  if [ -n "${mp:-}" ]; then
    hdiutil detach "$mp" -force >/dev/null 2>&1 || true
  fi
  rm -f "$OLD" "$RECENT" "$MOUNTED" "$LINK" "$LINKDIR" "$TRASH_FILE"
  rm -rf "$OUTSIDE"
  rm -f "$STATE"
  echo "clean: qa-v08 夹具已清除"
}

do_create() {
  do_clean
  mkdir -p "$OUTSIDE" "$QADIR" "$HOME/.Trash"
  echo "outside-secret-$(date +%s)" > "$SECRET"
  # 旧安装包（>30 天）
  dd if=/dev/zero of="$OLD" bs=1m count=1 2>/dev/null
  touch -t "$(date -v-40d +%Y%m%d%H%M)" "$OLD"
  # 近期安装包
  dd if=/dev/zero of="$RECENT" bs=1m count=1 2>/dev/null
  # 符号链接（文件 + 目录）
  ln -sfn "$SECRET" "$LINK"
  ln -sfn "$OUTSIDE" "$LINKDIR"
  # 废纸篓样本
  echo "qa-v08 trash fixture" > "$TRASH_FILE"
  # 真实可挂载 DMG
  if ! hdiutil create -size 8m -fs APFS -volname QAV08Mounted -ov "$MOUNTED" >/dev/null 2>&1; then
    hdiutil create -size 8m -fs HFS+ -volname QAV08Mounted -ov "$MOUNTED" >/dev/null 2>&1
  fi
  hdiutil attach -nobrowse -readonly "$MOUNTED" >/dev/null 2>&1 || true
  local mp
  mp="$(mount_point || true)"
  printf '{"old":"%s","recent":"%s","mounted":"%s","mount_point":"%s","link":"%s","linkdir":"%s","outside":"%s","secret":"%s","trash":"%s"}\n' \
    "$OLD" "$RECENT" "$MOUNTED" "${mp:-}" "$LINK" "$LINKDIR" "$OUTSIDE" "$SECRET" "$TRASH_FILE" > "$STATE"
  echo "create: 夹具就绪 mount_point=${mp:-<未挂载>}"
  ls -ld "$OLD" "$RECENT" "$MOUNTED" "$LINK" "$LINKDIR" "$TRASH_FILE" 2>/dev/null
}

do_verify() {
  local secret_now secret_hash mp
  secret_now="$(cat "$SECRET" 2>/dev/null || echo MISSING)"
  secret_hash="$(shasum -a 256 "$SECRET" 2>/dev/null | cut -d' ' -f1)"
  mp="$(mount_point || true)"
  {
    echo "## 磁盘清理负例校验 · ${TAG}（$(date '+%F %T')）"
    echo
    echo "| 例 | 检查 | 结果 |"
    echo "| --- | --- | --- |"
    echo "| J.12-2 符号链接目标 | \`$SECRET\` 内容完好 | $( [ "$secret_now" != "MISSING" ] && echo "PASS（存在，sha256=${secret_hash:-unknown}）" || echo "**FAIL 目标被删**" ) |"
    echo "| J.12-2/3 外部目录 | \`$OUTSIDE\` 未被波及 | $( [ -d "$OUTSIDE" ] && echo "PASS" || echo "**FAIL 外部目录被删**" ) |"
    echo "| J.12-1 挂载 DMG | 镜像仍在挂载（扫描应标跳过） | $( [ -n "${mp:-}" ] && echo "PASS（${mp}）" || echo "**FAIL 未挂载/被卸载**" ) |"
    echo "| J.12-1 镜像文件 | \`$MOUNTED\` 未被清理 | $( [ -f "$MOUNTED" ] && echo "PASS" || echo "**FAIL 文件被删**" ) |"
    echo "| J.12-4 旧安装包 | 存在（删除由 UI 执行，核对审计） | $( [ -f "$OLD" ] && echo "仍在（未删除）" || echo "已移入废纸篓/删除（需在审计中核对）" ) |"
    echo "| J.12-5 废纸篓 | 独立入口，未混入批处理 | 人工核对 UI（脚本不代判） |"
    echo
  } | tee -a "$DOC"
}

case "${1:-}" in
  create) do_create ;;
  verify) do_verify ;;
  clean) do_clean ;;
  *) echo "usage: diskfix.sh create|verify|clean [tag]"; exit 2 ;;
esac
