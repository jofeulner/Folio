# Sehr lange Seiten
**Stand:** umgesetzt am 23.12.2026. Zweiter Teil von Etappe M.

**Ziel:** Öffnen und Tippen bleiben auch auf Seiten mit tausenden Blöcken flüssig.

## Messung
Debug-Build, gemischte Blocktypen, Fenster 1000 × 700. Vorher war der Release-Build nicht schneller, die Zeit ging in das Layout aller Zeilen.

| Blöcke | Öffnen vorher | nachher | je Zeichen vorher | nachher | Return vorher | nachher |
|---|---|---|---|---|---|---|
| 200 | 0,33 s | 0,03 s | 52 ms | 7 ms | 88 ms | 11 ms |
| 1.000 | 2,99 s | 0,02 s | 281 ms | 9 ms | 690 ms | 10 ms |
| 3.000 | 19,2 s | 0,02 s | 1.020 ms | 15 ms | 3.480 ms | 12 ms |

## Umsetzung
- `LazyVStack` legt nur Zeilen in der Nähe des Bildes an. Textfelder merken sich ihre Höhe je Breite bis zur nächsten Textänderung.
- Fokus und Markieren per Tastatur rollen zu Zeilen, die es gerade nicht gibt.
- Verschwindet die Zeile mit der Schreibmarke, hält `CaretKeeper` den Tastaturfokus. Der nächste Tastendruck rollt zurück, alle Eingaben bis dahin landen dort. Beim Zurückrollen kehrt die Schreibmarke still zurück.
- Beim Ziehen mit der Maus bleibt die Ausgangszeile bis zum Loslassen erhalten.

**Verworfen:** vergleichbare Zeilen (`Equatable`), ohne messbare Wirkung.

**Grenzen:** Eine Markierung im Text geht verloren, wenn ihr Block aus dem Bild rollt, nur die Schreibmarke bleibt. Die Länge des Rollbalkens ist geschätzt. Eine einzelne sehr große Tabelle wird weiter vollständig angelegt (1.000 Zellen: etwa 1 s).
