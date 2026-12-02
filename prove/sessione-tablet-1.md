# Prima sessione di prova sul Chuwi (capitolo 2, fasi 2.2-2.6)

Durante la prova il tablet gira da chiavetta: la sessione di Claude è ferma. Questa pagina si segue da sola, dal telefono.
Ogni passo ha un **cosa annotare**: basta una parola o una foto col telefono.

## A. Prima di spegnere Debian (con la sessione ancora aperta, insieme)
1. Chiavetta USB da almeno 8 GB, **senza dati che servono** (verrà cancellata).
2. Si scrive la chiavetta dal tablet: `script/scrivi-chiavetta.sh --dal-server /media/CHUWI-ANDROID/lavoro/tablet-1/live.img sdX` (immagine da 3,2 GB, compilata il 3 dicembre).
   Si controlla prima con `script/scrivi-chiavetta.sh --elenca` che compaia **solo** la chiavetta. Ultima riga attesa: `CHIAVETTA: SI`.
3. Claude avvia sul server il ricevitore dei registri e annota l'ora.
4. Claude salva tutto e chiude gli agenti. Da qui in poi si va da soli.

Quest'immagine ha la **diagnosi sempre accesa** (qualunque voce del menu): non serve una tastiera per sceglierla.

## B. Avvio dalla chiavetta (fasi 2.2 e 2.3)
1. Sul telefono (Wi-Fi di casa acceso): collegalo al tablet con il cavo USB; quando il tablet sarà acceso attiva **Impostazioni → Connessioni → Hotspot e tethering → Tethering USB**.
   Il tethering si accende solo con il cavo già inserito e il tablet acceso: se il telefono non lo propone ancora, riprova dopo il passo 4.
2. Spegni il tablet. Inserisci la chiavetta (e il cavo del telefono, se hai due porte libere; **evita hub e monitor esterni**: con l'hub il touchscreen sparisce).
3. Accendi e premi subito il tasto del **menu di avvio del firmware** (sui Chuwi di solito **F7**; se non c'è, **Esc** o **F2** per entrare nel setup e scegliere la chiavetta da lì). Scegli la chiavetta (UEFI).
   Senza tastiera USB: da Debian, prima di spegnere, `systemctl reboot --firmware-setup` porta direttamente nel setup.
4. Compare un menu nero con quattro voci: non toccare nulla, dopo 3 secondi parte la prima.
5. Attendi fino a **5 minuti** (la prima volta copia il sistema in RAM e prepara i dati).

**Cosa annotare**
- Il menu nero è comparso? (sì/no)
- Cosa c'è sullo schermo dopo 5 minuti: home di Android / logo animato fermo / schermo nero / scritte. Se ci sono scritte, **foto**.
- Il telefono ha attivato il tethering USB? (sì/no)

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
2. Togli la chiavetta e accendi: deve partire **Debian come sempre**.
3. In Debian, apri un terminale e lancia (Claude controllerà l'esito alla ripresa):
   `sudo journalctl -b -p warning | grep -iE "ext4|fsck|corrupt|error" | head`
   e scrivi in sessione: "sono tornato".

**Cosa annotare**: Debian è partito normalmente? (sì/no)

## Se qualcosa va storto
- Schermo nero o blocco: non è un problema, i registri sono arrivati al server via telefono o sono sulla chiavetta. Spegni tenendo premuto il tasto di accensione, togli la chiavetta, riaccendi Debian e torna in sessione.
- Debian non parte (improbabile: la live non tocca il disco interno): spegni, togli **tutte** le chiavette, riaccendi.
