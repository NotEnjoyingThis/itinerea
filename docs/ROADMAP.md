# Itinerea — Avanzamento

> Questo documento dice **a che punto siamo**. Che cosa va costruito e perché sta in [`PRD.md`](PRD.md); le decisioni prese e i punti aperti stanno in [`DECISIONS.md`](DECISIONS.md).
> Si aggiorna alla fine di ogni milestone e di ogni passo di quella in corso. Ultimo aggiornamento: **02/01/2027**.

## Dove siamo

**M0, M1, M2 e M3 sono concluse. È in corso M4 (mappa e percorsi):** la mappa accanto alla lista e i percorsi in auto e in moto. Dei suoi 9 passi sono conclusi i primi 8, fino alle destinazioni con la ricerca. Il nono, la chiusura, è in corso: prima le correzioni (parte A), poi le prove a mano (parte B) e le correzioni nate da quelle ([M4 passo per passo](#m4-passo-per-passo)).

Con M3 l'app pianifica un viaggio senza mappa: viaggi e giorni, tappe trovate con la ricerca dei luoghi, orari automatici con avvisi, orari fissi, piani A–D delle tappe e la card "Oggi".

Tra M1 e M2 è stata preparata l'**impalcatura** di tutto il progetto (PRD 15.1): cartelle, modelli senza logica, interfacce, schermate segnaposto e test segnaposto. L'impalcatura **non è funzionalità**: ogni elemento porta un commento `TODO` con la milestone o la fase in cui diventa vero.

## Come leggere gli stati

| Stato | Significato |
|---|---|
| **Conclusa** | Criteri di accettazione superati, test verdi in CI, build su tutte le piattaforme, PRD aggiornato |
| **In corso** | È la milestone su cui si lavora adesso |
| **Da fare** | Non iniziata; può esistere solo l'impalcatura |

Si procede in ordine: le funzioni di una milestone successiva non si iniziano prima della fine di quella in corso (PRD 15.1).

## Fase 1 — MVP

| Milestone | Stato | Funzionalità | Schermate | Risultato atteso |
|---|---|---|---|---|
| **M0 — Fondamenta** | **Conclusa** il 13/11/2026 | Progetto Flutter, CI, localizzazione it/en, tema chiaro e scuro | segnaposto iniziale | App vuota che parte su tutte le piattaforme |
| **M1 — Prototipi di rischio** | **Conclusa** il 14/11/2026 | Cinque prove isolate (esiti in PRD 16.3) | — | Per ogni rischio: funziona, funziona con limiti o non funziona |
| **M2 — Nucleo dei dati** | **Conclusa** il 14/11/2026 | Modello dati (PRD 8), database drift, log delle operazioni, regole CRDT | — | Test che simulano modifiche concorrenti e offline |
| **M3 — Viaggio, giorni e tappe** | **Conclusa** il 05/12/2026 | F1.1, F1.2, F1.3, F1.6 (tappe) | S01–S04 | Si pianifica un viaggio senza mappa |
| **M4 — Mappa e percorsi** | **In corso** | F1.4, F1.5, F1.6 (tratte), F1.7, F1.12, destinazioni con la ricerca (da F1.1) | S05–S07 | Si pianifica un roadtrip con percorsi e alternative |
| **M5 — Prenotazioni, biglietti, budget, meteo** | Da fare | F1.8, F1.9, F1.10, F1.11, alloggio della notte (da F1.2) | S08–S12 | Un viaggio completo da usare davvero |
| **M6 — Sync personale, backup, PDF, impostazioni** | Da fare | **Prima di tutto il passo 1** ([M6 passo per passo](#m6-passo-per-passo)); poi F1.13, F1.14, F1.15 | S20, S21 | **v0.1 beta** su GitHub Releases |
| **M7 — Rilascio 1.0** | Da fare | Correzioni dalla beta, accessibilità, prestazioni, privacy policy, schede degli store | — | **v1.0** |

### M4 passo per passo

Il piano in 9 passi è approvato dall'utente dal 05/12/2026 ([`DECISIONS.md`](DECISIONS.md)). I requisiti stanno nelle funzionalità del PRD.

| Passo | Contenuto | Stato |
|---|---|---|
| 1 | Misura della mappa sul telefono (PRD 16.3, Prova 1 bis) | **Concluso** il 18/12/2026 (PR n. 36) |
| 2 | Tratte nel giorno (F1.4) | **Concluso** il 17/12/2026 (PR n. 28) |
| 3 | Percorsi con Valhalla, pannello della tratta, preferenze (F1.4, F1.5) | **Concluso** il 18/12/2026 (PR n. 32 e 33) |
| 4 | Mappa nel viaggio (F1.7); su desktop, tappa trascinata su un altro giorno (FL9) | **Concluso** il 18/12/2026 (PR n. 34 e 35), con la prova a mano superata lo stesso giorno |
| 5 | Modifica del percorso (S07, F1.5) e piani A–D delle tratte (F1.6) | **Concluso** il 22/12/2026 (PR n. 37 e 38) |
| 6 | Livelli della mappa e "Aggiungi al giorno…" (F1.7) | **Concluso** il 23/12/2026 (PR n. 39) |
| 7 | "Apri nel navigatore" (F1.12), con "Naviga" nella card "Oggi" (FL5) e "Naviga fin qui" nel dettaglio di una tappa (S04); telefono, sito e link che si aprono fuori dall'app, anche nella scheda di un luogo sulla mappa (F1.7) | **Concluso** il 23/12/2026 (PR n. 44, e n. 45 con la correzione per OpenStreetMap), con 10 delle 13 prove a mano riuscite sull'emulatore Android; le altre 3 si completano nel passo 9 |
| 8 | Destinazioni del viaggio scelte con la ricerca (F1.1), in "Nuovo viaggio" e dal menu del viaggio; la prima con una posizione dà un punto di partenza alla ricerca delle tappe (F1.2) | **Concluso** il 24/12/2026 (PR n. 50) |
| Prima del 9 | **Bug:** l'app poteva non dire che una modifica non era stata salvata, e perdere ciò che l'utente aveva scritto. Ora l'errore si vede subito e il testo resta (PRD 9.5) | **Corretto** il 24/12/2026 |
| Prima del 9 | **Bug:** con lo stesso luogo in due tappe, aggiornando gli orari da una l'altra teneva quelli vecchi con la data di oggi. Ora ogni tappa ha la data dei suoi (F1.2) | **Corretto** il 25/12/2026 |
| Prima del 9 | **Altri tre bug:** un sito oltre 500 caratteri si tagliava quando lo si modificava; dopo la ricerca di una destinazione le frecce della tastiera agivano sulla pagina coperta; una tratta poteva dire "0 m di sterrato" ([`DECISIONS.md`](DECISIONS.md), 25/12/2026) | **Corretti** il 25/12/2026 |
| Prima del 9 | **Due correzioni:** un campo in errore con il puntatore sopra non si leggeva, nel tema scuro e ancora meno in quello chiaro; il test instabile delle tile ([`DECISIONS.md`](DECISIONS.md), 26/12/2026) | **Corretti** il 26/12/2026 |
| Prima del 9 | **Altri due bug:** una data salvata con l'orologio sbagliato si mostrava come vera, per esempio "aggiornati il 30 gen 2028"; un campo svuotato di una tappa si riempiva da solo aggiungendo un'alternativa con lo stesso luogo ([`DECISIONS.md`](DECISIONS.md), 26/12/2026) | **Corretti** il 26/12/2026 |
| 9 | Chiusura di M4: correzioni (parte A), poi prove a mano (parte B) | **In corso** dal 26/12/2026 |

**Parte A, correzioni prima della chiusura** (piano approvato dall'utente il 26/12/2026). Una PR alla volta, ogni bug con un test che lo riproduce:

| PR | Contenuto | Stato |
|---|---|---|
| 1 | Card "Oggi" con il telefono e il giorno in due date diverse, tempo che manca nella notte del cambio dell'ora, card che non seguiva l'orologio e non diceva il fuso dei suoi orari, "(+1)" per due o più giorni dopo (F1.3, F1.12, PRD 7.4) | **Fatta** il 26/12/2026 (PR n. 54) |
| 2 | App chiusa mentre si scrive: il testo dei campi si salva (F1.2, PRD 9.5) | **Fatta** il 26/12/2026 (PR n. 55) |
| Prima della 3 | Flutter 3.50.4: su Windows nessuna caduta con la mappa aperta in 68 aperture, con la 3.50.0 erano 9 ([`DECISIONS.md`](DECISIONS.md), 27/12/2026) | **Fatta** il 27/12/2026 (PR n. 56) |
| 3 | App chiusa in "Modifica percorso": le modifiche restano come bozza e si riprendono dalla Home (F1.5, S07) | **Fatta** il 27/12/2026 (PR n. 57) |
| 4 | "Ricalcola" dimenticato senza connessione; calendario della data di inizio; menu di una tappa e fogli su un telefono in orizzontale, con il testo al 200% o la tastiera aperta (F1.5, F1.1, F1.2) | **Fatta** il 27/12/2026 (PR n. 58) |
| 5 | Mappa di un viaggio senza tappe aperta sulla prima destinazione; testo di OpenStreetMap con il menu ☰; test mancanti: "data non nota" in tre punti, due casi di "Apri nel navigatore", accessibilità e testo al 200% sulle schermate nuove di M4, tocchi contati nei flussi FL5, FL7 e FL9 su desktop (PRD 7.5); il viaggio tiene l'ultima durata scelta, con le date o con il numero di giorni (F1.1) | **Fatta** il 27/12/2026 (PR n. 59) |

"App chiusa mentre si scrive" è stata provata il 26/12/2026, su Windows (× e Alt+F4) e sull'emulatore Android (chiusa dal sistema e tolta dalle recenti): **il testo di un campo e le modifiche a un percorso si perdono in tutti e quattro i casi.** È quindi un bug. Il testo dei campi di tappe e tratte ora si salva (PR 2), e le modifiche a un percorso restano come bozza (PR 3).

**Spostate in M6** (decisione dell'utente, 26/12/2026), insieme alla gestione degli orologi per la sincronizzazione: le date sbagliate che tornano a sembrare vere e le tile salvate con una data nel futuro (punti aperti di [`DECISIONS.md`](DECISIONS.md)). In M6 anche **"Nuovo viaggio" lasciato a metà:** oggi, se l'app si chiude, ciò che si è scritto si perde; la bozza può stare in `MetaRows`, come quella dei percorsi.

**Correzioni nate dalle prove a mano** (piano approvato dall'utente il 29/12/2026). Una PR alla volta, prima di chiudere M4:

| PR | Contenuto | Stato |
|---|---|---|
| 1 | La mappa: "Offline" che restava con la rete tornata; inquadratura che non seguiva la dimensione della finestra o il telefono ruotato; Tab che non faceva dire "Livelli" e i segnaposti; messaggi dei livelli coperti dal loro menu; clic sulla mappa vuota che chiude il dettaglio (F1.7, F1.5, PRD 5.4) | **Fatta** il 30/12/2026 (PR n. 60) |
| 2 | Destinazioni e nomi: "Lucca" che dava solo la provincia, città e provincia scritte uguali cercando una tappa, nomi in inglese sulla mappa, la destinazione segnata sulla mappa (F1.1, F1.2, F1.7) | **Fatta** il 01/01/2027 (PR n. 61) |
| 3 | Percorsi, orari e telefono: il motivo per cui un percorso aspetta detto anche nel dettaglio della tratta; orari di apertura in parole; menu "Copia" e "Chiama" per il telefono sul PC; il limite di Google Maps nel browser (F1.2, F1.3, F1.5, F1.7, F1.12) | **Fatta** il 02/01/2027 (PR n. 62) |
| 3a | L'errore raro su Windows mentre l'app si chiudeva: `sqlite3` 3.9.2 (PRD 4.2 e 9.5, [`DECISIONS.md`](DECISIONS.md), 02/01/2027) | **Fatta** il 02/01/2027 (PR n. 63) |
| 3a-bis | L'ultimo tasto premuto subito prima di chiudere, che su Windows si può perdere. Si parte dalla causa: se con mouse e tastiera veri non succede, il punto passa a prima della beta (PRD 9.5, punti aperti di [`DECISIONS.md`](DECISIONS.md), 02/01/2027) | Da fare |
| 3b | La mappa scura ricavata da Liberty (F1.7) | Da fare |
| 4 | Documenti che chiudono M4, con gli esiti delle prove a mano | Da fare |

**Parte B, prove a mano e chiusura:**

- prova a mano su Windows e sul telefono, anche offline, comprese le funzioni mai provate a mano su dispositivi veri e le 3 prove rimaste di "Apri nel navigatore" (punti aperti di [`DECISIONS.md`](DECISIONS.md), con le istruzioni per installare l'app sul telefono senza perdere i viaggi);
- nella stessa prova su Windows, **un campo in errore con il mouse, nel tema chiaro e in quello scuro:** nel dettaglio di una tappa scrivere `http://` come sito e premere Invio. Bordo, etichetta, icona e testo dell'errore si devono leggere con il puntatore fuori e sopra il campo, e con il cursore dentro;
- **lo screen reader di Windows sulla card "Oggi":** con l'Assistente vocale acceso e fermo sulla card, aspettare che cambi il minuto. Non deve rileggerla da solo. Nei test l'app non manda annunci, ma come si comporta l'Assistente vocale non si può provare lì;
- **spegnere Windows** dal menu Start (1) con il cursore in un campo e un testo appena scritto, (2) con una modifica al percorso non salvata. Poi le stesse due con il **tasto di accensione** e Itinerea in primo piano: lì il testo del campo si può perdere, la modifica al percorso no (dalla PR 3);
- **il menu dei livelli della mappa con l'Assistente vocale di Windows:** aprirlo, chiuderlo e controllare che dopo legga ancora il resto della schermata;
- **su Windows, con il cursore in un campo di una tappa:** passare a un'altra finestra con Alt+Tab, e un link appena scritto chiuso con la ×. Il testo si deve ritrovare;
- **le parti nuove delle PR 4 e 5, su Windows e sul telefono:** la mappa di un viaggio con una destinazione e nessuna tappa, con le tile vere; la data di inizio spostata in "Date", e un viaggio con il solo numero di giorni a cui si dà l'inizio; "Naviga" con OpenStreetMap, per controllare che sul telefono il campo della partenza sia nel menu ☰; sul telefono in orizzontale, "Aggiungi tappa" con la tastiera aperta e il menu di una tappa;
- documenti: PRD, ROADMAP, README e DECISIONS.

### M5: requisiti già decisi

Il piano di M5 si scrive quando la milestone inizia. Un requisito è già deciso (26/12/2026): **spostamenti tra due fusi nello stesso giorno** (volo, treno, traghetto; F1.9 e PRD 9.6).

- L'orario di arrivo è nel fuso della tappa di arrivo, quello di partenza nel fuso della tappa di partenza.
- La durata è tempo assoluto: la differenza tra i due istanti in UTC, mai tra i due orari locali.

**Casi da provare, ognuno con un test:**

- un viaggio con tre fusi;
- l'arrivo il giorno dopo;
- l'arrivo a un'ora, o a una data, precedente alla partenza, attraversando la linea del cambio di data (per esempio Tokyo–Honolulu);
- i fusi con mezz'ora (per esempio Asia/Kolkata);
- la sera a Roma dopo un volo da Tokyo: con un solo fuso per giorno la card "Oggi" segue quello del giorno, che non è quello di tutte le sue tappe.

Da risolvere nel piano: oggi un giorno ha un solo fuso (`Day.timezone`), quindi un giorno con due fusi può chiedere un cambio del modello dati.

### M6 passo per passo

Il piano di M6 si scrive quando la milestone inizia. Un passo è già deciso (23/12/2026):

| Passo | Contenuto | Stato |
|---|---|---|
| 1 | **Obbligatorio: senza, la beta non esce.** Nuovo servizio per la ricerca delle tappe (F1.2), perché il Photon pubblico non è adatto a un'app distribuita (PRD 16.1, R18). Nello stesso passo, il modo di cambiare o spegnere un servizio senza aggiornare l'app, come chiede Nominatim (R17). Candidati: Transitous; Nominatim con "Cerca"; Photon installato dall'utente. Il nuovo servizio va provato anche con questo caso: in un viaggio con destinazione Lucca, cercando "Uffizi" deve uscire il museo di Firenze ([`DECISIONS.md`](DECISIONS.md), 31/12/2026) | Da fare |

È il primo perché le Impostazioni (F1.15) dipendono dal servizio scelto.

**Con la sincronizzazione (F1.13)** si affrontano anche gli orologi sbagliati: una data falsa che torna a sembrare vera e le tile con una data nel futuro (deciso il 26/12/2026, punti aperti di [`DECISIONS.md`](DECISIONS.md)).

### Esiti di M1 in breve

| Prova | Esito | Conseguenza per le milestone |
|---|---|---|
| 1 — Mappa vettoriale OpenFreeMap | Funziona con limiti | M4 usa `vector_map_tiles` 9 beta in modalità `raster`; sul telefono vero (18/12/2026) 77 fps in spostamento e 100 in zoom, con qualche scatto (PRD 16.3, Prova 1 bis) |
| 2 — Mappa offline | Funziona con limiti | Formato locale e download per regioni rimandati alla Fase 2 (F2.8) |
| 3 — Percorsi Valhalla e altitudine | Funziona con limiti | M4 controlla il risultato di ogni "evita" e avvisa se non è rispettato |
| 4 — Google Drive tra due account | Limiti pesanti | Google Drive solo per sync personale e backup, solo su desktop (M6); per i gruppi altri spazi (Fase 2) |
| 5 — Notifiche su Windows e Linux | Funziona con limiti | Windows vuole una voce nel menu Start; Linux notifica solo con l'app aperta |

### Funzionalità della Fase 1

| Codice | Funzionalità | Milestone |
|---|---|---|
| F1.1 | Creazione del viaggio | M3 (destinazioni con la ricerca: M4) |
| F1.2 | Giorni e tappe | M3 (alloggio della notte: M5) |
| F1.3 | Orari automatici e avvisi | M3 |
| F1.4 | Tratte e mezzi | M4 |
| F1.5 | Percorsi con preferenze | M4 |
| F1.6 | Alternative (piani A, B, C, D) | M3 (tappe), M4 (tratte) |
| F1.7 | Mappa | M4 |
| F1.8 | Biglietti e allegati | M5 |
| F1.9 | Prenotazioni (inserimento manuale) | M5 |
| F1.10 | Budget e spese (personali) | M5 |
| F1.11 | Meteo | M5 |
| F1.12 | Apri nel navigatore | M4 |
| F1.13 | Spazio di sincronizzazione personale e backup | M6 |
| F1.14 | Esporta in PDF | M6 |
| F1.15 | Impostazioni di base | M6 |

## Fasi successive

Le milestone delle Fasi 2–4 si definiscono alla fine della Fase 1 (PRD 15.3) e si aggiungono qui. Fino ad allora esiste solo l'impalcatura, e le loro schermate segnaposto si vedono **solo nelle build di debug**.

### Fase 2 — Gruppo e strada (versione 2.x)

| Codice | Funzionalità | Schermate | Stato |
|---|---|---|---|
| F2.1 | Collaborazione (e Itinerea Sync Server) | S13 | Da fare |
| F2.2 | Spese di gruppo | S08, S09 | Da fare |
| F2.3 | Import automatico delle prenotazioni | S12 | Da fare |
| F2.4 | Mezzi pubblici | S05 | Da fare |
| F2.5 | Veicolo | S14 | Da fare |
| F2.6 | Carburante, ricarica e soste | S05, S06 | Da fare |
| F2.7 | Bagni, campeggi e notti in auto | S06 | Da fare |
| F2.8 | Mappe e luoghi offline | S15 | Da fare |
| F2.9 | Notifiche configurabili | S16 | Da fare |

### Fase 3 — Consigli e costi (versione 3.x)

| Codice | Funzionalità | Schermate | Stato |
|---|---|---|---|
| F3.1 | Assistente di pianificazione | S17 | Da fare |
| F3.2 | Hotel | S06 | Da fare |
| F3.3 | Pedaggi | S05 | Da fare |
| F3.4 | Percorso panoramico | S05, S07 | Da fare |

### Fase 4 — Gioco e condivisione (versione 4.x)

| Codice | Funzionalità | Schermate | Stato |
|---|---|---|---|
| F4.1 | Badge | S18 | Da fare |
| F4.2 | Punti viaggio, shop e profilo | S18 | Da fare |
| F4.3 | Itinerari condivisi | S19 | Da fare |
| F4.4 | Valutazioni dei luoghi | S04 | Da fare |
| F4.5 | Altre lingue europee | — | Da fare |

## Cose da sistemare prima di certe milestone

L'elenco completo, con il motivo di ognuna, è nei **punti aperti** di [`DECISIONS.md`](DECISIONS.md). Qui solo le scadenze.

| Entro | Che cosa |
|---|---|
| Prime issue | Creare nel repository le etichette usate dai modelli di issue |
| Milestone che introduce le notifiche | Scrivere in CONTRIBUTING il requisito C++ ATL per compilare su Windows; risolvere il clic sulla notifica |
| M6 (F1.13) | Provare Google Drive tra due dispositivi dello stesso account; registrare il client OAuth definitivo; verificare con un test che un dettaglio aperto si chiuda quando una modifica sincronizzata ne sposta o elimina la tappa |
| M6 (F1.13) | **Backup e sincronizzazione escludono ciò che in `MetaRows` è del dispositivo:** le bozze dei percorsi e la scelta del navigatore (F1.12). Un backup che copiasse il file del database le porterebbe con sé. Criterio in PRD F1.13, con un test |
| M6 (F1.13) | Con i backup di Itinerea pronti, valutare se riammettere il passaggio diretto dei dati tra telefoni Android, con un nuovo ID del dispositivo (PRD 4.3) |
| M6 (F1.15) | Quando le impostazioni si salvano, valutare se ricordare i livelli della mappa accesi |
| Beta (M6), **passo 1 di M6** | Nuovo servizio per la ricerca delle tappe e modo di cambiare servizio senza aggiornare l'app (R17, R18): **senza, la beta non esce**. Prima, la risposta di Transitous (testo pronto in DECISIONS, lo invia l'utente) |
| M6 (F1.13) | Rivedere le pagine che aspettano la fine di un salvataggio: se non finisse mai, resterebbero bloccate |
| M6 (F1.13) | Decidere se basta che, tra due modifiche offline delle destinazioni, vinca l'ultima |
| Beta (M6) | Email di contatto pubblica del progetto; avviso su GitHub Discussions di Valhalla; chiedere a OpenFreeMap se un'app può tenere le tile già viste (30 giorni, 100 MB; il testo è pronto in PRD 5.6); misurare la mappa su un PC Linux con scheda grafica (un tester lancia la misura automatica del prototipo 1); quando la CI compila la release, controllare anche su quell'APK che il backup di Android sia spento |
| 1.0 (M7) | Contatto privato per il codice di condotta |
| Inizio della Fase 2 | Provare OneDrive e Dropbox con due account; scegliere la tecnologia del Sync Server; scegliere il formato delle mappe offline; confermare che i luoghi arrivano con le mappe offline, senza un pacchetto a parte; chiedere a OpenFreeMap degli estratti regionali |
| Inizio di F2.8 | Riconsiderare `maplibre` solo se: User-Agent impostabile, riserva per i PC senza Vulkan, compilazione dal sorgente provata; provare `flutter_map_vector_tiles` come la Prova 1 (telefono, stili OpenFreeMap online e offline); ricontrollare Mapigrade |
| Inizio di F2.6, F2.7 e F3.4 | Scegliere la fonte dei luoghi dove le tile della mappa non bastano (Overpass non si usa) |
| Fase 3 (F3.3) | Licenza delle tabelle dei pedaggi; dati sulle vignette per paese |
