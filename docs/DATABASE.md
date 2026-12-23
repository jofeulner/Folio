# Persistence format v8
Only templates and databases with a list or gallery view, several sort criteria, "one condition is enough" or totals are written as schemaVersion 8; all other pages keep their version, including entries and pages created from a template. Older Folio builds show v8 pages as an unknown version and leave them unchanged.

- **template**: `true` marks a page as a template. Its subpages belong to it and do not carry the mark themselves. A template whose parent is a database is a pattern for entries and not an entry.
- **views**: `layout` can also be `list` or `gallery`. Neither has fields of its own. `thenBy` lists further sort criteria after `sort`, in the same format. `matchAny: true` shows entries that match at least one filter; without the field all must match. `totals` maps property IDs to filled, empty, checked, sum, average, min or max. The results are not stored.

## Persistence format v7
Only databases with a calendar view are written as schemaVersion 7; all other pages keep their version. The format of entries does not change. Older Folio builds show v7 pages as an unknown version and leave them unchanged.

- **views**: `layout` can also be `calendar`. `dateBy` optionally names the date property, otherwise the first one applies.

## Persistence format v6
Only pages with a file block are written as schemaVersion 6; all others keep their version. Older Folio builds show v6 pages as an unknown version and leave them unchanged.

- Block type **file**: `text` is the original file name, `asset` the name under `Assets/`, `fileSize` optionally the size in bytes. Without `asset`, no file has been chosen yet.
- Folio never deletes files under `Assets/` on its own. It moves unused ones to the macOS trash only after confirmation.

## Persistence format v5
Only pages with a table in the text are written as schemaVersion 5; all others keep their version. Older Folio builds show v5 pages as an unknown version and leave them unchanged.

- Block type **table** with the field `table`: `rows` is a list of rows, each row a list of cells `{"id", "text", "marks"}`. Optionally also `headerRow` and `headerColumn`.
- All rows have the same number of cells, at least one. Cell IDs are unique on the page, including against blocks.

## Persistence format v4
Only databases with a relation, reverse property or rollup and entries with relations are written as schemaVersion 4. All other pages stay v2 or v3. Older Folio builds show v4 pages as an unknown version and leave them unchanged.

- **relation**: `databaseID` names the target database. The value in the entry is `{"relation": [IDs]}`. IDs of missing entries are preserved.
- **reverse**: `databaseID` and `relationID` name the relation in the other database. No value in the file.
- **rollup**: `relationID` names a relation or reverse property of the same database, `columnID` a number property of the linked one, `function` is count, sum, average, min or max. No value in the file.
- **Page links in the text** need no new format: a `link` mark with the value `folio:page/<ID>` over the last known title. Folio inserts current titles when displaying and writes them only with the next edit.

## Persistence format v3
Only databases and entries with values are written as schemaVersion 3; all other pages stay v2. Older Folio builds show v3 pages as an unknown version and leave them unchanged.

- **database** makes a page a database: `properties` (id, name, kind, options) and `views` (id, name, layout, hidden, widths, groupBy, sort, filters), at least one view. Entries are the subpages, meaning pages with a matching parentID.
- **values** is stored in the entry: property ID to an object with exactly one field, such as `{"number": 3}`. Types: text, number, select (ID), multiSelect (IDs), date (`YYYY-MM-DD`, without a time zone), checkbox, url.
- Values without a matching property or with a different type are preserved and not shown.

## Persistence format v2
The folder contains workspace.json (its own schemaVersion 1 and a stable workspaceID), `Pages/<UUID>.json` for each page and `Assets/` for images. v1 pages are read and written as v2 only when first edited, after the usual backup. **Folio 0.1 cannot open v2 pages**, shows them as an unknown version and leaves them unchanged.

Page fields in addition to v1, all optional except position: icon (emoji), cover (`{"preset": name}` or `{"asset": file name}`), favorite, position (order among siblings, then title, then ID), trashedAt (ISO 8601).

Block types: paragraph, heading1, heading2, heading3, task, bulleted, numbered, toggle, quote, callout, code, divider, image, page. The list is flat, indent gives the level. Children are the following blocks with greater indentation. Further fields: marks, checked (task only), collapsed, color, background, icon, asset, pageID, language (code only, such as `swift`; unknown names are preserved).

marks are ranges in UTF-16 units: `{"start": 0, "length": 4, "style": "bold"}`. Styles: bold, italic, underline, strikethrough, code, link, color, background. value contains the address for link and gray, brown, orange, yellow, green, blue, purple, pink or red for colors.

Asset names must not lead out of the folder. Only links with http, https or mailto are opened. Folio never deletes images on its own.

## Persistence format v1
A folder contains workspace.json with schemaVersion 1 and a stable workspaceID (UUID). Under Pages/ there is one file per page named <UUID>.json. The ID stays the same when renaming or moving.

Example of a page

```json
{
  "schemaVersion": 1,
  "id": "032DCA57-A293-4660-830C-E4769E18AD97",
  "parentID": null,
  "title": "Reise",
  "revision": "E8497CA3-519B-497E-98AB-A22EFAFD2256",
  "blocks": [
    {"id":"D65FF334-E018-476B-8BB3-8639F632E488","kind":"heading","text":"Abfahrt"},
    {"id":"A75805E2-B8CE-482B-B32B-33F9C03C0681","kind":"task","text":"Zug buchen","checked":false}
  ]
}
```

Block types paragraph, heading and task. checked is required only for task. The array position determines the order. Sort siblings by title, then ID. Generate revision as a new UUID with every save. Never silently discard invalid IDs, cycles, unknown versions or block types. Leave affected files unchanged and show an error. Show orphaned pages separately.

JSON is the only source that is edited. Generate Markdown on export, with the page title as H1, headings as H2 and tasks as - [ ] or - [x]. No parallel storage of two truths. Search in memory at first. Later tables get their own schema and one file per record.
