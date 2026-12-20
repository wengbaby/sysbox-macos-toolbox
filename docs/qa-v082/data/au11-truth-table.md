# AU-11 权限摘要真值表（PermissionSummary）

来源：`Sources/MacToolboxApp/Shell/PermissionSummary.swift`（requiresAttention / hasUnconfirmed / selfCheck）；
`RootView.accessBadge` 与 `RootView.needsAttention` 均读 `PermissionSummary.requiresAttention`，页头另用 `hasUnconfirmed` 给中性「待确认」。
`selfCheck()` 覆盖 7 组关键组合（.unknown 不告警、denied/notDetermined/likelyDenied 告警、待确认仅在无告警成立），
RootView 启动时 `assert(PermissionSummary.selfCheck(), …)`（debug 构建求值；release 随 assert 编译掉）。

判定定义：`requiresAttention = locationNeedsAttention || fullDiskNeedsAttention`；
`locationNeedsAttention`：unknown/authorized=false，notDetermined/restricted/denied=true；
`fullDiskNeedsAttention`：likelyDenied=true，unknown/likelyGranted=false；
`hasUnconfirmed = !requiresAttention && (location==unknown || fullDisk==unknown)`。

| locationAuthorization | fullDiskAccess | requiresAttention | hasUnconfirmed | 徽章数字 | 页头结论 |
|---|---|---|---|---|---|
| unknown | unknown | false | true | 0 | 待确认 |
| unknown | likelyGranted | false | true | 0 | 待确认 |
| unknown | likelyDenied | true | false | 1 | 需授权 |
| authorized | unknown | false | true | 0 | 待确认 |
| authorized | likelyGranted | false | false | 0 | 权限正常 |
| authorized | likelyDenied | true | false | 1 | 需授权 |
| notDetermined | unknown | true | false | 1 | 需授权 |
| notDetermined | likelyGranted | true | false | 1 | 需授权 |
| notDetermined | likelyDenied | true | false | 1 | 需授权 |
| restricted | unknown | true | false | 1 | 需授权 |
| restricted | likelyGranted | true | false | 1 | 需授权 |
| restricted | likelyDenied | true | false | 1 | 需授权 |
| denied | unknown | true | false | 1 | 需授权 |
| denied | likelyGranted | true | false | 1 | 需授权 |
| denied | likelyDenied | true | false | 1 | 需授权 |

结论：`.unknown` 不再告警；原「徽章告警 + 页头称权限正常」的矛盾组合（unknown × likelyDenied 除外）统一为「待确认」，两处同源。