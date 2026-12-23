# Changelog

## Unreleased

- Version history: view earlier versions of a page and restore them
- Find on page with ⌘F, including table cells and collapsed toggles
- Duplicate pages including subpages and database entries
- Templates for pages and database entries, stored in the new format version 8. Earlier versions of Folio cannot open templates; all other pages keep their format.
- List and gallery as further database views. They also use format version 8, so earlier versions of Folio cannot open databases with such a view.
- Several sort criteria per view, filters where one matching condition is enough, and totals below table columns. Databases that use them need format version 8.
- Import single CSV files as databases and export the current view of a database as CSV
- The tab of the active database view stays visible in narrow windows
- Fixed: the value field of a filter had no name for VoiceOver
- Fixed: a favorite on the top level was missing from the page tree in the sidebar
- "Über Folio" shows the version, copyright, license and a link to the repository

## 0.2.0 · Preview, December 23, 2026

First version meant for download. Use test notes only for now: syncing through iCloud Drive between two Macs and the import of a real Notion export have not been tested.

- Editor with headings, lists, tasks, toggles, quotes, callouts, code, tables, images and files
- Databases with table, board and calendar, filters, sorting, relations and rollups
- Page links, backlinks, search, favorites and trash
- Import from Notion ("Markdown & CSV") and Markdown folders, export as Markdown
- Conflict copies instead of overwriting when a page changes elsewhere, local backups with cleanup on request
- Usable with VoiceOver by names, roles and actions; not yet checked by listening

License: [PolyForm Noncommercial 1.0.0](LICENSE.md).

The app is not notarized. See "Install" in the [README](README.md) for the first launch.
