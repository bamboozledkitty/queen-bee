import CoreGraphics
import Foundation

/// Where each card is drawn on the canvas.
///
/// An agent card on its summary is drawn compact, and the cards to its right that share its rows close up by the room
/// it gave back. An open card, one showing its terminal or its settings, is drawn at its own size, or larger to fit
/// its settings, and the cards to its right move along so it covers none of them. Only the drawing changes: the flow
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

    /// - Parameters:
    ///   - faces: the face of each agent card, by id. An agent missing from it shows its summary.
    ///   - open: the card whose settings are open on the canvas, if any.
    ///   - panelSize: the room its settings need.
    public init(flow: Flow, faces: [String: CardFace], open: String? = nil, panelSize: CGSize? = nil) {
        var shownSize: [String: CGSize] = [:]
        for card in flow.cards {
            let own = CGSize(width: card.width, height: card.height)
            var size = card.kind == .agent && faces[card.id] != .terminal ? Self.compactAgent : own
            if card.id == open, let panelSize {
                size = CGSize(width: max(size.width, panelSize.width), height: max(size.height, panelSize.height))
            }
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

    /// Where a card drawn at `x`, `y` sits in the flow: the drawing's move taken off.
    public func stored(x: Double, y: Double, of cardID: String) -> (x: Double, y: Double) {
        (x - (shifts[cardID] ?? 0), y)
    }
}
