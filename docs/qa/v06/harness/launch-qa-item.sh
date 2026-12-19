#!/usr/bin/env bash
# 启动项 QA 夹具（可逆、无害）：在 ~/Library/LaunchAgents 下创建/清理 QA 专用测试项。
#
# 用法：
#   bash docs/qa/v06/harness/launch-qa-item.sh create orphan   # 引用不存在程序 → 验证「失效项」识别
#   bash docs/qa/v06/harness/launch-qa-item.sh create ok       # /bin/echo，RunAtLoad=false
#   bash docs/qa/v06/harness/launch-qa-item.sh list            # 列出 QA 夹具
#   bash docs/qa/v06/harness/launch-qa-item.sh cleanup <label> # bootout + 删 plist（应用删除后通常已不存在）
#
# 安全边界：只操作 com.sysbox.qa.v06.* 前缀的 plist；RunAtLoad=false 不产生常驻进程；
#          绝不触碰用户真实启动项，也不使用「删除全部失效项」以外的全量操作。
set -uo pipefail

AG="$HOME/Library/LaunchAgents"
mkdir -p "$AG"
cmd="${1:-create}"

case "$cmd" in
  create)
    kind="${2:-orphan}"
    label="com.sysbox.qa.v06.$(date +%s)"
    plist="$AG/$label.plist"
    if [ "$kind" = "orphan" ]; then
      prog="/nonexistent/sysbox-qa-$label"
    else
      prog="/bin/echo"
    fi
    cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$prog</string><string>sysbox-qa</string></array>
  <key>RunAtLoad</key><false/>
</dict>
</plist>
EOF
    plutil -lint "$plist" >/dev/null || { echo "plist 校验失败"; exit 1; }
    echo "label=$label"
    echo "path=$plist"
    ;;
  list)
    ls -1 "$AG"/com.sysbox.qa.v06.*.plist 2>/dev/null || echo "(无 QA 夹具)"
    ;;
  cleanup)
    label="${2:?usage: cleanup <label>}"
    case "$label" in
      com.sysbox.qa.v06.*) ;;
      *) echo "拒绝：只清理 com.sysbox.qa.v06.* 前缀"; exit 2 ;;
    esac
    launchctl bootout "gui/$(id -u)/$label" >/dev/null 2>&1 || true
    rm -f "$AG/$label.plist"
    echo "已清理 $label"
    ;;
  *)
    echo "unknown: $cmd"; exit 2 ;;
esac
