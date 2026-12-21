# Gestaltung
Native Mac-App, deren Aufbau und Anmutung sich an Notion orientieren. Name, Logo und Grafiken von Notion werden nicht verwendet. Systemschrift, SF Symbols, automatischer Dunkelmodus. Farben und Maße stehen in `Sources/Folio/Theme.swift`.

- Seitenleiste 220–320 pt in warmem Grau, ausblendbar mit ⌘\: Ordnername, Suche, Neue Seite, Favoriten, Seitenbaum, Papierkorb. Beim Überfahren erscheinen Pfeil, Aktionen und Plus.
- Kopfzeile mit Brotkrumen, Speicherstatus, Favorit und Seitenaktionen. Status immer in Text: „Speichert …“, „Lokal gespeichert“, „Konflikt“ oder „Speichern fehlgeschlagen“. Fehler bleiben auf der Seite sichtbar und bieten eine Aktion.
- Seite mit optionalem Titelbild (210 pt) und Emoji-Symbol. Textspalte 708 pt, mittig, links daneben 54 pt für Plus und Griff.
- Titel 40 pt fett, Überschriften 30, 24 und 20 pt, Fließtext 16 pt, Code 13,5 pt.
- Neun Farben plus Standard, jeweils für Text und Hintergrund, abgestimmt für hell und dunkel.
- Slash-Menü per Pfeiltasten, Return und Escape bedienbar. Formatleiste schwebt über markiertem Text.
- Alle Symbole mit VoiceOver-Beschriftung. Fokus sichtbar halten. Reduzierte Bewegung respektieren.
- Keine Oberfläche für Teamarbeit: keine Freigaben, Kommentare, Gäste oder Avatare.
