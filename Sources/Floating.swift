import AppKit
import SwiftUI

struct FloatingEntry: Identifiable {
    let id: String
    let title: String
    let events: [Activity]
    var phase: Phase { events[0].phase }
    static func entries(_ m:Model) -> [FloatingEntry] {
        m.activity.compactMap { key, events in
            events.isEmpty ? nil : FloatingEntry(id:key,title:m.floatingName(key),events:events)
        }.sorted { a,b in
            func rank(_ p:Phase) -> Int {
                switch p {
                case .waiting: return 0
                case .running: return 1
                case .failed: return 2
                case .stopped: return 3
                case .stale: return 4
                case .done: return 5
                case .idle: return 6
                }
            }
            if a.phase != b.phase { return rank(a.phase) < rank(b.phase) }
            if a.title == b.title { return a.id < b.id }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }
}

private struct DragStrip: NSViewRepresentable {
    let toggle: () -> Void
    final class Handle:NSView {
        var toggle: (() -> Void)?
        private var press: (point:NSPoint, origin:NSPoint)?
        private var dragged = false
        override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
        override func mouseDown(with event:NSEvent) {
            guard let window else { return }
            press = (window.convertPoint(toScreen:event.locationInWindow),window.frame.origin)
            dragged = false
        }
        override func mouseDragged(with event:NSEvent) {
            guard let window, let press else { return }
            // Screen coordinates stay stable as the window follows the pointer.
            let point = window.convertPoint(toScreen:event.locationInWindow)
            let dx = point.x - press.point.x, dy = point.y - press.point.y
            guard dragged || hypot(dx,dy) >= 4 else { return }
            dragged = true
            window.setFrameOrigin(NSPoint(x:press.origin.x+dx,y:press.origin.y+dy))
        }
        override func mouseUp(with event:NSEvent) {
            defer { press = nil }
            guard press != nil, !dragged, bounds.contains(convert(event.locationInWindow,from:nil)) else { return }
            toggle?()
        }
        override func resetCursorRects() { addCursorRect(bounds,cursor:.pointingHand) }
    }
    func makeNSView(context:Context) -> Handle { Handle() }
    func updateNSView(_ view:Handle,context:Context) { view.toggle = toggle }
}

private struct MiniAction: View {
    let symbol:String
    let label:String
    var flipped = false
    var showHint = false
    let action:()->Void
    @State private var hover = false
    var body:some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:12,weight:.semibold))
                .rotationEffect(.degrees(flipped ? 180 : 0))
                .animation(Motion.glide,value:flipped)
                .scaleEffect(hover ? 1.1 : 1)
                .foregroundStyle(hover ? Color.primary : Color.primary.opacity(0.86))
                .frame(width:25,height:26)
                .background(hover ? Color.primary.opacity(0.12) : Color.clear,in:RoundedRectangle(cornerRadius:7))
                .opacity(showHint ? 0 : 1)
                .overlay {
                    if showHint {
                        Text(label).font(.system(size:11,weight:.semibold)).fixedSize()
                            .foregroundStyle(.white).frame(width:29,height:23)
                            .background(brandColor,in:RoundedRectangle(cornerRadius:7))
                            .allowsHitTesting(false)
                    }
                }
                .animation(Motion.fast,value:showHint)
                .contentShape(Rectangle())
        }.buttonStyle(PressFeedback(scale:0.86)).animation(Motion.fast,value:hover)
         .onHover { hover = $0 }.help(label).accessibilityLabel(label)
    }
}

private struct FloatingRow:View {
    let entry:FloatingEntry
    let pulse:Bool
    let open:()->Void
    @State private var hover = false
    @State private var tapped = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        let phase = entry.phase
        let reduceMotion = reduced
        let extra = entry.events.count > 1 ? " +\(entry.events.count-1)" : ""
        Button {
            tapped.toggle()
            open()
        } label: {
            HStack(spacing:7) {
                Circle().fill(projectColor(entry.id.hasPrefix("/") ? (entry.id as NSString).lastPathComponent : entry.title))
                    .frame(width:7,height:7)
                    .scaleEffect(hover ? 1.35 : 1)
                Text(entry.title).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    .offset(x:hover ? 2 : 0)
                Spacer(minLength:0)
                HStack(spacing:4) {
                    PhaseMark(phase:phase,pulse:pulse)
                    Text(phase.rawValue + extra).font(.system(size:11,weight:.medium))
                        .contentTransition(.opacity)
                }.fixedSize().padding(.horizontal,8).frame(height:22)
                 .background(phase.color.opacity(0.13),in:Capsule())
                 .animation(Motion.glide,value:phase)
            }.padding(.horizontal,9).frame(height:34)
             .background(hover ? Color.primary.opacity(0.08) : Color.clear,in:RoundedRectangle(cornerRadius:8))
             .contentShape(Rectangle())
        }.buttonStyle(PressFeedback(scale:0.965)).animation(Motion.fast,value:hover)
         .onHover { hover = $0 }
         .keyframeAnimator(initialValue:0.0,trigger:tapped) { content, strength in
             content.background(brandColor.opacity(reduceMotion ? 0 : strength),in:RoundedRectangle(cornerRadius:8))
         } keyframes: { _ in
             LinearKeyframe(0.42,duration:0.075)
             CubicKeyframe(0,duration:0.35)
         }
         .help(([entry.id.hasPrefix("/") ? entry.id.shortPath : entry.title] + entry.events.map(\.explanation)).joined(separator:"\n"))
    }
}

// The visible glass animates inside a stable native window, anchored at its top right.
final class FloatingViewport: ObservableObject {
    @Published var compact = true
    @Published var hovered = false
}

struct FloatingView: View {
    @ObservedObject var viewport:FloatingViewport
    @ObservedObject var m:Model
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme
    static let maximum = NSSize(width:268,height:219)
    static func size(compact:Bool, count:Int) -> NSSize {
        compact ? NSSize(width:210,height:38) : NSSize(width:268,height:49+34*max(1,min(5,count)))
    }
    private var revealContent:Animation? {
        guard !Motion.reduced else { return nil }
        return viewport.compact ? .easeOut(duration:0.05) : .easeOut(duration:0.11).delay(0.065)
    }
    var body:some View {
        let rows = FloatingEntry.entries(m)
        let compact = viewport.compact
        let events = rows.flatMap(\.events)
        let phases:[Phase] = [.running,.waiting,.done]
        VStack(spacing:0) {
            HStack(spacing:1) {
                HStack(spacing:8) {
                    Text("窗序").font(.system(size:13,weight:.semibold))
                        .frame(width:50).opacity(compact ? 0 : 1)
                        .animation(revealContent,value:compact)
                    Image(systemName:"ellipsis").rotationEffect(.degrees(90)).foregroundStyle(.primary.opacity(0.82)).frame(width:9)
                    ForEach(phases,id:\.self) { phase in
                        let n = events.filter { $0.phase == phase }.count
                        HStack(spacing:4) {
                            PhaseMark(phase:phase,active:n > 0,pulse:compact && m.floatingVisible)
                            Text(String(n)).font(.system(size:12,weight:.semibold,design:.rounded))
                                .monospacedDigit().foregroundStyle(n == 0 ? Color.primary.opacity(0.74) : Color.primary)
                                .contentTransition(.numericText(value:Double(n)))
                        }.animation(Motion.glide,value:n)
                    }
                }.lineLimit(1).minimumScaleFactor(0.75).padding(.leading,4)
                 .frame(maxWidth:.infinity,minHeight:36,alignment:.leading)
                 .overlay(DragStrip { m.floatingCompact.toggle() })
                 .help((compact ? "点击展开" : "点击收起") + " · 按住拖动移位")
                MiniAction(symbol:"arrow.up.right.square",label:"打开窗序"){ m.reveal() }
                MiniAction(symbol:"chevron.up",label:compact ? "展开":"收起",flipped:compact,showHint:viewport.hovered){ m.floatingCompact.toggle() }
                MiniAction(symbol:"xmark",label:"隐藏悬浮窗，可从窗序重新打开"){ m.floatingVisible = false }
            }.padding(.horizontal,7).frame(height:38)
            VStack(spacing:0) {
                Divider().frame(height:1).allowsHitTesting(false)
                Group {
                    if rows.isEmpty {
                        Text(m.loadedActivity ? "暂无可显示的任务" : "正在读取任务…")
                            .font(.system(size:12)).foregroundStyle(.secondary)
                            .frame(maxWidth:.infinity,minHeight:34).allowsHitTesting(false)
                    } else if rows.count > 5 {
                        ScrollView { list(rows) }.frame(height:170)
                    } else { list(rows) }
                }.padding(.horizontal,6).padding(.vertical,5)
            }.frame(width:268).fixedSize(horizontal:false,vertical:true)
             .compositingGroup()
             .opacity(compact ? 0 : 1).allowsHitTesting(!compact).accessibilityHidden(compact)
             .animation(revealContent,value:compact)
        }
        .frame(width:Self.maximum.width,height:Self.maximum.height,alignment:.topTrailing)
        .compositingGroup()
        .shadow(color:scheme == .dark ? Color.black.opacity(0.62) : Color.white.opacity(0.65),radius:1.2,y:0.6)
        .background {
            Color.primary.opacity(viewport.hovered ? 0.055 : 0)
                .animation(Motion.fast,value:viewport.hovered)
                .allowsHitTesting(false)
        }
        .background {
            // Keep the gesture behind buttons so they always perform just their own action.
            Color.clear.contentShape(Rectangle()).onTapGesture { m.floatingCompact.toggle() }
        }
        .background {
            if reduceTransparency { Color(nsColor:.controlBackgroundColor) }
            else {
                LinearGradient(colors:[.white.opacity(0.06),.clear,.black.opacity(0.035)],
                               startPoint:.topLeading,endPoint:.bottomTrailing)
                    .background((scheme == .dark ? Color.black : Color.white).opacity(1-m.glassTransparency/100))
            }
        }
    }
    private func list(_ rows:[FloatingEntry]) -> some View {
        VStack(spacing:0) {
            ForEach(rows) { entry in
                FloatingRow(entry:entry,pulse:m.floatingVisible && !m.floatingCompact) { m.openFloating(entry.id) }.transition(Motion.row)
            }
        }.animation(Motion.list,value:rows.map(\.id))
    }
}

private final class PassivePanel:NSPanel {
    override var canBecomeKey:Bool { false }
    override var canBecomeMain:Bool { false }
}
private final class PassiveHost:NSHostingView<FloatingView> {
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
}

// Content keeps a fixed layout. Only the rounded mask and its rim move, on the
// compositor, so a resize doesn't reflow SwiftUI or redraw the glass each frame.
private final class FloatingSurface: NSView {
    private let viewport:FloatingViewport
    private let canvas = NSView()
    private let clip = CAShapeLayer()
    private let rim = CAShapeLayer()
    private let sheen = CAGradientLayer()
    private let host:PassiveHost
    private(set) var size = NSSize.zero
    #if TEST_UI
    var visibleSize:NSSize { clip.presentation()?.path?.boundingBoxOfPath.size ?? size }
    #endif
    override var isFlipped:Bool { true }

    init(model:Model, viewport:FloatingViewport) {
        self.viewport = viewport
        host = PassiveHost(rootView:FloatingView(viewport:viewport,m:model))
        super.init(frame:.zero)
        wantsLayer = true
        canvas.frame = NSRect(origin:.zero,size:FloatingView.maximum)
        canvas.wantsLayer = true
        addSubview(canvas)
        host.sizingOptions = []
        host.frame = canvas.bounds
        canvas.addSubview(host)
        canvas.layer?.mask = clip
        clip.frame = canvas.bounds
        rim.frame = canvas.bounds
        rim.fillColor = nil
        rim.strokeColor = NSColor.white.cgColor
        rim.lineWidth = 0.9
        sheen.frame = canvas.bounds
        sheen.startPoint = CGPoint(x:0,y:1)
        sheen.endPoint = CGPoint(x:1,y:0)
        sheen.colors = [0.44,0.09,0.21].map { NSColor.white.withAlphaComponent($0).cgColor }
        sheen.mask = rim
        canvas.layer?.addSublayer(sheen)
        // Track the visible window, not the larger clipped canvas. This panel never becomes key.
        addTrackingArea(NSTrackingArea(rect:.zero, options:[.activeAlways,.mouseEnteredAndExited,.inVisibleRect,.enabledDuringMouseDrag],owner:self,userInfo:nil))
    }
    override func mouseEntered(with event:NSEvent) { viewport.hovered = true }
    override func mouseExited(with event:NSEvent) { viewport.hovered = false }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        canvas.setFrameOrigin(NSPoint(x:bounds.width-canvas.frame.width,y:0))
    }
    func reveal(_ target:NSSize, animated:Bool, completion:@escaping ()->Void) {
        let area = NSRect(x:canvas.bounds.width-target.width,y:canvas.bounds.height-target.height,
                          width:target.width,height:target.height)
        size = target
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if animated { CATransaction.setCompletionBlock(completion) }
        for shape in [clip,rim] {
            let old = shape.presentation()?.path ?? shape.path
            let inset:CGFloat = shape === rim ? 0.45 : 0
            let path = CGPath(roundedRect:area.insetBy(dx:inset,dy:inset),
                              cornerWidth:15-inset,cornerHeight:15-inset,transform:nil)
            shape.removeAnimation(forKey:"reveal")
            shape.path = path
            if animated, let old {
                let move = CABasicAnimation(keyPath:"path")
                move.fromValue = old
                move.toValue = path
                move.duration = 0.20
                move.timingFunction = CAMediaTimingFunction(controlPoints:0.22,0.68,0.32,1)
                shape.add(move,forKey:"reveal")
            }
        }
        CATransaction.commit()
        if !animated { completion() }
    }
}

final class FloatingController:NSObject,NSWindowDelegate {
    let window:NSPanel = PassivePanel(contentRect:.zero,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
    private let m:Model
    private var positioning = false
    private let visibility = PanelMotion()
    private let viewport = FloatingViewport()
    private lazy var surface = FloatingSurface(model:m,viewport:viewport)
    #if TEST_UI
    var visibleSize:NSSize { surface.visibleSize }
    #endif
    private var resizeID = 0
    private var anchor:NSPoint?
    private var finishMove: DispatchWorkItem?
    init(_ m:Model) {
        self.m = m
        super.init()
        let saved = m.defaults.array(forKey:"floatingTopRight") as? [Double]
        if let saved, saved.count == 2 { anchor = NSPoint(x:saved[0],y:saved[1]) }
        window.title = "窗序 · 任务悬浮窗"
        window.isOpaque = false
        window.animationBehavior = .none
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
        window.delegate = self
        window.contentView = surface
        NotificationCenter.default.addObserver(self,selector:#selector(screensChanged),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(applySoftBlur),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
    }
    // This optional WindowServer API adjusts only our own panel. Future macOS
    // versions without the symbol keep the tint and legibility shadow.
    private static let blur: ((Int32,Int32)->Bool)? = {
        typealias Connection = @convention(c) () -> Int32
        typealias SetRadius = @convention(c) (Int32, Int32, Int32) -> Int32
        guard let process = dlopen(nil,RTLD_LAZY) else { return nil }
        guard let entry = dlsym(process,"CGSMainConnectionID"),
              let setter = dlsym(process,"CGSSetWindowBackgroundBlurRadius") else { return nil }
        let connection = unsafeBitCast(entry,to:Connection.self)
        let set = unsafeBitCast(setter,to:SetRadius.self)
        return { windowID,radius in set(connection(),windowID,radius) == 0 }
    }()
    @objc func applySoftBlur() {
        guard window.isVisible else { return }
        let radius:Int32 = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : Int32(m.glassBlur)
        _ = Self.blur?(Int32(window.windowNumber),radius)
    }
    static func frame(for size:NSSize, anchor:NSPoint?, area:NSRect) -> NSRect {
        let x = (anchor?.x ?? (area.maxX-18)) - size.width
        let y = (anchor?.y ?? (area.maxY-18)) - size.height
        return NSRect(x:round(max(area.minX,min(x,area.maxX-size.width))),
                      y:round(max(area.minY,min(y,area.maxY-size.height))),
                      width:size.width,height:size.height)
    }
    @objc private func screensChanged() { sync(reposition:true) }
    func sync(reposition:Bool = false) {
        guard m.floatingVisible && m.watchesTasks else {
            resizeID += 1
            if viewport.hovered { viewport.hovered = false }
            visibility.dismiss(window,immediate:!m.watchesTasks)
            return
        }
        let size = FloatingView.size(compact:m.floatingCompact,count:m.activity.values.filter{ !$0.isEmpty }.count)
        let revealing = !window.isVisible || visibility.closing
        if revealing || surface.size != size || reposition {
            let preferred = anchor.flatMap { point in NSScreen.screens.first { $0.frame.insetBy(dx:-1,dy:-1).contains(point) } }
            guard let screen = preferred ?? NSScreen.main ?? NSScreen.screens.first else { return }
            let frame = Self.frame(for:size,anchor:preferred == nil ? nil : anchor,area:screen.visibleFrame)
            anchor = NSPoint(x:frame.maxX,y:frame.maxY)
            resizeID += 1
            let request = resizeID
            let animate = !revealing && !reposition && !Motion.reduced
            // Grow before the reveal. Shrink only after the visible content has closed.
            if !animate || size.width > window.frame.width || size.height > window.frame.height { place(frame) }
            if viewport.compact != m.floatingCompact { viewport.compact = m.floatingCompact }
            surface.reveal(size,animated:animate) { [weak self] in
                guard let self, self.resizeID == request, self.window.frame.size != size else { return }
                let area = self.window.screen?.visibleFrame ?? screen.visibleFrame
                self.place(Self.frame(for:size,anchor:self.anchor,area:area))
            }
        }
        if revealing { visibility.present(window,focus:false); applySoftBlur() }
    }
    private func place(_ frame:NSRect) {
        guard frame != window.frame else { return }
        positioning = true
        window.setFrame(frame,display:false)
        positioning = false
    }
    func windowDidMove(_ notification:Notification) {
        guard !positioning, window.isVisible else { return }
        let frame = window.frame
        if anchor == NSPoint(x:frame.maxX,y:frame.maxY) { return }
        anchor = NSPoint(x:frame.maxX,y:frame.maxY)
        finishMove?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.savePosition() }
        finishMove = work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.2,execute:work)
    }
    private func savePosition() {
        guard let anchor else { return }
        if NSEvent.pressedMouseButtons & 1 != 0 {
            let work = DispatchWorkItem { [weak self] in self?.savePosition() }
            finishMove = work
            DispatchQueue.main.asyncAfter(deadline:.now()+0.2,execute:work)
            return
        }
        let area = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let frame = area.map { Self.frame(for:window.frame.size,anchor:anchor,area:$0) } ?? window.frame
        self.anchor = NSPoint(x:frame.maxX,y:frame.maxY)
        if frame != window.frame { sync(reposition:true) }
        m.defaults.set([Double(frame.maxX),Double(frame.maxY)],forKey:"floatingTopRight")
    }
}
