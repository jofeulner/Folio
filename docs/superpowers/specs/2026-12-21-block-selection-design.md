# Mehrere Blöcke markieren
**Stand:** umgesetzt am 21.12.2026. Letzter Teil von Etappe L.

**Ziel:** Mehrere Blöcke auswählen und zusammen kopieren, löschen oder verschieben. Beim Kopieren bleibt die Formatierung.

## Ansätze
1. **Ganze Blöcke markieren (gewählt), wie in Notion.** Innerhalb eines Blocks wird weiter Text markiert, darüber hinaus ganze Blöcke. Funktioniert für Bilder, Tabellen und Dateien genauso.
2. Ein einziges Textfeld für die ganze Seite: freie Markierung mitten im Satz über Blöcke hinweg, dafür ein neuer Editor mit hohem Risiko für vorhandene Funktionen.

## Verhalten
- **Maus:** Aus einem Block in einen anderen ziehen. Rechts neben dem Text beginnt das Ziehen gleich mit ganzen Blöcken. ⇧Klick erweitert.
- **Tastatur:** ⇧↑ und ⇧↓ am Rand des Texts, Esc für den aktuellen Block, zweimal ⌘A für alle. Pfeiltasten wandern, Return oder Esc führt zurück in den Text.
- **Befehle:** ⌘C, ⌘X, ⌘V (fügt darunter ein), Löschen, ⌘D, Tab und ⇧Tab, ⇧⌘↑ und ⇧⌘↓. Am Griff eines markierten Blocks gelten Menü und Ziehen für alle. Jeder Befehl ist ein Schritt für ⌘Z.
- Unterblöcke gehören immer dazu, auch zugeklappte.
- Buchstaben ersetzen die Markierung nicht, damit ein Tippfehler keine Absätze löscht.
- **Zwischenablage:** Folio legt die Blöcke vollständig ab, andere Programme bekommen Markdown. Auch ein Textausschnitt behält beim Einfügen in Folio Formatierung und Verweise. Aus einem anderen Ordner kommen Bilder und Dateien nicht mit, Folio weist darauf hin.

**Nicht enthalten:** Markierung mitten im Satz über mehrere Blöcke, Farbe oder Typ für mehrere Blöcke zugleich, Beginn des Ziehens im Seitentitel oder weit außerhalb der Textspalte.
