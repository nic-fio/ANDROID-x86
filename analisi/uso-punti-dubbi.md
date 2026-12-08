# USO.md: i punti dubbi da rivedere con l'utente

Data: 2026-12-08. Stato di riferimento: `integrazione-36`, immagine `amici-6`.

**Nota di metodo.** I «14 punti dubbi» citati in `PIANO.md` (riga 6.6) e nel commit 8fffc5c non sono elencati in nessun file: l'elenco stava solo nel rapporto del revisore del 2026-12-06, che non è stato conservato. Questa lista è quindi **ricostruita** dalle cose che la bozza di `USO.md` del 2026-12-06 dava per incerte, rimandate o da decidere (e da `PIANO.md`/`PROBLEMI.md`). Può non coincidere punto per punto con quella originale: se l'utente ricorda un dubbio che qui manca, va aggiunto.

Riepilogo: **10 punti già risolti** da decisioni dell'utente (non richiederli) e **4 ancora aperti** (11-14).

## Già risolti (non richiedere)

### 1. Schermata di primo avvio (lingua e fuso orario)
- Domanda: la live deve mostrare all'avvio una maschera che chiede lingua e fuso?
- Risolto: spenta finché il progetto non è definitivo (PIANO.md, «Decisioni dell'utente (2026-12-07, domande su `USO.md`)»; AVV-02, binario 4-H7).

### 2. Nome del file dell'immagine
- Domanda: va bene `chuwiandroid-1.0-live.img`?
- Risolto: va bene per ora (stessa decisione del 2026-12-07).

### 3. Scrivere la chiavetta da Windows o macOS
- Domanda: la guida deve coprire anche Windows e macOS?
- Risolto: Windows fuori tema, nessuna prova di scrittura da Windows (decisione del 2026-12-07). `USO.md` dice che da Windows/macOS non è stato provato nulla.

### 4. adb aperto sulla rete
- Domanda: lasciare adb aperto (chiunque in rete può entrare)?
- Risolto: nella versione definitiva adb resta chiuso; una sola immagine per tutti i tablet, con adb chiuso (PIANO.md, decisioni del 2026-12-07 e del 2026-12-07 17:40). `USO.md` aggiornato.

### 5. Lingua e fuso orario di serie
- Domanda: l'inglese e GMT di partenza vanno bene?
- Risolto: italiano ed Europe/Rome di serie (AVV-02, binario 4-H6; decisione dell'utente «la live deve uscire completa», 2026-12-08). Resta da vedere sul tablet.

### 6. Dati sulla chiavetta (persistenza)
- Domanda: app e impostazioni devono sopravvivere allo spegnimento?
- Risolto: no, «teniamo le cose semplici» (PIANO.md, decisioni del 2026-12-07). La persistenza arriverà solo con la versione installabile, in coda a tutto.

### 7. Terminale sul tablet
- Domanda: serve un'app terminale nell'immagine?
- Risolto: nessuna nell'immagine; Termux come APK facoltativo (APP-13, decisione del 2026-12-06). Con adb chiuso non c'è più la via del computer; `USO.md` lo dice.

### 8. Riquadro Segnalibro e scatola nera nella versione definitiva
- Domanda: restano nella versione finale?
- Risolto: il Segnalibro si toglie nella versione definitiva e resta nelle chiavette di sviluppo (PIANO.md, decisione del 2026-12-06); per la versione 1 si consegna un'immagine con scatola nera e Diagnostica (decisione del 2026-12-07). Resta solo da fare, alla consegna, il togliere le due voci `@opz`; la guida ora descrive lo stato di oggi.

### 9. Voci di Impostazioni che non aprono nulla («System updates» e simili)
- Domanda: nascondere, far funzionare o lasciare?
- Risolto: «Password e passkey» resta; «Riepilogo notifiche» e «Organizzatore notifiche» nascoste (APP-30, decisioni del 2026-12-08). Il censimento non ha trovato altro.

### 10. Posizione dei tre tasti di navigazione
- Domanda: spostarli verso il bordo o lasciarli dove li mette AOSP?
- Risolto: restano come in AOSP (TOC-29, decisione del 2026-12-08).

## Ancora aperti

### 11. Come si aggiorna il sistema (e quando si aggiorna Chromium)
- Domanda: chi ha una chiavetta come riceve gli aggiornamenti?
- Opzioni: (a) solo riscrivendo la chiavetta con un'immagine nuova (la live non ha altro modo); (b) un comando di aggiornamento sul server che ricostruisce e collauda (previsto in 6.7); (c) app di terzi: APK aggiornato installato sopra, F-Droid o simili da valutare nella versione installabile.
- Raccomandazione: (a) per la versione 1, scritta chiaramente in `USO.md`; (b) come procedura del progetto, non dell'utente; F-Droid rimandato alla versione installabile. Chromium resta alla 159.0.8154.33 fino alla «mega-ricompilata» finale (decisione del 2026-12-06): confermare solo se si vuole ancora così alla consegna.

### 12. Prove non fatte alla consegna: sono limiti noti o bloccanti?
- Domanda: se alla consegna restano prove sul tablet non fatte, si consegna comunque scrivendole come limiti noti, o si aspetta?
- Opzioni: (a) limiti noti dichiarati in `USO.md` e `FATTIBILITA.md`; (b) bloccanti, nessuna consegna finché non sono fatte.
- Raccomandazione: (a) per ciò che è accessorio (cuffie, alimentatore, chiavetta USB di dati), (b) solo per ciò che rende il tablet inutilizzabile (sospensione che non risveglia). Domanda già posta all'utente («in attesa» in PIANO.md), senza risposta.

### 13. Hardware ancora da provare sul tablet: come chiudere
- Domanda: cuffie Bluetooth (in arrivo fra qualche giorno) e con filo, sospensione vera (20 cicli e consumo di una notte), finestre con tastiera e mouse Bluetooth: si aspettano le prove o si consegna con la guida che lo dice?
- Opzioni: (a) aspettare le prove; (b) consegnare con i limiti scritti (legato al punto 12).
- Raccomandazione: aspettare le cuffie e un giro di sospensione (circa 40 minuti di tablet su Android); il resto come limite noto.

### 14. Misure e prove lunghe da citare nella guida
- Domanda: nella guida si scrivono i tempi di avvio («in RAM» e «dalla chiavetta») e l'esito della prova lunga di stabilità del Wi-Fi? Oggi non sono misurati.
- Opzioni: (a) misurarli sul tablet prima della consegna e scriverli; (b) lasciare frasi qualitative («qualche secondo», «più stabile») senza numeri.
- Raccomandazione: (a) per i tempi di avvio, poche righe e una misura sola; (b) per la stabilità del Wi-Fi finché non c'è una prova lunga conclusa.
