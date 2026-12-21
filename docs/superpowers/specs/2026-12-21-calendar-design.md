# Kalenderansicht
**Stand:** umgesetzt am 21.12.2026. Dritter Teil von Etappe L.

**Ziel:** Einträge einer Datenbank an ihrem Datum sehen, anlegen und verschieben.

## Ansätze
1. **Eigene Monatsansicht in SwiftUI (gewählt).** Zeigt Einträge im Tag, passt zu Filtern, Sortierung und Farben der übrigen Ansichten.
2. Kalender von macOS (`DatePicker`, `NSDatePicker`): fertig, kann aber keine Einträge im Tag zeigen und nichts ablegen.

## Verhalten
- Dritte Ansicht neben Tabelle und Board. Unter „Eigenschaften“ wählt man, welche Datumsspalte gilt. Ohne Wahl gilt die erste, ohne Datumsspalte bietet die Ansicht an, eine anzulegen.
- Klick auf den freien Platz eines Tages legt dort einen Eintrag an, der Titel ist gleich im Tag zu tippen. Ist noch ein Titel offen, übernimmt der Klick nur diesen.
- Klick auf einen Eintrag öffnet ihn. Ziehen auf einen anderen Tag setzt das Datum, ⌘Z nimmt es zurück. Dasselbe geht über das Kontextmenü („Auf heute setzen“, „Datum entfernen“).
- Einträge ohne Datum stehen rechts in einer Liste. Von dort zieht man sie auf einen Tag, und umgekehrt. Ist die Liste leer, verschwindet sie.
- Die Farbe kommt von der ersten sichtbaren Auswahl. Der Hinweis unter dem Mauszeiger zeigt alle sichtbaren Eigenschaften.
- Passen nicht alle Einträge in den Tag, öffnet „n weitere“ die ganze Liste.
- Der Wochenanfang folgt den Einstellungen des Macs. Der aufgeschlagene Monat gilt bis zum Beenden und wird nicht gespeichert.

**Nicht enthalten:** Zeiträume und Uhrzeiten, weil Folio nur einzelne Tage speichert. Wochenansicht, Erinnerungen, Abgleich mit der Kalender-App.
