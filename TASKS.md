# Tasks
Open work only. Finished features are listed in the [changelog](CHANGELOG.md), planned ones in the [roadmap](docs/ROADMAP.md). Check items off only after a verifiable result, and add the test command for new features.

## Next
- [x] Version history: view and restore earlier versions of a page
  - Test: `swift test --filter PageVersionTests` and `swift test --filter VersionHistoryTests`
- [x] Find on page with ⌘F
  - Test: `swift test --filter PageMatchTests`, `swift test --filter PageFindTests` and `swift test --filter EditorInteractionTests/find`
- [x] Duplicate pages including subpages and entries
  - Test: `swift test --filter PageDuplicate` and `swift test --filter WorkspaceModelTests`
- [x] Templates for pages and database entries, with format version 8
  - Test: `swift test --filter Template` and `swift test --filter templatesAppear`
- [x] List and gallery as further database views
  - Test: `swift test --filter listAndGallery` and `swift test --filter galleryShows`
- [x] Several sort criteria, AND/OR filters and totals below the table
  - Test: `swift test --filter DatabaseTests` and `swift test --filter totalsAndCriteria`
- [x] CSV import and export for single databases
  - Test: `swift test --filter CSV`

## Before Folio is advertised as syncable
- [ ] Tests 3 and 4 from [TESTING.md](docs/TESTING.md) on two Macs with a test folder in iCloud Drive, both with the same Folio version. Block the release if text is lost.
- [ ] Two Macs changing the same database entry
- [ ] iCloud files that are not downloaded yet, and unresolved iCloud versions. Both are only simulated or not tested at all.

## Open checks by hand
- [ ] Tests 1 and 2 from [TESTING.md](docs/TESTING.md) on one Mac
- [ ] First launch of a downloaded copy on another Mac, including an Intel Mac
- [ ] Xcode interface: open the project, run with ⌘R, icon in the Dock, German system menus in the app bundle
- [ ] Import: a real Notion export, file choice, list of warnings, cancelling, a full disk while unpacking
- [ ] VoiceOver turned on (⌘F5): long page, rotor, `/` and `@`, search, database cells, calendar, import, storage cleanup, dialogs
- [ ] Editor: dragging blocks, pages and image files, image from the clipboard, color, convert and language menus, link dialog, emoji and cover choice, context menu, search window, light mode, window buttons with the sidebar hidden, dead keys and input methods
- [ ] Block selection: dragging with a real mouse including scrolling at the page edge, dragging by the grip, pasting into other apps
- [ ] Long pages: scrolling with trackpad and scroll bar, selecting over several screen heights
- [ ] Databases: dragging cards, column widths and calendar entries, "Ohne Datum" list, choosing the date property, select, date, filter and property menus, scrolling with 1,000 entries
- [ ] Tables in the text: row and column menus, pasting from Numbers or Excel, scrolling wide tables
- [ ] Files: choice, dragging and pasting from the Finder, preview, "Sichern unter …", large files
- [ ] Version history: menu item, choosing with mouse and arrow keys, a page with many versions, VoiceOver
- [ ] Find on page: ⌘F, ⌘G and ⇧⌘G, Return and Shift-Return, Escape, light mode, wide tables, VoiceOver
- [ ] Duplicate: menu item in the sidebar, page and database, a database with many entries
- [ ] Templates: all menus, creating from the sidebar, the database and the notice, dragging pages into a template, dark mode, VoiceOver
- [ ] List and gallery: context menu, keyboard, large photos, images not yet loaded from iCloud, scrolling with 1,000 entries, VoiceOver
- [ ] Sorting, filters and totals: choosing in the popovers and the totals menu, hover below the columns, 1,000 entries
- [ ] CSV: both dialogs, opening an export in Excel and Numbers, importing a file saved by Excel and Numbers
- [ ] "Über Folio": appearance and both links
- [ ] Storage cleanup: menu item, confirmation, "Im Finder zeigen", the real trash, iCloud Drive
- [ ] Dialogs and notices: folder and save dialogs, quitting with a save error, quitting during an import or while files are copied, notices without an open page

## Watch
- `arrowKeysCrossTheVisibleEdge` failed once in a full Xcode run because focus had not reached the next block in time. It could not be reproduced. The test now waits longer; if it fails again, look for a real focus bug.

## Last verified state
December 23, 2026, macOS 27.3, Xcode 27.3, Swift 6.4.4: `swift build`, `swift test` and the build and tests of the Xcode project without errors. The Release app launched with an empty test folder and initialized it.

Images of the interface: `FOLIO_SNAPSHOT_DIR=/path swift test --filter EditorInteractionTests`
