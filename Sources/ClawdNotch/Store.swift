import AppKit

struct Session: Identifiable, Equatable {
    let id: String
    var cwd = ""
    var transcript: String?
    var title: String?
    var model: String?
    var anim = "movie"
    var detail = "Ready"
    var needsYou = false
    var since = Date()
    var seen = Date()
    var ctxPct: Double?
    var ctxSize: Int?
    var pid: Int32?
    var live: String?  // Claude Code's own status for the session: "busy", "idle", ...

    var folder: String { (cwd as NSString).lastPathComponent }
    var name: String { title ?? (folder.isEmpty ? String(id.prefix(8)) : folder) }

    /// Hooks say what he is doing; Claude Code's status says whether he is doing anything at all.
    func shown(at now: Date) -> String {
        if needsYou { return "voice" }
        let justDone = anim == "champ" && now.timeIntervalSince(since) < 8  // Champ for a few seconds after a turn ends
        switch live {
        case "busy": return anim == "movie" || anim == "champ" ? "wizard" : anim  // working; the hook saying on what hasn't come yet
        case nil: return anim == "champ" && !justDone ? "movie" : anim  // no session file (tests): trust the hooks
        default: return justDone ? "champ" : "movie"  // not working, whatever the last hook said: Esc sends no hook
        }
    }
    func busy(at now: Date) -> Bool { shown(at: now) != "movie" }
}

/// A permission box, plan or question a session is showing, held open so the notch can answer it.
struct Pending {
    let tool: String
    let input: [String: Any]
    let reply: (Data) -> Void  // finishes the waiting hook; its stdout is Claude Code's answer
    var answers: [String: String] = [:]  // questions answered so far, when Claude asks several

    var questions: [[String: Any]] { input["questions"] as? [[String: Any]] ?? [] }
    var question: [String: Any] { answers.count < questions.count ? questions[answers.count] : [:] }
    var options: [String] { (question["options"] as? [[String: Any]] ?? []).compactMap { $0["label"] as? String } }
    var multiSelect: Bool { question["multiSelect"] as? Bool == true }
    var kind: String { tool == "AskUserQuestion" ? "question" : tool == "ExitPlanMode" ? "plan" : "permission" }

    /// What a one-line summary can't fit: the whole question, the whole command (see what you allow), the plan's title.
    var text: String? {
        switch tool {
        case "AskUserQuestion": return question["question"] as? String
        case "ExitPlanMode":
            let first = (input["plan"] as? String)?.split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            return first.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) }
        case "Bash": return (input["command"] as? String).map { "$ " + $0 }
        default: return nil
        }
    }
}

final class Store: ObservableObject {
    @Published var sessions: [String: Session] = [:]
    @Published var pending: [String: Pending] = [:]
    @Published var hovering = false
    @Published var alertUntil = Date.distantPast
    @Published var now = Date()
    @Published var notch = CGSize(width: 180, height: 32)
    @Published var listHeight: CGFloat = 0  // the open list's real height, measured by ListView
    /// VS Code windows running the companion extension: a link that opens each one, and its terminals' shell pids.
    var vscode: [String: (pids: Set<Int32>, seen: Date)] = [:]
    /// Each VS Code window's waiting request for prompts typed on the phone, and the prompts not yet handed over (by shell pid).
    var inbox: [String: (token: UUID, pids: Set<Int32>, reply: (Data) -> Void)] = [:]
    var polled: [String: Date] = [:]
    var outbox: [Int32: [String]] = [:]
    var phoneHost: String?  // the phone page's address while it is up: https://<this Mac's Tailscale name>:<port>
    lazy var push = Push()  // lazy: the test copy never touches the real key file
    private var chats: [String: (size: UInt64, items: [[String: Any]])] = [:]
    private var pinged = Set<String>()  // sessions whose current question already went to the phone
    let testing = ProcessInfo.processInfo.environment["CLAWD_NOTCH_TEST"] == "1"  // test.sh's copy: no window, no sound
    let sessionsDir = ProcessInfo.processInfo.environment["CLAWD_NOTCH_SESSIONS"]
        ?? NSHomeDirectory() + "/.claude/sessions"

    var expanded: Bool { hovering || now < alertUntil }

    /// Waiting on you first, then working, then the rest by last activity.
    var list: [Session] {
        func rank(_ s: Session) -> Int { s.needsYou ? 0 : s.busy(at: now) ? 1 : 2 }
        return sessions.values
            .filter { $0.pid != nil || now.timeIntervalSince($0.seen) < 3 * 3600 }  // no session file: hide after 3 h quiet
            .sorted { rank($0) != rank($1) ? rank($0) < rank($1) : $0.seen > $1.seen }
    }
    var busy: [Session] { list.filter { $0.busy(at: now) } }

    // Collapsed: one Clawd per working session, half on each wing, each in a slot wide enough for the widest pose.
    var cell: CGFloat { (notch.height - 6) / CGFloat(anims.values.map(\.height).max() ?? 21) }
    var slot: CGFloat { CGFloat(anims.values.map(\.width).max() ?? 27) * cell }
    var size: CGSize {
        if expanded {
            return CGSize(width: Layout.width, height: max(listHeight, notch.height + 8 + Layout.row) + 12)
        }
        let perWing = CGFloat(max(1, (min(busy.count, Layout.maxWing * 2) + 1) / 2))  // at least the chilling Clawd
        return CGSize(width: notch.width + 2 * (perWing * slot + 12), height: notch.height)
    }

    /// ~/.config/clawd-notch.json: {"phone": "<the phone's Tailscale IP>", "ntfy": "<secret topic>"}. Read when used: edits need no restart.
    var config: [String: Any] {
        let url = URL(fileURLWithPath: NSHomeDirectory() + "/.config/clawd-notch.json")
        return (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
    }

    func handle(_ path: String, _ body: Data, _ headers: [String: String], _ reply: @escaping (Data) -> Void) {
        if path == "/state" {
            let rows: [[String: Any]] = list.map {
                ["id": $0.id, "anim": $0.anim, "shown": $0.shown(at: Date()), "detail": $0.detail, "needsYou": $0.needsYou,
                 "title": $0.title ?? NSNull(), "ctx": $0.ctxPct ?? NSNull(), "model": $0.model ?? NSNull(),
                 "pending": pending[$0.id]?.tool ?? NSNull()]
            }
            return reply((try? JSONSerialization.data(withJSONObject: ["alert": Date() < alertUntil, "sessions": rows,
                                                                       "vscode": vscode.mapValues { $0.pids.sorted() }])) ?? Data())
        }
        guard let j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return reply(Data()) }
        if path == "/vscode", let link = j["link"] as? String, let pids = j["pids"] as? [NSNumber] {
            vscode[link] = (Set(pids.map(\.int32Value)), Date())
        }
        // The extension waits here for prompts typed on the phone; held up to 25 s, then it asks again.
        if path == "/vscode/inbox", let link = j["link"] as? String, let pids = j["pids"] as? [NSNumber] {
            let set = Set(pids.map(\.int32Value)), token = UUID()
            vscode[link] = (set, Date())
            polled[link] = Date()
            inbox.removeValue(forKey: link)?.reply(json(["messages": []]))  // the window asked again: answer the old request
            inbox[link] = (token, set, reply)
            deliver()
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                guard let self, self.inbox[link]?.token == token else { return }
                self.inbox.removeValue(forKey: link)?.reply(self.json(["messages": []]))
            }
            return
        }
        // Tests stand in for the buttons. Never on the real port: anything on this Mac could approve for you.
        if path == "/decide", testing, let id = j["session_id"] as? String {
            if let label = j["pick"] as? String { pick(id, label) } else { decide(id, j["decision"] as? [String: Any] ?? [:]) }
        }
        guard let id = j["session_id"] as? String else { return reply(Data()) }
        switch path {
        case "/status": status(id, j)
        case "/hook": hook(id, j)
        case "/permission":  // the PermissionRequest hook: hold its reply until a button is clicked or the session moves on
            hook(id, j)
            pending.removeValue(forKey: id)?.reply(Data())
            pending[id] = Pending(tool: j["tool_name"] as? String ?? "", input: j["tool_input"] as? [String: Any] ?? [:], reply: reply)
            return
        default: break
        }
        reply(Data())
    }

    /// A button on the notch or the phone. Returns why it couldn't answer, if it couldn't.
    @discardableResult
    func answer(_ id: String, choice: String? = nil, pick label: String? = nil) -> String? {
        guard let p = pending[id] else { return "Already answered" }
        if let label {
            guard p.options.contains(label), !p.multiSelect else { return "That option isn't on offer any more" }
            pick(id, label)
            return nil
        }
        switch (p.kind, choice) {
        case ("permission", "allow"): decide(id, ["behavior": "allow"])
        case ("permission", "deny"): decide(id, ["behavior": "deny", "message": "The user denied this from Clawd Notch."])
        case ("plan", "approve"): decide(id, ["behavior": "allow", "updatedInput": p.input])
        case ("plan", "keep"): decide(id, ["behavior": "deny", "message": "The user wants to keep planning."])
        default: return "That answer doesn't fit what's being asked"
        }
        return nil
    }

    /// Answer the session's box the way Claude Code's PermissionRequest hook expects.
    func decide(_ id: String, _ decision: [String: Any]) {
        guard let p = pending.removeValue(forKey: id) else { return }
        let out = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
        p.reply((try? JSONSerialization.data(withJSONObject: out)) ?? Data())
        if var s = sessions[id] {
            set(&s, "wizard", "Thinking…")
            sessions[id] = s
        }
    }

    /// One option picked for the question on screen; once every question has an answer, send them all.
    func pick(_ id: String, _ label: String) {
        guard var p = pending[id], p.answers.count < p.questions.count else { return }
        p.answers[p.questions[p.answers.count]["question"] as? String ?? ""] = label
        if p.answers.count < p.questions.count {
            pending[id] = p
            sessions[id]?.detail = "Asking: " + (p.questions[p.answers.count]["question"] as? String ?? "")
            return
        }
        var input = p.input
        input["answers"] = p.answers
        decide(id, ["behavior": "allow", "updatedInput": input])
    }

    /// Claude Code keeps a file per running session: its pid and whether it is busy. Read them every second.
    func scan() {
        var alive = Set<String>()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: sessionsDir)) ?? [] where name.hasSuffix(".json") {
            guard let data = FileManager.default.contents(atPath: sessionsDir + "/" + name),
                  let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let id = o["sessionId"] as? String, let pid = (o["pid"] as? NSNumber)?.int32Value,
                  o["kind"] as? String ?? "interactive" == "interactive",  // skip `claude -p` runs
                  kill(pid, 0) == 0 else { continue }  // a crash can leave the file behind
            alive.insert(id)
            let old = sessions[id]
            let changed = Date(timeIntervalSince1970: ((o["statusUpdatedAt"] as? NSNumber)?.doubleValue ?? 0) / 1000)
            var s = old ?? Session(id: id, since: changed, seen: changed)  // found mid-session: idle since its last status change
            s.pid = pid
            s.live = o["status"] as? String
            if s.cwd.isEmpty { s.cwd = o["cwd"] as? String ?? "" }
            if s.transcript == nil {  // ~/.claude/projects/<cwd with every symbol turned into "-">/<id>.jsonl
                s.transcript = NSHomeDirectory() + "/.claude/projects/"
                    + String(s.cwd.map { $0.isLetter || $0.isNumber ? $0 : "-" }) + "/\(id).jsonl"
            }
            if s.title == nil { s.title = title(s.transcript) }
            if s.live == "idle", s.needsYou {  // Esc on the box sends no hook; Claude Code says "waiting" while it is up, "idle" after
                pending.removeValue(forKey: id)?.reply(Data())
                s.needsYou = false
            }
            if s != old { sessions[id] = s }
        }
        for (id, s) in sessions where s.pid != nil && !alive.contains(id) {
            sessions[id] = nil
            pending.removeValue(forKey: id)?.reply(Data())
        }
        vscode = vscode.filter { now.timeIntervalSince($0.value.seen) < 120 }  // the extension re-announces every 30 s
        // Ping once per question as soon as you've been away 90 s, even if you walked off after it asked.
        let waiting = list.filter(\.needsYou)
        pinged.formIntersection(waiting.map(\.id))
        if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 90 {
            for s in waiting where pinged.insert(s.id).inserted { ping(s) }
        }
    }

    /// Bring the session's terminal forward: the exact VS Code terminal tab if the extension knows it, else its app.
    func focus(_ s: Session) {
        if let t = terminal(for: s), let url = URL(string: t.link + (t.link.contains("?") ? "&" : "?") + "pid=\(t.shell)") {
            NSWorkspace.shared.open(url)
            return
        }
        chain(s.pid).lazy.compactMap { NSRunningApplication(processIdentifier: $0) }.first { $0.activationPolicy == .regular }?.activate()
    }

    /// The VS Code window and terminal shell a session runs in, once the extension has reported them.
    func terminal(for s: Session) -> (link: String, shell: Int32)? {
        let mine = chain(s.pid)
        for (link, w) in vscode { if let shell = mine.first(where: w.pids.contains) { return (link, shell) } }
        return nil
    }

    private func chain(_ pid: Int32?) -> [Int32] {  // the session's process and its parents, up to launchd
        guard let pid else { return [] }
        var chain: [Int32] = [pid]
        while chain.count < 12, let p = parent(of: chain.last!), p > 1 { chain.append(p) }
        return chain
    }

    private func parent(of pid: Int32) -> Int32? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    /// Claude Code hook events: what each session is doing, and whether it is waiting on you.
    private func hook(_ id: String, _ j: [String: Any]) {
        let event = j["hook_event_name"] as? String ?? ""
        let tool = j["tool_name"] as? String ?? ""
        let input = j["tool_input"] as? [String: Any] ?? [:]
        print(event, tool, id.prefix(8))
        if event == "SessionEnd" {
            sessions[id] = nil
            pending.removeValue(forKey: id)?.reply(Data())
            return
        }
        var s = sessions[id] ?? Session(id: id)
        s.cwd = j["cwd"] as? String ?? s.cwd
        s.transcript = j["transcript_path"] as? String ?? s.transcript
        s.seen = Date()
        // Answered in the terminal (its tool moved on) or the turn is over: let the waiting hook go with no answer.
        if let p = pending[id], ["UserPromptSubmit", "Stop", "StopFailure"].contains(event)
            || (["PostToolUse", "PostToolUseFailure", "PermissionDenied"].contains(event) && tool == p.tool) {
            pending.removeValue(forKey: id)?.reply(Data())
        }
        switch event {
        case "SessionStart": set(&s, "movie", "Ready")
        case "UserPromptSubmit": set(&s, "wizard", "Thinking…")
        // With bypass on, these three are the only times a session stops and waits for you.
        case "PreToolUse" where tool == "AskUserQuestion": ask(&s, "Asking: " + question(input))
        case "PreToolUse" where tool == "ExitPlanMode": ask(&s, "Wants you to approve a plan")
        case "PermissionRequest": ask(&s, "Wants permission: " + describe(tool, input))
        case "Notification" where ["permission_prompt", "elicitation_dialog"].contains(j["notification_type"] as? String):
            ask(&s, j["message"] as? String ?? "Needs you")
        case "PreToolUse": set(&s, anim(for: tool), describe(tool, input))
        case "PostToolUse", "PostToolUseFailure", "PermissionDenied": set(&s, "wizard", "Thinking…")
        case "Stop": set(&s, "champ", "Done")
        case "StopFailure": set(&s, "movie", "Stopped on an error")
        case "PreCompact": set(&s, "cutter", "Compacting the context…")
        case "PostCompact": set(&s, j["trigger"] as? String == "auto" ? "wizard" : "movie", "Compacted")
        default: break  // idle reminders and the rest change nothing
        }
        if s.title == nil || event == "Stop" || event == "UserPromptSubmit" { s.title = title(s.transcript) ?? s.title }
        sessions[id] = s
    }

    /// The status line: context use per session.
    private func status(_ id: String, _ j: [String: Any]) {
        var s = sessions[id] ?? Session(id: id)
        let ctx = j["context_window"] as? [String: Any]
        s.ctxPct = (ctx?["used_percentage"] as? NSNumber)?.doubleValue ?? s.ctxPct
        s.ctxSize = (ctx?["context_window_size"] as? NSNumber)?.intValue ?? s.ctxSize
        s.model = (j["model"] as? [String: Any])?["display_name"] as? String ?? s.model
        s.cwd = (j["workspace"] as? [String: Any])?["current_dir"] as? String ?? j["cwd"] as? String ?? s.cwd
        s.transcript = j["transcript_path"] as? String ?? s.transcript
        if s.title == nil { s.title = title(s.transcript) }
        s.seen = Date()
        sessions[id] = s
    }

    private func set(_ s: inout Session, _ anim: String, _ detail: String) {
        if s.anim != anim { s.since = Date() }
        s.anim = anim
        s.detail = detail
        s.needsYou = pending[s.id] != nil  // a parallel tool moving on doesn't answer the box still on screen
    }

    private func ask(_ s: inout Session, _ detail: String) {
        guard !s.needsYou else { return }  // the permission hook and its notification both land here: one alert
        s.needsYou = true
        s.anim = "voice"
        s.since = Date()
        s.detail = detail
        alertUntil = Date().addingTimeInterval(6)
        if !testing { NSSound(named: "Glass")?.play() }
    }

    private func anim(for tool: String) -> String {
        switch tool {
        case "Bash": return "coder"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "builder"
        case "Read", "Grep", "Glob", "LS": return "camera"
        case "WebSearch", "WebFetch": return "skater"
        case "Agent", "Task": return "dj"
        default: return tool.hasPrefix("mcp__") ? "skater" : "wizard"
        }
    }

    private func describe(_ tool: String, _ input: [String: Any]) -> String {
        let file = ((input["file_path"] ?? input["notebook_path"]) as? String).map { ($0 as NSString).lastPathComponent } ?? ""
        switch tool {
        case "Bash": return input["description"] as? String ?? "$ " + (input["command"] as? String ?? "")
        case "Edit", "MultiEdit", "NotebookEdit": return "Editing " + file
        case "Write": return "Writing " + file
        case "Read": return "Reading " + file
        case "Grep", "Glob": return "Searching for " + (input["pattern"] as? String ?? "files")
        case "WebSearch": return "Searching the web: " + (input["query"] as? String ?? "")
        case "WebFetch": return "Reading " + ((input["url"] as? String).flatMap { URL(string: $0)?.host } ?? "a web page")
        case "Agent", "Task": return "Agent: " + (input["description"] as? String ?? "working")
        case "Skill": return "Using the " + (input["skill"] as? String ?? "") + " skill"
        default: return "Using " + (tool.hasPrefix("mcp__") ? tool.split(separator: "_").filter { !$0.isEmpty }.dropFirst().joined(separator: " ") : tool)
        }
    }

    private func question(_ input: [String: Any]) -> String {
        (input["questions"] as? [[String: Any]])?.first?["question"] as? String ?? "a question"
    }

    /// The name you gave the session with /rename, else the one Claude Code wrote for it.
    private func title(_ path: String?) -> String? {
        guard let path, let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: end > 400_000 ? end - 400_000 : 0)  // shortcut: only the tail is read; a rename further back is missed
        let lines = String(decoding: h.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").reversed()
        for key in ["customTitle", "aiTitle"] {
            for line in lines where line.contains("\"\(key)\"") {
                if let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let t = o[key] as? String {
                    return t
                }
            }
        }
        return nil
    }

    // MARK: The phone

    /// The phone page over Tailscale. Server already hung up on everyone but the phone; these checks stop a web page open
    /// on the phone from using it: the Host must be this Mac (no DNS rebinding), and writes need a header a form can't send.
    func phone(_ path: String, _ body: Data, _ headers: [String: String], _ reply: @escaping (Data) -> Void) {
        let host = (headers["host"] ?? "").split(separator: ":").first.map(String.init) ?? ""
        guard host == phoneHost.flatMap({ URL(string: $0)?.host }) || host.hasSuffix(".ts.net") || !host.contains(".")
        else { return reply(Data()) }
        let parts = path.split(separator: "?", maxSplits: 1).map(String.init)
        let route = parts.first ?? "/", query = parts.count > 1 ? parts[1] : ""
        guard route.hasPrefix("/api/") else { return reply(file(route)) }
        let post = headers[":method"] == "POST"
        guard !post || headers["x-clawd"] == "1" else { return reply(json(["ok": false, "error": "Missing X-Clawd header"])) }
        let j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        let id = j["id"] as? String ?? URLComponents(string: "?" + query)?.queryItems?.first { $0.name == "id" }?.value ?? ""
        switch (route, post) {
        case ("/api/state", false): reply(json(["sessions": list.map(row)]))
        case ("/api/chat", false): reply(json(["items": chat(id)]))
        case ("/api/answer", true):
            let error = answer(id, choice: j["choice"] as? String, pick: j["pick"] as? String)
            reply(json(error.map { ["ok": false, "error": $0] } ?? ["ok": true]))
        case ("/api/send", true):
            let error = send(id, (j["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
            reply(json(error.map { ["ok": false, "error": $0] } ?? ["ok": true]))
        case ("/api/push", false): reply(json(["key": push.publicKey]))
        case ("/api/push", true):
            let error: String? = push.subscribe(j) ? nil : "That isn't a push subscription"
            reply(json(error.map { ["ok": false, "error": $0] } ?? ["ok": true]))
        default: reply(json(["ok": false, "error": "No such thing"]))
        }
    }

    private func row(_ s: Session) -> [String: Any] {
        let p = pending[s.id]
        let ask: Any = p.map { p in
            ["kind": p.kind, "text": p.text ?? NSNull(), "options": p.multiSelect ? [] : p.options, "multiSelect": p.multiSelect,
             "step": p.questions.count > 1 ? "\(p.answers.count + 1) of \(p.questions.count)" : NSNull()] as [String: Any]
        } ?? NSNull()
        return ["id": s.id, "name": s.name, "folder": s.folder, "anim": s.shown(at: now), "needsYou": s.needsYou,
                "detail": p?.kind == "question" ? "Asking you" : s.detail,  // the question itself is in "ask"
                "busy": s.busy(at: now), "since": s.since.timeIntervalSince1970, "ctx": s.ctxPct ?? NSNull(),
                "model": s.model ?? NSNull(), "canType": terminal(for: s) != nil, "ask": ask]
    }

    private var phoneDir: String {
        ProcessInfo.processInfo.environment["CLAWD_NOTCH_PHONE_DIR"] ?? (Bundle.main.resourcePath ?? "") + "/phone"
    }

    private func file(_ route: String) -> Data {
        let name = route == "/" ? "index.html" : String(route.dropFirst())
        guard !name.contains("..") else { return Data() }
        return FileManager.default.contents(atPath: phoneDir + "/" + name) ?? Data()
    }

    /// Type a prompt into the session's VS Code terminal, through the extension's waiting request.
    func send(_ id: String, _ text: String) -> String? {
        guard !text.isEmpty else { return "Nothing to send" }
        guard let s = sessions[id] else { return "That session has ended" }
        guard pending[id] == nil, !s.needsYou else { return "Answer what it's asking first" }  // keys typed into a question box pick options
        guard let t = terminal(for: s) else { return "Open this session's VS Code window to type from your phone" }
        guard now.timeIntervalSince(polled[t.link] ?? .distantPast) < 40 else { return "VS Code isn't listening: reload its window" }
        outbox[t.shell, default: []].append(text)
        deliver()
        return nil
    }

    private func deliver() {
        for (link, box) in inbox {
            let mine = outbox.filter { box.pids.contains($0.key) }
            guard !mine.isEmpty else { continue }
            mine.keys.forEach { outbox[$0] = nil }
            inbox[link] = nil
            box.reply(json(["messages": mine.flatMap { pid, texts in texts.map { ["pid": pid, "text": $0] as [String: Any] } }]))
        }
    }

    /// The conversation for the phone: your prompts, Claude's words, one line per tool, from the end of the transcript.
    func chat(_ id: String) -> [[String: Any]] {
        guard let path = sessions[id]?.transcript, let h = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        if let c = chats[path], c.size == end { return c.items }
        try? h.seek(toOffset: end > 2_000_000 ? end - 2_000_000 : 0)  // shortcut: only the last 2 MB is read; older turns don't show
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var items: [[String: Any]] = []
        for line in h.readDataToEndOfFile().split(separator: UInt8(ascii: "\n")) {
            guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], o["isMeta"] as? Bool != true,
                  o["isSidechain"] as? Bool != true, let m = o["message"] as? [String: Any] else { continue }
            let at = (o["timestamp"] as? String).flatMap(iso.date)?.timeIntervalSince1970 ?? 0
            func add(_ role: String, _ text: String) { if !text.isEmpty { items.append(["role": role, "text": text, "at": at]) } }
            let blocks = m["content"] as? [[String: Any]] ?? []
            switch o["type"] as? String {
            case "user":
                if let text = m["content"] as? String { add("user", prompt(text)) }
                for b in blocks where b["type"] as? String == "text" { add("user", prompt(b["text"] as? String ?? "")) }
            case "assistant":
                for b in blocks {
                    if b["type"] as? String == "text" { add("assistant", (b["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) }
                    if b["type"] as? String == "tool_use", let name = b["name"] as? String { add("tool", describe(name, b["input"] as? [String: Any] ?? [:])) }
                }
            default: break
            }
        }
        items = Array(items.suffix(80))
        chats[path] = (end, items)
        return items
    }

    /// A prompt as you typed it; a slash command as its name; Claude Code's own <tagged> messages left out.
    private func prompt(_ text: String) -> String {
        if let a = text.range(of: "<command-name>"), let b = text.range(of: "</command-name>", range: a.upperBound..<text.endIndex) {
            return String(text[a.upperBound..<b.lowerBound])
        }
        return text.hasPrefix("<") ? "" : text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A ping on the phone (scan() sends it once you're away). Says which session, never what it asks.
    /// The Home Screen app's own notification once it has subscribed (a tap opens it); ntfy with the Voice Clawd until then.
    private func ping(_ s: Session) {
        guard !testing else { return }
        let message = pending[s.id]?.kind == "plan" ? "Wants you to approve a plan" : "Needs you"
        if push.subscribed { return push.send(["title": s.name, "body": message, "url": "/#" + s.id]) }
        guard let topic = config["ntfy"] as? String, !topic.isEmpty, let url = URL(string: "https://ntfy.sh/" + topic) else { return }
        let ascii = { (t: String) in t.allSatisfy(\.isASCII) ? t : "=?UTF-8?B?" + Data(t.utf8).base64EncodedString() + "?=" }  // headers are ASCII
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.httpBody = png("voice")
        req.setValue("clawd.png", forHTTPHeaderField: "Filename")
        req.setValue(ascii(s.name), forHTTPHeaderField: "Title")
        req.setValue(ascii(message), forHTTPHeaderField: "Message")
        if let phoneHost { req.setValue("\(phoneHost)/#\(s.id)", forHTTPHeaderField: "Click") }
        URLSession.shared.dataTask(with: req).resume()
    }

    func json(_ o: Any) -> Data { (try? JSONSerialization.data(withJSONObject: o)) ?? Data() }
}

/// A Clawd's first frame as a PNG, big and crisp on black: what a ping shows on the lock screen.
func png(_ anim: String, scale: Int = 12) -> Data? {
    guard let a = anims[anim], let frame = images[anim]?.first else { return nil }
    let side = (max(a.width, a.height) + 6) * scale
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .none
    NSColor.black.setFill()
    NSRect(x: 0, y: 0, width: side, height: side).fill()
    let w = a.width * scale, h = a.height * scale
    frame.draw(in: NSRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

