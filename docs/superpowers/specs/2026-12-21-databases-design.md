# Package 2: Databases

**Status:** approved and implemented on December 21, 2026, approach 1.

**Goal:** Structured lists as in Notion for one person: reading list, projects, tasks. One database, several views of the same entries.

**Non-goals in this package:** team features, formulas, relations between databases and rollups (package 3), CSV import (package 4), calendar, gallery and timeline.

## Behavior
- Create with `/Datenbank` or the plus button in the sidebar. A database is a page of its own; the text contains a link to it.
- **Table:** edit cells directly; create, rename, reorder, hide and resize properties.
- **Board:** columns by a select property, dragging cards changes the value. A column "Ohne Wert" collects the rest.
- Every entry is a full page with properties above the text.
- Properties: text, number, select, multi-select, date, checkbox, link.
- Saved per view: name, kind, visible properties, one sort criterion, filters (all conditions must match).
- Entries do not appear individually in the sidebar, but they do in search.
- Markdown export writes the current view as a table.

## Approaches
1. **Entries are pages (chosen).** One file per entry in `Pages/`, parentID points to the database. Saving, conflict copies, trash, backup and search apply unchanged. Price: many small files.
2. **Everything in one file.** Simpler and faster to load, but two Macs changing different rows always cause a conflict of the whole database.
3. **SQLite.** Fast with a great many entries, but does not get along well with iCloud Drive and is no longer readable as text.

## Format v3
- Page with `database`: properties (stable ID, name, type, select options with ID and color) and views.
- Entry with `values`: property ID to value. Renaming a property therefore changes no entry.
- Only databases and entries are written as v3, normal pages stay v2.
- Deleting a property removes it only from the schema. The values stay in the entries permanently. The draft wanted to remove them with the next save. That would be dangerous if an entry is synced before the new property.
- Changing the type converts what fits. If something does not fit, Folio states the number of entries beforehand and asks. The old values stay in the files and are just not shown.
- The chosen view is not in the file, otherwise switching would cause conflicts.

## Known limitation
If two Macs change the schema offline at the same time, a conflict copy of the database page is created. The entries stay with the original.

## Verification
Round trip and rejection of invalid values, filters and sorting, renaming and deleting properties, conflict in schema and entry, dragging on the board, loading time with 1,000 synthetic entries.
