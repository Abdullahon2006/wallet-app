import SwiftUI

/// A two-sided card that turns with the finger, and flips with a tap.
struct FlipCardView<Front: View, Back: View>: View {
    @Binding var isShowingBack: Bool
    @ViewBuilder let front: Front
    @ViewBuilder let back: Back

    @State private var angle: Double = 0
    @State private var tilt: Double = 0
    @State private var dragStart: Double = 0
    /// What is on screen right now, so a card caught mid-turn doesn't jump.
    @State private var presented = PresentedAngle()

    var body: some View {
        FlipCardSides(angle: angle, tilt: tilt, presented: presented, front: front, back: back)
            .overlay {
                TurnGesture(
                    onBegan: { dragStart = presented.degrees },
                    onChanged: { translation, width in
                        angle = FlipTurn.angle(start: dragStart, translation: translation.x, width: width)
                        tilt = max(-12, min(12, -translation.y * 0.06))
                    },
                    onEnded: { velocity, width in
                        let degreesPerSecond = velocity / width * 180
                        settle(at: FlipTurn.restingAngle(
                            start: dragStart, angle: angle, velocity: degreesPerSecond
                        ), velocity: degreesPerSecond)
                    },
                    onTap: flip
                )
            }
            .onChange(of: isShowingBack) { _, showBack in
                // Changed from outside, by the Flip button
                if showBack != FlipTurn.isBack(angle) { settle(at: angle + 180) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isShowingBack ? "Back of card" : "Front of card")
            .accessibilityHint("Flips the card")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { flip() }
    }

    private func flip() {
        settle(at: angle + 180)
    }

    private func settle(at target: Double, velocity: Double = 0) {
        // Springs take their starting speed as a share of the distance left to cover
        let distance = target - angle
        let speed = abs(distance) > 1 ? max(-12, min(12, velocity / distance)) : 0
        withAnimation(.interpolatingSpring(mass: 1, stiffness: 140, damping: 19, initialVelocity: speed)) {
            angle = target
            tilt = 0
        }
        let showsBack = FlipTurn.isBack(target)
        if showsBack != isShowingBack {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            isShowingBack = showsBack
        }
    }
}

/// The arithmetic of turning a card.
enum FlipTurn {
    /// Dragging across the whole card turns it over once.
    static func angle(start: Double, translation: Double, width: Double) -> Double {
        start + translation / max(width, 1) * 180
    }

    /// Where a released card comes to rest: the face it was heading for, at most one flip away.
    static func restingAngle(start: Double, angle: Double, velocity: Double) -> Double {
        let home = (start / 180).rounded()
        let heading = ((angle + velocity * 0.15) / 180).rounded()
        return max(home - 1, min(home + 1, heading)) * 180
    }

    static func isBack(_ angle: Double) -> Bool {
        cos(angle * .pi / 180) < 0
    }
}

@MainActor
private final class PresentedAngle {
    var degrees: Double = 0
}

/// Draws the side facing the viewer. Animatable, so the sides swap exactly when the card is edge-on.
private struct FlipCardSides<Front: View, Back: View>: View, @preconcurrency Animatable {
    var angle: Double
    var tilt: Double
    let presented: PresentedAngle
    let front: Front
    let back: Back

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(angle, tilt) }
        set { (angle, tilt) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let _ = presented.degrees = angle
        let showsBack = FlipTurn.isBack(angle)
        ZStack {
            front
                .opacity(showsBack ? 0 : 1)
            back
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(showsBack ? 1 : 0)
        }
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .rotation3DEffect(.degrees(tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
    }
}

/// Reports sideways drags only, leaving up and down to the scroll view around it.
private struct TurnGesture: UIViewRepresentable {
    let onBegan: () -> Void
    let onChanged: (_ translation: CGPoint, _ width: Double) -> Void
    let onEnded: (_ velocity: Double, _ width: Double) -> Void
    let onTap: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.gesture = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var gesture: TurnGesture

        init(_ gesture: TurnGesture) { self.gesture = gesture }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        @objc func tap() { gesture.onTap() }

        @objc func pan(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view else { return }
            switch pan.state {
            case .began:
                gesture.onBegan()
            case .changed:
                gesture.onChanged(pan.translation(in: view), view.bounds.width)
            case .ended:
                gesture.onEnded(pan.velocity(in: view).x, view.bounds.width)
            case .cancelled, .failed:
                gesture.onEnded(0, view.bounds.width)
            default:
                break
            }
        }
    }
}
