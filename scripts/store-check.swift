// Headless sanity check of the interruption-stack logic.
// Run: scripts/check.sh
import Foundation

var failures = 0
func expect(_ cond: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if cond() { print("ok   \(msg)") } else { print("FAIL \(msg) (line \(line))"); failures += 1 }
}

let s = Store()
s.capture("想到的事 A")
s.capture("  ")  // ignored
expect(s.inbox.map(\.title) == ["想到的事 A"], "capture goes to inbox, blank ignored")

s.capture("写周报", to: .today)
let report = s.today.first!.id
s.start(report)
expect(s.currentTask?.title == "写周报", "start makes it now")
expect(s.today.isEmpty, "running task hidden from today list")

s.interrupt("回复老板邮件", note: "写到第二段")
expect(s.currentTask?.title == "回复老板邮件", "interrupt becomes now")
expect(s.paused.first.flatMap { s.task($0.taskID)?.title } == "写周报", "previous task paused")
expect(s.paused.first?.note == "写到第二段", "note saved on paused frame")
expect(s.paused.first?.since == nil, "paused frame not running")

s.interrupt("同事问问题", note: "")
expect(s.state.stack.count == 3, "stack depth 3")
expect(s.paused.first?.note == nil, "empty note stored as nil")

let r1 = s.completeCurrent()
expect(r1.flatMap { s.task($0.taskID)?.title } == "回复老板邮件", "complete pops to previous")
expect(s.current?.since != nil, "resumed frame is running")

let r2 = s.completeCurrent()
expect(r2.flatMap { s.task($0.taskID)?.title } == "写周报", "pops back to first task")
expect(s.current?.note == "写到第二段", "resumed frame keeps its note")
expect(s.doneToday.count == 2, "two done today")

s.capture("修 bug", to: .today)
let bug = s.today.first { $0.title == "修 bug" }!.id
s.start(bug)
expect(s.currentTask?.title == "修 bug", "switch from list")
expect(s.today.first?.title == "写周报", "switched-out task goes to top of today")
expect(s.state.stack.count == 1, "switch replaces top, no growth")

s.interrupt("急事", note: "看 Cache.swift")
s.resumePaused(bug)
expect(s.currentTask?.title == "修 bug", "resumePaused brings it to top")
s.unstack(s.paused.first!.taskID)
expect(s.state.stack.count == 1 && s.today.contains { $0.title == "急事" }, "unstack returns to today")

let r3 = s.putBackCurrent()
expect(r3 == nil && s.current == nil && s.state.idleSince != nil, "put back last -> idle")
expect(s.today.first?.title == "修 bug", "put back goes to top of today")

s.move(s.inbox.first!.id, to: .later)
expect(s.inbox.isEmpty && s.later.count == 1, "triage to later")

// Persistence round-trip
let reloaded = Store()
// ISO8601 on disk keeps whole seconds, so compare dates with 1s tolerance.
func close(_ a: Date?, _ b: Date?) -> Bool {
    switch (a, b) { case (nil, nil): return true; case let (x?, y?): return abs(x.timeIntervalSince(y)) < 1; default: return false }
}
let sameTasks = reloaded.state.tasks.count == s.state.tasks.count
    && zip(reloaded.state.tasks, s.state.tasks).allSatisfy { a, b in
        a.id == b.id && a.title == b.title && a.list == b.list && abs(a.spent - b.spent) < 0.001
            && close(a.createdAt, b.createdAt) && close(a.doneAt, b.doneAt)
    }
expect(sameTasks, "tasks persisted and reloaded")
expect(reloaded.state.stack.map(\.taskID) == s.state.stack.map(\.taskID), "stack persisted")

print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
