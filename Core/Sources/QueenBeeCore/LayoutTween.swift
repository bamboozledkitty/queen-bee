import CoreGraphics
import Foundation

/// Carries the cards from where they were drawn to where the layout now puts them, over a moment, when only the
/// drawing changed: an agent folding to its summary or opening its terminal, or a card's settings opening in it.
/// The card that changed grows or shrinks and the cards beside it glide along, instead of jumping.
public struct LayoutTween: Equatable, Sendable {
    /// Where each card was drawn when the change began.
    public let from: [String: CGRect]
    /// Where the layout puts each card now.
    public let to: [String: CGRect]
    public let start: TimeInterval
    public let duration: TimeInterval

    public init(from: [String: CGRect], to: [String: CGRect], start: TimeInterval, duration: TimeInterval) {
        self.from = from
        self.to = to
        self.start = start
        self.duration = duration
    }

    /// How far along it is, 0 to 1, on a curve that sets off quickly and settles gently.
    public func progress(at now: TimeInterval) -> Double {
        guard duration > 0 else { return 1 }
        return Self.eased(min(1, max(0, (now - start) / duration)))
    }

    public func isDone(at now: TimeInterval) -> Bool { now - start >= duration }

    /// Each card's frame at `now`. A card that wasn't drawn before is where it is going from the start.
    public func frames(at now: TimeInterval) -> [String: CGRect] {
        let p = progress(at: now)
        var frames = to
        for (id, end) in to {
            guard let begin = from[id] else { continue }
            frames[id] = Self.blend(begin, end, p)
        }
        return frames
    }

    /// Slows into its end, as the app's other movement does.
    public static func eased(_ t: Double) -> Double {
        let u = 1 - min(1, max(0, t))
        return 1 - u * u * u
    }

    public static func blend(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * CGFloat(p) }
        return CGRect(x: mix(a.minX, b.minX), y: mix(a.minY, b.minY), width: mix(a.width, b.width), height: mix(a.height, b.height))
    }

    /// Whether a new layout should be reached by moving to it. Only when the flow itself kept every card where and as
    /// big as it was, and the drawing moved: a card dragged, resized, added or removed goes at once, so it stays
    /// under the pointer and nothing lags behind an edit.
    /// - Parameters:
    ///   - ownBefore, ownNow: each card's own frame in the flow, before and now.
    ///   - drawnBefore, drawnNow: each card's frame as drawn, before and now.
    public static func animates(ownBefore: [String: CGRect], ownNow: [String: CGRect],
                                drawnBefore: [String: CGRect], drawnNow: [String: CGRect]) -> Bool {
        !drawnBefore.isEmpty && ownBefore == ownNow && drawnBefore != drawnNow
    }

    /// `flow` with each card at its frame in `frames`. Ids, links and settings are unchanged.
    public static func place(_ flow: Flow, at frames: [String: CGRect]) -> Flow {
        var placed = flow
        for i in placed.cards.indices {
            guard let frame = frames[placed.cards[i].id] else { continue }
            placed.cards[i].x = frame.minX
            placed.cards[i].y = frame.minY
            placed.cards[i].width = frame.width
            placed.cards[i].height = frame.height
        }
        return placed
    }
}
