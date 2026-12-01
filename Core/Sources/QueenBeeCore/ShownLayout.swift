import CoreGraphics
import Foundation

/// Where each card is drawn on the canvas.
///
/// An agent card on its summary is drawn compact. An open card, one showing its terminal or its settings, is drawn
/// at its own size, or larger to fit its settings. Cards to the right of a card that grew, and level with it, move
/// along by as much as it grew, so it covers none of them. Only the drawing changes: the flow keeps every card's own
/// size and place, and an agent's terminal stays sized to its card's own size even while it is hidden.
public struct ShownLayout: Equatable, Sendable {
    /// An agent card on its summary.
    public static let compactAgent = CGSize(width: 248, height: 148)
    /// The room kept between a card that grew and the cards it moved along.
    public static let gap: Double = 40

    /// Each card's frame as drawn, by card id.
    public let frames: [String: CGRect]
    /// How far right each card was moved, by card id. Cards that didn't move aren't listed.
    public let shifts: [String: Double]

    /// - Parameters:
    ///   - faces: the face of each agent card, by id. An agent missing from it shows its summary.
    ///   - open: the card whose settings are open on the canvas, if any.
    ///   - panelSize: the room its settings need.
    public init(flow: Flow, faces: [String: CardFace], open: String? = nil, panelSize: CGSize? = nil) {
        var normal: [String: CGSize] = [:], grown: [String: CGSize] = [:]
        for card in flow.cards {
            let own = CGSize(width: card.width, height: card.height)
            let resting = card.kind == .agent ? Self.compactAgent : own
            normal[card.id] = resting
            var size = card.kind == .agent && faces[card.id] == .terminal ? own : resting
            if card.id == open, let panelSize {
                size = CGSize(width: max(size.width, panelSize.width), height: max(size.height, panelSize.height))
            }
            grown[card.id] = size
        }

        // Left to right, so a card is placed after everything that could move it.
        let order = flow.cards.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        var shifts: [String: Double] = [:], frames: [String: CGRect] = [:]
        for card in order {
            var shift = 0.0
            for other in order where other.id != card.id && other.x < card.x {
                guard let placed = frames[other.id], let resting = normal[other.id] else { continue }
                let reach = placed.maxX
                let restingReach = other.x + resting.width
                let extra = reach - restingReach
                guard extra > 0 else { continue }
                let height = grown[card.id].map { Double($0.height) } ?? card.height
                let level = placed.minY < card.y + height && card.y < placed.maxY
                guard level else { continue }
                // Move along only by as much as the other card grew or moved, so cards that already sat close
                // together stay as the person placed them.
                shift = max(shift, min(max(0, reach + Self.gap - card.x), extra))
            }
            if shift > 0 { shifts[card.id] = shift }
            let size = grown[card.id] ?? CGSize(width: card.width, height: card.height)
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
