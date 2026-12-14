import AppKit
@main
struct Test {
    static func main() {
        let suite = "io.github.bmbwaveforms.strata.tests." + UUID().uuidString
        let store = UserDefaults(suiteName:suite)!
        defer { store.removePersistentDomain(forName:suite) }
        precondition(projectTitle("评审.html — billing-console") == "billing-console")
        precondition(projectTitle("欢迎 — Checkout Web — Visual Studio Code") == "Checkout Web")
        precondition(matchesQuery("vscode ckgl",fields:["VSCode 窗口管理"]))
        precondition(matchesQuery("chuangkou",fields:["窗口管理"]))
        precondition(matchesQuery("BILL 评审",fields:["评审.html","billing-console"]))
        precondition(!matchesQuery("C++",fields:["BILL"]))
        let m = Model(store)
        m.reset()
        precondition(m.selectedID == nil && m.returnTarget == nil)
        if m.rows.count > 1 {
            m.move(1)
            let selected = m.rows[0].id
            precondition(m.selectedID == selected && m.returnTarget?.id == selected)
            m.move(1)
            precondition(m.selectedID == m.rows[1].id)
            m.filter = .all
            precondition(m.selectedID == nil)
            m.move(-1)
            precondition(m.selectedID == m.rows.last?.id)
            m.query = "no-results-test-48d0702"
            m.move(1)
            precondition(m.returnTarget == nil && m.selectedID == nil)
            m.query = ""
            m.move(1)
            m.windows.removeAll(where: { $0.id == selected })
            m.reconcile()
            precondition(m.selectedID == nil && m.returnTarget == nil)
            m.reset()
            print("PASS empty selection, arrows, empty results, removed target")
        }
        if let code = m.windows.first(where: { $0.isCode }),let ai = m.windows.first(where: { !$0.isCode }) {
            m.set(ai,LabelInfo(alias:"结算助手",group:code.name,pinned:true))
            precondition(m.rows.first?.id == ai.id)
            m.filter = .project(code.name)
            precondition(m.rows.contains(where: { $0.isCode }) && m.rows.contains(where: { $0.id == ai.id }))
            m.query = "jszs"
            precondition(m.selectedID == nil && m.returnTarget?.id == ai.id)
            precondition(m.rows.count == 1 && m.rows[0].id == ai.id)
            precondition(Model(store).info(ai) == m.info(ai))
            m.pin(ai)
            precondition(m.count(.pins) == 0)
            m.set(ai,LabelInfo())
            print("PASS project, pin, alias, persisted label, reset")
        }
        print("PASS parse, pinyin, search")
    }
}
