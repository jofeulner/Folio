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
