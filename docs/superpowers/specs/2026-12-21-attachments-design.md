# File attachments
**Status:** implemented on December 21, 2026. Second part of stage L.

**Goal:** Keep PDFs, documents and other files on a page. The import takes over linked files.

## Approaches
1. **Copy under `Assets/` (chosen).** The workspace stays complete and travels with iCloud Drive. Costs storage space.
2. Reference to the original location: saves space, but breaks when the file is moved and on the second Mac.

## Behavior
- Attach with `/Datei`, by dragging or by pasting from the Finder, several at once in one undo step.
- A click opens the macOS preview with a read-only copy under the original name. A click therefore never launches an app or script. The copies disappear on quit.
- The name from the page file cannot form a path.
- Copying runs alongside saving pages and does not load the file into memory.
- Import: a link to a file becomes a file block. If it is within a sentence, the text stays and the file follows below. Files that are not mentioned are listed in the report.

**Not included:** editing and writing back, searching the content, cleaning up files that are no longer used.
