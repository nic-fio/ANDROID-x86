# Collaudo generale: le prove manuali (sul tablet, dell'utente)

Questo elenco accompagna `script/prove/collaudo.sh` (fase 6.5 del piano). Il collaudo automatico lancia le prove
che si possono fare sul server; qui ci sono tutte le altre, ricavate dai gate dei capitoli 1-5 di `PIANO.md`.
C'e' una voce per ogni gate (31 in tutto: 1.0-1.6, 2.1-2.6, 3.1-3.7, 4.1-4.6, 5.1-5.5), cosi' nessun gate resta
senza prova: `script/prove/collaudo.sh --copertura` controlla che le voci siano esattamente i gate di `PIANO.md`
e che ognuno abbia almeno una prova, automatica o manuale. Le voci dei gate che sono tutti automatici
(1.0, 1.2, 1.3, 1.4, 2.1) lo dichiarano e non chiedono nulla all'utente.

Come si usa:
1. Il collaudo automatico si lancia prima e deve dare `COLLAUDO: SI` (`collaudo.sh <prodotti>`).
2. Le prove manuali si fanno in una sessione sul Chuwi con la chiavetta scritta dalla stessa immagine dei
   prodotti collaudati. Le voci sono in ordine di gate; quelle che dipendono dall'hardware del server (RX 6800,
   banco Intel) stanno nella sezione hardware di `collaudo.sh` (`--hardware`).
3. Per ogni voce, l'esito si scrive qui accanto (riga "Esito") e poi nel **Registro dei gate di `PIANO.md`**:
   una riga per gate con data, esito (superato / NO) e traccia. Cio' che si annota deve avere una traccia:
   un registro in `log/`, una schermata in `prove/`, un rapporto, o la conferma scritta dell'utente per cio' che
   solo una persona puo' giudicare (tocco, fluidita', audio). La casella *validato* nel tabellone di `PIANO.md`
   la spunta solo la sessione principale, a traccia scritta; se un gate non passa si corregge e si ripete, non si
   va avanti con un debito. Le deroghe le concede solo l'utente e vanno nel registro con il motivo.
4. Le prove manuali NON entrano nell'esito `COLLAUDO: SI/NO` del collaudo automatico. Il collaudo generale e'
   completo solo quando il collaudo automatico dice SI e tutte le voci qui sotto hanno un esito.

Regola di metodo (regola 8 del piano): l'hardware si legge, non si suppone. Ogni numero annotato (percentuale
della batteria, sensori presenti, consumo) si confronta con quello letto da Debian sullo stesso tablet.

## Gate 1.0 - Blocco saltuario dell'emulatore

- **Prove automatiche collegate**: `avvii-di-fila` (20 avvii di fila dell'emulatore di riferimento).
- **Prova manuale**: nessuna, il gate e' tutto automatico.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale. La causa e la prova che la dimostra stanno gia' in `SERVER.md`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 1.1 - Device tree e banco di prova

- **Prove automatiche collegate**: `check-capitolo-1` (avvio in QEMU, cinque minuti stabili, impronta ChuwiAndroid, SELinux Enforcing, nessun crash).
- **Prova manuale**:
  - [ ] Revisione (la fa la sessione principale, non serve il tablet): in `device/` non c'e' nessun valore legato a un modello (risoluzione, densita', nomi di schede, identificativi di periferiche). Si legge il device tree e si cerca a mano ogni numero o nome proprio.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale (voce del gate 1.1, con "revisione device tree: ok").
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 1.2 - Kernel

- **Prove automatiche collegate**: `check-capitolo-1` (kernel 7.3.0-chuwi-android, `CONFIG: OK`, contatori a zero), `prova-kernel-qemu`.
- **Prova manuale**: nessuna, il gate e' tutto automatico.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 1.3 - Moduli e firmware

- **Prove automatiche collegate**: `check-capitolo-1` (`moduli-automatici`: moduli caricati da soli con schede diverse, firmware trovato), `prova-kernel-qemu`.
- **Prova manuale**: nessuna, il gate e' tutto automatico.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 1.4 - Avvio UEFI

- **Prove automatiche collegate**: `check-capitolo-1` (immagine disco UEFI, avvio da disco NVMe e USB senza kernel passato a mano).
- **Prova manuale**: nessuna, il gate e' tutto automatico.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 1.5 - Grafica

- **Prove automatiche collegate**: `check-capitolo-1` (virtio, scheda standard, driver forzato, nessun dispositivo DRM, schermo di base UEFI, `prova-scelta`); sezione hardware: `prova-scheda-vera` (RX 6800).
- **Prova manuale**:
  - [ ] Giudizio dell'utente: l'interfaccia vista da remoto (`scrcpy` attraverso il tunnel ssh, vedi `prova-scrcpy.sh`) e' fluida.
  - [ ] Revisione: nessuna parte della scelta del driver e' scritta a mano per un modello (`prova-scelta.sh` copre i casi, la lettura del codice di `grafica/` il resto).
  - [ ] La prova con la RX 6800 si fa con `--hardware --rx6800 <BDF>` dopo la preparazione con sudo; in alternativa a mano: `scheda-vera-prepara.sh`, `scheda-vera-avvia.sh`, `grafica/prove/prova-scheda-vera.sh`.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; schermata e registro della RX 6800 in `log/` e `prove/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 1.6 - Scrematura

- **Prove automatiche collegate**: `check-capitolo-1` (`controllo-pacchetti --richiedi-approvato`: `PACCHETTI: SI`, e le tre misure di `misure-gate`).
- **Prova manuale**:
  - [ ] Confrontare le tre misure del riepilogo (dimensione dell'immagine, memoria a riposo, tempo di avvio) con quelle annotate in `SERVER.md` (2873 MiB compressi, 1037 MiB a riposo, 5,4 s al 2026-11-29) e spiegare le differenze.
  - [ ] L'elenco dei pacchetti approvato (`device/pacchetti/elenco-approvato.txt`, `STATO: APPROVATO`) e' quello dell'utente: se cambia l'elenco serve la sua approvazione scritta.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; le misure nuove in `SERVER.md`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 2.1 - Immagine live

- **Prove automatiche collegate**: `prova-live` (8 GB in RAM con chiavetta staccata, 4 GB da chiavetta), `disco-intatto-8gb` e `disco-intatto-4gb` (stessa impronta del disco prima e dopo), `prova-menu`, `prova-live-schermo`.
- **Prova manuale**: nessuna, il gate e' tutto automatico.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 2.2 - Canale di diagnosi

- **Prove automatiche collegate**: `prova-diagnosi` (quattro avvii A-D), `prova-live-tablet` (live vera come sul tablet), `prova-scatola-nera`.
- **Prova manuale**:
  - [ ] Sul tablet: avviare dalla chiavetta e, anche se la home non arriva, leggere i registri completi dell'avvio dal server o da Debian (partizione `chuwi-log` della chiavetta con `script/leggi-scatola-nera.sh`, oppure il ricevitore sul server). Il gate chiede un avvio fatto sul tablet vero.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; copie dei registri in `log/tablet/<sessione>/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 2.3 - Primo avvio sul Chuwi

- **Prove automatiche collegate**: `prova-scrivi-chiavetta` (lo script che scrive la chiavetta: controlli di sicurezza e verifica di cio' che e' scritto).
- **Prova manuale**:
  - [ ] Scrivere la chiavetta con `script/scrivi-chiavetta.sh` (immagine del collaudo) e avviare il Chuwi: arriva alla home.
  - [ ] Archiviare i registri dell'avvio in `log/tablet/<sessione>/`.
  - [ ] Ogni correzione fatta in sessione e' generica (la conferma il revisore) oppure, se riguarda solo il Chuwi, e' isolata e dichiarata.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 2.4 - Grafica sul Chuwi

- **Prove automatiche collegate**: Sezione hardware: `prova-banco-intel` (grafica Intel vera del server passata a una VM; richiede `--hardware`).
- **Prova manuale**:
  - [ ] Sul tablet, via adb: `vendor.chuwi.gpu.vulkan` = intel, nessun "ATTENZIONE: GRAFICA SOFTWARE" nei registri, nessun `BAD_PARAMETER`.
  - [ ] Nessun difetto visibile (sfarfallii, strappi, colori sbagliati).
  - [ ] L'utente conferma che scorrimenti e animazioni sono fluidi (anche un video 1440p in Chromium).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; registri in `log/tablet/<sessione>/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 2.5 - Tocco e schermo

- **Prove automatiche collegate**: `prova-schermo` (densita', orientamento e tocco con schermi diversi in QEMU, compresa una densita' sensata scelta da sola), `prova-live-schermo`.
- **Prova manuale**:
  - [ ] Sul tablet, prova dell'utente: tocco preciso ai quattro angoli e al centro; gesti a piu' dita riconosciuti; immagine dritta e tocco allineato all'immagine; scritte e pulsanti di misura comoda.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 2.6 - Disco intatto sul tablet

- **Prove automatiche collegate**: `disco-intatto-8gb` e `disco-intatto-4gb` (la stessa verifica in macchina virtuale).
- **Prova manuale**:
  - [ ] Seguire `script/prove/disco-intatto-istruzioni.md`: in Debian, prima, `lsblk -f`, `dumpe2fs` e `fsck -n` di partenza; durante la sessione live, dal server, `script/prove/disco-intatto.sh --tablet <indirizzo:porta>` → `CONTROLLO TABLET: SI` (nessuna partizione del disco interno montata); dopo lo spegnimento, Debian parte come prima e il suo controllo del file system non segnala nulla.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; uscite dei controlli in `log/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 3.1 - Wi-Fi

- **Prove automatiche collegate**: `prova-wifi` (mac80211_hwsim: scansione, WPA2, WPA3, DHCP, riaccensione), `prova-softdep`.
- **Prova manuale**:
  - [ ] Dalle Impostazioni si vedono le reti, ci si collega a una rete protetta, si apre una pagina web.
  - [ ] Il collegamento regge un'ora di uso e un trasferimento di grandi dimensioni (`script/prove/sequenza-rete-tablet.sh` dal server, sul tablet).
  - [ ] adb via Wi-Fi funziona. L'HAL non contiene nomi di schede (revisione).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; registri di `sequenza-rete-tablet` in `log/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 3.2 - Bluetooth

- **Prove automatiche collegate**: `prova-bluetooth` (adattatore virtuale).
- **Prova manuale**:
  - [ ] Tastiera, mouse e cuffie Bluetooth si abbinano dalle Impostazioni e funzionano.
  - [ ] L'audio in cuffia e' continuo.
  - [ ] Wi-Fi e Bluetooth insieme (stesso chip sul Chuwi) non si disturbano: una pagina in streaming mentre si usa la cuffia.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 3.3 - Audio

- **Prove automatiche collegate**: `prova-audio`, `prova-microfono`, `prova-microfono-voce`, `prova-pagina-microfono-qemu`, `prova-microfono-browser`, `orologio-uscita-qemu`, `prova-filtro-apertura`; il caricamento dei driver di schede audio diverse e' in `check-capitolo-1` (`moduli-automatici`, caso AC97).
- **Prova manuale**:
  - [ ] Altoparlanti (video di prova con VLC), cuffie con filo con passaggio automatico all'inserimento, microfono (registrazione riascoltata), volume regolabile con i tasti.
  - [ ] Non automatizzato: in QEMU, con una scheda audio DIVERSA da quella HDA delle prove (per esempio AC97 o ES1370), il suono esce senza modifiche. Oggi `moduli-automatici` prova solo che il modulo si carica, non che il suono esca; va avviata la VM a mano con quella scheda e controllata l'uscita.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 3.4 - Sensori e rotazione

- **Prove automatiche collegate**: `prova-sensori` (accelerometro simulato: elenco in `dumpsys sensorservice`, rotazione, catena delle matrici; QEMU senza sensori).
- **Prova manuale**:
  - [ ] Lo schermo segue il tablet nelle quattro posizioni e nel verso giusto, con il tocco allineato.
  - [ ] L'elenco dei sensori di Android (`dumpsys sensorservice`) coincide con quelli realmente presenti (confronto con IIO letto da Debian).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 3.5 - Batteria, ricarica, luminosita', tasti

- **Prove automatiche collegate**: `prova-alimentazione` (anche senza batteria, tasti di accensione e volume), `prova-retroilluminazione`.
- **Prova manuale**:
  - [ ] Percentuale e stato di carica coerenti con quelli letti da Debian.
  - [ ] Collegare e scollegare l'alimentatore: si vede entro pochi secondi.
  - [ ] La luminosita' si regola su tutta la scala.
  - [ ] I tasti fisici (accensione: pressione breve e lunga; volume) fanno cio' che ci si aspetta.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 3.6 - Sospensione e spegnimento

- **Prove automatiche collegate**: `cicli-sospensione` (20 cicli in QEMU, riavvio e spegnimento dal menu), `prova-host-sospensione`.
- **Prova manuale**:
  - [ ] Sul tablet: venti cicli sospensione/risveglio di fila senza blocchi; al risveglio schermo, tocco, Wi-Fi, Bluetooth e audio funzionano.
  - [ ] Consumo in sospensione su una notte, misurato e accettato dall'utente.
  - [ ] Spegnimento e riavvio dal menu funzionano.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; misura del consumo in `log/` o `SERVER.md`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 3.7 - Collegamenti esterni

- **Prove automatiche collegate**: `prova-usb` (chiavette e tastiera/mouse USB a caldo in QEMU).
- **Prova manuale**:
  - [ ] Sul tablet: una chiavetta USB compare nel file manager e si legge e scrive; tastiera e mouse USB funzionano appena collegati.
  - [ ] L'esito con il monitor esterno e' annotato, qualunque sia.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale (con l'esito del monitor esterno).
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 4.1 - Chromium

- **Prove automatiche collegate**: `prova-browser` (pacchetti, pagina servita dal server, H.264+AAC), `prova-tastiera-schermo`, `prova-microfono-browser`, `orologio-uscita-qemu`.
- **Prova manuale**:
  - [ ] Sul tablet: navigazione, piu' schede, video a tutto schermo con accelerazione, tastiera a schermo nei campi di testo, accesso a Gmail e YouTube dal sito.
  - [ ] La procedura di aggiornamento (ricompilazione sulla versione stabile successiva, `app/browser/LEGGIMI.md`) e' stata eseguita una volta per davvero: annotare le due versioni.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 4.2 - WebView di sistema

- **Prove automatiche collegate**: `prova-browser` (WebView attivo `com.android.webview`, app di prova con WebView).
- **Prova manuale**:
  - [ ] La stessa procedura di aggiornamento del browser vale per il WebView ed e' stata provata: annotare la versione di partenza e quella di arrivo (`dumpsys webviewupdate`).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 4.3 - App di base

- **Prove automatiche collegate**: `giro-app` (app con icona, APK di prova installato dal file manager, voci di Impostazioni, vicoli ciechi, elenco dei pacchetti).
- **Prova manuale**:
  - [ ] Sul tablet: ogni app si apre e svolge il suo compito; un APK di prova si installa dal file manager e si avvia.
  - [ ] Le voci di Impostazioni che portano a funzioni tolte non provocano errori.
  - [ ] L'elenco delle app coincide ancora con quello approvato nella fase 1.6.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 4.4 - Maschera di primo avvio

- **Prove automatiche collegate**: `prova-primo-avvio` (tocco, mouse e tastiera, "Salta"). Serve un'immagine con la maschera accesa (`CHUWI_PRIMO_AVVIO=1`): se i prodotti del collaudo l'hanno spenta la prova da NO.
- **Prova manuale**:
  - [ ] Sul tablet: scegliendo italiano, tastiera italiana e fuso di Roma, tutto il sistema risulta in italiano, la tastiera fisica e quella a schermo hanno la disposizione giusta, l'ora e' corretta.
  - [ ] La maschera si usa sia con il tocco sia con mouse e tastiera; l'immagine senza scelte resta in inglese.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 4.5 - Finestre automatiche

- **Prove automatiche collegate**: `prova-finestre` (solo tocco a tutto schermo; tastiera e mouse a caldo passano a finestre e tornano; avvio gia' con tastiera e mouse; spostamento e ridimensionamento; nessun rimbalzo).
- **Prova manuale**:
  - [ ] Sul Chuwi, con tastiera e mouse Bluetooth: passaggio a finestre al collegamento, ritorno a tutto schermo allo scollegamento, compresa una disconnessione e riconnessione senza sfarfallii fastidiosi.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 4.6 - Altre app ad hoc

- **Prove automatiche collegate**: Nessuna: non ci sono ancora app dell'elenco approvato, quindi nessuna prova automatica.
- **Prova manuale**:
  - [ ] Per ogni app dell'elenco approvato con l'utente (candidata nota: avvisi dei siti tramite il VPS), eseguire il suo gate; se l'elenco e' vuoto, deve esserci la decisione scritta dell'utente in `PIANO.md`.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale (una riga per app, oppure la decisione di elenco vuoto).
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 5.1 - Driver nel kernel

- **Prove automatiche collegate**: `check-capitolo-1` e `prova-kernel-qemu`: il kernel con le patch delle fotocamere supera ancora le prove 1.2 e 1.3.
- **Prova manuale**:
  - [ ] Sul Chuwi: i sensori GC5035 e GC8034 risultano agganciati al loro driver e la catena di acquisizione e' completa (`dmesg`, `media-ctl -p` o equivalente).
  - [ ] Annotare quali patch sono gia' entrate nel kernel ufficiale.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; estratti di `dmesg` in `log/tablet/<sessione>/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 5.2 - Acquisizione con libcamera

- **Prove automatiche collegate**: Nessuna: il binario 5-B non e' ancora scritto, quindi non esiste una prova automatica.
- **Prova manuale**:
  - [ ] Da terminale sul tablet si salva un fotogramma da ciascuna delle due fotocamere; l'immagine e' riconoscibile, dritta e con colori plausibili (salvare i due file).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; i due fotogrammi in `prove/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 5.3 - HAL fotocamera

- **Prove automatiche collegate**: Nessuna: il binario 5-C non e' ancora scritto.
- **Prova manuale**:
  - [ ] Android elenca due fotocamere con la posizione giusta (anteriore, posteriore); un'app di prova mostra l'anteprima di ciascuna, dritta in tutte e quattro le rotazioni del tablet.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; schermate in `prove/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 5.4 - Webcam USB

- **Prove automatiche collegate**: `prova-webcam` (webcam USB finta collegata e staccata a caldo in QEMU, anteprima da cameraserver).
- **Prova manuale**:
  - [ ] Con una webcam USB VERA (la prova automatica usa una finta e non prova uvcvideo): collegata a caldo compare e mostra l'anteprima; staccandola il sistema non va in errore.
  - [ ] Su una macchina senza fotocamere integrate (PC o QEMU) la webcam funziona da sola.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 5.5 - Uso reale

- **Prove automatiche collegate**: Nessuna: manca la pagina di prova (`script/prove/pagina-fotocamera/`, binario 5-E).
- **Prova manuale**:
  - [ ] Una pagina di prova nel browser mostra video e audio da ciascuna fotocamera con il microfono.
  - [ ] Una videochiamata di prova di dieci minuti regge; l'utente giudica accettabile la qualita'.
  - [ ] Venti cicli di sospensione con la fotocamera usata prima e dopo (`cicli-sospensione.sh` sul tablet).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________
