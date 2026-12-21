# Paket 3: Verknüpfungen und Rückverweise

**Stand:** freigegeben und umgesetzt am 21.12.2026, jeweils Ansatz 1.

**Ziel:** Seiten verweisen im Text aufeinander, und jede Seite zeigt, wo sie erwähnt wird. Einträge verschiedener Datenbanken lassen sich verknüpfen und auswerten, etwa Aufgaben mit Projekten.

**Nicht-Ziele:** Formeln, Graph-Ansicht, Erwähnen von Personen oder Daten, Verweise auf einzelne Blöcke, eigener Linktext für Seitenverweise, eingebettete Datenbankansichten in Textseiten.

## Teil A: Verweise im Text

```
Siehe @Umz|
      ┌────────────────────────────┐
      │ 📦 Umzug          Projekte │
      │ 📄 Umzugskosten   Finanzen │
      │ +  Seite „Umz“ anlegen     │
      └────────────────────────────┘

📦 Umzug
↙ 2 Rückverweise
    📄 Wochenplan    Siehe Umzug, Kartons bestellen
    📄 Finanzen      Rücklage für Umzug
```

- `@` oder `[[` öffnet die Seitensuche an der Schreibmarke. Pfeile, Return und Escape wirken wie im Slash-Menü. Die letzte Zeile legt eine neue Unterseite an.
- Der Verweis zeigt Symbol und aktuellen Titel, ein Klick öffnet die Seite. Er verhält sich wie ein Zeichen: Löschen entfernt ihn ganz.
- Unter dem Titel steht die Zahl der Rückverweise. Ein Klick klappt die Liste mit Textausschnitt auf. Ohne Rückverweise steht dort nichts. Seitenblöcke der übergeordneten Seite zählen nicht.
- Im Papierkorb liegende Ziele erscheinen grau. Fehlt ein Ziel, bleibt der letzte Titel stehen, denn die Datei ist vielleicht nur noch nicht synchronisiert. Folio entfernt Verweise nie selbst.
- Der Markdown-Export schreibt den Titel als Text.

### Ansätze
1. **Link-Markierung mit Seiten-ID (gewählt).** Im Text steht das Emoji der Seite mit dem zuletzt bekannten Titel, die Markierung `link` trägt `folio:page/<ID>`. Beim Anzeigen setzt Folio den aktuellen Titel ein, geschrieben wird er erst mit der nächsten eigenen Bearbeitung der Seite. Der Text bleibt für Suche und andere Werkzeuge lesbar, Umbenennen ändert keine fremden Dateien, das Format bleibt v2. Nachteil: Bis dahin steht in der Datei der alte Titel.
2. **Platzhalterzeichen mit ID.** Immer aktuell, aber ohne Folio ist der Text unvollständig, und das Format ändert sich.
3. **`[[Titel]]` als reiner Text.** Am einfachsten, bricht aber beim Umbenennen und bei doppelten Titeln.

## Teil B: Verknüpfte Datenbanken

```
Projekte
 Aa Name      ↗ Aufgaben                      Σ Aufwand
 Umzug        [Kartons bestellen] [Streichen]        12
 Steuer       [Belege sortieren]                      3
```

- **Verknüpfung:** neuer Spaltentyp mit einer Zieldatenbank, auch der eigenen. Die Zelle öffnet eine Suche über deren Einträge, mehrere sind möglich. Ein Klick auf ein Schild auf der Eintragsseite öffnet den Eintrag.
- **Gegenrichtung:** Beim Anlegen bietet Folio an, in der Zieldatenbank eine Gegenspalte zu zeigen. Sie wird berechnet. Wer dort etwas auswählt, ändert den verknüpften Eintrag.
- **Auswertung:** neuer Spaltentyp, der über eine Verknüpfung rechnet: Anzahl, Summe, Durchschnitt, kleinster und größter Wert einer Zahlenspalte. Nur lesbar, sortierbar.
- **Filter** für Verknüpfungen: enthält, enthält nicht, ist leer, ist nicht leer.
- Verknüpfungen zählen auch als Rückverweise.
- Verknüpfung, Gegenspalte und Auswertung lassen sich nicht in andere Typen umwandeln. Der Entwurf sah einen Wechsel ohne Umwandlung vor, der nur leere Spalten erzeugt hätte.
- Wer eine Verknüpfung löscht, löscht auch ihre Gegenspalte. ⌘Z stellt beide wieder her. Die Werte bleiben in den Einträgen.

### Ansätze
1. **Eine Seite speichert, die andere rechnet (gewählt).** Jede Änderung betrifft eine Datei. Beide Richtungen können sich nie widersprechen, auch nicht nach einem iCloud-Konflikt.
2. **Beide Seiten speichern.** Schneller nachzuschlagen, aber jede Verknüpfung schreibt zwei Dateien. Kommt nur eine an, widersprechen sie sich.
3. **Eigene Datei für alle Verknüpfungen.** Einfach auszuwerten, aber jede Änderung auf zwei Macs trifft dieselbe Datei.

## Daten
- Rückverweise, Gegenspalten und Auswertungen stehen nie als Werte in Dateien. Folio berechnet sie aus den geladenen Seiten.
- Teil A braucht kein neues Format. Ältere Stände zeigen einen Verweis als Link, der sich nicht öffnen lässt.
- Teil B schreibt Datenbanken mit den neuen Spaltentypen und Einträge mit Verknüpfungen als v4. Alle anderen Seiten behalten ihre Version. Ältere Stände zeigen v4-Seiten als unbekannte Version an und lassen sie unverändert.

## Reihenfolge und Prüfung
Teil A zuerst, dann Teil B, die App bleibt nach jedem Teil startbar. Automatisch geprüft werden:
- Umbenennen schreibt keine fremde Datei, und der neue Titel erscheint im Verweis.
- Verweise überstehen Neustart, Rückgängig, fehlende Ziele und Konfliktkopien.
- Beide Richtungen einer Verknüpfung stimmen überein, auch nach dem Löschen eines Eintrags.
- Auswertungen ohne Werte, mit fehlenden Einträgen und bei Spalten, die auf sich selbst verweisen, führen nicht zu Endlosschleifen.
- Rückverweise bei 1.000 Seiten werden gemessen.
