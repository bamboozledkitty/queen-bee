import Foundation

/// Claude Code's own record of the folders a person trusts, kept in `.claude.json` in their home folder. Claude
/// Code asks about a folder in every terminal opened there until one answer is saved, so a flow's agents, which
/// start together, would each ask. Queen Bee asks once instead and puts the answer here before they start.
///
/// The file holds much more than trust, and every running session saves to it. So only the one entry is changed,
/// every other byte is left as it was, the change is made under the lock Claude Code takes for its own saves, and
/// anything unexpected leaves the file alone: the terminals then ask, as they do without this.
public enum ClaudeTrust {
    static let flag = "hasTrustDialogAccepted"

    /// Why the answer couldn't be saved.
    public enum Problem: Error, Equatable {
        /// There is no file yet, it is a link to one elsewhere, or it isn't the JSON expected.
        case unusableFile
        /// Claude Code was saving to it the whole time.
        case busy
        /// It changed while the answer was being written.
        case changed
    }

    /// Whether an answer for `folder` may be saved at all. Never for the home folder, which Claude Code doesn't go by,
    /// nor for a folder around it: a repository's own settings can name any folder as its main one, and an answer
    /// about one project must not come to cover everything on the Mac.
    public static func canCover(_ folder: String, home: String) -> Bool {
        folder.count > 1 && folder != home && !home.hasPrefix(folder + "/")
    }

    /// The settings file's contents when an answer could be added to it, or nil when `record` would refuse.
    public static func usableConfig(at file: URL) -> Data? {
        guard (try? FileManager.default.attributesOfItem(atPath: file.path))?[.type] as? FileAttributeType == .typeRegular,
              let config = try? Data(contentsOf: file), marking("/", in: config) != nil else { return nil }
        return config
    }

    /// Whether Claude Code would start in `folder` without asking. `folder` is the main folder of a repository, or
    /// for a project that isn't in one, the folder itself, as a full path with no links in it.
    ///
    /// Outside a repository, trusting a folder covers the ones inside it, except that trusting the home folder
    /// covers nothing: Claude Code never goes by that. A repository inside a trusted folder is asked about.
    public static func isTrusted(_ folder: String, isRepository: Bool, home: String, config: Data) -> Bool {
        guard let file = (try? JSONSerialization.jsonObject(with: config)) as? [String: Any],
              let projects = file["projects"] as? [String: Any] else { return false }
        func trusts(_ path: String) -> Bool { (projects[path] as? [String: Any])?[flag] as? Bool == true }
        if trusts(folder) { return folder != home }
        guard !isRepository else { return false }
        var path = (folder as NSString).deletingLastPathComponent
        while path.count > 1 {
            if path != home, trusts(path) { return true }
            path = (path as NSString).deletingLastPathComponent
        }
        return false
    }

    /// The file with `folder` marked as trusted and nothing else changed, or nil when it isn't laid out as expected.
    static func marking(_ folder: String, in config: Data) -> Data? {
        guard let before = (try? JSONSerialization.jsonObject(with: config)) as? [String: Any],
              let name = quoted(folder) else { return nil }
        var bytes = [UInt8](config)
        guard let top = bytes.firstIndex(of: UInt8(ascii: "{")) else { return nil }

        /// Puts a member in as the first of the object that opens at `brace`.
        func insert(_ member: String, at brace: Int) {
            let isEmpty = members(of: bytes, at: brace).isEmpty
            bytes.insert(contentsOf: Array((member + (isEmpty ? "" : ",")).utf8), at: brace + 1)
        }
        let entry = "\(name):{\"\(flag)\":true}"
        if let projects = members(of: bytes, at: top).last(where: { $0.key == "projects" })?.value {
            guard bytes[projects.lowerBound] == UInt8(ascii: "{") else { return nil }
            if let project = members(of: bytes, at: projects.lowerBound).last(where: { $0.key == folder })?.value {
                guard bytes[project.lowerBound] == UInt8(ascii: "{") else { return nil }
                if let old = members(of: bytes, at: project.lowerBound).last(where: { $0.key == flag })?.value {
                    bytes.replaceSubrange(old, with: Array("true".utf8))
                } else {
                    insert("\"\(flag)\":true", at: project.lowerBound)
                }
            } else {
                insert(entry, at: projects.lowerBound)
            }
        } else {
            insert("\"projects\":{\(entry)}", at: top)
        }

        // The result has to read back as the old file with that one answer in it, or it isn't used.
        var wanted = before
        var projects = before["projects"] as? [String: Any] ?? [:]
        var project = projects[folder] as? [String: Any] ?? [:]
        project[flag] = true
        projects[folder] = project
        wanted["projects"] = projects
        let after = Data(bytes)
        guard let read = (try? JSONSerialization.jsonObject(with: after)) as? NSDictionary,
              read.isEqual(to: wanted) else { return nil }
        return after
    }

    /// Saves that the person trusts `folder`. Waits its turn while Claude Code is saving, up to `patience`.
    public static func record(_ folder: String, in file: URL, patience: Duration = .seconds(5)) async throws {
        let files = FileManager.default
        // A link would be replaced by a plain file, so one is left alone.
        guard let attributes = try? files.attributesOfItem(atPath: file.path),
              attributes[.type] as? FileAttributeType == .typeRegular else { throw Problem.unusableFile }

        // Claude Code's lock is a folder beside the file: whoever makes it has it. One left by a crash is not
        // cleared here, since Claude Code clears its own.
        let lock = file.path + ".lock"
        let clock = ContinuousClock()
        let deadline = clock.now + patience
        while mkdir(lock, 0o700) != 0 {
            guard errno == EEXIST, clock.now < deadline else { throw Problem.busy }
            try await Task.sleep(for: .milliseconds(25))
        }
        defer { rmdir(lock) }

        guard let before = try? Data(contentsOf: file), let after = marking(folder, in: before) else { throw Problem.unusableFile }
        guard after != before else { return }
        let draft = file.path + ".queenbee-\(UUID().uuidString)"
        defer { unlink(draft) }
        // The file holds account details, so the draft is never readable by anyone else, even for a moment.
        let mode = attributes[.posixPermissions] as? NSNumber ?? 0o600
        guard files.createFile(atPath: draft, contents: nil, attributes: [.posixPermissions: mode]),
              let handle = FileHandle(forWritingAtPath: draft) else { throw Problem.unusableFile }
        do {
            defer { try? handle.close() }
            try handle.write(contentsOf: after)
            try handle.synchronize()
        }
        // Something that doesn't take the lock may have saved meanwhile: its change is worth more than this one.
        guard (try? Data(contentsOf: file)) == before else { throw Problem.changed }
        guard rename(draft, file.path) == 0 else { throw Problem.unusableFile }
    }

    // MARK: Finding a place in the file

    private static func quoted(_ text: String) -> String? {
        (try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes]))
            .map { String(decoding: $0, as: UTF8.self) }
    }

    /// The members of the object whose opening brace is at `start`, each with where its value sits. Only for text
    /// already known to be JSON.
    private static func members(of bytes: [UInt8], at start: Int) -> [(key: String, value: Range<Int>)] {
        var found: [(key: String, value: Range<Int>)] = []
        var i = start + 1
        func skipSpace() { while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 } }
        func skipString() {
            i += 1
            while i < bytes.count, bytes[i] != UInt8(ascii: "\"") { i += bytes[i] == UInt8(ascii: "\\") ? 2 : 1 }
            i += 1
        }
        func skipValue() {
            var depth = 0
            while i < bytes.count {
                switch bytes[i] {
                case UInt8(ascii: "\""): skipString()
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1; i += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    if depth == 0 { return }
                    depth -= 1; i += 1
                case UInt8(ascii: ",") where depth == 0: return
                case 0x20, 0x09, 0x0A, 0x0D: if depth == 0 { return }; i += 1
                default: i += 1
                }
                if depth == 0, let last = bytes[..<i].last, [UInt8(ascii: "\""), UInt8(ascii: "}"), UInt8(ascii: "]")].contains(last) { return }
            }
        }
        while i < bytes.count {
            skipSpace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { break }
            let name = i
            skipString()
            guard i <= bytes.count,
                  let key = (try? JSONSerialization.jsonObject(with: Data(bytes[name..<i]), options: .fragmentsAllowed)) as? String else { break }
            skipSpace()
            i += 1 // the colon
            skipSpace()
            let value = i
            skipValue()
            guard value < i, i <= bytes.count else { break }
            found.append((key, value..<i))
            skipSpace()
            guard i < bytes.count, bytes[i] == UInt8(ascii: ",") else { break }
            i += 1
        }
        return found
    }
}
