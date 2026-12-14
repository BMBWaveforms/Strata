import AppKit

func startUITest(_ d:Delegate) {
    let m = d.m
    let win = d.panel
    func report(_ text:String) {
        print(text)
        fflush(stdout)
    }
    func key(_ code:UInt16,_ chars:String,_ flags:NSEvent.ModifierFlags = []) {
        let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
        NSApp.sendEvent(event)
    }
    func record(_ name:String, window:NSWindow? = nil) {
        let win = window ?? d.panel
        report("\(name) key=\(win.isKeyWindow) visible=\(win.isVisible) focus=\(String(describing:win.firstResponder)) search=\(m.query) rows=\(m.rows.map(\.name)) selection=\(m.selectedTarget?.name ?? "none") shortcut=\(m.shortcut)")
        if let v = win.contentView, let r = v.bitmapImageRepForCachingDisplay(in:v.bounds) {
            v.cacheDisplay(in:v.bounds,to:r)
            let file = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(name+".png")
            try? r.representation(using:.png,properties:[:])?.write(to:file)
        }
    }
    func after(_ time:Double,_ body:@escaping ()->Void) { DispatchQueue.main.asyncAfter(deadline:.now()+time,execute:body) }
    // Measure from the previous event, excluding synchronous screenshot and scan time.
    func steps(_ events:[(Double,()->Void)],_ index:Int = 0) {
        guard index < events.count else { return }
        let (delay,body) = events[index]
        after(delay) { body(); steps(events,index+1) }
    }
    if CommandLine.arguments.contains("--selection-test") {
        let wasVisible = m.floatingVisible
        m.floatingVisible = false
        win.level = .normal
        win.orderBack(nil)
        m.reset()
        func press(_ code:UInt16, _ text:String, _ flags:NSEvent.ModifierFlags = []) {
            let e = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,characters:text,charactersIgnoringModifiers:text,isARepeat:false,keyCode:code)!
            _ = d.handle(e)
        }
        after(1.3) {
            record("neutral")
            precondition(m.selectedID == nil && m.returnTarget == nil && !m.rows.isEmpty)
            press(14,"e",.command)
            precondition(m.editing == nil)
            press(36,"\r")
            precondition(win.isVisible)
            press(125,"\u{f701}")
            precondition(m.selectedID == m.rows.first?.id)
        }
        after(1.6) {
            record("down-first")
            m.reload()
            precondition(m.selectedID == m.rows.first?.id)
            m.reset()
            press(126,"\u{f700}")
            precondition(m.selectedID == m.rows.last?.id)
            m.reset()
            m.reload()
        }
        after(1.9) {
            record("neutral-reopen")
            precondition(m.selectedID == nil)
            report("PASS neutral, Enter, Cmd-E, down, up, reload, reopen")
            m.floatingVisible = wasVisible
            NSApp.terminate(nil)
        }
        return
    }
    if CommandLine.arguments.contains("--motion-test") {
        let previous = m.floatingVisible
        m.floatingVisible = false
        win.level = .normal
        win.orderBack(nil)
        m.reset()
        steps([
            (1.0, { m.move(1) }),
            (0.35, { m.move(1) }),
            (0.065, { record("cursor-motion") }),
            (0.35, {
                record("cursor-settled")
                precondition(m.rows.count < 2 || m.selectedID == m.rows[1].id)
                m.filter = .agent
            }),
            (0.105, { record("filter-motion") }),
            (0.4, {
                record("filter-settled")
                precondition(m.selectedID == nil && m.rows.allSatisfy { !$0.isCode })
                m.filter = .code
            }),
            (0.06, { m.filter = .all; m.move(1); m.move(1); m.move(-1) }),
            (0.36, {
                precondition(m.selectedID == m.rows.first?.id)
                m.reset()
            }),
            (0.34, {
                precondition(m.selectedID == nil)
                report("PASS animated keyboard selection, filter, rapid navigation and reset")
                m.floatingVisible = previous
                NSApp.terminate(nil)
            })
        ])
        return
    }
    if CommandLine.arguments.contains("--glass-test") {
        let small = d.floating.window
        let backing = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        backing.hidesOnDeactivate = false
        backing.level = .floating
        backing.ignoresMouseEvents = true
        backing.hasShadow = false
        backing.isReleasedWhenClosed = false
        m.floatingCompact = false
        m.floatingVisible = true
        after(1.3) {
            small.setFrameOrigin(NSPoint(x:620,y:367))
            let rect = small.frame.insetBy(dx:-14,dy:-14)
            backing.setFrame(rect,display:false)
            let canvas = NSView(frame:NSRect(origin:.zero,size:rect.size))
            let bands:[NSColor] = CommandLine.arguments.contains("--contrast") ? [.black,.black,.systemIndigo,.white,.white] : [.systemIndigo,.systemBlue,.systemTeal,.systemOrange,.systemPink]
            for (i,color) in bands.enumerated() {
                let band = NSView(frame:NSRect(x:CGFloat(i)*60,y:0,width:60,height:rect.height))
                band.wantsLayer = true
                band.layer?.backgroundColor = color.cgColor
                canvas.addSubview(band)
            }
            for y in stride(from:0,through:Int(rect.height),by:19) {
                let label = NSTextField(labelWithString:String(repeating:"code · ",count:10))
                label.textColor = y%2 == 0 ? .white : .black
                label.frame = NSRect(x:0,y:CGFloat(y),width:rect.width,height:18)
                canvas.addSubview(label)
            }
            backing.contentView = canvas
            backing.order(.below,relativeTo:small.windowNumber)
            report("rect=\(rect) key=\(small.isKeyWindow) rows=\(m.activity.count)")
        }
        after(3.8) {
            backing.orderOut(nil)
            m.defaults.removeObject(forKey:"floatingTopRight")
            NSApp.terminate(nil)
        }
        return
    }
    if CommandLine.arguments.contains("--resize-test") {
        let small = d.floating.window
        m.watchesTasks = true
        m.floatingVisible = true
        m.floatingCompact = true
        // The display link measures main-thread callback spacing, not GPU frame delivery.
        final class Probe:NSObject {
            var start = 0.0
            var resizes = [Int]()
            var ticks = [Int]()
            var heights = [Int]()
            var elapsed:Int { Int(((CACurrentMediaTime()-start)*1000).rounded()) }
            @objc func resize(_ note:Notification) { resizes.append(elapsed) }
            @objc func sample(_ link:CADisplayLink) {
                guard elapsed <= 275 else { return }
                ticks.append(elapsed)
                if let controller { heights.append(Int(controller.visibleSize.height)) }
            }
            weak var controller:FloatingController?
        }
        let probe = Probe()
        probe.controller = d.floating
        NotificationCenter.default.addObserver(probe,selector:#selector(Probe.resize(_:)),name:NSWindow.didResizeNotification,object:small)
        let link = small.displayLink(target:probe,selector:#selector(Probe.sample(_:)))
        link.add(to:.main,forMode:.common)
        func measure(_ i:Int) {
            if i == 12 {
                link.invalidate()
                NotificationCenter.default.removeObserver(probe)
                report("PASS six expand/collapse cycles")
                NSApp.terminate(nil)
                return
            }
            let count = m.activity.count
            probe.start = CACurrentMediaTime()
            probe.resizes = []; probe.ticks = []; probe.heights = []
            m.floatingCompact.toggle()
            let cost = probe.elapsed
            after(0.37) {
                if count == m.activity.count {
                    let target = FloatingView.size(compact:m.floatingCompact,count:count)
                    precondition(small.frame.size == target && probe.resizes.count <= 1)
                }
                let ticks = probe.ticks
                let gaps = zip(ticks,[0]+ticks).map(-)
                report("\(i % 2 == 0 ? "open" : "fold") tasks=\(m.activity.count) cost=\(cost) gap=\(gaps.max() ?? 0) sizes=\(probe.resizes) ticks=\(ticks) heights=\(probe.heights)")
                measure(i+1)
            }
        }
        after(1.9) { measure(0) }
        return
    }
    if CommandLine.arguments.contains("--hover-test") {
        let small = d.floating.window
        let view = small.contentView!
        func hover(_ inside:Bool) {
            let event = NSEvent.enterExitEvent(with:inside ? .mouseEntered : .mouseExited,location:NSPoint(x:75,y:18),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:small.windowNumber,context:nil,eventNumber:1,trackingNumber:1,userData:nil)!
            if inside { view.mouseEntered(with:event) } else { view.mouseExited(with:event) }
        }
        m.floatingVisible = true
        m.floatingCompact = true
        steps([
            (1.5, { hover(true) }),
            (0.3, { record("hover-small",window:small); m.floatingCompact = false }),
            (0.4, { hover(true) }),
            (0.3, { record("hover-large",window:small); hover(false) }),
            (0.3, { record("hover-exit",window:small); NSApp.terminate(nil) })
        ])
        return
    }
    if CommandLine.arguments.contains("--hit-test") {
        let small = d.floating.window
        let area = NSScreen.main!.visibleFrame
        var revealCount = 0
        var focusCount = 0
        m.reveal = { revealCount += 1 }
        m.focusWindow = { _,_ in focusCount += 1 }
        m.watchesTasks = true
        m.floatingVisible = true
        m.floatingCompact = true
        func send(_ type:NSEvent.EventType, _ x:CGFloat, _ y:CGFloat) {
            let point = NSPoint(x:x,y:small.frame.height-y)
            let e = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:small.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            small.sendEvent(e)
        }
        func tap(_ x:CGFloat,_ y:CGFloat) {
            send(.leftMouseDown,x,y)
            send(.leftMouseUp,x,y)
        }
        func check(_ name:String,_ condition:Bool) { report("hotspot \(name) \(condition)") }
        steps([
            (1.6, { tap(38,19) }),
            (0.35, {
                check("compact counter expands",!m.floatingCompact && small.frame.width == 268)
                tap(34,19)
            }),
            (0.35, {
                check("expanded title folds",m.floatingCompact && small.frame.width == 210)
                tap(3,19)
            }),
            (0.35, {
                check("left margin expands",!m.floatingCompact)
                tap(91,small.frame.height-2)
            }),
            (0.35, {
                check("bottom margin folds",m.floatingCompact)
                tap(100,2)
            }),
            (0.35, {
                check("top edge expands",!m.floatingCompact)
                let start = small.frame.origin
                send(.leftMouseDown,92,18)
                send(.leftMouseDragged,60,36)
                send(.leftMouseUp,92,18)
                check("drag moves without folding",!m.floatingCompact && small.frame.minX == start.x-32 && small.frame.minY == start.y-18)
                small.setFrameOrigin(NSPoint(x:area.maxX-310,y:area.maxY-small.frame.height-40))
            }),
            (0.36, {
                send(.leftMouseDown,96,18)
                send(.leftMouseDragged,97,19)
                send(.leftMouseUp,97,19)
            }),
            (0.35, {
                check("single point wobble counts as click",m.floatingCompact)
                tap(small.frame.width-72,19)
            }),
            (0.28, {
                check("open button only reveals",m.floatingCompact && revealCount == 1)
                tap(small.frame.width-46,19)
            }),
            (0.35, {
                check("arrow toggles once",!m.floatingCompact)
                if !m.activity.isEmpty { tap(61,61) }
            }),
            (0.35, {
                check("task only switches",!m.floatingCompact && focusCount == 1)
                m.updateActivity([:])
                d.floating.sync()
            }),
            (0.32, { tap(135,61) }),
            (0.35, {
                check("empty body folds",m.floatingCompact)
                tap(small.frame.width-19,19)
            }),
            (0.26, {
                check("close only hides",m.floatingCompact && !small.isVisible && !m.floatingVisible)
                m.floatingVisible = true
                m.defaults.removeObject(forKey:"floatingTopRight")
                NSApp.terminate(nil)
            })
        ])
        return
    }
    if CommandLine.arguments.contains("--floating-test") {
        let small = d.floating.window
        let front = NSWorkspace.shared.frontmostApplication
        let area = NSScreen.main!.visibleFrame
        let edge = FloatingController.frame(for:NSSize(width:268,height:219),anchor:NSPoint(x:-123,y:-456),area:area)
        precondition(area.contains(edge))
        m.watchesTasks = true
        m.floatingVisible = true
        m.floatingCompact = false
        func click(_ right:CGFloat) {
            let pos = NSPoint(x:small.frame.width-right,y:small.frame.height-19)
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                small.sendEvent(NSEvent.mouseEvent(with:type,location:pos,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:small.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
            }
        }
        var start = NSRect.zero
        steps([
            (2.0, {
                start = small.frame
                report("float shown=\(small.isVisible) passive=\(!small.canBecomeKey && !small.canBecomeMain) rect=\(small.frame) tasks=\(m.activity.count) front=\(front == NSWorkspace.shared.frontmostApplication)")
                record("float",window:small)
                click(46)
            }),
            (0.08, {
                report("folding glass=\(d.floating.visibleSize)")
                report("folding rect=\(small.frame) anchored=\(small.frame.maxX == start.maxX && small.frame.maxY == start.maxY)")
            }),
            (0.29, {
                report("compact=\(m.floatingCompact) rect=\(small.frame)")
                record("compact",window:small)
                click(46)
            }),
            (0.08, {
                report("expanding glass=\(d.floating.visibleSize)")
                report("expanding rect=\(small.frame) anchored=\(small.frame.maxX == start.maxX && small.frame.maxY == start.maxY)")
            }),
            (0.29, {
                report("expanded=\(!m.floatingCompact && small.frame.width == 268)")
                click(19)
            }),
            (0.07, { report("fade alpha=\(small.alphaValue)") }),
            (0.21, {
                report("hidden=\(!small.isVisible && !m.floatingVisible)")
                d.toggleFloating()
            }),
            (0.30, {
                report("reopened=\(small.isVisible && m.floatingVisible) frontUnchanged=\(front == NSWorkspace.shared.frontmostApplication)")
                m.watchesTasks = false
                report("tracking off hidden=\(!small.isVisible)")
                m.watchesTasks = true
            }),
            (0.47, {
                report("tracking on visible=\(small.isVisible)")
                small.setFrameOrigin(NSPoint(x:area.maxX-320,y:area.maxY-small.frame.height-34))
            }),
            (0.40, {
                let saved = m.defaults.array(forKey:"floatingTopRight") as? [Double]
                report("persisted move=\(saved == [Double(small.frame.maxX),Double(small.frame.maxY)])")
                record("floating-live",window:small)
                m.updateActivity([:])
                d.floating.sync()
            }),
            (0.40, {
                report("empty fallback=\(small.frame.height == 83) frame=\(small.frame) rows=\(m.activity.count)")
            }),
            (1.75, {
                report("timer recovered=\(!m.activity.isEmpty && small.frame.height > 83), tasks=\(m.activity.count), key=\(small.isKeyWindow)")
                record("floating-refresh",window:small)
                m.floatingCompact = true
            }),
            (0.065, { m.floatingCompact = false }),
            (0.35, {
                report("reversed resize=\(small.frame.width == 268 && !m.floatingCompact)")
                d.toggleFloating()
            }),
            (0.055, { d.toggleFloating() }),
            (0.32, {
                report("reversed fade=\(small.isVisible && small.alphaValue == 1 && !small.ignoresMouseEvents)")
                m.defaults.removeObject(forKey:"floatingTopRight")
                NSApp.terminate(nil)
            }),
        ])
        return
    }
    if CommandLine.arguments.contains("--read-test") {
        // Exercise a real row click with the activation callback isolated from the user's desktop.
        let small = d.floating.window
        win.level = .normal
        win.orderBack(nil)
        m.reset()
        m.watchesTasks = true
        m.floatingVisible = true
        m.floatingCompact = false
        m.dismiss = {}
        var opened:Target?
        m.focusWindow = { target,finish in opened = target; finish(nil) }
        var source = ""
        var count = 0
        steps([
            (2.0, {
                let rows = FloatingEntry.entries(m)
                guard let i = rows.prefix(5).firstIndex(where: { $0.phase == .done }) else {
                    report("SKIP no completed row on screen")
                    NSApp.terminate(nil)
                    return
                }
                source = rows[i].id
                count = m.count(.phase(.done))
                record("unread-float",window:small)
                let point = NSPoint(x:75,y:small.frame.height-61-CGFloat(i)*34)
                for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                    small.sendEvent(NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:small.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
                }
            }),
            (0.55, {
                precondition(opened != nil && m.activity[source]?.first?.phase == .idle)
                precondition(m.count(.phase(.done)) == count-1)
                record("read-float",window:small)
                record("read-list")
            }),
            (2.3, {
                precondition(m.activity[source]?.first?.phase == .idle)
                report("PASS floating row click, idle in both views, count and next poll")
                m.defaults.removeObject(forKey:"readCompletions")
                NSApp.terminate(nil)
            })
        ])
        return
    }
    if CommandLine.arguments.contains("--activity-test") {
        win.level = .normal
        m.reset()
        win.orderBack(nil)
        after(1.1) {
            record("tasks")
            report("loaded=\(m.loadedActivity) menu=\(d.item.button?.title ?? "-") counts=\(m.count(.phase(.running)))/\(m.count(.phase(.waiting)))/\(m.count(.phase(.done)))")
            for t in m.rows { report("source \(t.name): " + m.signals(t).map { $0.agent + " " + $0.phase.rawValue }.joined(separator:", ")) }
            for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                let event = NSEvent.mouseEvent(with:type,location:NSPoint(x:83,y:292),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
                win.sendEvent(event)
            }
        }
        after(1.7) {
            report("running filter \(m.filter == .phase(.running))")
            record("running")
            m.filter = .all
            m.query = "已完成"
            report("search done count \(m.rows.count)")
            m.query = ""
            m.watchesTasks = false
        }
        after(2.1) {
            report("off \(m.activity.isEmpty && d.item.button?.title == "")")
            m.watchesTasks = true
        }
        after(3.1) {
            report("on \(m.loadedActivity) menu=\(d.item.button?.title ?? "-")")
            NSApp.terminate(nil)
        }
        return
    }
    if CommandLine.arguments.contains("--close-test") {
        // Keep the preview behind the user's work and never make it key.
        win.level = .normal
        win.setFrameOrigin(NSPoint(x:40,y:90))
        let pages = ["main","settings","edit"]
        func checkPage(_ index:Int) {
            guard index < pages.count else { NSApp.terminate(nil); return }
            let name = pages[index]
            steps([(0.1, {
                m.reset()
                if index == 1 { m.settings = true }
                if index == 2 { m.editing = m.rows.first }
                win.orderBack(nil)
            }), (0.50, {
                record("close-"+name)
                let point = NSPoint(x:728,y:528)
                for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                    let input = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
                    win.sendEvent(input)
                }
            }), (0.34, {
                report("closed \(name) \(!win.isVisible) alpha=\(win.alphaValue)")
                checkPage(index+1)
            })])
        }
        checkPage(0)
        return
    }
    if CommandLine.arguments.contains("--switch-test") {
        let previous = NSWorkspace.shared.frontmostApplication
        after(0.32) {
            key(11,"b"); key(34,"i"); key(37,"l"); key(37,"l")
        }
        after(0.55) {
            if m.rows.count == 1 && m.rows[0].name == "billing-console" { key(36,"\r") }
        }
        after(2.65) {
            report("Return target \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-") panel hidden \(!win.isVisible) notice \(m.notice)")
            d.show()
            if let i = m.rows.firstIndex(where: { $0.appName == "WorkBuddy" }), i < 9 {
                key(22,String(i+1),.command)
            }
        }
        after(3.40) {
            let current = NSWorkspace.shared.frontmostApplication
            report("Cmd+N target \(current?.localizedName ?? "-") panel hidden \(!win.isVisible) notice \(m.notice)")
            if current?.localizedName == "WorkBuddy" { previous?.activate() }
            NSApp.terminate(nil)
        }
        return
    }
    if CommandLine.arguments.contains("--ime-test") {
        after(0.35) {
            if let editor = win.firstResponder as? NSTextView {
                editor.setMarkedText("chuang",selectedRange:NSRange(location:6,length:0),replacementRange:NSRange(location:NSNotFound,length:0))
                report("IME marked \(editor.hasMarkedText())")
                key(36,"\r")
                report("IME after Return panel remains visible \(win.isVisible)")
                editor.unmarkText()
            }
        }
        after(0.55) { NSApp.terminate(nil) }
        return
    }
    after(0.45) { record("list"); key(125,"\u{f701}") }
    after(0.64) { report("down \(m.selectedTarget?.name ?? "none")");key(11,"b"); key(34,"i"); key(37,"l"); key(37,"l") }
    after(0.95) { record("search"); key(125,"\u{f701}"); key(14,"e",.command) }
    after(1.25) { record("edit"); key(53,"\u{1B}"); key(43,",",.command) }
    after(1.55) { record("settings"); key(53,"\u{1B}"); key(53,"\u{1B}") }
    after(1.75) { report("dismiss \(!win.isVisible)"); d.toggle() }
    after(2.05) {
        record("reopen")
        key(13,"w",.command)
    }
    after(2.23) {
        report("Cmd-W dismissed \(!win.isVisible), monitor removed \(d.outsideClickMonitor == nil)")
    }
    after(2.32) { d.toggle(); key(43,",",.command) }
    after(2.50) {
        key(13,"w",.command)
    }
    after(2.71) {
        report("settings Cmd-W dismissed \(m.settings && !win.isVisible)")
        d.show()
    }
    after(3.02) {
        report("reopened \(win.isVisible && !m.settings && d.outsideClickMonitor != nil)")
        key(53,"\u{1B}")
    }
    after(3.23) {
        report("Esc dismissed \(!win.isVisible && d.outsideClickMonitor == nil)")
        NSApp.terminate(nil)
    }
}
