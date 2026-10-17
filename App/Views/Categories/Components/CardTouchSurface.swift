import SwiftUI
import UIKit

/// One touch surface owns tap and hold recognition; neither competes with a
/// nested SwiftUI high-priority gesture. Movement is measured in window space
/// so rearranging the source cell does not move the drag's coordinate origin.
struct CardTouchSurface: UIViewRepresentable {
    var onTap: () -> Void
    var onBegin: () -> Bool
    var onMove: (CGSize) -> Void
    var onEnd: (Bool) -> Void
    var accessibilityIdentifier: String? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.accessibilityIdentifier = accessibilityIdentifier
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.hold(_:)))
        hold.minimumPressDuration = 0.35
        hold.allowableMovement = 18
        hold.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.require(toFail: hold)
        view.addGestureRecognizer(hold)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        view.accessibilityIdentifier = accessibilityIdentifier
        context.coordinator.actions = self
    }

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.cancelActiveHold()
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var actions: CardTouchSurface
        private var origin: CGPoint = .zero
        private var isHolding = false
        private weak var suspendedScrollView: UIScrollView?
        private var wasScrollEnabled = false

        init(_ actions: CardTouchSurface) { self.actions = actions }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            if gesture.state == .ended { actions.onTap() }
        }

        @objc func hold(_ gesture: UILongPressGestureRecognizer) {
            let location = gesture.location(in: nil)
            switch gesture.state {
            case .began:
                guard !isHolding, actions.onBegin() else { return }
                isHolding = true
                origin = location
                if let scrollView = ancestorScrollView(of: gesture.view) {
                    suspendedScrollView = scrollView
                    wasScrollEnabled = scrollView.isScrollEnabled
                    scrollView.isScrollEnabled = false
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case .changed:
                guard isHolding else { return }
                actions.onMove(CGSize(width: location.x - origin.x, height: location.y - origin.y))
            case .ended:
                guard isHolding else { return }
                isHolding = false
                restoreScrolling()
                actions.onMove(CGSize(width: location.x - origin.x, height: location.y - origin.y))
                actions.onEnd(false)
            case .cancelled, .failed:
                cancelActiveHold()
            default: break
            }
        }

        func cancelActiveHold() {
            guard isHolding else { return }
            isHolding = false
            restoreScrolling()
            actions.onEnd(true)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer is UILongPressGestureRecognizer,
                  let scrollView = ancestorScrollView(of: gestureRecognizer.view) else { return false }
            return other === scrollView.panGestureRecognizer
        }

        private func ancestorScrollView(of view: UIView?) -> UIScrollView? {
            var ancestor = view?.superview
            while let current = ancestor {
                if let scrollView = current as? UIScrollView { return scrollView }
                ancestor = current.superview
            }
            return nil
        }

        private func restoreScrolling() {
            suspendedScrollView?.isScrollEnabled = wasScrollEnabled
            suspendedScrollView = nil
        }
    }
}
