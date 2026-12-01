import Foundation

/// What an agent card shows on the canvas: a summary of the agent, or its live terminal.
///
/// The summary is the usual face, so a flow reads at a glance. The terminal comes up when the agent is waiting
/// on the person, when they open it from the card, or while they are typing in it. It is always the agent's real
/// terminal: talking to an agent only ever happens there.
public enum CardFace: Equatable, Sendable {
    case summary, terminal

    /// - Parameters:
    ///   - state: the agent's session, or nil before it has one.
    ///   - awaitingAnswer: its turn ended on a question for the person.
    ///   - isFocused: the person's keyboard is in its terminal.
    ///   - isPinnedOpen: the person opened its terminal from the card.
    ///   - isSlowToStart: its session hasn't said it's ready for a while, which is often Claude Code asking whether
    ///     to trust the folder before any hook can say so.
    ///   - hasBrowser: the card has a web browser beside its terminal. A browser is there to be watched, so such a
    ///     card always shows its terminal and its page.
    public static func of(state: SessionState?, awaitingAnswer: Bool, isFocused: Bool, isPinnedOpen: Bool,
                          isSlowToStart: Bool = false, hasBrowser: Bool = false) -> CardFace {
        if state == .needsYou || awaitingAnswer || isFocused || isPinnedOpen || isSlowToStart || hasBrowser { return .terminal }
        return .summary
    }
}
