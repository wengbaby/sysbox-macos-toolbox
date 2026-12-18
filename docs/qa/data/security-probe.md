# 安全回归（AC-07 / AC-11 取证）

- 时间：`2026-12-18T19:11:40Z`

## 1. 输入校验（注入字符）

| 输入 | isDiagnosticTargetSafe | 说明 |
| --- | :---: | --- |
| `127.0.0.1; touch /tmp/sysbox_pwn` | 拒绝 | ✓ |
| `127.0.0.1 && touch /tmp/sysbox_pwn` | 拒绝 | ✓ |
| `example.com`touch /tmp/sysbox_pwn`` | 拒绝 | ✓ |
| `$(touch /tmp/sysbox_pwn)` | 拒绝 | ✓ |
| `example.com | tee /tmp/sysbox_pwn` | 拒绝 | ✓ |
| `example.com\n touch /tmp/sysbox_pwn` | 拒绝 | ✓ |
| `-oProxyCommand=touch /tmp/sysbox_pwn` | 拒绝 | ✓ |
| `example.com' ; touch /tmp/sysbox_pwn ; '` | 拒绝 | ✓ |

## 2. 通过诊断服务实际发起（被校验拦截）

- `127.0.0.1; touch /tmp/sysbox_pwn` → 拒绝：rawSummary=目标不合法
- `127.0.0.1 && touch /tmp/sysbox_pwn` → 拒绝：rawSummary=目标不合法
- `example.com`touch /tmp/sysbox_pwn`` → 拒绝：rawSummary=目标不合法
- `$(touch /tmp/sysbox_pwn)` → 拒绝：rawSummary=目标不合法

- `/tmp/sysbox_pwn` 是否被创建：**否**

## 3. 代理编辑器注入

- host `127.0.0.1; rm -rf /tmp/x` → isValidHost=false
- host `evil host` → isValidHost=false
- host `a'b` → isValidHost=false
- host `127.0.0.1` → isValidHost=true
- PAC `http://127.0.0.1:8888/proxy.pac` → isValidPACURL=true
- PAC `file:///tmp/x.pac` → isValidPACURL=true
- PAC `javascript:alert(1)` → isValidPACURL=false
- PAC `http://a"b` → isValidPACURL=false
- port 0 → valid=false
- port 1 → valid=true
- port 65535 → valid=true
- port 65536 → valid=false
- port -1 → valid=false

## 4. 提权命令白名单与引用

- ✓ 允许：/usr/sbin/networksetup -setwebproxystate Wi-Fi on
- ✓ 允许：/bin/launchctl bootstrap gui/501 /Users/x/Library/LaunchAgents/a.plist
- ✗ 拒绝：/bin/launchctl rm -rf / → invalidArgument("launchctl 子命令不在白名单内")
- ✗ 拒绝：/bin/kill -9 1 → invalidArgument("kill 仅允许白名单信号与合法 PID")
- ✓ 允许：/bin/kill -TERM 999999
- ✗ 拒绝：/bin/kill -KILL 0 → invalidArgument("kill 仅允许白名单信号与合法 PID")
- ✓ 允许：/usr/bin/pmset sleepnow
- ✗ 拒绝：/usr/bin/defaults write com.apple.dock x → toolNotAllowed("/usr/bin/defaults")
- ✗ 拒绝：/usr/sbin/netstat -rn → toolNotAllowed("/usr/sbin/netstat")
- ✓ 允许：/usr/bin/killall Finder

### POSIX 单引号引用

- `127.0.0.1` → `'127.0.0.1'`
- `a b` → `'a b'`
- `a'b` → `'a'\''b'`
- `a; rm -rf /` → `'a; rm -rf /'`
- `$(id)` → `'$(id)'`
- AppleScript 转义样例：`do shell script "echo \"hi\"; rm -rf /tmp/x"`

## 5. 网络外发面（默认 0 主动外发）

- 代码中 URLSession 仅出现在 `NetworkInfoService`（公网 IP 查询 / HTTPS 延迟探测）。
- 二者均由用户显式点击触发；`store.publicIP` 初始状态为 `.idle`，不自动查询。
- 当前 publicIP 状态：idle
