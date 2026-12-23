# Selecting several blocks
**Status:** implemented on December 21, 2026. Last part of stage L.

**Goal:** Select several blocks and copy, delete or move them together. Copying keeps the formatting.

## Approaches
1. **Select whole blocks (chosen), as in Notion.** Within a block, text is still selected; beyond it, whole blocks. Works the same way for images, tables and files.
2. A single text view for the whole page: free selection mid-sentence across blocks, but a new editor with a high risk for existing features.

## Behavior
- **Mouse:** Drag from one block to another. To the right of the text, dragging starts with whole blocks right away. ⇧ click extends.
- **Keyboard:** ⇧↑ and ⇧↓ at the edge of the text, Esc for the current block, ⌘A twice for all. Arrow keys move, Return or Esc leads back into the text.
- **Commands:** ⌘C, ⌘X, ⌘V (inserts below), delete, ⌘D, Tab and ⇧Tab, ⇧⌘↑ and ⇧⌘↓. On the grip of a selected block, menu and dragging apply to all. Every command is one step for ⌘Z.
- Children always belong to the selection, including collapsed ones.
- Letters do not replace the selection, so that a typo does not delete paragraphs.
- **Pasteboard:** Folio stores the blocks completely, other apps get Markdown. A piece of text also keeps its formatting and links when pasted into Folio. Images and files from another folder do not come along; Folio points this out.

**Not included:** selection mid-sentence across several blocks, color or type for several blocks at once, starting to drag in the page title or far outside the text column.
