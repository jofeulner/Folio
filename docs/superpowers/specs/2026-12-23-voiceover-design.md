# VoiceOver
**Stand:** umgesetzt am 23.12.2026. Dritter Teil von Etappe M. Mit echtem VoiceOver noch nicht gehört.

**Ziel:** Alles, was mit Maus oder Blick geht, ist auch mit VoiceOver erreichbar und verständlich.

## Verhalten
- Jeder Block hat zwei Halte: seinen Text und „Blockaktionen: …“ mit dem Anfang des Texts. Einfügen darunter und Verschieben sind dort eigene Aktionen, das Plus ist deshalb ausgeblendet.
- Überschriften stehen im Rotor. Der Sprung rollt auch zu Zeilen, die gerade nicht angelegt sind.
- Bei `/`, `@` und in der Suche bleibt der Fokus im Text. Folio sagt die Auswahl an, etwa „Aufgabe, 5 von 17“.
- Fehler beim Speichern und Konflikte werden angesagt, normales Speichern nicht.
- Seitenaktionen sind an jeder Zeile der Seitenleiste erreichbar, auch ohne Mauszeiger.
- Leere Zellen einer Datenbank heißen „Leer“, das Suchfeld hat einen Namen, Trennlinie und Speicherstatus eine Rolle, die Nummer einer Liste gehört zum Text.

## Prüfung
Die Tests lesen den Baum, den auch VoiceOver bekommt: jedes Bedienelement mit Namen, keines ohne Rolle, in Editor, Datenbankansichten und Aufräum-Dialog. Wie es klingt, wie flüssig man sich bewegt und ob Ansagen sich überlagern, zeigt nur die Handprüfung.
