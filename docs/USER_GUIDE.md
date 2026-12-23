# User guide

The user interface is in German; labels are quoted as they appear in the app. Back to the [README](../README.md).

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

**Databases** are created with `/Datenbank` or the plus button next to "Seiten". Table, list, board, gallery and calendar show the same entries; each view has its own filters, sorting and visible properties. Every entry is a page with properties. Move, sort and change properties through their column header. "Als Markdown exportieren …" writes the current view as a Markdown table, "Als CSV exportieren …" in the "Ablage" and "⋯" menus as a CSV file.

**Sorting, filters and totals:** "Sortieren" takes several criteria; if values are equal, the next row decides. With two or more filters, choose whether all conditions must match or one is enough. Below each table column, "Berechnen" appears when you point at it and offers sum, average, smallest and largest value for numbers, checked boxes, and filled or empty values. Totals only include the entries the filters show. Folio versions before 0.3 cannot open a database that uses several sort criteria, "Eine Bedingung genügt" or totals.

**List and gallery** open an entry with a click. The list shows as many values as fit next to the title. The gallery shows the cover of each entry, otherwise the first image in its text. Hide values you do not need under "Eigenschaften". Folio versions before 0.3 cannot open a database that has one of these views; its entries stay readable.

**The calendar** shows one month. Clicking a day creates an entry, dragging moves it. Entries without a date are listed on the right. If there are several date properties, choose the one to use under "Eigenschaften".

**Tables in the text** are inserted with `/Tabelle`, for everything that does not need a database. Tab jumps to the next cell and adds a row at the end, Return moves down one row, ⇧Return breaks the line. Add rows and columns with the bars at the edge; the small grips on rows and columns open further actions. Toggle the header row and header column in the menu of the block grip. Cells from Numbers or Excel can be pasted into a cell, Markdown tables directly into the text.

**Page links** are set with `@` or `[[` and the title of the page. Backlinks appear below the title of a page. **Relations** between databases are created with the plus button in the table header, optionally with a reverse property. A rollup counts linked entries or calculates over one of their number properties.

**Files** are attached with `/Datei`, by dragging them onto a page or by pasting them from the Finder. Folio copies them into the workspace; the original stays untouched. A click shows a read-only copy in the preview, "Sichern unter …" in the menu of the block grip saves the file elsewhere. Dragged and pasted images become image blocks.

**Import** (⇧⌘I) reads a Notion export in the format "Markdown & CSV" (ZIP), a folder of Markdown files or individual Markdown and CSV files. After a preview, everything is placed under a new page with a report. The source stays unchanged.

**CSV:** Each CSV file you choose becomes a new database. The first row holds the column names, the first column becomes the title. Folio recognizes commas, semicolons and tabs as separators, and numbers, dates, checkboxes (Yes/No), web addresses and selections if every value in a column fits. Files with semicolons use the decimal comma. A column with values such as "1.250" stays text if it is unclear whether that means 1250 or 1.25, and so do columns with version numbers such as "1.1" and "1.10". CSV files inside a folder stay attachments. The export contains the entries, order and properties the current view shows, without the page contents, and uses semicolons and the decimal comma if your region does. Folio exports texts unchanged. If an entry comes from someone else and starts with "=", a spreadsheet may treat it as a formula.

**Duplicate a page:** "Duplizieren" in the "⋯" menu places a copy right after the page, including subpages and, for databases, all entries. Links and relations within the copied part lead to the copies, all others stay. Images and files are shared and take no additional space. ⌘Z does not undo it; move the copy to the trash instead.

**Templates:** "Als Vorlage verwenden" in the "⋯" menu turns a page into a template. It moves to the section "Vorlagen" in the sidebar and can be edited like any other page. "Neue Seite aus Vorlage" is in the menu of the plus button next to "Seiten", in the "⋯" menu and on the template itself. It copies the content and subpages to the top level. In a database, the arrow next to "Neu" creates entries from templates and edits or creates templates. Values of the template take precedence over those from the filters of the view. Templates are not entries, are not offered for `@` links and do not count as backlinks, but the search finds them. Folio versions before 0.3 cannot open templates, so use the same version on all Macs.

**Find on page:** ⌘F searches the text of the open page, including table cells and collapsed toggles, and ignores case and accents. Return or ⌘G goes to the next match, ⇧⌘G to the previous one, and Escape continues writing at the match. File names and titles of linked pages are not searched. Databases have filters instead.

**Version history:** "Versionsverlauf …" in the "⋯" menu of a page shows its earlier versions with a read-only preview. Restoring one replaces the title, icon, cover, content and properties; the place in the page tree stays, and the replaced state becomes a version itself. ⌘Z undoes it while the page's undo history lasts.

**Several blocks** are selected by dragging the mouse from one block to another or with a ⇧ click. Copy, cut, delete, duplicate, indent and move then apply to all of them. Pasting within Folio keeps the formatting; other apps receive Markdown.

A plus button and a grip appear to the left of each block: click for actions, drag to move. Pages can be dragged in the sidebar. Folio does not remember the folder; you choose it at every launch. It only initializes empty folders.

## How your data is handled

- The format is described in [DATABASE.md](DATABASE.md). Files that Folio does not fully understand appear in the sidebar and stay unchanged.
- Before every overwrite, Folio compares the file with the state it last read. If it differs or is missing, your draft becomes a page of its own with the suffix "Konfliktkopie". This also applies to text typed into a database cell while the entry changes elsewhere. If the column itself disappears or changes its type in the meantime, the text moves to the end of the entry's page.
- If another page than the open one could not be saved, for example an entry changed in a table, the open page shows it and offers another attempt.
- Folio does not follow symbolic links in place of pages, images, attachments or the folders `Pages` and `Assets`, since a workspace from someone else could use them to point at private files.
- Previous versions, which the version history shows, are stored in `~/Library/Application Support/Folio/Backups`, rescue copies in its `Rescue` folder. Folio never deletes them on its own, so the folder grows with every save. It does not replace a backup.
- "Speicher aufräumen …" in the "Ablage" menu shows the storage used. After confirmation, Folio permanently deletes older backups, keeping all from the last 24 hours and, before that, the newest per page and day (UTC). Rescue copies are always kept. On request, Folio moves images and files that no page mentions any more and that are older than 7 days to the macOS trash. Earlier versions in the version history may still need such images and files. Sync all Macs first: Folio cannot take into account pages that have not arrived here yet.
- Folio converts pages in the old format v1 to v2 when they are first edited. Version 0.1 can no longer open them after that.
- Deleted pages stay in the trash until you delete them permanently. Folio backs them up locally first. Images and files stay in the `Assets` folder, even if you delete their block, until you remove them with "Speicher aufräumen …".

## Limitations

- The version history only knows versions replaced on this Mac, and none that "Speicher aufräumen …" has deleted. Permanently deleted pages cannot be restored there. For a database it covers columns and views; entries have their own history. If a column had another type in that version, Folio converts the values of the entries where possible.
- For one person only: no sharing, comments or collaborative editing.
- Databases have no formulas. A CSV import always creates a new database and does not add to an existing one. Relations become text in a CSV file. The calendar only knows whole days, no periods or times. Rollups only calculate over number properties. Filters cannot be grouped, so "all" or "one is enough" applies to the whole view.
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
