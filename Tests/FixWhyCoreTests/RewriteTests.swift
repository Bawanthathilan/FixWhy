import Foundation
import Testing
@testable import FixWhyCore

@Test func dropsExplanationsThatNeverHappened() {
    let answer = Rewrite(rewritten: "Yeah, I think so. It’s fine.", changes: [
        Change(before: "yes", after: "Yeah", why: "casual"),
        Change(before: "I believe", after: "I think", why: "invented"),
        Change(before: "its fine", after: "It's fine", why: "curly quotes still match"),
        Change(before: "so", after: "so", why: "nothing changed"),
    ])
    #expect(answer.grounded(in: "yes i think so. its fine").changes.map(\.why) == ["casual", "curly quotes still match"])
}

@Test func keepsSpacesAroundTheSelection() {
    #expect("  hi there\n".replacingCore(with: "Hey") == "  Hey\n")
    #expect("x".replacingCore(with: "Y") == "Y")
}

@Test func readsTextWhileItArrives() {
    #expect(partialRewritten(in: "{\"rew") == nil)
    #expect(partialRewritten(in: "{\"rewritten\":\"Hey the") == "Hey the")
    #expect(partialRewritten(in: "{\"rewritten\":\"a \\\"b\\\" c\",\"changes\":[") == "a \"b\" c")
    #expect(partialRewritten(in: "{\"rewritten\":\"it\\u20") == "it")
    #expect(partialRewritten(in: "{\"rewritten\":\"hi \\ud83d") == "hi ")
    #expect(partialRewritten(in: "{\"rewritten\":\"one\\") == "one")
}

private func marks(_ old: String, _ new: String, _ changes: [Change] = []) -> [String] {
    let pieces = markedPieces(original: old, rewrite: Rewrite(rewritten: new, changes: changes))
    #expect(pieces.map(\.text).joined() == new)
    return pieces.compactMap { piece in piece.fix.map { "\($0.old)>\(piece.text)" } }
}

@Test func marksWhatChanged() {
    #expect(marks("she dont like it", "she doesn't like it") == ["dont>doesn't"])
    #expect(marks("create ticket. if have create", "create a ticket. If so, create") == [">a", "if have>If so,"])
    #expect(marks("same text", "same text") == [])
    #expect(marks("one\n\ntwo", "One\n\ntwo") == ["one>One"])
    #expect(marks("", "Hi") == [">Hi"])
}

@Test func showsSmallChangesWithTheWordNextToThem() {
    #expect(marks("access now", "access now.") == ["now>now."])
    #expect(marks("go to the home", "go to home") == ["to the>to"])
    #expect(marks("the home is big", "home is big") == ["the home>home"])
    #expect(marks("i go now", "I go now.") == ["i>I", "now>now."])
    #expect(marks("i go nw", "I go now.") == ["i>I", "nw>now."])
    #expect(marks("wow", "wow!") == ["wow>wow!"])
}

@Test func matchesEachFixToItsExplanation() {
    let pieces = markedPieces(
        original: "is it have own space? i think its ok", rewrite: Rewrite(rewritten: "Does it have its own space? I think it’s OK", changes: [
            Change(before: "is it have own space?", after: "Does it have its own space?", why: "question"),
            Change(before: "own space", after: "its own space", why: "its"),
            Change(before: "its ok", after: "it's ok", why: "short form"),
        ]))
    #expect(pieces.compactMap(\.fix).map(\.why) == ["question", "its", nil, "short form"])
}

@MainActor @Test func reportsMissingHelper() async {
    let client = CodexClient(executable: URL(filePath: "/nope"), home: .temporaryDirectory.appending(path: "fixwhy-test"))
    await #expect(throws: CodexError.notInstalled) { try await client.account() }
}

/// Uses a real account: FIXWHY_LIVE_CODEX=/path/to/codex FIXWHY_LIVE_HOME=~/.codex swift test
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["FIXWHY_LIVE_CODEX"] != nil))
func rewritesWithRealAccount() async throws {
    let env = ProcessInfo.processInfo.environment
    let client = CodexClient(executable: URL(filePath: env["FIXWHY_LIVE_CODEX"]!), home: URL(filePath: env["FIXWHY_LIVE_HOME"]!))
    defer { client.stop() }
    #expect(try await client.account() != nil)
    var previews = 0
    let result = try await client.rewrite("she dont like it, we should changed it", prompt: .casual) { _ in previews += 1 }
    print(result)
    #expect(previews > 1)
    #expect(!result.changes.isEmpty)

    let cancelled = Task { try await client.rewrite("i am go to school yesterday", prompt: .casual) }
    try await Task.sleep(for: .milliseconds(700))
    cancelled.cancel()
    await #expect(throws: CancellationError.self) { try await cancelled.value }
    await #expect(throws: CodexError.timedOut) {
        try await client.rewrite("i am go to school yesterday", prompt: .casual, timeout: .milliseconds(50))
    }
    #expect(try await client.usage() != nil)
}

/// Needs FIXWHY_LIVE_CODEX, but no account.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["FIXWHY_LIVE_CODEX"] != nil))
func newUserCanStartSignIn() async throws {
    let home = URL.temporaryDirectory.appending(path: "fixwhy-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let codex = ProcessInfo.processInfo.environment["FIXWHY_LIVE_CODEX"]!
    let client = CodexClient(executable: URL(filePath: codex), home: home)
    defer { client.stop() }
    #expect(try await client.account() == nil)
    #expect(try await client.startLogin().host() == "auth.openai.com")
}
