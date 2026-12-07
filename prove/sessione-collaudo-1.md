# Primo collaudo lungo sul Chuwi (chiusura delle prove che mancano nei capitoli 2, 3, 4 e 5)

Questa pagina si segue da sola, dal telefono o stampata, **senza la sessione di Claude aperta**. Il tablet parte dalla chiavetta; intanto la sessione sul server resta accesa e, finché il tablet è sul Wi-Fi, può raggiungerlo in rete per le parti che non richiedono le tue mani (riquadro "Cosa fa il server intanto"). Durata: circa due ore di prove, più una notte.

Immagine: `tablet-31` (contiene l'app Diagnostica e la scatola nera). Impronta (sha256) attesa della chiavetta: `d9448ea55c75e50ab0765ac6062539c5ddd8d6e7d549cd3407b5fb83ff063921`.

**Come si segna l'esito**: per ogni prova c'è una riga `Esito:` con le caselle SI e NO (scrivi una X nella casella giusta) e uno spazio per le note. Se una prova non riesce, **annota e vai avanti**: non serve capire il perché.

**Materiale**: alimentatore; mouse e tastiera **Bluetooth** (servono per la prova delle finestre); una **chiavetta USB qualsiasi** con almeno un file, più un adattatore se serve (3.7). Facoltativi: cuffie con filo e microfono, cuffie Bluetooth, una webcam USB. Hub staccato (con l'hub il touchscreen si scollega).

## A. Prima di spegnere Debian (con la sessione ancora aperta, insieme)
1. Collega l'alimentatore. Annota la **percentuale della batteria** in Debian: ___ %.
2. **Scrivere la chiavetta.** Se la si scrive dal **server**, usa la **porta USB 2** (la USB 3 "2-9" fa cadere la chiavetta). Comandi (dalla sessione o da `ssh 192.168.0.2`, come `nicfio`):
   - `script/scrivi-chiavetta.sh --elenca`: deve comparire **solo** la chiavetta di avvio (nome tipo `sdb`, modello e dimensione giusti). I dischi interni non compaiono mai; se non vedi la chiavetta, fermati.
   - `script/scrivi-chiavetta.sh --dal-server /media/CHUWI-ANDROID/lavoro/tablet-31/live.img sdX` (al posto di `sdX` il nome visto sopra). Lo script chiede di **riscrivere il nome del dispositivo**: controlla modello e dimensione. Se si scrive dal tablet sotto Debian vale lo stesso comando, con la password del tablet.
   - Ultima riga attesa: `CHIAVETTA: SI`. Con `CHIAVETTA: NO (...)` non usare la chiavetta.
   Esito: [ ] SI  [ ] NO   Note: ______________________
3. **Foto del disco di Debian (per la prova 2.6).** In Debian, da un terminale:
   - `lsblk -f > ~/prima-lsblk.txt`
   - `sudo dumpe2fs -h /dev/<partizione-di-Debian> | grep -E 'state|Last (mount|write) time|Mount count' > ~/prima-dumpe2fs.txt` (la sessione ti dice il nome giusto della partizione).
   - Annota data e ora: ___________
4. Prima di spegnere, scrivi in sessione **"avvio il collaudo"**: la sessione prepara le parti del server e poi non serve più.

## B. Avvio
Spegni Debian con **Spegni**, accendi e premi subito **F7** → chiavetta. Lascia partire la prima voce, **CHUWI-ANDROID**. **Collegati al Wi-Fi di casa** e **lascialo acceso per tutto il collaudo** (il server lo usa).

Annota la percentuale della batteria alla home di Android: ___ % (deve essere vicina a quella di Debian).

## Prove a tablet acceso (in quest'ordine)

### C. Tocco e schermo (fase 2.5)
1. Tocca i **quattro angoli** e il **centro** (per esempio le icone della home, o una pagina di Chromium): il tocco cade esattamente dove tocchi?
2. Con **due dita** allarga e stringi una pagina in Chromium: si ingrandisce e rimpicciolisce? Prova anche **tre dita** (poggiale sullo schermo insieme): niente di strano?
3. L'immagine è **dritta** (non ruotata né specchiata) e tocco e immagine sono allineati?
4. Scritte e pulsanti: si leggono e si toccano comodamente?

Esito angoli e centro: [ ] SI  [ ] NO · due dita: [ ] SI  [ ] NO · immagine dritta e allineata: [ ] SI  [ ] NO · misure comode: [ ] SI  [ ] NO
Note: ______________________

### D. Tasto di accensione (fase 3.5)
1. Tasto **breve**: lo schermo si spegne. Di nuovo breve: si riaccende (schermata di blocco)?
2. Tasto **lungo** (circa 2 secondi): compare il menu con **Spegni** e **Riavvia**? Chiudilo senza scegliere (tocca fuori).
3. Per ora lascia tutto acceso: la scelta di Spegni/Riavvia è più avanti.

Esito breve: [ ] SI  [ ] NO · lungo con menu: [ ] SI  [ ] NO
Note: ______________________

### E. Fotocamere nelle quattro rotazioni (fase 5.3)
Prima accendi la **rotazione automatica** (Impostazioni → Display, oppure dalla tendina in alto). In Chromium apri `webcamtests.com` e avvia la prova della fotocamera (permesso della fotocamera: **Consenti**). Cambia fotocamera con il pulsante dell'app (frontale e posteriore).
1. Tablet **dritto** (verticale): con la frontale vedi te stesso **dritto**, non capovolto né specchiato in modo strano? Scatta una foto.
2. Ruota il tablet di **un quarto di giro a destra** (orizzontale): l'immagine resta dritta rispetto a te? Foto.
3. Ruota **capovolto** (verticale, a testa in giù): l'immagine resta dritta? Foto.
4. Ruota **un quarto di giro a sinistra**: l'immagine resta dritta? Foto.
5. Ripeti i passi 1-4 con la fotocamera **posteriore** (puntala su un oggetto con scritte, così si vede se è specchiato: le scritte si devono leggere).
6. Durante le rotazioni lo schermo ha seguito il tablet **nel verso giusto**? (conta anche per la 3.4)

Esito frontale: dritto [ ] SI [ ] NO · a destra [ ] SI [ ] NO · capovolto [ ] SI [ ] NO · a sinistra [ ] SI [ ] NO
Esito posteriore: dritto [ ] SI [ ] NO · a destra [ ] SI [ ] NO · capovolto [ ] SI [ ] NO · a sinistra [ ] SI [ ] NO
Note (quale rotazione e come appare: capovolta, specchiata, di lato): ______________________

### F. App Diagnostica (fase 4.6)
1. Apri **Diagnostica** dal launcher. Parte da sola: aspetta 10-30 secondi. Compare un **elenco per componente** (grafica, Wi-Fi, Bluetooth, audio, fotocamere, sensori, batteria...) con un esito per ognuno?
2. Tocca **Salva rapporto**. Deve dire dove l'ha salvato (Download e chiavetta).
3. Annota l'esito che l'app dà a: Wi-Fi ____ · fotocamere ____ · sensori ____ (funziona / driver con errori / nessun driver / non trovato).
4. **Non togliere la chiavetta**: il file zip si controlla dopo, in Debian (sezione Z).

Esito: elenco compare [ ] SI [ ] NO · salvataggio riuscito [ ] SI [ ] NO
Note: ______________________

### G. Finestre con tastiera e mouse Bluetooth (fase 4.5)
Torna alla home. All'inizio **nessuna** tastiera né mouse collegati: l'immagine è a tutto schermo. Le prove seguono le cinque scelte già confermate da te (attesa di 1,5 secondi prima di tornare a tutto schermo, nessun "mai" per le finestre, tastiera interna staccata in modo tablet, nessuno stato "portatile", servizio tastiera sempre residente).
1. Abbina **tastiera e mouse Bluetooth** (Impostazioni → Bluetooth). Appena entrambi sono collegati le app passano **a finestre**, una volta sola e **senza sfarfallii**?
2. Apri Chromium: sta in una finestra? **Spostala** e **ridimensionala** con il mouse. Scrivi qualcosa con la tastiera.
3. Con il **tocco**: trascina la finestra dalla barra del titolo. Il tocco funziona ancora?
4. **Spegni** tastiera e mouse: dopo circa 1,5 secondi si torna a **tutto schermo**? Riaccendili **subito** (entro un secondo): non deve cambiare nulla.
5. Collega **solo la tastiera** (mouse spento): resta a tutto schermo? Poi **solo il mouse**: resta a tutto schermo?
6. Riaccendi tutti e due: tornano le finestre. Fai una **disconnessione e riconnessione** (spegni e riaccendi il mouse): niente sfarfallii fastidiosi?
7. La tastiera a schermo e i tasti del volume funzionano ancora come prima?

Esito: passa a finestre [ ] SI [ ] NO · finestra si sposta e ridimensiona [ ] SI [ ] NO · tocco in finestra [ ] SI [ ] NO · ritorno a tutto schermo [ ] SI [ ] NO · solo tastiera/solo mouse restano a tutto schermo [ ] SI [ ] NO · riconnessione senza sfarfallii [ ] SI [ ] NO · tastiera a schermo e volume [ ] SI [ ] NO
Note: ______________________

### H. Chiavetta USB (fase 3.7)
Se la chiavetta è USB-A usa l'adattatore. **Non è la chiavetta di avvio**: ne serve un'altra.
1. Collegala: compare nell'app **Files**? Apri il file che contiene.
2. Copia un file dal tablet sulla chiavetta, poi **espelli**.
3. Facoltativo: collega una tastiera o un mouse **USB**: funziona subito?

Esito: compare [ ] SI [ ] NO · lettura [ ] SI [ ] NO · scrittura [ ] SI [ ] NO · tastiera/mouse USB [ ] SI [ ] NO [ ] non provato
Note: ______________________

### I. Facoltative (solo se hai l'hardware)
- **Cuffie con filo** (3.3): inseriscile e metti un video: il suono va in cuffia? Registra la voce da un registratore online in Chromium (permesso del microfono: Consenti) e riascolta. Toglile: il suono torna agli altoparlanti?
  Esito: suono in cuffia [ ] SI [ ] NO · loro microfono [ ] SI [ ] NO · ritorno agli altoparlanti [ ] SI [ ] NO [ ] non provato
- **Cuffie Bluetooth** (3.2): abbinale e metti un video per 5 minuti: il suono è continuo, senza buchi, e il Wi-Fi regge?
  Esito: abbinate [ ] SI [ ] NO · suono continuo [ ] SI [ ] NO · Wi-Fi regge [ ] SI [ ] NO [ ] non provato
- **Webcam USB** (5.4): collegala a caldo e apri la prova della fotocamera in Chromium: compare l'anteprima? Staccala: il tablet resta normale?
  Esito: anteprima [ ] SI [ ] NO · dopo lo stacco tutto normale [ ] SI [ ] NO [ ] non provato
Note: ______________________

## Cosa fa il server intanto (non devi fare nulla: serve solo che il tablet sia **acceso e sul Wi-Fi**)

Per la sessione principale. `<IP>` è l'indirizzo del tablet sul Wi-Fi (adb in rete, porta 5555). Tutti questi script partono in background e hanno `--stato` e `--help`.

**1. Elenco dei sensori (fase 3.4).** Da lanciare **subito dopo la sezione G**, tablet fermo e dritto:
- `adb connect <IP>:5555`
- `adb -s <IP>:5555 shell dumpsys sensorservice | head -40` deve elencare `IIO da217 Accelerometer`.
- `adb -s <IP>:5555 root` poi `adb -s <IP>:5555 shell /vendor/bin/hw/android.hardware.sensors-service.chuwi --diag 30`: con il tablet dritto i valori "per Android" devono essere circa (0, +9,8, 0).
- Confronto con ciò che c'è davvero: in Debian (alla fine) `ls /sys/bus/iio/devices/` e `cat /sys/bus/iio/devices/iio:device*/name`; l'elenco di Android deve coincidere.

**2. Controllo del disco interno durante la sessione (fase 2.6, parte Android).** Due volte: una subito, una dopo l'uso:
- `script/prove/disco-intatto.sh --tablet <IP>:5555` → ultima riga `CONTROLLO TABLET: SI`.

**3. 20 cicli di sospensione (fase 3.6, anche 5.5).** Da lanciare **dopo la sezione I, con il tablet libero** (lo schermo si spegne e si riaccende da solo; durante la prova **non toccarlo**). Ogni ciclo dura circa un minuto e mezzo, in tutto circa 40 minuti:
- `script/prove/prova-fotocamere-sospensione.sh --indirizzo <IP>:5555 20` (sospensione S3 forzata con risveglio dell'orologio, scatto con le due fotocamere a ogni risveglio, controllo del kernel). Ultima riga attesa: `FOTOCAMERE SOSPENSIONE: SI`; seguire con `--stato`.
- Il server avverte nella sessione quando la prova è finita; solo allora si può riprendere in mano il tablet.

## J. Spegnimento e riavvio dal menu (fase 3.6)
Dopo che il server ha finito i 20 cicli.
1. Tasto di accensione lungo → **Riavvia**: Android riparte da solo dalla chiavetta e arriva alla home?
2. Di nuovo tasto lungo → **Spegni**: il tablet si spegne del tutto (schermo nero, nessuna luce)?
3. Riaccendi con **F7** → chiavetta → Android. **Wi-Fi acceso**, alimentatore **collegato** fino al punto K.

Esito Riavvia: [ ] SI  [ ] NO · Spegni: [ ] SI  [ ] NO · dopo i 20 cicli tutto funzionava (tocco, Wi-Fi, suono)? [ ] SI  [ ] NO
Note: ______________________

## K. Consumo di una notte (fase 3.6) — l'ultima prova
1. Verso sera, con il tablet acceso come al punto J, **scollega l'alimentatore** e annota la **percentuale della batteria**: ___ % alle ore ____ (conviene partire da almeno 80 %: se è più bassa, carica prima e annota il valore dopo).
2. Controlla che il **Wi-Fi sia acceso e collegato**.
3. Premi il tasto di accensione **breve**: lo schermo si spegne. **Non spegnere il tablet** e non toccarlo fino al mattino. Se vuoi, il server nel frattempo misura il Wi-Fi (non serve nulla da parte tua).
4. Al mattino premi il tasto breve: annota la **percentuale della batteria**: ___ % alle ore ____. Il tablet si è riacceso e risponde? Il Wi-Fi è ancora collegato?

Esito: si è risvegliato [ ] SI  [ ] NO · Wi-Fi ancora collegato [ ] SI  [ ] NO · consumo accettabile per te [ ] SI  [ ] NO
Percentuale sera ___ % (ore ____) · mattina ___ % (ore ____) · perso in totale ___ punti in ____ ore
Note: ______________________

## Z. Al ritorno su Debian
1. Spegni Android dal menu (tasto lungo → Spegni). Accendi **senza** F7: deve partire Debian, **senza controlli del disco o schermate di riparazione** come sempre. Esito: [ ] SI  [ ] NO
2. **Lascia la chiavetta collegata** e scrivi in sessione **"sono tornato"** con le annotazioni (o una foto di questo foglio). Poi la sessione fa questi controlli; puoi anche lanciarli tu:
   - **Scatola nera**: `script/leggi-scatola-nera.sh` → ultima riga `SCATOLA NERA: SI`. Copia i registri del collaudo (kernel, logcat, fotografie periodiche) in `log/scatola-nera-<data>/` e sul server; stampa un sommario.
   - **Disco intatto (fase 2.6)**: in Debian `journalctl -b -p warning --no-pager | grep -iE 'ext4|fat|nvme|i/o error|fsck|corrupt|journal'` deve restare vuoto; `lsblk -f` uguale a `~/prima-lsblk.txt`; `sudo dumpe2fs -h /dev/<partizione-di-Debian> | grep -E 'state|Last (mount|write) time|Mount count'` con "Filesystem state: clean" e ora dell'ultimo montaggio che cambia solo per l'avvio di Debian appena fatto (confronta con `~/prima-dumpe2fs.txt`). Dettagli in `script/prove/disco-intatto-istruzioni.md`.
   - **Rapporto di Diagnostica (fase 4.6)**: la chiavetta ha una partizione `RAPPORTI` (FAT, 64 MiB). Si guarda con `lsblk -o NAME,LABEL,SIZE` (cerca l'etichetta `RAPPORTI`) e, se Debian non la apre da sola, `sudo mount -o ro /dev/<partizione> /mnt` e `ls -l /mnt`: deve esserci un file `RAPPORTO-<modello>-<data>.zip`. Aprilo (`unzip -l`) e controlla che dentro ci sia `RAPPORTO.txt` con il riepilogo per componente, e che nei registri **non** compaiano seriali, nome della rete Wi-Fi (SSID) e indirizzi MAC.
   Esito disco intatto: [ ] SI  [ ] NO · scatola nera: [ ] SI  [ ] NO · rapporto presente e leggibile: [ ] SI  [ ] NO · dati personali assenti: [ ] SI  [ ] NO
   Note: ______________________

## Se qualcosa va storto
- Una prova non riesce: annota e vai avanti.
- Il tablet si blocca: tieni premuto il tasto di accensione 10 secondi, riaccendi con F7 e riprendi dalla sezione dove eri. Se succede durante i 20 cicli o la notte, annotalo: è un dato importante.
- Il Wi-Fi si perde e il server non raggiunge il tablet: lascia il tablet com'è, riconnettilo al Wi-Fi e scrivi l'ora; il server riprende da solo.
- Il Bluetooth sparisce anche in Debian: spegni del tutto, aspetta 30 secondi, riaccendi.
