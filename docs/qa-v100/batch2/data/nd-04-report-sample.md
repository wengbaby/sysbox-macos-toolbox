# SysBox 网络诊断报告

> 本报告在本机生成，未上传任何数据；所有 URL 的查询串、片段与内嵌凭据已遮蔽。

## 1. 采集时间
- 采集时间：2026-12-21 07:36:44
- 主机：macbook-pro.local（macOS 26.5.2）
- 应用版本：0.9.1（Build 8）
- 数据来源：本机只读命令（ifconfig / netstat / scutil / networksetup / dscacheutil / dig）与主动探测

## 2. 接口与 IP
- en0（以太网 / Wi-Fi） · UP·RUNNING · IPv4 192.168.50.66/255.255.255.0 · IPv6 2409:8a1a:3bb5:3c21:148f:4d57:9420:991/64, 2409:8a1a:3bb5:3c21:dd26:5bed:15b8:dd08/64 等 4 个 · MTU 1500 · 默认路由接口
- utun0（VPN 隧道） · UP·RUNNING · IPv4 无 · IPv6 无 · MTU 1500 · 虚拟接口
- utun1（VPN 隧道） · UP·RUNNING · IPv4 无 · IPv6 无 · MTU 1380 · 虚拟接口
- utun2（VPN 隧道） · UP·RUNNING · IPv4 无 · IPv6 无 · MTU 2000 · 虚拟接口
- utun3（VPN 隧道） · UP·RUNNING · IPv4 无 · IPv6 无 · MTU 1000 · 虚拟接口
- utun4（VPN 隧道） · UP·RUNNING · IPv4 无 · IPv6 无 · MTU 1380 · 虚拟接口
- utun5（VPN 隧道） · UP·RUNNING · IPv4 无 · IPv6 无 · MTU 1380 · 虚拟接口
- utun6（VPN 隧道） · UP·RUNNING · IPv4 10.77.77.2/255.255.255.0 · IPv6 无 · MTU 1420 · 虚拟接口

## 3. 默认路由与可疑 TUN 路由
- 默认路由：192.168.50.1 · 接口 en0
- 可疑 TUN / 分裂路由：1 条
  - default → link#26（utun6，flags UCSIg）

## 4. 系统代理配置
- Thunderbolt Bridge：HTTP 127.0.0.1:10808 · HTTPS 同 HTTP · SOCKS 127.0.0.1:10808 · 忽略 4 项
- Wi-Fi：HTTP 127.0.0.1:10808 · HTTPS 同 HTTP · SOCKS 127.0.0.1:10808 · 忽略 4 项
- iPhone USB：HTTP 127.0.0.1:10808 · HTTPS 同 HTTP · SOCKS 127.0.0.1:10808 · 忽略 4 项
- iPhone USB 2：HTTP 127.0.0.1:10808 · HTTPS 同 HTTP · SOCKS 127.0.0.1:10808 · 忽略 4 项
- macbook-pro：HTTP 127.0.0.1:10808 · HTTPS 同 HTTP · SOCKS 127.0.0.1:10808 · 忽略 4 项
- www.totapp.com：HTTP 127.0.0.1:10808 · HTTPS 同 HTTP · SOCKS 127.0.0.1:10808 · 忽略 4 项
- macbook-backup：HTTP 127.0.0.1:10808 · HTTPS 同 HTTP · SOCKS 127.0.0.1:10808 · 忽略 4 项
- Leap VPN：HTTP 127.0.0.1:10808 · HTTPS 同 HTTP · SOCKS 127.0.0.1:10808 · 忽略 4 项

## 5. DNS 配置与解析对照
- Leap VPN：自动（DHCP）
- Thunderbolt Bridge：自动（DHCP）
- Wi-Fi：223.5.5.5
- iPhone USB：自动（DHCP）
- iPhone USB 2：自动（DHCP）
- macbook-backup：自动（DHCP）
- macbook-pro：自动（DHCP）
- www.totapp.com：自动（DHCP）
- 系统解析器（scutil 视角，只读）：
  - #1 223.5.5.5
  - #2 223.5.5.5
  - #3 （无服务器） · local
  - #4 （无服务器） · 254.169.in-addr.arpa
  - #5 （无服务器） · 8.e.f.ip6.arpa
  - #6 （无服务器） · 9.e.f.ip6.arpa
  - #7 （无服务器） · a.e.f.ip6.arpa
  - #8 （无服务器） · b.e.f.ip6.arpa
  - 其余 2 个略
- 系统真实解析（mDNSResponder）example.com：2606:4700:10::6814:179a, 2606:4700:10::ac42:93f3, 104.20.23.154, 172.66.147.243（59 ms）
- 指定上游 DNS @223.5.5.5 example.com A：172.66.147.243, 104.20.23.154（45 ms）

## 6. 六层体检结果与建议修复项
- 本次未执行六层体检（在诊断页开始体检后再导出，报告才会包含逐层结论）

## 附录：本次主动探测
- 连通性：本次未测试
- 公网出口 IP：未查询