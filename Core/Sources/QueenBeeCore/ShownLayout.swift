import CoreGraphics
import Foundation

/// Where each card is drawn on the canvas.
///
/// An agent card on its summary is drawn compact, and the cards to its right that share its rows close up by the room
/// it gave back. An agent showing its terminal is drawn at its own size. The card whose settings are open becomes
/// those settings, so it is drawn at their size. The cards to its right move along or close up to suit. Only the drawing changes: the flow
/// keeps every card's own size and place, and an agent's terminal stays sized to its own size even while hidden.
public struct ShownLayout: Equatable, Sendable {
    /// An agent card on its summary.
    public static let compactAgent = CGSize(width: 264, height: 168)
    /// The room kept between a card that grew and the cards it moved along.
    public static let gap: Double = 40

    /// Each card's frame as drawn, by card id.
    public let frames: [String: CGRect]
    /// How far each card was moved along its row, right or left, by card id. Cards that didn't move aren't listed.
    public let shifts: [String: Double]
    /// What it was worked out from besides the flow, to work out where a card would be drawn somewhere else.
    private let faces: [String: CardFace], open: String?, panelSize: CGSize?

    /// - Parameters:
    ///   - faces: the face of each agent card, by id. An agent missing from it shows its summary.
    ///   - open: the card whose settings are open on the canvas, if any.
    ///   - panelSize: the room its settings need.
    public init(flow: Flow, faces: [String: CardFace], open: String? = nil, panelSize: CGSize? = nil) {
        var shownSize: [String: CGSize] = [:]
        for card in flow.cards {
            let own = CGSize(width: card.width, height: card.height)
            var size = card.kind == .agent && faces[card.id] != .terminal ? Self.compactAgent : own
            if card.id == open, let panelSize { size = panelSize }
            shownSize[card.id] = size
        }

        // Left to right, so a card is placed after everything that could move it.
        let order = flow.cards.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        var shifts: [String: Double] = [:], frames: [String: CGRect] = [:]
        for card in order {
            // The cards to its left that share its rows, by their own size or as drawn.
            let height = max(card.height, Double(shownSize[card.id]?.height ?? 0))
            let level = order.filter { other in
                guard other.id != card.id, other.x < card.x, let placed = frames[other.id] else { return false }
                let top = min(other.y, Double(placed.minY)), bottom = max(other.y + other.height, Double(placed.maxY))
                return top < card.y + height && card.y < bottom
            }
            var shift = 0.0
            // It keeps its place beside the nearest of them: when that card is drawn narrower or wider than its own
            // size, or was itself moved, this one moves by as much.
            if let nearest = level.max(by: { $0.x + $0.width < $1.x + $1.width }), let placed = frames[nearest.id] {
                shift = Double(placed.maxX) - (nearest.x + nearest.width)
            }
            // And it never comes to cover one of them it was clear of: it stays the gap away, or as near as it was.
            for other in level {
                guard let placed = frames[other.id] else { continue }
                let clearance = card.x - (other.x + other.width)
                guard clearance >= 0 else { continue }
                shift = max(shift, Double(placed.maxX) + min(Self.gap, clearance) - card.x)
            }
            if shift != 0 { shifts[card.id] = shift }
            let size = shownSize[card.id] ?? CGSize(width: card.width, height: card.height)
            frames[card.id] = CGRect(x: card.x + shift, y: card.y, width: size.width, height: size.height)
        }
        (self.faces, self.open, self.panelSize) = (faces, open, panelSize)
        self.frames = frames
        self.shifts = shifts
    }

    /// The flow as drawn: each card's place and size replaced by its frame. Ids, links and settings are unchanged.
    public func apply(to flow: Flow) -> Flow {
        var shown = flow
        for i in shown.cards.indices {
            guard let frame = frames[shown.cards[i].id] else { continue }
            shown.cards[i].x = frame.minX
            shown.cards[i].y = frame.minY
            shown.cards[i].width = frame.width
            shown.cards[i].height = frame.height
        }
        return shown
    }

    /// How far `moving` has to go in the flow for its card `lead` to be drawn at `point`. The rest keep their places
    /// beside it. The cards may be new to `flow`, as one being added is, or in it already, as ones being dragged are.
    ///
    /// A card's place decides which cards move it along, so no one shift is right everywhere. Each shift that the
    /// cards around could give it is tried. Where nothing is drawn, as beside a card that grew, the nearest place is used.
    public func travel(of moving: [Card], lead: String, drawnAt point: CGPoint, in flow: Flow) -> CGSize {
        guard let start = moving.first(where: { $0.id == lead }) else { return .zero }
        let ids = Set(moving.map(\.id))
        let still = flow.cards.filter { !ids.contains($0.id) }
        let dy = Double(point.y) - start.y, straight = Double(point.x) - start.x
        func layout(_ dx: Double) -> ShownLayout {
            var placed = flow
            placed.cards = still + moving.map { card in
                var card = card
                card.x += dx
                card.y += dy
                return card
            }
            return ShownLayout(flow: placed, faces: faces, open: open, panelSize: panelSize)
        }
        var best = (dx: straight, miss: Double.infinity)
        /// Tries a place. True when the card is drawn where it was asked for.
        func lands(_ dx: Double) -> Bool {
            let drawn = layout(dx).frames[lead].map { Double($0.minX) } ?? start.x + dx
            let miss = drawn - Double(point.x)
            if abs(miss) < abs(best.miss) { best = (dx, miss) }
            return abs(miss) < 0.01
        }
        if lands(straight) { return CGSize(width: straight, height: dy) }
        let near = layout(straight)
        let given = (still + moving).filter { $0.id != lead }.compactMap { card in
            near.frames[card.id].map { Double($0.maxX) - (card.x + (ids.contains(card.id) ? straight : 0) + card.width) }
        }
        for shift in Set(given).sorted(by: { (abs($0), $0) < (abs($1), $1) }) where lands(straight - shift) { break }
        // Once more from the nearest, which settles a card kept the gap away from one that grew.
        if abs(best.miss) >= 0.01, best.miss.isFinite { _ = lands(best.dx - best.miss) }
        return CGSize(width: best.dx, height: dy)
    }

    public static func == (a: ShownLayout, b: ShownLayout) -> Bool { a.frames == b.frames && a.shifts == b.shifts }
}
