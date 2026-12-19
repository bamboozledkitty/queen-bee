import CoreGraphics
import Foundation
import Testing
@testable import QueenBeeCore

@Suite struct LayoutTweenTests {
    private let small = CGRect(x: 0, y: 0, width: 100, height: 50)
    private let big = CGRect(x: 0, y: 0, width: 300, height: 250)

    @Test func startsWhereItWasAndEndsWhereItGoes() {
        let tween = LayoutTween(from: ["a": small], to: ["a": big], start: 10, duration: 0.25)
        #expect(tween.frames(at: 10)["a"] == small)
        #expect(tween.frames(at: 10.25)["a"] == big)
        #expect(tween.frames(at: 99)["a"] == big)
        #expect(!tween.isDone(at: 10.1))
        #expect(tween.isDone(at: 10.25))
    }

    @Test func movesMoreAtTheStartThanTheEnd() {
        #expect(LayoutTween.eased(0.5) > 0.5)
        #expect(LayoutTween.eased(0) == 0 && LayoutTween.eased(1) == 1)
        let tween = LayoutTween(from: ["a": small], to: ["a": big], start: 0, duration: 1)
        let half = tween.frames(at: 0.5)["a"]!
        #expect(half.width > 200 && half.width < 300)
    }

    @Test func aCardNewToTheLayoutIsAlreadyInPlace() {
        let tween = LayoutTween(from: [:], to: ["new": big], start: 0, duration: 1)
        #expect(tween.frames(at: 0)["new"] == big)
    }

    @Test func onlyAChangeToTheDrawingMoves() {
        let own = ["a": big]
        // An agent folding: the flow is as it was, the drawing changed.
        #expect(LayoutTween.animates(ownBefore: own, ownNow: own, drawnBefore: ["a": big], drawnNow: ["a": small]))
        // A card dragged or resized: the flow changed, so it goes at once.
        #expect(!LayoutTween.animates(ownBefore: own, ownNow: ["a": small], drawnBefore: ["a": big], drawnNow: ["a": small]))
        // Nothing drawn yet, or nothing moved.
        #expect(!LayoutTween.animates(ownBefore: own, ownNow: own, drawnBefore: [:], drawnNow: ["a": small]))
        #expect(!LayoutTween.animates(ownBefore: own, ownNow: own, drawnBefore: ["a": big], drawnNow: ["a": big]))
    }

    @Test func placeMovesCardsAndKeepsTheRest() {
        var card = Card.make(kind: .agent, name: "W", x: 5, y: 6)
        card.instructions = "hi"
        let flow = Flow(name: "F", cards: [card])
        let placed = LayoutTween.place(flow, at: [card.id: big])
        #expect(placed.card(card.id)?.width == 300 && placed.card(card.id)?.x == 0)
        #expect(placed.card(card.id)?.instructions == "hi")
    }
}
