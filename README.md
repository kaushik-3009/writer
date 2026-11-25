<div align="center">

<img src="site/icon.png" width="128" height="128" alt="Writer icon">

# Writer

**Plain-text notes that open in a third of a second.**<br>
A lightweight Obsidian alternative for the Mac. Every note stays a Markdown file in a folder you choose.

**[writer-mac.vercel.app](https://writer-mac.vercel.app)** · [**Download for Mac**](https://writer-mac.vercel.app/download/Writer.dmg) · [Roadmap](ROADMAP.md) · [Changelog](CHANGELOG.md)

<p>
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-111?style=flat-square&logo=apple&logoColor=white">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-AppKit-111?style=flat-square&logo=swift&logoColor=white">
  <img alt="Version" src="https://img.shields.io/badge/version-0.11.2-FFD84A?style=flat-square">
  <img alt="Download size" src="https://img.shields.io/badge/download-2.2%20MB-111?style=flat-square">
  <img alt="Licence" src="https://img.shields.io/badge/licence-MIT-111?style=flat-square">
  <img alt="Network" src="https://img.shields.io/badge/network-opt--in%20updates%20only-111?style=flat-square">
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="site/img/hero-dark.webp">
  <img alt="Writer with tabs in the title bar, a note with checklists and highlights, the side panel on Backlinks and the status bar" src="site/img/hero-light.webp" width="900">
</picture>

</div>

---

## Why Writer

Writer is a native Mac app built in Swift on AppKit and TextKit. There's no database and no account. Point it at a folder of `.md` files and start typing. A hidden web view appears only to render math and diagrams, and closes a few seconds later.

<table>
<tr>
<td width="33%" valign="top">

### ⚡️ Fast

Opens in about **0.2 seconds** (0.35 s with 10,000 notes). A keystroke takes **0.4 ms**, and about 2 ms in a 5 MB note. Searching 10,000 notes takes about **0.1 s**.

</td>
<td width="33%" valign="top">

### 🪶 Light

A **2.2 MB** download, most of it MathJax and Mermaid. At rest it uses **under 0.1% CPU** and about **55 MB** of memory, and nothing runs in the background.

</td>
<td width="33%" valign="top">

### 📄 Yours

Notes are plain Markdown files in a folder you choose. Sync them with iCloud, Dropbox or git, and edit them in any app.

</td>
</tr>
</table>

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
| **Tabs** | Up in the title bar, out of the way. Keep several notes open: **⌘T** new tab, **⌘W** close, **⌃Tab** to switch, **⌘-click** in the sidebar for a new tab. Tabs come back at launch. |
| **Side panel** | Open by default (close it with **⌥⌘0** and it stays closed). Properties (**⌥⌘I**), backlinks (**⇧⌘B**), an outline of the note (**⌥⌘O**) and the graph (**⇧⌘G**) live in one panel on the right. Backlinks include *unlinked mentions* of the note's title. |
| **Properties** | A note's front matter shown as fields: edit tags, aliases, dates and anything else, add or remove properties, and undo like any edit. YAML Writer can't safely rewrite is shown read-only. |
| **Templates** | **⌥⌘N** creates a note from any file in `Templates/`, filling in `{{title}}`, `{{date}}`, `{{time}}`, `{{longdate}}` and `{{date:YYYY-MM-DD}}`-style formats. |
| **Math & diagrams** | `$inline$` and `$$block$$` LaTeX, and ` ```mermaid ` fences, render in place. Click one to edit its source. They carry over to HTML and PDF export. |
| **HTML** | Inline tags like `<kbd>` and blocks like `<details>` pass through to export; in the editor they're shown quietly. |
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
| **Make it yours** | A Settings window (**⌘,**) in five sections: four themes (Graphite, Midnight, Paper, Ink), any accent colour, light, dark or follow the system, and an optional translucent sidebar. San Francisco, New York, SF Rounded or SF Mono; line spacing; text width; optional smart quotes. |
| **Organise** | Drag notes and folders around the sidebar, sort by name or date, rename with automatic link updates. |
| **Huge notes** | Multi-megabyte files open in milliseconds and are styled in the background, visible text first. |

## Install

1. **Download** [Writer.dmg](https://writer-mac.vercel.app/download/Writer.dmg) (or the [zip](https://writer-mac.vercel.app/download/Writer.zip)).
2. **Open it and drag Writer to Applications.**
3. **Open Writer.** The first time, it asks you to pick a folder of notes or create `~/Documents/Notes`.

> [!NOTE]
> Writer is ad-hoc signed, not notarized yet. If macOS says it can't be opened, go to **System Settings ▸ Privacy & Security** and click **Open Anyway**. Or, in Terminal:
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/Writer.app
> ```

After that, **Writer ▸ Check for Updates** keeps it current in place.

### Build from source

Needs the Xcode command-line tools (`xcode-select --install`). From a checkout:

```bash
./build.sh install      # build and copy Writer.app to /Applications
./build.sh              # build only → build/Writer.app
./build.sh dist         # build, zip and DMG → build/Writer-<version>.{zip,dmg}
```

## Keyboard shortcuts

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

## Performance

Measured with `scripts/bench.sh` on an Apple Silicon MacBook, warm start. The script generates a 10,000-note vault plus a 5 MB note, opens a real window behind your other apps, and leaves your own notes and settings alone.

| | Writer |
|---|---|
| Launch to a window with a note open | ~0.2 s (a few hundred notes), ~0.35 s (10,000 notes) |
| Scan 10,000 notes | ~40 ms |
| Full-text search of 10,000 notes, no match | ~65–160 ms |
| Backlinks for a note, 10,000 notes | ~0.1–0.2 s |
| Open a 5 MB note | ~16 ms |
| Keystroke, short note / 5 MB note | ~0.4 ms / ~2 ms |
| CPU at rest | 0.02% (hidden) to ~0.1% (caret blinking) |
| Memory, idle with a note open | ~40–60 MB, depending on window size |
| Memory after opening 900 notes in a row | flat (no growth) |
| Download | 2.2 MB disk image (5.9 MB installed) |

The first search after a restart is slower (around a second for 10,000 notes) while macOS reads the files from disk; after that they're cached.

```bash
scripts/bench.sh          # 10,000 notes
scripts/bench.sh 300      # a smaller vault
```

## How it works

Writer is about 9,000 lines of Swift. The only third-party code is MathJax and Mermaid (bundled JavaScript, used to draw formulas and diagrams).

- **Editor:** TextKit 1 with a custom `NSLayoutManager`. Syntax characters are never removed from the text. In live preview they are laid out at zero width, and the layout manager draws checkboxes, bullets, rules, quote bars and code backgrounds itself, so the file on disk is always plain Markdown.
- **Highlighting:** restyling is incremental, one paragraph at a time. Code fences are tracked across edits instead of rescanned. Very large documents are styled in slices, with the visible text first.
- **Vault:** the folder is scanned with `readdir`. Search reads files with POSIX I/O into reused buffers, rules out files with a case-folded byte prefilter, and fans out across up to four cores, with cancellation as you type.

```
Sources/Writer/
├── App.swift                    app delegate, vault windows, first run
├── MainWindowController.swift   window, toolbar, navigation, file actions
├── SidebarViewController.swift  folder tree
├── EditorViewController.swift   editor, autosave, live-preview wiring
├── EditorTextView.swift         Markdown editing commands, link clicks
├── MarkdownHighlighter.swift    incremental styling
├── MarkdownLayoutManager.swift  hidden syntax + custom drawing
├── QuickSwitcher.swift          ⌘O, vault search, outline, command palette
├── Chrome.swift                 motion, hover buttons, title-bar tabs, status bar
├── Inspector.swift              side panel: backlinks, outline, graph
├── Properties.swift             front matter model and the Properties pane
├── Templates.swift              note templates and fill-ins
├── Folding.swift                collapsed sections
├── Appearance.swift             themes, accent colour, translucency
├── BacklinksViewController.swift linked and unlinked mentions
├── MarkdownHTML.swift           Markdown → HTML for print and export
├── Images.swift                 inline image thumbnails
├── Figures.swift                math and Mermaid rendering, cached
├── GraphView.swift              link graph
├── Settings.swift               preferences and the Settings window
├── MainMenu.swift
└── Vault.swift                  scanning, search, backlinks, attachments
tests/                           headless tests: scripts/test.sh
```

## Tests

```bash
scripts/test.sh
```

The tests compile the app's sources without its entry point and drive the real editor, window controller and vault headlessly: editing commands, the command palette, links, HTML export, daily notes, backlinks, moving notes and attachments.

## Website

The landing page lives in [`site/`](site): one static HTML file with no build step. It opens in a light theme, and the button in the top bar switches to dark (remembered per browser). The app icon is drawn by `swift scripts/make-icon.swift`, which writes `Resources/AppIcon.icns` and `site/icon.png`. To deploy it:

```bash
cd site && npx vercel deploy --prod
```

To publish a new download, run `./build.sh dist`, copy the zip and DMG to `site/download/Writer.zip` and `site/download/Writer.dmg`, and bump `site/version.json` (the in-app updater reads it).

## Roadmap

See [ROADMAP.md](ROADMAP.md) for what's planned and what has shipped.

## Open source

Writer is free and open source under the [MIT licence](LICENSE). There's no telemetry, no analytics and no account. The network is used only when you check for updates.
