import CoreGraphics
import Foundation
import Testing
@testable import QueenBeeCore

@Suite struct CardFaceTests {
    @Test func eachReasonShowsTheTerminal() {
        #expect(CardFace.of(state: .needsYou, awaitingAnswer: false, isFocused: false, isPinnedOpen: false) == .terminal)
        #expect(CardFace.of(state: .idle, awaitingAnswer: true, isFocused: false, isPinnedOpen: false) == .terminal)
        #expect(CardFace.of(state: .working, awaitingAnswer: false, isFocused: true, isPinnedOpen: false) == .terminal)
        #expect(CardFace.of(state: nil, awaitingAnswer: false, isFocused: false, isPinnedOpen: true) == .terminal)
        #expect(CardFace.of(state: .starting, awaitingAnswer: false, isFocused: false, isPinnedOpen: false, isSlowToStart: true) == .terminal)
        #expect(CardFace.of(state: .idle, awaitingAnswer: false, isFocused: false, isPinnedOpen: false, hasBrowser: true) == .terminal)
    }

    @Test func anythingElseShowsTheSummary() {
        for state: SessionState? in [nil, .notStarted, .starting, .idle, .working, .failed, .exited] {
            #expect(CardFace.of(state: state, awaitingAnswer: false, isFocused: false, isPinnedOpen: false) == .summary)
        }
    }
}

@Suite struct ShownLayoutTests {
    /// Start, an agent at its own size, and an If, side by side on one row 40 points apart, with an End far below.
    private func flow() -> (Flow, start: Card, agent: Card, check: Card, end: Card) {
        let start = Card.make(kind: .start, name: "Start", x: 0, y: 0)
        let agent = Card.make(kind: .agent, name: "Writer", x: 280, y: 0)
        let check = Card.make(kind: .ifElse, name: "Short?", x: 280 + agent.width + 40, y: 0)
        let end = Card.make(kind: .end, name: "Done", x: 600, y: 900)
        return (Flow(name: "F", cards: [start, agent, check, end]), start, agent, check, end)
    }

    private func x(_ layout: ShownLayout, _ card: Card) -> Double { Double(layout.frames[card.id]!.minX) }

    @Test func anAgentOnItsSummaryIsCompactAndWhatFollowsClosesUp() {
        let (f, start, agent, check, end) = flow()
        let layout = ShownLayout(flow: f, faces: [:])
        #expect(layout.frames[agent.id]?.size == ShownLayout.compactAgent)
        #expect(x(layout, check) == agent.x + Double(ShownLayout.compactAgent.width) + 40)
        #expect(layout.shifts[start.id] == nil && layout.shifts[agent.id] == nil)
        #expect(layout.shifts[end.id] == nil, "a card below the agent's rows stays put")
    }

    @Test func anAgentShowingItsTerminalIsDrawnAsTheFlowHasIt() {
        let (f, _, agent, check, _) = flow()
        let layout = ShownLayout(flow: f, faces: [agent.id: .terminal])
        #expect(layout.frames[agent.id] == CGRect(x: agent.x, y: 0, width: agent.width, height: agent.height))
        #expect(layout.shifts.isEmpty)
        #expect(x(layout, check) == check.x)
    }

    @Test func anOpenCardShrinksToItsSettings() {
        // An agent showing its terminal is wider than its settings; while they are open it is drawn at their size.
        let (f, _, agent, check, _) = flow()
        let layout = ShownLayout(flow: f, faces: [agent.id: .terminal], open: agent.id, panelSize: CGSize(width: 320, height: 200))
        #expect(layout.frames[agent.id]?.size == CGSize(width: 320, height: 200))
        #expect(x(layout, check) < check.x)
    }

    @Test func anOpenCardGrowsToFitItsSettingsAndMovesWhatFollows() {
        let (f, _, agent, check, _) = flow()
        let layout = ShownLayout(flow: f, faces: [:], open: agent.id, panelSize: CGSize(width: 420, height: 360))
        #expect(layout.frames[agent.id]?.size == CGSize(width: 420, height: 360))
        #expect(x(layout, check) == agent.x + 420 + 40)
    }

    @Test func aCardNeverComesToCoverOneItWasClearOf() {
        // Two cards 10 points apart stay 10 apart, not the usual gap.
        let a = Card.make(kind: .prompt, name: "A", x: 0, y: 0)
        let b = Card.make(kind: .prompt, name: "B", x: 250, y: 0)
        let layout = ShownLayout(flow: Flow(name: "F", cards: [a, b]), faces: [:])
        #expect(layout.shifts.isEmpty)
    }

    @Test func movesCarryOnDownTheRow() {
        let (f0, _, agent, check, _) = flow()
        var f = f0
        let after = Card.make(kind: .end, name: "After", x: check.x + check.width + 60, y: 0)
        f.cards.append(after)
        let layout = ShownLayout(flow: f, faces: [:])
        #expect(layout.shifts[after.id] == layout.shifts[check.id])
        #expect(layout.shifts[check.id] == Double(ShownLayout.compactAgent.width) - agent.width)
    }

    @Test func applyKeepsIdsLinksAndSettings() {
        var (f, _, agent, check, _) = flow()
        f.links = [Link(from: agent.id, to: check.id)]
        let shown = ShownLayout(flow: f, faces: [:]).apply(to: f)
        #expect(shown.cards.map(\.id) == f.cards.map(\.id))
        #expect(shown.links == f.links)
        #expect(shown.card(agent.id)?.width == Double(ShownLayout.compactAgent.width))
        #expect(shown.card(agent.id)?.instructions == agent.instructions)
    }

    // MARK: Putting a card where it is drawn

    @Test func aCardIsPutWhereItIsDrawnBesideACompactAgent() {
        let agent = Card.make(kind: .agent, name: "A", x: 100, y: 100)
        let new = Card.make(kind: .end, name: "New", x: 0, y: 0)
        let flow = Flow(name: "F", cards: [agent])
        let layout = ShownLayout(flow: flow, faces: [:])
        for (x, y) in [(350.0, 120.0), (600, 120), (2000, 120), (350, 900), (20, 120)] {
            let go = layout.travel(of: [new], lead: new.id, drawnAt: CGPoint(x: x, y: y), in: flow)
            var placed = new
            placed.x += go.width
            placed.y += go.height
            let drawn = ShownLayout(flow: Flow(name: "F", cards: [agent, placed]), faces: [:]).frames[new.id]
            #expect(drawn?.origin == CGPoint(x: x, y: y), "asked for \(x), \(y)")
        }
    }

    @Test func aCardDraggedOffAnAgentsRowsStaysUnderThePointer() {
        let agent = Card.make(kind: .agent, name: "A", x: 100, y: 100)
        let card = Card.make(kind: .end, name: "B", x: 100 + agent.width + 60, y: 100)
        var flow = Flow(name: "F", cards: [agent, card])
        var layout = ShownLayout(flow: flow, faces: [:])
        let drawnX = layout.frames[card.id]!.minX
        #expect(Double(drawnX) != card.x)
        for y in stride(from: 100.0, through: 900, by: 50) {
            let go = layout.travel(of: [card], lead: card.id, drawnAt: CGPoint(x: drawnX, y: y), in: flow)
            flow.cards[1].x = card.x + go.width
            flow.cards[1].y = card.y + go.height
            layout = ShownLayout(flow: flow, faces: [:])
            #expect(layout.frames[card.id]?.origin == CGPoint(x: drawnX, y: y))
        }
    }

    @Test func cardsDraggedTogetherKeepTheirPlacesBesideTheOneHeld() {
        let agent = Card.make(kind: .agent, name: "A", x: 100, y: 100)
        let held = Card.make(kind: .end, name: "B", x: 700, y: 100), other = Card.make(kind: .end, name: "C", x: 700, y: 900)
        let flow = Flow(name: "F", cards: [agent, held, other])
        let layout = ShownLayout(flow: flow, faces: [:])
        let at = CGPoint(x: layout.frames[held.id]!.minX + 30, y: 120)
        #expect(layout.travel(of: [held, other], lead: held.id, drawnAt: at, in: flow) == CGSize(width: 30, height: 20))
    }

    @Test func aPlaceNothingCanBeDrawnAtGivesTheNearest() {
        // Beside settings wider than the card they opened in, a card is kept clear of them.
        let start = Card.make(kind: .start, name: "S", x: 100, y: 100)
        let card = Card.make(kind: .end, name: "E", x: 900, y: 100)
        let flow = Flow(name: "F", cards: [start, card])
        let layout = ShownLayout(flow: flow, faces: [:], open: start.id, panelSize: CGSize(width: 600, height: 400))
        let go = layout.travel(of: [card], lead: card.id, drawnAt: CGPoint(x: 400, y: 100), in: flow)
        #expect(go.width.isFinite && abs(go.width) < 2000 && go.height == 0)
    }
}

@Suite struct SlowStartWatchTests {
    @Test func aSessionStartingForTwentySecondsIsSlowAndOneThatIsReadyIsNot() {
        var watch = SlowStartWatch()
        let t0 = Date(timeIntervalSince1970: 1000)
        var seen = watch.note(["a": .starting, "b": .idle], at: t0)
        #expect(seen.slow.isEmpty)
        #expect(seen.next == t0.addingTimeInterval(CardFace.slowToStartAfter))
        seen = watch.note(["a": .starting, "b": .starting], at: t0.addingTimeInterval(10))
        #expect(seen.slow.isEmpty)
        #expect(seen.next == t0.addingTimeInterval(CardFace.slowToStartAfter))
        seen = watch.note(["a": .starting, "b": .starting], at: t0.addingTimeInterval(20))
        #expect(seen.slow == ["a"])
        #expect(seen.next == t0.addingTimeInterval(30))
        // Ready, then starting again: the clock starts over.
        seen = watch.note(["a": .idle, "b": .starting], at: t0.addingTimeInterval(31))
        #expect(seen.slow == ["b"])
        #expect(seen.next == nil)
        seen = watch.note(["a": .starting, "b": .working], at: t0.addingTimeInterval(32))
        #expect(seen.slow.isEmpty)
        #expect(seen.next == t0.addingTimeInterval(52))
    }
}
