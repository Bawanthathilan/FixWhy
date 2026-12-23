<div align="center">

<img src="docs/icon.png" width="112" alt="FixWhy icon: a question mark that ends in a check mark">

# FixWhy

**Fix your English right where you write. Learn why it changed.**

Free, open source, and works with a free ChatGPT account.

[Install](#install) · [How to use it](#how-to-use-it) · [Your own prompts](#your-own-prompts) · [Privacy](#privacy)

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/banner-dark.png">
  <img src="docs/banner-light.png" width="720" alt="My English is getting better. The word “is” was added, and “more good” is crossed out above “better”.">
</picture>

</div>

## Why I made this

I'm learning English. Before sending a message, I'd paste it into ChatGPT, ask it to fix my grammar, and ask why.

FixWhy does that without the copying and pasting. My goal isn't to use it forever. It's to learn from every fix until I don't need it.

## What it does

<div align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/popup-dark.png">
  <img src="docs/popup-light.png" width="460" alt="The FixWhy popup. Old words are crossed out above the new ones, and a panel explains why “sent” became “send”.">
</picture>
</div>

- **Shows every change.** Your old words are crossed out above the new ones.
- **Explains why.** Click a highlighted word to read a short reason in simple English.
- **Works where you write.** Select text in most Mac apps, such as Notes and Mail.
- **Sounds how you want.** Switch between styles, or write your own.
- **Costs nothing extra.** It uses your own ChatGPT account. You don't need an API key.

## Install

You need a Mac with Apple silicon (M1 or newer) and macOS 15 or later.

1. **[Download FixWhy](https://github.com/Bawanthathilan/FixWhy/releases/latest/download/FixWhy.zip)** and open the zip file.
2. Move **FixWhy** to your **Applications** folder.
3. Open FixWhy. macOS will block it the first time. Click **Done**, not Move to Trash.
4. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to FixWhy.
5. Click the FixWhy icon in your menu bar, then **Sign in with ChatGPT**.

macOS blocks it because FixWhy isn't signed with a paid Apple Developer account, so Apple hasn't checked it. If you'd rather not allow it, you can read the code and build the app yourself.

<details>
<summary><b>Build it yourself</b></summary>
<br>

You also need Swift 6, from the Xcode Command Line Tools (`xcode-select --install`), and [Node.js](https://nodejs.org), to get OpenAI's Codex tool.

```sh
git clone https://github.com/Bawanthathilan/FixWhy.git
cd FixWhy
npm install -g @openai/codex@0.179.0
scripts/build-app.sh
ditto dist/FixWhy.app /Applications/FixWhy.app
open /Applications/FixWhy.app
```

</details>

## How to use it

| | How | Permission |
|---|---|---|
| **Right-click** | Select text, right-click, then choose **Services > Fix with FixWhy** | Not needed |
| **Shortcut** | Select text and press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>G</kbd> | Needed |
| **Menu bar** | Select text and click the FixWhy icon | Needed |

With permission, FixWhy can also put the fixed text back for you with **Replace**. Without it, use **Copy**.

<details>
<summary><b>How to give permission</b></summary>
<br>

Open **System Settings > Privacy & Security > System & App Protection Override** and add FixWhy. Pick **Choose Apps**, then only the apps you write in. You don't need Bypass System Protections.

Before macOS 27.3, this setting is called **Accessibility**.

You may need to do this again after each update, because FixWhy isn't signed with an Apple Developer ID.

</details>

<details>
<summary><b>I can't see “Fix with FixWhy”</b></summary>
<br>

Close and reopen the app you're writing in. Some apps show Services only in the menu with their name, at the top left of the screen.

</details>

## Your own prompts

<div align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/prompts-dark.png">
  <img src="docs/prompts-light.png" width="720" alt="The prompts page, with a list of prompts, a label, the prompt text and an example of how it sounds.">
</picture>
</div>

Click **+** in the popup to add a prompt. Give it a label, then say how FixWhy should write. You can start from Slack, Work email or Simple English.

Each prompt becomes a tab in the popup, so you can see the same text in another style with one click.

## Privacy

- FixWhy reads your text only when you ask it to fix something.
- That text goes to OpenAI under your ChatGPT account. FixWhy has no server of its own.
- FixWhy doesn't save your text, and it won't read password fields.
- Your sign-in stays on your Mac, in `~/Library/Application Support/FixWhy/Codex`.

Your free ChatGPT account has a usage limit. You can see how much you've used in **Settings**.

## Work on the code

FixWhy is a small SwiftUI and AppKit app. It talks to ChatGPT through OpenAI's [Codex](https://github.com/openai/codex) tool, which is copied into the app when you build it.

| Folder | What's inside |
|---|---|
| `Sources/FixWhy` | The app: popup, prompts page, menu bar, shortcut |
| `Sources/FixWhyCore` | Prompts, marking the changes, talking to Codex |
| `Tests` | Tests for `FixWhyCore` |

Run the tests:

```sh
scripts/test.sh
```

To also test with your real ChatGPT account, sign in with `codex login`, build the app, then run:

```sh
FIXWHY_LIVE_CODEX="$PWD/dist/FixWhy.app/Contents/Helpers/codex" FIXWHY_LIVE_HOME="$HOME/.codex" scripts/test.sh
```

To publish a new version, push a tag. GitHub tests the app, builds it and makes the release:

```sh
git tag v0.2.0
git push origin v0.2.0
```

Found a bug, or an explanation that's wrong or confusing? [Open an issue](https://github.com/Bawanthathilan/FixWhy/issues). Please don't include private messages.

## License

[MIT](LICENSE). Codex is made by OpenAI and has its own [license](THIRD_PARTY_NOTICES.md). FixWhy isn't made or endorsed by OpenAI.
