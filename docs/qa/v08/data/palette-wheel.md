# 命令面板（P1-4）· pid=37388 2026-12-20 08:22:59

- 滚轮注入正负对照（进程页）：rows=43	max_abs_delta=0	worst=«-zsh，PID 27378»	before=404	after=404

## 滚轮
- 面板结果行：17（注入点 1496,455）
- 面板行位移：rows=17	max_abs_delta=0	worst=«⌘1：总览»	before=437	after=437
- 面板滚动条 before：no AXScrollBar 
- 面板滚动条 after ：no AXScrollBar 
- 背景页（进程行）位移需另取：见 checklist V8-09 命令
- 判定：**未验证** —— 定向滚轮对本应用无投递（正负对照均 0 位移），无法用注入证明「吞掉滚轮」；以代码审查替代

## 键盘 ↑↓
- 注入：keypid 125（↓）×2
- 截图区域差异：region=(760, 437, 1200, 725) changed=0/126720 ratio=0.0000 tol=8 UNCHANGED
- 判定：**未验证** —— 后台按键未投递或选中行不在该区域；以代码审查（onKeyPress + hasMarkedText 防护）替代

## 面板开关
- 打开前命中=1，打开后=10（含触发按钮；+1 = 面板存在）
- 执行首个结果后命中=1

> 真实触控板双指滑 / 中文 IME 候选态需前台人工，本脚本不伪造；结论按「代码审查 + 上述旁证」记录。
