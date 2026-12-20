// axv8/main.swift — v0.8 QA 辅助（**后台模式**）：AX 树 dump / AXPress 点按 / 改窗宽 / 数元素 /
// 写控件值 / 矩形表 / 点按计时 / AX 滚动 / 全屏属性 / 移动窗口 /
// **v0.8 新增**：rows（列表行 y 表，判进程点击不跳滚）/ findtext（轻量命中采样，判 hover 闪烁）/
//             scrollpos（AXScrollBar 值，滚轮吞掉旁证）/ hoverpid（向 pid 定向投递 mouseMoved）。
//
// 后台纪律（用户 2026-12-20 明确约束，必须遵守）：
//   ❌ 禁止：cliclick、System Events keystroke、set frontmost、osascript 激活窗口、CGEvent 移动系统鼠标/键盘。
//   ✅ 允许：`open -g`、CGWindowListCopyWindowInfo、`screencapture -l`（不激活）、
//            AXUIElementPerformAction(AXPress)、AXUIElementSetAttributeValue（改尺寸/位置/值/AXFullScreen）。
//   本工具**只**用 AX API；v0.6 的 raise / type / key / click / scroll(CGEvent) 已删除。
//   只能靠前台完成的判据（⌥←/⌘G 等快捷键）在报告中记为「未验证（后台不可触发）」。
// QA 工具，不属于产品代码；不修改产品文件。
import Foundation
import ApplicationServices
import AppKit

func attr(_ el: AXUIElement, _ key: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(el, key as CFString, &v) == .success ? v : nil
}
func str(_ el: AXUIElement, _ key: String) -> String { (attr(el, key) as? String) ?? "" }
func children(_ el: AXUIElement) -> [AXUIElement] { (attr(el, kAXChildrenAttribute as String) as? [AXUIElement]) ?? [] }
func axValue(_ el: AXUIElement, _ key: String) -> AXValue? {
    // 先验 CFTypeID：某些元素（如分段控件/自定义控件）的属性不是 AXValue，强转会 trap（系统工具页实测 SIGTRAP）。
    guard let raw = attr(el, key), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
    return (raw as! AXValue)
}
func i(_ v: CGFloat) -> Int { v.isFinite ? Int(v.rounded()) : -1 }   // Int(NaN/inf) 会 trap
func frame(_ el: AXUIElement) -> String {
    var pos = CGPoint.zero, size = CGSize.zero
    if let p = axValue(el, kAXPositionAttribute as String) { AXValueGetValue(p, .cgPoint, &pos) }
    if let s = axValue(el, kAXSizeAttribute as String) { AXValueGetValue(s, .cgSize, &size) }
    return "\(i(pos.x)),\(i(pos.y)) \(i(size.width))x\(i(size.height))"
}
func actions(_ el: AXUIElement) -> [String] {
    var names: CFArray?
    AXUIElementCopyActionNames(el, &names)
    return (names as? [String]) ?? []
}
func walkAll(_ el: AXUIElement, _ depth: Int = 1, _ visit: (AXUIElement, Int) -> Bool) {
    guard depth <= 24 else { return }
    if !visit(el, depth) { return }
    for c in children(el) { walkAll(c, depth + 1, visit) }
}

let args = CommandLine.arguments
let pid = pid_t(args.count > 1 ? Int32(args[1]) ?? 0 : 0)
guard pid > 0 else { print("usage: axv8 <pid> dump|press|frame|getframe|count|countmatch|windows|settext|rects|timedpress|timedsettext|confirmtext|axscroll|scrollto|scrollpid|keypid|clickpid|setfullscreen|attrs|move|rows|findtext|scrollpos|offset|hoverpid|scrollsteps [args]"); exit(2) }
let appEl = AXUIElementCreateApplication(pid)
let cmd = args.count > 2 ? args[2] : "dump"
func windows() -> [AXUIElement] { (attr(appEl, kAXWindowsAttribute as String) as? [AXUIElement]) ?? [] }

switch cmd {
case "dump":
    // dump <depth>：输出 AX 树（role/title/desc/value/id/frame/actions）。
    let maxDepth = args.count > 3 ? Int(args[3]) ?? 14 : 14
    var lines: [String] = []
    for (i, w) in windows().enumerated() {
        lines.append("== window \(i) == \(frame(w)) title=«\(str(w, kAXTitleAttribute as String))»")
        walkAll(w, 1) { el, depth in
            guard depth <= maxDepth else { return false }
            let role = str(el, kAXRoleAttribute as String)
            let title = str(el, kAXTitleAttribute as String)
            let desc = str(el, kAXDescriptionAttribute as String)
            let value = (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "")
                .replacingOccurrences(of: "\n", with: "\\n")
            let id = str(el, "AXIdentifier")
            var line = String(repeating: "  ", count: depth) + role
            if !title.isEmpty { line += " title=«\(title)»" }
            if !desc.isEmpty && desc != title { line += " desc=«\(desc)»" }
            if !value.isEmpty && value != title { line += " value=«\(value.prefix(80))»" }
            if !id.isEmpty { line += " id=«\(id)»" }
            if let help = attr(el, "AXHelp") as? String, !help.isEmpty { line += " help=«\(help.prefix(80))»" }
            line += " [\(frame(el))]"
            let acts = actions(el)
            if !acts.isEmpty { line += " actions=\(acts)" }
            lines.append(line)
            return true
        }
    }
    print(lines.joined(separator: "\n"))

case "pressnth":
    // pressnth <needle> <index>：按树序取第 index 个匹配（0 基）执行 AXPress（用于「审计」同时命中侧栏与分段项）。
    let needleN = args.count > 3 ? args[3] : ""
    let idxN = Int(args.count > 4 ? args[4] : "0") ?? 0
    var matchesN: [AXUIElement] = []
    for w in windows() {
        walkAll(w, 1) { el, _ in
            let t = str(el, kAXTitleAttribute as String)
            let d = str(el, kAXDescriptionAttribute as String)
            let id = str(el, "AXIdentifier")
            if !needleN.isEmpty && (t.contains(needleN) || d.contains(needleN) || id == needleN),
               actions(el).contains(kAXPressAction as String) {
                matchesN.append(el)
            }
            return true
        }
    }
    guard idxN < matchesN.count else { print("matches=\(matchesN.count) idx=\(idxN) out of range"); exit(3) }
    let elN = matchesN[idxN]
    let rN = AXUIElementPerformAction(elN, kAXPressAction as CFString)
    print("pressed#\(idxN)/\(matchesN.count): \(str(elN, kAXRoleAttribute as String)) «\(str(elN, kAXTitleAttribute as String).isEmpty ? str(elN, kAXDescriptionAttribute as String) : str(elN, kAXTitleAttribute as String))» result=\(rN.rawValue)")

case "press":
    // press <标题/描述/AXIdentifier 子串>：点按第一个带 AXPress 的匹配元素。
    let needle = args.count > 3 ? args[3] : ""
    var hit = false
    func walkPress(_ el: AXUIElement, _ depth: Int) {
        guard !hit, depth <= 24 else { return }
        let title = str(el, kAXTitleAttribute as String)
        let desc = str(el, kAXDescriptionAttribute as String)
        let id = str(el, "AXIdentifier")
        if !needle.isEmpty && (title.contains(needle) || desc.contains(needle) || id == needle),
           actions(el).contains(kAXPressAction as String) {
            let r = AXUIElementPerformAction(el, kAXPressAction as CFString)
            print("pressed: \(str(el, kAXRoleAttribute as String)) «\(title.isEmpty ? desc : title)» result=\(r.rawValue)")
            hit = true
            return
        }
        for c in children(el) { walkPress(c, depth + 1) }
    }
    for w in windows() where !hit { walkPress(w, 1) }
    if !hit { print("not found: \(needle)") }

case "frame":
    // frame <宽> <高>：设置主窗口尺寸（默认 1180x760）。
    guard let w0 = windows().first else { print("no window"); exit(1) }
    let w = CGFloat(Double(args.count > 3 ? args[3] : "1180") ?? 1180)
    let h = CGFloat(Double(args.count > 4 ? args[4] : "760") ?? 760)
    var size = CGSize(width: w, height: h)
    let v = AXValueCreate(.cgSize, &size)!
    print("set size \(Int(w))x\(Int(h)) result=\(AXUIElementSetAttributeValue(w0, kAXSizeAttribute as CFString, v).rawValue)")

case "getframe":
    for w in windows() { print(frame(w)) }

case "count":
    // count [role 子串]：按 role 统计元素数量（分页行数、toolbar 残留检查）。
    // 例：count AXRow / count AXToolbar
    let needle = args.count > 3 ? args[3] : ""
    var counts: [String: Int] = [:]
    for w in windows() {
        walkAll(w) { el, _ in
            let role = str(el, kAXRoleAttribute as String)
            if needle.isEmpty || role.contains(needle) { counts[role, default: 0] += 1 }
            return true
        }
    }
    if counts.isEmpty { print("no match: \(needle)") }
    for (role, n) in counts.sorted(by: { $0.value > $1.value }) { print("\(role)=\(n)") }

case "windows":
    // windows：AX 窗口 + CGWindowID（供 screencapture -l 使用）。
    let infos = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
    for (i, w) in windows().enumerated() {
        let title = str(w, kAXTitleAttribute as String)
        let match = infos.first { info in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0 else { return false }
            return title.isEmpty || (info[kCGWindowName as String] as? String) == title
        }
        print("ax[\(i)] \(frame(w)) title=«\(title)» cgid=\(match.flatMap { $0[kCGWindowNumber as String] as? Int }.map(String.init) ?? "-")")
    }

case "settext":
    // settext <字段标题/描述/当前值 子串|""> <新文本>：给 SwiftUI TextField 直接写 AXValue（搜索/筛选重置测试）。
    let needle = args.count > 3 ? args[3] : ""
    let text = args.dropFirst(4).joined(separator: " ")
    var done = false
    func walkSet(_ el: AXUIElement, _ depth: Int) {
        guard !done, depth <= 24 else { return }
        let role = str(el, kAXRoleAttribute as String)
        if ["AXTextField", "AXTextArea", "AXSearchField"].contains(role) {
            let title = str(el, kAXTitleAttribute as String)
            let desc = str(el, kAXDescriptionAttribute as String)
            let id = str(el, "AXIdentifier")
            let value = attr(el, kAXValueAttribute as String) as? String ?? ""
            if needle.isEmpty || title.contains(needle) || desc.contains(needle) || id.contains(needle) || value.contains(needle) {
                let r = AXUIElementSetAttributeValue(el, kAXValueAttribute as CFString, text as CFString)
                let readback = attr(el, kAXValueAttribute as String) as? String ?? ""
                print("set \(role) «\(title.isEmpty ? desc : title)» result=\(r.rawValue) readback=«\(readback)»")
                done = true
                return
            }
        }
        for c in children(el) { walkSet(c, depth + 1) }
    }
    for w in windows() where !done { walkSet(w, 1) }
    if !done { print("no text field: \(needle)") }

case "rects":
    // rects <描述/标题/标识 子串>：按子串列元素矩形（制表符分隔，供 geoms.py 复核卡片几何）。
    let needle = args.count > 3 ? args[3] : ""
    for w in windows() {
        walkAll(w, 1) { el, _ in
            let title = str(el, kAXTitleAttribute as String)
            let desc = str(el, kAXDescriptionAttribute as String)
            let id = str(el, "AXIdentifier")
            let val = (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "")
            if !needle.isEmpty && (title.contains(needle) || desc.contains(needle) || id.contains(needle) || val.contains(needle)) {
                var pos = CGPoint.zero, size = CGSize.zero
                if let pv = axValue(el, kAXPositionAttribute as String) { AXValueGetValue(pv, .cgPoint, &pos) }
                if let sv = axValue(el, kAXSizeAttribute as String) { AXValueGetValue(sv, .cgSize, &size) }
                print("\(str(el, kAXRoleAttribute as String))\t\(desc.isEmpty ? title : desc)\t\(i(pos.x))\t\(i(pos.y))\t\(i(size.width))\t\(i(size.height))")
            }
            return true
        }
    }

case "timedpress":
    // timedpress <needle> <期望文本子串> [超时ms]：AXPress 后轮询 AX 直到期望文本出现，打印耗时。
    // 耗时含 AX 轮询与整树遍历开销，属**上界**；内环耗时另用进程内探针（见 checklist §12）。
    let needle = args.count > 3 ? args[3] : ""
    let expect = args.count > 4 ? args[4] : ""
    let timeout = args.count > 5 ? Int(args[5]) ?? 3000 : 3000
    func text(_ el: AXUIElement) -> String {
        str(el, kAXTitleAttribute as String)
            + "\u{1}" + str(el, kAXDescriptionAttribute as String)
            + "\u{1}" + (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "")
            + "\u{1}" + ((attr(el, "AXHelp") as? String) ?? "")
    }
    var target: AXUIElement?
    for w in windows() where target == nil {
        walkAll(w, 1) { el, _ in
            if target == nil {
                let t = str(el, kAXTitleAttribute as String)
                let d = str(el, kAXDescriptionAttribute as String)
                let id = str(el, "AXIdentifier")
                if (t.contains(needle) || d.contains(needle) || id.contains(needle)),
                   actions(el).contains(kAXPressAction as String) {
                    target = el
                }
            }
            return true
        }
    }
    guard let el = target else { print("not found: «\(needle)»"); exit(3) }
    let t0 = DispatchTime.now().uptimeNanoseconds
    let r = AXUIElementPerformAction(el, kAXPressAction as CFString)
    var elapsedUs = -1
    var polls = 0
    while true {
        let us = DispatchTime.now().uptimeNanoseconds - t0
        if Int(us) / 1_000_000 > timeout { break }
        var found = false
        for w in windows() where !found {
            walkAll(w, 1) { e, depth in
                if depth > 20 { return false }
                if !expect.isEmpty && text(e).contains(expect) { found = true; return false }
                return true
            }
        }
        polls += 1
        if found { elapsedUs = Int(DispatchTime.now().uptimeNanoseconds - t0); break }
        usleep(2000)
    }
    let ms = elapsedUs < 0 ? -1 : Double(elapsedUs) / 1_000_000
    print("press=\(r.rawValue) elapsed_ms=\(String(format: "%.1f", ms)) elapsed_us=\(elapsedUs / 1000) polls=\(polls) expect=«\(expect)»")
    if elapsedUs < 0 { exit(4) }

case "countmatch":
    // countmatch <子串>：统计 desc/title/value/help 命中子串的元素数（如 "，PID " → 当前页行数）。
    let needle = args.count > 3 ? args[3] : ""
    var n = 0
    for w in windows() {
        walkAll(w, 1) { el, _ in
            let hay = str(el, kAXTitleAttribute as String)
                + "\u{1}" + str(el, kAXDescriptionAttribute as String)
                + "\u{1}" + (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "")
                + "\u{1}" + ((attr(el, "AXHelp") as? String) ?? "")
            if !needle.isEmpty && hay.contains(needle) { n += 1 }
            return true
        }
    }
    print("\(n)\t«\(needle)»")

case "timedsettext":
    // timedsettext <字段needle> <新文本> <期望子串> [超时ms]：AXValue 写入后轮询，打印耗时（搜索时延，上界）。
    let needle0 = args.count > 3 ? args[3] : ""
    let text0 = args.count > 4 ? args[4] : ""
    let expect0 = args.count > 5 ? args[5] : ""
    let timeout0 = args.count > 6 ? Int(args[6]) ?? 3000 : 3000
    var field: AXUIElement?
    guard let w0 = windows().first else { print("no window"); exit(1) }
    walkAll(w0, 1) { el, _ in
        if field == nil, ["AXTextField", "AXTextArea", "AXSearchField"].contains(str(el, kAXRoleAttribute as String)) {
            let d = str(el, kAXDescriptionAttribute as String)
            let id = str(el, "AXIdentifier")
            if needle0.isEmpty || d.contains(needle0) || id.contains(needle0) { field = el }
        }
        return true
    }
    guard let f = field else { print("no text field: «\(needle0)»"); exit(3) }
    let t0s = DispatchTime.now().uptimeNanoseconds
    let rs = AXUIElementSetAttributeValue(f, kAXValueAttribute as CFString, text0 as CFString)
    var us0 = -1
    var polls0 = 0
    func hay(_ el: AXUIElement) -> String {
        str(el, kAXTitleAttribute as String)
            + "\u{1}" + str(el, kAXDescriptionAttribute as String)
            + "\u{1}" + (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "")
            + "\u{1}" + ((attr(el, "AXHelp") as? String) ?? "")
    }
    while true {
        let us = DispatchTime.now().uptimeNanoseconds - t0s
        if Int(us) / 1_000_000 > timeout0 { break }
        var found = false
        for w in windows() where !found {
            walkAll(w, 1) { e, depth in
                if depth > 20 { return false }
                if !expect0.isEmpty && hay(e).contains(expect0) { found = true; return false }
                return true
            }
        }
        polls0 += 1
        if found { us0 = Int(DispatchTime.now().uptimeNanoseconds - t0s); break }
        usleep(2000)
    }
    let ms0 = us0 < 0 ? -1 : Double(us0) / 1_000_000
    print("settext_result=\(rs.rawValue) elapsed_ms=\(String(format: "%.1f", ms0)) elapsed_us=\(us0 / 1000) polls=\(polls0) expect=«\(expect0)»")
    if us0 < 0 { exit(4) }

case "confirmtext":
    // confirmtext [needle]：对匹配的文本框执行 AXConfirm（等价回车，后台；用于提交搜索）。
    let needle1 = args.count > 3 ? args[3] : ""
    var f1: AXUIElement?
    guard let w1 = windows().first else { print("no window"); exit(1) }
    walkAll(w1, 1) { el, _ in
        if f1 == nil, ["AXTextField", "AXTextArea", "AXSearchField"].contains(str(el, kAXRoleAttribute as String)) {
            let d = str(el, kAXDescriptionAttribute as String)
            let id = str(el, "AXIdentifier")
            if needle1.isEmpty || d.contains(needle1) || id.contains(needle1) { f1 = el }
        }
        return true
    }
    guard let ff = f1 else { print("no text field"); exit(3) }
    print("confirm result=\(AXUIElementPerformAction(ff, "AXConfirm" as CFString).rawValue)")

case "scrollto":
    // scrollto <needle>：对匹配元素执行 AXScrollToVisible（纯 AX，不动系统鼠标；用于让内容滚动 >4pt）。
    let needle2 = args.count > 3 ? args[3] : ""
    var target2: AXUIElement?
    guard let w2 = windows().first else { print("no window"); exit(1) }
    walkAll(w2, 1) { el, _ in
        if target2 == nil {
            let t = str(el, kAXTitleAttribute as String)
            let d = str(el, kAXDescriptionAttribute as String)
            let v = (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "")
            if !needle2.isEmpty, t.contains(needle2) || d.contains(needle2) || v.contains(needle2),
               actions(el).contains("AXScrollToVisible") {
                target2 = el
            }
        }
        return true
    }
    guard let e2 = target2 else { print("not found/unsupported: «\(needle2)»"); exit(3) }
    print("scrollto «\(needle2)» result=\(AXUIElementPerformAction(e2, "AXScrollToVisible" as CFString).rawValue)")

case "scrollpid":
    // scrollpid <lines> [x] [y]：向目标 pid **定向**发滚轮事件（CGEventPostToPid，不激活、不动全局光标）。
    // lines 正=向下滚动。x/y 缺省取最宽 AXScrollArea 的中心（全局坐标），以保证命中内容区。
    let lines3 = Int(args.count > 3 ? args[3] : "5") ?? 5
    var px3: CGFloat = -1, py3: CGFloat = -1
    if args.count > 5, let x = Double(args[4]), let y = Double(args[5]) { px3 = x; py3 = y }
    if px3 < 0 {
        var bestW3: CGFloat = -1
        var bestEl3: AXUIElement?
        if let w3 = windows().first {
            walkAll(w3, 1) { el, _ in
                if str(el, kAXRoleAttribute as String) == "AXScrollArea" {
                    var size = CGSize.zero, pos = CGPoint.zero
                    if let sv = axValue(el, kAXSizeAttribute as String) { AXValueGetValue(sv, .cgSize, &size) }
                    if let pv = axValue(el, kAXPositionAttribute as String) { AXValueGetValue(pv, .cgPoint, &pos) }
                    if size.width > bestW3 { bestW3 = size.width; bestEl3 = el; px3 = pos.x + size.width/2; py3 = pos.y + size.height/2 }
                }
                return true
            }
            _ = bestEl3
        }
    }
    guard px3 >= 0 else { print("no scroll area"); exit(3) }
    let src3 = CGEventSource(stateID: .hidSystemState)
    guard let ev3 = CGEvent(scrollWheelEvent2Source: src3, units: .pixel, wheelCount: 1,
                            wheel1: Int32(-lines3 * 30), wheel2: 0, wheel3: 0) else {
        print("cannot create scroll event"); exit(4)
    }
    ev3.location = CGPoint(x: px3, y: py3)
    ev3.postToPid(pid)
    print("scrollpid lines=\(lines3) at=\(Int(px3)),\(Int(py3))")

case "keypid":
    // keypid <keycode> [cmd|option|cmdoption|ctrl|shift]：向 pid 定向发一次完整按键（不激活）。
    let code3 = CGKeyCode(Int(args.count > 3 ? args[3] : "0") ?? 0)
    var flags3: CGEventFlags = []
    if args.count > 4 {
        switch args[4] {
        case "cmd": flags3 = .maskCommand
        case "option": flags3 = .maskAlternate
        case "cmdoption": flags3 = [.maskCommand, .maskAlternate]
        case "ctrlcmd": flags3 = [.maskControl, .maskCommand]
        case "shift": flags3 = .maskShift
        default: break
        }
    }
    let src4 = CGEventSource(stateID: .hidSystemState)
    if let d3 = CGEvent(keyboardEventSource: src4, virtualKey: code3, keyDown: true),
       let u3 = CGEvent(keyboardEventSource: src4, virtualKey: code3, keyDown: false) {
        d3.flags = flags3; u3.flags = flags3
        d3.postToPid(pid); u3.postToPid(pid)
        print("keypid keycode=\(code3) flags=\(flags3.rawValue)")
    }

case "clickpid":
    // clickpid <x> <y>：向 pid 定向发点击（全局坐标，不移动系统光标、不激活）。
    let cx = Double(args.count > 3 ? args[3] : "0") ?? 0
    let cy = Double(args.count > 4 ? args[4] : "0") ?? 0
    let pt3 = CGPoint(x: cx, y: cy)
    for t3 in [CGEventType.leftMouseDown, .leftMouseUp] {
        if let e3 = CGEvent(mouseEventSource: nil, mouseType: t3, mouseCursorPosition: pt3, mouseButton: .left) {
            e3.postToPid(pid)
        }
    }
    print("clickpid at \(Int(cx)),\(Int(cy))")

case "axscroll":
    // axscroll <up|down|left|right> [次数]：用 AXScroll*ByPage 动作滚动内容区（纯 AX，不动系统鼠标）。
    let dir = args.count > 3 ? args[3] : "down"
    let times = max(1, Int(args.count > 4 ? args[4] : "1") ?? 1)
    let action: String
    switch dir {
    case "up": action = "AXScrollUpByPage"
    case "left": action = "AXScrollLeftByPage"
    case "right": action = "AXScrollRightByPage"
    default: action = "AXScrollDownByPage"
    }
    guard let w0 = windows().first else { print("no window"); exit(1) }
    // 取**最宽**的可滚动区域（内容区），避免命中侧栏自己的滚动视图。
    var bestW: CGFloat = -1
    var target: AXUIElement?
    walkAll(w0, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXScrollArea", actions(el).contains(action) {
            var size = CGSize.zero
            if let sv = axValue(el, kAXSizeAttribute as String) { AXValueGetValue(sv, .cgSize, &size) }
            if size.width > bestW { bestW = size.width; target = el }
        }
        return true
    }
    guard let el = target else { print("no scroll area with \(action)"); exit(3) }
    var ok = 0
    for _ in 0..<times where AXUIElementPerformAction(el, action as CFString) == .success { ok += 1 }
    print("axscroll \(action) ok=\(ok)/\(times)")

case "setfullscreen":
    // setfullscreen <0|1>：写窗口 AXFullScreen 属性（AX 属性写入，非全局键鼠；用于后台验全屏往返）。
    let on4 = (args.count > 3 ? args[3] : "1") != "0"
    guard let w4 = windows().first else { print("no window"); exit(1) }
    let v4 = (on4 ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef
    print("setfullscreen=\(on4) result=\(AXUIElementSetAttributeValue(w4, "AXFullScreen" as CFString, v4).rawValue)")

case "attrs":
    // attrs：列出窗口支持的 AX 属性名（只读；用于判断 AXFullScreen 等能力是否存在，不执行副作用）。
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var names: CFArray?
    AXUIElementCopyAttributeNames(w0, &names)
    let list = (names as? [String]) ?? []
    for n in list { print(n) }

case "move":
    // move <x> <y>：写窗口位置（AX 属性写入，不动系统鼠标）。
    let x = CGFloat(Double(args.count > 3 ? args[3] : "0") ?? 0)
    let y = CGFloat(Double(args.count > 4 ? args[4] : "0") ?? 0)
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var pt = CGPoint(x: x, y: y)
    let v = AXValueCreate(.cgPoint, &pt)!
    print("move \(Int(x)),\(Int(y)) result=\(AXUIElementSetAttributeValue(w0, kAXPositionAttribute as CFString, v).rawValue)")

case "rows":
    // rows [needle]：列内容区（最宽 AXScrollArea）内的 AXButton 行，按 y 排序输出 idx/desc/y/h。
    // 用途：进程/审计点击前后对比同一行 y → 判 scrollOffset 是否变化（v0.8 P0-2）。
    let needleR = args.count > 3 ? args[3] : "，PID "
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var bestW: CGFloat = -1
    var area: AXUIElement?
    walkAll(w0, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXScrollArea" {
            var size = CGSize.zero
            if let sv = axValue(el, kAXSizeAttribute as String) { AXValueGetValue(sv, .cgSize, &size) }
            if size.width > bestW { bestW = size.width; area = el }
        }
        return true
    }
    guard let listArea = area else { print("no scroll area"); exit(3) }
    var rowsOut: [(y: Int, label: String, h: Int)] = []
    walkAll(listArea, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXButton" {
            let d = str(el, kAXDescriptionAttribute as String)
            let label = d.isEmpty ? str(el, kAXTitleAttribute as String) : d
            if needleR.isEmpty || label.contains(needleR) {
                var pos = CGPoint.zero, size = CGSize.zero
                if let pv = axValue(el, kAXPositionAttribute as String) { AXValueGetValue(pv, .cgPoint, &pos) }
                if let sv = axValue(el, kAXSizeAttribute as String) { AXValueGetValue(sv, .cgSize, &size) }
                rowsOut.append((i(pos.y), label.replacingOccurrences(of: "\n", with: " "), i(size.height)))
            }
        }
        return true
    }
    for (n, r) in rowsOut.sorted(by: { $0.y < $1.y }).enumerated() {
        print("\(n)\t\(r.label)\t\(r.y)\t\(r.h)")
    }

case "findtext":
    // findtext <needle>：命中 title/desc/value/help 的元素数与首个命中矩形（轻量轮询用，不打印整树）。
    let needleF = args.count > 3 ? args[3] : ""
    var hits = 0
    var firstFrame = ""
    for w in windows() {
        walkAll(w, 1) { el, _ in
            let hay = str(el, kAXTitleAttribute as String)
                + "\u{1}" + str(el, kAXDescriptionAttribute as String)
                + "\u{1}" + (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "")
                + "\u{1}" + ((attr(el, "AXHelp") as? String) ?? "")
            if !needleF.isEmpty && hay.contains(needleF) {
                hits += 1
                if firstFrame.isEmpty { firstFrame = frame(el) }
            }
            return true
        }
    }
    print("count=\(hits) first=\(firstFrame.isEmpty ? "-" : firstFrame)")

case "scrollpos":
    // scrollpos：列出全部 AXScrollBar 的值与矩形（旁证：滚轮被吞时值不应变化）。
    var any = false
    for w in windows() {
        walkAll(w, 1) { el, _ in
            if str(el, kAXRoleAttribute as String) == "AXScrollBar" {
                let v = (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "-")
                print("AXScrollBar\t\(v)\t[\(frame(el))]")
                any = true
            }
            return true
        }
    }
    if !any { print("no AXScrollBar") }

case "offset":
    // offset：表格滚动区滚动值（0–1，来自 AXScrollBar）+ 首个可见行标签 = A.1/A.5 双重佐证。
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var bestW: CGFloat = -1
    var area: AXUIElement?
    walkAll(w0, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXScrollArea" {
            var size = CGSize.zero
            if let sv = axValue(el, kAXSizeAttribute as String) { AXValueGetValue(sv, .cgSize, &size) }
            if size.width > bestW { bestW = size.width; area = el }
        }
        return true
    }
    guard let listArea = area else { print("no scroll area"); exit(3) }
    var barValue = "none"
    var barFrame = "-"
    var firstRow = "-"
    var firstY = Int.max
    walkAll(listArea, 1) { el, _ in
        let role = str(el, kAXRoleAttribute as String)
        if role == "AXScrollBar", barValue == "none" {
            barValue = (attr(el, kAXValueAttribute as String).map { String(describing: $0) } ?? "none")
            barFrame = frame(el)
        }
        if role == "AXButton" {
            let label = str(el, kAXDescriptionAttribute as String)
            if !label.isEmpty {
                var pos = CGPoint.zero
                if let pv = axValue(el, kAXPositionAttribute as String) { AXValueGetValue(pv, .cgPoint, &pos) }
                if i(pos.y) < firstY { firstY = i(pos.y); firstRow = label.replacingOccurrences(of: "\n", with: " ") }
            }
        }
        return true
    }
    print("scroll_value=\(barValue) bar_frame=\(barFrame) first_row=«\(firstRow)» first_y=\(firstY == Int.max ? -1 : firstY)")

case "hoverpid":
    // hoverpid <x> <y> [ms] [hz]：向 pid **定向**投递 mouseMoved（CGEvent.postToPid，系统光标不动、不激活）。
    // 用途：后台触发 SwiftUI onContinuousHover（v0.8 P0-3）；若目标不响应，报告记「未验证」。
    let hx = Double(args.count > 3 ? args[3] : "0") ?? 0
    let hy = Double(args.count > 4 ? args[4] : "0") ?? 0
    let msH = Int(args.count > 5 ? args[5] : "600") ?? 600
    let hzH = max(1, Int(args.count > 6 ? args[6] : "30") ?? 30)
    let ptH = CGPoint(x: hx, y: hy)
    let srcH = CGEventSource(stateID: .hidSystemState)
    let stepUs = useconds_t(max(1000, 1_000_000 / hzH))
    let endH = Date().addingTimeInterval(Double(msH) / 1000)
    var sent = 0
    while Date() < endH {
        if let ev = CGEvent(mouseEventSource: srcH, mouseType: .mouseMoved, mouseCursorPosition: ptH, mouseButton: .left) {
            ev.postToPid(pid)
            sent += 1
        }
        usleep(stepUs)
    }
    print("hoverpid at=\(Int(hx)),\(Int(hy)) sent=\(sent) duration_ms=\(msH) hz=\(hzH)")

case "rows2":
    // rows2：列出最宽 AXTable 的 AXRow（NSTableView 岛）序号、y、首个单元格标签（判滚动偏移/列对齐）。
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var table: AXUIElement?
    var bestW: CGFloat = -1
    walkAll(w0, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXTable" {
            var size = CGSize.zero
            if let sv = axValue(el, kAXSizeAttribute as String) { AXValueGetValue(sv, .cgSize, &size) }
            if size.width > bestW { bestW = size.width; table = el }
        }
        return true
    }
    guard let t = table else { print("no AXTable"); exit(3) }
    var out: [(Int, String)] = []
    walkAll(t, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXRow" {
            var pos = CGPoint.zero
            if let pv = axValue(el, kAXPositionAttribute as String) { AXValueGetValue(pv, .cgPoint, &pos) }
            let cells = children(el)
            let label = cells.first.map { str($0, kAXDescriptionAttribute as String) } ?? ""
            out.append((i(pos.y), label.replacingOccurrences(of: "\n", with: " ")))
        }
        return true
    }
    for (n, r) in out.sorted(by: { $0.0 < $1.0 }).enumerated() {
        print("\(n)\t\(r.0)\t\(r.1.prefix(60))")
    }

case "selectrow":
    // selectrow <index>：写 AXSelected（等价点选 NSTableView 行）；print 结果 + 选中状态。
    let idx = Int(args.count > 3 ? args[3] : "0") ?? 0
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var table: AXUIElement?
    walkAll(w0, 1) { el, _ in
        if table == nil, str(el, kAXRoleAttribute as String) == "AXTable" { table = el }
        return true
    }
    guard let t = table else { print("no AXTable"); exit(3) }
    var rowsE: [AXUIElement] = []
    walkAll(t, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXRow" { rowsE.append(el) }
        return true
    }
    guard idx < rowsE.count else { print("row out of range \(idx)/\(rowsE.count)"); exit(4) }
    let row = rowsE[idx]
    let r = AXUIElementSetAttributeValue(row, "AXSelected" as CFString, kCFBooleanTrue)
    let sel = (attr(row, "AXSelected") as? Bool) ?? false
    print("selectrow \(idx) result=\(r.rawValue) selected=\(sel)")

case "focuswin":
    // focuswin：把窗口设为 AXMain/AXFocused（不激活 App），再配合 clickpid 测 NSTable 点击。
    guard let w0 = windows().first else { print("no window"); exit(1) }
    let r1 = AXUIElementSetAttributeValue(w0, kAXMainAttribute as CFString, kCFBooleanTrue)
    let r2 = AXUIElementSetAttributeValue(w0, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    print("focuswin main=\(r1.rawValue) focused=\(r2.rawValue)")

case "rightclickpid":
    // rightclickpid <x> <y>：向 pid 定向右键（不移动系统光标），用于 NSTable 上下文菜单。
    let rx = Double(args.count > 3 ? args[3] : "0") ?? 0
    let ry = Double(args.count > 4 ? args[4] : "0") ?? 0
    let pt = CGPoint(x: rx, y: ry)
    for t in [CGEventType.rightMouseDown, .rightMouseUp] {
        if let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: pt, mouseButton: .right) {
            e.postToPid(pid)
        }
    }
    print("rightclickpid at \(Int(rx)),\(Int(ry))")

case "selecttable":
    // selecttable <index>：对 AXTable 写 AXSelectedRows（NSTableView 支持），等价点选一行。
    let idx2 = Int(args.count > 3 ? args[3] : "0") ?? 0
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var table: AXUIElement?
    walkAll(w0, 1) { el, _ in
        if table == nil, str(el, kAXRoleAttribute as String) == "AXTable" { table = el }
        return true
    }
    guard let t = table else { print("no AXTable"); exit(3) }
    var rowsE2: [AXUIElement] = []
    walkAll(t, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXRow" { rowsE2.append(el) }
        return true
    }
    guard idx2 < rowsE2.count else { print("row out of range"); exit(4) }
    let r2 = AXUIElementSetAttributeValue(t, "AXSelectedRows" as CFString, [rowsE2[idx2]] as CFArray)
    print("selecttable \(idx2) result=\(r2.rawValue)")

case "showmenu":
    // showmenu <index>：对 NSTableView 行 perform AXShowMenu（右键菜单），print 结果。
    let idx = Int(args.count > 3 ? args[3] : "0") ?? 0
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var table: AXUIElement?
    walkAll(w0, 1) { el, _ in
        if table == nil, str(el, kAXRoleAttribute as String) == "AXTable" { table = el }
        return true
    }
    guard let t = table else { print("no AXTable"); exit(3) }
    var rowsE: [AXUIElement] = []
    walkAll(t, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXRow" { rowsE.append(el) }
        return true
    }
    guard idx < rowsE.count else { print("row out of range"); exit(4) }
    let acts = actions(rowsE[idx])
    var r = AXUIElementPerformAction(rowsE[idx], "AXShowMenu" as CFString)
    var where_ = "row"
    if r != .success, let cell = children(rowsE[idx]).first {
        r = AXUIElementPerformAction(cell, "AXShowMenu" as CFString)
        where_ = "cell"
    }
    print("showmenu \(idx) actions=\(acts) where=\(where_) result=\(r.rawValue)")

case "scrollsteps":
    // scrollsteps [steps=200] [delayUs=5000]：对内容区 AXScrollBar 连续写 AXValue（0→1→0）。
    // 依据 docs/2026-12-20-sysbox-v08-performance.md §2.2：AXScrollByPage 与 CGEvent 均被拒，
    // 写 AXScrollBar 的 AXValue 可稳定驱动滚动（≈200 次/秒，等效连续滚动），用于 F.1 取 hitch。
    let steps = max(2, Int(args.count > 3 ? args[3] : "200") ?? 200)
    let delayUs = max(0, Int(args.count > 4 ? args[4] : "5000") ?? 5000)
    guard let w0 = windows().first else { print("no window"); exit(1) }
    var bar: AXUIElement?
    var bestX: CGFloat = -1
    walkAll(w0, 1) { el, _ in
        if str(el, kAXRoleAttribute as String) == "AXScrollBar" {
            var pos = CGPoint.zero
            if let pv = axValue(el, kAXPositionAttribute as String) { AXValueGetValue(pv, .cgPoint, &pos) }
            if pos.x > bestX { bestX = pos.x; bar = el }
        }
        return true
    }
    guard let target = bar else { print("no scroll bar"); exit(3) }
    let startVal = (attr(target, kAXValueAttribute as String) as? NSNumber)?.doubleValue ?? 0
    var ok = 0
    func set(_ v: Double) {
        if AXUIElementSetAttributeValue(target, kAXValueAttribute as CFString, NSNumber(value: v)) == .success { ok += 1 }
        if delayUs > 0 { usleep(useconds_t(delayUs)) }
    }
    for i in 1...steps { set(Double(i) / Double(steps)) }
    for i in stride(from: steps - 1, through: 0, by: -1) { set(Double(i) / Double(steps)) }
    let endVal = (attr(target, kAXValueAttribute as String) as? NSNumber)?.doubleValue ?? -1
    print("scrollsteps steps=\(steps) delay_us=\(delayUs) set_ok=\(ok)/\(2 * steps) start=\(String(format: "%.3f", startVal)) end=\(String(format: "%.3f", endVal)) bar_x=\(Int(bestX))")

default:
    print("unknown cmd")
}
