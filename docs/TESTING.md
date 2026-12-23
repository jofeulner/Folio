# Test plan
Run swift build and swift test after every stage. After changes to targets, resources or build settings, also run the tests of the Xcode project (⌘U or xcodebuild test). To check the interface, use Xcode or swift run Folio.

## Automated in isolated temporary directories
- Decode the example file from DATABASE.md, encode it again and compare the content. Test Unicode, empty blocks and identical titles.
- Renaming preserves the ID and subpages. Cyclic parent relationships do not lead to an endless tree.
- Broken JSON and unknown schema versions are preserved byte for byte.
- Two stores read the same revision. A writes, then B. A is preserved, B gets a conflict copy.
- Simulate write errors and external deletion. No false success status. Fast typing and switching pages do not lose characters.
- Check the Markdown export with completed and open tasks against the expected text.

## Manual
1. Create a page with a subpage in a new test folder. Check off a task, quit immediately and open again. Compare all content.
2. Check search, keyboard navigation, VoiceOver and dark mode.
3. Create a test page in iCloud Drive on Mac A. Open and change it on Mac B after the download. Check the way back.
4. Change the same page offline on both Macs, reconnect and check whether both texts can be recovered. Block the release if anything is lost.

Record environment, result and open defects for each check. Simulated tests do not replace a real iCloud test.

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
| [Manual tests](#manual) | open |
| iCloud Drive on two Macs | open |

Open items are listed in [TASKS.md](../TASKS.md).

## Images for the README
`FOLIO_SNAPSHOT_DIR=/path swift test --filter rendersReadmeImages` renders them with made-up content. Scale them to a width of 1600 pixels and save them in `docs/images`.
