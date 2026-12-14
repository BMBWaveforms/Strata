import SwiftUI
import CryptoKit

enum Filter: Hashable { case all, code, agent, pins, project(String), phase(Phase) }
struct LabelInfo: Codable, Equatable {
    var alias = ""
    var group = ""
    var pinned = false
}
private struct Preferences: Codable {
    var labels: [String:LabelInfo] = [:]
    var extra = Set<String>()
    var excluded = Set<String>()
}
func matchesQuery(_ query:String, fields:[String]) -> Bool {
    let words = query.folded.split(whereSeparator: { $0.isWhitespace })
    if words.isEmpty { return true }
    let text = fields.joined(separator:" ").folded
    if words.allSatisfy({ text.contains($0) }) { return true }
    let latin = text.applyingTransform(.toLatin,reverse:false)?.folded ?? text
    let tokens = latin.split(whereSeparator:{ !$0.isLetter && !$0.isNumber })
    let initials = String(tokens.compactMap(\.first))
    let compact = tokens.joined()
    return words.allSatisfy { text.contains($0) || compact.contains($0) || initials.contains($0) }
}

final class Model: ObservableObject {
    @Published var windows: [Target] = []
    @Published var query = "" { didSet { if query != oldValue { selectedID = nil } } }
    @Published var filter = Filter.all { didSet { selectedID = nil } }
    @Published private(set) var selectedID: String?
    @Published private(set) var openingID: String?
    @Published private(set) var panelSession = 0
    @Published var editing: Target?
    @Published var settings = false
    @Published var focusToken = 0
    @Published var notice = ""
    @Published var shortcut = "⌃⌥Space"
    @Published var trusted = false
    @Published private(set) var activity = ActivityMap()
    // One timestamp per workspace/app and agent. Never store titles, messages or raw paths.
    private var readThrough: [String:Date]
    var focusWindow: (Target, @escaping (String?) -> Void) -> Void = Inventory.focus
    @Published var loadedActivity = false
    @Published var floatingVisible: Bool {
        didSet { defaults.set(floatingVisible,forKey:"floatingVisible"); syncFloating() }
    }
    var floatingCompact: Bool {
        didSet {
            guard oldValue != floatingCompact else { return }
            resizeFloating()
            defaults.set(floatingCompact,forKey:"floatingCompact")
        }
    }
    var resizeFloating: () -> Void = {}
    var syncFloating: () -> Void = {}
    @Published var glassTransparency: Double {
        didSet { defaults.set(glassTransparency,forKey:"glassTransparency") }
    }
    @Published var glassBlur: Double {
        didSet { defaults.set(glassBlur,forKey:"glassBlur"); refreshBlur() }
    }
    var refreshBlur: () -> Void = {}
    @Published var watchesTasks: Bool {
        didSet {
            defaults.set(watchesTasks,forKey:"watchesTasks")
            if !watchesTasks {
                activity = [:]
                loadedActivity = false
                if case .phase = filter { filter = .all }
            }
            syncFloating()
            refreshActivity()
        }
    }
    var refreshActivity: () -> Void = {}
    @Published private var prefs: Preferences
    var dismiss: () -> Void = {}
    var reveal: () -> Void = {}
    let defaults: UserDefaults
    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        readThrough = defaults.dictionary(forKey:"readCompletions") as? [String:Date] ?? [:]
        let cutoff = Date().addingTimeInterval(-86400)
        if readThrough.values.contains(where:{ $0 <= cutoff }) {
            readThrough = readThrough.filter { $0.value > cutoff }
            defaults.set(readThrough,forKey:"readCompletions")
        }
        glassTransparency = min(85,max(25,defaults.object(forKey:"glassTransparency") as? Double ?? 70))
        glassBlur = min(20,max(0,defaults.object(forKey:"glassBlur") as? Double ?? 8))
        floatingVisible = defaults.object(forKey:"floatingVisible") as? Bool ?? true
        floatingCompact = defaults.bool(forKey:"floatingCompact")
        watchesTasks = defaults.object(forKey:"watchesTasks") as? Bool ?? true
        prefs = defaults.data(forKey:"prefs").flatMap { try? JSONDecoder().decode(Preferences.self,from:$0) } ?? Preferences()
    }
    private func save() { defaults.set(try? JSONEncoder().encode(prefs),forKey:"prefs") }
    func info(_ t:Target) -> LabelInfo { prefs.labels[t.key] ?? LabelInfo() }
    func floatingName(_ key:String) -> String {
        if key.hasPrefix("/") {
            if let alias = prefs.labels[vs + ":" + key]?.alias, !alias.isEmpty { return alias }
            return Workspace(url:URL(fileURLWithPath:key,isDirectory:false)).name
        }
        let matches = windows.filter { $0.app.bundleIdentifier == key }
        if matches.count == 1,let target = matches.first,!info(target).alias.isEmpty { return name(target) }
        return [buddyID:"WorkBuddy",claudeID:"Claude",desktopID:"Codex 桌面端"][key] ?? key
    }
    func openFloating(_ key:String) {
        reload()
        let matches = windows.filter { $0.isCode ? $0.folder?.url.path == key : $0.app.bundleIdentifier == key }
        if matches.count == 1, let target = matches.first, !target.ambiguous {
            open(target)
        } else {
            reveal()
            notice = matches.isEmpty ? "暂未找到对应窗口，请检查工作区或应用" : "有多个对应窗口，请在列表中选择"
            if let first = matches.first { query = first.appName }
        }
    }
    func set(_ t:Target,_ value:LabelInfo) {
        prefs.labels[t.key] = value == LabelInfo() ? nil : value
        save()
        reconcile()
    }
    func pin(_ t:Target) {
        var label = info(t)
        label.pinned.toggle()
        set(t,label)
    }
    func enabled(_ id:String) -> Bool { !prefs.excluded.contains(id) && (knownAgents.contains(id) || prefs.extra.contains(id)) }
    func enable(_ id:String,_ value:Bool) {
        if value {
            prefs.excluded.remove(id)
            if !knownAgents.contains(id) { prefs.extra.insert(id) }
        } else {
            prefs.extra.remove(id)
            if knownAgents.contains(id) { prefs.excluded.insert(id) }
        }
        save()
        reload()
    }
    var applications: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && app.bundleIdentifier != nil && app.bundleIdentifier != vs && app.bundleIdentifier != Bundle.main.bundleIdentifier
        }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }
    func name(_ t:Target) -> String { info(t).alias.isEmpty ? t.name : info(t).alias }
    private func activityKey(_ t:Target) -> String? {
        guard watchesTasks else { return nil }
        if t.isCode { return t.folder?.url.path }
        guard let id = t.app.bundleIdentifier, windows.filter({ $0.app.bundleIdentifier == id }).count == 1 else { return nil }
        return id
    }
    func signals(_ t:Target) -> [Activity] {
        guard let key = activityKey(t) else { return [] }
        return activity[key] ?? []
    }
    private func receiptKey(_ source:String, _ agent:String) -> String {
        let bytes = Data((source + "\0" + agent).utf8)
        return Data(SHA256.hash(data:bytes)).base64EncodedString()
    }
    private func markRead(_ source:String, _ completed:Activity) {
        let key = receiptKey(source,completed.agent)
        guard completed.date > (readThrough[key] ?? .distantPast) else { return }
        readThrough[key] = completed.date
        defaults.set(readThrough,forKey:"readCompletions")
        if watchesTasks { updateActivity(activity) }
    }
    func statusHint(_ t:Target) -> String {
        if !watchesTasks { return "" }
        if !loadedActivity { return "正在读取任务状态" }
        let list = signals(t)
        if !list.isEmpty {
            let detail = list.map(\.explanation).joined(separator:"\n")
            return (t.isCode ? "按项目路径匹配" : "应用内的本地任务汇总") + "\n" + detail
        }
        if t.isCode && t.folder == nil { return "未能匹配本地工作区" }
        if !t.isCode && !ActivityScope.supported.contains(t.app.bundleIdentifier ?? "") { return "此应用暂无可用的任务状态来源" }
        if !t.isCode && windows.filter({ $0.app == t.app }).count > 1 { return "多个窗口无法对应到具体任务" }
        return "近 24 小时未找到可确认的本地任务事件"
    }
    func updateActivity(_ next:ActivityMap) {
        var visible = next
        for (source, events) in next {
            guard let event = events.first, event.phase == .done,
                  let seen = readThrough[receiptKey(source,event.agent)], event.date <= seen else { continue }
            // The reader emits one terminal result or a set of live tasks.
            visible[source] = [Activity(agent:event.agent,phase:.idle,date:event.date,
                                        evidence:"上一轮已读，等待新任务")]
        }
        guard visible != activity || !loadedActivity else { return }
        activity = visible
        if !loadedActivity { loadedActivity = true }
        reconcile()
    }
    func group(_ t:Target) -> String {
        if !info(t).group.isEmpty { return info(t).group }
        if t.isCode { return t.name }
        let matching = windows.filter { $0.isCode && $0.name.count >= 3 && t.title.folded.contains($0.name.folded) }
        return matching.count == 1 ? group(matching[0]) : ""
    }
    var groups: [String] { Set(windows.map(group)).filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    func included(_ t:Target, _ tab:Filter) -> Bool {
        switch tab {
        case .all: return true
        case .agent: return !t.isCode
        case .code: return t.isCode
        case .pins: return info(t).pinned
        case .project(let g): return group(t) == g
        case .phase(let phase): return signals(t).contains(where:{ $0.phase == phase })
        }
    }
    func count(_ tab:Filter) -> Int { windows.filter { included($0,tab) }.count }
    func category(_ t:Target) -> Int { info(t).pinned ? 0 : (t.isCode ? 1 : 2) }
    var rows: [Target] {
        windows.filter { item in
            guard included(item,filter) else { return false }
            if query.isEmpty { return true }
            let state = signals(item).map { $0.agent + " " + $0.phase.rawValue }.joined(separator:" ")
            return matchesQuery(query,fields:[name(item),item.name,item.appName,group(item),item.title,item.detail,item.isCode ? "vscode 代码" : "agent AI 助手",state])
        }.sorted { a,b in
            if category(a) != category(b) { return category(a) < category(b) }
            return name(a).localizedStandardCompare(name(b)) == .orderedAscending
        }
    }
    func reconcile() {
        if case .project(let g) = filter, !groups.contains(g) { filter = .all }
        if selectedID != nil && selectedTarget == nil { selectedID = nil }
    }
    func reload() {
        trusted = AXIsProcessTrusted()
        windows = Inventory.scan(extra:prefs.extra,excluded:prefs.excluded)
        refreshActivity()
        reconcile()
    }
    func reset() {
        panelSession += 1
        openingID = nil
        settings = false
        editing = nil
        notice = ""
        filter = .all
        query = ""
        reload()
        focusToken += 1
    }
    var selectedTarget: Target? {
        guard let selectedID else { return nil }
        return rows.first { $0.id == selectedID }
    }
    var returnTarget: Target? {
        if selectedID != nil { return selectedTarget }
        guard !query.clean.isEmpty else { return nil }
        let list = rows
        return list.count == 1 ? list.first : nil
    }
    func move(_ step:Int) {
        let list = rows
        guard !list.isEmpty else { selectedID = nil; return }
        if let index = list.firstIndex(where: { $0.id == selectedID }) {
            selectedID = list[(index+step+list.count)%list.count].id
        } else {
            selectedID = step > 0 ? list.first?.id : list.last?.id
        }
    }
    func open(_ t:Target) {
        if t.ambiguous { settings = true; notice = "同一应用有多个窗口，需要辅助功能权限来区分。"; return }
        // VS Code can finish switching after the next poll. Only acknowledge the
        // completion that was visible when the user chose this window.
        let source = activityKey(t)
        let shown = source.flatMap { activity[$0]?.first }
        openingID = t.id
        dismiss()
        focusWindow(t) { [weak self] error in
            if let error {
                DispatchQueue.main.async {
                    self?.reveal()
                    self?.notice = error
                }
            } else if let source, let shown, shown.phase == .done {
                self?.markRead(source,shown)
            }
        }
    }
    func choose(_ index:Int) {
        let list = rows
        if list.indices.contains(index) { open(list[index]) }
    }
    func back() {
        if editing != nil || settings { editing = nil; settings = false; notice = ""; reload(); focusToken += 1 }
        else { dismiss() }
    }
}
