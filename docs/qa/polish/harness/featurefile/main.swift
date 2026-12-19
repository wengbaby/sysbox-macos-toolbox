// featurefile/main.swift — QA 探针：验证 FeatureComponents 的受控只读文件访问拒绝软链 / FIFO / 设备 / 目录 / 超限。
// 只读临时目录，不触碰产品代码与用户文件。
import Foundation
import Darwin

func expect(_ name: String, _ got: String?, _ wantNil: Bool) -> String {
    let ok = wantNil ? (got == nil) : (got != nil)
    return "| \(name) | \(got == nil ? "nil（拒绝）" : "读取 \(got!.count) 字符") | \(ok ? "✓ 通过" : "✗ 失败") |"
}

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sysbox-qa-\(UUID().uuidString)", isDirectory: true)
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }

let regular = dir.appendingPathComponent("regular.txt")
try! "hello-sysbox".write(to: regular, atomically: true, encoding: .utf8)

let link = dir.appendingPathComponent("link.txt")
try! FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: regular.path)

let fifo = dir.appendingPathComponent("pipe")
_ = mkfifo(fifo.path, 0o600)

let big = dir.appendingPathComponent("big.txt")
try! String(repeating: "a", count: 600 * 1024).write(to: big, atomically: true, encoding: .utf8)

var rows: [String] = []
rows.append("| 场景 | 结果 | 判定 |")
rows.append("| --- | --- | :---: |")
rows.append(expect("普通文本文件（正对照）", sbReadTextFile(path: regular.path), false))
rows.append(expect("符号链接 → 普通文件", sbReadTextFile(path: link.path), true))
rows.append(expect("FIFO（命名管道）", sbReadTextFile(path: fifo.path), true))
rows.append(expect("字符设备 /dev/null", sbReadTextFile(path: "/dev/null"), true))
rows.append(expect("目录", sbReadTextFile(path: dir.path), true))
rows.append(expect("超过 maxBytes 限制", sbReadTextFile(path: big.path, maxBytes: 1024), true))
rows.append(expect("日志尾部：符号链接", sbReadLogTail(path: link.path), true))
rows.append(expect("日志尾部：FIFO", sbReadLogTail(path: fifo.path), true))
rows.append(expect("日志尾部：普通文件（正对照）", sbReadLogTail(path: regular.path), false))

print("# FeatureComponents 受控文件访问探针")
print("")
print("- 时间（UTC）：`\(ISO8601DateFormatter().string(from: Date()))`")
print("- 实现：`open(O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)` + `fstat` 校验 `S_IFREG`；软链 / FIFO / 设备 / 目录 / 超限均返回 nil。")
print("")
print(rows.joined(separator: "\n"))
