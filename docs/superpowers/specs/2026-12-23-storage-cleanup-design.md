# Storage cleanup
**Status:** implemented on December 23, 2026. First part of stage M.

**Goal:** Make growing backups and unused files visible and remove them on request.

## Approaches
1. **On demand only (chosen).** Fits the rule "No automatic deletion".
2. Thin out automatically: more convenient, but contradicts the specification.
3. Back up less often: deletes nothing, but loses intermediate states.

## Behavior
- Backups: all from the last 24 hours stay, before that the newest per page and day (UTC). The rest is deleted permanently. Rescue copies, other workspaces and foreign files stay untouched.
- A file is only unused if Folio named it, it has been in the folder for at least 7 days, and neither pages (including those in the trash) nor drafts, undo steps or the pasteboard mention it. It goes to the macOS trash.
- If a page is unreadable, not downloaded or in conflict, no file is reported as unused.
- The store checks again immediately before deleting.

**Limitations:** Changes that are still on another Mac are unknown. Backups do not count as use, so an old backup can mention a removed file.
