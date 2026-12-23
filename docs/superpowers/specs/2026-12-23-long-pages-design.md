# Very long pages
**Status:** implemented on December 23, 2026. Second part of stage M.

**Goal:** Opening and typing stay fluid even on pages with thousands of blocks.

## Measurement
Debug build, mixed block types, window 1000 × 700. Before the change the release build was no faster; the time went into the layout of all rows.

| Blocks | Opening before | after | per character before | after | Return before | after |
|---|---|---|---|---|---|---|
| 200 | 0.33 s | 0.03 s | 52 ms | 7 ms | 88 ms | 11 ms |
| 1,000 | 2.99 s | 0.02 s | 281 ms | 9 ms | 690 ms | 10 ms |
| 3,000 | 19.2 s | 0.02 s | 1,020 ms | 15 ms | 3,480 ms | 12 ms |

## Implementation
- `LazyVStack` only creates rows near the visible area. Text views remember their height per width until the text changes.
- Focus and keyboard selection scroll to rows that currently do not exist.
- If the row with the caret vanishes, `CaretKeeper` holds keyboard focus. The next key press scrolls back, and all input up to then ends up there. When scrolling back, the caret returns silently.
- While dragging with the mouse, the starting row is kept until release.

**Rejected:** comparable rows (`Equatable`), without a measurable effect.

**Limitations:** A selection in the text is lost when its block scrolls out of view, only the caret stays. The length of the scroll bar is estimated. A single very large table is still created completely (1,000 cells: about 1 s).
