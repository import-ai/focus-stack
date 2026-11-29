import AppKit
import SwiftUI

enum InputMode {
    case capture    // jot into inbox
    case interrupt  // something cut in: push current, start new
}

/// Borderless panels can't become key by default; we need key for text input.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private func makeFloatingPanel() -> KeyPanel {
    let p = KeyPanel(contentRect: .zero,
                     styleMask: [.borderless, .nonactivatingPanel],
                     backing: .buffered, defer: false)
    p.isFloatingPanel = true
    p.level = .floating
    p.backgroundColor = .clear
    p.isOpaque = false
    p.hasShadow = true
    p.hidesOnDeactivate = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    return p
}

private func screenWithMouse() -> NSScreen? {
    let mouse = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
}

// MARK: - Spotlight-style input panel

final class InputPanelController: NSObject, NSWindowDelegate {
    private let store: Store
    private var panel: KeyPanel?
    var onCaptured: (() -> Void)?

    init(store: Store) {
        self.store = store
    }

    func show(mode: InputMode) {
        close()
        let p = makeFloatingPanel()
        p.isMovableByWindowBackground = true
        let view = InputView(
            mode: mode,
            currentTitle: store.currentTask?.title,
            onSubmit: { [weak self] main, note in self?.submit(mode: mode, main: main, note: note) },
            onCancel: { [weak self] in self?.close() }
        )
        let host = NSHostingView(rootView: view)
        p.contentView = host
        let size = host.fittingSize
        p.setContentSize(size)
        if let vf = screenWithMouse()?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2,
                                     y: vf.maxY - vf.height * 0.22 - size.height))
        }
        p.delegate = self
        p.makeKeyAndOrderFront(nil)
        panel = p
    }

    func close() {
        let p = panel
        panel = nil
        p?.delegate = nil
        p?.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func submit(mode: InputMode, main: String, note: String) {
        switch mode {
        case .capture:
            store.capture(main)
            close()
            onCaptured?()
        case .interrupt:
            store.interrupt(main, note: note)
            close()
        }
    }
}

struct InputView: View {
    let mode: InputMode
    let currentTitle: String?
    let onSubmit: (String, String) -> Void
    let onCancel: () -> Void

    private enum Field { case main, note }
    @State private var main = ""
    @State private var note = ""
    @FocusState private var focus: Field?

    private var needsNote: Bool { mode == .interrupt && currentTitle != nil }

    private var header: String {
        switch mode {
        case .capture: return "📥 记下来，回车就走（进收件箱）"
        case .interrupt: return needsNote ? "⚡ 插进来的事（当前任务会先暂停压栈）" : "▶ 现在开始做"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(header)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(mode == .capture ? "想到什么就写什么" : "要做的事", text: $main)
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .focused($focus, equals: .main)
                .onSubmit {
                    if needsNote { focus = .note } else { submit() }
                }
            if needsNote, let currentTitle {
                Divider()
                Text("「\(currentTitle)」做到哪了？（可以不写）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("比如：写到第二段，数据还没贴", text: $note)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($focus, equals: .note)
                    .onSubmit(submit)
            }
            Text(needsNote ? "↩ 下一步 / 确认　⇥ 切换　⎋ 取消" : "↩ 确认　⎋ 取消")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(width: 520, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .onExitCommand(perform: onCancel)
        .onAppear { DispatchQueue.main.async { focus = .main } }
    }

    private func submit() {
        guard !main.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            focus = .main
            return
        }
        onSubmit(main, note)
    }
}

// MARK: - HUD toast (top-right, never steals focus)

final class HUD {
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(_ title: String, _ detail: String? = nil, seconds: Double = 8) {
        hide()
        let p = makeFloatingPanel()
        p.level = .statusBar
        let host = NSHostingView(rootView: HUDView(title: title, detail: detail) { [weak self] in self?.hide() })
        p.contentView = host
        let size = host.fittingSize
        p.setContentSize(size)
        if let vf = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: vf.maxX - size.width - 16, y: vf.maxY - size.height - 12))
        }
        p.orderFrontRegardless()
        panel = p
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        hideWork = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct HUDView: View {
    let title: String
    let detail: String?
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.regularMaterial))
        .contentShape(Rectangle())
        .onTapGesture(perform: onClose)
    }
}
