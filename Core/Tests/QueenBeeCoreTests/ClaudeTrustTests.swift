import Foundation
import Testing
@testable import QueenBeeCore

struct ClaudeTrustTests {
    private func marked(_ text: String, _ folder: String = "/p/a") -> String? {
        ClaudeTrust.marking(folder, in: Data(text.utf8)).map { String(decoding: $0, as: UTF8.self) }
    }
    private func trusted(_ folder: String, repository: Bool = false, _ text: String) -> Bool {
        ClaudeTrust.isTrusted(folder, isRepository: repository, home: "/h/me", config: Data(text.utf8))
    }
    private func scratchFile(_ text: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(".claude.json")
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return file
    }

    @Test func onlyTheOneEntryChanges() {
        // Numbers, spacing, order and escapes in the rest of the file stay exactly as they were.
        #expect(marked(#"{"n": 0.10, "projects": {"/p/b": {"x": [1, {"projects": {}}]}}, "z": "\u00e9 } \" {"}"#)
            == #"{"n": 0.10, "projects": {"/p/a":{"hasTrustDialogAccepted":true},"/p/b": {"x": [1, {"projects": {}}]}}, "z": "\u00e9 } \" {"}"#)
    }

    @Test func everyStateOfTheEntry() {
        #expect(marked("{}") == #"{"projects":{"/p/a":{"hasTrustDialogAccepted":true}}}"#)
        #expect(marked(#"{"a":1}"#) == #"{"projects":{"/p/a":{"hasTrustDialogAccepted":true}},"a":1}"#)
        #expect(marked(#"{"projects":{ }}"#) == #"{"projects":{"/p/a":{"hasTrustDialogAccepted":true} }}"#)
        #expect(marked(#"{"projects":{"/p/a":{}}}"#) == #"{"projects":{"/p/a":{"hasTrustDialogAccepted":true}}}"#)
        #expect(marked(#"{"projects":{"/p/a":{"k":2}}}"#) == #"{"projects":{"/p/a":{"hasTrustDialogAccepted":true,"k":2}}}"#)
        #expect(marked(#"{"projects":{"/p/a":{"hasTrustDialogAccepted": false , "k":2}}}"#)
            == #"{"projects":{"/p/a":{"hasTrustDialogAccepted": true , "k":2}}}"#)
        #expect(marked(#"{"projects":{"\/p\/a":{"hasTrustDialogAccepted":false}}}"#) == #"{"projects":{"\/p\/a":{"hasTrustDialogAccepted":true}}}"#)
        let already = #"{"projects":{"/p/a":{"hasTrustDialogAccepted":true}}}"#
        #expect(marked(already) == already)
    }

    @Test func aFolderNameIsWrittenSafely() throws {
        let folder = "/p/\"quoted\" \\ é, {x}"
        let after = try #require(marked(#"{"projects":{}}"#, folder))
        #expect(trusted(folder, after))
        #expect(marked(after, folder) == after)
    }

    @Test func anUnexpectedFileIsLeftAlone() {
        for text in ["", "[]", "{", #"{"projects":[]}"#, #"{"projects":{"/p/a":3}}"#, "null"] { #expect(marked(text) == nil) }
    }

    @Test func whatClaudeCodeTrusts() {
        let file = #"{"projects":{"/h/me":{"hasTrustDialogAccepted":true},"/h/me/p":{"hasTrustDialogAccepted":true},"/h/me/q":{"hasTrustDialogAccepted":false}}}"#
        #expect(trusted("/h/me/p", file))
        #expect(trusted("/h/me/p/inside", file))
        // A repository inside a trusted folder is asked about, and so is everything the home folder holds.
        #expect(!trusted("/h/me/p/inside", repository: true, file))
        #expect(trusted("/h/me/p", repository: true, file))
        #expect(!trusted("/h/me/q", file))
        #expect(!trusted("/h/me/other", file))
        #expect(!trusted("/h/me", file))
        #expect(!trusted("/h/me/pp", file))
        #expect(!trusted("/h/me/p", "not json"))
    }

    @Test func anAnswerNeverCoversTheHomeFolderOrWhatHoldsIt() {
        for folder in ["/", "/h", "/h/me", ""] { #expect(!ClaudeTrust.canCover(folder, home: "/h/me")) }
        for folder in ["/h/me/p", "/h/mel", "/opt/work"] { #expect(ClaudeTrust.canCover(folder, home: "/h/me")) }
    }

    @Test func aFileAnAnswerCantBeAddedToIsKnownBeforeAsking() throws {
        let file = try scratchFile(#"{"a":1}"#)
        #expect(ClaudeTrust.usableConfig(at: file) == Data(#"{"a":1}"#.utf8))
        #expect(ClaudeTrust.usableConfig(at: try scratchFile("not json")) == nil)
        // Half of a pair, which JavaScript writes for text cut in the middle of an emoji.
        #expect(ClaudeTrust.usableConfig(at: try scratchFile(#"{"a":"\ud83d"}"#)) == nil)
        let link = file.deletingLastPathComponent().appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        #expect(ClaudeTrust.usableConfig(at: link) == nil)
    }

    @Test func theAnswerIsSavedAndTheFileKeepsItsPermissions() async throws {
        let file = try scratchFile(#"{"keep":1}"#)
        try await ClaudeTrust.record("/p/a", in: file)
        #expect(trusted("/p/a", String(decoding: try Data(contentsOf: file), as: UTF8.self)))
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == [".claude.json"])
    }

    @Test func itWaitsForClaudeCodeAndThenGivesUp() async throws {
        let file = try scratchFile("{}")
        let lock = file.path + ".lock"
        try FileManager.default.createDirectory(atPath: lock, withIntermediateDirectories: false)
        await #expect(throws: ClaudeTrust.Problem.busy) { try await ClaudeTrust.record("/p/a", in: file, patience: .milliseconds(60)) }
        // Somebody else's lock is never taken away, and the file is as it was.
        #expect(FileManager.default.fileExists(atPath: lock))
        #expect(try Data(contentsOf: file) == Data("{}".utf8))

        let saving = Task { try await ClaudeTrust.record("/p/a", in: file) }
        try await Task.sleep(for: .milliseconds(60))
        try FileManager.default.removeItem(atPath: lock)
        try await saving.value
        #expect(trusted("/p/a", String(decoding: try Data(contentsOf: file), as: UTF8.self)))
    }

    @Test func aMissingFileOrALinkIsLeftAlone() async throws {
        let file = try scratchFile("{}")
        let folder = file.deletingLastPathComponent()
        let missing = folder.appendingPathComponent("none.json")
        await #expect(throws: ClaudeTrust.Problem.unusableFile) { try await ClaudeTrust.record("/p/a", in: missing) }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
        let link = folder.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        await #expect(throws: ClaudeTrust.Problem.unusableFile) { try await ClaudeTrust.record("/p/a", in: link) }
        #expect(try Data(contentsOf: file) == Data("{}".utf8))
    }

    @Test func answersSavedTogetherAllStay() async throws {
        let file = try scratchFile("{}")
        try await withThrowingTaskGroup(of: Void.self) { group in
            for n in 0..<20 { group.addTask { try await ClaudeTrust.record("/p/\(n)", in: file) } }
            try await group.waitForAll()
        }
        let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        for n in 0..<20 { #expect(trusted("/p/\(n)", text)) }
    }
}
