import FixWhyCore
import SwiftUI

struct PanelView: View {
    @ObservedObject var model: AppModel
    var onHeight: (CGFloat) -> Void
    @ViewState private var textHeight: CGFloat = 80
    @ViewState private var selected = 0
    @ViewState private var copied = false
    @FocusState private var typing: Bool

    static let width: CGFloat = 460

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.screen == .signIn {
                HStack {
                    Spacer()
                    closeButton
                }
                .padding([.top, .horizontal], 12)
            } else {
                tabs
            }
            content
        }
        .font(.system(size: 14))
        .foregroundStyle(Theme.ink)
        .tint(Theme.action)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.panel)
        .onGeometryChange(for: CGFloat.self, of: \.size.height, action: onHeight)
        .onExitCommand { model.close() }
        .onChange(of: model.screen) {
            copied = false
            selected = 0
        }
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(model.usablePrompts) { prompt in
                        let isOn = prompt.id == model.activePrompt.id
                        Button { model.use(prompt) } label: {
                            Text(prompt.label)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isOn ? Theme.ink : Theme.soft)
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .background(isOn ? Theme.chip : .clear, in: .rect(cornerRadius: 8))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            IconButton(title: "Add or edit prompts", icon: "plus") { model.openPrompts() }
            closeButton
        }
        .padding([.top, .horizontal], 12)
    }

    private var closeButton: some View { IconButton(title: "Close", icon: "xmark") { model.close() } }

    @ViewBuilder private var content: some View {
        switch model.screen {
        case .signIn: signIn
        case .permission: permission
        case .compose: compose
        case .working: working
        case .failed(let text): failed(text)
        case .result(let result): resultView(result)
        }
    }

    // MARK: Result

    private func resultView(_ result: Rewrite) -> some View {
        let source = model.original.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = markedPieces(original: source, rewrite: result)
        let fixes = pieces.filter { $0.fix != nil }
        let index = min(selected, max(fixes.count - 1, 0))
        return VStack(alignment: .leading, spacing: 0) {
            scrolling {
                MarkedText(pieces: pieces, selected: Binding(get: { index }, set: { selected = $0 }))
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
                    .padding(.bottom, 20)
            }
            VStack(alignment: .leading, spacing: 10) {
                if let notice = model.notice {
                    Label(notice, systemImage: "doc.on.clipboard").fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                }
                if fixes.isEmpty {
                    Text("No changes needed. Nice work!").font(.system(size: 17, weight: .bold))
                } else {
                    explanation(fixes, index)
                }
            }
            .frame(maxWidth: .infinity, minHeight: fixes.isEmpty ? 0 : 112, alignment: .topLeading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Theme.tray)
            footer {
                Button("Try again") { model.retry() }.buttonStyle(.filled(.quiet)).padding(.leading, -4)
                Spacer()
                Button(copied ? "Copied" : "Copy") {
                    SelectionReader.copy(result.rewritten)
                    copied = true
                }
                .buttonStyle(.filled(model.canReplace ? .secondary : .primary))
                if model.canReplace {
                    Button("Replace") { model.replace(with: result.rewritten) }
                        .buttonStyle(.filled(.primary))
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("Put the fixed text where you selected it")
                }
            }
        }
    }

    @ViewBuilder private func explanation(_ fixes: [MarkedPiece], _ index: Int) -> some View {
        HStack(spacing: 4) {
            Text("Fix \(index + 1) of \(fixes.count)").foregroundStyle(Theme.soft)
            Spacer()
            IconButton(title: "Previous fix", icon: "chevron.left", filled: true) { selected = (index + fixes.count - 1) % fixes.count }
                .keyboardShortcut(.leftArrow, modifiers: [])
            IconButton(title: "Next fix", icon: "chevron.right", filled: true) { selected = (index + 1) % fixes.count }
                .keyboardShortcut(.rightArrow, modifiers: [])
        }
        let piece = fixes[index]
        VStack(alignment: .leading, spacing: 4) {
            Text(piece.fix!.old.isEmpty ? "Added “\(piece.text)”" : "“\(piece.fix!.old)” → “\(piece.text)”")
                .font(.system(size: 17, weight: .bold))
                .lineLimit(3)
            Text(piece.fix!.why ?? "ChatGPT didn't explain this one.")
                .font(.system(size: 15))
                .lineSpacing(3)
                .foregroundStyle(piece.fix!.why == nil ? Theme.soft : Theme.ink)
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }

    // MARK: Other screens

    private var working: some View {
        VStack(alignment: .leading, spacing: 0) {
            scrolling {
                let words = model.original.split(whereSeparator: \.isWhitespace)
                let done = model.preview.split(whereSeparator: \.isWhitespace).count
                let left = words.dropFirst(done).joined(separator: " ")
                Text("\(Text(model.preview.isEmpty ? "" : model.preview + " "))\(Text(left).foregroundStyle(Theme.soft))")
                    .font(.system(size: 18, weight: .medium))
                    .lineSpacing(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
            }
            footer {
                MarkingBar().padding(.leading, 8)
                Text("Marking your text").foregroundStyle(Theme.soft).padding(.leading, 4)
                Spacer()
                Button("Cancel") { model.close() }.buttonStyle(.filled(.secondary))
            }
        }
    }

    private var compose: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("What do you want to say?").font(.system(size: 17, weight: .bold))
                TextEditor(text: $model.draft)
                    .font(.system(size: 16))
                    .scrollContentBackground(.hidden)
                    .focused($typing)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 11)
                    .frame(height: 104)
                    .field(focused: typing)
                    .accessibilityLabel("Text to fix")
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 16)
            footer {
                Text("Or select text in any app and press \(model.shortcut.label)").foregroundStyle(Theme.soft).padding(.leading, 8)
                Spacer()
                Button("Fix") { model.fixDraft() }
                    .buttonStyle(.filled(.primary))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.draft.isBlank)
            }
        }
        .onAppear { typing = true }
    }

    private var signIn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("more good").font(.system(size: 13, weight: .medium)).strikethrough().foregroundStyle(Theme.old).padding(.leading, 5)
                    Text("Better").padding(.horizontal, 5).background(Theme.mark, in: .rect(cornerRadius: 5))
                }
                Text("English, every message")
            }
            .font(.system(size: 26, weight: .bold))
            .padding(.leading, -5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Better English, every message")
            Text("FixWhy fixes your text and shows you why. It works with your own ChatGPT account, even a free one.")
                .font(.system(size: 15))
                .lineSpacing(3)
                .foregroundStyle(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
            Button(model.waitingForSignIn ? "Open the sign-in page again" : "Sign in with ChatGPT") { model.signIn() }
                .buttonStyle(.filled(.primary))
                .padding(.top, 18)
            if model.waitingForSignIn { Text("Waiting for you to finish in your browser.").foregroundStyle(Theme.soft) }
            if let error = model.accountError { Text(error).foregroundStyle(Theme.old).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 32)
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Select, right-click, fix").font(.system(size: 17, weight: .bold))
                Text("Select text, right-click it, then choose Services > Fix with FixWhy. Some apps show Services only in the menu with their name, at the top left. This needs no permission.")
                Text("Want the icon, \(model.shortcut.label) and Replace?").font(.system(size: 15, weight: .bold)).padding(.top, 12)
                Text("\(model.blockedApp ?? "Each app") needs your permission first. In System Settings, open Privacy & Security > \(SelectionReader.permissionName) and add FixWhy.\(scopeAdvice)")
            }
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            footer {
                Button("Open System Settings") { model.openPermissionSettings() }.buttonStyle(.filled(.secondary))
                Spacer()
                Button("Use right-click") { model.close() }.buttonStyle(.filled(.primary))
            }
        }
    }

    private var scopeAdvice: String {
        if #available(macOS 27.3, *) {
            " Pick Choose Apps, then only the apps you write in. You don't need Bypass System Protections."
        } else { "" }
    }

    private func failed(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("That didn't work").font(.system(size: 17, weight: .bold))
                Text(text).font(.system(size: 15)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            footer {
                Spacer()
                if model.original.isEmpty {
                    Button("Close") { model.close() }.buttonStyle(.filled(.secondary))
                } else {
                    Button("Try again") { model.retry() }.buttonStyle(.filled(.primary))
                }
            }
        }
    }

    // MARK: Parts

    /// Grows with the text, then scrolls.
    private func scrolling(@ViewBuilder _ text: () -> some View) -> some View {
        ScrollView {
            text().onGeometryChange(for: CGFloat.self, of: \.size.height) { textHeight = $0 }
        }
        .frame(height: min(textHeight, 330))
        .scrollBounceBehavior(.basedOnSize)
    }

    private func footer(@ViewBuilder _ items: () -> some View) -> some View {
        HStack(spacing: 8, content: items)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Theme.tray)
    }
}

private struct MarkingBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var moved = false

    var body: some View {
        Capsule().fill(Theme.chip)
            .frame(width: 64, height: 6)
            .overlay(alignment: .leading) {
                Capsule().fill(Theme.action).frame(width: 40, height: 6).offset(x: reduceMotion ? 12 : moved ? 64 : -40)
            }
            .clipShape(.capsule)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: false)) { moved = true }
            }
            .accessibilityHidden(true)
    }
}
