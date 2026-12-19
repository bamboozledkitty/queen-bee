import Foundation
import Testing
@testable import QueenBeeCore

@Suite struct FlowChangesTests {
    private func base() throws -> Flow {
        var flow = Flow(name: "F")
        try flow.addCard(kind: .agent, name: "Proof", x: 0, y: 0)
        try flow.addCard(kind: .approval, name: "Sign off", x: 300, y: 0)
        try flow.addLink(from: "Proof", to: "Sign off")
        return flow
    }

    @Test func addingACardOnALinkIsOneChangeNamedForTheCard() throws {
        let before = try base()
        var after = before
        let link = after.links[0]
        let inserted = after.insertCard(Card.make(kind: .prompt, name: "Slack version", x: 0, y: 0), onLink: link.id)
        #expect(inserted)
        let changes = FlowChanges.between(before, after)
        let slack = after.resolveCard("Slack version")!.id
        #expect(changes.added == [slack])
        #expect(changes.changed.isEmpty && changes.removed.isEmpty)
        #expect(changes.links.count == 2, "the old link now leads elsewhere, and a new one leaves the card")
        #expect(changes.describe(old: before, new: after) == "Added Slack version")
        #expect(changes.shown == [slack])
    }

    @Test func changesAreCountedAndDescribed() throws {
        let before = try base()
        var after = before
        var patch = CardPatch(); patch.effort = "high"
        try after.updateCard("Proof", patch: patch)
        #expect(FlowChanges.between(before, after).describe(old: before, new: after) == "Changed Proof")
        try after.updateCard("Sign off", patch: patch.with(name: "Approve"))
        #expect(FlowChanges.between(before, after).count == 2)
        #expect(FlowChanges.between(before, after).describe(old: before, new: after) == "2 changes")
        #expect(FlowChanges.between(before, before).isEmpty)
    }

    @Test func movingACardOrStartingAnAgentCanBeLeftOut() throws {
        let before = try base()
        var after = before
        after.cards[0].x += 300
        after.cards[0].sessionID = "s1"
        #expect(FlowChanges.between(before, after).changed.count == 1)
        #expect(FlowChanges.between(before, after, ignoringPlaces: true).isEmpty)
    }

    @Test func revertingAnAddedCardTakesItAndItsLinksAway() throws {
        let before = try base()
        var after = before
        let inserted = after.insertCard(Card.make(kind: .prompt, name: "Slack version", x: 0, y: 0), onLink: before.links[0].id)
        #expect(inserted)
        let slack = after.resolveCard("Slack version")!.id
        let back = after.reverting(card: slack, to: before)
        #expect(back.card(slack) == nil)
        // The link the card was put on led into it; with the card gone, it's gone too, as the card's own link would be.
        #expect(back.links.allSatisfy { $0.from != slack && $0.to != slack })
    }

    @Test func revertingAChangedCardPutsItsSettingsAndLinksBack() throws {
        let before = try base()
        var after = before
        var patch = CardPatch(); patch.effort = "high"
        try after.updateCard("Proof", patch: patch)
        try after.removeLink(after.links[0].id)
        try after.updateCard("Sign off", patch: CardPatch().with(name: "Approve"))
        let proof = before.resolveCard("Proof")!.id
        let back = after.reverting(card: proof, to: before)
        #expect(back.card(proof) == before.card(proof))
        #expect(back.links == before.links)
        #expect(back.resolveCard("Approve") != nil, "the other card's change stays")
    }

    @Test func revertingARemovedCardBringsItBack() throws {
        let before = try base()
        var after = before
        try after.removeCard("Sign off")
        let id = before.resolveCard("Sign off")!.id
        let back = after.reverting(card: id, to: before)
        #expect(back.card(id) == before.card(id))
        #expect(back.links == before.links)
    }
}

private extension CardPatch {
    func with(name: String) -> CardPatch { var p = self; p.name = name; return p }
}

@Suite struct FlowHistoryTests {
    private func temporary() -> FlowHistory {
        FlowHistory(folder: FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)"))
    }

    private func flow(_ names: [String]) throws -> Flow {
        var flow = Flow(id: "f1", name: "F")
        // Fixed ids, so the same name is the same card from one version to the next.
        for (i, name) in names.enumerated() { flow.cards.append(Card.make(kind: .prompt, id: name, name: name, x: Double(i) * 300, y: 0)) }
        return flow
    }

    @Test func theFirstSaveIsTheFirstVersion() throws {
        let history = temporary()
        let v = try history.record(try flow(["A"]), by: .person, at: Date(timeIntervalSince1970: 1000))
        #expect(v?.summary == "First version")
        #expect(history.versions().count == 1)
    }

    @Test func aSaveWithNothingChangedIsSkipped() throws {
        let history = temporary()
        var f = try flow(["A"])
        try history.record(f, by: .person, at: Date(timeIntervalSince1970: 1000))
        f.orchestratorSessionID = "abc"
        f.cards[0].sessionID = "s1"
        #expect(try history.record(f, by: .person, at: Date(timeIntervalSince1970: 5000)) == nil)
        #expect(history.versions().count == 1)
    }

    @Test func nothingJoinsTheFirstVersion() throws {
        let history = temporary()
        try history.record(try flow(["A"]), by: .person, at: Date(timeIntervalSince1970: 1000))
        try history.record(try flow(["A", "B"]), by: .person, at: Date(timeIntervalSince1970: 1010))
        #expect(history.versions().map(\.summary) == ["Added B", "First version"])
    }

    @Test func savesPartWayThroughASecondJoinAndArePruned() throws {
        // A real save is never on a whole second, and a version's own time is kept to one.
        let history = temporary()
        try history.record(try flow(["A"]), by: .person, at: Date(timeIntervalSince1970: 1000.789))
        for (i, names) in [["A", "B"], ["A", "B", "C"], ["A", "B", "C", "D"]].enumerated() {
            try history.record(try flow(names), by: .person, at: Date(timeIntervalSince1970: 2000.456 + Double(i)))
        }
        #expect(history.versions().map(\.summary) == ["3 changes", "First version"])
        history.prune(before: Date(timeIntervalSince1970: 1500))
        #expect(history.versions().map(\.summary) == ["3 changes"])
        history.removeAll()
        #expect(history.versions().isEmpty)
    }

    @Test func goingBackToAVersionKeepsTheOneLeftBehind() throws {
        let history = temporary()
        try history.record(try flow(["A"]), by: .person, at: Date(timeIntervalSince1970: 1000.1))
        try history.record(try flow(["A", "B"]), by: .person, at: Date(timeIntervalSince1970: 1200.2))
        try history.record(try flow(["A"]), by: .person, at: Date(timeIntervalSince1970: 1201.3), alone: true)
        #expect(history.versions().map(\.summary) == ["Removed B", "Added B", "First version"])
    }

    @Test func aRenameIsCalledOne() throws {
        let before = try flow(["A"])
        var after = before
        after.name = "Weekly post"
        #expect(FlowChanges.between(before, after).describe(old: before, new: after) == "Renamed to Weekly post")
        #expect(FlowChanges.between(before, before).describe(old: before, new: before) == "No changes")
    }

    @Test func changesByOneAuthorCloseTogetherJoin() throws {
        let history = temporary()
        try history.record(try flow(["A"]), by: .person, at: Date(timeIntervalSince1970: 1000))
        try history.record(try flow(["A", "B"]), by: .orchestrator, at: Date(timeIntervalSince1970: 2000))
        try history.record(try flow(["A", "B", "C"]), by: .orchestrator, at: Date(timeIntervalSince1970: 2060))
        let all = history.versions()
        #expect(all.count == 2)
        #expect(all[0].author == .orchestrator)
        #expect(all[0].summary == "2 changes", "measured from the person's version, before both of its edits")
        try history.record(try flow(["A", "B", "C", "D"]), by: .person, at: Date(timeIntervalSince1970: 2070))
        #expect(history.versions().count == 3, "another author starts a new version")
        try history.record(try flow(["A", "B", "C", "D", "E"]), by: .person, at: Date(timeIntervalSince1970: 9000))
        #expect(history.versions().count == 4, "the same author much later starts a new version")
    }

    @Test func pruningKeepsTheNewestWhateverItsAge() throws {
        let history = temporary()
        try history.record(try flow(["A"]), by: .person, at: Date(timeIntervalSince1970: 1000))
        try history.record(try flow(["A", "B"]), by: .person, at: Date(timeIntervalSince1970: 5000))
        history.prune(before: Date(timeIntervalSince1970: 100_000))
        #expect(history.versions().map(\.summary) == ["Added B"])
    }

    @Test func neverMoreThanTheLimit() throws {
        let history = temporary()
        var names: [String] = []
        for i in 0..<(FlowHistory.limit + 3) {
            names.append("C\(i)")
            try history.record(try flow(names), by: i % 2 == 0 ? .person : .orchestrator,
                               at: Date(timeIntervalSince1970: Double(i) * 1000))
        }
        let all = history.versions()
        #expect(all.count == FlowHistory.limit)
        #expect(all.first?.flow.cards.count == FlowHistory.limit + 3)
    }

    @Test func aDeviceIsNamed() {
        #expect(Author.device("Keith's iPad").label == "Keith's iPad")
        #expect(Author.orchestrator.label == "Orchestrator")
    }
}
