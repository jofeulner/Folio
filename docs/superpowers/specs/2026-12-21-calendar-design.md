# Calendar view
**Status:** implemented on December 21, 2026. Third part of stage L.

**Goal:** See, create and move the entries of a database by their date.

## Approaches
1. **Own month view in SwiftUI (chosen).** Shows entries within the day and matches the filters, sorting and colors of the other views.
2. macOS calendar (`DatePicker`, `NSDatePicker`): ready-made, but cannot show entries within a day or accept drops.

## Behavior
- Third view next to table and board. Choose under "Eigenschaften" which date property applies. Without a choice the first one applies; without a date property the view offers to create one.
- Clicking the free space of a day creates an entry there, and its title can be typed right in the day. If another title is still being edited, the click only commits that one.
- Clicking an entry opens it. Dragging it to another day sets the date, ⌘Z reverts it. The same is possible through the context menu ("Auf heute setzen", "Datum entfernen").
- Entries without a date are listed on the right. They can be dragged from there to a day and back. If the list is empty, it disappears.
- The color comes from the first visible select property. The tooltip shows all visible properties.
- If not all entries fit into the day, "n weitere" opens the full list.
- The start of the week follows the settings of the Mac. The displayed month applies until quitting and is not saved.

**Not included:** periods and times, because Folio only stores single days. Week view, reminders, syncing with the Calendar app.
