# Quinta sessione di prova sul Chuwi (Wi-Fi corretto e abbinamento Bluetooth; poi un giro rapido di conferma)

Durante la prova il tablet gira da chiavetta: la sessione di Claude è ferma. Questa pagina si segue da sola, dal telefono.
Ogni passo ha un **cosa annotare**: basta una parola o una foto col telefono.

**Cosa è cambiato rispetto alla quarta volta (immagine `tablet-8`)**
- **Wi-Fi** (la prova principale di oggi): la quarta volta il Wi-Fi si accendeva ma non vedeva nessuna rete, perché il driver Intel è fatto di due pezzi e il secondo (quello che crea davvero la scheda di rete) non veniva mai caricato. Ora il sistema carica i due pezzi insieme. Nei test al server è confermato, ma lì non c'è la scheda vera: solo il tablet può dire se funziona davvero.
- **Bluetooth**: la quarta volta vedeva i dispositivi ma non si era provato ad abbinarne uno. Oggi si prova l'**abbinamento vero** e che il dispositivo funzioni.
- Il resto (tocco, schermo fluido, rotazione, luminosità, le quattro voci del menu) era già a posto: oggi si fa solo un giro rapido di conferma.

## A. Prima di spegnere Debian (con la sessione ancora aperta, insieme)
1. Chiavetta USB da almeno 8 GB, **senza dati che servono** (verrà cancellata).
2. Immagine: `lavoro/tablet-8/live.img` sul server. **Impronta (sha256)**: `70292b3371378d3eace92f1cb00145c6de75fd6f3967c78fb1294ba008893bfb`.
3. Si scrive la chiavetta dal tablet: prima `script/scrivi-chiavetta.sh --elenca` (deve comparire **solo** la chiavetta), poi `script/scrivi-chiavetta.sh --dal-server /media/CHUWI-ANDROID/lavoro/tablet-8/live.img sdX`. Ultima riga attesa: `CHIAVETTA: SI`.
4. Tieni a portata di mano: la **password del Wi-Fi di casa**; un dispositivo Bluetooth da abbinare, meglio **una tastiera, un mouse o delle cuffie** (altrimenti il telefono, con il Bluetooth acceso e "visibile").

## B. Attenzione all'hub USB
Il touchscreen del tablet **si spegne quando è collegato l'hub** (succede anche con Debian: è un limite dell'alimentazione del tablet, non di Android).
- Per tutte le prove (Wi-Fi, Bluetooth, tocco) **stacca l'hub** e lascia solo la chiavetta.
- L'hub serve solo nella parte G (cambiare voce del menu con le frecce di una tastiera): lì il tocco non conta.

## C. Avvio
Accendi e premi subito **F7** (menu di avvio del firmware; se non c'è, **Esc** o **F2** e scegli la chiavetta UEFI dal setup).
Compare un menu nero con quattro voci. **Non toccare nulla**: la prima voce, **CHUWI-ANDROID**, parte da sola dopo 3 secondi. Senza hub e senza tastiera, è quella che si usa per le parti D, E e F.

**Cosa annotare**: arriva alla home? dopo quanto? lo schermo è fluido?

## D. Wi-Fi (la prova principale)
1. Impostazioni → Rete e Internet → Internet (o Wi-Fi) → accendi il Wi-Fi.
2. Aspetta una decina di secondi: **compare l'elenco delle reti?** Dovrebbe esserci almeno la tua.
3. Scegli la rete di casa, inserisci la password, collegati.
4. Apri il browser e carica una pagina qualsiasi (meglio una che non hai mai aperto da questo tablet).
5. Spegni e riaccendi il Wi-Fi dall'interruttore: le reti ricompaiono e si ricollega?

**Cosa annotare**: l'interruttore si accende e resta acceso? reti visibili sì/no (quante, più o meno); collegato sì/no (se no: messaggio, per esempio "password errata", "impossibile collegarsi", gira all'infinito); pagina caricata sì/no; riaccensione sì/no.

## E. Bluetooth (abbinamento vero)
1. Impostazioni → Dispositivi connessi → Accoppia nuovo dispositivo (il Bluetooth si accende da solo).
2. Metti il dispositivo in modalità di abbinamento (di solito si tiene premuto un tasto finché una luce lampeggia): compare nell'elenco? Toccalo e conferma (a volte chiede un codice da digitare o da confermare).
3. Verifica che **funzioni**: mouse, il puntatore si muove; tastiera, scrivi nella barra di ricerca; cuffie, parte un suono (per esempio dal tono di una suoneria in Impostazioni → Suoni); telefono, risulta "connesso".
4. Spegni il dispositivo e riaccendilo: si ricollega da solo?

**Cosa annotare**: il Bluetooth si accende sì/no; il dispositivo compare sì/no (e che tipo era); abbinamento riuscito sì/no (se no: messaggio); funziona sì/no; si ricollega da solo sì/no.

## F. Giro rapido di conferma (senza hub)
1. **Tocco**: tocca i quattro angoli e il centro; il pallino bianco compare **sotto il dito**? Scorri una pagina e torna indietro solo col tocco.
2. **Rotazione**: tendina dall'alto, rotazione automatica accesa; gira il tablet in verticale a destra, dall'altra parte, capovolto, e di nuovo dritto (2 secondi a ogni posizione). Segue nel verso giusto?
3. **Luminosità**: dalla tendina muovi il cursore su e giù due o tre volte; la luminosità cambia davvero? Poi lascia il tablet **fermo 30 secondi**: lo schermo si attenua, tocca per riattivarlo; l'immagine deve restare viva.

**Cosa annotare**: tocco allineato sì/no; rotazione segue sì/no e nel verso giusto sì/no; luminosità cambia sì/no; immagine viva dopo l'attenuazione sì/no.

## G. Le altre tre voci del menu (conferma)
Spegni tenendo premuto il tasto di accensione (o dal menu di spegnimento). Collega l'hub con una tastiera, riaccendi, premi **F7** e per ogni voce: sceglila con le frecce, **Invio**, e annota se **arriva alla home** (sì / no / console con scritte → foto) e dopo quanto. Appena compare la home, spegni e passa alla successiva.
1. **CHUWI-ANDROID in RAM** (copia il sistema in memoria: parte più lentamente)
2. **CHUWI-ANDROID dalla chiavetta**
3. **CHUWI-ANDROID con diagnosi**

(La prima voce l'hai già provata nella parte C: se è arrivata alla home, tutte e quattro sono coperte.)

## H. Fine della prova
1. Spegni Android dal menu di spegnimento (tieni premuto il tasto di accensione → Spegni).
2. Togli l'hub e accendi **senza** premere F7: deve partire **Debian come sempre**. Se riparte Android dalla chiavetta, spegni, togli la chiavetta e riaccendi; rimettila appena Debian è su.
3. In Debian **lascia la chiavetta collegata** (i registri sono lì: la sessione di Claude li legge da sola) e scrivi in sessione: **"sono tornato"**, con le annotazioni.

## Se qualcosa va storto
- Wi-Fi senza reti o Bluetooth che non abbina: non è un problema per la prova, annota cosa vedi. I registri sulla chiavetta dicono se il driver si è caricato e se il firmware è partito.
- Schermo nero, blocco o console: non è un problema, i registri restano sulla chiavetta. Spegni tenendo premuto il tasto di accensione e passa alla voce successiva.
- Debian non parte (improbabile: la live non tocca il disco interno): spegni, togli **tutte** le chiavette, riaccendi.
