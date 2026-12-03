# Changelog

## 0.12.0

- **New bundle ID**, `io.github.kaushik-3009.writer`, replacing the placeholder `local.writer.app`. Your settings (vaults, open tabs, theme and the rest) move over on first launch. Copies of 0.11.3 or older can't update themselves to this version: download it once from the website, and Check for Updates works again from here on.
- Tests run on GitHub for every push and pull request.

## 0.11.3

- **App icon redrawn as a note**: a Markdown `#` heading, lines of text, a phrase marked in highlighter yellow and the caret where you're typing, on paper white.

## 0.11.2

- **New app icon**: an ink W on paper white with a stroke of highlighter yellow, matching the website. Drawn by `scripts/make-icon.swift`.

## 0.11.1

- **Big notes open about 6× faster**: a 5 MB note now opens in about 16 ms instead of 92 ms. Opening a note no longer searches the whole text three times for code and math fences before rescanning them, and the word count reads the text's UTF-8 bytes instead of transcoding it.
- **Slightly lighter launch**: the graph's Local / All notes control is built the first time you open the graph, not at startup.
- **`scripts/bench.sh`** measures launch, typing, search, memory and idle CPU against a generated 10,000-note vault, so performance can be checked release to release.

## 0.11.0

- **Easy install**: a disk image (Writer.dmg) you open and drag to Applications, alongside the zip.

- **Motion**: buttons and tabs fade their hover highlight in and out; the side panel's tab switcher has a raised pill that slides to the chosen tab, and panes cross-fade; the command palette drops into place; a note you open eases in. All of it follows Reduce Motion.
- **Command palette**: rows no longer clip their second line; shortcuts sit on the right, and the chosen row is a rounded highlight.
- **Tabs in the title bar**: open notes sit as pills beside the traffic lights, with search, new note and a side-panel button on the right. No separate tab row, so the note gets more room.
- **Side panel switcher in the title bar**, in line with the tabs.
- **Tabs are distinct pills**, so a row of open notes doesn't read as loose text. When they crowd, the current tab keeps its full name and the others share what's left.
- **Empty notes show a quiet prompt** with a few Markdown and keyboard hints, gone with the first keystroke.
- **Side panel open by default**; it stays closed once you close it (title-bar button or ⌥⌘0).
- **New Settings window**: sections down the side (General, Appearance, Editor, Keys, Updates), grouped rows with switches, and theme previews you click to choose.

## 0.10.1

- **New notes in one click**: a + button (and a new-folder button) in the sidebar header, and ⌘N, make the note at once and open it, with its name ready to type in the sidebar. Return keeps the name, Esc leaves “Untitled”. No dialog. (With the sidebar hidden, ⌘N still asks for a name.) Right-click ▸ New Note / New Folder work the same way.
- **Quieter toolbar**: the sidebar, search and new-note buttons share one style, with a soft highlight on hover, more room between them and space from the window edge. The tab bar's + matches.

## 0.10.0

- **Vim keys**, off by default (Settings ▸ Vim keys). Normal, insert, visual and visual-line modes with counts; motions `h j k l w b e ge 0 ^ $ gg G { }`; `i a I A o O`; `x X r ~ J D C s S Y p P u ⌃R`; operators `d c y > <` with any motion, doubled for whole lines, or with `iw` / `aw`; `/` opens Find and `n` / `N` step through matches. Normal mode shows a block caret, and the status bar shows the mode. Yanks stay inside Writer; the clipboard is untouched. ⌘ shortcuts work in every mode.
- **Publish as Web Page** (File ▸ ⌥⇧⌘E): one self-contained HTML file in your accent colour that follows the reader's light or dark mode. Pictures are embedded, links to other notes become plain text, and a date and reading time go under the title.
- **Check for Updates** (Writer menu): downloads the new version, checks it, replaces this copy (the old one goes to the Trash) and relaunches. Turn on a daily check in Settings. Writer makes no network requests otherwise.

## 0.9.0

- **Heading folding**: collapse a section under its heading. Hover a heading and click the chevron in the margin, or use Format ▸ Fold Section (⌥⌘[) and Unfold Section (⌥⌘]). Fold All Headings (⌥⇧⌘[) and Unfold All (⌥⇧⌘]) work on the whole note. A folded heading shows a "•••" marker; click it to open the section again.
- Folding never changes the file. Folds follow their headings as you type, and searching, the outline or a link into a folded section opens it.
- New screenshots on the website.

## 0.8.0

- **Properties**: a new side-panel pane (⌥⌘I) shows a note's front matter as fields. Edit values, add and remove properties; tags, aliases and cssclasses are lists. Changes are written back to the note as one undoable edit. Front matter Writer can't safely rewrite is shown read-only.
- **Templates**: File ▸ New Note from Template (⌥⌘N) creates a note from any file in `Templates/`. Fill-ins: `{{title}}`, `{{date}}`, `{{time}}`, `{{longdate}}`, and `{{date:FORMAT}}` / `{{time:FORMAT}}` with Obsidian-style formats like `YYYY-MM-DD`. Daily notes use the same fill-ins. With no templates yet, Writer offers to create a sample.
- **Appearance settings**: four themes (Graphite, Midnight, Paper, Ink), an accent colour (or the system's), light, dark or follow the system, and an optional translucent sidebar and panels. Everything applies instantly.
- **Roomier side panel**: larger icon tabs in a segmented switcher, with the pane's name as a header.

## 0.7.0

- **Tabs**: keep several notes open in one window. ⌘T opens a new tab, ⌘W closes one, ⌃Tab or ⇧⌘] / ⇧⌘[ switch, and ⌘-click in the sidebar opens a note in a new tab. Tabs are remembered per vault and follow renames, moves and deletions. Close Window is now ⇧⌘W.
- **Side panel**: backlinks, a new **outline** of the current note (⌥⌘O) and the **graph** (⇧⌘G) now share the right-hand panel instead of separate windows. Each shortcut shows its pane, or hides the panel if it's already showing.
- **Status bar**: the note's path, word count, reading time and vault, always in view.
- **New look**: graphite surfaces instead of the translucent sidebar, a compact toolbar, file and folder icons with note counts, and a vault header in the sidebar.
- The graph refits as the panel resizes, until you pan or zoom it.
- A redesigned website to match.

## 0.6.0

- **LaTeX math**: `$inline$` and `$$display$$` formulas render in place with MathJax. Click one to edit it.
- **Mermaid diagrams**: ` ```mermaid ` fences render as diagrams in light and dark mode.
- **HTML**: inline tags and HTML blocks pass through to export, and show quietly in the editor.
- Formulas and diagrams are included, as pictures, in Print, Export as HTML and Copy as HTML.
- **Multiple windows**: open each vault in its own window (⇧⌘O). They all reopen at launch; ⌃1–⌃9 switch between them from the Window menu.
- No spelling marks inside formulas, diagrams or code blocks.
- New app icon and a redesigned website.

The renderer is a hidden web view that starts only when a note has math or diagrams and closes a few seconds after the last one is drawn. Results are cached on disk, so reopening a note doesn't need it at all.

## 0.5.0

- **Graph view** (⇧⌘G): the current note's neighbourhood or the whole vault. Hover to highlight a note's links, scroll or pinch to zoom, drag to pan, click to open. The layout runs off the main thread and handles thousands of notes.
- **Pinned notes** (⌥⌘P or right-click): pinned notes sit at the top of the sidebar and follow renames and moves.
- **Quick capture** (⌃⌥N from any app, enable in Settings): a floating field that appends a timestamped line to `Inbox.md`.
- **Smart quotes and dashes**, off by default (Settings).

## 0.4.0

- **Inline images**: `![[image.png]]` and `![](path)` show the picture in live preview.
- **Paste and drop**: images and files are saved into `attachments/` and embedded or linked.
- **Unlinked mentions** in the backlinks panel.
- **Sidebar**: drag and drop notes and folders to move them; sort by name or date modified.
- **Tables** are monospaced with quiet pipes, and render as real tables in HTML export.
- Reading time next to the word count.

## 0.3.0

**Editing**
- Tab / ⇧Tab indent and outdent list items (or every selected line).
- Typing `*`, `_`, `` ` ``, `~`, `=`, `(`, `[` or `"` with text selected wraps it. Type `*` twice for bold.
- `(` and `[` close themselves; typing the closer steps over it; Backspace removes an empty pair.
- Paste a URL over selected text to make a link.
- Move Line Up / Down (⌥⌘↑ / ⌥⌘↓).
- Focus Mode (⇧⌘L) and Typewriter Scrolling (⇧⌘T).
- YAML front matter and footnote references are styled.

**Navigation**
- Command Palette (⇧⌘P) runs any menu command.
- Jump to Heading (⇧⌘J).
- In live preview, click a rendered link to follow it. Click a #tag to search for it.
- Random Note (⌥⇧⌘R) and Open Recent Vault.

**Output**
- Print (⌘P, with Save as PDF), Export as HTML (⇧⌘E), Copy as HTML (⌥⌘C).

**Settings** (⌘,)
- Font (San Francisco, New York, SF Rounded, SF Mono), line spacing, text width, live preview, spelling.
- Daily notes folder and template (`Templates/Daily.md` with `{{date}}`).

**Fixes**
- Today's Note is created in `Journal/` as documented, not at the vault root.

## 0.2.0

- Live preview: Markdown syntax hides except on the line being edited.
- Drawn checkboxes (click to toggle), bullets, rules, quote bars, code-block panels and inline code chips.
- Rounded highlight marker for `==text==`; more breathing room above headings.
- Much faster vault scan, search and backlinks (parallel, byte-level prefilter).
- Very large notes open instantly and are styled in the background.
- Minimal chrome: transparent titlebar, slim toolbar, fading word count.
- Window reopens on the screen it was last on.
- App icon; `./build.sh install` and `./build.sh dist`.

## 0.1.0

- First version: vault sidebar, Markdown highlighting, wiki links with autocomplete, backlinks, Quick Open, vault search, daily notes, history, rename with link updates, live reload.
