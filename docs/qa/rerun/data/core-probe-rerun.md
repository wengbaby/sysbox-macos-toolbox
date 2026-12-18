# MacToolboxCore 真实数据探测（QA 取证）

- 探测时间（UTC）：`2026-12-18T20:48:14Z`
- 宿主：macOS Version 26.5.2 (Build 25F84)，架构 arm64

## 1. 全量刷新

- `refreshAll()` + `refreshQuickActionStates()` 用时：**1.88 s**
- isRefreshing=`false`，lastRefreshAt=`2026-12-18T20:48:16Z`
- errorMessage=`nil`，isDemoMode=`false`

## 2. 进程（PR-01 / AC-03 数据面）

- 进程总数：**1083**
- CPU 有限数值：1083/1083；RSS>0：1082；footprint 有值：748；线程数有值：748
- 用户集合：_accessoryupdater, _analyticsd, _appleevents, _applepay, _assetcache, _audiomxd, _biome, _captiveagent

| PID | 名称 | 用户 | CPU% | RSS | Footprint | 线程 | 受保护 |
| ---: | --- | --- | ---: | ---: | ---: | ---: | :---: |
| 1157 | remotepairingd | wpc | 62.8 | 21.3 MB | 8.0 MB | 6 |  |
| 417 | mDNSResponder | _mdnsresponder | 41.4 | 76.7 MB | nil | nil |  |
| 403 | WindowServer | _windowserver | 40.7 | 529.6 MB | nil | nil | 是 |
| 866 | XprotectService | root | 34.3 | 81.3 MB | nil | nil |  |
| 8990 | com.apple.Virtualization.VirtualMachine | wpc | 28.7 | 3.27 GB | 2.28 GB | 29 |  |
| 82984 | sing-box | wpc | 27.4 | 72.8 MB | 55.7 MB | 27 |  |
| 8951 | com.docker.backend | wpc | 12.2 | 248.7 MB | 129.9 MB | 43 |  |
| 90408 | python3 | wpc | 8.9 | 70.9 MB | 29.6 MB | 19 |  |
| 580 | com.apple.DriverKit-AppleBCMWLAN | _driverkit | 6.8 | 47.6 MB | nil | nil |  |
| 454 | symptomsd | _networkd | 5.4 | 20.4 MB | nil | nil |  |

- 受保护（禁止终止）进程 4 个：launchd(1):PID 1（launchd）受保护，禁止操作；WindowServer(403):系统关键进程 WindowServer 受保护，禁止操作；loginwindow(406):系统关键进程 loginwindow 受保护，禁止操作；sbprobe2(90413):SysBox 自身进程受保护，禁止操作
- launchd(PID 1) 是否在列表：是；WindowServer：存在 pid=403 受保护=true

## 3. 网络吞吐（NW-02 / PR-02）

- 采样 1：rx=1000.5 KB/s tx=290.1 KB/s 接口=7 累计 rx=1.7 MB tx=495.0 KB
- 采样 2（+1.5 s）：rx=1.16 MB/s tx=313.6 KB/s 接口=7 累计 rx=3.4 MB tx=978.0 KB
- 计数变化：**是**；负值：rx<0=false，tx<0=false
- 历史点数：3（上限 120）

- 每进程网速：**available**，19 行，采样于 2026-12-18T20:48:19Z
  - com.docker.back(8951)↓547.0 KB/s ↑10.2 KB/s
  - sing-box(82984)↓251.5 KB/s ↑185.7 KB/s
  - remotepairingd(1157)↓1010 B/s ↑12.2 KB/s

## 4. 系统代理（PX-01 / AC-04 读取面）

- proxyLoaded=`true`，lastProxyError=`nil`，服务数=8

| 服务 | 启用 | HTTP | HTTPS | SOCKS | PAC | WPAD | 例外数 |
| --- | :---: | --- | --- | --- | --- | :---: | ---: |
| Thunderbolt Bridge | 是 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | off | off | 4 |
| Wi-Fi | 是 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | off | off | 4 |
| iPhone USB | 是 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | off | off | 4 |
| iPhone USB 2 | 是 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | off | off | 4 |
| macbook-pro | 是 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | off | off | 4 |
| www.totapp.com | 是 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | off | off | 4 |
| macbook-backup | 是 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | off | off | 4 |
| Leap VPN | 是 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | on 127.0.0.1:10808 | off | off | 4 |

- 方案 Profiles：0 组；快照：0 份；外部变更横幅：无

## 5. Wi-Fi（WF-01 / AC-06 数据面）

- isAvailable=true，定位授权=notDetermined，扫描中=false，扫描结果=0，message=`未授予定位权限：SSID/BSSID 已被系统隐藏（RSSI、信道、速率等指标仍可读）。前往 系统设置 → 隐私与安全性 → 定位服务 授权后恢复显示。`
- 接口：en0，电源=true，已关联=true，ssidRedacted=true
- SSID=`nil`，BSSID=`nil`
- 信道=157，频段=5 GHz，频宽=80 MHz
- RSSI=-70 dBm，Noise=-96 dBm，SNR=26，质量=一般
- 安全=WPA2 Personal，PHY=802.11ac (Wi-Fi 5)，TxRate=650 Mbps
- note=`未授予定位权限：SSID/BSSID 已被系统隐藏（RSSI、信道、速率等指标仍可读）。前往 系统设置 → 隐私与安全性 → 定位服务 授权后恢复显示。`

## 6. 接口 / 路由 / DNS（NW-01~04 / AC-07 数据面）

- networkLoaded=true，接口=30，路由=133，Resolver=10
- 默认路由：192.168.50.1 via en0

| 接口 | IPv4 | 状态 | MAC | MTU | 类型 | 默认 |
| --- | --- | --- | --- | ---: | --- | :---: |
| anpi0 |  | up | 56:fc:5c:31:55:5e | 1500 | Apple 网络 PCI |  |
| anpi1 |  | up | 56:fc:5c:31:55:5f | 1500 | Apple 网络 PCI |  |
| anpi2 |  | up | 56:fc:5c:31:55:60 | 1500 | Apple 网络 PCI |  |
| ap1 |  | up | e2:ed:12:4f:ba:1f | 1500 | 热点接口 |  |
| awdl0 |  | up | fe:78:e7:03:4a:ad | 1500 | Apple 无线直连 |  |
| bridge0 |  | up | 36:1a:4b:af:3f:80 | 1500 | 网桥 |  |
| bridge100 | 192.168.88.2 | up | 5e:e9:1e:e7:27:64 | 1500 | 网桥 |  |
| bridge101 | 10.37.129.2 | up | 5e:e9:1e:e7:27:65 | 1500 | 网桥 |  |
| en0 | 192.168.50.66 | up | 1a:73:ae:ba:f8:1b | 1500 | 以太网 / Wi-Fi | ✓ |
| en1 |  | up | 36:1a:4b:af:3f:80 | 1500 | 以太网 / Wi-Fi |  |
| en2 |  | up | 36:1a:4b:af:3f:84 | 1500 | 以太网 / Wi-Fi |  |
| en3 |  | up | 36:1a:4b:af:3f:88 | 1500 | 以太网 / Wi-Fi |  |

| # | 域 | 名称服务器 | 分域 |
| ---: | --- | --- | :---: |
| 1 |  | 223.5.5.5 |  |
| 2 |  | 223.5.5.5 |  |
| 3 | local |  |  |
| 4 | 254.169.in-addr.arpa |  |  |
| 5 | 8.e.f.ip6.arpa |  |  |
| 6 | 9.e.f.ip6.arpa |  |  |
| 7 | a.e.f.ip6.arpa |  |  |
| 8 | b.e.f.ip6.arpa |  |  |

- 按服务 DNS：
  - Leap VPN：(空)
  - Thunderbolt Bridge：(空)
  - Wi-Fi：223.5.5.5
  - iPhone USB：(空)
  - iPhone USB 2：(空)
  - macbook-backup：(空)
  - macbook-pro：(空)
  - www.totapp.com：(空)

- 路由表中 VPN 隧道条目：38；默认路由条目：11

## 7. 系统工具（DK-01 / BT-01）

- 卷数量：1
  - `Macintosh HD` /：总 1858.19 GB，已用 1738.16 GB，可用 120.03 GB，含可清除 123.07 GB，可清除差值 3.04 GB，快照数 nil
- 电池：80%，电源=AC Power，充电=false，循环=97，健康=80%，温度=31.0℃，功率=0.0 W，状态=正常
- 系统：Mac14,6 / Apple M2 Max / 12 核 / 内存 96.00 GB / macOS 26.5.2 (25F84) / arm64
- 监听端口：72 条；Python:443/TCP, SetappAge:2432/TCP, ControlCe:5000/TCP, adb:5037/TCP, com.docke:5050/TCP
- 内存压力：充裕（free 4.93 GB）
- 防休眠状态：active=false；隐藏文件显示=false

## 8. 启动项（ST-01~05 / AC-01 / AC-02）

- launchItemsLoaded=true，launchItemsError=`nil`，条目=948

| 来源 | 条数 | 系统锁定（只读） |
| --- | ---: | :---: |
| 用户 LaunchAgents | 41 | 否 |
| 全局 LaunchAgents | 7 | 否 |
| 全局 LaunchDaemons | 13 | 否 |
| 系统 LaunchAgents（只读） | 465 | 是 |
| 系统 LaunchDaemons（只读） | 422 | 是 |

- 运行中 463 / 已加载未运行 423 / 已禁用 34 / 孤儿 14
- 登录项（SMAppService）状态：notFound

| Label | 来源 | 状态 | 可写 | 孤儿 |
| --- | --- | --- | :---: | :---: |
| `CrossDesk` | 用户 LaunchAgents | 运行中 | 是 |  |
| `ai.hermes.dashboard` | 用户 LaunchAgents | 运行中 | 是 |  |
| `ai.hermes.gateway` | 用户 LaunchAgents | 运行中 | 是 |  |
| `ai.pachat.listen` | 用户 LaunchAgents | 运行中 | 是 |  |
| `ai.pachat.listen.workbuddy-token-93a0b87c` | 用户 LaunchAgents | 运行中 | 是 |  |
| `com.DigiDNA.iMazing2Mac.Mini` | 用户 LaunchAgents | 已禁用 | 是 |  |
| `com.citrolabs.EgoUpdater.wake` | 用户 LaunchAgents | 已加载未运行 | 是 |  |
| `com.citrolabs.keystone.xpcservice` | 用户 LaunchAgents | 失效/孤儿 | 是 | 是 |
| `com.fayifa.add-watcher` | 用户 LaunchAgents | 运行中 | 是 |  |
| `com.fayifa.tcprelay` | 用户 LaunchAgents | 运行中 | 是 |  |
| `com.google.GoogleUpdater.wake` | 用户 LaunchAgents | 已加载未运行 | 是 |  |
| `com.google.keystone.agent` | 用户 LaunchAgents | 失效/孤儿 | 是 | 是 |
| `com.google.keystone.xpcservice` | 用户 LaunchAgents | 失效/孤儿 | 是 | 是 |
| `com.microsoft.EdgeUpdater.wake` | 用户 LaunchAgents | 已加载未运行 | 是 |  |

## 9. 权限与审计（GL-04）

- isAdminUser=true，adminHelper=未安装（过渡态：使用系统授权对话框），定位=notDetermined，FDA=likelyDenied
- 审计条目 1 条；最近 5 条：
  - `2026-12-18T18:55:14Z` [D1 启动项] 删除用户 LaunchAgent → com.citrolabs.keystone.agent · /Users/wpc/Library/LaunchAgents/com.citrolabs.keystone.agent.plist / success / rollback=rollbackAvailable / L1

## 10. 演示模式（写入隔离）

- setDemoMode(true)：isDemoMode=true，进程=10，启动项=6，接口=3
- 还原：isDemoMode=false，进程=0

## 11. 设置（AppSettings 持久化）

- theme=跟随系统，refreshInterval=2.0s，autoRefresh=true，menuBarCPU=false，menuBarThroughput=false，tempUnit=°C，audit=true，retention=7d，showInternalInterfaces=false

---

探测结束（只读；未写入系统配置）。
