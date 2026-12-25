import QuartzCore
import SwiftUI

#if os(iOS)
typealias PlatformView = UIView
#else
typealias PlatformView = NSView
#endif

/// Three round fields of color on their ways around the window.
final class FlowingFieldsView: PlatformView {
    struct Flow: Equatable {
        var isWanted = false
        /// The system takes the animations away there, so they are added again afterwards.
        var isInBackground = false
        /// Whether some of the window can be seen, as far as the system tells.
        var isInSight = true

        var isOn: Bool { isWanted && !isInBackground && isInSight }
    }

    var flow = Flow() {
        didSet { if flow != oldValue { flowChanged(from: oldValue) } }
    }

    private struct Way {
        /// The center of the field and the points it passes, in parts of the view.
        let home: CGPoint
        let steps: [CGPoint]
        /// How long one round takes, in seconds. No two fields meet in the same way again soon.
        let duration: Double
    }

    private static let ways = [
        Way(home: CGPoint(x: 0.1, y: 0.1), steps: [CGPoint(x: 0.35, y: 0.1), CGPoint(x: 0.2, y: 0.4)], duration: 31),
        Way(home: CGPoint(x: 0.9, y: 0.85), steps: [CGPoint(x: -0.4, y: 0), CGPoint(x: -0.15, y: -0.35)], duration: 37),
        Way(home: CGPoint(x: 0.95, y: 0.25), steps: [CGPoint(x: -0.2, y: 0.3), CGPoint(x: -0.45, y: 0)], duration: 43),
    ]

    private let fields = ways.map { _ in CAGradientLayer() }
    private var colors: [Color] = []
    /// How long the fields were on their way until they stopped the last time, and since when they are again.
    private var elapsed = 0.0
    private var started: Double?
    private var size = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        #if os(iOS)
        isUserInteractionEnabled = false
        clipsToBounds = true
        let root = layer
        #else
        let root = CALayer()
        layer = root
        wantsLayer = true
        root.masksToBounds = true
        #endif
        for field in fields {
            field.type = .radial
            field.startPoint = CGPoint(x: 0.5, y: 0.5)
            field.endPoint = CGPoint(x: 1, y: 1)
            root.addSublayer(field)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: Colors

    func show(_ new: [Color], glides: Bool) {
        guard new != colors else { return }
        colors = new
        withoutAnimation {
            for (field, color) in zip(fields, new) {
                let stops = Self.stops(of: color)
                if glides {
                    let glide = CABasicAnimation(keyPath: "colors")
                    // From what is on the screen now, also when the change before is not over.
                    glide.fromValue = field.presentation()?.colors ?? field.colors
                    glide.duration = 0.6
                    glide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    field.add(glide, forKey: "colors")
                }
                field.colors = stops
            }
        }
    }

    /// Flat in the middle and at the end, so that no edge shows.
    private static func stops(of color: Color) -> [CGColor] {
        [0, 0.25, 0.5, 0.75, 1].map { place in
            let resolved = color.opacity(1 - place * place * (3 - 2 * place)).resolve(in: EnvironmentValues())
            return resolved.cgColor
        }
    }

    // MARK: The flow

    private func flowChanged(from old: Flow) {
        let now = CACurrentMediaTime()
        if let started, !flow.isOn {
            elapsed += now - started
            self.started = nil
        } else if started == nil, flow.isOn {
            started = now
        } else if flow.isInBackground == old.isInBackground {
            return
        }
        move()
    }

    /// Puts the fields where they are on their ways. While they rest, the animation stands still there.
    private func move() {
        let now = CACurrentMediaTime()
        for (field, way) in zip(fields, Self.ways) {
            let points = [.zero] + way.steps + [.zero]
            let animation = CAKeyframeAnimation(keyPath: "position")
            animation.values = points.map { place(CGPoint(x: way.home.x + $0.x, y: way.home.y + $0.y)) }
            animation.calculationMode = .cubic
            animation.duration = way.duration
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            // Slow and blurred: more pictures would look the same and cost more.
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
            animation.speed = flow.isOn ? 1 : 0
            animation.timeOffset = elapsed + (started.map { now - $0 } ?? 0)
            field.add(animation, forKey: "position")
        }
    }

    private func place(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * size.width, y: point.y * size.height) }

    private func layOut() {
        guard bounds.size != size else { return }
        size = bounds.size
        let side = max(size.width, size.height) * 1.5
        withoutAnimation {
            for (field, way) in zip(fields, Self.ways) {
                field.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                field.position = place(way.home)
            }
        }
        move()
    }

    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    #if os(iOS)
    override func layoutSubviews() {
        super.layoutSubviews()
        layOut()
    }
    #else
    private var watching: Task<Void, Never>?

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        layOut()
    }

    /// Clicks and drags are for what is behind.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watching?.cancel()
        guard let window else { return }
        watching = Task { [weak self, weak window] in
            self?.flow.isInSight = window?.occlusionState.contains(.visible) ?? false
            let changes = NotificationCenter.default.notifications(
                named: NSWindow.didChangeOcclusionStateNotification, object: window
            )
            for await _ in changes.map({ _ in () }) {
                self?.flow.isInSight = window?.occlusionState.contains(.visible) ?? false
            }
        }
    }
    #endif
}
