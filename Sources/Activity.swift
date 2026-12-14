import Foundation
import SQLite3

enum Phase: String, CaseIterable {
    case running = "执行中", waiting = "待确认", done = "已完成", idle = "待机"
    case failed = "失败", stopped = "已中断", stale = "状态未知"
    var live: Bool { self == .running || self == .waiting }
    var priority: Int { self == .waiting ? 2 : (self == .running ? 1 : 0) }
}

struct Activity: Equatable {
    let agent: String
    let phase: Phase
    let date: Date
    let evidence: String
    static func preferred(_ a: Activity, _ b: Activity) -> Bool {
        a.phase.priority == b.phase.priority ? a.date > b.date : a.phase.priority > b.phase.priority
    }
    func validated(at now: Date) -> Activity? {
        let age = now.timeIntervalSince(date)
        guard age < 86400, age >= -120 else { return nil }
        if (phase == .running && age > 600) || (phase == .waiting && age > 3600) {
            return Activity(agent:agent,phase:.stale,date:date,evidence:"长时间未收到新事件")
        }
        return self
    }
    var explanation: String {
        let stamp = date.formatted(date:.omitted,time:.standard)
        return "\(agent) · \(phase.rawValue)  \(stamp)\n\(evidence)"
    }
}

let buddyID = "com.tencent.workbuddy.mac"
let claudeID = "com.anthropic.claudefordesktop"
let desktopID = "com.openai.codex"

struct ActivityScope: Equatable {
    let paths: Set<String>
    let clients: Set<String>
    static let supported: Set<String> = [buddyID,claudeID,desktopID]
}

typealias ActivityMap = [String:[Activity]]

// Only fixed SELECTs for identifiers, paths, timestamps and lifecycle metadata.
private final class ReadDB {
    private var db: OpaquePointer?
    init?(_ file: URL) {
        guard sqlite3_open_v2(file.path,&db,SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX,nil) == SQLITE_OK else {
            sqlite3_close(db); db = nil; return nil
        }
        sqlite3_busy_timeout(db,35)
    }
    deinit { sqlite3_close(db) }
    func rows(_ sql: String, _ arg: String? = nil) -> [[String]] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        if let arg { sqlite3_bind_text(stmt,1,arg,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }
        var result = [[String]]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append((0..<sqlite3_column_count(stmt)).map { i in
                sqlite3_column_text(stmt,i).map { String(cString:$0) } ?? ""
            })
        }
        return result
    }
}

enum Feed: String {
    case codex = "Codex", claude = "Claude Code", buddy = "WorkBuddy"
}

// Decode only lifecycle fields. Never use task wording, reasoning, arguments or output to infer status.
private struct Record: Decodable {
    struct Tool: Decodable { let type, name: String? }
    struct Message: Decodable {
        let stop_reason: String?
        let content: [Tool]?
        enum Keys: CodingKey { case stop_reason, content }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy:Keys.self)
            stop_reason = try? c.decode(String.self,forKey:.stop_reason)
            content = try? c.decode([Tool].self,forKey:.content)
        }
    }
    struct Body: Decodable { let type, name: String? }
    let type: String
    let subtype, name, role, stopReason, cwd, entrypoint: String?
    let isSidechain, isApiErrorMessage: Bool?
    let payload: Body?
    let message: Message?
    let stamp: String?
    let millis: Double?
    enum Keys: CodingKey { case type, subtype, name, role, stopReason, cwd, entrypoint, isSidechain, isApiErrorMessage, payload, message, timestamp }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy:Keys.self)
        type = try c.decode(String.self,forKey:.type)
        func str(_ key: Keys) -> String? { try? c.decode(String.self,forKey:key) }
        subtype = str(.subtype); name = str(.name); role = str(.role); stopReason = str(.stopReason)
        cwd = str(.cwd); entrypoint = str(.entrypoint)
        isSidechain = try? c.decode(Bool.self,forKey:.isSidechain)
        isApiErrorMessage = try? c.decode(Bool.self,forKey:.isApiErrorMessage)
        payload = try? c.decode(Body.self,forKey:.payload)
        message = type == "assistant" ? try? c.decode(Message.self,forKey:.message) : nil
        stamp = str(.timestamp)
        millis = try? c.decode(Double.self,forKey:.timestamp)
    }
    func phase(_ feed: Feed) -> (Phase,String)? {
        let questions = ["AskUserQuestion","ask_user_question","request_user_input","ask_followup_question"]
        switch feed {
        case .codex:
            if type == "response_item" {
                if ["function_call","custom_tool_call"].contains(payload?.type ?? ""), questions.contains(payload?.name ?? "") { return (.waiting,"请求用户输入") }
                if ["function_call_output","custom_tool_call_output"].contains(payload?.type ?? "") { return (.running,"收到工具返回") }
                return nil
            }
            guard type == "event_msg" else { return nil }
            switch payload?.type {
            case "task_started","turn_started": return (.running,"本轮已开始")
            case "task_complete","task_completed","turn_completed": return (.done,"本轮已结束")
            case "turn_aborted","task_cancelled": return (.stopped,"本轮被中断")
            case "turn_failed","task_failed": return (.failed,"本轮执行失败")
            case "request_user_input","exec_approval_request","apply_patch_approval_request","request_permissions": return (.waiting,"请求输入或授权")
            case "user_message","exec_command_begin","exec_command_end","patch_apply_end","mcp_tool_call_end": return (.running,"本轮有新活动")
            default: return nil
            }
        case .buddy:
            switch type {
            case "acp-terminal-state":
                switch stopReason {
                case "end_turn","completed": return (.done,"WorkBuddy 本轮已结束")
                case "cancelled","canceled","interrupted": return (.stopped,"WorkBuddy 已取消本轮")
                case "error","failed","max_tokens","max_turn_requests": return (.failed,"本轮异常结束")
                default: return (.stale,"未识别的结束原因")
                }
            case "function_call":
                return questions.contains(name ?? "") ? (.waiting,"正在请求输入") : (.running,"工具调用中")
            case "function_call_result","reasoning": return (.running,"本轮有新活动")
            case "message" where role == "user": return (.running,"已提交新一轮任务")
            default: return nil
            }
        case .claude:
            guard isSidechain != true else { return nil }
            if type == "user" { return (.running,"收到输入或工具返回") }
            if type == "system" && subtype == "turn_duration" { return (.done,"本轮已结束") }
            guard type == "assistant" else { return nil }
            if isApiErrorMessage == true { return (.failed,"模型请求失败") }
            switch message?.stop_reason {
            case "end_turn","stop_sequence": return (.done,"Claude 本轮已结束")
            case "max_tokens","refusal": return (.stopped,"Claude 提前停止")
            default:
                if message?.content?.contains(where: { $0.type == "tool_use" && questions.contains($0.name ?? "") }) == true {
                    return (.waiting,"Claude 请求用户输入")
                }
                return (.running,"Claude 正在处理")
            }
        }
    }
}

struct Signal {
    let activity: Activity
    let cwd, entrypoint: String?
}

// Runs on a single background queue. Read the tail, never follow a path outside the source directory.
final class ActivityReader {
    let home: URL
    private let decoder = JSONDecoder()
    private let iso = ISO8601DateFormatter()
    private let seconds = ISO8601DateFormatter()
    private struct CacheEntry {
        let inode: UInt64
        let offset: UInt64
        let modified: Date
        let signal: Signal?
    }
    private var cache = [URL:CacheEntry]()
    private var buddyPaths = [String:URL]()
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
        iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    }
    private func decode(_ bytes: Data, _ feed: Feed) -> Signal? {
        guard let row = try? decoder.decode(Record.self,from:bytes), let (phase,evidence) = row.phase(feed) else { return nil }
        let date = row.millis.map { Date(timeIntervalSince1970:$0/1000) } ?? row.stamp.flatMap { iso.date(from:$0) ?? seconds.date(from:$0) }
        guard let date else { return nil }
        return Signal(activity:Activity(agent:feed.rawValue,phase:phase,date:date,evidence:evidence),cwd:row.cwd,entrypoint:row.entrypoint)
    }
    func last(_ url: URL, _ feed: Feed) -> Signal? {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath:url.path), attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? UInt64, let modified = attrs[.modificationDate] as? Date,
              let inode = attrs[.systemFileNumber] as? UInt64, size > 0 else { return nil }
        var prev = cache[url]
        if let c = prev {
            if c.inode == inode && c.modified == modified && c.offset == size { return c.signal }
            if c.inode != inode || size <= c.offset { prev = nil }
        }
        guard let file = try? FileHandle(forReadingFrom:url) else { return nil }
        defer { try? file.close() }
        var cursor = size
        let floor = max(prev?.offset ?? 0, size > 16777216 ? size - 16777216 : 0)
        var fragment = Data()
        var signal: Signal?
        var skipped = false
        var complete = true
        var discardTail = false
        do {
            while cursor > floor && signal == nil {
                let start = cursor - min(cursor-floor,262144)
                try file.seek(toOffset:start)
                guard let block = try file.read(upToCount:Int(cursor-start)), block.count == Int(cursor-start) else { return nil }
                if cursor == size { complete = block.last == 10; discardTail = !complete }
                // Scan backwards by line. Never interpret an incomplete last record.
                var end = block.count
                block.withUnsafeBytes { (raw:UnsafeRawBufferPointer) in
                    for i in stride(from:block.count-1,through:-1,by:-1) {
                        if i >= 0 && raw[i] != 10 { continue }
                        let begin = i+1
                        let length = end-begin
                        if length + fragment.count > 4_194_304 { skipped = true }
                        if !skipped && length > 0 {
                            var line = block.subdata(in:begin..<end)
                            line.append(fragment)
                            fragment = line
                        }
                        if i < 0 && start > 0 && start != prev?.offset { break }
                        if !skipped && !fragment.isEmpty && !discardTail {
                            signal = decode(fragment,feed)
                            if signal != nil { break }
                        }
                        skipped = false
                        fragment = Data()
                        end = i
                        discardTail = false
                    }
                }
                cursor = start
            }
        } catch { return nil }
        if signal == nil && cursor == prev?.offset { signal = prev?.signal }
        if complete {
            if cache.count >= 160 { cache.removeAll(keepingCapacity:true) }
            cache[url] = CacheEntry(inode:inode,offset:size,modified:modified,signal:signal)
        }
        return signal
    }

    private func codex(_ scope:ActivityScope, now:Date, add:(String,Activity)->Void) {
        guard !scope.paths.isEmpty || scope.clients.contains(desktopID),
              let db = ReadDB(home.appendingPathComponent(".codex/state_5.sqlite")) else { return }
        let base = home.appendingPathComponent(".codex/sessions").resolvingSymlinksInPath().path + "/"
        let history = ReadDB(home.appendingPathComponent(".codex/thread_history_1.sqlite"))
        let records = db.rows("""
            SELECT id,cwd,rollout_path,originator,history_mode,updated_at FROM threads
            WHERE archived=0 AND source='vscode' AND updated_at >= ?
            ORDER BY updated_at DESC LIMIT 128
            """,String(Int(now.timeIntervalSince1970)-86400))
        for r in records {
            let key: String
            if r[3] == "codex_vscode" && scope.paths.contains(r[1]) { key = r[1] }
            else if ["codex_work_desktop","Codex Desktop"].contains(r[3]) && scope.clients.contains(desktopID) { key = desktopID }
            else { continue }
            let path = URL(fileURLWithPath:r[2]).resolvingSymlinksInPath()
            var activity: Activity?
            if path.path.hasPrefix(base),path.pathExtension == "jsonl" { activity = last(path,.codex)?.activity }
            if r[4] == "paginated", let turn = history?.rows("SELECT status,started_at,completed_at FROM thread_turns WHERE thread_id=? ORDER BY rollout_ordinal DESC LIMIT 1",r[0]).first {
                let phase: Phase? = ["inProgress":.running,"completed":.done,"interrupted":.stopped,"failed":.failed][turn[0]]
                if let phase, let ts = Double(phase.live ? turn[1] : turn[2]) {
                    let time = Date(timeIntervalSince1970:ts)
                    if activity == nil || time > activity!.date {
                        activity = Activity(agent:"Codex",phase:phase,date:time,evidence:"Codex 任务索引")
                    }
                }
            }
            if let a = activity {
                if a.phase == .running, let ts = Double(r[5]), ts > a.date.timeIntervalSince1970 {
                    add(key,Activity(agent:a.agent,phase:a.phase,date:Date(timeIntervalSince1970:ts),evidence:a.evidence))
                } else { add(key,a) }
            }
        }
    }

    private func buddy(now:Date, add:(String,Activity)->Void) {
        guard let db = ReadDB(home.appendingPathComponent(".workbuddy/workbuddy.db")) else { return }
        let root = home.appendingPathComponent(".workbuddy/projects")
        let items = db.rows("""
            SELECT id,status,last_activity_at FROM sessions
            WHERE (deleted_at IS NULL OR deleted_at=-1) AND status!='archived'
              AND coalesce(is_background_automation,0)=0 AND last_activity_at >= ?
            ORDER BY last_activity_at DESC LIMIT 24
            """,String(Int(now.timeIntervalSince1970-86400)*1000))
        let missing = Set(items.map { $0[0] }.filter { buddyPaths[$0] == nil })
        if !missing.isEmpty {
            var needed = missing
            for dir in folders(root) {
                for file in folders(dir) where file.pathExtension == "jsonl" {
                    let id = file.deletingPathExtension().lastPathComponent
                    if needed.remove(id) != nil { buddyPaths[id] = file }
                }
                if needed.isEmpty { break }
            }
        }
        for r in items {
            if let f = buddyPaths[r[0]], let signal = last(f,.buddy) { add(buddyID,signal.activity) }
            else if r[1] == "completed", let t = Double(r[2]) {
                add(buddyID,Activity(agent:"WorkBuddy",phase:.done,date:Date(timeIntervalSince1970:t/1000),evidence:"WorkBuddy 会话标记完成"))
            }
        }
    }
    private func folders(_ url:URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at:url,includingPropertiesForKeys:[.contentModificationDateKey,.isSymbolicLinkKey],options:.skipsHiddenFiles))?.filter {
            (try? $0.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) == false
        } ?? []
    }
    private func claude(_ scope:ActivityScope, now:Date, add:(String,Activity)->Void) {
        let desktop = scope.clients.contains(claudeID)
        guard desktop || !scope.paths.isEmpty else { return }
        let root = home.appendingPathComponent(".claude/projects")
        let names = Set(scope.paths.map { path in
            String(path.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
        })
        for dir in folders(root) where desktop || names.contains(dir.lastPathComponent) {
            for file in folders(dir) where file.pathExtension == "jsonl" {
                guard let date = try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
                      now.timeIntervalSince(date) < 86400, let s = last(file,.claude) else { continue }
                if s.entrypoint == "claude-vscode", let cwd = s.cwd, scope.paths.contains(cwd) { add(cwd,s.activity) }
                else if desktop && s.entrypoint?.hasPrefix("claude-desktop") == true { add(claudeID,s.activity) }
            }
        }
    }
    func scan(_ scope:ActivityScope, now:Date = Date()) -> ActivityMap {
        var map = ActivityMap()
        func add(_ key:String,_ activity:Activity) {
            guard let a = activity.validated(at:now) else { return }
            map[key,default:[]].append(a)
        }
        codex(scope,now:now,add:add)
        if scope.clients.contains(buddyID) { buddy(now:now,add:add) }
        claude(scope,now:now,add:add)
        return map.mapValues { records in
            let sorted = records.sorted(by:Activity.preferred)
            let active = sorted.filter { $0.phase.live }
            return active.isEmpty ? Array(sorted.prefix(1)) : active
        }
    }
}
