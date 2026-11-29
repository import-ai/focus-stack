import Foundation
import Combine

enum TaskList: String, Codable {
    case inbox, today, later, done, dropped
}

struct TaskItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var title: String
    var list: TaskList
    var createdAt: Date = Date()
    var doneAt: Date? = nil
    /// Accumulated focused time from finished sessions.
    var spent: TimeInterval = 0
}

/// One entry of the interruption stack. The last frame is "now".
struct Frame: Codable, Equatable {
    var taskID: UUID
    /// "Where was I" note written when this task got interrupted.
    var note: String? = nil
    /// Non-nil while this frame is the running one.
    var since: Date? = nil
}

struct AppState: Codable {
    var tasks: [TaskItem] = []
    var stack: [Frame] = []
    /// When the stack last became empty (used for gentle nudges).
    var idleSince: Date? = Date()
}

final class Store: ObservableObject {
    static let todaySoftLimit = 5
    static let stackSoftLimit = 3

    @Published private(set) var state: AppState {
        didSet { save() }
    }

    let directory: URL
    private let url: URL

    init() {
        if let override = ProcessInfo.processInfo.environment["FOCUSSTACK_DATA_DIR"] {
            directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            directory = FileManager.default
                .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("FocusStack", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("state.json")

        if let data = try? Data(contentsOf: url) {
            if let decoded = try? Self.decoder.decode(AppState.self, from: data) {
                state = decoded
            } else {
                // Keep the unreadable file instead of silently overwriting it.
                let backup = directory.appendingPathComponent("state.corrupt-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.copyItem(at: url, to: backup)
                state = AppState()
            }
        } else {
            state = AppState()
        }
    }

    // MARK: Persistence

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private func save() {
        guard let data = try? Self.encoder.encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: Queries

    func task(_ id: UUID) -> TaskItem? { state.tasks.first { $0.id == id } }

    var current: Frame? { state.stack.last }
    var currentTask: TaskItem? { current.flatMap { task($0.taskID) } }

    /// Paused frames, most recently interrupted first.
    var paused: [Frame] { Array(state.stack.dropLast().reversed()) }

    private func tasks(in list: TaskList) -> [TaskItem] {
        let inStack = Set(state.stack.map(\.taskID))
        return state.tasks.filter { $0.list == list && !inStack.contains($0.id) }
    }

    var inbox: [TaskItem] { tasks(in: .inbox) }
    var today: [TaskItem] { tasks(in: .today) }
    var later: [TaskItem] { tasks(in: .later) }

    var doneToday: [TaskItem] {
        state.tasks
            .filter { $0.list == .done && ($0.doneAt.map { Calendar.current.isDateInToday($0) } ?? false) }
            .sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
    }

    func elapsed(_ frame: Frame, at now: Date = Date()) -> TimeInterval {
        (task(frame.taskID)?.spent ?? 0) + (frame.since.map { now.timeIntervalSince($0) } ?? 0)
    }

    // MARK: Mutations

    private func update(_ body: (inout AppState) -> Void) {
        var s = state
        body(&s)
        state = s
    }

    private static func pauseTop(_ s: inout AppState, now: Date) {
        guard let i = s.stack.indices.last else { return }
        if let since = s.stack[i].since,
           let t = s.tasks.firstIndex(where: { $0.id == s.stack[i].taskID }) {
            s.tasks[t].spent += now.timeIntervalSince(since)
        }
        s.stack[i].since = nil
    }

    private static func resumeTop(_ s: inout AppState, now: Date) {
        if let i = s.stack.indices.last {
            s.stack[i].since = now
            s.idleSince = nil
        } else {
            s.idleSince = now
        }
    }

    private static func moveToFront(_ s: inout AppState, _ id: UUID) {
        guard let i = s.tasks.firstIndex(where: { $0.id == id }) else { return }
        var t = s.tasks.remove(at: i)
        t.list = .today
        s.tasks.insert(t, at: 0)
    }

    private static func clean(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    func capture(_ title: String, to list: TaskList = .inbox) {
        guard let t = Self.clean(title) else { return }
        update { $0.tasks.append(TaskItem(title: t, list: list)) }
    }

    func move(_ id: UUID, to list: TaskList) {
        update { s in
            guard !s.stack.contains(where: { $0.taskID == id }),
                  let i = s.tasks.firstIndex(where: { $0.id == id }) else { return }
            var t = s.tasks.remove(at: i)
            t.list = list
            t.doneAt = list == .done ? Date() : nil
            s.tasks.append(t)
        }
    }

    /// Start a task from a list. If something is running, it goes back to the top of Today.
    func start(_ id: UUID) {
        update { s in
            guard !s.stack.contains(where: { $0.taskID == id }),
                  let i = s.tasks.firstIndex(where: { $0.id == id }) else { return }
            let now = Date()
            s.tasks[i].list = .today
            if !s.stack.isEmpty {
                Self.pauseTop(&s, now: now)
                let prev = s.stack.removeLast()
                Self.moveToFront(&s, prev.taskID)
            }
            s.stack.append(Frame(taskID: id))
            Self.resumeTop(&s, now: now)
        }
    }

    /// Something cut in: push the current task with a "where was I" note and start the new one.
    func interrupt(_ title: String, note: String?) {
        guard let t = Self.clean(title) else { return }
        update { s in
            let now = Date()
            Self.pauseTop(&s, now: now)
            if let i = s.stack.indices.last {
                s.stack[i].note = note.flatMap(Self.clean)
            }
            let item = TaskItem(title: t, list: .today)
            s.tasks.append(item)
            s.stack.append(Frame(taskID: item.id))
            Self.resumeTop(&s, now: now)
        }
    }

    /// Finish "now" and pop back to the previous task. Returns the frame we resumed, if any.
    @discardableResult
    func completeCurrent() -> Frame? {
        var resumed: Frame?
        update { s in
            guard let top = s.stack.last else { return }
            let now = Date()
            Self.pauseTop(&s, now: now)
            s.stack.removeLast()
            if let i = s.tasks.firstIndex(where: { $0.id == top.taskID }) {
                s.tasks[i].list = .done
                s.tasks[i].doneAt = now
            }
            Self.resumeTop(&s, now: now)
            resumed = s.stack.last
        }
        return resumed
    }

    /// Put "now" back on Today (not done) and pop back to the previous task.
    @discardableResult
    func putBackCurrent() -> Frame? {
        var resumed: Frame?
        update { s in
            guard let top = s.stack.last else { return }
            let now = Date()
            Self.pauseTop(&s, now: now)
            s.stack.removeLast()
            Self.moveToFront(&s, top.taskID)
            Self.resumeTop(&s, now: now)
            resumed = s.stack.last
        }
        return resumed
    }

    /// Jump to a paused task; the current one stays in the stack, paused.
    func resumePaused(_ id: UUID) {
        update { s in
            guard let i = s.stack.firstIndex(where: { $0.taskID == id }), i != s.stack.count - 1 else { return }
            let now = Date()
            Self.pauseTop(&s, now: now)
            let f = s.stack.remove(at: i)
            s.stack.append(f)
            Self.resumeTop(&s, now: now)
        }
    }

    /// Take a paused task out of the stack and put it back on Today.
    func unstack(_ id: UUID) {
        update { s in
            guard let i = s.stack.firstIndex(where: { $0.taskID == id }), i != s.stack.count - 1 else { return }
            s.stack.remove(at: i)
            Self.moveToFront(&s, id)
        }
    }
}

func formatDuration(_ t: TimeInterval) -> String {
    let m = max(0, Int(t) / 60)
    if m < 60 { return "\(m)m" }
    return "\(m / 60)h\(String(format: "%02d", m % 60))m"
}
