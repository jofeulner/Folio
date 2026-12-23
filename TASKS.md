# Arbeitsstand
Nur nach überprüfbarem Ergebnis abhaken. Pro Etappe Testbefehl und offene Punkte ergänzen.

- [x] A · Swift-Paket, startbares Fenster, temporärer Test-Workspace, Codable-Rundlauf
  - Test: `swift test --filter PageCodecTests`
- [x] B · Ordnerwahl, neue Seite, Titel und Text, atomar speichern und erneut öffnen
  - Test: `swift test --filter FileWorkspaceStoreTests` und `swift test --filter WorkspaceModelTests`
  - Offen: Ordnerdialog und Warnung beim Beenden mit Speicherfehler von Hand prüfen
- [x] C · Aufgaben, Überschriften, Slash-Menü und Tastaturfokus
  - Test: `swift test --filter EditorInteractionTests`
  - Offen: echte Tastatur mit Umlaut-Tottasten, VoiceOver, heller Modus
- [x] D · Unterseiten, Suche und Markdown-Export
  - Test: `swift test --filter PageLogicTests` und `swift test --filter WorkspaceModelTests`
  - Offen: Kontextmenü, Suchfenster und Sichern-Dialog von Hand prüfen
- [x] E · Dateikoordination, externe Änderungen, Rettungskopien und Konflikttests
  - Test: `swift test --filter FileWorkspaceStoreTests` und `swift test --filter WorkspaceModelTests`
  - Offen: iCloud-Platzhalter sind nur simuliert, ungelöste NSFileVersion-Konflikte gar nicht geprüft
- [x] F · README mit Build-Anleitung, Grenzen und Testprotokoll
- [ ] G · Manueller Abgleich auf zwei Macs, inklusive Offline-Konflikt
- [x] H · Paket 1: Editor und Seiten im Stil von Notion, ohne Teamfunktionen ([Entwurf](docs/superpowers/specs/2026-12-21-notion-editor-design.md))
  - Test: `swift test` (Mausklicks laufen in einem durchsichtigen Fenster)
  - Bilder der Oberfläche: `FOLIO_SNAPSHOT_DIR=/pfad swift test --filter EditorInteractionTests`
  - Offen, von Hand: Blöcke, Seiten und Bilddateien ziehen, Bild aus der Zwischenablage, Farb- und Umwandeln-Menü, Link-Dialog, Emoji- und Titelbildauswahl, Fensterknöpfe bei ausgeblendeter Seitenleiste, VoiceOver, Tottasten in formatiertem Text
- [x] Codeblock mit Sprachauswahl und Syntaxhervorhebung
  - Test: `swift test --filter SyntaxHighlighterTests` und `swift test --filter EditorInteractionTests`
  - Offen: Sprachmenü von Hand prüfen
- [x] I · Paket 2: Datenbanken mit Tabelle und Board ([Entwurf](docs/superpowers/specs/2026-12-21-databases-design.md))
  - Test: `swift test --filter DatabaseTests`, `swift test --filter DatabaseModelTests`, `swift test --filter EditorInteractionTests`
  - Messung: 1.000 synthetische Einträge laden 0,6 s, sortieren 3 ms (Debug-Build). Scrollen bei dieser Menge nicht gemessen.
  - Offen, von Hand: Karten ziehen, Spaltenbreite ziehen, Auswahl-, Datums-, Filter- und Spaltenmenüs, VoiceOver
- [x] J · Paket 3: Verknüpfungen und Rückverweise ([Entwurf](docs/superpowers/specs/2026-12-21-links-design.md))
  - Test: `swift test --filter PageLinksTests`, `swift test --filter RelationTests`, `swift test --filter LinkModelTests`, `swift test --filter DatabaseModelTests`, `swift test --filter EditorInteractionTests`
  - Messung (Debug-Build): Rückverweise über 1.000 Seiten 8 ms, Auswertungen über 1.000 verknüpfte Einträge 4 ms
  - Von Hand am 21.12.2026 ohne Auffälligkeiten ausprobiert. VoiceOver ist nicht eigens bestätigt.
- [x] K · Paket 4: Import aus Notion und Markdown ([Entwurf](docs/superpowers/specs/2026-12-21-import-design.md))
  - Test: `swift test --filter ImportTests`, `swift test --filter ImportModelTests`, `swift test --filter EditorInteractionTests`
  - Messung (Debug-Build): 1.000 Seiten lesen 1,8 s, schreiben 1,3 s
  - Offen, von Hand: Dateiauswahl, Hinweisliste, Abbrechen im Dialog, **ein echter Notion-Export**. Der Aufbau ist nur mit künstlichen Dateien geprüft.
- [x] L · Ausbau, in dieser Reihenfolge
  - [x] Tabelle im Text ([Entwurf](docs/superpowers/specs/2026-12-21-text-table-design.md))
    - Test: `swift test --filter TextTableTests` und `swift test --filter EditorInteractionTests`
    - Offen, von Hand: Menüs an Zeile und Spalte, Einfügen aus Numbers oder Excel, breite Tabellen waagerecht scrollen, VoiceOver
  - [x] Dateianhänge ([Entwurf](docs/superpowers/specs/2026-12-21-attachments-design.md))
    - Test: `swift test --filter FileWorkspaceStoreTests`, `swift test --filter WorkspaceModelTests`, `swift test --filter ImportTests`
    - Offen, von Hand: Dateiauswahl, Ziehen und Einfügen aus dem Finder, Vorschaufenster, „Sichern unter …“, große Dateien, noch nicht geladene Dateien in iCloud
  - [x] Kalenderansicht für Datenbanken ([Entwurf](docs/superpowers/specs/2026-12-21-calendar-design.md))
    - Test: `swift test --filter DatabaseTests`, `swift test --filter DatabaseModelTests`, `swift test --filter EditorInteractionTests`
    - Offen, von Hand: Einträge auf einen anderen Tag ziehen, aus der Liste „Ohne Datum“ und zurück, Datumsspalte wählen, VoiceOver
  - [x] Markieren über mehrere Blöcke ([Entwurf](docs/superpowers/specs/2026-12-21-block-selection-design.md))
    - Test: `swift test --filter PageLogicTests`, `swift test --filter EditorInteractionTests`
    - Offen, von Hand: Ziehen mit echter Maus samt Rollen am Seitenrand, markierte Blöcke am Griff ziehen, Doppelklick und Markieren im Text, Einfügen in andere Programme, VoiceOver
- [ ] M · Absichern
  - [x] Wachsende Sicherungen und ungenutzte Dateien in Assets, nur auf Knopfdruck ([Entwurf](docs/superpowers/specs/2026-12-23-storage-cleanup-design.md))
    - Test: `swift test --filter StorageCleanupTests`, `swift test --filter StorageModelTests`, `swift test --filter EditorInteractionTests`
    - Offen, von Hand: Menüpunkt, Bestätigungsdialoge, „Im Finder zeigen“, der echte Papierkorb (Tests nutzen einen Testordner), Verhalten in iCloud Drive, VoiceOver
  - [x] Sehr lange Seiten ([Entwurf](docs/superpowers/specs/2026-12-23-long-pages-design.md))
    - Test: `swift test --filter EditorInteractionTests`
    - Messung (Debug-Build), 1.000 Blöcke: öffnen 0,02 s statt 3 s, je Zeichen 9 ms statt 281 ms
    - Offen, von Hand: Rollen mit Trackpad und Rollbalken, Markieren mit der Maus über mehrere Bildschirmhöhen, Eingabemethoden und Tottasten nach dem Wegrollen, VoiceOver
  - [ ] VoiceOver ([Entwurf](docs/superpowers/specs/2026-12-23-voiceover-design.md))
    - [x] Namen, Rollen, Aktionen, Ansagen und Überschriften-Rotor
      - Test: `swift test --filter voiceOver` liest den Baum der Bedienungshilfen
    - [ ] Handprüfung mit eingeschaltetem VoiceOver (⌘F5): lange Seite durchgehen, Rotor, `/` und `@`, Suche, Datenbankzellen, Import, Dialoge

## Letzter geprüfter Stand
23.12.2026: `swift build` und `swift test` ohne Fehler.
21.12.2026, macOS 27.3, Xcode 27.3, Swift 6.4.4: App-Start mit synthetischem Testordner geprüft, eine v1-Seite blieb beim Öffnen unverändert.

## Nächste Schritte
1. Offene Handprüfungen aus Etappe H, dazu Tests 1 und 2 aus docs/TESTING.md auf einem Mac.
2. Etappe G: Tests 3 und 4 aus docs/TESTING.md auf zwei Macs mit einem Testordner in iCloud Drive. Beide Macs brauchen dieselbe Folio-Version (Format v7). Bei Textverlust Release blockieren.
3. Import mit einem echten Notion-Export prüfen.
4. Etappe M: „Speicher aufräumen …“ und sehr lange Seiten von Hand prüfen, dazu VoiceOver einmal durchgehen.
5. Vor einer Veröffentlichung: Lizenz, App-Target mit Sandbox und Signierung, deutsche Systemmenüs im App-Bundle prüfen.
