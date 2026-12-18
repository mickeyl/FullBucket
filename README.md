# Full Bucket Downloader

Ich bin ein großer Fan von [Björns Plug-ins](https://www.fullbucket.de/music/vst.html). Was mich immer genervt hat, war das manuelle Installieren und Aktualisieren. Gerade weil es so viele fantastische Instrumente und Effekte gibt, kann man einen ganzen Abend damit verbringen, Versionsnummern zu vergleichen, Pakete herunterzuladen und sich durch Installer zu klicken. Den Abend verbringe ich lieber mit Musik.

Deshalb gibt es jetzt zumindest für macOS eine bequeme Alternative. Full Bucket Downloader zeigt, was installiert ist, welche Updates es gibt und welche Version du bekommst. Du kannst mehrere Pakete auswählen und sie mit einer gemeinsamen Freigabe installieren.

![Full Bucket Downloader auf macOS mit installierten Plug-ins und verfügbaren Updates](Documentation/FullBucket.png)

## Installieren und aktualisieren

1. Wähle oben die Paketvariante. Voreingestellt ist die moderne Ausgabe mit skalierbaren Fenstern. Die N-Ausgabe für ältere Macs hat feste Fenstergrößen. CLAP und AAX sind separate Pakete.
2. Schließe deine DAW und andere Plug-in-Hosts. Unter „Updates“ kannst du die angebotenen Updates gemeinsam installieren. Für eine eigene Auswahl markierst du die gewünschten Zeilen. Über das Pfeilmenü gibt es weiterhin „Nur laden“.
3. Prüfe die Zielpfade und Lizenzbedingungen pro Paket. Nach deiner Zustimmung fragt macOS einmal für die gesamte Auswahl nach Administratorrechten. Anschließend prüft die App Kennung und Version jeder erwarteten Komponente.

Downloads liegen in `~/Downloads/Full Bucket Music`. Bereits geladene Pakete mit passender Prüfsumme lassen sich wiederverwenden. Vorhandene Dateien bleiben erhalten. Die N-Ausgabe und die moderne Ausgabe können dieselben Plug-in-Dateien ersetzen. Eine Installation kann auch zuvor ungenutzte Formate hinzufügen.

**Inoffizielles Projekt.** Björn Arlt (fullbucket.de) bietet keinen Support für diesen Installer. Bitte wende dich bei Problemen an [mickeyl](https://github.com/mickeyl) oder [eröffne ein GitHub-Ticket](https://github.com/mickeyl/FullBucket/issues/new).

## Paketprüfung

Die Pakete kommen direkt von Full Bucket Music. Für die Installation verwendet die App eine eigene Liste geprüfter SHA-256-Prüfsummen und Zielpfade. Sie erkennt damit Änderungen gegenüber dem geprüften Stand. Die Prüfsummen stammen aus diesem Projekt und ersetzen keine Signatur des Herausgebers. Neue oder geänderte Pakete lassen sich bis zur Prüfung nur herunterladen. Siehe auch [Björns Installationshinweise](https://www.fullbucket.de/music/mac.html).

Der Installer prüft die Paketkopie vor der Lizenzanzeige und erneut in einem privaten temporären Verzeichnis nach der Freigabe. Die Quarantänemarkierung bleibt gesetzt. Jedes Paket wird einzeln mit dem macOS-Installer verarbeitet. Bei einem Fehler bleiben bereits installierte Pakete erhalten.

Beim Start lädt die App die Übersicht und ruft die Detailseiten neuer und geänderter Produkte ab. ⌘R liest alle Produktseiten neu. Der letzte vollständige Katalog bleibt lokal erhalten. Die Erkennung erfolgt anhand von Bundle-ID, Name und Version in den üblichen Plug-in-Verzeichnissen unter `/Library` und `~/Library`. Abweichende Namen und getrennt installierte Kopien können die Erkennung beeinflussen.

## Bauen und testen

macOS 14 oder neuer, Swift 6.2+, Xcode und ImageMagick für das App-Symbol. Die App verwendet nur Systemframeworks und hat keine externen Swift-Paketabhängigkeiten.

- `make run` baut und öffnet die Universal-App für Apple Silicon und Intel.
- `make app` erzeugt das Bundle unter `build/`. Standardmäßig wird es ad hoc signiert.
- `make test` läuft offline. Der Installationstest ersetzt den Installer durch Testbefehle und benötigt keine Administratorrechte.
- `FBM_LIVE=1 swift test` prüft zusätzlich den Online-Katalog und lädt FB-7999 temporär herunter.
- `FBM_LIVE=1 FBM_EXPORT="$PWD/Catalog.json" swift test` erneuert den mitgelieferten Katalog.

Für die Paketprüfung erwartet `python3 Scripts/audit_packages.py ORDNER > Kandidaten.json` lokal heruntergeladene Originalpakete mit dem Dateinamen `<key>.pkg` aus dem Katalog. Das Skript untersucht Struktur, Installationsziele, Skripte und Bundle-Versionen. Prüfe die Herkunft, alle gemeldeten Ausnahmen und den Diff vor der Übernahme in `PackagePins.json`. Mit `FBM_AUDIT_DIR=ORDNER swift test` lassen sich alle Prüfsummen und Lizenztexte lokal prüfen.

## Lizenz

Der Quellcode steht unter der [GNU General Public License, Version 3](LICENSE) (SPDX `GPL-3.0-only`). Die Plug-ins und Vorschaubilder von Full Bucket Music sind von dieser Lizenz ausgenommen.
