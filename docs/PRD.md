# Itinerea — Product Requirements Document (PRD)

> **Stato del documento:** versione 1.3 del 12/11/2026 (nome definitivo Itinerea, repository creato, scelte rese esplicite), rivista e con controllo incrociato tra sezioni, librerie e servizi.
> **Repository:** https://github.com/NotEnjoyingThis/itinerea (pubblico, branch `main`).
> **Come usarlo:** per le **funzionalità** il PRD è il punto di partenza, non un vincolo rigido; per l'**aspetto grafico** il riferimento è Wanderlog, da migliorare liberamente (sezione 7). Restano vincolanti i principi (1.4), i non-obiettivi (1.5) e le decisioni segnate come "decisione presa".
> **Ultima verifica delle fonti esterne (sez. 5):** novembre 2026. Prima di implementare, ricontrollare licenze e limiti.
> **Lingua del documento:** italiano. Lingue dell'app al lancio: italiano e inglese.
> **Lingua del codice** (decisione del 12/11/2026): nomi, commenti e messaggi di commit in **inglese**; README in inglese con una sezione in italiano; CONTRIBUTING e CODE_OF_CONDUCT in inglese; documenti di progetto in `docs/` (PRD, DECISIONS, DESIGN, ROADMAP) in **italiano**.
> **Modello del progetto** (decisione dell'11/11/2026): **open source** su GitHub, **gratuito**, **senza pubblicità**, **senza pagamenti** di alcun tipo e **senza server centrale**. L'app funziona interamente in locale e, se l'utente lo vuole, si sincronizza tramite Google Drive, OneDrive, Dropbox, WebDAV, una cartella locale o un server self-hosted dell'utente. **Licenza: GPL-3.0-or-later** (decisione del 12/11/2026, D1). **Distribuzione:** GitHub, F-Droid, Flathub e Google Play (niente App Store Apple).
> **Nome dell'app:** **Itinerea** (definitivo, decisione del 12/11/2026), da *itinera*, latino "i percorsi". Scartati perché già usati da app di viaggio o da aziende del turismo: Girovia (app open source di viaggio omonima su GitHub), Itinera (app di viaggio omonime su App Store **e Google Play**, marchio registrato negli USA per servizi di viaggio), Detour, Waymark, Roamwise, Bivio. **Prima del lancio:** confermare su TMview che non ci siano marchi uguali o troppo simili (anche rispetto a Itinera, R13) e registrare il dominio.

---

## Indice

1. Visione, obiettivi e principi
2. Utenti tipo e scenari d'uso
3. Glossario
4. Architettura tecnica
5. Fonti dati e API
6. Funzionalità per fase
7. Schermate e flussi utente
8. Modello dati
9. Offline e sincronizzazione
10. Notifiche
11. Gamification: badge, punti, shop e profilo
12. Licenza, contributi e sostenibilità
13. Privacy e sicurezza
14. Lingue e localizzazione
15. Roadmap e milestone
16. Rischi e domande aperte

---

## 1. Visione, obiettivi e principi

### 1.1 Il problema

Per organizzare bene un viaggio oggi servono almeno 5–6 app diverse:

| Bisogno | App usate oggi | Cosa manca |
|---|---|---|
| Itinerario giorno per giorno | TripIt, Wanderlog, Polarsteps | Nessuna alternativa per tappe o percorsi; dati inseriti a mano; funzioni a pagamento; interfaccia lenta o con troppi passaggi |
| Percorsi su misura | Google Maps, Sygic, Roadtrippers | Danno il percorso più veloce; quello panoramico è a pagamento o va costruito a mano |
| Mezzi pubblici | Google Maps, Rome2Rio | Non collegati all'itinerario |
| Costi di carburante e pedaggi | ViaMichelin, Fuel Flash | App separate, non collegate al viaggio |
| Spese di gruppo | Splitwise, Xe | Nessuna conversione di valuta integrata, nessun collegamento all'itinerario |
| Servizi utili (bagni) | Flush Toilet Finder | App separata |
| Alloggi | Booking, Wanderlog | La prenotazione non aggiorna da sola itinerario e budget |

Chi organizza viaggi finisce per fare tutto a mano, unendo i pezzi con documenti e chat con l'AI.

### 1.2 La visione

**Itinerea è un'unica app, open source e gratuita, senza pubblicità e senza server centrale, che sostituisce tutte queste app.** Permette di pianificare, condividere e vivere un viaggio. Il viaggio può essere un itinerario (a piedi o con i mezzi), un roadtrip in auto o in moto, oppure un mix dei due.

### 1.3 Obiettivi

| # | Obiettivo | Come si misura |
|---|---|---|
| O1 | Un solo posto per tutto il viaggio | Itinerario, percorsi, prenotazioni, biglietti, budget e mappa nella stessa app |
| O2 | Pianificare velocemente | Viaggio base (destinazione, date, primo giorno) creato in meno di 2 minuti. Azioni frequenti in massimo 2–3 tocchi |
| O3 | Gestire gli imprevisti | Ogni tappa e ogni percorso può avere alternative (piano A, B, C, D) attivabili con un tocco |
| O4 | Funzionare in viaggio anche senza internet | Mappa, biglietti, itinerario e budget consultabili e modificabili offline |
| O5 | Viaggiare in gruppo senza attriti | Modifica condivisa (tramite OneDrive, Dropbox, WebDAV o un server self-hosted), ruoli, spese divise con saldo finale |
| O6 | Roadtrip fatti bene | Percorsi non solo veloci (panoramici, con curve, senza autostrade o sterrato), soste carburante e ricarica pianificate, costi stimati |
| O7 | Tutto gratis e aperto | Codice open source, nessun pagamento, nessuna pubblicità, nessuna funzione bloccata |

### 1.4 Principi di prodotto

Ogni decisione di design e di sviluppo deve rispettare questi principi. In caso di conflitto valgono nell'ordine in cui sono elencati.

1. **Gratis, open source, senza pubblicità né pagamenti.** Nessun acquisto di alcun tipo, né l'app né dentro l'app. I punti viaggio dello shop si guadagnano solo viaggiando.
2. **Solo locale, nessun server centrale.** Il viaggio vive sul dispositivo. L'app funziona senza account e senza internet. Per condividere e sincronizzare si usa uno spazio scelto dall'utente (OneDrive, Dropbox, WebDAV, cartella locale o un server self-hosted; Google Drive solo per i propri dispositivi e i backup, su desktop). Il progetto non gestisce alcun server.
3. **Privacy di default.** Il progetto non raccoglie nessun dato: nessuna telemetria, nessun account Itinerea. I dati vanno solo dove l'utente decide (il suo spazio di sincronizzazione e i servizi esterni necessari per mappe, percorsi, meteo…).
4. **Pochi tocchi.** Se un'azione frequente richiede più di 3 tocchi, il design va rivisto.
5. **Onestà sui dati.** Quando un dato può essere vecchio o impreciso, l'app lo dice. Esempi: orari dei mezzi scaricati offline, stime dei consumi, percorsi panoramici calcolati, legalità del campeggio libero.
6. **Stessa app ovunque.** Android, Windows 11, macOS e Linux hanno le stesse funzioni. Il layout si adatta allo schermo, le funzioni no. **iOS:** l'app non viene distribuita (niente App Store, 4.9), ma il codice resta compatibile, così chi ha un Mac può compilarla per sé.
7. **Dati aperti e servizi intercambiabili.** Si usano fonti gratuite e aperte (OpenStreetMap, Wikidata, open data pubblici). Ogni servizio esterno può essere sostituito con un server dell'utente.

### 1.5 Cosa l'app NON fa (non-obiettivi)

Queste esclusioni sono decisioni prese, non dimenticanze:

- **Nessun server centrale, nessun account Itinerea, nessuna telemetria.**
- **Nessuna pubblicità, nessun pagamento, nessuna affiliazione.**
- **Nessuna prenotazione interna.** Hotel e alloggi si vedono nell'app e si prenotano su Booking tramite un link semplice. La conferma poi entra nell'app.
- **Nessuna community online centralizzata.** Gli itinerari si condividono come file (F4.3).
- **Nessun navigatore integrato curva per curva.** Per guidare, l'app apre la destinazione o il percorso in un'app esterna scelta dall'utente (Apple Maps, Google Maps, OpenStreetMap, Waze o un'altra app installata). Le tappe intermedie passano solo alle app che le accettano: F1.12 dice quali.
- **Nessuna integrazione con Apple Wallet o Google Wallet.**
- **Nessun archivio di documenti personali** (passaporto, patente, assicurazione).
- **Nessun movimento di denaro reale.** L'app registra chi deve cosa a chi, non fa pagamenti.
- **Nessuna AI generativa per i consigli.** I consigli si basano su dati e algoritmi (vedi sezione 6).
- **Nessuna partecipazione attiva per chi non ha l'app.** Chi non ha l'app può ricevere un PDF dell'itinerario con il link per scaricarla, ma non può modificare né essere aggiunto alle spese.
- **Copertura geografica iniziale: Europa** (decisione presa). I viaggi fuori dall'Europa **si possono creare**: mappa, percorsi, luoghi, meteo e cambi funzionano ovunque ci siano dati. Le funzioni con dati solo europei (prezzi carburante, pedaggi, badge, database veicoli) mostrano "Non disponibile in questo paese". Test e dati curati a mano si concentrano sull'Europa.

---

## 2. Utenti tipo e scenari d'uso

### 2.1 Utenti tipo (personas)

**P1 — L'organizzatore di gruppo**
Organizza viaggi per sé e per amici. Fa tutto lui e poi condivide. Vuole che gli altri vedano il piano, possano proporre modifiche e che le spese si dividano senza discussioni.
*Frustrazione principale:* gestire tutto tra app diverse, chat di gruppo e fogli di calcolo.

**P2 — Il viaggiatore multi-città con i mezzi**
Fa viaggi di 1–3 settimane in più città, spostandosi in treno, bus e metro. Ha voli, treni e musei prenotati con orari precisi.
*Frustrazione principale:* le prenotazioni sparse tra le email e nessun piano B quando qualcosa salta.

**P3 — Il roadtripper in auto**
Fa roadtrip di più giorni. Non vuole la strada più veloce ma quella più bella. Vuole sapere quanto spenderà di carburante e pedaggi e dove dormire, anche in auto o in campeggio.
*Frustrazione principale:* costruire a mano il percorso panoramico e calcolare i costi su siti diversi.

**P4 — Il motociclista**
Come P3, ma l'autonomia è minore, conta di più il tipo di strada (curve, niente sterrato, niente autostrade) e serve sapere dove fermarsi a fare rifornimento.
*Frustrazione principale:* nessuna app pianifica le soste in base all'autonomia reale del mezzo.

**P5 — Il collezionista di viaggi**
Gli piace tenere traccia di dove è stato, collezionare badge e mostrare il proprio profilo di viaggiatore.
*Motivazione:* la parte di gioco (badge, livelli, profilo).

### 2.2 Scenari d'uso

Gli scenari descrivono l'esperienza completa a cui tendere, con funzioni di **tutte le fasi** (sezione 6): non sono la descrizione dell'MVP.

**S1 — Weekend a Dublino (itinerario breve, P2)**
L'utente crea un viaggio "Itinerario" di 4 giorni. Condivide con l'app l'email di conferma del volo: volo, orari e posto vengono aggiunti da soli al giorno 1 e al giorno 4. Carica lo screenshot della carta d'imbarco con il QR, che resta disponibile offline. Aggiunge le tappe di ogni giorno cercandole sulla mappa: orari di apertura e informazioni arrivano in automatico. Il giorno 2 prevede una gita alle scogliere, con piano B "museo in centro" in caso di pioggia. Il meteo della vigilia segnala pioggia e l'utente attiva il piano B con un tocco.

**S2 — Due settimane in Giappone in gruppo (P1 + P2)**
*Nota: il Giappone è fuori dalla copertura iniziale (solo Europa). Lo scenario descrive l'esperienza completa a cui tendere.*
L'organizzatore crea il viaggio in uno spazio condiviso (es. Dropbox o una cartella WebDAV) e invita 3 amici: due come editor e uno solo in visualizzazione. Le modifiche arrivano agli altri in pochi secondi o minuti; se il gruppo usa un Itinerea Sync Server installato da uno di loro, in tempo reale. Le spese si registrano in yen e la conversione usa il cambio del giorno della spesa. Un amico presta soldi a un altro, e il prestito entra nel saldo. A fine viaggio l'app mostra chi deve quanto a chi, con pochi pagamenti (F2.2).

**S3 — Roma e Firenze in 7 giorni (assistente consigli)**
L'utente vuole vedere il Colosseo e gli Uffizi e ha 7 giorni. Chiede aiuto all'assistente, che gli fa alcune domande: approfondire Roma, approfondire Firenze, fare tappe a metà strada o vedere subito le due cose e poi altre regioni; ritmo; interessi; budget. Poi propone una distribuzione dei giorni e dei luoghi, che l'utente può accettare o modificare in parte.

**S4 — Viaggio misto (itinerario + roadtrip)**
Il viaggio parte come itinerario con i mezzi pubblici. Il giorno 5 l'utente noleggia un'auto e trasforma il viaggio in roadtrip **da quel giorno in poi**. Da lì compaiono le funzioni roadtrip: percorsi con preferenze, distributori, soste, costi.

**S5 — Roadtrip in moto in Germania (P4)**
L'utente inserisce la moto con consumo e capienza del serbatoio a mano (per le moto non esiste un database aperto, 5.2). Imposta le preferenze: panoramico in montagna, curve sì, autostrade no, sterrato no. L'app propone il percorso, e l'utente lo modifica facendolo passare da una strada che vuole fare. Con la pianificazione automatica delle soste attiva, l'app indica dove fare rifornimento entro l'autonomia della moto, preferendo i distributori più economici (in Germania i prezzi richiedono la chiave Tankerkönig personale e gratuita dell'utente, 5.2). Stima il costo totale del carburante. Per la notte segna un campeggio, e l'app ricorda di verificare le regole locali se si tratta di campeggio libero.

**S6 — In viaggio senza connessione**
In una zona senza rete l'utente apre la mappa scaricata, vede le tappe del giorno, registra una spesa e sposta una tappa. Quando torna la connessione tutto si sincronizza con gli altri partecipanti senza conflitti. Gli orari dei mezzi consultati offline mostrano l'avviso che potrebbero non essere aggiornati.

**S7 — Badge di Roma (P5)**
L'utente visita il Colosseo, il Pantheon e i Fori Imperiali. La visita viene confermata dal GPS sul posto e sblocca il badge "Roma", livello 1. Visitando altri luoghi della lista (Circo Massimo, Fontana di Trevi, Musei Capitolini…) il badge sale di livello fino al 10, "Hai visto tutta Roma". Le visite contano anche per badge più grandi, come "Lazio" e "Italia", che includono monumenti importanti anche nei paesi più piccoli.

---

## 3. Glossario

Questi termini vanno usati in modo coerente nel codice, nell'interfaccia e nei documenti. Tra parentesi c'è il nome inglese da usare nel codice.

| Termine | Codice | Definizione |
|---|---|---|
| **Viaggio** | `Trip` | Il contenitore principale. Ha nome, date, partecipanti, giorni, budget e uno o più segmenti. |
| **Segmento** | `Segment` | Una porzione continua di giorni dello stesso tipo: **Itinerario** (a piedi o con i mezzi) o **Roadtrip** (auto o moto). Un viaggio misto ha più segmenti, per esempio giorni 1–4 itinerario e giorni 5–10 roadtrip. Il cambio di tipo vale dal giorno scelto in poi. |
| **Giorno** | `Day` | Un giorno del viaggio. Contiene tappe, tratte, alloggio della notte ed eventuale budget giornaliero. |
| **Tappa** | `Stop` | Un luogo o un'attività in un giorno. Campi principali: orario, durata, note, costo, link, allegati, stato (da visitare / visitata / saltata). Può essere collegata a una prenotazione. |
| **Tempo libero** | — | Tempo che avanza prima di una tappa a orario fisso (F1.3). L'assistente propone come usarlo (F3.1). |
| **Tratta** | `Leg` | Lo spostamento tra due tappe consecutive. Ha un mezzo (auto, moto, a piedi, bus, treno, metro, traghetto, aereo…), un percorso, durata e costo stimati. |
| **Alternativa (Piano A/B/C/D)** | campo `plan` | Opzioni di riserva per una tappa o per una tratta. Il piano A è quello attivo di default. Gli altri si attivano a mano con un tocco. Massimo 4 piani (A–D). |
| **Posizione** | `StopSlot` / `LegSlot` | Il posto di una tappa o di una tratta nel giorno. Contiene i piani A–D e indica quale è attivo (8.3). |
| **Percorso** | `Route` | Il tracciato geografico di una tratta, calcolato in base al profilo di percorso e modificabile dall'utente. |
| **Profilo di percorso** | `RouteProfile` | Le preferenze per calcolare il percorso: più veloce / panoramico (mare, lago, montagna) / con curve; evita autostrade, pedaggi, traghetti. Lo sterrato si segnala, non si evita (F1.5, deciso il 05/12/2026). Vale per qualsiasi veicolo. |
| **Prenotazione** | `Booking` | Una prenotazione con orario vincolante: volo, treno, bus, traghetto, hotel, museo, noleggio auto, ecc. Si crea da email, PDF o screenshot, oppure a mano. Ha un orario fisso: il ricalcolo automatico degli orari non la sposta (F1.3). |
| **Allegato** | `Attachment` | File salvato in locale e collegato a una tappa, una tratta, una prenotazione o una spesa: PDF, screenshot, biglietto con QR. Disponibile offline. |
| **Alloggio** | `Lodging` | Dove si dorme una notte: hotel/B&B, campeggio, area sosta, notte in auto. Collegato ai giorni corrispondenti, con check-in e check-out. |
| **Partecipante** | `Participant` | Persona che partecipa al viaggio: ha l'app installata e accesso allo spazio di sincronizzazione del viaggio. Non esistono account Itinerea: è identificata da un profilo locale (nome + ID) collegato all'account del servizio usato. |
| **Ruolo** | `Role` | Permessi di un partecipante: **Proprietario** (tutto, compresi inviti ed eliminazione), **Editor** (modifica itinerario e spese), **Visualizzatore** (solo lettura). In modalità file coincidono con i permessi di condivisione della cartella (4.4). |
| **Spazio di sincronizzazione** | `SyncSpace` | Dove si salvano e si scambiano i dati di un viaggio: OneDrive, Dropbox, WebDAV, cartella locale (**modalità file**) oppure Itinerea Sync Server (**modalità server**). **Google Drive** vale solo per la sincronizzazione personale e i backup, e solo su desktop (deciso il 14/11/2026, 16.3). iCloud Drive è escluso. |
| **Fornitore** | `Provider` (nel codice: `ServiceProvider`, perché `Provider` è già una classe di Riverpod; le interfacce di categoria si chiamano `RoutingProvider`, `WeatherProvider`…) | Il servizio esterno usato per un tipo di dato (mappa, percorsi, ricerca, mezzi, meteo…). Di default è un servizio pubblico, sostituibile con un server dell'utente. |
| **Pacchetto dati** | `DataPack` | File scaricato e usato offline: regione di mappa (PMTiles o MBTiles), luoghi di una zona, database veicoli, liste dei badge, tabelle pedaggi. |
| **Budget** | campi `budgetMode`, `budgetTotal` (Trip) e `budget` (Day) | Limite di spesa del viaggio: generale oppure per giorno. |
| **Spesa** | `Expense` | Un costo sostenuto: importo, valuta, cambio del giorno, chi ha pagato, come si divide, categoria, foto dello scontrino facoltativa. |
| **Divisione** | `Split` | Come una spesa si ripartisce tra i partecipanti: in parti uguali, a percentuale, a quote o per importi esatti. Si sceglie per ogni spesa. |
| **Prestito** | `Loan` | Denaro prestato da un partecipante a un altro, fuori dalle spese comuni. Entra nel saldo. |
| **Saldo** | `Settlement` | Il riepilogo "chi deve quanto a chi", con pochi pagamenti (al massimo numero di persone − 1, F2.2). Si calcola, non si salva. |
| **Rimborso** | `Repayment` | Un pagamento con cui un partecipante salda un debito; entra nel saldo. |
| **Veicolo** | `Vehicle` | Auto o moto dell'utente: modello, tipo di alimentazione, consumo, capienza serbatoio o batteria, autonomia. Dati compilati dal database quando possibile, sempre modificabili. |
| **Sosta pianificata** | `Stop` con `kind` = `refuel` / `charge` | Rifornimento o ricarica proposti dall'app in base all'autonomia del veicolo, oppure inseriti dall'utente se ha scelto la pianificazione manuale. |
| **Luogo** | `Place` (`PlaceSnapshot` nel viaggio, `PlaceDetails` nella cache) | Un punto d'interesse sulla mappa (monumento, museo, ristorante, distributore, bagno, campeggio…), con le informazioni prese dalle fonti dati. |
| **Assistente** | `PlannerAssistant` | La procedura guidata, facoltativa, che fa domande all'utente e propone come distribuire giorni e luoghi. |
| **Visita verificata** | `VerifiedVisit` | La visita a un luogo confermata dal GPS sul posto. Serve per badge e punti. |
| **Badge** | `Badge` | Riconoscimento legato a un'area geografica (città, regione o nazione) oppure a un traguardo speciale (es. passi alpini, km in moto, 11.3). Ha livelli da 1 a 10, che salgono con le visite verificate ai luoghi della sua lista. |
| **Punti viaggio** | `PointsLedger` (movimenti) | Valuta interna dell'app. Si guadagnano **solo viaggiando** (non si possono comprare) e si spendono solo in oggetti estetici nello shop. |
| **Itinerario condiviso** | `SharedItinerary` | Copia anonimizzata di un viaggio, esportata come file `.itinerea`, che altri possono importare e copiare (F4.3). |

---

## 4. Architettura tecnica

> Le librerie nominate in questa sezione sono quelle consigliate a novembre 2026. All'avvio di ogni fase si controlla che siano ancora mantenute; se una è stata abbandonata, si sceglie un'alternativa equivalente e si aggiorna il documento.

### 4.1 Panoramica

L'architettura è **interamente locale, senza server centrale** (decisione dell'11/11/2026). Il progetto Itinerea non gestisce server, account o database online. Ogni dispositivo contiene l'app completa. Per condividere e sincronizzare, l'app usa uno **spazio di sincronizzazione** scelto dall'utente.

```
┌──────────────────────────────────────────────────────────────┐
│  APP (Flutter) — Android · Windows · macOS · Linux           │
│  ┌──────────────┐ ┌──────────────┐ ┌───────────────────────┐ │
│  │ DB locale    │ │ Allegati     │ │ Motore di sync        │ │
│  │ (SQLite)     │ │ locali (PDF, │ │ (log delle modifiche, │ │
│  │              │ │ QR, foto)    │ │ unione senza conflitti)│ │
│  └──────────────┘ └──────────────┘ └───────────────────────┘ │
│  Pacchetti offline: mappe, luoghi, orari, dati statici       │
└───────────────┬──────────────────────────────┬───────────────┘
                │ (facoltativo, scelto         │ (quando online)
                │  dall'utente)                ▼
                ▼                    ┌───────────────────────────────┐
┌─────────────────────────────────┐  │ Servizi pubblici esterni      │
│ Spazio di sincronizzazione      │  │ (fornitori intercambiabili):  │
│ • Google Drive (solo personale) │  │ mappa, percorsi, ricerca,     │
│ • Microsoft OneDrive · Dropbox  │  │ mezzi, meteo, cambi,          │
│ • WebDAV (Nextcloud, NAS…)      │  │ carburante, POI OSM           │
│ • Cartella locale (Syncthing…)  │  │ + pacchetti dati statici      │
│ • Itinerea Sync Server          │  │   (GitHub Releases)           │
│   (self-hosted dall'utente)     │  └───────────────────────────────┘
└─────────────────────────────────┘
```

**Regola d'oro:** nessun componente esterno è indispensabile. Senza internet, senza spazio di sincronizzazione o con un servizio esterno non disponibile, l'utente continua a consultare e modificare i propri viaggi. Le modifiche si sincronizzano appena possibile.

### 4.2 Stack del client

| Ambito | Scelta | Note |
|---|---|---|
| Framework | **Flutter** (canale stable, almeno 3.50.2), linguaggio Dart | Con la 3.50.0 e la 3.50.1 l'app Windows può chiudersi da sola con la mappa aperta, e su tutte le piattaforme `gen-l10n` genera delegati che non servono l'app (decisioni del 27/12/2026). Un solo codice: Android, Windows, macOS, Linux distribuiti; iOS compilabile |
| Interfaccia | Pacchetto **material_ui** (team Flutter, BSD-3) | Da Flutter 3.50 Material non fa più parte dell'SDK. I delegati di localizzazione sono quelli di `material_ui` (`GlobalMaterialLocalizations.delegates`), non quelli di `flutter_localizations` (decisione M0); dalla 3.50.2 li contiene già l'elenco generato `AppLocalizations.localizationsDelegates` |
| Gestione dello stato | Riverpod | Senza generatore di codice: provider scritti a mano (decisione M0) |
| Database locale | SQLite tramite **drift** | Query tipizzate, migrazioni, funziona su tutte le piattaforme. Il pacchetto `sqlite3`, che arriva con drift, deve essere almeno il 3.9.2: con il 3.9.1 l'app Windows può andare in errore mentre si chiude (decisione del 02/01/2027). Due database: dati e cache (8.2). Il codice generato non è versionato: lo crea `dart run tool/generate.dart` |
| Fusi orari | **timezone** (elenco dei fusi IANA, incluso nell'app) e **flutter_timezone** (fuso del dispositivo) | Nessuna richiesta di rete. Il fuso si salva con la sua origine (8.3) |
| Mappa | **flutter_map** + **vector_map_tiles** (BSD-3) | Tile vettoriali su Android, iOS, Linux, macOS e Windows, con stili in formato JSON (lo stile deve corrispondere allo schema delle tile, 4.6). **Esito M1 (13/11/2026): funziona con limiti** (R14). Versioni provate: `flutter_map` 8.3.2 e `vector_map_tiles` **9.0.0-beta.13** (la stabile 8.0.0 è di due anni fa e richiede `flutter_map` 7; la 10 beta richiede il canale *main* di Flutter ed è esclusa). Si usa **solo la modalità `raster`** del livello (tile vettoriali disegnate in immagini sul dispositivo): la modalità `vector` è troppo lenta. Ogni stile deve ricevere un identificativo proprio, perché gli stili OpenFreeMap non hanno il campo `id`. La versione va fissata esatta nel `pubspec`. Il pacchetto `maplibre` per Flutter è stato valutato ed escluso il 06/12/2026 (R14). **In M4 (18/12/2026):** `flutter_map` 8.4.0, `vector_map_tiles` 9.0.0-beta.13 e `vector_tile_renderer` 6.1.0, versioni fissate. Su pub.dev i due pacchetti vettoriali risultano dismessi (*discontinued*): se un Flutter futuro li rompe, si copiano nel repository (BSD-3-Clause, R14). Li usano solo `core/providers/openfreemap_map.dart` e `features/map/trip_map.dart`. |
| Mappe offline | **pmtiles** (BSD-2, lettura di archivi PMTiles locali o remoti) + **vector_map_tiles_pmtiles** (MIT) | Vedi 4.6 e sezione 9 |
| Navigazione | Link diretti alle app esterne con `url_launcher`: Apple Maps, Google Maps, OpenStreetMap e Waze con un link web, le altre app Android (OsmAnd, Organic Maps…) con un link `geo:` (F1.12) | Il navigatore interno è un non-obiettivo (1.5). Nessuna chiave e nessuna richiesta fatta dall'app |
| Lingue | Sistema di localizzazione ufficiale Flutter (file ARB) | Italiano e inglese al lancio |
| Notifiche | flutter_local_notifications | **Solo notifiche locali**, calcolate sul dispositivo. Niente notifiche push: richiederebbero un server. |
| Sincronizzazione | Client REST per Google Drive, Microsoft Graph (OneDrive) e Dropbox, client WebDAV, accesso a cartella locale, client WebSocket per il Sync Server | Login OAuth con PKCE nel browser di sistema. Google Drive: solo sincronizzazione personale e backup, solo su desktop (16.3). iCloud Drive escluso (l'app non è distribuita sugli store Apple). |
| Dipendenze | **Preferire librerie open source** | Evitare SDK proprietari (es. Google Play Services, Firebase), così l'app può entrare in F-Droid |
| Altre librerie | Scelte durante lo sviluppo | PDF (F1.14), posizione, condivisione, apertura di link, selettore di file e simili: le propone Claude Code rispettando le regole di CLAUDE.md (licenza, piattaforme, manutenzione) |

### 4.3 Dati locali e sincronizzazione

**Identificativi.** Ogni entità del glossario (Viaggio, Giorno, Tappa, Spesa…) ha un ID univoco generato sul dispositivo (UUID v7), così si possono creare dati offline senza chiedere nulla a nessuno.

**Strategia di unione delle modifiche (CRDT).** Più persone possono modificare lo stesso viaggio, anche offline, e le modifiche si uniscono senza conflitti:

- **Campi semplici** (orario, costo, nome, stato…): *last-writer-wins per campo*. Ogni campo ha un timestamp logico ibrido (HLC). Se due persone cambiano lo stesso campo, vince la modifica più recente. Se cambiano campi diversi della stessa tappa, si mantengono entrambe.
- **Ordine delle liste** (ordine delle tappe in un giorno): indici frazionari. Spostare una tappa non riscrive l'intera lista.
- **Eliminazioni:** cancellazione logica (tombstone), così una tappa eliminata offline non "risorge" alla sincronizzazione.
- **Testo delle note:**
  - **Cronologia delle versioni:** ogni nota conserva le versioni precedenti, consultabili e ripristinabili.
  - **Modifiche contemporanee:** vince l'ultima modifica e la versione dell'altra persona resta nella cronologia, quindi nulla va perso.
  - **Blocco morbido** ("Nome sta scrivendo…", rilascio dopo 10 secondi senza digitazione): **solo con l'Itinerea Sync Server**, l'unica modalità abbastanza veloce da renderlo affidabile.
  - **Più avanti:** la scrittura simultanea carattere per carattere, come in Google Docs, con un CRDT di testo (per esempio `dart_crdt`, compatibile con Yjs) quando le librerie Dart saranno mature. Oggi sono pre-1.0.

**Log delle modifiche.** Ogni modifica locale viene salvata come operazione in una tabella dedicata. Il motore di sync scrive le operazioni nuove nello spazio di sincronizzazione e legge quelle degli altri dispositivi.

**Due modalità di sincronizzazione:**

| | **Modalità file** | **Modalità server** |
|---|---|---|
| Spazi | OneDrive, Dropbox, WebDAV, cartella locale (es. sincronizzata da Syncthing). Google Drive solo per i dispositivi di una stessa persona, su desktop | Itinerea Sync Server installato dall'utente |
| Come funziona | Ogni viaggio è una cartella. Ogni dispositivo scrive i propri file di operazioni in una sua sottocartella (`ops/<idDispositivo>/`) e legge quelli degli altri. Periodicamente si scrive un'istantanea completa per velocizzare l'apertura. | Le operazioni passano dal server via WebSocket e arrivano subito agli altri |
| Tempo di arrivo delle modifiche | **Da pochi secondi a qualche minuto**: l'app controlla le novità all'apertura, ogni 30 secondi mentre è in primo piano e con "Aggiorna" | **Entro 2 secondi** |
| Presenza ("chi sta guardando") | No | Sì |
| Blocco morbido delle note | No | Sì |
| Ruoli | Permessi di condivisione della cartella (4.4) | Applicati dal server |

**Allegati.** Sono file salvati nella cartella del viaggio, nominati con l'impronta (hash) del contenuto, così lo stesso file non si copia due volte.

**Senza spazio di sincronizzazione:** i dati restano solo sul dispositivo, con backup facoltativo (4.5).

**Backup di Android spento** (decisione dell'utente del 23/12/2026). Senza un'indicazione dell'app, Android copia i suoi dati nell'account Google dell'utente e, quando si cambia telefono, sul telefono nuovo. Itinerea lo impedisce, perché i dati devono restare sul dispositivo e perché la copia porterebbe con sé anche l'ID del dispositivo, che deve essere unico (8.1). Nel manifest:
- `allowBackup="false"` spegne la copia nell'account Google su ogni versione di Android;
- `dataExtractionRules` esclude tutte le cartelle dell'app, sia dalla copia nell'account sia dal passaggio diretto tra telefoni. Serve da Android 12: la documentazione avverte che su alcuni telefoni `allowBackup="false"` da solo non ferma il passaggio diretto. Così è andata sull'emulatore il 23/12/2026: senza le regole il database veniva copiato, con le regole no (risposte esatte in `DECISIONS.md`).

**Conseguenza: fino a M6 chi cambia telefono o disinstalla l'app non ritrova i viaggi.** Da M6 si usano i backup di Itinerea (4.5). A quel punto si valuta se riammettere il passaggio diretto tra telefoni, con un nuovo ID del dispositivo sul telefono nuovo (punto aperto in `DECISIONS.md`).

**Cifratura end-to-end (Fase 2, facoltativa per viaggio):**
- Proposta come scelta consigliata quando un viaggio usa Google Drive, OneDrive o Dropbox: così il fornitore del cloud non può leggerne il contenuto. Non serve per cartella locale e Sync Server dell'utente, ma si può attivare comunque.
- Ogni viaggio ha una chiave casuale. La chiave viaggia **dentro il link di invito**, quindi i compagni non devono fare nulla di più.
- Alla creazione l'app mostra un **codice di recupero** da conservare. Chi perde tutti i dispositivi e il codice non può più leggere il viaggio dal cloud: l'app lo spiega chiaramente prima di attivare la cifratura.
- Algoritmi standard (es. XChaCha20-Poly1305) tramite una libreria crittografica affermata, mai implementazioni fatte in casa.

> **Da validare con un prototipo:** modalità file con 2–5 dispositivi sullo stesso viaggio, modifiche offline e riconnessione. In M1 si prova **Google Drive** (il caso più incerto, R1); OneDrive e Dropbox si provano prima di iniziare la Fase 2.
>
> **Esito della prova su Google Drive (14/11/2026, dettagli in 16.3):** con il permesso `drive.file` il formato "una cartella per dispositivo, tanti file di operazioni" (8.6) **non funziona tra account diversi**: i file creati dall'app di un partecipante sono invisibili all'app degli altri. Funziona invece un **file con identificativo fisso**, scelto una volta sola da ogni partecipante con il selettore di Google: lo leggono e lo scrivono tutti. **Deciso il 14/11/2026:** Google Drive non è uno spazio per i gruppi; resta per la sincronizzazione personale e i backup, solo su desktop. Su Android non esiste oggi un modo ammesso di fare il login a Google senza Google Play Services. La sincronizzazione tra dispositivi dello stesso account non è ancora stata provata: va verificata prima di implementarla (F1.13).

### 4.4 Partecipanti, inviti e ruoli senza server

- **Nessun account Itinerea.** Ogni installazione ha un **profilo locale** (nome visualizzato + ID generato). Nel viaggio, il partecipante è identificato da questo profilo e dall'account del servizio usato (es. l'account Dropbox).
- **Tutti i partecipanti di un viaggio usano lo stesso spazio**, scelto da chi crea il viaggio. Con Dropbox, ognuno deve avere un account Dropbox; con il Sync Server, le credenziali di quel server.
- **Invito:** il proprietario condivide la cartella del viaggio (o lo invita sul Sync Server) e l'app genera un **link o codice di invito** che, aperto in Itinerea, collega il viaggio.
- **Ruoli in modalità file:** sono i **permessi della cartella**. Chi ha accesso in sola lettura è **Visualizzatore**: il servizio stesso gli impedisce di scrivere. Chi può scrivere è **Editor**. Il **Proprietario** è chi possiede la cartella. L'app mostra e modifica i ruoli attraverso le funzioni di condivisione del servizio, dove l'API lo permette; dove non lo permette, spiega passo passo come cambiarli dal sito del servizio.
- **Ruoli in modalità server:** applicati dal Sync Server.

> **Rischi tecnici da verificare con il prototipo:**
> - Google Drive: con il permesso più ristretto (`drive.file`, accesso solo ai file creati o aperti dall'app) l'accesso a una cartella **condivisa da un altro utente** potrebbe richiedere che l'invitato la apra tramite il selettore di file di Google. Va provato. Il client OAuth va registrato presso Google, Microsoft e Dropbox a nome del progetto. **Provato il 14/11/2026 (16.3):** senza selettore l'invitato non vede nulla (la cartella risponde 404 e l'elenco "condivisi con me" è vuoto); con il selettore ottiene accesso **solo agli elementi scelti, non al contenuto delle cartelle scelte**. L'invito deve quindi contenere l'identificativo della cartella, e i ruoli non si sono potuti cambiare dall'app dopo che l'invitato aveva scritto nella cartella. **Deciso il 14/11/2026:** Google Drive non si usa per i gruppi.
> - Microsoft OneDrive: condivisione di cartelle tra account personali via Microsoft Graph.
> - Dropbox: condivisione di cartelle tra account e permessi di sola lettura tramite API.

### 4.5 Backup ed esportazione

Il backup serve a **non perdere i dati** e a spostarli tra dispositivi senza spazio di sincronizzazione. Lo spazio di sincronizzazione, quando c'è, fa già anche da backup.

- **Formato:** un file `.itinerea` per viaggio (JSON + allegati in un unico pacchetto compresso), con password facoltativa per cifrarlo. Lo stesso formato serve per condividere itinerari (F4.3).
- **Destinazioni:** Google Drive (solo su desktop), OneDrive, Dropbox, WebDAV oppure un file salvato dove vuole l'utente.
- **Automatico:** l'utente sceglie la frequenza (a ogni modifica / giornaliero / manuale).
- **Ripristino:** si importa il file e il viaggio torna com'era.

### 4.6 Servizi esterni, fornitori intercambiabili e dati statici

**Fornitori intercambiabili.** Ogni servizio esterno (mappa, percorsi, ricerca, mezzi, meteo…) è usato tramite un'interfaccia comune. Di default l'app usa un servizio pubblico gratuito (sezione 5). Nelle impostazioni l'utente può indicare **l'indirizzo di un proprio server** (per esempio un suo GraphHopper o Valhalla, Photon, MOTIS o server di mappe). Così chi vuole può fare tutto in self-hosting, e se un servizio pubblico chiude basta cambiare indirizzo.

| Servizio | Dove gira | Cosa fa |
|---|---|---|
| **Mappa base online** | Servizio pubblico (OpenFreeMap) o server dell'utente | Tile vettoriali della mappa |
| **Mappe offline** | **Sul dispositivo** | L'app scarica dall'archivio PMTiles pubblico di **OpenFreeMap** solo le tile della regione scelta (richieste parziali HTTP) e le salva in un archivio locale. Si usa OpenFreeMap anche offline perché ha **lo stesso schema delle tile** (OpenMapTiles) della mappa online, quindi lo stesso stile grafico. **Esito M1 (13/11/2026):** la mappa offline funziona, ma la strada descritta qui (richieste parziali sul planet PMTiles) non è quella prevista dalle condizioni d'uso di OpenFreeMap e il pacchetto per leggere PMTiles oggi non è compatibile con il resto dello stack. Tre strade provate e **decisione in sospeso**: vedi 16.3. |
| **Luoghi dei livelli** (bagni, distributori, colonnine, campeggi, hotel, attrazioni) | **Sul dispositivo** | L'app li legge dalle tile di OpenFreeMap che la mappa ha già scaricato: nessun servizio in più (5.2, F1.7). Offline arrivano con le mappe di F2.8 |
| **Calcolo percorsi** | Servizio pubblico (Valhalla di FOSSGIS) o server dell'utente | Percorsi auto, moto, bici e a piedi con preferenze. "Con curve" in moto usa l'opzione `use_curvature` di Valhalla (F1.5, decisione del 17/12/2026); il panoramico, e le curve in auto (F3.4), si ottengono **valutando sul dispositivo** più percorsi alternativi (5.2). |
| **Altitudine** | Servizio pubblico (5.2) o server dell'utente | Quote lungo i percorsi, per il panoramico "montagna" (F3.4) |
| **Ricerca luoghi e indirizzi** | Servizio pubblico (Photon) o server dell'utente | |
| **Mezzi pubblici** | Servizio pubblico (Transitous) o server MOTIS dell'utente | |
| **Prezzi carburante** | Chiamate dirette dall'app alle fonti ufficiali | Nessun intermediario |
| **Lettura prenotazioni** | **Sul dispositivo** | Dati strutturati delle email, codici a barre delle carte d'imbarco, testo dei PDF (F2.3) |
| **Dati statici** (database veicoli, liste dei badge, tabelle pedaggi e vignette) | **File statici pubblicati su GitHub Releases** | Generati da script nel repository e scaricati dall'app. Non è un server: sono file scaricabili, gratuiti, aggiornati a ogni rilascio. |

**Mappa base online in M4 (passo 4, 18/12/2026).** Lo stile (JSON), il suo TileJSON e gli sprite (solo la versione @2x) li legge l'app, con il suo trasporto: User-Agent, tempi e dimensioni massime come per gli altri servizi (5.4, 13). Si salvano nella cartella cache dell'app e si rileggono al più una volta al giorno, all'apertura della mappa; senza rete si usa la copia salvata. Anche le tile passano dal trasporto dell'app, tramite un `VectorTileProvider` scritto per Itinerea: implementa un'interfaccia di `vector_map_tiles` e va ricontrollato a ogni aggiornamento del pacchetto (R14). Regole della cache delle tile:
- cartella cache dell'app (`map_tiles`), al massimo 100 MB, ogni tile vale 30 giorni. Si scaricano solo le tile dell'area guardata, mai in anticipo né in sottofondo (condizioni di OpenFreeMap, 5.6);
- si salvano solo le risposte 200 (vuote o che sono davvero una tile vettoriale) e 404 (come tile vuota). Un 404 vale solo se l'indirizzo delle tile viene da un TileJSON letto da meno di un'ora; altrimenti si rilegge il TileJSON e si riprova una volta, perché la versione settimanale delle tile può essere sparita;
- 429, errori 5xx, tempo scaduto, assenza di rete, risposte troppo grandi o rotte non si salvano mai: la tile si richiede quando torna in vista. Quelle che mancano per la rete si richiedono anche quando la scritta "Offline" sparisce (F1.7, 29/12/2026), a pausa finita se il servizio ne ha chiesta una;
- dopo un 429 o un 503, anche dello stile o del TileJSON, nessuna tile si chiede per 30 secondi: si usano solo quelle salvate.

**Luoghi dei livelli (passo 6, 23/12/2026).** I luoghi stanno nello strato `poi` delle tile di zoom 14, le stesse che la mappa disegna da quello zoom in su. Per ogni tile visibile l'app usa, nell'ordine: i luoghi già letti in questa sessione, la risposta appena arrivata o in arrivo per la mappa, il file nella cache, e solo se non c'è niente di questo il servizio, con le stesse regole qui sopra. Le tile si leggono in un *isolate*, fuori dal thread dell'interfaccia. Una tile rovinata si salta e le altre si vedono.

I nomi di vie e città si disegnano con i caratteri del dispositivo: il pacchetto non usa i *glyphs* dello stile. Offline quindi si vedono senza salvare altro (verificato con immagini disegnate senza rete). Lo stile riceve un identificativo per tema e una versione che segue il suo contenuto e la lingua dell'app: quando cambia, le immagini delle tile si ridisegnano. Mentre legge lo stile, l'app fa tre modifiche. I nomi passano nella lingua dell'app (14.4). I livelli delle scritte sono in due copie, fino a zoom 11 e da zoom 12, per il loro ordine (F1.7). Il rilievo (una sorgente raster che lo stile disegna sotto lo zoom 7) è tolto: il pacchetto terrebbe per tutta la sessione un'immagine non scaricata, lasciando la zona vuota, e le mappe offline (F2.8) non lo hanno. Così la mappa è uguale online e offline.

### 4.7 Itinerea Sync Server (facoltativo, self-hosted)

Un piccolo server **incluso nel repository**, che **chi vuole installa per sé** (a casa, su un NAS o su un VPS). Il progetto non ne gestisce nessuna istanza pubblica.

- **Funzioni:** smistamento delle operazioni in tempo reale (WebSocket), archivio dei viaggi e degli allegati, utenti e ruoli, presenza, blocco morbido delle note.
- **Installazione:** un'immagine Docker e un singolo eseguibile. Configurazione minima: indirizzo, utenti, cartella dati.
- **Tecnologia proposta:** Dart (stesso linguaggio dell'app, modelli condivisi) con SQLite. *Alternativa:* PocketBase. **La scelta definitiva si fa all'inizio della Fase 2**; fino ad allora `/sync-server` contiene solo struttura e README (15.1).
- **Fase:** 2, insieme alla collaborazione.

### 4.8 Struttura del repository

Un unico repository GitHub pubblico (monorepo), così Claude Code ha tutto il contesto in un posto:

```
/app                Flutter (tutte le piattaforme)
  /lib
    /core           modelli, database, sync, fornitori, utilità
    /features       una cartella per funzione (trip, map, budget, bookings…)
    /l10n           traduzioni (file ARB); i file generati (/l10n/generated) non sono versionati
  /test             test automatici
  /tool             script di controllo (es. intestazione SPDX)
  /prototypes       prove di M1, separate dal codice dell'app
/sync-server        Itinerea Sync Server (facoltativo, self-hosted) + Dockerfile
/data-packs         script che generano i dati statici: veicoli, badge, pedaggi
/docs               PRD.md, DECISIONS.md (decisioni), DESIGN.md (stile), ROADMAP.md (avanzamento)
/.github            workflow della CI, modelli di issue, FUNDING.yml, dependabot.yml
/.claude/agents     subagenti in sola lettura di Claude Code (regole in CLAUDE.md §1)
README.md           presentazione (in inglese, con una sezione in italiano)
LICENSE             testo della GPL-3.0 (il progetto è GPL-3.0-or-later)
LICENSE-DATA.md     licenze dei dati (12.1)
CONTRIBUTING.md     come contribuire (codice, traduzioni, pedaggi, regole prenotazioni, badge, grafiche)
CODE_OF_CONDUCT.md  Contributor Covenant
SECURITY.md         come segnalare una vulnerabilità (segnalazione privata di GitHub)
CLAUDE.md           regole per Claude Code
```

### 4.9 Distribuzione e aggiornamenti

**Canali (decisione presa):**

| Canale | Piattaforme | Aggiornamenti | Note |
|---|---|---|---|
| **GitHub Releases** | Android (APK), Windows (installer, formato da scegliere in M7), macOS (DMG), Linux (AppImage) | Controllo nell'app (vedi sotto) | Sempre disponibile, è il canale di riferimento |
| **Google Play** | Android | Automatici dallo store | Iscrizione sviluppatore una tantum. Per i nuovi account personali Google chiede un **test chiuso con almeno 12 tester per 14 giorni consecutivi** prima della pubblicazione: vanno trovati per tempo (amici, compagni di corso). |
| **F-Droid** | Android | Automatici dallo store | Compila l'app dal codice sorgente. Richiede solo dipendenze open source. Segnalerà probabilmente l'"anti-funzione" *NonFreeNet*, perché l'app può usare servizi non liberi (OneDrive, Dropbox; Google Drive su Android non è disponibile): è normale e non impedisce la pubblicazione. |
| **Flathub** | Linux | Automatici | Gratuito |
| *Non usati* | iOS (App Store), Microsoft Store, Mac App Store | — | Decisione presa |

**Conseguenze da sapere:**
- **iPhone e iPad:** nessun modo pratico di installare l'app. Il codice resta compatibile (1.4).
- **macOS e Windows senza firma a pagamento:** all'apertura il sistema mostra un avviso (Gatekeeper su macOS, SmartScreen su Windows). Il README e la pagina dei download spiegano come aprire comunque l'app.
- **Verifica degli sviluppatori Android:** Google sta introducendo la registrazione obbligatoria degli sviluppatori anche per le app installate fuori da Google Play (già in vigore dal 30/09/2026 in Brasile, Indonesia, Singapore e Thailandia, globale dal 2027). Con l'account Google Play lo sviluppatore è già verificato: andranno **registrati anche i nomi di pacchetto** dell'APK su GitHub. F-Droid si oppone a questa misura e il suo funzionamento futuro è incerto: rischio da seguire (sezione 16).
- **Firma e build riproducibili:** l'obiettivo è che la build di F-Droid sia identica a quella di GitHub (build riproducibili), così F-Droid può distribuire l'APK con la firma dello sviluppatore e gli utenti possono passare da un canale all'altro senza disinstallare.

**Aggiornamenti:**
- **Store (Google Play, F-Droid, Flathub):** l'app si aggiorna come tutte le altre, gestita dallo store.
- **Versione da GitHub:** all'avvio, al massimo una volta al giorno, l'app controlla le release pubbliche su GitHub. Se c'è una versione nuova mostra "Nuova versione disponibile" con le novità e un pulsante per scaricarla. Su Android il sistema chiede sempre conferma prima di installare; su desktop si scarica il nuovo installer o AppImage. Il controllo si può disattivare e non invia nessun dato personale.
- L'app sa da quale canale proviene grazie a un parametro di compilazione (es. `--dart-define=DISTRIBUTION=github|play|fdroid|flathub`) e mostra il controllo GitHub **solo** nelle build per GitHub. Le build per Google Play, F-Droid e Flathub non contengono nessun controllo degli aggiornamenti: lì li gestisce lo store (Google Play vieta espressamente alle app di aggiornarsi da sole).
- **Pacchetti dati** (veicoli, badge, pedaggi): hanno una versione propria e si aggiornano **senza aggiornare l'app**. L'app controlla se esistono pacchetti più recenti e li scarica in background quando è connessa (anche solo su Wi-Fi, a scelta).
- **Migrazioni:** ogni versione nuova deve leggere i dati e i file di sincronizzazione delle versioni precedenti. In un viaggio di gruppo possono convivere versioni diverse dell'app: il formato delle operazioni è versionato e un'app vecchia avvisa "Aggiorna Itinerea per vedere tutte le modifiche" invece di rompere i dati.

### 4.10 Costi

- **Per il progetto: 0 € al mese.** Nessun server, nessuno storage, nessuna API a pagamento.
- **Una tantum:** iscrizione sviluppatore Google Play. Facoltativo: un dominio per il sito.
- **Per gli utenti:** l'app è gratuita. Chi sceglie il self-hosting paga il proprio server, se ne ha uno a pagamento.

### 4.11 Donazioni (facoltative)

- **GitHub Sponsors** (decisione presa): integrato nel repository; per gli account personali GitHub non trattiene commissioni.
- Il link compare **solo** nel README, nella pagina dello store (anche F-Droid ha un campo "Dona") e nella schermata "Informazioni" dell'app. **Mai** popup, promemoria o richieste durante l'uso.
- Le donazioni non sbloccano nulla: niente funzioni, punti o oggetti estetici.
- Le donazioni ricevute sono reddito: prima di attivarle conviene chiedere a un commercialista come dichiararle.

---

## 5. Fonti dati e API

### 5.1 Criteri di scelta

1. Gratuita e utilizzabile da un'app open source e non commerciale.
2. Senza chiave, oppure con una chiave che **ogni utente può ottenere per sé** (mai chiavi segrete del progetto nel codice pubblico).
3. Dati salvabili sul dispositivo per l'uso offline.
4. Sostituibile da un server dell'utente (4.6).
5. Ogni fonte ha un **piano B**.

### 5.2 Tabella delle fonti

| Bisogno | Fonte principale | Licenza e costo | Limiti e obblighi | Piano B |
|---|---|---|---|---|
| **Mappa base online** | OpenFreeMap (dati OpenStreetMap) | Gratis, nessuna chiave | Servizio a donazioni, senza garanzie, senza limiti dichiarati sul numero di richieste. Attribuzione obbligatoria, da mostrare sulla mappa (testo esatto in 5.6). | Server di tile dell'utente |
| **Mappe offline** | Planet **PMTiles** settimanale di **OpenFreeMap** (schema OpenMapTiles, uguale alla mappa online) | ODbL (dati OSM) | Il formato PMTiles permette di leggere solo le parti necessarie di un archivio remoto; il pacchetto Dart `pmtiles` lo supporta in lettura. Salvare le tile scaricate in un archivio locale (PMTiles o MBTiles) va implementato. **Da prototipare** e da verificare con OpenFreeMap che lo scaricamento parziale del planet da parte di un'app sia gradito. **Non mischiare schemi:** le tile Protomaps hanno uno schema diverso e richiederebbero un altro stile. | Importare un file PMTiles/MBTiles preparato dall'utente; cache delle tile già viste. **Esito M1:** vedi 16.3 e le condizioni in 5.6 (download dal server delle tile ammesso entro 3.000 tile e 50 MB per download). |
| **Percorsi** (auto, moto, bici, a piedi) | **Valhalla pubblico di FOSSGIS** (lo stesso usato da openstreetmap.org) | Gratis, fair use | Opzioni utili: evitare autostrade, pedaggi, traghetti, sterrato; profilo moto. Uso moderato, User-Agent identificativo. **Condizioni d'uso da rileggere prima del rilascio** (pagina FOSSGIS non accessibile durante la verifica). | OSRM pubblico di FOSSGIS (senza preferenze avanzate) oppure server GraphHopper/Valhalla dell'utente. **Esito M1 (13/11/2026): funziona con limiti** (16.3). Condizioni lette (5.6): al massimo **una richiesta al secondo**, User-Agent dell'app, intestazione `X-Client-Id`, avviso su GitHub Discussions per le app pubblicate, email di contatto pubblica. |
| **Curve e panoramico** (mare, lago, montagna) | In moto, "Con curve" usa `use_curvature: 1` di Valhalla 3.9.2 (F1.5, decisione del 17/12/2026). Per il panoramico, e per le curve in auto (F3.4), **valutazione sul dispositivo**: l'app chiede a Valhalla più percorsi alternativi (parametro `alternates`, anche con punti di passaggio diversi) e li ordina per tortuosità (dalla geometria), vicinanza a coste o laghi (da provare con lo strato `water` delle tile di OpenFreeMap: Overpass non si usa, 5.6) e quota | — | **Risultato "il meglio possibile"**, non un giudizio umano sulla bellezza. **Attenzione (esito M1, 16.3):** `alternates` ha restituito alternative solo sulla tratta lunga (2 su 2 per Aosta–Bari) e nessuna su tratte da 80 e 200 km né con punti di passaggio. I percorsi candidati vanno quindi generati cambiando opzioni o punti di passaggio, una richiesta al secondo. | Profilo personalizzato su un GraphHopper dell'utente |
| **Altitudine** | Endpoint `/height` di Valhalla, se attivo sull'istanza usata; altrimenti **Open-Meteo Elevation API** | Open-Meteo: gratis per uso non commerciale (Itinerea lo è) | Da verificare in M1 quale delle due è disponibile e con quali limiti. **Esito M1 (13/11/2026): `/height` è attivo sull'istanza FOSSGIS** (1.932 punti in 0,13 s) e diventa la fonte principale; Open-Meteo funziona (100 punti per richiesta, 0,25 s) e resta il piano B. | Open-Meteo Elevation; poi solo tag OSM (passi di montagna, vette vicine) |
| **Ricerca luoghi e indirizzi** | **Photon pubblico di komoot** (dati OSM) per i suggerimenti mentre si scrive: da 3 lettere, 300 ms dopo l'ultimo tasto, una richiesta alla volta e almeno 0,4 s tra due, 6 risultati, gli ultimi 50 testi tenuti in memoria. **Mai Nominatim per i suggerimenti** (le sue regole lo vietano, 5.6). Orari e contatti con **una sola richiesta `lookup` a Nominatim** con `extratags` quando l'utente sceglie il luogo (condizioni lette il 16/11/2026, 5.6; in uso da M3). **Destinazioni del viaggio (F1.1, dal 24/12/2026):** ricerca su **Nominatim**, una sola richiesta e solo con "Cerca" o Invio, mai mentre si scrive; al massimo 5 risultati, una riga sola per quelli con nome e indirizzo uguali, ma una città e la sua provincia restano due (31/12/2026, F1.1), in cache 30 giorni | Fair use | Photon: dal 07/12/2026 l'istanza pubblica è solo per progetti con "very occasional searches" (5.6): **per la beta serve un altro servizio** (R18, M6 passo 1); nessuna garanzia; accetta solo `lang` = `de`, `en`, `fr` o i nomi locali (con `it` risponde errore 400: in italiano si chiedono i nomi locali). Nominatim: al massimo una richiesta al secondo **sommando tutti gli utenti dell'app**, risultati da tenere in cache, servizio da poter cambiare senza aggiornare l'app (R17) | Istanze Photon e Nominatim dell'utente (indirizzo configurabile, F1.15) |
| **Dettagli dei luoghi** (orari, telefono, sito, descrizione, foto) | OpenStreetMap + Wikidata e Wikimedia Commons. **In M3:** orari, telefono, sito e ID Wikidata dai tag OSM (Nominatim `extratags`); descrizione e foto più avanti | OSM: ODbL. Wikidata: CC0 | **Meno completi di Google**, soprattutto orari. Nessuna recensione. | Valutazioni personali dell'utente (F4.4) |
| **Livelli della mappa** (bagni, distributori, colonnine, campeggi, aree sosta, hotel, attrazioni) | **Le tile di OpenFreeMap già scaricate per la mappa** (decisione del 22/12/2026): il loro strato `poi` contiene i luoghi di OpenStreetMap, con il loro codice | ODbL (dati OSM). Nessun costo e nessuna richiesta in più | Da zoom 14. Niente orari, contatti, accesso e prezzi: si chiedono a Nominatim, un luogo alla volta, quando l'utente lo apre. Mancano gli appartamenti, i bivacchi e i siti archeologici non segnati anche come attrazione (F1.7). I dati possono avere circa un mese | Un'altra fonte dietro la stessa interfaccia (`PoiProvider`). **Overpass non si usa** (5.6) |
| **Mezzi pubblici** | Transitous (motore MOTIS) | Gratis | Pensato proprio per app open source e non-profit: **Itinerea rientra nell'uso previsto**. Copertura variabile da paese a paese. Condizioni d'uso da rileggere prima del rilascio, come per Valhalla (R2). | Server MOTIS dell'utente |
| **Meteo** | MET Norway (Locationforecast) | Gratis, CC BY 4.0 | User-Agent identificativo obbligatorio, cache, attribuzione | Open-Meteo (gratis per uso non commerciale) |
| **Cambio valuta** | Frankfurter | Gratis, nessuna chiave | Cambi giornalieri e storici. Se una valuta non è disponibile, l'utente inserisce il cambio a mano, etichettato come tale (T4). | Tassi di riferimento BCE scaricati direttamente |
| **Prezzi carburante — Italia** | MIMIT (open data ufficiale) | Gratis, IODL 2.0 | CSV quotidiani scaricati direttamente dall'app | — |
| **Prezzi carburante — Germania** | MTS-K tramite Tankerkönig | Gratis con chiave, CC BY 4.0 | **Ogni utente inserisce la propria chiave gratuita** (facoltativa), così non si pubblica una chiave nel codice e non si ridistribuiscono i dati | Senza chiave: prezzo medio nazionale o inserito dall'utente |
| **Prezzi carburante — altri paesi** | Open data nazionali dove esistono (es. Francia) | Da verificare paese per paese | Copertura non uniforme | Prezzo inserito dall'utente |
| **Colonnine di ricarica** | OpenStreetMap + Open Charge Map | OCM: chiave gratuita per utente, attribuzione | | Solo OSM |
| **Pedaggi** | **Tabelle tariffe nel repository**, mantenute dalla community via GitHub, + tratte a pedaggio da OSM + vignette | Licenza del repository | Non esiste un'API gratuita per auto e moto. Risultato: **stima**, con data di aggiornamento della tabella. | Importo inserito dall'utente |
| **Dati veicolo (auto)** | Dataset UE dell'Agenzia Europea dell'Ambiente, elaborato dagli script `/data-packs` e pubblicato come file statico | Open data UE | Valori **di omologazione WLTP**, più bassi del consumo reale. Auto immatricolate in UE dal 2010 circa. | Inserimento manuale |
| **Dati veicolo (moto)** | **Nessuna fonte aperta trovata** | — | — | Inserimento manuale. In futuro: valori raccolti dalla community nel repository. |
| **Hotel** | OpenStreetMap per la mappa + **link semplice a Booking.com** (nessuna affiliazione) | — | La ricerca con prezzi e filtri avviene su Booking | Link ad altri siti di prenotazione |
| **Lettura prenotazioni** | **Sul dispositivo:** dati strutturati schema.org nelle email; codice a barre delle carte d'imbarco (standard IATA BCBP); testo dei PDF con regole per compagnia | — | Le regole per singole compagnie e hotel possono essere aggiunte dalla community nel repository | Inserimento manuale con il file allegato |
| **Liste di luoghi per i badge** | Wikidata + revisione manuale delle città principali, pubblicate come file statico | CC0 | | — |
| **Popolarità dei luoghi** (consigli) | Wikidata e Wikipedia (es. quante versioni linguistiche ha la voce) + OSM | CC0 / ODbL | Approssimazione della fama, non della qualità | Valutazioni personali dell'utente |
| **Guide e itinerari consigliati** (consigli) | Wikivoyage | CC BY-SA, attribuzione | Copertura e qualità variabili per città; dati da estrarre dal testo delle guide | Solo Wikidata/OSM |

### 5.3 Fonti escluse e perché

| Fonte | Motivo |
|---|---|
| Google Maps / Places | A pagamento oltre la quota gratuita, chiave obbligatoria, divieto di salvare i dati offline |
| Sygic, ViaMichelin, Roadtrippers | API a pagamento o non pubbliche |
| Flush Toilet Finder | Nessuna API pubblica nota; i dati OSM coprono il bisogno |
| AdMob, acquisti in-app, affiliazioni Booking | Esclusi per scelta: nessuna pubblicità e nessun pagamento |
| Firebase / notifiche push | Richiedono un server e SDK proprietari |
| GraphHopper o openrouteservice pubblici | Richiedono una chiave e hanno limiti giornalieri. Restano possibili come fornitore configurato dall'utente con la sua chiave. |

### 5.4 Uso responsabile dei servizi pubblici

Senza server propri, l'app dipende da servizi gestiti da volontari e associazioni. Regole obbligatorie:
- **User-Agent identificativo** in ogni richiesta, es. `Itinerea/1.2 (+https://github.com/NotEnjoyingThis/itinerea)`.
- **Cache locale** di tutto ciò che si può riusare: percorsi già calcolati, luoghi, meteo per la durata indicata dal servizio, cambi del giorno.
- **Limiti di frequenza** lato app (es. ricerca con attesa di 300 ms dopo l'ultima lettera digitata, nessuna richiesta automatica ripetuta, con una sola eccezione qui sotto). Verso Nominatim il limite è **uno solo per tutta l'app** (1,1 s tra due richieste): ricerca delle destinazioni e dettagli dei luoghi aspettano lo stesso turno.
- **L'eccezione (decisione del 29/12/2026):** finché la mappa di OpenFreeMap mostra "Offline", l'app controlla da sola se la rete è tornata: una richiesta dopo 15 secondi, poi 30, poi ogni 60, e una a ogni ritorno in primo piano, solo se la scritta si vede davvero (come funziona: F1.7). Senza rete il controllo non arriva al servizio; se è il servizio a non rispondere, dopo le prime due ne riceve una al minuto, più quelle dei ritorni in primo piano. Nei 30 secondi di pausa dopo un 429 o un 503 (4.6) non parte nemmeno il controllo. **"Mappa non disponibile" non è compresa:** lì c'è solo "Riprova" (decisione del 18/12/2026, "La mappa base non si riprova da sola").
- **Niente scaricamenti massivi** automatici.
- **Fornitore configurabile** (4.6): se un servizio chiede di ridurre il traffico, gli utenti possono passare a un altro server.
- Nella schermata "Fonti dei dati" un invito a sostenere OpenStreetMap, FOSSGIS, Transitous e gli altri servizi usati.

### 5.5 Attribuzioni obbligatorie

L'app ha una schermata **"Fonti dei dati"**, raggiungibile anche dalla mappa, con almeno:
- © OpenStreetMap contributors (ODbL)
- OpenFreeMap © OpenMapTiles
- Valhalla / FOSSGIS, Photon, Nominatim, Open-Meteo (se usato)
- MET Norway (CC BY 4.0)
- Tankerkönig / MTS-K (CC BY 4.0)
- Open Charge Map e i singoli fornitori dei dati
- Frankfurter / BCE, MIMIT, Agenzia Europea dell'Ambiente, Wikidata, Wikivoyage, Transitous e i fornitori dei loro dati

Dove compaiono dati OpenStreetMap l'app mostra anche "© OpenStreetMap contributors": **da M3** sotto i suggerimenti della ricerca (dal 24/12/2026 anche sotto le destinazioni trovate) e negli orari e contatti di una tappa, con la data in cui sono stati scaricati (T4).

### 5.6 Condizioni d'uso lette

Per ogni servizio: pagina, frase esatta (in lingua originale) e data in cui è stata letta. Vanno rilette prima di ogni rilascio.

| Servizio | Pagina | Frase esatta | Letta il |
|---|---|---|---|
| OpenFreeMap — uso del servizio pubblico | https://openfreemap.org/ | "Using our public instance is completely free: there are no limits on the number of map views or requests. There's no registration, no user database, no API keys, and no cookies." | 13/11/2026 |
| OpenFreeMap — uso commerciale | https://openfreemap.org/ | "Is commercial usage allowed? Yes." | 13/11/2026 |
| OpenFreeMap — attribuzione | https://openfreemap.org/ | "Attribution is required. If you are using MapLibre, they are automatically added, you have nothing to do. If you are using alternative clients, or if you are using this in printed media or video, you must add the following attribution: OpenFreeMap © OpenMapTiles Data from OpenStreetMap" | 13/11/2026 |
| OpenFreeMap — schema delle tile | https://openfreemap.org/ | "The map schema is unmodified OpenMapTiles." | 13/11/2026 |
| OpenFreeMap — chi può integrarlo (condizioni del 19/12/2026) | https://openfreemap.org/tos/ | Chi integra il servizio in un sito o in un'app deve avere almeno 18 anni; gli utenti finali possono avere qualsiasi età (riassunto). **Requisito rispettato** | 23/12/2026 |
| OpenFreeMap — download offline e raccolta automatica (condizioni del 19/12/2026) | stessa pagina; la home riporta gli stessi limiti | Vietato raccogliere dati "in automated ways, except for offline downloads". Ogni download offline: "at most 3,000 tiles and at most 50 MB", al massimo 4 richieste insieme, uno User-Agent che identifica l'app; aree più grandi con più download, ognuno avviato dall'utente (riassunto). **Cambiato:** nelle condizioni del 14/10/2026 bastava rispettare uno dei due limiti | 23/12/2026 |
| OpenFreeMap — cache delle tile già viste | stessa pagina e home | **Non ne parlano.** Il server accompagna ogni tile con `Cache-Control: max-age=315360000` (10 anni) | 23/12/2026 |
| OpenFreeMap — download del planet | https://github.com/hyperknot/openfreemap (README) | "Full planet runs are uploaded weekly. You can download them in Btrfs, MBTiles and PMTiles formats." · "MBTiles files are not required for this project. We provide them for your convenience, allowing you to use the processed planet tiles with any other tool of your choice." · "Unfortunately, on Cloudflare, range requests in 90 GB files have terrible latency" | 13/11/2026 |
| GitHub Releases — dimensioni | https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases | "Each file included in a release must be under 2 GiB." · "There is no limit on the total size of a release, nor bandwidth usage." · "Up to 1000 release assets may be associated with a single release." | 13/11/2026 |
| GitHub — uso eccessivo di banda | https://docs.github.com/en/site-policy/acceptable-use-policies/github-acceptable-use-policies (sezione 9) | GitHub può limitare un account se l'uso di banda è "significantly excessive in relation to other users of similar features" (riassunto: la frase completa non è stata copiata) | 13/11/2026 |
| FOSSGIS — a chi si applicano | https://fossgis.de/arbeitsgruppen/osm-server/nutzungsbedingungen/ (versione inglese nella stessa pagina) | "These terms of use apply to: […] the FOSSGIS e.V. routing servers (routing.openstreetmap.de, valhalla1.openstreetmap.de)" · "We are generally pleased when third parties use our services for creative and innovative applications. However, excessive use restricts usability." | 13/11/2026 |
| FOSSGIS — limite dei server di routing | stessa pagina | "Maximum one request per second." | 13/11/2026 |
| FOSSGIS — requisiti tecnici | stessa pagina | "Valid HTTP User-Agent identifying the application. User agents of libraries are not sufficient." · "Maximum two downloading connections. […] Scripts are limited to one connection." | 13/11/2026 |
| FOSSGIS — attribuzione e contatto | stessa pagina | "Clear display of attribution as required by the license and the OpenStreetMap Foundation guidelines." · "Include a link to https://www.openstreetmap.org/fixthemap to allow your users to report and correct errors in our data." · "For websites, an email address of the operator must be easily identifiable and directly reachable […]. For apps, this applies to the app website and its entries in app stores." | 13/11/2026 |
| FOSSGIS — indirizzi dei servizi | stessa pagina | "Explicitly recommended: The URLs of our services should not be hardcoded into the app." | 13/11/2026 |
| FOSSGIS — usi vietati | stessa pagina | "Commercial use is only permitted if the use of the services does not constitute a substantial part of an online offering." · "Websites with high traffic volumes are generally not permitted to use our services." · "Mass downloading of data is prohibited." | 13/11/2026 |
| FOSSGIS — disponibilità | stessa pagina | "We note that permission to use the services may be revoked by us at any time without stating reasons." · "Please note that each service is backed by only a single server. We do not guarantee availability." | 13/11/2026 |
| Valhalla — server dimostrativo | https://github.com/valhalla/valhalla (README, "Demo Server") | "Usage of the demo server follows the usual fair-usage policy as OSRM & Nominatim demo servers (somewhat enforced by rate limits)." · "In case you **publish apps to end users** (be it mobile, web or desktop) which request to the public demo server, we'd ask you to let us know via Github Discussions and to include an identifying `X-Client-Id` request header, e.g. `X-Client-Id: newroutingapp.io`." | 13/11/2026 |
| Valhalla — limiti di frequenza | https://github.com/valhalla/valhalla/discussions/3373#discussioncomment-1644713 (messaggio del 15/11/2021) | "we rate limit to 1 call/user/sec and 100 calls/sec total. Service limits are a bit stricter than the defaults as well." | 13/11/2026 |
| Open-Meteo — uso gratuito | https://open-meteo.com/en/terms | "Less than 10'000 API calls per day, 5'000 per hour and 600 per minute." · "You may only use the free API services for non-commercial purposes." · "You accept to the CC-BY 4.0 licence" | 13/11/2026 |
| Open-Meteo — cosa è non commerciale | https://open-meteo.com/en/terms | "Non-commercial use is defined as elaborated by creative commons." · "Private or non-profit websites or apps that do not have subscriptions or advertising." · "Voluntary donations, including contributions through a tip jar, are permitted." | 13/11/2026 |
| Open-Meteo — API dell'altitudine | https://open-meteo.com/en/docs/elevation-api | "Up to 100 coordinates can be requested at once." · "Data is based on the Copernicus DEM 2021 release GLO-90 with 90 meters resolution." · "All users of Open-Meteo data must provide a clear attribution to the Copernicus program as well as a reference to Open-Meteo." | 13/11/2026 |
| Google — schema URI personalizzato | https://developers.google.com/identity/protocols/oauth2/native-app | "Custom URI schemes are no longer supported due to the risk of app impersonation." · "Custom URI schemes are no longer supported on Android and Chrome apps." | 13/11/2026 |
| Google — redirect su indirizzo locale | https://developers.google.com/identity/protocols/oauth2/resources/loopback-migration | "The loopback IP address redirect option is DEPRECATED for Android, Chrome app and iOS OAuth client types." Resta ammesso per i client di tipo "Desktop app" (riassunto) | 13/11/2026 |
| Google — app desktop e segreto del client | https://developers.google.com/identity/protocols/oauth2/native-app | "Desktop apps are public clients and cannot keep secrets confidential. Always use PKCE" | 13/11/2026 |
| Google — regole OAuth | https://developers.google.com/identity/protocols/oauth2/policies | Va usato il tipo di client che corrisponde alla piattaforma, con un client distinto per piattaforma; vietate le finestre web incorporate per il login (riassunto: le frasi non sono state copiate) | 13/11/2026 |
| Google — stato "Testing" | https://support.google.com/cloud/answer/15549945 | "Projects configured with a publishing status of Testing are limited to up to 100 test users listed in the OAuth consent screen." I permessi concessi in questo stato scadono dopo 7 giorni (riassunto) | 13/11/2026 |
| Google Drive — ambiti | https://developers.google.com/workspace/drive/api/guides/api-specific-auth | `drive.file` e `drive.appdata` sono "non-sensitive"; `drive`, `drive.readonly` e `drive.metadata` sono "restricted" (riassunto) | 13/11/2026 |
| Google — verifica degli ambiti "restricted" | https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification | Serve la verifica di Google e, se i dati passano o restano su server, una valutazione di sicurezza annuale (CASA). Non è stata trovata un'esenzione esplicita per le app che tengono i dati solo sul dispositivo (riassunto) | 13/11/2026 |
| Google Picker per app desktop e mobile | https://developers.google.com/workspace/drive/picker/guides/overview-desktop | Il selettore si apre nel browser durante il consenso, con i parametri `trigger_onepick=true`, `allow_folder_selection`, `allow_multiple`, `file_ids`; il reindirizzamento riporta `picked_file_ids`. È ammesso solo l'ambito `drive.file` e va attivata la "Google Picker API" (riassunto) | 13/11/2026 |
| Nominatim — limite | https://operations.osmfoundation.org/policies/nominatim/ (la pagina non riporta una data di modifica) | "No heavy uses (an absolute maximum of 1 request per second)." | 16/11/2026 |
| Nominatim — identificazione e attribuzione | stessa pagina | "Provide a valid HTTP Referer or User-Agent identifying the application (stock User-Agents as set by http libraries will not do)." · "Clearly display attribution as suitable for your medium." | 16/11/2026 |
| Nominatim — app e siti | stessa pagina | "Use that is directly triggered by the end-user (for example, user searches for something) is ok, provided that your number of users is moderate." · "Note that the usage limits above apply per website/application: the sum of traffic by all your users should not exceed the limits." | 16/11/2026 |
| Nominatim — cambio del servizio | stessa pagina | "Apps must make sure that they can switch the service at our request at any time (in particular, switching should be possible without requiring a software update)." · "If at all possible, set up a proxy and also enable caching of requests." | 16/11/2026 |
| Nominatim — richieste periodiche | stessa pagina | "Note: periodic requests from apps are considered bulk geocoding and as such are strongly discouraged." · "It may be okay if your app has very few users and applies appropriate caching of results." | 16/11/2026 |
| Nominatim — usi vietati e cache | stessa pagina | "Auto-complete search This is not yet supported by Nominatim and you must not implement such a service on the client side using the API." · "Results must be cached on your side." · "Clients sending repeatedly the same query may be classified as faulty and blocked." | 16/11/2026 |
| Nominatim — scelta consapevole | stessa pagina (sezione "Usage in LLMs") | "Use of the public API is only permitted where the application developer has made a deliberate, informed decision to use it and is directly responsible for complying with this policy." | 16/11/2026 |
| Nominatim — modifiche | stessa pagina | "Please be aware that this usage policy may change without notice." · "In particular, the definition of heavy use may need to be modified in the future and you might have your access withdrawn." | 16/11/2026 |
| Photon — istanza pubblica | https://photon.komoot.io/ | "You can use the API for your project, but please be fair - extensive usage will be throttled." · "We do not guarantee for the availability and usage might be subject of change in the future." | 16/11/2026 |
| Photon — server dimostrativo | https://github.com/komoot/photon (README, modificato il 07/12/2026: https://github.com/komoot/photon/commit/efe3bf4) | "It is okay to also use this server in projects where you have very occasional searches to make. For anything else, please set up your own instance of photon." · "There are no guarantees for availability of the demo server and we reserve the right to implement changes and experimental features without notice." **Sostituisce** le frasi lette il 16/11/2026, che ammettevano l'uso "as long as the number of requests stay in a reasonable limit" | 23/12/2026 |
| Photon — limiti più stretti | https://github.com/komoot/photon/discussions/1153 (06/11/2026) | "To keep up minimal availability, I've further restricted the number of requests per application. I'm fully aware that this now has an impact on search-as-you-type capabilities" | 23/12/2026 |
| Transitous — ricerca di luoghi | https://transitous.org/api/ | Le condizioni parlano delle richieste di percorsi. Non dicono nulla sulla ricerca di luoghi né sui suggerimenti mentre si scrive: va chiesto (testo pronto in DECISIONS, punti aperti) (riassunto) | 23/12/2026 |
| Photon — lingue | nessuna pagina le elenca | Verificato con una richiesta il 16/11/2026: `lang=it` risponde con un errore 400; `default` (nomi locali), `de`, `en`, `fr` funzionano | 16/11/2026 |
| Overpass — server principale (overpass-api.de, gestito da FOSSGIS) | https://dev.overpass-api.de/overpass-doc/en/preface/commons.html | Tra gli usi problematici c'è un'app per il pubblico "relying on the public instances as backend": chi ne fa una deve usare un server proprio (riassunto) | 22/12/2026 |
| Overpass — elenco dei server pubblici | https://wiki.openstreetmap.org/wiki/Overpass_API | Sul server principale: "This server is for use by the OSM community only." L'uso in app che leggono soltanto i dati è fortemente sconsigliato, e le risposte sono troppo lente per un utente che aspetta (riassunto) | 22/12/2026 |
| Overpass — Private.coffee | https://overpass.private.coffee/ (condizioni del 10/04/2026) | Ammette qualsiasi progetto, senza limiti di frequenza, ma può finire in qualsiasi momento (riassunto) | 22/12/2026 |

**Overpass non si usa, in nessuna fase (decisione dell'utente, 22/12/2026).** Motivi:
- il server principale esclude le app per il pubblico (tabella);
- gli altri server aperti a tutti sono piccoli e senza garanzie. Private.coffee, provato due volte il 22/12/2026, ha risposto una volta con un errore e una volta con dati del 01/06/2026;
- i luoghi dei livelli sono già nelle tile della mappa (F1.7).

Le altre funzioni che lo nominavano (F3.4, R17) useranno un'altra fonte, da scegliere quando ci si arriva.

**Come i livelli della mappa rispettano le condizioni di OpenFreeMap (M4, passo 6):** l'app legge i luoghi solo dalle tile dell'area che l'utente sta guardando, le stesse che la mappa scarica per disegnarla. Nessuna tile in più, mai in anticipo né in sottofondo.

**Punto aperto prima della beta: la cache delle tile già viste.** Itinerea le tiene fino a 30 giorni, al massimo 100 MB (4.6), e le condizioni di OpenFreeMap non dicono se è ammesso. Il server permette di tenerle 10 anni (`Cache-Control`), ma è un'indicazione tecnica, non una regola d'uso. L'utente lo chiede a info@openfreemap.org e la risposta si riporta qui. Se servono limiti più bassi, si cambiano due valori in `openfreemap_map.dart`. Il testo della domanda, pronto da inviare (23/12/2026):

```text
Subject: May an app keep the tiles its user has already seen?

Hello,

I am developing a free, open-source (GPL-3.0-or-later), non-commercial trip planner for Android, Windows, macOS and Linux. It is not released yet. Its map uses your public instance, with the attribution always visible and a User-Agent of its own.

To avoid asking you for the same tiles again, the app keeps on the device the vector tiles of the areas its user has looked at: at most 100 MB, each tile for at most 30 days. Nothing is downloaded in advance or in the background.

Your terms of 19 December 2026 set limits for offline downloads, but I could not find anything about a cache like this one. Your server sends the tiles with "Cache-Control: max-age=315360000", so I assume that keeping them is fine, but I would rather ask:

1. May the app keep the tiles as described above?
2. If not, which limits should it respect?

Thank you for running OpenFreeMap.
```

**Link alle app di navigazione (F1.12).** L'app non chiede nulla a questi servizi: apre un link quando l'utente lo tocca. Pagine lette il 23/12/2026 (riassunti):

| App | Pagina | Che cosa dice |
|---|---|---|
| Google Maps | https://developers.google.com/maps/documentation/urls/get-started | Nessuna chiave e nessun permesso per un link. Al massimo 9 tappe intermedie, 3 nei browser dei telefoni; alcuni prodotti le ignorano. Senza partenza vale la posizione del dispositivo. `dir_action=navigate` avvia la guida solo se la partenza manca o è vicina all'utente |
| Apple Maps | https://developer.apple.com/documentation/mapkit/unified-map-urls | Destinazione, partenza, più tappe intermedie e mezzo. Non dice quante tappe, né che cosa succede fuori dai dispositivi Apple |
| Waze | https://developers.google.com/waze/deeplinks | Solo la destinazione. Senza l'app si apre il sito. `utm_source` serve a Waze per associare l'uso a un partner: Itinerea non lo mette |
| OpenStreetMap | codice del sito, `directions.js` (https://github.com/openstreetmap/openstreetmap-website) | Due soli punti: un terzo è ignorato. Auto, bici e a piedi; né moto né mezzi pubblici. Con il solo arrivo la mappa resta dov'era: il link la centra con `#map=16/<lat>/<lon>` (provato il 23/12/2026). Il wiki avverte che i parametri dei link possono cambiare |
| Altre app Android (`geo:`) | https://developer.android.com/guide/components/intents-common | Un solo punto. Se più app lo aprono, il sistema fa scegliere |
| Sygic | https://enterprise.sygic.com/developers/professional-navigation-sdk/android/api-examples/custom-url | L'uso dei link è limitato all'uso personale; per quello commerciale vanno contattati. **Fuori per ora:** punto aperto in DECISIONS |

**Che cosa fanno davvero i link: prova del 23/12/2026** nel browser su Windows, dalla stazione di Firenze a Ponte Vecchio (Apple Maps con i mezzi pubblici: da Firenze a Siena).

| | Auto | A piedi | Bici | Mezzi pubblici |
|---|---|---|---|---|
| **Apple Maps** | sì (10 min, 1,9 km) | sì (17 min, 1,2 km) | sì (7 min, 1,4 km) | **no:** mostra il percorso in auto |
| **Google Maps** | sì (30 min, 6,4 km) | sì (18 min, 1,3 km) | sì (7 min, 1,4 km) | sì (bus 6, 16 min) |
| **OpenStreetMap** | sì (17 min, 5,8 km) | sì (17 min, 1,4 km) | sì (6 min, 1,5 km) | non li ha |
| **Apple Maps con tappe intermedie** | sì, provato con 9 | **no:** errore già con una | **no:** errore già con una | — |
| **Google Maps con tappe intermedie** | sì, fino a 9 (documentazione) | sì, provato con 2 | sì, provato con 2 | **no:** nessun percorso |

- **Senza il mezzo nel link:** Apple Maps e OpenStreetMap mostrano l'auto; Google Maps sceglie da solo, anche con una tappa intermedia.
- **Apple Maps con 9 tappe in auto:** il percorso c'è tra Scandicci e Torrita di Siena (2 h 57 min, 152 km, "9 soste"); con 9 tappe nel centro di Firenze il sito ha risposto "Indicazioni stradali non disponibili". Il massimo di 9 è quello provato: la documentazione non ne dà uno.
- **Google Maps in moto** (`two-wheeler`): in Italia non calcola nulla. Itinerea usa l'auto, e lo dice.
- **Dall'app su Windows, prova del 23/12/2026** con un database a parte: "Naviga", una tratta, un giorno intero, il sito e il link di una tappa aprono la pagina giusta nel browser, e l'app scelta resta dopo un riavvio. Windows accetta anche il link del telefono, ma non è stato visto che cosa mostra.
- **Su Android, prova del 23/12/2026** con l'APK di release sull'emulatore (Android 17, Google Maps 26.14.09, senza account, posizione finta a Firenze):
  - **Google Maps:** "Naviga" chiede la guida (compare l'avviso "Welcome to Google Maps navigation"); una tratta apre l'anteprima con partenza e arrivo; un giorno con 4 tappe intermedie e un percorso con 2 punti di passaggio arrivano per intero, nell'ordine giusto.
  - **Waze non installato:** si apre il suo sito con la destinazione giusta, e "Indietro" riporta a Itinerea.
  - **"Un'altra app":** la destinazione è giusta. C'era solo Google Maps, quindi Android non ha fatto scegliere.
  - **Senza rete:** Google Maps si apre sulla posizione giusta e Itinerea risponde.
- **Non provato:** l'apertura dei link dall'app su macOS e Linux, con qualunque app; su Android la guida di Google Maps dopo quell'avviso, Waze installato, la scelta tra più app con "Un'altra app", il limite di 3 tappe intermedie nel browser del telefono (viene dalla documentazione), un telefono vero.

**Obblighi che ne derivano per Itinerea verso Nominatim (M3, ampliati il 24/12/2026):** due sole richieste. `lookup` per i dettagli di un luogo che l'utente ha appena scelto, o aperto su un livello della mappa (dal passo 6 di M4; mai per i luoghi soltanto visibili); `search` per una destinazione del viaggio, quando l'utente preme "Cerca", Invio o "Cerca il luogo" (F1.1). Mai mentre scrive e mai in automatico; una richiesta alla volta, almeno 1,1 s tra due, **sommando le due richieste**; risposte nella cache 30 giorni, la stessa richiesta mai due volte nello stesso giorno; User-Agent dell'app; "© OpenStreetMap contributors" accanto ai dati. **Restano aperti** (R17): il limite vale per la somma di tutti gli utenti, e il servizio deve potersi cambiare senza aggiornare l'app. L'uso dell'istanza pubblica è una **scelta dello sviluppatore**, che ne risponde: **confermata dall'utente il 16/11/2026** per Nominatim e Photon, ed **estesa il 23/12/2026 alla ricerca delle destinazioni** con Nominatim, con quattro vincoli (DECISIONS): nessuna richiesta periodica o automatica a Nominatim (i dettagli di un luogo già salvato si ricaricano solo se lo chiede l'utente); indirizzi dei due servizi configurabili nelle Impostazioni (F1.15) e tappa sempre modificabile, senza errori, se un servizio rifiuta o blocca; R17 risolto prima della beta senza server centrale; attribuzione a OpenStreetMap visibile nei risultati.

**Google:** le righe segnate "riassunto" vanno rilette e citate alla lettera prima di registrare il client definitivo (R10). Non è stato letto che cosa chiede Google per passare da "Testing" a "In produzione" con il solo ambito `drive.file` (verifica del marchio, pagina della privacy, dominio).

**Obblighi che ne derivano per Itinerea verso FOSSGIS/Valhalla:** al massimo una richiesta al secondo per dispositivo e una sola connessione; User-Agent `Itinerea/<versione> (+<url del repository>)` e intestazione `X-Client-Id`; attribuzione a OpenStreetMap con link a `https://www.openstreetmap.org/fixthemap` nella schermata "Fonti dei dati"; un'**email di contatto pubblica** nella pagina del progetto e nelle schede degli store; un **avviso su GitHub Discussions di Valhalla** prima della pubblicazione; indirizzo del servizio non fisso nel codice ma modificabile (il fornitore configurabile del PRD 4.6 lo soddisfa; l'indirizzo predefinito può stare in un pacchetto dati aggiornabile senza rilasciare l'app).

**Come l'app li rispetta dal passo 3 di M4 (17/12/2026):** una richiesta alla volta, quindi una sola connessione, e almeno 1,1 s tra l'inizio di due; User-Agent dell'app e `X-Client-Id: github.com/NotEnjoyingThis/itinerea`, mai dati dell'utente; calcolo solo per le tratte del giorno aperto, nessun nuovo tentativo da solo per una richiesta non riuscita e nessuna richiesta nuova in sottofondo (F1.5); modificando un percorso (S07, dal 22/12/2026) si calcola solo al rilascio, con una richiesta in corso e al massimo l'ultima modifica in attesa; "© OpenStreetMap contributors" nel dettaglio della tratta e in S07. Restano da fare l'indirizzo modificabile e il link a `fixthemap` in "Fonti dei dati" (M6, F1.15), l'email di contatto e l'avviso su GitHub Discussions (prima della beta).

Le condizioni di OpenFreeMap **non dicono nulla** sull'estrazione di regioni dal planet né sulla ridistribuzione di estratti: parlano solo del servizio delle tile. I dati sono OpenStreetMap (ODbL) nello schema OpenMapTiles, entrambi ridistribuibili con attribuzione.

Itinerea non usa MapLibre, quindi l'attribuzione di OpenFreeMap va mostrata dall'app sulla mappa e nella schermata "Fonti dei dati" (5.5).

---

## 6. Funzionalità per fase

### 6.0 Come leggere questa sezione

- Ogni funzionalità ha un codice (**F1.3** = Fase 1, funzionalità 3), da usare anche nei commit e nelle issue.
- **Requisiti:** cosa deve fare.
- **Criteri di accettazione (CA):** come si verifica che è finita. Una funzionalità è finita solo quando tutti i CA passano su **tutte e 4 le piattaforme distribuite** (Android, Windows, macOS, Linux).
- Le fasi si sviluppano in ordine. Una fase si considera conclusa quando tutte le sue funzionalità sono finite e l'app è stabile. L'impalcatura senza logica di tutte le fasi (15.1) non conta come sviluppo anticipato.

| Fase | Obiettivo | Risultato |
|---|---|---|
| **1 — MVP** | Pianificare e vivere un viaggio da soli, anche offline | Prima versione pubblicabile |
| **2 — Gruppo e strada** | Collaborazione, prenotazioni automatiche, mezzi pubblici, funzioni roadtrip complete | L'app sostituisce TripIt, Splitwise e Fuel Flash |
| **3 — Consigli e costi** | Assistente, hotel, pedaggi, percorsi panoramici | L'app sostituisce Roadtrippers e ViaMichelin |
| **4 — Gioco e condivisione** | Badge, punti, shop, profilo, itinerari condivisi | Fidelizzazione, tutto in locale |

### 6.1 Requisiti trasversali (valgono sempre)

| Codice | Requisito |
|---|---|
| T1 | Le azioni frequenti (aggiungere una tappa, registrare una spesa, aprire un biglietto, attivare un piano B) richiedono **al massimo 3 tocchi** dalla schermata del giorno. |
| T2 | Un viaggio già salvato si apre in **meno di 1 secondo** su un telefono Android di fascia media (riferimento: un modello di fascia media di circa 3 anni prima). |
| T3 | Tutto ciò che è salvato nel viaggio è consultabile e modificabile **offline**. |
| T4 | Ogni dato potenzialmente vecchio o stimato è **etichettato** come tale: "Stima", "Offline – aggiornato il…", "Valore dichiarato dal costruttore". |
| T5 | Tema chiaro e scuro, oppure automatico secondo il sistema. |
| T6 | Testi dell'interfaccia sempre tradotti, mai scritti a mano nel codice. Italiano e inglese completi. |
| T7 | Accessibilità: dimensioni del testo di sistema rispettate, contrasto sufficiente, etichette per i lettori di schermo. |
| T8 | Layout adattivo: telefono (una colonna), tablet e desktop (mappa e lista affiancate). |
| T9 | **Nessuna telemetria**, nessun tracciamento, nessuna richiesta di rete verso server del progetto. |
| T10 | Ogni servizio esterno usa un **fornitore configurabile** (4.6) e ha un comportamento definito quando non risponde. |

---

### FASE 1 — MVP

#### F1.1 Creazione del viaggio
**Requisiti**
- Si sceglie il tipo: **Itinerario** o **Roadtrip**.
- Dati iniziali: nome, destinazione o destinazioni, data di inizio e di fine **oppure solo il numero di giorni** (date non ancora decise), luogo di partenza e di ritorno.
- **Destinazioni (M4, passo 8, 24/12/2026).** Facoltative, in un elenco: ognuna è un luogo trovato con la ricerca oppure solo un nome. Si scelgono in "Nuovo viaggio" e poi si cambiano dalla voce **"Destinazioni"** del menu del viaggio, che salva ogni modifica subito.
  - **Ricerca:** una sola richiesta a Nominatim, con "Cerca" o Invio, mai mentre si scrive (5.6). Fino a 5 luoghi nella lingua dell'app, con "© OpenStreetMap contributors". "Cerca" è spento mentre una ricerca è in corso, anche se la sua risposta non serve più; la stessa ricerca, nella stessa lingua, per 30 giorni arriva dalla cache, anche senza rete. Nominatim vuole il nome intero: "Uffiz" non trova nulla.
  - **Una città e la sua provincia (31/12/2026):** cercando "Lucca" escono la città e, sotto, la provincia. Prima usciva solo la provincia, con un punto a 19,8 km dalla città. Sotto il nome di una zona ampia c'è scritto che cos'è: "Provincia o contea", "Regione o stato", "Isola" o "Nazione". Due risultati sono lo stesso luogo se hanno uguali il nome, l'indirizzo senza CAP e il tipo (zona ampia oppure no): "Parigi" e "Sardegna" restano una riga sola. Il tipo serve solo all'elenco: non si salva nel viaggio. Le destinazioni scelte prima restano come sono; per avere la città si toglie la provincia e si cerca di nuovo.
  - **La ricerca non è mai obbligatoria:** senza rete, con il servizio occupato o senza risultati una frase lo dice, e "Aggiungi solo il nome" usa il testo com'è. "Avanti" non aspetta mai una ricerca, e il testo rimasto nel campo diventa una destinazione di solo nome.
  - **Una alla volta:** il testo del campo è sempre una destinazione sola, virgole comprese ("Paris, Texas").
  - **"Cerca il luogo"** su una destinazione di solo nome cerca quel nome con una richiesta; il luogo scelto prende il suo posto nell'elenco.
  - L'ordine si cambia con la maniglia o con uno screen reader. Togliere una destinazione, o darle un luogo, offre "Ripristina", anche dopo aver chiuso la pagina.
  - **Una risposta in ritardo non cambia nulla:** se intanto il testo cambia, la destinazione viene aggiunta come solo nome, la sua riga viene tolta o spostata, o la pagina si chiude, i risultati non compaiono (restano in cache). Aggiungere o spostare **un'altra** destinazione non ferma invece la ricerca di una riga.
  - **Una modifica che non si può salvare** si annulla da sola, con un messaggio; quelle fatte dopo restano, con il loro "Ripristina" (9.5). Che una destinazione è stata tolta, o ha una posizione, si dice solo quando è salvato. Se non si salva una destinazione nuova, o il luogo scelto con "Cerca il luogo", tornano anche il testo e i luoghi trovati, salvo che intanto l'utente sia andato avanti.
  - Cambiare le destinazioni **non tocca mai** tappe, giorni, percorsi o fuso orario. Una regione o uno Stato dicono dove cercare le tappe (F1.2), mai una tappa. Un viaggio può restare senza destinazioni.
  - **Viaggi creati prima:** le destinazioni di solo testo restano come sono; nessuna richiesta parte da sola.
- Se ci sono voli o treni di andata e ritorno, si possono aggiungere subito come prenotazioni (F1.9).
- I giorni vengono creati in automatico in base alle date o al numero di giorni.
- **Calendario della data di inizio:** da un anno prima della più vecchia tra oggi e la data salvata del viaggio a dieci anni dopo la più lontana delle due. In "Nuovo viaggio" conta solo oggi. Si apre sul mese della data scelta, che si può tenere o cambiare (27/12/2026). La data di fine va dalla data di inizio a 364 giorni dopo.
- **Spostando la data di inizio la durata resta uguale** (27/12/2026), in "Date" e in "Nuovo viaggio": la fine si sposta degli stessi giorni, quindi nessun giorno si toglie e l'app non chiede niente sulle tappe. Se si sceglie prima la fine, resta dov'è finché il viaggio può finire lì.
- **Il viaggio tiene l'ultima durata scelta** (27/12/2026), con le date o con il numero di giorni:
  - scegliendo l'inizio di un viaggio che ha solo il numero di giorni, la fine si calcola da quel numero: 5 giorni restano 5, nessun giorno si toglie e l'app non chiede niente;
  - passando dalle date al numero di giorni e viceversa la durata resta la stessa: se cambia il numero cambia la fine, e viceversa;
  - una fine scelta dopo vince sempre;
  - in "Nuovo viaggio" il numero conta solo se l'utente lo ha cambiato con "+" o "−": i 3 giorni iniziali non sono una scelta, e scegliendo solo l'inizio la fine è lo stesso giorno;
  - se si cambia il numero dopo aver scelto solo la fine, quella data si toglie.
- **Viaggio senza date:** i giorni si chiamano "Giorno 1", "Giorno 2"… Le funzioni che hanno bisogno della data (meteo, giorni di chiusura dei luoghi, cambio del giorno, notifiche) mostrano "Imposta le date del viaggio". Quando l'utente sceglie le date, ogni giorno prende la sua. Basta scegliere l'inizio.
- In qualsiasi momento si può **cambiare tipo da un giorno in poi** (segmento, vedi glossario): per esempio giorni 1–4 Itinerario, dal giorno 5 Roadtrip. Il cambio si annulla rimettendo il tipo precedente.

**CA**
- Un viaggio base (nome, destinazione, date) si crea in meno di 2 minuti e in al massimo 4 schermate.
- Cambiando le date, i giorni si aggiungono o si rimuovono. Se un giorno da rimuovere contiene tappe, l'app chiede se spostarle o eliminarle.
- Con un viaggio misto, le funzioni roadtrip (veicolo, distributori, soste) compaiono solo nei giorni del segmento Roadtrip.
- Un viaggio creato con il solo numero di giorni si può pianificare; impostando poi la data di inizio, ogni giorno riceve la data giusta senza perdere tappe.

#### F1.2 Giorni e tappe
**Requisiti**
- Si aggiunge una tappa cercandola per nome o indirizzo, toccandola sulla mappa, oppure come tappa libera (solo nome e note).
- Se il luogo è nelle fonti dati, la tappa si compila da sola con indirizzo, coordinate, orari di apertura, telefono e sito web.
- **Come funziona la ricerca (M3, 16/11/2026):** mentre si scrive compaiono fino a 6 luoghi (Photon, 5.2), preferendo quelli vicini al **punto di partenza** (dal 24/12/2026): l'ultima tappa con un luogo del giorno; se non c'è, quella dei giorni precedenti, dal più vicino; se non c'è, la prima destinazione del viaggio con una posizione (F1.1; quelle di solo nome si saltano); altrimenti nessuno. È solo un aiuto: se entro 2 secondi non si riesce a leggerlo, la ricerca parte senza. Se la destinazione si estende per più di 50 km dal suo centro (`extentKm`, 8.3) conta come una zona, e la ricerca guarda più lontano (`zoom=8`, circa 250 km). Sotto il nome di una zona ampia c'è scritto che cos'è, con le stesse parole delle destinazioni (F1.1), e una città va prima della provincia con il suo nome (per Photon `county`), se sta in quella provincia; per il resto l'ordine è quello di Photon (31/12/2026). Un tocco aggiunge il luogo con nome, indirizzo e coordinate. Subito dopo **una sola richiesta** scarica orari, telefono e sito (Nominatim, 5.6): arrivano un attimo dopo, e la tappa è completa anche senza. **"Aggiungi solo il nome"** crea una tappa libera, anche offline; il tasto della tastiera cerca e non aggiunge. Senza rete, con il servizio occupato o senza risultati il foglio lo dice con una frase e offre di aggiungere solo il nome. Orari, telefono e sito restano modificabili; **"Aggiorna da OpenStreetMap"** li riscarica (non due volte nello stesso giorno) e tiene quello che l'utente ha scritto. Gli orari restano nel loro campo nel formato di OpenStreetMap, perché lì si modificano; sotto si leggono in parole (F1.3, 02/01/2027), con la fonte e la data del download (T4). Leggerli per gli avvisi di chiusura è F1.3. Se un servizio rifiuta o blocca, la tappa resta modificabile e senza errori: libera se manca la ricerca, con il suo luogo e i campi vuoti se mancano i dettagli. Toccare il luogo sulla mappa arriva con la mappa (M4). **"Cerca il luogo"** nel dettaglio di una tappa senza luogo la collega a un luogo con la stessa ricerca (approvato il 16/11/2026, fatto il 02/12/2026): il foglio si apre con il nome della tappa già cercato e offre solo luoghi; la tappa tiene il suo nome, riceve indirizzo e coordinate e poi orari e contatti con una sola richiesta, come quando si aggiunge un luogo.
- Campi della tappa: orario di inizio, durata, note, costo stimato, link, allegati, stato (da visitare / visitata / saltata). Durata predefinita: 1 ora, sempre modificabile.
- **Aprire i contatti (M4, passo 7):** accanto a telefono, sito e link di una tappa un'icona li apre fuori dall'app, con le regole di F1.12.
- Le tappe si riordinano trascinandole e si spostano in un altro giorno.
  - **Come funziona (M3, 16/11/2026; M4, 18/12/2026):** si riordina trascinando la maniglia a destra della riga. Per spostare una tappa in un altro giorno si tiene premuta la riga, oppure si apre il suo dettaglio, e si sceglie "Sposta a…" (FL9). **Sul desktop**, dove i giorni stanno nella colonna a sinistra, si può anche trascinare **con il mouse** la riga della tappa su un giorno della colonna, che si evidenzia sotto il puntatore. Al rilascio la tappa va **in fondo** a quel giorno, come con "Sposta a…"; se era aperto il suo dettaglio, o quello di una tratta che arriva o parte da lei, si chiude. In generale, il dettaglio di una tappa resta aperto finché la tappa è nel giorno, e quello di una tratta finché le sue due tappe sono vicine (18/12/2026 su tablet e desktop, dal 24/12/2026 anche sul telefono). Si chiude con la × o con Esc, e quello che si sta scrivendo in un campo si salva anche così (22/12/2026); se non è valido o non si può salvare, prima di chiudere l'app chiede (9.5, 24/12/2026). Il giorno aperto non accetta la tappa. Un dito o una penna scorrono l'elenco come prima: per loro resta "Sposta a…".
- **Se una modifica non si può salvare** (M4, 24/12/2026) l'app lo dice subito e non perde ciò che l'utente ha scritto o scelto. Le regole valgono per tutta l'app e sono in 9.5. In più, per le tappe:
  - "Aggiungi tappa", "Cerca il luogo" e "Aggiungi un'alternativa" si chiudono solo quando la scelta è salvata. Altrimenti il foglio resta com'era, con l'errore e "Riprova" in cima ai luoghi trovati. Un secondo tocco mentre salva non aggiunge la tappa due volte. Chiudere il foglio vuol dire annullare, come sempre;
  - **quando lo spazio non basta** (telefono in orizzontale, tastiera aperta, testo grande; 27/12/2026) questi tre fogli scorrono per intero, e l'errore è in cima. Con lo spazio che serve il campo e "Aggiungi solo il nome" restano fermi e scorrono solo i luoghi trovati. Passando da una forma all'altra, per esempio ruotando il telefono, testo, cursore e tastiera restano. Scorrono anche il menu di una tappa e il foglio che chiede il veicolo;
  - se orari e contatti di un luogo arrivano ma non si salvano nella tappa, il dettaglio lo dice. "Riprova" li salva dalla cache, senza una nuova richiesta a Nominatim. Chiuso e riaperto il dettaglio, o l'app, resta "Salva nella tappa" (sotto).
- **Da dove vengono orari, telefono e sito** (M4, 25/12/2026). Ogni tappa ricorda che cosa le ha dato OpenStreetMap l'ultima volta, e quando (`details`, 8.3):
  - la data "aggiornati il…" è quella dei dati della tappa, anche se lo stesso luogo è in due tappe e se ne aggiorna una. Senza `details` (tappe create prima, primo salvataggio non riuscito) non c'è nessuna data;
  - un valore diverso da quello di OpenStreetMap ha l'etichetta **"Diverso da OpenStreetMap"** (T4). Se nessuno dei valori mostrati è di OpenStreetMap, la data non compare. Resta se i tre campi sono vuoti perché OpenStreetMap non li conosce;
  - sotto c'è un pulsante alla volta, il primo che vale: **"Salva nella tappa"**, con la frase "Ci sono orari e contatti già scaricati, non ancora salvati in questa tappa.", se i dati su questo dispositivo sono più recenti (e hanno meno di 30 giorni) e cambierebbero un campo; **"Aggiorna da OpenStreetMap"**, non due volte nello stesso giorno; **"Riempi i campi vuoti"**, che rimette i valori di `details` nei campi svuotati, anche offline. Con dati di un giorno o più vale prima "Aggiorna da OpenStreetMap", che ha bisogno della rete. Il primo e il terzo non interrogano Nominatim. Se il download toglie soltanto dei valori, il pulsante è "Aggiorna da OpenStreetMap", senza la frase. Nessuno cambia ciò che l'utente ha scritto;
  - **un download si salva solo nella tappa per cui è stato chiesto** (26/12/2026): quella appena aggiunta, o quella aperta. Aggiungendo un'alternativa con lo stesso luogo, l'altra resta com'era, anche nei campi svuotati; se i dati nuovi le servono, offre "Salva nella tappa";
  - un download con la stessa data dei dati della tappa, o più vecchio, non li sostituisce e non riempie i campi svuotati, salvo che quelli della tappa abbiano una data nel futuro;
  - **data nel futuro** (orologio sbagliato, 26/12/2026): la data vera non si sa. L'app scrive "Da OpenStreetMap, data di aggiornamento non nota: potrebbero essere cambiati" e i dati contano come vecchi, nella tappa e nella cache: "Aggiorna da OpenStreetMap" li sostituisce. Fino a 5 minuti in avanti la data vale: due orologi non sono mai uguali. Limite noto: quando il calendario la raggiunge, la data torna a sembrare vera (DECISIONS, punti aperti);
  - se per OpenStreetMap il luogo è a più di 5 km, la tappa non prende niente e il dettaglio lo dice, anche riaperto: "Per OpenStreetMap questo luogo è altrove: gli orari e i contatti scaricati non si usano." Non lo dice se quel download è più vecchio dei dati della tappa, o di 30 giorni
- **Indirizzi web lunghi** (M4, 25/12/2026): sito e link si salvano fino a 8.000 caratteri, contati sull'indirizzo salvato. Oltre, il campo lo dice e tiene il testo. Un link più lungo già salvato resta. Orari e telefono: al massimo 500 caratteri.
- Ogni giorno può avere l'**alloggio della notte**: hotel, campeggio, area sosta o notte in auto (di solito l'ultimo giorno non ce l'ha). **Arriva con M5**, insieme alle prenotazioni, con queste regole (decise il 15/11/2026):
  - è **sempre facoltativo**: un giorno senza alloggio è normale e si mostra come "da decidere", **senza avvisi né blocchi**. Spesso si decide la sera stessa;
  - si aggiunge **a mano in pochi tocchi**, anche senza prenotazione, dal telefono e **offline**: basta un nome; indirizzo, prezzo e orari sono facoltativi;
  - un alloggio può **coprire più notti**;
  - **gli orari del giorno non dipendono dall'alloggio** (F1.3).

**CA**
- Una tappa cercata per nome mostra orari e contatti quando OSM li ha. Quando non li ha, i campi restano vuoti e modificabili, senza errori.
- Il riordino si salva subito e funziona offline.
- Spostare una tappa in un altro giorno aggiorna gli orari di entrambi i giorni (F1.3).

#### F1.3 Orari automatici e avvisi
**Requisiti**
- La prima tappa del giorno inizia all'**orario di inizio della giornata** (default 9:00, modificabile nelle impostazioni e per singolo giorno). **L'orario di inizio non dipende dall'alloggio:** se l'alloggio manca, il giorno parte comunque dall'orario predefinito, oppure dall'orario della prima tappa se è fissato.
- Gli orari si calcolano a catena: inizio della tappa precedente + durata + tempo della tratta = inizio della tappa successiva. Una tratta senza durata conta 0, e la schermata del Giorno dice quante sono ("2 tratte senza durata: gli orari non le contano", T4). In M3, prima delle tratte, gli orari contavano le sole durate delle tappe e il Giorno diceva "Gli orari non contano i tempi di spostamento".
- Le tappe **con prenotazione** e quelle con l'orario **fissato a mano** (lucchetto) hanno un orario **fisso**: il ricalcolo non le sposta.
- Se cambiano una durata, una tratta o l'ordine delle tappe, le tappe successive **senza orario fisso** si ricalcolano da sole.
- Se si arriva **prima** di una tappa a orario fisso, il tempo che avanza si mostra come **"tempo libero"** (usato dall'assistente, F3.1).
- Avvisi, senza blocchi:
  - "Arrivi alle 18:30, ma il luogo chiude alle 18:00" (dagli orari di apertura).
  - "Rischi di non arrivare in tempo per [prenotazione] delle 15:00".
  - "Il luogo è chiuso in questo giorno della settimana".
- **Orari di apertura non interpretabili:** se il testo degli orari non si riesce a leggere, la tappa lo mostra così com'è con l'etichetta "non verificato" e **non genera avvisi di chiusura**. Meglio nessun avviso che un avviso sbagliato.
- **Come funziona in M3 (04/12/2026):**
  - gli orari si calcolano a ogni visualizzazione e non si salvano; si salva solo l'orario fissato a mano;
  - l'inizio della giornata si cambia dal menu "⋯" del giorno ("Inizio della giornata"); se la prima tappa ha l'orario fissato, il giorno parte da lì;
  - nel dettaglio della tappa si tocca l'orario per sceglierne uno (la tappa resta fissata lì), oppure il lucchetto per fissare l'orario calcolato o sbloccarlo. In M3 il lucchetto fa le veci della prenotazione, che arriva in M5;
  - una tappa **saltata** non occupa tempo e non dà avvisi;
  - dopo mezzanotte gli orari proseguono con "(+1)", e con "(+2)", "(+3)"… due o più giorni dopo (M4, 26/12/2026); per un orario fissato dopo mezzanotte, anche con il lucchetto, vale la regola delle 12 ore (M4, 17/12/2026);
  - avvisi: "Rischi di non arrivare in tempo per le 15:00" (tappa fissata), "Arrivi alle 12:45, ma il luogo chiude alle 12:30", "Arrivi alle 8:00, ma il luogo apre alle 8:15" (anche durante una pausa, con l'orario di riapertura), "Il luogo è chiuso in questo giorno". Si controlla solo l'ora di arrivo, non la fine della visita;
  - lettura degli orari di apertura: `24/7`; giorni della settimana, anche a intervalli e in elenco; mesi e date (`Apr-Oct`, `Dec 25`, `Dec 24-26`, `Dec 31-Jan 1`); una o più fasce, anche oltre mezzanotte; `off` e `closed`; regole separate da `;`, dove una regola successiva sostituisce le precedenti nei giorni che nomina. I festivi (`PH`) e le vacanze scolastiche (`SH`) non danno mai avvisi, perché l'app non sa quando cadono. Tutto il resto è "non verificato";
  - **orari di apertura in parole (M4, 02/01/2027):** nella scheda di un luogo sulla mappa, e nel dettaglio di una tappa sotto il campo, gli orari si leggono senza conoscere il formato di OpenStreetMap. "Mo-Su 09:00-19:00; PH off" diventa "lun–dom: 09:00–19:00" e, sotto, "festivi: chiuso".
    - Una riga per regola, nell'ordine del testo; festivi e vacanze scolastiche compresi, perché senza di loro il testo sarebbe falso (T4).
    - Giorni e mesi nella lingua dell'app, i mesi per intero perché "mar" è anche martedì: "mar–dom (aprile–ottobre): 09:00–19:00". Ore come nel resto dell'app: in inglese "9:00 AM", se il dispositivo usa le 12 ore; in italiano sempre a 24 ore. Dopo mezzanotte "22:00–02:00", senza "(+1)". `24/7` è "Sempre aperto".
    - Un testo che l'app non capisce resta com'è scritto. Lo stesso se in parole direbbe un'altra cosa: una data che non esiste (`Feb 30`); una fascia di 24 ore o più che non è il giorno intero (`09:00-33:00`); una regola, o un giorno che nomina, sostituita da una successiva, che letta di seguito sembra ancora valida. In `Mo-Fr 09:00-13:00; Mo-Fr 15:00-19:00` vale solo il pomeriggio. Un'eccezione invece si capisce, e si scrive in parole: `Mo-Fr 09:00-18:00; We 09:00-12:00`;
  - in un viaggio senza date gli orari non si controllano: sotto gli orari compare "Imposta le date del viaggio per controllarli".
- **Come funziona in M4, con le tratte (16/12/2026):**
  - fine della tappa + durata della tratta = inizio della tappa successiva. Una tratta senza durata conta 0 e si conta nella nota del giorno e della card "Oggi", che sparisce quando tutte le tratte hanno una durata;
  - una tratta con l'**orario di partenza** (mezzi con orario, F1.4) funziona come una tappa fissata: la partenza non si sposta. Se si arriva prima, il tempo che avanza è "tempo libero" sopra la tratta; se la tappa prima finisce dopo, avviso "Rischi di perdere la partenza delle 10:30";
  - una tappa **saltata** non occupa tempo, ma le tratte ai suoi lati contano: di solito si passa di lì, e gli orari restano prudenti. Anche se è la prima, il giorno parte da lì: la tappa dopo non conta come prima, e se ha l'orario fissato può avere l'avviso di ritardo (17/12/2026);
  - un orario fissato, di una tappa o di una partenza, **più di 12 ore prima** del momento in cui ci si arriva vale per **dopo mezzanotte**: una partenza alle 0:30 dopo una tappa che finisce alle 23:50 è la notte stessa, senza avviso; un treno alle 23:30 dopo la stessa tappa è perso, con l'avviso. Non vale per la prima tappa, da cui parte il giorno. Gli orari del giorno dopo si mostrano con "(+1)", e gli screen reader leggono "del giorno dopo" (17/12/2026); due o più giorni dopo "(+2)" e "2 giorni dopo" (26/12/2026).

**CA**
- Aumentando di 30 minuti la durata della tappa 2, le tappe 3 e 4 (non prenotate) slittano di 30 minuti, mentre la tappa 5 (prenotata alle 15:00) resta ferma e, se serve, compare l'avviso di ritardo.
- Gli avvisi compaiono sia nella lista del giorno sia sulla tappa.
- Arrivando alle 14:20 a una tappa prenotata alle 15:00, il giorno mostra 40 minuti di tempo libero prima di quella tappa.

#### F1.4 Tratte e mezzi
**Requisiti**
- Tra due tappe consecutive c'è una tratta, con mezzo a scelta: a piedi, auto, moto, bici, bus, treno, metro, tram, traghetto, aereo, taxi, altro.
- A piedi, in auto, in moto e in bici: durata e distanza calcolate (F1.5).
- Mezzi pubblici in Fase 1: orario e durata **inseriti a mano**, con il biglietto allegato. Le soluzioni con orari automatici arrivano in F2.4.
- Il mezzo predefinito dipende dal segmento: a piedi negli Itinerari; auto o moto nei Roadtrip, secondo il tipo di veicolo scelto per il segmento. In Fase 1 si sceglie solo il tipo (auto o moto); dalla Fase 2 il veicolo salvato con i suoi dati (F2.5).
- **Come funziona in M4, passo 2 (16/12/2026):**
  - tra due tappe vicine c'è sempre una tratta. Una tratta **si salva solo quando riceve un dato**: mezzo scelto, durata o orario inseriti a mano; dal passo 3 anche il percorso calcolato. Le altre si ricavano dall'ordine delle tappe;
  - riordinando, le tratte salvate restano e si riusano se le stesse due tappe tornano vicine nello stesso giorno, anche dopo "Ripristina", ma **solo nella stessa direzione**: la tratta A→B non vale per B→A;
  - il **mezzo predefinito** non si salva: auto o moto nei Roadtrip, secondo il segmento; a piedi negli Itinerari, ma **"da scegliere"** se entrambe le tappe hanno coordinate e distano più di 3 km in linea d'aria (la tratta resta senza durata, e dal passo 3 non si calcola). "Da qui: Roadtrip" (FL8) cambia da solo il mezzo delle tratte non scelte a mano;
  - **durata inserita a mano**, da 0 a 24 ore in ore e minuti, con l'etichetta "Inserita a mano" (T4). Vale per il mezzo della tratta, che resta fissato;
  - **cambiare mezzo cancella la durata a mano**, che valeva per il mezzo di prima, con "Ripristina" come per le tappe: tornano mezzo, durata e orario. L'orario di partenza resta se il nuovo mezzo ha un orario, altrimenti si cancella anche lui;
  - se cambia una delle due tappe (cambio di piano, F1.6) o il suo luogo ("Cerca il luogo"), la durata a mano resta e conta negli orari, ma ha l'etichetta **"Da ricontrollare"**. Nel dettaglio "Va bene così" la conferma per le tappe di ora, oppure si scrive una durata nuova; tornando al piano di prima l'etichetta sparisce da sola;
  - **orario di partenza** inserito a mano per bus, treno, metro, tram, traghetto, aereo e "Altro"; negli orari non si sposta (F1.3);
  - **riga della tratta** tra due tappe: icona del mezzo, partenza, durata oppure "Durata da inserire", oppure "Scegli il mezzo". La freccia apre il dettaglio (S05): dal basso sul telefono, accanto al giorno su tablet e desktop. Cambiare mezzo = 2 tocchi (la riga, poi il mezzo). Trascinando una tappa, la tratta che porta a lei si sposta con lei; al rilascio le tratte seguono il nuovo ordine;
  - la card **"Oggi"** mostra anche gli avvisi delle tratte, con le due tappe: "Uffizi → Pisa: Rischi di perdere la partenza delle 9:30". Il giorno e la card aspettano le tratte prima di mostrare gli orari. Se le tratte non si leggono, il giorno mostra le tappe senza le righe delle tratte e con la nota "Tratte non leggibili: gli orari non le contano", che compare anche nella card e sotto gli orari nel dettaglio della tappa; se non si leggono le tappe, la card dice che i dati non si aprono (17/12/2026);
  - se due dispositivi creano offline la stessa tratta, vale quella creata per prima (da rivedere in M6 con la sincronizzazione, F1.13);
  - distanza e percorso calcolato sono arrivati con F1.5 nel passo 3 di M4; il pulsante "Percorso" sulla riga e la modifica del percorso (S07) nella prima parte del passo 5 (22/12/2026, F1.5); i piani A–D delle tratte nella seconda (22/12/2026, F1.6).
- **Come funziona in M4, passo 3 (17/12/2026), con i percorsi calcolati (F1.5):**
  - la durata che conta negli orari è quella inserita a mano, se c'è; altrimenti quella del percorso calcolato, se vale ancora. Giorno, dettaglio della tappa, card "Oggi" e dettaglio della tratta contano la stessa;
  - **regola del ricalcolo:** se cambiano il mezzo o il luogo di una delle due tappe, la durata calcolata prima **non conta**: la riga dice "Da ricalcolare" e la tratta conta come senza durata. Se cambiano solo le preferenze di percorso (stesse tappe, stesso mezzo), la durata di prima **conta** negli orari, con l'etichetta "Da ricalcolare". Offline si può sempre scrivere una durata a mano;
  - conta il luogo, non la tappa: un altro piano nello stesso posto (stesso identificativo OSM o stesse coordinate) usa lo stesso percorso, senza ricalcolo;
  - il percorso salvato resta nella tratta finché non ne arriva uno nuovo, e offline conta come prima (CA 2). Se il calcolo per un mezzo nuovo non riesce, tornando al mezzo di prima la sua durata conta di nuovo, senza richieste.

**CA**
- Cambiando il mezzo, durata e orari del giorno si aggiornano.
- Una tratta calcolata resta disponibile offline con l'ultimo percorso salvato.

#### F1.5 Percorsi con preferenze
**Requisiti**
- **Profilo di percorso** a livello di viaggio, con possibilità di cambiarlo per singola tratta: più veloce / con curve; evita autostrade, pedaggi, traghetti. Le opzioni valgono per l'auto e la moto; "Con curve" per ora solo in moto (decisione del 17/12/2026).
- **Lo sterrato si segnala, non si evita (deciso il 05/12/2026):** il pannello della tratta dice quanto sterrato c'è e la riga della tratta ha un avviso, anche per pochi metri. Le distanze sotto 1 km si arrotondano alle decine, ma sotto i 5 m si mostrano come sono: "0 m" solo se sono davvero zero (25/12/2026). In M1 l'opzione di Valhalla per evitarlo non ha avuto effetto in nessuna prova (16.3): offrirla sarebbe una promessa falsa. Il campo `avoidUnpaved` resta nel modello e torna nell'interfaccia solo se un giorno funziona.
- Il percorso proposto si **modifica trascinandolo** sulla mappa: si aggiungono punti di passaggio e il percorso si ricalcola passando da lì.
- Ogni tratta può avere più **percorsi alternativi salvati** (vedi F1.6).
- "Con curve" in moto usa l'opzione `use_curvature` di Valhalla (3.9.2); in auto arriva con F3.4, valutando sul dispositivo i percorsi alternativi per tortuosità (5.2). Decisione del 17/12/2026.
- Il percorso panoramico (mare, lago, montagna) arriva in F3.4.
- **Come funziona in M4, passo 3, prima parte (17/12/2026):**
  - si calcolano da sole solo le tratte **del giorno aperto** a piedi, in auto, in moto e in bici, con il luogo di entrambe le tappe e un mezzo scelto o predefinito (non "da scegliere"). La card "Oggi" e gli altri giorni non calcolano nulla: usano i percorsi già salvati (decisione del 05/12/2026);
  - servizio: Valhalla di FOSSGIS (`https://valhalla1.openstreetmap.de/`), una richiesta alla volta e almeno 1,1 s tra l'inizio di due, con User-Agent e `X-Client-Id` (5.6). Le ultime 20 risposte restano in memoria finché l'app è aperta. L'indirizzo diventa modificabile in M6 (F1.15);
  - una richiesta che non riesce non si riprova da sola finché il giorno resta aperto; una riuscita non conta come tentativo, così una tratta riportata a un mezzo o a preferenze già calcolati si ricalcola (18/12/2026). Senza connessione, o con il servizio occupato (HTTP 429 o 503), il calcolo si ferma alla prima richiesta e l'intestazione del giorno lo dice ("Percorsi non calcolati: nessuna connessione.", "Percorsi non calcolati: il servizio è occupato. Riprova tra poco."), con "Riprova". **Lo dice anche il dettaglio di ogni tratta che aspetta (02/01/2027),** con lo stesso testo e "Riprova": sul telefono copre l'intestazione, e senza rete toccando "Ricalcola" non si vedeva niente (7.7). Aspettano le tratte senza un percorso che vale e quella di cui si è chiesto "Ricalcola"; un errore proprio della tratta viene prima. Chiudendo il giorno il calcolo si ferma e la risposta in arrivo si scarta;
  - **in sottofondo** (app nascosta o ridotta a icona; su desktop non basta perdere il fuoco) non parte nessuna richiesta nuova: quella già partita finisce e si salva. **Tornando in primo piano** il calcolo riparte, e le tratte fermate da connessione o servizio occupato si riprovano una volta; quelle con un errore di Valhalla no;
  - errori di Valhalla, verificati nel sorgente della versione 3.9.3 (`src/exceptions.cc`): arrivano con HTTP 400 e un JSON con `error_code`. Ogni codice gestito ha il suo messaggio, con il **mezzo vero della tratta** (a piedi, in auto, in moto, in bici; qui gli esempi in auto), e non si riprova da solo ("Riprova" nel dettaglio):
    - **154**, la distanza supera il limite del server per quel mezzo ("Path distance exceeds the max distance limit"): "Tratta troppo lunga per il servizio: aggiungi una tappa intermedia";
    - **170**, tappe in zone senza collegamento, per esempio su un'isola ("Locations are in unconnected regions"): "Nessun collegamento in auto tra queste tappe: sono in zone non collegate";
    - **171**, nessuna strada adatta al mezzo vicino a una delle tappe ("No suitable edges near location"): "Nessuna strada per l'auto vicino a una delle tappe: controlla il luogo";
    - **442**, nessun percorso con quel mezzo ("No path could be found for input"): "Nessun percorso in auto tra queste tappe";
  - 441 ("Location is unreachable") riguarda i calcoli a matrice e non si gestisce. Ogni altro errore (richiesta rifiutata, errore del server, risposta illeggibile) dà "Percorso non calcolabile ora. Inserisci la durata a mano o riprova" (7.7), e il calcolo passa alla tratta dopo;
  - **riga della tratta (T4):** "≈ 6 min · 450 m", che gli screen reader leggono "circa 6 min, 450 m"; durante il calcolo "Calcolo del percorso…"; senza un percorso che vale "Da calcolare" o "Da ricalcolare". Lo sterrato è un avviso ("300 m di sterrato", decisione del 05/12/2026); gli errori sono avvisi solo se la tratta non ha una durata che conta. In fondo al giorno, solo se ci sono durate calcolate, la legenda "≈ stima di Valhalla (FOSSGIS), senza traffico";
  - **calcolo vecchio:** oltre 180 giorni la riga ha l'etichetta "Calcolato il 2 gen 2026" e il dettaglio offre "Ricalcola". Lo stesso con una data nel futuro (orologio sbagliato, 26/12/2026), ma l'etichetta è "Data del calcolo non nota". La durata conta comunque e non si ricalcola da sola;
  - **dettaglio della tratta (S05):** per a piedi, auto, moto e bici una sezione "Percorso" con distanza, durata calcolata, sterrato, "Stima di Valhalla (FOSSGIS), calcolata il …" e "© OpenStreetMap contributors". Gli errori hanno "Riprova"; "Ricalcola" c'è per un percorso vecchio o modificato a mano; con una durata a mano, "Usa quella calcolata" la toglie. Senza il luogo di entrambe le tappe: "Senza il luogo di entrambe le tappe il percorso non si calcola: inserisci la durata a mano";
  - la durata a mano vince sempre; il percorso si calcola lo stesso, per la distanza e, dal passo 4, per la mappa;
  - **percorso modificato a mano** (`editedByUser`; si modifica dal passo 5): non si ricalcola da solo, nemmeno se cambiano mezzo o tappe; lo sostituisce solo "Ricalcola" (CA 2);
  - **"Ricalcola" senza connessione,** o con il servizio occupato, resta in attesa finché il giorno è aperto (27/12/2026): "Riprova" e il ritorno in primo piano la rifanno, anche più volte, e fino alla risposta resta il percorso di prima. **Segue la tratta:** se nel frattempo cambiano il mezzo, le preferenze o il luogo di una tappa, si calcola il percorso di adesso. Se l'utente salva un percorso suo in "Modifica percorso", la richiesta si toglie e il suo percorso resta; se "Salva" non riesce, la richiesta resta. Lo stesso con "Tieni il percorso" (F1.6). Vale per il piano per cui è stata chiesta, riconosciuto dall'identificativo e non dalla lettera: un percorso salvato in un altro piano non la tocca. Un errore di Valhalla è una risposta: si legge sulla tratta e chiude la richiesta. Se però la tratta è cambiata prima dell'errore, si calcola il percorso di adesso;
  - il salvataggio non scrive su una tratta cambiata nel frattempo (mezzo, luoghi, tappe non più vicine): la tratta si ricalcola con i dati nuovi;
  - il link a `fixthemap` in "Fonti dei dati" arriva in M6 (F1.15).
- **Come funziona in M4, passo 3, seconda parte (18/12/2026), preferenze e "Con curve":**
  - **preferenze di una tratta:** le sue, se ne ha, altrimenti quelle del viaggio. Quelle del segmento restano nel modello ma non si usano finché non hanno un'interfaccia: nessuna impostazione invisibile deve cambiare i percorsi (decisione del 17/12/2026). Un viaggio che non ne ha usa le predefinite: più veloce, nessun "evita";
  - valgono per l'auto e la moto; a piedi e in bici si calcola con le impostazioni di Valhalla. Gli "evita" diventano `use_highways`, `use_tolls` e `use_ferry` a 0. Sono preferenze, non divieti (16.3): se il percorso usa comunque quelle strade, la riga e il dettaglio lo dicono, con i metri sommati dalle manovre ("Usa comunque l'autostrada (12 km)", "Usa comunque strade a pedaggio (…)", "Usa comunque un traghetto (…)");
  - **dove si scelgono:** "Preferenze di percorso" nel menu del viaggio (evita autostrade, pedaggi, traghetti), e la sezione "Preferenze di percorso" nel dettaglio di una tratta in auto o in moto ("Più veloce" o "Con curve", e gli stessi "evita"). Ogni scelta si salva subito. Cambiando una preferenza nel dettaglio, la tratta ha le sue ("Solo per questa tratta") finché non si tocca "Come il viaggio";
  - **"Con curve"** si sceglie solo sulla tratta, in moto (decisione del 05/12/2026). L'app chiede prima il più veloce e poi quello con `use_curvature: 1`; la memoria delle risposte evita di ripetere la prima. La riga e il dettaglio dicono quanto costa: "+1 h 21 min rispetto al più veloce". Se la richiesta con curve fallisce, o dà lo stesso percorso del più veloce (un'istanza senza `use_curvature` la ignora), si salva il più veloce con l'avviso "Percorso con curve non disponibile: questo è il più veloce", senza errori; "Riprova con curve" nel dettaglio la ripete, da sola non si ripete. In auto non si può scegliere: "Con curve: per ora solo in moto" (F3.4), e il profilo della moto non si usa mai per un percorso in auto;
  - **cambiando le preferenze**, del viaggio o della tratta, i percorsi calcolati con altre contano negli orari con "Da ricalcolare" (regola del 17/12/2026, F1.4) e online si ricalcolano appena il loro giorno è aperto. Tornando a preferenze, o a un mezzo, già calcolati mentre il giorno è aperto, il percorso si ricalcola di nuovo: la risposta di solito è già in memoria.
- **Come funziona in M4, passo 5, prima parte (22/12/2026), la modifica del percorso (S07):**
  - **da dove si apre:** "Percorso" sulla riga delle tratte in auto, in moto e in bici, oppure "Modifica percorso" nel dettaglio della tratta, che c'è anche a piedi. Serve il luogo di entrambe le tappe. Si apre con il percorso salvato, senza richieste; se manca, o non vale più, lo chiede;
  - **trascinare:** a metà di ogni tratto tra tappe e punti c'è una maniglia; trascinandola il percorso passa da dove la si lascia. Un punto di passaggio si sposta allo stesso modo. Un punto nuovo entra nell'ordine in cui il percorso lo incontra;
  - **senza trascinare (WCAG 2.5.7):** toccando la mappa compare **"Passa da qui"**, e il punto si aggiunge solo toccando quel pulsante; un altro tocco lo sposta, la × o Esc lo chiudono. In più, al centro della mappa c'è un mirino, con il pulsante **"Aggiungi punto qui"**. Da tastiera: le frecce spostano la mappa, "+" e "−" la ingrandiscono e la riducono, Tab arriva al pulsante e Invio aggiunge il punto;
  - **togliere un punto:** il tocco sul punto apre il menu "Rimuovi il punto di passaggio"; non lo toglie subito;
  - **al massimo 10 punti** per tratta, poi l'app dice "Massimo 10 punti di passaggio" (limiti di Valhalla in 16.3);
  - **richieste (5.4):** nessuna durante il trascinamento, una al rilascio. Mentre una è in corso aspetta solo l'ultima modifica: quelle intermedie non partono. Vale la memoria delle ultime 20 risposte;
  - **"Annulla ultima modifica"** torna indietro un passo alla volta, fino a com'era all'apertura. Ogni passo tiene i suoi punti, le sue preferenze e il suo percorso: tornando a un passo già calcolato non parte nessuna richiesta, e solo un passo rimasto senza percorso (saltato o non riuscito) lo chiede. È diverso da **"Ripristina il percorso proposto"**, che toglie tutti i punti e si può annullare come ogni altra modifica;
  - **preferenze di percorso** (auto e moto): gli stessi controlli del dettaglio, ma in S07 restano una bozza fino a "Salva"; salvate, valgono "Solo per questa tratta";
  - **"Salva"** è attivo quando c'è qualcosa da salvare e i punti di adesso hanno un percorso calcolato. Con almeno un punto il percorso è "Modificato a mano" (`editedByUser`) e non si ricalcola da solo; senza punti è quello proposto dal servizio, e si ricalcola come gli altri. Se il salvataggio non riesce, o se nel frattempo la tratta è cambiata, non si salva niente: lo dice una riga di avviso nel pannello, che resta finché il salvataggio riesce o si cambia qualcosa (24/12/2026). I messaggi del viaggio, "Ripristina" compreso, aspettano che S07 si chiuda: coprirebbero "Salva" o la mappa. Uscendo con modifiche non salvate l'app chiede "Uscire senza salvare?";
  - **se l'app si chiude prima di "Salva" (27/12/2026)** le modifiche restano sul dispositivo come **bozza**, e il viaggio non cambia. Alla riapertura la Home dice "Firenze → Siena: hai modifiche al percorso non salvate.", con **"Riprendi"** e una × che lo nasconde fino al prossimo avvio. In S07 le modifiche sono già sulla mappa, con la riga "Modifiche non salvate dell'ultima volta. Il viaggio non è cambiato.", anche aprendo la tratta dal giorno. Contano come una modifica sola: il pulsante che annulla dice **"Torna al percorso salvato"**, oppure "Annulla le modifiche" se la tratta non ha un percorso salvato che valga ancora. Un percorso ripreso tiene la data in cui è stato calcolato. "Salva", "Salva come alternativa" ed "Esci" tolgono la bozza;
  - **c'è una bozza per ogni piano,** e vale solo se la tratta è ancora com'era: stesse tappe, luoghi, mezzo, preferenze e percorso salvato. Altrimenti si ignora, e si toglie all'avvio successivo. Unica eccezione: se all'apertura non c'era un percorso valido, la bozza vale anche dopo che l'app ha calcolato quello proposto, a meno che le modifiche portassero proprio a quello. Un "Ricalcola" chiesto prima di aprire S07, la cui risposta arriva mentre si modifica, non toglie la bozza: da quel momento il percorso salvato è quello, anche per "Torna al percorso salvato". La Home parla dell'ultima bozza valida tra quelle dei piani in uso;
  - **offline o con un errore** le modifiche restano sullo schermo, i punti si uniscono in linea d'aria con una linea tratteggiata (T4), il pannello dice perché il percorso non si calcola e offre "Riprova". I messaggi di Valhalla nominano anche i punti ("Nessuna strada per l'auto vicino a una tappa o a un punto di passaggio: spostalo");
  - **un percorso modificato che non vale più** (altro mezzo, o una tappa in un altro luogo) resta salvato: la riga dice "Da ricalcolare" e il dettaglio "Percorso modificato a mano per altre tappe o un altro mezzo: non si ricalcola da solo". Due scelte: **"Ricalcola"**, che dà il percorso proposto e perde i punti, e **"Modifica percorso"**, che tiene i punti e riparte dalle tappe e dal mezzo di adesso.

**CA**
- Con "evita autostrade" attivo, il percorso calcolato non usa autostrade, se esiste un'alternativa.
- Un percorso modificato a mano resta salvato e non viene ricalcolato da solo. Si ricalcola solo se l'utente lo chiede.

#### F1.6 Alternative (piani A, B, C, D)
**Requisiti**
- Ogni **tappa** e ogni **tratta** può avere fino a 4 piani (A–D). Il piano A è attivo di default.
- Il piano si cambia **a mano**, con un tocco. Gli orari del giorno si ricalcolano (F1.3).
- Cambiando il piano di una tappa, le tratte vicine si ricalcolano da sole per collegare la nuova tappa. Se un percorso era stato modificato a mano (F1.5), l'app chiede prima di ricalcolarlo.
- **Regola dei costi:** il budget si aggiorna in automatico **solo per gli elementi prenotati o già pagati**. Il costo stimato di un piano non prenotato resta visibile come stima, ma entra nel budget solo quando l'utente registra una spesa.
- Una spesa già sostenuta (per esempio il biglietto pagato del piano A) **resta nel budget** anche se si passa a un altro piano: i soldi sono comunque spesi.
- I piani non attivi restano visibili in modo discreto, per esempio "+2 alternative".
- **Come funziona in M3, per le tappe (05/12/2026):**
  - un solo foglio "Piani", aperto dal chip "+N ⇄" sulla riga della tappa (FL2: chip → piano = 2 tocchi) o da "Alternative" nel dettaglio, che c'è anche senza alternative; il piano in uso ha l'accento tenue;
  - "Aggiungi un'alternativa" usa la ricerca delle tappe (luogo trovato o solo nome); la nuova alternativa prende la prima lettera libera e **non diventa attiva**;
  - un'alternativa non attiva si rimuove con "Ripristina"; se nel frattempo la sua lettera è stata riusata torna con la prima libera, e con 4 piani già presenti il ripristino è rifiutato con "Ci sono già 4 piani: questo non si può ripristinare." Il piano in uso non si rimuove dal foglio;
  - usare un piano salva insieme il piano e i percorsi da ricalcolare, oppure niente (24/12/2026). Un testo scritto nel dettaglio è del piano in uso: prima di cambiare piano si salva, e se non si può l'app chiede (9.5);
  - ogni piano ha i suoi dati, stato compreso: una tappa **visitata** resta sul suo piano, e cambiarlo chiede conferma;
  - con alternative, il dettaglio dice quale piano mostra ("Piano B") e "Elimina" diventa **"Elimina tappa (tutti i piani)"**;
  - il chip ha un'etichetta per gli screen reader ("2 alternative, cambia piano") e un'area da toccare di 48 dp; in una riga stretta per il testo grande va sotto la durata.
  - Piani delle tratte: M4 (qui sotto). Regola dei costi sul budget: M5, con le spese.
- **Come funziona in M4, per le tratte (22/12/2026):**
  - ogni piano di una tratta ha il suo mezzo, la sua durata a mano, il suo orario di partenza, le sue preferenze e il suo percorso. Cambiando piano gli orari del giorno si ricalcolano; tornando a quello di prima tutto è com'era, anche un percorso modificato a mano;
  - il **chip "+1"** sulla riga, con l'icona delle strade che si dividono, apre il foglio "Alternative"; toccando un piano lo si usa (2 tocchi, come FL2). Gli screen reader leggono "1 alternativa, cambia percorso". Nel dettaglio della tratta (S05) c'è il pulsante "Alternative", anche quando non ce ne sono;
  - nel foglio ogni piano ha la lettera, il mezzo, durata e distanza, e le stesse etichette della riga (T4): "Inserita a mano", "Da ricontrollare", "Modificato a mano", "Da ricalcolare", "Calcolato il 2 gen 2026";
  - **"Aggiungi un'alternativa"** chiede solo il mezzo. Lettera, piano nuovo non attivo, eliminazione con "Ripristina" e limite di 4 seguono le regole delle tappe. Se non si salva, la scelta del mezzo resta aperta e lo dice (24/12/2026). Anche la durata scritta a mano nel dettaglio è del piano in uso, e si salva prima di cambiarlo;
  - **"Salva come alternativa"** in S07, accanto a "Salva": il percorso appena modificato diventa un piano nuovo, con lo stesso mezzo e le preferenze scelte lì. Il piano in uso resta com'era, e il messaggio dice "Salvato come piano B". Con 4 piani il pulsante è spento e dice "Ci sono già 4 piani";
  - con alternative, il dettaglio e S07 dicono quale piano mostrano ("Piano B"). Una modifica va al piano che si stava guardando, anche se nel frattempo se ne è messo in uso un altro;
  - **si calcola solo il piano in uso** del giorno aperto (F1.5). Un'alternativa mai usata dice "Da calcolare" e si calcola quando la si usa; le altre tengono l'ultimo percorso salvato;
  - **sulla mappa del giorno**, con una tratta aperta, e in S07, i percorsi salvati degli altri piani sono linee grigie sottili, se collegano i luoghi di adesso. L'inquadratura del giorno li comprende. Nella vista del viaggio non ci sono. Sul telefono si vedono solo in S07, perché la mappa è una scheda a sé e il dettaglio si apre sopra l'elenco;
  - se due dispositivi aggiungono offline un'alternativa con la stessa lettera, per ora si vede solo quella creata per prima (da rivedere in M6 con la sincronizzazione, F1.13).
- **Cambio di piano accanto a un percorso modificato a mano (M4, passo 5, 22/12/2026):** se il nuovo piano è in un altro luogo e una delle due tratte vicine ha un percorso modificato a mano che adesso vale, l'app chiede prima, una volta sola anche quando le tratte sono due:
  - **"Annulla":** il piano non cambia;
  - **"Tieni il percorso":** il piano cambia e la tratta dice "Da ricalcolare"; tornando al piano di prima il percorso vale di nuovo. Un "Ricalcola" premuto prima e ancora in attesa si toglie (27/12/2026);
  - **"Ricalcola":** il piano cambia, il percorso modificato si cancella e il giorno calcola quello proposto, anche più tardi se manca la connessione.
  - Un piano nello stesso luogo non chiede nulla, perché il percorso vale ancora. Un percorso proposto dal servizio si ricalcola da solo, senza domande.

**CA**
- Passando dal piano A al piano B su una tappa, gli orari successivi si ricalcolano e il budget cambia solo se il piano B ha una prenotazione o una spesa registrata.
- Si può tornare al piano A e tutto torna com'era.
- Se il piano A era già pagato (spesa registrata), passando al piano B quella spesa resta nel budget.

#### F1.7 Mappa
**Requisiti**
- Mostra le tappe del giorno selezionato numerate, con i percorsi delle tratte. Si può passare alla vista di tutto il viaggio.
- Livelli attivabili: bagni, distributori, colonnine, campeggi e aree sosta, hotel, attrazioni. In Fase 1 si vedono quando si è online; offline in F2.8.
- Toccando un luogo si vedono i dettagli e il pulsante "Aggiungi al giorno…".
- La mappa segue il tema chiaro o scuro.
- **Regole decise il 05/12/2026:**
  - i livelli sono spenti di default;
  - le tile si tengono nella cartella cache dell'app, con un limite di dimensione e nei limiti delle condizioni di OpenFreeMap.
- **Da dove arrivano i luoghi dei livelli (decisione del 22/12/2026):** dalle tile di OpenFreeMap che la mappa ha già scaricato, da zoom 14. Sostituisce la regola del 05/12/2026 (richieste a Overpass da zoom 13): Overpass non si usa (5.6). Che cosa c'è e che cosa manca: tabella più sotto.
- **Come funziona in M4, passo 4 (18/12/2026):**
  - **dove sta:** sul desktop e sul tablet accanto al giorno; sul telefono nella scheda **Mappa** della barra in basso (Giorni | Mappa), con i giorni in alto. Nessun pulsante mappa dentro il giorno (decisione dell'utente). Il dettaglio di una tappa o di una tratta si apre sopra la mappa, a sinistra, e l'inquadratura si sposta perché le tappe non restino coperte. Cambiando layout la mappa resta la stessa; sul telefono nasce alla prima apertura della scheda e poi resta viva. La lista compare per prima, la mappa dal fotogramma dopo (T2);
  - **il giorno:** tappe numerate nell'ordine della lista. Una tappa senza posizione lascia libero il suo numero e la mappa lo scrive ("1 tappa senza posizione"). I percorsi salvati sono color lampone, anche quelli "Da ricalcolare" per le sole preferenze. Una tratta senza un percorso da disegnare (mezzi pubblici, percorso da calcolare, percorso di altri luoghi o di un altro mezzo) è una linea grigia tratteggiata in linea d'aria, con la legenda "Tratteggio: in linea d'aria, non la strada" (T4);
  - **il viaggio:** il pulsante "Giorno | Viaggio" mostra tutti i giorni. Il giorno aperto resta numerato e color lampone, gli altri sono grigi, con segnaposti piccoli; toccando una tappa di un altro giorno si apre quel giorno. La mappa del viaggio non calcola nulla (decisione del 05/12/2026) e si inquadra quando tutti i giorni sono letti;
  - **segnaposti:** area toccabile di almeno 48 dp, anche nella vista del viaggio. Se due aree si sovrappongono allo zoom attuale, i segnaposti si uniscono ("1, 2"; oltre tre "1, 2, 3 +2"; per gli altri giorni il numero di tappe) e al tocco si sceglie la tappa ("Quale tappa?": foglio dal basso sul telefono, menu sul desktop). Avvicinandosi si separano; le tappe nello stesso punto restano sempre unite;
  - **la mappa segue la lista:** aprendo una tappa o una tratta la mappa la inquadra e la evidenzia; un segnaposto apre la sua tappa, come la riga. Cambiando giorno o vista si inquadra tutto quello che si vede. L'inquadratura tiene i segnaposti lontani dai comandi, misurati sullo schermo, anche con il testo ingrandito;
  - **nomi sulla mappa (31/12/2026):** nella lingua dell'app (14.4). Fino a zoom 11 quelli dei luoghi passano davanti alle altre scritte, dal più importante al meno importante: prima mancavano città come Prato ed Empoli, coperte da frazioni e fiumi. Da zoom 12 l'ordine è quello dello stile, per non togliere nomi di strade. **Limite noto:** alcune città grandi, come Firenze, Bologna, Torino e Napoli, possono mancare ancora;
  - **viaggio senza tappe sulla mappa (27/12/2026):** finché nessun giorno del viaggio ha una tappa con una posizione, la mappa si apre sulla prima destinazione che ne ha una (F1.1). Una zona si inquadra tutta, dal centro fino a `extentKm` in ogni direzione, con almeno 16 px per lato e a destra di un dettaglio aperto (31/12/2026: lì non ci sono segnaposti da tenere lontani dai comandi); un punto si vede a zoom 12. Lo stesso fa "Inquadra il giorno". **Al centro c'è un segnaposto con il nome (31/12/2026),** sul fondo dell'interfaccia e con l'icona color accento, per distinguerlo dalle tappe. Non si tocca, e i tocchi passano alla mappa. Con più destinazioni si segna solo la prima che ha una posizione, la stessa che la mappa inquadra. Lo screen reader dice "Destinazione: Lucca". Sparisce con la prima tappa che ha una posizione. Una destinazione aggiunta o cambiata dopo sposta la mappa solo se l'utente non l'ha già mossa: contano trascinamento, pizzico, rotella, frecce, "+" e "−" e gli avvicinamenti chiesti dai livelli. "Inquadra il giorno" azzera il conto. Dalla prima tappa con una posizione le destinazioni non contano più, anche nei giorni vuoti. Senza una destinazione con una posizione si vede il mondo;
  - **comandi:** "Ingrandisci", "Riduci" e "Inquadra il giorno" (o "Inquadra il viaggio"), per chi non trascina e non pizzica (WCAG 2.2, criterio 2.5.7); sul desktop anche le frecce e i tasti +/−. La mappa non ruota. Con "riduci animazioni" gli spostamenti sono immediati;
  - **offline ed errori:** "Offline: si vedono solo le zone già viste". Se lo stile non è mai stato scaricato, "Mappa non disponibile offline: aprila una volta con la connessione"; se il servizio non risponde, "Mappa non disponibile: il servizio non risponde". In entrambi i casi c'è "Riprova" e nessun nuovo tentativo parte da solo (5.4). La scritta "Offline", invece, se ne va da sola: vedi le regole del 29/12/2026 più sotto. Attribuzione "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" sempre visibile (5.6). Come la mappa usa OpenFreeMap: 4.6;
  - **screen reader:** "Mappa del giorno 3, 5 tappe", "Tappa 2: Duomo", "2 tappe qui: …".
- **Come funzionano i livelli in M4, passo 6 (concluso il 23/12/2026, PR n. 39):**
  - **pulsante "Livelli",** accanto a "Giorno | Viaggio", con il numero di quelli accesi. Apre un menu con sei caselle, che resta aperto mentre si sceglie. In fondo dice: "Luoghi di OpenStreetMap. Mancano quasi tutti gli appartamenti e alcuni siti archeologici. I dati possono avere circa un mese." I livelli sono spenti a ogni apertura del viaggio e restano accesi cambiando giorno, vista o scheda;
  - **quando si leggono i luoghi:** solo con un livello acceso, da zoom 14 in su e per le tile visibili (al massimo 100, circa 17 × 17 km). La lettura parte 300 ms dopo la fine dello spostamento, mai durante. Una tile si legge una volta per tutti e sei i livelli, fuori dal thread dell'interfaccia: accendere un altro livello non rilegge nulla. Nessuna richiesta in più: vale la tile che la mappa ha già salvato o sta scaricando (4.6);
  - **messaggi sotto il pulsante:** "Ingrandisci per vedere i luoghi" sotto zoom 14 o con un'area troppo grande (al tocco la mappa si avvicina quanto serve); "Cerco i luoghi…" dopo mezzo secondo; "Nessun luogo in quest'area"; "Alcuni luoghi non sono stati caricati", con "Riprova". Offline basta l'etichetta della mappa. **Con il menu aperto (29/12/2026)** il messaggio si legge solo nel menu, sotto le caselle: sulla mappa il menu lo copriva. Le caselle non si spostano quando compare, se sotto il menu c'è posto. Lì c'è anche offline, e "Ingrandisci per vedere i luoghi" e "Riprova" funzionano senza chiudere il menu;
  - **segnaposti:** sotto quelli delle tappe, con l'icona del tipo e un'area toccabile di almeno 48 dp. Un luogo che è già una tappa sulla mappa non si ripete. I luoghi vicini si uniscono in un segnaposto con il loro numero: fino a 8 si sceglie da un elenco ("Quale luogo?"), oltre la mappa si avvicina. Se avvicinarsi non li separa (stesso punto o zoom massimo) c'è l'elenco, con scorrimento, anche oltre 8. I livelli non cambiano mai l'inquadratura del giorno o del viaggio;
  - **scheda del luogo:** in basso a sinistra sulla mappa, al massimo larga 420 px e alta metà mappa, con scorrimento. Nome (nella lingua dell'app, se c'è) e tipo vero; un luogo senza nome prende quello del tipo, per esempio "Bagno pubblico". La chiudono ×, Esc, un tocco sulla mappa vuota e "indietro" su Android; dalla scheda **Giorni** del telefono "indietro" esce dal viaggio, e la freccia in alto esce sempre con un tocco. Una cosa sola aperta alla volta: aprendo un luogo si chiude il dettaglio di una tappa o di una tratta, e viceversa. Se la scheda copre il segnaposto toccato, la mappa si sposta quanto basta;
  - **orari e contatti:** gli orari si leggono in parole (F1.3, 02/01/2027). Una richiesta a Nominatim solo per il luogo aperto, mezzo secondo dopo l'apertura: passando in fretta da un luogo all'altro, per quelli saltati non parte nulla. La risposta vale 30 giorni (8.5) anche per la tappa, se il luogo si aggiunge al giorno. Se il luogo trovato è a più di 5 km dal segnaposto i dati non si usano, e la scheda dice che non è riuscita a scaricarli: così un cambio nei codici delle tile non dà mai gli orari di un altro luogo. Senza un codice OpenStreetMap la scheda non promette orari;
  - **bagni:** "Accesso non verificato" nell'elenco, nella scheda e per gli screen reader, finché non arriva la risposta e anche dopo se OpenStreetMap non lo dice. Poi "Aperto a tutti" (`access=yes`, `public` o `permissive`), "Riservato ai clienti" (`customers`) o "Non aperto a tutti" (`permit`, `private` o `no`). Il costo: "A pagamento: 1 EUR" quando c'è il prezzo (`charge`), anche senza `fee`; "A pagamento" con `fee=yes` o con un prezzo scritto in `fee`; "Gratuito" solo con `fee=no`. Con `fee=unknown` o `donation` la scheda non dice nulla;
  - **aggiungere una tappa:** "Aggiungi al giorno 2" (il giorno aperto) o "Altro giorno…", che apre l'elenco dei giorni di "Sposta a…". La tappa va in fondo al giorno e la mappa resta ferma, per poterne aggiungere altre. Il messaggio "Hotel Spagna aggiunto al giorno 2", con "Annulla", sparisce dopo 10 secondi perché copre i crediti della mappa; con uno screen reader resta finché non lo si chiude. Se "Annulla" non riesce l'app lo dice, e il pulsante torna (9.5);
  - **scorrimento, misura del 23/12/2026:** sul PC di sviluppo (Windows, build *profile*, finestra da 1280 × 720 px a 60 Hz), trascinando la mappa nel centro di Firenze con le tile già salvate, nessun fotogramma ha chiesto più di 16,7 ms di lavoro, né con i livelli spenti né con tutti e sei accesi. Con 145 segnaposti sullo schermo (zoom 15) il disegno di un fotogramma passa da 1,6 a 3,9 ms (mediana; il più lento 5,8 ms). Sul telefono si prova alla fine di M4 (passo 9);
  - **limite noto:** su uno schermo da 320 × 640 px con il testo al 200%, il segnaposto del luogo aperto può restare coperto dal pulsante "Livelli";
  - **limite noto (27/12/2026):** su un telefono in orizzontale (740 × 360 px) con il testo al 200% i comandi e le scritte coprono quasi tutta la mappa, e pochi segnaposti si possono toccare;
  - **limiti noti (29/12/2026):** su uno schermo basso o in una finestra bassa (nei test a 560 px di altezza su desktop e a 640 px su un telefono) il menu "Livelli" arriva in fondo: quando compare il messaggio sale al massimo della sua altezza, e con lui le caselle. Su un telefono in orizzontale non sta tutto sullo schermo, e per leggere il messaggio può servire scorrerlo;
  - **telefono e sito della scheda** si aprono fuori dall'app con un'icona (F1.12, passo 7);
  - **non ancora:** accesso e costo di un bagno si vedono solo nella scheda sulla mappa, non nel dettaglio di una tappa già aggiunta; i filtri sui bagni arrivano con F2.7.
- **Correzioni dopo le prove a mano di M4 (29/12/2026):**
  - **"Offline" sparisce quando la rete torna,** senza toccare la mappa. Prima restava finché non si guardava una zona nuova. L'app controlla da sola (eccezione alla regola 5.4) dopo 15 secondi, poi 30, poi ogni 60, e subito quando torna in primo piano. Il controllo è uno solo anche con due mappe aperte. Si ferma se la scritta non si vede: app in sottofondo, scheda "Giorni" del telefono, un'altra pagina sopra la mappa. Se la scritta sparisce e torna poco dopo, l'attesa continua da dov'era; riparte da 15 secondi solo dopo 5 minuti di fila senza la scritta;
  - **che cosa chiede il controllo:** una delle tile che mancano; se non ne manca nessuna, il TileJSON (circa 2 KB). Finché manca una tile solo una tile arrivata toglie la scritta, non il TileJSON: con la rete debole può passare lui e non le tile. Una connessione che cade a metà di una risposta conta come rete assente. Quando la scritta sparisce, l'app rilegge i luoghi dei livelli e ricarica la mappa solo se mancava qualche tile; quella arrivata con il controllo non si scarica due volte. Mentre si ricarica la mappa resta vuota per un attimo, circa un decimo di secondo;
  - **la mappa segue la sua dimensione:** se la finestra si allarga o il telefono si ruota, la mappa inquadra di nuovo quello che mostrava (il giorno, il viaggio, la tappa o la tratta aperta), subito e senza animazione. Se nel frattempo l'utente l'ha mossa, resta dov'è; la mossa che fa l'app per scoprire il segnaposto di un luogo non conta. Tornando dalla disposizione del telefono a quella larga con una tappa o una tratta aperta, il suo dettaglio si riapre e la mappa la inquadra. La tastiera sullo schermo non conta. Vale anche in "Modifica percorso" (S07). Quando la scritta "Offline" compare o sparisce l'inquadratura non cambia: sulla mappa del viaggio il suo spazio in alto è riservato anche con la rete per tappe e percorsi, mentre intorno alla destinazione i margini sono sempre di 16 px (31/12/2026); in "Modifica percorso" i margini sono fissi (30/12/2026). Senza rete, inquadrare da più lontano può chiedere zone mai scaricate, che restano vuote con la scritta "Offline" (punto aperto di `DECISIONS.md`);
  - **un clic sulla mappa vuota chiude il dettaglio** di una tappa o di una tratta, su desktop e tablet, come già la scheda di un luogo. Prima salva ciò che si sta scrivendo, come la ×; con un testo non valido chiede. Trascinare la mappa non chiude niente. Sul telefono non cambia nulla: il dettaglio è un foglio dal basso;
  - **con Tab lo screen reader legge** "Livelli", i segnaposti delle tappe e dei luoghi e i punti di passaggio di S07: prima il fuoco ci arrivava, ma la voce taceva.

**Che cosa c'è nelle tile (verifica del 22/12/2026).** Confronto dei codici OpenStreetMap, uno per uno, in 29 tile di quattro zone. Ogni casella dice quanti luoghi si vedono nel livello, su quanti ce ne sono in OpenStreetMap.

| Livello | Firenze | Cortina (montagna) | Vieste (costa) | A1 (Appennino) |
|---|---|---|---|---|
| Bagni | 47 su 47 | 8 su 8 | 16 su 16 | 5 su 5 |
| Distributori | 32 su 32 | 5 su 5 | 5 su 5 | 7 su 7 |
| Colonnine | 54 su 54 | 11 su 11 | 1 su 1 | 6 su 6 |
| Campeggi e aree sosta | 1 su 1 | 3 su 3 | 36 su 36 | 4 su 4 |
| Hotel e B&B | 384 su 384 | 53 su 53 | 21 su 21 | 9 su 9 |
| Attrazioni | 174 su 181 | 21 su 21 | 10 su 12 | 25 su 36 |

- **Che cosa manca (accettato dall'utente il 23/12/2026, e scritto nel menu dei livelli):**
  - i siti archeologici che OpenStreetMap non segna anche come attrazione o museo: 13 su 13 nelle quattro zone. Di 9 aree famose se ne vedono 8 (Pompei, Valle dei Templi, Paestum, Villa Adriana, Ostia Antica, Foro Romano, Selinunte, Su Nuraxi). **Manca Ercolano;**
  - gli appartamenti per vacanze (1 su 24 tra Firenze e l'Alta Badia) e i bivacchi. Gli chalet invece ci sono (9 su 9).
  - È una regola fissa del formato OpenMapTiles, che elenca i tipi di luogo compresi. Un luogo che manca si può cercare per nome (F1.2).
- **Luoghi famosi.** Nelle tile un'attrazione che è anche una chiesa o un municipio risulta solo chiesa o municipio. Il livello "Attrazioni" comprende quindi anche chiese, municipi, biblioteche, teatri, parchi, giardini, cimiteri, stadi, mercati e opere d'arte **con il nome in almeno 10 lingue**. A Firenze la regola recupera 11 luoghi su 16 (tra cui il Duomo) e ne aggiunge 36 che OpenStreetMap non segna come attrazioni (tra cui il Giardino di Boboli). La scheda e lo screen reader dicono il tipo vero, per esempio "Chiesa", mai "Attrazione".

**CA**
- Su desktop la mappa è affiancata alla lista del giorno; su telefono si passa da una all'altra con un tocco.
- Un livello attivo mostra solo i luoghi nell'area visibile, senza rallentare lo scorrimento.

#### F1.8 Biglietti e allegati
**Requisiti**
- Si caricano PDF, immagini e screenshot e si collegano a una tappa, una tratta o una prenotazione.
- Gli allegati sono **sempre salvati sul dispositivo** e quindi disponibili offline.
- Vista "biglietto": schermo intero, luminosità al massimo, zoom sul QR o codice a barre.

**CA**
- Un PDF allegato si apre in modalità aereo.
- Un QR mostrato in vista biglietto è leggibile da un lettore standard.

#### F1.9 Prenotazioni (inserimento manuale)
**Requisiti**
- Tipi: volo, treno, bus, traghetto, hotel/alloggio, museo/attrazione/evento, noleggio auto, ristorante, altro.
- Campi comuni: data e ora (inizio e fine), luogo, codice di prenotazione, costo, valuta, allegati, note. Campi specifici per tipo: per esempio check-in e check-out per gli hotel, posto e terminal per i voli.
- Una prenotazione **compare in automatico** nei giorni giusti: un hotel di 3 notti diventa l'alloggio dei 3 giorni.
- **Dove va ogni tipo di prenotazione:**
  - **volo, treno, bus, traghetto:** una **tratta** con quel mezzo e orari di partenza e arrivo fissi, tra due tappe create in automatico (es. "Aeroporto di Fiumicino" → "Aeroporto di Dublino"). Se il viaggio passa la mezzanotte, la tratta appartiene al giorno di partenza;
  - **hotel o alloggio:** l'**alloggio** dei giorni coperti, con check-in e check-out;
  - **museo, attrazione, evento, ristorante:** una **tappa** a orario fisso;
  - **noleggio auto:** una tappa di ritiro e una di riconsegna a orario fisso; dal giorno del ritiro l'app propone "Da qui: Roadtrip" (FL8).
- Il costo di una prenotazione entra nel budget (F1.10).
- L'import automatico da email e PDF arriva in F2.3.

**CA**
- Un hotel dal 10 al 13 compare come alloggio del 10, 11 e 12, con check-in il 10 e check-out il 13.
- Una prenotazione ha orario fisso nel ricalcolo (F1.3).
- Un volo inserito a mano crea una tratta di tipo aereo con orari fissi, tra due tappe create in automatico per gli aeroporti.

#### F1.10 Budget e spese (personali)
**Requisiti**
- Budget **generale** del viaggio oppure **per giorno**, a scelta.
- Valuta principale del viaggio.
- Registrazione di una spesa: importo, valuta, data, categoria (alloggio, trasporti, cibo, attività, carburante, pedaggi, acquisti, altro), nota, foto dello scontrino facoltativa.
- **Conversione con il cambio del giorno della spesa.** Se si è offline, si usa l'ultimo cambio disponibile, la spesa viene segnata "cambio da aggiornare" e si corregge da sola al ritorno online.
- Riepilogo: speso / previsto / rimanente, per categoria e per giorno.
- In Fase 1 ogni viaggio ha un solo partecipante, l'utente: tutte le spese sono sue. La divisione tra partecipanti e i prestiti arrivano in F2.2, insieme alla collaborazione.
- Se una valuta non è disponibile dal servizio dei cambi, il cambio si inserisce a mano (5.2).

**CA**
- Una spesa di 3.000 JPY del 12 marzo usa il cambio del 12 marzo, non quello di oggi.
- Le prenotazioni con costo compaiono nel budget senza doverle inserire due volte.

#### F1.11 Meteo
**Requisiti**
- Previsioni per ogni giorno del viaggio nel **luogo principale del giorno** (di default l'alloggio della notte, altrimenti la prima tappa; modificabile), quando la data rientra nell'orizzonte di previsione.
- Icona meteo sulla giornata e sulle tappe all'aperto.

**CA**
- Fuori dall'orizzonte di previsione non si mostra nulla, oppure si mostra "Previsione non ancora disponibile". Mai dati inventati.

#### F1.12 Apri nel navigatore
**Requisiti**
- Da una tratta o da un giorno intero: "Apri in…" Apple Maps, Google Maps, OpenStreetMap, Waze o un'altra app installata, con destinazione e, se l'app le accetta, tappe intermedie. **Sygic è fuori per ora** (decisione dell'utente, 23/12/2026; punto aperto in DECISIONS).
- Se l'app di destinazione accetta un numero limitato di tappe intermedie, il percorso viene diviso in più parti e l'utente viene avvisato.
- **Deciso il 05/12/2026:** tra le scelte c'è anche **OpenStreetMap**, anche su desktop. Non c'è un navigatore predefinito: la prima volta sceglie l'utente. Se un'app accetta solo la destinazione (per esempio Waze), l'app lo dice.
- **Pacchetto approvato il 05/12/2026:** `url_launcher` (DECISIONS), aggiunto nel passo 7 di M4. Serve anche ad aprire telefono, sito e link di una tappa e i contatti di un luogo sulla mappa (F1.7).
- **Come funziona in M4, passo 7 (concluso il 23/12/2026, PR n. 44 e 45):**
  - **dove:** "Naviga: Uffizi" nella card "Oggi" (7.4), "Naviga fin qui" nel dettaglio di una tappa (S04), "Apri nel navigatore" nel dettaglio di una tratta (S05) e nel menu "⋯" del giorno;
  - **le app,** in ordine alfabetico, nessuna preselezionata o consigliata, senza loghi. Apple Maps non c'è su Android; "Un'altra app" c'è solo su Android, che mostra quelle installate:

| App | "Naviga" riceve | "Apri nel navigatore" riceve | Tappe intermedie |
|---|---|---|---|
| **Apple Maps** (desktop) | l'arrivo | partenza, tappe, arrivo | 9 in auto, 0 a piedi e in bici |
| **Google Maps** | l'arrivo, e chiede di avviare la guida | partenza, tappe, arrivo | 9; 0 con i mezzi pubblici |
| **OpenStreetMap** (sito) | l'arrivo, con la mappa centrata lì; la partenza la scrive l'utente, sul telefono dal menu ☰ del sito | partenza e arrivo | 0 |
| **Waze** | l'arrivo, e chiede di avviare la guida | solo l'arrivo | 0 |
| **Un'altra app** (Android) | l'arrivo | solo l'arrivo | 0 |

  - **la scelta vale per tipo di mezzo e solo su questo dispositivo:** auto e moto (anche taxi), a piedi, bici, mezzi pubblici (bus, treno, metro, tram, traghetto), mezzo non noto (altro, da scegliere, prima tappa di un itinerario). La prima volta "Naviga" chiede l'app, poi basta un tocco, anche dopo un riavvio; la freccia ▾ accanto la cambia. Si salva solo se l'app si è aperta. "Apri nel navigatore" mostra sempre l'elenco e non cambia la scelta;
  - **un'app che non rispetta il mezzo è spenta,** con il motivo: Waze a piedi, in bici e con i mezzi pubblici; Apple Maps e OpenStreetMap con i mezzi pubblici. Dove l'app mostra l'auto per un altro mezzo (moto, mezzo non noto) c'è scritto "Percorso in auto". In un giorno con più parti sono spente solo quelle che l'app non sa aprire;
  - **il mezzo di "Naviga"** è quello della tratta che porta alla tappa. Per la prima tappa: il veicolo in un roadtrip, "non noto" in un itinerario. Dopo una o più tappe saltate: il mezzo delle loro tratte se è sempre lo stesso, altrimenti "non noto"; se è saltata la prima del giorno conta anche il mezzo per arrivare a lei (in auto fino al parcheggio e poi a piedi: "non noto"). Un "a piedi" solo supposto non vale oltre 3 km, come nella regola 3 qui sotto. Verso la tappa dopo un volo "Naviga" resta attivo, con il mezzo non noto;
  - **tratta:** i punti di passaggio di un percorso modificato a mano (F1.5) passano come tappe intermedie, finché quel percorso vale per la tratta. Un volo o una tappa senza posizione spengono il pulsante, con il motivo;
  - **giorno intero, sei regole:**
    1. restano fuori le tappe saltate e quelle senza posizione; il foglio dice quante sono queste ultime;
    2. se il giorno è oggi, con la regola della card "Oggi" (7.4), restano fuori anche le visitate, e il foglio dice quante. Si decide quando si apre il menu e di nuovo al tocco, perché può passare la mezzanotte (26/12/2026); se non c'è più nessuna tappa da visitare entra il giorno intero;
    3. sopra le tappe escluse, una o più di fila, vale il mezzo delle loro tratte se è sempre lo stesso; altrimenti quel tratto è una parte a sé, con il mezzo non noto. I loro punti di passaggio non contano. "A piedi" solo supposto, perché una tappa esclusa non ha posizione e nessuno ha scelto il mezzo, non vale oltre 3 km in linea d'aria, come per le tratte (F1.4): il mezzo è non noto;
    4. ogni parte comincia dove finisce la precedente;
    5. un volo divide il giorno: nell'elenco è una riga senza link, e la parte dopo comincia dalla tappa di arrivo o, se è esclusa, dalla prima utilizzabile dopo;
    6. con meno di due tappe utilizzabili, o con soli voli, la voce del menu è spenta, con il motivo;
  - **divisione in parti:** quando cambia il tipo di mezzo, quando si supera il massimo dell'app, e per ogni tratta con i mezzi pubblici. Si divide su una tappa; solo una tratta che da sola supera il massimo si divide su un suo punto, chiamato "Punto di passaggio 10". Il foglio elenca le parti, resta aperto e segna quelle già aperte;
  - **che cosa dice il foglio (T4):** sotto ogni app che cosa riceve, in quante parti e quanti punti di passaggio si perdono. Sotto Google Maps, o sotto la parte che le ha, su Android con più di 3 tappe intermedie: senza l'app il browser può mostrarne solo 3 (02/01/2027: è il massimo che dichiara Google, 5.6, ma in una prova ne ha mostrate 4). Sotto l'elenco, solo quando serve: i punti di passaggio possono essere annunciati come arrivi; l'orario di partenza non viene passato (mezzi pubblici). Sempre sotto l'elenco: "L'app scelta calcola il suo percorso: può essere diverso da quello sulla mappa";
  - **OpenStreetMap, dove si scrive la partenza (27/12/2026):** con "Naviga" il foglio dice "Riceve solo la destinazione: la partenza la scrivi tu. Se non vedi il campo, è nel menu ☰ del sito.", perché su uno schermo stretto il sito mette il campo nel menu. Gli screen reader leggono "nel menu del sito";
  - **che cosa c'è nel link:** solo coordinate con 5 decimali e mezzo. Mai il nome di una tappa o del viaggio, mai codici per le statistiche (`utm_*`). "Naviga" non mette mai la partenza;
  - **telefono, sito e link:** un'icona li apre fuori dall'app. Si aprono solo `http`, `https` e `tel`, più `geo` per i navigatori; ogni altro tipo di link è rifiutato con un messaggio, perché può arrivare da un file importato (13). Il telefono si apre con il numero, senza chiamare; un testo che non è di sicuro un numero non ha l'icona (per esempio "055 294883-85", due o più numeri), più numeri separati si scelgono da un elenco. **Su Windows, macOS e Linux (02/01/2027)** l'icona del telefono apre un piccolo menu, con "Copia" e "Chiama" per ogni numero. Se niente si apre, un messaggio offre "Copia". Di un link lunghissimo il messaggio e il suggerimento del pulsante mostrano i primi 100 caratteri, con "…"; "Copia" lo dà intero;
  - **limite:** se un'app non è installata il suo link può aprire il sito, e il sistema risponde che è andata bene. Itinerea non può saperlo e non promette un messaggio: "Scegli un'altra app" compare solo quando l'apertura fallisce davvero. Lo stesso vale per il telefono su Windows: il sistema risponde che il link è stato aperto anche se nessuna app chiama. Per questo sul PC "Copia" sta già nel menu.

**CA**
- Su Android si apre l'app scelta con il percorso. Su desktop si apre la versione web, quando esiste.

#### F1.13 Spazio di sincronizzazione personale e backup
**Requisiti**
- L'app si usa **senza alcun account**.
- Facoltativo: collegare uno spazio di sincronizzazione (OneDrive, Dropbox, WebDAV, cartella locale; Google Drive solo su desktop) per avere i propri viaggi su tutti i propri dispositivi (modalità file, 4.3).
- Backup su Google Drive (solo su desktop), OneDrive, Dropbox, WebDAV o file locale, manuale o automatico (sezione 4.5).

**CA**
- Un viaggio creato offline e senza spazio collegato si sincronizza correttamente quando l'utente collega uno spazio.
- Scollegando lo spazio, i viaggi restano sul dispositivo.
- Un backup ripristinato su un altro dispositivo riproduce il viaggio identico, allegati compresi.
- Un backup fatto mentre c'è la bozza di un percorso (F1.5), ripristinato altrove, non la contiene, e non contiene nessun altro dato di servizio del dispositivo (8.2), come la scelta del navigatore. Lo stesso vale per la sincronizzazione (deciso il 26/12/2026).

#### F1.14 Esporta in PDF
**Requisiti**
- PDF dell'itinerario (giorni, tappe, orari, alloggi, mappe riassuntive) con il link alla pagina del progetto su GitHub, da cui si scarica l'app per tutte le piattaforme. Serve per chi non usa l'app.
- Scelta di cosa includere: per esempio senza costi o senza note.

**CA**
- Il PDF è leggibile su telefono e stampabile in A4.

#### F1.15 Impostazioni di base
- Lingua (italiano/inglese), tema, unità di misura (km/miglia, litri/galloni), valuta predefinita, formato di data e ora, orario di inizio della giornata (default 9:00), durata predefinita delle tappe (default 1 ora), profilo locale (nome), spazi di sincronizzazione e backup, **fornitori dei servizi** (indirizzi dei server alternativi, chiavi personali facoltative come Tankerkönig). Tra gli indirizzi configurabili ci sono **Photon e Nominatim** (vincolo dell'utente del 16/11/2026, 5.6), **Valhalla** (5.6) e **OpenFreeMap** (4.6).

---

### FASE 2 — Gruppo e strada

#### F2.1 Collaborazione
**Requisiti**
- Il proprietario sceglie lo spazio del viaggio: **modalità file** (OneDrive, Dropbox, WebDAV) o **modalità server** (Itinerea Sync Server self-hosted). Vedi 4.3 e 4.4.
- Invito tramite link o codice generato dall'app. Chi lo riceve deve avere l'app e accesso allo stesso spazio (es. un account Dropbox). Google Drive non è tra gli spazi per i gruppi (16.3).
- Ruoli: **Proprietario**, **Editor**, **Visualizzatore**.
- Tempi: in modalità file le modifiche arrivano in pochi secondi o minuti (controllo all'apertura, ogni 30 secondi in primo piano e con "Aggiorna"); in modalità server entro 2 secondi, con presenza e blocco morbido delle note.
- Cronologia delle versioni delle note in entrambe le modalità.
- Cifratura end-to-end facoltativa per viaggio (4.3), consigliata con OneDrive e Dropbox.
- Modifiche offline unite senza conflitti al ritorno online.
- L'interfaccia indica sempre la modalità e l'ultimo aggiornamento ("Aggiornato 20 s fa").

**CA**
- Due editor che modificano offline tappe diverse dello stesso giorno ritrovano entrambe le modifiche dopo la sincronizzazione.
- Un Visualizzatore non può modificare nulla, nemmeno offline: l'interfaccia di modifica è nascosta e lo spazio di sincronizzazione (permessi della cartella o Sync Server) rifiuta le scritture.
- L'Itinerea Sync Server si installa con un solo comando Docker seguendo la documentazione del repository.

#### F2.2 Spese di gruppo
**Requisiti**
- Ogni spesa ha chi ha pagato e come si divide: **in parti uguali, a percentuale, a quote o per importi esatti**, scegliendo per ogni spesa e tra quali partecipanti.
- **Prestiti:** "A ha prestato 50 € a B", fuori dalle spese comuni.
- **Saldo finale:** chi deve quanto a chi, con **pochi pagamenti**: al massimo (numero di persone − 1). Si usa un algoritmo semplice e prevedibile: chi deve di più paga chi deve ricevere di più, finché tutti sono a zero. Cercare sempre il minimo assoluto di pagamenti è troppo costoso da calcolare e non serve.
- **Arrotondamenti:** le divisioni si fanno in centesimi interi. I centesimi che avanzano (es. 10 € in 3 = 3,34 + 3,33 + 3,33) vanno, uno a testa, ai partecipanti in ordine di ID, così il risultato è identico su tutti i dispositivi.
- Si possono segnare i rimborsi come "saldati".

**CA**
- Tre persone, spese miste e un prestito: il saldo ha al massimo 2 pagamenti e la somma dei saldi è zero.
- 10 € divisi in parti uguali tra 3 persone danno 3,34 + 3,33 + 3,33, con lo stesso risultato su tutti i dispositivi.

#### F2.3 Import automatico delle prenotazioni
**Requisiti**
- L'utente **condivide** con l'app un'email, un PDF o uno screenshot (pulsante "Condividi" del sistema, trascinamento su desktop, oppure "Importa file").
- Lettura **interamente sul dispositivo**: dati strutturati (schema.org) presenti in molte email; codice a barre delle carte d'imbarco (standard IATA BCBP) da PDF o screenshot; testo dei PDF con regole per compagnia o hotel, che la community può aggiungere nel repository.
- Nessun file lascia il dispositivo.
- La prenotazione letta va **nel giorno e all'orario giusti**, con il file originale allegato e il costo nel budget.
- Tutto ciò che è stato letto in automatico si mostra come **"Da verificare"** finché l'utente non conferma.
- Tipi: tutti quelli di F1.9.

**CA**
- Una conferma di volo con dati strutturati crea la prenotazione con orari, aeroporti e codice corretti, anche in modalità aereo.
- Lo screenshot di una carta d'imbarco con codice BCBP crea volo, data, posto e codice di prenotazione.
- Un file che non si riesce a leggere apre il modulo manuale con il file già allegato.

#### F2.4 Mezzi pubblici
**Requisiti**
- Per una tratta con mezzo pubblico: elenco di soluzioni (orari, cambi, durata), si sceglie quella da usare.
- La soluzione scelta si salva nel viaggio ed è consultabile offline, con l'avviso: "Orari salvati il [data]: potrebbero essere cambiati".
- Più soluzioni salvabili come alternative (piani B, C…).

**CA**
- Offline, la tratta mostra la soluzione salvata con l'avviso, senza errori.

#### F2.5 Veicolo
**Requisiti**
- **Auto:** scelta di marca, modello e versione dal database, con consumo, alimentazione e autonomia compilati da soli e sempre modificabili. I valori di omologazione sono etichettati come tali.
- **Moto:** inserimento manuale (consumo, serbatoio, autonomia).
- Più veicoli per utente; si sceglie quale usare in ogni segmento Roadtrip.

**CA**
- Un'auto scelta dal database mostra il consumo con l'etichetta "valore dichiarato (WLTP)".

#### F2.6 Carburante, ricarica e soste
**Requisiti**
- Distributori e colonnine sulla mappa e lungo il percorso. Prezzi dove disponibili, con data di aggiornamento.
- **Stima del costo del carburante** per tratta, per giorno e per viaggio, in base a distanza, consumo e prezzi.
- **Pianificazione delle soste**, con opzione a scelta dell'utente:
  - **Automatica:** l'app propone dove fermarsi entro l'autonomia (con un margine di sicurezza regolabile), preferendo i distributori più economici lungo il percorso.
  - **Manuale:** l'utente aggiunge le soste da sé e l'app avvisa se una tratta supera l'autonomia.
- Le soste diventano tappe di tipo "Rifornimento" o "Ricarica".
- **Fonte dei distributori e delle colonnine lungo il percorso:** da scegliere all'inizio di questa funzionalità. Le tile della mappa si leggono solo per l'area che l'utente guarda, e Overpass non si usa (5.6).

**CA**
- Con 300 km di autonomia e una tratta di 450 km, in modalità automatica compare almeno una sosta prima di aver percorso 300 km meno il margine.

#### F2.7 Bagni, campeggi e notti in auto
**Requisiti**
- Livelli mappa: bagni (con a pagamento / accessibile quando il dato c'è), campeggi, aree sosta camper, parcheggi adatti alla notte. Bagni, campeggi e aree sosta ci sono da M4 (F1.7); accesso e costo di un bagno si vedono aprendolo. Per filtrare i bagni e per i parcheggi serve un'altra fonte, da scegliere allora: le tile non hanno quei dati, e Overpass non si usa (5.6).
- Alloggio della notte di tipo **campeggio**, **area sosta** o **notte in auto**.
- Quando si sceglie una notte in auto o in campeggio libero: **"Verifica le regole sul campeggio libero in [paese] prima di partire"**. L'app non dà giudizi sulla legalità.

**CA**
- L'avviso compare una volta per paese per viaggio, non a ogni notte.

#### F2.8 Mappe e luoghi offline
**Requisiti**
- Download di pacchetti mappa e luoghi per regione o paese, con dimensione indicata prima del download. I pacchetti si creano **sul dispositivo** estraendo la zona da archivi pubblici (4.6), senza server del progetto.
- I luoghi dei livelli sono già dentro le tile della mappa (F1.7): arrivano con la mappa della regione, senza un pacchetto a parte. **Da confermare all'inizio della Fase 2.**
- L'app suggerisce i pacchetti necessari per il viaggio ("Scarica le mappe per questo viaggio").
- Gestione dello spazio: elenco pacchetti, eliminazione, aggiornamento.

**CA**
- In modalità aereo, con il pacchetto scaricato, la mappa, i livelli (bagni, distributori…) e la ricerca dei luoghi del pacchetto funzionano.

#### F2.9 Notifiche configurabili
**Requisiti**
- Tipi, valori di default e limiti: sezione 10.
- Per ogni tipo l'utente sceglie se riceverlo, quanto prima e in quali fasce orarie (es. silenzio dalle 22 alle 8).
- **Limite massimo di notifiche al giorno**, impostabile. Default prudente: poche notifiche, nessun tono insistente.

**CA**
- Disattivando un tipo, quel tipo non arriva più su nessun dispositivo dell'utente (le impostazioni si sincronizzano tramite lo spazio personale, se collegato).
- Tutte le notifiche sono **locali**. Quelle sulle modifiche dei compagni arrivano quando l'app si sincronizza; su mobile, in background, possono arrivare in ritardo per i limiti del sistema operativo.

---

### FASE 3 — Consigli e costi

#### F3.1 Assistente di pianificazione
**Requisiti**
- **Facoltativo:** si avvia con "Aiutami a organizzare".
- **Domande:**
  - quanto approfondire o quanto vedere;
  - ritmo (rilassato / intenso);
  - interessi (arte, natura, cibo, storia, vita notturna…);
  - budget;
  - limiti di mobilità o di cammino;
  - con chi si viaggia;
  - orario di inizio e fine giornata;
  - luoghi famosi o meno turistici.
- **Scelta di struttura** (come nell'esempio Roma–Firenze): approfondire una città, approfondire l'altra, tappe a metà strada, oppure vedere subito i luoghi obbligati e poi altre zone.
- **Proposta:** l'assistente distribuisce giorni e luoghi; l'utente accetta tutto, una parte, o rifiuta.
- **Riempire i buchi:** se tra due tappe c'è tempo libero, propone luoghi raggiungibili e visitabili in quel tempo, che siano aperti a quell'ora.
- **Basato su dati e algoritmi**, non su AI generativa, e calcolato **interamente sul dispositivo**. Fonti dei punteggi:
  - **dati pubblici:** popolarità da Wikidata/Wikipedia, categorie e orari da OSM, luoghi consigliati e itinerari delle guide di **Wikivoyage** (CC BY-SA) per città e regioni;
  - **viaggi passati dell'utente:** valutazioni personali, tipi di luoghi visitati più spesso, ritmo reale (quanto tempo è rimasto davvero nei luoghi rispetto al previsto, ricavato dagli orari di visita);
  - **itinerari importati:** i luoghi presenti negli itinerari che l'utente ha ricevuto e importato (F4.3) ricevono un punteggio più alto;
  - distanza e tempi di percorrenza, orari di apertura, interessi dichiarati.
- **Nessun apprendimento globale:** senza server non si raccolgono i viaggi degli altri utenti (decisione presa). L'assistente migliora per ogni utente man mano che viaggia.

**CA**
- Con 2 ore libere tra due tappe, nessun consiglio richiede più di 2 ore tra andata, visita e arrivo alla tappa successiva.
- Nessun consiglio riguarda un luogo chiuso nell'orario proposto, quando gli orari sono noti.

#### F3.2 Hotel
**Requisiti**
- Hotel e alloggi sulla mappa vicino alle tappe della notte.
- "Cerca su Booking": apre Booking con destinazione, date e numero di persone già compilati, tramite un link semplice (nessuna affiliazione).
- Dopo la prenotazione, la conferma entra con l'import (F2.3) e diventa l'alloggio dei giorni giusti, con il costo nel budget.

**CA**
- Il link apre Booking con le date del viaggio già impostate.

#### F3.3 Pedaggi
**Requisiti**
- **Stima** del pedaggio per tratta, dalle tratte a pedaggio di OSM e dalle tabelle tariffe per paese. Le vignette (es. Austria, Svizzera) si segnalano a parte, con il costo.
- Le tabelle tariffe sono **file nel repository**, mantenuti dalla community tramite GitHub e distribuiti come pacchetto dati (4.6). Ogni tariffa ha la data dell'ultimo aggiornamento.
- **Pedaggio pagato:** dopo una tratta a pedaggio, l'utente può inserire quanto ha pagato. Il valore resta salvato sul suo dispositivo, viene riusato nei viaggi futuri ed è visibile ai compagni del viaggio.
- **"Segnala tariffa":** se l'importo pagato è diverso dalla tabella, l'app prepara una segnalazione già compilata (tratta, classe del veicolo, importo, data) da inviare come issue su GitHub. L'invio è sempre manuale.
- Etichette chiare: "Stima (tabella del [data])" oppure "Pagato da te il [data]".

**CA**
- Una tratta già pagata in un viaggio precedente mostra l'importo pagato al posto della stima.
- La segnalazione si apre precompilata nel browser e non parte mai da sola.

#### F3.4 Percorso panoramico
**Requisiti**
- Profilo "Panoramico" con preferenza **mare / lago / montagna / indifferente**. Il percorso privilegia strade vicine a coste o laghi, o in quota, se esistono nella zona.
- Il calcolo avviene **sul dispositivo** (5.2): l'app richiede più percorsi alternativi e li ordina per vicinanza a coste o laghi, quota e tortuosità. Con lo stesso metodo arriva "Con curve" in auto: in moto c'è da M4 con l'opzione `use_curvature` di Valhalla (F1.5, decisione del 17/12/2026), e fino ad allora il dettaglio di una tratta in auto dice "Con curve: per ora solo in moto".
- Coste e laghi: da provare con lo strato `water` delle tile di OpenFreeMap. Overpass non si usa (5.6).
- Etichetta: "Percorso panoramico calcolato automaticamente".

**CA**
- Tra due località costiere, con preferenza "mare", il percorso passa vicino alla costa più di quello "più veloce", se esiste una strada costiera.

---

### FASE 4 — Gioco e condivisione

#### F4.1 Badge
**Requisiti**
- Badge per **città**, **regione** e **nazione**, ciascuno con livelli da 1 a 10.
- Ogni badge ha una lista di luoghi generata da Wikidata (rivista a mano per le città principali). I badge di regione e nazione includono anche monumenti importanti dei paesi più piccoli, non solo delle città famose.
- Una visita conta solo se **verificata dal GPS sul posto** (visita verificata).
- Il livello sale con il numero di luoghi della lista visitati. Il livello 10 corrisponde a "tutta la lista".

**CA**
- Segnare una tappa come "visitata" senza GPS sul posto **non** fa salire il badge.
- Una visita conta per tutti i badge che includono quel luogo (città, regione, nazione).

#### F4.2 Punti viaggio, shop e profilo
**Requisiti**
- Punti guadagnati **solo viaggiando** (visite verificate, badge sbloccati). **Non si possono comprare.**
- Shop con **solo oggetti estetici**: sfondi e cornici del profilo, temi, icone, stili della mappa.
- Profilo **locale** con badge, statistiche e storia di viaggio.
- **Scheda profilo condivisibile:** un'immagine o un file da mandare a chi si vuole. L'utente sceglie quali elementi includere. Nessun profilo pubblico online.
- Badge, punti e oggetti si sincronizzano tra i propri dispositivi tramite lo spazio personale, se collegato.

**CA**
- Nessun oggetto dello shop sblocca funzionalità.
- Nessun punto si può ottenere con denaro.

#### F4.3 Itinerari condivisi
**Requisiti**
- "Condividi itinerario": esporta una copia anonimizzata come file `.itinerea`, da mandare a chi si vuole o pubblicare dove si vuole.
- "Importa itinerario": apre un file `.itinerea` e permette di **copiarlo** in un nuovo viaggio, tutto o in parte.
- **Anonimizzazione:** niente nomi, note personali, prenotazioni, allegati, spese individuali o date esatte.
- **Decisione presa:** solo condivisione come file, nessun catalogo pubblico.
- Gli itinerari importati migliorano i consigli **solo per chi li importa** (F3.1).

**CA**
- Un itinerario condiviso non contiene alcun dato dell'elenco "anonimizzazione".

#### F4.4 Valutazioni dei luoghi
- Valutazione personale dei luoghi visitati, salvata in locale. L'assistente (F3.1) la usa per i viaggi futuri dell'utente. Le valutazioni si possono includere negli itinerari condivisi.

#### F4.5 Altre lingue europee
- Traduzione dell'app nelle principali lingue europee, in ordine di priorità da definire (sezione 14).

---

## 7. Schermate e flussi utente

### 7.1 Principi di interfaccia

1. **La schermata del Giorno è il centro dell'app.** Quasi tutto parte da lì e ci torna.
2. **Azioni rapide sempre a portata:** su ogni Giorno un pulsante "+" con 3 scelte immediate: Tappa, Spesa, Prenotazione.
3. **Dettagli in pannelli, non in pagine nuove:** toccando una tappa o una tratta si apre un pannello dal basso (mobile) o laterale (desktop). Si chiude con un gesto senza perdere il punto in cui si era.
4. **Niente login:** l'app si usa subito e non esistono account Itinerea. Lo spazio di sincronizzazione si propone solo quando serve (collaborazione, sync tra dispositivi).
5. **Riferimento visivo:** **Wanderlog** è l'unico punto di partenza per l'estetica (lista + mappa affiancate). Va reso più snello e veloce: meno livelli di menu, niente schermate intermedie inutili.
6. **Libertà di design:** colori, font, icone, componenti, animazioni e organizzazione delle schermate sono **scelti da chi sviluppa** (Claude Code), partendo da Wanderlog. I componenti Material 3 di Flutter sono solo una base tecnica, da personalizzare liberamente. Vincoli: stile moderno e comodo, tema chiaro e scuro, i principi 1.4 e i tocchi della tabella 7.5. Lo stile scelto si documenta in `docs/DESIGN.md`.

> **Nota:** i principi 1–3 qui sopra, la navigazione (7.2), le schermate (7.3) e gli schemi sono una **proposta di partenza**. Si possono unire, dividere o riorganizzare se il risultato è più semplice, purché le funzionalità restino raggiungibili e i flussi principali non richiedano più tocchi. **Vincolanti:** niente login (principio 4), tema chiaro e scuro, numero massimo di tocchi della tabella 7.5.

### 7.2 Struttura della navigazione

**Livello app:**

| Sezione | Contenuto | Fase |
|---|---|---|
| **Viaggi** (home) | Viaggio in corso in evidenza, prossimi viaggi, viaggi passati | 1 |
| **Esplora** | Importa e condividi itinerari (file `.itinerea`) | 4 |
| **Profilo** | Badge, statistiche, shop | 4 (prima: solo impostazioni) |

Su mobile è una barra in basso. Finché le sezioni Esplora e Profilo non esistono, resta solo la home con l'accesso alle impostazioni.

**Dentro un viaggio** (barra in basso su mobile, schede su desktop):

| Scheda | Contenuto |
|---|---|
| **Giorni** | Elenco dei giorni → vista del Giorno |
| **Mappa** | Tutto il viaggio o il giorno selezionato |
| **Budget** | Riepilogo, spese, saldo (F2) |
| **Prenotazioni** | Tutte le prenotazioni e i biglietti, in ordine di data |
| **Altro** | Partecipanti (F2), veicolo (F2), pacchetti offline (F2), esporta PDF, impostazioni del viaggio |

In M4 la barra del telefono ha solo **Giorni** e **Mappa**; Budget e Prenotazioni arrivano in M5. Sul desktop e sul tablet la mappa sta accanto al giorno e non ha una scheda (F1.7, 18/12/2026).

**Layout per schermo:**

```
TELEFONO (una colonna)          DESKTOP / TABLET (affiancati)
┌──────────────────┐            ┌────────┬────────────────┬──────────────────────┐
│ Giorno 3 · Ven 14│            │ Giorni │ Giorno 3       │                      │
│ ☀ 22°  Firenze   │            │  1     │ 09:00 Uffizi   │        MAPPA         │
├──────────────────┤            │  2     │  │ 🚶 12 min    │   (tappe e percorsi  │
│ 09:00 Uffizi  🎫 │            │ ▶3     │ 12:00 Pranzo   │    del giorno)       │
│  │ 🚶 12 min      │            │  4     │  │ 🚶 8 min     │                      │
│ 12:00 Pranzo     │            │        │ 14:00 Duomo    │                      │
│  │ 🚶 8 min       │            │ Budget │                │                      │
│ 14:00 Duomo  +2⇄ │            │ Pren.  │ [pannello      │                      │
│ ...              │            │ Altro  │  dettaglio]    │                      │
│            [ + ] │            └────────┴────────────────┴──────────────────────┘
├──────────────────┤
│Giorni Mappa € 🎫 …│
└──────────────────┘
🎫 = ha un biglietto/prenotazione   +2⇄ = ha 2 alternative   [ + ] = azioni rapide
```

### 7.3 Elenco delle schermate

| Cod. | Schermata | Scopo e contenuto principale | Fase |
|---|---|---|---|
| S01 | **Home – Viaggi** | Avviso con "Riprendi" se un percorso ha modifiche non salvate (F1.5); card "In viaggio oggi" se un viaggio è in corso (7.4); poi prossimi viaggi e viaggi passati; pulsante "Nuovo viaggio" | 1 |
| S02 | **Nuovo viaggio** | Procedura in 3 passi: 1) Itinerario o Roadtrip; 2) nome, destinazioni (con la ricerca o solo il nome) e date; 3) partenza, ritorno e (facoltativo) volo o treno di andata e ritorno. Alla fine si apre il Giorno 1. | 1 |
| S03 | **Giorno** | Meteo, alloggio della notte (da M5; facoltativo: se manca l'intestazione mostra "Alloggio da decidere" con un tocco per aggiungerlo, senza avvisi), elenco cronologico di tappe e tratte, avvisi (orari, chiusure), pulsante "+" | 1 |
| S04 | **Dettaglio tappa** (pannello) | Info del luogo (orari, contatti, sito), orario e durata, costo, note, allegati, piani A–D, "Segna come visitata", "Naviga fin qui" con la freccia per cambiare app (F1.12) | 1 |
| S05 | **Dettaglio tratta** (pannello) | Mezzo, durata, distanza, profilo di percorso, piani A–D (F1.6), "Modifica percorso", "Apri nel navigatore"; costi carburante e pedaggi (F2/F3); soluzioni dei mezzi pubblici (F2) | 1 |
| S06 | **Mappa** | Tappe e percorsi; selettore giorno; livelli (bagni, distributori, colonnine, campeggi, hotel, attrazioni); tocco su un luogo → scheda con orari e contatti, "Aggiungi al giorno 3" e "Altro giorno…" (F1.7) | 1 |
| S07 | **Modifica percorso** | Percorso sulla mappa con punti di passaggio e maniglie da trascinare, "Passa da qui" e mirino per chi non trascina, preferenze di percorso, "Annulla ultima modifica", "Ripristina il percorso proposto", percorsi degli altri piani in grigio, "Salva" e "Salva come alternativa" (F1.6). Se l'app si chiude prima, le modifiche si riprendono (F1.5) | 1 |
| S08 | **Budget** | Speso / previsto / rimanente, per categoria e per giorno; elenco spese; in F2 il saldo "chi deve a chi" | 1 |
| S09 | **Nuova spesa** (pannello) | Importo con tastierino grande, valuta, categoria, giorno; in F2: chi ha pagato e divisione; foto scontrino | 1 |
| S10 | **Prenotazioni** | Elenco per data; filtro per tipo; prenotazioni "Da verificare" in evidenza (F2) | 1 |
| S11 | **Biglietto** | Vista a schermo intero, luminosità massima, zoom sul codice | 1 |
| S12 | **Nuova prenotazione / Importa** | Modulo per tipo; in F2 l'anteprima dei dati letti dal file, da confermare | 1 / 2 |
| S13 | **Partecipanti** | Spazio del viaggio e modalità (file o server), invito con link o codice, ruoli, ultimo aggiornamento; chi è online (solo modalità server) | 2 |
| S14 | **Veicolo** | Scelta dal database o inserimento manuale, autonomia, margine di sicurezza, pianificazione soste automatica o manuale | 2 |
| S15 | **Mappe offline** | Pacchetti consigliati per il viaggio, dimensione, scarica, aggiorna, elimina | 2 |
| S16 | **Notifiche** | Per tipo: attiva/disattiva, anticipo, fasce di silenzio, massimo al giorno | 2 |
| S17 | **Assistente** | Domande una per schermata, poi proposta con "Accetta tutto / Scegli / Annulla" | 3 |
| S18 | **Profilo** | Badge e livelli, statistiche, storia di viaggio, punti e shop, "Crea scheda condivisibile" | 4 |
| S19 | **Esplora** | Importa un itinerario da file, anteprima, "Copia nel mio viaggio"; elenco degli itinerari importati | 4 |
| S20 | **Impostazioni** | Lingua, tema, unità, valuta, profilo locale, spazi di sincronizzazione, backup, fornitori dei servizi, fonti dei dati | 1 |
| S21 | **Fonti dei dati** | Attribuzioni obbligatorie (sezione 5.5) | 1 |

### 7.4 Modalità "In viaggio"

Quando un viaggio è in corso, la home (S01) apre la card **"Oggi"** in cima (sotto l'avviso delle modifiche a un percorso non salvate, se c'è: F1.5):
- prossima tappa con orario e **"Parti tra X minuti"**;
- pulsante **Naviga** verso la prossima tappa;
- il **biglietto del momento**, per esempio quello del treno di oggi, apribile con un tocco;
- avvisi del giorno (meteo, ritardi rispetto al piano, chiusure).

Così le cose che servono in viaggio sono a **1 tocco** dall'apertura dell'app.

**Deciso il 16/11/2026:** la card "Oggi" entra nel passo 5 di M3. **Fatta il 04/12/2026:** per ogni viaggio in corso, in cima alla home, mostra il giorno di oggi, la prossima tappa con l'orario e "tra X min" (oppure la tappa in corso), la nota "Gli orari non contano gli spostamenti" e gli avvisi del giorno; un tocco apre il giorno di oggi. Biglietto e meteo arrivano con M5 (F1.8, F1.11).

**Quale giorno è "oggi" (M4, 26/12/2026).** Il telefono e i giorni del viaggio possono essere in fusi diversi. Un giorno è oggi se la sua data è quella di adesso **nel suo fuso**. La stessa regola vale per la card, per i gruppi della Home e per "Apri nel navigatore" (F1.12).

| Situazione | Che cosa vale |
|---|---|
| Un solo giorno è oggi | quello |
| Due giorni sono oggi (12 marzo a Honolulu, 13 a Tokyo) | quello con la data del telefono; se nessuno dei due, il primo |
| Nessun giorno è oggi, a viaggio iniziato (12 a Tokyo, 13 a Roma) | il primo non ancora finito: la card scrive la sua data ("Sab 13 mar") al posto di "Oggi" |
| Nessun giorno è iniziato | viaggio prossimo, senza card |
| Tutti i giorni sono finiti | viaggio passato, senza card |

- **"Tra X"** è la differenza tra due istanti, quindi è giusto anche nella notte del cambio dell'ora (9.6). Gli orari del giorno, invece, si sommano ancora come minuti sull'orologio: a cavallo del cambio l'errore resta fino a M5 (DECISIONS, punti aperti).
- **Fuso degli orari:** se non è quello del telefono la card lo dice, come il giorno: "Orari nel fuso Asia/Tokyo" (9.6). Quello del telefono si rilegge a ogni ritorno nell'app, perché può cambiare durante il viaggio.
- **La Home segue l'orologio:** si aggiorna al cambio di minuto finché si vede, e subito quando ci si torna. Gli screen reader non leggono la card da soli.

**"Naviga" nella card (F1.12, 23/12/2026).** Vale la stessa regola del testo della card: la prima tappa "da visitare" la cui fine non è ancora passata.

| Situazione | Che cosa si vede |
|---|---|
| Nessuna tappa in corso | "Naviga" verso la prossima |
| Una tappa in corso e una dopo | "Naviga: Uffizi" e "Naviga: Pranzo", con la riga "Poi: Pranzo alle 12:10" |
| La tappa in corso è già segnata visitata | solo quello verso la prossima |
| La tappa in corso è l'ultima | solo il suo |
| La tappa dopo è saltata | quello verso la prima dopo di lei né saltata né visitata |
| Nessuna tappa rimasta | nessun pulsante |
| Una tappa senza posizione | al posto del suo pulsante, la frase che dice perché |

### 7.5 Flussi principali e numero di tocchi

Il conteggio parte dalla schermata del Giorno (S03), salvo dove indicato. La digitazione non conta come tocco.

| Cod. | Flusso | Passaggi | Tocchi |
|---|---|---|---|
| FL1 | **Aggiungere una tappa** | "+" → "Tappa" → scrivo il nome → tocco il risultato. La tappa entra in fondo al giorno con orari calcolati. | 3 |
| FL2 | **Attivare il piano B** | Tocco "+2⇄" sulla tappa, o "+1" sulla tratta → tocco "Piano B" | 2 |
| FL3 | **Registrare una spesa** | "+" → "Spesa" → importo → "Salva" (categoria e giorno precompilati, modificabili) | 3 |
| FL4 | **Aprire il biglietto in viaggio** | Da Home: tocco il biglietto nella card "Oggi" | 1 |
| FL5 | **Navigare verso la prossima tappa** | Da Home: "Naviga" nella card "Oggi" → app di navigazione. La prima volta per ogni tipo di mezzo l'utente sceglie quale (F1.12) | 1 (2 la prima volta) |
| FL6 | **Importare una prenotazione** (F2) | Dall'email: "Condividi" → Itinerea → "Conferma" | 3 |
| FL7 | **Cambiare percorso a una tratta** | Tocco la tratta → "Modifica percorso" → trascino → "Salva". In auto, in moto e in bici anche: "Percorso" sulla riga → trascino → "Salva" | 3 + trascinamento (2 con "Percorso") |
| FL8 | **Da un giorno in poi: Roadtrip** | Menu del giorno "⋯" → "Da qui: Roadtrip" → scelgo auto o moto (dalla Fase 2: il veicolo salvato, F2.5) | 3 |
| FL9 | **Spostare una tappa in un altro giorno** | Tengo premuto sulla tappa → "Sposta a…" → scelgo il giorno (su desktop: trascino con il mouse la riga sul giorno nella colonna a sinistra, nessun tocco) | 2–3 |
**Verificati con test automatici (M3, 16/11/2026):** FL8 in 3 tocchi e FL9 in 3 tocchi su telefono. **FL2** in 2 tocchi (05/12/2026), per le tratte dal 22/12/2026 (`app/test/features/routes/leg_plans_test.dart`). **FL1 in M3** è "+" → scrivo il nome → tocco il luogo trovato (2 tocchi più la digitazione; una tappa libera: "+" → nome → "Aggiungi solo il nome", sempre 2). Manca il menu a tre scelte del "+", che arriva con spese e prenotazioni (M5); a quel punto FL1 torna ai 3 tocchi previsti. **Chiusura di M3 (05/12/2026):** i conteggi di FL1, FL2, FL8 e FL9 sono verificati insieme da `app/test/acceptance/flows_test.dart`, che segna anche i flussi delle milestone successive. **FL9 su desktop (M4, 18/12/2026):** un trascinamento con il mouse della riga sul giorno nella colonna a sinistra, nessun tocco, verificato da `flows_test.dart`. "Sposta a…" resta anche su desktop, in 3 tocchi. **FL7 (M4, 22/12/2026):** 3 tocchi e un trascinamento dal dettaglio della tratta, 2 tocchi e un trascinamento con "Percorso" sulla riga, verificati da `flows_test.dart`. **FL5 (M4, 23/12/2026):** 2 tocchi la prima volta, poi 1, anche dopo un riavvio dell'app, verificati da `flows_test.dart`. **Su desktop, con i clic del mouse (27/12/2026):** FL5, FL7 e FL9 dal dettaglio della tappa hanno gli stessi conteggi, verificati da `flows_test.dart`.

**Destinazioni in "Nuovo viaggio" (F1.1, 24/12/2026).** La creazione del viaggio non è uno dei flussi FL1–FL9: il suo limite è in F1.1 (4 schermate, 2 minuti) e le schermate restano 3. Tocchi in più dopo quello sul campo, verificati da `flows_test.dart`: **solo nome** 0 (1 per ognuna oltre la prima); **luogo** 1 con Invio o il tasto di ricerca della tastiera, 2 con "Cerca"; **"Cerca il luogo"** su una riga 2.

### 7.6 Prima apertura

1. Lingua impostata dal sistema (modificabile).
2. Una sola schermata di benvenuto con "Crea il tuo primo viaggio". **Nessuna registrazione obbligatoria.**
3. Si arriva a S02 (Nuovo viaggio).
4. Il **nome** da mostrare ai compagni di viaggio si chiede solo la prima volta che serve (invito o collegamento di uno spazio di sincronizzazione), insieme alla scelta dello spazio.

### 7.7 Stati speciali

| Stato | Comportamento |
|---|---|
| **Offline** | Piccola etichetta "Offline" nella barra in alto. Le funzioni che richiedono rete sono grigie, con il motivo spiegato al tocco, mai nascoste senza spiegazione. |
| **Sincronizzazione** | Icona discreta: sincronizzato / in attesa / errore, con "Aggiornato X fa" in modalità file. In caso di errore, tocco → spiegazione e "Riprova". |
| **Dato stimato o vecchio** | Etichetta testuale accanto al dato (T4), es. "Stima", "Orari salvati il 12/03". |
| **Elenchi vuoti** | Messaggio breve + azione principale, es. "Nessuna tappa. Aggiungi la prima". |
| **Errori dei servizi esterni** | Messaggio chiaro senza codici tecnici, con alternativa: es. "Percorso non calcolabile ora. Inserisci la durata a mano o riprova". |

---

## 8. Modello dati

### 8.1 Convenzioni

| Regola | Dettaglio |
|---|---|
| **ID** | UUID v7 generato sul dispositivo per ogni entità |
| **Campi di sync** | Ogni entità sincronizzata ha `createdAt`, `createdBy` (ID partecipante), `deletedAt` (tombstone) e, per ogni campo, l'HLC dell'ultima modifica (tabella separata dei metadati, non nel modello di dominio) |
| **Denaro** | Tipo `Money` = importo intero in **unità minime** (centesimi, yen…) + codice valuta ISO 4217. Mai numeri decimali in virgola mobile. |
| **Date e orari** | Data/ora **locale** + fuso orario IANA del luogo (es. `2026-03-12T09:30` + `Europe/Dublin`). Indispensabile per i voli tra fusi diversi. Gli istanti assoluti (HLC, `visitedAt`) in UTC. |
| **Coordinate** | WGS84, gradi decimali (`lat`, `lon`) |
| **Durate e distanze** | Minuti interi, metri interi |
| **Orari di apertura** | Stringa nel formato `opening_hours` di OpenStreetMap, interpretata da un parser dedicato |
| **Enumerazioni** | Valori in inglese nel codice (es. `train`), tradotti nell'interfaccia |
| **Versione dello schema** | Ogni database e ogni file di sincronizzazione riporta `schemaVersion` (4.9, migrazioni). Per ogni versione si conserva nel repository un'**istantanea dello schema** (`app/drift_schemas/`), e ogni migrazione ha un test che parte dall'istantanea precedente. Il codice generato da drift non è versionato: lo rigenera la build |
| **Formato dell'ID** | UUID v7 secondo RFC 9562: 48 bit di tempo in millisecondi, versione e variante, e il resto **casuale da un generatore sicuro** (`Random.secure()`), mai dal generatore ordinario |
| **Formato dell'HLC** | Stringa `<tempo in ms, 12 cifre esadecimali>:<contatore, 4 cifre esadecimali>:<ID del dispositivo>`. L'ordine alfabetico delle stringhe coincide con l'ordine degli HLC: prima il tempo, poi il contatore, poi il dispositivo. Due HLC non sono mai uguali |
| **Ordine delle liste** | Indice frazionario (`orderKey`): una stringa tra quella dell'elemento precedente e quella del successivo. Due dispositivi offline che inseriscono nello stesso punto ottengono **lo stesso indice**: per questo l'ordine è sempre dato dalla coppia (indice, ID), e a parità di indice decide l'ID. Tutti i dispositivi vedono così lo stesso ordine |
| **Oggetti incorporati** | Un oggetto incorporato in un'entità (`PlaceSnapshot`, `RouteProfile`, `Route`, `Split`, `VehicleSnapshot`, `TransitSolution`, `details` di una prenotazione) conta come **un solo campo**: se due persone ne cambiano parti diverse, vince l'ultima modifica sull'oggetto intero. Chi riscrive un oggetto **conserva i campi che non conosce**, così un'app più vecchia non cancella i dati scritti da una più nuova. Eccezione (17/12/2026): un `Route` ricalcolato sostituisce il vecchio per intero, campi sconosciuti compresi, perché descrivevano un altro percorso |

### 8.2 I tre contenitori di dati

| Contenitore | Contenuto | Dove si sincronizza |
|---|---|---|
| **Dati del viaggio** | Tutto ciò che appartiene a un viaggio (8.3) | Spazio di sincronizzazione del viaggio, condiviso con i partecipanti |
| **Dati personali** | Profilo, veicoli, impostazioni, badge, punti, valutazioni, pedaggi pagati (8.4) | Spazio personale dell'utente (facoltativo), **mai** condiviso con altri |
| **Cache** | Luoghi, mappe, meteo, cambi, pacchetti dati (8.5) | Non si sincronizza: si riscarica quando serve |

**Dove stanno i dati sul dispositivo** (deciso il 14/11/2026):

| Che cosa | Dove | Si può cancellare senza perdere nulla? |
|---|---|---|
| Database dei **dati**: viaggi e dati personali, log delle operazioni | Cartella dei dati dell'app | No |
| **Allegati**: biglietti, codici QR, PDF, foto degli scontrini | Cartella dei dati dell'app, in `attachments/<sha256>` | No |
| Database della **cache**: luoghi, meteo, cambi, prezzi, pacchetti | Cartella della cache dell'app | Sì: si riscarica |

Biglietti, QR e allegati **non stanno mai nella cache**: il sistema operativo può svuotare la cache quando vuole, e un biglietto deve aprirsi anche offline (F1.8).

**Come sono salvati nel database dei dati** (deciso il 14/11/2026):

| Tabella | Contenuto |
|---|---|
| Entità | **Una sola tabella per tutte le entità** di 8.3 e 8.4: tipo, ID, viaggio, entità genitore, i campi come oggetto JSON, l'HLC dell'ultima eliminazione (tombstone) e quello dell'ultimo ripristino: l'entità è eliminata se è stata eliminata dopo l'ultimo ripristino. Indici su tipo e viaggio e su tipo e genitore |
| HLC per campo | Per ogni campo di ogni entità, l'HLC dell'ultima modifica (8.1) |
| Log delle operazioni | Ogni modifica locale e ogni modifica ricevuta, nel formato di 8.6, con lo spazio a cui appartiene (il viaggio, oppure i dati personali) e se è già stata inviata |
| Dati di servizio | Valori che appartengono a questo dispositivo: il suo ID, l'ultimo valore del suo HLC, così l'orologio non torna indietro dopo un riavvio, l'app di navigazione scelta per ogni tipo di mezzo (F1.12) e le bozze dei percorsi non ancora salvati (F1.5). Non si sincronizzano e non entrano né nei backup di Itinerea né nei file `.itinerea`. Le Impostazioni (M6) mostreranno la stessa scelta dell'app |

Una modifica locale scrive entità, HLC dei campi e operazione **in un'unica transazione**: o tutte e tre, o nessuna. I campi che una versione dell'app non conosce restano nell'oggetto JSON e non vengono mai cancellati (9.5). Le tabelle di 8.3–8.5 descrivono quindi i **campi** di ogni entità, non tabelle del database.

### 8.3 Entità del viaggio

**Trip** (Viaggio)
| Campo | Tipo | Note |
|---|---|---|
| `name` | testo | |
| `startDate`, `endDate` | data? | Facoltative: un viaggio può avere solo il numero di giorni (F1.1) |
| `dayCount` | intero | Numero di giorni; i giorni (`Day`) si generano da qui e, se ci sono, dalle date |
| `destinations` | lista di `PlaceSnapshot` | Destinazioni, in ordine (F1.1): scelte con la ricerca o di solo nome. Solo qui un luogo può avere **`extentKm`** (intero facoltativo): quanto si estende dal suo centro al lato più lontano, in km interi. **500 significa "500 o più"**. Manca se OpenStreetMap ha solo un punto, sotto 1 km, o se il riquadro non si legge: allora il luogo vale come un punto. Una tappa non lo ha mai. La soglia oltre la quale è una zona (50 km) sta nel codice, non nei dati. Una voce illeggibile mostra solo il nome; una senza nome non si mostra, ma resta salvata (8.1). È un campo unico: tra due modifiche offline vince l'ultima (punto aperto per M6) |
| `departurePlace`, `returnPlace` | `PlaceSnapshot` | |
| `currency` | ISO 4217 | Valuta principale |
| `budgetMode` | `total` \| `perDay` \| `none` | |
| `budgetTotal` | `Money?` | Se `budgetMode = total` |
| `defaultRouteProfile` | `RouteProfile` | Preferenze delle tratte in auto e in moto, salvo quelle che hanno le proprie (F1.5). Se manca, le predefinite: più veloce, nessun "evita" |
| `syncSpace` | riferimento | Tipo di spazio e percorso; `null` se solo locale |
| `encrypted` | booleano | Cifratura end-to-end (4.3) |
| `ownerParticipantId` | ID | |
| `timezone` | fuso IANA | Fuso predefinito dei giorni del viaggio |
| `timezoneSource` | `device` \| `user` \| `place` | Da dove viene il fuso: dal dispositivo su cui è stato creato il viaggio, scelto a mano, oppure ricavato dal luogo (da M5) |

**Participant** (Partecipante)
| Campo | Tipo | Note |
|---|---|---|
| `profileId` | ID | Profilo locale della persona |
| `displayName` | testo | |
| `role` | `owner` \| `editor` \| `viewer` | In modalità file è un riflesso dei permessi della cartella. In Fase 1 c'è un solo partecipante, l'utente (`owner`). |
| `providerAccount` | testo? | Es. email dell'account del servizio, solo per gestire la condivisione |
| `color` | colore | Per distinguere le persone nell'interfaccia |

**Segment** (Segmento)
| Campo | Tipo | Note |
|---|---|---|
| `type` | `itinerary` \| `roadtrip` | |
| `startDayIndex` | intero | Primo giorno del segmento; il segmento vale fino all'inizio del successivo |
| `vehicleKind` | `car` \| `motorbike`? | Tipo di veicolo, solo per i Roadtrip (Fase 1) |
| `vehicleSnapshot` | `VehicleSnapshot?` | Fase 2: copia dei dati del veicolo usato (i veicoli sono dati personali, 8.4) |
| `routeProfile` | `RouteProfile?` | Non si usa finché non ha un'interfaccia: nessuna impostazione invisibile cambia i percorsi (decisione del 17/12/2026) |
| `stopPlanning` | `auto` \| `manual` | Pianificazione delle soste carburante o ricarica |

**Day** (Giorno)
| Campo | Tipo | Note |
|---|---|---|
| `index` | intero | Posizione nel viaggio (Giorno 1, 2…) |
| `date` | data? | Vuota se il viaggio non ha ancora date |
| `timezone` | fuso IANA | Fuso del giorno; gli orari delle tappe sono in questo fuso. Di default è quello del viaggio, modificabile a mano per ogni giorno |
| `timezoneSource` | `device` \| `user` \| `place` | Origine del fuso, come per il viaggio. Un fuso `device` è solo un'ipotesi e da M5 si può ricalcolare dal luogo principale; un fuso `user` non si tocca mai da solo |
| `mainPlace` | `PlaceSnapshot?` | Luogo principale, usato per meteo e fuso (F1.11). Di default l'alloggio della notte, altrimenti la prima tappa |
| `budget` | `Money?` | Se `budgetMode = perDay` |
| `startTime` | ora? | Orario di inizio della giornata; se vuoto vale quello delle impostazioni (default 9:00; fino a M6 sempre 9:00) |
| `noteId` | ID? | |

**Slot e Stop** (posizione nel giorno e Tappa)

Le alternative (piani A–D) richiedono di separare la **posizione** nel giorno dalla **tappa**:

- `StopSlot`: `dayId`, `orderKey` (indice frazionario), `activePlan` (`A`–`D`).
- `Stop`: `slotId`, `plan` (`A`–`D`) e i campi della tappa.

Una posizione senza alternative ha una sola tappa con `plan = A`.

| Campo di `Stop` | Tipo | Note |
|---|---|---|
| `kind` | `place` \| `free` \| `refuel` \| `charge` \| `rest` | |
| `place` | `PlaceSnapshot?` | Copia dei dati del luogo al momento dell'aggiunta. Solo qui un luogo può avere **`details`** (facoltativo): `fetchedAt` (UTC), `openingHours`, `phone` e `website` dell'ultimo download da OpenStreetMap salvato nella tappa, per sapere la data dei suoi valori e quali sono cambiati (F1.2). Lo scrive solo quel salvataggio; una destinazione non lo ha mai; un altro luogo lo svuota. Un nuovo download riempie i campi vuoti e sostituisce solo i valori ancora uguali a `details`; se OpenStreetMap non ha più un valore, il campo ancora uguale si svuota. Manca se l'app non sa da dove vengono i valori. `place` è un campo unico: tra due modifiche offline vince l'ultima (punto aperto per M6) |
| `name` | testo | |
| `startTime` | ora locale? | Nel fuso del giorno (`Day.timezone`). Salvato solo se `timeFixed = true`; altrimenti vuoto, e l'orario si calcola a ogni visualizzazione (F1.3) |
| `timeFixed` | booleano | `true` se collegato a una prenotazione o fissato a mano |
| `durationMin` | intero | |
| `estimatedCost` | `Money?` | Solo stima, non entra nel budget (F1.6) |
| `links` | lista di URL | |
| `status` | `planned` \| `visited` \| `skipped` | |
| `visitedAt` | istante? | |
| `verifiedVisitId` | ID? | Visita confermata dal GPS (8.4) |
| `bookingId` | ID? | |
| `noteId` | ID? | |

**LegSlot e Leg** (Tratta)

Stesso principio: `LegSlot` (`dayId`, `fromSlotId`, `toSlotId`, `activePlan`) e `Leg` (`legSlotId`, `plan`).
Un `LegSlot` si crea solo quando la sua tratta riceve un dato (mezzo scelto, durata o orario inseriti a mano, percorso calcolato); le altre tratte si ricavano dalle coppie di posizioni vicine. Quando le tappe si riordinano i `LegSlot` **restano**: se la stessa coppia torna vicina nello stesso giorno, nella stessa direzione, si riusa il `LegSlot` esistente con i suoi dati. Se due dispositivi creano offline il `LegSlot` della stessa coppia, vale il primo creato (da rivedere in M6, F1.13). Decisione del 16/12/2026: prima i `LegSlot` non più usati si eliminavano.

| Campo di `Leg` | Tipo | Note |
|---|---|---|
| `mode` | `walk` \| `car` \| `motorbike` \| `bike` \| `bus` \| `train` \| `metro` \| `tram` \| `ferry` \| `plane` \| `taxi` \| `other`, facoltativo | Vuoto: il mezzo predefinito del segmento, che non si salva (F1.4). Una durata inserita a mano lo fissa |
| `routeProfile` | `RouteProfile?` | Preferenze di questa tratta, al posto di quelle del viaggio; vuoto: quelle del viaggio ("Come il viaggio", F1.5) |
| `route` | `Route?` | Solo a piedi, in auto, in moto e in bici (F1.5). Conta negli orari solo se vale per il mezzo e per i luoghi delle due tappe (F1.4) |
| `transitSolution` | `TransitSolution?` | Soluzione dei mezzi salvata, con `savedAt` |
| `durationMin`, `distanceM` | interi | `durationMin` è la durata inserita a mano: quella calcolata sta in `route`. `distanceM` per ora non si usa (17/12/2026) |
| `manual` | booleano | Durata inserita a mano |
| `manualFor` | oggetto? | Per quali tappe è stata inserita la durata a mano: `fromStopId`, `toStopId` e i loro luoghi (identificativo OSM, altrimenti coordinate). Se non corrispondono più alle tappe attive, la durata è "da ricontrollare" (F1.4) |
| `departureTime` | ora locale? | Partenza inserita a mano, nel fuso del giorno; solo per bus, treno, metro, tram, traghetto, aereo e altro. Negli orari non si sposta (F1.3) |
| `fuelCostEstimate`, `tollEstimate` | `Money?` | |
| `bookingId` | ID? | Es. biglietto del treno |

**Route** (Percorso, oggetto incorporato in `Leg`)
| Campo | Tipo | Note |
|---|---|---|
| `fromStopId`, `toStopId` | ID | Le tappe per cui è stato calcolato |
| `fromPlace`, `toPlace` | testo? | I loro luoghi (identificativo OSM, altrimenti coordinate), come in `manualFor`. Conta il luogo, non la tappa: se cambia il luogo di una delle due, o il mezzo, il percorso è "da ricalcolare" e non conta (F1.4, 17/12/2026) |
| `mode` | come `Leg.mode` | Il mezzo per cui è calcolato |
| `geometry` | polilinea codificata | Quella di Valhalla, con precisione 6 |
| `durationMin`, `distanceM` | interi | Durata e distanza calcolate |
| `highwayM`, `tollM`, `ferryM`, `unpavedM` | interi | Metri in autostrada, a pedaggio, in traghetto e su sterrato, sommati dalle manovre di Valhalla (per eccesso) |
| `waypoints` | lista di coordinate | Punti di passaggio messi dall'utente in S07, nell'ordine del percorso; al massimo 10 (F1.5) |
| `provider` | testo | Es. `valhalla-fossgis` |
| `profileUsed` | `RouteProfile` | Le opzioni applicate a quel mezzo: gli "evita" in auto e in moto, "Con curve" solo in moto, nessuna a piedi e in bici (F1.5). Se sono diverse da quelle della tratta, il percorso conta con "Da ricalcolare" |
| `fastestMin` | intero? | Per un percorso con curve trovato, la durata del più veloce ("+1 h 21 min rispetto al più veloce"). Manca se il percorso non è con curve, o se un percorso con curve non è stato trovato: allora è il più veloce, con l'avviso (F1.5) |
| `computedAt` | istante | Oltre 180 giorni, o con una data nel futuro, il calcolo è vecchio: etichetta e "Ricalcola" (F1.5) |
| `editedByUser` | booleano | Se `true` non si ricalcola da solo (F1.5). È `true` solo con almeno un punto di passaggio (22/12/2026) |

**RouteProfile** (Profilo di percorso, oggetto incorporato)
`preference` (`fastest` \| `curvy` \| `scenic`), `scenicType` (`sea` \| `lake` \| `mountain` \| `any`), `avoidHighways`, `avoidTolls`, `avoidUnpaved`, `avoidFerries` (booleani). In M4 si applicano `preference` (`fastest`, o `curvy` in moto), `avoidHighways`, `avoidTolls` e `avoidFerries`; `scenic` arriva con F3.4, `avoidUnpaved` non si applica perché lo sterrato si segnala (decisione del 05/12/2026). Chi riscrive un profilo conserva i campi che non conosce (8.1).

**VehicleSnapshot** (oggetto incorporato in `Segment`, Fase 2): copia dei campi di `Vehicle` (8.4) al momento della scelta, così il viaggio resta corretto anche se l'utente modifica o cancella il veicolo.

**TransitSolution** (oggetto incorporato in `Leg`, Fase 2): elenco dei tratti (mezzo, linea, fermata di partenza e di arrivo, orari), durata totale, fornitore e `savedAt`.

**Booking** (Prenotazione)
| Campo | Tipo | Note |
|---|---|---|
| `type` | `flight` \| `train` \| `bus` \| `ferry` \| `lodging` \| `attraction` \| `carRental` \| `restaurant` \| `other` | |
| `title` | testo | |
| `start`, `end` | data/ora locale + fuso | |
| `fromPlace`, `toPlace` | `PlaceSnapshot?` | Per i trasporti |
| `confirmationCode` | testo? | |
| `provider` | testo? | Es. compagnia aerea |
| `cost` | `Money?` | Entra nel budget |
| `paid` | booleano | |
| `details` | oggetto per tipo | Volo: numero, terminal, posto; hotel: camere, colazione… |
| `source` | `manual` \| `schemaOrg` \| `bcbp` \| `pdfRule` | Come è stata creata |
| `needsReview` | booleano | "Da verificare" (F2.3) |
| `attachmentIds` | lista | |

**Lodging** (Alloggio)
| Campo | Tipo | Note |
|---|---|---|
| `type` | `hotel` \| `camping` \| `camperArea` \| `carNight` \| `other` | |
| `name` | testo | **L'unico campo obbligatorio.** Si aggiunge a mano in pochi tocchi, anche senza prenotazione e offline |
| `place` | `PlaceSnapshot?` | Facoltativo: indirizzo e coordinate |
| `firstDayId`, `nights` | ID, intero | Il giorno della prima notte e il numero di notti consecutive (almeno 1). Un alloggio può coprire più notti. Funziona anche nei viaggi senza date, perché si riferisce ai giorni e non al calendario |
| `checkIn`, `checkOut` | ora locale? | **Facoltativi.** Orari di arrivo e di uscita; le date si ricavano dai giorni coperti |
| `bookingId` | ID? | |
| `cost` | `Money?` | Solo se non c'è una prenotazione con costo |

**Attachment** (Allegato)
`sha256`, `mimeType`, `fileName`, `sizeBytes`, `ownerType` + `ownerId` (tappa, tratta, prenotazione, spesa), `isTicket` (mostra in vista biglietto), `barcode` (dati letti dal codice, se presenti). Il file vive in `attachments/<sha256>`.

**Expense** (Spesa)
| Campo | Tipo | Note |
|---|---|---|
| `date` | data | Determina il cambio usato |
| `dayId` | ID? | |
| `amount` | `Money` | Nella valuta originale |
| `fxRate`, `fxDate` | decimale in stringa, data | Cambio verso la valuta del viaggio |
| `fxPending` | booleano | Cambio provvisorio, offline (F1.10) |
| `amountTripCurrency` | `Money` | Calcolato |
| `category` | `lodging` \| `transport` \| `food` \| `activities` \| `fuel` \| `tolls` \| `shopping` \| `other` | |
| `paidBy` | ID partecipante | |
| `split` | `Split` | |
| `bookingId` | ID? | Se generata da una prenotazione |
| `receiptAttachmentId` | ID? | |

**Split** (Divisione, oggetto incorporato)
`type` (`equal` \| `percent` \| `shares` \| `exact`) e `entries` (lista di `participantId` + valore). La somma va validata: 100% per le percentuali, il totale esatto per gli importi.

**Loan** (Prestito): `from`, `to`, `amount`, `date`, `noteId?`.
**Repayment** (Rimborso saldato): `from`, `to`, `amount`, `date`.
Il **saldo** (`Settlement`) non si salva: si calcola ogni volta da spese, prestiti e rimborsi.

**Note** e **NoteVersion** (Nota e versioni)
`Note`: `text`. `NoteVersion`: `noteId`, `text`, `author`, `hlc`. Si crea una versione a ogni salvataggio, con un massimo configurabile (es. ultime 50). **Da M2 la cronologia si ricava dal log delle operazioni**: ogni testo che la nota ha avuto è in un'operazione, quindi è uguale su tutti i dispositivi senza salvare altro. `NoteVersion` come dato salvato servirà quando le operazioni vecchie verranno sostituite da un'istantanea (Fase 2).

### 8.4 Dati personali

| Entità | Campi principali |
|---|---|
| **Profile** | `displayName`, lingua, tema, unità, valuta predefinita, orario di inizio giornata (default 9:00), durata predefinita delle tappe (default 1 ora) |
| **Vehicle** | `kind` (`car` \| `motorbike`), marca, modello, versione, `fuelType` (`petrol` \| `diesel` \| `lpg` \| `cng` \| `electric` \| `hybrid` \| `plugInHybrid`), consumo (l/100 km o kWh/100 km), serbatoio o batteria, autonomia, `source` (`eea:<id>` \| `manual`), margine di sicurezza (km), classe per i pedaggi |
| **TollRecord** | casello di entrata, casello di uscita, classe del veicolo, importo, data |
| **VerifiedVisit** | ID Wikidata del luogo, istante, coordinate, precisione GPS, `tripId?` |
| **BadgeProgress** | `badgeId` (dal pacchetto dati), luoghi visitati della lista, livello |
| **PointsLedger** | movimenti di punti: importo, motivo (visita, badge, acquisto nello shop), istante. Il saldo si calcola dai movimenti. |
| **OwnedItem** | oggetto estetico posseduto, attivo o no |
| **PlaceRating** | ID del luogo, voto 1–5, nota |
| **NotificationSettings** | per tipo: attivo, anticipo; fasce di silenzio; massimo al giorno (sezione 10) |
| **ProviderSettings** | per servizio: fornitore scelto, URL personalizzato, chiave personale (salvata nel portachiavi sicuro del sistema) |
| **ImportedItinerary** | file `.itinerea` importati, con data |

### 8.5 Cache (non sincronizzata)

**Date nel futuro** (26/12/2026): un dato salvato con una data oltre 5 minuti nel futuro (orologio sbagliato) conta come scaduto. Vale per i dettagli dei luoghi, la ricerca delle destinazioni, lo stile della mappa e il suo TileJSON. Per i file delle tile non ancora: li gestisce il pacchetto della mappa (DECISIONS, punti aperti).

| Entità | Contenuto | Durata |
|---|---|---|
| **PlaceDetails** (dettagli dei luoghi) | Per ID OSM: `opening_hours`, telefono, sito, ID Wikidata, `fetchedAt`; dal 23/12/2026 anche chi può entrare e quanto costa (`access`, `fee`, `charge`, per i bagni dei livelli) e la posizione, per controllare che sia lo stesso luogo (F1.7). Il punteggio di popolarità arriverà con i consigli (Fase 3) | 30 giorni: **non si aggiornano in automatico** (Nominatim scoraggia le richieste periodiche delle app, 5.6). Dopo 30 giorni si mostrano come "potrebbero essere cambiati" (T4) e si riscaricano quando l'utente sceglie di nuovo il luogo o tocca "Aggiorna da OpenStreetMap", mai due volte nello stesso giorno (deciso il 16/11/2026) |
| **Ricerca delle destinazioni** (`destinationPlaces`; fino al 31/12/2026 `destinationSearch`, che non si legge più perché confondeva città e province) | Per lingua dell'app e testo cercato (maiuscole e spazi in più non contano): i luoghi trovati, con il tipo di zona ampia, anche "nessuno". Gli errori non si salvano. Se la cache non si può leggere o scrivere (memoria piena, file rovinato), ciò che si scarica si mostra lo stesso e resta noto finché l'app è aperta: vale anche per i dettagli dei luoghi | 30 giorni, poi si richiede solo se l'utente cerca di nuovo (F1.1, 24/12/2026) |
| **PoiPack** | Luoghi di un'area per i livelli della mappa (bagni, distributori…). **Forse non serve:** i luoghi sono già dentro `MapPack` (F2.8, da confermare all'inizio della Fase 2) | Finché l'utente non la elimina o la aggiorna |
| **MapPack** | Tile vettoriali di una regione, in un archivio locale (PMTiles o MBTiles) | Come sopra |
| **FxRate** | Cambio per data e coppia di valute | Per sempre (i cambi storici non cambiano) |
| **WeatherCache** | Previsione per luogo | Secondo le indicazioni del servizio (intestazioni HTTP) |
| **FuelPrices** | Prezzi per distributore, con data | 24 ore |
| **DataPack** | Veicoli, badge, pedaggi, shop | Fino alla versione successiva |

`PlaceSnapshot` (dentro tappe e prenotazioni) è una **copia** dei dati essenziali del luogo (nome, coordinate, indirizzo, ID OSM e Wikidata, `opening_hours`, **telefono e sito web**: aggiunti il 16/11/2026, decisione dell'utente). Così il viaggio resta completo anche senza cache e per i compagni di viaggio. Un nuovo download dei dettagli non cambia quello che l'utente ha scritto (regola in 8.3, `Stop.place`). Il sito è sempre un indirizzo `http` o `https` senza nome utente. Le **coordinate sono facoltative**: un luogo scritto a mano, come una destinazione o una tappa libera, ha solo il nome.

### 8.6 Formato dei file di sincronizzazione

```
Itinerea/
├── trips/<tripId>/
│   ├── manifest.json              id, schemaVersion, cifratura (sale, parametri), data di creazione
│   ├── ops/<deviceId>/
│   │   └── <seqDa>-<seqA>.jsonl   operazioni, un file per gruppo di modifiche
│   ├── snapshots/
│   │   └── <hlc>.json.zst         istantanea completa compressa
│   └── attachments/<sha256>       allegati
└── personal/<profileId>/          stessa struttura, per i dati personali
```

Con la cifratura attiva, tutti i file tranne `manifest.json` sono cifrati (estensione `.enc`). Anche i nomi dei file non rivelano contenuti: contengono solo ID e impronte.

**Operazione** (una riga di un file `.jsonl`):
```json
{"op":"<uuid>","dev":"<deviceId>","hlc":"<hlc>","v":3,
 "entity":"Stop","id":"<uuid>","set":{"durationMin":90,"status":"visited"}}
```
Tipi di operazione: `create` (tutti i campi), `set` (campi modificati), `restore` (ripristino di un'entità eliminata: annulla solo le eliminazioni più vecchie di sé), `delete` (tombstone). Gli allegati non passano nelle operazioni: le operazioni ne riportano solo l'impronta.

---

## 9. Offline e sincronizzazione

### 9.1 Cosa funziona senza internet

| Funzione | Offline | Note |
|---|---|---|
| Consultare e modificare viaggi, tappe, note | ✅ | |
| Orari automatici e avvisi | ✅ | Con i dati salvati |
| Biglietti e allegati | ✅ | Sempre salvati sul dispositivo |
| Spese, divisioni, saldo | ✅ | Cambio provvisorio, corretto al ritorno online |
| Mappa | ✅ con pacchetto scaricato | Senza pacchetto: solo le zone già viste (cache), con l'etichetta "Offline: si vedono solo le zone già viste", che sparisce da sola quando la rete torna (F1.7, 5.4). Se lo stile non è mai stato scaricato: "Mappa non disponibile offline: aprila una volta con la connessione" (M4, F1.7) |
| Livelli (bagni, distributori, campeggi…) | ✅ con pacchetto scaricato | Senza pacchetto: solo nelle zone già viste da zoom 14. Orari, contatti e accesso solo dei luoghi già aperti (M4, F1.7) |
| Ricerca luoghi | ⚠️ Parziale | Solo tra i luoghi dei pacchetti scaricati. Destinazioni: anche le ricerche già fatte negli ultimi 30 giorni (F1.1). Il solo nome si aggiunge sempre |
| Percorsi già calcolati | ✅ | |
| Nuovi percorsi | ❌ | Si può inserire la durata a mano; il calcolo parte al ritorno online |
| Mezzi pubblici | ⚠️ Solo soluzioni salvate | Con l'avviso "Orari salvati il…" |
| Meteo | ⚠️ Ultima previsione scaricata | Con data |
| Prezzi carburante | ⚠️ Ultimi scaricati | Con data |
| Import prenotazioni | ✅ | Avviene sul dispositivo |
| Visite verificate e badge | ✅ | Il GPS funziona senza rete |
| Apri nel navigatore | Dipende dall'app esterna | Itinerea la apre lo stesso: il link non chiede la rete. Un'app con le mappe scaricate funziona, un sito no |

### 9.2 Cosa si scarica per un viaggio

Alla creazione e quando si avvicina la partenza, l'app propone **"Prepara il viaggio per l'offline"**, con la dimensione totale:
1. pacchetti mappa delle regioni del viaggio;
2. pacchetti luoghi delle stesse aree;
3. tutti gli allegati del viaggio (sempre, già al momento della sincronizzazione);
4. percorsi delle tratte non ancora calcolate;
5. ultime previsioni meteo e prezzi carburante.

Scelte possibili: tutto, solo con Wi-Fi, oppure scelta manuale. In **Impostazioni → Spazio** si vedono i pacchetti scaricati e si possono eliminare.

### 9.3 Ciclo di sincronizzazione (modalità file)

1. **Scrittura locale:** ogni modifica va subito nel database e nel log locale delle operazioni.
2. **Invio:** le operazioni non ancora inviate si raccolgono in un file `.jsonl` (al massimo ogni 5 secondi, oppure subito quando l'app va in background) e si caricano in `ops/<mioDispositivo>/`.
3. **Ricezione:** si elencano le cartelle `ops/` degli altri dispositivi e si scaricano solo i file nuovi, grazie a un indice locale di quelli già letti.
4. **Unione:** le operazioni ricevute si applicano con le regole CRDT (4.3). Il risultato non dipende dall'ordine in cui arrivano.
   Dopo l'unione si fa un **controllo di coerenza** tra campi diversi della stessa entità, che il "vince l'ultimo" per campo non può garantire (9.5, spese). Il controllo è un calcolo, **non scrive nulla**: così dà lo stesso esito su tutti i dispositivi e non genera altre modifiche da sincronizzare.
5. **Allegati:** si scaricano quelli nuovi citati nelle operazioni.
6. **Istantanee:** quando i file di operazioni superano una soglia (es. 500 operazioni), un dispositivo scrive un'istantanea completa. Un dispositivo nuovo parte dall'istantanea più recente e legge solo le operazioni successive. I file di operazioni coperti da un'istantanea si possono cancellare dopo 30 giorni.

**Quando si sincronizza:** all'apertura del viaggio, ogni 30 secondi con l'app in primo piano, con "Aggiorna" e, su Android, periodicamente in background quando il sistema lo permette. Dove il servizio offre un modo per sapere cosa è cambiato senza rileggere tutte le cartelle (Google Drive *changes*, Microsoft Graph *delta*, Dropbox *longpoll*), si usa quello: meno richieste e modifiche che arrivano prima.

### 9.4 Modalità server

Stesso formato delle operazioni (8.6), ma trasportate via WebSocket. Il server conserva operazioni, istantanee e allegati e le inoltra subito agli altri partecipanti collegati. Se la connessione cade, l'app accoda le operazioni e le invia alla riconnessione.

### 9.5 Casi particolari

| Caso | Comportamento |
|---|---|
| Due persone cambiano lo stesso campo | Vince l'HLC più recente. Per le note, l'altra versione resta nella cronologia. |
| Una persona elimina una tappa che un'altra stava modificando | Vince l'eliminazione. Chi modificava vede "Questa tappa è stata eliminata da Marco", con "Ripristina". |
| Qualcuno sceglie "Ripristina" su una tappa eliminata | La tappa torna dov'era, con i campi che aveva e con le modifiche fatte nel frattempo dagli altri. Il ripristino annulla solo le eliminazioni più vecchie di sé: se dopo viene eliminata di nuovo, resta eliminata. Una semplice modifica non riporta mai in vita una tappa eliminata. Se intanto il suo giorno è stato tolto dal viaggio, la tappa va in fondo all'ultimo giorno, e il messaggio lo dice; torna e si sposta insieme, o niente (24/12/2026) |
| Una modifica non si può salvare sul dispositivo, per esempio con il disco pieno (24/12/2026) | L'app lo dice subito, anche se a schermo c'è un "Ripristina" e anche a uno screen reader, e mostra i dati davvero salvati. Poi torna l'ultimo "Ripristina" (o "Annulla") ancora valido, anche quando è lui a non riuscire: si può ritentare. Un foglio che aggiunge qualcosa resta aperto con ciò che l'utente ha scritto o scelto. Un testo resta nel suo campo, segnato come non salvato: si ritenta con "Riprova", con Invio o uscendo di nuovo dal campo. Una pagina che salva tutto insieme ("Modifica date", "Nuovo viaggio", "Modifica percorso") non si chiude con "indietro" mentre salva, e non accetta tocchi né tasti: ciò che si aprisse o cambiasse in quel momento andrebbe perso. Lo stesso vale mentre si esce dal viaggio. Si sblocca sempre quando il salvataggio finisce o dà un errore, anche inatteso. Se durante un salvataggio si cambia giorno o si chiude il viaggio, al ritorno si vede ciò che è stato salvato |
| Si chiude un dettaglio, o si passa ad altro, con un testo non salvato (24/12/2026) | Vale per ogni modo di chiudere, per un'altra tappa, tratta, giorno, luogo o piano, per "Sposta a…", per un nuovo ordine o uno spostamento che separa le due tappe della tratta aperta, e per l'uscita dal viaggio. L'app prova ancora a salvare. Solo se non riesce, o se il testo non è valido, chiede una volta (mai per lo stesso valore scritto in altro modo) "Uscire senza salvare?": "Continua a modificare" tiene il testo, "Esci" lascia il valore salvato e fa ciò che l'utente aveva chiesto. "Elimina", e "Annulla" di un luogo aggiunto dalla mappa, non chiedono mai. Se il dettaglio si chiude da solo, per esempio rimpicciolendo la finestra, un testo che non si può salvare è perso, e un messaggio lo dice; con una tappa eliminata insieme al suo giorno se ne va senza dirlo |
| Il valore salvato di un campo cambia mentre il cursore è nel campo: altro piano, "Ripristina", dati arrivati dalla rete (24/12/2026) | Se l'utente non ha scritto niente, il campo mostra il valore nuovo, così il vecchio non si salva al suo posto. Un testo appena salvato non resta nel campo di un altro piano o di un altro mezzo, nemmeno se quello non ha un valore. Un testo non ancora salvato resta. Se il valore salvato è quello che si sta scrivendo, per esempio "Siena" con uno spazio in fondo, il testo non si tocca: si riordina quando si esce dal campo (26/12/2026) |
| L'app va in sottofondo o si chiude mentre il cursore è in un campo (26/12/2026) | **Il testo si salva da solo.** Vale per i campi delle tappe e per la durata delle tratte. **Coperta da altro** (la tendina delle notifiche, le app recenti): si salva senza toccare testo e cursore; un testo non valido non è ancora un errore, e un link scritto a metà resta nel suo campo. **Su desktop, passando a un'altra finestra,** il cursore lascia il campo, che si salva come quando si esce. Si salva quello che c'è nel campo, anche se è stato svuotato. **In sottofondo** si salva anche il link, e un testo non valido si segna come errore: al ritorno si vede perché non è salvato. **Finestra chiusa sul desktop,** con la × o con Alt+F4: l'app salva e si chiude. Se non riesce, o se il testo non è valido, chiede "Uscire senza salvare?", una volta sola e sopra qualsiasi schermata; se una domanda è già aperta, resta quella. Una pagina o un foglio che stava salvando si chiude lo stesso quando ha finito, e la domanda resta. Se il disco non risponde, si chiude dopo 3 secondi. **Non coperti:** i casi in cui nessuno può rispondere o non c'è il tempo, i campi che non si salvano da soli, come "Nuovo viaggio", e su Windows l'ultimo tasto premuto subito prima di chiudere (DECISIONS, punti aperti) |
| L'app si chiude, in qualunque modo, con modifiche non salvate in "Modifica percorso" (27/12/2026) | **Restano come bozza sul dispositivo, e il viaggio non cambia** (F1.5). La bozza si scrive a ogni modifica, quindi non dipende da come l'app si chiude. Con la × o con Alt+F4 l'app aspetta la scrittura in corso, negli stessi 3 secondi dei campi. Se la bozza non si può scrivere, per esempio con il disco pieno, durante le modifiche non lo dice; alla chiusura chiede "Uscire senza salvare?", una volta sola anche se c'è pure un testo non salvato. "Salva" e la fine della bozza sono una cosa sola: se il salvataggio non riesce, resta anche la bozza. Se sono le modifiche scartate a non potersi togliere, l'app dice che potrebbero ricomparire. Una bozza illeggibile, o di un viaggio che non si legge, si ignora senza toglierla, e la Home parla delle altre |
| Tappe spostate da due persone nello stesso giorno | Gli indici frazionari mantengono un ordine coerente. Se due indici coincidono, decide l'ID. |
| Spesa con divisione non più valida (partecipante rimosso) | La spesa resta, segnata "Da rivedere" nel budget |
| Una persona cambia l'**importo** di una spesa e un'altra ne cambia la **divisione** | Restano entrambe le modifiche (sono campi diversi). Le divisioni in parti uguali, a percentuale o a quote **si adattano** al nuovo importo, perché le parti si calcolano dall'importo. Una divisione a **importi esatti** la cui somma non coincide più con l'importo viene segnata "Da ricontrollare" e non entra nel saldo finché qualcuno non la corregge. Il segno è calcolato, non salvato |
| Un'app più vecchia riscrive un oggetto incorporato che contiene campi nuovi | Conserva i campi che non conosce e li riscrive così come sono (8.1) |
| Due dispositivi offline inseriscono una tappa nello stesso punto | Ottengono lo stesso indice; l'ordine tra le due lo decide l'ID, uguale su tutti i dispositivi (8.1) |
| Orologio di un dispositivo sbagliato | L'HLC corregge le piccole differenze. Se lo scarto supera 24 ore l'app avvisa l'utente. |
| Spazio pieno o permessi revocati | Messaggio chiaro e sync sospesa. I dati locali restano. |
| Partecipante con app più vecchia | Ignora i campi che non conosce senza cancellarli e mostra "Aggiorna Itinerea" (4.9) |
| Cifratura e codice di recupero perso | Il viaggio resta leggibile sui dispositivi che hanno già la chiave. Senza dispositivi e senza codice non si recupera: avviso esplicito all'attivazione. |

### 9.6 Fusi orari

- Ogni orario si salva con il fuso del luogo (8.1) e si mostra **nell'ora locale del luogo**, con l'indicazione del fuso quando è diverso da quello del dispositivo.
- I voli mostrano partenza e arrivo ciascuno nel proprio fuso (es. "10:05 Roma → 12:20 Dublino").
- **Spostamenti tra due fusi nello stesso giorno (M5, deciso il 26/12/2026):** vale per volo, treno e traghetto. L'arrivo è nel fuso della tappa di arrivo. La durata è tempo assoluto, cioè la differenza tra i due istanti in UTC. L'arrivo può quindi avere un'ora, o una data, precedente alla partenza (per esempio Tokyo–Honolulu): non è un errore.
- Le notifiche si calcolano sull'istante assoluto, così arrivano giuste anche cambiando fuso.

---

## 10. Notifiche

### 10.1 Principi

- **Poche e utili**, mai insistenti o colpevolizzanti: niente "Ci manchi!" o promemoria per usare l'app.
- **Tutte locali**, calcolate sul dispositivo (niente push, 4.2).
- **Ogni tipo si può attivare o disattivare**, con anticipo regolabile.
- **Fasce di silenzio:** default 22:00–08:00, modificabili. Le notifiche legate a una partenza imminente (es. volo) possono superare il silenzio solo se l'utente lo consente per quel tipo.
- **Massimo al giorno:** default 6, modificabile. Superato il limite, le notifiche restanti si raggruppano in una sola.

### 10.2 Tipi di notifica

Le notifiche configurabili arrivano con F2.9. In Fase 1 c'è solo l'avviso di nuova versione per chi installa da GitHub.

| Tipo | Esempio | Default | Anticipo default | Fase |
|---|---|---|---|---|
| **Partenza per la prossima tappa** | "Parti tra 15 min per arrivare agli Uffizi alle 14:00" | Attiva, solo durante il viaggio | 15 min prima dell'orario di partenza calcolato | 2 |
| **Prenotazione imminente** | "Treno Roma → Firenze alle 9:12, binario sul biglietto" | Attiva | 60 min | 2 |
| **Volo** | "Volo FR1234 domani alle 6:40. Check-in online?" | Attiva | 24 h e 3 h | 2 |
| **Check-in / check-out alloggio** | "Check-out entro le 11:00" | Attiva | 60 min | 2 |
| **Rischio ritardo** | "Con gli orari attuali arrivi tardi alla visita delle 15:00" | Attiva | Quando si verifica | 2 |
| **Meteo** | "Domani pioggia sulle Scogliere di Moher: hai un piano B" | Attiva solo se la tappa ha un'alternativa | La sera prima, alle 19:00 | 2 |
| **Preparazione offline** | "Partenza tra 3 giorni: scarica mappe e luoghi" | Attiva | 3 giorni | 2 |
| **Modifiche dei compagni** | "Giulia ha modificato il giorno 3" | Disattivata, oppure riepilogo giornaliero | Alla sincronizzazione | 2 |
| **Saldo da regolare** | "Viaggio finito: vedi chi deve a chi" | Attiva | Il giorno dopo la fine | 2 |
| **Badge e punti** | "Badge Roma salito al livello 3" | Attiva | Subito, senza suono | 4 |
| **Aggiornamento disponibile** (solo versione GitHub) | "Itinerea 1.3 disponibile" | Attiva | Una volta per versione | 1 |

### 10.3 Limiti delle piattaforme

- **Android:** notifiche programmate affidabili. Per gli orari esatti serve il permesso di allarmi esatti (Android 12+). Se l'utente lo nega, le notifiche possono arrivare con qualche minuto di ritardo.
- **macOS:** notifiche programmate supportate.
- **Windows** (provato in M1, 16.3): le notifiche programmate sono affidate al sistema e arrivano anche con l'app chiusa e dopo un riavvio; si possono annullare finché non sono state mostrate. Condizione: l'app deve avere una **voce nel menu Start** (la crea l'installazione; una versione portatile deve crearla da sola), altrimenti Windows accetta le notifiche ma non le mostra. Non esistono notifiche ripetute: ogni occorrenza va programmata. Il clic sulla notifica non ha riaperto l'app nella prova: da risolvere prima di usarlo.
- **Linux** (provato in M1, 16.3): il pacchetto **non programma** notifiche. L'app le mostra con un proprio timer, quindi **solo mentre è in esecuzione**, anche ridotta a icona o nell'area di notifica. Nelle impostazioni l'app dice chiaramente cosa è garantito su quel sistema.
- Le notifiche sulle **modifiche dei compagni** dipendono da quando l'app riesce a sincronizzare: su mobile, in background, possono arrivare in ritardo.

---

## 11. Gamification: badge, punti, shop e profilo

### 11.1 Principi

- **Facoltativa:** si può disattivare tutta in Impostazioni. In quel caso badge, punti e shop spariscono dall'interfaccia, ma le visite verificate restano salvate.
- **Mai d'intralcio:** nessuna animazione che blocca, nessun popup durante le azioni rapide (FL1–FL5).
- **Nessuno schema manipolativo:** niente serie di giorni consecutivi da non perdere, niente scadenze artificiali, niente scatole a sorpresa, niente acquisti.
- **Tutto locale:** non esistono classifiche online. Imbrogliare (es. con posizioni GPS simulate) toglierebbe il divertimento solo a chi lo fa, quindi non servono controlli anti-trucco.

### 11.2 Visita verificata

- Si verifica quando l'utente tocca **"Segna come visitata"** sulla tappa: l'app legge la posizione GPS in quel momento.
- **Valida se:** la posizione è dentro l'area del luogo (dal poligono OSM, se esiste) oppure entro **150 m** dal punto del luogo, con una precisione GPS **migliore di 50 m**.
- **Senza GPS valido:** la tappa si segna comunque come visitata, ma non conta per badge e punti. L'app lo dice: "Visita non verificata: serve la posizione sul posto".
- **Rilevamento automatico** (facoltativo, Fase 4+): durante un viaggio in corso l'app può proporre "Sei agli Uffizi: segnare come visitata?". Solo su Android, solo con permesso di posizione esplicito e disattivabile.
- **Privacy:** si salva solo il risultato (luogo, istante, precisione), mai il percorso o la cronologia delle posizioni.
- **Desktop:** i computer di solito non hanno GPS e la posizione è stimata dalla rete, con precisione insufficiente. Le visite si verificano in pratica da Android.

### 11.3 Badge

**Struttura:**

| Livello geografico | Esempi | Lista di luoghi | Dimensione tipica |
|---|---|---|---|
| **Città** | Roma, Firenze, Dublino | Monumenti e luoghi principali della città | 10–50 luoghi |
| **Regione** | Lazio, Toscana, Baviera | Città principali **e** monumenti importanti dei paesi più piccoli | 20–100 |
| **Nazione** | Italia, Germania | Come sopra, a livello nazionale | 50–300 |
| **Speciali** | "Passi alpini", "1.000 km in moto", "10 paesi europei" | Regole proprie (km percorsi, passi, paesi) | — |

**Livelli da 1 a 10:**
- **Livello 1:** 3 luoghi della lista, oppure il 10% se la lista ha più di 30 luoghi.
- **Livelli 2–9:** soglie distribuite in modo uniforme tra il livello 1 e il 100%: con N luoghi in lista e S₁ la soglia del livello 1, la soglia del livello k è `arrotonda_per_eccesso(S₁ + (N − S₁) × (k − 1) / 9)`. Con liste corte più livelli possono avere la stessa soglia: in quel caso si sale di più livelli insieme.
- **Livello 10:** tutti i luoghi della lista ("Hai visto tutta Roma").
- Una visita conta per **tutti** i badge che includono quel luogo (città, regione, nazione).

**Generazione delle liste** (script in `/data-packs`, pubblicate come pacchetto dati):
1. Query su Wikidata dei luoghi dell'area con riconoscimenti come patrimonio UNESCO o monumento nazionale, più i più noti per numero di voci Wikipedia.
2. Ordinamento per importanza, con quote per evitare che la lista di una regione sia fatta solo dal capoluogo.
3. **Revisione manuale** delle città principali; la community può proporre correzioni tramite issue o pull request.
4. **Aggiornamenti delle liste:** il livello già raggiunto non si perde mai. Se una lista si allunga, il livello si ricalcola ma resta almeno quello precedente.

**Aspetto:** ogni badge ha un'icona e un colore per livello (es. bronzo per i livelli 1–3, argento 4–6, oro 7–9, speciale per il 10). Le grafiche si possono disegnare in un secondo momento: all'inizio basta un set generico per livello.

### 11.4 Punti viaggio

Si guadagnano **solo viaggiando** (decisione presa). Valori iniziali, da bilanciare:

| Azione | Punti |
|---|---|
| Visita verificata | 10 |
| Primo luogo verificato in un paese nuovo | 100 |
| Livello di badge raggiunto | 25 × livello (es. livello 4 = 100) |
| Badge al livello 10 | 500 extra |
| Viaggio completato (almeno una visita verificata) | 50 |

Una visita allo stesso luogo dà punti una sola volta.

### 11.5 Shop

- Contiene **solo oggetti estetici**, comprati con i punti:

| Categoria | Esempi | Prezzo indicativo |
|---|---|---|
| Sfondi del profilo | Paesaggi illustrati, mappe stilizzate | 200–500 |
| Cornici del profilo | Per stile o paese | 150–400 |
| Colori dell'app | Colori di accento alternativi (sopra il tema chiaro o scuro) | 300 |
| Stili della mappa | Varianti di colore della mappa base | 500–800 |
| Icone delle tappe | Set di icone alternativi | 200 |
| Stili dei badge | Modo di mostrare i badge nel profilo | 300 |

- Gli oggetti sono definiti in un **pacchetto dati** e le grafiche sono distribuite con l'app o con il pacchetto, con licenza libera (es. CC BY-SA 4.0). Gli artisti possono contribuire tramite il repository.
- Un oggetto comprato resta per sempre e si sincronizza tra i propri dispositivi.

### 11.6 Profilo

- **Contenuto:** nome, sfondo e cornice, badge con livelli, statistiche (paesi, città, km percorsi, viaggi, luoghi verificati), storia dei viaggi su mappa.
- **Solo locale**, nessun profilo pubblico online.
- **Scheda condivisibile:** l'utente sceglie cosa includere e l'app genera un'immagine (PNG) da condividere dove vuole.

---

## 12. Licenza, contributi e sostenibilità

### 12.1 Licenza

- **Codice:** **GPL-3.0-or-later** (decisione presa, 12/11/2026): permette di usare anche versioni future della GPL. Ogni file sorgente ha l'intestazione SPDX `// SPDX-License-Identifier: GPL-3.0-or-later`.
- **Dipendenze:** ammesse solo licenze compatibili con la GPL-3.0 (es. MIT, BSD, Apache-2.0, LGPL, MPL-2.0). Vietati SDK proprietari. Prima di aggiungere una dipendenza si controlla la licenza (CLAUDE.md).
- **Dati:** i pacchetti dati hanno la licenza delle fonti, indicata in un file `LICENSE-DATA.md`. Esempi: ODbL per i dati derivati da OpenStreetMap, CC BY-SA per Wikivoyage, CC0 per Wikidata.
- **Grafiche e icone originali:** CC BY-SA 4.0.

### 12.2 Contributi

- `CONTRIBUTING.md` con le istruzioni per: codice, traduzioni, tabelle dei pedaggi, regole di lettura delle prenotazioni, liste dei badge, grafiche.
- **Modelli di issue:** bug, nuova funzione, tariffa pedaggio (F3.3), prenotazione non riconosciuta (senza dati personali), traduzione.
- **Firma dei contributi:** DCO (`Signed-off-by` nel commit), senza contratti di cessione dei diritti.
- **Codice di condotta:** Contributor Covenant.
- **Traduzioni:** **Hosted Weblate**, gratuito per i progetti liberi, collegato al repository.
- **CI gratuita:** GitHub Actions (gratuito per i repository pubblici) per test e build di tutte le piattaforme.

### 12.3 Sostenibilità

- Unico canale di sostegno economico: **GitHub Sponsors** (4.11).
- Nessuna funzione, priorità o oggetto in cambio di donazioni.
- Roadmap pubblica tramite GitHub Projects.

---

## 13. Privacy e sicurezza

### 13.1 Dati che lasciano il dispositivo

Il progetto non raccoglie nulla. Alcune funzioni però inviano dati a servizi esterni. L'elenco completo sta nella schermata **"Privacy"** e nella privacy policy (obbligatoria per Google Play):

| Servizio | Cosa riceve | Quando |
|---|---|---|
| Mappa (OpenFreeMap o server dell'utente) | Area della mappa visualizzata (IP, tile richieste) | Mappa online |
| Percorsi (Valhalla) | Coordinate di partenza, arrivo e passaggio | Calcolo di un percorso |
| Ricerca luoghi (Photon) | Testo cercato, lingua e, se c'è, il punto di partenza arrotondato a ~1 km: l'ultima tappa con un luogo o il centro della prima destinazione (F1.2) | Mentre si scrive il nome di una tappa (da 3 lettere) |
| Ricerca delle destinazioni (Nominatim) | Testo cercato e lingua | Quando si preme "Cerca", Invio o "Cerca il luogo" nelle destinazioni di un viaggio, mai mentre si scrive |
| Dettagli dei luoghi (Nominatim) | Solo l'ID OSM del luogo scelto e la lingua | Quando si sceglie un luogo trovato, si apre un luogo di un livello della mappa, o si tocca "Aggiorna da OpenStreetMap" |
| Mezzi (Transitous) | Partenza, arrivo, data e ora | Ricerca di una soluzione |
| Meteo (MET Norway) | Coordinate arrotondate | Previsioni |
| Cambi (Frankfurter) | Valute e date | Conversioni |
| Carburante (MIMIT, Tankerkönig) | Area (Tankerkönig); nulla di personale (file MIMIT) | Prezzi |
| Altitudine (Valhalla o Open-Meteo) | Coordinate dei percorsi | Percorso panoramico |
| Wikidata, Wikipedia, Wikivoyage | Luoghi o aree richiesti | Dettagli dei luoghi e consigli |
| Open Charge Map | Area | Colonnine (con chiave personale) |
| App di navigazione (Apple Maps, Google Maps, OpenStreetMap, Waze o quella scelta su Android) | Coordinate con 5 decimali di destinazione, partenza e punti intermedi, e il mezzo. Mai nomi di tappe o viaggi, né codici per le statistiche | Solo quando l'utente tocca "Naviga" o sceglie un'app (F1.12) |
| Sito o link di una tappa o di un luogo | L'indirizzo aperto nel browser | Solo quando l'utente lo tocca |
| Booking.com | Destinazione e date | Solo quando l'utente apre il link |
| GitHub | Richiesta di release e pacchetti dati | Aggiornamenti |
| Spazio di sincronizzazione | Dati del viaggio (cifrati, se attivato) | Sincronizzazione |

**Regole:** coordinate arrotondate dove la precisione non serve (es. meteo a ~1 km); nessun identificativo dell'utente nelle richieste; nessun servizio di statistiche, crash reporting o pubblicità.

**Segnalazione errori:** nessun invio automatico. L'app può creare un file di log **senza dati personali** che l'utente allega a mano a una issue.

### 13.2 Permessi richiesti

| Permesso | Perché | Quando si chiede |
|---|---|---|
| Posizione (solo durante l'uso) | Visite verificate, "Parti tra X minuti", mappa | Al primo utilizzo di una di queste funzioni |
| Posizione in background | Rilevamento automatico delle visite (11.2) | Solo se l'utente attiva quella funzione |
| Notifiche | Sezione 10 | Alla prima notifica utile |
| Allarmi esatti (Android 12+) | Notifiche puntuali | Insieme alle notifiche, spiegando perché |
| File / foto | Allegati, scontrini, import | Tramite il selettore di sistema, senza accesso a tutta la galleria |
| Accesso a Internet (Android `INTERNET`, macOS `network.client`) | Servizi della sezione 5, da M3 la ricerca dei luoghi | All'installazione, senza domande (permesso normale) |

Mai: contatti, microfono, calendario (in questa versione).

### 13.3 Sicurezza

- **Token di accesso** a Drive, OneDrive, Dropbox e Sync Server, chiavi personali e chiavi di cifratura: salvati nel **portachiavi sicuro del sistema** (`flutter_secure_storage`), mai nel database.
- **Backup di Android spento:** il sistema non copia i dati dell'app nell'account Google né su un altro telefono (4.3). Lo controllano un test sui file del progetto e la CI, sull'APK di debug.
- **Permessi OAuth minimi:** solo la cartella dell'app o i file creati dall'app, dove il servizio lo consente. Quali permessi servono per le cartelle condivise si verifica con il prototipo (4.4).
- **Link di invito:** contengono la chiave del viaggio se la cifratura è attiva. L'app avvisa: "Chi ha questo link può leggere il viaggio". Il proprietario può generare un nuovo link e una nuova chiave, rimuovendo un partecipante.
- **File importati** (`.itinerea`, PDF, email, immagini) trattati come non affidabili: limiti di dimensione, nessuna esecuzione di contenuti, protezione dai percorsi malevoli negli archivi, parser robusti agli errori.
- **Download degli aggiornamenti** (versione GitHub): verifica dell'impronta SHA-256 pubblicata con la release. Su Android la firma dell'APK deve coincidere con quella installata.
- **Itinerea Sync Server:** HTTPS obbligatorio (documentazione con un proxy come Caddy), password con hash robusto, limiti di tentativi, guida all'installazione sicura.
- **Blocco app** (facoltativo, Fase 2 o successive): PIN o impronta per aprire l'app, utile su dispositivi condivisi.

### 13.4 GDPR

Il progetto **non tratta dati personali** degli utenti: non ha server e non riceve nulla. La privacy policy lo dice chiaramente ed elenca i servizi esterni (13.1) con i link alle loro informative. Per Google Play va compilata con attenzione la sezione "Sicurezza dei dati", seguendo le definizioni di Google su cosa conta come dato "raccolto" o "condiviso".

---

## 14. Lingue e localizzazione

### 14.1 Lingue

- **Al lancio:** italiano e inglese, complete.
- **Ordine proposto per le successive** (in base alla diffusione in Europa e alla presenza di Wikivoyage): tedesco, francese, spagnolo, portoghese, olandese, polacco. Poi le altre lingue europee, anche grazie ai volontari su Weblate.
- Una lingua si pubblica quando è tradotta almeno al 90%. Le stringhe mancanti appaiono in inglese.

### 14.2 Regole per le stringhe

- Tutti i testi in file ARB, **mai scritti nel codice**.
- Plurali e generi con il formato ICU (es. "1 tappa" / "3 tappe").
- Mai frasi composte unendo pezzi: ogni frase intera è una stringa con segnaposto.
- Ogni stringa ha una descrizione per i traduttori (dove compare, cosa significa).

### 14.3 Formati

- Date, ore, numeri e valute con le regole della lingua (`intl`).
- Unità di misura impostabili a parte (km/miglia, litri/galloni, °C/°F).
- Primo giorno della settimana secondo la lingua.

### 14.4 Lingua dei dati

- Nomi dei luoghi: `name:<lingua>` di OSM ed etichette Wikidata nella lingua dell'utente, poi il nome locale. **Vale anche per i nomi scritti sulla mappa (31/12/2026):** gli stili di OpenFreeMap li chiedono in inglese, e l'app li cambia mentre legge lo stile. Il nome in un altro alfabeto resta accanto a quello in caratteri latini: "Atene" e "Αθήνα". Se OSM non ha il nome nella lingua dell'app, si vede quello locale; per gli altri alfabeti, quello in caratteri latini delle tile, che spesso è inglese. Cambiando lingua la mappa si ridisegna senza riscaricare le tile.
- Descrizioni e guide: Wikivoyage o Wikipedia nella lingua dell'utente, se esiste, altrimenti in inglese con l'indicazione della lingua.

---

## 15. Roadmap e milestone

### 15.1 Metodo

- Sviluppo da solo con Claude Code: le milestone si definiscono per **risultato**, non per data.
- Ogni milestone termina con: criteri di accettazione superati, test automatici verdi in CI, build funzionanti su Android, Windows, macOS e Linux, PRD aggiornato se qualcosa è cambiato.
- **Si procede in ordine.** Le funzioni di una fase successiva non si iniziano prima della fine della fase in corso.
- **Ogni passo di milestone si fa in una chat nuova (decisione presa, 23/12/2026):** quello che serve al passo dopo sta nei documenti, non nella chat.
- **Impalcatura (decisione presa, 12/11/2026):** **dopo M1**, usando i risultati dei prototipi, si prepara la struttura di **tutto il progetto**: milestone M2–M7 della Fase 1 **e** funzioni delle Fasi 2–4. Comprende cartelle, modelli senza logica, interfacce astratte, schermate segnaposto, test segnaposto con i CA e lo scheletro di `/sync-server` e `/data-packs`. **Nessuna logica.** Serve a dare a tutto il progetto una forma coerente fin dall'inizio.
- Le schermate segnaposto delle Fasi 2–4 sono raggiungibili **solo nelle build di debug** e dicono chiaramente "Fase X – non ancora disponibile": non devono mai comparire agli utenti nelle versioni pubblicate.

### 15.2 Milestone della Fase 1 (MVP)

| Milestone | Contenuto | Risultato |
|---|---|---|
| **M0 — Fondamenta** | Repository, licenza, CLAUDE.md, struttura cartelle (4.8), progetto Flutter che parte su 4 piattaforme, CI con test e build, localizzazione it/en, tema chiaro e scuro | Schermata vuota con tema e lingua su tutte le piattaforme. **Completata il 13/11/2026** (PR n. 1): verificata in locale su Android e Windows e in CI su Android, Linux, Windows, macOS e iOS senza firma |
| **M1 — Prototipi di rischio** | Prove isolate dei punti incerti (16.1): mappa vettoriale OpenFreeMap con `vector_map_tiles` su Linux e Windows; download regionale dal PMTiles di OpenFreeMap e lettura offline; percorsi Valhalla con opzioni e alternative; altitudine; sync in modalità file su Google Drive tra 2 dispositivi (con registrazione del client OAuth); notifiche programmate su desktop | Per ogni prova: funziona / funziona con limiti / non funziona, e PRD aggiornato. **Le cinque prove sono state eseguite (13–14/11/2026)**: esiti in 16.3 |
| **M2 — Nucleo dei dati** | Modello dati (8), database drift, log delle operazioni e regole CRDT con test | Test che simulano modifiche concorrenti e offline. **Completata il 14/11/2026** (PR n. 14, 15 e 16): ID, orologio logico, indici frazionari, due database, unione delle modifiche e controllo di coerenza, con test su 2 e 5 dispositivi simulati |
| **M3 — Viaggio, giorni e tappe** | F1.1, F1.2, F1.3, F1.6 (tappe), schermate S01–S04 | Si pianifica un viaggio senza mappa. **Completata il 05/12/2026** (PR n. 17–21 e 24–27): viaggio in tre passi, giorni e tappe con la ricerca dei luoghi, orari di apertura e contatti, orari automatici con avvisi e orari fissi, piani A–D delle tappe, card "Oggi"; provata a mano su Windows e su un telefono Android, anche senza rete. Criteri di accettazione in `DECISIONS.md` (05/12/2026) |
| **M4 — Mappa e percorsi** | F1.4, F1.5, F1.6 (tratte), F1.7, F1.12, S05–S07; F1.1: destinazioni del viaggio scelte con la ricerca dei luoghi (deciso il 16/11/2026) | Si pianifica un roadtrip con percorsi e alternative. **In corso:** conclusi i passi 1–8 di 9, fino alle destinazioni con la ricerca (24/12/2026). Stato di ogni passo in `ROADMAP.md` |
| **M5 — Prenotazioni, biglietti, budget, meteo** | F1.8, F1.9, F1.10, F1.11, alloggio della notte (F1.2), S08–S12 | Un viaggio completo da usare davvero |
| **M6 — Sync personale, backup, PDF, impostazioni** | **Passo 1, obbligatorio prima della beta:** nuovo servizio per la ricerca delle tappe, e modo di cambiare o spegnere un servizio senza aggiornare l'app (R17, R18). Poi F1.13, F1.14, F1.15, S20–S21 | **v0.1 beta** su GitHub Releases |
| **M7 — Rilascio 1.0** | Correzioni dalla beta, accessibilità, prestazioni (T2), privacy policy, schede degli store, test chiuso Google Play (12 tester per 14 giorni), F-Droid e Flathub | **v1.0** |

### 15.3 Fasi successive

Le milestone delle Fasi 2–4 si definiscono alla fine della Fase 1, con lo stesso metodo (risultati e CA), e si aggiungono a `docs/ROADMAP.md`.

| Fase | Versione | Contenuto principale |
|---|---|---|
| 2 — Gruppo e strada | 2.x | Collaborazione e Sync Server, spese di gruppo, cifratura, import prenotazioni, mezzi pubblici, veicolo, carburante e soste, campeggi e bagni, mappe e luoghi offline, notifiche |
| 3 — Consigli e costi | 3.x | Assistente, hotel, pedaggi, percorso panoramico |
| 4 — Gioco e condivisione | 4.x | Badge, punti, shop, profilo, itinerari condivisi, valutazioni, altre lingue |

### 15.4 Strategia di test

| Livello | Cosa si testa | Esempi |
|---|---|---|
| Unità | Logica pura | Regole CRDT, ricalcolo orari (F1.3), saldo con pochi pagamenti e arrotondamenti (F2.2), conversioni di valuta, soglie dei badge, parser `opening_hours` e BCBP |
| Widget | Schermate e componenti | Numero di tocchi dei flussi FL1–FL9, tema chiaro e scuro, testi lunghi in tedesco |
| Integrazione | Flussi completi | Viaggio creato offline e sincronizzato; due dispositivi simulati con modifiche concorrenti |
| Manuale | Prima di ogni rilascio | Lista di controllo per piattaforma, con particolare attenzione a mappa, notifiche, file |

---

## 16. Rischi e domande aperte

### 16.1 Rischi tecnici

| # | Rischio | Impatto | Mitigazione |
|---|---|---|---|
| R1 | Google Drive: l'accesso alle cartelle condivise con il permesso ristretto potrebbe essere scomodo per chi riceve l'invito | Alto (collaborazione) | Prototipo in M1. Piani B: selettore di file di Google per l'invitato, oppure consigliare Dropbox, WebDAV o Sync Server per i gruppi. **Provato in M1 (14/11/2026, 16.3): funziona solo con limiti pesanti.** Su desktop il selettore di Google funziona, ma dà accesso ai soli file scelti: il formato a più file di 8.6 non è utilizzabile, serve un file a identificativo fisso scelto una volta. **Su Android non c'è un login ammesso senza Google Play Services.** **Deciso il 14/11/2026:** Google Drive solo per sincronizzazione personale e backup, solo su desktop; per i gruppi OneDrive, Dropbox, WebDAV, cartella locale o Sync Server |
| R2 | Valhalla di FOSSGIS: condizioni d'uso o limiti incompatibili con l'uso da parte di un'app | Alto (percorsi) | Rileggere le condizioni prima del rilascio, cache aggressiva, fornitore configurabile (4.6), documentare come installare un proprio server. **Condizioni lette il 13/11/2026 (5.6): l'uso da parte di un'app non commerciale è compatibile**, con obblighi precisi: una richiesta al secondo, User-Agent dell'app, `X-Client-Id`, avviso su GitHub Discussions di Valhalla, email di contatto pubblica, attribuzione con link a "fixthemap". Il permesso può essere revocato in qualsiasi momento e dietro al servizio c'è un solo server: il rischio resta alto se l'app diventa popolare (R9) |
| R3 | Download regionale delle tile più complesso del previsto (il pacchetto `pmtiles` legge ma non scrive archivi) | Medio (mappe offline) | Prototipo in M1; salvare le tile in un archivio locale semplice (es. MBTiles/SQLite). Piano B: cache delle tile visitate o import di file preparati. **Provato in M1: funziona con limiti** (16.3). Scrivere un archivio MBTiles locale è semplice (pacchetto `mbtiles`); il limite vero sono le condizioni d'uso (50 MB per download) e la lettura di PMTiles nell'app |
| R4 | Verifica obbligatoria degli sviluppatori Android e futuro di F-Droid | Medio (distribuzione) | Registrare i nomi di pacchetto con l'account Google Play; seguire gli sviluppi di F-Droid |
| R5 | Notifiche programmate limitate su Windows e Linux | Basso | Verifica in M1; comportamento con app aperta o in area di notifica. **Provato in M1 (14/11/2026, 16.3): funziona con limiti.** Windows: programmate affidabili anche ad app chiusa e dopo un riavvio, purché l'app abbia una voce nel menu Start. Linux: solo con l'app in esecuzione |
| R6 | Dati OSM incompleti (orari di apertura, colonnine) | Medio | Etichette di onestà (T4), campi sempre modificabili, invito a contribuire a OSM |
| R7 | Qualità del percorso panoramico calcolato sul dispositivo | Medio | Etichetta "il meglio possibile", modifica manuale sempre disponibile |
| R8 | Estrarre consigli dal testo di Wikivoyage | Medio | Partire dai dati strutturati (Wikidata, OSM) e aggiungere Wikivoyage solo dove la struttura delle pagine lo permette |
| R9 | Servizi pubblici sovraccarichi se l'app diventa popolare | Medio | Regole 5.4, fornitori configurabili, guide al self-hosting. Per Photon vedi R18, per Nominatim R17 |
| R10 | Registrazione delle app OAuth presso Google, Microsoft e Dropbox (verifiche, schermate di consenso) | Medio | Avviare le registrazioni in M1, usare permessi non sensibili. **Google (14/11/2026):** registrato un client di prova di tipo "Desktop app" in stato "Testing" (100 utenti, permessi che scadono dopo 7 giorni). `drive.file` è non sensibile; l'ambito `drive` completo è "restricted" e richiede verifica e valutazione di sicurezza annuale: da evitare. Il client Android è legato a nome del pacchetto e impronta SHA-1 della firma, diversa tra F-Droid, Google Play e GitHub. Dopo la decisione su R1 serve solo il client desktop. Restano da leggere i requisiti per uscire da "Testing" (5.6) |
| R11 | Progetto molto grande per una persona sola | Alto | Ordine rigoroso delle fasi, MVP piccolo, CLAUDE.md che vieta di anticipare le fasi |
| R12 | Google Play: trovare 12 tester per 14 giorni | Basso | Cercarli durante la beta (M6) |
| R13 | Nome "Itinerea" troppo simile a marchi esistenti, in particolare "Itinera" (app di viaggio, marchio registrato negli USA per servizi di viaggio) | Medio | Controllo su TMview (UE e Italia) prima della 1.0; l'app è distribuita in Europa e non negli store Apple |
| R14 | `vector_map_tiles`: ultima versione stabile dell'agosto 2024, sviluppo attuale solo in beta | Medio (mappa) | **Provato in M1: funziona con limiti** (16.3). Si usa la 9.0.0-beta.13 in modalità `raster`, con versione fissata. Resta il rischio di dipendere da una beta mantenuta da una sola persona; piano B: tile raster per la mappa online. **`maplibre` 0.4.1 valutato ed escluso il 06/12/2026** (16.3): si riconsidera all'inizio di F2.8 con tre condizioni (User-Agent impostabile, riserva per i PC senza Vulkan, compilazione dal sorgente provata). **18/12/2026:** su pub.dev `vector_map_tiles` e `vector_tile_renderer` risultano dismessi (*discontinued*). Si resta su 9.0.0-beta.13 e 6.1.0, fissati; se un Flutter futuro li rompe, si copiano nel repository (BSD-3-Clause). Solo `openfreemap_map.dart` e `trip_map.dart` usano i pacchetti della mappa: cambiare libreria tocca solo quei file. Il `VectorTileProvider` scritto per Itinerea (in `openfreemap_map.dart`) implementa un'interfaccia del pacchetto e va ricontrollato a ogni aggiornamento di `vector_map_tiles`. **Dal 23/12/2026** vanno ricontrollati anche i nomi dei file della sua cache (`14_8704_5972_openmaptiles.pbf`): i livelli della mappa (F1.7) li leggono. Se cambiassero, i luoghi arriverebbero lo stesso, ma con una seconda richiesta per tile. **Dal 30/12/2026** va ricontrollato anche come il pacchetto tratta le immagini annullate: nella 9.0.0-beta.13 non le completa mai, e chi le aspetta resta con un quadrato vuoto. Per questo, quando il livello si ricrea (F1.7), quello nuovo aspetta fino a 6 fotogrammi e poi svuota le immagini in sospeso; sotto un'altra pagina aspetta di tornare visibile. **Mapigrade** (MapLibre come sfondo di `flutter_map`): `flutter_mapigrade` e `mapigrade` 1.0.5 (17/12/2026) dichiarano su pub.dev solo Android, iOS, macOS e web, e il README dice "No map on Linux or Windows": oggi non coprono Windows e Linux. Si ricontrolla all'inizio di F2.8; diventa candidato solo se supporta anche Windows e Linux e rispetta le tre condizioni del 06/12/2026. **`flutter_map_vector_tiles`** (BSD-3-Clause, puro Dart), valutato sulla documentazione il 18/12/2026, non provato: dichiara Android, iOS, Linux, macOS, Windows e web; lascia impostare client HTTP, intestazioni (User-Agent) e un fornitore di tile proprio; ha la cache di tile e stile, i glyph dalla 2.11.0 e un fornitore PMTiles. È giovane (prima versione il 07/08/2026, 28 versioni fino al 19/11/2026) e ha un solo manutentore. Si prova all'inizio di F2.8 come la Prova 1: telefono, immagini con gli stili OpenFreeMap online e offline, e cosa mostra offline un intervallo di glyph mai scaricato (decisione del 18/12/2026) |
| R15 | Schemi di tile diversi tra mappa online e offline | Medio | Usare OpenFreeMap sia online sia offline (stesso schema OpenMapTiles e stesso stile). **Verificato in M1** (16.3): con le tile di OpenFreeMap salvate in locale e lo stile `liberty` salvato in locale la mappa offline è identica a quella online. Offline manca solo il rilievo ombreggiato (livello raster visibile sotto lo zoom 7) |
| R16 | Identificativo dell'app Android (`applicationId`) non modificabile dopo la pubblicazione su Google Play e F-Droid | Medio | Deciso: `io.github.notenjoyingthis.itinerea` (12/11/2026). Non va più cambiato. |
| R17 | Nominatim pubblico: il limite di una richiesta al secondo vale per la **somma di tutti gli utenti** dell'app, e il servizio deve potersi cambiare **senza aggiornare l'app** (5.6) | Medio (orari, contatti e ricerca delle destinazioni) | Da M3: una sola richiesta per luogo scelto, cache di 30 giorni, nessuna richiesta automatica. Prima della beta (M6), **senza server centrale e senza identificativi dell'utente** (vincolo dell'utente, 16/11/2026): un modo per cambiare o spegnere il servizio, per esempio un file di configurazione statico nel repository letto al massimo una volta al giorno; la soluzione si propone all'utente quando ci si arriva. Indirizzo configurabile dall'utente (F1.15). Con molti utenti: istanza dell'utente, oppure tag dei luoghi da un'altra fonte (pacchetti dati; Overpass non si usa, 5.6). **Dal passo 6 di M4** parte una richiesta anche per ogni luogo aperto su un livello della mappa (F1.7), **e dal passo 8** una per ogni destinazione cercata (F1.1): le richieste aumentano. Il modo di cambiare servizio è nel **passo 1 di M6**, insieme a R18. Senza Nominatim la ricerca delle tappe funziona lo stesso; mancano orari e contatti, che restano scrivibili a mano, e la ricerca delle destinazioni: resta il solo nome, e nei viaggi nuovi la prima tappa si cerca senza una zona |
| R18 | **Photon pubblico non adatto a un'app distribuita:** dal 07/12/2026 ammette solo progetti con "very occasional searches", e i limiti per applicazione toccano già la ricerca mentre si scrive (5.6) | Alto (ricerca delle tappe) | **Passo 1 di M6, obbligatorio: senza, la beta non esce** (ROADMAP). Nello stesso passo si risolve R17, perché serve lo stesso meccanismo per cambiare servizio. Candidati: Transitous (`/api/v1/geocode`), se accetta la ricerca mentre si scrive (domanda pronta in DECISIONS, la invia l'utente); Nominatim con "Cerca", come per le destinazioni; Photon installato dall'utente. Fino ad allora Photon resta in uso solo nello sviluppo, con i limiti di 5.2. Senza ricerca si aggiungono comunque tappe di solo nome o dalla mappa |

### 16.2 Domande aperte

| # | Domanda | Serve entro |
|---|---|---|
| D1 | ~~Licenza GPL-3.0 "or-later" oppure "only"~~ — **Deciso:** GPL-3.0-or-later (12/11/2026) | — |
| D2 | ~~Approvare lo stile proposto da Claude Code in `docs/DESIGN.md` (partendo da Wanderlog)~~ — **Deciso:** stile approvato il 14/11/2026, con i caratteri Inter e Manrope. Si applica all'app a partire da M3 | — |
| D3 | Conferma dei default delle notifiche (10.2) | Fase 2 |
| D4 | Valori di punti, prezzi dello shop e soglie dei badge (11.3–11.5) | Fase 4 |
| D5 | Ordine delle lingue dopo italiano e inglese (14.1) | Fase 4 |
| D6 | ~~Nome definitivo e identificativo dell'app~~ — **Deciso:** Itinerea, `io.github.notenjoyingthis.itinerea` (12/11/2026) | — |

### 16.3 Esiti dei prototipi di M1

I prototipi stanno in `app/prototypes/` e non fanno parte dell'app. Le misure sono state prese con esecuzioni automatiche (10 secondi di spostamento e 8 di zoom su Firenze) in build release o profile.

**Prova 1 — Mappa vettoriale OpenFreeMap (R14) — 13/11/2026 — funziona con limiti**

Pacchetti: `flutter_map` 8.3.2, `vector_map_tiles` 9.0.0-beta.13, `vector_tile_renderer` 6.1.0. Stili `liberty` (chiaro) e `dark` di OpenFreeMap.

| Misura | Windows (PC di sviluppo) | Android (emulatore x86_64) | Linux (runner CI, senza scheda grafica) |
|---|---|---|---|
| Compila e parte | sì | sì | sì |
| Stile corretto (strade, etichette, icone, chiaro e scuro) | sì | sì | sì |
| Tracciato e segnaposto sopra la mappa | sì | sì | sì |
| Caricamento dello stile | 0,35–0,5 s | 0,5–0,7 s | 0,2–0,6 s |
| Modalità `raster`: spostamento | 53–55 fps | 38 fps | 23 fps |
| Modalità `raster`: zoom continuo | 58–61 fps | 39 fps | 32 fps |
| Modalità `vector`: spostamento | **2 fps** | non misurata | **1 fps** |
| Modalità `vector`: zoom continuo | 19–20 fps | non misurata | 18 fps |
| Memoria del processo, `raster` (inizio → fine) | 165 → 220 MB | 277 → 283 MB | 627 → 1.018 MB |
| Memoria del processo, `vector` (inizio → fine) | 457 → 535 MB | non misurata | 907 → 1.901 MB |

Limiti trovati:
- **La modalità `vector` non è utilizzabile** (1–2 fps in spostamento). Si usa la modalità `raster`: i dati restano vettoriali, il disegno avviene in immagini per tile.
- In modalità `raster`, dopo uno spostamento o al primo avvio le tile compaiono prima sfocate (ingrandite dallo zoom precedente) e poi nitide; sull'emulatore Android sono servite parecchi secondi.
- Gli stili di OpenFreeMap non hanno il campo `id`: il pacchetto li chiama tutti `default` e ne mescola le cache. Ogni stile deve ricevere un identificativo proprio, assegnato **insieme** ai suoi livelli.
- Durante lo spostamento il pacchetto annulla i caricamenti superati con eccezioni non gestite ("Cancelled") nel log: da intercettare nell'app.
- I numeri di Linux vengono da un runner senza scheda grafica (disegno via software) e quelli di Android da un emulatore: **mancano misure su un telefono reale e su un PC Linux reale**. Il consumo di memoria su Linux va ricontrollato lì.
- Dipendenza da una versione beta: va fissata la versione esatta e riprovata a ogni aggiornamento.

Proposta: tenere `flutter_map` + `vector_map_tiles` 9 beta in modalità `raster` per M4; riprovare su un telefono Android reale all'inizio di M4, con il requisito T2 in mente; tenere `maplibre` come piano B.

**Prova 1 bis — M4, passo 1 — 05–18/12/2026 — funziona con limiti**

Obiettivo: rimisurare la mappa su un telefono Android vero, con `flutter_map` 8.4.0 (uscito il 01/12/2026) e `vector_map_tiles` 9.0.0-beta.13, ancora l'ultima versione utilizzabile: la 10.0.0-beta richiede `latlong2` ^0.9. Poi confrontarla con `maplibre` 0.4.1, che dal 18/11/2026 funziona anche su Windows, Linux e macOS. Criteri di esclusione di `maplibre` decisi dall'utente: la libreria nativa deve compilarsi dal sorgente per F-Droid, e deve esserci un piano di riserva per i PC senza Vulkan.

`flutter_map` 8.4.0 + `vector_map_tiles` 9.0.0-beta.13 in modalità `raster`, stessa misura automatica di M1, **senza la griglia di sfondo** (vedi sotto):

| Misura | Windows (PC di sviluppo) | Telefono Android vero | Linux (runner CI, senza scheda grafica) |
|---|---|---|---|
| Caricamento dello stile | 0,40–0,55 s | 0,53–0,64 s | 0,16–0,34 s |
| Spostamento | 55 fps, nessun fotogramma oltre 16 ms | 77 fps; 91 fotogrammi su 771 oltre 16 ms, 50 oltre 33 ms | 21 fps |
| Zoom continuo | 55 fps | 100 fps; 73 fotogrammi su 798 oltre 16 ms, 15 oltre 33 ms | 33 fps |
| Memoria del processo (inizio → fine) | 149 → 218 MB | 236 → 251 MB | 602 → 1.024 MB |

**Il telefono (misura del 18/12/2026, build `profile`):** Android 16, chip Qualcomm SM6375 (serie Snapdragon 695, la fascia media del 2022: vicino al telefono di riferimento di T2), schermo fino a 144 Hz, per questo i fps superano 60. Il tempo di un fotogramma va dal suo inizio alla fine del disegno:
- in spostamento la mediana è 6,5 ms e il 90° percentile 19 ms; il disegno più lento arriva a 83 ms;
- in zoom la mediana è 4,9 ms e il 90° percentile 16 ms;
- i fotogrammi oltre 33 ms sono scatti visibili: 5 al secondo in spostamento continuo, 2 in zoom;
- la memoria resta vicina a quella di Windows, lontana dal gigabyte del runner Linux;
- anche qui il pacchetto lancia eccezioni "Cancelled" (13 nella misura): nell'app sono intercettate (decisione del 18/12/2026).

**Griglia di sfondo di `flutter_map` 8.4.** La nuova versione disegna di default una griglia sotto i livelli (`MapOptions.backgroundGridOptions`). Sotto la mappa vettoriale non si vede, ma rallenta il disegno:
- Windows: con la griglia 51 fps e 60 fotogrammi oltre 16 ms in 10 s di spostamento; senza, 55 fps e nessuno;
- Linux (CI): con la griglia 6,6 fps in spostamento e 21,5 in zoom; senza, 21 e 33 fps, come in M1 (23 e 32).

Nell'app la mappa si crea quindi con `backgroundGridOptions: null`.

Su Windows la mappa è nitida, con etichette, tracciato, segnaposto e attribuzione; i numeri sono vicini a quelli di M1 (53–61 fps, 165 → 220 MB). Su Linux la modalità `vector` resta inutilizzabile (1,3 fps in spostamento, 8 in zoom).

Peso nell'APK (build `release` arm64 del prototipo, 16,3 MB in tutto): il codice dei pacchetti della mappa vale circa 0,6 MB non compressi (`vector_tile_renderer` 218 KB, `flutter_map` 179 KB, `vector_map_tiles` 140 KB, `protobuf` 66 KB).

Cosa dicono la documentazione e il codice di `maplibre` 0.4.1, letti il 05/12/2026 (nessuna build ancora):
- **Motore:** `mln-rs`, porting in Rust di MapLibre Native, raggiunto da una C API che il suo progetto chiama "experimental" (`maplibre-native-ffi`). Versioni 0.x: "any release can break the API, the ABI, or documented behavior".
- **Libreria nativa (criterio F-Droid):** il build hook di `maplibre_native_ffi` scarica la libreria C già compilata. Una build locale si indica con `hooks: user_defines: maplibre_native_ffi: local_build`. La build dal sorgente è documentata ma **non provata**: Rust fissato tramite `mise`, CMake e, per Android, l'NDK.
- **Senza Vulkan (criterio dei PC):**
  - su Windows e Linux il plugin crea sempre un dispositivo Vulkan (`RenderBackend.vulkan`);
  - se la scheda di Flutter non ne ha uno, passa a una copia del fotogramma via CPU, ma non è documentato se funzioni senza nessun driver Vulkan;
  - la libreria C ha anche D3D12 e OpenGL (Windows) e OpenGL (Linux), ma il plugin non li usa;
  - **nessuna riserva documentata.**
- **User-Agent:** la documentazione del plugin dice "Headers that the platform manages, such as `Host`, `User-Agent` or `Range`, can't be set". La C API ha l'opzione `user_agent`, ma il plugin non la espone. È in conflitto con 5.4 (User-Agent identificativo in ogni richiesta) e con le condizioni di OpenFreeMap per i download offline (5.6).

**Deciso dall'utente (06/12/2026): `maplibre` è escluso.** Si resta su `flutter_map` + `vector_map_tiles` 9.0.0-beta.13 in modalità `raster`, con versione fissata; R14 resta aperto. `maplibre` si riconsidera all'inizio di F2.8, solo se valgono tre condizioni: lo User-Agent si può impostare; c'è una riserva per i PC senza Vulkan; la compilazione della libreria nativa dal sorgente è stata provata.

**Esito (18/12/2026):** sul telefono vero la mappa in modalità `raster` scorre in media oltre 60 fps e usa poca memoria, ma in spostamento continuo ha circa 5 scatti al secondo: funziona con limiti, come in M1. Si resta sulla scelta del 06/12/2026 e R14 resta aperto. **La misura su un PC Linux con scheda grafica passa alla beta (M6)** (decisione dell'utente del 18/12/2026): la fa un tester, con la misura automatica del prototipo. Fino ad allora valgono i numeri della CI, senza scheda grafica.

**Prova 2 — Mappa offline di una piccola regione (R3, R15) — 13/11/2026 — funziona con limiti; strada da decidere**

Zona di prova: Firenze e dintorni, rettangolo di circa 48 × 39 km (1.879 km²), zoom 0–14. La mappa si disegna con le stesse librerie della prova 1, da un file **MBTiles** locale e dallo stile `liberty` salvato in locale.

*Strada A — tile dal server di OpenFreeMap entro i limiti delle condizioni d'uso (5.6):*

| Misura | Windows | Android (emulatore) | Linux (runner CI) |
|---|---|---|---|
| Tile scaricate | 891 su 891, nessun errore | 891 su 891 | 891 su 891 |
| Dati trasferiti (compressi) | 25,25 MB | 25,25 MB | 25,25 MB |
| File MBTiles su disco | 26,1 MB | 26,1 MB | 26,1 MB |
| Stile e icone | 57 KB | 57 KB | 57 KB |
| Tempo (4 richieste parallele) | 15 s | 18 s | 42 s |
| Mappa disegnata con la rete bloccata | sì, 0 tentativi di rete | sì (tentativi di rete non letti) | sì, 0 tentativi di rete |
| Stesso aspetto della mappa online (R15) | sì | sì | sì |

Peso per zoom: gli zoom 0–9 valgono circa 3,8 MB **fissi** (10 tile che coprono zone enormi, da scaricare una volta sola); gli zoom 10–14 valgono 21,6 MB, di cui 14,9 MB il solo zoom 14 (644 tile, 23 KB in media). In città si arriva quindi a circa 11,5 KB per km²; la media su tutta la Toscana (strada C) è di circa 4,7 KB per km².

Conseguenza dei limiti (3.000 tile e 50 MB: la prova li rispettava già entrambi, come chiedono le condizioni del 19/12/2026, 5.6): un download copre circa **4.000 km² in zona urbana e fino a circa 7.000 km² in zona poco abitata** (qui il limite diventa quello delle 3.000 tile). È una provincia, non una regione: per il rettangolo della Toscana (23.161 tile) servirebbero circa 8 download, per quello dell'Italia (511.862 tile) più di 170.

*Strada B — richieste parziali HTTP sul planet PMTiles (87 GB), solo misura (16 richieste):* funzionano. Apertura dell'archivio in 0,35 s con 1 richiesta; ogni tile richiede 1–2 richieste e 0,3–1,2 s (mediana per richiesta 0,33 s). Tile per tile è molto più lenta della strada A. Lo strumento `pmtiles extract` però raggruppa le richieste: per tutta la Toscana gliene bastano 98 (vedi strada C).

*Strada C — estratti regionali preparati in una GitHub Action con `pmtiles extract` e pubblicati su GitHub Releases, solo misura (`--dry-run`, nessun dato scaricato):*

| Rettangolo | Tile | Dimensione dell'estratto | Richieste al planet |
|---|---|---|---|
| Firenze e dintorni (come sopra) | 891 | 26 MB | 42 |
| Toscana (9,69–12,37 E; 42,24–44,47 N, mare compreso) | 23.161 | 253 MB | 98 |
| Italia intera | 511.862 | 3,0 GB | 168 |

Un estratto regionale sta largamente sotto i 2 GiB per file di GitHub Releases; l'Italia intera no, quindi i pacchetti vanno fatti **per regione**. I rettangoli includono mare e territori vicini: con i confini veri (opzione `--region` con un file GeoJSON) i pacchetti sarebbero più piccoli.

Limiti e punti aperti:
- **PMTiles nell'app oggi non si installa.** `vector_map_tiles_pmtiles` 1.5.2 richiede `pmtiles` ^1.3.0, che richiede `latlong2` ^0.9, mentre `vector_map_tiles` 9.0.0-beta.13 richiede `latlong2` ^0.10.1; `pmtiles` 2.2.0 richiede `protobuf` ^6, incompatibile con `vector_tile_renderer` 6.1.0. `mbtiles` 0.5.1 e `vector_map_tiles_mbtiles` 1.2.2 invece si installano e funzionano. Il PRD e CLAUDE.md §3 indicano PMTiles: **cambiare formato è una decisione dell'utente**.
- **Condizioni d'uso.** La strada A è esplicitamente ammessa. Le strade B e C non sono né ammesse né vietate dal testo (5.6): prima di automatizzarle conviene chiedere a OpenFreeMap. Lo strumento `pmtiles` non permette di impostare lo User-Agent del progetto.
- **Fuori dalla zona scaricata** la mappa resta vuota (nessun errore, nessuna richiesta di rete).
- Offline manca il rilievo ombreggiato dello stile (livello raster online, visibile solo sotto lo zoom 7).
- Strada C: GitHub non mette limiti di banda alle release, ma può intervenire su usi "significativamente eccessivi" (5.6); i pacchetti vanno rigenerati quando cambia il planet (settimanale) e aggiunti a `LICENSE-DATA.md` (ODbL + attribuzione OpenMapTiles).

Proposte, da decidere:
1. **Formato locale:** MBTiles (funziona oggi, ma cambia lo stack scritto nel PRD) oppure PMTiles (richiede un lettore scritto da noi o l'attesa di un aggiornamento dei pacchetti).
2. **Come si ottengono le tile:** strada A per le zone piccole (ammessa, subito disponibile), più eventualmente strada C per regioni intere, dopo aver chiesto a OpenFreeMap.

**Prova 3 — Percorsi Valhalla e altitudine (R2) — 13/11/2026 — funziona con limiti**

Istanza `https://valhalla1.openstreetmap.de` (Valhalla 3.9.1), 37 richieste in tutto, una alla volta con 1,5 s di pausa, con User-Agent del progetto e `X-Client-Id`. Tutte hanno risposto 200; nessun limite di frequenza incontrato.

| Tratta e opzioni | km | Durata | km a pedaggio | km in autostrada | km in traghetto | Tempo di risposta |
|---|---|---|---|---|---|---|
| Firenze → Siena, auto, più veloce | 79,8 | 1 h 11 | 6,1 | 60,2 | 0 | 0,49 s |
| idem, `use_highways: 0` | 73,0 | 1 h 58 | 0 | 0 | 0 | 0,21 s |
| idem, `use_tolls: 0` | 78,7 | 1 h 14 | 0 | 55,0 | 0 | 0,16 s |
| idem, passando da Greve in Chianti | 89,8 | 2 h 00 | 0 | 34,2 | 0 | 0,20 s |
| Genova → Olbia, auto, più veloce | 536,2 | 12 h 07 | 0 | 0 | 404,3 | 0,38 s |
| idem, `use_ferry: 0` | 860,6 | 14 h 50 | 398,7 | 398,3 | **320,1** | 1,81 s |
| Como → Lucerna, auto, più veloce | 201,5 | 2 h 55 | 189,2 | 189,2 | 0 | 0,30 s |
| idem, `use_tolls: 0` | 238,6 | 6 h 13 | 13,8 | 12,7 | 0 | 0,33 s |
| idem, `use_highways: 0` | 238,6 | 6 h 08 | 18,8 | 17,7 | 0 | 0,35 s |
| Como → Lucerna, moto, `use_tolls: 0` | 234,7 | 5 h 34 | 42,1 | 39,6 | 0 | 0,31 s |
| Aosta → Bari, auto, più veloce | 1.070,7 | 10 h 34 | 1.023,9 | 1.052,0 | 0 | 0,38 s |
| idem, `use_tolls: 0` | 1.302,5 | 20 h 45 | 0 | 85,4 | 0 | 0,55 s |
| idem, `alternates: 2` | 1.070,7 + alternative da 1.164,5 e 1.173,1 | — | — | — | — | 0,54 s |

Risposte alle domande della prova:
- **Tratta lunga:** 1.071 km calcolati in 0,4 s, risposta di 67 KB (295 KB senza pedaggi, per le molte più manovre). Nessun limite di distanza incontrato.
- **Vignette (Svizzera):** le autostrade svizzere risultano "a pedaggio" (189,2 km su 201,5), quindi `use_tolls: 0` evita anche le strade con vignetta; ne restano 13,8 km. La risposta **non distingue** vignetta e casello: per F3.3 servono dati propri per paese.
- **`use_ferry: 0` senza alternativa via terra:** nessun errore; Valhalla restituisce comunque un percorso con traghetto (320 km di mare, 860 km in tutto). Le opzioni "evita" sono **preferenze, non divieti**: l'app deve controllare il risultato e avvisare ("il percorso include comunque un traghetto").
- **`alternates`:** 2 alternative su 2 per Aosta–Bari; **nessuna** per Firenze–Siena e Como–Lucerna; **nessuna** quando c'è un punto di passaggio intermedio.
- **Lingua e unità:** con `language: it-IT` e `units: kilometers` le istruzioni arrivano in italiano corretto ("Guida verso est su Via Ghibellina.", "Svolta a destra su Viale della Giovine Italia.").
- **Moto:** in tutte le prove il profilo `motorcycle` ha dato lo stesso percorso e la stessa durata di `auto`, tranne Como–Lucerna senza pedaggi. `exclude_unpaved` e `use_trails` **non hanno avuto alcun effetto osservabile** in nessuna prova, comprese 7 richieste sul Colle delle Finestre (passo sterrato): di default Valhalla gira già al largo del passo (67,6 km invece di 36), e con un punto di passaggio sul passo lo percorre anche con `exclude_unpaved`. Il loro effetto resta **non dimostrato**. Le manovre su sterrato sono però riconoscibili nella risposta (campo `rough`), quindi l'app può segnalarle.
- **Altitudine:** `/height` è attivo (97 punti in 0,08 s; l'intero tracciato Firenze–Siena, 1.932 punti, in 0,13 s e 15 KB). Open-Meteo Elevation: 97 punti in 0,25 s, massimo 100 per richiesta. I due modelli danno quote leggermente diverse nello stesso punto (76 m e 64 m al primo punto).

Proposta:
- Percorsi su Valhalla FOSSGIS con le opzioni del `RouteProfile` così come sono; dopo ogni calcolo l'app ricava dalle manovre i km di pedaggio, autostrada, traghetto e sterrato e **avvisa se un "evita" non è stato rispettato** (CA di F1.5).
- Una richiesta alla volta e al massimo una al secondo per dispositivo; durante il trascinamento di un percorso (F1.5) si calcola solo al rilascio; cache dei percorsi calcolati.
- Altitudine da `/height` di Valhalla, con Open-Meteo come piano B.
- Per "con curve" e "panoramico" non si può contare su `alternates`: i candidati si ottengono con richieste diverse (opzioni o punti di passaggio), in sequenza.
- Prima del rilascio: avviso su GitHub Discussions di Valhalla ed email di contatto pubblica (5.6).

**Verifica del 17/12/2026** (passo 3 di M4, 5 richieste a mano con User-Agent e `X-Client-Id`): l'istanza ha Valhalla **3.9.3**; la richiesta funziona anche in GET (`/route?json=…`), l'unico metodo del trasporto dell'app; con `directions_type: maneuvers` le manovre portano ancora `toll`, `highway`, `ferry` e `rough`, presenti solo quando valgono `true`; il profilo `motorcycle` ha la nuova opzione `use_curvature` (Valhalla 3.9.2, 12/11/2026). Le due risposte in moto sono salvate per i test in `app/test/fixtures/valhalla/`.

| Firenze → Siena | km | Durata | Curve (gradi per km) |
|---|---|---|---|
| Moto, più veloce | 79,8 | 1 h 11 | 74 |
| Moto, `use_curvature: 1` | 90,9 | 2 h 32 | 380 |
| Auto, senza autostrade | 73,0 | 1 h 58 | 276 |
| Auto, più breve | 66,8 | 1 h 39 | 233 |

Uso nell'app (passo 3 di M4, seconda parte): gli "evita" come `use_highways`, `use_tolls` e `use_ferry` a 0, solo in auto e in moto; "Con curve" in moto con `use_curvature: 1`, dopo la richiesta del più veloce, per dire quanto costa (F1.5).

Uso nell'app (passo 5 di M4, 22/12/2026): i punti di passaggio vanno tra le due tappe come località `via`, nell'ordine del percorso e arrotondate a 5 decimali come le tappe. La risposta resta di una sola tratta, come senza punti. Non si usa `through`, che vieta di tornare indietro sul punto: un punto in una strada senza uscita, o agganciato alla carreggiata opposta, darebbe "nessun percorso". Il limite predefinito di Valhalla in auto è di 20 località per richiesta e FOSSGIS non ne pubblica uno suo: l'app si ferma a 10 punti, 12 località con le tappe.

**Prova 4 — Sincronizzazione su Google Drive tra due account (R1, R10) — 14/11/2026 — funziona solo con limiti pesanti (desktop); non praticabile su Android**

Programma Dart da riga di comando su Windows, due account Google diversi sullo stesso PC, client OAuth di tipo "Desktop app" in stato "Testing", solo ambito `drive.file`, login nel browser di sistema con PKCE e reindirizzamento su `127.0.0.1`. Circa 60 chiamate all'API in tutto, nessun errore di quota. A è chi crea il viaggio, B l'invitato con ruolo di editor.

| Passo | Risultato |
|---|---|
| Login di A e di B (browser, PKCE, indirizzo locale) | riuscito; ambito concesso `drive.file`; scambio del codice in 0,27–0,29 s |
| A crea le cartelle e i file del viaggio (formato 8.6) | riuscito; caricamento di un file in 1,6–2,1 s |
| A condivide la cartella del viaggio con B dall'API, senza email di avviso | riuscito (1,9 s) |
| B legge la cartella condivisa **senza selettore** | **404** sulla cartella; elenco "condivisi con me" visto dall'app: 0 elementi |
| Selettore di Google aperto con l'identificativo della cartella del viaggio | si apre **dentro** la cartella e ne mostra il contenuto; la cartella stessa non si può scegliere; chiudendo la finestra il login fallisce (`access_denied`) |
| B sceglie nel selettore la sottocartella `ops` e il file `manifest.json` (pulsante "Inserisci") | riuscito; il reindirizzamento riporta i due identificativi |
| B, dopo la scelta: cartella del viaggio | ancora 404 |
| B, dopo la scelta: contenuto di `ops` (la cartella di A con i suoi file) | **non visibile**: elenco vuoto, 404 chiedendo la cartella di A per identificativo |
| B crea la propria cartella e un file dentro `ops` | riuscito (2,0 s) |
| A vede la cartella e il file creati da B | **no**: assenti dall'elenco dopo 60 s (30 letture), 404 per identificativo, nessuna voce in `changes` |
| B legge e riscrive `manifest.json` (file di A, scelto nel selettore) | riuscito (1,7 s) |
| A vede la modifica di B a `manifest.json` | sì, alla prima lettura (0,4 s) e in `changes` (0,5 s) |
| A riscrive `manifest.json`; B vede la modifica | sì, alla prima lettura e in `changes` |
| A porta B a sola lettura dall'API | **rifiutato**: 403 `appNotAuthorizedToChild` (la cartella contiene elementi di B che l'app di A non vede) |
| B in sola lettura prova a scrivere | **non misurato** (il ruolo non si è potuto cambiare dall'app) |

Che cosa significa:
- **Con `drive.file` l'accesso è per singolo elemento e per singolo utente.** Scegliere una cartella dà accesso alla cartella (ci si può scrivere), non a ciò che contiene. Ogni file nuovo creato da un partecipante resta invisibile agli altri finché non lo scelgono a mano. Il formato di 8.6, in cui ogni dispositivo aggiunge file, **non è utilizzabile su Google Drive tra account diversi**.
- **Un file già esistente e scelto una volta resta accessibile:** tutti i partecipanti lo leggono e lo riscrivono, e `changes` segnala le modifiche. Le modifiche arrivano alla prima lettura successiva: con il ciclo di 30 secondi di 9.3 il ritardo è quello del ciclo.
- L'app non può scoprire da sola le cartelle condivise: **l'invito deve contenere l'identificativo** da passare al selettore.
- Il selettore passa ogni volta dalla schermata di consenso di Google nel browser.
- Drive non ha l'aggiunta in coda: un file si riscrive per intero.

Risposte alle domande poste prima della prova:
- **Modo reale di aprire una cartella condivisa con `drive.file`:** su desktop sì, con il selettore nel browser, ma con i limiti sopra. Su Android la strada ufficiale passa da Google Play Services.
- **Android:** gli schemi URI personalizzati non sono più ammessi per i client Android e il reindirizzamento su indirizzo locale è deprecato per Android e iOS (5.6). La strada indicata da Google è la libreria `play-services-auth`, **vietata dai principi del progetto** (CLAUDE.md §2). `flutter_appauth` si basa sullo schema personalizzato: **non viene proposto**. Il login su emulatore Android non è stato tentato e il client Android non è stato creato.
- **Ambito `drive` completo:** risolverebbe la visibilità dei file, ma è "restricted": verifica di Google e valutazione di sicurezza annuale (5.6). Sproporzionato per un progetto senza fondi.
- **Impronta SHA-1:** un client Android vale per un nome di pacchetto e un'impronta di firma; F-Droid, Google Play e le build di GitHub firmano con chiavi diverse, quindi servirebbe un client per canale. Se un client possa accettare più impronte non risulta dalle pagine lette.
- **Identificativo del client nelle build compilate dal sorgente (F-Droid):** per le app desktop Google scrive che il client non può tenere segreti (5.6), quindi identificativo e "segreto" non proteggono nulla; restano però valori che nel repository non vogliamo. Proposta: nelle build ufficiali si inseriscono al momento della compilazione (`--dart-define` da un segreto di GitHub Actions); nelle build dal sorgente Google Drive compare solo se l'utente inserisce un proprio client nelle impostazioni avanzate.
- **Uscire da "Testing":** con il solo `drive.file` non servono la verifica degli ambiti sensibili né la valutazione di sicurezza; i requisiti restanti non sono stati letti (5.6).

Non misurato: scrittura con ruolo di sola lettura; due partecipanti che riscrivono lo stesso file nello stesso momento; più di due account; limiti di frequenza; cambio dei ruoli quando l'invitato non ha creato nulla nella cartella.

Proposte presentate all'utente (cambiano F1.13 e F2.1):
1. **Google Drive solo su desktop, con una disposizione dei file dedicata:** alla creazione del viaggio l'app del proprietario crea un numero fisso di file, uno per partecipante possibile; l'invitato apre l'invito, il selettore si apre dentro la cartella e li sceglie tutti in una volta; ognuno scrive solo nel proprio file. Nessuno crea file nuovi, quindi tutti vedono tutto. Si fonda su ciò che è stato misurato (file di A scelto da B, scritto da entrambi), ma lo schema completo va provato prima di F2.1.
2. **Google Drive fuori dall'elenco degli spazi consigliati**, a favore di WebDAV, cartella locale, Dropbox, OneDrive e Sync Server (da provare prima della Fase 2). Google Drive resterebbe, se si vuole, solo per la sincronizzazione personale e i backup su desktop: lì i file sono tutti creati dallo stesso account e `drive.file` dovrebbe bastare (non provato).
3. **Android:** nessun Google Drive finché Google non offre un login senza Play Services. Chi usa Android sincronizza con WebDAV, cartella locale o Sync Server.

**Deciso dall'utente il 14/11/2026: proposta 2**, con la 3 come conseguenza. Google Drive resta per la sincronizzazione personale e i backup, solo su desktop; non è uno spazio per i gruppi. La proposta 1 è scartata. Prima di implementare F1.13 su Google Drive va provata la sincronizzazione tra due dispositivi dello stesso account.

**Prova 5 — Notifiche programmate su Windows e Linux (R5) — 14/11/2026 — funziona con limiti**

Pacchetti: `flutter_local_notifications` 23.0.2 (con `flutter_local_notifications_windows` 4.0.1 e `flutter_local_notifications_linux` 9.0.0) e `timezone` 0.11.2. Piccola app Flutter con un pulsante per chiamata e un registro su file. Windows: PC di sviluppo (Windows 11 Pro 25H2), app non impacchettata, osservazione a vista e orari letti dal registro di Windows delle notifiche. Linux: runner CI con schermo virtuale e servizio di notifiche `dunst`, senza osservazione a vista.

| Prova su Windows | Esito |
|---|---|
| Compilazione | richiede il componente **C++ ATL** di Visual Studio Build Tools (`atlbase.h`); senza, la build fallisce. Il README del pacchetto non lo dice. Sul runner Windows di GitHub è già presente |
| Notifica immediata e programmata, app **senza** voce nel menu Start | le chiamate riescono e Windows registra la consegna, ma **non compare nulla**, né a schermo né nel centro notifiche |
| Stesse notifiche dopo aver creato un collegamento nel menu Start con l'identificativo dell'app | **compaiono** |
| Programmata tra 30 s, app aperta | comparsa, 0,13 s dopo l'ora chiesta |
| Programmata tra 30 s, app ridotta a icona | comparsa, 0,48 s dopo |
| Programmata tra 2 min, app **chiusa** | comparsa, 0,43 s dopo |
| Programmata tra 10 min, app chiusa e **Windows riavviato** subito dopo | comparsa, 0,05 s dopo l'ora chiesta, senza riaprire l'app |
| Programmata e annullata 1,5 s dopo (`cancel`), senza pacchetto MSIX | non consegnata: l'annullamento delle notifiche **in attesa** funziona |
| Elenco delle notifiche in attesa | corretto (1 dopo la programmazione, 0 dopo l'annullamento) |
| Clic sulla notifica, app chiusa | **l'app non si riapre** |
| Clic sulla notifica, app aperta | nessuna chiamata ricevuta dall'app |

| Prova su Linux (CI) | Esito |
|---|---|
| Notifica immediata (`show`) | ricevuta dal servizio di notifiche |
| Notifica programmata (`zonedSchedule`) | **`UnimplementedError`** |
| Elenco delle notifiche in attesa, dettagli di avvio da notifica | `UnimplementedError` |
| Timer interno all'app + `show` | ricevuta dopo i 5 s chiesti |
| `cancel`, `cancelAll` | nessun errore |

Che cosa significa:
- **Windows:** le notifiche programmate sono gestite dal sistema e non dipendono dall'app in esecuzione. Il limite dichiarato dal pacchetto su `cancel` senza MSIX riguarda le notifiche già mostrate, non quelle in attesa. Il requisito vero, non documentato, è la voce nel menu Start: il pacchetto registra l'app solo nel registro di sistema e su Windows 11 25H2 non è bastato.
- **Linux:** niente programmazione. Resta il timer dentro l'app, valido solo mentre il processo è vivo.

Non misurato: notifica la cui ora cade mentre il PC è spento o sospeso; perché il clic non arriva all'app (il gestore del clic non risultava registrato; il collegamento di prova non lo indicava); app impacchettata MSIX; Linux su un PC reale con GNOME o KDE; Linux senza servizio di notifiche (in CI il servizio è partito da solo); macOS.

Proposta:
- Tenere `flutter_local_notifications`. Su Windows e macOS programmare con il sistema; su Linux con un timer interno, dichiarando nelle impostazioni che gli avvisi arrivano solo con l'app aperta (PRD 10.3).
- Windows: distribuire con un'installazione che crea la voce nel menu Start; la versione portatile, se ci sarà, la crea al primo avvio. Aggiungere C++ ATL ai requisiti di compilazione in CONTRIBUTING quando l'app userà il pacchetto.
- Prima di F2.9 (o di F1.3 se gli avvisi entrano prima): risolvere il clic sulla notifica e provare il caso del PC spento all'ora prevista.

---

*Fine del documento.*

