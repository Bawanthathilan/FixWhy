import Foundation

public enum CodexError: LocalizedError, Equatable {
    case notInstalled
    case stopped
    case signedOut
    case limitReached(resets: Date?)
    case timedOut
    case badAnswer
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled: "FixWhy can't find its Codex helper. Install FixWhy again."
        case .stopped: "The connection to ChatGPT stopped. Try again."
        case .signedOut: "Sign in with ChatGPT to continue."
        case .limitReached(let date?):
            "You've used your ChatGPT allowance. It resets on \(date.formatted(date: .abbreviated, time: .shortened))."
        case .limitReached: "You've used your ChatGPT allowance. Try again later."
        case .timedOut: "ChatGPT is taking too long. Try again."
        case .badAnswer: "ChatGPT sent an answer FixWhy couldn't read. Try again."
        case .failed(let message): message
        }
    }
}

public struct Account: Equatable, Sendable {
    public var email: String?
    public var plan: String
}

public struct Usage: Equatable, Sendable {
    public var usedPercent: Double
    public var resets: Date?
}

/// Talks to the bundled `codex app-server` over JSON lines. It handles ChatGPT sign-in and sends the rewrites.
@MainActor
public final class CodexClient {
    public var onLogin: ((_ error: String?) -> Void)?

    private typealias JSON = [String: Any]

    private struct Turn {
        var text = ""
        var onPartial: (String) -> Void
        var finish: CheckedContinuation<String, Error>?
        var outcome: Result<String, Error>?
    }

    private let executable: URL
    private let home: URL
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var nextID = 0
    private var pending: [Int: CheckedContinuation<JSON, Error>] = [:]
    private var turns: [String: Turn] = [:]
    private var starting: Task<Void, Error>?

    public init(executable: URL, home: URL) {
        self.executable = executable
        self.home = home
    }

    // MARK: Account

    public func account() async throws -> Account? {
        let result = try await call("account/read", ["refreshToken": false])
        guard let account = result["account"] as? JSON, account["type"] as? String == "chatgpt" else { return nil }
        return Account(email: account["email"] as? String, plan: account["planType"] as? String ?? "unknown")
    }

    /// Returns the page where the user signs in. `onLogin` is called when they finish.
    public func startLogin() async throws -> URL {
        let result = try await call("account/login/start", ["type": "chatgpt"])
        guard let link = result["authUrl"] as? String, let url = URL(string: link), url.scheme == "https" else {
            throw CodexError.badAnswer
        }
        return url
    }

    public func signOut() async throws {
        _ = try await call("account/logout", nil)
    }

    public func usage() async throws -> Usage? {
        let result = try await call("account/rateLimits/read", nil)
        guard let limits = result["rateLimits"] as? JSON, let window = limits["primary"] as? JSON,
              let used = window["usedPercent"] as? Double else { return nil }
        let resets = (window["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:))
        return Usage(usedPercent: used, resets: resets)
    }

    // MARK: Rewriting

    public func rewrite(
        _ text: String, prompt: Prompt, timeout: Duration = .seconds(60),
        onPartial: @escaping (String) -> Void = { _ in }
    ) async throws -> Rewrite {
        let started = try await call("thread/start", [
            "cwd": try workFolder().path,
            "ephemeral": true,
            "approvalPolicy": "never",
            "sandbox": "read-only",
            "environments": [Any](),
            "baseInstructions": prompt.instructions,
            "developerInstructions": "",
        ])
        guard let thread = (started["thread"] as? JSON)?["id"] as? String else { throw CodexError.badAnswer }
        turns[thread] = Turn(onPartial: onPartial)
        defer {
            turns[thread] = nil
            send(["id": newID(), "method": "thread/unsubscribe", "params": ["threadId": thread]])
        }

        let answer = try await call("turn/start", [
            "threadId": thread,
            "input": [["type": "text", "text": text, "text_elements": [Any]()] as JSON],
            "outputSchema": Rewrite.schema,
        ])
        let turnID = (answer["turn"] as? JSON)?["id"] as? String ?? ""

        let timer = Task { [weak self] in
            try await Task.sleep(for: timeout)
            self?.interrupt(thread, turnID, with: CodexError.timedOut)
        }
        defer { timer.cancel() }

        let raw: String
        do {
            raw = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    if let outcome = turns[thread]?.outcome {
                        continuation.resume(with: outcome)
                    } else if Task.isCancelled {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        turns[thread]?.finish = continuation
                    }
                }
            } onCancel: {
                Task { @MainActor [weak self] in self?.interrupt(thread, turnID, with: CancellationError()) }
            }
        } catch CodexError.limitReached {
            throw CodexError.limitReached(resets: try? await usage()?.resets)
        }
        guard let result = try? JSONDecoder().decode(Rewrite.self, from: Data(raw.utf8)), !result.rewritten.isBlank else {
            throw CodexError.badAnswer
        }
        return result.grounded(in: text)
    }

    private func interrupt(_ thread: String, _ turn: String, with error: Error) {
        guard turns[thread] != nil else { return }
        send(["id": newID(), "method": "turn/interrupt", "params": ["threadId": thread, "turnId": turn]])
        finish(thread, .failure(error))
    }

    private func finish(_ thread: String, _ outcome: Result<String, Error>) {
        guard turns[thread]?.outcome == nil else { return }
        turns[thread]?.outcome = outcome
        turns[thread]?.finish?.resume(with: outcome)
        turns[thread]?.finish = nil
    }

    // MARK: Process

    /// Everything FixWhy doesn't need. Turning it off keeps the user's files out of reach and saves their allowance.
    private static let disabledFeatures = [
        "shell_tool", "unified_exec", "apps", "plugins", "multi_agent", "image_generation", "browser_use",
        "computer_use", "goals", "in_app_browser", "view_image", "tool_suggest", "sleep_tool", "hooks",
        "model_catalog_in_context", "code_mode_host",
    ]

    private static var arguments: [String] {
        let settings = disabledFeatures.map { "features.\($0)=false" } + [
            "web_search=\"disabled\"", "project_doc_max_bytes=0", "analytics.enabled=false",
            "skills.include_instructions=false", "include_environment_context=false",
            "include_permissions_instructions=false", "include_apps_instructions=false",
            "include_collaboration_mode_instructions=false",
        ]
        return ["app-server"] + settings.flatMap { ["-c", $0] }
    }

    private func workFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "FixWhyEmpty")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    public func start() async throws {
        if let starting { return try await starting.value }
        let task = Task { try await launch() }
        starting = task
        do { try await task.value } catch {
            stop()
            throw error
        }
    }

    public func stop() {
        let old = process
        reset()
        old?.terminate()
    }

    private func launch() async throws {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw CodexError.notInstalled }
        try FileManager.default.createDirectory(
            at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        let process = Process(), stdin = Pipe(), stdout = Pipe()
        process.executableURL = executable
        process.arguments = Self.arguments
        process.currentDirectoryURL = try workFolder()
        // An API key in the environment must never replace the user's ChatGPT plan.
        var environment = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("OPENAI_") && !$0.key.hasPrefix("CODEX_")
        }
        environment["CODEX_HOME"] = home.path
        process.environment = environment
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        // Without this, writing to a helper that has quit would crash FixWhy.
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self, self.process === process else { return }
                    if data.isEmpty { self.reset() } else { self.receive(data) }
                }
            }
        }
        try process.run()
        self.process = process
        input = stdin.fileHandleForWriting

        _ = try await request("initialize", [
            "clientInfo": ["name": "fixwhy", "title": "FixWhy", "version": "0.1.0"],
            "capabilities": ["experimentalApi": true, "requestAttestation": false],
        ])
        send(["method": "initialized"])
    }

    private func reset() {
        process = nil
        input = nil
        starting = nil
        buffer.removeAll()
        let waiting = pending.values
        pending.removeAll()
        waiting.forEach { $0.resume(throwing: CodexError.stopped) }
        turns.keys.forEach { finish($0, .failure(CodexError.stopped)) }
    }

    // MARK: Messages

    private func call(_ method: String, _ params: JSON?) async throws -> JSON {
        try await start()
        return try await request(method, params)
    }

    private func request(_ method: String, _ params: JSON?) async throws -> JSON {
        let id = newID()
        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            var message: JSON = ["id": id, "method": method]
            message["params"] = params
            if !send(message) { pending.removeValue(forKey: id)?.resume(throwing: CodexError.stopped) }
        }
    }

    private func newID() -> Int {
        nextID += 1
        return nextID
    }

    @discardableResult
    private func send(_ message: JSON) -> Bool {
        guard let input, var data = try? JSONSerialization.data(withJSONObject: message) else { return false }
        data.append(0x0A)
        return (try? input.write(contentsOf: data)) != nil
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            buffer = Data(buffer[buffer.index(after: end)...])
            if let message = try? JSONSerialization.jsonObject(with: line) as? JSON { handle(message) }
        }
    }

    private func handle(_ message: JSON) {
        guard let method = message["method"] as? String else {
            guard let id = message["id"] as? Int, let waiting = pending.removeValue(forKey: id) else { return }
            if let error = message["error"] as? JSON {
                waiting.resume(throwing: CodexError.failed(error["message"] as? String ?? "Something went wrong."))
            } else {
                waiting.resume(returning: message["result"] as? JSON ?? [:])
            }
            return
        }
        if let id = message["id"] {
            // Codex is asking to run something. FixWhy only rewrites text, so the answer is always no.
            send(["id": id, "error": ["code": -32601, "message": "FixWhy does not allow this."]])
            return
        }

        let params = message["params"] as? JSON ?? [:]
        let thread = params["threadId"] as? String ?? ""
        switch method {
        case "item/agentMessage/delta":
            guard turns[thread] != nil else { return }
            turns[thread]?.text += params["delta"] as? String ?? ""
            if let turn = turns[thread], let text = partialRewritten(in: turn.text) { turn.onPartial(text) }
        case "item/completed":
            // The finished message is the source of truth. Deltas are only a preview.
            if let item = params["item"] as? JSON, item["type"] as? String == "agentMessage",
               let text = item["text"] as? String {
                turns[thread]?.text = text
            }
        case "turn/completed":
            let turn = params["turn"] as? JSON ?? [:]
            if turn["status"] as? String == "completed" {
                finish(thread, .success(turns[thread]?.text ?? ""))
            } else {
                finish(thread, .failure(Self.error(from: turn["error"] as? JSON)))
            }
        case "account/login/completed":
            let success = params["success"] as? Bool ?? false
            onLogin?(success ? nil : params["error"] as? String ?? "Sign-in didn't finish. Try again.")
        default:
            break
        }
    }

    private static func error(from error: JSON?) -> CodexError {
        switch error?["codexErrorInfo"] as? String {
        case "usageLimitExceeded", "rateLimitExceeded": .limitReached(resets: nil)
        case "unauthorized": .signedOut
        case "serverOverloaded": .failed("ChatGPT is busy right now. Try again in a minute.")
        default: .failed(error?["message"] as? String ?? "Something went wrong. Try again.")
        }
    }
}
