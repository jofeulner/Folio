# iCloud Drive
Nutzer wählen im Finder einen eigenen Workspace-Ordner in iCloud Drive. Der Prototyp benötigt weder eigenen Server noch CloudKit-Container. Folio schreibt Dateien, das Betriebssystem überträgt sie. Offline können nur lokal verfügbare Inhalte geöffnet werden.

## Schreibablauf
1. Beim Laden Revision und Fingerabdruck der Originalbytes merken. Vor dem Überschreiben unter NSFileCoordinator die aktuelle Datei erneut lesen und vergleichen. Neue Dateien nur an freien Pfaden anlegen.
2. Bei Übereinstimmung eine lokale Vorgängerversion außerhalb des synchronisierten Ordners sichern und die neue Datei atomar ersetzen. Fehler erhalten den Entwurf und den letzten gültigen Stand.
3. Bei Abweichung oder externer Löschung Original nicht überschreiben. Lokalen Entwurf als separate Seite mit neuer ID und Zusatz „Konfliktkopie“ sichern. Beide Fassungen zeigen. Bei Schreibfehler lokale Rettungskopie anbieten.
4. Externe Änderungen über NSFilePresenter beobachten und beim Aktivieren neu einlesen. Nur saubere Seiten automatisch aktualisieren. Eigene Schreibereignisse über Revision erkennen. Ungelöste NSFileVersion-Konflikte sichtbar machen und alle Versionen vor einer Auflösung bewahren.
5. Nicht geladene iCloud-Dateien als ausstehend anzeigen, bei Bedarf Download anfordern. Fehlende Verfügbarkeit niemals als leeren Workspace interpretieren.

Ein Versionsvergleich erkennt keine noch unbekannten Änderungen auf einem offline arbeitenden zweiten Mac. Deshalb reale Mehrgerätetests durchführen. Lokale Sicherungen sind kein vollständiges Backup.
