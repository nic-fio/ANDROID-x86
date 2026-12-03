# Quarta sessione di prova sul Chuwi (stessa sequenza della terza: schermo fermo corretto; Wi-Fi, Bluetooth, rotazione, tocco, menu)

Durante la prova il tablet gira da chiavetta: la sessione di Claude è ferma. Questa pagina si segue da sola, dal telefono.
Ogni passo ha un **cosa annotare**: basta una parola o una foto col telefono.

**Cosa è cambiato rispetto alla terza volta (immagine `tablet-7`)**
- **Schermo fermo**: la terza volta l'immagine si bloccava dopo pochi secondi (il tocco sembrava morto). Causa trovata: la **luminosità** dello schermo non si poteva scrivere (permessi) e ogni cambio, anche l'attenuazione prima dello spegnimento, faceva scartare il fotogramma. Ora i permessi sono giusti e, comunque, un errore di luminosità non ferma più lo schermo. **Prova nuova** (parte D, punto 5): abbassa e alza la luminosità dalla tendina, e lascia il tablet fermo 30 secondi per far partire l'attenuazione: l'immagine deve restare viva.
- **Grafica**: il controllo della scheda aspetta ora che il sistema abbia creato i nodi della scheda e ripete la prova; se il tablet finisce comunque sul disegno software, ora lo scrive **a chiare lettere** nei registri (righe `ATTENZIONE: GRAFICA SOFTWARE`). Annota se l'interfaccia è fluida o a scatti (la grafica software su questo tablet è molto lenta).

**Cosa era cambiato rispetto alla seconda volta (resta valido)**
- Schermo: ora deve partire **in orizzontale**, e il tocco deve arrivare esattamente sotto il dito. In questa immagine ogni tocco lascia un **pallino bianco** e in alto c'è una riga di numeri (posizione del dito): servono a vedere a occhio se il tocco è allineato.
- Le voci "auto" e "in RAM" del menu devono arrivare alla home come "dalla chiavetta".
- Nuovi: **Wi-Fi**, **Bluetooth**, **rotazione automatica**.

## A. Prima di spegnere Debian (con la sessione ancora aperta, insieme)
1. Chiavetta USB da almeno 8 GB, **senza dati che servono** (verrà cancellata).
2. Immagine: `lavoro/tablet-7/live.img` sul server. **Impronta (sha256)**: `af590f834c7a455498e7f0ea3cfbdb3529852fb97c845015e9f7a633bc1b0a95`.
3. Si scrive la chiavetta dal tablet: prima `script/scrivi-chiavetta.sh --elenca` (deve comparire **solo** la chiavetta), poi `script/scrivi-chiavetta.sh --dal-server /media/CHUWI-ANDROID/lavoro/tablet-7/live.img sdX`. Ultima riga attesa: `CHIAVETTA: SI`.
4. Tieni a portata di mano: la password del Wi-Fi di casa; un dispositivo Bluetooth da accoppiare (cuffie, mouse o il telefono).

## B. Attenzione all'hub USB
Il touchscreen del tablet **si spegne quando è collegato l'hub** (succede anche con Debian: è un limite dell'alimentazione del tablet, non di Android).
- Per le prove del tocco (parte D) **stacca l'hub** e lascia solo la chiavetta.
- Mouse e tastiera servono solo se il tocco non va: in quel caso collega l'hub, ma sappi che il tocco non sarà affidabile.

## C. Menu di avvio: le quattro voci
Accendi e premi subito **F7** (menu di avvio del firmware; se non c'è, **Esc** o **F2** e scegli la chiavetta UEFI dal setup).
Compare un menu nero con quattro voci. Per cambiare voce servono le frecce di una tastiera (collega l'hub solo per questo passo, poi staccalo appena compare la home).

Prova **ogni voce una volta**, nell'ordine; dopo ognuna spegni tenendo premuto il tasto di accensione (o dal menu di spegnimento) e riaccendi:
1. **CHUWI-ANDROID** (la prima, parte da sola dopo 3 secondi)
2. **CHUWI-ANDROID in RAM** (copia il sistema in memoria: parte più lentamente)
3. **CHUWI-ANDROID dalla chiavetta**
4. **CHUWI-ANDROID con diagnosi**

**Cosa annotare** per ogni voce: arriva alla home? (sì / no / console con scritte → foto) e dopo quanto.

Le prove D-G si fanno **una volta sola**, con l'ultima voce che arriva alla home (meglio la prima).

## D. Schermo e tocco (senza hub)
1. L'immagine è in **orizzontale** e dritta (scritte leggibili)?
2. Tocca i **quattro angoli** e il **centro**: il pallino bianco compare **sotto il dito**?
3. Apri Impostazioni, scorri, torna indietro solo col tocco: funziona ogni volta?
4. **Due dita**: allarga e stringi su una pagina che lo permette.
5. **Luminosità** (nuovo): abbassa la tendina e muovi il cursore della luminosità su e giù due o tre volte; poi lascia il tablet **fermo 30 secondi** (lo schermo si attenua) e tocca per riattivarlo. L'immagine deve restare viva e il tocco rispondere.

**Cosa annotare**: orizzontale sì/no; pallino sotto il dito sì/no (se no: dove compare rispetto al dito, per esempio "più in basso", "specchiato", "da un'altra parte"); tocco affidabile sì/no; due dita sì/no; la luminosità cambia davvero sì/no; l'immagine resta viva dopo l'attenuazione sì/no; l'interfaccia è fluida o a scatti (e dopo quanti secondi dall'avvio si ferma, se si ferma).

## E. Rotazione automatica
1. Abbassa la tendina dall'alto e controlla che la **rotazione automatica** sia accesa (icona "Rotazione automatica").
2. Gira il tablet in verticale (a destra), poi in verticale dall'altra parte, poi capovolto, poi di nuovo dritto. Aspetta 2 secondi a ogni posizione.

**Cosa annotare**: lo schermo segue? Se gira, gira **nel verso giusto** (scritte dritte per chi guarda) o al contrario? (per esempio "a tablet dritto è giusto, girato a destra le scritte sono capovolte")

## F. Wi-Fi
1. Impostazioni → Rete e Internet → Internet (o Wi-Fi) → accendi il Wi-Fi.
2. Compare l'elenco delle reti? Scegli la rete di casa, inserisci la password.
3. Apri il browser e carica una pagina qualsiasi.

**Cosa annotare**: l'interruttore si accende? reti visibili sì/no; collegato sì/no; pagina caricata sì/no.

## G. Bluetooth
1. Impostazioni → Dispositivi connessi → Accoppia nuovo dispositivo (il Bluetooth si accende da solo).
2. Metti il dispositivo Bluetooth in modalità di accoppiamento: compare nell'elenco? Toccalo per accoppiarlo.

**Cosa annotare**: il Bluetooth si accende sì/no; dispositivi visibili sì/no; accoppiamento riuscito sì/no; se è un mouse o una tastiera, funziona?

## H. Fine della prova
1. Spegni Android dal menu di spegnimento (tieni premuto il tasto di accensione → Spegni).
2. Togli la chiavetta e accendi: deve partire **Debian come sempre**.
3. In Debian **lascia la chiavetta collegata** (i registri sono lì: la sessione di Claude li legge da sola) e scrivi in sessione: "sono tornato", con le annotazioni.

## Se qualcosa va storto
- Schermo nero, blocco o console: non è un problema, i registri restano sulla chiavetta. Spegni tenendo premuto il tasto di accensione e passa alla voce successiva.
- Debian non parte (improbabile: la live non tocca il disco interno): spegni, togli **tutte** le chiavette, riaccendi.
