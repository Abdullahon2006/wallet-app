import SwiftUI

/// Overlapping cards, like a wallet. The focused card is fully uncovered where it is, so it never jumps off screen.
struct CardStackLayout: Layout {
    /// How much of a covered card stays visible.
    static let peek: CGFloat = 68

    var focusedIndex: Int?
    /// The card being dragged and its distance from the top.
    var dragged: (index: Int, y: CGFloat)?

    /// The measured heights, so that placing the cards doesn't measure them all again.
    struct Cache {
        var width: CGFloat = -1
        var heights: [CGFloat] = []
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.width ?? 340
        let heights = self.heights(subviews, width: width, cache: &cache)
        guard let last = heights.indices.last else { return CGSize(width: width, height: 0) }
        return CGSize(width: width, height: offset(of: last, heights: heights) + heights[last])
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let heights = self.heights(subviews, width: bounds.width, cache: &cache)
        for index in subviews.indices {
            let y = dragged?.index == index ? dragged!.y : offset(of: index, heights: heights)
            subviews[index].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + y),
                proposal: ProposedViewSize(width: bounds.width, height: nil)
            )
        }
    }

    private func heights(_ subviews: Subviews, width: CGFloat, cache: inout Cache) -> [CGFloat] {
        if cache.width != width || cache.heights.count != subviews.count {
            cache.width = width
            cache.heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        }
        return cache.heights
    }

    private func offset(of index: Int, heights: [CGFloat]) -> CGFloat {
        let stacked = CGFloat(index) * Self.peek
        guard let focusedIndex, index > focusedIndex, heights.indices.contains(focusedIndex) else { return stacked }
        return stacked + heights[focusedIndex] + 14 - Self.peek
    }
}

/// Reports a long press followed by a drag, scrolling when the finger nears an edge.
/// Attached to the surrounding scroll view, because a SwiftUI drag gesture on the cards would block scrolling.
struct ReorderGesture: UIViewRepresentable {
    var isEnabled: Bool
    /// Positions are measured from the top of the view this is the background of.
    let onBegan: (CGFloat) -> Void
    let onMoved: (CGFloat) -> Void
    let onEnded: () -> Void

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        context.coordinator.gesture = self
        context.coordinator.recognizer.isEnabled = isEnabled
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { coordinator?.detach() } else { coordinator?.attach(to: self) }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var gesture: ReorderGesture
        let recognizer = UILongPressGestureRecognizer()
        private weak var anchor: UIView?
        private var autoscroll: CADisplayLink?

        init(_ gesture: ReorderGesture) {
            self.gesture = gesture
            super.init()
            recognizer.minimumPressDuration = 0.35
            recognizer.delegate = self
            recognizer.addTarget(self, action: #selector(update))
        }

        func attach(to anchor: UIView) {
            self.anchor = anchor
            var view = anchor.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            (view ?? anchor.superview)?.addGestureRecognizer(recognizer)
        }

        func detach() {
            // The view can go away during a drag, which would otherwise never end
            // Later, because this is called while SwiftUI is updating.
            if autoscroll != nil {
                let end = gesture.onEnded
                Task { end() }
            }
            stopAutoscroll()
            recognizer.view?.removeGestureRecognizer(recognizer)
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let anchor else { return false }
            return anchor.bounds.contains(recognizer.location(in: anchor))
        }

        @objc private func update() {
            guard let anchor else { return }
            let y = recognizer.location(in: anchor).y
            switch recognizer.state {
            case .began:
                gesture.onBegan(y)
                let link = CADisplayLink(target: self, selector: #selector(scrollNearEdge))
                link.add(to: .main, forMode: .common)
                autoscroll = link
            case .changed:
                gesture.onMoved(y)
            case .ended, .cancelled, .failed:
                stopAutoscroll()
                gesture.onEnded()
            default:
                break
            }
        }

        private func stopAutoscroll() {
            autoscroll?.invalidate()
            autoscroll = nil
        }

        @objc private func scrollNearEdge(_ link: CADisplayLink) {
            guard let scrollView = recognizer.view as? UIScrollView, let anchor else { return }
            let visible = scrollView.bounds.inset(by: scrollView.adjustedContentInset)
            let finger = recognizer.location(in: scrollView).y
            let edge: CGFloat = 70
            var speed: CGFloat = 0
            if finger < visible.minY + edge { speed = finger - visible.minY - edge }
            if finger > visible.maxY - edge { speed = finger - visible.maxY + edge }
            guard speed != 0 else { return }

            let top = -scrollView.adjustedContentInset.top
            let bottom = max(top, scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height)
            let step = max(-edge, min(edge, speed)) * 8 * (link.targetTimestamp - link.timestamp)
            let offset = max(top, min(bottom, scrollView.contentOffset.y + step))
            guard offset != scrollView.contentOffset.y else { return }
            scrollView.contentOffset.y = offset
            gesture.onMoved(recognizer.location(in: anchor).y)
        }
    }
}

extension Array where Element: Equatable {
    /// Moves `element` to where `target` is, and everything between them along by one.
    mutating func move(_ element: Element, toPlaceOf target: Element) {
        guard element != target, let from = firstIndex(of: element), let to = firstIndex(of: target) else { return }
        insert(remove(at: from), at: to)
    }
}
