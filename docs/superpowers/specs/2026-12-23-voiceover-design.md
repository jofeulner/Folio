# VoiceOver
**Status:** implemented on December 23, 2026. Third part of stage M. Not yet listened to with real VoiceOver.

**Goal:** Everything that works with the mouse or by sight can also be reached and understood with VoiceOver.

## Behavior
- Every block has two stops: its text and "Blockaktionen: …" with the beginning of the text. Inserting below and moving are separate actions there, which is why the plus button is hidden.
- Headings are in the rotor. Jumping also scrolls to rows that are currently not created.
- With `/`, `@` and in search, focus stays in the text. Folio announces the choice, such as "Aufgabe, 5 von 17".
- Save errors and conflicts are announced, normal saving is not.
- Page actions can be reached on every row of the sidebar, even without the mouse pointer.
- Empty cells of a database are called "Leer", the search field has a name, divider and save status have a role, the number of a list belongs to the text.

## Verification
The tests read the tree that VoiceOver also gets: every control with a name, none without a role, in the editor, database views and cleanup dialog. How it sounds, how fluidly one moves and whether announcements overlap can only be shown by the manual check.
