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
  <img alt="Network: opt-in update checks only" src="https://img.shields.io/badge/network-opt--in%20updates%20only-111?style=flat-square">
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/img/hero-dark.webp">
  <img alt="Writer with tabs in the title bar, a note with checklists and highlights, the side panel on Backlinks and the status bar" src="site/img/hero-light.webp" width="820">
</picture>

</div>

Writer is a native Mac app written in Swift on AppKit and TextKit. Notes are plain Markdown files in a folder you choose, so iCloud Drive, Dropbox, git and any other editor keep working. There's no database and no account.

## Results

Measured with [`scripts/bench.sh`](scripts/bench.sh) on an Apple Silicon MacBook, warm start, against a generated 10,000-note vault and a 5 MB note.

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

The first search after a restart takes around a second for 10,000 notes while macOS reads the files from disk.

## Coming from Obsidian

Choose your vault folder and start writing. Writer reads the same files Obsidian does, so you can use both apps on one vault.

- **Links:** `[[wiki links]]`, `![[embeds]]` and Markdown links
- **Markup:** `#tags`, `==highlights==`, tables and footnotes
- **Properties:** front matter, read and edited as fields
- **Daily notes:** templates with the same date formats
- **Graph:** backlinks, unlinked mentions and a link graph

Writer has no plugins. If your setup depends on community plugins, Obsidian is still the better fit.

## Features

| | |
|---|---|
| **Live preview** | Markdown syntax hides itself and appears on the line you're editing. Headings, **bold**, *italic*, ~~strike~~, ==highlights==, `code`, quotes, tables and rules all render inline. |
| **Inline images** | `![[photo.png]]` shows the picture right in the note. Paste or drop an image and it is saved into `attachments/` for you. |
| **Folding** | Collapse a section under its heading: click the chevron beside it, or **⌥⌘[** / **⌥⌘]**. Fold or unfold every heading at once with **⌥⇧⌘[** / **⌥⇧⌘]**. The file isn't touched. |
| **Real checkboxes** | `- [ ]` tasks become clickable checkboxes. Toggle one with a click or **⌘↩**. |
| **Wiki links** | Type `[[` to link notes, with autocomplete. Click a rendered link to follow it. Links to notes that don't exist yet create them. |
| **Tabs** | In the title bar. Keep several notes open: **⌘T** new tab, **⌘W** close, **⌃Tab** to switch, **⌘-click** in the sidebar for a new tab. Tabs come back at launch. |
| **Side panel** | Open by default (close it with **⌥⌘0** and it stays closed). Properties (**⌥⌘I**), backlinks (**⇧⌘B**), an outline of the note (**⌥⌘O**) and the graph (**⇧⌘G**) live in one panel on the right. Backlinks include *unlinked mentions* of the note's title. |
| **Properties** | A note's front matter shown as fields: edit tags, aliases, dates and anything else, add or remove properties, and undo like any edit. YAML Writer can't safely rewrite is shown read-only. |
| **Templates** | **⌥⌘N** creates a note from any file in `Templates/`, filling in `{{title}}`, `{{date}}`, `{{time}}`, `{{longdate}}` and `{{date:YYYY-MM-DD}}`-style formats. |
| **Math & diagrams** | `$inline$` and `$$block$$` LaTeX, and ` ```mermaid ` fences, render in place. Click one to edit its source. They carry over to HTML and PDF export. |
| **HTML** | Inline tags like `<kbd>` and blocks like `<details>` pass through to export, and are dimmed in the editor. |
| **Multiple vaults** | **⇧⌘O** opens another vault in its own window. **⌃1**–**⌃9** switch between them, and they all reopen at launch. |
| **Graph** | **⇧⌘G** draws your notes and their links in the side panel. See the current note's neighbourhood or the whole vault; click a dot to open it. |
| **Status bar** | The note's path, word count, reading time and vault, always in view. |
| **Pinned notes** | **⌥⌘P** keeps a note at the top of the sidebar. |
| **Quick capture** | Turn it on in Settings, then **⌃⌥N** from any app jots a line into `Inbox.md` without leaving what you're doing. |
| **Command palette** | **⇧⌘P** runs any command by name. **⇧⌘J** jumps to a heading. |
| **Quick Open** | **⌘O** fuzzy-finds any note, recent ones first. Type a new name to create that note. |
| **Vault search** | **⇧⌘F** searches the text of every note, in parallel, as you type. Click a `#tag` to search for it. |
| **Daily notes** | **⌘D** opens today's note in `Journal/`, filled from `Templates/Daily.md` if you have one. |
| **Focus & typewriter** | **⇧⌘L** dims everything but the paragraph you're writing. **⇧⌘T** keeps your line centred. |
| **Smart editing** | Lists continue, Tab indents them, brackets close themselves, a selection wraps in `*` `_` `` ` `` `==`, and a URL pasted over text becomes a link. Move lines with **⌥⌘↑/↓**. |
| **Print & export** | Print or save as PDF (**⌘P**), export HTML (**⇧⌘E**), or copy as rich text (**⌥⌘C**). |
| **Publish** | **⌥⇧⌘E** saves a note as one self-contained web page, pictures embedded, light and dark, ready for any static host. |
| **Vim keys** | Optional (Settings): normal, insert and visual modes, counts, `hjkl w b e 0 ^ $ gg G { }`, `d c y` with motions and `iw`/`aw`, `dd yy p u ⌃R`, `/ n N`. A block caret and the mode in the status bar. |
| **Updates** | Writer ▸ Check for Updates installs a new version in place and relaunches. A daily check is opt-in; otherwise Writer never touches the network. |
| **Calm motion** | Buttons glow on hover, the panel switcher slides, the palette eases in and notes fade up. Everything stills with Reduce Motion. |
| **Appearance** | A Settings window (**⌘,**) in five sections: four themes (Graphite, Midnight, Paper, Ink), any accent colour, light, dark or follow the system, and an optional translucent sidebar. San Francisco, New York, SF Rounded or SF Mono; line spacing; text width; optional smart quotes. |
| **Organise** | Drag notes and folders around the sidebar, sort by name or date, rename with automatic link updates. |
| **Huge notes** | Multi-megabyte files open in milliseconds and are styled in the background, visible text first. |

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

Notes go from disk to screen through four pieces: the vault reads and watches the folder, the editor handles typing, the highlighter restyles only the paragraphs you change, and the layout manager hides Markdown syntax and draws checkboxes, bullets and rendered figures.

<p align="center">
  <img src="docs/architecture.svg" width="820" alt="Architecture: your vault folder of .md files is read and watched by Vault, which feeds a vault window. In the window, EditorViewController passes edits to MarkdownHighlighter, then MarkdownLayoutManager, which also draws formulas and diagrams from Figures. The sidebar, side panel and MarkdownHTML export sit beside the editor.">
</p>

- **Editor:** TextKit 1 with a custom `NSLayoutManager`. Syntax characters stay in the text and are laid out at zero width in live preview, so the file on disk is always plain Markdown.
- **Highlighting:** incremental, one paragraph at a time. Code fences are tracked across edits instead of rescanned, and very large notes are styled in slices, visible text first.
- **Vault:** scanned with `readdir`. Search reads files into reused buffers, skips non-matches with a case-folded byte prefilter, and runs on up to four cores, cancelling as you type.
- **Figures:** math and diagrams render once in a hidden web view, which closes a few seconds later, and are cached as images.

About 9,000 lines of Swift. The only third-party code is MathJax and Mermaid, bundled to draw formulas and diagrams.

## Install

Download [Writer.dmg](https://writer-mac.vercel.app/download/Writer.dmg), open it and drag Writer to Applications. Writer isn't notarized yet, so the first time macOS may block it: go to **System Settings ▸ Privacy & Security** and click **Open Anyway**. After that, **Writer ▸ Check for Updates** keeps it current.

Building, testing, benchmarks and releases: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

MIT. See [LICENSE](LICENSE). Writer has no telemetry, no analytics and no account, and uses the network only to check for updates.
