# Full Bucket Downloader

Unabhängiger SwiftUI-Client für macOS 14 und neuer. Swift 6.2+, Xcode und ImageMagick werden zum Bauen benötigt.

- `make run` baut und öffnet die lokale Universal-App für Apple Silicon und Intel.
- `make app` erzeugt das Bundle unter build/. Standardmäßig wird es ad hoc signiert.
- `make test` prüft die lokalen Testfälle. `FBM_LIVE=1 swift test` prüft zusätzlich den Online-Katalog und lädt FB-7999 temporär herunter.
- `FBM_LIVE=1 FBM_EXPORT="$PWD/Catalog.json" swift test` erneuert den mitgelieferten Katalog. Änderungen vor Übernahme prüfen.

Die App liest beim Start die [Übersicht](https://www.fullbucket.de/music/vst.html) und ruft die Detailseiten neuer und geänderter Produkte ab. ⌘R liest alle Produktseiten neu. Der letzte vollständige Katalog bleibt lokal erhalten. Änderungen am HTML können Anpassungen des Parsers erfordern. Die allgemeinen Kurzlinks sind teilweise mehrdeutig. Beispielsweise verweist ragnarok_mac auf 1.2.4, die Produktseite bietet Ragnarök 2 unter ragnarok2 an.

Die globale Auswahl gilt für Einzel- und Sammeldownloads. Die moderne Ausgabe mit skalierbaren Fenstern ist voreingestellt. Die Seiten bieten keine durchgängigen numerischen Mindestversionen von macOS. Die Zuordnung folgt den veröffentlichten Paketvarianten. Die N-Ausgabe kann eine ältere Version haben. CLAP und AAX sind eigene Pakete. Fehlende Varianten bleiben deaktiviert.

Die App sucht in den üblichen Plug-in-Verzeichnissen unter /Library und ~/Library anhand von Bundle-ID, Name und Version. Die Erkennung von N-Ausgaben über com.fullbucket gegenüber de.fullbucket und abweichenden Produktnamen ist heuristisch. Bei mehreren Kopien zählt die älteste erkannte Version der Variante. Ein Download ändert den Installationsstand nicht.

Die Pakete landen in ~/Downloads/Full Bucket Music. Vorhandene Dateien bleiben erhalten. Die App prüft HTTPS-Ziel, Dateinamen, XAR-Kennung und übermittelte Länge und setzt die macOS-Quarantäne. Das belegt keine Herausgebersignatur. Es findet keine automatische Installation statt. Siehe [Björns Installationshinweise](https://www.fullbucket.de/music/mac.html).

## Lizenz und Abhängigkeiten

Der Quellcode des Downloaders steht unter der [GNU General Public License, Version 3](LICENSE) (SPDX `GPL-3.0-only`). Die App verwendet ausschließlich Systemframeworks und hat keine externen Swift-Paketabhängigkeiten. ImageMagick erzeugt beim Bauen das App-Symbol.

Die Plug-ins und Vorschaubilder von Full Bucket Music werden direkt vom Anbieter geladen. Sie sind nicht Bestandteil der GPL-Lizenz dieses Projekts.
