import AppKit
import SwiftUI
import Carbon.HIToolbox

class KeyPanel: NSPanel {
    override var canBecomeKey: Bool {
        #if TEST_UI
        if CommandLine.arguments.contains("--background") { return false }
        #endif
        return true
    }
}
class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let m = Model()
    lazy var floating = FloatingController(m)
    let panel = KeyPanel(contentRect:NSRect(x:0,y:0,width:778,height:558),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    var item:NSStatusItem!
    var hotKey: EventHotKeyRef?
    var monitor: Any?
    var outsideClickMonitor: Any?
    var timer: Timer?
    private var activityTimer: Timer?
    private let activityQueue = DispatchQueue(label:"io.github.bmbwaveforms.strata.activity",qos:.utility)
    private let reader = ActivityReader()
    private var scanning = false
    private var scanAgain = false
    private let panelMotion = PanelMotion()
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        let button = item.button
        button?.image = NSImage(systemSymbolName:"macwindow.on.rectangle",accessibilityDescription:"窗序")
        if button?.image == nil { button?.title = "窗序" }
        button?.target = self
        button?.action = #selector(statusClick)
        button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        panel.isOpaque = false
        panel.animationBehavior = .none
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.title = "窗序"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary,.transient,.ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.delegate = self
        panel.contentView = NSHostingView(rootView:Panel(m:m))
        m.dismiss = { [weak self] in self?.hide() }
        m.reveal = { [weak self] in self?.show() }
        m.refreshActivity = { [weak self] in self?.pollActivity() }
        m.refreshBlur = { [weak self] in self?.floating.applySoftBlur() }
        m.resizeFloating = { [weak self] in self?.floating.sync() }
        m.syncFloating = { [weak self] in
            guard let self else { return }
            self.floating.sync()
            self.scheduleActivity()
            if self.m.floatingVisible && self.m.watchesTasks { self.pollActivity() }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            if self.panelMotion.closing { return nil }
            if let editor = self.panel.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
            return self.handle(event) ? nil : event
        }
        registerHotKey()
        button?.toolTip = "窗序  " + m.shortcut
        floating.sync()
        scheduleActivity()
        pollActivity()
        if !CommandLine.arguments.contains("--background") { show() }
        #if TEST_UI
        startUITest(self)
        #endif
    }
    private func scheduleActivity() {
        activityTimer?.invalidate()
        guard m.watchesTasks else { return }
        let interval:TimeInterval = m.floatingVisible ? 2 : 6
        let t = Timer(timeInterval:interval,repeats:true) { [weak self] _ in
            guard let self else { return }
            if self.m.floatingVisible || !self.panel.isVisible { self.pollActivity() }
        }
        t.tolerance = interval * 0.1
        RunLoop.main.add(t,forMode:.common)
        activityTimer = t
    }
    private func pollActivity() {
        guard m.watchesTasks else { menuActivity([:]); return }
        if scanning { scanAgain = true; return }
        let ids = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let sources = ids.intersection(ActivityScope.supported).filter { m.enabled($0) }
        scanning = true
        activityQueue.async { [reader, weak self] in
            let paths = ids.contains(vs) ? Set(Workspace.current().map { $0.url.path }) : []
            let map = reader.scan(ActivityScope(paths:paths,clients:sources))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scanning = false
                if self.m.watchesTasks {
                    self.m.updateActivity(map)
                    self.menuActivity(map)
                    self.floating.sync()
                }
                if self.scanAgain { self.scanAgain = false; self.pollActivity() }
            }
        }
    }
    private func menuActivity(_ map:ActivityMap) {
        let active = map.values.flatMap { $0 }.filter { $0.phase.live }
        let waiting = active.filter { $0.phase == .waiting }.count
        let running = active.count - waiting
        let labels = [waiting > 0 ? " !\(waiting)" : "", running > 0 ? " ▶\(running)" : ""].joined()
        item.button?.title = labels
        item.button?.imagePosition = labels.isEmpty ? .imageOnly : .imageLeading
        let counts = m.watchesTasks ? "\n执行中 \(running)  ·  待确认 \(waiting)" : ""
        item.button?.toolTip = "窗序  " + m.shortcut + counts
    }
    func registerHotKey() {
        var eventType = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let handler = InstallEventHandler(GetApplicationEventTarget(), { _,_,opaque in
            guard let opaque else { return OSStatus(eventNotHandledErr) }
            let d = Unmanaged<Delegate>.fromOpaque(opaque).takeUnretainedValue()
            d.toggle()
            return noErr
        },1,&eventType,Unmanaged.passUnretained(self).toOpaque(),nil)
        let id = EventHotKeyID(signature:0x43585531,id:1)
        for (key,label) in [(kVK_Space,"⌃⌥Space"),(kVK_ANSI_W,"⌃⌥W"),(kVK_ANSI_J,"⌃⌥J")] where handler == noErr {
            if RegisterEventHotKey(UInt32(key),UInt32(controlKey | optionKey),id,GetApplicationEventTarget(),0,&hotKey) == noErr {
                m.shortcut = label
                return
            }
        }
        m.shortcut = "菜单栏唤起"
    }
    func handle(_ e:NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection([.command,.option,.control,.shift])
        if flags == .command, let editor = panel.firstResponder as? NSTextView {
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "v": editor.pasteAsPlainText(nil); return true
            case "c": editor.copy(nil); return true
            case "x": editor.cut(nil); return true
            case "a": editor.selectAll(nil); return true
            case "z": editor.undoManager?.undo(); return true
            default: break
            }
        }
        if e.keyCode == 53 { m.back(); return true }
        if flags == .command, let key = e.charactersIgnoringModifiers?.lowercased() {
            if key == "w" { hide(); return true }
            if key == "q" { NSApp.terminate(nil); return true }
            if m.editing != nil || m.settings { return false }
            if let n = Int(key), (1...9).contains(n) { m.choose(n-1); return true }
            switch key {
            case "e": m.editing = m.selectedTarget
            case "r": m.notice = ""; m.reload()
            case ",": m.settings = true
            case "f": m.focusToken += 1
            default: return false
            }
            return true
        }
        guard !m.settings && m.editing == nil && flags.isEmpty else { return false }
        switch e.keyCode {
        case 125: m.move(1)
        case 126: m.move(-1)
        case 36,76: if let target = m.returnTarget { m.open(target) }
        default: return false
        }
        return true
    }
    @objc func statusClick() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle:"打开窗序   " + m.shortcut,action:#selector(show),keyEquivalent:"").target = self
            if m.watchesTasks {
                menu.addItem(withTitle:m.floatingVisible ? "隐藏任务悬浮窗" : "显示任务悬浮窗",action:#selector(toggleFloating),keyEquivalent:"").target = self
            }
            menu.addItem(withTitle:"设置…",action:#selector(settings),keyEquivalent:"").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle:"退出窗序",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else { toggle() }
    }
    @objc func toggleFloating() { m.floatingVisible.toggle() }
    @objc func settings() { show(); m.settings = true }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool { show(); return true }
    func toggle() { panel.isVisible && !panelMotion.closing ? hide() : show() }
    @objc func show() {
        m.reset()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x:round(area.midX-panel.frame.width/2),y:round(area.midY-panel.frame.height/2+min(32,max(0,(area.height-panel.frame.height)/2)))))
        }
        panelMotion.present(panel,focus:true)
        // A nonactivating panel can stay key when the user clicks the app behind it.
        if outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown,.otherMouseDown]) { [weak self] _ in
                guard let self, self.panel.isVisible else { return }
                let point = NSEvent.mouseLocation
                if self.panel.frame.contains(point) || self.item.button?.window?.frame.contains(point) == true { return }
                self.hide()
            }
        }
        DispatchQueue.main.async { self.m.focusToken += 1 }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval:3,repeats:true) { [weak self] _ in
            guard let self,self.panel.isVisible else { return }
            if self.m.editing == nil && !self.m.settings && self.m.query.isEmpty { self.m.reload() }
            else if !self.m.floatingVisible { self.pollActivity() }
        }
    }
    func hide() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        timer?.invalidate()
        timer = nil
        panelMotion.dismiss(panel)
    }
    func windowDidResignKey(_ notification: Notification) { if panel.isVisible { hide() } }
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.run()
