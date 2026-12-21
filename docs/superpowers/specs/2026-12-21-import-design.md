# Paket 4: Import aus Notion und Markdown

**Stand:** freigegeben und umgesetzt am 21.12.2026, Ansatz 1.

**Ziel:** Vorhandene Notizen in einem Schritt nach Folio holen, aus einem Notion-Export oder aus einem Ordner mit Markdown-Dateien, etwa aus Obsidian. Die Quelle bleibt unverändert, nichts geht stillschweigend verloren.

**Nicht-Ziele:** Laufender Abgleich mit der Quelle, Verbindung zum Notion-Konto, HTML- und PDF-Exporte, einzelne CSV-Dateien ohne Notion, Kommentare. „Ausbau“ aus dem Paketnamen ist damit nicht abgedeckt und bekommt einen eigenen Entwurf.

## Ablauf

```
Ablage > Importieren …        (⇧⌘I, auch im Plus neben „Seiten“)
  1. ZIP-Datei, Ordner oder einzelne .md-Dateien wählen
  2. Vorschau:

     Notion-Export „Export-2026.zip“
     142 Seiten · 3 Datenbanken · 38 Bilder
     ⚠ 4 Dateien werden nicht übernommen   [anzeigen]
                          [Abbrechen]  [Importieren]

  3. Fortschritt mit Abbrechen
  4. Eine neue Seite „Import 21.12.2026“ mit allem darunter
     und einem Bericht als Text
```

- Vor dem Klick auf „Importieren“ schreibt Folio nichts in den Workspace.
- Alles landet unter einer neuen Seite. Vorhandene Seiten werden nie geändert oder zusammengeführt. Wer den Import nicht behalten will, legt diese eine Seite in den Papierkorb.
- Ein zweiter Import derselben Quelle legt alles noch einmal an.
- Bricht der Import ab oder scheitert er, bleibt das bis dahin Übernommene unter der Importseite. Der Bericht nennt die Stelle.

## Was übernommen wird

| Quelle | In Folio |
|---|---|
| Überschriften, Listen, Aufgaben, Zitate, Code, Trennlinien | dieselben Blöcke, mit Einrückung |
| Fett, kursiv, durchgestrichen, Code, Weblinks | Formatierung |
| Bilder neben den Dateien | Bildblöcke, Kopie unter `Assets/` |
| Links zwischen den Dateien, `[[Titel]]` | Seitenverweise mit Rückverweisen |
| Ordner (Markdown), Unterseiten (Notion) | Seitenbaum |
| Hinweisboxen von Notion (`<aside>`) | Hinweisblöcke |
| Datenbanken von Notion (CSV mit Eintragsdateien) | Datenbanken, jeder Eintrag eine Seite |
| YAML-Kopf (Obsidian) | `title` als Titel, der Rest bleibt als Codeblock am Seitenanfang |
| Tabellen im Text | Codeblock mit dem Originaltext, denn Folio hat noch keinen Tabellenblock |
| Andere Anhänge, etwa PDF | nicht übernommen, der Name bleibt im Text und steht im Bericht |

**Datenbanken:** Eine CSV-Datei nennt keine Spaltentypen. Folio leitet Zahl, Datum, Kontrollkästchen, Link und Auswahl nur ab, wenn alle Werte der Spalte passen, sonst wird es Text. Der Typ lässt sich danach ändern. Verknüpfungen, Auswertungen und Formeln werden Text mit dem exportierten Wert. Ansichten und Filter stehen nicht im Export.

**Beschriftete Links:** Ein Seitenverweis zeigt in Folio immer den Titel. Weicht die Beschriftung ab, bleibt sie davor stehen: „siehe hier (Umzug)“.

**Auswahl** wird eine Spalte nur, wenn sich kurze Werte im Schnitt mindestens einmal wiederholen. Daten mit Uhrzeit bleiben Text, weil Folio nur Tage speichert.

## Ansätze
1. **Dateien lesen, erst planen, dann schreiben (gewählt).** Der Import baut im Speicher einen vollständigen Plan aus Seiten, Bildern und Warnungen. Die Vorschau zeigt ihn, erst danach wird geschrieben. Beide Quellen nutzen denselben Weg, Notion ergänzt nur IDs in Dateinamen, CSV und Hinweisboxen. ZIP-Dateien entpackt das mitgelieferte macOS-Werkzeug in einen temporären Ordner.
2. **Direkt über die Notion-Schnittstelle.** Liefert Spaltentypen und Verknüpfungen genauer. Braucht aber einen Zugangsschlüssel und Netz, und Folio soll keine Zugangsdaten verwalten.
3. **HTML-Export von Notion.** Enthält mehr Gestaltung, ist aber aufwendig zu lesen und hilft bei Markdown nicht.

## Sicherheit und Daten
- Pfade aus Archiven und Links dürfen nicht aus dem gewählten Ordner hinausführen. Symbolische Links werden übersprungen.
- Obergrenzen für Dateigröße und entpackte Größe schützen vor beschädigten Archiven. Überschreitungen stehen im Bericht.
- Das Dateiformat ändert sich nicht. Temporäre Dateien werden nach dem Import gelöscht.
- Kein Netzzugriff: Bilder mit Webadresse bleiben Links.

## Prüfung
- Automatisch mit künstlichen Exporten: Seitenbaum, Umlaute in Pfaden, doppelte Titel, Links in beide Richtungen, Bilder, Datenbanken mit und ohne Werte, defekte Dateien, Abbruch, Ausbruch aus dem Ordner. Die Quelle ist danach Byte für Byte unverändert.
- Ein Import von 1.000 Seiten wird gemessen.
- **Unsicher:** Notion beschreibt den Aufbau des Exports nicht vollständig. IDs in Dateinamen und `_all.csv` sind nur durch fremde Werkzeuge belegt. Ein echter Export muss deshalb von Hand geprüft werden, durch den Nutzer in der App.

## Reihenfolge
Teil A: Markdown-Ordner mit Vorschau und Bericht. Teil B: Notion-Export samt Datenbanken. Die App bleibt nach jedem Teil startbar.
