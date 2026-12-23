# Package 3: Relations and backlinks

**Status:** approved and implemented on December 21, 2026, approach 1 in each case.

**Goal:** Pages link to each other in the text, and every page shows where it is mentioned. Entries of different databases can be linked and evaluated, such as tasks with projects.

**Non-goals:** formulas, graph view, mentioning people or dates, links to individual blocks, custom link text for page links, embedded database views in text pages.

## Part A: Links in the text

```
Siehe @Umz|
      ┌────────────────────────────┐
      │ 📦 Umzug          Projekte │
      │ 📄 Umzugskosten   Finanzen │
      │ +  Seite „Umz“ anlegen     │
      └────────────────────────────┘

📦 Umzug
↙ 2 Rückverweise
    📄 Wochenplan    Siehe Umzug, Kartons bestellen
    📄 Finanzen      Rücklage für Umzug
```

- `@` or `[[` opens the page search at the caret. Arrows, Return and Escape work as in the slash menu. The last row creates a new subpage.
- The link shows the icon and current title, a click opens the page. It behaves like one character: deleting removes it completely.
- The number of backlinks appears below the title. A click expands the list with text excerpts. Without backlinks nothing is shown there. Page blocks of the parent page do not count.
- Targets in the trash appear gray. If a target is missing, the last title remains, because the file may just not be synced yet. Folio never removes links itself.
- The Markdown export writes the title as text.

### Approaches
1. **Link mark with the page ID (chosen).** The text contains the emoji of the page with the last known title, the `link` mark carries `folio:page/<ID>`. Folio inserts the current title when displaying; it is written only with the next edit of the page itself. The text stays readable for search and other tools, renaming changes no other files, the format stays v2. Drawback: until then the file contains the old title.
2. **Placeholder character with an ID.** Always current, but the text is incomplete without Folio, and the format changes.
3. **`[[Title]]` as plain text.** The simplest, but breaks on renaming and with duplicate titles.

## Part B: Linked databases

```
Projekte
 Aa Name      ↗ Aufgaben                      Σ Aufwand
 Umzug        [Kartons bestellen] [Streichen]        12
 Steuer       [Belege sortieren]                      3
```

- **Relation:** new property type with a target database, which may be the same one. The cell opens a search across its entries; several are possible. Clicking a tag on the entry page opens the entry.
- **Reverse direction:** On creation, Folio offers to show a reverse property in the target database. It is computed. Choosing something there changes the linked entry.
- **Rollup:** new property type that calculates over a relation: count, sum, average, smallest and largest value of a number property. Read-only, sortable.
- **Filters** for relations: contains, does not contain, is empty, is not empty.
- Relations also count as backlinks.
- Relation, reverse property and rollup cannot be converted to other types. The draft planned a change without conversion, which would only have produced empty properties.
- Deleting a relation also deletes its reverse property. ⌘Z restores both. The values stay in the entries.

### Approaches
1. **One side stores, the other computes (chosen).** Every change affects one file. The two directions can never contradict each other, not even after an iCloud conflict.
2. **Both sides store.** Faster to look up, but every relation writes two files. If only one arrives, they contradict each other.
3. **A separate file for all relations.** Easy to evaluate, but every change on two Macs hits the same file.

## Data
- Backlinks, reverse properties and rollups are never stored as values in files. Folio computes them from the loaded pages.
- Part A needs no new format. Older builds show a page link as a link that cannot be opened.
- Part B writes databases with the new property types and entries with relations as v4. All other pages keep their version. Older builds show v4 pages as an unknown version and leave them unchanged.

## Order and verification
Part A first, then part B; the app stays launchable after every part. Checked automatically:
- Renaming writes no other file, and the new title appears in the link.
- Links survive a restart, undo, missing targets and conflict copies.
- Both directions of a relation match, even after deleting an entry.
- Rollups without values, with missing entries and with properties that refer to themselves do not lead to endless loops.
- Backlinks with 1,000 pages are measured.
