import AppKit
import SwiftUI
import Combine
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var inputPanel: InputPanelController!
    private let hud = HUD()
    private var cancellables = Set<AnyCancellable>()
    private var tick: Timer?

    // Gentle-nudge bookkeeping (in-memory only).
    private static let idleNudgeAfter: TimeInterval = 20 * 60
    private static let longFocusNudgeAfter: TimeInterval = 45 * 60
    private var nudgedIdleSince: Date?
    private var nudgedLongFocusFor: UUID?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        let actions = PopoverActions(
            complete: { [weak self] in self?.complete() },
            putBack: { [weak self] in self?.putBack() },
            interrupt: { [weak self] in
                self?.popover.performClose(nil)
                self?.inputPanel.show(mode: .interrupt)
            },
            openDataFolder: { [weak self] in
                guard let self else { return }
                NSWorkspace.shared.open(self.store.directory)
            },
            quit: { NSApp.terminate(nil) }
        )
        let host = NSHostingController(rootView: PopoverView(store: store, actions: actions))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient

        inputPanel = InputPanelController(store: store)
        inputPanel.onCaptured = { [weak self] in self?.hud.show("📥 已记下", nil, seconds: 1.2) }

        // @Published fires on willSet; hop to the next runloop to read the new value.
        store.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshTitle() }
            .store(in: &cancellables)

        tick = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            self?.refreshTitle()
            self?.checkNudges()
        }

        registerHotKeys()
        refreshTitle()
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
            hud.show("快捷键注册失败", "\(failed.joined(separator: "、")) 可能被其他应用占用了。")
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
            hud.show("↩︎ 回到：\(t.title)", frame.note.map { "上次停在：\($0)" } ?? "（当时没留笔记）", seconds: 10)
        } else if let finished {
            hud.show("✓ 完成：\(finished)", "栈清空了。休息一下，或者从今天里挑一件。")
        }
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    // MARK: Menu bar title & nudges

    private func refreshTitle() {
        guard let button = statusItem.button else { return }
        if let f = store.current, let t = store.task(f.taskID) {
            let name = t.title.count > 16 ? String(t.title.prefix(15)) + "…" : t.title
            var s = "▶ \(name) · \(formatDuration(store.elapsed(f)))"
            let depth = store.state.stack.count - 1
            if depth > 0 { s += "  ⏸\(depth)" }
            button.title = s
        } else {
            let n = store.inbox.count
            button.title = n > 0 ? "○ 选一件开始  📥\(n)" : "○ 选一件开始"
        }
    }

    private func checkNudges() {
        let now = Date()
        if let f = store.current {
            if store.elapsed(f, at: now) > Self.longFocusNudgeAfter, nudgedLongFocusFor != f.taskID {
                nudgedLongFocusFor = f.taskID
                hud.show("已经专注 45 分钟了", "站起来喝口水？回来继续也行。")
            }
        } else if let idle = store.state.idleSince,
                  now.timeIntervalSince(idle) > Self.idleNudgeAfter,
                  nudgedIdleSince != idle,
                  !store.today.isEmpty {
            nudgedIdleSince = idle
            hud.show("现在没有在做的事", "从「今天」里挑一件开始？点一下菜单栏。")
        }
    }
}
