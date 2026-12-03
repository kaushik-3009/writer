<div align="center">

<img src="site/icon.png" width="128" height="128" alt="Writer icon: a Markdown note with a highlighted phrase">

# Writer

**Plain-text notes that open in a third of a second.**<br>
A Markdown notebook for the Mac and a lightweight Obsidian alternative. Every note stays a file in a folder you choose.

[**Download for Mac**](https://writer-mac.vercel.app/download/Writer.dmg) · [Website](https://writer-mac.vercel.app) · [Changelog](CHANGELOG.md) · [Roadmap](ROADMAP.md) · [Issues](https://github.com/kaushik-3009/writer/issues) · [Contributing](CONTRIBUTING.md)

<p>
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-111?style=flat-square&logo=apple&logoColor=white">
  <img alt="Version 0.12.0" src="https://img.shields.io/badge/version-0.12.0-FFD84A?style=flat-square">
  <img alt="Download 2.1 MB" src="https://img.shields.io/badge/download-2.1%20MB-111?style=flat-square">
  <img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-111?style=flat-square">
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/img/hero-dark.webp">
  <img alt="Writer with tabs in the title bar, a note with checklists and highlights, the side panel on Backlinks and the status bar" src="site/img/hero-light.webp" width="820">
</picture>

</div>

A native Swift app built on AppKit and TextKit. Notes sync with iCloud Drive, Dropbox or git.

## Performance

Apple Silicon MacBook, warm start, [`scripts/bench.sh`](scripts/bench.sh) on a 10,000-note vault.

| | Writer |
|---|---|
| Launch to a window with a note open | ~0.2 s (a few hundred notes), ~0.35 s (10,000 notes) |
| Keystroke, short note / 5 MB note | ~0.4 ms / ~2 ms |
| Full-text search of 10,000 notes | ~65–160 ms |
| Backlinks for a note, 10,000 notes | ~0.1–0.2 s |
| Open a 5 MB note | ~16 ms |
| CPU at rest | 0.02% (hidden) to ~0.1% (caret blinking) |
| Memory, idle with a note open | ~40–60 MB, depending on window size |
| Memory after opening 900 notes in a row | flat (no growth) |
| Download | 2.1 MB disk image (5.9 MB installed) |

## Coming from Obsidian

Open your vault folder as it is. Both apps can use it at the same time.

- **Links:** `[[wiki links]]`, `![[embeds]]` and Markdown links
- **Markup:** `#tags`, `==highlights==`, tables and footnotes
- **Properties:** front matter, read and edited as fields
- **Daily notes:** templates with the same date formats
- **Graph:** backlinks, unlinked mentions and a link graph

Writer doesn't support plugins.

## Features

| | |
|---|---|
| **Live preview** | Syntax shows only on the line you're editing. Headings, emphasis, highlights, code, quotes and tables render inline. |
| **Links** | Type `[[` for suggestions. Renaming a note updates links to it. |
| **Images** | `![[photo.png]]` shows inline. Pasted or dropped images go to `attachments/`. |
| **Checkboxes** | Click, or **⌘↩**, to toggle a `- [ ]` task. |
| **Folding** | **⌥⌘[** / **⌥⌘]** folds a section. The file isn't changed. |
| **Tabs** | In the title bar, restored at launch. **⌘T**, **⌘W**, **⌃Tab**. |
| **Side panel** | Properties (**⌥⌘I**), backlinks (**⇧⌘B**), outline (**⌥⌘O**) and graph (**⇧⌘G**). **⌥⌘0** shows or hides it. |
| **Properties** | Front matter as editable fields. |
| **Backlinks** | Linked and unlinked mentions. |
| **Graph** | The current note's links or the whole vault. |
| **Quick Open** | **⌘O** finds a note by name or creates one. |
| **Search** | **⇧⌘F** searches every note's text as you type. |
| **Command palette** | **⇧⌘P** runs any command. **⇧⌘J** jumps to a heading. |
| **Daily notes** | **⌘D** opens today's note in `Journal/`. |
| **Templates** | **⌥⌘N** creates a note from `Templates/`, with Obsidian-style date formats. |
| **Quick capture** | **⌃⌥N** from any app adds a line to `Inbox.md`. Off by default. |
| **Math & diagrams** | LaTeX and Mermaid render in the note and in exports. |
| **Focus** | **⇧⌘L** dims other paragraphs. **⇧⌘T** keeps your line centred. |
| **Editing** | Lists continue, brackets close, selections wrap in `*` `_` `` ` `` `==`. **⌥⌘↑/↓** moves lines. |
| **Export** | PDF (**⌘P**), HTML (**⇧⌘E**), rich text (**⌥⌘C**), or one web page (**⌥⇧⌘E**). |
| **Multiple vaults** | **⇧⌘O** opens another vault in its own window. |
| **Pinned notes** | **⌥⌘P** pins a note to the top of the sidebar. |
| **Organise** | Drag to move, sort by name or date, rename with link updates. |
| **Vim keys** | Optional normal, insert and visual modes. |
| **Appearance** | Four themes, any accent colour, light or dark, four fonts. |
| **Updates** | Writer ▸ Check for Updates. A daily check is optional. |

<details>
<summary><b>Keyboard shortcuts</b></summary>

| Action | Keys | | Action | Keys |
|---|---|---|---|---|
| Quick Open / new note | **⌘O** | | Bold / Italic | **⌘B** / **⌘I** |
| Search all notes | **⇧⌘F** | | Highlight | **⇧⌘H** |
| Command palette | **⇧⌘P** | | Inline code | **⇧⌘C** |
| Jump to heading | **⇧⌘J** | | Insert link | **⌘K** |
| Today's note | **⌘D** | | Cycle heading | **⌥⌘T** |
| New note | **⌘N** | | Toggle checkbox | **⌘↩** |
| Backlinks | **⇧⌘B** | | Indent / outdent list | **Tab** / **⇧Tab** |
| Outline | **⌥⌘O** | | New tab / close tab | **⌘T** / **⌘W** |
| Next / previous tab | **⌃Tab** / **⌃⇧Tab** | | Close window | **⇧⌘W** |
| Back / Forward | **⌘[** / **⌘]** | | Move line up / down | **⌥⌘↑** / **⌥⌘↓** |
| Toggle sidebar | **⌃⌘S** | | Focus mode | **⇧⌘L** |
| Show Markdown syntax | **⌘/** | | Typewriter scrolling | **⇧⌘T** |
| Print / PDF | **⌘P** | | Text size | **⌘+** / **⌘−** / **⌘0** |
| Settings | **⌘,** | | Random note | **⌥⇧⌘R** |
| Graph | **⇧⌘G** | | Pin note | **⌥⌘P** |
| Quick capture (any app) | **⌃⌥N** | | Switch vault window | **⌃1**–**⌃9** |
| Open vault in new window | **⇧⌘O** | | Properties | **⌥⌘I** |
| New note from template | **⌥⌘N** | | Fold / unfold section | **⌥⌘[** / **⌥⌘]** |
| Publish as web page | **⌥⇧⌘E** | | Export HTML | **⇧⌘E** |

</details>

## How it works

<p align="center">
  <img src="docs/architecture.svg" width="820" alt="Architecture: your vault folder of .md files is read and watched by Vault, which feeds a vault window. In the window, EditorViewController passes edits to MarkdownHighlighter, then MarkdownLayoutManager, which also draws formulas and diagrams from Figures. The sidebar, side panel and MarkdownHTML export sit beside the editor.">
</p>

- **Editor:** TextKit 1 with a custom `NSLayoutManager`. Live preview lays syntax out at zero width; the text itself is unchanged.
- **Highlighting:** one paragraph at a time. Large notes are styled visible text first.
- **Vault:** scanned with `readdir`. Search uses a byte prefilter across up to four cores.
- **Figures:** math and diagrams render once in a hidden web view and are cached as images.

## Install

Download [Writer.dmg](https://writer-mac.vercel.app/download/Writer.dmg) and drag Writer to Applications. Writer isn't notarized yet: if macOS blocks it, click **Open Anyway** in **System Settings ▸ Privacy & Security**.

Building and testing: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

[MIT](LICENSE). No telemetry or analytics.
