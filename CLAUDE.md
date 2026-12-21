# Folio · Arbeitsregeln
Entwickle eine quelloffene, native Notiz-App in Swift 6 und SwiftUI für macOS 15+. Antworte auf Deutsch. Verwende englische Swift-Bezeichner und lokalisierbare deutsche UI-Texte. Lies MASTER_PROMPT.md und die dort genannten Spezifikationen.

- Halte die App nach jeder Etappe startbar. Verwende Swift Package Manager, Apple-Frameworks und Swift Testing. Vermeide externe Abhängigkeiten im ersten Release.
- Arbeite ausschließlich mit synthetischen Testdaten in temporären Ordnern. Keine privaten Notizen lesen. Keine Zugangsdaten, Signaturidentitäten oder persönlichen Pfade einchecken.
- Kein Push, Deployment oder kostenpflichtiger Dienst. Keine Telemetrie. Änderungen am Workspace nur nach expliziter Ordnerwahl in der App.
- Verändere fremde Änderungen nicht. Führe swift build und swift test aus. Kennzeichne nicht geprüfte Funktionen und dokumentiere die nächsten Schritte in TASKS.md.
- Bei Zeitdruck haben Datenerhalt und ein funktionierender Editor Vorrang. Erfinde keine erfolgreiche Synchronisierung.

Commit-Nachrichten immer in sauberem technischem Englisch: Überschrift `Bereich: Kurzbeschreibung`, etwa `Core: Add file support (pdf/pictures) per drag & drop`, Leerzeile, dann 1 bis 3 Sätze Beschreibung. Danach `Signed-off-by` mit dem globalen Git-Namen und der globalen Git-E-Mail (`git commit -s`) und Claude als `Co-Authored-By`.
