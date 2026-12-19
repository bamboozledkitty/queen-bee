import Foundation

/// What changed between two versions of a flow, card by card and link by link.
public struct FlowChanges: Equatable, Sendable {
    public var added: Set<String> = []
    public var changed: Set<String> = []
    public var removed: Set<String> = []
    /// Links added, removed, or given a new limit.
    public var links: Set<String> = []

    public init() {}

    public var isEmpty: Bool { added.isEmpty && changed.isEmpty && removed.isEmpty && links.isEmpty }
    /// Cards and links changed, each counted once.
    public var count: Int { added.count + changed.count + removed.count + links.count }
    /// The cards to mark on the canvas: added or changed.
    public var shown: Set<String> { added.union(changed) }

    /// - Parameter ignoringPlaces: leave out where cards sit and the sessions the app starts behind them, so moving
    ///   a card about, or an agent starting, isn't counted as a change to it.
    public static func between(_ old: Flow, _ new: Flow, ignoringPlaces: Bool = false) -> FlowChanges {
        var changes = FlowChanges()
        func key(_ card: Card) -> Card {
            guard ignoringPlaces else { return card }
            var c = card
            c.x = 0; c.y = 0; c.sessionID = nil
            return c
        }
        let before = Dictionary(old.cards.map { ($0.id, key($0)) }, uniquingKeysWith: { a, _ in a })
        let after = Dictionary(new.cards.map { ($0.id, key($0)) }, uniquingKeysWith: { a, _ in a })
        for (id, card) in after {
            if let was = before[id] { if was != card { changes.changed.insert(id) } } else { changes.added.insert(id) }
        }
        for id in before.keys where after[id] == nil { changes.removed.insert(id) }
        let oldLinks = Dictionary(old.links.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let newLinks = Dictionary(new.links.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for id in Set(oldLinks.keys).union(newLinks.keys) where oldLinks[id] != newLinks[id] { changes.links.insert(id) }
        return changes
    }

    /// A few words for a list of versions: what the one change was, or how many there were.
    public func describe(old: Flow, new: Flow) -> String {
        if count == 0 {
            if old.name != new.name { return "Renamed to \(new.name)" }
            return FlowHistory.comparable(old) == FlowHistory.comparable(new) ? "No changes" : "Changed the flow's details"
        }
        func name(_ id: String) -> String { new.card(id)?.name ?? old.card(id)?.name ?? "a card" }
        let cards = added.count + changed.count + removed.count
        if cards == 1 {
            // A card added or removed brings its links with it, so those count as part of the one change.
            if let id = added.first { return "Added \(name(id))" }
            if let id = removed.first { return "Removed \(name(id))" }
            if let id = changed.first, links.isEmpty { return "Changed \(name(id))" }
        }
        if cards == 0 { return links.count == 1 ? "Changed a link" : "Changed \(links.count) links" }
        return "\(count) changes"
    }
}

extension Flow {
    /// Puts one card back as it was in `before`, with the links that touch it, and leaves every other change.
    /// A card that `before` didn't have is removed, and one it had comes back with those of its links whose other
    /// card is still here.
    public func reverting(card id: String, to before: Flow) -> Flow {
        var flow = self
        let touches = { (link: Link) in link.from == id || link.to == id }
        flow.links.removeAll { touches($0) && !before.links.contains($0) }
        if let old = before.card(id) {
            if let i = flow.cards.firstIndex(where: { $0.id == id }) { flow.cards[i] = old } else { flow.cards.append(old) }
            for link in before.links where touches(link) && !flow.links.contains(where: { $0.id == link.id }) {
                let other = link.from == id ? link.to : link.from
                if flow.card(other) != nil { flow.links.append(link) }
            }
            for link in before.links where touches(link) {
                if let i = flow.links.firstIndex(where: { $0.id == link.id }) { flow.links[i] = link }
            }
        } else {
            flow.cards.removeAll { $0.id == id }
            flow.links.removeAll(where: touches)
            flow.pruneGroups()
        }
        return flow
    }
}
