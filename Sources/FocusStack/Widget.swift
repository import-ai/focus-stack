import AppKit
import SwiftUI

struct Banner: Equatable {
    let id = UUID()
    let title: String
    let detail: String?
}

final class WidgetModel: ObservableObject {
    @Published var expanded = false
    @Published var banner: Banner?
    private var hideWork: DispatchWorkItem?

    func show(_ title: String, _ detail: String? = nil, seconds: Double = 8) {
        hideWork?.cancel()
        banner = Banner(title: title, detail: detail)
        let work = DispatchWorkItem { [weak self] in self?.banner = nil }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

// MARK: - Window controller

/// Always-on-top desktop widget. Not shown over full-screen apps.
final class WidgetController {
    private let panel: KeyPanel
    private let host: NSView
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private var observers: [NSObjectProtocol] = []

    private static let positionKey = "widgetPosition"
    private static let margin: CGFloat = 12

    init(store: Store, model: WidgetModel, actions: WidgetActions) {
        panel = makeFloatingPanel(overFullScreen: false)
        let hostingView = FirstMouseHostingView(rootView: AnyView(EmptyView()))
        host = hostingView

        let root = WidgetView(
            store: store, model: model, actions: actions,
            onDrag: { [weak self] ended in self?.handleDrag(ended: ended) }
        )
        // Only report intrinsic size; we resize the window ourselves (keeping the anchor edge).
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.rootView = AnyView(root)

        var size = hostingView.fittingSize
        if size.width < 1 || size.height < 1 { size = CGSize(width: 200, height: 36) }
        hostingView.frame = NSRect(origin: .zero, size: size)
        let container = makeBlurContainer(hostingView)
        container.frame = hostingView.frame
        panel.contentView = container
        panel.setFrame(initialFrame(size: size), display: false)
        hostingView.onIntrinsicSizeChange = { [weak self] size in self?.fit(size) }

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.panel.setFrame(self.clamped(self.panel.frame), display: true)
        })
    }

    func show() {
        panel.orderFrontRegardless()
    }

    /// Debug helper: render the widget's own window content to a PNG.
    func snapshot(to url: URL) {
        guard let view = panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    // MARK: Positioning

    private struct SavedPosition: Codable {
        var edgeX: Double      // minX, or maxX when anchoredRight
        var top: Double        // maxY
        var anchoredRight: Bool
    }

    private func initialFrame(size: CGSize) -> NSRect {
        if let data = UserDefaults.standard.data(forKey: Self.positionKey),
           let pos = try? JSONDecoder().decode(SavedPosition.self, from: data) {
            let x = pos.anchoredRight ? pos.edgeX - size.width : pos.edgeX
            let frame = NSRect(x: x, y: pos.top - size.height, width: size.width, height: size.height)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) {
                return clamped(frame)
            }
        }
        // Default: top-right corner of the main screen.
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        return NSRect(x: vf.maxX - size.width - Self.margin,
                      y: vf.maxY - size.height - Self.margin,
                      width: size.width, height: size.height)
    }

    private func screenFor(_ frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { a, b in
            a.visibleFrame.intersection(frame).area < b.visibleFrame.intersection(frame).area
        } ?? NSScreen.main
    }

    private func isAnchoredRight(_ frame: NSRect) -> Bool {
        guard let vf = screenFor(frame)?.visibleFrame else { return true }
        return frame.midX > vf.midX
    }

    private func clamped(_ frame: NSRect) -> NSRect {
        guard let vf = screenFor(frame)?.visibleFrame else { return frame }
        var f = frame
        f.origin.x = min(max(f.minX, vf.minX), vf.maxX - f.width)
        f.origin.y = min(max(f.minY, vf.minY), vf.maxY - f.height)
        return f
    }

    /// Resize to the SwiftUI content, keeping the top edge and the nearer side edge fixed.
    private func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let old = panel.frame
        guard abs(old.width - size.width) > 0.5 || abs(old.height - size.height) > 0.5 else { return }
        let right = isAnchoredRight(old)
        let x = right ? old.maxX - size.width : old.minX
        let frame = clamped(NSRect(x: x, y: old.maxY - size.height, width: size.width, height: size.height))
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        if ProcessInfo.processInfo.environment["FOCUSSTACK_DEBUG"] == "1" {
            DispatchQueue.main.async { [self] in
                NSLog("FS window=\(panel.frame.size) container=\(panel.contentView?.frame ?? .zero) host=\(host.frame)")
            }
        }
    }

    private func handleDrag(ended: Bool) {
        let mouse = NSEvent.mouseLocation
        if ended {
            dragStart = nil
            panel.setFrame(clamped(panel.frame), display: true)
            savePosition()
            return
        }
        if dragStart == nil { dragStart = (mouse, panel.frame.origin) }
        guard let start = dragStart else { return }
        panel.setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x,
                                     y: start.origin.y + mouse.y - start.mouse.y))
    }

    private func savePosition() {
        let f = panel.frame
        let right = isAnchoredRight(f)
        let pos = SavedPosition(edgeX: right ? f.maxX : f.minX, top: f.maxY, anchoredRight: right)
        if let data = try? JSONEncoder().encode(pos) {
            UserDefaults.standard.set(data, forKey: Self.positionKey)
        }
    }
}

private extension NSRect {
    var area: CGFloat { isNull ? 0 : width * height }
}

