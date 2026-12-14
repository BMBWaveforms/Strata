import AppKit
import SwiftUI

enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var glide: Animation? { reduced ? nil : .spring(duration:0.24,bounce:0.09) }
    static var fast: Animation? { reduced ? nil : .easeOut(duration:0.14) }
    static var list: Animation? { reduced ? nil : .spring(duration:0.22,bounce:0.04).delay(0.04) }
    // Make room before the remaining labels slide into the vacated rows.
    static var row: AnyTransition {
        guard !reduced else { return .identity }
        return .asymmetric(insertion:.offset(x:10,y:0).combined(with:.opacity),
                           removal:.opacity.animation(.easeOut(duration:0.05)))
    }
    static var enter: AnyTransition {
        .asymmetric(insertion:.offset(x:10,y:0).combined(with:.opacity),removal:.opacity)
    }
}

struct PressFeedback: ButtonStyle {
    var scale:CGFloat = 0.94
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? scale : 1)
            .opacity(configuration.isPressed ? 0.76 : 1)
            .animation(reduced ? nil : (configuration.isPressed ? .easeOut(duration:0.06) : .spring(duration:0.22,bounce:0.2)),value:configuration.isPressed)
    }
}

struct PhaseMark:View {
    let phase:Phase
    var active = true
    var pulse = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        Image(systemName:phase.icon)
            .font(.system(size:10,weight:.semibold))
            .foregroundStyle(active ? phase.color : Color.primary.opacity(0.74))
            .symbolEffect(.pulse, options:.speed(0.7), isActive:phase == .running && active && pulse && !reduced)
            .contentTransition(.symbolEffect(.replace))
            .animation(reduced ? nil : Motion.fast,value:phase)
    }
}

// A short-lived, cancellable animation. Reversals always start at the visible frame.
final class WindowTween {
    private var timer:Timer?
    func cancel() { timer?.invalidate(); timer = nil }
    deinit { timer?.invalidate() }
    func run(_ duration:Double, update:@escaping (CGFloat)->Void, completion:@escaping ()->Void = {}) {
        cancel()
        guard !Motion.reduced, duration > 0 else { update(1); completion(); return }
        let start = ProcessInfo.processInfo.systemUptime
        let tick = Timer(timeInterval:1.0/90,repeats:true) { [weak self] t in
            guard let self, self.timer === t else { t.invalidate(); return }
            let p = min(1,(ProcessInfo.processInfo.systemUptime-start)/duration)
            update(1 - pow(1-p,3))
            if p >= 1 && self.timer === t {
                self.cancel()
                completion()
            }
        }
        timer = tick
        RunLoop.main.add(tick,forMode:.common)
    }
}

final class PanelMotion {
    private let animation = WindowTween()
    private(set) var closing = false
    func present(_ window:NSPanel, focus:Bool) {
        let fresh = !window.isVisible
        animation.cancel()
        closing = false
        window.ignoresMouseEvents = false
        let end = window.frame.origin
        let rise:CGFloat = focus && fresh && !Motion.reduced ? 12 : 0
        let initial = fresh && !Motion.reduced ? 0.05 : window.alphaValue
        if rise != 0 { window.setFrameOrigin(NSPoint(x:end.x,y:end.y-rise)) }
        window.alphaValue = initial
        if focus { window.makeKeyAndOrderFront(nil) } else { window.orderFrontRegardless() }
        animation.run(0.19) { p in
            window.alphaValue = initial + (1-initial)*p
            if rise != 0 { window.setFrameOrigin(NSPoint(x:end.x,y:(end.y-rise*(1-p)).rounded())) }
        }
    }
    func dismiss(_ window:NSPanel, immediate:Bool = false) {
        guard window.isVisible, !closing else { return }
        closing = true
        window.ignoresMouseEvents = true
        let initial = window.alphaValue
        animation.run(immediate ? 0 : 0.125,update:{ p in
            window.alphaValue = initial*(1-p*p)
        },completion:{ [weak self] in
            window.orderOut(nil)
            window.alphaValue = 1
            window.ignoresMouseEvents = false
            self?.closing = false
        })
    }
}
