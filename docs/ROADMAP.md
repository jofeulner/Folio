# Roadmap
Features are built one at a time. Each is tested and documented before the next one starts.

## 0.2 · Preview
Editor, databases, links, import, conflict copies and local backups. See the [changelog](../CHANGELOG.md). Do not advertise Folio as syncable before the tests on two Macs in [TESTING.md](TESTING.md) pass.

## 0.3 · Planned, in this order
1. **Version history:** view earlier versions of a page from the existing local backups and restore them. *Done.*
2. **Find on page** with ⌘F. *Done.*
3. **Duplicate pages** including subpages and entries, and **templates**, including templates for database entries. *Done.*
4. **List and gallery** as further database views. *Done.*
5. **Several sort criteria, AND/OR filters and totals** below the table.
6. **CSV import and export** for single databases.

Items 3 and 4 use format version 8, item 5 probably needs a new one too. All Macs then need the same Folio version.

## Later
- Formulas, timeline, dates with times and periods, columns, table of contents, databases inside a page, PDF export
- Sandbox, and signing with notarization, which needs a paid Apple developer account
- iPhone and iPad with a shared FolioCore
- Optional AI that runs locally on the Mac

## Limits
- Folio is for one person. Sharing, comments, guests and real-time editing are permanently excluded.
- No server, no account, no telemetry. Therefore no publishing as a website, webhooks or web API.
- Conflicts create copies. The last write never silently wins.
- No automatic deletion and no guarantee of immediate syncing.
- Folio stays a native app without a web or Electron version.
