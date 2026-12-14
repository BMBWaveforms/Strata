import Foundation
import SQLite3

@main struct ActivityTests {
    static func main() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("ChuangXu-\(UUID().uuidString)")
        defer { try? fm.removeItem(at:home) }
        let reader = ActivityReader(home:home)
        let time = Date(timeIntervalSince1970:1797230000)
        let iso = ISO8601DateFormatter().string(from:time)
        let ms = Int(time.timeIntervalSince1970*1000)
        func file(_ name:String) throws -> URL {
            let url = home.appendingPathComponent(name)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            return url
        }
        func sql(_ name:String,_ query:String) throws {
            let path = try file(name)
            var db: OpaquePointer?
            precondition(sqlite3_open(path.path,&db) == SQLITE_OK)
            defer { sqlite3_close(db) }
            precondition(sqlite3_exec(db,query,nil,nil,nil) == SQLITE_OK)
        }
        func append(_ url:URL,_ str:String) throws {
            if !fm.fileExists(atPath:url.path) { fm.createFile(atPath:url.path,contents:nil) }
            let f = try FileHandle(forWritingTo:url)
            defer { try? f.close() }
            try f.seekToEnd()
            try f.write(contentsOf:Data(str.utf8))
        }
        let rollout = try file(".codex/sessions/2026/12/14/a.jsonl")
        let claude = try file(".claude/projects/-tmp-A/x.jsonl")
        let buddy = try file(".workbuddy/projects/whatever/b.jsonl")
        let scope = ActivityScope(paths:["/tmp/A","/tmp/B"],clients:[buddyID])
        try sql(".codex/state_5.sqlite","""
            CREATE TABLE threads(id,cwd,rollout_path,originator,history_mode,updated_at INTEGER,archived,source);
            INSERT INTO threads VALUES
            ('a','/tmp/A','\(rollout.path)','codex_vscode','legacy',1797230000,0,'vscode'),
            ('b','/tmp/B','','codex_vscode','paginated',1797230000,0,'vscode'),
            ('c','/other/A','\(rollout.path)','codex_vscode','legacy',1797230000,0,'vscode'),
            ('d','/tmp/A','\(rollout.path)','codex_vscode','legacy',1797230000,0,'subagent');
            """)
        try sql(".codex/thread_history_1.sqlite","CREATE TABLE thread_turns(thread_id,status,started_at,completed_at,rollout_ordinal);INSERT INTO thread_turns VALUES('b','inProgress',1797230000,NULL,1);")
        try sql(".workbuddy/workbuddy.db","CREATE TABLE sessions(id,status,last_activity_at INTEGER,deleted_at,is_background_automation);INSERT INTO sessions VALUES('b','active',\(ms),NULL,0);")
        func codex(_ type:String) -> String {
            "{\"timestamp\":\"\(iso)\",\"type\":\"event_msg\",\"payload\":{\"type\":\"\(type)\"}}\n"
        }
        func snapshot(_ seconds:Double = 0) -> ActivityMap { reader.scan(scope,now:time.addingTimeInterval(seconds)) }
        try append(rollout,codex("task_started"))
        let first = snapshot()
        precondition(first.count == 2 && first["/tmp/A"]?.count == 1 && first["/tmp/B"]?.first?.phase == .running)
        try append(rollout,codex("exec_approval_request"))
        precondition(snapshot()["/tmp/A"]?.first?.phase == .waiting)
        try append(rollout,codex("exec_command_begin"))
        precondition(snapshot()["/tmp/A"]?.first?.phase == .running)
        try append(rollout,codex("task_complete"))
        precondition(snapshot()["/tmp/A"]?.first?.phase == .done)
        try append(rollout,codex("task_started")+codex("turn_aborted"))
        precondition(snapshot()["/tmp/A"]?.first?.phase == .stopped)
        try append(rollout,codex("task_failed"))
        precondition(snapshot()["/tmp/A"]?.first?.phase == .failed)
        try append(rollout,String(codex("task_started").dropLast()))
        precondition(snapshot()["/tmp/A"]?.first?.phase == .failed)
        try append(rollout,"\n")
        precondition(snapshot()["/tmp/A"]?.first?.phase == .running)
        try append(rollout,"{\"type\":\"message\",\"text\":\"" + String(repeating:"x",count:800000) + "task_complete\"}\n")
        precondition(snapshot()["/tmp/A"]?.first?.phase == .running)
        precondition(ActivityReader(home:home).scan(scope,now:time)["/tmp/A"]?.first?.phase == .running)
        precondition(snapshot(601)["/tmp/A"]?.first?.phase == .stale)
        precondition(snapshot(86500).isEmpty)
        try sql(".codex/thread_history_1.sqlite","UPDATE thread_turns SET status='completed',completed_at=1797230000")
        precondition(snapshot()["/tmp/B"]?.first?.phase == .done)
        print("PASS Codex modes, exact path, transitions, partial writes, cache, stale status")
        func cc(_ content:String) throws {
            try append(claude,"{\"type\":\"assistant\",\"entrypoint\":\"claude-vscode\",\"cwd\":\"/tmp/A\",\"timestamp\":\"\(iso)\",\"message\":\(content)}\n")
        }
        try cc(#"{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"AskUserQuestion"}]}"#)
        let mixed = snapshot()["/tmp/A"]!
        precondition(mixed.count == 2 && mixed.first?.phase == .waiting && mixed.first?.agent == "Claude Code")
        try cc(#"{"stop_reason":"end_turn"}"#)
        precondition(snapshot()["/tmp/A"]?.count == 1 && snapshot()["/tmp/A"]?.first?.phase == .running)
        try append(rollout,codex("turn_aborted"))
        try append(claude,"{\"type\":\"assistant\",\"entrypoint\":\"claude-vscode\",\"cwd\":\"/tmp/A\",\"timestamp\":\"\(iso)\",\"isApiErrorMessage\":true}\n")
        precondition(reader.last(claude,.claude)?.activity.phase == .failed)
        print("PASS Claude Code, simultaneous agents, waiting priority")
        try append(buddy,"{\"type\":\"message\",\"role\":\"user\",\"timestamp\":\(ms)}\n")
        precondition(snapshot()[buddyID]?.first?.phase == .running)
        try append(buddy,"{\"type\":\"function_call\",\"name\":\"AskUserQuestion\",\"timestamp\":\(ms)}\n")
        precondition(snapshot()[buddyID]?.first?.phase == .waiting)
        try append(buddy,"{\"type\":\"acp-terminal-state\",\"stopReason\":\"end_turn\",\"timestamp\":\(ms)}\n")
        precondition(snapshot()[buddyID]?.first?.phase == .done)
        try append(buddy,"{\"type\":\"acp-terminal-state\",\"stopReason\":\"cancelled\",\"timestamp\":\(ms)}\n")
        precondition(snapshot()[buddyID]?.first?.phase == .stopped)
        precondition(reader.scan(ActivityScope(paths:[],clients:[]),now:time).isEmpty)
        print("PASS WorkBuddy terminal events override active, disabled scope")
    }
}
