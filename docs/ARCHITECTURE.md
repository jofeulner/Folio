# Architektur
Erstelle Package.swift mit Bibliothek FolioCore, ausführbarem Target Folio und FolioCoreTests. Öffne das Paket direkt in Xcode. Für die spätere signierte Distribution ein App-Target mit Sandbox und benutzergewähltem Lese-/Schreibzugriff ergänzen.

- FolioCore enthält Codable-Werttypen, Validierung, Markdown-Export und ein WorkspaceStore-Protokoll. Kein SwiftUI-Import.
- FileWorkspaceStore als actor serialisiert lokale Lese- und Schreibvorgänge. Abhängigkeiten für Dateizugriff und Uhr injizieren, damit sich Fehler simulieren lassen.
- @MainActor @Observable WorkspaceModel hält Auswahl, Entwürfe und Speicherstatus pro Seiten-ID. Eine abgeschlossene ältere Speicherung darf einen neueren Entwurf nicht als gespeichert markieren.
- SwiftUI verbindet NavigationSplitView, Seitenbaum, Editor und Suche. Jede Blockzeile verwendet ihre stabile ID als Identität. Keine Dateioperationen in body.
- Änderungen nach 500 ms Ruhe speichern. Beim Seitenwechsel ausstehende Änderungen sichern. Beim Beenden ggf. über NSApplicationDelegate auf Abschluss warten. Bei Fehlern Abbruch oder erneuten Versuch ermöglichen.
- Für den Prototyp Ordner bei Bedarf neu wählen. In einer Sandbox Zugriff über Security-Scoped Bookmarks lokal verwalten. Keine Bookmarks im Workspace speichern.
