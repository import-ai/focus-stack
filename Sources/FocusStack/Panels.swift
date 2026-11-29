import AppKit
import SwiftUI

/// Borderless panels can't become key by default; we need key for text input.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Lets clicks on an inactive (non-activating) panel hit SwiftUI controls immediately.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    /// Called (async, on main) whenever SwiftUI's ideal size may have changed.
    var onIntrinsicSizeChange: ((CGSize) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        reportSize(reason: "invalidate")
    }

    override func layout() {
        super.layout()
        reportSize(reason: "layout")
    }

    func reportSize(reason _: String) {
        guard onIntrinsicSizeChange != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let size = self.fittingSize
            self.onIntrinsicSizeChange?(size)
        }
    }
}

/// Floating, non-activating panel that sits above normal app windows.
/// `overFullScreen: false` keeps it out of full-screen spaces.
func makeFloatingPanel(overFullScreen: Bool) -> KeyPanel {
    let p = KeyPanel(contentRect: .zero,
                     styleMask: [.borderless, .nonactivatingPanel],
                     backing: .buffered, defer: false)
    p.isFloatingPanel = true
    p.level = .floating
    p.backgroundColor = .clear
    p.isOpaque = false
    p.hasShadow = true
    p.hidesOnDeactivate = false
    p.collectionBehavior = overFullScreen
        ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        : [.canJoinAllSpaces, .ignoresCycle]
    return p
}

/// Blur view that always pins its subviews to its bounds.
/// (Autoresizing masks drift when the panel starts at zero size, so lay out explicitly.)
final class FillEffectView: NSVisualEffectView {
    override func layout() {
        super.layout()
        for v in subviews where v.frame != bounds { v.frame = bounds }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        for v in subviews where v.frame != bounds { v.frame = bounds }
    }
}

/// Blurred rounded background hosting `view`, sized to fill the panel.
func makeBlurContainer(_ view: NSView, cornerRadius: CGFloat = 12) -> NSVisualEffectView {
    let effect = FillEffectView()
    effect.material = .popover
    effect.blendingMode = .behindWindow
    effect.state = .active
    effect.maskImage = roundedMask(radius: cornerRadius)
    view.translatesAutoresizingMaskIntoConstraints = true
    view.autoresizingMask = []
    effect.addSubview(view)
    return effect
}

private func roundedMask(radius: CGFloat) -> NSImage {
    let edge = radius * 2 + 1
    let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
        NSColor.black.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    return image
}

func screenWithMouse() -> NSScreen? {
    let mouse = NSEvent.mouseLocation
    return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
}

// MARK: - Spotlight-style input panel

enum InputMode {
    case capture    // jot into inbox
    case interrupt  // something cut in: push current, start new
}

final class InputPanelController: NSObject, NSWindowDelegate {
    private let store: Store
    private var panel: KeyPanel?
    var onCaptured: (() -> Void)?

    init(store: Store) {
        self.store = store
    }

    func show(mode: InputMode) {
        close()
        // Explicitly summoned by hotkey, so allowed over full-screen apps too.
        let p = makeFloatingPanel(overFullScreen: true)
        p.level = .modalPanel
        p.isMovableByWindowBackground = true
        let view = InputView(
            mode: mode,
            currentTitle: store.currentTask?.title,
            onSubmit: { [weak self] main, note in self?.submit(mode: mode, main: main, note: note) },
            onCancel: { [weak self] in self?.close() }
        )
        let host = FirstMouseHostingView(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let container = makeBlurContainer(host, cornerRadius: 14)
        container.frame = host.frame
        p.contentView = container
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
