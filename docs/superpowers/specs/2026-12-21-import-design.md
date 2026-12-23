# Package 4: Import from Notion and Markdown

**Status:** approved and implemented on December 21, 2026, approach 1.

**Goal:** Bring existing notes into Folio in one step, from a Notion export or from a folder of Markdown files, for example from Obsidian. The source stays unchanged, nothing is lost silently.

**Non-goals:** ongoing sync with the source, connection to the Notion account, HTML and PDF exports, individual CSV files without Notion, comments. "Extensions" from the package name is not covered by this and gets a design of its own.

## Flow

```
Ablage > Importieren …        (⇧⌘I, also in the plus button next to "Seiten")
  1. Choose a ZIP file, a folder or individual .md files
  2. Preview:

     Notion-Export „Export-2026.zip“
     142 Seiten · 3 Datenbanken · 38 Bilder
     ⚠ 4 Dateien werden nicht übernommen   [anzeigen]
                          [Abbrechen]  [Importieren]

  3. Progress with cancel
  4. A new page "Import 21.12.2026" with everything below it
     and a report as text
```

- Folio writes nothing to the workspace before "Importieren" is clicked.
- Everything is placed under a new page. Existing pages are never changed or merged. To discard the import, move this one page to the trash.
- Importing the same source a second time creates everything once more.
- If the import is cancelled or fails, what has been imported so far stays under the import page. The report names the point.

## What is imported

| Source | In Folio |
|---|---|
| Headings, lists, tasks, quotes, code, dividers | the same blocks, with indentation |
| Bold, italic, strikethrough, code, web links | formatting |
| Images next to the files | image blocks, copy under `Assets/` |
| Links between the files, `[[Title]]` | page links with backlinks |
| Folders (Markdown), subpages (Notion) | page tree |
| Callouts from Notion (`<aside>`) | callout blocks |
| Databases from Notion (CSV with entry files) | databases, every entry a page |
| YAML header (Obsidian) | `title` as the title, the rest stays as a code block at the top of the page |
| Tables in the text | code block with the original text, because Folio does not have a table block yet |
| Other attachments, such as PDF | not imported, the name stays in the text and is listed in the report |

**Databases:** A CSV file does not name property types. Folio infers number, date, checkbox, link and select only if all values of the column fit, otherwise it becomes text. The type can be changed afterwards. Relations, rollups and formulas become text with the exported value. Views and filters are not part of the export.

**Labeled links:** A page link in Folio always shows the title. If the label differs, it stays in front: "see here (Moving)".

**Select** is only used for a column if short values repeat at least once on average. Dates with a time stay text, because Folio only stores days.

## Approaches
1. **Read files, plan first, then write (chosen).** The import builds a complete plan of pages, images and warnings in memory. The preview shows it; only then is anything written. Both sources use the same path, Notion only adds IDs in file names, CSV and callouts. ZIP files are unpacked into a temporary folder by the tool included with macOS.
2. **Directly through the Notion API.** Provides property types and relations more precisely. But it needs an access key and a network connection, and Folio should not manage credentials.
3. **HTML export from Notion.** Contains more of the design, but is laborious to read and does not help with Markdown.

## Safety and data
- Paths from archives and links must not lead out of the chosen folder. Symbolic links are skipped.
- Limits for file size and unpacked size protect against damaged archives. Exceeding them is listed in the report.
- The file format does not change. Temporary files are deleted after the import.
- No network access: images with a web address stay links.

## Verification
- Automated with artificial exports: page tree, umlauts in paths, duplicate titles, links in both directions, images, databases with and without values, broken files, cancelling, escaping from the folder. Afterwards the source is unchanged byte for byte.
- An import of 1,000 pages is measured.
- **Uncertain:** Notion does not fully describe the structure of the export. IDs in file names and `_all.csv` are only documented by third-party tools. A real export must therefore be checked by hand, by the user in the app.

## Order
Part A: Markdown folder with preview and report. Part B: Notion export including databases. The app stays launchable after every part.
