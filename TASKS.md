# Progress
Only check items off after a verifiable result. Add the test command and open items for each stage.

- [x] A · Swift package, launchable window, temporary test workspace, Codable round trip
  - Test: `swift test --filter PageCodecTests`
- [x] B · Folder choice, new page, title and text, save atomically and reopen
  - Test: `swift test --filter FileWorkspaceStoreTests` and `swift test --filter WorkspaceModelTests`
  - Open: check the folder dialog and the warning when quitting with a save error by hand
- [x] C · Tasks, headings, slash menu and keyboard focus
  - Test: `swift test --filter EditorInteractionTests`
  - Open: real keyboard with umlaut dead keys, VoiceOver, light mode
- [x] D · Subpages, search and Markdown export
  - Test: `swift test --filter PageLogicTests` and `swift test --filter WorkspaceModelTests`
  - Open: check the context menu, search window and save dialog by hand
- [x] E · File coordination, external changes, rescue copies and conflict tests
  - Test: `swift test --filter FileWorkspaceStoreTests` and `swift test --filter WorkspaceModelTests`
  - Open: iCloud placeholders are only simulated, unresolved NSFileVersion conflicts have not been tested at all
- [x] F · README with build instructions, limitations and test log
- [ ] G · Manual sync on two Macs, including an offline conflict
- [x] H · Package 1: editor and pages in the style of Notion, without team features ([design](docs/superpowers/specs/2026-12-21-notion-editor-design.md))
  - Test: `swift test` (mouse clicks run in a transparent window)
  - Images of the interface: `FOLIO_SNAPSHOT_DIR=/path swift test --filter EditorInteractionTests`
  - Open, by hand: dragging blocks, pages and image files, image from the clipboard, color and convert menus, link dialog, emoji and cover choice, window buttons with the sidebar hidden, VoiceOver, dead keys in formatted text
- [x] Code block with language choice and syntax highlighting
  - Test: `swift test --filter SyntaxHighlighterTests` and `swift test --filter EditorInteractionTests`
  - Open: check the language menu by hand
- [x] I · Package 2: databases with table and board ([design](docs/superpowers/specs/2026-12-21-databases-design.md))
  - Test: `swift test --filter DatabaseTests`, `swift test --filter DatabaseModelTests`, `swift test --filter EditorInteractionTests`
  - Measurement: loading 1,000 synthetic entries 0.6 s, sorting 3 ms (debug build). Scrolling with this many entries was not measured.
  - Open, by hand: dragging cards, dragging column widths, select, date, filter and property menus, VoiceOver
- [x] J · Package 3: relations and backlinks ([design](docs/superpowers/specs/2026-12-21-links-design.md))
  - Test: `swift test --filter PageLinksTests`, `swift test --filter RelationTests`, `swift test --filter LinkModelTests`, `swift test --filter DatabaseModelTests`, `swift test --filter EditorInteractionTests`
  - Measurement (debug build): backlinks across 1,000 pages 8 ms, rollups over 1,000 linked entries 4 ms
  - Tried by hand on December 21, 2026 without anything conspicuous. VoiceOver has not been confirmed separately.
- [x] K · Package 4: import from Notion and Markdown ([design](docs/superpowers/specs/2026-12-21-import-design.md))
  - Test: `swift test --filter ImportTests`, `swift test --filter ImportModelTests`, `swift test --filter EditorInteractionTests`
  - Measurement (debug build): reading 1,000 pages 1.8 s, writing 1.3 s
  - Open, by hand: file choice, list of warnings, cancelling in the dialog, **a real Notion export**. The structure has only been tested with artificial files.
- [x] L · Extensions, in this order
  - [x] Table in the text ([design](docs/superpowers/specs/2026-12-21-text-table-design.md))
    - Test: `swift test --filter TextTableTests` and `swift test --filter EditorInteractionTests`
    - Open, by hand: row and column menus, pasting from Numbers or Excel, scrolling wide tables horizontally, VoiceOver
  - [x] File attachments ([design](docs/superpowers/specs/2026-12-21-attachments-design.md))
    - Test: `swift test --filter FileWorkspaceStoreTests`, `swift test --filter WorkspaceModelTests`, `swift test --filter ImportTests`
    - Open, by hand: file choice, dragging and pasting from the Finder, preview window, "Sichern unter …", large files, files in iCloud that are not downloaded yet
  - [x] Calendar view for databases ([design](docs/superpowers/specs/2026-12-21-calendar-design.md))
    - Test: `swift test --filter DatabaseTests`, `swift test --filter DatabaseModelTests`, `swift test --filter EditorInteractionTests`
    - Open, by hand: dragging entries to another day, out of the "Ohne Datum" list and back, choosing the date property, VoiceOver
  - [x] Selecting across several blocks ([design](docs/superpowers/specs/2026-12-21-block-selection-design.md))
    - Test: `swift test --filter PageLogicTests`, `swift test --filter EditorInteractionTests`
    - Open, by hand: dragging with a real mouse including scrolling at the page edge, dragging selected blocks by the grip, double-clicking and selecting in the text, pasting into other apps, VoiceOver
- [ ] M · Hardening
  - [x] Growing backups and unused files in Assets, on demand only ([design](docs/superpowers/specs/2026-12-23-storage-cleanup-design.md))
    - Test: `swift test --filter StorageCleanupTests`, `swift test --filter StorageModelTests`, `swift test --filter EditorInteractionTests`
    - Open, by hand: menu item, confirmation dialogs, "Im Finder zeigen", the real trash (tests use a test folder), behavior in iCloud Drive, VoiceOver
  - [x] Very long pages ([design](docs/superpowers/specs/2026-12-23-long-pages-design.md))
    - Test: `swift test --filter EditorInteractionTests`
    - Measurement (debug build), 1,000 blocks: opening 0.02 s instead of 3 s, per character 9 ms instead of 281 ms
    - Open, by hand: scrolling with trackpad and scroll bar, selecting with the mouse over several screen heights, input methods and dead keys after scrolling away, VoiceOver
  - [ ] VoiceOver ([design](docs/superpowers/specs/2026-12-23-voiceover-design.md))
    - [x] Names, roles, actions, announcements and headings rotor
      - Test: `swift test --filter voiceOver` reads the accessibility tree
    - [ ] Manual check with VoiceOver turned on (⌘F5): go through a long page, rotor, `/` and `@`, search, database cells, import, dialogs
- [x] N · Xcode project with an app bundle, comments and documentation in English
  - Test: `xcodebuild -project Folio.xcodeproj -scheme Folio -destination 'platform=macOS' test`
  - Open: `arrowKeysCrossTheVisibleEdge` failed once in a full Xcode run because focus had not reached the next block in time. It could not be reproduced, not even under load. The test now waits longer; if it fails again, look for a real focus bug.
  - Open, by hand: open the project in the Xcode interface and run it with ⌘R, icon in the Dock, system menus in the app bundle
- [ ] O · Findings of the code and security review on December 23, 2026
  - [x] Database cells no longer overwrite external changes, results of a previous workspace are discarded, failed saves and conflicts of other pages are visible, ZIP archives are measured while unpacking, symbolic links in the workspace are refused
    - Test: `swift test --filter DatabaseModelTests`, `swift test --filter WorkspaceModelTests`, `swift test --filter ImportModelTests`, `swift test --filter ImportTests`, `swift test --filter FileWorkspaceStoreTests`
    - Open, by hand: two Macs changing the same entry, a full disk while unpacking
  - [x] Empty link addresses and incomplete tasks from the pasteboard stay readable; a page that could not be read again is never written
  - [x] Page files with extreme `indent` values are rejected instead of crashing on Tab and Return
  - [x] Fast parsing of many unclosed marks, very long pasted code blocks and many Notion rows with identical titles
  - [x] The Markdown export continues when an image or file is missing and names it
  - [x] Quitting while files are being attached or imported asks first
    - Open, by hand: the dialog itself
  - [x] The conflict copy of an externally deleted page or database can take over its subpages and entries
  - [x] A failed first setup can be repeated in the same folder
  - [x] Second review: unreadable folders in archives are refused and removed, linked `Pages` and `Assets` folders and special files are refused, typed cell text survives a removed or changed column, one reload after an import instead of one per page, failed saves are visible without an open page
    - Open, by hand: notices without an open page

## Last verified state
December 23, 2026, macOS 27.3, Xcode 27.3, Swift 6.4.4: `swift build`, `swift test` and the build and tests of the Xcode project without errors. The Release app launched with an empty test folder and initialized it.
December 21, 2026: app launch checked with a synthetic test folder; a v1 page stayed unchanged when opened.

## Next steps
1. Open manual checks from stage H, plus tests 1 and 2 from docs/TESTING.md on one Mac.
2. Stage G: tests 3 and 4 from docs/TESTING.md on two Macs with a test folder in iCloud Drive. Both Macs need the same Folio version (format v7). Block the release if text is lost.
3. Check the import with a real Notion export.
4. Stage M: check "Speicher aufräumen …" and very long pages by hand, and go through the app once with VoiceOver.
5. Before the release of 0.2.0: first launch of a downloaded copy on another Mac (including an Intel Mac), German system menus in the app bundle. Later: sandbox, and signing with notarization, which needs a paid Apple developer account.
