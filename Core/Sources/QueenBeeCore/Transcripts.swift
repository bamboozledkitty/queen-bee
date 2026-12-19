import Foundation

/// Where Claude Code keeps a session's transcript, and what that means for starting the session again.
///
/// Claude Code saves each conversation as `~/.claude/projects/<folder>/<session id>.jsonl`, where `<folder>` is
/// the directory the session ran in with everything but letters and digits turned into "-". `--resume` only looks
/// in the folder of the directory it is started in, so a conversation begun in one folder can't be resumed from
/// another.
public enum Transcripts {
    /// Past this many characters Claude Code cuts the folder name short and adds a hash of the whole path.
    static let longestFolderName = 200

    /// The name Claude Code gives the transcripts folder of `directory`, before any cutting short.
    public static func folderName(for directory: String) -> String {
        // Counted as JavaScript counts: a character outside the Basic Multilingual Plane is two.
        String(directory.utf16.map { unit -> Character in
            switch unit {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A: Character(Unicode.Scalar(unit)!)
            default: "-"
            }
        })
    }

    /// The folder Claude Code uses for `directory`, or nil when the name is long enough to end in a hash this
    /// can't work out.
    public static func exactFolderName(for directory: String) -> String? {
        let full = folderName(for: directory)
        return full.count > longestFolderName ? nil : full
    }

    /// Every copy of session `id`'s transcript in the folders under `projects`, the latest first. A copy carried
    /// to another folder starts as the whole conversation and only grows, so the longest is the latest, and the
    /// later file breaks a tie. A file's date alone can't be trusted: other tools touch transcripts they don't change.
    public static func copies(of id: String, in projects: URL) -> [URL] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let found = folders.compactMap { folder -> (url: URL, size: Int, date: Date)? in
            let url = folder.appendingPathComponent("\(id).jsonl")
            guard let values = try? url.resourceValues(forKeys: keys), let size = values.fileSize else { return nil }
            return (url, size, values.contentModificationDate ?? .distantPast)
        }
        return found.sorted { ($0.size, $0.date) > ($1.size, $1.date) }.map(\.url)
    }

    /// Whether `name`, a folder under `~/.claude/projects`, is the one Claude Code uses for `directory`. A long
    /// path's folder ends in a hash this can't work out, so only the part before it is compared.
    public static func isFolder(_ name: String, for directory: String) -> Bool {
        let full = folderName(for: directory)
        guard full.count > longestFolderName else { return name == full }
        return name.hasPrefix(String(full.prefix(longestFolderName)) + "-")
    }

    /// How much of a directory's own name must come before the cut in a long folder name for the folder to be told
    /// apart by it. A rehearsal copy's name is an id, so this much of it is enough.
    static let enoughOfTheName = 16

    /// Deletes Claude Code's folders of transcripts for sessions that worked in `directory` or in a folder inside it,
    /// as for a rehearsal's copy once it is gone, and the transcripts of `sessions` wherever they are. `directory` is
    /// given with its links followed, as Claude Code names folders. A folder inside it is named with the directory's
    /// name, a "-" and more, so a folder whose own name merely starts the same way would go too: only use this for a
    /// directory with a name of its own, such as an id.
    ///
    /// A long path's folder is cut short and ends in a hash this can't work out, so it is matched on the part before
    /// the cut, as `isFolder` does, but only when enough of the directory's own name is in that part. Otherwise the
    /// part before the cut could be the parent's alone, which is shared with the person's own folders, and only the
    /// transcripts of `sessions` go.
    public static func removeFolder(for directory: String, sessions: [String] = [],
                                    projects: URL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")) {
        sessions.forEach { removeSession($0, projects: projects) }
        let full = folderName(for: directory)
        let matches: (String) -> Bool
        if full.count <= longestFolderName {
            matches = { $0 == full || $0.hasPrefix(full + "-") }
        } else {
            let parent = folderName(for: (directory as NSString).deletingLastPathComponent)
            // The parent's name, then the "-" that stood for the "/", then as much of this directory's own name as fits.
            guard longestFolderName - (parent.count + 1) >= enoughOfTheName else { return }
            let start = String(full.prefix(longestFolderName)) + "-"
            matches = { $0.hasPrefix(start) }
        }
        let folders = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where matches(folder.lastPathComponent) {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// Deletes session `id`'s transcript, `<id>.jsonl`, and the folder of files Claude Code keeps beside it, `<id>/`,
    /// from every folder under `projects`, and nothing else. For a session whose id this app made and that must leave
    /// no trace, as a stand-in in a rehearsal outside git, which works in the project's real folder.
    public static func removeSession(_ id: String,
                                     projects: URL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")) {
        // An id is a name, never a path.
        guard !id.isEmpty, !id.contains("/"), !id.hasPrefix(".") else { return }
        let folders = (try? FileManager.default.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? []
        for folder in folders {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id).jsonl"))
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(id, isDirectory: true))
        }
    }

    /// What the agent said in the last message of a transcript, given the file's lines or its tail. Nil when the
    /// latest thing in it is the person's, so the reply isn't there yet; empty when the message has no words in it.
    ///
    /// Claude Code reports a finished turn's reply as empty when the message ends in thinking that follows its words.
    /// Each part of a message is a line of its own here, and the lines share the message's id.
    public static func lastReply(in lines: Data) -> String? {
        var id: String?
        var parts: [String] = []
        for line in lines.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let entry = try? JSONValue.parse(Data(line)), entry["isSidechain"]?.boolValue != true else { continue }
            let message = entry["message"]
            switch entry["type"]?.stringValue {
            case "assistant":
                let this = message?["id"]?.stringValue ?? ""
                guard id == nil || id == this else { return parts.reversed().joined(separator: "\n\n") }
                id = this
                for part in (message?["content"]?.arrayValue ?? []).reversed() where part["type"]?.stringValue == "text" {
                    if let text = part["text"]?.stringValue, !text.isEmpty { parts.append(text) }
                }
            case "user":
                // What a tool came back with, or what the person or a hand-off said.
                return id == nil ? nil : parts.reversed().joined(separator: "\n\n")
            default:
                continue
            }
        }
        return id == nil ? nil : parts.reversed().joined(separator: "\n\n")
    }

    /// The same for session `id`, read from the end of its transcript.
    public static func lastReply(ofSession id: String,
                                 projects: URL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")) -> String? {
        guard let url = copies(of: id, in: projects).first, let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: size > 2_000_000 ? size - 2_000_000 : 0)
        return (try? file.readToEnd()).flatMap { lastReply(in: $0) }
    }

    /// How a session should be started, given where its transcript is.
    public enum Start: Equatable, Sendable {
        /// The transcript is in the folder the session starts in: carry on with it.
        case resume
        /// There is no transcript anywhere: start a new conversation under the same id.
        case fresh
        /// The transcript is in another folder, as after the project folder was moved or the card's folder was
        /// changed. It can't be resumed from there, so it is copied here first; if that fails, the session starts
        /// a new conversation under a new id, since its id is taken.
        case freshWithNewID
    }

    public static func start(inFolder: Bool, elsewhere: Bool) -> Start {
        inFolder ? .resume : elsewhere ? .freshWithNewID : .fresh
    }
}
