# Folio

Native Notiz-App für macOS 15 und neuer, geschrieben in Swift 6 und SwiftUI. Notizen liegen als lesbare JSON-Dateien in einem Ordner deiner Wahl. Kein Konto, kein Server, keine Telemetrie, keine externen Abhängigkeiten.

**Stand:** lokale Vorschau mit Editor, Datenbanken, Verweisen und Import im Stil von Notion. Verwende vorerst nur Testnotizen. Der Abgleich über iCloud Drive ist auf echten Geräten noch ungeprüft.

## Bauen und starten

Voraussetzung ist Xcode mit Swift 6.

```sh
swift build
swift test
swift run Folio
```

In Xcode: `Package.swift` öffnen, Schema „Folio“ und „My Mac“ wählen, ⌘R.

Für die Entwicklung lassen sich Ordner direkt angeben:

```sh
swift run Folio --workspace /pfad/zum/testordner --backups /pfad/fuer/sicherungen
```

## Bedienung

Aufbau und Gestaltung orientieren sich an Notion, für eine einzelne Person. Folio steht in keiner Verbindung zu Notion.

| Taste | Wirkung |
|---|---|
| ⌘O | Ordner auswählen |
| ⌘N, ⇧⌘N | Neue Seite, neue Unterseite |
| ⌘K | Suchen, bei markiertem Text Link setzen |
| ⌘\ | Seitenleiste ein- oder ausblenden |
| ⌘Z, ⇧⌘Z | Widerrufen und wiederholen, je Seite, auch für Blockoperationen |
| ⌘S | Sofort sichern (sonst nach 500 ms Ruhe) |
| ⇧⌘E | Seite als Markdown exportieren, Bilder und Dateien daneben im Ordner „…-Dateien“ |
| / im leeren Block | Blocktyp wählen |
| `# `, `## `, `### `, `- `, `1. `, `[] `, `> `, `" `, `---`, ```` ``` ```` | Überschriften, Listen, Aufgabe, Aufklappliste, Zitat, Trennlinie, Code |
| ⌘B, ⌘I, ⌘U, ⇧⌘X, ⌘E | Fett, kursiv, unterstrichen, durchgestrichen, Code |
| Tab, ⇧Tab | Block ein- und ausrücken |
| ⇧⌘↑, ⇧⌘↓, ⌘D | Block verschieben, duplizieren |
| ⇧↑, ⇧↓ am Textrand, Esc, zweimal ⌘A | Ganze Blöcke markieren: Nachbarn, aktuellen, alle |
| ⌘Return | Aufgabe abhaken |
| Return, ⇧Return | Neuer Block, Zeilenumbruch (im Codeblock umgekehrt) |

Im Codeblock wählst du oben links die Programmiersprache (19 zur Auswahl), danach wird der Code eingefärbt. Beim Einfügen und Exportieren von Markdown bleibt die Sprache erhalten. Die Hervorhebung folgt einfachen Regeln und ersetzt keinen Parser.

**Datenbanken** legst du über `/Datenbank` oder das Plus neben „Seiten“ an. Tabelle, Board und Kalender zeigen dieselben Einträge, jede Ansicht hat eigene Filter, Sortierung und sichtbare Spalten. Jeder Eintrag ist eine Seite mit Eigenschaften. Spalten verschiebst, sortierst und änderst du über ihren Kopf. Das Export-Kommando schreibt die aktuelle Ansicht als Markdown-Tabelle.

**Der Kalender** zeigt einen Monat. Ein Klick auf einen Tag legt einen Eintrag an, Ziehen verschiebt ihn. Einträge ohne Datum stehen rechts daneben. Gibt es mehrere Datumsspalten, wählst du unter „Eigenschaften“, welche gilt.

**Tabellen im Text** fügst du mit `/Tabelle` ein, für alles, was keine Datenbank braucht. Tab springt zur nächsten Zelle und legt am Ende eine Zeile an, Return geht eine Zeile tiefer, ⇧Return bricht um. Zeilen und Spalten fügst du über die Leisten am Rand an, die kleinen Griffe an Zeile und Spalte öffnen weitere Aktionen. Kopfzeile und Kopfspalte schaltest du im Menü des Blockgriffs um. Zellen aus Numbers oder Excel lassen sich in eine Zelle einfügen, Markdown-Tabellen direkt in den Text.

**Verweise** setzt du mit `@` oder `[[` und dem Titel der Seite. Unter dem Titel einer Seite stehen ihre Rückverweise. **Verknüpfungen** zwischen Datenbanken legst du über das Plus im Tabellenkopf an, auf Wunsch mit Gegenspalte. Eine Auswertung zählt verknüpfte Einträge oder rechnet über eine ihrer Zahlenspalten.

**Dateien** hängst du mit `/Datei` an, ziehst sie auf eine Seite oder fügst sie aus dem Finder ein. Folio kopiert sie in den Workspace, das Original bleibt unberührt. Ein Klick zeigt eine schreibgeschützte Kopie in der Vorschau, „Sichern unter …“ im Menü des Blockgriffs gibt die Datei wieder heraus. Gezogene und eingefügte Bilder werden zu Bildblöcken.

**Importieren** (⇧⌘I) liest einen Notion-Export im Format „Markdown & CSV“ (ZIP), einen Ordner mit Markdown-Dateien oder einzelne Dateien. Nach einer Vorschau landet alles unter einer neuen Seite mit Bericht. Die Quelle bleibt unverändert.

**Mehrere Blöcke** markierst du, indem du mit der Maus aus einem Block in einen anderen ziehst oder ⇧ klickst. Danach gelten Kopieren, Ausschneiden, Löschen, Duplizieren, Einrücken und Verschieben für alle. Beim Einfügen in Folio bleibt die Formatierung, andere Programme bekommen Markdown.

Links vom Block erscheinen Plus und Griff: klicken für Aktionen, ziehen zum Verschieben. Seiten lassen sich in der Seitenleiste ziehen. Folio merkt sich den Ordner nicht, du wählst ihn bei jedem Start. Es initialisiert nur leere Ordner.

## Umgang mit deinen Daten

- Das Format steht in [DATABASE.md](docs/DATABASE.md). Dateien, die Folio nicht vollständig versteht, erscheinen in der Seitenleiste und bleiben unverändert.
- Vor jedem Überschreiben vergleicht Folio die Datei mit dem zuletzt gelesenen Stand. Weicht sie ab oder fehlt sie, wird dein Entwurf eine eigene Seite mit dem Zusatz „Konfliktkopie“.
- Vorgängerversionen liegen unter `~/Library/Application Support/Folio/Backups`, Rettungskopien dort im Ordner `Rescue`. Folio löscht sie nie von selbst, der Ordner wächst also mit jeder Speicherung. Er ersetzt kein Backup.
- „Speicher aufräumen …“ im Menü „Ablage“ zeigt den Bedarf. Nach Bestätigung löscht Folio ältere Sicherungen endgültig, dabei bleiben alle der letzten 24 Stunden und davor die neueste je Seite und Tag (UTC). Rettungskopien bleiben immer. Bilder und Dateien, die keine Seite mehr nennt und die älter als 7 Tage sind, legt Folio auf Wunsch in den Papierkorb von macOS. Gleiche vorher alle Macs ab: Seiten, die hier noch nicht angekommen sind, kann Folio nicht berücksichtigen.
- Seiten im alten Format v1 stellt Folio beim ersten Bearbeiten auf v2 um. Die Version 0.1 kann sie danach nicht mehr öffnen.
- Gelöschte Seiten liegen im Papierkorb, bis du sie endgültig löschst. Davor sichert Folio sie lokal. Bilder und Dateien bleiben im Ordner `Assets`, auch wenn du ihren Block löschst, bis du sie über „Speicher aufräumen …“ entfernst.

## Grenzen

- Nur für eine Person: keine Freigaben, Kommentare oder gemeinsame Bearbeitung.
- Datenbanken ohne Formeln und Import einzelner CSV-Dateien. Der Kalender kennt nur ganze Tage, keine Zeiträume und Uhrzeiten. Auswertungen rechnen nur über Zahlenspalten. Ein Sortierkriterium je Ansicht, alle Filter müssen zutreffen.
- Anlegen von Seiten und Einträgen, Verschieben im Seitenbaum und Papierkorb lassen sich nicht mit ⌘Z zurücknehmen.
- Angehängte Dateien: Änderungen in anderen Programmen kommen nicht zurück, ihr Inhalt wird nicht durchsucht, Ordner und Pakete gehen nur als ZIP. Große Dateien belegen Platz in iCloud.
- Tabellen im Text: gleich breite Spalten, keine verbundenen Zellen, keine Bilder in Zellen.
- Import: Tabellen mit mehr als 1.000 Zellen werden Codeblöcke. Dateien über 200 MB und solche, die keine Seite nennt, fehlen und stehen im Bericht. Verknüpfungen und Formeln aus Notion werden Text. Mit einem echten Notion-Export noch nicht geprüft.
- Über mehrere Blöcke hinweg lassen sich nur ganze Blöcke markieren, nicht Teile eines Satzes.
- Markierter Text in einem Block verliert seine Markierung, wenn der Block weit aus dem Bild rollt. Die Schreibmarke bleibt.
- Beim Einfügen von mehrzeiligem Text aus anderen Programmen gehen Leerzeilen verloren.
- Ungelöste iCloud-Versionen werden angezeigt, aber nicht in Folio aufgelöst.
- Markdown-Zeichen im Text werden beim Export nicht maskiert, Farben entfallen.
- Keine Sandbox, keine Signierung. Eine Lizenz ist noch nicht festgelegt.

## Testprotokoll

Umgebung: macOS 27.3 (arm64), Xcode 27.3, Swift 6.4.4, 21.12.2026. Nur synthetische Daten in temporären Ordnern.

| Prüfung | Ergebnis |
|---|---|
| Automatische Tests für Format, Speichern, Konflikte, Suche und Export | bestanden |
| Tastatur und Mausklicks in einem echten Fenster innerhalb des Testprozesses (Slash-Menü, Formatleiste, Griff, Seitenleiste) | bestanden |
| Darstellung aller Blocktypen hell und dunkel anhand gerenderter Bilder | bestanden |
| Ziehen von Blöcken, Seiten und Bilddateien, VoiceOver | offen |
| App-Start mit synthetischem Testordner und v1-Seite: Prozess läuft, v1-Datei bleibt beim Öffnen unverändert | bestanden |
| Manuelle Tests aus [TESTING.md](docs/TESTING.md) | offen |
| iCloud Drive auf zwei Macs | offen |

Offene Punkte führt [TASKS.md](TASKS.md).
