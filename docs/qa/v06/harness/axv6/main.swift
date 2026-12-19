// axv6/main.swift — v0.6 QA 辅助：AX 树 dump / 按标题点按 / 改窗宽 / 数元素 / 输入文本 / 按键 / 列窗口。
// 复用 docs/qa/polish/harness/ax/main.swift 的取属性方式，仅补充分页与顶部栏检查需要的命令。
// QA 工具，不属于产品代码；只读取界面或等价用户输入。
import Foundation
import ApplicationServices
import AppKit

func attr(_ el: AXUIElement, _ key: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(el, key as CFString, &v) == .success ? v : nil
}
func str(_ el: AXUIElement, _ key: String) -> String { (attr(el, key) as? String) ?? "" }
func children(_ el: AXUIElement) -> [AXUIElement] { (attr(el, kAXChildrenAttribute as String) as? [AXUIElement]) ?? [] }
func frame(_ el: AXUIElement) -> String {
    var pos = CGPoint.zero, size = CGSize.zero
    if let p = attr(el, kAXPositionAttribute as String) as! AXValue? { AXValueGetValue(p, .cgPoint, &pos) }
    if let s = attr(el, kAXSizeAttribute as String) as! AXValue? { AXValueGetValue(s, .cgSize, &size) }
    return "\(Int(pos.x)),\(Int(pos.y)) \(Int(size.width))x\(Int(size.height))"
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
guard pid > 0 else { print("usage: axv6 <pid> dump|press|frame|getframe|count|type|key|windows [args]"); exit(2) }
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

case "raise":
    for w in windows() {
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, w)
        print("raised: «\(str(w, kAXTitleAttribute as String))»")
        break
    }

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

case "type":
    // type <文本>：向当前焦点发送 Unicode 文本（用于搜索框）。
    let text = args.dropFirst(3).joined(separator: " ")
    let src = CGEventSource(stateID: .hidSystemState)
    for unit in Array(text.utf16) {
        var ch = unit
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { continue }
            e.keyboardSetUnicodeString(stringLength: 1, unicodeString: &ch)
            e.postToPid(pid)
        }
    }
    print("typed \(text.count) chars")

case "key":
    // key <keycode> [option|cmd|shift]：例：key 123 option（⌥←）。keycode 123=←，124=→，53=Esc
    let code = CGKeyCode(Int(args.count > 3 ? args[3] : "0") ?? 0)
    var flags: CGEventFlags = []
    if args.count > 4 {
        switch args[4] {
        case "option": flags = .maskAlternate
        case "cmd": flags = .maskCommand
        case "shift": flags = .maskShift
        default: break
        }
    }
    let src = CGEventSource(stateID: .hidSystemState)
    if let d = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
       let u = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) {
        d.flags = flags; u.flags = flags
        d.postToPid(pid); u.postToPid(pid)
        print("sent keycode \(code) flags=\(flags.rawValue)")
    }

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

case "click":
    // click <x> <y>：全局鼠标点击（HID 事件，坐标用 AX 全局点坐标）。
    let x = Double(args.count > 3 ? args[3] : "0") ?? 0
    let y = Double(args.count > 4 ? args[4] : "0") ?? 0
    let pt = CGPoint(x: x, y: y)
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        if let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt, mouseButton: .left) {
            e.post(tap: .cghidEventTap)
        }
    }
    print("clicked \(Int(x)),\(Int(y))")

case "scroll":
    // scroll <行数>（正数向下）：向进程投递滚轮事件，用于验证「滚动才出现 1pt 分隔线」。
    let dy = Int32(args.count > 3 ? args[3] : "-10") ?? -10
    let src = CGEventSource(stateID: .hidSystemState)
    if let e = CGEvent(scrollWheelEvent2Source: src, units: .line, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0) {
        e.postToPid(pid)
        print("scrolled \(dy) lines")
    }

default:
    print("unknown cmd")
}
