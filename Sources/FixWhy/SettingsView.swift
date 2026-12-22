import FixWhyCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Group {
                switch model.settingsPage {
                case .general: GeneralSettings(model: model)
                case .prompt(let id):
                    if let prompt = model.prompts.first(where: { $0.id == id }) {
                        PromptEditor(model: model, prompt: prompt).id(id)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.panel)
        }
        .font(.system(size: 14))
        .foregroundStyle(Theme.ink)
        .tint(Theme.action)
        .frame(width: 780, height: 580)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Your prompts").font(.system(size: 17, weight: .bold)).padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(model.prompts) { prompt in
                        row(prompt.label, .prompt(prompt.id), inUse: prompt.id == model.activePrompt.id)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            row("Account and shortcut", .general, inUse: false)
            Button { model.addPrompt() } label: { Text("Add a prompt").frame(maxWidth: .infinity) }
                .buttonStyle(.filled(.secondary))
                .padding(.top, 8)
        }
        .padding(.horizontal, 12)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .frame(width: 232)
        .background(Theme.tray)
    }

    private func row(_ title: String, _ page: AppModel.SettingsPage, inUse: Bool) -> some View {
        let isOn = model.settingsPage == page
        return Button { model.settingsPage = page } label: {
            HStack {
                Text(title).fontWeight(.semibold).lineLimit(1)
                Spacer()
                if inUse { Text("In use").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.action) }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(isOn ? Theme.selected : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct PromptEditor: View {
    @ObservedObject var model: AppModel
    var prompt: Prompt
    @ViewState private var confirming = false
    @ViewState private var testing = false
    @ViewState private var problem: String?
    @FocusState private var focus: Field?

    private enum Field { case label, text }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Label").fontWeight(.semibold)
                TextField("Label", text: binding(\.name), prompt: Text("Slack, Boss, Friends"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                    .focused($focus, equals: .label)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .field(focused: focus == .label)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("How should FixWhy write?").fontWeight(.semibold)
                TextEditor(text: binding(\.text))
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .focused($focus, equals: .text)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 10)
                    .frame(height: 140)
                    .field(focused: focus == .text)
                    .accessibilityLabel("How should FixWhy write?")
            }
            if prompt.text.isBlank { ideas } else { sample }
            Spacer(minLength: 0)
            actions
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 16)
        .onAppear { if prompt.name.isBlank { focus = .label } }
    }

    private var ideas: some View {
        HStack(spacing: 8) {
            Text("Start with").foregroundStyle(Theme.soft)
            ForEach(Prompt.ideas) { idea in
                Button(idea.name) {
                    model.update(prompt.id) {
                        if $0.name.isBlank { $0.name = idea.name }
                        $0.text = idea.text
                        $0.sample = idea.sample
                    }
                }
                .buttonStyle(.filled(.secondary))
            }
        }
    }

    private var sample: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("How it sounds").fontWeight(.semibold)
            if let sample = prompt.sample {
                Text(sample).font(.system(size: 17, weight: .medium)).lineSpacing(3).lineLimit(4).textSelection(.enabled)
                Text("You wrote: \(Prompt.example)").foregroundStyle(Theme.soft)
            } else {
                Text("See how this prompt rewrites “\(Prompt.example)”.").foregroundStyle(Theme.soft)
                Button(testing ? "Asking ChatGPT" : "Try it") { test() }
                    .buttonStyle(.filled(.secondary))
                    .disabled(testing || model.account == nil)
            }
            if let problem { Text(problem).foregroundStyle(Theme.old) }
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button("Delete") { confirming = true }
                .buttonStyle(.filled(.danger))
                .padding(.leading, -12)
                .disabled(model.prompts.count < 2)
                .confirmationDialog("Delete “\(prompt.label)”?", isPresented: $confirming) {
                    Button("Delete", role: .destructive) { model.deletePrompt(prompt.id) }
                } message: { Text("You can't undo this.") }
            if prompt.id == Prompt.casual.id, prompt.name != Prompt.casual.name || prompt.text != Prompt.casual.text {
                Button("Restore original") { model.update(prompt.id) { $0 = .casual } }.buttonStyle(.filled(.quiet))
            }
            Spacer()
            if prompt.id != model.activePrompt.id {
                Button("Use this prompt") { model.activeID = prompt.id }
                    .buttonStyle(.filled(.primary))
                    .disabled(prompt.text.isBlank)
            }
        }
    }

    private func test() {
        testing = true
        problem = nil
        Task {
            do { try await model.makeSample(for: prompt) } catch { problem = error.localizedDescription }
            testing = false
        }
    }

    private func binding(_ field: WritableKeyPath<Prompt, String>) -> Binding<String> {
        Binding(
            get: { prompt[keyPath: field] },
            set: { value in
                guard value != prompt[keyPath: field] else { return }
                model.update(prompt.id) {
                    $0[keyPath: field] = value
                    if field == \Prompt.text { $0.sample = nil }
                }
            })
    }
}

private struct GeneralSettings: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("ChatGPT account").font(.system(size: 17, weight: .bold))
            if let account = model.account {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 10) {
                    line("Signed in as", account.email ?? "ChatGPT user")
                    line("Plan", account.plan.capitalized)
                    if let usage = model.usage {
                        line("Allowance used", "\(Int(usage.usedPercent))%")
                        if let date = usage.resets { line("Resets", date.formatted(date: .abbreviated, time: .shortened)) }
                    }
                }
                Button("Sign out") { model.signOut() }.buttonStyle(.filled(.secondary))
            } else {
                Button("Sign in with ChatGPT") { model.signIn() }.buttonStyle(.filled(.primary))
            }
            if let error = model.accountError { Text(error).foregroundStyle(Theme.old) }

            Text("Shortcut").font(.system(size: 17, weight: .bold)).padding(.top, 18)
            Text("Press this in any app to fix the text you selected.").foregroundStyle(Theme.soft)
            ShortcutRecorder(model: model)
            if model.shortcutTaken {
                Text("Another app uses this shortcut. Choose a different one.").foregroundStyle(Theme.old)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .task { await model.refreshAccount() }
    }

    private func line(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(Theme.soft)
            Text(value).fontWeight(.medium).textSelection(.enabled)
        }
    }
}

private struct ShortcutRecorder: View {
    @ObservedObject var model: AppModel
    @ViewState private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? model.shortcut.label : "Press new keys, or Esc") { monitor == nil ? record() : finish(nil) }
            .buttonStyle(.filled(.secondary))
            .help("Change the shortcut")
            .onDisappear { if monitor != nil { finish(nil) } }
    }

    private func record() {
        model.pauseShortcut()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { finish(nil) } else if let new = Shortcut(event: event) { finish(new) }
            return nil
        }
    }

    private func finish(_ shortcut: Shortcut?) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        model.setShortcut(shortcut)
    }
}
