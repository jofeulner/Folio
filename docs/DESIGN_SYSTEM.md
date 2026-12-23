# Design
Native Mac app whose structure and feel are modeled on Notion. Notion's name, logo and graphics are not used. System font, SF Symbols, automatic dark mode. Colors and dimensions are defined in `Sources/Folio/Theme.swift`.

- Sidebar 220–320 pt in warm gray, can be hidden with ⌘\: folder name, search, new page, favorites, page tree, trash. Arrow, actions and plus button appear on hover.
- Top bar with breadcrumbs, save status, favorite and page actions. Status always as text: "Speichert …", "Lokal gespeichert", "Konflikt" or "Speichern fehlgeschlagen". Errors stay visible on the page and offer an action.
- Page with an optional cover (210 pt) and emoji icon. Text column 708 pt, centered, with 54 pt to its left for the plus button and grip.
- Title 40 pt bold, headings 30, 24 and 20 pt, body text 16 pt, code 13.5 pt.
- Nine colors plus default, each for text and background, tuned for light and dark mode.
- Slash menu operable with arrow keys, Return and Escape. The format bar floats above selected text.
- All icons have VoiceOver labels. Keep focus visible. Respect reduced motion.
- No interface for teamwork: no sharing, comments, guests or avatars.
