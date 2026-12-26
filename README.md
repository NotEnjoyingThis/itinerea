# Itinerea

**Itinerea** is a free and open source app to plan, share and live trips and road trips by car and motorbike: day-by-day itinerary, routes, bookings, tickets, budget and map in one place.

No ads, no payments, no accounts, no telemetry and no central server: your trips live on your device. Sync, when you want it, goes through a space you choose (Google Drive, OneDrive, Dropbox, WebDAV, a local folder or a self-hosted server).

> **Status: in development.** Nothing is released yet. With milestone M3 done, the app plans a trip without a map: trips and days, stops found with place search (opening hours and contacts from OpenStreetMap), automatic times with warnings, fixed times, plans A–D for a stop and a "Today" card, in Italian and English, with light and dark themes. Next comes the map with routes (M4). See the [product requirements](docs/PRD.md) (in Italian) for the full plan and the [roadmap](docs/ROADMAP.md) for progress.

## Platforms

| Platform | Status |
|---|---|
| Android | Supported |
| Windows 11 | Supported |
| macOS | Supported |
| Linux | Supported |
| iOS | Not distributed. The code is kept buildable, so you can compile it for yourself on a Mac. |

## Repository layout

| Path | Content |
|---|---|
| [`app/`](app/) | The Flutter app (all platforms) |
| [`sync-server/`](sync-server/) | Optional self-hosted Itinerea Sync Server (planned, phase 2) |
| [`data-packs/`](data-packs/) | Scripts that generate static data packs (planned, phases 2–4) |
| [`docs/`](docs/) | Project documents, in Italian: [PRD](docs/PRD.md), [decisions](docs/DECISIONS.md), [design](docs/DESIGN.md) |

## Building

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel, 3.50.2 or later) and the toolchain of the platform you build for (run `flutter doctor`). Do not use 3.50.0 or 3.50.1: they have [a bug](https://github.com/flutter/flutter/issues/196618) that can close the Windows app on its own while a map is open, and on every platform they generate localization delegates that do not work with this app. Android builds use JDK 21.

```sh
cd app
flutter pub get
dart run tool/generate.dart      # create the generated files (translations, database code)
flutter run                      # run on the connected device or desktop
flutter test                     # run the tests
flutter build apk                # Android
flutter build windows            # Windows
flutter build macos              # macOS
flutter build linux              # Linux
flutter build ios --no-codesign  # iOS, unsigned (not distributed)
```

Generated files are not committed: `dart run tool/generate.dart` creates the translations (from the ARB files in `app/lib/l10n/`) and the database code. Run it again after changing an ARB file or a database table.

## Contributing

Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md). Please report security problems privately, as described in [SECURITY.md](SECURITY.md).

## License

Itinerea is free software, licensed under the **GNU General Public License, version 3 or (at your option) any later version** (`GPL-3.0-or-later`). See [LICENSE](LICENSE). Data licenses are listed in [LICENSE-DATA.md](LICENSE-DATA.md).

Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors.

---

## Italiano

**Itinerea** è un'app libera e gratuita per pianificare, condividere e vivere viaggi e roadtrip in auto e in moto: itinerario giorno per giorno, percorsi, prenotazioni, biglietti, budget e mappa in un unico posto.

Niente pubblicità, pagamenti, account, telemetria o server centrale: i viaggi restano sul tuo dispositivo. La sincronizzazione, se la vuoi, passa da uno spazio scelto da te (Google Drive, OneDrive, Dropbox, WebDAV, una cartella locale o un server self-hosted).

- **Stato:** in sviluppo, nessuna versione pubblicata. Con la milestone M3 conclusa l'app pianifica un viaggio senza mappa: viaggi e giorni, tappe trovate con la ricerca dei luoghi (orari di apertura e contatti da OpenStreetMap), orari automatici con avvisi, orari fissi, piani A–D di una tappa e card "Oggi", in italiano e in inglese, con tema chiaro e scuro. Poi arriva la mappa con i percorsi (M4). L'avanzamento è in [ROADMAP](docs/ROADMAP.md).
- **Piattaforme:** Android, Windows 11, macOS e Linux. iOS non è distribuito, ma il codice resta compilabile.
- **Licenza:** GPL-3.0-or-later (vedi [LICENSE](LICENSE)).
- **Come compilare:** installa Flutter (canale stable, 3.50.2 o successivo: la 3.50.0 e la 3.50.1 hanno [un difetto](https://github.com/flutter/flutter/issues/196618) che può far chiudere da sola l'app Windows con la mappa aperta, e su ogni piattaforma generano delegati di localizzazione che con quest'app non funzionano), poi `cd app`, `flutter pub get`, `dart run tool/generate.dart` e `flutter run`. I comandi di build per ogni piattaforma sono nella sezione [Building](#building).
- **Documenti di progetto** (in italiano): [PRD](docs/PRD.md), [decisioni](docs/DECISIONS.md), [stile](docs/DESIGN.md).
- **Contribuire:** leggi [CONTRIBUTING.md](CONTRIBUTING.md) (in inglese).
