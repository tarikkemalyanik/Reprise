import AppKit
import QuartzCore
import SwiftUI

/// Transparent, click-through panels over every display that flash a ripple
/// wherever playback clicks, so you can see what a macro is doing (and spot
/// a click that lands in the wrong place). Main thread only.
final class ClickRippleOverlay {
    private var panels: [(screenFrame: CGRect, panel: NSPanel)] = []

    func show() {
        guard panels.isEmpty else { return }
        for screen in NSScreen.screens {
            let panel = NSPanel(contentRect: screen.frame,
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            // Synthetic clicks must reach the app underneath.
            panel.ignoresMouseEvents = true
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.animationBehavior = .none
            let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.wantsLayer = true
            panel.contentView = view
            panel.setFrame(screen.frame, display: false)
            panel.orderFrontRegardless()
            panels.append((screen.frame, panel))
        }
    }

    func hide() {
        for entry in panels { entry.panel.orderOut(nil) }
        panels.removeAll()
    }

    /// `point` is in Core Graphics global coordinates (top-left origin), as
    /// recorded and posted.
    func ripple(at point: CGPoint, kind: RecordedEvent.Kind) {
        guard let primary = NSScreen.screens.first else { return }
        let cocoa = CGPoint(x: point.x, y: primary.frame.maxY - point.y)
        guard let entry = panels.first(where: { $0.screenFrame.contains(cocoa) }),
              let host = entry.panel.contentView?.layer else { return }
        let local = CGPoint(x: cocoa.x - entry.screenFrame.minX, y: cocoa.y - entry.screenFrame.minY)
        let color = NSColor(kind == .leftMouseDown ? Brand.sigGreen : Brand.sigAmber)

        let radius: CGFloat = 22
        let ring = CAShapeLayer()
        ring.frame = CGRect(x: local.x - radius, y: local.y - radius, width: radius * 2, height: radius * 2)
        ring.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2), transform: nil)
        ring.fillColor = color.withAlphaComponent(0.22).cgColor
        ring.strokeColor = color.cgColor
        ring.lineWidth = 2.5

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.95
        fade.toValue = 0
        let group = CAAnimationGroup()
        if reduceMotion {
            group.animations = [fade]
        } else {
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 0.35
            grow.toValue = 1.25
            group.animations = [grow, fade]
        }
        group.duration = reduceMotion ? 0.6 : 0.5
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        ring.opacity = 0
        host.addSublayer(ring)
        ring.add(group, forKey: "ripple")
        CATransaction.commit()
    }
}
