# Seconda sessione di prova sul Chuwi (capitolo 2, fasi 2.2-2.6)

Durante la prova il tablet gira da chiavetta: la sessione di Claude è ferma. Questa pagina si segue da sola, dal telefono.
Ogni passo ha un **cosa annotare**: basta una parola o una foto col telefono.

**Cosa è cambiato rispetto alla prima volta**: la prima volta lo schermo è rimasto nero con il solo puntatore, perché il driver grafico Intel rifiutava i buffer di memoria (difetto trovato nei registri e riprodotto in laboratorio con la grafica Intel del server). Ora il difetto è corretto e provato sulla grafica Intel vera del server (la home compare), su AMD, su grafica virtuale e software. Sul Chuwi vero resta da vedere: è proprio quello che si prova adesso.

## A. Prima di spegnere Debian (con la sessione ancora aperta, insieme)
1. Chiavetta USB da almeno 8 GB, **senza dati che servono** (verrà cancellata). La porta la scegli tu: va bene qualunque.
2. Immagine: `lavoro/tablet-5/live.img` sul server (3,6 GB, compilata il 3 dicembre).
   **Impronta di controllo (sha256)**: `8345a0779fbbe62921f3fb82208efe7fc94c177bf119215f687ce52dc46727fd`
   (lo script di scrittura riscrive e rilegge la chiavetta e confronta le impronte: l'ultima riga deve dire `CHIAVETTA: SI`; se vuoi verificare a mano che l'immagine sul server sia quella giusta: `sha256sum` sul file deve dare esattamente questa riga).
3. Si scrive la chiavetta dal tablet: `script/scrivi-chiavetta.sh --dal-server /media/CHUWI-ANDROID/lavoro/tablet-5/live.img sdX`.
   Si controlla prima con `script/scrivi-chiavetta.sh --elenca` che compaia **solo** la chiavetta. Ultima riga attesa: `CHIAVETTA: SI`.
4. **Claude avvia sul server il ricevitore dei registri** (`live/diagnosi/ricevitore-diagnosi.sh`, risponde "ricevitore avviato"; si controlla con `--stato`), controlla che sia in ascolto e annota l'ora. È lui che raccoglie i registri se il telefono è collegato (vedi sotto). Senza telefono non serve, ma non fa male.
5. Claude salva tutto e chiude gli agenti. Da qui in poi si va da soli.

Quest'immagine ha la **diagnosi sempre accesa** (qualunque voce del menu): non serve una tastiera per sceglierla. Il tablet non va in sospensione durante la diagnosi.

## B. Avvio dalla chiavetta (fasi 2.2 e 2.3)

### Il telefono è FACOLTATIVO
Il telefono (cavo tra telefono e tablet, sulla porta che preferisci) serve **solo per seguire i registri in diretta** dal server mentre il tablet parte. **Se non lo colleghi non cambia nulla**: il tablet si avvia lo stesso e i registri finiscono comunque sulla chiavetta (li leggeremo dopo, da Debian). Se ti complica la prova, salta i punti marcati "(telefono)".

1. Spegni il tablet. Inserisci la chiavetta in una porta a tua scelta.
2. (telefono) Collega il telefono all'altra porta del tablet **prima di accendere**. Il telefono deve avere il Wi-Fi di casa acceso e lo schermo sbloccato. **Evita hub e monitor esterni**: con l'hub il touchscreen sparisce.
3. Accendi e premi subito il tasto del **menu di avvio del firmware** (sui Chuwi di solito **F7**; se non c'è, **Esc** o **F2** per entrare nel setup e scegliere la chiavetta da lì). Scegli la chiavetta (UEFI).
   Senza tastiera USB: da Debian, prima di spegnere, `systemctl reboot --firmware-setup` porta direttamente nel setup.
4. Compare un menu nero con quattro voci: non toccare nulla, dopo 3 secondi parte la prima.
5. (telefono) **Dopo circa un minuto** dall'accensione, sul telefono attiva **Impostazioni → Connessioni → Hotspot e tethering → Tethering USB**. Il tethering si accende solo a cavo già inserito: se il telefono non lo propone ancora, riprova dopo un altro minuto. Se lo spegni, riaccendilo.
6. Attendi fino a **5 minuti** (la prima volta copia il sistema in RAM e prepara i dati).

**Cosa annotare** (in ordine, con l'ora approssimativa o "dopo quanto")
- Il menu nero è comparso? (sì/no)
- Cosa si vede sullo schermo **e dopo quanto** dall'accensione: logo animato, home di Android, schermo nero, scritte. Se ci sono scritte, **foto**.
- (telefono) Il tethering USB si poteva attivare, o la voce era **grigia**? Una volta acceso, è rimasto acceso?

Se compare una scritta che comincia con `chuwi-live: ERRORE`: foto. Il tablet si riavvia da solo dopo 60 secondi; spegnilo tenendo premuto il tasto di accensione.

## C. Grafica (fase 2.4) — solo se la home è comparsa
1. Scorri le pagine della home, apri e chiudi Impostazioni, abbassa la tendina delle notifiche.

**Cosa annotare**: fluido o a scatti? sfarfallii, strisce, colori strani? (foto se sì)

## D. Tocco e schermo (fase 2.5) — solo se la home è comparsa
1. L'immagine è dritta (in orizzontale, scritte leggibili) o capovolta/storta?
2. Tocca i **quattro angoli** e il **centro** (per esempio aprendo e chiudendo le icone, o spostando la barra delle notifiche): il punto toccato corrisponde a quello che reagisce?
3. **Due dita**: allarga/stringi in una pagina che lo permette (Impostazioni → Display → ingrandimento, oppure una foto), e scorrimento con due dita.
4. Scritte e pulsanti: troppo piccoli, giusti o troppo grandi?

**Cosa annotare**: dritta sì/no; tocco allineato sì/no (se no: tocchi a sinistra e reagisce in alto? annota la direzione); due dita sì/no; misura.

## E. Fine della prova e disco intatto (fase 2.6)
1. Spegni Android dal menu di spegnimento (tieni premuto il tasto di accensione → Spegni).
2. Togli la chiavetta (e il telefono) e accendi: deve partire **Debian come sempre**.
3. In Debian, apri un terminale e lancia (Claude controllerà l'esito alla ripresa):
   `sudo journalctl -b -p warning | grep -iE "ext4|fsck|corrupt|error" | head`
   e scrivi in sessione: "sono tornato".

**Cosa annotare**: Debian è partito normalmente? (sì/no)

## Dopo: cosa succede ai registri
- Con il telefono: sul server compare una cartella `/media/CHUWI-ANDROID/log/tablet/<data-ora>/` per ogni avvio, con `kmsg.log` (kernel e avvio), `logcat.log` (sistema), `stato.log` (istantanee ogni 15 secondi) e `diag.log` (cosa fa la diagnosi, una riga per passo). I file crescono finché il tablet è acceso, anche se la home non arriva.
- Senza telefono (o se la rete non c'era): gli stessi registri sono sulla chiavetta, nella partizione `chuwi-log`, cartella con data e ora. Si leggono da Debian montando quella partizione. In ogni caso la sessione di Claude li prende alla ripresa.
- Se il telefono non appare mai nei registri del tablet (`diag.log`: "rete: nessuna scheda di rete USB"): cavo senza dati o porta sbagliata; non è un problema dell'immagine. Non cambia l'esito della prova.

## Se qualcosa va storto
- Schermo nero o blocco: non è un problema, i registri sono sulla chiavetta o sono arrivati al server. Spegni tenendo premuto il tasto di accensione, togli la chiavetta, riaccendi Debian e torna in sessione.
- Debian non parte (improbabile: la live non tocca il disco interno): spegni, togli **tutte** le chiavette, riaccendi.
