# Dateianhänge
**Stand:** umgesetzt am 21.12.2026. Zweiter Teil von Etappe L.

**Ziel:** PDF, Dokumente und andere Dateien auf einer Seite ablegen. Der Import übernimmt verlinkte Dateien.

## Ansätze
1. **Kopie unter `Assets/` (gewählt).** Der Workspace bleibt vollständig und wandert mit iCloud Drive mit. Kostet Speicherplatz.
2. Verweis auf den ursprünglichen Ort: spart Platz, bricht aber beim Verschieben und auf dem zweiten Mac.

## Verhalten
- Anhängen über `/Datei`, Ziehen oder Einfügen aus dem Finder, mehrere auf einmal in einem Widerrufen-Schritt.
- Klick öffnet die Vorschau von macOS mit einer schreibgeschützten Kopie unter dem ursprünglichen Namen. Ein Klick startet deshalb nie ein Programm oder Skript. Die Kopien verschwinden beim Beenden.
- Der Name aus der Seitendatei kann keinen Pfad bilden.
- Das Kopieren läuft neben dem Speichern von Seiten und lädt die Datei nicht in den Speicher.
- Import: Ein Link auf eine Datei wird zum Dateiblock. Steht er im Satz, bleibt der Text und die Datei folgt darunter. Nicht genannte Dateien stehen im Bericht.

**Nicht enthalten:** Bearbeiten und Zurückschreiben, Suche im Inhalt, Aufräumen nicht mehr genutzter Dateien.
