// Performance harness: launch, typing, search, memory and idle CPU, measured on a real window.
// Run it with scripts/bench.sh, which builds a test vault and cleans up afterwards.
import AppKit
let T0 = CFAbsoluteTimeGetCurrent()
_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func ms(_ t: Double) -> String { String(format: "%.1f ms", t * 1000) }
func mem() -> String {
    var info = task_vm_info_data_t()
    var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
    return String(format: "footprint %.1f MB, resident %.1f MB", Double(info.phys_footprint) / 1048576, Double(info.resident_size) / 1048576)
}
func cpuTime() -> Double {
    var u = rusage(); getrusage(RUSAGE_SELF, &u)
    return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
}
func idleCPU(_ secs: Double) -> String {
    let c = cpuTime(), t = CFAbsoluteTimeGetCurrent()
    wait(secs)
    return String(format: "%.2f%% CPU", (cpuTime() - c) / (CFAbsoluteTimeGetCurrent() - t) * 100)
}
func time(_ f: () -> Void) -> Double { let t = CFAbsoluteTimeGetCurrent(); f(); return CFAbsoluteTimeGetCurrent() - t }
func asyncTime(_ f: (@escaping () -> Void) -> Void) -> Double {
    var done = false; let t = CFAbsoluteTimeGetCurrent()
    f { done = true }
    while !done { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.001)) }
    return CFAbsoluteTimeGetCurrent() - t
}
print("baseline:", mem())
var v: Vault!
let scan = time { v = Vault(root: root) }
print("scan \(v.files.count) notes:", ms(scan))
var wc: MainWindowController!
print("controller init:", ms(time { wc = MainWindowController(vault: v) })); print("since main:", ms(CFAbsoluteTimeGetCurrent() - T0))
let w = wc.window!
let screen = NSScreen.screens.first { $0.backingScaleFactor >= 2 } ?? NSScreen.main!
w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
w.setFrame(NSRect(x: screen.visibleFrame.minX + 10, y: screen.visibleFrame.minY + 10, width: 1200, height: 760), display: false)
w.orderBack(nil)
print("open:", ms(time { wc.open(root.appendingPathComponent("Hello.md")) })); print("display:", ms(time { w.displayIfNeeded() }))
print("main() to first window with note:", ms(CFAbsoluteTimeGetCurrent() - T0))
if CommandLine.arguments.count > 2 { exit(0) }   // warm-up run: launch only
wait(3)
print("idle after launch:", mem())
print("idle, note open, 10 s:", idleCPU(10))
let tv = wc.editor.textView!

// Typing in a small note
tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
var worst = 0.0, total = 0.0
let c0 = cpuTime()
for i in 0..<300 {
    let d = time { autoreleasepool { tv.insertText(i % 8 == 7 ? " " : "a", replacementRange: tv.selectedRange()); w.displayIfNeeded() } }
    worst = max(worst, d); total += d
}
print("keystroke, small note: avg", ms(total / 300), "worst", ms(worst), String(format: "(cpu %.0f ms for 300)", (cpuTime() - c0) * 1000))
tv.undoManager?.removeAllActions()

// Search and backlinks
for q in ["zzqxw", "zzqxw", "people", "Note 09999"] {
    var n = 0
    let t = asyncTime { done in v.search(q) { m in n = m.count; done() } }
    print("search '\(q)' (\(n) results):", ms(t))
}
let bl = asyncTime { done in v.backlinks(to: root.appendingPathComponent("Writing/Note 00008.md")) { _ in done() } }
print("backlinks:", ms(bl))
print("after search:", mem())

// Big note
let big = root.appendingPathComponent("Big.md")
let ob1 = time { wc.open(big) }; let ob2 = time { w.displayIfNeeded() }
print("open 5 MB note: open", ms(ob1), "first paint", ms(ob2))
for _ in 0..<2 { wc.open(root.appendingPathComponent("Hello.md")); w.displayIfNeeded(); let a = time { wc.open(big) }; let b = time { w.displayIfNeeded() }; print("  again: open", ms(a), "paint", ms(b)) }
let mid = (tv.string as NSString).length / 2
tv.setSelectedRange(NSRange(location: mid, length: 0)); tv.scrollRangeToVisible(tv.selectedRange()); w.displayIfNeeded()
worst = 0; total = 0
for _ in 0..<100 {
    let d = time { autoreleasepool { tv.insertText("a", replacementRange: tv.selectedRange()); w.displayIfNeeded() } }
    worst = max(worst, d); total += d
}
print("keystroke, 5 MB note: avg", ms(total / 100), "worst", ms(worst))
wait(4)
print("5 MB note open:", mem())
print("idle, 5 MB note, 10 s:", idleCPU(10))
tv.undoManager?.removeAllActions()

// Math and diagrams
wc.open(root.appendingPathComponent("Math.md"))
wait(5)
print("math + mermaid rendered:", mem())
wait(12)
print("15 s later (web view closed?):", mem())

// Leak check: open many notes
let notes = v.files.filter { $0.lastPathComponent.hasPrefix("Note") }.prefix(300)
let before = mem()
for k in 0..<3 {
let tOpen = time { for u in notes { autoreleasepool { wc.open(u); w.displayIfNeeded() } } }
print("open 300 notes:", ms(tOpen), "avg", ms(tOpen / 300))
wait(3)
print("after 300 opens, round \(k):", mem()) }
print("before the opens:", before)
for _ in 0..<30 { autoreleasepool { wc.newTab(nil); wc.open(notes.randomElement()!) } }
for _ in 0..<30 { autoreleasepool { wc.closeTab(at: wc.tabs.count - 1) } }
wait(3)
print("after 30 tabs open/close:", mem())
print("idle at end, 10 s:", idleCPU(10))
w.orderOut(nil)
print("hidden window, 10 s:", idleCPU(10))
exit(0)
