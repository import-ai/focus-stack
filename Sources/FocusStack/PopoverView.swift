import SwiftUI
import ServiceManagement

struct PopoverActions {
    var complete: () -> Void
    var putBack: () -> Void
    var interrupt: () -> Void
    var openDataFolder: () -> Void
    var quit: () -> Void
}

private extension Text {
    func sectionHeader() -> some View {
        self.font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }
}

struct PopoverView: View {
    @ObservedObject var store: Store
    let actions: PopoverActions

    @State private var triaging = false
    @State private var newTitle = ""
    @State private var showLater = false
    @State private var showDone = false
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if triaging {
                    TriageView(store: store) { triaging = false }
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        nowSection
                        pausedSection
                        todaySection
                        inboxRow
                        laterSection
                        doneSection
                    }
                }
            }
            .padding(14)
            Divider()
            footer
        }
        .frame(width: 380)
    }

    // MARK: Now

    @ViewBuilder private var nowSection: some View {
        if let f = store.current, let t = store.task(f.taskID) {
            VStack(alignment: .leading, spacing: 8) {
                Text("现在").sectionHeader()
                Text(t.title)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text("已用 \(formatDuration(store.elapsed(f, at: ctx.date)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let note = f.note {
                    Text("上次停在：\(note)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("✓ 完成", action: actions.complete)
                        .keyboardShortcut(.defaultAction)
                    Button("放回今天", action: actions.putBack)
                    Spacer()
                    Button("⚡ 插队…", action: actions.interrupt)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12)))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("现在没在做事").font(.title3.weight(.semibold))
                Text(store.today.isEmpty ? "按 ⌥⇧Space 直接开始一件事" : "从下面「今天」里挑一件，点 ▶")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
        }
    }

    // MARK: Paused stack

    @ViewBuilder private var pausedSection: some View {
        let paused = store.paused
        if !paused.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("被打断的（完成当前后自动回到第一件）").sectionHeader()
                ForEach(paused, id: \.taskID) { f in
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("⏸ \(store.task(f.taskID)?.title ?? "?")")
                            if let note = f.note {
                                Text(note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer()
                        Button("切过去") { store.resumePaused(f.taskID) }
                            .buttonStyle(.borderless)
                        Button { store.unstack(f.taskID) } label: { Image(systemName: "arrow.uturn.down") }
                            .buttonStyle(.borderless)
                            .help("移出栈，放回今天")
                    }
                }
                if store.state.stack.count > Store.stackSoftLimit {
                    Text("已经叠了 \(store.state.stack.count) 层，可以把一些放回今天。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    // MARK: Today

    private var todaySection: some View {
        let today = store.today
        return VStack(alignment: .leading, spacing: 6) {
            Text("今天 \(today.count)/\(Store.todaySoftLimit)").sectionHeader()
            ForEach(today) { t in
                HStack(spacing: 8) {
                    Button { store.start(t.id) } label: { Image(systemName: "play.fill") }
                        .buttonStyle(.borderless)
                        .help(store.current == nil ? "开始" : "切换到这件（当前任务放回今天）")
                    Text(t.title).lineLimit(2)
                    Spacer()
                    Menu {
                        Button("✓ 已完成") { store.move(t.id, to: .done) }
                        Button("移到以后") { store.move(t.id, to: .later) }
                        Divider()
                        Button("删除") { store.move(t.id, to: .dropped) }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }
            TextField("加到今天…", text: $newTitle)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    store.capture(newTitle, to: .today)
                    newTitle = ""
                }
            if today.count > Store.todaySoftLimit {
                Text("今天的事有点多，挑最重要的 3 件，其余移到以后。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: Inbox / later / done

    @ViewBuilder private var inboxRow: some View {
        let n = store.inbox.count
        if n > 0 {
            Button { triaging = true } label: {
                HStack {
                    Text("📥 收件箱有 \(n) 件待整理")
                    Spacer()
                    Text("整理 →").foregroundStyle(Color.accentColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var laterSection: some View {
        let later = store.later
        if !later.isEmpty {
            DisclosureGroup("以后（\(later.count)）", isExpanded: $showLater) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(later) { t in
                        HStack {
                            Text(t.title).lineLimit(1)
                            Spacer()
                            Button("今天") { store.move(t.id, to: .today) }.buttonStyle(.borderless)
                            Button { store.move(t.id, to: .dropped) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
                .padding(.top, 4)
            }
            .font(.callout)
        }
    }

    @ViewBuilder private var doneSection: some View {
        let done = store.doneToday
        if !done.isEmpty {
            DisclosureGroup(isExpanded: $showDone) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(done) { t in
                        Text("✓ \(t.title)").foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(.top, 4)
            } label: {
                Text("今天完成了 \(done.count) 件 🎉").foregroundStyle(.green)
            }
            .font(.callout)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("⌥Space 记录　⌥⇧Space 插队　⌥⇧↩ 完成")
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            Spacer()
            Menu {
                Toggle("登录时自动启动", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = "设置自启动失败：\(error.localizedDescription)"
                        }
                    }
                ))
                Button("打开数据文件夹", action: actions.openDataFolder)
                Divider()
                Button("退出 FocusStack", action: actions.quit)
            } label: {
                Image(systemName: "gearshape")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Triage

struct TriageView: View {
    @ObservedObject var store: Store
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("整理收件箱").font(.headline)
                Spacer()
                Text("还剩 \(store.inbox.count)").foregroundStyle(.secondary)
                Button("返回", action: onDone)
            }
            if let t = store.inbox.first {
                Text(t.title)
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
                HStack {
                    Button("1 今天") { store.move(t.id, to: .today) }
                        .keyboardShortcut("1", modifiers: [])
                    Button("2 以后") { store.move(t.id, to: .later) }
                        .keyboardShortcut("2", modifiers: [])
                    Button("3 已做完") { store.move(t.id, to: .done) }
                        .keyboardShortcut("3", modifiers: [])
                    Button("4 删掉") { store.move(t.id, to: .dropped) }
                        .keyboardShortcut("4", modifiers: [])
                }
                if store.today.count >= Store.todaySoftLimit {
                    Text("今天已经有 \(store.today.count) 件了，放进去之前想想要不要换掉一件。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } else {
                Text("收件箱清空了 ✓").font(.title3)
            }
        }
    }
}
