# Folio

Native notes app for macOS 15 and later, written in Swift 6 and SwiftUI. Notes are stored as readable JSON files in a folder of your choice. No account, no server, no telemetry, no external dependencies.

**Status:** local preview with an editor, databases, page links and import in the style of Notion. Use test notes only for now. Syncing through iCloud Drive has not been tested on real devices yet. The user interface is in German; labels are quoted below as they appear in the app.

## Install

Releases are provided as a ZIP file on the [releases page](https://github.com/DevCorvyn/Folio/releases) as soon as they are published there. macOS 15 or later is required.

1. Download and unpack the ZIP file, then move `Folio.app` to the Applications folder.
2. Open Folio. macOS blocks it the first time, because the app is not notarized by Apple.
3. Open System Settings > Privacy & Security, scroll down to the message about Folio and choose "Open Anyway". This is needed once per downloaded version.

Only do this for a file from the releases page. If you prefer not to, build the app yourself as described below.

## Build and run

You need Xcode 16 or later with Swift 6. Tested with Xcode 27.3 only.

1. Open `Folio.xcodeproj` in Xcode.
2. Choose the scheme "Folio" and the destination "My Mac".
3. Press ⌘R to run or ⌘U to test.

No Apple developer account is needed: the app is signed to run locally. If you choose your own team in Xcode, do not commit that change.

From the command line:

```sh
xcodebuild -project Folio.xcodeproj -scheme Folio -destination 'platform=macOS' build
xcodebuild -project Folio.xcodeproj -scheme Folio -destination 'platform=macOS' test
```

The same sources also build as a Swift package, without an app bundle:

```sh
swift build
swift test
swift run Folio
```

For development, folders can be passed directly. In Xcode, add the arguments under Product > Scheme > Edit Scheme > Run > Arguments.

```sh
swift run Folio --workspace /path/to/test-folder --backups /path/to/backups
```

New files in `Sources/` and `Tests/` are picked up by both the Xcode project and the package automatically.

## Usage

Structure and design are modeled on Notion, for a single person. Folio is not affiliated with Notion.

| Key | Effect |
|---|---|
| ⌘O | Choose a folder |
| ⌘N, ⇧⌘N | New page, new subpage |
| ⌘K | Search, or set a link when text is selected |
| ⌘\ | Show or hide the sidebar |
| ⌘Z, ⇧⌘Z | Undo and redo, per page, including block operations |
| ⌘S | Save immediately (otherwise after 500 ms of inactivity) |
| ⇧⌘E | Export the page as Markdown, with images and files next to it in the folder "…-Dateien"; missing ones are named |
| / in an empty block | Choose the block type |
| `# `, `## `, `### `, `- `, `1. `, `[] `, `> `, `" `, `---`, ```` ``` ```` | Headings, lists, task, toggle, quote, divider, code |
| ⌘B, ⌘I, ⌘U, ⇧⌘X, ⌘E | Bold, italic, underline, strikethrough, code |
| Tab, ⇧Tab | Indent and outdent the block |
| ⇧⌘↑, ⇧⌘↓, ⌘D | Move, duplicate the block |
| ⇧↑, ⇧↓ at the edge of the text, Esc, ⌘A twice | Select whole blocks: neighbors, current, all |
| ⌘Return | Check off a task |
| Return, ⇧Return | New block, line break (the other way round in a code block) |

In a code block, choose the programming language at the top left (19 available) to color the code. The language is kept when pasting and exporting Markdown. Highlighting follows simple rules and does not replace a parser.

**Databases** are created with `/Datenbank` or the plus button next to "Seiten". Table, board and calendar show the same entries; each view has its own filters, sorting and visible properties. Every entry is a page with properties. Move, sort and change properties through their column header. The export command writes the current view as a Markdown table.

**The calendar** shows one month. Clicking a day creates an entry, dragging moves it. Entries without a date are listed on the right. If there are several date properties, choose the one to use under "Eigenschaften".

**Tables in the text** are inserted with `/Tabelle`, for everything that does not need a database. Tab jumps to the next cell and adds a row at the end, Return moves down one row, ⇧Return breaks the line. Add rows and columns with the bars at the edge; the small grips on rows and columns open further actions. Toggle the header row and header column in the menu of the block grip. Cells from Numbers or Excel can be pasted into a cell, Markdown tables directly into the text.

**Page links** are set with `@` or `[[` and the title of the page. Backlinks appear below the title of a page. **Relations** between databases are created with the plus button in the table header, optionally with a reverse property. A rollup counts linked entries or calculates over one of their number properties.

**Files** are attached with `/Datei`, by dragging them onto a page or by pasting them from the Finder. Folio copies them into the workspace; the original stays untouched. A click shows a read-only copy in the preview, "Sichern unter …" in the menu of the block grip saves the file elsewhere. Dragged and pasted images become image blocks.

**Import** (⇧⌘I) reads a Notion export in the format "Markdown & CSV" (ZIP), a folder of Markdown files or individual files. After a preview, everything is placed under a new page with a report. The source stays unchanged.

**Duplicate a page:** "Duplizieren" in the "⋯" menu places a copy right after the page, including subpages and, for databases, all entries. Links and relations within the copied part lead to the copies, all others stay. Images and files are shared and take no additional space. ⌘Z does not undo it; move the copy to the trash instead.

**Find on page:** ⌘F searches the text of the open page, including table cells and collapsed toggles, and ignores case and accents. Return or ⌘G goes to the next match, ⇧⌘G to the previous one, and Escape continues writing at the match. File names and titles of linked pages are not searched. Databases have filters instead.

**Version history:** "Versionsverlauf …" in the "⋯" menu of a page shows its earlier versions with a read-only preview. Restoring one replaces the title, icon, cover, content and properties; the place in the page tree stays, and the replaced state becomes a version itself. ⌘Z undoes it while the page's undo history lasts.

**Several blocks** are selected by dragging the mouse from one block to another or with a ⇧ click. Copy, cut, delete, duplicate, indent and move then apply to all of them. Pasting within Folio keeps the formatting; other apps receive Markdown.

A plus button and a grip appear to the left of each block: click for actions, drag to move. Pages can be dragged in the sidebar. Folio does not remember the folder; you choose it at every launch. It only initializes empty folders.

## How your data is handled

- The format is described in [DATABASE.md](docs/DATABASE.md). Files that Folio does not fully understand appear in the sidebar and stay unchanged.
- Before every overwrite, Folio compares the file with the state it last read. If it differs or is missing, your draft becomes a page of its own with the suffix "Konfliktkopie". This also applies to text typed into a database cell while the entry changes elsewhere. If the column itself disappears or changes its type in the meantime, the text moves to the end of the entry's page.
- If another page than the open one could not be saved, for example an entry changed in a table, the open page shows it and offers another attempt.
- Folio does not follow symbolic links in place of pages, images, attachments or the folders `Pages` and `Assets`, since a workspace from someone else could use them to point at private files.
- Previous versions, which the version history shows, are stored in `~/Library/Application Support/Folio/Backups`, rescue copies in its `Rescue` folder. Folio never deletes them on its own, so the folder grows with every save. It does not replace a backup.
- "Speicher aufräumen …" in the "Ablage" menu shows the storage used. After confirmation, Folio permanently deletes older backups, keeping all from the last 24 hours and, before that, the newest per page and day (UTC). Rescue copies are always kept. On request, Folio moves images and files that no page mentions any more and that are older than 7 days to the macOS trash. Sync all Macs first: Folio cannot take into account pages that have not arrived here yet.
- Folio converts pages in the old format v1 to v2 when they are first edited. Version 0.1 can no longer open them after that.
- Deleted pages stay in the trash until you delete them permanently. Folio backs them up locally first. Images and files stay in the `Assets` folder, even if you delete their block, until you remove them with "Speicher aufräumen …".

## Limitations

- The version history only knows versions replaced on this Mac, and none that "Speicher aufräumen …" has deleted. Permanently deleted pages cannot be restored there. For a database it covers columns and views; entries have their own history.
- For one person only: no sharing, comments or collaborative editing.
- Databases have no formulas, and individual CSV files cannot be imported. The calendar only knows whole days, no periods or times. Rollups only calculate over number properties. One sort criterion per view, and all filters must match.
- Creating pages and entries, moving in the page tree and the trash cannot be undone with ⌘Z.
- Attached files: changes made in other apps do not come back, their content is not searched, folders and packages only work as ZIP. Large files take up space in iCloud.
- Tables in the text: columns of equal width, no merged cells, no images in cells.
- Import: tables with more than 1,000 cells become code blocks. Archives may unpack to at most 10 GB in total. Files over 200 MB and files that no page mentions are left out and listed in the report. Relations and formulas from Notion become text. Not yet tested with a real Notion export.
- Across several blocks only whole blocks can be selected, not parts of a sentence.
- Selected text in a block loses its selection when the block scrolls far out of view. The caret stays.
- Blank lines are lost when pasting multi-line text from other apps.
- Unresolved iCloud versions are shown but cannot be resolved in Folio.
- Markdown characters in the text are not escaped on export; colors are dropped.
- No sandbox, and only an ad hoc signature: the app is not notarized, so macOS blocks the first launch of a downloaded copy.
## Test log

Environment: macOS 27.3 (arm64), Xcode 27.3, Swift 6.4.4, December 21 to 23, 2026. Synthetic data in temporary folders only.

| Check | Result |
|---|---|
| Automated tests for format, saving, conflicts, search and export | passed |
| Keyboard and mouse clicks in a real window within the test process (slash menu, format bar, grip, sidebar) | passed |
| Appearance of all block types in light and dark mode, based on rendered images | passed |
| Xcode project: Debug and Release build, all tests, launch of the built app with an empty test folder | passed |
| Names, roles and actions for VoiceOver in the accessibility tree | passed |
| Dragging blocks, pages and image files, listening with VoiceOver | open |
| App launch with a synthetic test folder and a v1 page: process runs, v1 file stays unchanged when opened | passed |
| Manual tests from [TESTING.md](docs/TESTING.md) | open |
| iCloud Drive on two Macs | open |

Open items are listed in [TASKS.md](TASKS.md).

## License

Folio is source-available under the [PolyForm Noncommercial License 1.0.0](LICENSE.md). You may use, change and share it for any noncommercial purpose; pass on the license and the [NOTICE](NOTICE) file with it. This is not an open source license in the usual sense, because commercial use is not included. For commercial use, ask first by opening an issue on [GitHub](https://github.com/DevCorvyn/Folio/issues).
