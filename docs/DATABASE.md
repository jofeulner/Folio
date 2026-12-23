# Persistenzformat v7
Nur Datenbanken mit einer Kalenderansicht werden als schemaVersion 7 geschrieben, alle anderen Seiten behalten ihre Version. Einträge ändern ihr Format nicht. Ältere Folio-Stände zeigen v7-Seiten als unbekannte Version an und lassen sie unverändert.

- **views**: `layout` kann auch `calendar` sein. `dateBy` nennt optional die Datumsspalte, sonst gilt die erste.

## Persistenzformat v6
Nur Seiten mit einem Dateiblock werden als schemaVersion 6 geschrieben, alle anderen behalten ihre Version. Ältere Folio-Stände zeigen v6-Seiten als unbekannte Version an und lassen sie unverändert.

- Blocktyp **file**: `text` ist der ursprüngliche Dateiname, `asset` der Name unter `Assets/`, `fileSize` optional die Größe in Byte. Ohne `asset` ist noch keine Datei gewählt.
- Folio löscht Dateien unter `Assets/` nie von selbst. Ungenutzte legt es nur nach Bestätigung in den Papierkorb von macOS.

## Persistenzformat v5
Nur Seiten mit einer Tabelle im Text werden als schemaVersion 5 geschrieben, alle anderen behalten ihre Version. Ältere Folio-Stände zeigen v5-Seiten als unbekannte Version an und lassen sie unverändert.

- Blocktyp **table** mit dem Feld `table`: `rows` ist eine Liste von Zeilen, jede Zeile eine Liste von Zellen `{"id", "text", "marks"}`. Dazu optional `headerRow` und `headerColumn`.
- Alle Zeilen haben gleich viele Zellen, mindestens eine. Zellen-IDs sind auf der Seite eindeutig, auch gegenüber Blöcken.

## Persistenzformat v4
Nur Datenbanken mit Verknüpfung, Gegenspalte oder Auswertung und Einträge mit Verknüpfungen werden als schemaVersion 4 geschrieben. Alle anderen Seiten bleiben v2 oder v3. Ältere Folio-Stände zeigen v4-Seiten als unbekannte Version an und lassen sie unverändert.

- **relation**: `databaseID` nennt die Zieldatenbank. Der Wert im Eintrag ist `{"relation": [IDs]}`. IDs fehlender Einträge bleiben erhalten.
- **reverse**: `databaseID` und `relationID` nennen die Verknüpfung in der anderen Datenbank. Kein Wert in der Datei.
- **rollup**: `relationID` nennt eine Verknüpfung oder Gegenspalte derselben Datenbank, `columnID` eine Zahlenspalte der verknüpften, `function` ist count, sum, average, min oder max. Kein Wert in der Datei.
- **Seitenverweise im Text** brauchen kein neues Format: Markierung `link` mit dem Wert `folio:page/<ID>` über dem zuletzt bekannten Titel. Aktuelle Titel setzt Folio beim Anzeigen ein und schreibt sie erst mit der nächsten Bearbeitung.

## Persistenzformat v3
Nur Datenbanken und Einträge mit Werten werden als schemaVersion 3 geschrieben, alle anderen Seiten bleiben v2. Ältere Folio-Stände zeigen v3-Seiten als unbekannte Version an und lassen sie unverändert.

- **database** macht eine Seite zur Datenbank: `properties` (id, name, kind, options) und `views` (id, name, layout, hidden, widths, groupBy, sort, filters), mindestens eine Ansicht. Einträge sind die Unterseiten, also Seiten mit passender parentID.
- **values** steht im Eintrag: Eigenschafts-ID zu einem Objekt mit genau einem Feld, etwa `{"number": 3}`. Typen: text, number, select (ID), multiSelect (IDs), date (`JJJJ-MM-TT`, ohne Zeitzone), checkbox, url.
- Werte ohne passende Spalte oder mit anderem Typ bleiben erhalten und werden nicht angezeigt.

## Persistenzformat v2
Der Ordner enthält workspace.json (eigenes schemaVersion 1 und eine stabile workspaceID), `Pages/<UUID>.json` je Seite und `Assets/` für Bilder. v1-Seiten werden gelesen und erst beim ersten Bearbeiten als v2 geschrieben, nach der üblichen Sicherung. **Folio 0.1 kann v2-Seiten nicht öffnen**, zeigt sie als unbekannte Version an und lässt sie unverändert.

Felder der Seite zusätzlich zu v1, alle bis auf position optional: icon (Emoji), cover (`{"preset": Name}` oder `{"asset": Dateiname}`), favorite, position (Reihenfolge unter Geschwistern, dann Titel, dann ID), trashedAt (ISO 8601).

Blocktypen: paragraph, heading1, heading2, heading3, task, bulleted, numbered, toggle, quote, callout, code, divider, image, page. Die Liste ist flach, indent gibt die Ebene an. Unterblöcke sind die folgenden, tiefer eingerückten Blöcke. Weitere Felder: marks, checked (nur task), collapsed, color, background, icon, asset, pageID, language (nur code, etwa `swift`; unbekannte Namen bleiben erhalten).

marks sind Bereiche in UTF-16-Einheiten: `{"start": 0, "length": 4, "style": "bold"}`. Stile: bold, italic, underline, strikethrough, code, link, color, background. value enthält bei link die Adresse, bei Farben gray, brown, orange, yellow, green, blue, purple, pink oder red.

Asset-Namen dürfen nicht aus dem Ordner herausführen. Geöffnet werden nur Links mit http, https oder mailto. Bilder löscht Folio nie von selbst.

## Persistenzformat v1
Ein Ordner enthält workspace.json mit schemaVersion 1 und einer stabilen workspaceID (UUID). Unter Pages/ liegt pro Seite eine Datei namens <UUID>.json. Die ID bleibt beim Umbenennen oder Verschieben gleich.

Beispiel für eine Seite

```json
{
  "schemaVersion": 1,
  "id": "032DCA57-A293-4660-830C-E4769E18AD97",
  "parentID": null,
  "title": "Reise",
  "revision": "E8497CA3-519B-497E-98AB-A22EFAFD2256",
  "blocks": [
    {"id":"D65FF334-E018-476B-8BB3-8639F632E488","kind":"heading","text":"Abfahrt"},
    {"id":"A75805E2-B8CE-482B-B32B-33F9C03C0681","kind":"task","text":"Zug buchen","checked":false}
  ]
}
```

Blocktypen paragraph, heading und task. checked nur bei task erforderlich. Arrayposition bestimmt die Reihenfolge. Geschwister nach Titel, dann ID sortieren. Revision bei jedem Speichern als neue UUID erzeugen. Ungültige IDs, Zyklen, unbekannte Versionen oder Blocktypen niemals still verwerfen. Betroffene Dateien unverändert lassen und Fehler anzeigen. Verwaiste Seiten separat anzeigen.

JSON ist die einzige bearbeitete Quelle. Markdown beim Export erzeugen, mit Seitentitel als H1, Überschriften als H2 und Aufgaben als - [ ] bzw. - [x]. Keine parallele Speicherung zweier Wahrheiten. Suche zunächst im Speicher. Spätere Tabellen erhalten ein eigenes Schema und je Datensatz eine Datei.
