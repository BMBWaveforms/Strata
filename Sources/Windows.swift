import AppKit
import ApplicationServices

let vs = "com.microsoft.VSCode"
let knownAgents: Set<String> = [
    "com.openai.codex", "com.openai.chat", "com.anthropic.claudefordesktop",
    "com.google.GeminiMacOS", "com.tencent.workbuddy.mac", "com.minimax.agent.cn",
    "cool.proma.app", "dev.zcode.app", "com.work.pc.doubao", "com.anysphere.sand",
    "com.todesktop.230313mzl4w4u92", "cn.trae.app", "com.trae.app", "com.exafunction.windsurf",
    "com.google.antigravity", "com.microsoft.VSCodeInsiders"
]
extension String {
    var clean: String {
        String(unicodeScalars.filter { $0.properties.generalCategory != .format }).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var folded: String { folding(options: [.caseInsensitive,.diacriticInsensitive,.widthInsensitive], locale: .current) }
    var shortPath: String { (self as NSString).abbreviatingWithTildeInPath }
}

struct Workspace: Hashable {
    let url: URL
    var name: String { url.pathExtension == "code-workspace" ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent }
    var parent: String { url.deletingLastPathComponent().path.shortPath }
    static func current() -> [Workspace] {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Code/User/globalStorage/storage.json")
        guard let data = try? Data(contentsOf:file),
              let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let state = obj["windowsState"] as? [String:Any] else { return [] }
        var entries = state["openedWindows"] as? [[String:Any]] ?? []
        if entries.isEmpty, let last = state["lastActiveWindow"] as? [String:Any] { entries = [last] }
        var seen = Set<String>()
        return entries.compactMap { entry in
            let config = (entry["workspace"] as? [String:Any])?["configPath"] as? String
            guard let raw = entry["folder"] as? String ?? config, let url = URL(string:raw),
                  url.isFileURL, seen.insert(url.path).inserted else { return nil }
            return Workspace(url:url)
        }
    }
}

func projectTitle(_ raw: String) -> String {
    var pieces = raw.clean.components(separatedBy:" — ")
    if ["Visual Studio Code","Code","Visual Studio Code - Insiders"].contains(pieces.last ?? "") && pieces.count > 1 { pieces.removeLast() }
    return (pieces.last ?? raw).clean
}

struct Target: Identifiable {
    let id: String
    let key: String
    let app: NSRunningApplication
    let name: String
    let detail: String
    let title: String
    let folder: Workspace?
    let element: AXUIElement?
    let minimized: Bool
    let ambiguous: Bool
    var isCode: Bool { app.bundleIdentifier == vs }
    var appName: String { isCode ? "VS Code" : app.localizedName ?? "AI Agent" }
    var icon: NSImage { app.icon ?? NSImage() }
}

private func attribute<T>(_ item: AXUIElement, _ key: String) -> T? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(item,key as CFString,&v) == .success else { return nil }
    return v as? T
}
private struct NativeWindow {
    let title: String
    let ax: AXUIElement?
    let number: Int
    let minimized: Bool
}
private func accessibleWindows(_ pid: pid_t) -> [NativeWindow]? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app,0.28)
    guard let all: [AXUIElement] = attribute(app,kAXWindowsAttribute) else { return nil }
    return all.enumerated().compactMap { index, w in
        let role: String = attribute(w,kAXSubroleAttribute) ?? ""
        let title: String = attribute(w,kAXTitleAttribute) ?? ""
        guard role == kAXStandardWindowSubrole || (role == kAXDialogSubrole && !title.isEmpty) else { return nil }
        return NativeWindow(title:title.clean, ax:w, number:Int(bitPattern:CFHash(w)), minimized:attribute(w,kAXMinimizedAttribute) ?? false)
    }
}

private func visibleWindows(_ pid: pid_t, _ info: [[String:Any]], hidden: Bool) -> [NativeWindow] {
    info.compactMap { w in
        guard w[kCGWindowOwnerPID as String] as? pid_t == pid, w[kCGWindowLayer as String] as? Int == 0,
              let bounds = w[kCGWindowBounds as String] as? [String:Any],
              let width = bounds["Width"] as? Double, let height = bounds["Height"] as? Double,
              width >= 180 && height >= 125, let number = w[kCGWindowNumber as String] as? Int else { return nil }
        let title = (w[kCGWindowName as String] as? String ?? "").clean
        let onscreen = w[kCGWindowIsOnscreen as String] as? Bool == true
        // Gemini and WorkBuddy keep an invisible square helper even when no chat is open.
        if !onscreen && title.isEmpty && width == 500 && height == 500 { return nil }
        return NativeWindow(title:title,ax:nil,number:number,minimized:!onscreen && !hidden)
    }
}

enum Inventory {
    static func scan(extra: Set<String>, excluded: Set<String>) -> [Target] {
        let trusted = AXIsProcessTrusted()
        let info = CGWindowListCopyWindowInfo(.optionAll,kCGNullWindowID) as? [[String:Any]] ?? []
        let folders = Workspace.current()
        var result = [Target]()
        let apps = NSWorkspace.shared.runningApplications.filter {
            guard let id = $0.bundleIdentifier, !excluded.contains(id) else { return false }
            return id == vs || knownAgents.contains(id) || extra.contains(id)
        }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
        for app in apps {
            let pid = app.processIdentifier
            let bid = app.bundleIdentifier!
            let isCode = bid == vs
            let appName = isCode ? "VS Code" : app.localizedName ?? "AI Agent"
            var windows = trusted ? accessibleWindows(pid) ?? [] : []
            if windows.isEmpty { windows = visibleWindows(pid,info,hidden:app.isHidden) }
            guard !windows.isEmpty else { continue }
            let unnamed = windows.allSatisfy { $0.title.isEmpty && $0.ax == nil }
            if isCode && unnamed {
                // CG order changes with every focus change. Never zip that order to folder paths.
                for f in folders where folders.count <= windows.count {
                    let key = bid + ":" + f.url.path
                    result.append(Target(id:key,key:key,app:app,name:f.name,detail:f.parent,title:"",folder:f,element:nil,minimized:false,ambiguous:false))
                }
                if folders.count == windows.count { continue }
                let count = windows.count - (folders.count <= windows.count ? folders.count : 0)
                result.append(Target(id:bid,key:bid,app:app,name:"其他 VS Code 窗口（\(count)）",detail:"开启辅助功能以识别独立窗口",title:"",folder:nil,element:nil,minimized:false,ambiguous:windows.count > 1))
                continue
            }
            for (index,w) in windows.enumerated() {
                let project = isCode ? projectTitle(w.title) : w.title
                let matches = isCode ? folders.filter { $0.name == project || $0.url.lastPathComponent == project } : []
                let duplicate = windows.filter { (isCode ? projectTitle($0.title) : $0.title) == project }.count > 1
                let folder = !duplicate && matches.count == 1 ? matches[0] : nil
                let name = project.isEmpty ? appName : project
                let suffix = duplicate ? "  ·  \(index+1)" : ""
                let id = "\(pid):\(w.number)"
                let key = bid + ":" + (folder?.url.path ?? (duplicate ? id : name))
                var detail = isCode ? (w.title == name ? "VS Code" : w.title.components(separatedBy:" — ").first ?? "VS Code") : appName
                if !isCode && name == appName { detail = "AI Agent" }
                if let f = folder { detail = (["欢迎","Welcome","VS Code"].contains(detail) ? "" : detail + "   ·   ") + f.parent }
                let blocked = w.ax == nil && folder == nil && windows.count > 1
                result.append(Target(id:folder == nil ? id : key,key:key,app:app,name:name+suffix,detail:blocked ? "开启辅助功能以精确切换" : detail,title:w.title,folder:folder,element:w.ax,minimized:w.minimized,ambiguous:blocked))
            }
        }
        return result
    }

    static func focus(_ t: Target, completion: @escaping (String?) -> Void) {
        guard !t.app.isTerminated else { completion("应用已退出，请刷新列表"); return }
        if let w = t.element {
            guard let _: String = attribute(w,kAXRoleAttribute) else { completion("窗口已关闭，请刷新列表"); return }
            if t.minimized { AXUIElementSetAttributeValue(w,kAXMinimizedAttribute as CFString,kCFBooleanFalse) }
            t.app.unhide()
            t.app.activate()
            AXUIElementSetAttributeValue(w,kAXMainAttribute as CFString,kCFBooleanTrue)
            let error = AXUIElementPerformAction(w,kAXRaiseAction as CFString)
            completion(error == .success ? nil : "无法置前这个窗口，请刷新后重试")
        } else if let folder = t.folder, let appURL = t.app.bundleURL {
            guard Workspace.current().contains(folder) else { completion("工作区已变化，请重新选择"); return }
            // Let the running editor resolve its own workspace. No folder access is needed here.
            let task = Process()
            task.executableURL = appURL.appendingPathComponent("Contents/Resources/app/bin/code")
            task.arguments = [folder.url.pathExtension == "code-workspace" ? "--file-uri" : "--folder-uri", folder.url.absoluteString]
            task.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            task.environment = ["HOME":NSHomeDirectory(), "PATH":"/usr/bin:/bin:/usr/sbin:/sbin", "LANG":"en_US.UTF-8", "TMPDIR":NSTemporaryDirectory()]
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            task.terminationHandler = { process in
                DispatchQueue.main.async {
                    completion(process.terminationStatus == 0 ? nil : "VS Code 未能切换项目，请刷新或开启辅助功能")
                }
            }
            do { try task.run() } catch { completion(error.localizedDescription) }
        } else if !t.ambiguous {
            t.app.unhide()
            completion(t.app.activate() ? nil : "应用暂时无法切换")
        } else { completion("需要辅助功能权限才能区分这个应用的多个窗口") }
    }
}
