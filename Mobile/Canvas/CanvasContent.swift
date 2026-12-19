import QueenBeeCore
import UIKit

/// What a card view needs to know beyond its own card. The Mac's `CardContext` in `App/Canvas/CardView.swift`,
/// less what only the Mac knows: which card has the keyboard, whether a session is behind its settings, and
/// whether a schedule has been turned on.
nonisolated struct CardContext: Equatable {
    var isSelected = false
    /// The card is where the run is right now: an agent at work or waiting on a hand-off.
    var isLive = false
    var linkedInputs = false
    var linkedPorts: Set<String> = []
    var warning: String?
    var inputCount = 0
    var result: String?
    /// What the card's session cost in the run on show, like "$0.02". Nil when nothing was used.
    var cost: String?
    /// What a card holding a message is waiting on, in a few words.
    var waiting: String?
    var sessionState: SessionState = .notStarted
    /// A run is under way. Marks left by a run that has ended say where it went, not what is live.
    var isRunning = false
    var mark = RunMark()
    /// The buttons drawn on the card, when this device may answer for it. See `Abilities`.
    var buttons: [PressButton] = []
    /// The flow is being edited from here, so VoiceOver is given ways to move, link, copy and delete the card.
    var isEditing = false
    /// A link is being dragged over the card, and this is whether the card would take it.
    var linkDrop = LinkDrop.none
    /// An agent card's face: its summary, or its terminal.
    var face: CardFace = .summary
    /// The card's own size in the flow, which an agent's terminal keeps while the card is drawn compact.
    var ownSize: CGSize = .zero
    /// What the agent last passed on in the run on show, for its summary.
    var lastReply: String?
    /// The agent's session is still going by settings that have changed since it started, as the Mac says beside it.
    var needsRestart = false
    /// The terminal is open only because the person opened it, so Summary folds it back. While the agent waits on
    /// them, or has a browser to watch, it stays open.
    var canFold = false
    /// Why the terminal is open, said above it.
    var terminalReason: String?
    /// The run on show turned away before it got here, so the card steps back.
    var isUntaken = false
}

/// What decides each agent card's face on this device besides what the Mac sends.
nonisolated struct FaceInputs: Equatable {
    /// The cards whose terminal the person opened on the card.
    var pinned: Set<String> = []
    /// The agents whose sessions have been starting for a while.
    var slow: Set<String> = []
}

/// What a card under a link that is being dragged says about taking it. The Mac's `LinkDrop`.
nonisolated enum LinkDrop: String, Sendable {
    case none, accepts, refuses
}

/// The card a link being dragged is over.
nonisolated struct LinkDropTarget: Equatable, Sendable {
    var cardID: String
    var accepts: Bool
}

/// How one link is drawn.
nonisolated struct LinkLook: Equatable {
    var points: [CGPoint]
    var isSelected = false
    /// A message is travelling it now.
    var isLive = false
    /// How many times it has fired in the run on show.
    var count = 0
    /// Which cards it joins, for VoiceOver, which can't see the line.
    var spoken = ""
    /// The run on show didn't go this way, so the link steps back.
    var isUntaken = false
}

/// How one group is drawn.
nonisolated struct GroupLook: Equatable {
    enum Tone { case plain, live, fail }

    var group: CardGroup
    var tone = Tone.plain
    var isSelected = false
    var detail = ""
    /// The flow is being edited from here.
    var isEditing = false
}

/// Everything the canvas draws for one flow, worked out from what the Mac sent. Comparing two of these is
/// how the canvas knows which views to touch.
nonisolated struct CanvasContent: Equatable {
    var flowID = ""
    var cards: [Card] = []
    var contexts: [String: CardContext] = [:]
    /// Links in the flow's order. One with no route isn't drawn: both its ends are inside the same folded group.
    var links: [(id: String, look: LinkLook)] = []
    var groups: [GroupLook] = []
    /// Cards folded away inside a group.
    var folded: Set<String> = []
    var isEditing = false
    /// Where each card is drawn, which `cards` already has: agents on their summary compact, and the cards beside
    /// them closed up or moved along. Edits are made where the card sits in the flow, by `layout.travel`.
    var layout = ShownLayout(flow: Flow(name: ""), faces: [:])

    static func == (a: CanvasContent, b: CanvasContent) -> Bool {
        a.flowID == b.flowID && a.isEditing == b.isEditing && a.cards == b.cards && a.contexts == b.contexts && a.groups == b.groups && a.folded == b.folded
            && a.links.elementsEqual(b.links) { $0.id == $1.id && $0.look == $1.look }
    }

    /// The face each agent card shows here.
    static func faces(in snapshot: RemoteFlowSnapshot, _ inputs: FaceInputs) -> [String: CardFace] {
        let run = snapshot.run
        var faces: [String: CardFace] = [:]
        for card in snapshot.flow.cards where card.kind == .agent {
            faces[card.id] = CardFace.of(state: run.sessions[card.id], awaitingAnswer: run.awaitingAnswer.contains(card.id),
                                         isFocused: false, isPinnedOpen: inputs.pinned.contains(card.id),
                                         isSlowToStart: inputs.slow.contains(card.id), hasBrowser: card.browser == true)
        }
        return faces
    }

    /// This mirrors `sync()` and `syncGroups()` in the Mac's `App/Canvas/CanvasView.swift`, reading the
    /// Mac's snapshot where the Mac reads its own controller.
    /// - Parameter siblings: the other flows in the same project, for the name of the flow a Flow card runs.
    /// - Parameter viewed: an earlier run to show in place of the latest.
    /// - Parameter buttons: the buttons each card offers, by card id.
    /// - Parameter drop: the card a link being dragged is over.
    init(_ snapshot: RemoteFlowSnapshot, siblings: [RemoteFlowSummary], selection: CanvasModel.Selection, viewed: RunRecord?,
         buttons: [String: [PressButton]] = [:], isEditing: Bool = false, drop: LinkDropTarget? = nil, faces faceInputs: FaceInputs = FaceInputs()) {
        let run = snapshot.run
        // Each agent shows its summary, or its terminal while it needs the person, has a browser, or was opened.
        // Typing happens in the full-screen terminal here, which covers the canvas, so no card opens for it.
        let own = snapshot.flow
        let faces = Self.faces(in: snapshot, faceInputs)
        layout = ShownLayout(flow: own, faces: faces)
        // Everything below is placed where the card is drawn.
        let flow = layout.apply(to: own)
        // An earlier run is over: it has marks, counts and results, and nothing in it is live or waiting.
        let marks = viewed?.marks ?? run.marks
        let passes = viewed?.linkPasses ?? run.linkPasses
        let results = viewed?.results ?? run.results
        let isRunning = viewed == nil && run.isRunning
        let holds = viewed == nil ? run.holds : []
        let live = viewed == nil ? Set(run.liveLinkIDs) : []
        // The Mac sends what each session has used in all. What one run used is known once the run is kept.
        let spent = isRunning ? nil : (viewed ?? snapshot.runs.last)?.usage
        let warnings = QueenBeeCore.warnings(for: flow, among: siblings.map { (id: $0.id, name: $0.name) })
        // Where the run on show didn't go: the other side of each choice it made, and what only that side reaches.
        let untaken = QueenBeeCore.untaken(in: flow, marks: marks)
        let messages = viewed?.messages ?? snapshot.messages

        flowID = flow.id
        self.isEditing = isEditing
        cards = flow.cards
        for card in flow.cards {
            var context = CardContext()
            context.isSelected = selection.cardIDs.contains(card.id)
            context.isEditing = isEditing
            if let drop, drop.cardID == card.id { context.linkDrop = drop.accepts ? .accepts : .refuses }
            context.linkedInputs = flow.links.contains { $0.to == card.id }
            context.linkedPorts = Set(flow.links(from: card.id).map(\.port))
            context.warning = warnings[card.id]
            context.isUntaken = untaken.cards.contains(card.id)
            context.inputCount = Set(flow.links(into: card.id).map(\.from)).count
            context.result = results[card.id]
            if flow.isSubflow == true, context.result == nil {
                // In a sub-flow the Start and End are its way in and its way out.
                if card.kind == .start, (card.command ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    context.result = "Gets the Flow card's message"
                } else if card.kind == .end, (card.saveTo ?? "").isEmpty {
                    context.result = "Goes back to the Flow card"
                }
            }
            if card.kind == .flow, context.result == nil, let inner = Self.innerFlow(of: card, in: siblings, excluding: flow.id) {
                // The Mac's second line says how to open the flow, which is done in the list here.
                let cost = spent?[card.id].flatMap { $0.isZero ? nil : "\n\($0.price) in this run" } ?? ""
                context.result = "Runs \(inner.name)\(cost)"
            }
            if let hold = holds.first(where: { $0.cardID == card.id }) {
                context.isLive = true
                context.waiting = hold.kind == .approval ? "Waiting for you to approve"
                    : hold.kind == .flow ? "Running \(hold.command)…"
                    : hold.kind == .delay ? hold.deadline.map { "Waiting until \(RunClock.moment($0))" } ?? "Waiting"
                    : hold.allowOnMac == true && hold.needsAllow ? "Allow its command on your Mac"
                    : hold.needsAllow ? "Waiting for you to let its command run" : "Running its command…"
            }
            context.mark = marks[card.id] ?? RunMark()
            context.isRunning = isRunning
            if card.kind == .agent {
                let state = run.sessions[card.id] ?? .notStarted
                context.sessionState = state
                context.isLive = state == .working || state == .needsYou || (isRunning && context.mark.arrivals > context.mark.passes)
                if viewed == nil, run.awaitingAnswer.contains(card.id) { context.waiting = "awaiting answer" }
                if let used = spent?[card.id], !used.isZero { context.cost = used.price }
                let face = faces[card.id] ?? .summary
                context.face = face
                if let mine = own.card(card.id) { context.ownSize = CGSize(width: mine.width, height: mine.height) }
                context.lastReply = latestReply(of: card.id, in: own, messages: messages)
                context.needsRestart = state != .notStarted && state != .exited && !(run.awaitingRestart[card.id] ?? []).isEmpty
                let asked = run.awaitingAnswer.contains(card.id)
                let waitsOnYou = state == .needsYou || asked || faceInputs.slow.contains(card.id) || card.browser == true
                context.canFold = face == .terminal && !waitsOnYou
                context.terminalReason = state == .needsYou ? "Waiting for your answer" : asked ? "Asked you a question"
                    : faceInputs.slow.contains(card.id) && state == .starting ? "Slow to start: it may be asking something" : nil
            }
            context.buttons = buttons[card.id] ?? []
            contexts[card.id] = context
        }

        for link in flow.links {
            guard let points = CanvasGeometry.route(of: link, in: flow) else { continue }
            let from = flow.card(link.from)?.name ?? "a card", to = flow.card(link.to)?.name ?? "a card"
            links.append((link.id, LinkLook(points: points, isSelected: selection == .link(link.id),
                                            isLive: live.contains(link.id), count: passes[link.id] ?? 0,
                                            spoken: "Link from \(from) to \(to)", isUntaken: untaken.links.contains(link.id))))
        }

        // The Mac's `cardsNeedingYou`.
        let held = Set(holds.filter { $0.kind == .approval || $0.needsAllow }.map(\.cardID))
        let waiting = Set(flow.cards.filter { ($0.kind == .agent && run.sessions[$0.id] == .needsYou && viewed == nil) || held.contains($0.id) }.map(\.id))
        for group in flow.groups ?? [] where flow.cards.contains(where: { group.cardIDs.contains($0.id) }) {
            if group.isFolded { folded.formUnion(group.cardIDs) }
            let members = flow.cards.filter { group.cardIDs.contains($0.id) }
            let failed = members.contains { marks[$0.id]?.failed == true }
            let live = members.contains { card in
                waiting.contains(card.id) || holds.contains { $0.cardID == card.id }
                    || (viewed == nil && card.kind == .agent && [.working, .needsYou].contains(run.sessions[card.id] ?? .notStarted))
            }
            let needs = members.filter { waiting.contains($0.id) }.count
            let detail = needs > 0 ? "\(needs) need\(needs == 1 ? "s" : "") you" : live ? "working" : "\(members.count) cards"
            groups.append(GroupLook(group: group, tone: failed ? .fail : live ? .live : .plain,
                                    isSelected: selection == .group(group.id), detail: detail, isEditing: isEditing))
        }
    }

    init() {}

    /// The flow a Flow card runs: found by id, or by name when the orchestrator set it. The Mac's
    /// `Nesting.resolve`, over the list of flows the device has.
    static func innerFlow(of card: Card, in siblings: [RemoteFlowSummary], excluding own: String) -> RemoteFlowSummary? {
        let id = Nesting.resolve(card.flowRef, among: siblings.map { (id: $0.id, name: $0.name) }, excluding: own)
        return siblings.first { $0.id == id }
    }
}
