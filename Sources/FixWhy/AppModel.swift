import AppKit
import FixWhyCore
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Screen: Equatable {
        case signIn, permission, compose, working, result(Rewrite), failed(String)
    }

    enum SettingsPage: Equatable { case prompt(UUID), general }

    @Published private(set) var screen: Screen = .compose
    @Published var settingsPage = SettingsPage.general
    @Published private(set) var original = ""
    @Published private(set) var preview = ""
    @Published private(set) var notice: String?
    @Published private(set) var account: Account?
    @Published private(set) var usage: Usage?
    @Published private(set) var waitingForSignIn = false
    @Published private(set) var accountError: String?
    @Published private(set) var blockedApp: String?
    @Published private(set) var shortcutTaken = false
    @Published var draft = ""
    @Published var prompts: [Prompt] { didSet { save(prompts, "prompts") } }
    @Published var activeID: UUID { didSet { defaults.set(activeID.uuidString, forKey: "activePrompt") } }
    @Published private(set) var shortcut: Shortcut

    var showPanel: () -> Void = {}
    var showSettings: () -> Void = {}
    var hidePanel: () -> Void = {}
    var canReplace: Bool { selection != nil }
    /// A new prompt has no text yet, so it can't be used.
    var usablePrompts: [Prompt] { prompts.filter { !$0.text.isBlank } }
    var activePrompt: Prompt { usablePrompts.first { $0.id == activeID } ?? usablePrompts.first ?? .casual }

    static let maximumLength = 5000

    private let codex: CodexClient
    private let defaults = UserDefaults.standard
    private lazy var hotKey = HotKey { [weak self] in self?.fixSelection() }
    private var selection: Selection?
    private var followingSteps = false
    private var job: Task<Void, Never>?
    /// Answers for the current text, by prompt. Switching tabs back and forth doesn't use more allowance.
    private var answers: [String: Rewrite] = [:]

    init() {
        let env = ProcessInfo.processInfo.environment
        let bundled = Bundle.main.bundleURL.appending(path: "Contents/Helpers/codex")
        let support = URL.applicationSupportDirectory.appending(path: "FixWhy/Codex")
        codex = CodexClient(
            executable: env["FIXWHY_CODEX"].map { URL(filePath: $0) } ?? bundled,
            home: env["FIXWHY_CODEX_HOME"].map { URL(filePath: $0) } ?? support)

        func load<T: Decodable>(_ key: String) -> T? {
            UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        let saved: [Prompt] = load("prompts") ?? []
        // Prompts saved before samples existed get the original's sample if they were never changed.
        prompts = saved.isEmpty ? [.casual] : saved.map { $0.id == Prompt.casual.id && $0.text == Prompt.casual.text && $0.name == Prompt.casual.name ? .casual : $0 }
        activeID = defaults.string(forKey: "activePrompt").flatMap(UUID.init) ?? Prompt.casual.id
        shortcut = load("shortcut") ?? .standard
        codex.onLogin = { [weak self] error in self?.finishSignIn(error) }
    }

    func start() {
        shortcutTaken = !hotKey.register(shortcut)
        Task {
            await refreshAccount()
            if account == nil { openSetup() }
        }
    }

    func quit() { codex.stop() }

    // MARK: Fixing text

    func fixSelection() {
        // Read this first, because showing the panel could change which app is in front.
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        job?.cancel()
        // An open panel holds the keyboard, so ⌘C would copy from FixWhy instead of the user's app.
        hidePanel()
        job = Task {
            do {
                try await Task.sleep(for: .milliseconds(60))
                let own = app.processIdentifier == ProcessInfo.processInfo.processIdentifier
                let text = own ? nil : try await SelectionReader.read(from: app)
                try Task.checkCancellation()
                selection = text.map { Selection(text: $0, app: app) }
                if account == nil { await refreshAccount() }
                guard account != nil else { return openSetup() }
                guard let text else {
                    show(.compose)
                    return
                }
                await fix(text)
            } catch is CancellationError {
            } catch SelectionError.notAllowed(let app) {
                blockedApp = app
                show(account == nil ? .signIn : .permission)
            } catch { show(.failed(error.localizedDescription)) }
        }
    }

    /// Text sent from the Services menu. The other app hands it over, so this needs no permission.
    func fixFromService(_ text: String) {
        let app = NSWorkspace.shared.frontmostApplication
        let own = app?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        selection = SelectionReader.isAllowed && !own ? app.map { Selection(text: text, app: $0) } : nil
        job?.cancel()
        job = Task {
            if account == nil { await refreshAccount() }
            guard account != nil else { return openSetup() }
            await fix(text)
        }
    }

    func fixDraft() {
        guard !draft.isBlank else { return }
        selection = nil
        run(draft)
    }

    func retry() {
        answers[activePrompt.text] = nil
        run(original)
    }

    func use(_ prompt: Prompt) {
        guard prompt.id != activePrompt.id else { return }
        activeID = prompt.id
        switch screen {
        case .result, .failed, .working: if !original.isEmpty { run(original) }
        default: break
        }
    }

    /// Stays open while ChatGPT is answering, and while the user follows steps in another app.
    func clickedOutside() {
        switch screen {
        case .working: break
        case .permission where followingSteps: break
        case .signIn where waitingForSignIn: break
        default: close()
        }
    }

    func close() {
        job?.cancel()
        hidePanel()
    }

    private func run(_ text: String) {
        job?.cancel()
        job = Task { await fix(text) }
    }

    private func fix(_ text: String) async {
        if text != original { answers = [:] }
        original = text
        preview = ""
        guard text.count <= Self.maximumLength else {
            return show(.failed("That's \(text.count) characters. Select up to \(Self.maximumLength) at a time."))
        }
        let prompt = activePrompt
        if let answer = answers[prompt.text] { return show(.result(answer)) }
        show(.working)
        do {
            let core = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let result = try await codex.rewrite(core, prompt: prompt) { [weak self] partial in
                self?.preview = partial
            }
            try Task.checkCancellation()
            answers[prompt.text] = result
            if text == draft { draft = "" }
            show(.result(result))
        } catch is CancellationError {
        } catch CodexError.signedOut {
            account = nil
            openSetup()
        } catch {
            if !Task.isCancelled { show(.failed(error.localizedDescription)) }
        }
    }

    func replace(with text: String) {
        guard let selection else { return }
        hidePanel()
        Task {
            do {
                try await SelectionReader.replace(selection, with: selection.text.replacingCore(with: text))
                self.selection = nil
            } catch {
                notice = error.localizedDescription
                showPanel()
            }
        }
    }

    func openPermissionSettings() {
        followingSteps = true
        SelectionReader.askForPermission()
    }

    private func show(_ next: Screen) {
        followingSteps = false
        notice = nil
        screen = next
        showPanel()
    }

    // MARK: Setup and account

    func openSetup() {
        if account == nil { show(.signIn) } else if !SelectionReader.isAllowed { show(.permission) } else { show(.compose) }
    }

    func signIn() {
        accountError = nil
        waitingForSignIn = true
        Task {
            do { NSWorkspace.shared.open(try await codex.startLogin()) } catch { finishSignIn(error.localizedDescription) }
        }
    }

    private func finishSignIn(_ error: String?) {
        waitingForSignIn = false
        accountError = error
        Task {
            await refreshAccount()
            if error == nil { openSetup() }
        }
    }

    func signOut() {
        Task {
            do {
                try await codex.signOut()
                accountError = nil
            } catch { accountError = error.localizedDescription }
            await refreshAccount()
        }
    }

    func refreshAccount() async {
        do {
            account = try await codex.account()
            usage = account == nil ? nil : try? await codex.usage()
        } catch { accountError = error.localizedDescription }
    }

    // MARK: Settings

    func pauseShortcut() { hotKey.unregister() }

    func setShortcut(_ new: Shortcut?) {
        if let new { shortcut = new }
        shortcutTaken = !hotKey.register(shortcut)
        save(shortcut, "shortcut")
    }

    func openPrompts() {
        settingsPage = .prompt(activePrompt.id)
        showSettings()
    }

    func addPrompt() {
        let prompt = prompts.first { $0.name.isBlank && $0.text.isBlank } ?? Prompt(name: "", text: "")
        if !prompts.contains(prompt) { prompts.append(prompt) }
        settingsPage = .prompt(prompt.id)
    }

    func update(_ id: UUID, _ change: (inout Prompt) -> Void) {
        guard let index = prompts.firstIndex(where: { $0.id == id }) else { return }
        change(&prompts[index])
    }

    func makeSample(for prompt: Prompt) async throws {
        let sample = try await codex.rewrite(Prompt.example, prompt: prompt).rewritten
        // Skip it if the prompt was edited while ChatGPT was answering.
        update(prompt.id) { if $0.text == prompt.text { $0.sample = sample } }
    }

    func deletePrompt(_ id: UUID) {
        guard prompts.count > 1 else { return }
        prompts.removeAll { $0.id == id }
        if activeID == id { activeID = activePrompt.id }
        if settingsPage == .prompt(id) { settingsPage = .prompt(prompts[0].id) }
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
