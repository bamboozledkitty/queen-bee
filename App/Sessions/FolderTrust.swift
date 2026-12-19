import AppKit
import QueenBeeCore

/// Asks once whether a project's folder is trusted, and saves the answer where Claude Code keeps it, so its agents
/// start without each asking in its own terminal. Only a click on this Mac says yes: a device, a link, `qb run`,
/// a flow file and the orchestrator have no way to.
///
/// Only the project's own folder is covered. An agent set to work in some other folder asks in its terminal, since
/// that folder's name comes from the flow file.
@MainActor
enum FolderTrust {
    /// Folders the person said yes to as they opened them, in the question about the flows there, which covers this too.
    private static var agreed: Set<String> = []

    static func noteAgreed(to root: URL) { agreed.insert(root.standardizedFileURL.path) }

    /// Off in a test copy, whose terminals ask as Claude Code has them, unless the test is about this question.
    private static var isOn: Bool {
        #if DEBUG
        if TestHarness.isEnabled { return ProcessInfo.processInfo.environment["QB_ASK_TRUST"] != nil }
        #endif
        return true
    }

    struct Outcome: Sendable {
        /// What went wrong, for the log.
        var problem: String?
        /// False when it should be looked into again the next time a flow opens.
        var isSettled = true
    }

    /// The folders being asked about now.
    private static var asking: Set<String> = []
    static func isAsking(about root: URL) -> Bool { asking.contains(root.standardizedFileURL.path) }

    /// Returns once the project's agents can start: at once when Claude Code already trusts the folder, and
    /// otherwise when the person has answered.
    static func settle(_ root: URL) async -> Outcome {
        guard isOn else { return Outcome() }
        // The sessions are given this same home folder, and it is where Claude Code looks.
        let home = real(ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())
        let file = URL(fileURLWithPath: home).appendingPathComponent(".claude.json")
        let repository = await Git.mainFolder(of: root)
        let folder = real(repository ?? root.path)
        guard ClaudeTrust.canCover(folder, home: home) else { return Outcome() }
        // With no file, Claude Code hasn't been set up yet.
        guard FileManager.default.fileExists(atPath: file.path) else { return Outcome(isSettled: false) }
        // An answer that couldn't be saved isn't asked for.
        guard let config = ClaudeTrust.usableConfig(at: file) else {
            return Outcome(problem: "Claude Code's settings file isn't one Queen Bee can add to, so each agent asks in its own terminal whether to trust \(root.lastPathComponent)")
        }
        guard !ClaudeTrust.isTrusted(folder, isRepository: repository != nil, home: home, config: config) else { return Outcome() }

        // That question named only the project's folder, so when the answer would cover a whole repository around it,
        // this one is asked too.
        let alreadyAgreed = agreed.remove(root.standardizedFileURL.path) != nil && folder == real(root.path)
        if !alreadyAgreed {
            guard let yes = await ask(root, folder: folder) else {
                return Outcome(problem: "Queen Bee had no window to ask in about trusting \(root.lastPathComponent), so each agent asks in its own terminal", isSettled: false)
            }
            guard yes else { return Outcome() }
        }
        do {
            try await ClaudeTrust.record(folder, in: file)
            return Outcome()
        } catch {
            return Outcome(problem: "Your answer about trusting \(root.lastPathComponent) couldn't be saved for Claude Code, so each agent asks in its own terminal", isSettled: false)
        }
    }

    /// The person's answer, or nil when there was no window to ask in.
    private static func ask(_ root: URL, folder: String) async -> Bool? {
        let path = root.standardizedFileURL.path
        asking.insert(path)
        defer { asking.remove(path) }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Trust the files in “\(root.lastPathComponent)”?"
        let wider = folder == real(root.path) ? "" : "\n\nThis folder is part of a repository, so your answer covers all of \((folder as NSString).abbreviatingWithTildeInPath)."
        alert.informativeText = "Claude Code needs to know before its agents work here. Files in a folder you trust can run commands on your Mac without asking, so only say yes if you know where this folder came from.\(wider)\n\nIf you choose Not Now, each agent asks in its own terminal."
        alert.addButton(withTitle: "Not Now")
        alert.addButton(withTitle: "Trust This Project")
        // Left as it is, macOS won't quit the app while the question is up.
        alert.window.preventsApplicationTerminationWhenModal = false
        // At launch the flow opens before its window does. The question always hangs from the window, so nothing else
        // in the app is held up by it; with no window to ask in, the terminals ask.
        for _ in 0..<100 {
            let windows = [NSApp.keyWindow, NSApp.mainWindow].compactMap(\.self) + NSApp.windows.filter(\.canBecomeMain)
            if let window = windows.first(where: { $0.isVisible && $0.attachedSheet == nil }) {
                return await alert.beginSheetModal(for: window) == .alertSecondButtonReturn
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    /// The full path with no links in it, which is how Claude Code names a folder.
    private static func real(_ path: String) -> String {
        guard let found = realpath(path, nil) else { return path }
        defer { free(found) }
        return String(cString: found)
    }
}
