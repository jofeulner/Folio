# Table in the text
**Status:** implemented on December 21, 2026. First part of stage L.

**Goal:** Write small tables directly in the text. Imported Markdown tables arrive as a table, not as a code block.

## Approaches
1. **Cells with their own ID that act like text blocks in the editor (chosen).** Format bar, links, page links, focus and undo apply without special cases.
2. Cells as child blocks: indenting, moving and numbering would have to exclude cells everywhere.
3. Database without its own pages: too heavy for a note, and every row would be a file.

## Behavior
- `/Tabelle` creates 2 × 3 cells with a header row.
- Tab and ⇧Tab change the cell, Tab in the last one adds a row. Return moves down and leaves the table at the end. Arrow keys change cells at the edge of a cell.
- Insert, move and delete rows and columns. The last one stays; the block can be deleted as a whole.
- Pasted text with tabs is distributed across cells and enlarges the table.
- Export as a Markdown table, line breaks as `<br>`. An empty header row stands for a table without a header.
- Import from 1,000 cells on still as a code block, because every cell is a text view of its own.

**Not included:** column widths, colors for rows, merged cells, images in cells, conversion into a database.
