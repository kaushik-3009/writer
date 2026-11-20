<div align="center">

<img src="site/icon.png" width="128" height="128" alt="Writer icon">

# Writer

**A tiny, native Markdown notebook for macOS.**<br>
Opens instantly. Stays out of the way. Your notes are just files.

**[writer-mac.vercel.app](https://writer-mac.vercel.app)** · [Download](https://writer-mac.vercel.app/download/Writer.zip) · [Roadmap](ROADMAP.md) · [Changelog](CHANGELOG.md)

<p>
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-111?style=flat-square&logo=apple&logoColor=white">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-AppKit-F05138?style=flat-square&logo=swift&logoColor=white">
  <img alt="App size" src="https://img.shields.io/badge/app-under%201%20MB-5B6EF5?style=flat-square">
  <img alt="Dependencies" src="https://img.shields.io/badge/dependencies-0-22c55e?style=flat-square">
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/img/screenshot-dark.png">
  <img alt="Writer showing a note with live-preview Markdown" src="site/img/screenshot-light.png" width="860">
</picture>

</div>

---

## Why Writer

Most note apps are web pages in a costume. Writer is a real Mac app: written in Swift on AppKit, with no Electron, no web view, no database and no account. Point it at a folder of `.md` files (an Obsidian vault works as-is) and start typing.

<table>
<tr>
<td width="33%" valign="top">

### ⚡️ Fast

Launches in about a quarter of a second. Every keystroke is under **1 ms**, even in a 5 MB note. Searching 10,000 notes takes about **60 ms**.

</td>
<td width="33%" valign="top">

### 🪶 Light

The whole app is **under 1 MB**. It idles at **0% CPU**, and its own memory use is about **12 MB**. It has no dependencies and no background services.

</td>
<td width="33%" valign="top">

### 📄 Yours

Notes are plain Markdown files in a folder you choose. Sync them with iCloud, Dropbox or git. Edit them in any app. There is nothing to export because nothing was ever locked in.

</td>
</tr>
</table>

## Features

| | |
|---|---|
| **Live preview** | Markdown syntax hides itself and appears on the line you're editing. Headings, **bold**, *italic*, ~~strike~~, ==highlights==, `code`, quotes and rules all render inline. |
| **Real checkboxes** | `- [ ]` tasks become clickable checkboxes. Toggle one with a click or **⌘↩**. |
| **Wiki links** | Type `[[` to link notes. **⌘-click** a link to follow it. Links to notes that don't exist yet create them. |
| **Backlinks** | **⇧⌘B** shows every note that links to the current one, with readable snippets. |
| **Quick Open** | **⌘O** fuzzy-finds any note. Type a new name to create that note. |
| **Vault search** | **⇧⌘F** searches the text of every note, in parallel, as you type. |
| **Daily notes** | **⌘D** opens today's note in `Journal/`. |
| **Code blocks** | Fenced blocks get a rounded panel and a language label. |
| **Navigation** | **⌘[** / **⌘]** go back and forward through the notes you've opened. |
| **Focus on writing** | The text is centred in a column of comfortable width. A word count appears while you type, then fades. |
| **Light & dark** | Follows the system appearance and accent colour. |
| **Huge notes** | Multi-megabyte files open in milliseconds and are styled in the background, visible text first. |

## Install

**Build from source** (needs the Xcode command-line tools):

```bash
git clone https://github.com/kaushik-3009/writer.git
cd writer
./build.sh install      # builds and copies Writer.app to /Applications
```

The first time you open it, Writer asks you to pick a folder of notes or create `~/Documents/Notes`.

> [!NOTE]
> Writer is ad-hoc signed, not notarized. If macOS blocks a downloaded copy, right-click **Writer.app**, choose **Open**, and confirm.

Other build modes:

```bash
./build.sh              # build only → build/Writer.app
./build.sh dist         # build and zip → build/Writer-<version>.zip
```

## Keyboard shortcuts

| Action | Keys | | Action | Keys |
|---|---|---|---|---|
| Quick Open / new note | **⌘O** | | Bold | **⌘B** |
| Search all notes | **⇧⌘F** | | Italic | **⌘I** |
| Today's note | **⌘D** | | Highlight | **⇧⌘H** |
| New note | **⌘N** | | Inline code | **⇧⌘C** |
| Backlinks | **⇧⌘B** | | Insert link | **⌘K** |
| Back / Forward | **⌘[** / **⌘]** | | Cycle heading | **⌥⌘T** |
| Toggle sidebar | **⌃⌘S** | | Toggle checkbox | **⌘↩** |
| Show Markdown syntax | **⌘/** | | Text size | **⌘+** / **⌘−** / **⌘0** |

## Performance

Measured on an Apple Silicon MacBook with a 10,000-note test vault:

| | Writer |
|---|---|
| Launch to first paint | ~275 ms (small vault), ~475 ms (10k notes) |
| Scan 10,000 notes | ~55 ms |
| Full-text search, no match (worst case) | ~62 ms |
| Backlinks for a note | ~105 ms |
| Open a 5 MB note | ~11 ms |
| Keystroke in a 5 MB note | ~1 ms |
| Idle CPU | 0% |
| App size | < 1 MB |

## How it works

Writer is about 3,000 lines of Swift with no third-party code.

- **Editor:** TextKit 1 with a custom `NSLayoutManager`. Syntax characters are never removed from the text. In live preview they are laid out at zero width, and the layout manager draws checkboxes, bullets, rules, quote bars and code backgrounds itself, so the file on disk is always plain Markdown.
- **Highlighting:** restyling is incremental, one paragraph at a time. Code fences are tracked across edits instead of rescanned. Very large documents are styled in slices, with the visible text first.
- **Vault:** the folder is scanned with `readdir`. Search reads files with POSIX I/O into reused buffers, rules out files with a case-folded byte prefilter, and fans out across up to four cores, with cancellation as you type.

```
Sources/Writer/
├── App.swift                    app delegate, menus, first run
├── MainWindowController.swift   window, toolbar, navigation, file actions
├── SidebarViewController.swift  folder tree
├── EditorViewController.swift   editor, autosave, live-preview wiring
├── EditorTextView.swift         Markdown editing commands, link clicks
├── MarkdownHighlighter.swift    incremental styling
├── MarkdownLayoutManager.swift  hidden syntax + custom drawing
├── QuickSwitcher.swift          ⌘O fuzzy finder and vault search
├── BacklinksViewController.swift
└── Vault.swift                  scanning, search, backlinks
```

## Website

The landing page lives in [`site/`](site): one static HTML file with no build step. To deploy it:

```bash
cd site && npx vercel deploy --prod
```

To publish a new download, run `./build.sh dist` and copy the zip to `site/download/Writer.zip`.

## Roadmap

See [ROADMAP.md](ROADMAP.md) for what's planned and what has shipped.

## License

MIT
