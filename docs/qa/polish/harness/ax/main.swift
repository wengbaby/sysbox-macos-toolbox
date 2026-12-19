// ax/main.swift — QA 辅助：AX 树 dump / 按标题点按 / 设置窗口尺寸。只读或等价用户点击，不改产品代码。
import Foundation
import ApplicationServices
import AppKit

func attr(_ el: AXUIElement, _ key: String) -> AnyObject? {
    var v: AnyObject?
    let r = AXUIElementCopyAttributeValue(el, key as CFString, &v)
    return r == .success ? v : nil
}
func str(_ el: AXUIElement, _ key: String) -> String {
    if let s = attr(el, key) as? String { return s }
    return ""
}
func children(_ el: AXUIElement) -> [AXUIElement] {
    (attr(el, kAXChildrenAttribute as String) as? [AXUIElement]) ?? []
}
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

let args = CommandLine.arguments
let pid = pid_t(args.count > 1 ? Int32(args[1]) ?? 0 : 0)
guard pid > 0 else { print("usage: ax <pid> dump|press|frame [args]"); exit(2) }
let appEl = AXUIElementCreateApplication(pid)
let cmd = args.count > 2 ? args[2] : "dump"

func allWindows() -> [AXUIElement] { (attr(appEl, kAXWindowsAttribute as String) as? [AXUIElement]) ?? [] }

switch cmd {
case "dump":
    let maxDepth = args.count > 3 ? Int(args[3]) ?? 12 : 12
    var lines: [String] = []
    func walk(_ el: AXUIElement, _ depth: Int, _ path: String) {
        guard depth <= maxDepth else { return }
        let role = str(el, kAXRoleAttribute as String)
        let title = str(el, kAXTitleAttribute as String)
        let desc = str(el, kAXDescriptionAttribute as String)
        var value = ""
        if let v = attr(el, kAXValueAttribute as String) { value = String(describing: v).replacingOccurrences(of: "\n", with: "\\n") }
        let label = str(el, kAXLabelValueAttribute as String)
        let id = str(el, "AXIdentifier")
        var line = String(repeating: "  ", count: depth) + role
        if !title.isEmpty { line += " title=«\(title)»" }
        if !desc.isEmpty && desc != title { line += " desc=«\(desc)»" }
        if !value.isEmpty && value != title { line += " value=«\(value.prefix(80))»" }
        if !label.isEmpty { line += " label=«\(label)»" }
        if !id.isEmpty { line += " id=«\(id)»" }
        line += " [\(frame(el))]"
        let acts = actions(el)
        if !acts.isEmpty { line += " actions=\(acts)" }
        lines.append(line)
        for (i, c) in children(el).enumerated() { walk(c, depth + 1, path + "/\(i)[\(str(c, kAXRoleAttribute as String))]") }
    }
    for (i, w) in allWindows().enumerated() {
        lines.append("== window \(i) ==")
        walk(w, 1, "w\(i)")
    }
    print(lines.joined(separator: "\n"))
case "press":
    let needle = args.count > 3 ? args[3] : ""
    var hit = 0
    func walk(_ el: AXUIElement, _ depth: Int) {
        guard depth <= 20, hit == 0 else { return }
        let title = str(el, kAXTitleAttribute as String)
        let desc = str(el, kAXDescriptionAttribute as String)
        let id = str(el, "AXIdentifier")
        if !needle.isEmpty && (title.contains(needle) || desc.contains(needle) || id == needle) {
            if actions(el).contains(kAXPressAction as String) {
                let r = AXUIElementPerformAction(el, kAXPressAction as CFString)
                print("pressed: \(str(el, kAXRoleAttribute as String)) «\(title.isEmpty ? desc : title)» result=\(r.rawValue)")
                hit = 1
                return
            }
        }
        for c in children(el) { walk(c, depth + 1) }
    }
    for w in allWindows() { walk(w, 1) }
    if hit == 0 { print("not found: \(needle)") }
case "frame":
    guard allWindows().first != nil else { print("no window"); exit(1) }
    let w = CGFloat(Double(args.count > 3 ? args[3] : "1180") ?? 1180)
    let h = CGFloat(Double(args.count > 4 ? args[4] : "760") ?? 760)
    var size = CGSize(width: w, height: h)
    let v = AXValueCreate(.cgSize, &size)!
    let r = AXUIElementSetAttributeValue(allWindows()[0], kAXSizeAttribute as CFString, v)
    print("set size \(Int(w))x\(Int(h)) result=\(r.rawValue)")

case "raise":
    let needle = args.count > 3 ? args[3] : ""
    var done = false
    for w in allWindows() {
        let t = str(w, kAXTitleAttribute as String)
        if needle.isEmpty || t.contains(needle) {
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, w)
            NSApp?.activate(ignoringOtherApps: true)
            print("raised: \(t)")
            done = true
            break
        }
    }
    if !done { print("window not found") }
case "getframe":
    for w in allWindows() { print(frame(w)) }
default:
    print("unknown cmd")
}
