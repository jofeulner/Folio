# Paket 2: Datenbanken

**Stand:** freigegeben und umgesetzt am 21.12.2026, Ansatz 1.

**Ziel:** Strukturierte Listen wie in Notion für eine Person: Lesestoff, Projekte, Aufgaben. Eine Datenbank, mehrere Ansichten auf dieselben Einträge.

**Nicht-Ziele in diesem Paket:** Teamfunktionen, Formeln, Verknüpfungen zwischen Datenbanken und Rollups (Paket 3), CSV-Import (Paket 4), Kalender, Galerie und Zeitachse.

## Verhalten
- Anlegen über `/Datenbank` oder das Plus der Seitenleiste. Eine Datenbank ist eine eigene Seite, im Text steht ein Verweis darauf.
- **Tabelle:** Zellen direkt bearbeiten, Spalten anlegen, umbenennen, umsortieren, ausblenden und in der Breite ändern.
- **Board:** Spalten nach einer Auswahl-Eigenschaft, Karten ziehen ändert den Wert. Eine Spalte „Ohne Wert“ fängt den Rest auf.
- Jeder Eintrag ist eine vollwertige Seite mit Eigenschaften über dem Text.
- Eigenschaften: Text, Zahl, Auswahl, Mehrfachauswahl, Datum, Kontrollkästchen, Link.
- Je Ansicht gespeichert: Name, Art, sichtbare Spalten, ein Sortierkriterium, Filter (alle Bedingungen müssen zutreffen).
- Einträge erscheinen nicht einzeln in der Seitenleiste, aber in der Suche.
- Markdown-Export schreibt die aktuelle Ansicht als Tabelle.

## Ansätze
1. **Einträge sind Seiten (gewählt).** Je Eintrag eine Datei in `Pages/`, parentID zeigt auf die Datenbank. Speichern, Konfliktkopien, Papierkorb, Sicherung und Suche gelten unverändert. Preis: viele kleine Dateien.
2. **Alles in einer Datei.** Einfacher und schneller zu laden, aber zwei Macs, die verschiedene Zeilen ändern, erzeugen immer einen Konflikt der ganzen Datenbank.
3. **SQLite.** Schnell bei sehr vielen Einträgen, verträgt sich aber schlecht mit iCloud Drive und ist nicht mehr als Text lesbar.

## Format v3
- Seite mit `database`: Eigenschaften (stabile ID, Name, Typ, Auswahlwerte mit ID und Farbe) und Ansichten.
- Eintrag mit `values`: Eigenschafts-ID zu Wert. Umbenennen einer Spalte ändert deshalb keinen Eintrag.
- Nur Datenbanken und Einträge werden als v3 geschrieben, normale Seiten bleiben v2.
- Löschen einer Spalte entfernt sie nur aus dem Schema. Die Werte bleiben dauerhaft in den Einträgen. Der Entwurf wollte sie beim nächsten Speichern entfernen. Das wäre gefährlich, wenn ein Eintrag vor der neuen Spalte synchronisiert wird.
- Typwechsel wandelt um, was passt. Passt etwas nicht, nennt Folio vorher die Zahl der Einträge und fragt nach. Die alten Werte bleiben in den Dateien und werden nur nicht angezeigt.
- Die gewählte Ansicht steht nicht in der Datei, sonst entstünden beim Umschalten Konflikte.

## Bekannte Grenze
Ändern zwei Macs offline gleichzeitig das Schema, entsteht eine Konfliktkopie der Datenbankseite. Die Einträge bleiben beim Original.

## Prüfung
Rundlauf und Ablehnung ungültiger Werte, Filter und Sortierung, Umbenennen und Löschen von Spalten, Konflikt in Schema und Eintrag, Ziehen im Board, Ladezeit mit 1.000 synthetischen Einträgen.
