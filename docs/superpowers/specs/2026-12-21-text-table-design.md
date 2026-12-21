# Tabelle im Text
**Stand:** umgesetzt am 21.12.2026. Erster Teil von Etappe L.

**Ziel:** Kleine Tabellen direkt im Text schreiben. Importierte Markdown-Tabellen kommen als Tabelle an, nicht als Codeblock.

## Ansätze
1. **Zellen mit eigener ID, die im Editor wie Textblöcke wirken (gewählt).** Formatleiste, Links, Verweise, Fokus und Widerrufen gelten ohne Sonderwege.
2. Zellen als Unterblöcke: Einrücken, Verschieben und Nummerieren müssten Zellen überall ausnehmen.
3. Datenbank ohne eigene Seiten: zu schwer für eine Notiz, und jede Zeile wäre eine Datei.

## Verhalten
- `/Tabelle` legt 2 × 3 Zellen mit Kopfzeile an.
- Tab und ⇧Tab wechseln die Zelle, Tab in der letzten legt eine Zeile an. Return geht nach unten und verlässt die Tabelle am Ende. Pfeiltasten wechseln am Rand einer Zelle.
- Zeilen und Spalten einfügen, verschieben, löschen. Die letzte bleibt, der Block lässt sich als Ganzes löschen.
- Eingefügter Text mit Tabulatoren verteilt sich auf Zellen und vergrößert die Tabelle.
- Export als Markdown-Tabelle, Umbrüche als `<br>`. Eine leere Kopfzeile steht für eine Tabelle ohne Kopf.
- Import ab 1.000 Zellen weiter als Codeblock, weil jede Zelle ein eigenes Textfeld ist.

**Nicht enthalten:** Spaltenbreiten, Farben für Zeilen, verbundene Zellen, Bilder in Zellen, Umwandeln in eine Datenbank.
