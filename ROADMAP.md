# Roadmap

Writer's goal: the fastest, lightest way to write Markdown notes on a Mac, with nothing standing between you and your files.

**Legend:** ✅ shipped · 🚧 in progress · ⬜️ planned · 💭 nice to have (maybe later)

Each shipped item names the version that introduced it. See the git tags and [CHANGELOG.md](CHANGELOG.md).

---

## Writing & editing

| Status | Feature | Notes |
|---|---|---|
| ✅ 0.1 | Markdown highlighting | Headings, emphasis, lists, quotes, code, links, tags |
| ✅ 0.1 | List continuation | Return continues bullets, numbers and tasks; empty item ends the list |
| ✅ 0.1 | Formatting shortcuts | Bold, italic, strike, highlight, code, heading cycle, checkbox |
| ✅ 0.2 | Live preview | Syntax hides away from the cursor line |
| ✅ 0.2 | Drawn checkboxes, bullets, rules, quote bars | Click a checkbox to toggle it |
| ✅ 0.2 | Code block panels with language label | |
| ✅ 0.2 | Rounded highlight marker | `==text==` |
| ✅ 0.3 | Tab / ⇧Tab indent and outdent list items | |
| ✅ 0.3 | Auto-pair brackets, quotes and emphasis markers | Wrap the selection when typing `*`, `_`, `` ` ``, `(`, `[` |
| ✅ 0.3 | Paste a URL over selected text to make a link | |
| ✅ 0.3 | Move line up / down | ⌥⌘↑ / ⌥⌘↓ |
| ✅ 0.3 | Focus mode | Dim every paragraph except the one you're writing (⇧⌘L) |
| ✅ 0.3 | Typewriter scrolling | Keep the cursor line vertically centred (⇧⌘T) |
| ✅ 0.3 | YAML front matter styling | Dim the `---` block at the top of a note |
| ✅ 0.3 | Footnote styling | `[^1]` references and definitions |
| ✅ 0.4 | Table styling | Monospaced, quiet pipes; tables export to HTML |
| ✅ 0.5 | Smart typography option | Curly quotes and dashes, off by default (Settings) |
| ✅ 0.3 | Spell check toggle | In Settings | |
| ✅ 0.4 | Inline images | `![[image.png]]` and `![](path)` render below the line in live preview |
| ✅ 0.4 | Paste / drop images and files | Saved into `attachments/`, embedded or linked |
| ✅ 0.9 | Heading folding | Gutter chevrons, ⌥⌘[ / ⌥⌘], fold all |
| ✅ 0.6 | Math rendering | `$…$` inline and `$$…$$` blocks, MathJax bundled, rendered in place |
| ✅ 0.6 | Mermaid diagrams | ` ```mermaid ` fences rendered in place and in export |
| ✅ 0.6 | Inline HTML | Tags kept in export, shown quietly in the editor |
| ✅ 0.10 | Vim keybindings | Opt-in: modes, motions, operators, text objects, block caret |

## Navigation & organisation

| Status | Feature | Notes |
|---|---|---|
| ✅ 0.1 | Sidebar folder tree | |
| ✅ 0.1 | Quick Open with fuzzy search, create by name | ⌘O |
| ✅ 0.1 | Full-text vault search | ⇧⌘F |
| ✅ 0.1 | Wiki links with autocomplete | `[[` |
| ✅ 0.3 | Click a rendered link to follow it | ⌘-click still works anywhere |
| ✅ 0.1 | Backlinks panel | ⇧⌘B |
| ✅ 0.1 | Daily notes | ⌘D |
| ✅ 0.1 | Back / forward history | ⌘[ / ⌘] |
| ✅ 0.1 | Rename updates links across the vault | |
| ✅ 0.1 | Live reload when files change on disk | FSEvents |
| ✅ 0.3 | Document outline | Jump to any heading (⇧⌘J) |
| ✅ 0.3 | Click a #tag to search for it | |
| ✅ 0.1 | Recent notes first in Quick Open | |
| ✅ 0.3 | Command palette | ⇧⌘P: every menu command, searchable |
| ✅ 0.4 | Unlinked mentions in backlinks | Notes that mention the title without linking it |
| ✅ 0.4 | Drag and drop notes between folders | |
| ✅ 0.4 | Sidebar sort options | Name, modified date (right-click the sidebar) |
| ✅ 0.3 | Daily note template | `Templates/Daily.md` with `{{date}}`, `{{longdate}}`; folder configurable |
| ✅ 0.8 | Note templates | ⌥⌘N, with `{{title}}`, `{{date}}`, `{{time}}`, `{{date:FORMAT}}` |
| ✅ 0.8 | Properties pane | Front matter as editable fields in the side panel |
| ✅ 0.3 | Random note | ⌥⇧⌘R | |
| ✅ 0.6 | Multiple windows | One window per vault, reopened at launch, ⌃1–⌃9 to switch |
| ✅ 0.7 | Tabs within a vault window | ⌘T, ⌘W, ⌃Tab; remembered per vault |
| ✅ 0.7 | Side panel | Backlinks, outline (⌥⌘O) and graph in one right-hand panel |
| ✅ 0.5 | Graph view | ⇧⌘G: local neighbourhood or whole vault, zoom and pan, click to open (in the side panel since 0.7) |
| ✅ 0.5 | Pinned notes | ⌥⌘P or right-click; shown at the top of the sidebar | |

## Output & sharing

| Status | Feature | Notes |
|---|---|---|
| ✅ 0.3 | Print / export to PDF | ⌘P, then Save as PDF |
| ✅ 0.3 | Copy note as HTML / rich text | ⌥⌘C | |
| ✅ 0.3 | Export a note to HTML | ⇧⌘E | |
| ✅ 0.10 | Publish a note as a web page | ⌥⇧⌘E, one self-contained file |

## App & settings

| Status | Feature | Notes |
|---|---|---|
| ✅ 0.1 | Remembers window, sidebar width and last note per vault | |
| ✅ 0.1 | Text size | ⌘+ / ⌘− / ⌘0 |
| ✅ 0.2 | Minimal chrome: transparent titlebar, slim toolbar | |
| ✅ 0.2 | Fading word count | Replaced by the status bar in 0.7 |
| ✅ 0.7 | Status bar | Path, words, reading time, vault |
| ✅ 0.7 | Graphite theme | Opaque sidebar and panels, compact toolbar, icons and counts |
| ✅ 0.8 | Themes and accent colour | Graphite, Midnight, Paper, Ink; any accent; light/dark override; translucent sidebar |
| ✅ 0.2 | App icon | |
| ✅ 0.3 | Settings window | ⌘, — font (SF, New York, Rounded, Mono), line spacing, text width, live preview, spelling |
| ✅ 0.3 | Open recent vaults | File ▸ Open Recent Vault |
| ✅ 0.4 | Reading time in the status | |
| ✅ 0.5 | Quick capture with a global hotkey | ⌃⌥N from any app appends to Inbox.md (enable in Settings) | |
| ✅ 0.10 | Auto-update | Check for Updates, installs in place; daily check opt-in |
| 💭 | Notarized releases | |

## Performance budget

These are the numbers every change has to keep:

| | Budget |
|---|---|
| Keystroke, any note size | < 2 ms |
| Launch to first paint | < 500 ms with 10k notes |
| Search 10k notes | < 100 ms |
| Idle CPU | 0% |
| App size | < 1 MB |
