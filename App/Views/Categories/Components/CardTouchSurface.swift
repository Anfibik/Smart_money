import SwiftUI
import UIKit

/// One touch surface owns tap and hold recognition; neither competes with a
/// nested SwiftUI high-priority gesture. Movement is measured in window space
/// so rearranging the source cell does not move the drag's coordinate origin.
struct CardTouchSurface: UIViewRepresentable {
    var onTap: () -> Void
    var onBegin: () -> Void
    var onMove: (CGSize) -> Void
    var onEnd: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.hold(_:)))
        hold.minimumPressDuration = 0.35
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.require(toFail: hold)
        view.addGestureRecognizer(hold)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.actions = self
    }

    final class Coordinator: NSObject {
        var actions: CardTouchSurface
        private var origin: CGPoint = .zero

        init(_ actions: CardTouchSurface) { self.actions = actions }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            if gesture.state == .ended { actions.onTap() }
        }

        @objc func hold(_ gesture: UILongPressGestureRecognizer) {
            let location = gesture.location(in: nil)
            switch gesture.state {
            case .began:
                origin = location
                actions.onBegin()
            case .changed:
                actions.onMove(CGSize(width: location.x - origin.x, height: location.y - origin.y))
            case .ended:
                actions.onMove(CGSize(width: location.x - origin.x, height: location.y - origin.y))
                actions.onEnd(false)
            case .cancelled, .failed:
                actions.onEnd(true)
            default: break
            }
        }
    }
}
