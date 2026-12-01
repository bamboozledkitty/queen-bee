import Foundation
import Testing
@testable import QueenBeeCore

/// Start → Writer → Short? ; yes → Proof → End ; no → Writer.
private func welcomeFlow() throws -> Flow {
    var flow = Flow(name: "F")
    try flow.addCard(kind: .start, name: "Start", x: 0, y: 0)
    try flow.addCard(kind: .agent, name: "Writer", x: 300, y: 0)
    try flow.addCard(kind: .ifElse, name: "Short?", x: 600, y: 0)
    try flow.addCard(kind: .agent, name: "Proof", x: 900, y: 0)
    try flow.addCard(kind: .end, name: "Sent", x: 1200, y: 0)
    try flow.addLink(from: "Start", to: "Writer")
    try flow.addLink(from: "Writer", to: "Short?")
    try flow.addLink(from: "Short?", port: "yes", to: "Proof")
    try flow.addLink(from: "Short?", port: "no", to: "Writer")
    try flow.addLink(from: "Proof", to: "Sent")
    return flow
}

private func id(_ name: String, _ flow: Flow) -> String { flow.resolveCard(name)!.id }

@Suite struct FirstProblemTests {
    @Test func thePromblemNearestTheTopThenTheLeftComesFirst() throws {
        let flow = try welcomeFlow()
        var warnings = [id("Sent", flow): "far right", id("Writer", flow): "left"]
        #expect(firstProblem(in: flow, warnings: warnings)?.text == "left")
        #expect(firstProblem(in: flow, warnings: warnings)?.count == 2)
        var moved = flow
        moved.cards[moved.cards.firstIndex { $0.name == "Sent" }!].y = -100
        #expect(firstProblem(in: moved, warnings: warnings)?.text == "far right")
        warnings = [:]
        #expect(firstProblem(in: flow, warnings: warnings) == nil)
    }
}

@Suite struct UntakenTests {
    @Test func aYesFadesTheNoAndNothingElse() throws {
        let flow = try welcomeFlow()
        var marks: [String: RunMark] = [:]
        for name in ["Start", "Writer", "Short?"] {
            var m = RunMark(); m.arrivals = name == "Start" ? 0 : 1; m.passes = 1
            m.ports = [name == "Short?" ? "yes" : "out": 1]
            marks[id(name, flow)] = m
        }
        let result = untaken(in: flow, marks: marks)
        let no = flow.links(from: id("Short?", flow), port: "no").first!.id
        #expect(result.links == [no])
        #expect(result.cards.isEmpty, "Writer was reached, so the loop back doesn't fade it")
    }

    @Test func aBranchNobodyReachesFadesWithEverythingAfterIt() throws {
        var flow = try welcomeFlow()
        try flow.removeLink(flow.links(from: id("Short?", flow), port: "no").first!.id)
        try flow.addCard(kind: .prompt, name: "Shorten", x: 900, y: 300)
        try flow.addCard(kind: .end, name: "Dropped", x: 1200, y: 300)
        try flow.addLink(from: "Short?", port: "no", to: "Shorten")
        try flow.addLink(from: "Shorten", to: "Dropped")
        var check = RunMark(); check.arrivals = 1; check.passes = 1; check.ports = ["yes": 1]
        let result = untaken(in: flow, marks: [id("Short?", flow): check])
        #expect(result.cards == [id("Shorten", flow), id("Dropped", flow)])
        #expect(result.links.count == 2)
    }

    @Test func noMarksFadeNothing() throws {
        let result = untaken(in: try welcomeFlow(), marks: [:])
        #expect(result.cards.isEmpty && result.links.isEmpty)
    }
}

@Suite struct DeleteCheckTests {
    @Test func deletingABranchingCardNamesWhatItLeavesUnreached() throws {
        let flow = try welcomeFlow()
        let check = id("Short?", flow)
        // No leads back to Writer, which Start still reaches; Yes leads to Proof, which nothing else reaches.
        #expect(unreachedAfterDeleting([check], in: flow) == [id("Proof", flow)])
        #expect(asksBeforeDeleting([check], in: flow))
    }

    @Test func aCardWithOneOutputNeverAsks() throws {
        let flow = try welcomeFlow()
        #expect(!asksBeforeDeleting([id("Start", flow)], in: flow))
    }

    @Test func deletingTheBranchToo() throws {
        let flow = try welcomeFlow()
        #expect(!asksBeforeDeleting([id("Short?", flow), id("Proof", flow), id("Sent", flow)], in: flow))
    }
}

@Suite struct LinkInsertTests {
    @Test func aCardGoesOnALinkKeepingItsOutputAndLimit() throws {
        var flow = try welcomeFlow()
        let yes = flow.links(from: id("Short?", flow), port: "yes").first!
        try flow.updateLink(yes.id, maxPasses: 7)
        let slack = Card.make(kind: .prompt, name: "Slack version", x: 0, y: 0)
        let done1 = flow.insertCard(slack, onLink: yes.id)
        #expect(done1)
        let added = flow.resolveCard("Slack version")!
        let into = flow.links(into: added.id)
        #expect(into.count == 1 && into[0].port == "yes" && into[0].maxPasses == 7 && into[0].from == id("Short?", flow))
        let onward = flow.links(from: added.id)
        #expect(onward.count == 1 && onward[0].to == id("Proof", flow) && onward[0].port == "out")
        #expect(added.x > 600 && added.x < 900)
        #expect(added.x.truncatingRemainder(dividingBy: 24) == 0)
    }

    @Test func aCardThatCantPassOnIsRefused() throws {
        var flow = try welcomeFlow()
        let link = flow.links.first!
        let before = flow
        let done2 = flow.insertCard(Card.make(kind: .end, name: "E", x: 0, y: 0), onLink: link.id)
        #expect(!done2)
        let done3 = flow.insertCard(Card.make(kind: .start, name: "S", x: 0, y: 0), onLink: link.id)
        #expect(!done3)
        let done4 = flow.insertCard(Card.make(kind: .prompt, name: "P", x: 0, y: 0), onLink: "gone")
        #expect(!done4)
        #expect(flow == before)
    }

    @Test func aTakenNameGetsANewOne() throws {
        var flow = try welcomeFlow()
        let done5 = flow.insertCard(Card.make(kind: .prompt, name: "Writer", x: 0, y: 0), onLink: flow.links.first!.id)
        #expect(done5)
        #expect(flow.cards.filter { $0.name == "Writer" }.count == 1)
    }
}

@Suite struct LatestReplyTests {
    @Test func theNewestMessageOnAnyLinkOutOfTheCard() throws {
        let flow = try welcomeFlow()
        let writer = id("Writer", flow), short = id("Short?", flow)
        let out = flow.links(from: writer)[0].id, into = flow.links(into: writer).first { $0.from != short }!.id
        let yes = flow.links(from: short).first { $0.port == "yes" }!.id, no = flow.links(from: short).first { $0.port == "no" }!.id
        let t = Date(timeIntervalSince1970: 0)
        var messages = [into: [LinkMessage(date: t.addingTimeInterval(9), from: "Start", text: "not the writer's")]]
        #expect(latestReply(of: writer, in: flow, messages: messages) == nil)
        messages[out] = [LinkMessage(date: t, from: "Writer", text: "first"), LinkMessage(date: t.addingTimeInterval(5), from: "Writer", text: "second")]
        #expect(latestReply(of: writer, in: flow, messages: messages) == "second")
        messages[yes] = [LinkMessage(date: t.addingTimeInterval(1), from: "Short?", text: "older")]
        messages[no] = [LinkMessage(date: t.addingTimeInterval(2), from: "Short?", text: "newer")]
        #expect(latestReply(of: short, in: flow, messages: messages) == "newer")
    }
}
