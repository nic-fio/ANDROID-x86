# Collaudo generale: le prove manuali (sul tablet, dell'utente)

Questo elenco accompagna `script/prove/collaudo.sh` (fase 6.5 del piano). Il collaudo automatico lancia le prove
che si possono fare sul server; qui ci sono tutte le altre, ricavate dai gate dei capitoli 1-5 di `PIANO.md`.
C'e' una voce per ogni gate (32 in tutto: 1.0-1.6, 2.1-2.6, 3.1-3.7, 4.1-4.7, 5.1-5.5), cosi' nessun gate resta
senza prova: `script/prove/collaudo.sh --copertura` controlla che le voci siano esattamente i gate di `PIANO.md`
e che ognuno abbia almeno una prova, automatica o manuale. Le voci dei gate che sono tutti automatici
(1.0, 1.2, 1.3, 1.4, 2.1) lo dichiarano e non chiedono nulla all'utente.

## Tabella di corrispondenza gate -> prove

Un gate per riga: 32 gate (1.0-1.6, 2.1-2.6, 3.1-3.7, 4.1-4.7, 5.1-5.5), uguali alle fasi `### N.N` dei capitoli 1-5 di
`PIANO.md` (le righe del Registro dei gate e del tabellone che portano un numero di fase sono queste 32; le altre righe
sono gate di binario, coperti dalle stesse prove). Ogni gate ha almeno una voce, automatica, con hardware o manuale.
La tabella e' prodotta dal catalogo di `collaudo.sh`: dopo ogni modifica si rigenera con `collaudo.sh --tabella` e
`collaudo.sh --copertura` controlla che gate e voci coincidano con `PIANO.md`.

<!-- tabella:inizio (collaudo.sh --tabella) -->
| Gate | Titolo | Prove automatiche (server, QEMU) | Con hardware vero (--hardware) | Prova manuale |
|---|---|---|---|---|
| 1.0 | Blocco saltuario dell'emulatore | `avvii-di-fila` | - | no, tutto automatico |
| 1.1 | Device tree e banco di prova | `check-capitolo-1` | - | si (voce Gate 1.1) |
| 1.2 | Kernel | `check-capitolo-1`, `prova-kernel-qemu` | - | no, tutto automatico |
| 1.3 | Moduli e firmware | `check-capitolo-1`, `prova-kernel-qemu` | - | no, tutto automatico |
| 1.4 | Avvio UEFI | `check-capitolo-1` | - | no, tutto automatico |
| 1.5 | Grafica | `check-capitolo-1` | `prova-scheda-vera` | si (voce Gate 1.5) |
| 1.6 | Scrematura | `check-capitolo-1` | - | si (voce Gate 1.6) |
| 2.1 | Immagine live | `prova-menu`, `prova-live`, `disco-intatto-8gb`, `disco-intatto-4gb`, `prova-live-schermo` | - | no, tutto automatico |
| 2.2 | Canale di diagnosi | `prova-diagnosi`, `prova-live-tablet`, `prova-scatola-nera`, `prova-scatola-nera-amici` | - | si (voce Gate 2.2) |
| 2.3 | Primo avvio sul Chuwi | `prova-scrivi-chiavetta` | - | si (voce Gate 2.3) |
| 2.4 | Grafica sul Chuwi | - | `prova-banco-intel` | si (voce Gate 2.4) |
| 2.5 | Tocco e schermo | `prova-schermo`, `prova-live-schermo` | - | si (voce Gate 2.5) |
| 2.6 | Disco intatto sul tablet | `disco-intatto-8gb`, `disco-intatto-4gb` | - | si (voce Gate 2.6) |
| 3.1 | Wi-Fi | `prova-wifi`, `prova-wifi-senza-p2p`, `prova-analizza-fase`, `prova-softdep` | - | si (voce Gate 3.1) |
| 3.2 | Bluetooth | `prova-bluetooth` | - | si (voce Gate 3.2) |
| 3.3 | Audio | `prova-audio`, `prova-microfono`, `prova-microfono-voce`, `prova-audio-usb`, `prova-jack-simulato`, `prova-filtro-apertura`, `prova-pagina-microfono-qemu`, `prova-microfono-browser`, `orologio-uscita-qemu`, `prova-sequenza-rete-qemu` | - | si (voce Gate 3.3) |
| 3.4 | Sensori e rotazione | `prova-sensori` | - | si (voce Gate 3.4) |
| 3.5 | Batteria, ricarica, luminosita', tasti | `prova-alimentazione`, `prova-retroilluminazione` | - | si (voce Gate 3.5) |
| 3.6 | Sospensione e spegnimento | `cicli-sospensione`, `prova-host-sospensione` | - | si (voce Gate 3.6) |
| 3.7 | Collegamenti esterni | `prova-usb` | - | si (voce Gate 3.7) |
| 4.1 | Browser (Firefox) | `prova-browser`, `prova-tastiera-schermo`, `prova-microfono-browser`, `orologio-uscita-qemu`, `prova-sequenza-rete-qemu` | - | si (voce Gate 4.1) |
| 4.2 | WebView di sistema | `prova-browser` | - | si (voce Gate 4.2) |
| 4.3 | App di base | `giro-app` | - | si (voce Gate 4.3) |
| 4.4 | Maschera di primo avvio | `prova-primo-avvio` | - | si (voce Gate 4.4) |
| 4.5 | Finestre automatiche | `prova-finestre` | - | si (voce Gate 4.5) |
| 4.6 | Altre app ad hoc | `prova-diagnostica` | - | si (voce Gate 4.6) |
| 4.7 | Aspetto e personalizzazione | `giro-app`, `prova-schermata-vuota` | - | si (voce Gate 4.7) |
| 5.1 | Driver nel kernel | `check-capitolo-1` | - | si (voce Gate 5.1) |
| 5.2 | Acquisizione con libcamera | `prova-libcamera` | - | si (voce Gate 5.2) |
| 5.3 | HAL fotocamera | `prova-fotocamera-hal` | - | si (voce Gate 5.3) |
| 5.4 | Webcam USB | `prova-webcam` | - | si (voce Gate 5.4) |
| 5.5 | Uso reale | `prova-pagina-fotocamera-qemu` | - | si (voce Gate 5.5) |
<!-- tabella:fine -->

Prove automatiche: 37 nel collaudo (comprese le cinque prove del browser, adeguate a Firefox) (di cui `check-capitolo-1` raccoglie in un solo lancio le prove 1.1-1.6, compresi
`prova-esc`, `prova-codec`, `controllo-pacchetti`, `misure-gate`, `moduli-automatici`, `prova-grafica-qemu` e
`prova-scelta`) piu' 2 con hardware vero (`prova-banco-intel`, `prova-scheda-vera`), che partono solo con `--hardware`.

Strumenti che non entrano nel catalogo perche' lavorano sul tablet vero o hanno bisogno di una persona (si lanciano dal
server e si annotano nella voce del gate indicata): `prova-fotocamere-sospensione.sh` (3.6, 5.5), `raccogli-wifi.sh` (3.1),
`sequenza-rete-tablet.sh` e `pagina-microfono-tablet.sh` (3.3, 4.1), `orologio-uscita-qemu.sh --indirizzo` (3.3),
`leggi-scatola-nera.sh` (2.2), `disco-intatto.sh --tablet` (2.6), `prova-scrcpy.sh` (1.5), `scrivi-chiavetta.sh` (2.3).
Strumenti di sola diagnosi, senza esito SI/NO da collaudare: `diagnosi-schermo-spento.sh`.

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

- **Prove automatiche collegate**: `check-capitolo-1` (avvio in QEMU, cinque minuti stabili, impronta AOSP/chuwiandroid_x86_64, SELinux Enforcing, nessun crash).
- **Prova manuale**:
  - [ ] Revisione (la fa la sessione principale, non serve il tablet): in `device/` non c'e' nessun valore legato a un modello (risoluzione, densita', nomi di schede, identificativi di periferiche). Si legge il device tree e si cerca a mano ogni numero o nome proprio.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale (voce del gate 1.1, con "revisione device tree: ok").
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 1.2 - Kernel

- **Prove automatiche collegate**: `check-capitolo-1` (kernel 7.3.0-aosp-live, `CONFIG: OK`, contatori a zero), `prova-kernel-qemu`.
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

- **Prove automatiche collegate**: `prova-wifi` (mac80211_hwsim: scansione, WPA2, WPA3, DHCP, riaccensione), `prova-wifi-senza-p2p` (la stessa con radio senza P2P-device, come la scheda Intel del tablet: `prova-wifi.sh --senza-p2p-device`), `prova-softdep`, `prova-analizza-fase` (analisi dei "missed beacons" di `raccogli-wifi.sh` su dati sintetici).
- **Prova manuale**:
  - [ ] Dalle Impostazioni si vedono le reti, ci si collega a una rete protetta, si apre una pagina web.
  - [ ] Il collegamento regge un'ora di uso e un trasferimento di grandi dimensioni (`script/prove/sequenza-rete-tablet.sh` dal server, sul tablet).
  - [ ] Stabilita' misurata sul tablet: `script/prove/raccogli-wifi.sh` (raccolta a fasi di dmesg, segnale e missed beacons, analisi in `analizza-fase.py`) su un'ora di uso, senza raffiche di missed beacons non spiegate.
  - [ ] adb via Wi-Fi funziona. L'HAL non contiene nomi di schede (revisione).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; registri di `sequenza-rete-tablet` e di `raccogli-wifi` in `log/`.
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

- **Prove automatiche collegate**: `prova-audio`, `prova-microfono`, `prova-microfono-voce`, `prova-audio-usb`, `prova-jack-simulato`, `prova-filtro-apertura`; nel browser (Firefox, permessi dal profilo): `prova-pagina-microfono-qemu`, `prova-microfono-browser`, `orologio-uscita-qemu`, `prova-sequenza-rete-qemu` (sequenza di rete con voce e audio come sul tablet); il caricamento dei driver di schede audio diverse e' in `check-capitolo-1` (`moduli-automatici`, caso AC97).
- **Prova manuale**:
  - [ ] Altoparlanti (video di prova con VLC), cuffie con filo con passaggio automatico all'inserimento, microfono (registrazione riascoltata), volume regolabile con i tasti.
  - [ ] Cuffie USB-C (JBL Tune 310C, R-A11): collegarle con l'immagine `amici` accesa. (1) Ascolto: avviare un video o un brano, il suono deve passare da solo alle cuffie (altoparlanti muti); scollegando torna agli altoparlanti. (2) Microfono: registratore o la pagina del microfono in Firefox (`pagina-microfono-tablet.sh`), con le cuffie inserite l'ingresso e' quello delle cuffie, parlando si vede il livello muoversi. (3) Tre tasti del telecomando: volume su e giu' cambiano il volume multimediale, il tasto centrale mette in pausa e riprende il brano. In caso di problemi: `adb shell dumpsys media.audio_policy | grep -i usb`, `adb shell cat /proc/asound/cards`, `adb logcat -s AHAL_ModuleUsb AHAL_StreamUsb UsbAlsaManager`, `adb shell getevent -lp` (i tasti compaiono come KEY_VOLUMEUP, KEY_VOLUMEDOWN, KEY_PLAYPAUSE).
  - [ ] Cuffie col jack da 3,5 mm (Hi10 X1): con `adb shell getevent -lp` cercare un dispositivo "... Headphone" con SW_HEADPHONE_INSERT e SW_MICROPHONE_INSERT (se invece compare solo il controllo ALSA "Headphone Jack", vedere `tinymix`/`amixer`: il piano prevede un ripiego). Inserire cuffie senza microfono e poi con microfono: `adb shell dumpsys media.audio_policy | grep -i wired` deve mostrare Wired Headphones / Wired Headset; l'audio esce dalle cuffie, il microfono registra dal pin delle cuffie e non dal microfono interno; estraendo il jack tutto torna come prima.
  - [ ] Microfono nel browser sul tablet: `script/prove/pagina-microfono-tablet.sh` (→ `PAGINA MICROFONO TABLET: SI`) e `script/prove/sequenza-rete-tablet.sh` (le stesse prove di `prova-microfono-browser` e `prova-sequenza-rete-qemu`, ma sul dispositivo vero); l'orologio d'uscita sul tablet con `orologio-uscita-qemu.sh --seriale <indirizzo>`.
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
  - [ ] Sul tablet: `script/prove/prova-fotocamere-sospensione.sh --indirizzo <IP> 20` (cicli S3 forzati con risveglio RTC, dal server via adb in rete → `FOTOCAMERE SOSPENSIONE: SI`), oppure `cicli-sospensione.sh` sul dispositivo; venti cicli sospensione/risveglio di fila senza blocchi; al risveglio schermo, tocco, Wi-Fi, Bluetooth e audio funzionano.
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

- **Prove automatiche collegate**: `prova-browser` (pacchetti, pagina servita dal server, H.264+AAC), `prova-tastiera-schermo`; nel browser (Firefox): `prova-microfono-browser`, `orologio-uscita-qemu`, `prova-sequenza-rete-qemu`.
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

- **Prove automatiche collegate**: `prova-diagnostica` (app Diagnostica 4-G in QEMU: rapporto zip, partizione FAT `chuwi-rapporti` letta dopo lo spegnimento, nessun serial ne' MAC in chiaro, nessun rifiuto SELinux nuovo). La scatola nera (`prova-scatola-nera`) e' collegata al gate 2.2.
- **Prova manuale**:
  - [ ] Per ogni app dell'elenco approvato con l'utente, eseguire il suo gate; oggi l'elenco contiene l'app Diagnostica: sul Chuwi il rapporto torna coerente con `ANALISI-TABLET.md` (Wi-Fi Intel CNVi, accelerometro con la sua voce hwdb, IPU6 e due sensori, ALC269) e un amico riesce a mandare il file senza aiuto (zip leggibile da Windows nella partizione `RAPPORTI`). Se si aggiungono altre app, una riga ciascuna; se l'elenco tornasse vuoto, serve la decisione scritta dell'utente in `PIANO.md`.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale (una riga per app, oppure la decisione di elenco vuoto).
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 4.7 - Aspetto e personalizzazione

- **Prove automatiche collegate**: `giro-app` (voci di Impostazioni senza vicoli ciechi); le schermate di icone, "Sfondo e stile" e suoni si guardano a mano, e `controllo-pacchetti.sh` verifica che non manchino avvisi di licenza.
- **Prova manuale**:
  - [ ] Sul Chuwi: icone, "Sfondo e stile" con Electric Blue selezionabile, suoni di suoneria e notifica presenti e riproducibili, Impostazioni senza voci vuote; giudizio dell'utente.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 5.1 - Driver nel kernel

- **Prove automatiche collegate**: `check-capitolo-1` e `prova-kernel-qemu`: il kernel con le patch delle fotocamere supera ancora le prove 1.2 e 1.3.
- **Prova manuale**:
  - [ ] Sul Chuwi: i sensori GC5035 e GC8034 risultano agganciati al loro driver e la catena di acquisizione e' completa (`dmesg`, `media-ctl -p` o equivalente).
  - [ ] Annotare quali patch sono gia' entrate nel kernel ufficiale.
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; estratti di `dmesg` in `log/tablet/<sessione>/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 5.2 - Acquisizione con libcamera

- **Prove automatiche collegate**: `prova-libcamera` (in QEMU con la fotocamera virtuale vimc: `cam` elenca e salva fotogrammi validi, anche nel dominio SELinux proprio; la pipeline `simple` con softISP su un sensore vero resta da provare sul tablet).
- **Prova manuale**:
  - [ ] Da terminale sul tablet si salva un fotogramma da ciascuna delle due fotocamere; l'immagine e' riconoscibile, dritta e con colori plausibili (salvare i due file).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale; i due fotogrammi in `prove/`.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________

## Gate 5.3 - HAL fotocamera

- **Prove automatiche collegate**: `prova-fotocamera-hal` (in QEMU con vimc: una fotocamera di tipo libcamera con la posizione dichiarata, anteprima attraverso cameraserver a due dimensioni, tre aperture di fila; le quattro rotazioni e i sensori veri restano da provare sul tablet).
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

- **Prove automatiche collegate**: `prova-pagina-fotocamera-qemu` (la pagina di prova `script/prove/pagina-fotocamera/` nel Firefox di una VM, con la webcam finta: anteprima, foto, registrazione, videochiamata locale). Il gate si prova per davvero solo sul tablet: la qualita' delle fotocamere vere, la videochiamata di dieci minuti, il giudizio dell'utente e la sospensione (`prova-fotocamere-sospensione.sh`, manuale perche' l'IPU6 non esiste in QEMU).
- **Prova manuale**:
  - [ ] Sul tablet, `script/prove/pagina-fotocamera/pagina-fotocamera.sh --indirizzo <IP>`: la pagina nel browser mostra video e audio da ciascuna fotocamera con il microfono.
  - [ ] Una videochiamata di prova di dieci minuti regge; l'utente giudica accettabile la qualita'.
  - [ ] Venti cicli di sospensione con la fotocamera usata prima e dopo (`script/prove/prova-fotocamere-sospensione.sh --indirizzo <IP> 20` dal server, sul tablet; → `FOTOCAMERE SOSPENSIONE: SI`).
- **Dove si annota l'esito**: riga del gate nel Registro dei gate di `PIANO.md` (data, esito, traccia); la casella *validato* nel tabellone la spunta la sessione principale.
- **Esito**: [ ] SI   [ ] NO    Data: ________    Traccia: ______________________________
