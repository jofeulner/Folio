# Paket 1: Editor und Seiten im Stil von Notion

**Ziel:** Folio soll den Funktionsumfang von Notion für eine einzelne Person bieten. Alle Daten bleiben im gewählten Ordner, lokal oder in iCloud Drive. Reihenfolge der Pakete: 1 Editor und Seiten, 2 Datenbanken, 3 Verknüpfungen, 4 Import und Ausbau.

**Nicht-Ziele:** Teamarbeit jeder Art (Freigaben, Kommentare, Gäste, Live-Bearbeitung), eigener Server, Name, Logo oder Grafiken von Notion.

## Entscheidungen
- **Blockliste flach mit Einrückung** statt verschachtelter Kinder. Teilen, Verschieben und Konfliktvergleich bleiben einfach. Unterblöcke sind die folgenden, tiefer eingerückten Blöcke.
- **Formatierung als Bereiche** (`marks`) neben reinem Text. Suche und fremde Werkzeuge lesen den Text weiterhin direkt.
- **Format v2 mit träger Übernahme:** v1-Seiten werden gelesen und erst beim ersten Bearbeiten als v2 geschrieben, nach der üblichen Sicherung.
- **Rückgängig je Seite** im Modell statt je Textfeld, damit ⌘Z auch Blockoperationen erfasst.
- **Papierkorb als Feld** `trashedAt`. Endgültig gelöscht wird nur auf ausdrücklichen Befehl und nach einer lokalen Sicherung.
- **Bilder** liegen unter `Assets/` und werden nie automatisch gelöscht.

## Gestaltung
Graue Seitenleiste, weiße Schreibfläche (dunkel entsprechend), Brotkrumen, Titelbild und Emoji-Symbol, 708 pt Textbreite, Griff und Plus links vom Block, schwebende Formatleiste, zehn Text- und Hintergrundfarben.

## Bekannte Grenze
Text lässt sich nicht über mehrere Blöcke hinweg markieren.
