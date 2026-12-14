import AppKit

@main struct ReadTests {
    static func main() {
        let domain = "io.github.bmbwaveforms.strata.read-tests." + UUID().uuidString
        let store = UserDefaults(suiteName:domain)!
        defer { store.removePersistentDomain(forName:domain) }
        let model = Model(store)
        // Use a running application only for its bundle identifier. Never change focus.
        let app = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier != nil && $0.bundleIdentifier != vs }!
        let key = app.bundleIdentifier!
        func target(_ id:String) -> Target {
            Target(id:id,key:id,app:app,name:"测试项目",detail:"",title:"",folder:nil,
                   element:nil,minimized:false,ambiguous:false)
        }
        let item = target("a")
        let time = Date().addingTimeInterval(-20)
        func event(_ phase:Phase, _ seconds:Double = 0, agent:String = "Codex") -> Activity {
            Activity(agent:agent,phase:phase,date:time.addingTimeInterval(seconds),evidence:"test")
        }
        let first:ActivityMap = [key:[event(.done)], "/other":[event(.done)]]
        model.windows = [item]
        var callback: ((String?) -> Void)?
        model.focusWindow = { _, finish in callback = finish }
        model.updateActivity(first)
        model.filter = .phase(.done)
        model.move(1)
        precondition(model.selectedID == item.id && model.count(.phase(.done)) == 1)
        model.choose(0)
        callback?("failed")
        precondition(model.activity == first)
        model.choose(0)
        precondition(model.activity == first)
        callback?(nil)
        precondition(model.signals(item).first?.phase == .idle)
        precondition(model.activity["/other"]?.first?.phase == .done)
        precondition(model.count(.phase(.done)) == 0 && model.selectedID == nil && model.rows.isEmpty)
        model.filter = .all
        model.query = "待机"
        precondition(model.rows.first?.id == item.id)
        model.query = ""
        model.updateActivity(first)
        precondition(model.signals(item).first?.phase == .idle)
        model.watchesTasks = false
        model.watchesTasks = true
        model.updateActivity(first)
        precondition(model.signals(item).first?.phase == .idle)
        let relaunched = Model(store)
        relaunched.updateActivity(first)
        precondition(relaunched.activity[key]?.first?.phase == .idle)
        print("PASS focus success only, counter, selection, search, poll, restart and source isolation")

        for phase in [Phase.waiting,.running,.failed,.stopped,.stale] {
            model.updateActivity([key:[event(phase)]])
            model.open(item)
            callback?(nil)
            precondition(model.signals(item).first?.phase == phase)
        }
        model.updateActivity([key:[event(.done,agent:"Claude Code")]])
        precondition(model.signals(item).first?.phase == .done)
        model.updateActivity([key:[event(.running,1)]])
        model.open(item)
        model.updateActivity([key:[event(.done,2)]])
        callback?(nil)
        precondition(model.signals(item).first?.phase == .done)
        model.open(item)
        let earlier = callback!
        model.updateActivity([key:[event(.done,3)]])
        earlier(nil)
        precondition(model.signals(item).first?.phase == .done)
        model.open(item)
        callback?(nil)
        precondition(model.signals(item).first?.phase == .idle)
        model.updateActivity([key:[event(.done,4)]])
        precondition(model.signals(item).first?.phase == .done)
        model.windows.append(target("b"))
        model.open(item)
        callback?(nil)
        precondition(model.activity[key]?.first?.phase == .done)
        print("PASS live and error states, agents, completion during focus, next round, ambiguous match")
    }
}
