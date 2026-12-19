import Foundation

/// The problem the flow's header names: the warning on the card nearest the top, then nearest the left, the way a
/// flow is read. Nil when there are none.
public func firstProblem(in flow: Flow, warnings: [String: String]) -> (cardID: String, text: String, count: Int)? {
    let warned = flow.cards.filter { warnings[$0.id] != nil }
    guard let first = warned.min(by: { ($0.y, $0.x) < ($1.y, $1.x) }), let text = warnings[first.id] else { return nil }
    return (first.id, text, warned.count)
}

/// The cards and links the run on show didn't take, so the canvas can fade them.
///
/// A link is not taken when the card it leaves has already sent a message on and never by that link's output, such
/// as the No of an If that said yes. A card is not taken when nothing has reached it and every link into it is one
/// not taken, and then its own links aren't taken either. A card the run hasn't decided at yet marks nothing, so
/// while a run goes, only the branches it has turned away from fade.
public func untaken(in flow: Flow, marks: [String: RunMark]) -> (cards: Set<String>, links: Set<String>) {
    var links = Set<String>(), cards = Set<String>()
    for link in flow.links {
        guard let mark = marks[link.from], !mark.ports.isEmpty, mark.ports[link.port] == nil else { continue }
        links.insert(link.id)
    }
    var changed = true
    while changed {
        changed = false
        for card in flow.cards where !cards.contains(card.id) && (marks[card.id]?.arrivals ?? 0) == 0 {
            let into = flow.links(into: card.id)
            guard !into.isEmpty, into.allSatisfy({ links.contains($0.id) }) else { continue }
            cards.insert(card.id)
            for out in flow.links(from: card.id) { links.insert(out.id) }
            changed = true
        }
    }
    return (cards, links)
}

/// The cards a delete would leave with nothing leading to them: ones that a deleted card with several outputs linked
/// to, and that no card staying links to. In the flow's own order.
public func unreachedAfterDeleting(_ ids: Set<String>, in flow: Flow) -> [String] {
    var targets = Set<String>()
    for id in ids {
        guard let card = flow.card(id), ports(of: card).count > 1 else { continue }
        for link in flow.links(from: id) where !ids.contains(link.to) { targets.insert(link.to) }
    }
    return flow.cards.map(\.id).filter { target in
        targets.contains(target) && !flow.links(into: target).contains { !ids.contains($0.from) }
    }
}

/// Whether deleting these cards asks first: one of them has several outputs that lead to cards nothing else reaches.
public func asksBeforeDeleting(_ ids: Set<String>, in flow: Flow) -> Bool {
    !unreachedAfterDeleting(ids, in: flow).isEmpty
}

extension Flow {
    /// Puts `card` on a link: the link now leads into the card, keeping its output and its limit, and the card's
    /// first output leads on to where the link went. The card is placed between the two, on the grid. False, with
    /// the flow unchanged, when the link is gone or the card can't take a message in and pass it on.
    @discardableResult
    public mutating func insertCard(_ card: Card, onLink linkID: String, grid: Double = 24) -> Bool {
        guard let index = links.firstIndex(where: { $0.id == linkID }),
              let from = self.card(links[index].from), let to = self.card(links[index].to),
              acceptsInput(card), let first = ports(of: card).first else { return false }
        var placed = card
        placed.name = uniqueName(card.name)
        let midX = (from.x + from.width + to.x) / 2 - placed.width / 2
        let midY = (from.y + to.y) / 2
        placed.x = (midX / grid).rounded() * grid
        placed.y = (midY / grid).rounded() * grid
        cards.append(placed)
        let onward = Link(from: placed.id, port: first, to: to.id, maxPasses: links[index].maxPasses)
        links[index].to = placed.id
        links.append(onward)
        return true
    }
}

/// What an agent card last passed on in the run on show: the newest message on any link out of it. Nil when it has
/// passed nothing on. A paired device isn't sent an agent's own latest reply, so its summary shows this instead,
/// which misses a reply that nothing was linked to take on.
public func latestReply(of cardID: String, in flow: Flow, messages: [String: [LinkMessage]]) -> String? {
    flow.links(from: cardID).compactMap { messages[$0.id]?.last }.max { $0.date < $1.date }?.text
}
