# Speicher aufräumen
**Stand:** umgesetzt am 23.12.2026. Erster Teil von Etappe M.

**Ziel:** Wachsende Sicherungen und ungenutzte Dateien sichtbar machen und auf Wunsch entfernen.

## Ansätze
1. **Nur auf Knopfdruck (gewählt).** Passt zur Regel „Keine automatische Löschung“.
2. Automatisch ausdünnen: bequemer, widerspricht aber der Spezifikation.
3. Seltener sichern: löscht nichts, verliert aber Zwischenstände.

## Verhalten
- Sicherungen: Alle der letzten 24 Stunden bleiben, davor die neueste je Seite und Tag (UTC). Der Rest wird endgültig gelöscht. Rettungskopien, andere Workspaces und fremde Dateien bleiben unberührt.
- Ungenutzt ist eine Datei nur, wenn Folio sie benannt hat, sie seit mindestens 7 Tagen im Ordner liegt und weder Seiten (auch im Papierkorb) noch Entwürfe, Widerrufen-Schritte oder die Zwischenablage sie nennen. Sie kommt in den Papierkorb von macOS.
- Ist eine Seite unlesbar, nicht geladen oder im Konflikt, wird keine Datei als ungenutzt gemeldet.
- Direkt vor dem Löschen prüft der Store erneut.

**Grenzen:** Änderungen, die noch auf einem anderen Mac liegen, sind unbekannt. Sicherungen zählen nicht als Verwendung, eine alte Sicherung kann also eine entfernte Datei nennen.
