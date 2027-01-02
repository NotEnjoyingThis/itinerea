# Itinerea — Stile e design

> **Stato:** **approvato dall'utente il 14/11/2026** (domanda **D2** del PRD), dopo una revisione che ha reso evidenti le tratte e la modifica del percorso. L'app lo usa da M3 (`app/lib/core/theme/app_theme.dart`).
> **Riferimento:** Wanderlog (lista + mappa affiancate), da rendere più snello, moderno e veloce (PRD 7.1).
> **Vincoli:** tema chiaro e scuro (T5), accessibilità (T7), layout adattivo (T8), niente login, numero di tocchi dei flussi FL1–FL9 (PRD 7.5).

## 1. Principi

**Cosa teniamo di Wanderlog:** la lista del giorno accanto alla mappa; la giornata letta come una linea del tempo (tappa, tratta, tappa); la mappa che segue ciò che si seleziona nella lista.

**Cosa togliamo:** le card grandi con foto per ogni tappa, i banner, i consigli sponsorizzati, i menu a più livelli, le schermate intermedie. Una tappa è **una riga**, non una card.

**Cosa cambia:**

1. **L'orario è il protagonista.** Ogni riga inizia con l'ora, in cifre allineate. Chi è in viaggio cerca prima "quando", poi "cosa".
2. **La mappa ha i colori, l'interfaccia no.** Superfici neutre e un solo colore di accento: così il percorso e i segnaposto risaltano sulla mappa e gli avvisi risaltano nella lista.
3. **Bordi sottili al posto delle ombre.** Meno livelli visivi, disegno più veloce sui telefoni di fascia media (T2).
4. **Onestà visibile.** Un dato stimato o vecchio ha sempre la sua etichetta accanto, con lo stesso aspetto ovunque (T4).
5. **Tutto a portata di pollice.** Su telefono le azioni stanno in basso; i dettagli si aprono in un pannello e si chiudono con un gesto.

## 2. Colori

Un accento verde-petrolio, neutri leggermente virati verso lo stesso verde, colori semantici separati dall'accento. Il percorso sulla mappa usa un colore a parte (lampone), scelto perché non si confonde con acqua, parchi e strade dello stile OpenFreeMap.

| Ruolo | Chiaro | Scuro | Uso |
|---|---|---|---|
| Sfondo | `#F6F8F7` | `#0F1513` | Fondo dell'app |
| Superficie | `#FFFFFF` | `#182120` | Liste, pannelli, barre |
| Superficie 2 | `#EEF2F0` | `#212C2A` | Riga selezionata, campi |
| Testo | `#14201D` | `#E6EEEB` | Testo principale |
| Testo secondario | `#55645F` | `#9FB0AA` | Durate, note, etichette |
| Divisore | `#DCE3E0` | `#2B3735` | Linee decorative |
| Bordo dei controlli | `#7F8F8A` | `#70807B` | Campi, pulsanti con bordo |
| **Accento** | `#0B6E63` | `#6FD6C6` | Azioni principali, selezione, orario "adesso" |
| Su accento | `#FFFFFF` | `#00382F` | Testo sopra l'accento |
| Accento tenue | `#D5EEE9` (testo `#0A4F47`) | `#12403A` (testo `#B5ECE2`) | Chip attivi, piano selezionato |
| **Percorso** | `#C2255C` | `#FF7AA8` | Percorso attivo sulla mappa |
| Percorso alternativo | `#7F8F8A` | `#70807B` | Percorsi non scelti |
| Avviso | `#9A4F00` su `#FFE9CC` | `#FFB95C` su `#4A2E00` | Orari stretti, chiusure, ritardi |
| Errore | `#B3261E` | `#FFB4AB` | Errori, sovrapposizioni |
| Errore tenue | `#F9DEDC` (testo `#8C1D18`) | `#8C1D18` (testo `#F9DEDC`) | Il colore del testo è anche quello di bordo, etichetta e icona di un campo in errore con il puntatore sopra |
| Offline / dato salvato | `#3F5B74` | `#9DBAD3` | "Offline – aggiornato il…" |
| Fatto | `#23703F` | `#86D6A2` | Tappa visitata, spesa saldata |

**Contrasto verificato** (formula WCAG 2.1, calcolato per ogni coppia):

| Coppia | Chiaro | Scuro | Minimo |
|---|---|---|---|
| Testo su sfondo | 15,7 | 15,7 | 4,5 |
| Testo su superficie | 16,8 | 13,9 | 4,5 |
| Testo secondario su superficie | 6,2 | 7,3 | 4,5 |
| Accento su superficie | 6,1 | 9,5 | 4,5 |
| Testo su accento | 6,1 | 7,5 | 4,5 |
| Testo su accento tenue | 7,8 | 8,8 | 4,5 |
| Avviso su superficie | 6,0 | 9,7 | 4,5 |
| Errore su superficie | 6,5 | 9,7 | 4,5 |
| Campo in errore con il puntatore sopra, su superficie | 9,1 | 12,9 | 4,5 |
| Testo su errore tenue | 7,2 | 7,2 | 4,5 |
| Offline su superficie | 7,1 | 8,1 | 4,5 |
| Fatto su superficie | 6,1 | 9,5 | 4,5 |
| Percorso sul terreno della mappa | 4,9 | 6,5 | 3 |
| Bordo dei controlli su superficie | 3,4 | 4,0 | 3 |

**Colori dei partecipanti** (PRD 8.3, `Participant.color`), otto tinte distinguibili anche in scala di grigi grazie a un'iniziale sempre visibile: `#0B6E63`, `#C2255C`, `#3F5BD9`, `#9A4F00`, `#7A3FB8`, `#23703F`, `#B3261E`, `#44617A`. Il colore non è mai l'unico modo per distinguere due persone.

## 3. Tipografia

Due famiglie con licenza libera (SIL Open Font License 1.1), **incluse nell'app come file**: nessun download a runtime, nessuna richiesta a servizi esterni.

| Ruolo | Font | Perché |
|---|---|---|
| Testo, numeri, etichette | **Inter** | Molto leggibile a corpi piccoli; ha le cifre a larghezza fissa, indispensabili per allineare orari e importi |
| Titoli (nome del viaggio, intestazione del giorno) | **Manrope** | Più carattere di Inter, forme aperte; usato con parsimonia |

| Stile | Font e peso | Dimensione / interlinea |
|---|---|---|
| Titolo del viaggio | Manrope 700 | 24 / 30 |
| Intestazione del giorno | Manrope 700 | 20 / 26 |
| Titolo di pannello | Manrope 600 | 17 / 24 |
| Nome della tappa | Inter 600 | 16 / 22 |
| Testo | Inter 400 | 15 / 22 |
| Orario | Inter 600, cifre a larghezza fissa | 15 / 22 |
| Secondario (durate, note) | Inter 400 | 13 / 18 |
| Etichetta (chip, "Stima") | Inter 500 | 12 / 16 |

Le dimensioni seguono l'impostazione di sistema fino al 200%: le righe crescono in altezza, il testo va a capo, niente viene tagliato. **Unica eccezione (decisione dell'utente, 23/12/2026): i pulsanti "Naviga: …"** della card "Oggi" stanno su una riga e accorciano il nome della tappa ("Naviga: Galleria degli Uff…"), mai la parola "Naviga". Il nome intero è nella riga sopra, che va a capo, e gli screen reader lo leggono anche sul pulsante. Niente maiuscolo per le etichette: le parole intere si leggono meglio e si traducono meglio.

**Deciso con l'approvazione (14/11/2026):** si usano entrambe le famiglie. Due famiglie pesano più di una (ordine di grandezza: qualche centinaio di KB ciascuna): il peso reale si misura quando i file entrano nell'app, includendo solo i pesi usati.

**Come entrano nell'app (14/11/2026):** come file in `app/assets/fonts/` (caratteri variabili, un file per famiglia), **mai con il pacchetto `google_fonts`**, che li scaricherebbe a runtime. Il testo della licenza OFL di ciascuno sta accanto ai file ed è registrato nell'app (`LicenseRegistry`), così compare nella pagina delle licenze. Pesi usati: 400, 500 e 600 per Inter; 600 e 700 per Manrope. Peso aggiunto all'app: 877 KB (Inter) più 165 KB (Manrope).

## 4. Spaziature e forme

- **Griglia a passi di 4 px.** Spazi usati: 4, 8, 12, 16, 24, 32.
- **Margine laterale:** 16 px su telefono, 24 px su tablet e desktop.
- **Altezza minima di una riga toccabile:** 56 px (area toccabile minima 48 × 48).
- **Angoli:** 8 px per chip e campi, 12 px per pannelli e card, 20 px per gli angoli superiori del pannello dal basso, cerchio per il pulsante "+".
- **Elevazione:** nessuna ombra nelle liste. Ombra solo per ciò che galleggia davvero: pulsante "+", pannello dal basso, menu.

## 5. Icone

**Material Icons**, variante arrotondata (Apache-2.0), già incluse in Flutter: nessuna dipendenza nuova. Tratto pieno a 24 px; 20 px dentro i chip.

| Gruppo | Icone |
|---|---|
| Mezzi | a piedi, auto, moto, bici, bus, treno, metro, tram, traghetto, aereo |
| Tappe speciali | rifornimento, ricarica, sosta |
| Categorie di spesa | alloggio, trasporti, cibo, attività, carburante, pedaggi, acquisti, altro |
| Prenotazioni | volo, treno, bus, traghetto, alloggio, attrazione, noleggio, ristorante |
| Stato | biglietto allegato, alternative, visitata, offline, avviso |

Un'icona non compare mai da sola quando il significato non è ovvio: ha un testo accanto o un'etichetta per i lettori di schermo.

## 6. Componenti

- **Riga della tappa.** A sinistra l'orario (colonna di larghezza fissa), poi nome e una riga secondaria (durata, costo stimato, nota breve); a destra gli indicatori: biglietto, alternative, avviso. Un lucchetto piccolo accanto all'orario quando è fissato (`timeFixed`). Tappa visitata: segno di spunta e testo secondario.
- **Riga della tratta.** Sta sulla linea verticale che unisce due tappe: icona del mezzo, durata, distanza. È più leggera di una tappa ma alta 48 px e **chiaramente toccabile**: a destra ha sempre una freccia, e toccandola si apre il dettaglio della tratta (S05). Le tratte in auto, moto o bici hanno in più il pulsante **"Percorso"**, che porta direttamente alla modifica del percorso (S07): FL7 scende da 3 a 2 tocchi più il trascinamento. Se la durata è inserita a mano o stimata, porta l'etichetta. **In M4, passo 2:** senza distanza né pulsante "Percorso"; se manca la durata dice "Durata da inserire", se il mezzo è da scegliere "Scegli il mezzo", per i mezzi con orario "Parte alle 10:30". Tempo libero e avvisi della tratta stanno nella sua riga. La tratta fa parte della tappa a cui porta: trascinando la tappa si sposta con lei. **Dal passo 3 (17/12/2026):** la durata calcolata è una stima, "≈ 1 h 11 · 80 km", che gli screen reader leggono "circa 1 h 11, 80 km"; durante il calcolo "Calcolo del percorso…", senza un percorso che vale "Da calcolare" o "Da ricalcolare". Un calcolo di più di 180 giorni ha l'etichetta tratteggiata "Calcolato il 12 mar 2026". Lo sterrato e gli errori del servizio sono avvisi della riga ("300 m di sterrato"), gli errori solo se la tratta non ha una durata che conta. **Dal passo 3, seconda parte (18/12/2026):** dopo la stima di un percorso con curve, in testo secondario, quanto costa ("+1 h 21 min rispetto al più veloce"); tra gli avvisi della riga anche le strade usate nonostante un "evita" ("Usa comunque l'autostrada (12 km)") e "Percorso con curve non disponibile: questo è il più veloce". **Dal passo 5 (22/12/2026)** c'è il pulsante "Percorso", in auto, in moto e in bici, quando entrambe le tappe hanno un luogo. Sta tra i fatti e la freccia, separato dal resto della riga: gli screen reader leggono "Modifica il percorso da Firenze a Siena". In una riga stretta per il testo grande va sotto i fatti. **Con delle alternative (22/12/2026)** dopo i fatti c'è il chip "+1" (vedi "Indicatore dei piani A–D"): segue la durata e, dove non c'è spazio, va a capo sotto. Accanto a "Percorso" avrebbe spezzato in due la durata su un telefono da 390 px.
- **Legenda delle stime.** In fondo al giorno, solo se il giorno ha durate calcolate, una riga in testo secondario piccolo: "≈ stima di Valhalla (FOSSGIS), senza traffico"; gli screen reader leggono che le durate indicate con "circa" sono stime di Valhalla (FOSSGIS), senza traffico. Spiega il simbolo senza chiedere tocchi: una spiegazione "al primo tocco" tornerebbe a ogni avvio finché le impostazioni non si salvano (M6). Decisa il 17/12/2026.
- **Pannello della tratta (S05).** Titolo "da → a", mezzo, durata e distanza; preferenze del percorso come chip (evita autostrade, pedaggi, sterrato…); i piani A–D dal pulsante "Alternative"; due azioni grandi: **"Modifica percorso"** (principale) e "Apri nel navigatore". Sulla mappa il percorso attivo è color lampone, gli alternativi grigi a linea continua sottile (il tratteggio vuol dire "in linea d'aria"), i punti trascinabili sono cerchi bianchi con bordo lampone (S07, sotto). **In M4, passo 2:** titolo, i 12 mezzi come chip con il predefinito indicato sotto ("Predefinito per questo giorno: A piedi"), durata in ore e minuti, partenza per i mezzi con orario. Sul telefono "Ripristina", dopo un cambio di mezzo, compare in fondo al foglio, che resta aperto: dietro il foglio non si vedrebbe (dal 24/12/2026 vale per ogni messaggio e anche per il dettaglio di una tappa, vedi "Messaggi"). **Dal passo 3:** sotto i mezzi, per a piedi, auto, moto e bici, la sezione "Percorso": distanza, durata calcolata, sterrato, fonte e data ("Stima di Valhalla (FOSSGIS), calcolata il …") e "© OpenStreetMap contributors"; durante il calcolo un indicatore piccolo con "Calcolo del percorso…". Gli errori sono avvisi con "Riprova", e lo è anche il motivo per cui la tratta aspetta: senza connessione, o con il servizio occupato (02/01/2027). "Ricalcola" c'è per un percorso vecchio o modificato a mano, "Usa quella calcolata" quando c'è una durata a mano. **Dal passo 3, seconda parte (18/12/2026):** in "Percorso", sotto la durata, "+1 h 21 min rispetto al più veloce" per un percorso con curve, gli avvisi "Usa comunque …" e, se il percorso con curve non c'è, l'avviso con "Riprova con curve". Sotto, per auto e moto, la sezione "Preferenze di percorso": "Più veloce" e "Con curve" come chip a scelta singola (in auto "Con curve" è disattivato, con la nota "Con curve: per ora solo in moto"), poi "Evita autostrade", "Evita pedaggi" ed "Evita traghetti" come chip con la spunta. Sotto ancora, in testo secondario, "Come il viaggio"; quando la tratta ha le sue, "Solo per questa tratta" con il pulsante "Come il viaggio". Ogni tocco salva subito, come il resto del pannello. **Dal passo 5 (22/12/2026):** "Modifica percorso" è il pulsante principale della sezione "Percorso", anche a piedi. Un percorso modificato ha l'etichetta tratteggiata "Modificato a mano" e accanto "2 punti di passaggio". Se non vale più, al posto delle cifre c'è una frase che dice perché, con "Ricalcola" (perde i punti) e "Modifica percorso" (li tiene). **Con delle alternative (22/12/2026)** sopra il titolo c'è "Piano B", piccolo, in testo secondario, come per le tappe. Il pulsante "Alternative (2)" sta dopo le preferenze di percorso, prima della durata; c'è anche senza alternative, e allora dice solo "Alternative". **Dal passo 7 (23/12/2026):** "Apri nel navigatore" è un pulsante con il bordo sotto la sezione "Percorso", per tutti i mezzi; quando non si può usare è spento e il motivo sta sotto.
- **Foglio "Alternative" di una tratta (22/12/2026).** Come il foglio "Piani" delle tappe, con "Firenze → Siena" sotto il titolo: una riga per piano con la lettera in un cerchio, il mezzo e "Piano B · In uso · ≈ 1 h 11 min · 80 km", seguito dalle etichette di onestà. Il piano in uso ha l'accento tenue e la spunta, gli altri il cestino. "Aggiungi un'alternativa" apre i 12 mezzi come chip, gli stessi del dettaglio. Se l'alternativa non si salva, questo foglio resta aperto con una riga di avviso in fondo (24/12/2026).
- **Modifica del percorso (S07, dal 22/12/2026).** Sulla mappa: il percorso color lampone, le due tappe con il loro numero nel giorno, i **punti di passaggio** (cerchi bianchi con bordo lampone, 22 px) e, a metà di ogni tratto, le **maniglie** (16 px, semitrasparenti): dicono che la linea si può tirare senza sembrare punti già messi. Una maniglia troppo vicina a una tappa o a un punto non si vede finché non si ingrandisce la mappa; con 10 punti spariscono tutte. Il punto trascinato cresce a 28 px e due linee tratteggiate lo uniscono ai vicini; dal rilascio fino al percorso nuovo tutta la linea è tratteggiata, da un punto all'altro. Punti e maniglie hanno un'area toccabile di 48 px.
  - **Chi non trascina** tocca la mappa e sceglie "Passa da qui", una scheda con la sua × accanto a un segno chiaro come una maniglia; oppure usa il **mirino** al centro, con "Aggiungi punto qui" in basso. Il mirino è scuro con un bordo chiaro, perché si legga su ogni mappa.
  - **Il pannello:** titolo "Firenze → Siena" con la × (e sopra "Piano B", se la tratta ha alternative: è il piano che "Salva" cambia), mezzo, stima, avvisi, numero dei punti con "Ripristina il percorso proposto", una riga d'aiuto, le preferenze, la fonte. In fondo, sempre visibili, "Annulla ultima modifica", "Salva come alternativa" e, a destra, "Salva", il solo pulsante pieno. Con il testo grande su uno schermo piccolo i tre pulsanti occuperebbero il pannello: allora scorrono con il resto, in fondo.
  - **Se il percorso non si salva (24/12/2026)** una riga di avviso compare subito sopra i pulsanti, fuori dalla parte che scorre, quindi si vede sempre. Quando i pulsanti scorrono con il resto sta in cima al pannello. Resta finché il salvataggio riesce o si cambia qualcosa. Sopra la mappa non compare nessun messaggio.
  - **Modifiche riprese (27/12/2026).** Se l'app si era chiusa prima di "Salva", sopra la stima c'è la riga "Modifiche non salvate dell'ultima volta. Il viaggio non è cambiato.", e il pulsante che annulla dice dove si torna: "Torna al percorso salvato" o "Annulla le modifiche". Nella Home una card in cima all'elenco, prima di "In viaggio oggi", dice di quale tratta si tratta, con "Riprendi" e la × dei messaggi. Con il testo grande "Riprendi" va sotto le parole.
  - **I percorsi degli altri piani** sono linee grigie sottili sotto quello che si modifica. L'inquadratura segue solo quest'ultimo.
  - **Senza un percorso calcolato** le linee tra i punti sono tratteggiate, in linea d'aria, con la stessa legenda della mappa del viaggio, e "Salva" è spento.
- **Preferenze di percorso del viaggio.** Dal menu del viaggio, accanto a "Modifica date" e "Fuso orario del viaggio", si apre dal basso un foglio: titolo, la nota "Per le tratte in auto e in moto. I loro percorsi si ricalcolano quando apri il loro giorno.", tre interruttori (evita autostrade, pedaggi, traghetti) che si salvano subito e, in testo secondario, due note: sono preferenze e non divieti, e il percorso con curve si sceglie tratta per tratta, in moto. Dal passo 3 di M4, seconda parte (18/12/2026). Se una scelta non si salva l'interruttore torna com'era, e in fondo al foglio una riga di avviso lo dice (24/12/2026).
- **Destinazioni del viaggio (F1.1, 24/12/2026).** Lo stesso elenco nel passo 2 di "Nuovo viaggio" e nella pagina "Destinazioni", dal menu del viaggio. Una riga per destinazione: a sinistra il segnaposto, o la matita se è solo un nome; nome e, sotto, indirizzo in testo secondario oppure "Solo il nome, senza posizione"; a destra la maniglia (se sono almeno due) e la ×. Una destinazione di solo nome ha sotto il pulsante "Cerca il luogo".
  - **Il campo** sta sotto l'elenco, con "Cerca" al suo interno e l'aiuto "Una alla volta. Facoltativa: va bene anche solo il nome.". I risultati compaiono sotto il campo, o sotto la riga di "Cerca il luogo", con lo stesso aspetto di quelli delle tappe e "© OpenStreetMap contributors"; la tastiera si chiude per lasciarli vedere. Sotto il nome di una zona ampia, su una riga sua prima dell'indirizzo, c'è scritto che cos'è: "Provincia o contea", "Regione o stato", "Isola" o "Nazione" (31/12/2026); lo stesso cercando una tappa. Durante la ricerca una barra sottile sta dove compariranno i risultati, e "Cerca" è spento; se intanto il testo cambia, la barra resta finché la richiesta finisce, così si capisce perché "Cerca" è spento. Se si toglie o si sposta la riga che si stava cercando, la barra passa sotto il campo. "Aggiungi solo il nome" sta sotto i risultati.
  - **"Ripristina"** sparisce dopo 10 secondi, perché coprirebbe la fine del modulo; con uno screen reader resta. In "Nuovo viaggio" se ne va insieme alla pagina. Per il resto valgono le regole dei "Messaggi", sotto.
  - Quando compaiono i luoghi, gli screen reader dicono quanti sono, anche nella ricerca delle tappe.
- **Pulsante "+".** In basso a destra su telefono, in fondo alla colonna del giorno su desktop. Toccandolo si aprono tre scelte: Tappa, Spesa, Prenotazione (PRD 7.1, FL1 e FL3 restano a 3 tocchi). **In M3 esiste solo la tappa**: il "+" apre direttamente "Aggiungi tappa"; il menu a tre scelte arriva con spese e prenotazioni (M5).
- **Intestazione del giorno.** Nome del giorno ("Giorno 3 · ven 14 mar", oppure "Giorno 3" senza date), menu "⋯" del giorno e, sotto, una riga di **fatti** brevi, ciascuno icona più poche parole, che va a capo quando serve: tipo di viaggio (solo nei giorni roadtrip), fuso orario (solo se diverso da quello del dispositivo) e, da M5, meteo e **alloggio della notte**. Se l'alloggio manca il fatto dice "Alloggio da decidere" con un tocco per aggiungerlo, mai come avviso. L'intestazione **scorre insieme alle tappe**: su un telefono piccolo con il testo ingrandito, ferma, occuperebbe metà schermo. **Dal passo 3 di M4** un fatto dice quando i percorsi non si calcolano per la connessione o per il servizio occupato, con "Riprova" sotto.
- **Pannello di dettaglio.** Dal basso su telefono (metà schermo, trascinabile a schermo intero); laterale su tablet e desktop, accanto alla colonna del giorno, nello spazio che da M4 occupa la mappa (quindi sopra la mappa), per tutta l'altezza. La mappa sposta l'inquadratura a destra del pannello, perché le tappe non restino coperte; se il pannello copre quasi tutta la mappa, non se ne tiene conto. Si chiude con un gesto, con la X o con Esc; su tablet e desktop anche con un clic sulla mappa vuota (29/12/2026). Su tablet e desktop resta aperto **finché c'è quello che mostra**: si chiude da solo quando la tappa lascia il giorno (spostata o eliminata, in qualunque modo) o quando un riordino separa le due tappe di una tratta, così non resta mai aperto e vuoto. Annullando "Sposta a…" resta aperto; "Ripristina" lo riporta insieme alla tappa. **Non ha un pulsante "Salva"**: ogni campo si salva quando l'utente ha finito (tasto "fatto" della tastiera, uscita dal campo o chiusura del pannello, in qualunque modo) e una sola volta; i valori non validi restano nel campo con il motivo sotto, senza salvare. **Dal 24/12/2026** anche il foglio del telefono si chiude da solo quando il giorno non ha più la sua tappa o la sua tratta.
  - **Un campo che non si può salvare** tiene il testo, con il bordo rosso e sotto "Non sono riuscito a salvare la modifica." con "Riprova"; con il testo grande il pulsante va sotto la frase. Il resto del pannello mostra i dati salvati. Bordo e frase spariscono appena il testo è salvato.
  - **"Uscire senza salvare?"** è lo stesso dialogo di S07, con sotto "Quello che hai scritto non è stato salvato.". Compare solo se resta un testo che non si può salvare, e una volta sola (PRD 9.5). "Continua a modificare" è il pulsante pieno, perché è la scelta che non perde nulla.
- **Messaggi (24/12/2026).** In fondo allo schermo, uno alla volta; sul telefono anche in fondo al foglio del dettaglio aperto, che altrimenti li coprirebbe.
  - **Ordine:** un errore o una notizia prende subito il posto di quello che c'è, per 4 secondi o fino alla modifica successiva; poi torna l'ultimo "Ripristina" ancora valido. "Ripristina" resta finché non lo si chiude o non ne arriva un altro. Dove copre qualcosa che serve (i crediti della mappa, la fine del modulo delle destinazioni) sparisce dopo 10 secondi, ma con uno screen reader resta. Aprendo la scheda di un luogo sulla mappa se ne va, perché ne coprirebbe i pulsanti.
  - **La ×** in ogni messaggio lo chiude e basta: non ripristina nulla. Area di 48 × 48 px anche sul desktop, etichetta "Chiudi il messaggio". Con un testo lungo il pulsante dell'azione va sotto le parole.
  - **Spazio:** nelle pagine con i pulsanti in fondo ("Modifica date", "Nuovo viaggio") i messaggi stanno sopra i pulsanti. Elenchi e dettagli hanno in fondo 120 px liberi, che crescono con il testo: bastano a un messaggio con un nome di quasi 60 caratteri, anche su uno schermo largo 320 px (misurato). Così, scorrendo, l'ultima voce si raggiunge anche con un "Ripristina" a schermo.
  - **Una riga al posto del messaggio** dove il messaggio non si vedrebbe, o coprirebbe la mappa: "Aggiungi tappa", il mezzo di un'alternativa, le preferenze di percorso del viaggio, S07. Gli screen reader la leggono da soli a ogni tentativo non riuscito.
  - Nel codice un solo file mostra i messaggi, `core/widgets/messages.dart`, e un test lo controlla.
- **Eliminare e riordinare una tappa.** Il **trascinamento** parte dalla maniglia a destra della riga; la **pressione prolungata** sulla riga apre "Sposta a…" ed "Elimina" (FL9). Eliminare non chiede conferma: compare un messaggio con **"Ripristina"**, che rimette la tappa dov'era (PRD 9.5).
  - **Sul desktop (dal passo 4 di M4)** la riga si trascina anche con il mouse su un giorno della colonna a sinistra (FL9 senza tocchi). Il nome della tappa segue il puntatore su una scheda sollevata, come una riga che si riordina (§4); la riga resta al suo posto, sbiadita. Il giorno sotto il puntatore si evidenzia con un fondo neutro e un bordo nel colore primario, non con l'accento del giorno aperto, perché non sembri selezionato. Il giorno aperto non si evidenzia: lasciarci la tappa non cambia niente. Al rilascio la tappa va in fondo a quel giorno e il giorno aperto resta lo stesso. La maniglia continua a riordinare; un dito o una penna scorrono l'elenco. Sui tablet, con i giorni come chip in alto, si usa "Sposta a…".
- **Etichette di onestà (T4).** Un chip con bordo tratteggiato e testo secondario: "Stima", "Inserito a mano", "Diverso da OpenStreetMap" (sotto orari, telefono e sito di una tappa), "Orari salvati il 12/03". Stesso aspetto in tutta l'app. Per i dati offline il chip usa il colore "Offline".
- **Indicatore dei piani A–D.** Un chip "+2" con l'icona delle **due frecce di scambio** sulla riga della tappa; toccandolo si apre l'elenco dei piani e il piano attivo ha l'accento tenue (FL2 resta a 2 tocchi). Non si usa un'icona a forma di biforcazione, che farebbe pensare al percorso: i piani alternativi di una tappa e i percorsi alternativi di una tratta sono due cose diverse e hanno segni diversi. **Sulla riga della tratta (22/12/2026)** il chip "+1" ha proprio la biforcazione (`alt_route`), e gli screen reader leggono "1 alternativa, cambia percorso".
- **Card "Oggi": "Naviga" (F1.12, dal passo 7 di M4, 23/12/2026).** Sotto la prossima tappa, un pulsante pieno tenue "Naviga: Uffizi" con l'icona della freccia e, attaccata, una freccia ▾ che cambia app. Con una tappa in corso i pulsanti sono due, uno per quella e uno per la successiva, con la riga "Poi: Pranzo alle 12:10". Se non ci stanno affiancati vanno uno sotto l'altro. Con il testo oltre il 130% il pulsante perde l'icona, per lasciare posto al nome. Una tappa senza posizione ha una frase in testo secondario al posto del pulsante.
- **Foglio "Apri in…" (F1.12, 23/12/2026).** Dal basso, uguale per una tappa, una tratta e un giorno. Titolo, che cosa si apre e, per una tappa, per che cosa vale la scelta ("Per auto e moto, su questo dispositivo"). Poi le app in ordine alfabetico, tutte con la stessa icona di una mappa: niente loghi, che sono marchi, e nessuna in evidenza. Sotto ogni nome, in testo secondario, che cosa riceve; un'app spenta resta leggibile, con il motivo. Se il percorso ha più parti, il tocco sull'app mostra il loro elenco nello stesso foglio ("1. Uffizi → Pranzo"), con una spunta su quelle già aperte e "Tutte le app" per tornare indietro. Un'apertura fallita è un avviso in cima al foglio, non un messaggio in fondo allo schermo, che resterebbe coperto.
- **Contatti che si aprono (F1.12, 23/12/2026).** Dentro il campo del telefono e del sito, e accanto a ogni link, un'icona: la cornetta o la freccia che esce dal riquadro. Lo stesso nella scheda di un luogo sulla mappa. L'etichetta dice che cosa si apre ("Apri nel telefono: +39055294883"). Su Windows, macOS e Linux la cornetta apre un piccolo menu (02/01/2027): "Copia +39055294883" e "Chiama +39055294883", per ogni numero.
- **Orari di apertura in parole (02/01/2027).** Testo normale, una riga per regola: "lun–dom: 09:00–19:00", "festivi: chiuso". Nella scheda di un luogo sulla mappa prendono il posto del formato di OpenStreetMap; nel dettaglio di una tappa stanno sotto il campo, allineati al suo testo. Se l'app non capisce gli orari, la scheda li mostra come sono scritti e sotto il campo non c'è niente.
- **Avvisi del giorno.** Una fascia in cima alla lista con il colore "Avviso": una frase, un'azione ("Mostra", "Sistema"). **Arriva in M5** con meteo e prenotazioni (deciso il 05/12/2026); fino ad allora gli avvisi stanno nelle righe delle tappe, nel loro dettaglio e nella card "Oggi".
- **Segnaposti della mappa (S06, da M4).** Per il giorno aperto: pillole color lampone con il numero della tappa, nell'ordine della lista, con un bordo del colore della superficie. Una tappa senza posizione lascia libero il suo numero. Nella vista del viaggio gli altri giorni hanno punti piccoli e grigi (colore `outline`), senza numero. Ogni segnaposto ha un'area toccabile di almeno 48 dp. Quando due aree si sovrappongono allo zoom attuale, i segnaposti si uniscono in una sola pillola: "1, 2", oltre tre "1, 2, 3 +2", per gli altri giorni il numero di tappe. Le tappe nello stesso punto restano sempre unite. Toccando un segnaposto unito si sceglie la tappa: "Quale tappa?" in un foglio dal basso sul telefono, un menu sul desktop. Il segnaposto della tappa aperta è più grande, con un'ombra.
- **Linee delle tratte sulla mappa.** Un percorso salvato del giorno aperto è una linea piena color lampone (5 px, con un bordo del colore della superficie che la stacca dalle strade); la tratta aperta è più spessa (7 px). Una tratta senza un percorso da disegnare è una linea grigia tratteggiata in linea d'aria, spiegata dalla legenda "Tratteggio: in linea d'aria, non la strada" (T4). Gli altri giorni nella vista del viaggio hanno linee grigie sottili (3 px). Con una tratta aperta, nella vista del giorno, hanno lo stesso aspetto i percorsi salvati dei suoi altri piani, sotto quello in uso (22/12/2026): le due cose non si vedono mai insieme.
- **Livelli della mappa (S06, dal passo 6 di M4, 23/12/2026).**
  - **Pulsante "Livelli"** accanto a "Giorno | Viaggio", con il numero di quelli accesi **accanto alla parola**, non sopra l'icona: con il testo grande coprirebbe tutt'e due. Il menu ha una casella e un'icona per livello, resta aperto mentre si sceglie e tiene 8 px dal bordo dello schermo. In fondo, in testo secondario, la fonte e che cosa manca.
  - **Segnaposti dei luoghi:** quadrati arrotondati (28 px) del colore della superficie con bordo `outline` e l'icona del tipo in colore neutro. Stanno sotto le pillole delle tappe, così il giorno resta in primo piano. Il luogo aperto è pieno, color primario. I luoghi vicini diventano un quadrato con il loro numero, e con l'icona del livello se è uno solo.
  - **Scheda del luogo:** in basso a sinistra, sopra le legende, al massimo larga 420 px e alta metà mappa. Icona, nome, tipo e ×; poi accesso e costo (solo i bagni), orari, telefono, sito, fonte e data; in fondo i pulsanti "Aggiungi al giorno 2" (pieno) e "Altro giorno…", che restano fermi quando arrivano gli orari. Su una mappa bassa o con il testo grande i pulsanti scorrono con il resto e l'icona sparisce: altrimenti del nome si vedrebbe mezza riga. La scheda non copre mai i comandi in alto.
  - **Messaggi** sotto il pulsante, con l'aspetto delle etichette della mappa. "Ingrandisci per vedere i luoghi" è un pulsante. **Con il menu aperto (29/12/2026)** il messaggio sta nel menu, tra le caselle e la riga che precede la fonte: le caselle non si spostano quando compare, salvo su uno schermo basso, dove il menu deve salire; sulla mappa in quel momento non c'è.
- **Segnaposto della destinazione (31/12/2026).** Finché il viaggio non ha tappe sulla mappa, al centro della zona c'è un riquadro con il nome, sul colore della superficie, con l'icona del luogo in colore primario: la stessa dell'elenco delle destinazioni. Non è una pillola color lampone, perché non è una tappa, e non si tocca. Al massimo 208 px, su due righe; un nome più lungo si taglia con i puntini, e lo screen reader lo legge intero.
- **Comandi della mappa.** In alto a sinistra il selettore "Giorno | Viaggio", il pulsante "Livelli" e, sotto, l'etichetta "Offline" quando serve; sparisce da sola quando la rete torna (29/12/2026). In basso a destra "+", "−" e "Inquadra il giorno" (o "Inquadra il viaggio"); in basso a sinistra le legende ("1 tappa senza posizione", il tratteggio); in fondo l'attribuzione di OpenFreeMap, sempre visibile per intero, su una riga: su uno schermo stretto o con il testo grande si riduce quanto basta, e legende e pulsanti le lasciano il posto (23/12/2026, vale anche per S07). L'inquadratura della destinazione lascia solo 16 px per lato (31/12/2026). Quella delle tappe tiene i segnaposti lontani dai comandi, misurati sullo schermo: con il testo ingrandito le etichette crescono e lo spazio libero si adatta. Lo spazio dell'etichetta "Offline" si tiene anche quando non c'è, così la mappa non si sposta quando compare o sparisce (30/12/2026). Su una mappa troppo stretta o troppo bassa per tutti i margini si rinuncia solo a quelli del lato che non basta. "Modifica percorso" ha margini fissi. Senza mappa (offline mai aperta, servizio che non risponde) un'icona, la frase e "Riprova".
- **Stati vuoti ed errori (PRD 7.7).** Un'icona, una frase che dice cosa manca, un'azione. Mai una schermata bianca, mai un errore senza indicare cosa fare.

## 7. Layout adattivo

| Larghezza | Layout |
|---|---|
| meno di 600 px (telefono) | Una colonna. Barra in basso con le schede del viaggio: in M4 solo Giorni e Mappa. La mappa è una scheda a sé, con i giorni in alto; nessun pulsante mappa dentro il giorno (deciso il 18/12/2026). Il "+" c'è solo nella scheda Giorni |
| 600–1023 px (tablet, finestra stretta) | Due riquadri: lista del giorno (400 px) e mappa. I giorni si scelgono da un selettore sopra la lista, come su telefono. Il pannello di dettaglio si apre accanto alla lista, sopra la mappa |
| da 1024 px (desktop) | Tre riquadri: colonna dei giorni e delle schede (220 px), giorno (400 px), mappa (il resto). Il pannello di dettaglio si apre accanto al giorno, sopra la mappa |

**Modifica del percorso (S07)** occupa tutto lo schermo. Sul telefono la mappa sta sopra e il pannello sotto, alto al massimo il 45% dello schermo: la mappa resta la parte più grande e il pannello scorre. Da 600 px il pannello sta a sinistra (360 px) e la mappa prende il resto.

**Verifica visiva (M3).** Le schermate sono state renderizzate in immagine con i caratteri veri a 390, 800 e 1440 px, in tema chiaro e scuro e con il testo al 200%, prima dell'approvazione. Così sono emersi tre difetti che i test non vedevano: l'intestazione del giorno ferma che su un telefono piccolo occupava metà schermo, la colonna dei giorni anche sul tablet e la fila dei giorni non allineata con un solo giorno.

**Verifica visiva (M4).** La mappa vera è stata disegnata in immagine senza rete, da poche tile di Firenze e Siena scaricate una volta, a 390, 800 e 1440 px, in tema chiaro e scuro e offline. Sono emersi difetti che i test non vedevano, ora coperti da test: segnaposti sotto l'etichetta "Offline" e sotto le legende, una tappa del viaggio non toccabile, "Viaggio" che con una tappa aperta restava sulla tappa, e spostamenti inutili dell'inquadratura che interrompevano il caricamento delle tile. Nel passo 5 (22/12/2026) sono state guardate allo stesso modo S07, la riga con "Percorso", il dettaglio della tratta e il dialogo sul cambio di piano: il segno del posto toccato sembrava un punto già messo, ed è diventato chiaro come una maniglia. Per i piani delle tratte (22/12/2026) il chip "+1" accanto a "Percorso" spezzava in due la durata: ora la segue. Per i livelli (23/12/2026), con i 730 luoghi veri del centro di Firenze e anche al 200% su 320 × 640 px, sono emersi quattro difetti: la scheda che del nome mostrava mezza riga, il numero sopra l'icona che copriva "Livelli", i crediti della mappa sotto la legenda e le icone dell'elenco "Quale tappa?" attaccate al bordo. Ognuno ha un test.

La mappa non si ricarica passando da un layout all'altro: ridimensionando la finestra cambia solo la disposizione. Sul telefono la mappa nasce alla prima apertura della scheda e poi resta viva; la lista compare prima della mappa (T2).

## 8. Movimento

- Durate: 150 ms per comparse e cambi di stato, 250 ms per pannelli e cambi di scheda.
- Curva: decelerazione in entrata, accelerazione in uscita. Niente rimbalzi.
- Si anima ciò che aiuta a capire dove va un elemento: apertura del pannello, riordino di una tappa, ricalcolo degli orari (i numeri cambiano con una dissolvenza breve).
- Non si animano le liste al primo caricamento né la mappa oltre i suoi movimenti naturali.
- Con "riduci animazioni" attivo nel sistema, tutto diventa immediato.

## 9. Accessibilità

- Contrasto: almeno 4,5:1 per i testi e 3:1 per icone e bordi dei controlli (tabella in §2).
- Aree toccabili di almeno 48 × 48 px, anche per gli indicatori sulla riga.
- Ogni riga ha un'etichetta completa per i lettori di schermo: "Ore 9, Uffizi, 2 ore, biglietto allegato, 2 alternative".
- Il colore non porta mai da solo un'informazione: avvisi ed errori hanno sempre icona e testo.
- Desktop: tutto raggiungibile da tastiera, fuoco sempre visibile, Esc chiude il pannello di dettaglio o la scheda di un luogo sulla mappa (in un menu o in un dialogo chiude solo quello), frecce per scorrere le tappe. Aperta la scheda di un luogo il fuoco passa alla scheda; chiusa, torna al segnaposto. In S07 le frecce spostano la mappa ed Esc chiude prima "Passa da qui", poi la schermata.
- Android: "indietro" chiude prima il menu dei livelli o la scheda di un luogo, poi la schermata.
- Niente si fa solo trascinando (WCAG 2.5.7): riordinare le tappe ha "Sposta a…", modificare un percorso ha "Passa da qui" e "Aggiungi punto qui".
- Testo di sistema fino al 200% senza perdita di contenuto.

## 10. Esempio: schermata Giorno

L'anteprima visiva (telefono e desktop, tema chiaro e scuro, con il pannello della tratta) è stata mostrata all'utente insieme a questa proposta; non fa parte del repository.

Lo schema qui sotto è semplificato: nell'interfaccia ogni tratta ha a destra la freccia che apre il dettaglio, la tratta in moto ha anche il pulsante "Percorso", e "+2" è preceduto dalle due frecce di scambio dei piani alternativi. Una tratta con alternative ha il suo "+1" dopo la durata, con la biforcazione.

```
TELEFONO                               DESKTOP
┌────────────────────────────┐         ┌──────────┬───────────────────────┬──────────────────┐
│ ‹ Toscana in moto        ⋯ │         │ Toscana  │ Giorno 3 · ven 14 mar │                  │
│ Giorno 3 · ven 14 mar      │         │ in moto  │ ☀ 22° Firenze         │                  │
│ ☀ 22°  Firenze             │         │          │ ⚠ Uffizi chiude 18:30 │                  │
├────────────────────────────┤         │ Giorni   ├───────────────────────┤      MAPPA       │
│ ⚠ Uffizi chiude alle 18:30 │         │  1 mer   │ 09:00 Uffizi      🎫  │  percorso del    │
├────────────────────────────┤         │  2 gio   │   │ 🚶 12 min · 900 m │  giorno in       │
│ 09:00  Uffizi           🎫 │         │ ▶3 ven   │ 12:00 Pranzo          │  lampone,        │
│   │ 🚶 12 min · 900 m      │         │  4 sab   │   │ 🚶 8 min · 600 m  │  tappe numerate  │
│ 12:00  Pranzo              │         │          │ 14:00 Duomo       +2  │                  │
│   │ 🚶 8 min · 600 m       │         │ Budget   │   │ 🏍 35 min [Stima] │                  │
│ 14:00  Duomo            +2 │         │ Prenot.  │ 16:30 Fiesole         │                  │
│   │ 🏍 35 min  [Stima]     │         │ Altro    │                 [ + ] │                  │
│ 16:30  Fiesole             │         └──────────┴───────────────────────┴──────────────────┘
│                      [ + ] │
├────────────────────────────┤
│ Giorni  Mappa  Budget  …   │
└────────────────────────────┘
```
