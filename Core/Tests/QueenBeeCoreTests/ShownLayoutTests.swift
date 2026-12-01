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
    }

    @Test func anythingElseShowsTheSummary() {
        for state: SessionState? in [nil, .notStarted, .starting, .idle, .working, .failed, .exited] {
            #expect(CardFace.of(state: state, awaitingAnswer: false, isFocused: false, isPinnedOpen: false) == .summary)
        }
    }
}

@Suite struct ShownLayoutTests {
    /// Start, then an agent, then an If, side by side on one row, with an End far below.
    private func flow() -> (Flow, start: Card, agent: Card, check: Card, end: Card) {
        let start = Card.make(kind: .start, name: "Start", x: 0, y: 0)
        let agent = Card.make(kind: .agent, name: "Writer", x: 300, y: 0)
        let check = Card.make(kind: .ifElse, name: "Short?", x: 600, y: 0)
        let end = Card.make(kind: .end, name: "Done", x: 600, y: 900)
        return (Flow(name: "F", cards: [start, agent, check, end]), start, agent, check, end)
    }

    @Test func anAgentOnItsSummaryIsCompact() {
        let (f, _, agent, _, _) = flow()
        let layout = ShownLayout(flow: f, faces: [:])
        #expect(layout.frames[agent.id]?.size == ShownLayout.compactAgent)
        #expect(layout.shifts.isEmpty)
    }

    @Test func anAgentShowingItsTerminalKeepsItsOwnSizeAndMovesWhatIsLevelWithIt() {
        let (f, start, agent, check, end) = flow()
        let layout = ShownLayout(flow: f, faces: [agent.id: .terminal])
        #expect(layout.frames[agent.id] == CGRect(x: 300, y: 0, width: agent.width, height: agent.height))
        // The If moves along until it sits the usual gap clear of the grown agent.
        #expect(layout.shifts[check.id] == agent.x + agent.width + ShownLayout.gap - check.x)
        #expect(layout.shifts[start.id] == nil)
        #expect(layout.shifts[end.id] == nil, "a card below the agent's rows stays put")
    }

    @Test func anOpenCardGrowsToFitItsSettings() {
        let (f, _, _, check, _) = flow()
        let layout = ShownLayout(flow: f, faces: [:], open: check.id, panelSize: CGSize(width: 420, height: 360))
        #expect(layout.frames[check.id]?.size == CGSize(width: 420, height: 360))
    }

    @Test func cardsThatAlreadySatCloseStayAsPlaced() {
        var a = Card.make(kind: .prompt, name: "A", x: 0, y: 0)
        a.width = 240
        let b = Card.make(kind: .prompt, name: "B", x: 250, y: 0)
        let layout = ShownLayout(flow: Flow(name: "F", cards: [a, b]), faces: [:])
        #expect(layout.shifts.isEmpty)
    }

    @Test func movesCarryOnDownTheRow() {
        let (f0, _, agent, check, _) = flow()
        var f = f0
        let after = Card.make(kind: .end, name: "After", x: 900, y: 0)
        f.cards.append(after)
        let layout = ShownLayout(flow: f, faces: [agent.id: .terminal])
        let checkFrame = layout.frames[check.id]!, afterFrame = layout.frames[after.id]!
        #expect(Double(afterFrame.minX) == Double(checkFrame.maxX) + ShownLayout.gap)
    }

    @Test func storedTakesTheMoveOff() {
        let (f, _, agent, check, _) = flow()
        let layout = ShownLayout(flow: f, faces: [agent.id: .terminal])
        let drawn = layout.frames[check.id]!
        let back = layout.stored(x: drawn.minX + 10, y: drawn.minY, of: check.id)
        #expect(back.x == check.x + 10)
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
}
