# Testplan
Nach jeder Etappe swift build und swift test. Für UI-Prüfung swift run Folio oder Xcode verwenden.

## Automatisiert in isolierten temporären Verzeichnissen
- Beispieldatei aus DATABASE.md dekodieren, erneut kodieren und fachlich vergleichen. Unicode, leere Blöcke und gleiche Titel testen.
- Umbenennen erhält ID und Unterseiten. Zyklische Elternbeziehungen führen zu keinem endlosen Baum.
- Defektes JSON und unbekannte Schema-Version bleiben bytegenau erhalten.
- Zwei Stores lesen dieselbe Revision. A schreibt, dann B. A bleibt erhalten, B erhält eine Konfliktkopie.
- Schreibfehler und externes Löschen simulieren. Kein falscher Erfolgsstatus. Schnelles Tippen und Seitenwechsel verlieren keine Zeichen.
- Markdown-Export mit erledigten und offenen Aufgaben gegen erwarteten Text prüfen.

## Manuell
1. In neuem Testordner Seite mit Unterseite erstellen. Aufgabe abhaken, direkt beenden und wieder öffnen. Alle Inhalte vergleichen.
2. Suche, Tastaturnavigation, VoiceOver und Dunkelmodus prüfen.
3. Auf Mac A in iCloud Drive Testseite erstellen. Auf Mac B nach Download öffnen und ändern. Rückweg prüfen.
4. Auf beiden Macs offline dieselbe Seite ändern, wieder verbinden und prüfen, ob beide Texte wiederherstellbar sind. Bei Verlust Release blockieren.

Pro Prüfung Umgebung, Ergebnis und offene Fehler festhalten. Simulierte Tests ersetzen keinen realen iCloud-Test.
