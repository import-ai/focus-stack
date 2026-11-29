import AppKit
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    let model = WidgetModel()
    private var widget: WidgetController!
    private var inputPanel: InputPanelController!
    private var tick: Timer?

    // Gentle-nudge bookkeeping (in-memory only).
    private static let idleNudgeAfter: TimeInterval = 20 * 60
    private static let longFocusNudgeAfter: TimeInterval = 45 * 60
    private var nudgedIdleSince: Date?
    private var nudgedLongFocusFor: UUID?

    func applicationDidFinishLaunching(_ notification: Notification) {
        inputPanel = InputPanelController(store: store)
        inputPanel.onCaptured = { [weak self] in self?.model.show("📥 已记下", nil, seconds: 1.5) }

        let actions = DetailActions(
            complete: { [weak self] in self?.complete() },
            putBack: { [weak self] in self?.putBack() },
            interrupt: { [weak self] in self?.inputPanel.show(mode: .interrupt) },
            openDataFolder: { [weak self] in
                guard let self else { return }
                NSWorkspace.shared.open(self.store.directory)
            },
            quit: { NSApp.terminate(nil) }
        )
        widget = WidgetController(store: store, model: model, actions: actions)
        widget.show()
        if ProcessInfo.processInfo.environment["FOCUSSTACK_EXPANDED"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.model.expanded = true }
        }

        tick = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.checkNudges()
        }

        registerHotKeys()
    }

    // MARK: Hotkeys

    private func registerHotKeys() {
        let hk = HotKeyCenter.shared
        var failed: [String] = []
        if !hk.register(id: 1, keyCode: kVK_Space, modifiers: optionKey, handler: { [weak self] in
            self?.inputPanel.show(mode: .capture)
        }) { failed.append("⌥Space") }
        if !hk.register(id: 2, keyCode: kVK_Space, modifiers: optionKey | shiftKey, handler: { [weak self] in
            self?.inputPanel.show(mode: .interrupt)
        }) { failed.append("⌥⇧Space") }
        if !hk.register(id: 3, keyCode: kVK_Return, modifiers: optionKey | shiftKey, handler: { [weak self] in
            self?.complete()
        }) { failed.append("⌥⇧↩") }
        if !failed.isEmpty {
            model.show("快捷键注册失败", "\(failed.joined(separator: "、")) 可能被其他应用占用了。", seconds: 15)
        }
    }

    // MARK: Actions

    private func complete() {
        guard let done = store.currentTask else { return }
        let resumed = store.completeCurrent()
        showResume(resumed, finished: done.title)
    }

    private func putBack() {
        let resumed = store.putBackCurrent()
        if resumed != nil { showResume(resumed, finished: nil) }
    }

    private func showResume(_ frame: Frame?, finished: String?) {
        if let frame, let t = store.task(frame.taskID) {
            model.show("↩︎ 回到：\(t.title)", frame.note.map { "上次停在：\($0)" } ?? "（当时没留笔记）", seconds: 10)
        } else if let finished {
            model.show("✓ 完成：\(finished)", "栈清空了。休息一下，或者从今天里挑一件。")
        }
    }

    // MARK: Nudges

    private func checkNudges() {
        let now = Date()
        if let f = store.current {
            if store.elapsed(f, at: now) > Self.longFocusNudgeAfter, nudgedLongFocusFor != f.taskID {
                nudgedLongFocusFor = f.taskID
                model.show("已经专注 45 分钟了", "站起来喝口水？回来继续也行。")
            }
        } else if let idle = store.state.idleSince,
                  now.timeIntervalSince(idle) > Self.idleNudgeAfter,
                  nudgedIdleSince != idle,
                  !store.today.isEmpty {
            nudgedIdleSince = idle
            model.show("现在没有在做的事", "点上面展开，从「今天」里挑一件开始？")
        }
    }
}
