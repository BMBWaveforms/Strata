import SwiftUI

let brandColor = Color(red:0.25,green:0.33,blue:0.88)
let palette: [Color] = [.blue,.purple,.orange,.teal,.pink,.indigo,.mint]
func projectColor(_ group:String) -> Color {
    palette[Int(group.utf8.reduce(UInt32(17)) { ($0 &* 31) &+ UInt32($1) }) % palette.count]
}
struct Cap: View {
    let text:String
    init(_ text:String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size:11,weight:.medium,design:.rounded))
            .padding(.horizontal,5).frame(minWidth:20,minHeight:19)
            .background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).stroke(.primary.opacity(0.08),lineWidth:0.6))
    }
}

extension Phase {
    var color: Color {
        switch self {
        case .running: return .green
        case .waiting: return .orange
        case .done: return .blue
        case .failed: return .red
        case .stopped,.stale,.idle: return .secondary
        }
    }
    var icon: String {
        switch self {
        case .running: return "play.fill"
        case .waiting: return "hand.raised.fill"
        case .done: return "checkmark.circle.fill"
        case .idle: return "circle"
        case .failed: return "exclamationmark.triangle.fill"
        case .stopped: return "stop.fill"
        case .stale: return "questionmark.circle"
        }
    }
}

struct ActivityBadge: View {
    @ObservedObject var m:Model
    let target:Target
    var body: some View {
        let records = m.signals(target)
        if let first = records.first {
            let phase = first.phase
            let agent = (target.isCode || first.agent != target.appName) ? first.agent + " · " : ""
            let extra = records.count > 1 ? " +\(records.count-1)" : ""
            HStack(spacing:5) {
                PhaseMark(phase:phase)
                Text(agent + phase.rawValue + extra).font(.system(size:11.5,weight:.medium))
                    .contentTransition(.opacity)
            }.padding(.horizontal,9).frame(height:24)
             .background(phase.color.opacity(0.12),in:Capsule())
             .animation(Motion.glide,value:phase)
        } else {
            let supported = target.isCode || ActivityScope.supported.contains(target.app.bundleIdentifier ?? "")
            Text(!supported ? "未接入" : (m.loadedActivity ? "暂无信号" : "读取中"))
                .foregroundStyle(.secondary).font(.system(size:11.5)).padding(.horizontal,7)
        }
    }
}

struct Sidebar: View {
    @ObservedObject var m:Model
    @Namespace private var marker
    @State private var hover:Filter?
    @State private var turns = 0
    @Environment(\.colorScheme) var scheme
    func entry(_ title:String,_ symbol:String,_ filter:Filter) -> some View {
        let selected = filter == m.filter
        return Button {
            m.filter = filter
            m.query = ""
            m.focusToken += 1
        } label: {
            HStack(spacing:9) {
                if case .project(let g) = filter {
                    Circle().fill(projectColor(g)).frame(width:8,height:8).frame(width:16)
                } else if case .phase(let p) = filter {
                    Image(systemName:p.icon).font(.system(size:12)).frame(width:16).foregroundStyle(p.color)
                } else { Image(systemName:symbol).frame(width:16).foregroundStyle(selected ? Color.primary : .secondary) }
                Text(title).lineLimit(1).minimumScaleFactor(0.86).truncationMode(.middle).fontWeight(selected ? .semibold : .regular)
                Spacer(minLength:0)
                Text("\(m.count(filter))").monospacedDigit().font(.system(size:11)).foregroundStyle(.secondary)
                    .contentTransition(.numericText()).animation(Motion.glide,value:m.count(filter))
            }.font(.system(size:13)).padding(.horizontal,10).frame(height:34)
             .background {
                 if selected {
                     RoundedRectangle(cornerRadius:8).fill(Color.primary.opacity(scheme == .dark ? 0.13 : 0.072))
                        .matchedGeometryEffect(id:"active",in:marker)
                 } else if hover == filter {
                     RoundedRectangle(cornerRadius:8).fill(Color.primary.opacity(0.05))
                 }
             }
             .contentShape(Rectangle())
        }.help(title).buttonStyle(PressFeedback(scale:0.975))
         .onHover { inside in
             if inside || hover == filter { withAnimation(Motion.fast) { hover = inside ? filter : nil } }
         }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:2) {
            HStack(spacing:9) {
                Image(systemName:"macwindow.on.rectangle").font(.system(size:16,weight:.semibold)).foregroundStyle(.white)
                    .frame(width:29,height:29).background(brandColor.gradient,in:RoundedRectangle(cornerRadius:8))
                Text("窗序").font(.system(size:17,weight:.bold))
                Spacer()
                if m.watchesTasks {
                    Button { m.floatingVisible.toggle() } label: {
                        Image(systemName:m.floatingVisible ? "pip.fill" : "pip")
                            .contentTransition(.symbolEffect(.replace))
                            .animation(Motion.fast,value:m.floatingVisible)
                            .font(.system(size:15)).padding(4)
                            .foregroundStyle(m.floatingVisible ? Color.accentColor : Color.secondary)
                    }.help(m.floatingVisible ? "隐藏任务悬浮窗" : "显示任务悬浮窗")
                }
                Button { turns += 1; m.notice=""; m.reload(); m.focusToken += 1 } label: {
                    Image(systemName:"arrow.clockwise").padding(4).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(360*Double(turns))).animation(Motion.reduced ? nil : .easeOut(duration:0.38),value:turns)
                }.help("刷新窗口  ⌘R")
            }.frame(height:59).padding(.horizontal,9).padding(.bottom,6)
            entry("全部窗口","square.grid.2x2",.all)
            entry("已置顶","pin",.pins)
            entry("VS Code","chevron.left.forwardslash.chevron.right",.code)
            entry("AI Agent","sparkles",.agent)
            if m.watchesTasks {
                Divider().padding(.vertical,8).padding(.horizontal,9)
                Text("任务状态").font(.system(size:11,weight:.medium)).foregroundStyle(.secondary).padding(.leading,11).padding(.bottom,3)
                ForEach([Phase.running,.waiting,.done],id:\.self) { p in entry(p.rawValue,p.icon,.phase(p)) }
            }
            Divider().padding(.vertical,8).padding(.horizontal,9)
            Text("项目分组").font(.system(size:11,weight:.medium)).foregroundStyle(.secondary).padding(.leading,11).padding(.bottom,5)
            ScrollView {
                VStack(spacing:2) {
                    ForEach(m.groups,id:\.self) { g in entry(g,"",.project(g)) }
                }
            }
            HStack {
                Button { m.settings = true } label:{ Image(systemName:"gearshape").font(.system(size:15)).padding(4) }.help("窗口来源与权限  ⌘,")
                Spacer()
                Text(m.shortcut).font(.system(size:12,weight:.medium,design:.rounded)).help("全局唤起快捷键")
            }.foregroundStyle(.secondary).padding(.horizontal,8).frame(height:46)
        }.buttonStyle(PressFeedback()).padding(.horizontal,11).frame(width:222)
         .background(Color.primary.opacity(scheme == .dark ? 0.045 : 0.033))
         .animation(Motion.glide,value:m.filter)
    }
}

struct WindowRow:View {
    @ObservedObject var m: Model
    let target:Target
    let index:Int
    let cursor:Namespace.ID
    @State private var hovered = false
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let selected = m.selectedID == target.id
        let opening = m.openingID == target.id
        let group = m.group(target)
        HStack(spacing:6) {
            Button { m.open(target) } label: {
                HStack(spacing:12) {
                    Image(nsImage:target.icon).resizable().interpolation(.high).frame(width:36,height:36)
                        .scaleEffect(hovered || selected ? 1.08 : 1)
                        .animation(Motion.glide,value:hovered)
                        .animation(Motion.glide,value:selected)
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:6) {
                            Text(m.name(target)).font(.system(size:15,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                            if target.minimized { Image(systemName:"minus.square").font(.system(size:11)).foregroundStyle(.secondary) }
                        }
                        HStack(spacing:5) {
                            if !group.isEmpty { Circle().fill(projectColor(group)).frame(width:6,height:6) }
                            let subtitle = m.info(target).alias.isEmpty ? target.detail : target.name + "  ·  " + target.detail
                            Text((!group.isEmpty && group != target.name ? group+"   ·   " : "") + subtitle)
                                .lineLimit(1).truncationMode(.middle)
                        }.font(.system(size:12)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength:2)
                    if m.watchesTasks { ActivityBadge(m:m,target:target).fixedSize() }
                    if opening {
                        Image(systemName:"arrow.up.forward").fontWeight(.semibold)
                    } else if index < 9 { Cap("⌘\(index+1)").foregroundStyle(.secondary) }
                }.contentShape(Rectangle())
            }.help([target.title.isEmpty ? target.name + "  " + target.detail : target.title,m.statusHint(target)].filter { !$0.isEmpty }.joined(separator:"\n"))
            Button { m.editing = target } label: {
                Image(systemName:"ellipsis").font(.system(size:13,weight:.bold)).foregroundStyle(.secondary)
                    .frame(width:25,height:26).contentShape(Rectangle())
            }.help("改名、分组与置顶  ⌘E").buttonStyle(PressFeedback(scale:0.88))
        }.buttonStyle(PressFeedback(scale:0.986)).padding(.leading,11).padding(.trailing,8).frame(height:57)
         .background {
             if selected {
                 RoundedRectangle(cornerRadius:10).fill(brandColor.opacity(scheme == .dark ? 0.27 : 0.095))
                     .overlay(RoundedRectangle(cornerRadius:10).stroke(brandColor.opacity(0.32),lineWidth:0.8))
                     .matchedGeometryEffect(id:"keyboard",in:cursor)
             }
         }
         .background(hovered && !selected ? Color.primary.opacity(0.055) : .clear,in:RoundedRectangle(cornerRadius:10))
         .animation(Motion.fast,value:hovered)
         .background(brandColor.opacity(opening ? 0.32 : 0),in:RoundedRectangle(cornerRadius:10))
         .offset(x:opening ? 5 : 0)
         .animation(Motion.reduced ? nil : .easeOut(duration:0.09),value:opening)
         .onHover { hovered = $0 }
         .contextMenu {
             Button("切换到窗口") { m.open(target) }
             Button(m.info(target).pinned ? "取消置顶" : "置顶") { m.pin(target) }
             Button("改名与分组…") { m.editing = target }
             if !m.groups.isEmpty {
                 Menu("移到项目") {
                     ForEach(m.groups,id:\.self) { group in
                         Button(group) { var info = m.info(target); info.group = group; m.set(target,info) }
                     }
                 }
             }
         }
    }
}

struct ClosePanelButton: View {
    let dismiss: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: dismiss) {
            HStack(spacing:5) {
                Image(systemName:"xmark").font(.system(size:12,weight:.bold))
                Text("关闭").font(.system(size:13,weight:.medium))
            }
            .foregroundStyle(hovered ? Color.white : Color.primary)
            .frame(width:68,height:32)
            .background(hovered ? Color(red:0.80,green:0.16,blue:0.17) : Color.primary.opacity(0.09),in:Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressFeedback())
        .animation(Motion.fast,value:hovered)
        .focusable(false)
        .onHover { hovered = $0 }
        .accessibilityLabel("关闭窗序面板")
        .help("收起面板，窗序继续在菜单栏运行  ⌘W")
    }
}

struct WindowList:View {
    @ObservedObject var m:Model
    @Namespace private var cursor
    @FocusState var search: Bool
    var body: some View {
        let rows = m.rows
        VStack(spacing:0) {
            HStack(spacing:12) {
                Image(systemName:"magnifyingglass").font(.system(size:18,weight:.medium)).foregroundStyle(.secondary)
                TextField("搜索项目、窗口或应用",text:$m.query).textFieldStyle(.plain).font(.system(size:17))
                    .focused($search)
                if !m.query.isEmpty {
                    Button { m.query = ""; search = true } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("清空搜索")
                }
                Divider().frame(height:21)
            }.padding(.leading,22).padding(.trailing,98).frame(height:60)
            Divider()
            if !m.notice.isEmpty {
                Text(m.notice).font(.callout).foregroundStyle(.orange).padding(8)
            }
            if rows.isEmpty {
                VStack(spacing:10) {
                    Image(systemName:m.filter == .pins ? "pin" : "rectangle.on.rectangle").font(.system(size:28)).foregroundStyle(.secondary)
                    if m.query.isEmpty, case .phase(let state) = m.filter {
                        Text("当前没有「\(state.rawValue)」的窗口")
                    } else {
                        Text(!m.query.isEmpty ? "没有匹配的窗口" : (m.filter == .pins ? "点击窗口右侧的 ··· 即可置顶" : "暂时没有打开的窗口"))
                    }
                    Button(m.query.isEmpty ? "查看全部窗口" : "清空搜索") { m.query = ""; m.filter = .all; search = true }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment:.leading,spacing:2) {
                            ForEach(Array(rows.enumerated()),id:\.element.id) { i,t in
                                let section = m.category(t)
                                if i == 0 || m.category(rows[i-1]) != section {
                                    Text(["已置顶","VS Code","AI Agent"][section]).font(.system(size:12,weight:.semibold))
                                        .foregroundStyle(.secondary).padding(.leading,13).padding(.top,11).padding(.bottom,5).transition(Motion.row)
                                }
                                WindowRow(m:m,target:t,index:i,cursor:cursor).id(t.id).transition(Motion.row)
                            }
                        }.padding(.horizontal,12).padding(.bottom,8).id("listTop")
                         .animation(Motion.list,value:rows.map(\.id))
                         .animation(Motion.fast,value:m.selectedID)
                    }.onChange(of:m.selectedID) { _,id in if let id { withAnimation(Motion.fast) { proxy.scrollTo(id) } } }
                     .onChange(of:m.filter) { _,_ in proxy.scrollTo("listTop",anchor:.top) }
                     .onChange(of:m.query) { _,_ in proxy.scrollTo("listTop",anchor:.top) }
                     .onChange(of:m.focusToken) { _,_ in if m.selectedID == nil { proxy.scrollTo("listTop",anchor:.top) } }
                }
            }
            Divider()
            HStack(spacing:5) {
                if m.selectedID != nil {
                    Cap("↑"); Cap("↓"); Text("选择")
                }
                if m.returnTarget != nil {
                    Cap("↵").padding(.leading,m.selectedID == nil ? 0 : 9); Text("切换")
                }
                Button { m.dismiss() } label: {
                    HStack(spacing:5) { Cap("esc"); Text("收起") }
                }.buttonStyle(.plain).padding(.leading,m.returnTarget == nil ? 0 : 9)
                Spacer()
                if m.selectedID != nil {
                    Button { m.editing = m.selectedTarget } label: {
                        HStack(spacing:6){ Cap("⌘E"); Text("改名与分组") }
                    }.buttonStyle(.plain)
                }
            }.font(.system(size:12)).foregroundStyle(.secondary).frame(height:45).padding(.horizontal,20)
        }.onAppear { search = true }.onChange(of:m.focusToken) { _,_ in search = true }
    }
}

struct EditWindow:View {
    @ObservedObject var m: Model
    let t:Target
    @State var label:LabelInfo
    @FocusState var editing:Bool
    func commit() {
        label.alias = label.alias.clean
        label.group = label.group.clean
        m.set(t,label)
        m.back()
    }
    var body:some View {
        VStack(alignment:.leading,spacing:17) {
            HStack(spacing:12) {
                Image(nsImage:t.icon).resizable().frame(width:42,height:42)
                VStack(alignment:.leading,spacing:4) {
                    Text("整理窗口").font(.title2.bold())
                    Text(t.name + "  ·  " + t.detail).lineLimit(1).foregroundStyle(.secondary)
                }
            }
            Divider()
            Text("显示名称").fontWeight(.medium)
            TextField(t.name,text:$label.alias).focused($editing)
            Text("项目分组").fontWeight(.medium)
            HStack {
                TextField(t.isCode ? t.name : "输入新分组，或选择已有项目",text:$label.group)
                Menu("选择项目") {
                    Button("自动分组") { label.group = "" }
                    ForEach(m.groups,id:\.self) { group in Button(group) { label.group = group } }
                }.fixedSize()
            }
            Toggle("置顶这个窗口",isOn:$label.pinned)
            Text(t.isCode ? "显示名称仅在窗序中生效，不会修改文件夹或 VS Code 设置。" : (t.title.isEmpty || t.title == t.appName ? "这个应用没有提供会话标题。切换任务时，可在这里重新指定项目。" : "按当前窗口标题记住设置。标题变化后，可能需要重新分组。"))
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            HStack {
                Button("恢复默认") { label = LabelInfo() }.tint(.secondary)
                Spacer()
                Button("取消") { m.back() }.tint(.secondary)
                Button("保存") { commit() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }.controlSize(.large).padding(36).frame(width:560).frame(maxWidth:.infinity)
            .onAppear { DispatchQueue.main.async { editing = true } }
    }
}

struct Settings:View {
    @ObservedObject var m:Model
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("窗口来源与权限").font(.title2.bold())
                Spacer()
                Button("完成") { m.back() }.keyboardShortcut(.defaultAction)
            }.padding(.trailing,70)
            Divider()
            HStack {
                Image(systemName:"accessibility").font(.title)
                VStack(alignment:.leading,spacing:4) {
                    Text(m.trusted ? "辅助功能已开启" : "辅助功能未开启").fontWeight(.semibold)
                    Text("用于识别窗口标题、区分同一应用的多个窗口和恢复最小化窗口。").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if !m.trusted {
                    Button("前往系统设置") {
                        m.dismiss()
                        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }.tint(.secondary)
                }
            }.padding(.vertical,5)
            if !m.trusted { Text("若列表中没有窗序，可将访达中选中的窗序拖入辅助功能列表并开启。").font(.callout).foregroundStyle(.secondary) }
            if !m.notice.isEmpty { Text(m.notice).foregroundStyle(.orange) }
            Divider()
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("显示 Agent 任务状态").font(.headline)
                    Text("只读本机 Codex、Claude Code 和 WorkBuddy 的近期任务记录。菜单栏 ▶ 表示执行中，! 表示待确认。")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                Spacer()
                Toggle("显示任务状态",isOn:$m.watchesTasks).labelsHidden().toggleStyle(.switch)
            }
            if m.watchesTasks && m.floatingVisible {
                if reduceTransparency {
                    Text("系统已开启降低透明度，悬浮窗会使用实色背景。").font(.callout).foregroundStyle(.secondary)
                } else {
                    HStack(spacing:10) {
                        Text("悬浮窗透明度")
                        Slider(value:$m.glassTransparency,in:25...85,step:1).accessibilityLabel("悬浮窗透明度")
                        Text("\(Int(m.glassTransparency))%").monospacedDigit().frame(width:37)
                        Divider().frame(height:16).padding(.horizontal,4)
                        Text("模糊强度")
                        Slider(value:$m.glassBlur,in:0...20,step:1).accessibilityLabel("模糊强度")
                        Text("\(Int(m.glassBlur))").monospacedDigit().frame(width:20)
                        Button("重置") { m.glassTransparency = 70; m.glassBlur = 8 }.tint(.secondary)
                    }.controlSize(.small)
                }
            }
            Divider()
            Text("纳入 AI Agent 分类的应用").font(.headline)
            Text("可从正在运行的应用中勾选终端、浏览器或其他客户端。VS Code 始终单独显示。").font(.callout).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing:7) {
                    ForEach(m.applications,id:\.processIdentifier) { app in
                        let id = app.bundleIdentifier ?? ""
                        HStack {
                            Image(nsImage:app.icon ?? NSImage()).resizable().frame(width:28,height:28)
                            Text(app.localizedName ?? id)
                            Spacer()
                            Toggle("",isOn:Binding(get:{m.enabled(id)},set:{m.enable(id,$0)})).toggleStyle(.switch).controlSize(.small)
                        }.padding(.horizontal,6)
                    }
                }
            }
            Divider()
            HStack {
                Text("全局快捷键  " + m.shortcut).foregroundStyle(.secondary)
                Spacer()
                Toggle("任务悬浮窗",isOn:$m.floatingVisible).toggleStyle(.switch)
                    .controlSize(.small).disabled(!m.watchesTasks).padding(.trailing,16)
                Button("退出窗序") { NSApp.terminate(nil) }.tint(.secondary)
            }
        }.padding(.horizontal,30).padding(.top,18).padding(.bottom,30)
    }
}

struct Panel:View {
    @ObservedObject var m:Model
    var body: some View {
        ZStack {
            if let t = m.editing { EditWindow(m:m,t:t,label:m.info(t)).transition(Motion.enter) }
            else if m.settings { Settings(m:m).transition(Motion.enter) }
            else { HStack(spacing:0) { Sidebar(m:m); Divider(); WindowList(m:m) }.transition(.opacity) }
        }.frame(width:778,height:558)
         .animation(Motion.fast,value:m.settings)
         .animation(Motion.fast,value:m.editing?.id)
         .id(m.panelSession)
         .background(Color(nsColor:.controlBackgroundColor))
         .overlay(alignment:.topTrailing) {
             ClosePanelButton(dismiss: { m.dismiss() })
                 .padding(.top,14).padding(.trailing,16)
         }
         .clipShape(RoundedRectangle(cornerRadius:19,style:.continuous))
         .overlay(RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(.primary.opacity(0.13),lineWidth:1))
         .tint(brandColor)
    }
}
