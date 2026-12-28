// What Claude Code or Codex is doing, from the hook events. Pure state, no views (tested in test/activity).
// Words are in English here; the views translate them (L10n.swift).
import Foundation

enum ActivityState: Equatable {
    case idle
    case working(word: String, seconds: Int)
    case waiting                // a question or a plan needs the user
    case failed(word: String)
    case done(seconds: Int)
}

// Context used in a conversation, out of the point where it is compacted.
struct ContextUse: Equatable {
    let session: String, used: Int, limit: Int
    var fraction: Double { Double(used) / Double(limit) }
    var alarm: Bool { fraction > 0.8 }
}

// An alarm on the page that is not on the bar takes the place of the other one for a moment, once.
struct Notice {
    static let time: TimeInterval = 5
    private var seen: String?
    private var until = Date.distantPast

    // key: what the alarm is about, nil when there is none. visible: the place is free, so the notice can be seen.
    mutating func shows(_ key: String?, visible: Bool, now: Date = Date()) -> Bool {
        guard let key else { self = Notice(); return false }
        if key != seen, visible { seen = key; until = now.addingTimeInterval(Notice.time) }
        return key == seen && showing(now: now)
    }
    func showing(now: Date = Date()) -> Bool { now < until }
    // The user already has it on the bar, or tapped it away.
    mutating func dismiss(_ key: String?) { seen = key; until = .distantPast }
}

struct Activity {
    static let doneFor: TimeInterval = 5
    static let failedFor: TimeInterval = 10 * 60
    // Hooks run in parallel, so a tool event can land just after the end of its turn.
    static let lateFor: TimeInterval = 3
    // shortcut: a turn whose end never arrives (a killed process) is forgotten after this long without events.
    static let staleAfter: TimeInterval = 30 * 60
    private struct Turn { var start: Date; var last: Date; var word: String }
    private var turns: [String: Turn] = [:]
    private var ended: [String: Date] = [:]
    private var result: (state: ActivityState, session: String, until: Date)?
    // Context used in the conversation that finished last.
    private(set) var context: ContextUse?
    private(set) var lastEvent = Date.distantPast
    var speed = 1.0   // the demo counts the seconds faster

    static let controlling = "Controlling"
    static let yourTurn = "Your turn"

    // What is being asked for, next to the approve buttons.
    static func action(tool: String) -> String {
        switch word(tool: tool) {
        case "Reading": return "Read"
        case "Editing": return "Edit"
        case "Running": return "Run"
        case "Searching": return "Web"
        case "Delegating": return "Agent"
        case controlling: return "Control"
        default: return "Allow"
        }
    }

    static func word(tool: String) -> String {
        // Tools that drive the user's screen or their Chrome.
        if tool.hasPrefix("mcp__computer-use__") || tool.hasPrefix("mcp__claude-in-chrome__") { return controlling }
        switch tool {
        case "Read", "Grep", "Glob": return "Reading"
        case "Edit", "Write", "NotebookEdit", "apply_patch": return "Editing"
        case "Bash": return "Running"
        case "WebSearch", "WebFetch": return "Searching"
        case "Agent", "Task", "spawn_agent": return "Delegating"
        case "AskUserQuestion", "ExitPlanMode", "request_user_input": return yourTurn
        default: return "Working"
        }
    }

    mutating func handle(event: String, session: String, tool: String, subagent: Bool = false, error: String = "", now: Date = Date()) {
        lastEvent = now
        switch event {
        case "UserPromptSubmit":
            turns[session] = Turn(start: now, last: now, word: "Thinking")
            ended[session] = nil
            result = nil
        case "PreToolUse", "PostToolUse", "PostToolUseFailure":
            // A background agent outlives the turn and never sends Stop, so it does not start one.
            if turns[session] == nil, subagent || now.timeIntervalSince(ended[session] ?? .distantPast) < Activity.lateFor { return }
            var t = turns[session] ?? Turn(start: now, last: now, word: "")
            t.last = now
            let word = Activity.word(tool: tool)
            // Only the answer itself ends the wait, not a tool that was running next to the question.
            if t.word == Activity.yourTurn, word != Activity.yourTurn { turns[session] = t; return }
            // "Controlling" stays between screen actions instead of flickering back to "Thinking".
            t.word = event == "PreToolUse" || word == Activity.controlling ? word : "Thinking"
            turns[session] = t
        case "Stop":
            if let t = end(session, now) {
                result = (.done(seconds: Int(now.timeIntervalSince(t.start) * speed)), session, now.addingTimeInterval(Activity.doneFor))
            }
        case "StopFailure":
            _ = end(session, now)
            let limit = ["rate_limit", "billing_error"].contains(error)
            result = (.failed(word: limit ? "Limit reached" : "Error"), session, now.addingTimeInterval(Activity.failedFor))
        case "Interrupt":
            _ = end(session, now)
        case "SessionEnd":
            _ = end(session, now)
            if result?.session == session { result = nil }
            if context?.session == session { context = nil }
        case "PostCompact":
            if context?.session == session { context = nil }
        default:
            break
        }
    }

    private mutating func end(_ session: String, _ now: Date) -> Turn? {
        ended = ended.filter { now.timeIntervalSince($0.value) < Activity.lateFor }
        ended[session] = now
        return turns.removeValue(forKey: session)
    }

    mutating func setContext(session: String, used: Int, limit: Int) {
        context = limit > 0 ? ContextUse(session: session, used: used, limit: limit) : nil
    }

    mutating func reset() { self = Activity() }

    func state(now: Date = Date()) -> ActivityState {
        let live = turns.values.filter { now.timeIntervalSince($0.last) < Activity.staleAfter }
        // Something that needs the user comes before what the other sessions are doing.
        if live.contains(where: { $0.word == Activity.yourTurn }) { return .waiting }
        if let r = result, now < r.until { return r.state }
        guard let t = live.max(by: { $0.last < $1.last }) else { return .idle }
        return .working(word: t.word, seconds: Int(now.timeIntervalSince(t.start) * speed))
    }

    // Tasks running or waiting for the user right now.
    func tasks(now: Date = Date()) -> Int {
        turns.values.filter { now.timeIntervalSince($0.last) < Activity.staleAfter }.count
    }

    static func clock(_ s: Int) -> String { s < 60 ? "\(s)s" : "\(s / 60)m \(String(format: "%02d", s % 60))s" }

    // 396100 -> "396.1K", 400000 -> "400K", 1000000 -> "1M"
    static func tokens(_ n: Int) -> String {
        let (v, unit) = n >= 1_000_000 ? (Double(n) / 1e6, "M") : (Double(n) / 1e3, "K")
        let s = String(format: "%.1f", v)
        return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s) + unit
    }
}
