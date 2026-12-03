# Contributing

Everything needed to build, test, measure and release Writer. For what the app is and does, see the [README](README.md).

## Requirements

- macOS 13 or later
- The Xcode command-line tools: `xcode-select --install`

There are no package dependencies. MathJax and Mermaid are bundled in `Resources/Renderers`.

## Build

```bash
./build.sh              # build only → build/Writer.app
./build.sh install      # build and copy Writer.app to /Applications
./build.sh dist         # build, zip and DMG → build/Writer-<version>.{zip,dmg}
```

The app is ad-hoc signed and not notarized. To run a downloaded copy that macOS blocks, go to **System Settings ▸ Privacy & Security** and click **Open Anyway**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/Writer.app
```

## Test

```bash
scripts/test.sh
```

The tests compile the app's sources without `App.swift` (its entry point) and drive the real editor, window controller and vault headlessly: editing commands, the command palette, links, HTML export, daily notes, backlinks, moving notes and attachments. They live in `tests/`, with `tests/main.swift` as the runner.

## Measure

```bash
scripts/bench.sh          # a generated 10,000-note vault
scripts/bench.sh 300      # a smaller vault
```

The script generates a vault and a 5 MB note in a temporary folder, builds a benchmark harness from the app's sources, does a warm-up run and then measures launch, typing, search, backlinks, memory and idle CPU. It opens a real window behind your other apps, uses its own defaults domain, and deletes everything it made when it finishes. Your notes and settings are not touched.

## Project layout

```
Sources/Writer/
├── App.swift                     app delegate, vault windows, first run
├── MainWindowController.swift    window, title-bar tabs, navigation, file actions
├── SidebarViewController.swift   folder tree
├── EditorViewController.swift    editor, autosave, live-preview wiring, word count
├── EditorTextView.swift          Markdown editing commands, link clicks, paste and drop
├── MarkdownHighlighter.swift     incremental styling
├── MarkdownLayoutManager.swift   hidden syntax and custom drawing
├── Folding.swift                 collapsed sections
├── Images.swift                  inline image thumbnails
├── Figures.swift                 math and Mermaid rendering, cached
├── Inspector.swift               side panel: properties, backlinks, outline, graph
├── BacklinksViewController.swift linked and unlinked mentions
├── GraphView.swift               link graph
├── Properties.swift              front matter model and the Properties pane
├── QuickSwitcher.swift           Quick Open, vault search, outline, command palette
├── QuickCapture.swift            the global ⌃⌥N capture hotkey
├── Templates.swift               note templates and date formats
├── Vim.swift                     optional Vim keys
├── MarkdownHTML.swift            Markdown → HTML for print and export
├── WebPage.swift                 Publish as Web Page
├── Chrome.swift                  motion, hover buttons, title-bar tabs, status bar
├── Appearance.swift              themes, accent colour, translucency
├── Settings.swift                preferences and the Settings window
├── Updater.swift                 Check for Updates and the optional daily check
├── MainMenu.swift                menus and shortcuts
└── Vault.swift                   scanning, watching, search, backlinks, attachments
Resources/                        Info.plist, AppIcon.icns, bundled renderers
scripts/                          test.sh, bench.sh, make-icon.swift
site/                             the landing page
tests/                            headless tests
```

## App icon

```bash
swift scripts/make-icon.swift
```

This draws the icon and writes `Resources/AppIcon.icns`, `site/icon.png` and the site's favicons (`favicon.ico`, `favicon.png`, `apple-touch-icon.png`). Below 64 px it draws a simpler version so the icon still reads in a browser tab.

## Website

The landing page is one static file, `site/index.html`, with no build step. Deploy it with:

```bash
cd site && npx vercel deploy --prod
```

## Releasing

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. Add a section to `CHANGELOG.md`.
3. Run `scripts/test.sh`, then `./build.sh dist`.
4. Copy the zip and DMG to `site/download/Writer.zip` and `site/download/Writer.dmg`. That folder is ignored by git; the site deploy uploads it from your checkout.
5. Update `site/version.json`. The in-app updater reads it and downloads the zip.
6. Commit, tag `v<version>`, push, and create a GitHub release with both files attached, under their versioned names and as `Writer.dmg` and `Writer.zip`.
7. Deploy the site.

Keep one commit per feature, and write commit messages that say what changed for the user.
