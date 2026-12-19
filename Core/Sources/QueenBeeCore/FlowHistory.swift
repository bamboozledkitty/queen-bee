import Foundation

/// Who made a change to a flow.
public enum Author: Codable, Equatable, Sendable {
    case person
    case orchestrator
    /// A paired iPhone or iPad, by the name the person gave it.
    case device(String)

    public var label: String {
        switch self {
        case .person: "You"
        case .orchestrator: "Orchestrator"
        case .device(let name): name
        }
    }
}

/// One saved version of a flow.
public struct FlowVersion: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let at: Date
    public let author: Author
    /// A few words on what changed since the version before, such as "Added Slack version".
    public let summary: String
    public let flow: Flow
}

/// The saved versions of one flow, kept as one file each in a folder of their own, outside the project.
///
/// Changes by the same author close together are one version, so dragging a card about or the orchestrator making
/// several edits in a row doesn't fill the list. What the app writes for itself, such as the session ids it keeps,
/// is not a change. Versions older than the keep time are pruned, and there are never more than `limit`.
public struct FlowHistory: Sendable {
    /// Changes by one author within this long of the last version join it.
    public static let joinWithin: TimeInterval = 120
    public static let keepFor: TimeInterval = 30 * 24 * 3600
    public static let limit = 200

    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// Every version, newest first, or only the newest `limit`. A file that can't be read is passed over.
    public func versions(limit: Int? = nil) -> [FlowVersion] { saved(limit: limit).map(\.version) }

    /// The same, each with the name of the file it was read from. A version's own time is kept to the second, so its
    /// file can't be named again from it.
    private func saved(limit: Int? = nil) -> [(name: String, version: FlowVersion)] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var found: [(name: String, version: FlowVersion)] = []
        for name in fileNames() {
            if let limit, found.count >= limit { break }
            if let version = try? decoder.decode(FlowVersion.self, from: Data(contentsOf: folder.appendingPathComponent(name))) {
                found.append((name, version))
            }
        }
        return found
    }

    /// The version files, newest first: each name starts with its time in milliseconds, padded to sort as text.
    private func fileNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
            .sorted(by: >)
    }

    /// Records `flow` as made by `author`. Nothing is written when it matches the newest version. It joins the
    /// newest version when that is by the same author and recent, and otherwise starts a new one.
    /// - Parameter alone: always start a new one, as going back to an earlier version does, so the one left behind stays.
    @discardableResult
    public func record(_ flow: Flow, by author: Author, at now: Date, alone: Bool = false) throws -> FlowVersion? {
        let files = saved(limit: 2), all = files.map(\.version)
        let newest = all.first
        if let newest, Self.comparable(newest.flow) == Self.comparable(flow) { return nil }
        // The first version is where the history starts from, so nothing joins it: the flow as it was before any
        // change stays to go back to.
        let joins = !alone && all.count > 1 && newest.map { $0.author == author && now.timeIntervalSince($0.at) < Self.joinWithin } ?? false
        let base = joins ? (all.count > 1 ? all[1].flow : nil) : newest?.flow
        let summary = base.map { FlowChanges.between($0, flow).describe(old: $0, new: flow) } ?? "First version"
        let version = FlowVersion(id: Flow.newID(), at: now, author: author, summary: summary, flow: flow)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(version).write(to: file(version), options: .atomic)
        if joins { try? FileManager.default.removeItem(at: folder.appendingPathComponent(files[0].name)) }
        for name in fileNames().dropFirst(Self.limit) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        return version
    }

    /// Removes versions made before `date`, keeping the newest whatever its age.
    public func prune(before date: Date) {
        for (name, version) in saved().dropFirst() where version.at < date {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// Removes every version, when the flow itself is deleted.
    public func removeAll() { try? FileManager.default.removeItem(at: folder) }

    private func file(_ version: FlowVersion) -> URL {
        let stamp = String(format: "%015lld", Int64(version.at.timeIntervalSince1970 * 1000))
        return folder.appendingPathComponent("\(stamp)-\(version.id).json")
    }

    /// The flow with what the app writes for itself taken out: the sessions behind the orchestrator and the agents.
    static func comparable(_ flow: Flow) -> Flow {
        var flow = flow
        flow.orchestratorSessionID = nil
        for i in flow.cards.indices { flow.cards[i].sessionID = nil }
        return flow
    }
}
