# Catalogo dei problemi e delle soluzioni

Tutti i problemi incontrati nello sviluppo di CHUWI-ANDROID, con la causa e la soluzione adottata, in un posto solo. È la base di conoscenza per il riconoscimento dell'hardware: chi porta il sistema su un dispositivo nuovo cerca qui prima di indagare da capo.

- **Come è nato**: il 2026-12-07, da 622 schede estratte da tutte le fonti del progetto (`PIANO.md`, `analisi/storia-piano.md`, `analisi/*.md`, i documenti della radice, i 22 `LEGGIMI.md`, la storia git), fuse per sintomo e causa in 404 schede, poi 15 doppioni fra aree ridotti a rimando ("Unita a"): 389 problemi distinti, 183 regole generali. Le fonti restano il riferimento: ogni scheda le cita.
- **Codici**: ogni scheda ha un codice stabile (`GRA-07`). Non si rinumera: le schede nuove prendono il numero successivo dell'area, anche se l'ordine per stato si rompe.
- **Stato**: *aperto* (causa o soluzione da trovare), *aggirato* / *limite noto* (si convive, con il motivo), *risolto*. Dentro ogni area: prima gli aperti, poi gli aggirati, poi i risolti (all'atto della creazione).
- **Fonti discordi**: dove le fonti si contraddicono la scheda lo dice e spiega quale versione ha scelto.
- **Regola di aggiornamento**: ogni problema trovato o risolto aggiunge o aggiorna la sua scheda nello stesso commit della correzione (vedi `CLAUDE.md`).
- **Regole generali**: in fondo, le regole per altri dispositivi ricavate dalle schede, con i codici da cui vengono.

## Indice

| Area | Codice | Schede | Aperte |
|---|---|:-:|:-:|
| Avvio | AVV | 17 | 1 |
| Kernel e moduli | KER | 31 | 3 |
| Immagine live e chiavetta | LIV | 31 | 1 |
| Grafica | GRA | 28 | 10 |
| Tocco, schermo e finestre | TOC | 29 | 5 |
| Wi-Fi | WIF | 14 | 1 |
| Bluetooth | BLU | 16 | 1 |
| Audio | AUD | 21 | 0 |
| Sensori | SEN | 11 | 1 |
| Batteria e alimentazione | BAT | 9 | 4 |
| Sospensione | SOS | 8 | 2 |
| Fotocamere | FOT | 42 | 6 |
| Browser e app | APP | 39 | 3 |
| SELinux | SEL | 47 | 7 |
| Sicurezza e aggiornamenti | SIC | 3 | 1 |
| Compatibilità con altri dispositivi | COM | 2 | 1 |
| Compilazione | CMP | 31 | 2 |
| Server | SRV | 13 | 0 |
| Strumenti e prove | STR | 62 | 5 |
| Altro | ALT | 2 | 2 |
| **Totale** | | **456** | **56** |

Le schede ridotte a "Unita a" (doppioni fusi) non sono contate. Totali ricalcolati il 2026-12-12 contando le schede reali (AVV 17, LIV 31 con LIV-32, APP 39 con APP-40, TOC-31 aggiunta il 2026-12-12; somma della tabella 456).

## Avvio

### AVV-01 · Caricamento sincrono dei moduli in ueventd: avvio lento e ordine di caricamento fragile
- **Sintomo**: moduli con inizializzazione lunga "possono bloccare gli eventi seguenti" (README ueventd); esperienza Android-x86 (Android 6): regressioni di ordine (`gpio_keys` caricato prima di `i2c_designware`, tasti non rilevati), moduli di troppo (driver Broadcom `wl`), blacklist ignorata, dipendenza dall'ordine di `modules.alias`.
- **Dove**: ueventd su hardware con molti driver
- **Causa**: ciclo principale non parallelo di default; dipende da `modules.softdep`/`dep` corretti.
- **Soluzione**: da misurare in QEMU e sul tablet; opzioni `parallel_ueventd_main_loop*`; test su più hardware. Provato il 2026-12-09 (R-A9, AVV-17): `parallel_ueventd_main_loop` in QEMU lascia `/dev/dri` vuota e Android non parte, quindi è spento; resta `parallel_restorecon`.
- **Stato**: aperto (`parallel_restorecon` in uso, ciclo parallelo scartato: AVV-17)
- **Regola per altri dispositivi**: provare l'ordine di caricamento su ogni hardware (input prima di i2c).
- **Date**: 2026-11-27
- **Riferimenti**: a-moduli.md sezione 2 (Android-x86), Rischi
- **Fonti**: analisi

### AVV-02 · Primo avvio: lingua in inglese, fuso orario UTC/GMT, maschera di primo avvio spenta
- **Sintomo**: il sistema parte in inglese e arriva alla schermata di blocco; l'ora può essere sbagliata (all'avvio fuso UTC/GMT, da cambiare a mano); la maschera che chiede lingua e fuso orario esiste (`PRIMO AVVIO: SI`) ma nella live è spenta (`CHUWI_PRIMO_AVVIO=0`) perché, se accesa, ricomparirebbe a ogni avvio.
- **Dove**: Chuwi Hi10 X1 (immagini `tablet-22` e precedenti; `tablet-10` per la maschera), immagine live
- **Causa**: nessun fuso orario predefinito impostato (rimandato alla maschera di primo avvio, voce (p) "rifiniture rimandate"); la live riparte da capo a ogni avvio, quindi la maschera ricomparirebbe sempre.
- **Soluzione**: fuso predefinito `persist.sys.timezone=Europe/Rome` in `PRODUCT_SYSTEM_PROPERTIES` (binario R2, modificabile dall'utente, incluso in `tablet-23`); maschera pronta ma spenta fino alla versione installabile. Lingua: dal 2026-12-09 (R-A9 P2, decisione dell'utente) predefinito l'inglese americano: `PRODUCT_LOCALES := en_US it_IT` (`ro.product.locale=en-US`, italiano selezionabile); prima (4-H6, 2026-12-08) era `it_IT en_US` (`it-IT`). L'elenco completo delle lingue resta. Il fuso e la lingua restano modificabili da Impostazioni (`persist.sys.timezone`, `persist.sys.locale` in `/data` prevalgono).
- **Stato**: lingua cambiata il 2026-12-09 (R-A9 P2): su una build di sviluppo di `binario-A9` avviata in QEMU `getprop ro.product.locale` = `en-US` (e `persist.sys.locale` vuota), anche nel `build.prop` di system e product. Storico, risolto in QEMU (4-H6, 2026-12-08): su una build del ramo 4-H-rifiniture `ro.product.locale=it-IT`, interfaccia in italiano ("Cerca", ora a 24 ore), `persist.sys.timezone=Europe/Rome`, `auto_time_zone=1`; con la rete (NTP da time.android.com, nessun NITZ) il fuso resta Europe/Rome (`cmd time_zone_detector get_time_zone_state` = Europe/Rome). Resta da vedere sul tablet. La maschera di primo avvio resta spenta (binario 4-H7). Storico: fonti discordi sul fuso: `USO.md` (2026-12-06) lo dava aperto, piano/git lo davano risolto con `Europe/Rome`; AVV-08 confermava GMT su `tablet-22` e Europe/Rome su `tablet-23`.
- **Date**: 2026-12-04 (maschera); 2026-12-06 (fuso)
- **Riferimenti**: commit babb614; binario R2; `USO.md` sezioni 4 e 7; `FATTIBILITA.md` "Scelte già prese" (Lingua); storia-piano.md "Dove siamo (2026-12-04, 15:53)", "Decisioni dell'utente del 2026-12-06", "Rifiniture rimandate"; PIANO.md Registro dei gate (tablet-22, tablet-23)
- **Fonti**: documenti, git, storia, piano

### AVV-03 · HAL `boot` (A/B) non applicabile alla live: il processo muore senza `misc`/slot
- **Sintomo**: la live non ha la doppia serie di partizioni dei telefoni; `libboot_control.cpp:195-213` `Init()` fallisce senza `ro.boot.slot_suffix` o senza dispositivo `misc`; `BootControl.cpp:27-29` ha `CHECK(impl_.Init())` e il processo muore.
- **Dove**: AOSP 17 (`hardware/interfaces/boot`), immagine live
- **Causa**: HAL pensato per dispositivi A/B; assenza di partizioni A/B.
- **Soluzione**: la live non A/B non dichiara l'HAL boot (come goldfish/emulatore di AOSP, `AB_OTA_UPDATER := none`); vold, BootControlClient e RecoverySystemService tollerano l'assenza. Da provare dal vero che l'avvio non si blocchi per un HAL mancante (capitoli 1 e 3); non determinato quanto dura la ricerca HIDL senza `hwservicemanager`.
- **Stato**: aggirato
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md Verifica 4, Rischi; `FATTIBILITA.md` risposta b
- **Fonti**: analisi, documenti

### AVV-04 · Il logd perde i messaggi dei servizi nei primi secondi di avvio
- **Sintomo**: il servizio `chuwi-audio-volumi` gira a 3,6 s e logcat non ne ha traccia. AUD-13 (stesso problema): logd perde i messaggi dei primi secondi, quindi l'esito del servizio dei volumi non si leggeva.
- **Dove**: Android all'avvio.; QEMU / tablet (build debuggable)
- **Causa**: nei primi secondi di avvio logd perde i messaggi dei servizi.
- **Soluzione**: il servizio parte da `on property:logd.ready=true`; l'esito vero sta nelle proprietà `vendor.chuwi.audio.volumi` (`<scheda>:<scritti>/<confermati>`, es. `0:2/2`) e `vendor.chuwi.audio.ingresso`. `stdio_to_kmsg` è stato provato e scartato: le build debuggable scrivono su `/dev/kmsg_debug`, di cui il vendor non può nemmeno citare l'etichetta (tipo non pubblico). Tentativo del 2026-12-04 (da AUD-13, commit ee82955, 009b2d0, a31a03d, 8246495): esito nella proprietà `vendor.chuwi.audio.volumi`; servizio che scrive anche nel registro del kernel (`stdio_to_kmsg`) con regola sepolicy di scrittura su `kmsg_debug_device`; prova-audio che legge dmesg e alza il volume multimediale; LEGGIMI con il registro del servizio. Cronologia dai commit: `stdio_to_kmsg` adottato in ee82955 (2026-12-04 14:47) e tolto in 8246495 (15:02, "via stdio_to_kmsg"); vale quindi "provato e scartato".
- **Stato**: aggirato (l'esito si legge dalle proprietà, non dal registro)
- **Regola per altri dispositivi**: per esiti di servizi di avvio usare proprietà leggibili dalla shell, non il logcat.
- **Date**: 2026-12-04
- **Riferimenti**: hal/audio/LEGGIMI.md, sezione "Volumi: chuwi-audio-volumi"; commit ee82955, 009b2d0, a31a03d, 8246495
- **Fonti**: leggimi, git

### AVV-05 · Il menu di avvio non risponde al tocco
- **Sintomo**: serve una tastiera (anche USB) per scegliere dal menu di avvio; se il menu non compare tenere premuta la barra spaziatrice subito dopo il logo del firmware.
- **Dove**: Chuwi Hi10 X1 e in generale la chiavetta live.
- **Causa**: il menu non risponde al tocco (la fonte non dà altro).
- **Soluzione**: nessuna; senza tastiera parte da sola la voce predefinita. Superato da R-I (2026-12-11): menu visibile a due voci, timeout 5 s; senza tastiera parte da sola la live dopo 5 s. (Prima, dal 2026-12-09 (R-A9 P1, LIV-25) il menu è nascosto (`timeout 0`, niente più attesa di 3 s) e si apre tenendo premuto un tasto subito dopo il logo del firmware; senza tastiera non si possono aggiungere i parametri (`chuwi.live=ram|chiavetta`, `chuwi.diagnosi=1`).)
- **Stato**: limite noto
- **Regola per altri dispositivi**: tenere a portata una tastiera USB: serve a scegliere "Installa" dal menu (visibile 5 s) e ad aggiungere parametri con **e**; senza tastiera parte da sola la live dopo 5 s (e si installa con l'app grafica). Il tasto del menu di avvio del firmware dipende dal produttore (Chuwi: F7).
- **Date**: 2026-12-06
- **Riferimenti**: `USO.md`, sezioni 2 e 4
- **Fonti**: documenti

### AVV-06 · Secure Boot deve essere spento; serve UEFI x86_64
- **Sintomo**: requisito: UEFI 64 bit con Secure Boot spento (si spegne dalle impostazioni del firmware); 4 GB di RAM come minimo.
- **Dove**: tutti i dispositivi.
- **Causa**: immagine non firmata per Secure Boot (la fonte non lo spiega esplicitamente).
- **Soluzione**: spegnere Secure Boot nel firmware.
- **Stato**: limite noto
- **Regola per altri dispositivi**: Secure Boot da spegnere su ogni dispositivo.
- **Date**: 2026-12-06
- **Riferimenti**: `USO.md`, sezione 2; `FATTIBILITA.md`, "Requisiti minimi"
- **Fonti**: documenti

### AVV-07 · Android legge solo il primo `androidboot.selinux`: l'override sostituisce, non aggiunge
- **Sintomo**: per avviare in permissive il parametro nella riga di comando non basta se ne esiste già uno nel file del prodotto.
- **Dove**: banco di prova e chiavette.
- **Causa**: Android legge il PRIMO `androidboot.selinux`; l'override dei parametri `androidboot.*` sostituisce quello del file, non lo aggiunge.
- **Soluzione**: usare gli strumenti che sostituiscono il parametro: `scheda-vera-avvia.sh <BDF> --selinux permissive`, `QEMU_SELINUX=permissive` (`avvio-qemu.sh`, `prova-grafica-qemu.sh`, `moduli-automatici.sh`), `avvio/immagine-da-prodotti.sh --cmdline androidboot.selinux=permissive`; su dispositivo acceso (debuggable) `adb root` e `setenforce 0`. Dal 2026-11-29 il predefinito è enforcing (`device/cmdline.txt` e `device/moduli/cmdline.txt`).
- **Stato**: limite noto
- **Date**: 2026-11-29
- **Riferimenti**: grafica/LEGGIMI.md, sezioni "Verso enforcing: come si prova" e "Esito in enforcing"
- **Fonti**: leggimi

### AVV-08 · Fuso orario UTC/GMT all'avvio
- **Unita a**: AVV-02 (stesso problema; dettagli nella scheda principale)
- **Stato**: vedi AVV-02 (verificato in QEMU il 2026-12-08)

### AVV-09 · Emulatore di riferimento che si blocca saltuariamente all'avvio (GLAsyncSwap)
- **Unita a**: STR-33 (stesso problema; dettagli nella scheda principale)

### AVV-10 · Messa a punto del primo avvio della nostra immagine in QEMU (fase 1.1: montaggi, moduli, SELinux grafica software, audio, SurfaceFlinger)
- **Sintomo**: nel primo avvio del nostro bersaglio servivano correzioni al device tree: montaggio di `/data` e `/metadata`, caricamento dei moduli del kernel provvisorio, etichette SELinux della grafica software, policy audio, proprietà di SurfaceFlinger, flag della barra delle bolle.
- **Dove**: QEMU (binario 1-A, gate 1.1), device tree generico x86_64
- **Causa**: non trovata (le fonti elencano solo le correzioni).
- **Soluzione**: sistemati `mount_all`, caricamento dei moduli, sepolicy di gralloc, HAL audio primary + bluetooth, riga di comando del kernel, proprietà di SurfaceFlinger, flag bubble bar; metadata in ext4 e guest tenuto sveglio (`QEMU_SVEGLIO`) in `avvio-qemu.sh`; aggiunta `CHUWI_COMPONENTI_ESCLUSI`, `dtb.img`, funzioni dichiarate in più e correzioni a feature e commento. Con il kernel provvisorio il banco va usato con `QEMU_VGA=virtio`.
- **Stato**: risolto (fase 1.1 validata: l'immagine arriva alla home in QEMU, ab5088d)
- **Date**: 2026-11-28
- **Riferimenti**: 688e4dc, 93ac457, c3e000d, ab5088d; `device/`, `device/pacchetti/`; PIANO.md: Registro dei gate (Binario 1-A)
- **Fonti**: git, piano

### AVV-11 · Primo avvio sul Chuwi: la home non veniva raggiunta (correzioni da registri: retroilluminazione, softdep, quirk pannello, minigbm)
- **Sintomo**: nelle prime sessioni sul Chuwi la home non veniva raggiunta; è stata raggiunta alla seconda sessione con la voce "dalla chiavetta" e alla quarta con l'avvio normale.
- **Dove**: Chuwi Hi10 X1; immagini `tablet-N` (prime sessioni, 2026-12-03)
- **Causa**: non trovata come causa unica; le correzioni elencate sono: minigbm, retroilluminazione via ueventd, softdep, quirk del pannello nel kernel (specifica del Chuwi, isolata e dichiarata).
- **Soluzione**: correzioni tutte generiche e rivedute (minigbm, retroilluminazione via ueventd, softdep), più quirk del pannello nel kernel dichiarata e isolata.
- **Stato**: risolto
- **Regola per altri dispositivi**: ogni correzione emersa dal primo avvio deve essere generica oppure, se riguarda solo il Chuwi, isolata e dichiarata come tale (criterio del gate 2.3).
- **Date**: 2026-12-03
- **Riferimenti**: `log/tablet/`; PIANO.md: 2.3 Primo avvio sul Chuwi, Registro dei gate (2.3)
- **Fonti**: piano

### AVV-12 · Voci di avvio "auto" e "in RAM": Android parte ma resta la console (headless)
- **Unita a**: GRA-25 (stesso problema; dettagli nella scheda principale)

### AVV-13 · Android non trova il disco di avvio su virtio-blk in QEMU
- **Sintomo**: non detto
- **Dove**: QEMU (banco di prova)
- **Causa**: Android trova il disco di avvio con `boot_part_uuid` solo su mmc, nvme e scsi, non su virtio-blk.
- **Soluzione**: variabile `QEMU_DISCO_TIPO` (virtio, nvme, usb, sata); `nvme` predefinito nel modo `--disco`; nel modo cartella resta virtio; con usb o sata non si scrive `androidboot.boot_devices`.
- **Stato**: risolto
- **Regola per altri dispositivi**: il disco di avvio viene ritrovato tramite `boot_part_uuid` solo se è mmc, nvme o scsi.
- **Date**: 2026-11-28
- **Riferimenti**: 8f980b4
- **Fonti**: git

### AVV-14 · Kernel provvisorio ancora attivo quando c'è il componente moduli
- **Sintomo**: non detto
- **Dove**: device tree generico x86_64 (compilazione dell'immagine)
- **Causa**: non trovata
- **Soluzione**: il kernel provvisorio si spegne quando è presente il componente moduli.
- **Stato**: risolto
- **Date**: 2026-11-28
- **Riferimenti**: b018f87; device/moduli
- **Fonti**: git

### AVV-15 · `/odm/etc/ueventd.rc` è un file solo: i nodi delle fotocamere devono avere permessi `0660 system camera`
- **Sintomo**: i nodi `/dev/media*` e `/dev/v4l-subdev*` devono avere permessi `0660 system camera`.
- **Dove**: immagine.
- **Causa**: `/odm/etc/ueventd.rc` è un file solo e le regole delle fotocamere stanno già in `hal/webcam/ueventd.rc`.
- **Soluzione**: due righe in più in `hal/webcam/ueventd.rc`.
- **Stato**: risolto
- **Date**: non indicata
- **Riferimenti**: hal/libcamera/LEGGIMI.md sezione "Che cosa c'e'"; hal/webcam/LEGGIMI.md
- **Fonti**: leggimi
- **Vedi anche**: FOT-37

### AVV-16 · Messaggi a schermo e registro del kernel troncato all'avvio
- **Sintomo**: all'avvio a schermo passa tutto (nessun `quiet`/`loglevel`) e il primo stadio della live scriveva ogni riga due volte (stderr e `/dev/kmsg`); il buffer del kernel era da 128 KiB: la scatola nera perdeva i primi 20-80 s (nel dmesg di `tablet-36` in QEMU la prima riga è a 10,3 s).
- **Dove**: tutti i tablet, immagine live; prove QEMU che leggono la seriale.
- **Causa**: riga di comando senza `quiet`/`loglevel`/`log_buf_len`; `logm()` dello stadio zero scriveva su due canali.
- **Soluzione**: R-A9 P3. `avvio/crea-immagine.sh` passa sempre `quiet loglevel=3 log_buf_len=16M`; `--console-seriale` (immagine-da-prodotti, crea-immagine-live) aggiunge `console=ttyS0 loglevel=7` in coda (l'ultimo `loglevel` vince), `avvio/prova-isolata.sh` ha `loglevel=7` e `--timeout 3`. Lo stadio zero (`live/stadio-zero/chuwi-live-init.c`) scrive tutto solo in `/dev/kmsg`; a schermo (stderr) solo `avanza()`: chiavetta trovata, velocità e stima, modalità con il motivo, copia in corso e finita con il tempo, avvio di Android, più gli errori fatali. La riga `modalita' scelta = ...` resta nel registro (la legge `prova-live.sh`).
- **Stato**: risolto in QEMU (dmesg da 0,0 s, 3223 righe; `prova-live`, `prova-live-schermo`, `prova-diagnostica`, `prova-isolata` SI). Resta da vedere sui tablet.
- **Regola per altri dispositivi**: con `quiet` le prove che leggono la seriale devono aggiungere `loglevel=7`; il buffer del kernel va dimensionato (`log_buf_len`) se i registri devono coprire l'intero avvio.
- **Nota (R-I, 2026-12-11)**: con il menu visibile a 5 s (LIV-25 superato) l'avvio dalla chiavetta dura 5 s in più; i tempi di avvio vanno rimisurati sul tablet.
- **Date**: 2026-12-09
- **Riferimenti**: PIANO.md "Avvio più rapido e pulito" (P3); AVV-04; LIV-01
- **Fonti**: git, prove QEMU

### AVV-17 · Coldboot lento: ISH in timeout e coda di ueventd; `parallel_ueventd_main_loop` rompe `/dev/dri` in QEMU
- **Sintomo**: sull'Hi10 X1 `sys.boot_completed` a 56,7 s, coldboot 11 s di cui 7,8 s di `intel_ish_ipc` in timeout ("ISH: hw start failed") e init fermo ad aspettare `/dev/dri` dietro la coda di ueventd. Con `parallel_ueventd_main_loop` acceso, in QEMU (bochs) `/dev/dri` restava vuota (45 s dopo l'avvio), `vendor.graphics.allocator` (minigbm) usciva con status 1 in ciclo ("Failed to initialize Minigbm AIDL allocator"), surfaceflinger e system_server non partivano e `sys.boot_completed` non arrivava.
- **Dove**: Hi10 X1 (ISH); QEMU con bochs (ciclo parallelo).
- **Causa**: ISH: il modulo si caricava per modalias nel coldboot e il probe bloccava ueventd. Ciclo parallelo: la causa del meccanismo non è stata analizzata a fondo (il nodo `card0` non veniva creato dopo il caricamento del modulo); tolto il ciclo, l'avvio torna normale.
- **Soluzione**: R-A9 P4: `intel-ish-ipc.ko` in `device/moduli/blocklist.txt` e, a `on init`, `exec_background` del modprobe di `intel_ish_ipc` (`device/moduli/init.moduli.rc`, dominio `vendor_modprobe`): il driver resta disponibile ai PC con sensori sull'ISH; `prova-softdep.sh` controlla (punto 7) blocklist e caricamento in background da init. R-A9 P6: in `device/moduli/ueventd.rc` resta solo `parallel_restorecon enabled`; `parallel_ueventd_main_loop` è stato TOLTO (decisione già presa: via se le prove QEMU cadono).
- **ISH e sensori (decisione 2026-12-09 dopo la rete anti-regressione)**: caricato a sys.boot_completed, l'ISH sarebbe comparso dopo l'unica ricerca dei dispositivi IIO dell'HAL sensori (`hal/sensori/src/logica/Sensori.cpp:122`, classe hal), quindi sui PC con accelerometro o touch HID dietro l'ISH la rotazione non avrebbe funzionato. Perciò il `modprobe` è spostato a `on init` (subito dopo il coldboot, prima della classe hal), sempre `exec_background`: resta fuori dalla coda di ueventd e non blocca l'avvio; dove l'ISH funziona i dispositivi compaiono prima dell'HAL. Limite residuo: corsa teorica se l'ISH è lento (il probe finisce dopo la ricerca dell'HAL). Non si riavvia `vendor.sensors-chuwi` dopo il modprobe: la morte dell'HAL sensori può far cadere system_server.
- **Stato**: risolto in QEMU (avvio a 17,5 s di uptime del kernel contro 26,8 s di `tablet-36`; softdep SI). Da misurare sull'X1 con la scatola nera; da verificare su un PC con sensori dietro l'ISH (corsa teorica se l'ISH è lento).
- **Regola per altri dispositivi**: non accendere `parallel_ueventd_main_loop` senza provare che i nodi `/dev/dri` compaiano su ogni GPU (QEMU bochs lo ha mostrato); i moduli lenti o con timeout vanno fuori dal coldboot (blocklist più caricamento esplicito dopo l'avvio).
- **Date**: 2026-12-09
- **Riferimenti**: AVV-01; SEN-01; SEL-38; PIANO.md (P4, P6)
- **Fonti**: git, prove QEMU

### AVV-18 · Primo avvio: Firefox, VLC e WebView verificati da ART a ogni avvio (dexpreopt disabilitato)
- **Sintomo**: in `logcat` (QEMU, build di sviluppo) `UpdatePackagesIfNeeded` dura 1752 ms sul thread principale di system_server (da `boot_progress_pms_ready` a poco prima di `ams_ready`), con il Watchdog in pausa "dexopt". Firefox (1052 ms di dex2oat, vdex 28,9 MB) e VLC (1223 ms, 41,3 MB) sono le due compilazioni più lunghe; WebView 161 ms. La live riparte sempre con i dati in RAM, quindi ogni avvio è un "primo avvio" e il lavoro si ripete ogni volta.
- **Dove**: `app/browser/prepara-browser.sh` e `app/vlc/scarica-vlc.sh` (generano `prebuilt/Android.bp` con `dex_preopt: { enabled: false }`).
- **Causa**: il dexpreopt era spento a mano per Firefox e WebView (APK presigned/preprocessed) e per VLC ("40 MB di dex, rallenta la build"). Le app di `/product` e `/system_ext` nostre (LatinIME, Settings, SystemUI, Launcher, Diagnostica...) sono già precompilate; restano fuori solo questi tre APK e gli APK dentro gli APEX (PermissionController, MediaProvider, Bluetooth, ExtServices...: li compila ART a ogni avvio, non si toccano da qui).
- **Soluzione**: R-A10 punto 3: tolti i blocchi `dex_preopt` disabilitati dai generatori, dexpreopt acceso per `Firefox`, `ChuwiWebView` e `VLC` (`app/browser/frammento-prodotto.mk`, `app/vlc/frammento-prodotto.mk`). Correzione del 2026-12-11 (rete anti-regressione, APP-32): `PRODUCT_DEX_PREOPT_MODULE_CONFIGS` con `--compiler-filter=verify`, che si era messa all'inizio, in questo albero non arriva a dex2oat per un `android_app_import` (`product_config.mk` la scrive e nessuno la legge; Soong ha `PreoptFlags` nil per il modulo, `java/dexpreopt.go:431`, e `dex_preopt` ha solo `enabled`, `app_image`, `profile*`): variabile tolta. Il filtro effettivo e' quello predefinito di Soong, "quicken" (`dexpreopt/dexpreopt.go`), che ART tratta come alias obsoleto di "verify": negli odex di Firefox, VLC e ChuwiWebView si legge `compiler-filter = verify` (`oatdump --header-only`), `compilation-reason = prebuilt`. Stesso filtro che ART applica da solo al primo avvio, quindi nessun cambiamento di comportamento a runtime, solo il lavoro spostato in compilazione (odex/vdex accanto all'APK, firma intatta; product.img +23 MB). Perché il controllo `enforce_uses_libraries` accetti gli APK, i moduli dichiarano `optional_uses_libs` come il loro manifest (Firefox: `android.car`, `androidx.window.extensions`, `androidx.window.sidecar`; WebView: `android.test.base`, `androidx.window.extensions`, `android.ext.adservices`; VLC: `androidx.window.extensions`, `androidx.window.sidecar`).
- **Stato**: risolto in QEMU: `UpdatePackagesIfNeeded` da 1752 a 1144 ms, Firefox e VLC "SKIPPED" nel registro di ART. Cinque avvii alternati prima/dopo in QEMU (4 vCPU): `sys.boot_completed` a 7,69-8,41 s (media 7,99) prima, 7,71-7,99 s (media 7,82) dopo, cioe' ~0,2 s e dentro il rumore. Guadagno sul tempo totale piccolo in QEMU (gli altri lavori di system_server, che prima giravano in parallelo mentre il thread principale compilava, restano da fare); atteso maggiore sul tablet, con CPU più lente. Da misurare con la scatola nera.
- **Regola per altri dispositivi**: un APK precompilato di terzi (Firefox, VLC) va in immagine con odex/vdex anche solo a filtro `verify`: l'APK non si tocca e la firma resta valida; il controllo `uses-library` va accontentato con `optional_uses_libs` presi dal manifest (`aapt2 dump xmltree`). Le prove di avvio vanno ripetute: il rumore fra avvii uguali in QEMU è di ±0,3 s e più se il server ha altre VM accese.
- **Date**: 2026-12-10
- **Riferimenti**: AVV-17; APP-33; PIANO.md (R-A10, punto 3)
- **Fonti**: logcat e `boot_progress_*` di QEMU, build

### AVV-19 · Nome neutro "AOSP Live": cosa dell'immagine mostra ancora "chuwi"
- **Sintomo**: menu di avvio, console, Impostazioni → Informazioni e nome del file consegnato mostravano CHUWI-ANDROID / ChuwiAndroid / chuwi-live.
- **Dove**: `avvio/crea-immagine.sh` e `avvio/menu/genera-menu.sh` (titolo), `live/stadio-zero/chuwi-live-init.c` (prefisso delle righe), `device/chuwiandroid_x86_64.mk` (marca, modello, produttore), `script/prepara-tablet.sh` (file di consegna), `USO.md`; elenco completo in `analisi/nome-neutro.md`.
- **Causa**: decisione dell'utente del 2026-12-11: prodotto neutro, nome visibile "AOSP Live".
- **Soluzione**: R-I1: cambiato solo ciò che si vede (titolo menu `AOSP Live`, prefisso `aosp-live:` a schermo e in kmsg con prove e script di lettura adeguati, `PRODUCT_BRAND/MANUFACTURER := AOSP`, `PRODUCT_MODEL := AOSP Live`, file `aosp-live-1.0.img`). Restano i nomi interni (cartelle, pacchetti, `PRODUCT_NAME/DEVICE`, `ro.vendor.chuwi.*`, `chuwi.live=`, nomi GPT).
- **Stato**: risolto; il kernel (`uname -r`) è poi passato da `7.3.0-chuwi-android` a `7.3.0-aosp-live` (`CONFIG_LOCALVERSION`; nulla dipende dalla stringa: moduli piatti in `/vendor/lib/modules`, `KERNEL_RILASCIO` solo in `versioni`); la prima riga del primo stadio dice ora `stadio zero avviato (<modalita'>)`, senza il nome del parametro (integrazione R-I). `check-capitolo-1.sh` (1.1) cercava ancora l'impronta `ChuwiAndroid/chuwiandroid_x86_64`: ora cerca `AOSP/chuwiandroid_x86_64`. Prove: LIVE, LIVE SCHERMO, SOFTDEP, BLUETOOTH, DIAGNOSTICA, MENU, SCATOLA NERA, COLLAUDO A SECCO tutte SI
- **Regola per altri dispositivi**: il nome mostrato all'utente va tenuto separato dai nomi interni; chi cerca righe di registro per prefisso (prove, scatola nera) deve avere un solo punto da cambiare.
- **Date**: 2026-12-11
- **Riferimenti**: AVV-16; PIANO.md (R-I1)
- **Fonti**: grep del codice, prove

## Kernel e moduli

### KER-01 · Kernel 7.3 fuori dalle combinazioni provate da Google (serie 6.18)
- **Sintomo**: Android 17 è provato da Google fino alla serie 6.18 (`android17-6.18`); il nostro 7.3 è fuori; non risultano prove pubbliche di Android 16/17 su un kernel ufficiale 6.18-7.x. Nei sorgenti non c'è alcun controllo che blocchi una versione più nuova (al più un avviso nei log). Nei registri del gate 1.2 comparivano errori propri del 7.3 (vedi scheda sulle patch di compatibilità).
- **Dove**: kernel mainline 7.3, AOSP 17.
- **Causa**: scelta di usare il mainline.
- **Soluzione**: accorgimenti elencati nelle schede di questa area (ashmem, cgroup, binder, moduli, patch di compatibilità). Ripiego se non passa: kernel serie 6.18 (decisione da prendere con l'utente).
- **Stato**: aperto (rischio noto; la fonte piano al 2026-11-28 riporta gli errori propri del 7.3 portati a zero in QEMU, ma il rischio generale resta)
- **Date**: 2026-11-27
- **Riferimenti**: `FATTIBILITA.md` "Ricontrolli" (Kernel) e risposta g; PIANO.md Registro dei gate (1.2)
- **Fonti**: documenti, piano

### KER-02 · Alias dei moduli con trattini: possibile "not in dependency file"
- **Sintomo**: se depmod scrivesse nomi con trattino, `ModuleExists` fallirebbe ("not in dependency file", `libmodprobe.cpp:73-75`); il bersaglio dell'alias non è canonicalizzato (`libmodprobe.cpp:128`).
- **Dove**: AOSP `libmodprobe`
- **Causa**: dipende dall'output di depmod (kmod 7.3); `-` diventa `_` solo in `utils.cpp:44-45`. Un thread android-x86 cita trattini/underscore con kernel 5.4.
- **Soluzione**: nessuna ancora; da provare in QEMU (la fonte documenti lo tiene fra le verifiche della fase 1.3).
- **Stato**: aperto
- **Date**: 2026-11-27
- **Riferimenti**: a-moduli.md Verifica 4, sezione 2; `FATTIBILITA.md` risposta a
- **Fonti**: analisi, documenti

### KER-03 · `cgroup.kill` negato (4 volte) con il kernel 7.3
- **Sintomo**: `cgroup.kill` "Permission denied" 4 volte nel confronto fra i registri del gate 1.2.
- **Dove**: QEMU, immagine nostra, kernel nostro 7.3
- **Causa**: non spiegato (voce e2)
- **Soluzione**: nessuna
- **Stato**: aperto
- **Date**: 2026-11-28
- **Riferimenti**: PIANO.md Registro dei gate (1.2); storia-piano.md "Versioni complete delle voci accorciate in PIANO.md" (punto "Sistema")
- **Fonti**: piano, storia

### KER-04 · `/dev/ashmem` assente nel kernel mainline (rimosso in Linux 5.18)
- **Sintomo**: senza ashmem `ashmem_create_region` ritorna -1; falliscono SharedMemory, CursorWindow, Parcel blob; le app non scambiano memoria. È l'unico pezzo che blocca davvero Android 17 su kernel mainline 7.3.
- **Dove**: kernel mainline 7.3 (config Debian); sorgenti `libcutils/ashmem-dev.cpp`
- **Causa**: ashmem tolto dal mainline in 5.18 (`drivers/staging/android` assente in v7.3); Android 17 lo usa ancora per default. I kernel Google `android17-6.18` lo hanno ancora (riscritto in Rust).
- **Soluzione**: ripiego memfd: nel `init.rc` del dispositivo, in `on early-init`, `setprop sys.use_memfd true` (letta una sola volta per processo: prima di zygote) e `policycap memfd_class;` nella policy vendor (presente in 7.3, assente in 6.17). Ripiego se invivibile: kernel Android `android17-6.18` dai prebuilt AOSP.
- **Stato**: aggirato (soluzione decisa; rischio medio: app con targetSdk<37 vedono memfd che si comporta quasi ma non del tutto come ashmem, pin/unpin ignorati; da provare avviando davvero, verifica dal vero nella fase 1.2; la fonte documenti la dà come "risolto, soluzione decisa")
- **Regola per altri dispositivi**: su ogni kernel mainline serve `sys.use_memfd=true` e `policycap memfd_class`.
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (tabella, punto di rottura 3, Rischi); e-grafica.md (Rischi); `FATTIBILITA.md` risposta g
- **Fonti**: analisi, documenti

### KER-05 · cgroup v1 (cpuset, memcg) spenti di default nel kernel mainline
- **Sintomo**: `init` logga "Failed to setup cgroups" e priorità/gruppi dei processi non vengono applicati.
- **Dove**: kernel mainline (spento dal 6.12), kernel 7.3
- **Causa**: `CPUSETS_V1` e `MEMCG_V1` esistono come opzioni separate con default spento; Android 17 vuole `cpuset` v1 con `noprefix,cpuset_v2_mode`, `cpu`, `blkio` (`cgroups.json`, `init.cpp:659-666`).
- **Soluzione**: `CONFIG_CPUSETS_V1=y` (più `CGROUP_SCHED`, `FAIR_GROUP_SCHED`, `BLK_CGROUP`, `CGROUP_FREEZER`, `MEMCG`); non usare il parametro `cgroup_no_v1=`. Vedi anche la scheda sulle patch di compatibilità (spostamento dei thread nei gruppi).
- **Stato**: aggirato (soluzione decisa; da provare all'avvio reale)
- **Regola per altri dispositivi**: con kernel mainline recente accendere `CPUSETS_V1`.
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (tabella, punto di rottura 5, elenco opzioni); `FATTIBILITA.md` risposta g
- **Fonti**: analisi, documenti

### KER-06 · Moduli e firmware compressi non caricabili da Android (.ko.zst/.xz)
- **Sintomo**: i moduli compressi Debian non sono caricabili da `init`/ueventd/libmodprobe; Android non li carica come fa Debian.
- **Dove**: kernel 7.3 con configurazione derivata da Debian (`config-7.3-custom`); `libmodprobe/utils.cpp:68` (`finit_module(...,0)`)
- **Causa**: libmodprobe non gestisce moduli compressi (nessuna decompressione in libmodprobe/ueventd).
- **Soluzione**: `CONFIG_MODULE_COMPRESS_NONE=y` (moduli non compressi) o tutto built-in; moduli non compressi in `/vendor/lib/modules` con gli indici di `depmod`; firmware non compresso in `/vendor/firmware` (vedi scheda sul firmware).
- **Stato**: aggirato (soluzione decisa)
- **Regola per altri dispositivi**: moduli e firmware devono essere non compressi.
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (tabella, punto 8); a-moduli.md sezione 1; `FATTIBILITA.md` risposte a e g
- **Fonti**: analisi, documenti

### KER-07 · Binder: `ANDROID_BINDER_DEVICES` vuoto rende `/dev/binder` inapribile; Rust binder con audio rotto
- **Sintomo**: con valore (elenco dispositivi) vuoto binderfs contiene solo `binder-control` e `/dev/binder` non si apre (redroid-doc #44, kernel zen); nessun servizio parte senza binder. Segnalazione (non confermata): con Rust binder (Arch 6.18.1) Waydroid ha avuto audio rotto, tornando al C ha funzionato.
- **Dove**: kernel mainline 7.3
- **Causa**: configurazione del driver binder; il mainline 7.3 ha sia il driver C sia il driver Rust (mutuamente esclusivi).
- **Soluzione**: Binder C (non Rust) built-in, `ANDROID_BINDER_IPC=y`, `ANDROID_BINDERFS=y`, `ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"`, `ANDROID_BINDER_IPC_RUST` spento.
- **Stato**: aggirato (soluzione decisa)
- **Regola per altri dispositivi**: elencare esplicitamente i devices di binderfs; usare il driver C.
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (verdetto, punto di rottura 4, esperienze in rete); `FATTIBILITA.md` risposta g
- **Fonti**: analisi, documenti

### KER-08 · eBPF: `netbpfload` può bloccare tutto l'avvio (`bpf.progs_loaded`)
- **Sintomo**: se un oggetto `netd`/`offload` non si carica, `wait_for_prop bpf.progs_loaded` si blocca e non c'è rete; `netbpfload` esce con errore 23 se non riesce a scrivere `unprivileged_bpf_disabled=0` (kernel >= 5.13) e con 24/25 se `bpf_jit_enable`/`bpf_jit_kallsyms` non sono scrivibili.
- **Dove**: kernel mainline 7.3 (`NetBpfLoad.cpp`)
- **Causa**: requisiti del loader BPF di Android (`BPF_UNPRIV_DEFAULT_OFF` valore 2 scrivibile, `BPF_JIT`, `HAVE_EBPF_JIT`); probabile ok con 7.3 (nessun limite superiore).
- **Soluzione**: opzioni BPF accese (vedi g-kernel.md, "Da accendere"); `unprivileged_bpf_disabled` non deve essere "1"; BTF attivo (vedi scheda sulle patch di compatibilità).
- **Stato**: aggirato. Aggiornamento di stato: l'analisi (2026-11-27) lo dava aperto (rischio medio, "solo l'avvio reale lo dirà"); il registro del gate 1.2 (piano, 2026-11-28) riporta in QEMU "programmi BPF non caricati: 0". Non verificato esplicitamente sul tablet.
- **Date**: 2026-11-27 (analisi); 2026-11-28 (gate 1.2)
- **Riferimenti**: g-kernel.md (tabella, punto di rottura 6, Rischi, Che si potrà provare); PIANO.md Registro dei gate (1.2)
- **Fonti**: analisi, piano

### KER-09 · Controlli VINTF sul kernel e nome della release (`7.3.0-...` con tre numeri)
- **Sintomo**: ostacolo di compilazione/aggiornamento: alcuni componenti (libvintf) leggono male una versione del kernel che non abbia tre numeri (`X.Y.Z`); il confronto VINTF dei requisiti kernel gira solo in OTA/VTS, non all'avvio (dedotto). Il controllo `checkvintf --check-compat` è sempre attivo e blocca la build, ma per il manifest del dispositivo controlla solo sepolicy e (su host) kernel, non la presenza degli HAL.
- **Dove**: build AOSP con kernel mainline; `system/libvintf`, `build/make/core/product_config.mk:523-528`, `Makefile:5572,5711`
- **Causa**: parsing della versione nei componenti Android; `PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS` diventa `true` da solo se `PRODUCT_SHIPPING_API_LEVEL >= 29` e la variabile è vuota.
- **Soluzione**: nome release `7.3.0-...` (due punti, tre numeri); il suffisso `-mainline` salta il confronto dei requisiti kernel; `PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false` (come GloDroid) o non definire `PRODUCT_SHIPPING_API_LEVEL`. Non verificato in build.
- **Stato**: aggirato (soluzione decisa)
- **Regola per altri dispositivi**: la stringa di versione del kernel deve avere tre numeri.
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (verdetto 6, punto di rottura 2); b-hal.md verifica 6 e 7; `FATTIBILITA.md` risposta g
- **Fonti**: analisi, documenti

### KER-10 · Ordine LSM del kernel Debian: `init` non carica la policy SELinux
- **Sintomo**: se l'ordine LSM del kernel Debian ha apparmor al posto di selinux, `init` non carica la policy (`selinux.cpp:650` fatale).
- **Dove**: kernel mainline con config Debian
- **Causa**: configurazione LSM di default Debian.
- **Soluzione**: `CONFIG_LSM` con `selinux` da solo come principale e riga di comando `security=selinux`; al primo giro `androidboot.selinux=permissive`.
- **Stato**: aggirato (rischio medio, da provare)
- **Regola per altri dispositivi**: kernel di distro vanno riconfigurati: SELinux come LSM principale, senza apparmor.
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (verdetto 3, Rischi)
- **Fonti**: analisi

### KER-11 · La base 6.18 `android-base.config` è vuota nello snapshot AOSP
- **Sintomo**: `kernel/configs/c/android-6.18/android-base.config` è vuota (solo `minlts 6.18.0`): i requisiti ufficiali 6.18 non sono pubblicati.
- **Dove**: sorgenti AOSP (snapshot 26Q2 del 20 mar 2026)
- **Causa**: file non popolato nello snapshot.
- **Soluzione**: usato come riferimento il file del 6.12.
- **Stato**: aggirato
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (Rischi basso)
- **Fonti**: analisi

### KER-12 · ueventd carica i moduli per modalias solo da `/odm/lib/modules` e `/vendor/lib/modules`; caricamento automatico spento di default (`modalias_handling` opt-in)
- **Sintomo**: il caricamento dei moduli in base all'hardware trovato è spento in partenza (default `enable_modalias_handling = false`, commit "ueventd: require opt-in for modalias handling"); anche acceso, non vede il ramdisk (`/lib/modules`) né `system_dlkm`: i moduli vitali (disco, filesystem) devono restare built-in o nel ramdisk con `modules.load`. Un modulo vendor che dipende da uno del ramdisk ha bisogno che depmod le conosca (ueventd ignora le dipendenze assenti dal suo `modules.dep`). La voce `modalias_handling` non è nel README di init; esempi solo in `device/linaro/hikey` e `device/amlogic/yukawa`; il flag `enable_threadpool_coldboot` può cambiare tra release.
- **Dove**: Android 17, kernel 7.3 (immagine con kernel mainline non GKI); AOSP `system/core/init/ueventd.cpp:216-218`, `ueventd_parser.h/.cpp`
- **Causa**: `ModaliasHandler({"/odm/lib/modules", "/vendor/lib/modules"})`, senza `uname -r`; il parametro Soong `Kernel_version` crea un sottopercorso che ueventd non guarda; impostazione predefinita di ueventd e scelta di AOSP (opt-in).
- **Soluzione**: tutti i moduli non vitali in `BOARD_VENDOR_KERNEL_MODULES` (senza `vendor_dlkm`, `BOARD_VENDOR_KERNEL_MODULES_LOAD := false`, altrimenti elenco fisso inutile), `modalias_handling enabled` in un nostro `/vendor/etc/ueventd.rc` (via `prebuilt_etc`, `vendor: true`); kernel con `=y` per ciò che serve a montare le partizioni (più file system, rete e cifratura); non impostare `Kernel_version`; fissare la versione AOSP. Ripiego: `modules.load` completo generato dal build, tutto caricato all'avvio. Il valore di default del flag `RELEASE_UEVENTD_COLDBOOT_THREADPOOL` non è determinabile (probabile sottoprocessi, dedotto).
- **Stato**: aggirato (verificato sui sorgenti; strada provata solo da yukawa/hikey, non da Cuttlefish/goldfish; da provare dal vero: tempi di avvio e nomi di modulo con trattino, fase 1.3). `modalias_handling` resta un limite noto (non documentato, dipende da flag di rilascio).
- **Regola per altri dispositivi**: i moduli caricati per modalias vanno in `/vendor/lib/modules`; vale per ogni dispositivo con la stessa immagine generica.
- **Date**: 2026-11-27
- **Riferimenti**: a-moduli.md (Risposta breve, sezioni 1-2, 4, Rischi, Verifica 1, 2, 6, 8, 12); `FATTIBILITA.md` risposta a
- **Fonti**: analisi, documenti

### KER-13 · Il `ueventd.rc` di yukawa è nel percorso vecchio e non avrebbe effetto in Android 17
- **Sintomo**: yukawa copia `ueventd.rc` in `/vendor/ueventd.rc` (`device/amlogic/yukawa/device.mk:120`) ma il ueventd di Android 17 importa solo `/vendor/etc/ueventd.rc`.
- **Dove**: esempio di terzi in AOSP (non nostro)
- **Causa**: percorso obsoleto nell'esempio.
- **Soluzione**: usare `prebuilt_etc` con `vendor: true` come Cuttlefish (`/vendor/etc/ueventd.rc`).
- **Stato**: aggirato
- **Regola per altri dispositivi**: non copiare il percorso `/vendor/ueventd.rc` degli esempi vecchi.
- **Date**: 2026-11-27
- **Riferimenti**: a-moduli.md Verifica 11
- **Fonti**: analisi

### KER-14 · Firmware: ueventd e libmodprobe non decomprimono; il fallback via ueventd richiede `FW_LOADER_USER_HELPER`
- **Sintomo**: `linux-firmware` compresso non utilizzabile; il ripiego via ueventd riprova ogni 100 ms finché `/dev/.booting` esiste; la dimensione di linux-firmware è grande; `firmware_class.path` è letto una sola volta all'avvio.
- **Dove**: AOSP `system/core/init/firmware_handler.cpp`
- **Causa**: ueventd non decomprime nulla; il fallback lato kernel richiede `CONFIG_FW_LOADER_USER_HELPER`.
- **Soluzione**: firmware non compresso in `/vendor/firmware` e `firmware_class.path=/vendor/firmware` sulla riga di comando del kernel (più robusto del ripiego ueventd); valutare selezione per famiglie.
- **Stato**: aggirato
- **Regola per altri dispositivi**: firmware non compresso e `firmware_class.path` in cmdline.
- **Date**: 2026-11-27
- **Riferimenti**: a-moduli.md sezione 3, Rischi; Verifica 10
- **Fonti**: analisi

### KER-15 · Kernel Debian 7.3 in uso senza configurazione recuperabile (nessun `/boot/config`, nessun `/proc/config.gz`)
- **Sintomo**: per costruire un kernel con binder uguale a quello in uso manca la configurazione di partenza.
- **Dove**: tablet Chuwi (Debian 7.3 del 19 ott 2026), server per la build.
- **Causa**: il kernel in uso non ha `/boot/config` né `/proc/config.gz` e la sua cartella di build non esiste più; la `config-7.3-custom` di CHUWI-KERNEL non è quella in uso (399 moduli in meno e 12 in più, ma già con il binder).
- **Soluzione**: `config-base-debian-6.12.117.config` (copia di `/media/CHUWI-KERNEL/config-debian`) portata al 7.3 con `make olddefconfig`: ricostruzione verificata dai moduli (la build produce tutti i 4130 moduli di `/lib/modules/7.3` e solo 13 in più: tabelle iptables legacy e `xt_TRACE`, volute; `confronto-moduli.txt`). Opzioni aggiunte per il binder in `aggiunte-android.config`; kernel `7.3.0-binder` che non tocca `/lib/modules/7.3`, `vmlinuz`, `initrd.img`, `startup.nsh`.
- **Stato**: aggirato (non si può provare che le opzioni non-modulo coincidano al 100%; il 7.3 in uso ha soltanto, a differenza del nuovo, niente BTF)
- **Date**: non indicata
- **Riferimenti**: banco/kernel-debian/LEGGIMI.md, sezione "Da dove viene la configurazione"
- **Fonti**: leggimi

### KER-16 · Funzioni dei soli kernel Android assenti nel mainline (incfs, fuse-bpf, dm-user, xt_quota2, statistiche per app, uclamp) e messaggi residui nei registri
- **Sintomo**: nessuna impedisce l'avvio, ognuna spegne una funzione secondaria: incfs (`isFsAvailable()` falso, installazione incrementale spenta); fuse-bpf (vold lo disattiva da solo; `FUSE_PASSTHROUGH` c'è); dm-user/snapuserd (aggiornamenti virtual A/B impossibili); `xt_quota2` (avvisi/limiti di dati falliscono, netd parte); `UID_SYS_STATS`/`CPU_FREQ_TIMES` (statistiche CPU per app vuote in BatteryStats, dedotto); `DM_DEFAULT_KEY` (solo cifratura metadata/FBE); `cpu.uclamp.latency_sensitive` (solo ACK); vendor hooks/FIPS140/CFI/KFENCE contano solo per VINTF/GKI. Nei registri del gate 1.2 restano messaggi per: xt_quota2, incfs, fuse-bpf, tracepoint di lmkd, avviso NetBpfLoad sui kernel non LTS, permessi SELinux non definiti nella policy; tre sono presenti anche col 6.12 (uprobestats, enter_default_mount_ns, project id).
- **Dove**: kernel mainline 7.3, QEMU (gate 1.2)
- **Causa**: sono pezzi presenti solo nei kernel Android (ACK), non nel mainline.
- **Soluzione**: nessuna, accettati; `ro.incremental.enable=false`; niente A/B virtuale né cifratura FBE nella live; per quota2 modulo fuori albero dal kernel Android o rinunciare; per le statistiche rinunciare (esiste il BPF `timeInState`).
- **Stato**: limite noto
- **Date**: 2026-11-27 (analisi, documenti); 2026-11-28 (gate 1.2)
- **Riferimenti**: g-kernel.md (tabella, Rischi basso); `FATTIBILITA.md` risposta g; `analisi/g-kernel.md`; PIANO.md Registro dei gate (1.2)
- **Fonti**: analisi, documenti, piano

### KER-17 · Android 17 avvisa che il kernel 7.3 non è LTS (nessun blocco)
- **Sintomo**: `NetBpfLoad.cpp:1613-1640` per Android V+ con kernel non-LTS genera solo `ALOGW "only supports LTS kernels"` e `ALOGE "Unsupported kernel version"`, senza `return`; 7.3 non è nell'elenco LTS (ultimo 6.18).
- **Dove**: kernel mainline 7.3
- **Causa**: controllo di versione di AOSP che è solo un avviso; nessun controllo "kernel troppo nuovo".
- **Soluzione**: nessuna necessaria; sul 7.3 si caricano le varianti BPF "da X in poi".
- **Stato**: limite noto (innocuo; l'avviso compare anche fra i messaggi residui del gate 1.2)
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (Punti di rottura 1)
- **Fonti**: analisi

### KER-18 · Moduli non legati a un dispositivo (filesystem, netfilter, crypto) non si caricano da soli
- **Sintomo**: rischio di funzioni mancanti (VPN, netfilter, filesystem esotici) se non built-in.
- **Dove**: AOSP `system/core/rootdir/init.rc:24-26`
- **Causa**: Android svuota `/proc/sys/kernel/modprobe` (niente `request_module()`).
- **Soluzione**: built-in oppure elencati in `modules.load`.
- **Stato**: limite noto
- **Date**: 2026-11-27
- **Riferimenti**: a-moduli.md sezione 4, Rischi
- **Fonti**: analisi

### KER-19 · `request_module` non coperti da `softdep` (mt76/Airoha, ipw2200, protocolli Bluetooth)
- **Sintomo**: alcuni moduli chiesti con `request_module` non hanno `softdep`.
- **Dove**: `mt76` (`airoha-npu`/`airoha-eth`: solo SoC Airoha), `ipw2200` (`libipw_crypt_*`: solo `wext`, che Android non usa), protocolli Bluetooth (`bt-proto-N`: rfcomm, bnep, hidp; lo stack Bluetooth di Android non li usa).
- **Causa**: scelta consapevole: non servono.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non indicata
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezione "Moduli che i driver chiedono con request_module (softdep)"
- **Fonti**: leggimi

### KER-20 · Hi10 Max: due dispositivi PCI senza driver (giudicati non necessari)
- **Sintomo**: nel rapporto della Diagnostica dell'amico tutti i componenti sono a posto salvo due dispositivi PCI senza driver.
- **Dove**: Chuwi Hi10 Max dell'amico (`amici-2`)
- **Causa**: non riportata; i due dispositivi sono giudicati non necessari.
- **Soluzione**: nessuna
- **Stato**: limite noto
- **Date**: 2026-12-07
- **Riferimenti**: `lavoro/rapporti-amici/hi10max-20261207-0759/`; PIANO.md: Punto di ripresa
- **Fonti**: piano

### KER-21 · `request_module` dei driver fallisce su Android (nessun modprobe): iwlwifi senza `wlan0`, brcmfmac incompleto
- **Sintomo**: i moduli che i driver chiedono con `request_module` non vengono caricati: `iwlwifi` senza modo operativo (iwlmvm/iwldvm/iwlmld) non crea `wlan0`; `brcmfmac` senza il modulo del fornitore del firmware; mac80211 senza `ccm`. Trovato per il Wi-Fi, poi per audio, exFAT, FAT charset. Caso Wi-Fi sul Chuwi Hi10 X1 (WIF-11, sessione 4, `tablet-7`): nessuna rete, `wlan0` non esiste, l'HAL risponde `Unknown iface name: wlan0` finché il framework spegne il Wi-Fi.
- **Dove**: kernel 7.3 di Android, tutti i dispositivi; immagine Android (tablet); Chuwi Hi10 X1, sessione 4 (`tablet-7`); in QEMU non emerso perché la scheda simulata è un modulo solo
- **Causa**: il kernel di Android non può lanciare modprobe (`CONFIG_STATIC_USERMODEHELPER_PATH` vuoto), quindi ogni `request_module` fallisce. Caso Intel: il driver è fatto di `iwlwifi` (base) e di un "modo operativo" (`iwlmvm`, o `iwlmld`/`iwldvm`) che crea `wlan0`; `iwlwifi` lo chiede con `request_module`. Su Debian, stesso tablet: `op_mode iwlmvm`, firmware `so-a0-hr-b0-89` (presente anche nella nostra immagine).
- **Soluzione**: `kernel/prepara-per-aosp.sh` scrive per ciascun caso una riga `softdep` nel `.modinfo` delle copie dei moduli (le righe senza `pre:`/`post:` diventano `pre:`), `depmod` la porta in `modules.softdep`, libmodprobe la legge e la applica quando ueventd carica il driver per alias: `iwlwifi` -> `post: iwlmvm iwldvm iwlmld` (con `CONFIG_IWLMLD=m`); `brcmfmac` -> `post: brcmfmac_wcc brcmfmac_cyw brcmfmac_bca`; `mac80211` -> `pre: ccm`. Lo script riscrive solo i moduli che cambiano. Prova: `script/prove/prova-softdep.sh <prodotti>` (`SOFTDEP: SI/NO`) in QEMU, con documentazione. `CONFIG_IWLMLD=m` per le schede Intel Wi-Fi 7 recenti. Prove `SOFTDEP`, `WIFI`, `CHECK CAPITOLO 1` a SI; sessione 5: Wi-Fi a posto. Rischio annotato: il `modprobe` di Android capisce solo parte della sintassi di `modules.softdep` (stampa già un avviso).
- **Stato**: risolto (per i casi elencati)
- **Regola per altri dispositivi**: ogni driver che usa `request_module` va coperto con un `softdep` dichiarato nel modulo (o il modulo reso fisso nel kernel); non c'è caricamento automatico a richiesta su Android. La riga `softdep` va dichiarata per nome di driver e non di dispositivo; una prova in QEMU con scheda simulata non vede questo difetto.
- **Date**: 2026-12-03 / 2026-12-04
- **Riferimenti**: 46e4d3b, 9ffeec4, d4e128e, f2245ca; `kernel/prepara-per-aosp.sh`; `prova-softdep.sh`; hal/wifi/LEGGIMI.md "Moduli che i driver chiedono con request_module (softdep)"; hal/audio/LEGGIMI.md; hal/usb/LEGGIMI.md; `chuwi-wifi.rc`, `CONFIG_IWLMLD`; storia-piano.md: "Dopo la quarta sessione sul Chuwi (2026-12-03, notte)", "Dove siamo (2026-12-03, notte tarda)"; PIANO.md 3.3-a; Registro dei gate (3-A, 3-B, 3-D, 2-J)
- **Fonti**: git, leggimi, storia, piano

### KER-22 · modprobe del guest: "softdep lines in modules.softdep must have at least 4 entries"
- **Sintomo**: `modprobe` scriveva `softdep lines in modules.softdep must have at least 4 entries`.
- **Dove**: guest Android (QEMU).
- **Causa**: righe softdep senza `pre:`/`post:` (cifs).
- **Soluzione**: `kernel/prepara-per-aosp.sh` le porta a `pre:`.
- **Stato**: risolto
- **Date**: non indicata
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Limiti noti"
- **Fonti**: leggimi

### KER-23 · Montaggio FAT fallito: "FAT-fs: IO charset ascii not found" (`nls_ascii` non caricabile)
- **Sintomo**: vold non riusciva a montare le chiavette FAT: `FAT-fs: IO charset ascii not found` (ENOENT, "failed to mount" nel registro di vold); ogni montaggio FAT falliva.
- **Dove**: QEMU (trovato dalla prova), immagine Android (tablet / QEMU)
- **Causa**: la base aveva il set di caratteri predefinito FAT su `ascii`, cioè il modulo `nls_ascii`, non caricabile su richiesta.
- **Soluzione**: set di caratteri predefinito di FAT = `utf8` in `kernel/android.config` sezione 22.
- **Stato**: risolto
- **Regola per altri dispositivi**: il set di caratteri predefinito di FAT non deve richiedere un modulo; i filesystem usati da vold vanno resi disponibili senza moduli caricabili al volo.
- **Date**: 2026-12-04
- **Riferimenti**: ac0e3e2, 074313c; hal/usb/LEGGIMI.md "Che cosa serve e dove sta"
- **Fonti**: git, leggimi

### KER-24 · exFAT non offerto da vold se compilato a modulo
- **Sintomo**: `vold` non offre exFAT (lo accetta solo se `exfat` compare in `/proc/filesystems`).
- **Dove**: kernel Android; immagine Android (tablet / QEMU)
- **Causa**: `vold` offre exFAT solo se `exfat` è in `/proc/filesystems` (`system/vold/fs/Exfat.cpp`); da modulo non compare finché non è caricato e su Android nessun `request_module` funziona.
- **Soluzione**: exFAT fisso nel kernel (`kernel/android.config`, sezione 22); `test_power` come modulo per la prova dell'alimentatore in QEMU.
- **Stato**: risolto
- **Regola per altri dispositivi**: i filesystem usati da vold (FAT, exFAT) vanno resi disponibili senza moduli caricabili al volo.
- **Date**: 2026-12-04
- **Riferimenti**: ac0e3e2, 074313c; hal/usb/LEGGIMI.md "Che cosa serve e dove sta"
- **Fonti**: git, leggimi

### KER-25 · Patch di compatibilità del kernel per Android (drm, cgroup v1/CAP_SYS_NICE, PSI) e altre attese di Android
- **Sintomo**: il kernel ufficiale manca di cose che Android si aspetta: (1) buffer semplici sui nodi di rendering: senza, minigbm non alloca nulla con la grafica senza driver proprio; (2) possibilità per chi ha il privilegio sulle priorità (CAP_SYS_NICE) di spostare i thread delle app nei gruppi di priorità: senza, Android non applica mai le priorità (nei registri: AddTidToCgroup negati); (3) avvisi di pressione sulla memoria (PSI) con finestra di 1 secondo: senza, Android non riceve gli avvisi di memoria scarsa (trigger PSI falliti); inoltre mousedev non voluto e `prng_seeder` da riavviare dopo il coldboot. Nei registri comparivano anche programmi BPF non caricati.
- **Dove**: kernel 7.3 nostro (`7.3.0-chuwi-android`), QEMU gate 1.2
- **Causa**: ciò che i kernel di Android permettono e il kernel ufficiale no (incompatibilità fra Android e il 7.3, analisi 0.6g); causa precisa di ogni errore non riportata in PIANO.md.
- **Soluzione**: `kernel/patch/drm/0001` (tre righe; alternativa: correggere minigbm, da rivalutare alla fase 1.5), `kernel/patch/cgroup/0001`, `kernel/patch/psi/0001`; BTF attivo; niente mousedev; riavvio di `prng_seeder` dopo il coldboot. Decisione dell'utente 2026-11-28: patch piccole e documentate, elenco riproposto a ogni chiusura di capitolo. Esito nel registro del gate 1.2: AddTidToCgroup negati 0, programmi BPF non caricati 0, trigger PSI falliti 0.
- **Stato**: risolto
- **Regola per altri dispositivi**: queste tre patch valgono per ogni kernel mainline usato con Android; il confronto dei registri con lo stesso sistema sul kernel 6.12 di AOSP separa gli errori propri del 7.3 da quelli noti.
- **Date**: 2026-11-28
- **Riferimenti**: 64d88ba, 859f4e0; `kernel/patch/` (drm, cgroup, psi); `FATTIBILITA.md` "Cosa va costruito" (Kernel); `analisi/g-kernel.md`; `lavoro/1-D/base-6.12/`, `lavoro/1-D/g12-finale/`; `log/gate-1.2b-logcat.txt`; PIANO.md Registro dei gate (1-D, 1.2)
- **Fonti**: documenti, git, piano

### KER-26 · hwrng AMD non fisso nel kernel
- **Sintomo**: non detto
- **Dove**: kernel 7.3 su hardware AMD
- **Causa**: non trovata
- **Soluzione**: `CRYPTO_DEV_CCP_DD=y` (hwrng AMD fisso); annotato ciò che resta scoperto.
- **Stato**: risolto
- **Date**: 2026-11-28
- **Riferimenti**: 9e29305
- **Fonti**: git

### KER-27 · Firmware duplicati o in conflitto con quelli già installati da AOSP
- **Sintomo**: non detto (il commit riguarda l'esclusione dei file già di AOSP)
- **Dove**: immagine Android, firmware di Linux (`kernel/prepara-per-aosp.sh`)
- **Causa**: non trovata
- **Soluzione**: i firmware sono messi come `PRODUCT_COPY_FILES` (l'immagine contiene solo i file installati), niente Android.mk; esclusi i file già installati da AOSP (da `installs-*.mk`) e quelli di `external/linux-firmware` vengono dai suoi moduli; la prova a secco legge il file ninja di kati; l'elenco dei firmware già installati legge anche `installed_location` dai sorgenti (indipendente da una build precedente; provato con `OUT_DIR=out-zero` inesistente; vedi scheda sulla dipendenza di `prepara-per-aosp.sh` da una build precedente).
- **Stato**: risolto
- **Date**: 2026-11-28 / 2026-11-29
- **Riferimenti**: e9c0a66, cc34a69, 273b511, 9e5cb42, f928d9d; `prepara-per-aosp.sh`
- **Fonti**: git
- **Vedi anche**: CMP-26

### KER-28 · Kernel con PXP sulla grafica integrata Intel
- **Sintomo**: non detto
- **Dove**: banco di prova Intel
- **Causa**: non trovata
- **Soluzione**: kernel senza PXP; prova del banco Intel; scheda vera generica anche per la grafica integrata Intel (IGD).
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: 4ef7bd3, 7f13439
- **Fonti**: git
- **Vedi anche**: GRA-16

### KER-29 · vkms: ciclo infinito di modprobe
- **Sintomo**: ciclo infinito di modprobe nel ripasso di vkms
- **Dove**: QEMU (giro in enforcing del gate 1.5)
- **Causa**: non trovata (la fonte riporta solo il difetto corretto)
- **Soluzione**: corretto nel giro (kernel ricompilato con `CONFIG_DRM_VKMS=m`, vkms caricato da solo). Il primo kernel era senza vkms per via di una copia di `kernel/` sul server rimasta indietro (vedi scheda sulla deriva delle copie).
- **Stato**: risolto
- **Date**: 2026-11-29
- **Riferimenti**: PIANO.md Registro dei gate (1.5 Grafica, gate)
- **Fonti**: piano

### KER-30 · Driver `dw9714` (messa a fuoco) mancante nel kernel
- **Unita a**: FOT-29 (stesso problema; dettagli nella scheda principale)

### KER-31 · Patch del kernel per i sensori fotocamera non applicabili tali e quali al 7.3
- **Sintomo**: la serie `upstream/driver-v2-invio7` (7 patch per GC5035 e GC8034) ha richiesto un adattamento locale al 7.3
- **Dove**: server (kernel), binario 5-A
- **Causa**: non riportata (adattamento al 7.3)
- **Soluzione**: patch `0008` (adattamento locale, sei righe tolte); righe aggiunte e tolte di 0003 e 0006 verificate identiche agli originali; poi patch kernel 0009-0011 in più
- **Stato**: risolto
- **Date**: 2026-11-27
- **Riferimenti**: `kernel/patch/fotocamere/`, repository `../INTEL-CAMERA` (commit 03d4646); PIANO.md: Registro dei gate (Binario 5-A)
- **Fonti**: piano

### KER-32 · Errore d'analisi: la blocklist dei moduli vale anche per il caricamento per modalias
- **Sintomo**: il primo rapporto aveva scritto che la blocklist non valeva per ueventd.
- **Dove**: analisi 0.6a.
- **Causa**: errore nostro: `modprobe.h:40-42` ha `use_blocklist = true` di default e `ModuleExists` scarta i moduli in blocklist (`libmodprobe_ext.cpp:64-66`).
- **Soluzione**: corretto: `BOARD_VENDOR_KERNEL_MODULES_BLOCKLIST_FILE` vale anche per ueventd.
- **Stato**: risolto
- **Date**: 2026-11-27
- **Riferimenti**: a-moduli.md Verifica 5
- **Fonti**: analisi

## Immagine live e chiavetta

### LIV-01 · La scatola nera ha perso i registri della mattina (potatura dopo 3,5 milioni di righe ashmem)
- **Sintomo**: la potatura ha cancellato i registri della mattina dopo che il browser ha scritto ~390 MB di righe identiche in 1,5 h.
- **Dove**: Chuwi Hi10 Max dell'amico (`amici-2`), scatola nera
- **Causa**: la potatura per spazio cancella i registri più vecchi anche quando la mole è dovuta a righe ripetute.
- **Soluzione**: due correzioni in `chuwi-scatola-nera.sh` (2026-12-08). 1) Filtro delle ripetizioni su logcat e kmsg prima dei pezzi (`filtra_ripetizioni`, awk POSIX): righe con stessa etichetta e stesso testo (data, ora, pid, tid, priorità ignorati) passano al massimo 20 per finestra di 60 s; le altre si scartano e a fine finestra resta `chuwi-nera: scartate N righe uguali a: <etichetta>: <testo>`; mai filtrate le righe `ChuwiSegnalibro`, quelle senza il formato atteso e le `chuwi-nera:` del kmsg; tabella svuotata a ogni finestra (e oltre 20000 chiavi); un `fflush` per riga. 2) Potatura in due passi: l'avvio in corso non può superare metà tetto (200 MiB; oltre si tolgono i suoi pezzi più vecchi), poi gli avvii vecchi si tolgono solo se il totale supera il tetto: un avvio che scrive troppo non cancella più da solo i precedenti. Prove: `prova-scatola-nera.sh --solo C` (filtro, con ogni awk disponibile, anche l'awk di AOSP compilato a mano, e con bash e dash) e `--solo D` (potatura), senza VM.
- **Stato**: risolto, da confermare sul tablet
- **Date**: 2026-12-07; 2026-12-08 (correzione)
- **Riferimenti**: `app/scatola-nera/chuwi-scatola-nera.sh` (intestazione, `filtra_ripetizioni`, `potatura`), `app/scatola-nera/LEGGIMI.md`, `script/prove/prova-scatola-nera.sh` (parti C e D); storia-piano.md "2026-12-07, mezzogiorno - scatola nera dell'amico analizzata"
- **Fonti**: storia

### LIV-02 · La chiavetta cade sulla porta USB 3 "2-9" del server durante le scritture
- **Sintomo**: la chiavetta cade (si disconnette) durante la scrittura.
- **Dove**: server, porta USB 3 "2-9"
- **Causa**: la porta USB 3 "2-9" la fa cadere (causa tecnica non indicata).
- **Soluzione**: usare la porta USB 2 del server.
- **Stato**: aggirato
- **Regola per altri dispositivi**: usare porte USB 2 per le scritture della chiavetta sul server. Ricaduta del 2026-12-12: `amici-15` scritta sulla porta 2-9 dava sul tablet un riavvio continuo subito dopo il menu, come se l'immagine fosse guasta; il confronto delle impronte partizione per partizione fra chiavetta e immagine ha mostrato una scrittura interrotta. Riscritta su una porta USB 2, si avvia e installa. Prima di indagare un'immagine che "non parte", confrontare la chiavetta con l'immagine.
- **Date**: 2026-12-06
- **Riferimenti**: memoria "porta-usb-chiavetta"; storia-piano.md "2026-12-06, sera - dove siamo", "2026-12-06, pomeriggio - fotocamere nelle app"
- **Fonti**: storia

### LIV-03 · Dopo la scrittura della chiavetta il secondo controllo dell'impronta (sha256) non coincide
- **Sintomo**: se la chiavetta è più grande dell'immagine, lo script sposta dopo il controllo la tabella di partizioni di riserva in fondo (`sgdisk -e`), quindi un secondo controllo dell'sha256 non coincide.
- **Dove**: `script/scrivi-chiavetta.sh`.
- **Causa**: correzione GPT fatta dopo il controllo.
- **Soluzione**: è normale; per saltarla `--non-correggi-gpt`.
- **Stato**: aggirato
- **Date**: 2026-12-06
- **Riferimenti**: `USO.md`, sezione 3
- **Fonti**: documenti

### LIV-04 · I registri della chiavetta dell'amico non sono recuperabili a distanza
- **Unita a**: STR-47 (stesso problema; dettagli nella scheda principale)

### LIV-05 · Live: dati, app e impostazioni spariscono allo spegnimento
- **Sintomo**: i dati dell'utente stanno in RAM; app installate, file e impostazioni spariscono allo spegnimento.
- **Dove**: versione live, tutti i dispositivi.
- **Causa**: scelta progettuale della live (nessun dato permanente su disco).
- **Soluzione**: accettato: "niente persistenza sulla chiavetta" (decisione dell'utente, 2026-12-07); si risolverà con la versione installabile (fuori dal piano attuale: installer, dati permanenti, avvio dal disco, aggiornamenti).
- **Stato**: limite noto
- **Date**: 2026-11-25; 2026-12-07 (decisione)
- **Riferimenti**: `FATTIBILITA.md` "Limiti noti" e "Rimandato alla versione installata"; `USO.md` sezioni 1 e 7; PIANO.md Punto di ripresa
- **Fonti**: documenti, piano

### LIV-06 · Modo "in RAM": il sistema non parte se la memoria non basta; firmware da 3,1 GB
- **Sintomo**: "in RAM" richiede la dimensione del sistema più 2 GB di margine (circa 5 GB); se non basta il sistema non parte e lo dice. Con "dalla chiavetta" la chiavetta non si può togliere finché è acceso. Con 6 GB o più il sistema si copia tutto in memoria; con meno resta sulla chiavetta. I firmware pesano 3,1 GB installati e questo conta per il modo "in RAM" con 4 GB.
- **Dove**: dispositivi con poca RAM; immagine nostra (decisione 2.1 su erofs/lz4hc)
- **Causa**: sistema copiato interamente in memoria; dimensione dei firmware.
- **Soluzione**: la voce predefinita sceglie da sola (RAM se basta, altrimenti dalla chiavetta); alla 2.1 confermato erofs con i numeri: 2873 MiB compressi, 1037 MiB di memoria a riposo.
- **Stato**: limite noto
- **Regola per altri dispositivi**: servono circa 5 GB per il modo in RAM; sotto, usare "dalla chiavetta".
- **Date**: 2026-11-29; 2026-12-06
- **Riferimenti**: `USO.md`, sezioni 2 e 4; `SERVER.md`; storia-piano.md "Capitolo 2 aperto il 2026-11-29", "Che cosa c'è"
- **Fonti**: documenti, storia

### LIV-07 · Scrittura della chiavetta da Windows o macOS mai provata
- **Sintomo**: nulla provato da Windows o macOS; l'immagine è un disco intero con tabella GPT da scrivere così com'è, non da copiare come file.
- **Dove**: utenti non Linux.
- **Causa**: non applicabile (non provato).
- **Soluzione**: nessuna; da Linux `script/scrivi-chiavetta.sh` o `dd` (senza controlli: con un nome sbagliato si cancella un altro disco).
- **Stato**: limite noto
- **Date**: 2026-12-06
- **Riferimenti**: `USO.md`, sezione 3
- **Fonti**: documenti

### LIV-08 · NTFS, ext4 e F2FS esterni non montabili; microSD/MMC non coperti
- **Sintomo**: una chiavetta NTFS compare ma "non montabile" (si può solo formattare); ext4/F2FS esterni idem; il lettore microSD interno e lo slot SD (bus MMC) non sono coperti.
- **Dove**: Chuwi (nel quale l'eMMC di sistema sta sullo stesso bus MMC: una voce generica `mmc*` lo catturerebbe).
- **Causa**: NTFS non è offerto da vold (nessun supporto in AOSP); per MMC, rischio di catturare l'eMMC.
- **Soluzione**: nessuna; per MMC servirebbe una regola per dispositivo rimovibile (attributo `removable`).
- **Stato**: limite noto
- **Date**: non indicata
- **Riferimenti**: hal/usb/LEGGIMI.md, sezione "Limiti noti, da verificare sul tablet"
- **Fonti**: leggimi

### LIV-09 · Il disco di avvio (chiavetta USB della live) compare fra i dischi di vold
- **Sintomo**: la chiavetta da cui la live è avviata compare in `sm list-disks` (`disk:8,0`), senza volumi pubblici né montaggi in `/mnt/media_rw` (le sue partizioni non sono "Basic Data": ESP e Linux).
- **Dove**: QEMU (`live-seriale.img` da `usb-storage`); da controllare sul tablet che Impostazioni/file manager non mostrino nulla di strano.
- **Causa**: la voce `voldmanaged=usb:auto` cattura anche il disco di avvio.
- **Soluzione**: nessuna.
- **Stato**: limite noto (da verificare sul tablet)
- **Date**: non indicata
- **Riferimenti**: hal/usb/LEGGIMI.md, sezione "Limiti noti, da verificare sul tablet"
- **Fonti**: leggimi

### LIV-10 · Le app (tranne il file manager) non vedono le chiavette USB
- **Sintomo**: un volume pubblico non adottabile resta montato solo in `/mnt/media_rw/<uuid>`; le altre app non vedono `/storage/<uuid>`.
- **Dove**: tutti (come sui telefoni con una USB OTG).
- **Causa**: progetto di AOSP: `StorageManagerService` rende visibile il volume alle app in `/storage/<uuid>` solo se adottabile o primario.
- **Soluzione**: lo vede e usa il file manager (DocumentsUI) tramite ExternalStorageProvider.
- **Stato**: limite noto
- **Date**: non indicata
- **Riferimenti**: hal/usb/LEGGIMI.md, sezione "Come lo vede l'utente (progetto di AOSP, non nostro)"
- **Fonti**: leggimi

### LIV-11 · Controllo dentro Android del disco intatto completo solo con root
- **Sintomo**: il controllo dentro Android del disco intatto è completo solo con root (build userdebug).
- **Dove**: QEMU
- **Causa**: Android non user (build userdebug).
- **Soluzione**: nessuna
- **Stato**: limite noto
- **Date**: 2026-12-02
- **Riferimenti**: `script/prove/disco-intatto.sh`; PIANO.md Registro dei gate (2-F)
- **Fonti**: piano

### LIV-12 · `scrivi-chiavetta.sh` rifiutava ogni scrittura dal server (radice in RAM)
- **Sintomo**: lo script rifiutava ogni scrittura quando lanciato dal server.
- **Dove**: server, `script/scrivi-chiavetta.sh`.
- **Causa**: la radice in RAM del server (rootfs, tmpfs, ramfs: `/` non sta su nessun disco) non era accettata dai controlli dello script.
- **Soluzione**: lo script ora accetta quei tipi di radice (modifica di 4 righe della sessione principale, altri controlli invariati); `PROVA SCRIVI CHIAVETTA: SI`. Dal server va lanciato intero sotto sudo con `--si-sono-sicuro`.
- **Stato**: risolto
- **Date**: 2026-12-05
- **Riferimenti**: commit 84b46b5; `RELAZIONE-2026-12-05.md` "Cose cambiate fuori dal binario M10"; storia-piano.md "Correzione M10 in QEMU"; `script/scrivi-chiavetta.sh`
- **Fonti**: documenti, git, storia

### LIV-13 · `crea-immagine.sh` non accettava il trattino nei nomi di partizione (`chuwi-log`)
- **Sintomo**: nome di partizione `chuwi-log` non accettato.
- **Dove**: server, `avvio/crea-immagine.sh`
- **Causa**: il trattino non era ammesso nei nomi di partizione (causa non indicata oltre a questo).
- **Soluzione**: ammesso il trattino nei nomi di partizione (`chuwi-log` della diagnosi).
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: a3ef13a; storia-piano.md "Dove siamo (2026-12-03, notte)"
- **Fonti**: git, storia

### LIV-14 · Avvio live da chiavetta (fase 2-A): messa a punto dello stadio zero
- **Sintomo**: serie di correzioni dalla prima stesura (sintomo non detto)
- **Dove**: QEMU (UEFI) e live su chiavetta
- **Causa**: non trovata
- **Soluzione**: stadio zero compresso lz4 legacy; estrae solo init; il primo stadio di Android monta `system` (SAR) da nodi preparati dallo stadio zero; fstab della live montato in bind su `/vendor/etc` (niente frammento device); tmpfs senza `nodev`; erofs da tmpfs via loop; metadata via loop; dispositivi dm lineari per le partizioni; `live.rc` con symlink di userdata; sepolicy della live; `--selinux` per la diagnosi; la prova sveglia il guest.
- **Stato**: risolto
- **Date**: 2026-12-02
- **Riferimenti**: 1094230, 35353cf, 237fc02, 4708eff, 2cd6905, 8f3fc72, 57cec34, 449b1b9, 8a94f48, a9b5915, acbd008, fe52889, 91917fb, c39f5d4
- **Fonti**: git

### LIV-15 · Riserva dei registri (`chuwi-log`) troppo piccola per un logcat
- **Sintomo**: non detto
- **Dove**: live su chiavetta (partizione `chuwi-log`)
- **Causa**: un logcat di un avvio arriva a 60 MB.
- **Soluzione**: riserva dei registri a 512 MiB.
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: c38c4c1
- **Fonti**: git

### LIV-16 · Riserva dei registri cercata anche su dischi diversi da quello di avvio
- **Sintomo**: rischio di toccare altri dischi (prova con disco esca intatto)
- **Dove**: live su chiavetta, tablet/QEMU
- **Causa**: non trovata
- **Soluzione**: la riserva si cerca solo sul disco di avvio (`boot_part_uuid`); prova con disco esca intatto; prova del disco intatto (QEMU e controllo tablet).
- **Stato**: risolto
- **Regola per altri dispositivi**: la partizione di riserva si cerca solo sul disco di avvio, mai su altri dischi.
- **Date**: 2026-12-02
- **Riferimenti**: 4ff8519, aa3d23e
- **Fonti**: git
- **Vedi anche**: STR-46

### LIV-17 · Prove della live: diagnosi poco parlante, wake lock, scenario USB tardivo
- **Sintomo**: non detto (prove della diagnosi e della live senza informazioni sufficienti)
- **Dove**: QEMU, live su chiavetta
- **Causa**: non trovata
- **Soluzione**: diagnosi parlante, wake lock e scenario USB tardivo nella prova (2-I); prove della live con gli orari di init e `file_contexts` dei prodotti (2-J).
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: 3261142, ff16852
- **Fonti**: git

### LIV-18 · vold non vede nessun disco rimovibile senza `voldmanaged=usb:auto`
- **Sintomo**: `sm list-disks` vuoto anche con la chiavetta collegata.
- **Dove**: QEMU (provato), tutti.
- **Causa**: senza una voce `voldmanaged` in fstab `vold` non conosce nessun disco rimovibile.
- **Soluzione**: voce `/devices/*/usb*/*/block/sd*  auto  auto  defaults  voldmanaged=usb:auto` in `device/fstab.chuwiandroid` (fnmatch col percorso sysfs; vale per qualunque controller USB, con o senza hub, chiavette, dischi, UAS, lettori di schede USB; non per NVMe, SATA, eMMC/SD su bus MMC né per `sr*`).
- **Stato**: risolto
- **Date**: non indicata
- **Riferimenti**: hal/usb/LEGGIMI.md, sezione "Che cosa serve e dove sta"
- **Fonti**: leggimi

### LIV-19 · Spegnimento non pulito: init non può smontare la partizione dei registri (`chuwi_nera_file`)
- **Sintomo**: `avc denied { unmount } ... chuwi_nera_file`, `Cannot umount ... Permission denied` per 6 s, partizione dei registri (scatola nera) lasciata montata e sporca.
- **Dove**: live su chiavetta, scatola nera (componente di altri), spegnimento/riavvio.
- **Causa**: init non ha il permesso di smontare la partizione con etichetta `chuwi_nera_file`.
- **Soluzione**: init può smontare la partizione dei registri (modifica a app/scatola-nera/sepolicy, commit cdd2823, 2026-12-05); regola proposta in `DA-INTEGRARE.md`.
- **Stato**: risolto secondo git (cdd2823). Fonti discordi: la fonte leggimi (hal/sospensione, data non indicata) lo dà aperto, con regola proposta ma non applicata, e chiede di verificare sul tablet che nessun `Cannot umount` compaia a spegnimento/riavvio dal menu.
- **Date**: 2026-12-05
- **Riferimenti**: cdd2823; hal/sospensione/LEGGIMI.md sezioni "Che cosa mancava" (punto 4) e "Da provare sul tablet"; `DA-INTEGRARE.md`
- **Fonti**: git, leggimi

### LIV-20 · L'avvio normale non lascia registri (partizione `chuwi-log` vuota)
- **Sintomo**: con avvio normale la partizione `chuwi-log` è vuota: nessun registro per analizzare i difetti (settima sessione).
- **Dove**: Chuwi Hi10 X1, `tablet-10`
- **Causa**: non indicata nella fonte.
- **Soluzione**: `raccogli-wifi.sh` via adb in rete; poi binario S: scatola nera (kmsg, logcat, fotografie ogni 60 s su `chuwi-log`, riquadro Segnalibro), accesa nelle chiavette di sviluppo; `PROVA SCATOLA NERA: SI`.
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: `app/scatola-nera/`; storia-piano.md "Dove siamo (2026-12-04, sera)", "Dopo la decima sessione ... S"
- **Fonti**: storia

### LIV-21 · La partizione dei rapporti non si vede da Windows e l'etichetta FAT è troppo lunga
- **Sintomo**: la ESP non basta allo scopo perché Windows non la mostra; l'etichetta `CHUWI-RAPPORTI` ha 14 caratteri e FAT ne ammette 11.
- **Dove**: chiavetta, Windows dell'amico.
- **Causa**: Windows non mostra la ESP; limite di 11 caratteri dell'etichetta FAT.
- **Soluzione**: partizione FAT32 `chuwi-rapporti` (GPT tipo "dati Microsoft", `avvio/crea-immagine.sh`, 64 MiB) con etichetta di volume `RAPPORTI`.
- **Stato**: risolto (da vedere su un Windows vero la lettera assegnata, la lettura dello zip e come Windows tratta una chiavetta con più partizioni)
- **Date**: non indicata
- **Riferimenti**: app/diagnostica/LEGGIMI.md, sezioni "Dove finisce il rapporto" e "Limiti e da provare sul tablet vero"
- **Fonti**: leggimi

### LIV-22 · Nella live `/data` sta in RAM e parte vuota: il video di prova va copiato a ogni avvio
- **Sintomo**: il file di prova video non resterebbe in `/sdcard/Movies/`.
- **Dove**: immagine live.
- **Causa**: la `/data` della live sta in RAM e parte vuota ogni volta.
- **Soluzione**: `chuwi-prova-video.rc`: con `ro.debuggable=1`, a `sys.boot_completed=1`, un servizio `oneshot` nel dominio `shell` copia lo spezzone in `/sdcard/Movies/` (nessuna regola SELinux nuova); MediaStore lo indicizza; al primo avvio VLC chiede il permesso di leggere i video.
- **Stato**: risolto
- **Date**: non indicata
- **Riferimenti**: app/vlc/LEGGIMI.md, sezione "Come entra nella build"
- **Fonti**: leggimi

### LIV-23 · Hi10 Max: Wi-Fi trovato scollegato al mattino e nessuna traccia del perché nella scatola nera
- **Sintomo**: al mattino (2026-12-08) il tablet dell'amico aveva il Wi-Fi scollegato. Nei registri c'è solo il riavvio di `wpa_supplicant` alle 07:06 (kmsg: `rtw89_8851be: Update probe request failed`, `WARNING ieee80211_del_chanctx`), ricollegato in 9 s; nessun `CTRL-EVENT-DISCONNECTED` né `reason=`; di notte il tablet si è sospeso 777 volte e non si sa se il Wi-Fi fosse collegato (le fotografie ogni 60 s non ci sono nelle sospensioni e vengono potate).
- **Dove**: Chuwi Hi10 Max dell'amico (`amici-4`, scheda `rtw89` 8851BE), scatola nera.
- **Causa**: del Wi-Fi scollegato: non nota. Della mancanza di tracce: la scatola nera non registrava né gli eventi di connessione e disconnessione (con il motivo) né lo stato del Wi-Fi ai risvegli.
- **Soluzione**: nessuna correzione del Wi-Fi (SN-5, 2026-12-08). La scatola nera (`chuwi-scatola-nera.sh`) scrive ora una cronaca compatta `wifi-NNN.txt` (stesse righe anche in kmsg come `chuwi-nera: WIFI ...`, quindi mai filtrate da LIV-01): 1) `EVENTO`: `iw event -t` ascolta i messaggi nl80211 del kernel (connected, disconnected con "by AP"/"local request" e reason, deauth/disassoc con reason, assoc, roamed, beacon loss) e scrive tipo, chi l'ha causato (`da=ap|locale`), `motivo=<codice> (<testo>)`, BSSID, frequenza; fonte scelta perché indipendente da `wpa_supplicant` e dal framework (si vede anche se il supplicante muore o viene riavviato), senza canali di controllo di `wpa_supplicant` né modifiche al suo comportamento; `iw` è già nell'immagine e il dominio `su` (permissive) può aprire il socket nl80211; al massimo 40 righe ogni 60 s, scarti contati; 2) `STATO`: a ogni `PM: suspend exit` di kmsg (lettore fermo `dmesg -W`, nessun wakelock, nessun risveglio periodico; al massimo una riga ogni 5 s) lo stato di wlan0 (collegato o no, BSSID, frequenza, segnale, IP), più una riga 2 s dopo ogni connessione. Alle righe `STATO risveglio=N` si aggiunge il motivo del risveglio (SN-4: `/sys/kernel/wakeup_reasons` non esiste nel nostro kernel): `irq=<n>(<nome>)` da `/sys/power/pm_wakeup_irq` e `/proc/interrupts`, `fonti=` con al massimo 3 sorgenti di `/sys/class/wakeup/*` il cui `event_count` è cresciuto dal risveglio precedente, lette solo al risveglio. Limite: l'ora di `iw event` è quella della lettura, quindi un evento avvenuto durante la sospensione porta l'ora del risveglio. Le righe `CTRL-EVENT-DISCONNECTED reason=... locally_generated=` di `wpa_supplicant` restano nel logcat (livello I) quando il supplicante vive; la `onDisconnected` del framework con il reason si scrive solo a log verboso, per questo non è la fonte. Prove: `prova-scatola-nera.sh --solo F` (funzioni con un `iw` finto, senza VM) e `--solo E` (QEMU con `mac80211_hwsim`: disconnessione locale e dall'AP provocate, motivo letto dalla partizione).
- **Stato**: aperto (strumento di registrazione pronto; causa del Wi-Fi da trovare con la prossima registrazione dell'amico)
- **Date**: 2026-12-08
- **Riferimenti**: `app/scatola-nera/chuwi-scatola-nera.sh` (blocco `wifi`), `app/scatola-nera/LEGGIMI.md`, `script/prove/prova-scatola-nera.sh` (parti E e F); PIANO.md "Correzioni dalla scatola nera" (SN-5); LIV-01; WIF-13
- **Fonti**: analisi

### LIV-24 · Scelta automatica RAM/chiavetta senza guardare la velocità della chiavetta
- **Sintomo**: sull'Hi10 Max con `auto` la copia in RAM di ~3,1 GB andava a ~40 MB/s e l'avvio durava 95 s (~82 s prima di init).
- **Dove**: stadio zero della live, `chuwi.live=auto`.
- **Causa**: `auto` guardava solo `MemTotal >= partizioni + margine`, non quanto costa la copia.
- **Soluzione**: R-A9 P5. `misura_velocita()` (`chuwi-live-init.c`) legge fino a 64 MiB dalla partizione `system` con O_DIRECT (ripiego senza O_DIRECT + `fadvise DONTNEED`, un solo buffer da 4 MiB, tetto di 4 s) e stima il tempo di copia di tutte le partizioni; `auto` sceglie la RAM solo se la stima è <= 20 s (`COPIA_MAX_S`). Se la misura fallisce resta la sola condizione sulla RAM, con una riga di log; `ram` e `chiavetta` espliciti non cambiano. Velocità, stima e scelta vanno nel registro e a schermo.
- **Stato**: risolto in QEMU (8 GB: 602-867 MiB/s, stima 4-5 s, scelta RAM, copia 2-4 s; 4 GB: chiavetta). Da verificare sul Max (attesi ~40-50 s).
- **Date**: 2026-12-09
- **Riferimenti**: PIANO.md (P5); LIV-01
- **Fonti**: git, prove QEMU

### LIV-25 · Menu di avvio ridotto a una voce e nascosto
- **Nota**: Superato da R-I (2026-12-11): menu visibile a due voci, timeout 5 s; senza tastiera parte da sola la live dopo 5 s. (LIV-29)
- **Sintomo**: quattro voci (auto, RAM, chiavetta, diagnosi) e 3 s di attesa a ogni avvio.
- **Dove**: systemd-boot nella ESP della live.
- **Causa**: scelta di prodotto (decisione dell'utente, 2026-12-09): le modalità RAM/chiavetta le sceglie ora in automatico lo stadio zero (LIV-24) e la diagnosi è uno strumento di sviluppo, quindi le voci non servono più all'utente; l'attesa di 3 s rallentava ogni avvio.
- **Soluzione**: R-A9 P1: una sola voce " - Avvia live" (`chuwi.live=auto`) e `timeout 0` (menu nascosto: si apre tenendo premuto un tasto; editor attivo). I parametri `chuwi.live=ram|chiavetta` e `chuwi.diagnosi=1` funzionano ancora (`--cmdline` o tasto `e`). `prova-menu.sh` controlla `loader.conf` e la voce unica e avvia tre copie dell'immagine con i parametri tolti; `prova-live-schermo.sh` non usa più i tasti ma patcha `android.conf` in una copia.
- **File aggiornati**: `avvio/menu/voci.conf`, `avvio/menu/genera-menu.sh` (parametri della voce PRIMA della cmdline comune: un `--cmdline` o un parametro scritto con **e** viene dopo e vince, lo stadio zero legge l'ultima occorrenza di `chuwi.live`), `avvio/crea-immagine.sh` (timeout 0), `avvio/menu/prova-menu.sh`, `live/prove/prova-live-schermo.sh`, `live/diagnosi/prova/prova-live-tablet.sh`; documentazione utente: `USO.md` (sezione 4), `avvio/menu/istruzioni-utente.md`, `live/istruzioni-utente.md`, `live/diagnosi/istruzioni-utente.md`.
- **Stato**: risolto in QEMU; l'apertura del menu con un tasto non è provabile in QEMU (solo sul tablet).
- **Date**: 2026-12-09
- **Riferimenti**: PIANO.md (P1); AVV-05
- **Fonti**: git, prove QEMU

### LIV-26 · Variante di consegna: niente Diagnostica, niente scatola nera, niente partizioni `chuwi-log` e `RAPPORTI`
- **Sintomo**: l'immagine amici (adb chiuso) portava ancora i componenti di sviluppo (app Diagnostica, scatola nera con servizio, riquadro Segnalibro e overlay, regole SELinux relative) e due partizioni in più sulla chiavetta (`chuwi-log` ext4 da 512 MiB, `chuwi-rapporti` FAT da 64 MiB). Per la consegna l'utente le ha escluse (decisione del 2026-12-10).
- **Dove**: `device/raccolta.mk`, `live/crea-immagine-live.sh`, `script/prepara-tablet.sh`, `USO.md`, `device/pacchetti/`
- **Causa**: nessuna variante le escludeva insieme; `CHUWI_SCATOLA_NERA=0` toglie servizio, app e overlay ma lascia le regole SELinux (`chuwi_nera_file`) e `CHUWI_DIAGNOSTICA=0` lascia i tipi di `chuwi_rapporti_file`; le partizioni le creava sempre `crea-immagine-live.sh`.
- **Soluzione**: `CHUWI_CONSEGNA=true` (variabile di build) implica `CHUWI_IMMAGINE_AMICI=true` e mette `scatola-nera` e `diagnostica` fra i componenti esclusi (`CHUWI_COMPONENTI_ESCLUSI`): niente frammento, regola init, app, overlay né sepolicy di quei due componenti. `crea-immagine-live.sh --consegna` non crea `chuwi-log` e passa `--rapporti-mib 0`. `prepara-tablet.sh --consegna` controlla l'elenco dei file installati, produce `chuwiandroid-<versione>-live.img`, salta `prova-diagnostica` e, con adb chiuso (consegna e `--amici`), invece delle prove che entrano con adb (sempre NO) lancia la nuova `live/prove/prova-live-seriale.sh` (console seriale: `sys.boot_completed`, nessun avc nostro, disco interno intatto, in consegna nessun riferimento a `chuwi-log`/scatola nera/Diagnostica); scrive il file `CONSEGNA` nei prodotti e `collaudo.sh` salta da solo `prova-scatola-nera`, `prova-diagnostica` e `prova-live-tablet` (NON APPLICABILE). Lo stadio zero non cerca le due partizioni; il canale di diagnosi (`chuwi-diagnosi.sh`) senza `chuwi-log` scrive "nessuna riserva" e continua. Anche il tipo di proprietà `chuwi_diagnostica_prop` (regole private di system_ext) è stato spostato in `app/diagnostica/sepolicy-system-ext/private/` e raccolto dal componente: nella consegna non c'è. Con `CHUWI_SCATOLA_NERA=0` da solo restano le regole SELinux di `chuwi_nera_file` (il componente non è escluso): scelta voluta, innocue.
- **Stato**: risolto
- **Date**: 2026-12-10
- **Riferimenti**: ramo `binario-A10-consegna`; `USO.md` sezione 8; LIV-25; APP-32
- **Fonti**: sessione
- **Vedi anche**: STR-60

### LIV-27 · Il sistema installato non può usare le partizioni della live così come sono
- **Sintomo**: copiando le partizioni della chiavetta su un altro disco e togliendo `chuwi.live=` dalla riga di comando, Android non avrebbe trovato il sistema: il fstab dell'avvio normale (`device/fstab.chuwiandroid`) cerca `system`, `vendor`, ... come partizioni logiche dentro `super`, ma la `super` della chiavetta è un segnaposto (`super_empty.img`, solo metadati vuoti) e il sistema sta in cinque partizioni erofs separate; inoltre `/data` della live è una zram (`device/live/live.rc`).
- **Dove**: `live/stadio-zero/chuwi-live-init.c`, `app/installa/motore/chuwi-installa.c`
- **Causa**: il piano R-I (I2) dava per scontato che bastasse copiare esp, super, vbmeta e metadata e togliere `chuwi.live=`; la live invece monta le partizioni di sistema da sé (nodi dm lineari in `/postinstall/dev`, fstab del primo stadio scritto dallo stadio zero).
- **Soluzione**: nuovo parametro `chuwi.installato=1` (scritto dal motore nella voce di avvio del disco installato, mai insieme a `chuwi.live=`): lo stadio zero fa come per "chuwi.live=chiavetta" (stesse partizioni erofs del disco, stessi nodi dm, stesso fstab del primo stadio) ma senza zram e senza copia di metadata (`/metadata` si monta dalla partizione). `/data` è la partizione `userdata` vera di `by-name`: `live.rc` non scatta perché la voce non ha `androidboot.chuwi_live=1`; Android la formatta ext4 al primo avvio (`formattable`). Il motore copia perciò tutte le partizioni della chiavetta tranne `userdata`, `chuwi-log` e `chuwi-rapporti` (non solo esp/super/metadata) e ne crea una `userdata` che occupa il resto del disco.
- **Stato**: risolto
- **Date**: 2026-12-11
- **Riferimenti**: ramo `binario-I2-motore`; PIANO.md R-I; `live/prove/prova-installa-testo.sh`; LIV-05
- **Fonti**: sessione

### LIV-28 · Motore di installazione su disco: regole di sicurezza e ordine delle scritture
- **Sintomo**: nessuno (funzione nuova); il rischio è cancellare il disco sbagliato o lasciare un disco a metà.
- **Dove**: `app/installa/motore/chuwi-installa.c`, `live/prove/prova-motore-installa.sh`, `live/prove/prova-installa-testo.sh`
- **Causa**: n/a (progetto R-I, I2).
- **Soluzione**: `chuwi-installa` (C statico) con `--elenca`, `--installa <disco> --conferma CANCELLA`, `--interattivo`. Esclusioni fisse, rifatte dentro `--installa`: disco sorgente e ogni disco la cui GPT contiene il PARTUUID della ESP di avvio (letta dalla GPT di ogni disco, non da sysfs: copre anche i cloni), `mmcblk*boot*`, `*rpmb`, zram, loop, ram, dm-, md, nbd, sr, mtdblock, dischi di sola lettura, sotto lo spazio calcolato dalla sorgente (vedi LIV-31; in origine soglia fissa di 16 GiB), partizioni, dischi con partizioni montate (`/proc/self/mountinfo` per major:minor), in swap, sotto device-mapper o collegati a un loop; apertura con `O_EXCL`. Ordine delle scritture: pulizia di primo e ultimo MiB, copia a blocchi con CRC32, azzeramento di testa e coda di `userdata`, rilettura senza cache e confronto, e SOLO POI la GPT (riserva, primaria, MBR protettivo): un'interruzione lascia un disco senza tabella, non una tabella a metà. Poi `BLKRRPART`, mount della ESP nuova e riscrittura della voce (una sola, PARTUUID nuovo, senza `chuwi.live=`/`chuwi.installa=`/`androidboot.chuwi_live=`, con `chuwi.installato=1`, `timeout 0`, titolo "AOSP Live"), rilettura e controllo della GPT. Righe per l'app: `FASE`, `AVANZAMENTO 0-100` (una per ogni 1%), `ESITO: SI|NO (motivo)`; la diagnostica va su stderr. Prove: `prova-motore-installa.sh` (senza root, su una radice finta con dischi-file: `--radice-prova`) e `prova-installa-testo.sh` (QEMU end-to-end). Da verificare sul tablet: il firmware Chuwi deve trovare `EFI/BOOT/BOOTX64.EFI` sull'eMMC interno anche con la vecchia voce di avvio ("Windows Boot Manager").
- **Stato**: risolto (installazione sull'eMMC del tablet ancora da provare)
- **Date**: 2026-12-11
- **Riferimenti**: ramo `binario-I2-motore`; PIANO.md R-I (I2, I3); LIV-27
- **Fonti**: sessione

### LIV-29 · Con il menu visibile le prove che mandano un tasto ogni 5 s non avviano mai Android
- **Sintomo**: dopo il passaggio al menu visibile (timeout 5 s, R-I I3) il primo "sendkey shift" delle prove ferma il conto del menu e l'avvio non parte più.
- **Dove**: `live/prove/prova-live.sh`, `script/prove/prova-diagnostica.sh`, `avvio/menu/prova-menu.sh`
- **Causa**: dal 2026-12-09 (LIV-25) il menu era nascosto (`timeout 0`) e un tasto non faceva danni; con `timeout > 0` systemd-boot ferma il conto al primo tasto e aspetta.
- **Soluzione**: `crea-immagine.sh --menu` ha ora timeout predefinito 5 s (senza `--menu` resta 0) e le prove che sveglierebbero il guest con un tasto lo fanno solo dopo i primi 30-40 s. Il menu ha due voci ("AOSP Live" predefinita e "Installa AOSP Live", `chuwi.installa=1`); `voci.conf` ha il titolo completo con `@TITOLO@` al posto del solo suffisso. Le prove che avviano immagini senza `--menu` (la maggior parte, `avvio-qemu.sh`) non cambiano.
- **Stato**: risolto
- **Date**: 2026-12-11
- **Riferimenti**: ramo `binario-I2-motore`; LIV-25
- **Fonti**: sessione

### LIV-30 · Il motore di installazione deve poter girare nel dominio SELinux dell'app: niente mount, mknod, nodi di partizione
- **Sintomo**: la prima versione di `chuwi-installa` montava la ESP nuova (vfat) su una cartella in `/dev` e apriva `/dev/<nome>`: in AOSP 17 un coredomain non apre `block_device`, `mknod` e `mount` sono vietati, e i file sysfs con etichetta generica non si leggono.
- **Dove**: `app/installa/motore/chuwi-installa.c`, `app/installa/motore/Android.bp`, `live/costruisci-stadio-zero.sh`
- **Causa**: scelta di prima versione (LIV-28), buona per la ramdisk della live, non per l'app grafica (I4, dominio `chuwi_installa` con `chuwi_installa_disco_device` solo sui nodi dei dischi interi).
- **Soluzione**: (1) nodo del disco: `/dev/block/<nome>` se esiste, altrimenti `/dev/<nome>`; mai nodi di partizione (si lavora con gli scostamenti della GPT). (2) niente mount, in tutti e due i modi: dopo la copia a blocchi della ESP il motore modifica la FAT32 della ESP di destinazione sul nodo del disco intero (BPB controllato, directory con nomi 8.3 e lunghi, catene di cluster con tetto, ogni scostamento verificato contro i confini della partizione): riscrive `android.conf` nei cluster che ha gia' (accorciando la catena se serve, altrimenti errore `voce-troppo-grande-per-i-cluster-di-...` e disco senza tabella), `loader.conf` (timeout 0), cancella le altre voci (0xE5, voci di nome lungo comprese) liberando i cluster nella FAT (tutte le copie) e in FSInfo, rilegge e confronta. La GPT si scrive dopo la voce. `BLKRRPART` non e' piu' fatale. (3) GUID da `getrandom(2)` (niente `/dev/urandom`); elenco esplicito di cio' che si legge in `/sys`, `/proc` e `/dev` in testa al sorgente e in `app/installa/LEGGIMI.md (sezione "Il motore")`; holders e loop/backing_file sono facoltativi (servono solo nella ramdisk della live). (4) il sorgente sta ora in `app/installa/motore/` (sincronizza.sh copia solo `app/<nome>/`), con `Android.bp` (cc_binary `chuwi-installa`, `system_ext_specific`, statico). Prove: `live/prove/prova-motore-installa.sh` (voce letta con mtools, `fsck.vfat -n`, voce troppo grande) e `prova-installa-testo.sh` (QEMU).
- **Stato**: risolto
- **Date**: 2026-12-12
- **Riferimenti**: ramo `integrazione-I`; LIV-28; PIANO.md R-I (I4)
- **Fonti**: sessione

### LIV-31 · Soglia fissa di 16 GiB per i dischi di installazione: una chiavetta da 14 GB veniva esclusa
- **Sintomo**: sul tablet, un disco/chiavetta da 14 GB non compariva fra i dischi su cui installare (escluso come "troppo-piccolo"), anche se il sistema occupa circa 5,5 GB.
- **Dove**: `app/installa/motore/chuwi-installa.c` (`MIN_DISCO`, in `--elenca`, `--installa` e nel testo).
- **Causa**: soglia fissa scelta senza misurare lo spazio che serve davvero (partizioni copiate + dati minimi).
- **Soluzione**: tolta la soglia. Lo spazio necessario si calcola dalla GPT della sorgente con una sola funzione (`spazio_necessario`), usata da `--elenca`, `--interattivo` e `--installa`: partizioni copiate (tutte tranne `userdata`, `chuwi-log`, `chuwi-rapporti`) una dopo l'altra a partire da 1 MiB e allineate a 1 MiB, più `MIN_USERDATA` (2 GiB), più 33 settori di GPT di riserva (la primaria sta nel primo MiB). Per `amici-13` sono 5.546.983.936 byte, cioè bastano dischi da 6 GB. Un disco troppo piccolo resta in elenco come `ESCLUSO <nome> troppo-piccolo:<byte-necessari>`; la versione a testo scrive "troppo piccolo, servono almeno N GB" e l'app lo mostra fra i dischi non scegliibili. Se la GPT della sorgente non permette il calcolo, l'elenco fallisce con motivo esplicito (`sorgente-spazio-non-calcolabile`), senza soglie inventate. Tutti gli altri controlli di sicurezza non sono cambiati.
- **Stato**: risolto (`prova-motore-installa.sh`: un disco di un settore sotto il necessario è escluso con la misura giusta, uno esattamente al limite si installa con userdata di 2 GiB); da verificare sul tablet con `amici-14`. Nella stessa prova i numeri di dispositivo dei dischi finti erano casuali e a volte coincidevano con quelli dei dischi "montati" (8:81, 8:200): con la vecchia soglia non si vedeva, ora l'eMMC finto da 8 GiB risultava a caso "montato"; resi fissi e distinti (363ecb0 e seguente). Nella prova a testo in QEMU (2026-12-12, integrazione R-F) una riga del kernel (`nvme0n1: p1 ...`, rilettura della tabella) e' arrivata sulla console in mezzo alla frase finale del motore e il pilota non l'ha riconosciuta: `pilota-installa.py` ora toglie le righe complete del kernel prima di cercare
- **Regola per altri dispositivi**: una soglia di spazio per un'installazione si ricava da ciò che si copia, con la stessa funzione per elenco e installazione (così non divergono), e il rifiuto dice quanto serve.
- **Date**: 2026-12-12
- **Riferimenti**: LIV-28; `app/installa/LEGGIMI.md`; `live/prove/prova-motore-installa.sh`
- **Fonti**: `PIANO.md` (I5)

### LIV-32 · Immagini amici: niente strumenti di diagnosi visibili (Diagnostica, Segnalibro, partizione RAPPORTI); consegna senza canale di diagnosi; RAM della scatola nera
- **Sintomo**: le immagini `amici-N` mostravano all'utente l'icona della Diagnostica e il riquadro Segnalibro nelle impostazioni rapide, e portavano la partizione `RAPPORTI` (serviva solo alla Diagnostica). La variante di consegna conservava il canale di diagnosi (`live/diagnosi`: servizio `chuwi_diag`, tipo `chuwi_diag_file`, regola init, cartella `/dev/chuwi-diag`). Dubbio dell'utente (2026-12-12): quanto spazio usa la scatola nera senza la sua partizione.
- **Dove**: `device/raccolta.mk`, `app/scatola-nera/frammento-prodotto.mk`, `app/scatola-nera/chuwi-scatola-nera.sh`, `live/crea-immagine-live.sh`, `script/prepara-tablet.sh`, `script/prove/collaudo.sh`, `live/prove/prova-live-seriale.sh`, `device/pacchetti/`
- **Causa**: la variante amici non escludeva nulla (solo la consegna escludeva componenti); il canale di diagnosi non era nell'elenco dei componenti esclusi della consegna; senza partizione il registro degli eventi `nera.txt` della scatola nera non aveva tetto in RAM (gli altri flussi sì).
- **Soluzione**: con `CHUWI_IMMAGINE_AMICI=true` il componente `diagnostica` è escluso intero (app, raccoglitore, regola init, regole SELinux, proprietà di richiesta); il frammento della scatola nera non porta `ScatolaNeraSegnalibro`, l'overlay del riquadro e il permesso del microfono, ma lascia servizio, script, regola init e regole SELinux (la scatola nera resta, invisibile, e scrive su `chuwi-log`). `crea-immagine-live.sh --amici` toglie `chuwi-rapporti` e tiene `chuwi-log`. `CHUWI_CONSEGNA=true` esclude anche `diagnosi`. `prepara-tablet.sh` controlla l'elenco dei file installati (amici: niente Diagnostica/Segnalibro, scatola nera presente; consegna: anche niente `diagnosi`), scrive il file `AMICI` nei prodotti (`collaudo.sh` salta `prova-diagnostica` e `prova-scatola-nera`) e lancia `prova-live-seriale.sh --amici`. RAM senza partizione: kmsg e logcat al massimo 32 pezzi da 1 MiB ciascuno (64 MiB), `foto.txt` 32 MiB, `wifi.txt` 4 MiB e ora anche `nera.txt` 4 MiB (prima senza tetto): circa 104 MiB in tutto, mai `/data` né il disco interno. Lo sviluppo non cambia.
- **Rifiniture dalla rete anti-regressione (2026-12-12)**: `collaudo.sh` con prodotti amici (file `AMICI`) non salta più `prova-scatola-nera` per intero (la scatola nera c'è): la sostituisce `prova-scatola-nera-amici` (`--solo B,C,D,E,F`, senza la parte A che tocca il riquadro Segnalibro; `--solo` ora accetta più parti separate da virgola); `prova-diagnostica` e `prova-schermata-vuota` (usa adb) restano NON APPLICABILI nelle amici; la parte D di `prova-scatola-nera.sh` prova anche `limita_ram` (blocco marcato `# >>> limita_ram`: `nera.txt` e `wifi.txt` azzerati oltre 4 MiB solo senza partizione, ultimi 32 pezzi per flusso; `--solo C,D` SI in pochi secondi).
- **Stato**: risolto nel codice (controlli di sintassi e dell'elenco pacchetti, `controllo-pacchetti.sh --autoprova` SI); da verificare con una build amici e una di consegna (`prepara-tablet.sh --amici` e `--consegna`)
- **Regola per altri dispositivi**: chi consegna un'immagine a terzi toglie dalla vista ogni strumento di diagnosi ma può lasciare un registratore silenzioso; ogni buffer in RAM del registratore ha un tetto anche quando manca la partizione.
- **Date**: 2026-12-12
- **Riferimenti**: LIV-26; `PIANO.md` (R-F, F5); `USO.md` sezione 8; `app/scatola-nera/LEGGIMI.md`
- **Fonti**: sessione

## Grafica

### GRA-01 · Schede Nvidia: solo il driver libero NVK, supporto parziale e mai verificato
- **Sintomo**: il driver proprietario Nvidia per Android x86 non esiste. Con NVK sono coperte bene solo le schede recenti (indicativamente dalla serie GTX 16 / RTX 20), le più vecchie in parte o per niente (Maxwell/Pascal girano ma a clock bassi). NVK è compilato ma non è mai stato verificato dopo il rimedio ANGLE/swapchain. Non c'è una scheda Nvidia per le prove (non se ne compra una).
- **Dove**: dispositivi con GPU Nvidia (nouveau/NVK); Mesa 26.1 sul server; nessuna prova in QEMU senza GPU Nvidia.
- **Causa**: assenza del driver proprietario per Android x86 e limiti di NVK. NVK richiede rustc >= 1.82, meson >= 1.7, target `x86_64-linux-android`, `mesa_clc` nativo; per Nvidia Turing o più recente servono i blob `nvidia/*/gsp/*.bin` (linux-firmware, blob proprietari accettati dall'utente per linux-firmware); non verificati i default per kernel 7.3 né la presenza dei file nel linux-firmware del server.
- **Soluzione**: nessuna oltre NVK; supporto incluso ma non provato. Se NVK non è pronto, Nvidia solo con lavapipe/SwiftShader. NVK si controlla prima di fidarsene (come per RADV, vedi la scheda sul crash 0x60 di ANGLE).
- **Stato**: aperto (limite noto: copertura parziale per le schede vecchie; NVK non verificato). Le fonti lo classificano chi "aperto" (analisi, piano) chi "limite noto" (documenti).
- **Regola per altri dispositivi**: Nvidia Turing o più recenti richiedono i file GSP nell'immagine; Nvidia solo con NVK, bene dalle serie recenti.
- **Date**: 2026-11-25 / 2026-11-27 (documenti, analisi); piano senza data
- **Riferimenti**: e-grafica.md punto 8 e Rischi; `FATTIBILITA.md` "Limiti noti" e risposta e; `USO.md` sezione 7; `analisi/storia-piano.md` questione (m); PIANO.md Punto di ripresa (questioni aperte, grafica)
- **Fonti**: analisi, documenti, piano

### GRA-02 · Con `-vga vmware` (vmwgfx) il sistema non arriva alla home e cicla
- **Sintomo**: `vendor.graphics.allocator` esce con stato 1 a ogni avvio (`cros_gralloc_driver::get_instance()` nullo: nessun driver minigbm creato su vmwgfx, nemmeno col ripiego "dumb-generic"); il sistema non arriva alla home e ciclava; adb resta offline senza system_server.
- **Dove**: QEMU `-vga vmware`; riguarda solo ospiti VMware/VirtualBox.
- **Causa**: non trovata.
- **Soluzione**: nessuna; prova pendente `prova-grafica-qemu.sh vmware` (atteso: pastel, minigbm su "dumb-generic", launcher stabile).
- **Stato**: aperto (leggimi: prova pendente) / limite noto (piano, storia: riguarda solo ospiti VMware/VirtualBox). Fonti discordi sulla classificazione.
- **Date**: non indicate
- **Riferimenti**: grafica/LEGGIMI.md "Prove in sospeso (VM libera)" e "Diagnosi: schermo spento, S3, vmware, sfondo nero"; `analisi/storia-piano.md`; PIANO.md Punto di ripresa (questioni aperte), Registro dei gate (1.5)
- **Fonti**: leggimi, piano, storia

### GRA-03 · ANR di SystemUI con grafica software forzata a 1920x1080 sulla RX 6800 in enforcing
- **Sintomo**: ANR di SystemUI all'avvio con il software forzato a 1920x1080, SELinux in enforcing.
- **Dove**: VM con RX 6800 passata in passthrough (server).
- **Causa**: non trovata (non riprodotto senza la scheda vera).
- **Soluzione**: nessuna.
- **Stato**: aperto
- **Date**: 2026-11-29
- **Riferimenti**: questione (r); PIANO.md Registro dei gate (1.5 gate; Enforcing predefinito); `analisi/storia-piano.md` "Versioni complete delle voci accorciate in PIANO.md" (punto Grafica)
- **Fonti**: piano, storia

### GRA-04 · Prova grafica virtio: schermata nera una volta sotto carico
- **Sintomo**: una volta la prova virtio ha dato NO sotto carico (schermata nera).
- **Dove**: QEMU virtio, check finale del capitolo 1.
- **Causa**: non trovata (non riprodotta).
- **Soluzione**: nessuna.
- **Stato**: aperto
- **Date**: 2026-11-29
- **Riferimenti**: PIANO.md Registro dei gate (Check finale cap. 1); `analisi/storia-piano.md` (punto Grafica)
- **Fonti**: piano, storia

### GRA-05 · NO saltuario della prova `1.5-simpledrm` (screenrecord, file vuoto)
- **Sintomo**: `check-capitolo-1` 16/17 con NO saltuario su `1.5-simpledrm` (screenrecord, file vuoto).
- **Dove**: QEMU, immagine `tablet-5`.
- **Causa**: non trovata.
- **Soluzione**: nessuna; ripetuta due volte da sola: SI e SI (149 e 147 fotogrammi).
- **Stato**: aperto
- **Date**: 2026-12-03
- **Riferimenti**: `log/check-capitolo-1-2026-12-03-1035.log`, `log/simpledrm-ripetizione-1.log`, `-2.log`; PIANO.md Registro dei gate (Immagine tablet-5)
- **Fonti**: piano

### GRA-06 · Righe sporadiche `NOT_VALIDATED` in SurfaceFlinger
- **Sintomo**: righe sporadiche `NOT_VALIDATED` nei registri.
- **Dove**: immagine del Chuwi (stato al 2026-12-03).
- **Causa**: non trovata.
- **Soluzione**: nessuna.
- **Stato**: aperto
- **Date**: 2026-12-03
- **Riferimenti**: storia-piano.md "Dove siamo (2026-12-03, notte)" (voce Aperti)
- **Fonti**: storia

### GRA-07 · Sfondo nero nel caso `forza` (driver Intel forzato senza scheda Intel)
- **Sintomo**: sfondo nero con driver Intel forzato senza scheda Intel.
- **Dove**: QEMU, `prova-grafica-qemu.sh forza`.
- **Causa**: non trovata; il difetto non è stato riprodotto (lo sfondo predefinito c'è).
- **Soluzione**: nessuna; resta un solo avvio di verifica (`dumpsys window | grep -i wallpaper`, layer di SurfaceFlinger).
- **Stato**: aperto (non riprodotto)
- **Date**: non indicate
- **Riferimenti**: grafica/LEGGIMI.md "Prove in sospeso" e "Diagnosi"
- **Fonti**: leggimi

### GRA-08 · Sfocatura di sfondo (`supports_background_blur`) con scheda vera da verificare
- **Sintomo**: nessun difetto osservato; `ro.surface_flinger.supports_background_blur` vale 0 per `pastel` e 1 con una scheda, "da verificare in 2.4".
- **Dove**: schede vere.
- **Causa**: non trovata (valore non verificato).
- **Soluzione**: nessuna.
- **Stato**: aperto (da verificare)
- **Date**: non indicate
- **Riferimenti**: grafica/LEGGIMI.md "Scelta della scheda" (proprietà scritte dal servizio)
- **Fonti**: leggimi

### GRA-09 · memtrack: `getGpuDeviceInfo` restituisce "virtio_gpu" fisso
- **Sintomo**: l'HAL memtrack di esempio ha il driver GPU fisso a "virtio_gpu".
- **Dove**: AOSP `hardware/interfaces/memtrack/aidl/default/Memtrack.cpp:40`.
- **Causa**: valore fisso nell'esempio.
- **Soluzione**: da patchare con la grafica (0.6e).
- **Stato**: aperto
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md sezione 7 e Verifica 12
- **Fonti**: analisi

### GRA-10 · Nessuna prova pubblica di ANV/RADV su Android 17 e CTS su x86
- **Sintomo**: solo prove di terzi su Android 15/16 con una sola scheda (h3c: Panther Lake; holtdroid: Intel UHD 630); HWUI/RenderEngine su skiavk con Mesa provati solo su Turnip; Mesa 26.1: "ANV: SkQP regression in Android CTS"; ANGLE come unico GLES non documentato su dispositivi non Google; nessun progetto x86 pubblico con la catena completa.
- **Dove**: Intel/AMD x86 con Android 17.
- **Causa**: configurazione non coperta da fonti.
- **Soluzione**: partire da skiagl + ANGLE (come goldfish/Cuttlefish), skiavk dopo; ordine di prova: `-vga std`/simpledrm, virtio-gpu + Venus, RX 6800 passthrough, Intel Alder Lake-N.
- **Stato**: aperto (nelle fasi 1.5 e 2.4 le prove con RX 6800 e Intel sono poi avvenute, vedi le schede sul crash 0x60 di RADV e sullo schermo nero Intel)
- **Date**: 2026-11-27
- **Riferimenti**: e-grafica.md punti 1, 2, Rischi; `FATTIBILITA.md` risposta e
- **Fonti**: analisi, documenti

### GRA-11 · RADV e `VK_EXT_swapchain_maintenance1` (issue Mesa 10177)
- **Unita a**: GRA-15 (stesso problema; dettagli nella scheda principale)

### GRA-12 · Mesa in AOSP: ANV, RADV, NVK senza `Android.bp`
- **Sintomo**: in `external/mesa3d` (26.1.0-devel) i soli driver Vulkan con moduli Soong sono lavapipe (`vulkan.lvp`) e gfxstream/virtio guest; `src/intel`, `src/amd`, `src/nouveau`, `src/freedreno` non hanno Android.bp; mancano moduli per compiler/isl/genxml/blorp, `mesa_clc`/`vtn_bindgen`/`nir_algebraic`; `external/libdrm` ha solo libdrm/libdrm_headers/libdrm_sys (niente amdgpu/intel/nouveau); il generatore meson2hermetic non è nell'albero. Per Nvidia serve anche il compilatore Rust.
- **Dove**: sorgenti AOSP `android17-release` (`external/mesa3d`).
- **Causa**: AOSP integra solo lavapipe e gfxstream (ANV/RADV sono nell'albero ma senza moduli Soong).
- **Soluzione**: build meson fuori albero con NDK (cross file android-x86_64, `-Dplatforms=android`, `-Dplatform-sdk-version=37`, `-Dvulkan-drivers=intel,amd,nouveau,virtio`, `-Dandroid-strict=true`), librerie in `prebuilts/mesa/x86_64` con sonames rinominati (patchelf); ripiego: makefile Kati di GloDroid `aospext/meson_mesa3d.mk`. Lavoro per Soong: ALTO. ANV/RADV non richiedono Rust, NVK sì. Interfaccia: OpenGL ES sopra ANGLE; passaggio diretto a Vulkan facoltativo e successivo. Rischio alto: build da mantenere a ogni rilascio di Mesa, libc++ da allineare (il progetto h3c modifica l'ABI libc++). Resa dei driver Intel e AMD su Android 17 senza prove pubbliche, da provare nelle fasi 1.5 e 2.4.
- **Stato**: aggirato (soluzione decisa e poi realizzata: Mesa 26.1 compilata fuori albero)
- **Date**: 2026-11-27
- **Riferimenti**: e-grafica.md punto 1, Rischi, Verifica 1; `FATTIBILITA.md` risposta e; `analisi/e-grafica.md`
- **Fonti**: analisi, documenti

### GRA-13 · Il loader Vulkan di Android carica un solo driver (`vulkan.<nome>.so`): scelta per produttore
- **Sintomo**: un solo ICD "mesa" con più driver non esiste in Android; un solo driver (`HWVULKAN_DEVICE_0`) scelto da `ro.hardware.vulkan` poi `ro.board.platform`.
- **Dove**: AOSP `frameworks/native/vulkan/libvulkan/driver.cpp`.
- **Causa**: progetto del loader Android.
- **Soluzione**: tre `.so` (`vulkan.intel.so`, `vulkan.radeon.so`, `vulkan.nouveau.so`) e un servizio nativo precoce (`gpu-detect`, poi `chuwi-gpu-scelta`) che legge il vendor PCI e scrive `ro.hardware.vulkan` (si può forzare da riga di comando con `androidboot.hardware.vulkan=`); ripiego `vulkan.pastel` (SwiftShader) con lavapipe seconda scelta (schema di Cuttlefish). Ogni driver Mesa è già un HAL (`HAL_MODULE_INFO_SYM` in `vk_android.c:76`).
- **Stato**: aggirato
- **Regola per altri dispositivi**: la scelta del driver Vulkan per scheda (dal produttore letto all'avvio: Intel, AMD, Nvidia) è l'unica necessaria all'avvio (EGL, gralloc e hwcomposer sono fissi).
- **Date**: 2026-11-27
- **Riferimenti**: e-grafica.md punto 3, Verifica 2, 7; `FATTIBILITA.md` risposta e
- **Fonti**: analisi, documenti

### GRA-14 · lavapipe in AOSP dipende da SwiftShader (`libLLVM16_swiftshader`)
- **Sintomo**: `vulkan.lvp` dipende da `libLLVM16_swiftshader` e `llvmpipe` (`targets/lavapipe/Android.bp:43-44`): lavapipe in AOSP non è indipendente da SwiftShader; richiede LLVM (Android.bp dice LLVM 16, da ricontrollare).
- **Dove**: AOSP `external/mesa3d`, `external/swiftshader`.
- **Causa**: scelta dei moduli Soong.
- **Soluzione**: ripiego software = SwiftShader `vulkan.pastel` (ricetta completa in Cuttlefish), lavapipe seconda scelta.
- **Stato**: aggirato
- **Date**: 2026-11-27
- **Riferimenti**: e-grafica.md punto 5 e Verifica 6
- **Fonti**: analisi

### GRA-15 · RADV cade con ANGLE: SIGSEGV 0x60 in `vkBindImageMemory2` (allocazione differita della swapchain)
- **Sintomo**: scelta del driver giusta (`radeon`) ma ogni processo con interfaccia grafica cadeva con SIGSEGV all'indirizzo 0x60 (in `radv_BindImageMemory2`) con RADV.
- **Dove**: VM con RX 6800 (RADV NAVI21) in passthrough; il difetto vale per qualunque driver diverso da ANV.
- **Causa**: il caricatore Vulkan di Android (`libvulkan`) annuncia `VK_EXT_swapchain_maintenance1` a ogni driver che importa fence sync-fd; ANGLE, vedendola, crea le swapchain con allocazione differita della memoria. `libvulkan` lega allora il buffer di gralloc alla prima `vkAcquireNextImage` con `vkBindImageMemory2` senza memoria e con `VkNativeBufferANDROID` in `pNext`: lo sa fare solo ANV (`resolve_anb_image`); RADV (Mesa 26.1) dereferenzia la memoria nulla. Previsione dell'analisi del 2026-11-27 (GRA-11, issue Mesa 10177; `radv_physical_device.c:846`, `radv_wsi.h:15-18`): su Android RADV espone `VK_EXT_swapchain_maintenance1` solo con `RADV_USE_WSI_PLATFORM`; il loader Android la implementa da solo e la mappa su `KHR_external_fence_fd` (`driver.cpp:737-744, 972, 1211`), quindi il crash "non dovrebbe ripetersi"; la prova reale con ANGLE ha poi mostrato il crash descritto qui (la previsione non è confermata; non determinato che RADV esponga `external_fence_fd` su Android).
- **Soluzione**: ANGLE senza allocazione differita: proprietà `debug.angle.feature_overrides_disabled=supportsSwapchainMaintenance1`, impostata da `grafica/scelta/chuwi-gpu-scelta.rc` (in `on init`) per ogni driver. Dopo: 0 crash, 0,0% fotogrammi oltre 16,7 ms (p99 6,4 ms). Costo: ANGLE non ammortizza l'allocazione della swapchain e non ricicla i semafori di presentazione (trascurabile). La prova-scheda-vera ignora le righe di adbd. Si toglie quando il driver Mesa sa fare quel bind (controllare `radv_BindImageMemory2` e `vk_android.c` a ogni aggiornamento di Mesa, e NVK prima di fidarsene) o con una patch a RADV che ricalcola il layout dal buffer di gralloc come ANV; poi si ripete `prove/prova-scheda-vera.sh` (nessun crash 0x60).
- **Stato**: aggirato (git e piano lo chiamano "risolto" perché il crash è sparito; la causa a monte in RADV resta)
- **Regola per altri dispositivi**: la proprietà vale per ogni driver (non solo AMD); con un driver nuovo (RADV, NVK) verificare che sappia fare il bind della memoria nulla prima di toglierla; NVK da provare con scheda vera.
- **Date**: 2026-11-28
- **Riferimenti**: 8e573d7, b96b032, ed711ea; grafica/LEGGIMI.md "Proprietà di ANGLE: debug.angle.feature_overrides_disabled=supportsSwapchainMaintenance1"; grafica/scelta/chuwi-gpu-scelta.rc; `log/scheda-vera-prova-1.log`, `log/gate-1.5-radeon.log`; PIANO.md Registro dei gate (1.5, prova con la RX 6800), Punto di ripresa; `analisi/storia-piano.md` "Versioni complete delle voci accorciate" (voce (m)); e-grafica.md punto 2 e Verifica 1 (analisi GRA-11)
- **Fonti**: analisi, git, leggimi, piano, storia

### GRA-16 · Banco Intel (UHD 770 passata a VM): guest senza VBT, senza MEI, `adb` muto
- **Sintomo**: con l'OVMF di Debian il guest non ha la VBT (l'OpRegion non è usato) ma vede il monitor 4K vero sull'HDMI del server; nella VM il MEI non c'è; con adb muto i registri non sono raccolti da adb.
- **Dove**: banco Intel (UHD 770 del server passata a VM, q35 + OVMF, vfio a caldo).
- **Causa**: l'OVMF di Debian non usa l'OpRegion; nella VM non c'è il dispositivo MEI.
- **Soluzione**: serve il kernel senza PXP (`kernel/android.config` sez. 19); con adb muto i registri si estraggono dalla partizione `chuwi-log` dell'overlay (lo fa lo script).
- **Stato**: aggirato
- **Regola per altri dispositivi**: in VM con grafica Intel passata, usare un kernel senza PXP (nella VM il MEI manca); un banco con la stessa scheda Intel su VM riproduce i difetti del tablet senza tornare sul tablet.
- **Date**: 2026-12-03 (circa)
- **Riferimenti**: `SERVER.md` "Banco Intel"
- **Fonti**: documenti, piano
- **Vedi anche**: KER-28

### GRA-17 · Schede grafiche senza Vulkan o troppo vecchie per Mesa; driver che si rompe in uso
- **Sintomo**: schede di oltre dieci anni fa e simili restano fuori dal percorso Vulkan e vanno con la grafica software (SwiftShader), lenta, che sullo schermo di base arriva alla home. Inoltre una scheda di un produttore con driver nostro (Intel, AMD, Nvidia) può essere troppo vecchia per Mesa, o il driver può partire e poi rompersi in uso.
- **Dove**: qualunque dispositivo con grafica datata; regola del servizio `chuwi-gpu-scelta`.
- **Causa**: assenza di driver Vulkan in Mesa per quelle schede; il servizio riconosce il produttore, non il modello.
- **Soluzione**: ripiego software con SwiftShader (già in AOSP), senza elenchi di modelli: la verifica del driver (processo figlio che carica il driver come HAL, crea un'istanza Vulkan 1.0 ed enumera i dispositivi; deve trovare il produttore atteso, timeout 8 s) manda su `pastel`, con il motivo in `vendor.chuwi.gpu.motivo`. Uscita di sicurezza: `androidboot.hardware.vulkan=<intel|radeon|nouveau|pastel>` sulla riga di comando del kernel forza il driver (la verifica vale anche per il driver forzato). Ripiego alternativo previsto: driver OpenGL di Mesa per Intel e AMD.
- **Stato**: limite noto (un driver che parte, trova il dispositivo ma poi si rompe in uso non è coperto)
- **Regola per altri dispositivi**: hardware grafico senza Vulkan, vecchio o sconosciuto: il comportamento atteso è il ripiego software lento, non un errore; usare la riga di comando per forzare il driver in diagnosi.
- **Date**: 2026-11-25 / 2026-11-27
- **Riferimenti**: `FATTIBILITA.md` "Limiti noti" e risposta e; `USO.md` sezione 2; grafica/LEGGIMI.md "Scelta della scheda" e "Schermi di base"
- **Fonti**: documenti, leggimi

### GRA-18 · Soglia della prova dei codec a 15 fps con la grafica software
- **Sintomo**: con la grafica software la prova dei codec raggiunge solo 15 fps (30 con la scheda vera).
- **Dove**: QEMU / ripiego software.
- **Causa**: grafica software (la fonte non dice altro).
- **Soluzione**: soglia della prova abbassata a 15 fps con il software.
- **Stato**: limite noto
- **Date**: non indicate
- **Riferimenti**: storia-piano.md "Versioni complete delle voci accorciate in PIANO.md" (punto Grafica)
- **Fonti**: storia

### GRA-19 · Dopo una S3 lo schermo di una VM virtio-gpu resta fermo
- **Unita a**: SOS-05 (stesso problema; dettagli nella scheda principale)

### GRA-20 · Lettura dei buffer dalla CPU lentissima su amdgpu (scrcpy a 1 fps); altre schede dedicate da rivalutare
- **Sintomo**: lo specchio con scrcpy sulla RX 6800 dava 1 fotogramma al secondo (registrazione schermo 0,2 fps); `media.swcodec` al 100% di un core con `ConvertRGBToPlanarYUV` al 99% in `simpleperf`.
- **Dove**: amdgpu, RX 6800 in passthrough in VM. Possibile anche su altre schede dedicate.
- **Causa**: i buffer "dumb" di amdgpu (backend lineare della patch 0002 a minigbm) il kernel li mette nella VRAM (write-combining) o in GTT con USWC: scriverli è veloce, leggerli dalla CPU è lentissimo (accessi non in cache via PCIe; in VM con passthrough, qualche MB/s).
- **Soluzione**: patch a `external/minigbm` (nei commit/PIANO "patch 0005"; dopo la fusione fa parte della 0002): come il backend nativo `amdgpu.c`, i buffer con `BO_USE_SW_READ_OFTEN` e senza `BO_USE_SCANOUT` si creano con `DRM_AMDGPU_GEM_CREATE` in GTT cacheable (senza USWC); scanout e buffer non letti dalla CPU restano dumb. Misurato: da 0,2 a 55 fotogrammi codificati/s a 1280x720, 53 fps a 1080p, `screencap` 0,45 s. `prova-codec.sh` controlla la soglia (`--fps-min`, predefinita 30). Correzione fatta solo per amdgpu; la patch DRM del kernel per i dumb buffer è da rivalutare.
- **Stato**: risolto per amdgpu; aperto per le altre schede dedicate
- **Regola per altri dispositivi**: su amdgpu i buffer letti dalla CPU vanno in GTT con cache; stesso schema per altri backend lineari (nouveau, ...): con una scheda dedicata vale lo stesso difetto.
- **Date**: 2026-11-28 / 2026-11-29
- **Riferimenti**: b7e5304, 1cbce3b; grafica/LEGGIMI.md "Lettura dei buffer dalla CPU su amdgpu (parte della patch 0002)"; patch-aosp/grafica/0002 (ex 0005); PIANO.md Registro dei gate (1.5 giudizio dell'utente); `analisi/storia-piano.md` (punto Grafica)
- **Fonti**: git, leggimi, piano, storia

### GRA-21 · minigbm non copre i driver DRM x86 (amdgpu, simpledrm, bochs, vkms, nouveau, sconosciuti)
- **Sintomo**: backend scelto a runtime dal nome del driver DRM (`drv.c`), nessun ripiego se il nome non è in lista (`drv_create` fallisce, allocazione grafica impossibile); `minigbm.platform` Soong (generic, intel, meson, msm, mt81xx) non ha valore per x86 e non è impostata in `device/` o `build/` (nessuna `DRV_*`); `simpledrm` assente; `amdgpu`: il backend nativo richiede `DRV_AMDGPU` ma carica `radeonsi_dri.so` e usa `dri.c`, che non è in `Android.bp` (non compilabile); il backend lineare può perdere prestazioni (DCC/tiling) su AMD. vkms/simpledrm/bochs non hanno nodo di rendering. Possibile discrepanza allocator V2/V3 del mapper (non determinabile; da guardare al primo build).
- **Dove**: AOSP `external/minigbm`; QEMU (bochs, simpledrm, vkms), AMD, kernel 7.3 per Android.
- **Causa**: minigbm è pensato per altre piattaforme (adattamento, non difetto); i dumb buffer non erano abilitati sui nodi di rendering.
- **Soluzione**: nuovo valore Soong "x86" con `-DDRV_I915 -DDRV_XE` e niente `DRV_AMDGPU`; backend dumb (lineare) per amdgpu e per lo schermo di base (simpledrm) (`patch-aosp/grafica/0001`, `0002`, `0004`); minigbm lascia il master del nodo primario e ripiega sul backend lineare generico per driver DRM sconosciuti o senza nodo di rendering; patch del kernel che abilita i dumb buffer sui nodi di rendering (decisione 2026-11-28: resta, da rivalutare alla 1.5); prova a mano `prova-drm.c`.
- **Stato**: risolto
- **Regola per altri dispositivi**: ogni nuovo driver DRM va coperto in minigbm (nativo o dumb lineare) altrimenti l'allocazione fallisce; per driver sconosciuti o senza nodo di rendering minigbm ripiega sul backend lineare generico.
- **Date**: 2026-11-27 / 2026-11-28
- **Riferimenti**: a9d8bcc, 78a25e4, c317f2d, aae20c3, 82c93d9; e-grafica.md punto 4 e Verifica 3; difetti-di-terzi.md (Adattamenti); `FATTIBILITA.md` risposta e; patch-aosp/grafica/0001, 0002, 0004
- **Fonti**: analisi, documenti, git

### GRA-22 · Schermo nero su schermi di base (virtio-gpu, bochs, simpledrm, VM): ADDFB2 fallisce, formato dei colori e master DRM
- **Sintomo**: schermo nero; `ADDFB2` falliva; con BGRA_8888 RenderEngine abortiva; schermo nero nella finestra della VM con la grafica nostra attiva.
- **Dove**: QEMU (virtio-gpu, std/bochs, simpledrm), schermi di base, ripiego software; `external/drm_hwcomposer` (a monte freedesktop), minigbm.
- **Causa**: due cause: (1) formato dei colori: SurfaceFlinger compone in RGBA_8888 (DRM ABGR8888), Skia/ANGLE non importano altri formati, il client target non va su piani senza ABGR8888, ma il piano primario di questi schermi ha solo XRGB8888 (le schede vere hanno ABGR8888); (2) master DRM preso dal gralloc (minigbm).
- **Soluzione**: patch 0003 a `external/drm_hwcomposer` (`patch-aosp/grafica/0003`): solo se il piano primario non ha né ABGR8888 né XBGR8888 ma ha XRGB8888, copia dal HWC il client target (R e B riordinati) in un buffer dumb XRGB8888 prima della scansione (una copia dello schermo per fotogramma, solo nel ripiego software su schermo di base); poi ridotta al piano primario; formato di composizione BGRA scelto tramite proprietà di SurfaceFlinger; per il master, minigbm lascia il master del nodo primario (patch minigbm x2); patch tenute applicate da `patch-aosp/applica-patch.sh` (`--verifica`), con APEX hwc e service_contexts.
- **Stato**: risolto (questione (e) chiusa nel capitolo 1)
- **Regola per altri dispositivi**: schede/driver con piani privi di ABGR8888 (virtio-gpu, bochs, simpledrm) richiedono la patch: uno schermo di base con solo XRGB8888 non può mostrare il framebuffer di SurfaceFlinger senza conversione (ripiego sul formato BGRA con scambio R/B).
- **Date**: 2026-11-28
- **Riferimenti**: 60faa86, 87fac72, 70512f1, aae20c3; difetti-di-terzi.md voce 5; grafica/LEGGIMI.md "Schermi di base (virtio-gpu, bochs, simpledrm)"; patch-aosp/grafica/0003; `grafica/prove/prova-grafica-qemu.sh`; PIANO.md Registro dei gate (1.5 parte in QEMU); storia-piano.md "Questioni chiuse nel capitolo 1"
- **Fonti**: analisi, git, leggimi, piano, storia

### GRA-23 · Schermo nero con solo il puntatore sul Chuwi con grafica Intel (Vulkan Intel rifiuta i buffer: gralloc0 di minigbm)
- **Sintomo**: prima sessione sul Chuwi: schermo nero con il solo puntatore; animazione di avvio, launcher e SystemUI non disegnano; 276 crash in 7 minuti ("drawRenderNode called on a context with no surface"); nei registri `vkCreateImage w/ native buffer failed` (`vkCreateImage 3294895293`), crash di RenderThread, `vendor.chuwi.gpu.vulkan=intel`; poi `BAD_PARAMETER` nella grafica (vedi scheda sulla retroilluminazione). Il banco Intel riproduce il difetto.
- **Dove**: Chuwi Hi10 X1 (Alder Lake-N), chiavetta `tablet-1`, 2026-12-03 mattina; banco Intel (UHD 770 su VM); in QEMU e su AMD non emergeva.
- **Causa**: fonti discordi sulla causa: il piano riporta "causa CCS trovata nei registri della chiavetta" (compressione CCS delle Intel Gen12 descritta male da minigbm); la storia corregge che la prima ipotesi CCS era basata su un codice d'errore decodificato male: l'errore è `VK_ERROR_INVALID_EXTERNAL_HANDLE`, la nostra Mesa compilata fuori da AOSP non trova un gralloc che sappia interrogare e ripiega su un gralloc "di ripiego" che restituisce un formato (modifier) sconosciuto; ANV lo rifiuta (`anv_android.c`, `anv_image_init_from_gralloc`); minigbm non c'entrava. Vale la versione più precisa della storia.
- **Soluzione**: binario 2-H, "strada B" scelta dall'utente: nell'immagine entra il modulo gralloc0 di minigbm (`gralloc.minigbm`, "CrOS Gralloc"; Mesa "Using gralloc0 CrOS API") che Mesa interroga per modifier, offset e stride veri; kernel senza PXP. Scartata la strada A (patch a Mesa che accetta il formato sconosciuto), che non regge su Meteor Lake e successive. Sessione 2 "la grafica va"; sessione 4 "grafica vera" e fluida (`vendor.chuwi.gpu.card=/dev/dri/card1`, nessun `BAD_PARAMETER`, nessun avviso di grafica software). Prova: schermata della home sul banco Intel.
- **Stato**: risolto
- **Regola per altri dispositivi**: il gralloc di minigbm vale per tutte le schede e copre anche le Intel recenti; ogni modifica ai buffer grafici va riprovata anche su AMD (RX 6800), virtio e software.
- **Date**: 2026-12-03
- **Riferimenti**: 14a189f, fc48e1f; binari 2-G (banco Intel) e 2-H; `anv_android.c`; `log/prova-banco-intel-2026-12-03-085322/logcat.txt:17262`, `log/prova-banco-intel-2026-12-03-090818/`, `log/tablet/2026-12-03-chiavetta/`, `log/tablet/sessione-4-chiavetta/`, `prove/2-H-home-banco-intel.png`; PIANO.md Registro dei gate (2-G, 2-H, 2.2, 2.4); storia-piano.md "Dopo la prima sessione sul Chuwi (2026-12-03)", "Correzione di rotta su 2-H"
- **Fonti**: git, piano, storia

### GRA-24 · Schermo fermo dopo pochi secondi: scrittura della retroilluminazione rifiutata (`presentOrValidate` BAD_PARAMETER)
- **Sintomo**: terza sessione sul Chuwi: schermo in orizzontale ma l'immagine si fermava dopo pochi secondi; tocco, mouse e tastiera sembravano morti (l'input invece era riconosciuto); drm_hwcomposer rifiutava ogni composizione: decine di `presentOrValidate failed for display 0: BAD_PARAMETER (4)` (35 su 35 preceduti da "Failed to set brightness to N ... (13)").
- **Dove**: Chuwi Hi10 X1, immagine `tablet-6` (log `log/tablet/sessione-3-chiavetta/20261203-183006-8513a7f2/logcat.log`); non visibile in QEMU (una VM non ha retroilluminazione, `HasBacklight()` falso); `drm_hwcomposer`.
- **Causa**: `brightness` e `bl_power` (`/sys/class/backlight/intel_backlight/`) sono di root con modo 0644; drm_hwcomposer (utente `system`) non può scriverli (EACCES); ogni cambio di luminosità (l'attenuazione prima dello spegnimento ne fa decine) torna come errore del gruppo di comandi che contiene anche `presentOrValidate` e SurfaceFlinger scarta il fotogramma e ripete. Non era SwiftShader né il pannello ruotato né SELinux (scritture permesse da `hal_graphics.te`, etichette sysfs 29/29). Nella seconda sessione la stessa scrittura falliva una volta e passava inosservata.
- **Soluzione**: (1) `device/moduli/ueventd.rc`: regole sysfs per `/sys/class/backlight/*` (`brightness`, `bl_power` 0664 system system), valide per qualunque retroilluminazione; (2) patch 0005 a drm_hwcomposer (`patch-aosp/grafica/0005`): un errore di scrittura della luminosità resta nel registro ma non fa più scartare il fotogramma né diventa errore del comando. Prova in QEMU con un modulo di retroilluminazione finta (`kernel/prova/backlight-finto/`) che registra le scritture rifiutate e i `presentOrValidate` falliti: `prove/prova-retroilluminazione.sh` (prova `RETROILLUMINAZIONE` a SI; prova della fase 1 con file a sola lettura; cartella dei registri unica per processo). Sessione 4 (`tablet-7`): nessun `BAD_PARAMETER`.
- **Stato**: risolto
- **Regola per altri dispositivi**: i permessi sysfs della retroilluminazione vanno dati a `system` (utente di drm_hwcomposer) per qualunque pannello, con regole ueventd generiche, non per modello; un errore di scrittura della luminosità non deve scartare il fotogramma; una VM non rivela questo guasto.
- **Date**: 2026-12-03
- **Riferimenti**: 48e9231, 553040a, 7746d51, 183ae81; difetti-di-terzi.md voce 6; grafica/LEGGIMI.md "Retroilluminazione e schermo fermo (terza sessione sul Chuwi, 2026-12-03)"; device/moduli/ueventd.rc; patch-aosp/grafica/0005; storia-piano.md "Dove siamo (2026-12-03, notte)", "Dopo la terza sessione sul Chuwi (2026-12-03, sera)"
- **Fonti**: analisi, git, leggimi, storia

### GRA-25 · Compositore senza schermo: `vendor.hwc.drm.device` impostata troppo tardi (corsa; card0 è la scheda firmware)
- **Sintomo**: compositore senza schermo sul Chuwi (voci "auto" e "in RAM" del 2026-12-03 senza schermo, binario 2-J). Dal lato dell'avvio (AVV-12, seconda sessione sul Chuwi, registri in `log/tablet/sessione-2-chiavetta/`): Android parte ma drm_hwcomposer non trova il pannello e va "headless", resta la console; solo la voce "dalla chiavetta" arriva alla home.
- **Dove**: Chuwi, avvio live (card0 è la scheda firmware, sparita; i915 è card1).
- **Causa**: il compositore legge `vendor.hwc.drm.device` una volta sola alla partenza; una sola regola `on property:` arrivava dopo la partenza del compositore, che senza la proprietà usa `/dev/dri/card%` e si ferma al primo numero mancante (corsa tra compositore e impostazione della proprietà). Non era un connettore ancora instabile, come si era creduto. Prima ipotesi (AVV-12): "probabile corsa con i915"; poi la fonte scrive che la causa vera era `vendor.hwc.drm.device` impostata troppo tardi.
- **Soluzione**: `vendor.hwc.drm.device` impostata in `on init` subito dopo la scelta della scheda (la regola `on property:vendor.chuwi.gpu.card=*` resta per il secondo passaggio con vkms); attesa dei connettori; prova con corsa forzata del compositore; scenari di schermo senza IDC. Binario 2-J: attesa del pannello prima del compositore; in QEMU le voci "auto" e "in RAM" arrivano alla home (criterio di prova del binario).
- **Stato**: risolto (corretto e unito in `main` il 2026-12-03; conferma esplicita sul tablet per le voci "auto" e "in RAM" non riportata)
- **Regola per altri dispositivi**: i numeri `cardN` non sono stabili (la scheda del firmware può sparire): passare esplicitamente al compositore la scheda scelta. Il compositore deve aspettare che il pannello DRM sia comparso.
- **Date**: 2026-12-03
- **Riferimenti**: 173f745, da4f56a; grafica/LEGGIMI.md "Scelta della scheda"; hal/schermo/LEGGIMI.md "Regole di scelta" (Tempi); binario 2-J (`hal/schermo/`, `kernel/`, `live/`); storia-piano.md "Dopo la seconda sessione sul Chuwi (2026-12-03)", "Dove siamo (2026-12-03, sera)"
- **Fonti**: git, leggimi, storia

### GRA-26 · Più schede DRM (iGPU+dGPU, simpledrm+GPU): scegliere quella col monitor (hwcomposer, minigbm, SurfaceFlinger)
- **Sintomo**: con iGPU+dGPU o simpledrm+GPU va scelta la scheda col monitor; drm_hwcomposer richiede KMS atomico (storico Android-x86 2017: la maggior parte delle GPU x86 non poteva lavorare per mancanza di atomic: obsoleto) e usa buffer DUMB per il modeset; minigbm non usava ancora la scheda scelta dal servizio `chuwi-gpu-scelta`.
- **Dove**: AOSP `external/drm_hwcomposer`, minigbm; QEMU / server.
- **Causa**: configurazione del compositore e dell'allocatore.
- **Soluzione**: proprietà `vendor.hwc.drm.device` (`utils/properties.cpp:163`), più `ro.vendor.hwc.drm.present_fence_not_reliable`, `vendor.hwc.drm.internal_display_names`, `vendor.hwc.backend_override`, `ro.vendor.hwc.use_overlay_planes`; verificato con due schede insieme (bochs+virtio; RX 6800+virtio-gpu): allocatore e SurfaceFlinger sulla scheda scelta (`log/due-schede-{1,2}.log`).
- **Stato**: risolto
- **Regola per altri dispositivi**: con più schede DRM scegliere quella col monitor con `vendor.hwc.drm.device`.
- **Date**: 2026-11-27 / 2026-11-29
- **Riferimenti**: e-grafica.md punto 4 e Verifica 4; PIANO.md Registro dei gate (1.5 parte in QEMU; 1.5 gate)
- **Fonti**: analisi, piano

### GRA-27 · Nessun nodo DRM: schermo assente (caso senza video, ripiego vkms)
- **Sintomo**: nessun nodo DRM (nessun driver di scheda caricato, nessun framebuffer di base): niente schermo.
- **Dove**: QEMU senza scheda video (`prova-grafica-qemu.sh nessuna`, caso `senza_drm=1`, card0); in generale macchine senza DRM.
- **Causa**: assenza di dispositivi DRM; nel kernel mancava vkms.
- **Soluzione**: kernel ricompilato con `CONFIG_DRM_VKMS=m` (`kernel/android.config` sezione 18, `blocklist vkms.ko` per il caricamento automatico); il servizio imposta `vendor.chuwi.gpu.senza_drm=1` e una regola `.rc` carica `vkms` (schermo virtuale) e rilancia il servizio con `--ripasso`; il ripasso non riscrive "pronto" per evitare il ciclo di modprobe; `moduli-automatici` controlla vkms; caso simpledrm; il caso "nessuna" di prova-grafica-qemu reso più severo. Provato: avvio completo con driver pastel. Limite: con vkms `chuwi-schermo-scelta` non vede nulla (densità 160 e orientamento 0).
- **Stato**: risolto (leggimi lo chiama "aggirato" per il limite di `chuwi-schermo-scelta`)
- **Regola per altri dispositivi**: se non c'è alcun DRM si carica vkms come ripiego.
- **Date**: 2026-11-28 / 2026-11-29
- **Riferimenti**: ed711ea, 8efa475, 26256b1, f9e5e84; grafica/LEGGIMI.md "Nessun dispositivo DRM (vkms)"; hal/schermo/LEGGIMI.md "Limiti noti"; `log/enf-*`; PIANO.md Registro dei gate (1.5 Grafica, gate; Check finale cap. 1)
- **Fonti**: git, leggimi, piano

### GRA-28 · Vulkan "nessun dispositivo fisico": nodi `/dev/dri` non ancora creati da ueventd (ripiego software sul Chuwi)
- **Sintomo**: nella terza sessione sul Chuwi ANV non vedeva nessun dispositivo ("nessun dispositivo fisico") e la verifica del driver (`chuwi-gpu-scelta`) ricadeva sul software (pastel/SwiftShader); con ripiego software su i915 e pannello ruotato drm_hwcomposer rifiutava la composizione. Nella sessione 2, stesso tablet, trovava "Intel(R) Graphics (ADL-N)".
- **Dove**: Chuwi Hi10 X1, `tablet-6` (driver, gralloc, programma di scelta, ueventd e regole SELinux identici bit per bit fra `tablet-5` e `tablet-6`).
- **Causa**: la scheda compare in sysfs prima che ueventd (che carica i moduli per modalias e può lavorare per decine di secondi) abbia creato i suoi nodi; senza `renderD128` ANV non trova dispositivi (il controllo parte a ~19,9 s, ueventd carica i moduli fino a 20,6 s). La storia annota che la causa non è mai stata provata con certezza (corsa a tempo); il controllo registrava l'esito ma non il motivo.
- **Soluzione**: `chuwi-gpu-scelta` (`gpu_scelta.c`), scelta la scheda, aspetta (al massimo `--attesa-nodi-ms`, 10 s) che esistano il suo `cardN` e, se deve verificare un driver di produttore, i suoi `renderD*` (nomi da `/sys/class/drm/cardN/device/drm/`). Se la verifica fallisce in modo transitorio (nessun dispositivo, istanza non creata, apertura fallita, dispositivo di un altro produttore) la ripete fino a 3 volte (`--tentativi`) con 0,7 s di pausa (`--riprova-ms`); crash, blocco e libreria assente non si ripetono. Registra nel log cosa c'è in `/dev/dri` e il motivo vero (righe `diagnosi:`, tag `chuwi-gpu`), proprietà `vendor.chuwi.gpu.nodi`, `.tentativi`, `.degradata`, `.motivo`; ripiego software con pannello ruotato corretto; prova in QEMU con nodo render ritardato (`nodi-tardi`, `PROVA SCELTA` 63 casi). Sessione 4: grafica vera. Prima (c8671e8): verifica del driver Vulkan con ripiego.
- **Stato**: risolto
- **Regola per altri dispositivi**: non fidarsi che i nodi DRM esistano appena la scheda compare in sysfs: la scelta del driver deve aspettare i nodi e riprovare la verifica prima di ripiegare sul software, dire il ripiego in modo ben visibile nei registri e restare comunque utilizzabile.
- **Date**: 2026-11-28 / 2026-12-03
- **Riferimenti**: c8671e8, 6237ffa; grafica/LEGGIMI.md "Nodi di /dev/dri e riprove (terza sessione sul Chuwi, 2026-12-03)"; `grafica/gpu_scelta.c`; storia-piano.md "Dopo la terza sessione sul Chuwi (2026-12-03, sera)"
- **Fonti**: git, leggimi, storia

### GRA-29 · Lettura dello `status` dei connettori negata (EACCES/EPERM) subito dopo il boot
- **Sintomo**: lettura dello `status` dei connettori fallisce con EACCES/EPERM.
- **Dove**: avvio, scelta della GPU (`gpu-scelta`).
- **Causa**: dopo il boot ueventd può non aver ancora messo l'etichetta `sysfs_gpu`.
- **Soluzione**: prima versione (2026-12-07): tentativi su sysfs `status`. Dal 2026-12-09 (R-A7, SEL-38) la soluzione è l'ioctl DRM su `/dev/dri/cardN` (nessuna attesa, vedi SEL-38); sysfs `status` resta solo come ripiego se l'ioctl fallisce, con fino a 10 tentativi da 100 ms su EACCES/EPERM e scadenza unica di 1 s per scheda, poi «considerato non collegato» con riga nel log; `leggi_riga` conserva errno; altri errori invariati.
- **Stato**: risolto come ripiego; la via principale è l'ioctl (da verificare in amici-8, SEL-38)
- **Date**: 2026-12-07
- **Riferimenti**: 01162a3
- **Fonti**: git

### GRA-30 · Grafica software su una scheda vera passa inosservata
- **Sintomo**: se la verifica fallisce su una scheda di un produttore con driver nostro si finisce sul software senza che sia evidente.
- **Dove**: qualunque dispositivo con GPU Intel, AMD o Nvidia.
- **Causa**: ripiego silenzioso del servizio di scelta della scheda.
- **Soluzione**: `vendor.chuwi.gpu.degradata=1` e due righe `ATTENZIONE: GRAFICA SOFTWARE su una scheda ...` a livello ERROR nel registro (finiscono anche in `logcat.log` della diagnosi), con il motivo. Non scatta se il software è stato chiesto (`androidboot.hardware.vulkan=pastel`) né per virtio-gpu, schermi di base e produttori senza driver nostro.
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: 6237ffa; grafica/LEGGIMI.md "Software su una scheda vera, ben visibile"
- **Fonti**: git, leggimi, storia

## Tocco, schermo e finestre

### TOC-01 · Rischi del desktop AOSP: `DesktopModeStatus` in dismissione, sfarfallio, RAM bassa, RRO con `config.xml`
- **Sintomo**: `DesktopModeStatus` è `@Deprecated(forRemoval)` in 17, nomi e file si spostano a ogni release; sfarfallio al ricollegarsi di una tastiera Bluetooth (ogni `onInputDeviceChanged` ricalcola la modalità); SAC esclude i dispositivi `isLowRam` dal desktop e il Hi10 X1 ha poca RAM (soglia da controllare); con `partition/overlay/config/config.xml` presente `isStatic` e `priority` degli RRO non hanno effetto; le `persist.wm.debug.*` sono proprietà di debug.
- **Dove**: AOSP 17 / Hi10 X1
- **Causa**: sviluppo ancora in corso del desktop AOSP.
- **Soluzione**: riconfermare il piano sul ramo scelto; provare in QEMU e sul tablet; ripiego Taskbar di farmerbb se il desktop AOSP fosse instabile.
- **Stato**: aperto
- **Date**: 2026-11-27
- **Riferimenti**: f-desktop.md Rischi, sezione 2, sezione 4
- **Fonti**: analisi

### TOC-02 · Touchscreen USB assente dal bus con hub e monitor esterno collegati (Chuwi Hi10 X1)
- **Sintomo**: il touchscreen interno (porta fissa 1-4) sparisce dal bus USB quando sono collegati hub e monitor esterno; ricompare scollegandoli. Visto nella scansione del 2026-11-25 e nella terza sessione; tocco e tastiera sembravano morti anche per altre cause (vedi scheda retroilluminazione). Succede anche su Debian (dmesg del 2026-12-03 13:37).
- **Dove**: Chuwi Hi10 X1 (touchscreen USB interno "NYM TCA9537-B32", `1234:abcd`, porta USB 4 del controller principale), Debian Trixie, kernel 7.3; dispositivi con touchscreen su USB interno in generale.
- **Causa**: documenti e leggimi: non trovata (resta da capire se a spegnerlo sia il collegamento della base o lo spegnimento dello schermo interno; la fonte leggimi accenna all'alimentazione di hub e dischi). Storia (2026-12-03): hardware/alimentazione, non correggibile da noi (dispositivo USB multitocco standard).
- **Soluzione**: nessuna sul fenomeno; ripiego: hub alimentato; si tiene presente nelle prove (il tocco si prova a tablet scollegato, senza hub e monitor esterni). Il dispositivo funziona con i driver generici `usbhid` + `hid-multitouch` (verificato il 2026-11-27); non dipende dal lavoro sull'USB.
- **Stato**: aperto (documenti, leggimi: non blocca nulla) / limite noto (storia). Fonti discordi sulla classificazione; la causa hardware/alimentazione è l'ipotesi più recente.
- **Regola per altri dispositivi**: il tocco di un tablet con touchscreen USB interno standard è gestito dai driver generici già nel kernel; con hub collegati il touchscreen può sparire (non è un difetto del software); le prove del tocco vanno fatte senza hub e monitor esterni collegati.
- **Date**: 2026-11-25 (scansione), chiarito 2026-11-27; 2026-12-03
- **Riferimenti**: `ANALISI-TABLET.md` "Punti aperti" 1 e riga Touchscreen; hal/usb/LEGGIMI.md "Limiti noti"; hal/webcam/LEGGIMI.md "Limiti"; storia-piano.md "Fase 0.7 chiusa", "Dopo la seconda sessione sul Chuwi (2026-12-03) — approvato"
- **Fonti**: documenti, leggimi, storia

### TOC-03 · Tre tasti di navigazione rialzati e a destra del centro (home a 1280x800)
- **Sintomo**: nella home a 1280x800 i tre tasti di navigazione appaiono rialzati e a destra del centro.
- **Dove**: QEMU / immagini del capitolo 1.
- **Causa**: non trovata.
- **Soluzione**: nessuna; da far giudicare all'utente.
- **Stato**: aperto
- **Date**: non indicate
- **Riferimenti**: `prove/1.6-home-enforcing.png`; PIANO.md Punto di ripresa (questioni aperte)
- **Fonti**: piano

### TOC-04 · Modalità desktop: comportamenti non verificati e limiti noti (barra, finestre aperte, tastiera Bluetooth, 2-in-1, laptop DeviceState, densità, RAM)
- **Sintomo**: da provare: comportamento della barra delle applicazioni; che cosa succede alle finestre aperte quando si stacca la tastiera; sfarfallio con una tastiera Bluetooth che si ricollega (il passaggio non scatta se il ricollegamento avviene in meno di circa 1,5 s). Limiti: sui convertibili 2-in-1 con tastiera rivoltata la tastiera interna è ignorata (provato solo in VM); lo stato `DeviceState` da portatile (cerniera/lid) NON è attivato (richiederebbe `device_state_configuration.xml`, che cambia rotazione e display su tutte le macchine); una tastiera interna non i8042 in modo tablet è ignorata dalle finestre ma non staccata, quindi la tastiera a schermo non compare; le finestre già aperte seguono il comportamento AOSP (se un'app a tutto schermo è in primo piano quando compaiono tastiera e mouse, le nuove aperture restano a tutto schermo fino alla home: regola `desktop-first-but-fullscreen-visible`); densità unica 160 dpi in QEMU (sui 600 dp di lato minimo il desktop non è ammesso: il pannello 1200x1920 va provato); la RAM del tablet è poca e `isLowRam` esclude il desktop (da verificare).
- **Dove**: AOSP 17, fase 4.5; QEMU, Chuwi.
- **Causa**: scelte di prodotto e comportamenti di AOSP; in parte non ancora provato.
- **Soluzione**: nessuna; "dispositivo a forma di portatile" da riprendere se un portatile reale non scatta.
- **Stato**: aperto (da provare) con limiti noti
- **Date**: 2026-11-27 / 2026-12-06
- **Riferimenti**: `FATTIBILITA.md` risposta f; `USO.md` sezione 5; device/desktop/LEGGIMI.md "Limiti noti"
- **Fonti**: documenti, leggimi

### TOC-05 · Freeform: feature non installata di default e nome di config inesistente
- **Sintomo**: senza `android.software.freeform_window_management` o `enable_freeform_support` il windowing mode freeform è rifiutato (`TaskDisplayArea.java:1322`, `ActivityTaskManagerService.java:927-931`); il file XML esiste ma nessun prodotto letto lo installa; `config_freeformWindowManagement` (nome della documentazione) non esiste nell'albero 17.
- **Dove**: AOSP 17
- **Causa**: configurazione di prodotto assente.
- **Soluzione**: installare il file feature `android.software.freeform_window_management.xml` e un RRO statico con `config_isDesktopModeSupported=true` e `config_canInternalDisplayHostDesktops=true`.
- **Stato**: aggirato
- **Date**: 2026-11-27
- **Riferimenti**: f-desktop.md Verifica punto 2
- **Fonti**: analisi
- **Vedi anche**: TOC-27

### TOC-06 · `wm set-display-windowing-mode` non basta; proprietà `persist.*` sovrascritte da `/data`
- **Sintomo**: `wm set-display-windowing-mode` agisce su `DisplayWindowSettings` (livello display), il controller lo può riscrivere; proprietà impostate da init prima di `load_persist_props` sono sovrascritte se `/data` ha un valore salvato; `config_*` non cambiano da proprietà.
- **Dove**: AOSP `WindowManagerService.java:8086-8114`, `property_service.cpp:1447-1462`
- **Causa**: livelli diversi tra WM e Shell; ordine di caricamento delle proprietà.
- **Soluzione**: usare il controller (`DesktopDisplayModeController.kt:79-83`), impostare le proprietà in `on load_persist_props_action` (`init.rc:720-730`, precede `zygote-start`).
- **Stato**: aggirato
- **Regola per altri dispositivi**: impostare `persist.*` in `on load_persist_props_action`, non prima.
- **Date**: 2026-11-27
- **Riferimenti**: f-desktop.md sezione 2, Verifica punti 2
- **Fonti**: analisi

### TOC-07 · Verso della rotazione del pannello (90 o 270) non ricavabile dai dati dichiarati
- **Sintomo**: possibile immagine capovolta su un pannello montato ruotato.
- **Dove**: Chuwi (da verificare), qualunque pannello montato ruotato.
- **Causa**: il verso (90 o 270) dipende da come è montato il pannello e non si ricava dai dati dichiarati; il valore predefinito 90 è un'ipotesi.
- **Soluzione**: se l'immagine è capovolta `androidboot.chuwi.rotazione=270`; per il verso del pannello `video=<connettore>:panel_orientation=right_side_up|left_side_up|upside_down`.
- **Stato**: aggirato (ipotesi da verificare sul Chuwi)
- **Regola per altri dispositivi**: per altri montaggi usare `androidboot.chuwi.rotazione=0|90|180|270` o il parametro `video=`.
- **Date**: non indicate
- **Riferimenti**: hal/schermo/LEGGIMI.md "Regole di scelta"
- **Fonti**: leggimi

### TOC-08 · Limiti di `chuwi-schermo-scelta`: hotplug, vkms, sepolicy e Android.bp non provati
- **Sintomo**: gli schermi collegati dopo l'avvio usano il valore scelto per il primario solo se interni; con `vkms` il servizio non vede nulla (160 e orientamento 0); le regole SELinux e `Android.bp` non sono provate da `prova-schermo.sh` finché i prodotti non contengono il servizio compilato.
- **Dove**: tutti i dispositivi; QEMU.
- **Causa**: ordine di avvio (il servizio gira in `init` prima di zygote, attende al più 6 s un connettore collegato e rilegge finché due letture di fila sono uguali); vkms è caricato dopo `init`.
- **Soluzione**: nessuna; serve una compilazione AOSP (`selinux_policy` e `chuwi-schermo-scelta` nel prodotto) per provare le regole.
- **Stato**: limite noto
- **Date**: non indicate
- **Riferimenti**: hal/schermo/LEGGIMI.md "Limiti noti"
- **Fonti**: leggimi

### TOC-09 · Tastiera che compare dopo la finestra di 10 s del servizio resta completa
- **Sintomo**: se la tastiera comparisse più tardi della finestra di 10 s Android la vedrebbe completa (si ripristina da sola al riavvio successivo dell'InputReader solo se il dispositivo viene ricreato).
- **Dove**: avvio (`chuwi-tastiera-scelta`).
- **Causa**: il servizio parte in `on init` e cerca la tastiera per al più 10 s; Android apre i dispositivi di ingresso diversi secondi dopo.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non indicate
- **Riferimenti**: device/tastiera/LEGGIMI.md "Tastiera a schermo"
- **Fonti**: leggimi

### TOC-10 · Esc / tasto indietro non chiude la finestra sulla radice del task in una scrivania freeform
- **Sintomo**: in modo finestre l'Esc o il tasto indietro vero sulla radice di un task non cambia l'attività né chiude la finestra; la prova dava NO.
- **Dove**: QEMU (la VM di prova ora parte a finestre); immagini nostre `tablet-22`/`tablet-23`.
- **Causa**: in una scrivania freeform "indietro" sulla radice del task è intercettato da WMShell (AOSP) e non fa nulla (comportamento di AOSP; era anche la prova, errata, a risultare NO).
- **Soluzione**: `prova-esc.sh` con Impostazioni a tutto schermo (`--windowingMode 1`), attesa fino a 10 s, stato pulito, tracce e controllo con il tasto indietro vero; prova corretta, `ESC: SI`. Decisione dell'utente (2026-12-06): in modo finestre si resta fedeli ad AOSP (indietro sulla radice non chiude; si chiude con la X).
- **Stato**: limite noto (comportamento AOSP accettato; aggirato nella prova)
- **Date**: 2026-12-06
- **Riferimenti**: 0e0277c, 55ae216; prova-esc.sh; storia-piano.md "2026-12-06, mattina"
- **Fonti**: git, storia

### TOC-11 · Sfondo fisso e nessuna app per cambiarlo
- **Sintomo**: lo sfondo non si cambia; la voce di Impostazioni non apre nulla (la voce "Wallpaper" è poi stata nascosta dall'overlay di Impostazioni).
- **Dove**: immagini del capitolo 1.
- **Causa**: nessuna app di scelta dello sfondo nell'immagine (manca il selettore di sfondi).
- **Soluzione**: nessuna (rifinitura rimandata, "lo scopo era avere uno scheletro funzionante").
- **Stato**: limite noto
- **Date**: 2026-11-29
- **Riferimenti**: PIANO.md Registro dei gate (1.5 giudizio), Punto di ripresa (rifiniture rimandate); device/app-base/LEGGIMI.md "Contenuto"
- **Fonti**: piano, leggimi

### TOC-12 · HAL luci di AOSP non scrive su sysfs: retroilluminazione che non cambia
- **Sintomo**: l'HAL `light` di AOSP (Rust, `lights.rs`) tiene lo stato in memoria e non accede a sysfs (0 occorrenze di `sys/class`), quindi la retroilluminazione non cambia. Zendroid ha 4 percorsi fissi (`intel_backlight`, `acpi_video0`, `lcd-backlight`): non generico.
- **Dove**: AOSP `hardware/interfaces/light/aidl/default`.; Chuwi (retroilluminazione `intel_backlight`)
- **Causa**: HAL di esempio. Il framework (`LocalDisplayAdapter.java:1882-1912`) usa la luminosità di SurfaceControl se il display la supporta, altrimenti la luce `LIGHT_ID_BACKLIGHT`: l'HAL luci serve solo se il compositore non espone la luminosità.
- **Soluzione**: HAL `light` nostro che sceglie il dispositivo in `/sys/class/backlight/*` (tipo `firmware`, poi `platform`, poi `raw`), legge `max_brightness`, scrive `brightness`, non pubblicizza BACKLIGHT se non c'è. Sul Chuwi la retroilluminazione è `intel_backlight`; luminosità regolabile (`USO.md`).
- **Stato**: aggirato (da scrivere secondo la fonte); TOC-19 (stesso problema, da `FATTIBILITA.md`) lo dava risolto: luminosità regolabile secondo `USO.md`
- **Regola per altri dispositivi**: scegliere il backlight in sysfs a runtime con priorità firmware/platform/raw.
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md sezione 6 e Verifica 10; `FATTIBILITA.md` risposta b; `USO.md`
- **Fonti**: analisi, documenti

### TOC-13 · Errore d'analisi: flag desktop "spenti" con `aosp_current` (smentito)
- **Sintomo**: la ricerca web aveva dedotto che con `aosp_current` i flag desktop restassero spenti e servisse `trunk_staging`.
- **Dove**: analisi 0.6f
- **Causa**: errore nostro: il controllo guardava solo `cp1a`/`cp2a`, non le cartelle ereditate (`bp2a`, `bp4a` ecc.): `enable_desktop_windowing_mode` e gli altri sono ENABLED, READ_ONLY.
- **Soluzione**: corretto: basta `aosp_current` senza `trunk_staging` (che aggiungerebbe ~136 flag, build meno stabile). I flag sono fissi alla compilazione; il dev option può solo forzare ON.
- **Stato**: risolto
- **Date**: 2026-11-27
- **Riferimenti**: f-desktop.md Verifica punto 1, Rischi
- **Fonti**: analisi

### TOC-14 · Il tasto Esc non fa "indietro" (in Android 17 viene consumato da `dispatchUnhandledKey`)
- **Sintomo**: con una tastiera fisica Esc non agisce come "indietro".
- **Dove**: tutti i dispositivi con tastiera (Android 17).; VM con RX 6800 (visto dall'utente via scrcpy)
- **Causa**: da sole le mappe `Generic.kcm`/`Virtual.kcm` con `key ESCAPE { base: fallback BACK }` non bastano: un Esc non gestito arriva a `InputManagerService.dispatchUnhandledKey`, che chiama prima `KeyGestureController.interceptUnhandledShortcuts`; per Esc senza modificatori quella esegue "chiudi i dialoghi di sistema" e consuma l'evento, così il ripiego della mappa non viene consultato.
- **Soluzione**: `device/tastiera` genera `Generic.kcm` e `Virtual.kcm` (in `/vendor/usr/keychars`) e patch `patch-aosp/tastiera/0001-frameworks-esc-indietro.patch` a frameworks/base (approvata dall'utente il 2026-11-29): Esc non gestito smette di chiudere i dialoghi e passa alla mappa, che lo trasforma in BACK. Scartata: mappare Esc su BACK in un layout (`Generic.kl`), perché le app non riceverebbero più ESCAPE. Un Esc gestito dall'app non diventa BACK. Prova: `script/prove/prova-esc.sh`. Comportamento con la patch (da TOC-23): Esc = indietro in Impostazioni; Alt+Esc = home; un'app che usa Esc lo riceve; Esc chiude notifiche e impostazioni rapide. Non provato: menu di spegnimento con Esc.
- **Stato**: risolto
- **Date**: 2026-11-29
- **Riferimenti**: grafica/LEGGIMI.md "Tasto Esc come 'indietro' (device/tastiera)"; device/tastiera/LEGGIMI.md; questione (n); `log/gate-1.6-ripetizione.log`; PIANO.md Registro dei gate (1.5 giudizio; Enforcing predefinito)
- **Fonti**: leggimi, piano

### TOC-15 · Pannello verticale di natura: l'immagine non viene ruotata in orizzontale (i915 dichiara sempre "Normal")
- **Sintomo**: il pannello DSI (800x1280, e 1200x1920) è verticale di natura, montato ruotato, ma l'immagine non è in orizzontale (seconda sessione: schermo sempre verticale e tocco sfasato). Il tablet usa anche l'accelerometro `NSA2513` (chip da217, driver `da280` IIO) per la rotazione automatica.
- **Dove**: Chuwi Hi10 X1 (sessione 2, 2026-12-03, registri `log/tablet/sessione-2-chiavetta/`); qualunque pannello interno verticale.
- **Causa**: il kernel può non dichiarare la proprietà DRM `panel orientation` o dichiararla "Normal" (i915 la espone sempre con valore Normal se non conosce il pannello); drm_hwcomposer la usa solo se diversa da Normal; `chuwi-schermo-scelta` non ruotava. (Debian usa `video=DSI-1:panel_orientation=right_side_up`.)
- **Soluzione**: (1) `chuwi-schermo-scelta` tratta il pannello verticale dichiarato Normal come non dichiarato e ripiega a 90 gradi (stesso verso di RIGHT_UP) con `ro.surface_flinger.primary_display_orientation` + `debug.sf.ignore_hwc_physical_display_orientation` (verificato in QEMU: `tab10-destra` e `tab10-normale` danno la stessa disposizione); assestamento dei connettori su tutte le schede; un pannello esterno verticale non si ruota; `androidboot.chuwi.rotazione=0|90|180|270` forza il valore; (2) voce del Chuwi nella tabella dei pannelli ruotati del kernel (`drm_panel_orientation_quirks.c`, match DMI, 800x1280, RIGHT_UP) via `kernel/patch/schermo/`; rotazione automatica con HAL sensori basato su IIO. Binario 2-J. Sessione 4: "tocco a posto".
- **Stato**: risolto (rotazione automatica nei versi giusti secondo `USO.md`; il verso 90/270 resta un'ipotesi, vedi scheda separata)
- **Regola per altri dispositivi**: lo schermo nativamente verticale richiede una rotazione di base; i pannelli verticali dichiarati "Normal" vanno trattati come non dichiarati (ripiego 90) e ruotati comunque; la densità dello schermo è un solo valore fissato all'avvio prima che parta la grafica.
- **Date**: 2026-11-25 / 2026-12-02 / 2026-12-03
- **Riferimenti**: 2bd40cf, 173f745; `ANALISI-TABLET.md` righe Schermo e Accelerometro; `FATTIBILITA.md` risposta f; `USO.md` sezione 5; hal/schermo/LEGGIMI.md "Che cosa c'e' di nuovo..." e "Regole di scelta"; `patch-aosp/tocco/`; storia-piano.md "Dopo la seconda sessione sul Chuwi (2026-12-03) — approvato", "Dove siamo (2026-12-03, sera)"
- **Fonti**: documenti, git, leggimi, storia

### TOC-16 · Il tocco non segue la rotazione di installazione del pannello (tocco sfasato, IDC per modello)
- **Sintomo**: tocco sfasato sui tablet orizzontali con pannello verticale di natura: un tocco in alto a sinistra finiva in `(1-y, x)`; funzionava solo con l'IDC specifico del Chuwi (`Vendor_1234_Product_abcd.idc`, un file per modello).
- **Dove**: Hi10 X1 (pannello DSI verticale, binario 2-E); trovato dalla prova in QEMU (2-E); AOSP `frameworks/native` (inputflinger) e `frameworks/base`.
- **Causa**: `DisplayDeviceInfo.width/height` (viewport, trasformazioni delle finestre, display logico) sono nell'orientamento "installato", cioè dritto, mentre un touchscreen riferisce nelle coordinate del suo pannello (verticale); InputReader compensava solo la rotazione logica e `touch.orientation` dell'IDC, uno per modello. In seconda sessione: il kernel dichiara il pannello "normale" e l'IDC ruotava il tocco di 90°.
- **Soluzione**: patch generica al framework (`patch-aosp/tocco/0001`, `0002`, binario 2-J, 5 file, nessun IDC): `0001` (frameworks/native) `DisplayViewport.installOrientation` sommato a `touch.orientation` in `TouchInputMapper` per i touchscreen DIRECT; `0002` (frameworks/base) `DisplayViewport.java`, `DisplayDevice.populateViewportLocked` (da `DisplayDeviceInfo.installOrientation`, che arriva da SurfaceFlinger) e JNI verso inputflinger. Scartato: un servizio che scrive un IDC per ogni dispositivo (un servizio vendor non può scrivere in `/data/system/devices/idc/` per data isolation di Treble; servirebbe policy `system_ext`, un file per touchscreen, ordine rispetto a system_server, nulla per i dispositivi a caldo). Il touchscreen USB è associato al display interno se esiste. `touch.orientation` dell'IDC resta come correzione ulteriore; opzione `--mostra-tocchi` per la diagnosi. Il piano (2026-12-03) lo dava prima come "limite noto, soluzione generica da decidere"; gate 2.5 poi superato ("funziona tutto" su `tablet-31`); sessione 4: "tocco a posto".
- **Stato**: risolto (un touchscreen non montato come il suo pannello, raro, ha ancora bisogno di `touch.orientation` nel suo IDC)
- **Regola per altri dispositivi**: i pannelli verticali di natura montati su tablet orizzontali non hanno più bisogno di un file IDC per modello; ogni touchscreen diretto (`INPUT_PROP_DIRECT`: USB HID, I2C-HID, Goodix, Silead, ISH) riceve la rotazione di installazione del display associato.
- **Date**: 2026-12-02 / 2026-12-03
- **Riferimenti**: difetti-di-terzi.md voce 4; hal/schermo/LEGGIMI.md "Il tocco (binario 2-J: generico, senza IDC per modello)"; patch-aosp/tocco/0001, 0002; PIANO.md Registro dei gate (Binario 2-E, 2.5); 2bd40cf, 173f745
- **Fonti**: analisi, git, leggimi, piano, storia

### TOC-17 · Con un monitor collegato il tocco del touchscreen USB finiva sul monitor
- **Sintomo**: un touchscreen USB era considerato "esterno" e, con un monitor collegato, il tocco finiva sul monitor.
- **Dove**: Chuwi (touchscreen su porta fissa 1-4) e tablet/2-in-1 con touch USB.
- **Causa**: un touchscreen su bus esterno per Android (USB, Bluetooth) veniva associato al display esterno.
- **Soluzione**: nella patch 0001 (frameworks/native) un touchscreen diretto va al display interno se esiste, all'esterno solo altrimenti; associazione per porta di input o `touch.displayId` dell'IDC se configurata. Un PC fisso senza pannello interno ricade sul caso esterno.
- **Stato**: risolto (limite: un monitor touch USB collegato a una macchina con pannello proprio va assegnato con `touch.displayId` o l'associazione di porta)
- **Date**: non indicate
- **Riferimenti**: hal/schermo/LEGGIMI.md "Il tocco"; patch-aosp/tocco/0001
- **Fonti**: leggimi

### TOC-18 · Densità dello schermo: senza `ro.sf.lcd_density` SurfaceFlinger usa 160; sotto i 600 dp taskbar e desktop scompaiono
- **Sintomo**: senza `ro.sf.lcd_density` SurfaceFlinger usa 160 e scrive un errore; sotto 600 dp di dimensione minima il taskbar desktop scompare e il desktop non è ammesso (`MIN_TABLET_WIDTH=600`, `WindowManagerProxy.java:75`; `:167` usa `>`, `:316` usa `>=`); `wm density` riavvia le app; `ro.sf.lcd_density` è scrivibile una sola volta; la densità interna è letta da SurfaceFlinger all'avvio.
- **Dove**: schermi interni, tutti i dispositivi; AOSP Launcher3QuickStep, SystemUI/WMShell; es. schermo 1920x1200 a 320 dpi = 960x600 dp (al limite).
- **Causa**: la proprietà è obbligatoria per lo schermo interno; soglie del framework.
- **Soluzione**: servizio `chuwi-schermo-scelta` (C, `schermo_scelta.c`) in `on init` prima dello zygote (DisplayMetrics la legge nel preload): dpi = pixel in larghezza / larghezza in pollici (`mm_width` del connettore DRM); se plausibili (70-800, assi non divergenti oltre il 35%) valore standard di Android più vicino ai dpi aumentati del 6% (120, 160, 213, 240, 280, 320, 360, 400, 420, 440, 480, 560, 640), minimo 160, restando chiaramente sopra 600 dp; con misure assenti o implausibili (virtio-gpu senza EDID, schermi di base) dalla risoluzione con ipotesi di lato corto di 800 dp; nessuno schermo: 160. Esempi: 10,1" 1200x1920 -> 240; 24" 1080p -> 160. Gli schermi esterni li calcola il framework. In alternativa valore fisso (`qemu.sf.lcd_density` da init in `early-init` o `ro.sf.lcd_density` in build.prop).
- **Stato**: risolto (gli schermi collegati dopo l'avvio usano il valore del primario solo se interni)
- **Regola per altri dispositivi**: la densità decide telefono/tablet/desktop per le app: restare sopra 600 dp; densità dai dati dichiarati dall'hardware (EDID/pannello), senza valori per modello.
- **Date**: 2026-11-27
- **Riferimenti**: f-desktop.md sezione 5 e Verifica "Altri punti"; hal/schermo/LEGGIMI.md "Che cosa c'e' di nuovo..." e "Regole di scelta"
- **Fonti**: analisi, leggimi

### TOC-19 · HAL luminosità: quello di AOSP non regola lo schermo
- **Unita a**: TOC-12 (stesso problema; dettagli nella scheda principale)

### TOC-20 · Tastiera a schermo nascosta o sempre presente sui tablet (la porta i8042 conta come tastiera fisica alfabetica)
- **Sintomo**: su un tablet senza tastiera Android nasconde LatinIME (tastiera a schermo; era fra i difetti aperti delle prime prove sul tablet, 2026-12-04, sessione 8, `tablet-10`). Dopo un primo rimedio la tastiera a schermo compariva sempre, anche con la tastiera fisica collegata (`tablet-12`, difetto dimenticato dall'utente nella nona sessione).
- **Dove**: Chuwi Hi10 X1; QEMU con chassis 30, 10, 31; tablet in generale (chassis_type 30 tablet e 32 staccabile).
- **Causa**: il kernel crea sempre la porta i8042 della tastiera (`AT Translated Set 2 keyboard`, `serio0`) anche su un tablet senza tastiera; Android la conta come tastiera fisica alfabetica (completa) e nasconde la tastiera a schermo. Nessun IDC può toglierle la qualità di "alfabetica" senza toglierle i caratteri. Il rimedio intermedio accendeva `show_ime_with_hard_keyboard`, che faceva comparire sempre la tastiera.
- **Soluzione**: servizio `chuwi-tastiera-scelta` (`tastiera_scelta.c`, binario T): legge `/sys/class/dmi/id/chassis_type`; su tablet (30/32) `vendor.chuwi.tastiera.tablet=1`; con `EVIOCGKEYCODE_V2`/`EVIOCSKEYCODE_V2` rimappa a `KEY_RESERVED` ogni scancode il cui keycode non è un "tasto di sistema" (lista bianca: accensione, sospensione/risveglio, volume, muto microfono, luminosità, cambio uscita video, multimediali, rotazione, home/indietro, radio); il kernel toglie dal bitmap il vecchio keycode; EventHub guarda `ALPHAKEY`; senza lettere il dispositivo è "tastiera non alfabetica". Passaggi: prima chassis 30/31/32 con la i8042 staccata e `show_ime_with_hard_keyboard` (revisione: chassis 31 tolto, scrittura ristretta all'etichetta `sysfs_chuwi_serio_i8042` / genfscon, niente scritture su tutto sysfs); poi `show_ime_with_hard_keyboard` tolto (778b071); infine (binario V) la i8042 resta collegata e "ridotta" ai soli tasti di sistema. Tastiere USB e Bluetooth non toccate; con una tastiera fisica collegata la tastiera a schermo sparisce (richiesta dell'utente del 2026-12-04). Ripiego: `androidboot.chuwi.tastiera=fisica|schermo`. Prova: `prova-tastiera-schermo.sh` (`TASTIERA SCHERMO: SI` con chassis 30, 10 e 31; tablet + tastiera USB). Sessione 10: "tastiera a schermo a posto" (a posto dal 2026-12-05).
- **Aggiornamento R-D6 (2026-12-08, `binario-D6-tastiera`)**: Hi10 Max (chassis 31, nessun `SW_TABLET_MODE`, tastiera del dock staccabile, porta i8042 sempre presente) restava con la i8042 completa: tastiera a schermo assente senza dock e modo finestre acceso con il solo mouse. Ora, sul chassis 31 senza `androidboot.chuwi.tastiera`, se c'è un touchscreen (nodo evdev `INPUT_PROP_DIRECT` con assi assoluti) e nessun interruttore, la i8042 parte "ridotta" in modo provvisorio (`vendor.chuwi.tastiera.provvisoria=1`) e il servizio resta in ascolto sul suo nodo: al primo `EV_MSC/MSC_SCAN` di uno scancode rimappato da lui (verificato in `atkbd.c` 7.3: `MSC_SCAN` parte anche per i keycode rimappati a `KEY_RESERVED`, che coincide con `ATKBD_KEY_UNKNOWN`) stacca e riattacca la porta e la tastiera torna completa; quel primo tasto si perde (costo accettato). I tasti di sistema in lista bianca non contano. Condizione "touchscreen" solo per il chassis 31: portatili (8, 9, 10...) con touchscreen restano com'erano (tastiera vera, il primo tasto perso sarebbe un danno senza vantaggio). Se compare un `SW_TABLET_MODE` dopo, la riduzione si annulla. Sepolicy: solo `EVIOCGPROP` ed `EVIOCGBIT(EV_ABS)` in più. Trappola di prova: il banco `avvio-qemu.sh` manda `sendkey shift` ogni 5 s in attesa dell'avvio, che è un tasto vero: il caso usa `QEMU_SVEGLIO=0`. Prova: `prova-tastiera-schermo.sh`, caso `convertibile-touch` (`virtio-multitouch-pci`); vedi `device/tastiera/LEGGIMI.md`.
- **Stato**: risolto (con più passaggi)
- **Regola per altri dispositivi**: chassis 30/32 = tablet; per le macchine tablet la i8042 non va contata come tastiera fisica; i portatili restano com'erano; convertibili (31) e portatili: la tastiera non si tocca; per un convertibile senza tastiera vera `androidboot.chuwi.tastiera=schermo`, per un tablet con tastiera vera su PS/2 `=fisica`; i convertibili con tastiera i8042 vera (chassis 31) devono mantenere la tastiera fisica.
- **Date**: 2026-12-04 / 2026-12-05
- **Riferimenti**: 67e19c3, 4af1833, 778b071, d286aef, 8cc5b7a, 861d8e4; `device/tastiera/`, device/tastiera/LEGGIMI.md "Tastiera a schermo"; `prova-tastiera-schermo.sh`, `log/prova-tastiera-schermo-2026-12-04-191647.log`, `-211245.log`; PIANO.md Registro dei gate (Gate di binario T), Capitolo 4 (4.1); storia-piano.md "Dopo l'ottava sessione (2026-12-04): tastiera a schermo e microfono", "Dove siamo (2026-12-04, 20:25)"
- **Fonti**: git, leggimi, piano, storia

### TOC-21 · Tasti del volume persi con la i8042 scollegata (Chuwi)
- **Sintomo**: con la soluzione precedente (binario T, `tablet-14`: porta i8042 scollegata) i tasti del volume non funzionavano più.
- **Dove**: Chuwi Hi10 X1, sessione 10, `tablet-14` (QEMU con la i8042 staccata).
- **Causa**: i tasti del volume del Chuwi arrivano dalla tastiera i8042 (`AT Translated Set 2 keyboard`, scancode `ae` -> `KEY_VOLUMEDOWN`, `b0` -> `KEY_VOLUMEUP`, misurato con `evtest` su Debian) perché il firmware li fa passare da lì.
- **Soluzione**: binario V: la porta resta collegata e la tastiera si "riduce" (rimappatura con `EVIOCSKEYCODE`: restano solo i tasti di sistema: volume, muto, accensione, luminosità); Android la vede come "tastiera non alfabetica"; sepolicy ristretta con etichetta dedicata alla i8042 (genfscon), niente scritture in sysfs. `TASTIERA SCHERMO: SI` con volume da PS/2 (`log/prova-tastiera-schermo-2026-12-04-233326.log`). Sessione 11: "tasti del volume a posto".
- **Stato**: risolto
- **Regola per altri dispositivi**: sui tablet non scollegare la i8042 (porta anche i tasti di sistema); si filtrano solo i tasti da scrittura. Rischio annotato: altri tablet potrebbero mandare dalla i8042 tasti utili diversi dal volume (per questo si tengono tutti i tasti "di sistema").
- **Date**: 2026-12-04
- **Riferimenti**: binario V; `chuwi-tastiera-scelta`; 861d8e4, 8cc5b7a; device/tastiera/LEGGIMI.md "Tastiera a schermo"; storia-piano.md "Dopo la decima sessione (2026-12-04, notte)", "Dove siamo (2026-12-05, 06:30)"
- **Fonti**: git, leggimi, storia

### TOC-22 · Convertibili 2-in-1: Android non fa nulla con `SW_TABLET_MODE` (tastiera interna e finestre)
- **Sintomo**: con la tastiera rivoltata di un convertibile Android non cambia comportamento: la tastiera interna va seguita (staccata/riattaccata) e, in modalità desktop, i dispositivi interni con la tastiera rivoltata non devono far passare alle finestre.
- **Dove**: convertibili (chassis 31 e simili: intel-vbtn, intel-hid, asus-wmi, ideapad-laptop, ...); Android 17 desktop windowing.
- **Causa**: Android da solo con `SW_TABLET_MODE` non fa nulla (lo legge solo `InputManagerService`, che lo passa ai listener; l'unico consumatore è `KeyboardUI`).
- **Soluzione**: (1) il servizio `chuwi-tastiera-scelta` resta residente (poll di `/dev/input` ogni secondo) su chassis diverso da 30/32 e segue l'interruttore: acceso -> stacca la porta serio `i8042 KBD port` (`bind_mode=manual`, `drvctl=none`); spento -> `bind_mode=auto`, `drvctl=rescan`; proprietà `vendor.chuwi.tastiera.rivoltata`; `sepolicy/genfs_contexts` (etichetta `sysfs_chuwi_serio_i8042`), tipo in `device/sepolicy/sysfs.te` (lo legge anche `chuwi-sospensione`); (2) nella patch desktop il controller si registra come listener (`InputManager.registerOnTabletModeChangedListener`, permesso `TABLET_MODE` di SystemUI): con la tastiera rivoltata i dispositivi INTERNI (`!isExternal()`) non contano; tastiera/mouse USB o Bluetooth continuano a contare. Prova: `script/prove/prova-finestre.sh` (caso g, uinput).
- **Stato**: risolto (provato con uinput in QEMU, non su un convertibile vero; limite: solo tastiere sulla porta i8042; una tastiera interna su I2C-HID/USB resta com'è e la tastiera a schermo non compare)
- **Regola per altri dispositivi**: sui convertibili stacca/riattacca la tastiera interna a seconda di `SW_TABLET_MODE`.
- **Date**: 2026-12-05
- **Riferimenti**: a1edf18; device/tastiera/LEGGIMI.md "Tastiera a schermo" (Convertibili, binario 4-E); device/desktop/LEGGIMI.md "Criteri del passaggio" e "Convertibili 2-in-1"
- **Fonti**: git, leggimi

### TOC-23 · Esc non torna indietro (mappa dei tasti di AOSP 17)
- **Unita a**: TOC-14 (stesso problema; dettagli nella scheda principale)

### TOC-24 · Launcher a schermo spento e risveglio (da riguardare sul tablet)
- **Sintomo**: questione (a): da riguardare sul tablet il launcher a schermo spento e il risveglio.
- **Dove**: Chuwi Hi10 X1 (sesta-ottava sessione).
- **Causa**: non riportata.
- **Soluzione**: nessuna modifica scritta; spegnimento automatico dello schermo e schermata di blocco funzionanti (questione chiusa); la sospensione vera della 3.6 resta da provare.
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: `analisi/storia-piano.md`; PIANO.md Registro dei gate (Prove sul tablet dei capitoli 3 e 4)
- **Fonti**: piano

### TOC-25 · Mouse semplice (senza touchpad) non fa scattare il desktop windowing
- **Sintomo**: con tastiera + mouse (senza touchpad) il PC parte a tutto schermo; collegando una tastiera fisica e un mouse non scatta il passaggio a finestre. `FEATURE_PC` non aiuta perché `disable_display_force_freeform_on_pc` è ENABLED (il display non nasce freeform); una tastiera Bluetooth sola non basta. Il comando proposto nella prima stesura per forzare le finestre non funziona (smentito dalla verifica).
- **Dove**: AOSP 17 (`DesktopDisplayModeController.kt:320-325`: `hasAnyTouchpadDevice` cerca `SOURCE_TOUCHPAD`; il mouse dichiara solo `MOUSE`), tutti i dispositivi.
- **Causa**: criterio di Android: il passaggio automatico richiede touchpad + tastiera fisica completa, schermo esterno o forma da portatile; di serie contava solo `SOURCE_TOUCHPAD`.
- **Soluzione**: patch `patch-aosp/desktop/0001-wmshell-finestre-mouse-modo-tablet.patch` (poche righe, `DesktopDisplayModeController.kt`): conta anche `SOURCE_MOUSE` (non virtuale). Un tablet USB tipo `usb-tablet` di QEMU non è un mouse per Android (`ROTARY_ENCODER`) e non fa scattare nulla. Uscita di sicurezza facoltativa: proprietà `persist.wm.debug.force_desktop_first_on_default_display_for_testing=true` (legabile al parametro kernel `androidboot.chuwi_mode=desktop`, tradotto da init in `on load_persist_props_action`). Servono due impostazioni di compilazione (schermo interno adatto alle finestre, modalità desktop supportata) e un file che dichiara il supporto alle finestre libere. Nell'uso: passaggio a finestre con tastiera + mouse/touchpad o schermo esterno, ritorno a tutto schermo dopo circa 1,5 s.
- **Stato**: risolto (provato in VM; sul Chuwi con tastiera e mouse Bluetooth non ancora provato)
- **Regola per altri dispositivi**: PC senza touchpad con mouse e tastiera ricadono nel caso "tablet" salvo la patch nostra per il mouse.
- **Date**: 2026-11-27
- **Riferimenti**: f-desktop.md Verdetto, Verifica punto 3; `FATTIBILITA.md` risposta f; `USO.md` sezione 5; device/desktop/LEGGIMI.md "Criteri del passaggio"; patch-aosp/desktop/0001
- **Fonti**: analisi, documenti, leggimi

### TOC-26 · Rimbalzo finestre/tutto schermo quando una tastiera o un mouse Bluetooth si riconnette
- **Sintomo**: una tastiera/mouse Bluetooth che si riconnette manda "rimosso" e "aggiunto" a pochi decimi di secondo e causerebbe passaggi spuri.
- **Dove**: Chuwi con periferiche Bluetooth.
- **Causa**: eventi di rimozione e aggiunta ravvicinati.
- **Soluzione**: nella patch il ritorno da finestre a tutto schermo aspetta 1,5 s (un solo Runnable in sospeso, annullato se le condizioni tornano); il passaggio a finestre è immediato. Confermato dall'utente il 2026-12-06.
- **Stato**: risolto (prova sul Chuwi con tastiera e mouse Bluetooth ancora da fare)
- **Date**: 2026-12-06
- **Riferimenti**: device/desktop/LEGGIMI.md "Criteri del passaggio" e "Decisioni dell'utente (2026-12-06)"
- **Fonti**: leggimi

### TOC-27 · SystemUI in crash loop senza la feature `freeform_window_management`
- **Sintomo**: SystemUI in crash in loop con "Can't create root task for unsupported windowingMode=5".
- **Dove**: QEMU, immagine con desktop windowing.
- **Causa**: senza la feature il Shell non può creare le scrivanie.
- **Soluzione**: `frammento-prodotto.mk` installa la feature `android.software.freeform_window_management` in `/vendor/etc/permissions/` (copiata da `frameworks/native/data/etc/`).
- **Stato**: risolto
- **Date**: non indicate
- **Riferimenti**: device/desktop/LEGGIMI.md "Cosa c'e'"
- **Fonti**: leggimi
- **Vedi anche**: TOC-05

### TOC-28 · Dispositivo USB Realtek `0bda:1100` scambiato per il touchscreen
- **Sintomo**: nella scansione compariva un dispositivo USB Realtek `0bda:1100` sospettato di essere il touchscreen.
- **Dove**: Chuwi Hi10 X1 con hub esterno collegato.
- **Causa**: appartiene all'hub esterno (sparisce scollegandolo); non è il touchscreen.
- **Soluzione**: identificato e scartato.
- **Stato**: risolto
- **Regola per altri dispositivi**: in una scansione con periferiche collegate, verificare quali dispositivi USB spariscono scollegandole prima di attribuirli al tablet.
- **Date**: 2026-11-27 (circa, insieme al chiarimento del touchscreen)
- **Riferimenti**: `ANALISI-TABLET.md`, "Punti aperti" 4
- **Fonti**: documenti

### TOC-29 · Tre tasti di navigazione a destra del centro a 1280x800 (e rialzati nella home a tutto schermo)
- **Sintomo**: a 1280x800 (160 dpi) i tasti indietro, home e recenti stanno fra x=900 e x=1040, cioè a destra del centro e lontani dal bordo; nella home a tutto schermo (solo tocco) stanno inoltre alla quota dell'icona del hotseat, quindi più in alto della barra delle finestre (`prove/1.6-home-enforcing.png`; confronto in `lavoro/4-H-rifiniture/schermate/nav-prima-*.png`).
- **Dove**: immagine Android, Launcher3QuickStep (taskbar), schermi larghi circa 1280 dp.
- **Causa**: non è un difetto di configurazione nostro ma il disegno standard di AOSP: lo schermo da 1280x800 a 160 dpi è classificato "tablet" (profilo 6_by_5 di `device_profiles.xml`, `inlineNavButtonsEndSpacing = taskbar_button_margin_6_5`) e in orizzontale quel valore è 219,6 dp (`quickstep/res/values-land/dimens.xml`): pensato per un pannello da 1600 dp, dove i tasti stanno a destra delle icone centrali. Con 1280 dp il margine è troppo grande. Nella home a tutto schermo (nessuna tastiera né mouse) la taskbar è nascosta e i tasti si allineano alla riga dell'hotseat di Launcher3 (taskbar di 56 dp, hotseat sopra), da cui la quota più alta. In QEMU con tastiera e mouse PS/2 il display passa a finestre e la barra è piena e a filo del bordo (tasti comunque a destra del centro).
- **Soluzione**: nessuna; decisione dell'utente (2026-12-08): i tasti restano come in AOSP. La proposta (overlay `chuwi_overlay_launcher`, margine `taskbar_button_margin_6_5` a 48 dp, tasti vicino al bordo destro; provata in QEMU) è stata tolta dal ramo (commit cfe4daf, poi rimossa); si può riprendere da lì.
- **Stato**: chiuso, resta il comportamento AOSP (decisione dell'utente)
- **Regola per altri dispositivi**: le dimensioni della taskbar di Launcher3 dipendono dal profilo scelto per larghezza e densità; con schermi diversi da quelli di riferimento di AOSP guardare `dumpsys activity service com.android.launcher3/com.android.quickstep.TouchInteractionService` (`inlineNavButtonsEndSpacingPx`).
- **Date**: 2026-12-08
- **Riferimenti**: `device/overlay-launcher/`; `prove/1.6-home-enforcing.png`
- **Fonti**: prova in QEMU (4-H6)

### TOC-30 · Barra di ricerca fissa nella fila in basso della home, non eliminabile
- **Sintomo**: nella home di Launcher3 compare sempre una pillola di ricerca sopra o accanto alle icone della fila in basso; senza servizi Google apre solo il browser e le impostazioni del launcher non permettono di toglierla (segnalata dall'utente sui due tablet con `amici-6`, R-A6; c'era anche prima).
- **Dove**: immagine Android, Launcher3QuickStep (`com.android.launcher3`), profilo tablet `6_by_5`.
- **Causa**: `Hotseat.java` crea sempre la vista con `QsbWidgetFactory.createView` (layout `qsb_container_hotseat.xml`, `OseWidgetView`); l'altezza viene da `qsb_widget_height` (63 dp), con `qsb_shadow_height` (6 dp) e `qsb_default_widget_height` (52 dp, barra di riserva). `DeviceProfile` e `HotseatProfileInitialValues.kt` prevedono già altezza 0 (`canQsbInline && qsbHeight > 0`; `qsbVisualHeight = qsbHeight - 2 * qsbShadowHeight`; altezza della fila = icone + `qsbSpace` + spazio sotto): con 0 la barra non occupa spazio. Nel profilo `6_by_5` `hotseatQsbSpace` non è dichiarato (vale 0), quindi non resta un vuoto sopra le icone.
- **Soluzione**: overlay statico `chuwi_overlay_launcher` (`device/overlay-launcher/`, `isStatic`, priorità 2, `targetPackage` `com.android.launcher3`, senza `targetName` perché Launcher3 non ha `<overlayable>`, come l'overlay vecchio di TOC-29) che porta a 0dp `qsb_widget_height`, `qsb_shadow_height` e `qsb_default_widget_height` (valori di default, valgono in ogni orientamento: Launcher3 non li ridefinisce in altre cartelle). Nessuna patch ad AOSP. Voce nell'elenco approvato dei pacchetti. Prova: `script/prove/prova-qsb.sh <prodotti>` (`QSB: SI/NO`).
- **Stato**: da provare in QEMU (prova scritta, non ancora lanciata)
- **Regola per altri dispositivi**: per togliere la barra di ricerca di Launcher3 senza toccare il codice basta azzerare con un overlay `qsb_widget_height`, `qsb_shadow_height` e `qsb_default_widget_height`; controllare con `dumpsys activity service com.android.launcher3/com.android.quickstep.TouchInteractionService` (`hotseatQsbHeight`) e con la foto della home che non resti uno spazio vuoto (profili con `hotseatQsbSpace` diverso da 0). Se serve un vuoto zero garantito, `NoOpQsbFactory` è il punto di patch.
- **Date**: 2026-12-08
- **Riferimenti**: `device/overlay-launcher/`; `script/prove/prova-qsb.sh`; `device/pacchetti/elenco-approvato.txt`; TOC-29
- **Fonti**: Launcher3 in `packages/apps/Launcher3` (Hotseat.java, DeviceProfile.java, HotseatProfileInitialValues.kt)

### TOC-31 · Firefox (e altre app) fissato di serie nella fila in basso della home
- **Sintomo**: alla prima accensione la home ha icone fissate nella fila in basso (hotseat), tra cui Firefox; richiesta dell'utente (R-F, F1): nessuna app fissata di serie, né in basso né sulla prima pagina.
- **Dove**: immagine Android, Launcher3QuickStep (`com.android.launcher3`), tutti i profili (su tablet `6_by_5`, `default_workspace_6x5`).
- **Causa**: la disposizione iniziale è `res/xml/default_workspace_<colonne>x<righe>.xml` (scelto da `defaultLayoutId` del grid-option in `device_profiles.xml`, letto da `ModelDbController.getDefaultLayoutParser`) e mette nella fila in basso posta, calendario, galleria, negozio, browser (`category.APP_BROWSER`, qui Firefox) e fotocamera, risolti sulle app presenti. Il meccanismo esterno (`createExternalLayoutParser`: restrizioni app, pacchetto del Play Store, `PARTNER_CUSTOMIZATION`) non è usato.
- **Soluzione**: lo stesso overlay statico `chuwi_overlay_launcher` (`device/overlay-launcher/res/xml/`) sostituisce tutti e sette i file `default_workspace_*.xml` con un `<favorites/>` vuoto (il profilo scelto dipende da dimensioni e densità dello schermo, quindi si coprono tutti). Un layout vuoto dà 0 elementi caricati, ma `ModelDbController.loadDefaultFavoritesIfNecessary` ricade su un altro layout solo se quello caricato era esterno: qui non lo è, quindi non c'è ricaduta. Firefox resta installato e browser predefinito (`config_defaultBrowser` non toccato), si apre dall'elenco delle app.
- **Stato**: da provare in QEMU (`script/prove/prova-schermata-vuota.sh`, non ancora lanciata). Rete anti-regressione (2026-12-12): la prova è nel catalogo di `collaudo.sh` (gate 4.7, solo sviluppo: usa adb, quindi NON APPLICABILE con prodotti amici) e prende adb dalla stessa build dei prodotti (`<out>/host/linux-x86/bin/adb`, come le prove sistemate in CMP-25)
- **Regola per altri dispositivi**: per svuotare la home di Launcher3 si sostituiscono con un overlay i `default_workspace_*.xml` di tutti i profili; verificare dal database (`content query` su `com.android.launcher3.settings/favorites`) e non solo dalla foto. Il database si crea solo al primo avvio con dati nuovi: su un `/data` già usato l'overlay non cambia le icone già salvate.
- **Date**: 2026-12-12
- **Riferimenti**: `device/overlay-launcher/`; `script/prove/prova-schermata-vuota.sh`; TOC-30
- **Fonti**: Launcher3 in `packages/apps/Launcher3` (ModelDbController.kt, DefaultLayoutParser.java, device_profiles.xml, default_workspace_6x5.xml); `PIANO.md` (R-F, F1)

## Wi-Fi

### WIF-01 · Wi-Fi instabile: cadute ogni 1-2 minuti, lentezza, Chromium "offline" (Beacon Request 802.11k, scansioni fuori canale)
- **Sintomo**: Wi-Fi collegato ma lento; Chromium ogni tanto mostra "offline"; subito dopo il collegamento internet non va; il collegamento cade ogni 1-2 minuti per perdita di beacon (`CTRL-EVENT-BEACON-LOSS`, `DISCONNECTED reason=4`) e la rete manca per circa 20 s. Le Beacon Request 802.11k del router fanno fare scansioni fuori canale, respinte dal kernel (`ret=-22`; 6 scansioni su 13 rifiutate). Alla sessione 10 (`tablet-14`) "di nuovo instabile".
- **Dove**: Chuwi Hi10 X1 (scheda Intel AX101, CNVi, `iwlwifi`, una sola antenna), sessioni 7-11 (`tablet-10`, `tablet-12`, `tablet-14`); sorgenti AOSP `external/wpa_supplicant_8`. Misure in `log/wifi-tablet-2026-12-04-172603/`, `-180551/`, `-195114`.
- **Causa**: comportamento di wpa_supplicant di AOSP verso le Beacon Request 802.11k, eseguite come scansioni attive fuori canale su una radio sola (misure A/B/C di `raccogli-wifi.sh`, 2026-12-04). Non provata del tutto come causa unica: lo stesso tablet con Debian (kernel 7.3, stesso firmware) ha 3 ore con 5 righe di beacon persi e nessuna caduta, quindi non è hardware né firmware ma come Android usa la scheda. Sospetto principale: scansioni fuori canale (Impostazioni Wi-Fi aperte scansionano ogni 10 s). Con Bluetooth spento 0 cadute e 0 missed beacons (un solo evento, non provato come causa); power save spento 0 cadute (misura corta). Smentite: paese non impostato (il driver Intel lo imposta a IT entro 1 s), validazione/ora (rete validata in ~4 s, NTP a posto), rete "a consumo". Sospetti non verificati: Bluetooth, ricevitore 2,4 GHz, chiavetta USB 3. Errore documentale: la scheda è una AX101, non AX201.
- **Soluzione**: patch `patch-aosp/wifi/0001` (wpa_supplicant dichiara solo il Beacon report a tabella e non esegue le Beacon Request 802.11k passive/attive del router) e overlay `device/overlay-wifi` (ServiceWifiResources: scansioni periodiche da collegati allungate a 60/120/300 s) in `tablet-11` e `tablet-12`; l'overlay Wi-Fi deve avere `targetName` WifiCustomization (senza, idmap2 non sovrappone nessuna risorsa: "no resources were overlaid"); strumento `script/prove/raccogli-wifi.sh`. Opzionale a bassa priorità: overlay `config_wifiUpdateCountryCodeFromScanResultGeneric` per i driver senza LAR. Dopo la patch l'utente riferisce "molto più stabile" (sessione 8, Impostazioni Wi-Fi chiuse); "di nuovo instabile" alla sessione 10; "nessuna lamentela riferita" alla sessione 11; stabile dal 2026-12-05 secondo PIANO.
- **Stato**: aperto (miglioramento da confermare: la prova di stabilità lunga non è conclusa, manca la misura formale per il gate). **Fonti discordi**: analisi, git, leggimi dicono "risolto" (patch applicata); piano dice "aggirato"; storia e documenti (USO.md, 2026-12-06, la più recente) dicono "aperto".
- **Regola per altri dispositivi**: con una sola radio/antenna rifiutare le Beacon Request 802.11k attive e allungare gli intervalli di scansione da collegati; le scansioni fuori canale (pagina Wi-Fi aperta, 802.11k) sono la prima causa da escludere; il codice paese non è da sospettare sulle schede con LAR; gli overlay devono avere `targetName`.
- **Date**: 2026-12-04 (misure e patch); 2026-12-05 (stabilità riferita); 2026-12-06 (USO.md)
- **Riferimenti**: difetti-di-terzi.md voce 2; `patch-aosp/wifi/0001`; `device/overlay-wifi`; `script/prove/raccogli-wifi.sh`; commit 5247d72, bf972af; USO.md sezione 5; storia-piano.md ("Dopo la settima sessione sul Chuwi (2026-12-04, sera)", "Dove siamo (2026-12-04, 18:06)", "(18:52)", "(20:25)", "(2026-12-05, 00:20)"); PIANO.md (Stato di avanzamento 3.1; Registro dei gate prove 3 e 4); log/wifi-tablet-2026-12-04-*
- **Fonti**: analisi, documenti, git, leggimi, piano, storia

### WIF-02 · Punto di accesso Wi-Fi: country code di SoftAP e chip non arriva (HAL Wi-Fi assente)
- **Sintomo**: senza HAL il SoftAP non riceve il country code (quello dello STA passa dal supplicant); si perdono statistiche del collegamento, filtri pacchetti, modalità chip simultanee, motivi di risveglio.
- **Dove**: AOSP 17 (Wi-Fi senza HAL specifico), `WifiNative.java:4550-4566` (`setApCountryCode`/`setChipCountryCode`).
- **Causa**: il country code di AP e chip passa dall'HAL; il nostro HAL generico dichiara non supportate le funzioni di chip.
- **Soluzione**: nessuna; uso non previsto. Da provare in QEMU; ripiego = libreria vendor generalizzata (lavoro maggiore).
- **Stato**: limite noto. **Fonti discordi**: analisi (2026-11-27) dice "aperto", documenti (2026-11-27, stessa data) dice "limite noto, uso non previsto".
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md sezione 1, Verifica 1, Rischi; FATTIBILITA.md risposta b
- **Fonti**: analisi, documenti

### WIF-03 · Funzioni di chip dell'HAL Wi-Fi non supportate (gscan, RTT, NAN, ...)
- **Sintomo**: nel registro `Failed to get chip capabilities from legacy HAL: NOT_SUPPORTED`.
- **Dove**: tutti.
- **Causa**: la nostra HAL generica dichiara "non supportate" le funzioni di chip.
- **Soluzione**: il framework le tollera; il messaggio è normale. Wi-Fi Aware non c'è.
- **Stato**: limite noto
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezione "Non fatto / limiti"
- **Fonti**: leggimi

### WIF-04 · Chip Wi-Fi con firmware mancante: nessuna interfaccia e Wi-Fi che non si accende
- **Sintomo**: nessuna interfaccia e Wi-Fi che non si accende (l'HAL aspetta 10 s e rinuncia).
- **Dove**: tutti.
- **Causa**: firmware (iwlwifi, ...) assente da `/vendor/firmware` (componente `moduli`).
- **Soluzione**: aggiungere il firmware al pacchetto del componente `moduli`.
- **Stato**: limite noto
- **Regola per altri dispositivi**: un chip senza firmware in `/vendor/firmware` non produce interfaccia.
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezione "Non fatto / limiti"
- **Fonti**: leggimi

### WIF-05 · Dieci firmware brcm con spazi nel nome esclusi dall'immagine
- **Sintomo**: 10 firmware brcm con spazi nel nome non sono inclusi nell'immagine.
- **Dove**: immagine nostra.
- **Causa**: spazi nel nome dei file (voce e3).
- **Soluzione**: esclusi; da mettere fra i limiti noti in `FATTIBILITA.md`.
- **Stato**: limite noto
- **Riferimenti**: `FATTIBILITA.md`; storia-piano.md: "Rifiniture rimandate"
- **Fonti**: storia

### WIF-06 · regulatory.db copiato due volte rischia conflitto di destinazione
- **Sintomo**: rischio: stessa destinazione `/vendor/firmware` se il componente `moduli` aggiungesse a sua volta `regulatory.db`.
- **Dove**: build.
- **Causa**: `regulatory.db` è copiato da `hal/wifi` in `/vendor/firmware`.
- **Soluzione**: una delle due copie va tolta se si duplica.
- **Stato**: limite noto
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezione "Non fatto / limiti"
- **Fonti**: leggimi

### WIF-07 · Nome dell'interfaccia Wi-Fi fisso a wlan0
- **Sintomo**: l'HAL usa la proprietà `wifi.interface` (`wlan0`, in `chuwiandroid_x86_64.mk`); se un driver chiamasse la sua unica interfaccia con un altro nome servirebbe cambiarla.
- **Dove**: tutti; con più schede Android usa la prima.
- **Causa**: il kernel chiama sempre `wlanN` le interfacce nl80211 (i nomi "wlp..." li darebbe solo udev, assente).
- **Soluzione**: nessuna; l'elenco delle interfacce per l'HAL non dipende dal nome.
- **Stato**: limite noto
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezione "Nome dell'interfaccia"
- **Fonti**: leggimi

### WIF-08 · Con cavo Ethernet attivo il Wi-Fi non si collega da solo
- **Sintomo**: `CMD_START_CONNECT but no requests`.
- **Dove**: QEMU/prova e dispositivi con Ethernet.
- **Causa**: comportamento standard di Android: con Ethernet attivo si usa quello.
- **Soluzione**: la prova toglie dalla vista di Android l'Ethernet di servizio della VM.
- **Stato**: limite noto
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezioni "Ethernet e Wi-Fi" e "Prova"
- **Fonti**: leggimi

### WIF-09 · Il Wi-Fi resta "non inizializzato" se cfg80211 non c'è alla partenza del system_server
- **Sintomo**: `Nl80211Proxy: Failed to send CTRL_CMD_GETFAMILY`; il Wi-Fi non si accende più fino al riavvio. Nelle prove in QEMU (rete di servizio isolata) cfg80211 e ccm non erano pronti prima del framework.
- **Dove**: tutti (nessuna scheda ancora comparsa: chiavetta Wi-Fi inserita dopo, driver lento); QEMU.
- **Causa**: il framework apre la famiglia netlink `nl80211` una volta sola alla partenza del system_server; con i driver Wi-Fi il modulo arriva per dipendenza ma non basta nel caso senza scheda all'avvio.
- **Soluzione**: `chuwi-wifi.rc` carica `cfg80211` in `post-fs-data`, prima dello zygote (cfg80211 e ccm caricati prima del framework, con opzione diagnostica per immagini senza cfg80211 all'avvio e regole SELinux per il caricamento dei moduli). Soluzione più pulita da decidere: `CONFIG_CFG80211=y` in `kernel/android.config` (la riga dell'rc diventerebbe inutile ma innocua).
- **Stato**: aggirato
- **Regola per altri dispositivi**: caricare `cfg80211` all'avvio indipendentemente dalla presenza di una scheda.
- **Date**: 2026-12-03
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezione "Moduli del kernel caricati all'avvio (due scoperte)"; commit 76c51c7, 7adf76c, bf187a1, 685d20b, 69e4105
- **Fonti**: git, leggimi

### WIF-10 · Wi-Fi non si accende con l'HAL Wi-Fi di AOSP e la sola libreria di ripiego (libwifi-hal-fallback)
- **Sintomo**: `init_wifi_vendor_hal_func_table` risponde NOT_SUPPORTED; log `Can not initialize the vendor function pointer table`, `Wifi HAL start failed`; anche con funzioni a stub `WifiLegacyHal::start()` fallisce in `wifi_initialize` ("Failed to retrieve global handle"); il Wi-Fi non si accende.
- **Dove**: AOSP, qualunque scheda con nl80211 (`hardware/interfaces/wifi/aidl/default/wifi_legacy_hal*.cpp`, `frameworks/opt/net/wifi/libwifi_hal`).
- **Causa**: senza `BOARD_WLAN_DEVICE` `libwifi-hal` usa `libwifi-hal-fallback` (`WIFI_ERROR_NOT_SUPPORTED` a tutto); i fornitori portano ognuno una propria libreria.
- **Soluzione**: libreria nostra `libwifi-hal-desktop` (`libwifi_hal_generica.cpp`, ~170 righe, non parla con il chip): attende fino a 10 s un'interfaccia senza fili, le elenca da `/sys/class/net/*/phy80211`, ciclo eventi fermabile; aggancio con `BOARD_WLAN_DEVICE := desktop` in `frammento-board.mk`. Idea iniziale dell'analisi (2026-11-27), poi superata: non dichiarare l'HAL `wifi` nel manifest (solo `wpa_supplicant`, `hostapd`, `wificond`, `wifi.interface=wlan0`, come GloDroid) con ripiego libreria vendor goldfish generalizzata.
- **Stato**: risolto
- **Regola per altri dispositivi**: la stessa libreria generica serve per qualunque scheda con driver nl80211 (Intel, Realtek, MediaTek, Atheros, Broadcom, ...); non mettere il servizio `wifi` senza una libreria vendor vera.
- **Date**: 2026-11-27 (analisi); implementazione successiva
- **Riferimenti**: b-hal.md sezione 1 e Verifica 1; hal/wifi/LEGGIMI.md, sezione "Strada scelta" (La libreria generica); commit 69e4105
- **Fonti**: analisi, leggimi, git

### WIF-11 · Wi-Fi senza reti: `iwlmvm` non viene mai caricato (`request_module` non funziona su Android; softdep)
- **Unita a**: KER-21 (stesso problema; dettagli nella scheda principale)

### WIF-12 · WPA2 non parte: "key addition failed" (modulo `ccm` non caricato)
- **Sintomo**: `key addition failed` e WPA2 non parte.
- **Dove**: tutte le schede (iwlwifi del Chuwi compreso).
- **Causa**: mac80211 alloca `ccm(aes)` per ogni chiave CCMP (WPA2), anche con i driver che cifrano in hardware; nel nostro kernel `CRYPTO_CCM` è un modulo e il caricamento automatico non funziona su Android.
- **Soluzione**: `chuwi-wifi.rc` carica `ccm` in `post-fs-data`; poi anche `softdep` di `mac80211` -> `pre: ccm` (riga dell'rc ridondante). Soluzione più pulita da decidere con chi tocca il kernel: `CONFIG_CRYPTO_CCM=y`.
- **Stato**: risolto
- **Regola per altri dispositivi**: servono `ccm` (e `cfg80211`) caricati prima del Wi-Fi su qualunque scheda.
- **Date**: 2026-12-03
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezioni "Moduli del kernel caricati all'avvio" e "Moduli che i driver chiedono con request_module (softdep)"; commit 76c51c7, 7adf76c, bf187a1
- **Fonti**: leggimi, git

### WIF-13 · Wi-Fi non si accende su schede senza P2P Device dedicato (Hi10 Max, Realtek RTL8851BE, `rtw89`)
- **Sintomo**: `rtw89_8851be` carica il firmware `rtw8851b_fw-1.bin` (0.29.41.5) e crea `wlan0`, ma accendendo il Wi-Fi `wpa_supplicant` parte e `addStaInterface` fallisce (`SupplicantStaIfaceHalAidlBase: Unable to add iface wlan0`, poi `ClientModeManager start failed`): Android rispegne il Wi-Fi in meno di 0,1 s. Con `amici-1` sull'Hi10 Max (nell'immagine c'erano driver e firmware Intel MTL, Realtek, MediaTek, Qualcomm) il Wi-Fi non si attivava, causa dapprima "ignota". Sul Hi10 X1 la stessa sequenza crea anche `p2p-dev-wlan0`.
- **Dove**: Chuwi Hi10 Max dell'amico (Meteor Lake, Realtek RTL8851BE, PCI 10EC:B851, scheda CW132M V2), chiavette `amici-1` e `amici-2`; riprodotto in QEMU con `mac80211_hwsim radios=3 support_p2p_device=0`; sorgenti AOSP `external/wpa_supplicant_8` (anche hostap a monte, da controllare). Vale per molte Realtek/MediaTek/Qualcomm.
- **Causa**: AOSP assume che il Wi-Fi Direct stia su un'interfaccia a parte `p2p-dev-<if>` (P2P_DEVICE), che `iwlwifi` dichiara e il supplicante crea da solo; `rtw89` ha P2P_CLIENT e P2P_GO ma non `NL80211_IFTYPE_P2P_DEVICE`: con l'interfaccia AIDL `wpa_supplicant_init_iface()` inizializzava il P2P sulla stessa `wlan0`, `AidlManager` la registrava come P2P (`isP2pIface`) e `addStaInterface("wlan0")` falliva con FAILURE_UNKNOWN, anche se wpa_supplicant scriveva "Added interface wlan0". Analisi da registri della scatola nera ("cause di Wi-Fi e rotazione"). In hi10max.md l'ipotesi iniziale era ASPM/clkreq di rtw89 su Intel recente, poi sostituita da questa.
- **Soluzione**: `patch-aosp/wifi/0002-wpa-supplicant-senza-p2p-device-wifi-normale.patch` (4 righe: con AIDL il P2P si inizializza solo su `p2p-dev-*`, mai sulla stazione), in main (W2). `p2p_disabled=1` in `wpa_supplicant_overlay.conf` non va bene perché spegnerebbe anche la creazione automatica di `p2p-dev-wlan0` sulle schede Intel. Prova: `prova-wifi.sh --senza-p2p-device` (e normale) a SI.
- **Stato**: risolto; Wi-Fi funzionante sull'hardware vero dell'amico, confermato con `amici-2` (2026-12-07). Limite: sulle schede senza P2P Device il Wi-Fi normale funziona ma il Wi-Fi Direct non è disponibile, anche se il sistema dichiara la funzione `wifi.direct` e i tentativi falliscono. (L'analisi del 2026-12-06 diceva "da confermare con amici-2": superata.)
- **Regola per altri dispositivi**: con driver Wi-Fi che non dichiarano `NL80211_IFTYPE_P2P_DEVICE` (molte Realtek/MediaTek/Qualcomm) il P2P va inizializzato solo su un'interfaccia `p2p-dev-*`; le schede senza P2P Device non devono bloccare l'accensione del Wi-Fi normale.
- **Date**: 2026-12-06 (correzione) / 2026-12-07 (conferma)
- **Riferimenti**: difetti-di-terzi.md voce 1; hi10max.md (registri scatola nera, Wi-Fi); hal/wifi/LEGGIMI.md, sezione "Schede senza P2P Device dedicato"; `patch-aosp/wifi/0002`; `prova-wifi.sh --senza-p2p-device`; commit 6d44d1c, 3b9d2ea, 45a1148, 058a1a9; PIANO.md: Punto di ripresa; storia-piano.md: "2026-12-06, notte — prova dell'amico e app Diagnostica", "Dove siamo (2026-12-07, tarda mattinata)"
- **Fonti**: analisi, git, leggimi, piano, storia

### WIF-14 · Wi-Fi scollegato di continuo e sospensione bloccata: WoWLAN con rtw89_8851be
- **Sintomo**: l'amico dice che il Wi-Fi "continua a disconnettersi". Nella cronaca Wi-Fi della scatola nera: beacon loss (CQM) a ogni risveglio, deauth del router con motivo 7 (Class 3 frame received from non-authenticated station), disconnessioni con motivo 2, 3 e 4 (inactivity). Nel kmsg: 112 `rtw89_8851be 0000:02:00.0: c2h reg timeout` (6 per ciclo, uno ogni ~6 s), 19 `Unknown wakeup reason 0`, `wiphy_resume [cfg80211] returns -110`, 20 cicli su 36 con "Some devices failed to suspend". Con il Wi-Fi scollegato (17:42-17:56) nessun timeout.
- **Dove**: `hal/wifi/etc/wpa_supplicant.conf` (installato in `/vendor/etc/wifi/wpa_supplicant.conf` da `hal/wifi/frammento-prodotto.mk`); Chuwi Hi10 Max dell'amico (RTL8851BE, `rtw89_8851be`), chiave `amici-5`, registri della scatola nera del 2026-12-08 17:00-18:35 (archivio `~/log-chiavetta-android-20261208.zip`).
- **Causa**: la riga `wowlan_triggers=magic_pkt`, copiata dal modello di AOSP (`external/wpa_supplicant_8/wpa_supplicant/wpa_supplicant_template.conf`), fa entrare la scheda in WoWLAN a ogni sospensione s2idle; il firmware 8851B non risponde ai comandi (c2h), la sospensione e la ripresa durano decine di secondi e il router ci scollega.
- **Soluzione**: riga tolta, con un commento al suo posto (ramo `binario-A5-wowlan`); `wowlan_disconnect_on_deinit=1` resta (innocuo). Nessun altro punto del ramo attiva WoWLAN.
- **Stato**: risolto: confermato sull'Hi10 Max con `amici-8` (scatola nera del 2026-12-09 12:29-16:20: 6 cicli s2idle col tasto, nessun `c2h`/timeout in sospensione, Wi-Fi riassociato ~4,4 s dopo ogni risveglio). Restano due errori del firmware in power save durante l'uso (vedi WIF-15)
- **Regola per altri dispositivi**: WoWLAN spento di serie: il risveglio dalla rete dipende dal firmware e su alcune schede (rtw89 8851BE) blocca ogni sospensione; Android si ricollega da solo al risveglio.
- **Date**: 2026-12-08
- **Riferimenti**: PIANO.md R-A5; WIF-13; SOS-01; SOS-08
- **Fonti**: registri, sorgenti

### WIF-15 · Hi10 Max: errori del firmware rtw89_8851be in power save (LPS) durante l'uso, recuperati da SER
- **Sintomo**: due episodi nella scatola nera di `amici-8` (2026-12-09 ~15:19 e ~15:57): `firmware failed to ack for leaving ps mode` / `entering ps mode`, `SER catches error: 0x4000`, `failed to leave lps state`, serie di `[ERR]fw PC`. Nessuna disconnessione registrata (wifi-001.txt) e l'utente non ha notato problemi.
- **Dove**: Chuwi Hi10 Max (RTL8851BE, `rtw89_8851be`), kernel 7.3, registro `max-amici8-log/chuwi-log/avvio-0001-20261209-122921` (kmsg-001.log:5110-5206, 5693-5699).
- **Causa**: firmware/driver Realtek nel risparmio energetico (LPS); il driver lo recupera da solo con il System Error Recovery. Non dipende da WoWLAN (WIF-14).
- **Soluzione**: nessuna per ora (innocuo). Se comparissero disconnessioni: `rtw89_core disable_ps_mode=1` (costa batteria) o firmware più recente.
- **Stato**: osservato, da tenere d'occhio
- **Regola per altri dispositivi**: con rtw89 gli errori LPS recuperati da SER senza disconnessione non richiedono interventi; intervenire solo se l'utente vede cadute.
- **Date**: 2026-12-09
- **Riferimenti**: WIF-14
- **Fonti**: registro

## Bluetooth

### BLU-01 · Microfono delle cuffie Bluetooth (HFP) spento; porte SCO e policy audio mancanti (binario H in sospeso)
- **Sintomo**: il microfono delle cuffie Bluetooth (HFP) è spento; l'audio di sistema non sa che esiste un microfono Bluetooth. Mancano `bluetooth.profile.hfp.ag.enabled=true`, `bluetooth.hfp.software_datapath.enabled=true`, `bluetooth.sco.managed_by_audio=true` (flag `sco_managed_by_audio` ENABLED in `cp2a` e `trunk_staging`, rilascio effettivo di `aosp_current` da confermare), e le porte SCO nel HAL audio (modulo bluetooth: `ModuleBluetoothBase.cpp:93-112`, configurazione interna senza SCO) e nella policy (`bluetooth_with_le_audio_policy_configuration_7_0.xml` non ha porte SCO; il nostro `device/primary_audio_policy_configuration.xml` neppure). I pulsanti delle cuffie e il toggle "Audio telefono" compariranno anche senza telefono (estetico). Cuffie ancora non provate: non sono arrivate.
- **Dove**: Chuwi Hi10 X1 (controller AX201) / ogni immagine; AOSP `hardware/interfaces/audio`, policy audio.
- **Causa**: in AOSP HFP dipende dalla telefonia ed è spento di default; porte SCO presenti solo nei file della policy "generica" con HAL primario; non c'è telefonia (Telecom parte comunque perché c'è il microfono, `HeadsetPhoneState` richiede solo che `TelephonyManager` e `SubscriptionManager` esistano).
- **Soluzione**: nessuna ancora (studio di fattibilità, nessun codice toccato). Decisione dell'utente (2026-12-05): con cuffie collegate tutto va su di loro in HFP/SCO (binario H, sospeso finché non arrivano le cuffie). Gate 3.2 (minimo): le tre proprietà in `hal/bluetooth/frammento-prodotto.mk`, patch al HAL audio con porte SCO, porte/rotte SCO nella policy, verifica a runtime che HFP parta senza telefonia e che `AUDIO: SI` resti verde. Proposto come passo successivo un servizio di sistema nostro (livello b) con cambio automatico A2DP/SCO. Gate dell'utente con cuffie vere: musica dalle cuffie, microfono in videochiamata, ritorno alla qualità normale a fine chiamata.
- **Stato**: aperto
- **Data**: 2026-12-05
- **Riferimenti**: h-audio-instradamento.md sezioni 1, 2, 5, Appendice; RELAZIONE-2026-12-05.md ("Punti aperti" 5); USO.md sezioni 5 e 7; storia-piano.md ("Cuffie Bluetooth con microfono, binario H (2026-12-05)", "Decisione dell'utente (2026-12-05): cuffie e microfono Bluetooth"); PIANO.md: Punto di ripresa, Capitolo 2 (binario H)
- **Fonti**: analisi, documenti, piano, storia

### BLU-02 · Adattatore Bluetooth AX201 non risponde dopo il riavvio da Android a Debian (`error -71`)
- **Sintomo**: dopo il riavvio da Android a Debian il chip Bluetooth AX201 (usb 1-10) non risponde più (`error -71`); anche Debian resta senza controller.
- **Dove**: Chuwi Hi10 X1, dopo la sessione 5.
- **Causa**: blocco del chip (ipotesi); legame con il nostro spegnimento da verificare. Non indicata altrove (rimanda a PIANO.md).
- **Soluzione**: ogni test Bluetooth sul tablet va fatto da avvio freddo (uno spegnimento completo lo risolve, speranza iniziale); nessuna correzione scritta. Il Bluetooth funzionava nelle sessioni successive.
- **Stato**: aggirato (avvio freddo). **Fonti discordi**: storia (2026-12-04) dice "aperto, esito non riportato"; analisi (2026-12-05, più recente) dice "aggirato".
- **Date**: 2026-12-04 / 2026-12-05
- **Riferimenti**: h-audio-instradamento.md sezione 2.3 Rischi 5; PIANO.md; storia-piano.md: "Dove siamo (2026-12-04, primo pomeriggio)"
- **Fonti**: analisi, storia

### BLU-03 · Android non passa al microfono Bluetooth in registrazione normale
- **Sintomo**: per registrazioni normali (sorgente "microfono", browser, registratore) usa il microfono del tablet; passa al microfono SCO solo se la strategia di comunicazione è già instradata su SCO (app che chiamano `setCommunicationDevice`, come le videochiamate); le preferenze per categoria o per preset (`MODIFY_AUDIO_ROUTING`) non aprono il canale SCO.
- **Dove**: AOSP `frameworks/av/services/audiopolicy/enginedefault/src/Engine.cpp:560-690`.
- **Causa**: regole del motore predefinito (il nostro prodotto non include `engineconfigurable`, perché non eredita `generic_system.mk`).
- **Soluzione**: documentare il limite; servizio di sistema nostro (livello b) che applica `setCommunicationDevice`, `setPreferredDevicesForStrategy`, `setPreferredDeviceForCapturePreset`.
- **Stato**: limite noto
- **Data**: 2026-12-05
- **Riferimenti**: h-audio-instradamento.md sezione 3
- **Fonti**: analisi

### BLU-04 · Bluetooth classico: A2DP di qualità e microfono HFP non insieme
- **Sintomo**: quando si apre il microfono le cuffie passano a un canale voce mono di qualità telefonica (8 o 16 kHz, mSBC dichiarato dal controller) anche per l'ascolto; la qualità dell'ascolto crolla; al termine il ritorno ad A2DP può richiedere qualche secondo.
- **Dove**: qualsiasi dispositivo con Bluetooth classico (vale anche su un Pixel).
- **Causa**: proprietà del Bluetooth, non di Android (IPOTESI: conoscenza generale).
- **Soluzione**: dichiarare il limite all'utente; politica C (cambio automatico) proposta.
- **Stato**: limite noto
- **Regola per altri dispositivi**: microfono Bluetooth classico = canale voce mono.
- **Data**: 2026-12-05
- **Riferimenti**: h-audio-instradamento.md sezioni 1, 4
- **Fonti**: analisi

### BLU-05 · LE Audio impossibile con l'Intel AX201 (nessuna funzione isocrona)
- **Sintomo**: `LE Read Local Supported Features` → `FF 59 00 08 00 00 00 00`: i bit 28-31 (CIS centrale/periferica, trasmettitore isocrono, ricevitore sincronizzato) sono tutti zero; lo stack Bluetooth di Android si ferma con "Controller reports no ISO support".
- **Dove**: tablet Chuwi (controller Intel AX201, HCI 5.2 revisione 0x30ca, Debian kernel 7.3.0); `bta/le_audio/client.cc:7394-7397`.
- **Causa**: firmware/controller senza supporto isocrono (misurato il 2026-12-05).
- **Soluzione**: nessuna sul controller; servirebbe un adattatore USB Bluetooth più recente con quei bit (ipotesi) e le proprietà `bluetooth.profile.bap.unicast.client.enabled` e collegate; la policy ha già le porte "BLE Headset In/Out".
- **Stato**: limite noto
- **Regola per altri dispositivi**: leggere i bit isocroni con `hcitool cmd 0x08 0x0003`; senza CIS/ISO LE Audio non parte.
- **Data**: 2026-12-05
- **Riferimenti**: h-audio-instradamento.md sezioni 1, 2.4, Appendice
- **Fonti**: analisi

### BLU-06 · Firmware Bluetooth mancante: adattatore inutilizzabile e Bluetooth "in accensione"
- **Sintomo**: in `dmesg` `Bluetooth: hciN: ... firmware ... failed`; il Bluetooth resta "in accensione".
- **Dove**: adattatori veri.
- **Causa**: firmware assente in `/vendor/firmware` (parametro `firmware_class.path`, pacchetto linux-firmware del componente `moduli`).
- **Soluzione**: aggiungere il file al pacchetto firmware (componente `moduli`), non toccare il Bluetooth.
- **Stato**: limite noto
- **Regola per altri dispositivi**: il firmware lo carica sempre il kernel dal pacchetto firmware; i driver restano a carico di ueventd per modalias, senza elenchi di modelli.
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Come il kernel carica i firmware"
- **Fonti**: leggimi

### BLU-07 · Bluetooth: più adattatori, scollegamento a caldo, accoppiamento e hardware vero non provati
- **Sintomo**: si usa solo il primo adattatore (indice più basso); scollegando l'adattatore a Bluetooth acceso le connessioni in corso cadono (lo stack riparte da solo e torna acceso al ricollegamento: provato); l'accoppiamento di tastiere, mouse e cuffie non è provato in QEMU (il controller simulato ha solo beacon BLE); firmware e controller non configurati non provati su adattatori veri (il Chuwi non è stato usato in quella fase).
- **Dove**: QEMU (root-canal), Chuwi Hi10 X1 (Intel USB 8087:0026, `btusb` + `btintel`) come riferimento.
- **Causa**: limiti dell'HAL e della prova.
- **Soluzione**: nessuna; da provare sul tablet.
- **Stato**: limite noto
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Limiti noti"
- **Fonti**: leggimi

### BLU-08 · Mouse Bluetooth abbinato ma inutilizzabile (profili Bluetooth spenti, HID host)
- **Sintomo**: mouse Bluetooth LE abbinato (BOND_BONDED) ma inutilizzabile; collegamento caduto dopo 4 s.
- **Dove**: Chuwi Hi10 X1, sessione 5 (quinta sessione); poi `tablet-9`.
- **Causa**: tutti i profili spenti (`HID_HOST, enabled=false`) perché mancavano le proprietà `bluetooth.profile.*.enabled`.
- **Soluzione**: commit 2fcd3e0, 2a23de7: profili HID host, A2DP source, AVRCP target, BAS client e GATT accesi (HFP AG escluso perché richiede la telefonia); `prova-bluetooth.sh` controllo 8 (profili davvero avviati nel dumpsys). Sessione 6/7: tastiera e mouse abbinati e usabili.
- **Stato**: risolto
- **Regola per altri dispositivi**: in AOSP servono le proprietà `bluetooth.profile.<profilo>.enabled` per ogni profilo da usare (HID host, A2DP source, AVRCP target, battery, GATT); l'abbinamento riesce anche con i profili spenti, quindi vanno controllati nel dumpsys.
- **Date**: 2026-12-04
- **Riferimenti**: commit 2fcd3e0, 2a23de7; `prova-bluetooth.sh`; storia-piano.md: "Dove siamo (2026-12-04, primo pomeriggio)"
- **Fonti**: git, storia

### BLU-09 · HAL Bluetooth di AOSP: abort dello stack dopo il riavvio del client (ALREADY_INITIALIZED)
- **Sintomo**: se il processo Bluetooth viene riavviato (succede a ogni errore dello stack) la volta dopo risponde `ALREADY_INITIALIZED` e lo stack si ferma con un `abort` (`hci_backend_aidl.cc: status == SUCCESS`) per sempre, fino al riavvio.
- **Dove**: QEMU; l'HAL AIDL di AOSP (`hardware/interfaces/bluetooth/aidl/default`) su un PC vero.
- **Causa**: l'HAL gira con zero thread binder e non sa mai che il client è morto.
- **Soluzione**: HAL nostro (`android.hardware.bluetooth-service.chuwi`, `overrides: ["android.hardware.bluetooth-service.default"]`) che parla con l'adattatore via canale utente del socket HCI di Linux (`HCI_CHANNEL_USER`): un `initialize` nuovo ferma quello in attesa e prende il posto di una sessione orfana; due thread binder per ricevere chiusura e notifica di morte del client anche durante l'attesa (client che si ripresenta, attesa limitata).
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Strada scelta"; commit a688f93, 44d36bd, 4971f43, baa866b
- **Fonti**: leggimi, git

### BLU-10 · HAL Bluetooth di AOSP: `initialize()` resta appeso senza adattatore
- **Sintomo**: se l'adattatore non c'è (ancora) `initialize()` resta appeso sul thread binder per sempre e non si può fermare; se dopo errori di apertura chiama la callback ma prosegue come se andasse bene.
- **Dove**: QEMU, PC senza adattatore o con adattatore che arriva dopo.
- **Causa**: difetto dell'HAL di AOSP.
- **Soluzione**: il nostro HAL si registra solo quando il kernel ha pronto un adattatore (senza adattatore lo stack resta in attesa del servizio, senza errori né riavvii, e parte da solo quando la chiavetta arriva); attesa dell'adattatore limitata (10 s, poi errore pulito) e annullabile; HAL con nome proprio (`.chuwi`, overrides).
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Strada scelta"; commit a688f93, 44d36bd, 4971f43, baa866b
- **Fonti**: leggimi, git

### BLU-11 · HAL Bluetooth di AOSP non vede i controller HCI_UNCONFIGURED
- **Sintomo**: un controller `HCI_UNCONFIGURED` (alcuni UART senza indirizzo pubblico) non viene mai visto.
- **Dove**: adattatori UART senza indirizzo pubblico; HAL AOSP.
- **Causa**: l'HAL aspetta solo i controller "configurati".
- **Soluzione**: il nostro HAL vede anche i controller non configurati (verificato sul sorgente del kernel e simulato in QEMU, non su adattatori veri).
- **Stato**: risolto (non provato su hardware vero)
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezioni "Strada scelta" e "Limiti noti"
- **Fonti**: leggimi

### BLU-12 · HAL Bluetooth di AOSP: ripiego cuttlefish (`/dev/hvc5`, reset) e abort su pacchetti inattesi
- **Sintomo**: ripiega su `/dev/hvc5` e fa un `reset` HCI "da cuttlefish/goldfish", valori che non c'entrano con un PC; fa `abort()` su pacchetti inattesi.
- **Dove**: PC/tablet con l'HAL di AOSP.
- **Causa**: HAL pensato per cuttlefish/goldfish.
- **Soluzione**: nostro HAL senza ripiego cuttlefish.
- **Stato**: risolto
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Strada scelta"
- **Fonti**: leggimi

### BLU-13 · Il canale utente HCI rifiuta l'apertura (EBUSY) mentre il kernel carica il firmware
- **Sintomo**: finché il setup del controller dura (flag `HCI_SETUP`/`HCI_CONFIG`) il canale utente rifiuta di aprirlo con `EBUSY`.
- **Dove**: adattatori veri (btintel, btrtl, btbcm, btmtk, ...); verificato sul sorgente del kernel, non su hardware.
- **Causa**: quando il driver registra l'adattatore il kernel lo accende ed esegue il setup (firmware compreso).
- **Soluzione**: l'HAL chiede al kernel l'elenco dei controller sul canale di controllo (`MGMT_OP_READ_INDEX_LIST`, `READ_UNCONF_INDEX_LIST`, ascolto di `INDEX_ADDED`): un controller compare solo a setup finito; se comunque `EBUSY`, riprova. I controller con `HCI_QUIRK_NON_PERSISTENT_SETUP` (MediaTek, Qualcomm) rifanno il setup a ogni apertura anche in modo utente.
- **Stato**: risolto (non provato su adattatori veri)
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Come il kernel carica i firmware (adattatori veri)"
- **Fonti**: leggimi

### BLU-14 · "Bluetooth Hardware Not Present": mancano le funzioni android.hardware.bluetooth
- **Sintomo**: `system_server` non avvia il servizio Bluetooth: "Bluetooth Hardware Not Present".
- **Dove**: immagine.
- **Causa**: mancano le funzioni `android.hardware.bluetooth` e `android.hardware.bluetooth_le`.
- **Soluzione**: dichiarate in `frammento-prodotto.mk`. Limite: sono sempre dichiarate (file permessi statico, come sui PC x86), quindi senza adattatore Impostazioni mostra l'interruttore ma l'accensione non finisce (resta "in accensione").
- **Stato**: risolto (con limite noto)
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezioni "Strada scelta" e "Limiti noti"
- **Fonti**: leggimi

### BLU-15 · L'HAL Bluetooth non apre il socket HCI senza il modulo `bluetooth`/rfkill (permessi e SELinux)
- **Sintomo**: l'HAL deve aprire il socket HCI e usa rfkill per sbloccare/bloccare la radio; senza il modulo e i permessi il Bluetooth non parte.
- **Dove**: tutti, anche senza adattatore; QEMU / immagine.
- **Causa**: il modulo `bluetooth` (con `rfkill`) deve esserci anche senza adattatore; `/dev/rfkill` ha bisogno dei permessi.
- **Soluzione**: `chuwi-bluetooth.rc` carica `bluetooth` a ogni avvio e imposta i permessi di `/dev/rfkill`; `file_contexts` e regole SELinux per rfkill, modprobe e proprietà LE Audio (`sepolicy/`).
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Strada scelta"; commit a688f93, 44d36bd, 4971f43, baa866b
- **Fonti**: leggimi, git

### BLU-16 · Bluetooth in ciclo sull'Hi10 Max: il chip RTL8851BU viene ri-registrato a ogni risveglio e l'HAL abortisce (754 crash in 3,5 ore)
- **Sintomo**: scatola nera dell'Hi10 Max (`amici-4`): a ogni risveglio da s2idle il kernel registra di nuovo il controller (hci0 e hci1 si alternano, firmware `rtl_bt/rtl8851bu_fw.bin` ricaricato 163 volte in `kmsg-002.log`, nessun "USB disconnect"); il nostro HAL riceve `fatal error reading from UART (Broken pipe)` e abortisce, lo stack scrive "The Bluetooth HAL died", init riavvia l'HAL, dopo ~3 s il tablet si riaddormenta: ciclo di ~6 s tutta la notte (754 crash dalle 00:04 alle 03:30), con probabile consumo di batteria.
- **Dove**: Chuwi Hi10 Max (combo Realtek RTL8851BE, Bluetooth USB 0bda:b850, `btusb` + `btrtl`); `hal/bluetooth/hal/BluetoothHci.cpp`; kernel `drivers/bluetooth/btusb.c`.
- **Causa**: due livelli. (1) Kernel: per i chip Realtek (`BTUSB_WAKEUP_AUTOSUSPEND`) `btusb_suspend()` fa, alla sospensione di sistema senza wakeup USB abilitato sul dispositivo, `udev->reset_resume = 1` perche' il chip perde il firmware; il log mostra `usb 3-10: reset full-speed USB device ... using xhci_hcd` a ogni risveglio; `btusb_driver` non ha `.reset_resume`, quindi il core USB scollega e riassocia l'interfaccia: nuovo `hciN`, nuovo setup con firmware. E' un comportamento voluto upstream, non un difetto del nostro kernel. (2) HAL: il kernel chiude il canale utente con EPIPE quando il controller sparisce, e `H4Protocol::OnDataReady()` di AOSP (`hardware/interfaces/bluetooth/hci/h4_protocol.cc`) su EPIPE chiama `LOG_ALWAYS_FATAL`.
- **Soluzione**: HAL: la lettura del canale e' nostra (`H4Sicuro::leggi`, pacchettizzatore di AOSP invariato); alla sparizione (EPIPE, fine del flusso o altro errore) l'HAL non abortisce, chiude in ordine (watcher fermo, descrittori chiusi, thread a parte) ed esce con codice 0. L'interfaccia AIDL non ha una callback "controller perso": il segnale previsto e' la morte del servizio (il death recipient dello stack, `hci_backend_aidl.cc`, termina lo stack, che `system_server` riavvia pulito, e il servizio, riavviato da init, si ri-registra solo quando il kernel ha un adattatore pronto, con qualunque indice: `service.cpp`). Niente abort ne' tombstone, niente busy-loop. Prova: `prova-bluetooth.sh`, punto 6b (controller che sparisce e ricompare 4 volte, anche in fretta). Ma l'HAL che chiude in ordine non basta: nei registri `amici-5` (Hi10 Max, 2026-12-08 17:00-18:35, 36 cicli) il reset USB c'e' ancora 32 volte, il firmware viene ricaricato 33 volte (5 `download fw command failed (-110)` e `tx timeout`), l'HAL chiude 22 volte e lo stack riparte con "Reason is CRASH" 23 volte. Kernel invariato (comportamento voluto upstream, `btusb.c` righe ~4452-4466 e ~4706-4719: `BTUSB_WAKEUP_AUTOSUSPEND`, `reset_resume = 1` se `device_may_wakeup(udev)` e' falso; con `power/wakeup` = enabled il dispositivo resta alimentato con remote wakeup e non si azzera). Correzione alla radice: `chuwi_sospensione` (`hal/sospensione/sospensione.c`, punto 2b, SOS-06) scrive `enabled` in `power/wakeup` del dispositivo USB di ogni controller `/sys/class/bluetooth/hciN` legato a `btusb` (genitore dell'interfaccia, criterio generico come ChromeOS), al boot e a ogni giro (hotplug); spento con `chuwi.bt_risveglio=0`; esito in `vendor.chuwi.sospensione.btrisveglio` (n. controller, `nessuno`, `non-supportato`, `spento`). SELinux: nessuna regola nuova (`/sys/devices/.*/power/wakeup` e' gia' `sysfs_chuwi_sospensione` con scrittura; lettura di sysfs gia' permessa; nessun neverallow toccato). Prova host: casi E1-E6 di `hal/sospensione/prova/prova-host.sh`. Effetto collaterale atteso: il Bluetooth puo' svegliare il tablet. Il risveglio del dispositivo USB si abilita solo per i controller Realtek (criterio da sysfs: `idVendor` 0bda o `manufacturer` Realtek; gli altri esito `non-realtek`), come deroga alla regola SOS-06 ("mouse e touch non svegliano"); gli avvisi nel registro compaiono solo al cambio di stato. Da verificare sul tablet: nessun risveglio spurio da Bluetooth (mouse, tastiera, telefono).
- **Stato**: HAL risolto (prova in QEMU, `BLUETOOTH: SI`, registri `log/prova-bluetooth-2026-12-08-130728/`); ri-registrazione al risveglio: risolto, confermato sull'Hi10 Max con `amici-8` (2026-12-09: `hci0: risveglio del dispositivo Bluetooth USB abilitato: .../usb3/3-10`, nessun reset/disconnect USB in 6 risvegli, nessun errore btusb/btrtl, nessun risveglio dovuto al Bluetooth)
- **Data**: 2026-12-08
- **Riferimenti**: hal/bluetooth/LEGGIMI.md (sezione "Sparizione del controller"); hal/sospensione/LEGGIMI.md; SOS-06; `lavoro/rapporti-amici/hi10max-20261208-scatola/kmsg-002.log`, `logcat-024.log`; BLU-09, BLU-07
- **Fonti**: kernel 7.3 `drivers/bluetooth/btusb.c` (`btusb_suspend`, `btusb_driver`), AOSP `h4_protocol.cc`, `hci_backend_aidl.cc`

## Audio

### AUD-01 · Cuffie con filo: uscita e microfono delle cuffie non gestiti dalla policy, non confermati
- **Sintomo**: altoparlanti, video con audio e microfono incorporato funzionano; le cuffie con filo (jack 0x15, microfono cuffie 0x18) non sono ancora confermate. Android continuava a presentare "Built-In Mic" come ingresso anche a cuffie inserite (il suono che arriva è quello del pin scelto dal kernel); mancava il passaggio dell'uscita agli auricolari (dispositivi cuffie assenti nella policy).
- **Dove**: Chuwi Hi10 X1 (jack con rilevamento; il passaggio fisico lo fa il kernel col modo "auto-mute"/"auto-mic" del driver HDA generico, per questo non c'è "Input Source").
- **Causa**: la policy audio non aveva i dispositivi `Wired Headset`/`Wired Headphones`/`Wired Headset Mic` e nessuno segnalava l'inserimento del jack ad Android.
- **Soluzione** (R-A11, 2026-12-11): (1) `device/primary_audio_policy_configuration.xml`: dispositivi esterni `Wired Headset`, `Wired Headphones` (uscita) e `Wired Headset Mic` (ingresso, stereo 44100/48000 come gli altri ingressi) con le rotte verso gli stessi mixPort; la scheda ALSA resta quella scelta dall'HAL (AUD-02). (2) Overlay `device/overlay-sistema`: `config_useDevInputEventForAudioJack=true`, cioè `WiredAccessoryManager` di AOSP legge gli eventi input `SW_HEADPHONE_INSERT`/`SW_MICROPHONE_INSERT`/`SW_LINEOUT_INSERT` (il driver HDA generico li crea con `CONFIG_SND_JACK_INPUT_DEV=y`, già nel kernel) e collega/scollega i dispositivi nella policy. (3) Patch audio `0006` (`ModulePrimary::populateConnectedDevicePort`): senza, `connectExternalDevice` falliva con -38 ("module implementation must override 'populateConnectedDevicePort'") e la policy non collegava le cuffie; ora accetta i dispositivi esterni analogici (profili statici, stessa scheda ALSA). Nessun servizio nostro, nessuna regola SELinux. Provato in QEMU solo in simulazione (`hal/audio/prova-jack.sh`, dispositivo uinput); il rilevamento vero e il suono sulle cuffie vanno provati sul tablet (istruzioni in `script/prove/collaudo-manuale.md`, gate 3.3). Se sul tablet il jack non arrivasse come evento input ma come controllo ALSA "Headphone Jack", servirebbe un ripiego (da valutare allora). Limite: se la scheda scelta non ha cattura, il microfono delle cuffie (`IN_HEADSET`) non viene tolto da `pruneUnavailablePrimaryPorts` (toglie solo il microfono interno): caso mai visto su un PC con jack.
- **Stato**: risolto (confermato sul tablet dall'utente il 2026-12-12, versione 1.0: le cuffie con filo funzionano)
- **Date**: 2026-12-04 / 2026-12-06 / 2026-12-11 / 2026-12-12
- **Riferimenti**: USO.md sezioni 5 e 7; hal/audio/LEGGIMI.md, sezioni "Configurazione audio", "Cuffie con jack" e "Microfono (binario M)"; storia-piano.md ("Dove siamo (2026-12-04, 20:25)"); PIANO.md "Cuffie USB-C e jack (R-A11)"; AUD-22
- **Fonti**: documenti, leggimi, piano, storia, git

### AUD-02 · Uscita audio fissa su scheda ALSA 0 dispositivo 0: scelta automatica non fatta
- **Sintomo**: nell'HAL audio di AOSP scheda e dispositivo ALSA erano fissi nel codice (`kAlsaCard = 0`, `kAlsaDevice = 0`); su un PC dove la scheda 0 è l'HDMI della GPU l'audio non esce dall'altoparlante (effetto su altre macchine dedotto); l'indirizzo è diverso da `CARD_x_DEV_y` del policy XML, che il mixer non legge. La policy offriva sempre il microfono interno, anche con una scheda senza cattura.
- **Dove**: AOSP `hardware/interfaces/audio/aidl/default/primary/PrimaryMixer.h:27-28`, `include/core-impl/StreamPrimary.h:61-62`, `primary/StreamPrimary.cpp:181,189`; Chuwi Hi10 X1.
- **Causa**: valori fissi nel codice; scelta di semplicità del passo 3.3-a (disposizione tipica PC).
- **Soluzione**: lavoro R-D4 (decisione D4 dell'utente, 2026-12-08: niente XML generato, scelta dentro l'HAL), patch audio `0005-hal-audio-scheda-alsa-scelta-all-avvio` (nuovi `primary/AlsaSelection.{h,cpp}`, 5 file toccati). La policy resta unica e fissa (sovrainsieme Speaker + Built-In Mic, XML invariato); all'avvio l'HAL legge `/proc/asound` e sceglie: (1) schede escluse USB (hanno il modulo `usb`), Loopback, PC-Speaker, Dummy; (2) PCM di riproduzione HDMI/DisplayPort/DP/iDisp mai come altoparlante, una scheda senza altro PCM di riproduzione non è candidata; (3) fra le candidate prima HDA/SOF, poi il numero più basso; nel PCM "Analog" prima di "Alt Analog", altri, "Digital"/SPDIF; (4) cattura = primo PCM di cattura della stessa scheda, se manca `pruneUnavailablePrimaryPorts` toglie dal modulo la porta Built-In Mic, le rotte e gli ingressi collegati (audioserver prende le porte dall'HAL: `AudioFlinger::getAudioPolicyConfig`, non dall'XML); (5) nessun candidato: 0/0 come prima, policy intatta, avviso nel registro. Il probe HDA è differito (AUD-12): se al primo giro non c'è un candidato l'HAL riprova ogni 100 ms fino a 3 s, solo all'avvio e prima di creare i moduli (i flussi non attendono mai). Esito in `vendor.chuwi.audio.scheda` = `<scheda>:<dev riproduzione>:<dev cattura>[:ripiego]` (`-1` = nessuna cattura), scrivibile da `hal_audio_default` con una sola regola `set_prop` sulla proprietà già `vendor_public_prop`; `proc_asound` era già leggibile da `hal_audio`. L'indirizzo esplicito `CARD_x_DEV_y` resta prioritario. Provato in QEMU con `hal/audio/prova-scelta-scheda.sh` (5 scenari, tono sul wav della scheda scelta, nessun avc): base 0:0:0 con microfono; solo riproduzione 0:0:-1 senza microfono (0 voci "Built-In Mic" in `dumpsys media.audio_policy`); analogica come scheda 1 (`snd_hda_intel.index=1`) 1:0:0; scheda USB come 0 e HDA come 1 → 1:0:0; due HDA → la più bassa. Non provati in QEMU (nessun codec HDMI virtuale): i nomi HDMI/DP/iDisp (regola scritta sui nomi di HDA e SOF, da confermare su una macchina vera con HDMI prima dell'analogica); schede ASoC non HDA/SOF (candidate dopo le HDA/SOF).
- **Copertura con scheda USB all'avvio** (R-A11, rete anti-regressione, 2026-12-11): nello scenario `usb-prima` di `prova-scelta-scheda.sh` (HDA come scheda 1, usb-audio collegata all'avvio, che prende la scheda 0) la scelta interna deve restare 1:0:0 E il tono di `ProvaAudio` deve uscire davvero sulla scheda USB: `prova-audio.sh` con `PROVA_AUDIO_TONO=usb` misura il wav di usb-audio (segnaposto `@WAVUSB@` nei dispositivi QEMU: non silenzio, circa 440 Hz). Prima si controllava solo la scelta 1:0:0 e il suono verso la USB era dato per scontato.
- **Stato**: risolto (da confermare sui due tablet; limiti: SOF con topologie e UCM, vedi AUD-03)
- **Regola per altri dispositivi**: non fidarsi della scheda 0; la scelta si fa a ogni avvio dentro l'HAL, con la policy fissa come sovrainsieme.
- **Date**: 2026-11-27 / 2026-12-04 / 2026-12-08
- **Riferimenti**: b-hal.md sezione 3 e Verifica 3; FATTIBILITA.md risposta b e "Cosa va costruito"; hal/audio/LEGGIMI.md, sezioni "Configurazione audio" e "Microfono (binario M)"; PIANO.md: 3.3-a e "Riconoscimento hardware: lavori D1-D6"; `patch-aosp/audio/0005`; `hal/audio/prova-scelta-scheda.sh`
- **Fonti**: analisi, documenti, leggimi, piano, git
- **Vedi anche**: AUD-11, AUD-12, AUD-21

### AUD-03 · Audio su portatili con DSP (SOF): topologie e UCM non gestiti, punto più debole
- **Sintomo**: su portatili con DSP SOF servono topologie e UCM che l'HAL non conosce; l'audio è il punto debole: bene le schede HDA semplici, lavoro modello per modello sui portatili con DSP.
- **Dove**: HAL audio AOSP (tinyalsa); dispositivi diversi dal Chuwi (che ha HDA semplice senza DSP).
- **Causa**: elaborazione audio dedicata (DSP); l'HAL non copre i casi SOF.
- **Soluzione**: nessuna generica (fuori dalla ricerca); la patch del modulo primary va tenuta a ogni aggiornamento AOSP.
- **Stato**: limite noto
- **Regola per altri dispositivi**: i dispositivi con DSP SOF non sono coperti dall'HAL generico; un dispositivo con DSP richiede un adattamento a parte.
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md sezione 3 (Certezza) e Rischi; FATTIBILITA.md, "Cosa va costruito" e "Limiti noti" (Parti legate al modello)
- **Fonti**: analisi, documenti

### AUD-04 · Voce `reale-colpo` di `MICROFONO BROWSER` sempre NO
- **Sintomo**: `prova-microfono-browser.sh` dà NO per la voce `reale-colpo`; le altre quattro voci sono SI.
- **Dove**: QEMU (prove di regressione M10).
- **Causa**: non trovata (la fonte lo dice "già atteso e noto", senza spiegazione).
- **Soluzione**: nessuna
- **Stato**: limite noto
- **Data**: 2026-12-05
- **Riferimenti**: `RELAZIONE-2026-12-05.md`, tabella prove e "Punti aperti" 4; `log/m10-regr-prova-microfono-browser.txt`
- **Fonti**: documenti

### AUD-05 · Una policy audio sbagliata può bloccare `audioserver` all'avvio
- **Sintomo**: sbagliare una porta o una rotta nella policy può bloccare `audioserver` all'avvio (già successo in passato, come ricorda il commento di `audio_policy_configuration.xml`).
- **Dove**: policy audio nostra.
- **Causa**: configurazione fragile.
- **Soluzione**: la prova `AUDIO: SI` deve restare verde dopo ogni modifica.
- **Stato**: limite noto
- **Data**: 2026-12-05
- **Riferimenti**: h-audio-instradamento.md sezione 2.3 Rischi 2
- **Fonti**: analisi

### AUD-06 · Il controllo fine dell'instradamento audio richiede permessi di sistema
- **Sintomo**: instradamento per categoria, per app e mixer (`setPreferredDeviceForStrategy`, `AudioPolicy`/`AudioMix`, `setPreferredDeviceForCapturePreset`) sono riservati ad app con `MODIFY_AUDIO_ROUTING` (`signature|privileged|role`); la scelta per app non è un dato che Android conservi; i miscelatori dinamici aggiungono latenza; per mescolare due microfoni serve un'app o un modulo nostro; uscite simultanee con sfasamento probabile 100-250 ms (ipotesi).
- **Dove**: AOSP `AudioManager.java`, `AndroidManifest.xml`.
- **Causa**: API di sistema.
- **Soluzione**: app di sistema invisibile firmata con la chiave della piattaforma (livello b, consigliata); motore configurabile (a) e mixer di ingresso sconsigliati.
- **Stato**: limite noto
- **Data**: 2026-12-05
- **Riferimenti**: h-audio-instradamento.md sezioni 3.4, 4
- **Fonti**: analisi

### AUD-07 · Effetti audio di AOSP (cancellazione d'eco AEC, soppressione del rumore NS) agganciati alla sorgente "comunicazione vocale": tolti dall'immagine
- **Sintomo**: voce spezzettata da micro-interruzioni nelle registrazioni da Chromium (WhatsApp Web); la voce registrata in comunicazione passa dagli effetti software di AOSP.
- **Dove**: Chuwi Hi10 X1, sessione 12 (`tablet-16`); scatola nera `log/scatola-nera-20261205-0721/`; contesto: microfono che registra solo rumore (vedi scatola nera).
- **Causa**: ipotesi principale, "da verificare": Chromium registra in `IN_COMMUNICATION`, Android vi aggancia `Acoustic Echo Canceler` e `Noise Suppression`. In QEMU il difetto non si riproduce (tutte le vie con correlazione 0,99). Non era la causa unica del difetto da browser (che si chiude con "mezzo orologio").
- **Soluzione**: `device/audio_effects_config.xml` = copia AOSP senza AEC/NS e con `<preprocess>` vuoto, al posto di `audio_effects.mk` (commit 0b25a7e); Segnalibro con terza registrazione `app-comunicazione.wav`; `prova-microfono-voce.sh` (frase con flite sulla scheda Loopback). `tablet-17`: le tre registrazioni del Segnalibro "si sentono bene", la nota di WhatsApp Web no. Rifiuto SELinux comparso in QEMU (`hal_audio_default` → `hal_audio_default`, binder) solo con gli effetti: sparito dopo la correzione. Rischio annotato: senza AEC della piattaforma un'app senza la sua in vivavoce potrebbe sentire eco.
- **Stato**: aggirato (rimozione effettuata; il difetto da browser si chiude con altra causa)
- **Regola per altri dispositivi**: togliere gli effetti AEC e NS dalla configurazione di AOSP.
- **Date**: 2026-12-05
- **Riferimenti**: commit 0b25a7e; `script/prove/prova-microfono-voce.sh`; hal/audio/LEGGIMI.md, sezione "Microfono (binario M)" (prova con voce vera) e tabella "File"; storia-piano.md: "Dopo la dodicesima sessione (2026-12-05): microfono, binario M4"
- **Fonti**: leggimi, storia, git

### AUD-08 · Colpo iniziale del microfono digitale aperto a freddo (filtro d'apertura, binario M5)
- **Sintomo**: nelle prove in QEMU con tutta l'elaborazione WebRTC accesa la catena crolla (corr 0,02, 14-19 cali, guadagno ±17 dB) a causa del colpo del microfono digitale acceso a freddo (164-328 ms saturi più coda di continua); fischio a 20 kHz nel silenzio (presente anche su Debian) innocuo.
- **Dove**: QEMU (colpo iniettato); sul tablet il filtro non è mai scattato fino alla sessione 14, poi è scattato (618 ms) nelle sessioni 16-17.
- **Causa**: microfono digitale acceso a freddo (su Debian non succede perché il microfono resta acceso fra una registrazione e l'altra).
- **Soluzione**: M5: filtro d'apertura nell'HAL (`InputOpenFilter.h` nella patch 0001: passa-alto 20 Hz sempre attivo, silenzio finché dura il colpo, al massimo 1 s, poi dissolvenza 20 ms); `FILTRO APERTURA: SI`; `tablet-18`. Sul tablet però "il filtro d'apertura di M5 non è mai intervenuto" (sessione 14): non toccava la causa del difetto udito da browser; tenuto come innocuo passa-alto.
- **Stato**: aggirato (filtro presente, ma non era la causa del difetto udito)
- **Date**: 2026-12-05
- **Riferimenti**: `InputOpenFilter.h`, `patch-aosp/audio/0001`; `log/prova-microfono-browser-completa.out`; commit 8d2c0fc, 3ae81c1; storia-piano.md: "Dopo la tredicesima sessione (2026-12-05): microfono nel browser, binario M5", "Dopo la quattordicesima sessione ... M6"
- **Fonti**: storia, git

### AUD-09 · Servizio in secondo piano riceve solo silenzio dal microfono
- **Sintomo**: un servizio in secondo piano riceverebbe dal microfono solo silenzio.
- **Dove**: Android (app Segnalibro, scatola nera).
- **Causa**: restrizione di Android sull'accesso al microfono da servizi in background.
- **Soluzione**: `SegnalibroActivity` visibile registra le tre prese; il passaggio app -> servizio è un marcatore nel logcat letto dal servizio (nessuna regola SELinux in più); permesso del microfono dato da `default-permissions-org.chuwiandroid.scatolanera.xml`.
- **Stato**: aggirato
- **Riferimenti**: app/scatola-nera/LEGGIMI.md, sezione "Segnalibro"
- **Fonti**: leggimi

### AUD-10 · Audio: scheda HDA non nasce, "snd_hda_intel: Cannot probe codecs, giving up"
- **Sintomo**: sul tablet scheda audio inesistente, audio nel vuoto; il kernel scrive `snd_hda_intel: Cannot probe codecs, giving up` a 8,7 s, la scheda non nasce.
- **Dove**: Chuwi Hi10 X1 (controller `0000:00:1f.3`, codec Realtek ALC269VC, scheda HDA classica); kernel 7.3 con audio HDA a moduli; QEMU (HDA virtuale su wav).
- **Causa**: ueventd carica `snd-hda-intel` durante il coldboot e il probe cerca subito il driver del codec (`request_module snd-hda-codec-id:...`), ma Android non sa chiamare modprobe (`CONFIG_STATIC_USERMODEHELPER_PATH` vuoto) e i driver dei codec non sono ancora caricati (modulo ALC269 12 s dopo; ueventd li carica a 21 s quando arriva l'uevent del codec): troppo tardi.
- **Soluzione**: `kernel/prepara-per-aosp.sh` scrive nel `.modinfo` di `snd_hda_intel` (e di `snd_soc_hdac_hda` per ASoC) una riga `softdep ... pre:` con TUTTI i moduli `snd_hda_codec_*` presenti (Realtek, Conexant, IDT, Cirrus, VIA, HDMI, generico, ...): ueventd/libmodprobe li carica prima del controller. Non built-in (avrebbe richiesto di ricompilare il kernel e rendere fissi decine di driver); costo: qualche decina di moduli piccoli in memoria. `prova_depmod` controlla che le righe siano accettate, senza cicli, e che i codec stiano tutti nel softdep. Gate di binario audio SI il 2026-12-04; prova-audio.sh in QEMU.
- **Stato**: risolto
- **Regola per altri dispositivi**: generica per ogni macchina con controller HDA, nessun elenco per modello: i driver dei codec HDA devono avere softdep su `snd_hda_intel`, far trovare i codec al primo colpo per tutti i codec, non solo il Realtek.
- **Date**: 2026-12-04
- **Riferimenti**: hal/audio/LEGGIMI.md, sezioni "Causa del 'Cannot probe codecs'" e "Soluzione scelta: softdep"; `kernel/`, `hal/audio/`; commit cd3726a, c1e1113; PIANO.md: 3.3-a; Registro dei gate (3-C parziale)
- **Fonti**: leggimi, piano, git

### AUD-11 · La scheda audio 0 è il cicalino del PC (`snd-pcsp`) e l'HAL suona sul cicalino
- **Sintomo**: `snd-pcsp` registra una scheda "PC-Speaker" che, caricata prima della scheda HDA, prende il numero 0; l'HAL suonava sul cicalino (provato in QEMU: pcsp scheda 0, HDA scheda 1).
- **Dove**: macchine con il cicalino del PC; QEMU e tablet.
- **Causa**: ordine di caricamento dei moduli ALSA.
- **Soluzione**: `device/moduli/blocklist.txt` esclude `snd-pcsp` (come `snd-aloop` e `pcspkr`), così la prima scheda reale è la 0.
- **Stato**: risolto (la selezione automatica della scheda è ora dell'HAL, AUD-02; il cicalino resta in blocklist per sicurezza)
- **Regola per altri dispositivi**: `snd-pcsp` va messo in blocklist perché prende la scheda 0.
- **Date**: 2026-12-04
- **Riferimenti**: hal/audio/LEGGIMI.md, sezione "Scheda 0 = uscita analogica: snd-pcsp in blocklist"; commit cd3726a, c1e1113
- **Fonti**: leggimi, git

### AUD-12 · Schede HDA mute all'avvio (servizio dei volumi)
- **Sintomo**: le schede HDA partono spesso mute.
- **Dove**: Chuwi Hi10 X1.
- **Causa**: le schede HDA partono spesso mute.
- **Soluzione**: servizio `chuwi-audio-volumi` in `hal/audio/` che accende e regola i comandi standard (Master, Speaker, PCM, Headphone) senza nomi legati al modello; regole SELinux nuove.
- **Stato**: risolto
- **Regola per altri dispositivi**: servizio a nomi standard senza riferimenti al modello.
- **Date**: 2026-12-04
- **Riferimenti**: PIANO.md: 3.3-a; commit cd3726a, c1e1113
- **Fonti**: piano, git

### AUD-13 · Servizio dei volumi: messaggi persi da logd, esito non leggibile
- **Unita a**: AVV-04 (stesso problema; dettagli nella scheda principale)

### AUD-14 · Microfono incorporato non registra (ingresso HDA solo stereo, Capture Switch muto)
- **Sintomo**: microfono non funzionante sul tablet (difetto aperto 2026-12-04): `AudioRecord` si bloccava, il flusso restava in ERROR e ogni `read()` si bloccava per sempre; log `proxy_open() ... cannot set hw params: Invalid argument`, `openProxyForAttachedDevice: failed to open device`, `AudioFlinger: read failed: framesRead=-38` a raffica. Anche con il flusso aperto il suono sarebbe silenzio.
- **Dove**: tablet Chuwi Hi10 X1 (codec HDA Realtek, microfono incorporato, binario M); trovato in QEMU con scheda HDA virtuale (`intel-hda` + `hda-duplex`, stessa famiglia del Chuwi).
- **Causa**: due cause. (1) l'HAL AIDL apre la scheda ALSA con esattamente il formato del flusso (tinyalsa, nessuna conversione) e l'ingresso dei codec HDA è solo stereo (`channels 2..2`; a 8000-32000 Hz non sempre c'è un modo hardware); la policy di cuttlefish dichiara per `primary input` anche mono e 8000-32000 Hz, quindi profilo mono -> hw params EINVAL. (2) l'HDA parte con `Capture Switch` spento e `Capture Volume` al minimo (dump del codec: `Amp-In vals: [0x80 0x80]`, bit 7 = muto) e i potenziamenti del microfono a zero. Lezione scritta: "l'hardware si legge, non si suppone".
- **Soluzione**: binario M: `device/primary_audio_policy_configuration.xml` (copia di quello di cuttlefish, installata da `audio-stub.mk` al suo posto, una sola differenza) con gli ingressi (`primary input`, `mmap_no_irq_in`) solo stereo e 44100/48000 Hz (la policy apre l'ingresso in stereo e AudioFlinger converte canali e frequenza); `chuwi-audio-volumi` imposta per nome e tipo `[<x>] Capture Switch` -> acceso, `[<x>] Capture Volume` -> 75% (`LIVELLO_REGISTRAZIONE`), un eventuale selettore `Input Source`/`Capture Source` su "Internal Mic" (altrimenti la prima voce con "Mic"); non tocca `Mic Playback ...`; esito in `vendor.chuwi.audio.ingresso`. `MICROFONO: SI`; confermato dall'utente su `tablet-22` il 2026-12-06 (la saturazione da Mic Boost è nella scheda seguente).
- **Stato**: risolto
- **Regola per altri dispositivi**: se l'ingresso HDA è solo stereo, la policy audio deve offrire solo ingressi stereo (stereo a 44100/48000 Hz lo fa ogni codec HDA, `snd_hda_codec_generic` è il driver di tutti) e il servizio dei volumi deve accendere Capture e Mic Boost; il Capture Switch può partire muto; leggere dal tablet (da Debian) codec e pin, tipo di collegamento, scale dei comandi, driver e firmware prima di scrivere codice.
- **Date**: 2026-12-04 (difetto) / 2026-12-06 (conferma)
- **Riferimenti**: hal/audio/LEGGIMI.md, sezione "Microfono (binario M)" (cause 1 e 2); `log/M-prova2.log`, `log/M-audio.log`, `ANALISI-TABLET.md`, `analisi/storia-piano.md`; PIANO.md: Il metodo (regola 8); Registro dei gate (Gate M); commit 33503c3, 32ba77f, ef6da57, e079058, 61c8d61
- **Fonti**: git, leggimi, piano

### AUD-15 · Microfono interno digitale (DMIC): il Mic Boost satura e dà solo crepitii
- **Sintomo**: microfono "inutilizzabile", solo crepitii; a +20 dB di Mic Boost si sentono solo crepitii saturati (registrazione dell'utente `log/mic-tablet-12.ogg`: rumore saturato, RMS -8 dB). Il sintomo è poi rimasto in parte (sessione 10, `tablet-14`: "ancora crepitii, rumore di fondo, voce incomprensibile"): il guasto principale era nell'HAL audio (vedi scheda sui buchi di silenzio).
- **Dove**: Chuwi Hi10 X1 (HDA Intel PCH, codec Realtek ALC269VC, nessun DSP; DMIC pin 0x12 "Conn = Digital"), sessione 9 (`tablet-12`).
- **Causa**: il microfono interno è digitale (DMIC), non analogico come scritto nel piano M (errore nostro di diagnosi), e non regge il Mic Boost (+10 dB a passo). Con i valori di Android (Mic Boost 66% = +20 dB, Capture 75%) anche Debian registra solo crepitii saturati; con Boost 0 il segnale è pulito (RMS -30 dB in ambiente).
- **Soluzione**: `<x Mic> Boost Volume` -> 0% (`LIVELLO_MIC_BOOST`, commit "Mic Boost a zero"), come fa Debian (Boost 0 e Capture 92%); `tablet-13`, `MICROFONO: SI` in QEMU (`log/M-prova-tablet13.log`); documentato il dettaglio del codec audio (DMIC); regola di metodo 8: l'hardware si legge e non si suppone.
- **Stato**: risolto (è una delle cause; il guasto principale era altrove)
- **Regola per altri dispositivi**: verificare se il microfono interno è digitale (DMIC, pin "Conn = Digital") o analogico prima di impostare il Boost; sul digitale il boost di Android satura: partire da Boost 0 (il microfono analogico delle cuffie potrebbe risultare basso, non provato).
- **Date**: 2026-12-04
- **Riferimenti**: `ANALISI-TABLET.md` (riga Audio); hal/audio/LEGGIMI.md, sezione "Microfono (binario M)"; `log/mic-tablet-12.ogg`, `log/M-prova-tablet13.log`; commit ba4fe85, dc10cd0; storia-piano.md: "Dove siamo (2026-12-04, 20:25)", "Dopo l'ottava sessione (2026-12-04)"
- **Fonti**: documenti, git, leggimi, storia

### AUD-16 · Microfono: buchi di silenzio e overrun nell'HAL audio di AOSP (pensato per l'emulatore), patch audio 0001
- **Sintomo**: voce spezzettata e crepitii; 62 buchi di silenzio da 4096 frame in 40 s ("incomplete data received, inserting 4096 frames of silence"); scheda in overrun (lettore 40 640 frame indietro su un buffer di 4096); nel tono registrato buchi (zeri più lunghi di 5 ms) e silenzio inserito / trasferimenti saltati. Adattamento generale: HAL audio di riferimento AOSP (`hardware/interfaces/audio/aidl/default`) non adatto al PC (ingresso ALSA vero e buffer da 20 ms: patch 0001, 0002, 0004).
- **Dove**: Chuwi Hi10 X1, sessioni 10-11 (`tablet-14`, `tablet-15`) e QEMU; scatola nera `log/scatola-nera-20261205-0618/`. Su Debian la registrazione diretta da `hw:0,0` con gli stessi livelli era pulita.
- **Causa**: HAL audio AOSP (`StreamPrimary` + `StreamAlsaMonoPipe`), pensato per l'emulatore: `StreamPrimary::transfer` regola il ritmo con l'orologio della CPU e, restando indietro, salta un trasferimento e consegna 4096 frame (85 ms) di silenzio ("workaround for the emulator", b/302587331); `StreamAlsaMonoPipe` legge l'intero buffer ALSA (4096 frame) in un colpo in un tubo grande quanto il buffer. La prova in QEMU passava perché misurava frequenza e finestre con segnale, non i buchi.
- **Soluzione**: patch `patch-aosp/audio/0001-hal-audio-ingresso-alsa-lettura-diretta.patch` (commit 186fa16, dfc26da): per l'ingresso su scheda vera `StreamPrimary` legge direttamente dalla scheda in modo bloccante; buffer ALSA d'ingresso 8x1024; uscita ed emulatore invariati; PCM file di libasound con file di uscita obbligatorio e filtro logcat. La prova-microfono ora fallisce se ci sono zeri più lunghi di 5 ms o se il logcat dell'HAL riporta silenzio inserito o trasferimenti saltati. Prima `MICROFONO: NO` (11 buchi da 85 ms), dopo `MICROFONO: SI`; `tablet-16`. Esito sul tablet: "la voce adesso si intuisce, ma è spezzettata da micro-interruzioni" (sessione 12), cioè corretto a metà.
- **Stato**: risolto (questa causa; le micro-interruzioni da browser hanno altre cause, vedi schede seguenti)
- **Regola per altri dispositivi**: l'HAL audio AOSP di default è tarato sull'emulatore: su scheda ALSA vera l'ingresso va letto in modo bloccante con il ritmo dato dall'hardware.
- **Date**: 2026-12-04 / 2026-12-05
- **Riferimenti**: difetti-di-terzi.md (Adattamenti); commit 186fa16, dfc26da; `patch-aosp/audio/0001`; `log/prova-microfono-m3-prima.out`, `-dopo.out`; storia-piano.md: "Dopo l'undicesima sessione (2026-12-05): microfono, binario M3"
- **Fonti**: analisi, git, storia

### AUD-17 · HAL audio: blocchi d'ingresso da 4096 frame (85 ms) dettati dalla latenza nominale, patch audio 0002 (buffer 20 ms)
- **Sintomo**: l'HAL consegnava l'ingresso a raffiche da 85 ms (4096 frame) a Chromium, che chiede blocchi da 960 frame (20 ms); AAudio passa dalla via "legacy" con blocchi da 4096.
- **Dove**: Chuwi Hi10 X1, sessione 14 (`tablet-18`).
- **Causa**: `ModulePrimary::getNominalLatencyMs` di AOSP (85 ms per il dispositivo virtuale → 4080 → 4096 frame).
- **Soluzione**: patch `patch-aosp/audio/0002-hal-audio-ingresso-buffer-20ms.patch` (M6): ingresso non MMAP a 20 ms (1024 frame a 48 kHz; emulatore con `simulate_input` invariato), geometria ALSA invariata (periodi 1024x8; periodo 256 provato e scartato: `read failed`). Blocchi a Chromium 4096 → 1024. `tablet-19`.
- **Stato**: risolto (la correzione non ha risolto da sola il difetto udito da browser)
- **Regola per altri dispositivi**: buffer d'ingresso dell'HAL a 20 ms.
- **Date**: 2026-12-05
- **Riferimenti**: `patch-aosp/audio/0002`; commit 07ca44a, 4f6722f; storia-piano.md: "Dopo la quattordicesima sessione ... M6", "Esito A e B"
- **Fonti**: storia, git

### AUD-18 · Orario di cattura non valido sui primi blocchi di ogni registrazione ("Large audio delay"), patch audio 0003 (libaaudio)
- **Sintomo**: Chromium avvisa "Large audio delay, capture delay: 156281 ms"; i primi ~8 blocchi di ogni registrazione arrivano con orario zero (orario di cattura non valido sul primo blocco); primo orario dei campioni di Chromium negativo (-29,8 s) nelle prove QEMU.
- **Dove**: Chuwi Hi10 X1 (`tablet-18`/`tablet-19`) e QEMU; AOSP `frameworks/av` (libaaudio, percorso legacy).
- **Causa**: transitorio di AAudio legacy: lo stato passa da STARTING a STARTED in `AudioStreamRecord::processCommands()`, chiamata solo DOPO la callback dei dati; `getTimestamp` accetta solo STARTED e dà `AAUDIO_ERROR_INVALID_STATE` durante la callback del primo buffer; Chromium usa l'orario zero (`aaudio_stream_wrapper.cc`). A regime l'orario è valido. L'ipotesi iniziale (HAL senza posizione "hardware") è stata smentita dal programmatore.
- **Soluzione**: patch `patch-aosp/audio/0003-aaudio-legacy-registrazione-orario-dal-primo-blocco.patch` (`frameworks/av`, `AudioStreamLegacy::onMoreData`: una chiamata a `processCommands()` anche prima della callback). QEMU: 0 righe "Large audio delay". Sul tablet con `tablet-20`: 0 righe, tranne 2 righe da 133 s all'apertura di un solo flusso (residuo transitorio). Non era la causa del difetto udito da browser (gate non superato).
- **Stato**: risolto (la causa dei difetti da browser era altra)
- **Date**: 2026-12-05
- **Riferimenti**: difetti-di-terzi.md voce 3; `patch-aosp/audio/0003`; `AudioStreamRecord.cpp`; `prova-microfono*.sh`; `log/prova-pagina-uscita-qemu-dopo.out`; storia-piano.md: "Dopo la quattordicesima sessione ... M6" (passo 1 smentito), "Dopo la sedicesima sessione ... M7"; commit c07862e
- **Fonti**: analisi, storia, git

### AUD-19 · Registrazione da siti web (Online Voice Recorder, WhatsApp Web): micro-interruzioni, vuoto iniziale, "tic"; causa "mezzo orologio" di Web Audio (uscita HAL a 85 ms, binari M3-M10, patch audio 0004)
- **Sintomo**: il contesto Web Audio di Chromium avanza a circa metà del tempo vero (rapporto 0,46-0,51, uguale in QEMU e sul tablet); le callback di ScriptProcessor arrivano a coppie ogni ~430 ms invece di 85 ms; la forma d'onda di Online Voice Recorder avanza a scatti; i siti ricevono circa metà dei campioni. Nelle registrazioni dal browser la voce ha micro-interruzioni ("stuttering", pezzi mancanti) e all'inizio 5-6 s in cui la voce sembra non arrivare; un mp3 di Online Voice Recorder mostra zeri per 1,05 s all'inizio, copie ogni 8192 campioni del blocco di 4096 prima (38% dell'audio) e buchi a metà parola da 43 a 341 ms; resta ogni tanto un minuscolo "tic". Le registrazioni dirette del Segnalibro (AudioRecord) erano pulite già con `tablet-17`.
- **Dove**: Chuwi Hi10 X1, sessioni 12-17 (`tablet-16` ... `tablet-20`), poi `tablet-21`/`tablet-22`; QEMU (il difetto non si riproduceva: le firme dei siti non comparivano; misura diretta sul tablet via adb il 2026-12-05 21:17).
- **Causa**: ricerca lunga (binari M3-M10). Smentiti o non decisivi: HAL (M3, patch 0001), effetti AEC/NS (M4), colpo d'apertura (M5), buffer d'ingresso a 20 ms (M6, patch 0002), orario di cattura (M7, patch 0003); varianti M8 (sp/ctx con rilevatore di copie a +4096 e misura degli orologi); la pagina di prova nostra (MediaStreamTrackProcessor/AudioWorklet/MediaRecorder) registrava perfetta anche con uscita aperta e carico Wi-Fi (M9, `sequenza-rete-tablet.sh`: il carico Wi-Fi non c'entra). Causa trovata in M10: l'uscita dell'HAL "primary" dichiarava ancora 85 ms (`ModulePrimary::getNominalLatencyMs` → il mixer preleva 4096 frame per giro), mentre la traccia di Chromium con `latencyHint interactive` ne tiene 1920 (AAudio legacy, burst 960): a ogni giro metà dei dati era silenzio (underrun crescenti) → orologio 1920/4096 = 0,469. Con `latencyHint: 'playback'` rapporto 1,003, 0 underrun. Il microfono non c'entra. Il "tic" residuo con Online Voice Recorder: difetto dell'app (non nostro), 0 cali e 0 salti nella misura.
- **Soluzione**: `patch-aosp/audio/0004` (commit 381b7ea, 8f39cae, ae99fa0; correzione di compilazione: nome completo `::android::base`, dentro `aidl::android` `android::base` non si risolve): uscita dell'HAL "primary" a circa 20 ms (mixer a 1024 frame per giro), tubo e buffer ALSA d'uscita invariati a 85 ms. Strumento `orologio-uscita-qemu.sh` → `OROLOGIO USCITA: SI` (QEMU: `interactive` 1,000, a 44100 1,005, `playback` 1,005, ScriptProcessor 0,994; underrun 0). Su `tablet-21` (Chuwi) `dumpsys media.audio_flinger` mostra 1024 frame (prima 4096); l'utente riferisce "risolto". Con `tablet-22` (2026-12-06): giudizio dell'utente "ok al 98%"; resta ogni tanto un "tic" con Online Voice Recorder (con un'altra app di registrazione tutto perfetto): problema chiuso dall'utente, non indagato oltre.
- **Prova automatica**: adattata a Firefox (R-A10 punto 1, STR-59): `orologio-uscita-qemu.sh` → `OROLOGIO USCITA: SI` con `org.mozilla.firefox`. Firefox di serie suona con AAudio MMAP esclusivo, che salta il mixer di AudioFlinger (proprio il punto corretto dalla patch 0004): per questo la prova chiede a Gecko il backend audio OpenSL ES (`media.cubeb.backend=opensl` nel `user.js`; `aaudio.mmap_policy=1` provato e non basta: Firefox resta in MMAP) in modo che la traccia passi dal mixer, legge rapporti e underrun come con Chromium e controlla che i thread del mixer girino a circa 1024 frame (massimo 1536); con il browser ancora in MMAP dà NO. `prova-pagina-microfono-qemu.sh`, `prova-sequenza-rete-qemu.sh` → SI; `prova-microfono-browser.sh` con soglie di correlazione larghe per le vie con l'elaborazione di Firefox e soglie assolute sulla via `nulla` (correlazione ≥ 0,90, perdite ≤ 3%). Di nuovo nel collaudo generale.
- **Stato**: risolto (residuo "tic" solo con Online Voice Recorder, limite noto, non indagato)
- **Regola per altri dispositivi**: la durata dichiarata dall'uscita dell'HAL audio determina i frame del mixer; con un valore troppo alto rispetto alla traccia del client (Chromium: 1920 frame) il Web Audio gira a metà velocità; la latenza nominale dell'uscita dell'HAL primary deve essere minore del buffer che i client tengono (il valore 85 ms ereditato dall'emulatore dà un orologio dimezzato).
- **Date**: 2026-12-05 / 2026-12-06
- **Riferimenti**: `RELAZIONE-2026-12-05.md`, "Cosa era il difetto e cosa lo corregge"; `PIANO.md` binario M10; `patch-aosp/audio/0004`; commit 381b7ea, 8f39cae, ae99fa0, a2f2ca5, 0b25a7e, 7f11b19, c07862e, 07ca44a, 8d2c0fc, 3ae81c1, 4f6722f, ecb6d9b; `script/prove/orologio-uscita-qemu.sh`, `script/prove/pagina-microfono-tablet.sh`; `log/m10-tablet-2026-12-05/`, `log/ovr-registrazioni-2026-12-05/`, `analisi/copie-fini.txt`, `log/pagina-microfono-tablet-2026-12-06-071158/`; storia-piano.md: "Il "mezzo orologio" di Web Audio, binario M10 (2026-12-05)" e sezioni M4-M10 (da "Dopo la dodicesima sessione" a "Prova dell'utente sul tablet (2026-12-06 07:10, `tablet-22`)")
- **Fonti**: documenti, git, piano, storia

### AUD-20 · Prove audio: scheda Loopback occupata, fasi con raffiche ereditate
- **Sintomo**: prove audio in conflitto sulla scheda Loopback; le fasi successive ereditavano le raffiche di "missed beacons" precedenti.
- **Dove**: server (QEMU con Loopback).
- **Causa**: la Loopback non veniva rilasciata; il collettore ripartiva dall'inizio del buffer dmesg.
- **Soluzione**: `loopback-comune.sh` (attesa all'ingresso, rilascio all'uscita), riga finale scritta dopo il rilascio, trap che non lascia mai lo stato "IN CORSO"; in `raccogli-wifi.sh` le righe "missed beacons" contano nella fase solo se il loro orario è fra inizio e fine; `prova-analizza-fase.sh` su dati sintetici; `snd-aloop` caricato da dopo-riavvio.sh.
- **Stato**: risolto
- **Date**: 2026-12-05 / 2026-12-06
- **Riferimenti**: commit 831ff7c, 5c45e52
- **Fonti**: git
- **Vedi anche**: STR-53

### AUD-21 · Policy audio fissa a sovrainsieme: le porte che mancano si tolgono dall'HAL, non dall'XML
- **Sintomo**: la policy fissa offre Speaker e Built-In Mic; su una macchina la cui scheda scelta non ha cattura il microfono interno risultava comunque presente (provato in QEMU con `hda-output`: 6 voci "Built-In Mic" in `dumpsys media.audio_policy`). Primo tentativo di pulizia senza effetto: il filtro cercava il modulo "primary" ma `AudioPolicyConfigXmlConverter::init` lo chiama "default".
- **Dove**: AOSP `hardware/interfaces/audio/aidl/default/main.cpp`, `AudioPolicyConfigXmlConverter.cpp:182-196`; `frameworks/av` `AudioFlinger::getAudioPolicyConfig` (`AudioFlinger.cpp:2563-2585`).
- **Causa**: con l'HAL AIDL audioserver non legge l'XML: costruisce la policy dalle porte e dalle rotte che gli dà l'HAL (`getAudioPorts`/`getAudioRoutes`); togliere voci dall'XML o creare un frammento generato non serve e un XML sbagliato può bloccare audioserver (AUD-05).
- **Soluzione**: `pruneUnavailablePrimaryPorts` (patch audio 0005) agisce sulla `Module::Configuration` del modulo `default` dopo la lettura dell'XML e prima di `createModule`; l'XML resta unico. Verifica: scenario "senza-mic" di `prova-scelta-scheda.sh` (0 voci "Built-In Mic"). Con R-A11 le rotte "primary input" e "mmap_no_irq_in" hanno anche la sorgente "Wired Headset Mic" (IN_HEADSET analogico): il prune toglieva solo il microfono interno, quindi su una scheda senza cattura le rotte non restavano vuote e i mixPort d'ingresso restavano (rilievo della rete anti-regressione, 2026-12-11, binario A12). Corretto: il prune toglie anche le porte IN_HEADSET con connessione analogica; `prova-audio.sh` (scenario senza-mic) controlla ora anche l'assenza di "Wired Headset Mic" e di "primary input"/"mmap_no_irq_in".
- **Stato**: risolto
- **Regola per altri dispositivi**: la policy audio resta il sovrainsieme; ciò che l'hardware non ha si toglie dalla configurazione del modulo nell'HAL (il nome del modulo nella configurazione è `default`, non `primary`); verificare con `dumpsys media.audio_policy`, non con l'XML.
- **Date**: 2026-12-08
- **Riferimenti**: `patch-aosp/audio/0005`; `hal/audio/prova-scelta-scheda.sh`; `analisi/riconoscimento-hardware-revisione-fable.md` (riga D4, ramo `binario-arch-hw`)
- **Fonti**: git, prove QEMU
- **Vedi anche**: AUD-02, AUD-05

### AUD-22 · Auricolari e schede audio USB: il modulo `usb` dell'HAL non era nella policy
- **Sintomo**: collegando auricolari USB-C digitali (scheda audio USB; modello dell'utente: JBL Tune 310C, DAC integrato 24 bit, microfono, telecomando a 3 tasti) Linux li vede come scheda audio, Android no: nessuna uscita né microfono USB.
- **Dove**: `device/audio_policy_configuration.xml`, `device/audio-stub.mk`; HAL AIDL di AOSP `hardware/interfaces/audio/aidl/default/usb/ModuleUsb.cpp`.
- **Causa**: la policy dichiarava solo primary, r_submix e bluetooth; senza modulo `usb` nel file l'HAL AIDL non crea `IModule/usb` (`main.cpp` istanzia un modulo per ogni `<module>` della configurazione; il VINTF dell'APEX audio lo dichiara già) e `AudioService`/`UsbAlsaManager` non hanno dove collegare il dispositivo.
- **Soluzione** (R-A11): incluso `usb_audio_policy_configuration.xml` di AOSP (`frameworks/av/services/audiopolicy/config`, copiato in `/vendor/etc` da `audio-stub.mk`, `xi:include` nella nostra policy), senza modifiche. I profili (formati, frequenze, canali) non sono fissi: `ModuleUsb` li legge dalla scheda a ogni collegamento (`alsa::readAlsaDeviceInfo`), quindi 24 bit o 96 kHz di una scheda "Hi-Res" non sono imposti a 16 bit/48 kHz. La scelta della scheda interna (AUD-02) esclude già le USB, quindi gli altoparlanti non cambiano. I tasti del telecomando sono HID consumer control: `usbhid`/`hid-generic` sono nel kernel (`kernel/android.config`) e `Generic.kl` di AOSP mappa KEY_VOLUMEUP/DOWN/PLAYPAUSE; nulla da aggiungere. Altre due cause trovate in QEMU: (a) `IModule/usb` era commentato nel manifest VINTF dell'APEX audio: dichiarato in `hal/audio/manifest/usb.xml` (raccolto da BoardConfig); (b) `UsbAlsaManager` cercava la scheda ALSA una sola volta appena `UsbHostManager` vedeva il dispositivo, ma `snd-usb-audio` viene caricato da ueventd dopo l'arrivo del dispositivo: la scheda nasceva dopo la scansione (`usbDeviceAdded(): cannot find sound card`) e l'audio USB non arrivava ad AudioService; corretto accendendo il flag aconfig di AOSP `wait_for_alsa_scan_results_if_has_audio_interface` (già acceso in trunk_staging) in `device/release`. Prova in QEMU: `hal/audio/prova-usb.sh` (`device_add usb-audio` a caldo, tono sulla scheda USB, ritorno agli altoparlanti con `device_del`). QEMU simula solo uscita UAC1 a 16 bit: microfono USB e profilo a 24 bit restano da provare sul tablet.
- **Stato**: risolto (confermato sul tablet dall'utente il 2026-12-12, versione 1.0: gli auricolari funzionano)
- **Regola per altri dispositivi**: per l'audio USB basta il modulo `usb` standard di AOSP nella policy; non scrivere profili fissi.
- **Date**: 2026-12-11 / 2026-12-12
- **Riferimenti**: PIANO.md "Cuffie USB-C e jack (R-A11)"; `hal/audio/prova-usb.sh`; `script/prove/collaudo-manuale.md` gate 3.3
- **Fonti**: git, prove QEMU
- **Vedi anche**: AUD-01, AUD-02

## Sensori

### SEN-01 · Hub sensori Intel (ISH): non chiaro se espone altri sensori
- **Sintomo**: l'ISH (8086:54fc) è presente e il driver `intel_ish_ipc` è caricato, ma non si sa se dietro ci siano sensori utili (giroscopio, luce ambiente).
- **Dove**: Chuwi Hi10 X1.
- **Causa**: non trovata (da indagare).
- **Soluzione**: nessuna. Dal 2026-12-09 (R-A9 P4, AVV-17) `intel_ish_ipc` non si carica più nel coldboot ma in background a `sys.boot_completed=1`. Dopo la rete anti-regressione il caricamento è a `on init` (subito dopo il coldboot, prima dell'HAL sensori, che cerca i dispositivi IIO una volta sola in `Sensori.cpp:122`): i sensori dietro l'ISH compaiono prima della ricerca; resta una corsa teorica se l'ISH è lento.
- **Stato**: aperto
- **Date**: 2026-11-25
- **Riferimenti**: `ANALISI-TABLET.md`, "Punti aperti" 3; AVV-17
- **Fonti**: documenti

### SEN-02 · Funzione sensori dichiarata staticamente anche senza accelerometro
- **Sintomo**: su un PC senza accelerometro la funzione `android.hardware.sensor.accelerometer` resta dichiarata (innocuo: la rotazione automatica non si muove).
- **Dove**: PC senza accelerometro.
- **Causa**: le funzioni (`/vendor/etc/permissions/*.xml`) sono statiche, i sensori no.
- **Soluzione**: variabile `CHUWI_SENSORI_FUNZIONI` (elenco di `accelerometer`, `light`, `gyroscope`); di serie solo accelerometro (il Chuwi ha solo quello).
- **Stato**: limite noto
- **Riferimenti**: hal/sensori/LEGGIMI.md, sezione "Funzioni hardware dichiarate"
- **Fonti**: leggimi

### SEN-03 · Rotazione dello schermo invertita sull'Hi10 Max (Core Ultra, scheda CW132M V2): voce hwdb sbagliata, poi corretta con identità (S2 → S3)
- **Sintomo**: rotazione automatica al contrario (180° nel piano; totale `[0, 1, 0; -1, 0, 0; 0, 0, 1]` con pannello 0). Con `amici-1` invertita; con `amici-2` non seguiva il tablet; a schermo riacceso nel dock proponeva rotation=1. La prima correzione (S2) era sbagliata di 90 gradi.
- **Dove**: Chuwi Hi10 Max dell'amico (Core Ultra 5 125U, Meteor Lake, scheda CW132M V2, BIOS CW132M.V01.13; DMI `pnHi10Max`, `rnCW132M:rvrV2`; sensore `mxc4005` = ACPI MXC6655, citato come Memsic MXC6655); chiavette `amici-1`…`amici-4`; systemd `hwdb.d/60-sensor.hwdb`.
- **Causa**: la voce `pnHi10Max` di systemd (`0, -1, 0; 1, 0, 0; 0, 0, 1`, aggiunta 2024, corretta 2025) è scritta per l'Hi10 Max con N100 (forse di un modello precedente) e non vale per questa scheda, sensore montato diversamente. Analisi dai registri della scatola nera dell'amico (2026-12-07): il chip risulta allineato al pannello (misura dal logcat). Diagnosi di Fable: probabile anche segno di z invertito che fa scartare tutte le letture. Ipotesi alternativa scritta: la formula sui pannelli orizzontali.
- **Soluzione**: S2: voce nostra `hal/sensori/dati/61-sensor-chuwiandroid.hwdb` (chiave `sensor:modalias:acpi:MXC6655*:dmi:*:svnCHUWIInnovationAndTechnology*:pnHi10Max:*:rnCW132M:rvrV2:*`) con matrice ruotata di 180° rispetto a systemd (`0, 1, 0; -1, 0, 0; 0, 0, 1`), sbagliata di 90°; l'HAL legge tutti i `*.hwdb` della cartella `/vendor/etc/chuwi-sensori/` (i successivi, per nome, vincono). S3: voce CW132M V2 corretta in identità (chip allineato al pannello), `LOGICA SENSORI: SI`, provata in `prova/logica.sh` e con `systemd-hwdb` in `prova/confronta-hwdb.sh`; portata in `main` con cherry-pick `af057b4` + commento `bfa59f0`. Vale solo con `rnCW132M:rvrV2`; un Hi10 Max con altra scheda o revisione resta alla voce di systemd. Override via riga del kernel `androidboot.chuwi.sensori.matrice`; rotazione automatica accesa di serie con overlay per SettingsProvider; strumenti di registro (`debug.orientation.log`, campagna delle pose, rotazione.txt). Da fare: proporre la voce a systemd (in attesa dell'OK dell'utente) e toglierla da qui quando entra in una sua versione; prova utile: rotazione su Zorin con lo stesso tablet.
- **Stato**: risolto, confermato sull'hardware vero con `amici-4` (2026-12-07): "la rotazione segue il tablet". Le schede di analisi e leggimi (2026-12-06) dicevano "aggirato/in attesa di conferma": superate. Riserva: posa nel dock dedotta (da confermare con la Diagnostica).
- **Regola per altri dispositivi**: la voce hwdb di un modello può non valere per tutte le revisioni di scheda con lo stesso nome (qui N100 contro Core Ultra): serve una voce per revisione/scheda, con chiave dal modalias dell'antenato e dal DMI incluse scheda e revisione; dove la tabella di systemd sbaglia per un hardware verificato, aggiungere un record nel nostro file `61-`; le voci per modello vanno verificate sull'hardware vero con la scatola nera/Diagnostica; una voce sbagliata di 90° fa girare male o non girare (verso sbagliato → controllare la formula sui pannelli orizzontali); le matrici si possono forzare da riga di comando del kernel; la rotazione automatica è accesa di serie; `config_allowAllRotations` è true sui tablet.
- **Date**: 2026-12-06 / 2026-12-07
- **Riferimenti**: difetti-di-terzi.md voce 9; hi10max.md (tabella e registri, Rotazione); hal/sensori/LEGGIMI.md, sezione "Matrice di montaggio: ordine di scelta" (Voci nostre); `61-sensor-chuwiandroid.hwdb`; commit 6d44d1c, 3b9d2ea, de2f0af, e30d056, af057b4, bfa59f0, dec3fd8, ec60246, 8fddb55, 685d87d; `lavoro/rapporti-amici/hi10max-20261207-0759/`, `lavoro/rapporti-amici/hi10max-nera-20261207/`; PIANO.md: Punto di ripresa; Registro dei gate (Binario S3); storia-piano.md: "2026-12-07, sera — rotazione dell'Hi10 Max confermata dall'amico", "2026-12-07, mezzogiorno — scatola nera dell'amico analizzata", "2026-12-06, notte — prova dell'amico e app Diagnostica"
- **Fonti**: analisi, git, leggimi, piano, storia

### SEN-04 · Rotazione automatica nel verso sbagliato sul Chuwi Hi10 X1 (convenzione degli assi Linux diversa da Android)
- **Sintomo**: ruotando in senso anti-orario lo schermo girava in senso orario (prima versione con i grezzi passati così com'erano, totale = identità).
- **Dove**: Chuwi Hi10 X1, sessione 6 (`tablet-9`); sensore da217 (`IIO da217 Accelerometer`, voce hwdb `NSA2513`); misure dei grezzi su Debian (controprova con `panel_orientation=right_side_up`).
- **Causa**: la matrice di systemd (e la `mount_matrix` del kernel, e l'identità) è scritta per `iio-sensor-proxy`, che considera "normale" `accel_y < 0` e "left-up" `accel_x > 0` (convenzione Windows); Android è il contrario: dritto `y = +g`, ruotato in senso orario `x = -g`, schermo in su `z = +g`. Differiscono di una rotazione di 180 gradi nel piano, `C = diag(-1, -1, 1)`. Inoltre il framework non compone mai la rotazione di installazione con i dati dei sensori (`WindowOrientationListener`): gli assi devono essere quelli del riferimento naturale del dispositivo (display logico a rotazione 0). L'HAL non convertiva.
- **Soluzione**: totale = `R(installOrientation) * C * M` (= `daPannelloANaturale(rot) * daLinuxAdAndroid() * M`; `R` da DRM, `RIGHT_UP` = installOrientation 90, `src/DrmPannello.cpp`); `C` si applica solo ad accelerometro e giroscopio IIO veri. Sul Chuwi il totale è `diag(-1, -1, 1)` (`-1,0,0; 0,-1,0; 0,0,1`). Proprietà di correzione senza ricompilare (`persist.vendor.chuwi.sensori.correzione|schermo|matrice|matrice_finale|hwdb`, valide entro 2 s su userdebug/eng da `adb root`) e `--diag` del servizio per verificare il verso sul tablet vero. Prove e LEGGIMI aggiornati con la misura sul tablet vero; `tablet-10`; sessione 7: "rotazione giusta".
- **Stato**: risolto
- **Regola per altri dispositivi**: i valori dell'hwdb di systemd (`60-sensor.hwdb`) sono in convenzione Linux e riferimento del pannello nativo, con x e y opposti ad Android: l'HAL sensori applica `diag(-1,-1,1)` e la rotazione del pannello (R); se il ragionamento fosse sbagliato si corregge con `correzione=90|180|270`.
- **Date**: 2026-12-03 / 2026-12-04
- **Riferimenti**: hal/sensori/LEGGIMI.md, sezioni "Riferimento degli assi (il punto delicato)" e "Proprietà di correzione"; commit b954b80, 997ebdb, 218f97f; `hal/sensori/`; storia-piano.md: "Prima (2026-12-04, pomeriggio)", "Dove siamo (2026-12-04, sera)"
- **Fonti**: git, leggimi, storia

### SEN-05 · HAL sensori di AOSP finto (valori costanti): serve un HAL IIO nostro
- **Sintomo**: l'HAL sensori di esempio crea solo sensori finti: accelerometro fisso (0,0,9.8), luce fissa 80; 10 sensori finti (`Sensors.h:50-59`) aggiunti dal costruttore e non sovrascrivibili; il `multihal` inoltra solo a librerie del fornitore. Senza HAL il sistema parte ma senza rotazione automatica né luce.
- **Dove**: AOSP 17 (`hardware/interfaces/sensors/aidl/default`), tutti i dispositivi con accelerometro IIO; Chuwi Hi10 X1 (accelerometro reale `da280`/`da217` via IIO).
- **Causa**: HAL di esempio, nessun HAL IIO in AOSP. L'HAL Intel `android-iio-sensors-hal` è archiviato (ultimo push 2022-08-04) e con vecchia interfaccia non AIDL; Zendroid (riferimento AIDL) contiene una copia di libiio LGPL-2.1+, è piccolo (14 repository) e instabile; ST-MEMS adatto solo a sensori ST.
- **Soluzione**: HAL nostro `android.hardware.sensors-service.chuwi` (AIDL, circa 800 righe) che riusa lo schema delle chiamate AIDL e la coda FMQ dell'esempio e scandisce `/sys/bus/iio/devices/iio:device*` a polling (nessun buffer IIO, nessun `/dev/iio:device*`), leggendo `mount_matrix`: accelerometri dei driver i2c (da280, bmc150, kxcjk, mxc4005, st_accel, ...) e HID sensor hub, giroscopio e luce se ci sono; un solo accelerometro (con due, quello nello schermo: `label` `accel-display` o senza etichetta; scartato `base`). Zendroid solo come riferimento. Rotazione automatica funzionante (USO.md). Rischio di manutenzione del lavoro nostro.
- **Stato**: risolto
- **Regola per altri dispositivi**: i sensori vanno riconosciuti per nome di canale IIO, con la mount matrix; sensori e rotazione dipendono dal modello (garantiti solo sul Chuwi); un HAL IIO generico elenca ciò che il kernel espone.
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md sezione 4 e Verifica 9; selinux-6.1.md A4; FATTIBILITA.md risposta b; ANALISI-TABLET.md riga Accelerometro; hal/sensori/LEGGIMI.md, sezioni "Che cosa c'e' di riusato e che cosa e' nostro" e "Come trova i sensori"
- **Fonti**: analisi, documenti, leggimi

### SEN-06 · HAL sensori: servizio senza accesso al pannello e regole SELinux
- **Sintomo**: non detto (servizio sensori senza accesso al pannello).
- **Dove**: QEMU / tablet.
- **Causa**: neverallow di AOSP su `set_prop` per la shell; la lettura DRM del pannello richiede il gruppo graphics.
- **Soluzione**: niente regola `set_prop` per la shell (neverallow di AOSP); servizio sensori nel gruppo `graphics` (lettura DRM del pannello); `prova-sensori.sh` e `prepara-prodotti` per la prova anticipata.
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: commit e3d213c, 6109cce
- **Fonti**: git

### SEN-07 · HAL sensori: errore di tipo in std::min (compilazione)
- **Sintomo**: errore di compilazione.
- **Dove**: server (compilazione AOSP).
- **Causa**: tipi diversi in `std::min`.
- **Soluzione**: correzione di tipo in `std::min`.
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: commit 505cd53
- **Fonti**: git

### SEN-08 · prova-sensori.sh fragile (framework non riavviato, grep -q con pipefail)
- **Sintomo**: non detto.
- **Dove**: server (QEMU).
- **Causa**: `grep -q` in pipeline con `pipefail`; prova che non attendeva il nuovo `system_server`.
- **Soluzione**: niente `grep -q` in pipeline; la prova aspetta il nuovo `system_server`, riavvia il framework, controlla `devInitCheck`, stampa meno registri.
- **Stato**: risolto
- **Date**: 2026-12-03
- **Riferimenti**: commit ba35ba5, 6e865c2, b1e38a7
- **Fonti**: git
- **Vedi anche**: STR-35

### SEN-09 · prova-sensori: sensori IIO finti non più leggibili dopo le etichette SELinux 6.1
- **Sintomo**: 0 sensori nella prova; i rifiuti avc restavano solo nella console seriale.
- **Dove**: QEMU (prova-sensori).
- **Causa**: dopo la 6.1 A4 l'HAL sensori legge solo `sysfs_chuwi_iio`, `sysfs_chuwi_modalias` e `sysfs_chuwi_dmi`; i tmpfs finti etichettati `sysfs` non erano più leggibili.
- **Soluzione**: tmpfs con le etichette vere (`sysfs_chuwi_iio`, `sysfs_chuwi_dmi`, tmpfs a parte `sysfs_chuwi_modalias`); i rifiuti di `hal_sensors_default` si contano anche in `avvio-qemu-*.seriale.log`.
- **Stato**: risolto
- **Date**: 2026-12-07
- **Riferimenti**: commit 20b60e8
- **Fonti**: git

### SEN-10 · Rotazione automatica accesa di serie solo con una fonte verificata della matrice (R-D3)
- **Sintomo**: la rotazione automatica era accesa di serie per tutti (overlay `chuwi_overlay_impostazioni`): su una macchina senza matrice dichiarata si passa da "non ruota" a "ruota storto al primo avvio".
- **Dove**: progetto, revisione dell'architettura del riconoscimento (D3).
- **Causa**: la condizione era "e' un tablet", non "la matrice del sensore ha una fonte".
- **Soluzione**: `init_dev_config` (`hal/riconoscimento`) cerca in early-init, tra i dispositivi ACPI, uno con una `ACCEL_MOUNT_MATRIX` valida nelle voci hwdb (stessa logica `Hwdb`/`Matrice` dell'HAL sensori, chiave `sensor:modalias:acpi:<ID>:<DMI>`) e pubblica `ro.vendor.chuwi.hw.rotazione.auto`; l'overlay ha `requiredSystemPropertyName`/`Value` su quella proprieta'. Senza fonte resta il predefinito di AOSP (rotazione spenta, pulsante di suggerimento). Limite: la matrice del firmware (ROTM) si vede solo a driver caricato, e i sensori HID non sono cercati: restano a rotazione spenta.
- **Stato**: risolto in QEMU (ID ACPI finto, solo build di sviluppo); da confermare sul tablet
- **Regola per altri dispositivi**: una scelta che deve valere prima di zygote va decisa dall'identita' (DMI, ID ACPI), non dal dispositivo del driver; l'overlay con `requiredSystemProperty` e' valutato dal package manager all'avvio di system_server (attenzione a cache dei pacchetti persistenti).
- **Date**: 2026-12-08
- **Riferimenti**: ramo `binario-init-dev-config`; SEL-37
- **Fonti**: prova

### SEN-11 · Registro della rotazione acceso di serie: 753.729 righe nel logcat della scatola nera
- **Sintomo**: nel logcat dell'Hi10 Max (immagine amici-4) la prima etichetta per volume è `V WindowOrientationListener` (753.729 righe: "Raw acceleration vector", "Filtered acceleration vector", "Predicted"), che riempiva la scatola nera e con il Bluetooth ha fatto potare le prime ore.
- **Dove**: Chuwi Hi10 Max, immagine amici-4 (ramo integrazione-33); `frameworks/base/services/core/java/com/android/server/wm/WindowOrientationListener.java:61` (`LOG` = proprietà `debug.orientation.log`, campo statico).
- **Causa**: il commit dec3fd8 (strumenti per la rotazione, amici-3) metteva `debug.orientation.log=true` di serie in `hal/sensori/frammento-prodotto.mk` (`CHUWI_ROTAZIONE_LOG ?= 1`) in ogni build non "user"; la campagna delle pose della Diagnostica ne usa i campioni, ma nessuno lo spegneva dopo. Nessun altro punto del progetto imposta la proprietà.
- **Soluzione**: `CHUWI_ROTAZIONE_LOG ?= 0` (come AOSP): il registro si accende solo con `CHUWI_ROTAZIONE_LOG=1` in build per una campagna di diagnosi. Nota: il blocco sta nel ramo di amici-4 (integrazione-33, non in main/integrazione-34): nell'unione con integrazione-33 il conflitto in `hal/sensori/frammento-prodotto.mk` si risolve tenendo il valore 0.
- **Stato**: risolto (prova: nessuna riga di WindowOrientationListener nel logcat in QEMU)
- **Regola per altri dispositivi**: i registri verbosi di AOSP (V a ogni campione di un sensore) non vanno accesi di serie in un'immagine con scatola nera; solo a richiesta in build.
- **Date**: 2026-12-08
- **Riferimenti**: commit dec3fd8; hal/sensori/frammento-prodotto.mk; PIANO.md "Correzioni dalla scatola nera" SN-3
- **Fonti**: registri, git

## Batteria e alimentazione

### BAT-01 · Icona della batteria sempre al massimo sull'Hi10 Max
- **Sintomo**: l'icona della batteria "sembra indicare sempre il massimo".
- **Dove**: Chuwi Hi10 Max dell'amico, `amici-4`.
- **Causa**: non trovata; il servizio health 3-E2 non tocca il livello; con `amici-2` healthd sul Max leggeva livelli veri (23%, 96→100).
- **Soluzione**: nessuna; chiesti all'amico: mezz'ora staccato dall'alimentatore, percentuale in Impostazioni → Batteria, scatola nera.
- **Stato**: aperto
- **Date**: 2026-12-07 (sera)
- **Riferimenti**: PIANO.md: Punto di ripresa; Stato di avanzamento (3.5, 6.4); storia-piano.md: "2026-12-07, sera — rotazione dell'Hi10 Max confermata dall'amico"
- **Fonti**: piano, storia

### BAT-02 · Alimentatore che compare dopo l'avvio del servizio health (USB-C/UCSI tardivo) non visto
- **Sintomo**: batteria e alimentatori si cercano una volta all'avvio del servizio (HAL di esempio di AOSP); quelli che compaiono dopo non si vedono finché il servizio non riparte; caso aperto dell'alimentatore USB-C/UCSI che compare dopo l'avvio.
- **Dove**: limite dell'HAL di esempio di AOSP; da verificare sul tablet (caricatori USB-C `ucsi`).
- **Causa**: ricerca una volta sola all'avvio nell'HAL di esempio.
- **Soluzione**: sul Chuwi e sui PC `ac` e `battery` si caricano nel coldboot, prima del servizio; da verificare che anche `ucsi` sia pronto all'avvio (di solito la porta registra l'alimentatore anche senza cavo). Nella prova il servizio viene fermato prima di caricare `test_power`.
- **Stato**: aperto (caso aperto, da verificare sul tablet)
- **Regola per altri dispositivi**: l'HAL cerca batteria e alimentatori solo all'avvio.
- **Date**: 2026-12-07
- **Riferimenti**: hal/alimentazione/LEGGIMI.md, sezioni "Che cosa si e' trovato" e "Da verificare sul tablet"; commit 4ea895a, eff91fb
- **Fonti**: leggimi, git

### BAT-03 · Alimentatore e tasto di accensione non provati formalmente; batteria da tarare
- **Sintomo**: percentuale batteria visibile, ma alimentatore (`ADP1`) e tasto di accensione non sono ancora provati formalmente; la batteria (`BAT0`) è "da tarare".
- **Dove**: Chuwi Hi10 X1.
- **Causa**: non applicabile (prova non fatta).
- **Soluzione**: nessuna
- **Stato**: aperto
- **Date**: 2026-12-06
- **Riferimenti**: `USO.md`, sezioni 5 e 7; `ANALISI-TABLET.md`, riga Batteria
- **Fonti**: documenti

### BAT-04 · Tasto di accensione che potrebbe arrivare doppio (ACPI e intel-hid)
- **Sintomo**: ipotesi: se il tasto di accensione arriva doppio una pressione potrebbe spegnere e riaccendere lo schermo subito; non osservato.
- **Dove**: Chuwi (dispositivi "Power Button" due: ACPI fisso e PNP0C0C, "Sleep Button", "Intel HID events").
- **Causa**: non trovata (da verificare sul tablet).
- **Soluzione**: nessuna ancora; andrebbe filtrato per nome del dispositivo. Nessun `.kl`/`.idc` aggiuntivo serve per i tasti: EventHub li classifica KEYBOARD e usa `Generic.kl` (KEY_POWER 116, VOLUMEUP 115, VOLUMEDOWN 114, SLEEP 142, WAKEUP 143).
- **Stato**: aperto (da verificare)
- **Riferimenti**: hal/alimentazione/LEGGIMI.md, sezioni "Tasti" e "Da verificare sul tablet"; hal/sospensione/LEGGIMI.md, sezione "Da provare sul tablet" (punto 4)
- **Fonti**: leggimi

### BAT-05 · Senza batteria healthd scrive "No battery devices found" e il sistema si considera alimentato
- **Sintomo**: `healthd` scrive `No battery devices found`, `dumpsys battery` dice `present: false`, nessun alimentatore; il framework considera il dispositivo alimentato (`mIsPowered=true`).
- **Dove**: VM, PC fissi.
- **Causa**: stato della batteria sconosciuto = alimentato in `BatteryService.isPoweredLocked`.
- **Soluzione**: nessun intervento necessario; la prova (caso A di `prova-alimentazione.sh`) lo controlla.
- **Stato**: limite noto (comportamento corretto)
- **Riferimenti**: hal/alimentazione/LEGGIMI.md, sezione "Che cosa si e' trovato"
- **Fonti**: leggimi

### BAT-06 · Icona della batteria senza percentuale
- **Sintomo**: icona della batteria senza percentuale.
- **Dove**: Chuwi Hi10 X1, sessione 7.
- **Causa**: l'impostazione di AOSP è spenta e la live riparte da capo a ogni avvio.
- **Soluzione**: nessuna: proposto di accenderla di serie; l'utente preferisce lasciarla com'è in AOSP (la sceglie l'utente).
- **Stato**: limite noto
- **Date**: 2026-12-04
- **Riferimenti**: storia-piano.md: "Dopo la settima sessione sul Chuwi (2026-12-04, sera)"
- **Fonti**: storia

### BAT-07 · Fulmine di ricarica assente sull'Hi10 Max: il firmware non espone l'alimentatore (health HAL 3-E2)
- **Sintomo**: `dumpsys battery` dava AC, USB e Wireless `false` e niente fulmine di ricarica, pur con la batteria in carica; caso aperto dell'alimentatore USB-C/UCSI.
- **Dove**: Chuwi Hi10 Max dell'amico (`amici-2`, scatola nera 2026-12-07; Hi10 X1 anche citato nel commit). Sull'Hi10 X1 `ADP1` c'è e tutto funziona (secondo leggimi); il commit 4ea895a parla di "tablet Chuwi (Hi10 X1, Hi10 Max)" senza alimentatore nel kernel: fonti discordi sull'X1, vale la voce specifica di leggimi.
- **Causa**: il firmware/kernel espone solo `BAT1` (status `Charging`) e nessun alimentatore (ACPI `ADP1` a 0, nessun UCSI); Android disegna il fulmine da `chargerAcOnline/Usb/Wireless/Dock`; l'HAL di AOSP cerca batteria e alimentatori una sola volta all'avvio.
- **Soluzione**: servizio health nostro `android.hardware.health-service.chuwi` (binario 3-E2, decisione dell'utente 2026-12-07; commit a6958a3, 4ea895a, eff91fb; nella chiavetta dopo `amici-3`), derivato dall'esempio di AOSP (`hardware/interfaces/health/aidl/default`) con `HealthChuwi : public Health` che ridefinisce `UpdateHealthInfo`; `overrides` dell'esempio e di `charger`. Regola generica a ogni `getHealthInfo` su `/sys/class/power_supply`: alimentatore = voce con `type` diverso da `Battery`/`Unknown` e `scope` non `Device`; se c'è almeno un alimentatore decide il kernel; se non c'è alimentatore e la batteria è `CHARGING` -> `chargerAcOnline = true`; `FULL` -> true solo se prima era collegato (memoria nel processo); `DISCHARGING`, `NOT_CHARGING`, `UNKNOWN`, batteria assente: nessuna correzione. Proprietà `vendor.chuwi.health.alimentatore` = `vero`/`dedotto`/`nessuno` e tipo SELinux `vendor_chuwi_health_prop`; dominio `hal_health_default`. `prova-alimentazione.sh` caso D; la prova ferma il servizio health prima di `insmod test_power` e lo riavvia dopo (con il servizio acceso l'uevent di test_power lo sveglia prima che ueventd applichi l'etichetta: rifiuti SELinux innocui su "type").
- **Stato**: risolto, fulmine di ricarica (3-E2) confermato sul Max con `amici-4` (2026-12-07). Limiti noti: (1) con carica completa e tablet già collegato all'avvio del servizio il fulmine non compare finché lo stato non passa da `Charging`; (2) uno stato `Not charging` con cavo collegato non dà il fulmine; (3) solo `chargerAcOnline` è corretto: USB e Wireless restano quelli del kernel. Resta aperto il caso dell'alimentatore USB-C/UCSI tardivo (vedi scheda dedicata).
- **Regola per altri dispositivi**: per macchine con batteria ma senza alimentatore nel kernel (firmware senza ADP né UCSI), dedurre il collegamento dallo stato della batteria ("nessun alimentatore + batteria in carica → AC collegato"); ignorare le batterie di periferiche (`scope` `Device`, es. `hidpp_battery_0`).
- **Date**: 2026-12-07
- **Riferimenti**: hal/alimentazione/LEGGIMI.md, sezione "Servizio health nostro: alimentatore dedotto (binario 3-E2...)"; commit a6958a3, 4ea895a, eff91fb; ramo binario-3-E2; PIANO.md: Punto di ripresa; Registro dei gate (3-E2); storia-piano.md: "2026-12-07, mezzogiorno — scatola nera dell'amico analizzata", "2026-12-07, sera"
- **Fonti**: git, leggimi, piano, storia

### BAT-08 · Nessuna batteria vista dall'HAL di salute con SELinux enforcing
- **Unita a**: SEL-30 (stesso problema; dettagli nella scheda principale)

### BAT-09 · Senza health HAL `system_server` muore
- **Sintomo**: `BatteryService.java:528-535` rilancia `NoSuchElementException` e `system_server` muore; senza batteria l'HAL scrive "No battery devices found" e disattiva i controlli.
- **Dove**: AOSP `frameworks/base/.../BatteryService.java`.
- **Causa**: l'HAL health è obbligatorio.
- **Soluzione**: `android.hardware.health-service.example` (legge `/sys/class/power_supply`); funziona su un PC anche senza batteria.
- **Stato**: risolto (decisione)
- **Regola per altri dispositivi**: l'HAL health va sempre presente.
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md sezione 5 e Verifica 5
- **Fonti**: analisi

### BAT-10 · La pressione lunga del tasto di accensione apriva l'assistente invece del menu di spegnimento
- **Sintomo**: la pressione lunga del tasto di accensione apre l'assistente (predefinito AOSP `config_longPressOnPowerBehavior` = 5).
- **Dove**: tutti i dispositivi.
- **Causa**: predefinito di AOSP.
- **Soluzione**: overlay `device/overlay-sistema/res/values/config.xml` con valore 1 (menu di spegnimento); la pressione breve resta quella di AOSP.
- **Stato**: risolto
- **Riferimenti**: hal/alimentazione/LEGGIMI.md, sezione "Che cosa si e' trovato" (Pressione lunga)
- **Fonti**: leggimi

## Sospensione

### SOS-01 · Sospensione sul tablet non validata: modo s2idle o deep da scegliere e misurare
- **Sintomo**: provata in VM (20 cicli su 20); sul tablet la sospensione vera non è validata (mancano 20 cicli di prova e il consumo di una notte): se qualcosa non si risveglia, segnalarlo. `SystemSuspend.cpp:72` scrive sempre `mem` in `/sys/power/state`; `mem` può essere S0ix (`s2idle`) o S3 (`deep`); il criterio `auto` tiene la scelta del kernel (s2idle se il firmware dichiara Low Power S0 Idle, deep se c'è S3 e nessun S0ix), ma QEMU non misura consumi né dice quale convenga sul tablet; in QEMU `deep` richiede S3 attivo nel firmware virtuale (da verificare).
- **Dove**: Chuwi Hi10 X1 (Chuwi N100); AOSP `system/hardware/interfaces/suspend/aidl/default`; PC.
- **Causa**: cosa sia `mem` lo decide il kernel con `/sys/power/mem_sleep` e `mem_sleep_default=`; nessuna misura sul tablet (prove non fatte).
- **Soluzione**: nessuna patch (decisione: usare il servizio AOSP); misurare con `cat /sys/power/mem_sleep`. La riga di comando `chuwi.sospensione=auto|deep|s2idle` sovrascrive; esiti in `vendor.chuwi.sospensione.modo` e `.motivo` (`auto-s0ix`, `auto-s3`, `auto-kernel`, `auto-unico`, `cmdline`, `cmdline-non-disponibile`, `cmdline-scrittura-fallita`, `mem_sleep-assente`). Da provare sul tablet: 20 cicli, verifica di `low_power_idle_system_residency_us`, consumo su una notte; taratura da fare; sospensione generica da rifinire sul Chuwi.
- **Stato**: aperto (da misurare sul tablet). **Fonti discordi** sul modo del firmware: analisi (2026-11-27) deduce "quasi certamente solo S0ix", leggimi "atteso: solo s2idle (S0ix)"; documenti (USO.md, 2026-12-06, più recente) riporta "il firmware offre `s2idle` e `deep` (attivo `deep`)".
- **Regola per altri dispositivi**: controllare `mem_sleep` e `mem_sleep_default`; la sospensione è legata al modello (garantita solo sul Chuwi).
- **Date**: 2026-11-27 / 2026-12-06
- **Riferimenti**: b-hal.md sezione 6 e Verifica 11; USO.md sezioni 5 e 7; ANALISI-TABLET.md riga Sospensione; FATTIBILITA.md risposta b; hal/sospensione/LEGGIMI.md, sezioni "chuwi-sospensione", "Limiti e cosa NON si prova in QEMU" e "Da provare sul tablet"
- **Fonti**: analisi, documenti, leggimi

### SOS-02 · Sospensione: risveglio da mouse, tocco, tasto di accensione ACPI e coperchio non provati; coperchio non gestito
- **Sintomo**: mouse e tocco non svegliano il dispositivo; il coperchio non spegne lo schermo; QEMU non inoltra il tasto di accensione ACPI (`system_powerdown`) né il coperchio a una VM sospesa; Wi-Fi, Bluetooth e tocco non esistono nella VM; il comportamento del coperchio/cover (`config_lidControlsSleep`) non è toccato.
- **Dove**: binario 3-F (prove su immagine integrata in QEMU); tablet.
- **Causa**: non indicata nella fonte storia; limiti di QEMU (leggimi). Mouse e touch non svegliano per scelta di `chuwi-sospensione` (abilita solo tasti, coperchio e tastiere).
- **Soluzione**: nessuna; elencati come "da confermare" sul tablet (lista in `hal/sospensione/LEGGIMI.md`; anche decidere se la chiusura della cover debba spegnere lo schermo).
- **Stato**: aperto (leggimi: limite noto per QEMU, da provare sul tablet)
- **Date**: 2026-12-06
- **Riferimenti**: hal/sospensione/LEGGIMI.md, sezioni "Limiti e cosa NON si prova in QEMU" e "Da provare sul tablet"; storia-piano.md: "Esiti della notte" (3-F)
- **Fonti**: storia, leggimi

### SOS-03 · Il Bluetooth senza adattatore impedisce la sospensione per sempre (wakelock `bluetooth_gd_timer`)
- **Sintomo**: la macchina con lo schermo spento non si sospende mai: `dumpsys suspend_control_internal` mostra `Active` per sempre il wakelock `bluetooth_gd_timer`, `suspend_stats/success` resta 0 (provato: 0 sospensioni in minuti); con `cmd bluetooth_manager disable` si sospende subito.
- **Dove**: VM (QEMU, binario 3-F, immagine di `main` 7f2f766), PC senza Bluetooth, adattatore USB staccato.
- **Causa**: se il Bluetooth è acceso (lo è di partenza) e non c'è nessun controller, lo stack resta in `BLE_TURNING_ON` tenendo preso il wakelock `bluetooth_gd_timer` (lo prende all'avvio dello stack, `main/shim/stack_impl.cc`, e lo rilascia solo a avvio finito).
- **Soluzione**: servizio nativo `chuwi-sospensione` (`sospensione.c`, avviato a `boot_completed`): spegne il Bluetooth se 20 s dopo `boot_completed` non c'è nessun `hciN`, lo riaccende se l'adattatore compare dopo; scrive `vendor.chuwi.sospensione.bt=spegni|accendi` e init lancia `cmd bluetooth_manager disable|enable`; disattivabile con `chuwi.sospensione.bt=0`. `CICLI SOSPENSIONE: SI` 20/20 + riavvio e spegnimento. Nelle prove i servizi Bluetooth passavano da `sh -c` (entrypoint del dominio shell; scorciatoia da build di sviluppo) e gli script usavano la console seriale della VM sbagliata.
- **Stato**: aggirato (guardia da confermare; scorciatoia nel dominio `shell` da rifare in 6.1). Limiti: il comando è persistente, scrive `bluetooth_on`; nella live l'utente è in RAM e riparte a ogni avvio, in un'installazione servirà ricordare lo stato precedente; un utente che riaccende il Bluetooth a mano senza adattatore rimette il wakelock. (La storia lo dice "risolto con riserva", leggimi "aggirato".)
- **Regola per altri dispositivi**: sui dispositivi senza adattatore Bluetooth il Bluetooth va spento per consentire la sospensione.
- **Date**: 2026-12-05 / 2026-12-06
- **Riferimenti**: hal/sospensione/LEGGIMI.md, sezioni "Che cosa mancava" (punto 1) e "chuwi-sospensione"; commit 82b43e6, ed1bf69, eee52d9; `log/cicli-sospensione-2026-12-06-003907.log`; storia-piano.md: "Esiti della notte" (3-F)
- **Fonti**: leggimi, storia, git

### SOS-04 · Sospensione s2idle: risveglio e limiti di QEMU nelle prove
- **Sintomo**: la VM sospesa non si risvegliava / connessione adb persa dopo il risveglio.
- **Dove**: QEMU (cicli di sospensione).
- **Causa**: limiti di QEMU (nota aggiornata nei LEGGIMI).
- **Soluzione**: `cicli-sospensione.sh`: risveglio della VM sospesa all'inizio, connessione adb nuova dopo il risveglio, `--modo s2idle` (sospensione letta dalla console, risveglio solo da tastiera), `--simula risveglio-disabilitato`, `--attesa-risveglio`; prova s2idle e casi negativi.
- **Stato**: aggirato nelle prove
- **Date**: 2026-12-05 / 2026-12-06
- **Riferimenti**: commit ddd140b, 3041e2f, e0b6fa9, 210cad3, b0c326e
- **Fonti**: git

### SOS-05 · Risveglio dopo S3 su virtio-gpu: schermo della VM fermo (errori 0x1203 del kernel)
- **Sintomo**: dopo una S3 vera su virtio-gpu Android è a posto (stesso system_server e launcher, schermata giusta), ma il kernel segnala di continuo `virtio_gpu ... *ERROR* response 0x1203 (command 0x103/0x104/0x105)` (RESOURCE_ID non valido per SET_SCANOUT, FLUSH, TRANSFER) e lo schermo della VM resta fermo. (GRA-19, stesso problema: il percorso di spegnimento dello schermo, launcher a schermo spento e risveglio, è invece a posto).
- **Dove**: QEMU con virtio-gpu (solo VM).
- **Causa**: `virtgpu_freeze` azzera il dispositivo (`virtio_reset_device`) e `virtgpu_restore` ricrea gli oggetti solo se `hibernated`, non per S3: i buffer sono spariti sul lato QEMU. Difetto del driver virtio-gpu del kernel (non di HWC né della patch 0003). Le ipotesi sul percorso HWC (`SetPowerMode(kOn)` che esce se `IsActive()`, `CommitFrame` che toglie `power_mode`) sono state escluse: a schermo spento senza sospensione SurfaceFlinger va `Off` poi `On`, il launcher risponde al tocco in 0,02 s.
- **Soluzione**: non applicata (in VM il percorso di spegnimento dello schermo è a posto); correzione possibile indicata: trattare anche S3 come ibernazione in `virtgpu_freeze`. La prova di sospensione usa la scheda `std` (bochs).
- **Stato**: limite noto (solo VM, difetto del driver kernel; leggimi lo etichetta "aperto (limite del driver, solo VM)", piano "limite noto": stesso significato, etichette diverse); da riguardare sul tablet al capitolo 2 (da GRA-19)
- **Riferimenti**: grafica/LEGGIMI.md, sezioni "Prove in sospeso (VM libera)" e "Diagnosi: schermo spento, S3, vmware, sfondo nero"; hal/sospensione/LEGGIMI.md, sezione "Prove"; PIANO.md: Punto di ripresa (questioni aperte); Registro dei gate (1.5); storia-piano.md "Versioni complete delle voci accorciate in PIANO.md" (punto "Da riguardare sul tablet al capitolo 2")
- **Fonti**: leggimi, piano, storia

### SOS-06 · Le sorgenti di risveglio restano "disabled" (tastiere USB e PS/2 non svegliano)
- **Sintomo**: una macchina sospesa non si sveglierebbe con la tastiera (in QEMU non si vede perché QEMU sveglia comunque).
- **Dove**: tablet e PC; immagine Android.
- **Causa**: il kernel abilita `power/wakeup` solo del tasto di accensione ACPI e di poco altro; inoltre un `dontaudit` di `system_suspend` nascondeva i rifiuti sulle sorgenti di risveglio.
- **Soluzione**: `chuwi-sospensione` abilita `power/wakeup` per ogni dispositivo di input che sia tasto di accensione/sospensione/risveglio, coperchio o tastiera con le lettere, e di tutti i suoi antenati in sysfs (interfaccia USB, hub, controller xHCI: la catena per intero); mouse e touch non svegliano; dispositivi USB comparsi dopo sono visti entro 3 s; `vendor.chuwi.sospensione.risvegli` = quante sorgenti. Tolto il `dontaudit` di `system_suspend` sulle sorgenti di risveglio (ora etichettate da hal/sospensione). Deroga (BLU-16): `chuwi-sospensione` abilita `power/wakeup` anche del dispositivo USB dei soli controller Bluetooth Realtek (`idVendor` 0bda o `manufacturer` Realtek, gli unici per cui `btusb` fa `reset_resume`), per non azzerare il chip a ogni risveglio; gli altri controller (es. Intel dell'Hi10 X1) non si toccano. Rischio: il Bluetooth Realtek puo' svegliare il tablet, da verificare sul tablet.
- **Stato**: risolto (limite: tastiere con mappa insolita potrebbero non essere viste, in quanto il riconoscimento è dalle capacità del dispositivo: Invio, Q e spazio insieme)
- **Regola per altri dispositivi**: abilitare `power/wakeup` lungo tutta la catena di antenati sysfs, non solo sul dispositivo.
- **Date**: 2026-12-05
- **Riferimenti**: hal/sospensione/LEGGIMI.md, sezioni "Che cosa mancava" (punto 2) e "Limiti e cosa NON si prova in QEMU"; commit 2b21941, eee52d9
- **Fonti**: leggimi, git

### SOS-07 · suspend-service: "failed to read wakeup reasons: Bad file descriptor" a ogni risveglio
- **Sintomo**: `android.system.suspend-service` scrive 778 volte "failed to read wakeup reasons: Bad file descriptor", con "failed to read suspend time", "Re-opening wakeup_reason file" e "Error opening file, using path: /proc/self/fd/-1" (3-4 righe a ogni risveglio, logcat-024.log riga 638 dei registri dell'Hi10 Max del 2026-12-08).
- **Dove**: `system/hardware/interfaces/suspend/aidl/default/main.cpp:56-57` (apre `/sys/kernel/wakeup_reasons/last_resume_reason` e `last_suspend_time`), `SystemSuspend.cpp` (`readWakeupReasons`, `readSuspendTime`, riapertura da `/proc/self/fd/`).
- **Causa**: quei file li crea `kernel/power/wakeup_reason.c`, che esiste solo nel ramo Android del kernel (Android Common Kernel), non in Linux (controllato nei sorgenti del nostro kernel: assente). L'`open` fallisce una volta all'avvio, poi il servizio tiene fd = -1 e a ogni risveglio lo legge (EBADF) e prova a riaprirlo. Non è SELinux né un'etichetta.
- **Soluzione**: patch AOSP minima `patch-aosp/sospensione/0001-...`: con fd non valido si restituisce subito "motivo sconosciuto" / tempi a zero, senza leggere né riaprire (il risultato è lo stesso di prima, spariscono gli errori). Con un kernel che ha i file il comportamento non cambia. Il kernel non è stato modificato: non esiste un'opzione di config che crei i file; portare `wakeup_reason.c` (ganci in `kernel/irq`) è un lavoro a parte.
- **Stato**: risolto per il rumore nel registro; il motivo vero del risveglio resta non disponibile (limite del kernel di Linux)
- **Regola per altri dispositivi**: con un kernel di Linux (non ACK) mancano `/sys/kernel/wakeup_reasons/*`: i risvegli appaiono come "Unknown"; non è un guasto.
- **Date**: 2026-12-08
- **Riferimenti**: patch-aosp/sospensione/0001-suspend-senza-wakeup_reasons-niente-errori-ripetuti.patch; PIANO.md SN-4
- **Fonti**: registri, sorgenti

### SOS-08 · Ripresa dallo standby molto lenta (fino a ~18 s) con il Wi-Fi collegato
- **Sintomo**: riferito dall'amico. Logcat: `PowerManagerService: Screen on took 18552 ms` (17:18:45) e 8020 ms (17:42:45), `Looper: Slow delivery took 12491ms` in system_server. Ogni ciclo con il Wi-Fi collegato dura ~36 s (≈18 s per entrare, ≈18 s per uscire), mentre senza i timeout il riavvio dei processi richiede 60-100 ms.
- **Dove**: Chuwi Hi10 Max dell'amico (RTL8851BE, `rtw89_8851be`), chiave `amici-5`, registri della scatola nera del 2026-12-08 17:00-18:35 (archivio `~/log-chiavetta-android-20261208.zip`).
- **Causa**: la stessa di WIF-14 (WoWLAN con `wowlan_triggers=magic_pkt`: il firmware non risponde ai comandi c2h in sospensione).
- **Soluzione**: la stessa di WIF-14 (riga tolta da `wpa_supplicant.conf`, ramo `binario-A5-wowlan`).
- **Stato**: confermato sull'Hi10 X1 (amici-7, scatola nera del 2026-12-09: 33 cicli S3 col tasto, ripresa del kernel 1,9-2,8 s, `Screen on took` 2,85-3,67 s, Wi-Fi ricollegato in 1,3-3,5 s, nessun timeout); confermato sull'Hi10 Max (amici-8, 2026-12-09: `Screen on took` 531-725 ms contro 8-18 s di amici-5)
- **Regola per altri dispositivi**: vedi WIF-14 (WoWLAN spento di serie).
- **Date**: 2026-12-08
- **Riferimenti**: WIF-14; SOS-01; PIANO.md R-A5
- **Fonti**: registri

## Fotocamere

### FOT-01 · Posteriore del Hi10 X1 ruotata di 180 gradi o falso allarme (orientamento non verificato; patch DMI aggiunta e tolta)
- **Sintomo**: la scena della fotocamera posteriore sembra capovolta (tablet orizzontale, scritta capovolta, secondo l'utente); possibile rotazione di 180 gradi della posteriore.
- **Dove**: Chuwi Hi10 X1, `tablet-24`, binario 5-F; `camera_hal.yaml`.
- **Causa**: fonti discordi. Piano (`tablet-24`, 2026-12-06): falso allarme, la scritta capovolta era sulla scatola ripresa (gate 5.2). Git (2026-12-06): rotazione non dimostrata, l'immagine della posteriore è dritta; prima aggiunto un quirk DMI in `ipu-bridge` (kernel patch 0009), poi tolto. Storia ("2026-12-06, sera — dove siamo"): il firmware dichiara rotazione 0, la posteriore risulta ruotata di 180° secondo l'utente; correzione in `camera_hal.yaml` prevista dal binario 5-F, prova nelle quattro rotazioni (gate 5.3) ancora da fare, conferma sul tablet non riportata. Leggimi: in `camera_hal.yaml` di serie ci sono due voci del Chuwi COMMENTATE (`\_SB_.PC00.LNK1` anteriore e `\_SB_.PC00.LNK0` posteriore) da attivare solo se il gate 5.3 mostra immagine ruotata o capovolta.
- **Soluzione**: patch DMI annullata; helper e proprietà libcamera per gc5035/gc8034 (patch 0005, 0006); eventuale voce in `camera_hal.yaml` solo se il gate 5.3 lo richiede.
- **Stato**: aperto (verifica sul tablet nelle quattro rotazioni, gate 5.3, non riportata). Fonti discordi: piano e git lo danno per non dimostrato/chiuso, storia lo lascia aperto.
- **Regola per altri dispositivi**: l'orientamento delle fotocamere va verificato sul dispositivo, non preso dal solo valore dichiarato dal firmware.
- **Date**: 2026-12-06
- **Riferimenti**: 567232a, ddd7cd5, 9eba485; `camera_hal.yaml`; PIANO.md Registro dei gate (tablet-24, Gate 5.2); storia-piano.md "5-F Regolazione dei sensori", "2026-12-06, sera — dove siamo"; hal/fotocamera/LEGGIMI.md "Posizione e rotazione: generiche, dal firmware"
- **Fonti**: git, leggimi, piano, storia

### FOT-02 · Ordine delle fotocamere in `cam` non stabile
- **Sintomo**: l'ordine delle camere in `cam` non è stabile.
- **Dove**: Chuwi Hi10 X1, `tablet-24`.
- **Causa**: non trovata.
- **Soluzione**: nessuna riportata.
- **Stato**: aperto
- **Date**: 2026-12-06
- **Riferimenti**: PIANO.md Registro dei gate (tablet-24)
- **Fonti**: piano

### FOT-03 · Zero camere se il provider parte prima che i driver IPU6 abbiano creato i nodi
- **Sintomo**: ipotesi dal codice: zero camere fino a un riavvio del servizio.
- **Dove**: Chuwi (IPU6); da osservare sul tablet.
- **Causa**: libcamera enumera i dispositivi una volta (sysfs, niente udev).
- **Soluzione**: nessuna; rimedi possibili (ordine di avvio, nuovo tentativo) fuori da quel binario.
- **Stato**: aperto (da osservare)
- **Date**: non indicate
- **Riferimenti**: hal/fotocamera/LEGGIMI.md "Limiti e rischi"
- **Fonti**: leggimi

### FOT-04 · Possibile gara fra l'apertura del nodo video da parte del provider e chown/restorecon di ueventd
- **Sintomo**: ipotesi: se l'apertura fallisce la webcam non compare finché non la si ricollega.
- **Dove**: webcam vere sul tablet (non osservato).
- **Causa**: il provider apre il nodo appena `inotify` segnala la creazione; possibile gara con `chown`/`restorecon` di ueventd (solo ipotesi dal codice di AOSP, non osservata né cercata in modo mirato).
- **Soluzione**: nessuna.
- **Stato**: aperto (ipotesi)
- **Date**: non indicate
- **Riferimenti**: hal/webcam/LEGGIMI.md "Limiti e da provare sul tablet con una webcam vera"
- **Fonti**: leggimi

### FOT-05 · Requisiti libcamera sul driver del sensore: selection API, orientamento, HBLANK/VBLANK/PIXEL_RATE
- **Sintomo**: `camera_sensor_raw.cpp` richiede anche `V4L2_CID_CAMERA_ORIENTATION` e le selection CROP_BOUNDS/DEFAULT/CROP, altrimenti init `-EINVAL`; il driver GC5035 del 2020 non le ha.
- **Dove**: driver kernel dei sensori nostri.
- **Causa**: requisiti di libcamera non soddisfatti dai driver di partenza (da verificare quale ramo `raw` o `legacy` di `camera_sensor.cpp` sia usato).
- **Soluzione**: da completare nei driver. Le schede successive (leggimi, 2026-12-06) riportano che i driver del Chuwi espongono `camera_orientation` e `camera_sensor_rotation` e le camere funzionano, ma non dicono se la selection API sia stata aggiunta.
- **Stato**: aperto (non riverificato)
- **Date**: 2026-11-27
- **Riferimenti**: c-fotocamere.md sezione 3, Rischi 2
- **Fonti**: analisi

### FOT-06 · Matrice di compatibilità del camera provider: AIDL fino a V4 (intervallo 1-3 del provider RV)
- **Sintomo**: la prima consegna riportava "1-3" (ramo main web), smentito per `android17-release`: `compatibility_matrix.202604.xml:190-196` AIDL `1-4`; aidl_api camera.provider e camera.device versioni 1-4 + current. Rischio di versione oltre l'intervallo del provider RV.
- **Dove**: AOSP `hardware/interfaces/compatibility_matrices`.
- **Causa**: Android 17 può cambiare l'AIDL camera oltre la versione del provider (dedotto).
- **Soluzione**: ricontrollare `compatibility_matrix.202604.xml` all'inizio.
- **Stato**: aperto
- **Date**: 2026-11-27
- **Riferimenti**: c-fotocamere.md sezione 1, Rischi 8, Verifica 5
- **Fonti**: analisi

### FOT-07 · `external/libcamera` di AOSP è un fork ChromeOS vecchio, senza softISP né IPU6
- **Sintomo**: contrariamente a quanto letto in rete ("main vuoto"), `external/libcamera` ha 589 righe di `Android.bp`; è un fork ChromeOS "mtkisp7" (ultimo aggiornamento 23 apr 2025; pipeline imx8-isi, ipu3, mtkisp7, rkisp1, rpi, simple, uvcvideo, vimc, virtual); nessuna `software_isp`, nessun riferimento a ipu6; nessun prodotto lo include. Senza una modifica di conversione del formato dell'immagine nessuna fotocamera parte; mancano file di compilazione, regole SELinux e dichiarazione del servizio.
- **Dove**: sorgenti AOSP `external/libcamera`; AOSP 17, Chuwi Hi10 X1.
- **Causa**: componenti di AOSP inadeguati per le fotocamere integrate (copia vecchia di libcamera).
- **Soluzione**: libcamera recente ufficiale (serie 0.7.x, poi 0.8.0) aggiunta a parte al manifest; il fork serve solo come modello Soong; ponte libcamera-Android da Raspberry Vanilla (già scritto per Android 17) da adattare; due fornitori affiancati (AOSP external per USB, libcamera per le integrate); ordine: prima fotocamera virtuale in QEMU e webcam USB, poi le integrate. Ripiego di ultima risorsa: solo webcam USB (contrasta con "niente Android zoppo"). Le schede successive mostrano che le integrate sono state realizzate (vedi le schede su provider AIDL, NV12 e patch 0002-0011).
- **Stato**: aggirato (la parte "fotocamere non ancora fatte" dei documenti è superata)
- **Date**: 2026-11-27
- **Riferimenti**: c-fotocamere.md sezione 1 e Verifica 7; `FATTIBILITA.md` risposta c; `USO.md` sezione 7
- **Fonti**: analisi, documenti

### FOT-08 · Sensori GC5035 e GC8034: nessun driver mainline (né helper libcamera, né voce `ipu-bridge`); patch non ancora accettate
- **Sintomo**: `gc5035.c` e `gc8034.c` assenti dal mainline (`drivers/media/i2c` ha gc0308, gc0310, gc05a2, gc08a3, gc2145); `ipu-bridge` ha 33 HID, l'unico GalaxyCore è `INT0310`; i sensori sono visti dal firmware (`GCTI5035`, `GCTI8034`) ma l'IPU6 è attivo senza che sia legato nessun driver. GC5035: serie v4 del 2020 mai entrata (solo DT, nessun ACPI, nessuna selection API, nessun orientamento); GC8034: solo copia Rockchip 2017 in kernel vendor 5.10; `gc5035.c` fuori albero in Intel `ipu6-drivers` con problemi su ADL-M (issue #279). Dei sette patch della serie v2 solo due di `ipu-bridge` (3/7 e 6/7) sono accettati in media.git/next (attesi in Linux 7.5, non prima di marzo-aprile 2027); gli altri cinque (driver GC5035 e GC8034, crop, binning) sono ancora aperti. libcamera 0.7.2 non ha `CameraSensorHelper` né proprietà per i due sensori.
- **Dove**: Hi10 X1 (N100 = ADL-N coperto da `ipu6epadln`), kernel 7.3 (Debian e nostro), `kernel/patch/fotocamere/`.
- **Causa**: assenza di upstream; il supporto arriva dal progetto INTEL-CAMERA (`nic-fio/chuwi-hi10x1-cameras`, candidato al kernel 7.5). Ipotesi non verificata nell'analisi: ID ACPI e tabella `SSDB` da controllare sul tablet, senza i quali `ipu-bridge` non crea il grafo.
- **Soluzione**: applicare al kernel che compiliamo noi le patch del progetto `../INTEL-CAMERA` (driver GC5035/GC8034, voci in `ipu-bridge`), integrate fin da subito (decisione 2026-11-27); serve il firmware binario Intel IPU6 e libcamera con ISP software; helper e proprietà in libcamera (`hal/libcamera/patch/0005`, `0006`, vedi scheda dedicata). Al passaggio al 7.5 si tolgono le 2 patch di `ipu-bridge`, le altre restano finché non entrano. A fine 2026-12-06 le fotocamere funzionano (la frase dei documenti "oggi non funzionano" è superata).
- **Stato**: limite noto (patch nel nostro kernel, in attesa del mainline)
- **Regola per altri dispositivi**: le fotocamere integrate sono legate al modello (sensori e driver); garantite solo sul Chuwi. Per le webcam USB vale l'HAL di AOSP (solo MJPEG).
- **Date**: 2026-11-25 / 2026-11-27 / 2026-12-06
- **Riferimenti**: c-fotocamere.md sezione 3, Rischi 2; difetti-di-terzi.md (Adattamenti); `ANALISI-TABLET.md` punto 2; `FATTIBILITA.md` "Cosa va costruito" (Kernel) e risposta c; `USO.md` sezione 7; `kernel/esterni/chuwi-hi10x1-cameras`; storia-piano.md "Fotocamere (2026-12-06, notizia dall'utente)"
- **Fonti**: analisi, documenti, storia

### FOT-09 · Qualità e funzioni limitate delle camere con ISP software (rumore, niente autofocus, niente lens shading, niente miniatura, camere concorrenti, torcia, solo CPU)
- **Sintomo**: immagine rumorosa, saturazioni; mancano autofocus, riduzione rumore, pixel difettosi, lens shading; Ccm spento di default; nessuna miniatura JPEG per sorgenti RGB (il `Thumbnailer` vuole NV12); camere concorrenti non supportate; torcia e camere logiche no; lo scatto JPEG non è coperto dalla prova; la CPU a bassa potenza fatica (su x86 recente va bene); la softISP usa la CPU (`LIBCAMERA_SOFTISP_MODE=cpu`), non la GPU; GPU ISP in 0.7 "preliminare"; non determinabile se EGL/GLES di Mesa 3d in AOSP 17 funzioni in contesto surfaceless nel provider.
- **Dove**: libcamera 0.7.2/0.8 pipeline `simple` con ISP software; N100; Chuwi con sensori gc5035/gc8034.
- **Causa**: limiti della softISP; GPU (EGL/GLES) nella softISP spenta (richiederebbe EGL/GLES di Mesa/ANGLE nel processo, da provare); `Thumbnailer` che richiede NV12.
- **Soluzione**: nessuna; sufficiente per videochiamate/browser, non per foto di qualità (dedotto); helper del sensore per la qualità (vedi scheda dedicata); EGL surfaceless da provare su QEMU; GPU da riprendere se serve.
- **Stato**: limite noto
- **Date**: 2026-11-27 / 2026-12-06
- **Riferimenti**: c-fotocamere.md sezione 2, Rischi 5, Verifica 8; hal/fotocamera/LEGGIMI.md "Limiti e rischi"; hal/libcamera/LEGGIMI.md (sezione "Scelta: Soong con codice pre-generato...")
- **Fonti**: analisi, leggimi

### FOT-10 · ISP software `simple`: un solo flusso elaborato (flussi Android di dimensioni diverse falliscono)
- **Sintomo**: più flussi Android di dimensioni diverse nella stessa configurazione falliscono; anteprima + JPEG della stessa dimensione va, di dimensioni diverse no.
- **Dove**: pipeline `simple` con ISP software (Chuwi).
- **Causa**: l'ISP software `simple` ha un solo flusso elaborato.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non indicate
- **Riferimenti**: hal/fotocamera/LEGGIMI.md "Limiti e rischi"
- **Fonti**: leggimi

### FOT-11 · Webcam USB: l'external HAL di AOSP accetta solo MJPEG (e Z16)
- **Sintomo**: formati accettati solo `V4L2_PIX_FMT_MJPEG` e `Z16` per le camere di profondità (`ExternalCameraDevice.cpp:38-43`, "Only support MJPEG for now"); YUYV/NV12 non supportati: le webcam che offrono solo YUYV/NV12 non compaiono e non funzionano (la gran parte è MJPEG). Livello hardware EXTERNAL, nessun controllo ISP né profili camcorder. Una webcam USB è provata solo con una finta in macchina virtuale.
- **Dove**: AOSP `hardware/interfaces/camera/device/default`, AOSP 17, tutti i dispositivi.
- **Causa**: limite del componente di AOSP.
- **Soluzione**: nessuna conversione; alternativa "libcamera per tutto" scartata (serve la patch NV12 e una RFC YUYV->NV12 non verificata come integrata).
- **Stato**: limite noto
- **Regola per altri dispositivi**: verificare che la webcam trasmetta in MJPEG; le webcam solo-YUYV non sono supportate dall'external HAL.
- **Date**: 2026-11-27
- **Riferimenti**: c-fotocamere.md sezione 4, Verifica 4, Rischi 6; `FATTIBILITA.md` risposta c; `USO.md` sezione 7; hal/webcam/LEGGIMI.md "Come funziona" e "Limiti"
- **Fonti**: analisi, documenti, leggimi

### FOT-12 · Webcam USB: limiti e cose non provate (id che cambia, uso leggero, hub USB, USB 3, sospensione)
- **Sintomo**: gli id `/dev/videoN` crescono a ogni collegamento (i numeri non si riusano subito), quindi l'id della fotocamera cambia; niente controlli dell'ISP né profili camcorder (limiti di AOSP per le webcam esterne); non provati: `uvcvideo` e stack USB, descrittori reali, alimentazione e hub USB, webcam USB 3, 1080p e 60 fps, microfono della webcam, qualità e orientamento, sospensione/ripresa con webcam collegata, collegamento a schermo spento.
- **Dove**: Chuwi (il touchscreen si scollega con l'hub, vedi scheda), tablet; provato solo con un surrogato in QEMU.
- **Causa**: limiti di AOSP e della prova.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non indicate
- **Riferimenti**: hal/webcam/LEGGIMI.md "Limiti e da provare sul tablet con una webcam vera"
- **Fonti**: leggimi

### FOT-13 · Camere doppie e ignore-list fragile con IPU6 (`/dev/videoN` non stabili)
- **Sintomo**: per non avere camere doppie fra external HAL e libcamera serve la lista `ignore` dei nodi IPU6, ma gli id `/dev/videoN` non sono stabili.
- **Dove**: `/vendor/etc/external_camera_config.xml` (`ExternalCameraUtils.cpp:49`).
- **Causa**: numerazione dei nodi video dipendente dall'enumerazione.
- **Soluzione**: libcamera senza pipeline `uvcvideo`; i nodi IPU6 sono comunque scartati dal filtro formati (non MJPEG).
- **Stato**: aggirato
- **Date**: 2026-11-27
- **Riferimenti**: c-fotocamere.md sezione 4, Verifica 3
- **Fonti**: analisi

### FOT-14 · Id dei sensori nei dati dei driver legati all'attuale firmware (LNK0/LNK1)
- **Sintomo**: gli id dei sensori nei dati dei driver sono quelli dell'attuale firmware; `ipu-bridge` li chiama LNK0/LNK1.
- **Dove**: Chuwi.
- **Causa**: id derivati dal firmware ACPI.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non indicate
- **Riferimenti**: hal/fotocamera/LEGGIMI.md "Limiti e rischi"
- **Fonti**: leggimi

### FOT-15 · Interruttore delle funzioni camera: `camera.any`/`.front`/`camera` dichiarate di serie
- **Sintomo**: un prodotto senza fotocamere integrate (solo webcam USB) non deve dichiarare le funzioni; `prova-webcam.sh` esigeva l'assenza di `camera.any`.
- **Dove**: prodotto/build.
- **Causa**: le funzioni (`android.hardware.camera`, `.any`, `.front`) sono file statici, dichiarati di serie per decisione dell'utente (2026-12-06).
- **Soluzione**: `CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI=false` per un prodotto senza fotocamere integrate; `prova-webcam.sh` non esige più l'assenza di `camera.any`.
- **Stato**: aggirato; dal 2026-12-08 superata da FOT-41 (funzioni in due APEX accesi o spenti all'avvio secondo l'hardware; l'interruttore resta per i prodotti senza fotocamere)
- **Date**: 2026-12-06 / 2026-12-08
- **Riferimenti**: hal/fotocamera/LEGGIMI.md "Funzioni dichiarate"; hal/webcam/LEGGIMI.md
- **Fonti**: leggimi

### FOT-16 · Webcam finta in QEMU: `dummy_hcd` non supporta iso
- **Unita a**: STR-08 (stesso problema; dettagli nella scheda principale)

### FOT-17 · Fotocamere integrate: cameraserver di Android 17 accetta solo provider AIDL (la HAL libcamera è legacy)
- **Sintomo**: la HAL di libcamera (camera3 "legacy", `camera_module_t`, `CAMERA_MODULE_API_VERSION_2_4`) non si collega a cameraserver; le matrici FCM 8, 202404, 202504, 202604, 202704 elencano `android.hardware.camera.provider` solo AIDL (HIDL 2.4-7 solo nella matrice 7); il provider HIDL con caricamento legacy è ancora in tree (`LegacyCameraProviderImpl_2_4.cpp`) ma inutilizzabile; AOSP non ha un involucro AIDL universale per le HAL legacy (c'è solo il provider external).
- **Dove**: libcamera 0.7.x, Android 17 (AOSP `android17-release`, `hardware/interfaces/camera`).
- **Causa**: l'HAL di libcamera non è stata convertita ad AIDL; il provider di riferimento Google poggia su un livello HWL (strada più pesante).
- **Soluzione**: usato il provider AIDL del ramo `android-17.0` di Raspberry Vanilla (`android_external_libcamera`, commit 793e81e7733a; ~3500 righe Apache-2.0 derivate dal provider HIDL "legacy" di AOSP, `LibcameraProvider.cpp`, istanza `libcamera/0`), copiato in `hal/fotocamera/terzi/raspberry-vanilla/` (decisione dell'utente 2026-12-06; niente download) insieme all'external HAL AOSP (`external/0`) in due istanze VINTF. Niente APEX nell'implementazione finale: tutto in /vendor (l'analisi aveva ipotizzato l'APEX `com.android.hardware.camera.libcamera`). Modulo `camera.libcamera` e `ro.hardware.camera=libcamera`. Scriverne uno nostro sarebbe stato molto più lavoro. Camere concorrenti non supportate.
- **Stato**: risolto
- **Date**: 2026-11-27 (analisi), 2026-12-06 (adozione)
- **Riferimenti**: c-fotocamere.md sezione 1, Verdetto, Verifica 5, 6, 9; hal/fotocamera/LEGGIMI.md "Architettura"; hal/fotocamera/terzi/raspberry-vanilla/LEGGIMI.md
- **Fonti**: analisi, leggimi

### FOT-18 · Trappola NV12: la HAL libcamera non avvia nessuna camera con ISP software o UVC (nessuna camera che produca NV12)
- **Sintomo**: "Failed to map mandatory Android format" e `-EINVAL`; nessuna camera visibile/parte. La HAL accetta come YUV_420_888 e IMPLEMENTATION_DEFINED (formati obbligatori per Android) solo camere con NV12/NV21 nativi (`camera_capabilities.cpp`, anche nel fork `:78`); la softISP produce solo RGB (RGB888/BGR888/XRGB8888...), le UVC danno YUYV/MJPEG; il post-processore YUV accetta solo NV12 in = out, solo riduzione; anche `vimc` esce RGB.
- **Dove**: libcamera HAL Android; ISP software `simple`, IPU6, UVC, vimc.
- **Causa**: mappatura obbligatoria dei formati nella HAL.
- **Soluzione**: patch 0003 `0003-android-hal-conversione-nv12.patch` (la serie 0001-0004 secondo difetti-di-terzi.md): ripiega su RGB888/BGR888 e converte in NV12 con libyuv (`ARGBToNV12`; escursione piena, due passaggi RGB -> I420 -> NV12); il flusso con sorgente RGB è `Internal` (buffer lineari BLOB, post processor `PostProcessorRgb`) e altri flussi della stessa dimensione sono `Mapped` su di esso; il buffer interno torna al pool a fine richiesta; corretto il formato del buffer di destinazione (NV12 o MJPEG). Costo: CPU del N100, un frame in più; manutenzione fuori dall'upstream.
- **Stato**: risolto (patch adottata)
- **Regola per altri dispositivi**: qualunque camera che non produca NV12 nativo (solo RGB/Bayer con ISP software) richiede la conversione verso NV12 nella HAL.
- **Date**: 2026-11-27 / 2026-12-06
- **Riferimenti**: c-fotocamere.md sezione 7, Rischi 3; difetti-di-terzi.md (Adattamenti libcamera); hal/fotocamera/LEGGIMI.md patch 0003; hal/libcamera/LEGGIMI.md (tabella patch e "Trappola NV12"); hal/libcamera/patch/0001-0004
- **Fonti**: analisi, leggimi

### FOT-19 · HAL libcamera non adatta ad AOSP 17 così com'è: adattamenti e primi errori di compilazione (patch 0002)
- **Sintomo**: la HAL `src/android` di libcamera (0.8.0) non funziona su Android 17 senza adattamenti (gralloc, modulo camera, camere senza `FrameDurationLimits`, ...); errori di compilazione e di prova alla prima compilazione (binari 5-B, 5-C).
- **Dove**: Android 17, libcamera 0.8.0; server (compilazione AOSP) e QEMU con vimc.
- **Causa**: adattamenti necessari (vecchio gralloc libhardware, camere virtuali senza `FrameDurationLimits` scartate, `ScalerCrop` e `FaceDetectMode` presunti, un solo fd per piano, zero buffer per flusso); nei primi errori causa non trovata.
- **Soluzione**: patch 0002 `0002-android-hal-su-aosp.patch` (adattamenti di Raspberry Vanilla): buffer con `GraphicBufferAllocator` (libui); modulo camera 2.5; camere senza `FrameDurationLimits` (vimc) non scartate; `ScalerCrop` e `FaceDetectMode` solo se la camera li ha; un fd per piano; almeno un buffer per flusso. Errori iniziali: licenses; formato BGR888 prima; formati nella `StreamConfiguration` per vimc; `dontaudit default_prop`; soglia dei valori distinti nel controllo dei fotogrammi (barre SMPTE di vimc: 11 valori); nome del file dei dati degli IPA (`filename` in `prebuilt_etc`).
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: bf39837, cd8b2db, cd87fa8; hal/fotocamera/LEGGIMI.md "Patch alla HAL di libcamera"
- **Fonti**: git, leggimi

### FOT-20 · Provider di Raspberry Vanilla: SIGABRT di Scudo per doppia liberazione dell'handle del buffer di ingresso
- **Sintomo**: Scudo `invalid chunk state when deallocating`, SIGABRT durante l'uso normale in Chromium (tombstone del 2026-12-06 16:29); doppia liberazione dei release fence.
- **Dove**: Chuwi con fotocamere integrate, Chromium; `hal/fotocamera/terzi/` (provider di Raspberry Vanilla); ramo `binario-5-C-crash`.
- **Causa**: `LibcameraDeviceSession::ResultBatcher::freeReleaseFences` liberava due volte l'handle del buffer di ingresso e chiudeva descrittori che sono dell'AIDL.
- **Soluzione**: correzione nostra nel codice copiato (marcata `CHUWI-ANDROID`): libera solo la struttura di ogni handle; revisore APPROVATO, ramo unito in `main` (ac93c78). `tablet-30`: 0 crash, 0 tombstone, Chromium con le due fotocamere e foto scattate. Nota di numerazione: il git chiama "patch 0010" la correzione (con controllo di `mModule` e prova con ripetizioni e scatto JPEG) mentre leggimi e storia indicano 0010 come rifiniture della 0009 e le correzioni del provider come modifiche nel codice copiato (fonti discordi sul numero).
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 006b5af, ac93c78; hal/fotocamera/LEGGIMI.md (tabella "Che cosa c'e'", riga `terzi/raspberry-vanilla/`); hal/fotocamera/terzi/raspberry-vanilla/LEGGIMI.md (modifica 1); difetti-di-terzi.md voce 7; prova della 5-C; storia-piano.md "2026-12-06, pomeriggio — fotocamere nelle app (capitolo 5)"
- **Fonti**: analisi, git, leggimi, storia

### FOT-21 · Provider di Raspberry Vanilla: descrittore del `releaseFence` rimasto aperto; blob/fence
- **Sintomo**: l'fd originale dei `releaseFence` dei risultati restava aperto; problemi con i `releaseFence` (insieme allo scatto JPEG non corretto).
- **Dove**: provider AIDL copiato da Raspberry Vanilla (`LibcameraDeviceSession.cpp`).
- **Causa**: la costruzione dei `releaseFence` usava `dupToAidl`, mentre la HAL libcamera cede la proprietà dell'fd.
- **Soluzione**: `makeToAidl` al posto di `dupToAidl` (marcata `CHUWI-ANDROID`); LEGGIMI di terzi; correzioni di revisione. Esito: `tablet-30` (messaggio PIANO 5e7a5d4): fotocamere in Chromium con foto e senza crash.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 4414090; hal/fotocamera/terzi/raspberry-vanilla/LEGGIMI.md (modifica 2)
- **Fonti**: git, leggimi

### FOT-22 · Provider di Raspberry Vanilla: SIGSEGV 0x10 in `notifyDeviceStateChange` se la HAL non si è caricata (`mModule` nullo)
- **Sintomo**: SIGSEGV 0x10 in `LibcameraProvider::notifyDeviceStateChange` se `mModule` è nullo (HAL non caricata); SIGSEGV alle aperture ripetute della fotocamera.
- **Dove**: provider AIDL copiato da Raspberry Vanilla (`provider/LibcameraProvider.cpp`).
- **Causa**: mancato controllo di `mModule` nullo.
- **Soluzione**: la notifica si ignora se `mModule` è nullo (marcata `CHUWI-ANDROID`).
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 006b5af, 4414090; hal/fotocamera/terzi/raspberry-vanilla/LEGGIMI.md (modifica 3); hal/fotocamera/LEGGIMI.md; difetti-di-terzi.md voce 7
- **Fonti**: analisi, git, leggimi, storia

### FOT-23 · Chromium cade con "At least one stream configuration for IMPLEMENTATION_DEFINED must exist" (flussi sotto 30 FPS scartati, patch 0007)
- **Sintomo**: spariva tutto tranne il BLOB (solo BLOB annunciato) e Chromium cadeva all'apertura delle fotocamere con `At least one stream configuration for IMPLEMENTATION_DEFINED must exist`; nessun flusso YUV con sensori sotto 30 FPS.
- **Dove**: Chuwi Hi10 X1 (trovato su `tablet-26`, build `tablet-26`-`tablet-29`); sensori gc5035/gc8034 con ISP software; QEMU con HAL sostitutiva.
- **Causa**: `camera_capabilities.cpp` scartava i flussi non JPEG sotto i 30 FPS (filtro da CTS/IPU3); gc5035/gc8034 con ISP software fanno 24 FPS (frontale) e 19 FPS (posteriore) alla massima risoluzione.
- **Soluzione**: patch 0007 `0007-android-hal-flussi-yuv-sotto-30fps.patch`: il filtro vale solo se la camera ha almeno un flusso YUV/RGB a 30 FPS o più; altrimenti restano tutti (frame rate annunciato: quello reale del sensore). Il ripiego BGR888/RGB888 era valido (`cam -I` offre BGR888/RGB888). Insieme alla 0008 (vedi scheda successiva): provate con bind mount della HAL; frontale e posteriore funzionano in Chromium (~29 FPS) su `tablet-29`; `tablet-30` crash del provider corretti, 0 tombstone. Ramo `binario-5-C-yuv`.
- **Prova automatica**: adattata a Firefox (R-A10 punto 1, STR-59): `prova-pagina-fotocamera-qemu.sh` → `PAGINA FOTOCAMERA QEMU: SI` (anteprima, foto, registrazione, videochiamata locale VP8 di 60 s nel Firefox della VM, permessi dalle preferenze del profilo). Di nuovo nel collaudo generale.
- **Stato**: risolto
- **Regola per altri dispositivi**: sensori con ISP software sotto i 30 FPS non vanno filtrati.
- **Date**: 2026-12-06
- **Riferimenti**: 1189e33, ac93c78; hal/libcamera/patch/0007; hal/fotocamera/LEGGIMI.md patch 0007; difetti-di-terzi.md voce 8; PIANO.md Registro dei gate (tablet-26, tablet-30); storia-piano.md "2026-12-06, pomeriggio — fotocamere nelle app (capitolo 5)"
- **Fonti**: analisi, git, leggimi, piano, storia

### FOT-24 · `configureStreams` falliva (-EINVAL): `bufferCount` a 0 nelle `StreamConfiguration` della HAL (patch 0008)
- **Sintomo**: nessuna sessione di cattura si creava sul tablet (`configureStreams` -EINVAL, numero di buffer non impostato); in QEMU con vimc passava; Chromium in crash.
- **Dove**: Chuwi; pipeline `simple`; build `tablet-26`-`tablet-29`.
- **Causa**: le `StreamConfiguration` costruite dalla HAL (patch 0003) avevano `bufferCount` 0; la pipeline `simple` lo corregge e la configurazione risulta "Adjusted" (vimc non controlla bufferCount).
- **Soluzione**: patch 0008 `0008-android-hal-numero-buffer-predefinito.patch`: le configurazioni portano anche il `bufferCount` predefinito della camera. Provato sul tablet (`tablet-26` con la HAL sostituita a mano): 0x22/0x23 presenti, fotogrammi da entrambe le camere a 640x480, 1280x720, 1920x1080.
- **Prova automatica**: adattata a Firefox (R-A10 punto 1, STR-59): `prova-pagina-fotocamera-qemu.sh` → `PAGINA FOTOCAMERA QEMU: SI` (anteprima, foto, registrazione, videochiamata locale VP8 di 60 s nel Firefox della VM, permessi dalle preferenze del profilo). Di nuovo nel collaudo generale.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 1189e33; hal/libcamera/patch/0008; hal/fotocamera/LEGGIMI.md patch 0008; storia-piano.md "2026-12-06, pomeriggio — fotocamere nelle app (capitolo 5)"
- **Fonti**: analisi, git, leggimi, storia

### FOT-25 · Anteprima della fotocamera a strisce con larghezze non allineate (stride NV12 del gralloc, patch 0009/0010)
- **Sintomo**: con larghezze non allineate (Chromium chiede 1300x982 e 2600x1964) l'anteprima usciva a strisce orizzontali.
- **Dove**: Chuwi, Chromium, gralloc minigbm; build `tablet-26`, `tablet-29`.
- **Causa**: i buffer YCbCr_420_888 di destinazione non sono stretti: il gralloc allinea lo stride; la HAL assumeva NV12 con stride = larghezza e piani contigui (limite noto di libcamera: Android non offre una API per il layout; con minigbm andava per larghezze multiple di 64 e altezze 240-720; 1080 poteva avere l'altezza allineata).
- **Soluzione**: patch 0009 `0009-android-hal-layout-gralloc-nv12.patch`: `CameraBuffer` (`mm/generic_camera_buffer.cpp`) chiede stride e offset reali del piano dei colori al mapper (`GraphicBufferMapper::lockYCbCr`, solo per leggere il layout); i post processor `yuv`/`rgb` usano stride e lunghezze reali a ogni fotogramma. Se il layout non è NV12 (chroma_step 2, Cr = Cb + 1) o la richiesta fallisce, ripiego sul layout stretto con un avviso nel logcat. Patch 0010: avviso di ripiego una sola volta, controllo stride >= larghezza, commento di `configure()` (osservazioni del revisore). Ramo `binario-5-C-stride`.
- **Prova automatica**: adattata a Firefox (R-A10 punto 1, STR-59): `prova-pagina-fotocamera-qemu.sh` → `PAGINA FOTOCAMERA QEMU: SI` (anteprima, foto, registrazione, videochiamata locale VP8 di 60 s nel Firefox della VM, permessi dalle preferenze del profilo). Di nuovo nel collaudo generale.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 48e910a; hal/libcamera/patch/0009, 0010; hal/fotocamera/LEGGIMI.md patch 0009 e 0010 e "Limiti e rischi"; PIANO.md Registro dei gate (tablet-26, tablet-30); storia-piano.md "2026-12-06, pomeriggio"
- **Fonti**: analisi, git, leggimi, piano, storia

### FOT-26 · Foto JPEG con coda di zeri: blob scritto in fondo al dmabuf arrotondato (patch 0011)
- **Sintomo**: scatto JPEG non corretto: il client riceveva l'intero buffer (1,6 MB per 1280x720) con una coda di zeri; intestazione del blob JPEG nel punto sbagliato.
- **Dove**: Chuwi, entrambe le camere; HAL fotocamera.
- **Causa**: `camera3_jpeg_blob` veniva scritto in fondo al dmabuf arrotondato alla pagina e non in fondo al buffer BLOB logico.
- **Soluzione**: patch 0011 `0011-android-hal-jpeg-blob-dimensione-logica.patch`: il blob va in fondo al buffer BLOB logico (larghezza gralloc, via `GraphicBufferMapper::getWidth`). Provato sul tablet, entrambe le camere, fino a 3272x2448.
- **Prova automatica**: adattata a Firefox (R-A10 punto 1, STR-59): `prova-pagina-fotocamera-qemu.sh` → `PAGINA FOTOCAMERA QEMU: SI` (anteprima, foto, registrazione, videochiamata locale VP8 di 60 s nel Firefox della VM, permessi dalle preferenze del profilo). Di nuovo nel collaudo generale.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 4414090; hal/libcamera/patch/0011; hal/fotocamera/LEGGIMI.md patch 0011; difetti-di-terzi.md voce 8
- **Fonti**: analisi, git, leggimi

### FOT-27 · Frontale a piena risoluzione: fotogrammi vuoti con `csi2 error: Transfer FIFO overflow` (ipu6, PM QoS)
- **Sintomo**: fotogrammi vuoti con `csi2 error: Transfer FIFO overflow` (frontale a 2600x1964, piena risoluzione).
- **Dove**: tablet Chuwi Hi10 X1 (ipu6, ISYS), `tablet-24`, `tablet-26`, binario 5-F.
- **Causa**: latenza PM QoS dell'ISYS troppo alta con gli stati C6/C8 (git); il piano aveva ipotizzato modo o frequenza di collegamento; la storia non indica la causa ma solo la correzione QoS.
- **Soluzione**: patch kernel 0009 (`kernel/patch/`): latenza PM QoS dell'ISYS 100 us; `tablet-26`: 10/10 fotogrammi buoni a 2600x1964. Nota: il commit ddd7cd5 compare anche nella scheda sul quirk DMI della posteriore (patch 0009 DMI poi tolta).
- **Stato**: risolto
- **Regola per altri dispositivi**: su ipu6 impostare la latenza PM QoS dell'ISYS a 100 us per evitare i FIFO overflow del CSI-2 con gli stati C6/C8.
- **Date**: 2026-12-06
- **Riferimenti**: ddd7cd5; PIANO.md Registro dei gate (tablet-24, tablet-26); storia-piano.md "5-F Regolazione dei sensori", "2026-12-06, pomeriggio"
- **Fonti**: git, piano, storia

### FOT-28 · Fotocamere morte dopo ogni sospensione S3 (ipu6 resume; posteriore con errore I2C -121)
- **Sintomo**: dopo ogni sospensione S3 le fotocamere sono morte fino al riavvio (`isys port open ready failed 0 / Device close failure -16`); dopo la S3 la posteriore moriva (gc8034 I2C -121). Su `tablet-26` (FOT-39, stesso problema): dopo la sospensione la frontale funzionava ma la posteriore restava morta (gc8034 I2C -121).
- **Dove**: Chuwi Hi10 X1 (ipu6; `tablet-26`, `tablet-29`, `tablet-30`); il tablet va in S3 da solo dopo ~2 min a schermo spento, anche con l'alimentatore.
- **Causa**: (1) al risveglio `ipu6_resume()` (`drivers/media/pci/intel/ipu6/ipu6.c`, uguale upstream) chiama `pm_runtime_resume_and_get` sul figlio psys con il runtime PM ancora disabilitato: fallisce ("Failed to get runtime PM"), ritorna 0 e non riautentica il firmware ISYS (secure mode); (2) il provider tiene aperto il subdev del dw9714 -> device link -> gc8034 sempre runtime active; i driver gc5035 e gc8034 avevano solo `RUNTIME_PM_OPS`.
- **Soluzione**: patch kernel 0010 (ipu6: riautentica il firmware al risveglio senza runtime PM dei figli) e 0011 (sensori spenti/riaccesi attorno alla S3: `SYSTEM_SLEEP_PM_OPS(pm_runtime_force_suspend, pm_runtime_force_resume)` in gc5035 e gc8034); `prova-fotocamere-sospensione.sh`; con `tablet-29` prova sospensione 5/5 SI (0010+0011); `tablet-30`: sospensione SI. Consegna per la sessione dei driver dell'utente in `/media/CONSEGNA-driver-sospensione.md` (urgente prima dell'accettazione in mainline); correzione proponibile a linux-media. Candidata iniziale: alimentare psys con `ipu6_buttress_power()` nel resume del PCI. `prova-fotocamere-sospensione.sh` anche a 1 ciclo SI (`tablet-29`, `tablet-30`); la patch 0010 (firmware riautenticato) riguarda la frontale, la 0011 la posteriore.
- **Stato**: risolto (con patch kernel; il caso limite S3 annullata con stream aperto resta da trattare, nota del revisore)
- **Regola per altri dispositivi**: i driver dei sensori camera devono avere `SYSTEM_SLEEP_PM_OPS` con `pm_runtime_force_suspend/resume` oltre alle operazioni di runtime PM; la sospensione va provata con la fotocamera usata.
- **Date**: 2026-12-06
- **Riferimenti**: 29c308c, 30acaf3, 56ed62b; ramo `binario-5-G`; `kernel/patch/` 0010, 0011; `/media/CONSEGNA-driver-sospensione.md`; storia-piano.md "Scoperta del 2026-12-06 (5-F)", "2026-12-06, pomeriggio — fotocamere nelle app (capitolo 5)"; PIANO.md Registro dei gate (tablet-26, 29, 30)
- **Fonti**: git, storia, piano

### FOT-29 · Messa a fuoco della posteriore mancante (modulo `dw9714` non compilato)
- **Sintomo**: modulo del VCM mancante nel kernel (messa a fuoco della posteriore assente). Sul tablet mancava il driver `dw9714` del motore di messa a fuoco (`GCTI8034:00-VCM`).
- **Dove**: tablet Chuwi (`tablet-23`).
- **Causa**: driver `dw9714` non compilato (`CONFIG_VIDEO_DW9714` non impostato).
- **Soluzione**: `CONFIG_VIDEO_DW9714=m` (VCM della posteriore) e controllo. Acceso alla compilazione successiva del kernel; `dw9714` caricato su `tablet-24`.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 9430733; PIANO.md Registro dei gate (tablet-23, tablet-24, Gate 5.1)
- **Fonti**: git, piano

### FOT-30 · Immagini molto scure e verdastre: libcamera non conosce i sensori gc5035/gc8034 (helper, black level, proprietà)
- **Sintomo**: immagini molto scure e verdastre, niente AGC (`tablet-24`); qualità (non avvio): mancano `CameraSensorHelper` e le voci di `camera_sensor_properties` per i sensori del Chuwi ("Failed to create camera sensor helper", "No static properties"); `get()` avvisa e restituisce nullptr, la softISP non si ferma ma si ha solo il guadagno V4L2 grezzo.
- **Dove**: Chuwi Hi10 X1 (gc5035 frontale, gc8034 posteriore), `tablet-24`; libcamera 0.7.2.
- **Causa**: dati assenti in libcamera; mancano i file di taratura softISP.
- **Soluzione**: patch libcamera 0005 e 0006 (binario 5-F): `CameraSensorHelper` (guadagno esponenziale, black level) e voci `camera_sensor_properties` (pixel 1,12 um, ritardi) per gc5035 e gc8034, nello stile upstream (candidate a libcamera; i messaggi sono bozze, il testo upstream lo scrive l'utente); insieme al QoS 100 us (kernel 0009); gate 5.2 SI.
- **Stato**: risolto (patch candidate all'upstream)
- **Date**: 2026-12-06
- **Riferimenti**: hal/libcamera/patch/0005, 0006; hal/libcamera/LEGGIMI.md (tabella "Che cosa c'e'" e "Limiti e rischi"); `log/fotocamere-tablet24/`; PIANO.md Registro dei gate (tablet-24, 5.2); c-fotocamere.md sezione 3
- **Fonti**: analisi, leggimi, piano

### FOT-31 · `camera_hal.yaml`: la HAL di libcamera rifiuta le camere interne senza voce di configurazione (resa facoltativa, patch 0004)
- **Sintomo**: la HAL di libcamera rifiuta le camere interne senza il file `camera_hal.yaml` (cartella `LIBCAMERA_SYSCONF_DIR`) con `location` e `rotation`; richiede una voce per ogni camera interna anche se il firmware descrive tutto.
- **Dove**: libcamera HAL (`src/android`, `camera_hal_config.cpp`, `camera_hal_manager.cpp`), qualunque hardware; Hi10 X1 (due camere).
- **Causa**: requisito/scelta upstream.
- **Soluzione**: prima (analisi, 2026-11-27) scritto a mano per il Hi10 X1; poi patch 0004 (`hal/libcamera/patch/0004-android-hal-configurazione-facoltativa.patch`): il file è facoltativo se libcamera conosce la posizione (da `properties::Location` e `Rotation`, letti dai controlli V4L2 `camera_orientation` e `camera_sensor_rotation` che il driver ricava dal firmware: ACPI/_PLD/SSDB di `ipu-bridge`, device tree). Sul Chuwi i driver (binario 5-A) riportano `gc5035` Front, `gc8034` Back, rotazione 0: nessuna configurazione necessaria. `camera_hal.yaml` di serie ha una sola voce attiva (camera virtuale vimc `"platform/vimc.0 Sensor B"`: anteriore, 0).
- **Stato**: risolto. Fonti discordi sulla regola: l'analisi (2026-11-27) affermava "ogni modello con camere interne richiede un `camera_hal.yaml`", la leggimi (2026-12-06, più recente) dice che non servono valori fissi per modello; vale la leggimi.
- **Regola per altri dispositivi**: la posizione e la rotazione si leggono dal firmware tramite libcamera senza elencare le camere; non servono valori fissi per modello.
- **Date**: 2026-11-27 / 2026-12-06
- **Riferimenti**: c-fotocamere.md sezione 6; hal/fotocamera/LEGGIMI.md "Posizione e rotazione: generiche, dal firmware"; hal/libcamera/patch/0004
- **Fonti**: analisi, leggimi

### FOT-32 · Firmware che descrive male posizione/rotazione della camera (frequente nei tablet): upstream dà ragione al firmware
- **Sintomo**: se firmware e `camera_hal.yaml` discordano, upstream vince il firmware (con avviso), quindi un firmware sbagliato non si può correggere senza ricompilare.
- **Dove**: tablet in generale; HAL di libcamera.
- **Causa**: comportamento upstream; firmware spesso sbagliato nei tablet.
- **Soluzione**: patch 0004: vince il file (con avviso), per correggere un firmware sbagliato con una riga di configurazione senza ricompilare; senza voce nel file non cambia nulla. Deviazione da upstream piccola e motivata. Per il Chuwi due voci COMMENTATE da attivare solo se il gate 5.3 lo richiede (vedi scheda sulla posteriore).
- **Stato**: risolto (voci del Chuwi non ancora necessarie/verificate)
- **Regola per altri dispositivi**: per un firmware sbagliato aggiungere una voce a `camera_hal.yaml` con l'id libcamera della camera (dai log dei test) e la posizione/rotazione corrette.
- **Date**: 2026-12-06
- **Riferimenti**: hal/fotocamera/LEGGIMI.md "Posizione e rotazione: generiche, dal firmware"
- **Fonti**: leggimi

### FOT-33 · Firmware IPU6 proprietario (`intel/ipu/ipu6epadln_fw.bin`)
- **Sintomo**: il driver `intel-ipu6` non completa il probe senza il file di linux-firmware (da confermare con `request_firmware` in `ipu6.c`); contrasta con "niente componenti proprietari senza decisione esplicita".
- **Dove**: Hi10 X1 (IPU6 ADL-N).
- **Causa**: blob Intel ridistribuibile ma proprietario; autenticazione con il CSE (`ipu6_buttress_authenticate`).
- **Soluzione**: accettato dall'utente; va incluso nell'immagine e verificato il probe.
- **Stato**: risolto (decisione)
- **Date**: 2026-11-27
- **Riferimenti**: c-fotocamere.md sezione 2, Rischi 1
- **Fonti**: analisi

### FOT-34 · Webcam USB: il provider external abortisce ("gralloc-mapper is missing")
- **Sintomo**: abort con "gralloc-mapper is missing".
- **Dove**: immagine Android (webcam USB).
- **Causa**: il provider external non poteva usare l'allocatore grafico.
- **Soluzione**: il provider external usa l'allocatore grafico (`hal_client_domain`).
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 85d57cd
- **Fonti**: git

### FOT-35 · cameraserver e HAL camera non leggono le proprietà della grafica (SELinux)
- **Sintomo**: non detto.
- **Dove**: immagine Android (SELinux).
- **Causa**: gralloc in-process: cameraserver e `hal_camera_default` devono leggere le proprietà `vendor.chuwi.gpu.*` e `vendor.minigbm.*`.
- **Soluzione**: regole in `hal_graphics.te`.
- **Stato**: risolto
- **Date**: 2026-12-05
- **Riferimenti**: 77349d1
- **Fonti**: git

### FOT-36 · `external_camera_config.xml`: senza `<ignore>` il lettore non legge la sezione `<Device>`
- **Sintomo**: il lettore si ferma e non legge la sezione `<Device>`.
- **Dove**: AOSP external camera.
- **Causa**: trappola del lettore di configurazione: manca l'elemento `<ignore>`.
- **Soluzione**: il file ha `<ignore/>` vuoto.
- **Stato**: risolto
- **Date**: non indicate
- **Riferimenti**: hal/webcam/LEGGIMI.md "Come funziona"
- **Fonti**: leggimi

### FOT-37 · Nodi `/dev/video*` creati `root:root 0600`: il provider (cameraserver) non può aprirli
- **Sintomo**: il provider (utente `cameraserver`, gruppo `camera`) non potrebbe aprire i nodi.
- **Dove**: immagine.
- **Causa**: ueventd crea i nodi `root:root 0600`.
- **Soluzione**: `ueventd.rc` (`/dev/video* 0660 system camera`) installato come `/odm/etc/ueventd.rc` (importato da quello di sistema; `/vendor/etc/ueventd.rc` è del componente "moduli"). L'etichetta SELinux `video_device` è già data da AOSP.
- **Stato**: risolto
- **Date**: non indicate
- **Riferimenti**: hal/webcam/LEGGIMI.md "Come funziona"
- **Fonti**: leggimi
- **Vedi anche**: AVV-15

### FOT-38 · Chromium e camera2: chiavi di metadati obbligatorie, rischio di crash
- **Sintomo**: `VideoCaptureCamera2` richiede `CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES` non vuoto e dereferenzia direttamente `CONTROL_AE_COMPENSATION_STEP` e le modalità di stabilizzazione (null = rischio crash); vuole YUV_420_888 per l'anteprima.
- **Dove**: Chromium (`VideoCaptureCamera2.java`) con HAL libcamera/external.
- **Causa**: requisiti del codice Chromium.
- **Soluzione**: la HAL libcamera dichiara LIMITED, BACKWARD_COMPATIBLE, AE ON, AWB AUTO, AF OFF (basta, dedotto). Nei fatti, sul tablet (`tablet-30`, 2026-12-06) Chromium usa le due fotocamere e scatta foto senza questo crash (i crash trovati erano altri, vedi le schede sulle patch 0007-0009); la verifica punto per punto dei metadati non è riportata.
- **Prova automatica**: adattata a Firefox (R-A10 punto 1, STR-59): `prova-pagina-fotocamera-qemu.sh` → `PAGINA FOTOCAMERA QEMU: SI` (anteprima, foto, registrazione, videochiamata locale VP8 di 60 s nel Firefox della VM, permessi dalle preferenze del profilo). Di nuovo nel collaudo generale.
- **Stato**: risolto (nei fatti)
- **Date**: 2026-11-27 / 2026-12-06
- **Riferimenti**: c-fotocamere.md sezione 6
- **Fonti**: analisi, storia

### FOT-39 · Fotocamera posteriore morta dopo la sospensione
- **Unita a**: FOT-28 (stesso problema; dettagli nella scheda principale)

### FOT-40 · Camere USB interne dichiarate EXTERNAL dal provider `external` (nessun verso frontale/posteriore)
- **Sintomo**: sull'Hi10 Max le due fotocamere sono USB UVC interne ("HY QSXGA 8908 Camera: Front Cam" e "HY USB2.0 2MIC: HY 8M 8058 Came"); Android le vede come due camere "esterne" 100 e 102 (rapporto dell'amico 2026-12-07, `dati/fotocamere.txt`). Un'app non può sapere quale è frontale; `camera.front` e `camera` erano dichiarate fisse, ma nessuna camera aveva verso FRONT o BACK.
- **Dove**: AOSP `hardware/interfaces/camera/device/default/ExternalCameraDevice.cpp:423-424` (`ANDROID_LENS_FACING_EXTERNAL` per tutte le camere del provider).
- **Causa**: il provider `external` non legge nessuna informazione del firmware: ogni nodo UVC è "esterno". Gli indizi esistono in sysfs: `removable` del dispositivo USB (da `_UPC`+`_PLD` ACPI o dall'hub, `drivers/usb/core/hub.c:2580-2632`, `usb-acpi.c:203-243`), `physical_location/panel` (da `_PLD`, `drivers/base/physical_location.c:14-34`) e il nome del nodo ("Front Cam").
- **Soluzione**: R-D5a (decisione dell'utente del 2026-12-08): intestazione `hal/webcam/verso-usb/include/chuwi/verso_usb.h` (solo libreria standard, radice di sysfs come parametro) e patch di 3 file al provider (`patch-aosp/fotocamere/0001-...`, `facing` e `android.info.deviceType`); ordine degli indizi `removable` -> `physical_location/panel` -> nome; solo `removable=fixed` vale come interna (`removable`, `unknown` o assente = esterna, come fa libcamera); interna senza indizi = FRONTALE; fra esattamente due camere interne, se una è indicata esplicitamente e l'altra no, l'altra è l'opposta (caso Hi10 Max: "Front Cam" + "8M"). Il livello hardware resta EXTERNAL; `deviceType` BUILT_IN per le interne, EXTERNAL per le altre. SELinux: `hal_camera_default` legge `sysfs` e `sysfs_usb`. Provato sull'host su 14 alberi sysfs finti (`script/prove/prova-verso-usb.sh`) e in QEMU con il modulo finto esteso (file `idVendor`, `removable`, `physical_location/panel`, `nome_v4l2`; sezione 5b di `script/prove/prova-webcam.sh`).
- **Stato**: risolto nel codice e provato in QEMU a livello 1 (la catena firmware -> kernel -> sysfs non è provata: servirebbe una tavola ACPI vera); **da confermare sull'Hi10 Max** (non sappiamo ancora se il BIOS dia `fixed`/`panel` per HS08 e HS09: dati in arrivo dalla Diagnostica, ramo `integrazione-34`)
- **Regola per altri dispositivi**: una camera USB è interna solo se il firmware lo dice (`removable=fixed`); se il BIOS non compila `_UPC`/`_PLD` la camera resta esterna (nessun danno, ma niente verso).
- **Date**: 2026-12-08
- **Riferimenti**: `analisi/fotocamere-usb-verso.md`; `hal/webcam/LEGGIMI.md`; FOT-11, FOT-13, FOT-41
- **Fonti**: analisi, git

### FOT-41 · Funzioni `camera`, `camera.front`, `camera.any` fisse, non coerenti con le fotocamere presenti
- **Sintomo**: le funzioni di fotocamera erano file fissi in `/vendor/etc/permissions` (decisione del 2026-12-06): un tablet senza fotocamere dichiarava `camera` e `camera.front`, uno con la sola frontale dichiarava anche la posteriore.
- **Dove**: `hal/fotocamera/frammento-prodotto.mk`; `SystemConfig.java:745-760, 827-838` (le funzioni si leggono una volta all'avvio di `system_server`, da `etc/permissions` di vendor/odm, dalla cartella `sku_<valore>` unica e da ogni APEX attivo).
- **Causa**: le funzioni sono statiche; le cartelle SKU hanno una sola dimensione; l'USB può non essere enumerata in early-init (quindi niente decisione in `init_dev_config`).
- **Soluzione**: R-D5b: due APEX vendor di soli permessi, `com.chuwiandroid.camera.front` (camera.front + camera.any) e `com.chuwiandroid.camera.back` (camera + camera.any), con chiave e certificato di `com.android.hardware`; accesi di serie. Il servizio `chuwi-camere-funzioni` (`hal/fotocamera/camere_funzioni.cpp`, `exec_start` in `on post-fs`, prima del `restart apexd` di `post-fs-data`, `init.rc:750-751`) aspetta che l'USB si assesti (nessun nuovo dispositivo per 500 ms, al massimo 3 s), conta le camere USB interne con lo stesso codice del provider e i sensori di immagine ACPI presenti (`_STA` bit 0: uno = frontale, due o più = frontale e posteriore) e spegne gli APEX senza hardware con `ro.boot.vendor.apex.<nome>=none` (`apex_file_repository.cpp:85-137`; il dominio ha `set_prop(..., apexd_select_prop)` come `init_dev_config`). Se il servizio non gira restano accesi (stato di prima). Ripiego manuale: `androidboot.chuwi.camere=auto|nessuna|frontale|posteriore|entrambe`. Esito in `vendor.chuwi.camere.*`. Le MIPI del Hi10 X1 (due sensori ACPI) restano `camera` + `camera.front`. La webcam esterna collegata a caldo non cambia nulla: `camera.external` fissa. Provato: host (`prova-verso-usb.sh`) e QEMU con il ripiego (`prova-camere-funzioni.sh`, `prova-webcam.sh`, `prova-fotocamera-hal.sh`).
- **Stato**: la parte "spegnimento degli APEX" è SUPERATA da FOT-44 (non regge: apexd va in crash); restano il rilevamento e le funzioni fisse. Rilevamento provato in QEMU; **da confermare** sul Hi10 X1 e sull'Hi10 Max (camera USB interne)
- **Regola per altri dispositivi**: il costo è fino a 3 s di avvio solo se l'USB è lenta ad assestarsi; l'elenco dei sensori ACPI è un elenco di prefissi di HID (`camere_funzioni.cpp`): un sensore con HID nuovo non viene contato (funzioni spente) finché non lo si aggiunge.
- **Date**: 2026-12-08
- **Riferimenti**: `analisi/fotocamere-usb-verso.md` §5; `hal/fotocamera/LEGGIMI.md`; FOT-15
- **Fonti**: analisi, git

### FOT-42 · Camere USB con libcamera (pipeline `uvcvideo`): scartata
- **Sintomo**: la revisione proponeva di accendere la pipeline `uvcvideo` di libcamera per distinguere interne ed esterne.
- **Dove**: `hal/libcamera/prepara-libcamera.sh:338-339` (`-Dpipelines=simple,vimc`, `-Dudev=disabled`); `libcamera/pipeline/uvcvideo/uvcvideo.cpp:573-598`.
- **Causa**: la pipeline conosce solo frontale (`fixed`) ed esterna, mai posteriore (`\todo` nel sorgente); le UVC danno YUYV/MJPEG e la HAL vuole NV12 (FOT-18: servirebbero 200-300 righe di conversione YUY2/MJPEG verso NV12); senza udev l'enumerazione è unica e una webcam collegata a caldo non comparirebbe; il provider `external` andrebbe comunque patchato per non vedere le stesse camere.
- **Soluzione**: nessuna: scelta la strada con il provider `external` (FOT-40). Resta come progetto a parte se servisse supportare le webcam solo-YUYV (FOT-11).
- **Stato**: limite noto (strada scartata)
- **Date**: 2026-12-08
- **Riferimenti**: `analisi/fotocamere-usb-verso.md` §4.b; FOT-11, FOT-13, FOT-18
- **Fonti**: analisi

### FOT-43 · Camere USB interne: `removable=unknown`, niente rotazione del sensore
- **Sintomo**: se il BIOS non compila `_UPC`/`_PLD` per la porta della camera (o l'hub la nasconde), `removable` è `unknown` e la camera resta esterna; `physical_location` non porta la rotazione del sensore (`_PLD` ha il campo, il kernel espone solo panel, posizione, dock, lid).
- **Dove**: `drivers/base/physical_location.c:14-34`; `hal/webcam/external_camera_config.xml` (`<Orientation>`, uno per tutte le webcam).
- **Causa**: qualità del firmware dei produttori; limite dell'interfaccia sysfs.
- **Soluzione**: nessuna per ora: la camera funziona come esterna. Se serve, eccezione per `vid:pid` in un file di configurazione (non generica) e orientamento da misurare sul tablet.
- **Stato**: limite noto
- **Date**: 2026-12-08
- **Riferimenti**: `analisi/fotocamere-usb-verso.md` §2, §8; FOT-40
- **Fonti**: analisi

### FOT-44 · Android non parte se una fotocamera manca: gli APEX delle funzioni spenti dopo apexd-bootstrap
- **Sintomo**: con una fotocamera mancante (QEMU `androidboot.chuwi.camere=frontale|posteriore|nessuna`) l'avvio finisce in `reboot,apexd-failed`; riusciva solo con `entrambe`. Su un tablet senza una delle due camere Android non si sarebbe avviato. Seriale `avvio-qemu-2026-12-08-114221.seriale.log` righe 1329-1335 e 1473-1582: "Skipping APEX ... disabled via sysprop", poi SIGABRT di `apexd`.
- **Dove**: `hal/fotocamera/camere_funzioni.cpp`, `chuwi-camere-funzioni.rc` (`exec_start` in `post-fs`); `system/core/rootdir/init.rc:91` (`exec_start apexd-bootstrap` in early-init); `system/apex/apexd/apex_file_repository.cpp:85-137`.
- **Causa**: `apexd-bootstrap` gira in early-init e ha già montato entrambi gli APEX vendor; la proprietà `ro.boot.vendor.apex.<nome>=none` impostata dopo (post-fs) fa saltare all'`apexd` normale un APEX che trova già montato, e `apexd` va in SIGABRT. La proprietà va impostata prima di `apexd-bootstrap` (e `init_dev_config` può scriverla, `apexd_select_prop`), ma lì le camere USB non sono ancora enumerate: xhci è nel kernel, ma i dispositivi compaiono dopo circa 1-3 s, `init_dev_config` è limitato a 700 ms e init non ha timeout.
- **Soluzione**: ripiego deciso dall'utente (D5, funzioni fisse): gli APEX non si spengono mai (`com.chuwiandroid.camera.front`/`.back` sempre accesi, funzioni `camera`, `camera.front`, `camera.any` dichiarate come prima); `chuwi-camere-funzioni` resta come rilevamento (verso e presenza delle camere, `vendor.chuwi.camere.*`) ma parte in `on boot` senza bloccare init e non imposta più `ro.boot.vendor.apex.*` (tolto anche `set_prop apexd_select_prop` dal dominio). Il verso delle camere USB (FOT-40) non cambia. Prove: `prova-camere-funzioni.sh` ora controlla che in tutti i casi gli APEX siano attivi, le funzioni tutte dichiarate e `apexd` non vada in crash; `prova-webcam.sh` idem.
- **Stato**: risolto nel codice; provato in QEMU (vedere i registri `D5-*.txt`); spegnere gli APEX secondo l'hardware resta possibile solo per i sensori ACPI (statici) da `init_dev_config`, se servirà
- **Regola per altri dispositivi**: una proprietà che seleziona un APEX (`ro.boot.vendor.apex.*`) si imposta solo prima di `apexd-bootstrap` (early-init) e solo da informazioni disponibili allora (ACPI, DMI, PCI, riga di comando del kernel); mai da un servizio successivo. Le funzioni hardware che dipendono da dispositivi enumerati dopo (USB) non si possono scegliere per APEX.
- **Date**: 2026-12-08
- **Riferimenti**: FOT-41, FOT-40, SEL-36; `hal/fotocamera/LEGGIMI.md`
- **Fonti**: log, sorgenti AOSP, git

## Browser e app

### APP-01 · Il WebView AOSP è firmato con la chiave di sviluppo pubblica (`default_dev_cert`)
- **Sintomo**: `Android.bp` del modulo `webview` usa `default_dev_cert: true` (riga 74), senza `presigned`, `privileged`, `overrides`: l'APK è rifirmato con la chiave di test pubblica.
- **Dove**: AOSP `external/chromium-webview/Android.bp:71-98`.
- **Causa**: configurazione di AOSP.
- **Soluzione**: impostare la nostra chiave prima di distribuire (analisi). I documenti affermano invece che il WebView di AOSP è già fornitore predefinito e firmato con la nostra chiave.
- **Stato**: aperto (analisi) / fonti discordi: i documenti lo danno per già firmato con la nostra chiave; da riverificare prima di distribuire
- **Date**: 2026-11-27
- **Riferimenti**: d-chromium.md Verifica 4, Rischi; `FATTIBILITA.md` risposta d
- **Fonti**: analisi, documenti

### APP-02 · WebView su immagine solo 64 bit: `use32bitAbi=true` nell'APK precompilato
- **Sintomo**: l'APK `com.android.webview` ha `multiArch=true`, `use32bitAbi=true`; innocuo su 64 bit (`PackageAbiHelperImpl.java:453-466`, resta `primaryCpuAbi = x86_64`) ma da provare in QEMU. L'APK non ha `META-INF` (firma v2 non verificabile: manca `apksigner.jar`).
- **Dove**: AOSP `external/chromium-webview/145.0.7632.218/x86_64/webview.apk`.
- **Causa**: attributi dell'APK precompilato.
- **Soluzione**: nessuna; da provare.
- **Stato**: aperto (da provare)
- **Date**: 2026-11-27
- **Riferimenti**: d-chromium.md Verifica 2, 3, 10
- **Fonti**: analisi

### APP-03 · Browser Opera dell'amico: milioni di righe d'errore ashmem identiche
- **Sintomo**: il browser Opera dell'amico ha scritto 3,5 milioni di righe d'errore ashmem identiche (~390 MB in 1,5 h) nella scatola nera.
- **Dove**: Chuwi Hi10 Max dell'amico, `amici-2`, scatola nera del 2026-12-07.
- **Causa**: non trovata (la fonte non spiega l'errore ashmem).
- **Soluzione**: nessuna sul browser; la scatola nera va corretta per scartare le righe ripetute invece di sacrificare il resto.
- **Stato**: aperto
- **Date**: 2026-12-07
- **Riferimenti**: `lavoro/rapporti-amici/hi10max-nera-20261207/`; storia-piano.md "2026-12-07, mezzogiorno — scatola nera dell'amico analizzata"
- **Fonti**: storia

### APP-04 · Nessuno store: app APK e immagine si aggiornano a mano
- **Sintomo**: le app installate da APK le aggiorna l'utente a mano; browser e WebView (nell'immagine) si aggiornano solo con un'immagine nuova; patch e nuove versioni vanno riportate a mano (browser e WebView per primi).
- **Dove**: tutti i dispositivi.
- **Causa**: nessuno store, niente servizi Google.
- **Soluzione**: nessuna oggi; per la versione installata si valuterà uno strumento libero (F-Droid, Obtainium).
- **Stato**: limite noto
- **Date**: 2026-11-25
- **Riferimenti**: `FATTIBILITA.md` "Limiti noti"; `USO.md` sezione 7
- **Fonti**: documenti

### APP-05 · Notifiche push dei siti non disponibili (passano dai servizi Google)
- **Sintomo**: senza servizi Google un sito avvisa solo finché è aperto; le notifiche push dei siti non esistono.
- **Dove**: browser Chromium, ogni immagine.
- **Causa**: le push passano dai servizi Google (assenti).
- **Soluzione**: nessuna: l'utente vedrà la notifica aprendo il browser; possibile rimedio: piccola app nostra collegata al VPS (non realizzata).
- **Stato**: limite noto
- **Date**: 2026-11-25 / 2026-12-06
- **Riferimenti**: `FATTIBILITA.md` "Limiti noti"; `USO.md` sezione 7; PIANO.md Registro dei gate (4.6)
- **Fonti**: documenti, piano

### APP-06 · App web "installate" restano collegamenti a tutto schermo
- **Sintomo**: senza servizi Google le app web installate restano collegamenti a tutto schermo.
- **Dove**: browser Chromium.
- **Causa**: assenza dei servizi Google.
- **Soluzione**: nessuna; accettabile.
- **Stato**: limite noto
- **Date**: 2026-11-25
- **Riferimenti**: `FATTIBILITA.md` "Limiti noti"; `USO.md` sezione 7
- **Fonti**: documenti

### APP-07 · Video protetti (Widevine, Netflix e simili) non funzionano
- **Sintomo**: i video protetti non funzionano dal browser.
- **Dove**: browser Chromium.
- **Causa**: assenza di Widevine (nessun componente proprietario).
- **Soluzione**: nessuna prevista.
- **Stato**: limite noto
- **Date**: 2026-11-25
- **Riferimenti**: `FATTIBILITA.md` "Limiti noti"; `USO.md` sezione 7
- **Fonti**: documenti
- **Vedi anche**: SIC-02

### APP-08 · App solo ARM non girano
- **Sintomo**: le app solo ARM non girano senza traduttore.
- **Dove**: tutti i dispositivi x86_64.
- **Causa**: architettura x86_64, nessun traduttore ARM.
- **Soluzione**: si parte senza; si valuta solo se serve davvero.
- **Stato**: limite noto
- **Regola per altri dispositivi**: su x86_64 le app solo ARM non girano senza traduttore.
- **Date**: 2026-11-25
- **Riferimenti**: `FATTIBILITA.md` "Limiti noti"; `USO.md` sezioni 1 e 7
- **Fonti**: documenti

### APP-09 · Chromium compilato da noi: costo, nessuna chiave API Google (niente sincronizzazione), ricompilazione ogni due settimane
- **Sintomo**: requisiti di compilazione: 8 GB RAM (16 consigliati), 100 GB disco, link ThinLTO pesante in RAM (`vm.max_map_count` da ~65530 a ~262144, serve sudo); stima dell'analisi 3-8 ore per APK. Senza le chiavi API Google mancano Chrome Sync, accesso con account Google (preferiti, password, cronologia), geolocalizzazione di rete, Safe Browsing; i codec proprietari li attiviamo noi (`proprietary_codecs=true`, `ffmpeg_branding="Chrome"`) con responsabilità sui brevetti; si perdono blocco annunci e rattoppi dei derivati. Chromium va ricompilato ogni due settimane circa per seguire gli aggiornamenti di sicurezza (browser e WebView stanno nell'immagine).
- **Dove**: server (20 thread, 31 GB RAM + 32 GB swap); browser e WebView di sistema.
- **Causa**: caratteristiche della build Chromium; chiavi di Google non disponibili.
- **Soluzione**: accettato; per l'aggiornamento si pubblica un'immagine nuova. Misura reale: compilazione del 2026-11-27 in circa 1 h 56 min (meno della stima); decisione dell'utente sui codec: H.264 e AAC inclusi, soggetti a brevetti, da rivedere solo se la distribuzione uscirà dall'uso personale. L'analisi prevedeva di misurare una build vera di `system_webview_apk` e provare lo snapshot `AndroidDesktop_x64` in QEMU.
- **Stato**: limite noto (analisi: decisione aperta; documenti: accettato)
- **Date**: 2026-11-27
- **Riferimenti**: d-chromium.md ("Chromium puro", Costo di compilare); `FATTIBILITA.md` tabella "Limiti noti" e risposta d; `USO.md` sezione 7; `SERVER.md` "Misure reali"
- **Fonti**: analisi, documenti

### APP-10 · Decodifica video accelerata non garantita; solo codec software
- **Sintomo**: su AOSP x86_64 senza HAL dei codec del produttore restano i codec software di AOSP (Codec2 in `frameworks/av/media/codec2/components`); nessun componente Codec2-VA-API pronto trovato. Nell'analisi molti video MP4 potevano non partire nelle build Chromium puro non brandizzate (da confermare); nella nostra build i codec H.264 e AAC sono inclusi per decisione dell'utente (2026-11-27).
- **Dove**: immagine AOSP, Chromium.
- **Causa**: Chromium Android usa MediaCodec di sistema; mattoni VA-API (`external/libva`, `cros-libva`, `cros-codecs`) senza Codec2.
- **Soluzione**: si parte con software; VA-API dopo.
- **Stato**: limite noto
- **Date**: 2026-11-27
- **Riferimenti**: d-chromium.md (Tabella, Rischi); e-grafica.md punto 6
- **Fonti**: analisi

### APP-11 · APK di terzi in `presigned`: non rifirmabili, chiave del produttore
- **Sintomo**: chi controlla la chiave di Brave/Cromite può aggiornare l'app sul tablet; noi non possiamo rifirmarla; APK Cromite x64 350 MB e WebView 366 MB: la partizione di sistema deve accoglierli.
- **Dove**: immagine con Brave/Cromite (derivati poi scartati dai documenti).
- **Causa**: conseguenza di `presigned`.
- **Soluzione**: controllare ogni volta l'impronta della firma; dimensionare la partizione.
- **Stato**: limite noto
- **Date**: 2026-11-27
- **Riferimenti**: d-chromium.md sezione 8, Rischi
- **Fonti**: analisi

### APP-12 · Registrazione del WebView: validazione del provider solo su build `user`, `config_webview_packages.xml`
- **Sintomo**: almeno un provider `availableByDefault`, al massimo un fallback (non efficace in Android 17); versionCode >= minimo e firma uguale a `<signature>` (o app di sistema) controllati solo su build `user`: `userdebug`/`eng` saltano firma, preinstallazione e versione.
- **Dove**: AOSP `SystemImpl.java`, `UserPackage.java`.
- **Causa**: regole del framework.
- **Soluzione**: overlay (`PRODUCT_PACKAGE_OVERLAYS`) invece di modificare il framework; provare su build `user`; il prodotto deve ereditare `media_product.mk`.
- **Stato**: limite noto
- **Date**: 2026-11-27
- **Riferimenti**: d-chromium.md punto 5 e Verifica 5, 7
- **Fonti**: analisi

### APP-13 · Nessuna app terminale sul tablet (adb ora, Termux facoltativo)
- **Sintomo**: sul tablet non c'è nessuna app terminale; si entra dal computer con adb.
- **Dove**: Chuwi Hi10 X1; immagine.
- **Causa**: AOSP non ne ha uno adatto (quello che c'è avvia una macchina virtuale); scelta (confronto delle opzioni in `TERMINALE.md`).
- **Soluzione**: decisione dell'utente del 2026-12-06: adb ora, Termux come APK esterno facoltativo (niente nell'immagine); scelta di un terminale libero già esistente da decidere nella fase 4.3 (decisione del 2026-11-28).
- **Stato**: aggirato
- **Date**: 2026-11-28 / 2026-12-06
- **Riferimenti**: `FATTIBILITA.md` "Scelte già prese" (App di base); `USO.md` sezione 5; device/app-base/LEGGIMI.md "Contenuto" (`TERMINALE.md`)
- **Fonti**: documenti, leggimi

### APP-14 · Crash del launcher all'avvio (taskbar)
- **Sintomo**: crash del launcher all'avvio, legato alla taskbar (dettagli non riportati).
- **Dove**: immagini del capitolo 1, immagine nostra.
- **Causa**: non trovata ("non si è trovato chi ricrea la taskbar all'avvio del launcher").
- **Soluzione**: flag di rilascio nostro (`device/release/`), valido per ogni prodotto compilato nell'albero, riferimento compreso (voce (b)).
- **Stato**: aggirato
- **Date**: non indicate
- **Riferimenti**: `device/release/`; `analisi/storia-piano.md` ("Versioni complete ..." punto Sistema); PIANO.md Punto di ripresa
- **Fonti**: piano, storia

### APP-15 · Voci di Impostazioni che non aprono nulla; "Passwords & passkeys > None selected" vicolo cieco
- **Sintomo**: alcune voci di Impostazioni non aprono nulla; "Passwords & passkeys > None selected" è un "vicolo cieco vero".
- **Dove**: immagine nostra.
- **Causa**: non indicata nella fonte.
- **Soluzione**: nessuna; per ora accettato (decisione dell'utente: "lo scopo era avere uno scheletro funzionante").
- **Stato**: limite noto
- **Date**: 2026-12-06
- **Riferimenti**: storia-piano.md "Rifiniture rimandate", "Esiti della notte" (4-C)
- **Fonti**: storia
- **Vedi anche**: APP-20

### APP-16 · Difetti dei codec (scrcpy / registrazione)
- **Unita a**: APP-19 (stesso problema; dettagli nella scheda principale)

### APP-17 · Nessun Chromium puro stabile e firmato per Android x86_64: scelta del browser (Brave e Cromite scartati, Chromium compilato da noi)
- **Sintomo**: Google/Chromium non pubblica binari Android ufficiali stabili e firmati per x86_64: esistono solo snapshot (`AndroidDesktop_x64`, archivi di integrazione continua di `main`, uno per modifica; V8 16.0 = Chromium 160 contro la stabile 158) senza backport di sicurezza, firma con la chiave di debug pubblica, nessun aggiornatore, vecchi archivi che possono sparire. Kiwi e Bromite morti; Vanadium non offerto fuori da GrapheneOS e non fornisce WebView; Ungoogled Chromium Android ufficiale solo arm/arm64. Derivati valutati: Brave (`BraveMonox64`, repository F-Droid ufficiale, 1.100.59, minSdk 29): Rewards, Leo, VPN richiedono un account Google su Android, Safe Browsing e push usano Google (dedotto/forum); Cromite: ultima stabile 153 (15 set), cinque versioni indietro rispetto alla 158, per la 153 e la 148 non c'è `x64_SystemWebView.apk` (l'ultimo è la v147, 10 apr, 366 MB, release immutabili), problemi segnalati sulla 153 (perdita cronologia, crash, DoH di riserva su OpenDNS), APK x64 salito da 192 MB a 350 MB, manutentore lento (issue 3040 senza risposte dal 27 ott).
- **Dove**: scelta del browser per l'immagine AOSP 17 x86_64; Brave (BraveMonox64), Cromite (uazo/cromite).
- **Causa**: assenza di una distribuzione ufficiale (scelta di distribuzione di Google); manutenzione lenta di Cromite; servizi propri di Brave.
- **Soluzione**: l'analisi (2026-11-27) raccomandava Brave `BraveMonox64` (verifica firma SHA-256, servizi Rewards/Ads/Leo/VPN/Wallet da disattivare al primo avvio, via libera dell'utente necessario), ripiego Cromite `x64_ChromePublic.apk` (153.0.8010.37, controllare ogni mese se escono 154+, se il ritmo non riprende entro il 2027 passare a Brave), secondo ripiego Firefox, compilare Chromium rimandato. Decisione dell'utente (2026-11-27, documenti): derivati scartati, Chromium compilato da noi (browser e WebView dagli stessi sorgenti) con codec H.264 e AAC (soggetti a brevetti: da rivedere solo se la distribuzione uscirà dall'uso personale). Compilato il 2026-11-27 in circa 1 h 56 min: `ChromePublic.apk` 336 MB, `SystemWebView64.apk` 211 MB. Vale la decisione dell'utente.
- **Stato**: risolto
- **Date**: 2026-11-27
- **Riferimenti**: d-chromium.md (tabella, Verdetto, sezioni 1 e 2, "Chromium puro", Rischi); `FATTIBILITA.md` risposta d e "Questioni aperte"; `SERVER.md` "Misure reali"
- **Fonti**: analisi, documenti

### APP-18 · WebView precompilato di AOSP vecchio di 13 versioni (145 contro 158); AOSP non lo compila più
- **Sintomo**: `external/chromium-webview` ramo `android17-release` ha 145.0.7632.218 (marzo 2026, modulo `webview`, `com.android.webview`) contro la stabile 158: vulnerabilità note non corrette; il README dice che compilare WebView in AOSP "non è più supportato né richiesto". L'unico WebView alternativo x64 (Cromite 147) è altrettanto vecchio.
- **Dove**: sorgenti AOSP 17.
- **Causa**: versione fissata nei prebuilt di AOSP, non aggiornati.
- **Soluzione**: usare il precompilato 145 (già nella lista predefinita) solo finché non è compilato il nostro, limitando le app a contenuti fidati; poi WebView dagli stessi sorgenti del browser (Chromium compilato da noi, `SystemWebView64.apk` 211 MB). Ripiego previsto in analisi: Cromite `SystemWebView` v147 con overlay di `config_webview_packages.xml`.
- **Stato**: risolto (sostituito dal nostro; analisi: limite noto fino ad allora)
- **Date**: 2026-11-27
- **Riferimenti**: d-chromium.md punti 4-5, Verdetto, Rischi; `FATTIBILITA.md` risposta d
- **Fonti**: analisi, documenti

### APP-19 · Nessun codificatore H.264 per screenrecord, scrcpy e browser (`media_codecs.xml` mancante)
- **Sintomo**: `MediaCodecList` quasi vuoto (solo AAC "inproc") nonostante i codec software Codec2 dell'APEX `media.swcodec`; log `Did not find media_codecs.xml in search path`, "XML parser no good"; `screenrecord` non produce un MP4 H.264 (prova-codec a 1280x720).
- **Dove**: immagine Android, tutti i dispositivi.; VM con RX 6800
- **Causa**: senza `/vendor/etc/media_codecs.xml` il `MediaCodecList` resta quasi vuoto. Elenco delle voci mancanti (da APP-16, stesso problema): `media_codecs.xml`, `media.c2.hal.selection=aidl`, `debug.stagefright.c2inputsurface=-1`; difetti dei codec visti in scrcpy e nella registrazione.
- **Soluzione**: `device/media_codecs.xml` copiato da `device/chuwiandroid_x86_64.mk` (la descrizione dei codec è già nell'APEX); `media.c2.hal.selection=aidl` e `c2inputsurface=-1`; codec software in `media_codecs.xml`; soglie codec per il ripiego software. Prova: `script/prove/prova-codec.sh` (elenco con avc e opus, MP4 H.264 da `screenrecord`). Annotato da provare: `firmware_load` del kernel, `sys.use_memfd` nel build.prop di sistema, mediaswcodec e proprietà gpu. APP-16: voci aggiunte e prova `script/prove/prova-codec.sh` (gate 1.5), esito risolto.
- **Stato**: risolto per screenrecord (MP4 H.264); le altre voci erano da provare
- **Regola per altri dispositivi**: includere sempre `media_codecs.xml` nel vendor.
- **Date**: 2026-11-28 / 2026-11-29
- **Riferimenti**: e0693b2, 1c43d1f, 8efa475; grafica/LEGGIMI.md "Codec multimediali (device, non grafica)"; `script/prove/prova-codec.sh`; PIANO.md Registro dei gate (1.5)
- **Fonti**: git, leggimi, piano

### APP-20 · Impostazioni in crash e voci verso funzioni assenti (rete mobile, APN, NFC, stampa, apparecchi acustici, Backup, Safety & emergency, SOS, Wallpaper)
- **Sintomo**: gli intent di funzioni assenti (rete mobile, APN, pagamenti NFC, stampa, apparecchi acustici, telefonia) facevano andare in crash Impostazioni; la voce "Backup" porta a una pagina vuota; vicoli ciechi per "Safety & emergency", gesto SOS e "Wallpaper". Il giro delle app trovava voci "Backup" vuote e 8 attività di funzioni assenti.
- **Dove**: Impostazioni di AOSP in QEMU e sul tablet (binario 4-C).
- **Causa**: funzioni non presenti nell'immagine (telefonia, NFC, stampa, `com.android.emergency`, selettore di sfondi).
- **Soluzione**: overlay di prodotto `overlay/packages/apps/Settings/res/values/config.xml` (trasformato in `Settings__<prodotto>__auto_generated_rro_product.apk`) che nasconde "Safety & emergency", il gesto SOS e "Wallpaper"; `sysconfig/chuwi-app-base.xml` (in `/product/etc/sysconfig/`) con `<component-override>` che spegne le attività corrispondenti (Backup vuoto e le 8 attività). Se si riabilita la telefonia (questione aperta del capitolo 4) le voci di rete mobile e APN vanno tolte da qui. Giro dopo: app 5/5, APK 8/8, menu 92 OK su 98 (`script/prove/giro-app.sh`).
- **Stato**: risolto
- **Date**: 2026-12-05 / 2026-12-06
- **Riferimenti**: 12edfbb, 0c52c9a, babb614; device/app-base/LEGGIMI.md "Contenuto"; storia-piano.md "Esiti della notte" (4-C)
- **Fonti**: git, leggimi, storia
- **Vedi anche**: APP-15

### APP-21 · Impostazioni: la voce "System updates" resta e non apre nulla
- **Sintomo**: la voce "System updates" in Impostazioni > Sistema non apre nulla (e il giro delle app dà NO anche per questo); il flag di overlay è impostato ma la riga resta.
- **Dove**: app Impostazioni dell'immagine (Chuwi Hi10 X1, binario 4-C).
- **Causa**: il flag non basta a togliere la voce; funzione assente nell'immagine (nessuno store né aggiornamenti); l'overlay xml per togliere la voce non compila.
- **Soluzione**: prima un overlay xml (3c2a57d), poi tolto perché non compila (a2032b7); patch ad AOSP `patch-aosp/impostazioni/0001-settings-senza-system-updates.patch` (~20 righe, toglie la categoria `software_update_category` dai due xml; proposta in `device/app-base/DA-INTEGRARE.md` §6, rimedio (a); accettata dall'utente il 2026-12-06; applicata da `applica-patch.sh`). Voce sparita su `tablet-23` (piano).
- **Stato**: risolto (piano, git, leggimi, storia: patch unita e voce sparita su `tablet-23`; esito sul tablet non riportato dalla storia). Fonti discordi: `USO.md` sezione 7 (documenti, 2026-12-06) la elenca ancora come limite noto "questa resta".
- **Regola per altri dispositivi**: l'overlay xml per togliere "System updates" non compila: serve una patch ai sorgenti.
- **Date**: 2026-12-05 / 2026-12-06
- **Riferimenti**: 04a47ed, 3c2a57d, a2032b7; patch-aosp/impostazioni/0001; device/app-base/DA-INTEGRARE.md §6; device/app-base/LEGGIMI.md "Contenuto"; `USO.md` sezione 7; PIANO.md Registro dei gate (4-C, tablet-23); storia-piano.md "Esiti della notte" (4-C), "Decisioni dell'utente del 2026-12-06 ..."
- **Fonti**: documenti, git, leggimi, piano, storia

### APP-22 · Prova del browser: schermata nera dopo i permessi, permesso di rete locale (Android 17), finestre del primo avvio
- **Sintomo**: schermata nera dopo la concessione dei permessi; la pagina non si apriva senza il permesso di rete locale.
- **Dove**: QEMU (Chromium di sistema).
- **Causa**: il browser va riavviato dopo i permessi; Android 17 richiede il permesso di rete locale.
- **Soluzione**: `prova-browser.sh` riavvia il browser dopo i permessi, concede il permesso di rete locale (Android 17) e riapre la pagina, chiude le finestre del primo avvio; schermata del browser dopo l'attesa.
- **Stato**: risolto
- **Regola per altri dispositivi**: su Android 17 un browser che apre pagine in rete locale ha bisogno del permesso di rete locale; dopo aver concesso i permessi si riavvia il browser.
- **Date**: 2026-12-04
- **Riferimenti**: 3aead23, 0f0bb2b, b23d6d8, 32fa497, 4632334
- **Fonti**: git

### APP-23 · Primo avvio: maschera mostrata anche se il dispositivo è già configurato
- **Sintomo**: la maschera di primo avvio compariva anche con il dispositivo già configurato.
- **Dove**: immagine Android / QEMU.
- **Causa**: lo stato del pacchetto si scrive con ritardo.
- **Soluzione**: la maschera non si mostra se il dispositivo risulta già configurato; il fuoco parte dalla lingua (comando e commenti corretti); la prova si riconnette ad adb se il server adb perde la VM.
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: cc26806, e0c7f3c
- **Fonti**: git

### APP-24 · Primo avvio: testi quasi illeggibili su tema scuro
- **Sintomo**: su tema scuro etichette e titolo erano quasi illeggibili.
- **Dove**: immagine Android (app di primo avvio).
- **Causa**: colori dei testi non legati al tema.
- **Soluzione**: testi con i colori primari del tema.
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: b6d3b0a
- **Fonti**: git

### APP-25 · Diagnostica: il filtro degli indirizzi IPv6 cancella nomi di dispositivi (`TP738200:00`)
- **Sintomo**: nel rapporto dell'Hi10 Max il touchscreen compare come `TP738200:00 <ipv6>` invece del suo nome I2C.
- **Dove**: app Diagnostica, rapporto `hi10max-20261207-0759/dati/ingressi.txt` (Hi10 Max dell'amico)
- **Causa**: il filtro della privacy riconosce come IPv6 sequenze esadecimali separate da due punti; i nomi ACPI/I2C del tipo `XXXX0000:00` ci cadono dentro.
- **Soluzione**: filtro IPv6 più stretto in `sanea()` (ramo `integrazione-34`): serve almeno un gruppo da 4 cifre (2000::/3) seguito da altri due gruppi, quindi `TP738200:00`, gli id HID `222A:0001` e `0003:222A:0001` restano; provato su nomi ACPI/I2C, MAC e IPv6 veri (globali, compressi, `fe80::`). Nello stesso ramo la Diagnostica raccoglie anche le proprietà di riconoscimento e i dati delle camere USB.
- **Stato**: risolto
- **Regola per altri dispositivi**: i filtri dei dati personali vanno provati su nomi di dispositivi reali (ACPI `ABCD1234:00`, MAC, UUID) per non cancellare informazioni utili.
- **Date**: 2026-12-08
- **Riferimenti**: `app/diagnostica/chuwi-diagnostica.sh`
- **Fonti**: rapporto dell'amico

### APP-26 · "Sfondo e stile" assente: ThemePicker non nel prodotto, voce di Impostazioni vuota, colori e sfondi preinstallati da aggiungere
- **Sintomo**: nell'immagine non c'è il selettore di sfondi e colori; la voce "Wallpaper" di Impostazioni portava a una pagina vuota (per questo l'overlay di Impostazioni la nascondeva).
- **Dove**: immagine `chuwiandroid_x86_64`, binari 4-H2/4-H3/4-H4
- **Causa**: il prodotto non eredita i prodotti monolitici di AOSP; `ThemePicker` (che sostituisce `WallpaperPicker2`, `overrides` in `packages/apps/ThemePicker/Android.bp`) e il suo `ThemesStub` (pacchetto `com.android.customization.themes`, da cui legge i colori predefiniti) non sono in nessun `PRODUCT_PACKAGES` di questo albero; gli sfondi preinstallati si leggono dal "partner customization" (app di sistema con un ricevitore `com.android.launcher3.action.PARTNER_CUSTOMIZATION` e un array `partner_wallpapers` con i disegni `X` e `X_small`).
- **Soluzione**: `device/sfondo-stile/`: `ThemePicker` (come `aosp_product.mk`); `ChuwiSfondi` (partner customization: Electric Blue, sfumatura #030c1a -> #0b3d6b, e gli 8 sfondi scelti, WebP preparati da `prepara-sfondi.sh` a revisione fissa, `CREDITI` e testi delle licenze CC-BY-SA-4.0, LGPL-3.0, GPL-3.0 in `/product/etc/chuwiandroid/sfondi`); `ChuwiTemiStub` (copia di `ThemesStub` con in più il colore Electric Blue #38c6ff fra i colori di base). Un overlay (RRO) di `ThemesStub` non basta: idmap2 mappa solo risorse già presenti nel bersaglio, quindi non può aggiungere una voce all'array `color_bundles`. L'overlay di Impostazioni (`device/app-base/overlay/.../Settings`) ora punta a `com.android.wallpaper` (classe di stili e sfondo = alias `com.android.customization.picker.CustomizationPickerActivity`). Electric Blue e' selezionabile, non predefinito. Nessun sfondo verticale: il partner dà un solo disegno per sfondo.
- **Stato**: risolto in QEMU (schermate in `lavoro/4-H-aspetto/schermate/`); da giudicare sul tablet. Elenco pacchetti: `ThemePicker`, `ChuwiSfondi`, `ChuwiTemiStub` aggiunti come PROPOSTA da approvare.
- **Date**: 2026-12-08
- **Riferimenti**: PIANO.md 4.7 (4-H2, 4-H3, 4-H4); `device/sfondo-stile/`; `versioni` (SFONDI_*)
- **Fonti**: prove in QEMU

### APP-27 · Nessun suono nell'immagine: `Effect_Tick.ogg` e `ChargingStarted.ogg` ENOENT, nessuna suoneria
- **Sintomo**: `/product/media/audio` vuota; nel logcat ENOENT sugli `.ogg` dei suoni dell'interfaccia; nessuna suoneria, notifica o sveglia selezionabile.
- **Dove**: immagine `chuwiandroid_x86_64`, binario 4-H5
- **Causa**: i suoni arrivano da `frameworks/base/data/sounds/AllAudio.mk`, incluso dai prodotti di riferimento (`aosp_product.mk`, goldfish `base_handheld.mk`) che il nostro prodotto minimo non eredita.
- **Soluzione**: `device/suoni/frammento-prodotto.mk` eredita `AllAudio.mk` e imposta `ro.config.ringtone`, `ro.config.notification_sound` (come `aosp_product.mk`) e `ro.config.alarm_alert` (come `handheld_system.mk`) in `PRODUCT_PRODUCT_PROPERTIES`.
- **Stato**: risolto in QEMU (nessun ENOENT sugli `.ogg`, selettore sveglia con l'elenco dei suoni, anteprima in riproduzione); da giudicare sul tablet.
- **Date**: 2026-12-08
- **Riferimenti**: PIANO.md 4.7 (4-H5)
- **Fonti**: prove in QEMU
### APP-28 · Launcher3 non ha un punto di configurazione per un set di icone (tema Kora)
- **Sintomo**: nessuna risorsa o classe di configurazione per un icon pack; `grayscale_icon_map` tocca solo le icone a tema; `IconProcessorPlugin` non gira nelle build non debuggable.
- **Dove**: AOSP `packages/apps/Launcher3` (`LauncherIconProvider.java`, `quickstep/.../LauncherIconProviderImpl.kt`, `quickstep/.../dagger/Modules.kt:156`), `frameworks/base/packages/SystemUI/shared/.../plugins/PluginActionManager.kt:230`.
- **Causa**: scelta di progetto di AOSP: le icone vengono dall'APK di ogni app.
- **Soluzione**: patch `patch-aosp/launcher/0001-launcher3-icone-kora.patch` (una classe): `loadPackageIcon` cerca prima nel pacchetto `org.chuwiandroid.iconekora` (`app/icone-kora/`) l'alias `kora_pkg_<pacchetto>`; vale per app di sistema e installate dopo. Il drawable è avvolto in un'icona adattiva (strato in primo piano rimpicciolito a 72/108, fondo bianco: un fondo trasparente esce nero) perché il PNG pieno non resti piccolo dentro la forma. App senza voce: icona originale.
- **Stato**: tolto da integrazione-37 su decisione dell'utente (2026-12-08): sfondo bianco intorno alle icone; si usano le icone standard di Android
- **Regola per altri dispositivi**: un set di icone per tutte le app va cercato per nome di pacchetto nel launcher, non nelle app; i nomi di risorsa vanno ricavati dal pacchetto (minuscolo, `.` in `_`).
- **Date**: 2026-12-08
- **Riferimenti**: `app/icone-kora/LEGGIMI.md` (alternative valutate), `PIANO.md` 4.7 (4-H1)
- **Fonti**: sorgenti AOSP, prova in QEMU

### APP-29 · Conversione degli SVG di Kora: né `rsvg-convert` né sudo a disposizione
- **Sintomo**: sul server c'è `librsvg2-2` (libreria) ma non `rsvg-convert`; installare pacchetti richiede sudo, e un programma scaricato a mano non è un metodo ripetibile.
- **Dove**: `app/icone-kora/converti-svg.py`, `scarica-kora.sh`
- **Causa**: YASDE converte dentro un container che installa `librsvg2-bin`; il server no.
- **Soluzione**: `converti-svg.py` usa `librsvg-2.so.2` e `libcairo.so.2` già presenti, via ctypes (solo libreria standard di Python): nessun pacchetto in più.
- **Stato**: tolto da integrazione-37 su decisione dell'utente (2026-12-08): sfondo bianco intorno alle icone; si usano le icone standard di Android
- **Regola per altri dispositivi**: gli script di preparazione non devono richiedere pacchetti non elencati in `dopo-riavvio.sh`.
- **Date**: 2026-12-08
- **Riferimenti**: `app/icone-kora/LEGGIMI.md`
- **Fonti**: prova
### APP-30 · Censimento delle voci di Impostazioni (4-H6): nessuna rotta, tre da decidere
- **Sintomo**: richiesta di verificare che nessuna voce di Impostazioni non apra nulla o vada in errore.
- **Dove**: immagine Android in QEMU (prodotti di `tablet-34`), `giro-app.sh` (uiautomator, livelli 1 e 2) su 16 voci di primo livello e 81 di secondo: 93 aprono una pagina, 1 apre una pagina con elenco vuoto legittimo (Dispositivi collegati > Mostra tutto, nessun dispositivo), 1 mostra solo un avviso a comparsa (Archiviazione > Cestino, cestino vuoto), 1 non apre nulla (Password e passkey > Nessun servizio selezionato), 1 non verificabile con uiautomator (secondo livello di Info sul tablet: controllato a mano, si apre). Nessun crash o ANR. Telefonia, SIM e NFC non compaiono (già tolte in 4-C: `device/app-base/`).
- **Causa**: voci di AOSP che dipendono da servizi assenti: selettore di servizio password (nessun gestore di password installato); "Riepilogo notifiche" e "Organizzatore notifiche" aprono una pagina di spiegazione ma richiedono un servizio di IA sul dispositivo che non c'è.
- **Soluzione**: decisioni dell'utente (2026-12-08): "Password e passkey" resta; "Riepilogo notifiche" e "Organizzatore notifiche" nascoste con `config_notificationDefaultUnsupportedAdjustments` (`key_summarization`, `key_type`) in `device/overlay-sistema/res/values/config.xml`: è il modo di AOSP (NotificationManagerService li dichiara non supportati e Impostazioni non mostra le voci). Nessuna patch.
- **Stato**: risolto in QEMU (le due voci non compaiono, il resto di Notifiche funziona)
- **Date**: 2026-12-08
- **Riferimenti**: `device/app-base/LEGGIMI.md`; `device/app-base/voci-accettate.txt`; giro `giro-app-2026-12-08-141955`
- **Fonti**: prova in QEMU (4-H6)

### APP-31 · Nessuno screenshot: la barra di cattura di Android 17 è accesa solo per i desktop
- **Sintomo**: sui due tablet (`amici-6`) il riquadro "Registra schermo" registra soltanto; non c'è modo di fare lo screenshot, intero o di una porzione, dal pannello rapido.
- **Dove**: SystemUI (`ScreenRecordTile`, `ScreenCaptureRecordFeaturesInteractor`, `ScreenCaptureDeviceStateRepositoryImpl`), risorsa `config_enableLargeScreenScreencapture` (`SystemUI/res-product/values/config.xml`).
- **Causa**: il riquadro apre la barra di cattura unificata (screenshot o registrazione; schermo intero, porzione, finestra) solo se i flag `large_screen_screencapture`, `large_screen_recording`, `new_screen_record_toolbar` (tutti ENABLED, sola lettura, in `build/release/aconfig/cp2a/com.android.systemui/`) e la risorsa sono veri. AOSP la mette a true solo per `product="desktop"`; per default e tablet è false, e il nostro prodotto è `PRODUCT_CHARACTERISTICS := tablet`. Con la risorsa falsa resta la sola registrazione.
- **Soluzione**: overlay statico `chuwi_overlay_cattura` (`device/overlay-cattura`, partizione vendor, bersaglio `com.android.systemui`) con la risorsa a true. SystemUI non dichiara `<overlayable>`, quindi nessun gruppo o politica da rispettare (stessa via di `chuwi_overlay_scatola_nera_qs`). Verificato sui sorgenti: la voce "Screenshot" del menu del tasto di accensione (`config_globalActionsList` del framework) non è tolta da nessun nostro overlay; `screenrecord` è fra i riquadri predefiniti di AOSP (le due liste di `quick_settings_tiles_default*`, riprese anche dall'overlay della scatola nera). Restano anche Meta+Ctrl+S e il tasto Stamp da tastiera. Prova: `script/prove/prova-cattura.sh <prodotti>` (`CATTURA: SI/NO`).
- **Stato**: in prova (overlay scritto; build e prova in QEMU da fare)
- **Regola per altri dispositivi**: le risorse di `res-product` di SystemUI scelgono per tipo di prodotto (`tablet`, `desktop`): un tablet non ottiene le funzioni "per schermi grandi" accese per i desktop; si accendono con un overlay statico.
- **Date**: 2026-12-08
- **Riferimenti**: `device/overlay-cattura/res/values/config.xml`; `script/prove/prova-cattura.sh`; STR-25 (tocco sul riquadro)
- **Fonti**: sorgenti AOSP (android17-release), `PIANO.md` R-A6 (passo A6-4)

### APP-32 · Browser: Firefox al posto di Chromium su richiesta dell'utente
- **Sintomo**: dopo la prova di `amici-8` l'utente chiede Firefox come browser dell'immagine al posto del nostro Chromium; sull'Hi10 Max l'amico aveva già installato Firefox come app utente con `amici-8` e funzionava (rifiuti SELinux innocui di `untrusted_app`: `sysfs_chuwi_dmi` "id" search, `proc_version`, `netlink_route` bind).
- **Dove**: `app/browser/` (`scarica-firefox.sh`, `VERSIONE-FIREFOX`, `prepara-browser.sh`, `frammento-prodotto.mk`, `prova-browser.sh`), `device/overlay-sistema` (browser predefinito), `device/pacchetti/`, script di prova.
- **Causa**: scelta dell'utente (non un difetto). Con Firefox ufficiale cade anche la compilazione di Chromium per il browser (APP-09: resta solo quella del WebView).
- **Soluzione**: Firefox ufficiale di Mozilla (`org.mozilla.firefox`, APK x86_64 della 162.0 da `archive.mozilla.org/pub/fenix/releases/`; Mozilla non pubblica checksum per gli APK di Android: `scarica-firefox.sh` controlla l'MD5 dell'ETag, il pacchetto, l'ABI x86_64 e la firma di Mozilla con `apksigner`, e annota lo sha256) come modulo `Firefox` (`android_app_import`, `presigned` + `preprocessed`: la build non tocca lo zip, resta la firma di Mozilla; `skip_preprocessed_apk_checks` perché le librerie native dell'APK sono compresse) più il gruppo `FirefoxLibs` (un `Android.mk` generato in `prebuilt/`, perché Soong non installa file in una sottocartella di `/product/app`) che installa le 20 librerie, estratte dall'APK da `prepara-browser.sh`, in `/product/app/Firefox/lib/x86_64/` (un'app di sistema non ha le librerie estratte da PackageManager: `PackageAbiHelperImpl` usa la cartella `lib/` accanto all'APK, che deve esistere nell'immagine), app di sistema in `/product/app`, non privilegiata, senza dex preopt. Browser predefinito con `config_defaultBrowser = org.mozilla.firefox` nell'overlay `chuwi_overlay_framework` (AOSP la lascia vuota). Il modulo `Chromium` non si genera più in `prebuilt/Android.bp`; il WebView di sistema nostro (`ChuwiWebView`, `com.android.webview`, da Chromium con H.264/AAC) resta, perché le app lo usano per mostrare pagine web. Licenze: MPL-2.0, binario ufficiale non modificato (marchio Mozilla). Firefox non si aggiorna da solo: si aggiorna con l'immagine (`scarica-firefox.sh --ultima`) o installando l'APK nuovo.
- **Stato**: da verificare in amici-9 (QEMU: apertura, pagina caricata, browser predefinito, WebView nostro attivo; poi sui tablet)
- **Regola per altri dispositivi**: un APK già firmato con targetSdkVersion >= 30 si importa con `presigned` + `preprocessed` (altrimenti Soong/Make riscrivono lo zip e rompono la firma v2); se è un'app di sistema con le librerie native compresse, le librerie vanno preinstallate nella cartella `lib/<abi>/` dell'app (PackageManager non le estrae), senza toccare l'APK; Firefox ufficiale resta firmato da Mozilla e gli aggiornamenti manuali dell'APK ufficiale si installano sopra. Il browser di sistema predefinito si sceglie con `config_defaultBrowser`; il WebView di sistema è un'altra cosa e resta da Chromium.
- **Date**: 2026-12-09
- **Riferimenti**: `app/browser/LEGGIMI.md`; `app/browser/scarica-firefox.sh`; APP-09; `PIANO.md` R-A8
- **Fonti**: richiesta dell'utente, prova di `amici-8`

### APP-33 · Android 17: Firefox non apre pagine della rete locale finché ACCESS_LOCAL_NETWORK non è concesso
- **Sintomo**: nella prova in QEMU Firefox mostrava la finestra "Consentire a Firefox di trovare i dispositivi vicini, connettersi e stabilirne la posizione relativa?" e, aprendo `http://10.0.2.2:<porta>/`, la pagina restava vuota ("Connessione non riuscita"): il server non riceveva nessuna richiesta. Il tocco automatico su "Consenti" (uiautomator, `input tap`) lasciava il permesso `granted=false` (flag USER_SET); `pm grant` invece lo concedeva e la pagina si caricava.
- **Dove**: Firefox come app di sistema (`/product/app/Firefox`), `app/browser/default-permissions-firefox.xml`, `app/browser/prova-browser.sh`.
- **Causa**: Android 17 protegge gli indirizzi privati con il permesso a tempo di esecuzione `ACCESS_LOCAL_NETWORK` (gruppo "dispositivi vicini"); senza concessione le connessioni verso la rete locale falliscono. Perché il tocco automatico sul pulsante non lo concedesse non è chiarito (tocco iniettato o finestra dei permessi).
- **Soluzione**: eccezione di default-permissions installata in `/product/etc/default-permissions/` da `app/browser/frammento-prodotto.mk` (`PRODUCT_COPY_FILES`): `ACCESS_LOCAL_NETWORK` concesso di serie a `org.mozilla.firefox` con `fixed="false"`, quindi l'utente lo può revocare da Impostazioni. Verificato nei sorgenti (`DefaultPermissionGrantPolicy`): legge anche la cartella di `product`, vale per un'app di sistema non privilegiata e il permesso è "dangerous". `prova-browser.sh` controlla che sia già `granted=true` prima di aprire la pagina.
- **Stato**: da verificare in amici-9 (QEMU: concesso di serie; sui tablet: dopo l'avvio Firefox deve aprire una pagina della rete locale, per esempio il router; poi togliere il permesso a Firefox da Impostazioni, riaprire la pagina, toccare "Consenti" col dito e controllare che si apra: se no il difetto è del sistema e riguarda anche altre app, per esempio VLC con le cartelle di rete)
- **Regola per altri dispositivi**: le app che devono raggiungere indirizzi privati hanno bisogno di `ACCESS_LOCAL_NETWORK` (Android 17); per un browser di sistema si concede di serie con un file in `etc/default-permissions/`.
- **Date**: 2026-12-09
- **Riferimenti**: APP-32; `app/browser/default-permissions-firefox.xml`
- **Fonti**: prova in QEMU di `prova-browser.sh`

### APP-34 · Installatore grafico: l'app non può scrivere sui dischi, serve un ponte e un dominio SELinux dedicato
- **Sintomo**: richiesta dell'utente (R-I, 2026-12-11) di un'app a dito che installi il sistema su un disco della macchina, "come nelle live di Linux". Un'app Android (anche firmata con la chiave di piattaforma) non può né aprire i block device né montare: scrive solo nella sua cartella e nelle proprietà che la sepolicy le consente.
- **Dove**: `app/installa/` (app `InstallaLive`, ponte `chuwi-installa-ponte`, `init.installa.rc`, `sepolicy-system-ext/private/`, stub del motore in `stub/`).
- **Causa**: il lavoro vero lo fa il motore C `chuwi-installa` (R-I2, ramo `binario-I2-motore`); tra l'app e il motore serve un processo che lo lanci con i permessi giusti e ne riporti l'uscita.
- **Soluzione**: stesso schema della Diagnostica, ma con un dominio stretto invece di `su`: l'app scrive proprietà di sistema `sys.chuwi.installa.{disco,elenca,installa}` (tipo `chuwi_installa_prop`, `system_internal_prop`, scrivibile solo da `platform_app`); trigger `on property:` in un `.rc` di `/system_ext` (letto da init, quindi non serve `system_restricted_prop`) avviano due servizi oneshot disabled solo se `ro.boot.chuwi_live=1`; il ponte (C, dominio `chuwi_installa`, nessuna shell) valida gli argomenti, rifiuta se non si è in live, lancia il motore con `--elenca` / `--installa <disco> --conferma CANCELLA` e ne copia l'uscita in `/data/chuwi-installa/<azione>.txt` (cartella `chuwi_installa_data_file`, `core_data_file_type`, leggibile dall'app) tra `ID <id>` e `FINE <codice>`; il disco passa come argomento di servizio con espansione `${sys.chuwi.installa.disco}`. Tutto in system_ext (Treble rispettato: nessun tipo vendor).
- **Stato**: risolto (QEMU con il motore vero: `app/installa/prova-installa-app.sh`, vedi APP-38)
- **Regola per altri dispositivi**: un'azione privilegiata richiesta da un'app si fa con proprietà di sistema + servizio init oneshot in un dominio proprio (tipo dell'eseguibile con `init_daemon_domain`, nessun `seclabel`), non con `su`; l'uscita passa da un file in una cartella di `/data` con tipo `core_data_file_type`, che i `coredomain` possono leggere.
- **Date**: 2026-12-11
- **Riferimenti**: `app/installa/LEGGIMI.md`; `PIANO.md` R-I (I2, I4); SEL-07 (il dominio `su` della diagnostica)
- **Fonti**: `PIANO.md` R-I4, sorgenti AOSP (`system/sepolicy/private/domain.te`)

### APP-35 · Dischi interi e `block_device`: un dominio nuovo non può aprirli (neverallow di AOSP)
- **Sintomo**: un dominio dedicato che scrive sui dischi non compila: `neverallow { domain -kernel -init -recovery } block_device:blk_file { open read write }` in `system/sepolicy/private/domain.te` (e `mknod` ristretto a kernel/init/ueventd/vold/apexd, quindi il motore non può nemmeno crearsi i nodi come fa vold con `/dev/block/vold/`).
- **Dove**: `app/installa/sepolicy-system-ext/private/file_contexts` e `chuwi_installa.te`.
- **Causa**: i nodi `/dev/block/nvme0n1`, `sd?`, `mmcblk0` e le partizioni hanno tutti il tipo generico `block_device`; AOSP vuole che ogni accesso passi da un tipo più specifico.
- **Soluzione**: si rietichettano **solo i nodi dei dischi interi** (`/dev/block/(nvme[0-9]+n[0-9]+|mmcblk[0-9]+|sd[a-z]+)` → `chuwi_installa_disco_device`) con la `file_contexts` di system_ext; le partizioni restano `block_device` (le usano init, dm, vold, fsck: rietichettarle potrebbe rompere l'avvio). Il motore deve quindi lavorare sui nodi interi, con gli scostamenti (GPT, copie, impronte). Le ioctl concesse (`BLKGETSIZE64`, `BLKRRPART`, `BLKFLSBUF`, `BLKDISCARD`, `BLKZEROOUT`...) sono quelle probabili e si completano con i rifiuti reali del motore vero.
- **Stato**: risolto (il motore vero lavora solo sui nodi interi e scrive la voce di avvio direttamente nella FAT, senza mount: APP-38)
- **Regola per altri dispositivi**: un servizio che deve scrivere sui dischi non può usare `block_device`: o rietichetta i nodi che gli servono con un tipo proprio (solo quelli, mai le partizioni di sistema) o, solo se è `vold`/`apexd`, crea i suoi nodi.
- **Date**: 2026-12-11
- **Riferimenti**: APP-34; `app/installa/LEGGIMI.md` (sezione SELinux)
- **Fonti**: `system/sepolicy/private/domain.te` (righe del neverallow su `block_device` e su `mknod`)

### APP-36 · Icona dell'installatore solo in live: attività spenta nel manifesto, accesa da un ricevitore (superata da APP-39)
- **Sintomo**: l'app deve esserci solo nella live; nel sistema installato un'icona che cancella il disco è un rischio.
- **Dove**: `app/installa/AndroidManifest.xml`, `LiveReceiver.java`.
- **Causa**: la differenza fra live e installato sta solo nella riga di comando del kernel (`androidboot.chuwi_live=1`, che diventa `ro.boot.chuwi_live`); non c'è un pacchetto diverso per le due immagini.
- **Soluzione**: l'attività `InstallaActivity` è `android:enabled="false"` nel manifesto; `LiveReceiver` (`BOOT_COMPLETED`) la accende con `setComponentEnabledSetting(ENABLED)` se `ro.boot.chuwi_live=1` e la tiene spenta altrimenti. In live `/data` sta in RAM: a ogni avvio si riaccende; nel sistema installato non si accende mai (nemmeno per un attimo). In più il trigger init e il ponte rifiutano di agire fuori dalla live, e se l'attività viene aperta lo stesso (`am start`) mostra solo che funziona dalla chiavetta.
- **Stato**: superato da APP-39 (l'icona sul tablet vero non compariva: il meccanismo è stato tolto). Stato di allora: da verificare (QEMU: icona fra le attività del launcher in live e attività spenta di serie nel manifesto, provato; l'assenza dell'icona a sistema installato va vista nella prova di avvio dal disco installato: l'immagine live senza `androidboot.chuwi_live=1` non finisce l'avvio, perché senza la zram di `device/live/live.rc` `userdata` è il segnaposto minuscolo della chiavetta)
- **Regola per altri dispositivi**: superata da APP-39: non si accende un'icona con un ricevitore di boot (sul tablet vero non è scattato); l'attività resta sempre accesa e il divieto sta nell'azione.
- **Date**: 2026-12-11
- **Riferimenti**: `app/installa/LEGGIMI.md`; `prova-installa-app.sh` (passo 8)
- **Fonti**: `PIANO.md` R-I4

### APP-37 · Servizio init in un dominio nuovo: file di uscita illeggibili all'app (umask) e sysfs generico vietato ai coredomain
- **Sintomo**: (1) la prima prova dell'installatore restava su "Ricerca dei dischi…": il ponte aveva scritto `/data/chuwi-installa/elenca.txt` con modo `rw-------`, e l'app (altro uid) non lo leggeva; (2) la build si fermava con `neverallow on line 145 of system/sepolicy/private/coredomain.te violated by allow chuwi_installa sysfs:file { ioctl read ... }`.
- **Dove**: `app/installa/ponte/chuwi-installa-ponte.c`, `app/installa/sepolicy-system-ext/private/{chuwi_installa.te,file_contexts}`.
- **Causa**: (1) init lancia i servizi con umask 077, quindi i file creati dal processo non sono leggibili da altri uid anche se SELinux lo permette; (2) i `coredomain` non possono leggere file con l'etichetta generica `sysfs` (solo tipi etichettati esplicitamente).
- **Soluzione**: (1) `fchmod(out, 0644)` subito dopo la creazione del file; (2) niente `allow ... sysfs:file`: si leggono dir e collegamenti di `sysfs` e i file dei dischi (`size`, `dev`, `removable`, `ro`, `model`, `name`) con un'etichetta `sysfs_devices_block` data da `file_contexts` di system_ext.
- **Stato**: risolto (QEMU: elenco, installazione finta e riavvio senza rifiuti `avc` del dominio `chuwi_installa`)
- **Regola per altri dispositivi**: un file creato da un servizio init per essere letto da un'app va con `fchmod` esplicito (umask 077); un coredomain legge sysfs solo con tipi specifici etichettati in `file_contexts`.
- **Date**: 2026-12-11
- **Riferimenti**: APP-34, APP-35
- **Fonti**: prova `app/installa/prova-installa-app.sh`

### APP-38 · Integrazione del motore vero con il ponte: niente mount, niente SYS_ADMIN, sysfs dei dischi NVMe sotto `nvme/nvme<N>/`
- **Sintomo**: la sepolicy scritta per lo stub (APP-34, APP-35, APP-37) prevedeva mount vfat della nuova EFI, `SYS_ADMIN` e file sysfs sotto `.../block/<d>/`; il motore vero (R-I2) non monta nulla (scrive la voce di avvio direttamente nella FAT32), apre solo i dischi interi da `/dev/block/<nome>` e legge più file di sysfs (partizioni, `device/model|vendor|type|name`, `holders`, `loop*/loop/backing_file`).
- **Dove**: `app/installa/sepolicy-system-ext/private/{chuwi_installa.te,file_contexts}`, `init.installa.rc`, `ponte/chuwi-installa-ponte.c`, `prova-installa-app.sh`.
- **Causa**: lo stub non apriva nessun disco, quindi le regole sui dischi erano ipotesi (APP-35); i dischi NVMe non stanno sotto `.../block/<d>/` ma sotto `.../nvme/nvme<N>/<d>/`.
- **Soluzione**: tolti tipo e punto di montaggio (`/dev/chuwi-installa`, `mkdir` in `on init`), regole `filesystem`, `dontaudit installd` e `SYS_ADMIN` (servizio con `capabilities` vuoto: `BLKRRPART` fallisce con EPERM ed è non fatale; la ioctl resta consentita a SELinux, che la controlla prima della capability); ioctl ridotte a `BLKFLSBUF BLKSSZGET BLKRRPART`; etichette `sysfs_devices_block` per `size|dev|ro|removable|partition` del disco e `size|dev|ro|partition` delle partizioni (percorso `…/(nvme…|mmcblk…|sd…)/` anche sotto `nvme/nvme<N>/`), `model|transport` (NVMe), `model|vendor|type` (SCSI/USB/SATA), `name|type` (MMC); `sysfs_block` e `proc_swaps` letti; `/proc/self/mountinfo` ha l'etichetta del processo (regola di AOSP per `self`). Il ponte manda lo stderr del motore al logcat invece che nel file dell'app. Controllo dei domini che usavano `block_device:blk_file` (vold, fsck, gsid, apexd, init, ueventd, scatola nera, Diagnostica): nessuno usa i nodi interi (vold crea i suoi, init/ueventd sono esenti, scatola nera e Diagnostica lavorano in `su` sulle partizioni), quindi la rietichettatura non toglie permessi; confermato da zero rifiuti `avc` nelle prove. Stub, cartella `stub/` e `motore/LEGGIMI.md` (spostato in `app/installa/LEGGIMI.md`) tolti.
- **Stato**: risolto (QEMU, motore vero: elenco con il solo NVMe da 20 GiB e mai la chiavetta, installazione fino a "completata", avvio dal solo NVMe con `boot_completed`, icona assente, `/data` su userdata, zero `avc: denied`) Aggiunta del 2026-12-12 (integrazione R-F): in un giro di `prova-installa-app.sh` 4 rifiuti `search` su `sysfs_loop` e `sysfs_dm` dal controllo "disco in uso" (`loopN/loop/backing_file`, `holders/` verso i `dm-N`; compaiono solo se in quel momento ci sono loop o dm attivi): aggiunte letture `r_dir_file` su `sysfs_loop` e `sysfs_dm` in `chuwi_installa.te`.
- **Regola per altri dispositivi**: la sepolicy di un servizio che scrive sui dischi si scrive guardando cosa apre il programma vero (`strace` o elenco in testa al sorgente), non un finto; sysfs dei dischi NVMe e SCSI hanno percorsi diversi e vanno etichettati tutti e due.
- **Date**: 2026-12-12
- **Riferimenti**: APP-34, APP-35, APP-37; LIV-30; `app/installa/LEGGIMI.md`
- **Fonti**: `prova-installa-app.sh`

### APP-39 · Icona dell'installatore assente sul tablet vero: attività spenta nel manifesto e mai accesa dal ricevitore di boot
- **Sintomo**: su `amici-13`, sul tablet, l'app "Installa AOSP Live" non aveva nessuna icona (in QEMU, build di sviluppo, c'era).
- **Dove**: `app/installa/AndroidManifest.xml`, `LiveReceiver.java` (tolto).
- **Causa**: l'attività era `android:enabled="false"` e la accendeva un ricevitore di `BOOT_COMPLETED` solo se `ro.boot.chuwi_live=1`. Sul tablet l'accensione non è avvenuta (ricevitore non chiamato, o chiamato prima che il launcher rileggesse le attività: non indagato, perché il meccanismo stesso è fragile e inutile). Un'icona che dipende da un evento di boot è un punto di rottura in più senza alcun vantaggio di sicurezza: a proteggere i dischi sono già il trigger init e il ponte, che rifiutano fuori dalla live.
- **Soluzione**: niente `android:enabled="false"`, niente ricevitore, niente `RECEIVE_BOOT_COMPLETED`; `LiveReceiver` eliminato (`TAG` e `inLive()` stanno in `InstallaActivity`). L'icona c'è sempre in live, con lo stesso nome in ogni lingua. Il nome è poi diventato "AOSP INSTALLER" (R-F2; la voce del menu di avvio resta "Installa AOSP Live"). Il ramo "app aperta nel sistema installato con l'avviso" resta solo come difesa: nel sistema installato l'app non c'è più (APP-40, R-F4); il ponte rifiuta comunque ogni richiesta fuori dalla live.
- **Stato**: risolto per la live (icona su `amici-14`); la parte "icona anche nell'installato" è superata da APP-40
- **Regola per altri dispositivi**: non far dipendere la presenza di un'icona da un evento di boot: l'attività resta sempre accesa e la restrizione sta nell'azione (qui il ponte e init che rifiutano), non nella visibilità; un test in emulatore non garantisce che il ricevitore scatti sull'hardware vero.
- **Date**: 2026-12-12
- **Riferimenti**: APP-36 (superata); `app/installa/LEGGIMI.md`; `prova-installa-app.sh`
- **Fonti**: `PIANO.md` (I5)

### APP-40 · L'installer non deve esistere nel sistema installato: app nascosta da init con un bind mount, senza eventi di Android
- **Sintomo**: dopo APP-39 l'icona dell'installer era presente anche nel sistema installato (dove si apriva solo con un avviso inutile). Richiesta dell'utente (R-F4, 2026-12-12): nell'installato né icona né app; `pm list packages` non deve mostrare `org.chuwiandroid.installa`.
- **Dove**: `app/installa/init.installa.rc`, `app/installa/vuota/`, `app/installa/frammento-prodotto.mk`, `app/installa/motore/chuwi-installa.c` (`genera_voce`), `app/installa/prova-installa-app.sh` (passo 9)
- **Causa**: il sistema installato è una copia byte per byte delle partizioni della live (`system_ext` compreso), quindi l'APK non si può escludere in build; e il vecchio metodo (attività spenta e accesa da un ricevitore `BOOT_COMPLETED`) sul tablet non aveva funzionato (APP-39): non si usano eventi di Android.
- **Soluzione**: `chuwi-installa` aggiunge `androidboot.chuwi_installato=1` (oltre a `chuwi.installato=1`, che serve allo stadio zero) alla voce di avvio del disco installato (`token_da_togliere` lo toglie dalla sorgente, per non duplicarlo); init lo vede come `ro.boot.chuwi_installato=1` e, in `init.installa.rc`, `on post-fs && property:ro.boot.chuwi_installato=1` esegue `mount none /system_ext/etc/chuwi-installa-vuota /system_ext/app/InstallaLive bind`: sopra la cartella dell'app compare una cartella che contiene solo un `LEGGIMI.txt` (copiata nell'immagine da `frammento-prodotto.mk`), cioè nessun APK. `post-fs` precede di molto `system_server`: PackageManager scansiona `/system_ext/app` quando l'APK è già coperto, trova una cartella senza APK, scrive un avviso nel log ("Failed to parse ... No packages found", innocuo per le app di sistema: nessuna cancellazione) e il pacchetto non esiste. Perché non lo stadio zero: `system_ext` lo monta il primo stadio di Android, dopo lo stadio zero (che prepara solo i nodi dm e il fstab); a quel punto il percorso non esiste. Perché non un tmpfs: un tmpfs senza `context=` ha l'etichetta `tmpfs`, su cui AOSP dà a tutti i domini solo `getattr search` (`domain.te`), quindi `system_server` non potrebbe leggere la cartella (rifiuto avc); con `context=` servirebbero un tipo nuovo `contextmount_type` e regole in più. SELinux del bind: nessuna regola nuova. `init` ha già `allow init system_file:dir mounton` (`private/init.te`; `/system_ext(/.*)?` è `system_file`, non `exec_type`, quindi il neverallow "niente mounton su exec_type" di `domain.te` non scatta); un bind controlla solo `mounton` sul punto di montaggio; la cartella sorgente è `system_file` come l'APK originale, quindi `system_server` la legge con gli stessi permessi di prima. Nessun `dontaudit`. Nella live la condizione non scatta (niente `chuwi_installato`): nessun effetto sull'avvio della live; se il mount fallisse nell'installato init prosegue (l'app resterebbe visibile, l'avvio non si blocca). Il ramo `NON_LIVE` di `InstallaActivity` resta solo come difesa; il ponte e i servizi init dell'installer nel sistema installato restano inerti (rifiutano fuori dalla live).
- **Stato**: da verificare (`prova-installa-app.sh` passo 9: avvio dal solo NVMe installato, `pm list packages` senza il pacchetto, nessuna attività LAUNCHER, `am start` fallisce, nessun avc; poi sul tablet con `amici-15`)
- **Regola per altri dispositivi**: per togliere un'app da un'immagine che è copia di un'altra, non affidarsi a eventi di avvio di Android: coprire in init (prima di PackageManager) la sua cartella con una cartella senza APK; il bind mount di una cartella già presente nell'immagine non richiede tipi né regole SELinux nuove, mentre un tmpfs sì (l'etichetta `tmpfs` non è leggibile da `system_server`).
- **Date**: 2026-12-12
- **Riferimenti**: APP-39; `app/installa/LEGGIMI.md`; `prova-installa-app.sh`
- **Fonti**: `PIANO.md` (R-F4)

## SELinux

### SEL-01 · Regole SELinux troppo larghe (binario 6-A / gate 6.1): sysfs generico, dontaudit, relabelfrom, capability
- **Sintomo**: regole larghe nelle nostre `.te`: lettura di `sysfs` generico, `domain`, capability da amministratore, `dontaudit` che nascondono rifiuti veri (6 regole e 10 file con `dontaudit`); `chuwi_gpu_scelta` con `relabelfrom` su tutto sysfs e `fowner`; regole in conflitto con i neverallow di AOSP (per esempio `system_suspend` su `sysfs_batteryinfo`). L'analisi `selinux-6.1.md` le ha censite (A1-A8, D, E).
- **Dove**: policy nostra (server; QEMU tablet-32; tablet Chuwi).
- **Causa**: regole scritte larghe per comodità o prima che si sapesse dove stanno i nodi sysfs.
- **Soluzione**: binario 6-A: etichette precise in `file_contexts`/`genfs_contexts` (applicate da ueventd) e permessi sui soli tipi mirati. Entrato in main (merge 6-A, `4f4b9f8`): diagnosi solo non-user, tolti i `dontaudit` kernel/device, sensori su etichette mirate, `allowxperm`, `modprobe` unificato, `chuwi_gpu_scelta` senza `relabelfrom` su sysfs né `fowner` (`prova-scelta.sh` 65/65); script `rifiuti-selinux.sh` e controllo statico delle regole. Le schede collegate (camera, kernel/vendor_file, dlkm_loader, audio_volumi, App Diagnostica in build `user`) restano aperte.
- **Stato**: aperto (in gran parte risolto: 6-A unita in main il 2026-12-07 sera; l'immagine amici-4 in enforcing funziona sui due tablet veri; restano il passo fotocamere della 6.1 e un giro completo di `rifiuti-selinux.sh`)
- **Regola per altri dispositivi**: le etichette sysfs vanno date con `file_contexts`/`genfs_contexts` (ueventd) e permessi sui tipi mirati, senza `relabelfrom` su sysfs; occhio ai neverallow di AOSP.
- **Date**: 2026-12-07
- **Riferimenti**: `analisi/selinux-6.1.md`; `script/prove/rifiuti-selinux.sh`; PIANO.md: 6-A; commit bb53415, 6b22fc4, f8c7434, fe5a9fc, ba364bc, 9efc09c, 4f4b9f8
- **Fonti**: piano, git

### SEL-02 · HAL fotocamera e `libcamera_cam`: regole scritte dai sorgenti non provate; lettura di tutto `sysfs` nasconde i rifiuti
- **Sintomo**: i domini `hal_camera_libcamera` e `libcamera_cam` hanno regole scritte leggendo i sorgenti (nodi V4L2/media, sysfs in lettura, dma_heap, memfd, cartella di lavoro), non ancora provate: si aspettano rifiuti da aggiungere uno alla volta. `hal_camera_libcamera.te:44` e `libcamera_cam.te:33` leggono tutto `sysfs` (libcamera percorre `/sys/class/media/devices`, `/sys/dev/char/<maj>:<min>/uevent`, firmware dei sensori); nei registri non ci sono rifiuti proprio perché la lettura larga li nasconde. I sorgenti di libcamera non sono sul server (c'è solo `build`).
- **Dove**: server/QEMU e tablet; HAL fotocamera e strumento `cam`. Il dominio `libcamera_cam` deve stare solo nelle build non `user`.
- **Causa**: regole non verificate; l'enumerazione di libcamera attraversa collegamenti verso `/sys/devices/...`.
- **Soluzione**: giustificata con riserva. Procedura proposta: build di prova senza le due righe larghe, SELinux permissive, `rifiuti-selinux.sh --adb` per elencare il necessario, poi un tipo per ognuno. La prova elenca i rifiuti `avc: denied` e le regole si aggiungono una per una. `cam` lanciato a mano da `adb root` gira nel dominio `su` (senza vincoli): per questo la prova lo lancia anche come servizio (`chuwi-libcamera-scatto`). I nodi `/dev/media*` e `/dev/v4l-subdev*` hanno etichetta `libcamera_media_device`.
- **Stato**: aperto (resta il passo fotocamere della 6.1)
- **Regola per altri dispositivi**: le regole scritte dai sorgenti si verificano raccogliendo i rifiuti in permissive e aggiungendoli uno alla volta; una prova lanciata da `adb root` gira in `su` e non vale come prova SELinux.
- **Date**: 2026-12-07 (analisi); leggimi: data non riportata (stesura precedente)
- **Riferimenti**: selinux-6.1.md A5, Non applicate; hal/fotocamera/LEGGIMI.md e hal/libcamera/LEGGIMI.md, sezioni "SELinux"
- **Fonti**: analisi, leggimi

### SEL-03 · `platform_app` legge `bluetooth_finder_prop`: rifiuto minore senza regola
- **Sintomo**: rifiuto `avc: denied { read }` di SystemUI (`platform_app`) sulla proprietà del Bluetooth "finder" (tipo `bluetooth_finder_prop`), visto su `tablet-23` (4 rifiuti nei registri di tablet-22..24).
- **Dove**: qualunque immagine AOSP in enforcing con Bluetooth; Chuwi Hi10 X1 (`tablet-23`); `system/sepolicy`, dominio `platform_app`.
- **Causa**: regola mancante; difetto di AOSP (la policy non permette la lettura).
- **Soluzione**: per `bluetooth_finder_prop` nessuna regola scritta: solo annotato, da decidere in 6.1. (Il caso fratello `bluetooth_lea_prop` è invece risolto: vedi scheda dedicata.)
- **Stato**: aperto (da riverificare nel giro completo di `rifiuti-selinux.sh`; fonti discordi: il piano dà i rifiuti di `tablet-23` come risolti in blocco dalla 6-A, ma né l'analisi né la storia citano una regola per `bluetooth_finder_prop`)
- **Date**: 2026-12-06 (storia, piano); 2026-12-07 (analisi)
- **Riferimenti**: difetti-di-terzi.md voce 10; selinux-6.1.md; storia-piano.md: "2026-12-06, mattina"; PIANO.md: Registro dei gate (tablet-23)
- **Fonti**: analisi, storia, piano

### SEL-04 · `kernel` legge tutto `vendor_file` per caricare firmware
- **Sintomo**: `device/sepolicy/kernel.te:6-8`: il kernel carica i firmware da `/vendor/firmware` senza passare da ueventd, con regole su tutto `vendor_file` (incluso `firmware_load`).
- **Dove**: policy di sistema nostra.
- **Causa**: AOSP non ha un tipo per `/vendor/firmware` (nessuna riga nei `file_contexts` di `system/sepolicy`).
- **Soluzione**: proposta: tipo proprio `chuwi_vendor_firmware_file`; non applicata.
- **Stato**: aperto
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md A6
- **Fonti**: analisi

### SEL-05 · `dlkm_loader`: `sys_module` e `module_load` provvisori
- **Sintomo**: `dlkm_loader.te:9,13,14` danno `sys_module` e `module_load` su `system_file` e `vendor_file` (copiate da goldfish); il nostro kernel ha 3511 moduli non compressi e non passa da questo servizio.
- **Dove**: `device/sepolicy-kernel-aosp/dlkm_loader.te`
- **Causa**: regole provvisorie ("sparisce con la fase 1.3").
- **Soluzione**: giustificata; da verificare che nell'immagine finale il servizio sia tolto.
- **Stato**: aperto
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md A7, C1
- **Fonti**: analisi

### SEL-06 · `chuwi_audio_volumi`: lettura e watch di `/dev`
- **Sintomo**: `hal/audio/sepolicy/chuwi_audio_volumi.te:13`: elencare `/dev` e inotify per attendere la comparsa di `/dev/snd`.
- **Dove**: servizio dei volumi audio.
- **Causa**: il servizio attende da sé `/dev/snd`.
- **Soluzione**: proposta: attendere `/dev/snd/controlC0` con `wait` in `chuwi-audio-volumi.rc`; altrimenti giustificata.
- **Stato**: aperto
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md A8
- **Fonti**: analisi

### SEL-07 · Servizi di diagnosi e scatola nera nel dominio `su`: un dominio vendor dedicato viola i neverallow; build `user` da decidere
- **Sintomo**: la compilazione della diagnosi 2-C ha scoperto 15 violazioni neverallow. Nella build `user` l'App Diagnostica non esiste (il commento di `frammento-prodotto.mk` dice "servirà un dominio proprio con permessi stretti, da fare con la 6.1"); restano nella policy il tipo `chuwi_rapporti_file`, le regole di init e le proprietà `chuwi_diagnostica_prop` senza ascoltatori. Inoltre init non smontava la scatola nera allo spegnimento.
- **Dove**: immagine Android userdebug; servizi di diagnosi/scatola nera, App Diagnostica (`app/diagnostica/`); binario 2-C e 3-F.
- **Causa**: un dominio vendor dedicato non passa i neverallow di AOSP; il servizio usa quindi il dominio `su`, che in `user` non esiste.
- **Soluzione**: servizio nel dominio `su` (solo build debuggable/userdebug), niente dominio vendor dedicato; regola SELinux per il montaggio della scatola nera (`su`); regola aggiunta per lo smontaggio della scatola nera allo spegnimento (commit 82b43e6). Aperta la decisione dell'utente: dominio proprio con `neverallow` da rispettare oppure componente solo debuggable dichiarato nei limiti noti.
- **Stato**: aperto (aggirato per userdebug con il dominio `su`; decisione per la build `user` da prendere)
- **Regola per altri dispositivi**: per una futura build "user" servirà un dominio proprio con permessi stretti (da fare con la 6.1).
- **Date**: 2026-12-02 / 2026-12-04 (git); 2026-12-03 (piano); 2026-12-06 (smontaggio); 2026-12-07 (analisi)
- **Riferimenti**: ebcfe7c, 24f67f1, 82b43e6; PIANO.md: Registro dei gate (Binario 2-C), Capitolo 4 (4-G); selinux-6.1.md F, H, Metodo per il gate; storia-piano.md: "Esiti della notte" (3-F)
- **Fonti**: analisi, git, piano, storia

### SEL-08 · `external/0` e `libcamera/0` non etichettati; il binario RV non corrisponde a `file_contexts`
- **Sintomo**: `service_contexts` etichetta come `hal_camera_service` solo `internal/0` e `virtual/0`; le regex di `file_contexts` (`system/sepolicy/vendor/file_contexts:38-43`) non coprono `...-V1-libcamera-service`.
- **Dove**: AOSP `system/sepolicy`.
- **Causa**: policy di AOSP pensata per altri nomi.
- **Soluzione**: righe nostre in `service_contexts` e `file_contexts`, oppure rinomina del binario in `...-V1-service`; frammento VINTF da scrivere (il provider external non ha `vintf_fragments`).
- **Stato**: aggirato (da scrivere)
- **Date**: 2026-11-27
- **Riferimenti**: c-fotocamere.md Verifica 9, 10
- **Fonti**: analisi

### SEL-09 · `modprobe` e il portachiavi del kernel: rifiuti a ogni caricamento di moduli da `.rc` vendor
- **Sintomo**: a ogni caricamento di moduli compaiono rifiuti (visti con cfg80211/ccm e col modulo bluetooth), benché il modulo si carichi comunque.
- **Dove**: caricamento di un modulo da un `.rc` vendor in enforcing (tablet e QEMU); `system/sepolicy`, dominio `vendor_modprobe`.
- **Causa**: modprobe prova a scrivere sul proprio keyring (`vendor_modprobe self:key write`) e il kernel lo cerca (`kernel vendor_modprobe:key search`); la policy di AOSP non lo permette (a init lo dà con `init:key`).
- **Soluzione**: `device/sepolicy/modprobe.te`, una sola volta (prima duplicata in `chuwi_wifi.te` e `chuwi_bluetooth.te`; collocata fuori dai componenti perché un componente escluso con `CHUWI_COMPONENTI_ESCLUSI` non lasci mancare la regola all'altro). Unificazione entrata con la 6-A.
- **Stato**: aggirato (regola scritta e unita in main; da riverificare nel giro completo di `rifiuti-selinux.sh`)
- **Regola per altri dispositivi**: una regola usata da più componenti va messa fuori dai componenti, così escluderne uno non la fa mancare agli altri.
- **Date**: 2026-12-07 (6-A)
- **Riferimenti**: difetti-di-terzi.md voce 11; selinux-6.1.md (sezione E, "Correzioni applicate")
- **Fonti**: analisi, git

### SEL-10 · Proprietà senza etichetta (`default_prop`) lette da HAL fotocamera e driver Vulkan
- **Sintomo**: `hal_camera_libcamera` legge `ro.camera.req.fmq.size` ecc. come `default_prop` (20 rifiuti nei registri già raccolti, prima della regola); il driver Vulkan in `chuwi_gpu_scelta` legge `ro.build.*` senza etichetta e fallisce senza conseguenze.
- **Dove**: `hal/fotocamera/sepolicy/hal_camera_libcamera.te:51`, `grafica/sepolicy/chuwi_gpu_scelta.te:42`.
- **Causa**: proprietà non etichettate.
- **Soluzione**: `dontaudit` giustificati; da verificare nella prossima raccolta che il rifiuto camera sia sparito; la proprietà vera andrebbe etichettata `ro.camera.*` come fa Cuttlefish. Terzo caso (R-A11, AUD-22): `dontaudit hal_audio_default default_prop:file read` (`hal/audio/sepolicy/hal_audio_default.te`) per `ro.audio.usb.period_us`, che `alsa_device_profile` legge a ogni apertura di una scheda USB. DEROGA ESPLICITA: il `dontaudit` e' largo, nasconde la lettura di qualunque proprieta' senza etichetta da parte dell'HAL audio, non di una sola. Etichettare la proprieta' non e' possibile (verificato 2026-12-11 con `check_prop_prefix.py --strict` di `system/sepolicy/tests`, lo stesso controllo del build, su `ro.audio.usb.period_us u:object_r:vendor_audio_usb_prop:s0 exact int`: "Allowed property prefixes ... 'ro.boot.', 'ro.hardware.', 'ro.odm.', 'ro.vendor.', 'odm.', 'persist.odm.', 'persist.vendor.', 'vendor.'"; il namespace e' imposto anche da VTS `vts_treble_sys_prop_test`): un `property_contexts` di vendor non puo' definire `ro.audio.*`, e il nome e' scritto nel codice di AOSP. Precedenti: camera (`hal_camera_libcamera.te`) e `chuwi_gpu_scelta`. Da rivedere se AOSP etichetta la proprieta' (`audio_config_prop` elenca gia' altre `ro.audio.*`).
- **Stato**: aggirato
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md E14, E15
- **Fonti**: analisi

### SEL-11 · Servizi nostri in dominio `su` (permissive in userdebug) falsano il gate 6.1
- **Sintomo**: `su` è permissive in userdebug/eng (`system/sepolicy/private/su.te:34`); cinque servizi nostri (`chuwi_nera`, `chuwi_diag_raccogli`, `chuwi_diag_chiavetta`, `chuwi_diag`; in tutto cinque definizioni di servizio) hanno `seclabel u:r:su:s0`: il registro conterrà rifiuti `permissive=1` e il "giro senza rifiuti" non vale per quei servizi.
- **Dove**: immagine userdebug.
- **Causa**: configurazione dei servizi di debug.
- **Soluzione**: il gate si esegue su un'immagine con `CHUWI_SCATOLA_NERA=0 CHUWI_DIAGNOSTICA=0` e senza `chuwi.diagnosi=1`; le righe `permissive=1` si elencano a parte (colonna `permissive` del TSV).
- **Stato**: aggirato
- **Regola per altri dispositivi**: il gate SELinux va eseguito su un'immagine senza servizi nel dominio `su` (permissive), elencando a parte le righe `permissive=1`.
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md F, Metodo per il gate
- **Fonti**: analisi

### SEL-12 · Processo isolato di Chromium: rifiuti SELinux
- **Sintomo**: rifiuti SELinux del processo isolato di Chromium.
- **Dove**: QEMU (prova-browser).
- **Causa**: non trovata.
- **Soluzione**: regole `dontaudit` per il processo isolato di Chromium.
- **Stato**: aggirato (dontaudit)
- **Date**: 2026-12-04
- **Riferimenti**: 32fa497
- **Fonti**: git

### SEL-13 · Doppio montaggio della partizione `chuwi-log` con contesti SELinux diversi
- **Sintomo**: un secondo montaggio con un altro contesto SELinux fallirebbe.
- **Dove**: chiavette con `chuwi.diagnosi=1` e scatola nera insieme.
- **Causa**: stessa partizione già montata con un altro contesto.
- **Soluzione**: la partizione la monta la diagnosi e la scatola nera usa lo stesso punto di montaggio; le cartelle `avvio-*` sono della scatola nera, `AAAAMMGG-HHMMSS-<id>` della diagnosi.
- **Stato**: aggirato
- **Regola per altri dispositivi**: due componenti che usano la stessa partizione devono condividere un solo montaggio (stesso contesto).
- **Date**: non riportata
- **Riferimenti**: app/scatola-nera/LEGGIMI.md, sezione "Accensione"
- **Fonti**: leggimi
- **Vedi anche**: SEL-14

### SEL-14 · vold monta da solo la partizione dei rapporti: "Same superblock, different security settings"
- **Sintomo**: una seconda montatura con un altro contesto SELinux fallirebbe con "Same superblock, different security settings"; la chiavetta compare fra i volumi di memoria di Android.
- **Dove**: chiavetta USB (il caso vero); nei dischi non gestiti da vold (per esempio NVMe) non succede.
- **Causa**: su una chiavetta USB vold monta da solo la partizione vfat come volume pubblico (`/mnt/media_rw/<id>`, con `LOST.DIR`).
- **Soluzione**: il raccoglitore scrive su quel montaggio (copia con nome provvisorio, `mv`, `sync`; non smonta); se nessuno l'ha montata la monta lui in `/dev/chuwi-rapporti` con `nosuid,nodev,noexec,sync` e contesto `chuwi_rapporti_file` per il tempo della scrittura. Cerca solo sul disco della ESP (`androidboot.boot_part_uuid`, `PARTNAME=chuwi-rapporti`). Se resta poco spazio toglie i `RAPPORTO-*.zip` più vecchi.
- **Stato**: aggirato (effetto collaterale accettato: la chiavetta compare fra i volumi)
- **Regola per altri dispositivi**: su una chiavetta USB vold monta da solo le partizioni vfat: scrivere sul suo montaggio invece di rimontare con un altro contesto.
- **Date**: non riportata
- **Riferimenti**: app/diagnostica/LEGGIMI.md, sezione "Dove finisce il rapporto"
- **Fonti**: leggimi
- **Vedi anche**: SEL-13

### SEL-15 · `chuwi_sospensione`: lettura di tutto `sysfs` e `lnk_file` (giustificata)
- **Sintomo**: lettura di tutto `sysfs` (`hal/sospensione/sepolicy/chuwi_sospensione.te:13,14`): `class/input/*/capabilities`, `class/bluetooth`, file cpuidle; tre servizi nostri (A1, A3, A4) ripetevano la stessa regola.
- **Dove**: servizio one-shot a `boot_completed`.
- **Causa**: AOSP non ha un'etichetta per tutta la famiglia `input`/`bluetooth`.
- **Soluzione**: giustificata; da valutare un tipo `sysfs_chuwi_letto` in sola lettura.
- **Stato**: limite noto
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md A3
- **Fonti**: analisi

### SEL-16 · Rumore noto in enforcing: mappaggio delle aree di proprietà e cache ART di `com.android.se`
- **Sintomo**: nel registro in enforcing restano rifiuti `denied ... vendor_default_prop` (`mediaswcodec`, `system_server`, `platform_app`), shell di adb su `vendor_chuwi_hwc_prop`; `secure_element` (thread `HeapTaskDaemon`) non può creare la cartella `oat_primary` della cache di compilazione ART in `system_data_file` (`add_name`, `create` su `dir`). Sono tutte letture di aree di proprietà all'avvio.
- **Dove**: tutti i dispositivi (esito del 2026-11-29; ripresentati su `tablet-22` sul Chuwi Hi10 X1).
- **Causa**: mappaggio delle aree delle proprietà fatto da ogni processo all'avvio (identico su AOSP, senza proprietà vere dietro); per `com.android.se` la fonte non dà altra causa che il rifiuto citato.
- **Soluzione**: nessuna regola scritta (né larga né stretta); vanno lasciati. Il processo prosegue senza quelle proprietà; l'app SecureElement parte e funziona senza la cache. Decisione dell'utente del 2026-11-29: `com.android.se` resta nell'immagine, quindi il suo rifiuto fa parte del rumore noto. (Il caso `platform_app` su `bluetooth_lea_prop`, citato in origine come rumore, è stato poi risolto con una regola: vedi la sua scheda.)
- **Stato**: limite noto
- **Regola per altri dispositivi**: non scrivere regole per questi rifiuti; sono rumore di AOSP.
- **Date**: 2026-11-29 (leggimi); 2026-12-06 (storia)
- **Riferimenti**: grafica/LEGGIMI.md, sezioni "SELinux: etichette precise..." e "Esito in enforcing (2026-11-29) e passaggio del predefinito"; storia-piano.md: "Versioni complete ... (punto "Sistema")", "2026-12-06, mattina"; binario R2, `rifiuti-selinux.sh`
- **Fonti**: leggimi, storia

### SEL-17 · `dontaudit kernel device:*` nascondevano possibili rotture
- **Sintomo**: `device/sepolicy/init.te:20-22` nascondevano rifiuti `kernel device:{dir,blk_file,chr_file}`: ipotesi che il kernel (devtmpfs) non possa creare nodi in `/dev` (li crea ueventd); era l'unica regola che nascondeva un possibile guasto.
- **Dove**: policy nostra `init.te`.
- **Causa**: `dontaudit` troppo larghi.
- **Soluzione**: tolti i tre `dontaudit` (entrato con la 6-A); da verificare in enforcing se compaiono rifiuti veri o solo rumore; eventualmente spegnere `CONFIG_DEVTMPFS`.
- **Stato**: risolto (decisione del 2026-12-11: i tre `dontaudit` larghi restano tolti; ne esiste uno stretto, vedi SEL-41; nel giro 6.1 nessun nodo manca)
- **Regola per altri dispositivi**: non usare `dontaudit` larghi: nascondono guasti veri. Eccezioni oggi esplicite e motivate, tutte su `default_prop:file read` perche' la proprieta' non si puo' etichettare (namespace vendor): libcamera, `chuwi_gpu_scelta`, `hal_audio_default` (`ro.audio.usb.period_us`, vedi SEL-10: il `dontaudit` e' largo, copre ogni proprieta' senza etichetta).
- **Date**: 2026-12-07 (rifiuti veri visti sul Max, 2026-12-08: SEL-41)
- **Vedi anche**: SEL-41
- **Riferimenti**: selinux-6.1.md E8-E10, Correzioni applicate; commit della 6-A
- **Fonti**: analisi, git

### SEL-18 · Attributi sysfs della scheda grafica non leggibili dalle app; `chuwi_gpu_scelta` con `relabelfrom` su tutto `sysfs` e `fowner`
- **Sintomo**: libdrm legge per ogni scheda `uevent`, `vendor`, `device`, ... del dispositivo PCI, che nel kernel nascono con tipo `sysfs` generico e le app non possono leggere (neverallow di AOSP). La soluzione iniziale era la regola più larga del progetto (`grafica/sepolicy/chuwi_gpu_scelta.te:12,19`): lettura di tutto `sysfs` e `relabelfrom` su ogni file sysfs, con `fowner`, per un servizio che non sapeva in anticipo dove sia la scheda.
- **Dove**: tutti i dispositivi (enforcing); servizio `chuwi_gpu_scelta`.
- **Causa**: tipo sysfs generico dei file PCI; il servizio rietichettava da sé gli attributi con `lsetxattr`.
- **Soluzione**: dalla 6.1 li etichetta ueventd (restorecon di `/sys` al coldboot e a ogni add/bind/change) con le espressioni regolari di `grafica/sepolicy/file_contexts`; `/sys/class/drm` è `sysfs_gpu` da `genfs_contexts`; la retroilluminazione è `sysfs_backlight`. Tolti `relabelfrom`/`relabelto`/`fowner`, `capabilities FOWNER`, il codice `etichetta_sysfs` e la proprietà `vendor.chuwi.gpu.etichette`. `prova-scelta.sh` → `PROVA SCELTA: SI`, 65 casi (la prova ha fatto correggere due errori delle espressioni: connettori sotto `drm/cardN/`, PCI annidati sotto VMD); `prove/etichette-prova.py` controlla le espressioni. Conseguenza accettata dall'utente (2026-12-07): un'espressione regolare non distingue la scheda grafica dagli altri dispositivi PCI, quindi `uevent`, `vendor`, `device`, `class`, `boot_vga`, `subsystem_*`, `revision` di OGNI dispositivo PCI sono leggibili dai domini grafici (id di produttore e dispositivo, nessun dato dell'utente). Da controllare sul dispositivo: ordine (etichettatura prima della lettura), attributo letto da Mesa fuori da quelli etichettati; schede di piattaforma di altro nome (non solo simple-framebuffer, simpledrm, efi-framebuffer, vkms) non coperte.
- **Stato**: risolto (con una conseguenza accettata; 6-A unita in main, amici-4 in enforcing funziona sui due tablet veri)
- **Regola per altri dispositivi**: etichettare con espressioni regolari in `file_contexts`/`genfs_contexts` applicate da ueventd, non con `relabelfrom` dal servizio.
- **Date**: 2026-12-07 (approvata dall'utente)
- **Riferimenti**: selinux-6.1.md A2, C2, "Passo 3, parte 2"; grafica/LEGGIMI.md, sezione "SELinux: etichette precise invece di regole larghe (verso enforcing)"; PIANO.md: 6-A
- **Fonti**: analisi, leggimi, piano, git

### SEL-19 · HAL sensori: lettura di tutto `sysfs` da un processo permanente
- **Sintomo**: `hal_sensors_default` poteva leggere ogni attributo di sysfs (`hal/sensori/sepolicy/hal_sensors_chuwi.te:5-7`): la regola larga più grave per esposizione (processo permanente, esposto a input dei sensori).
- **Dove**: HAL sensori nostro.
- **Causa**: serviva a `/sys/bus/iio/devices`, antenati per il modalias, `/sys/class/dmi/id/modalias`.
- **Soluzione**: nuovi tipi `sysfs_chuwi_iio`, `sysfs_chuwi_dmi`, `sysfs_chuwi_modalias` con `genfs_contexts`/`file_contexts`; tolta la lettura di tutto sysfs (letture verificate in `Sensori.cpp`). Entrato in main con la 6-A.
- **Stato**: risolto (6-A unita in main il 2026-12-07; l'analisi lo dava "non ancora compilato né provato")
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md A4 e Correzioni applicate
- **Fonti**: analisi, git

### SEL-20 · `chuwi_tastiera_scelta`: lettura di tutto `sysfs`; rifiuti `search` su `dmi/id` (tablet-32)
- **Sintomo**: `r_dir_file(..., sysfs)` (`device/tastiera/sepolicy/chuwi_tastiera_scelta.te:10`) per `/sys/class/dmi/id/chassis_type` e la i8042; nella prova QEMU di tablet-32 rifiuti `search` sulla directory `id` (dmi).
- **Dove**: servizio di scelta tastiera; QEMU (tablet-32) e tablet.
- **Causa**: `/sys/class/dmi/id` porta a `/sys/devices/virtual/dmi/id`, etichettata `sysfs_chuwi_dmi` da `genfs_contexts`: il `r_dir_file` su `sysfs` generico non la copre più. `tastiera_scelta.c` legge `description` di tutte le porte serio, anche non i8042: etichettare solo la i8042 romperebbe i PC con altre porte.
- **Soluzione**: `chuwi_tastiera_scelta` legge `sysfs_chuwi_dmi` con `r_dir_file` sul solo tipo (entrato con la 6-A). L'analisi (prima della 6-A) la dava aperta con la sola proposta del tipo `sysfs_chuwi_dmi`; come sia stata trattata la parte i8042/serio non è chiarito dalle fonti.
- **Stato**: risolto (git, 6-A unita in main; l'analisi, precedente, lo diceva aperto: superata dal fatto recente)
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md A1, Non applicate; commit della 6-A (bb53415 e seguenti)
- **Fonti**: analisi, git

### SEL-21 · `ioctl` concessi senza `allowxperm` (tastiera, DRM, audio)
- **Sintomo**: `ioctl` senza lista di comandi concede tutti gli ioctl del nodo (D1 tastiera `input_device`, D2 `gpu_device` per schermo/sensori/gpu, D3 `audio_device`), compresa la scrittura della mappa tasti e `DRM_IOCTL_MODE_*` di scrittura.
- **Dove**: servizi `chuwi_tastiera_scelta`, `chuwi_schermo_scelta`, `chuwi_gpu_scelta`, `hal_sensors_default`, `chuwi_audio_volumi`.
- **Causa**: regole scritte come permesso semplice.
- **Soluzione**: `allowxperm` con liste corte e note (sensori su `gpu_device`: 0x64a0, 0x64a7, 0x64aa, 0x64b9; schermo: 0x64a0, 0x64a7, 0x64aa; audio: 0x5510-0x5513; tastiera: 0x4504, 0x451b, 0x4520, 0x4525). Restano senza `allowxperm`: `chuwi_gpu_scelta` (carica il driver Vulkan nel proprio processo) e `gpu_device` per i driver. `allowxperm` confronta solo i 16 bit bassi del comando, quindi non distingue il verso. `allowxperm` entrato in main con la 6-A.
- **Stato**: risolto (parziale)
- **Regola per altri dispositivi**: un `ioctl` va concesso con `allowxperm` e lista corta di comandi; `allowxperm` guarda solo i 16 bit bassi, quindi non distingue il verso.
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md D, Correzioni applicate, Non applicate
- **Fonti**: analisi, git

### SEL-22 · La diagnosi 2-C finiva anche nelle build `user`
- **Sintomo**: `live/diagnosi/frammento-prodotto.mk` copiava `chuwi-diagnosi.sh` e `init.diagnosi.rc` in `/vendor` senza condizione sulla variante: componente di debug (raccoglie kmsg e logcat e li invia a un server in rete) presente in una build di produzione, contro il commento del `.rc` e la regola del piano; non sfruttabile oggi (dominio senza transizione).
- **Dove**: `live/diagnosi`.
- **Causa**: `PRODUCT_COPY_FILES` non avvolto in `ifneq ($(TARGET_BUILD_VARIANT),user)`.
- **Soluzione**: avvolto il blocco come negli altri due componenti (passo 3; con la 6-A "diagnosi solo non-user" è in main).
- **Stato**: risolto
- **Regola per altri dispositivi**: i componenti di debug vanno copiati nell'immagine solo se la variante non è `user`.
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md H e Correzioni applicate
- **Fonti**: analisi, git

### SEL-23 · `system_suspend`: rifiuti su `sysfs_batteryinfo` e sulle statistiche di risveglio (`/sys/class/wakeup`)
- **Sintomo**: `Error opening kernel wakelock stats` nel logcat, statistiche di risveglio vuote in `dumpsys suspend_control_internal`; rifiuti `system_suspend read sysfs_batteryinfo file` sul Chuwi (40 nei registri di tablet-22 secondo piano, storia e leggimi; 162 nei registri di tablet-22 della sessione delle 07:06 del 6 dicembre secondo l'analisi); in origine il rifiuto era nascosto da un `dontaudit` e le statistiche restavano coperte. Una prima proposta `r_dir_file(system_suspend, sysfs_batteryinfo)` è stata ritirata perché viola un neverallow di AOSP (`private/domain.te:1638`: la piattaforma non legge `sysfs_batteryinfo`).
- **Dove**: Chuwi Hi10 X1 (tablet-22), policy nostra (`hal/alimentazione`, `hal/sospensione`); binario 3-F in QEMU.
- **Causa**: `system_suspend` apre `/sys/class/wakeup/wakeupN/*` attraverso il collegamento, cioè al percorso vero sotto il dispositivo, che nel kernel è `sysfs` generico; una regola `allow` non compila (neverallow di AOSP sui domini della piattaforma). Se il genitore del dispositivo ha una class del kernel (power_supply, rtc) la cartella `wakeupN` sta direttamente sotto di lui e ricadeva nell'etichetta `sysfs_batteryinfo` di `hal/alimentazione`. I rifiuti registrati venivano da prima della voce `sysfs_wakeup` di `hal/sospensione` (babb614, 07:43), che con 40 caratteri batte già `/sys/devices/.*/power_supply(/.*)?` (34).
- **Soluzione**: `sepolicy/file_contexts` etichetta `/sys/devices/.*/[^/]+/wakeup[0-9]+(/.*)?` come `sysfs_wakeup` (tipo che AOSP già permette a `system_suspend`); ueventd fa restorecon a ogni dispositivo; `dontaudit` tolto; espressione generalizzata il 2026-12-06. Aggiunta anche una voce esplicita `/sys/devices/.*/power_supply/[^/]+/wakeup[0-9]+(/.*)?` → `sysfs_wakeup` (52 caratteri) in `hal/alimentazione/sepolicy/file_contexts`, per non dipendere dal componente sospensione. Tolta la regola `system_suspend` su `sysfs_batteryinfo`; wakeup delle batterie etichettati `sysfs_wakeup` (6-A in main).
- **Stato**: risolto (fonti discordi solo sul numero di rifiuti: 40 contro 162, probabilmente registri/sessioni diversi)
- **Regola per altri dispositivi**: i `wakeupN` sotto dispositivi con class del kernel vanno etichettati `sysfs_wakeup`, non col tipo del genitore; non dipendere dall'etichetta di un altro componente (voce esplicita); i neverallow di AOSP vietano alla piattaforma di leggere `sysfs_batteryinfo`.
- **Date**: 2026-12-06 (rifiuti e prime correzioni); 2026-12-07 (analisi, 6-A)
- **Riferimenti**: hal/sospensione/LEGGIMI.md, "Che cosa mancava" (punto 3) e "SELinux"; selinux-6.1.md Correzioni applicate; commit babb614, 82b43e6, bb53415 e seguenti; `DA-INTEGRARE.md`; storia-piano.md: "Esiti della notte" (3-F), "Sistema"; PIANO.md: Registro dei gate (tablet-22, 23)
- **Fonti**: analisi, git, leggimi, piano, storia

### SEL-24 · `chuwi_sospensione`: rifiuti `search` sulla cartella `i8042` (`sysfs_chuwi_serio_i8042`)
- **Sintomo**: 8 rifiuti `chuwi_sospensione search sysfs_chuwi_serio_i8042 dir` su tablet-22; il rifiuto faceva dare NO ad alcune prove su `tablet-22`.
- **Dove**: Chuwi Hi10 X1 (tablet-22).
- **Causa**: regola mancante per leggere la i8042.
- **Soluzione**: il servizio ha `r_dir_file` su `sysfs_chuwi_serio_i8042` (etichettata da `device/tastiera/sepolicy/genfs_contexts`; tipo spostato in `device/sepolicy/sysfs.te`). Binario R2.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: commit babb614; hal/sospensione/LEGGIMI.md, "SELinux"; storia-piano.md: "2026-12-06, mattina"
- **Fonti**: git, leggimi, piano, storia

### SEL-25 · `system_server` e sysfs `country` (codice paese delle tastiere HID)
- **Sintomo**: rifiuto SELinux di `system_server` su sysfs `country` (9 rifiuti `system_server read sysfs file` su tablet-22), annotato ma "mai indagato".
- **Dove**: Chuwi Hi10 X1 (cap. 3, tablet-22/23).
- **Causa**: riguarda il codice paese delle tastiere HID (InputReader), non il Wi-Fi.
- **Soluzione**: etichetta `sysfs_chuwi_hid_country` e allow `system_server` (InputReader, "country"); nella prima fase era opzionale a bassa priorità.
- **Stato**: risolto
- **Date**: 2026-12-04 (annotato); 2026-12-06 (risolto)
- **Riferimenti**: babb614; storia-piano.md: "Dove siamo (2026-12-03, sera)", "Dopo la settima sessione sul Chuwi (2026-12-04, sera)"
- **Fonti**: storia, git, piano

### SEL-26 · `storaged` legge `sysfs` (stat dei dischi)
- **Sintomo**: 1 rifiuto `storaged read sysfs file` su tablet-22.
- **Dove**: Chuwi Hi10 X1 (tablet-22).
- **Causa**: etichetta non adatta dei nodi sysfs delle statistiche dei dischi.
- **Soluzione**: stat dei dischi come `sysfs_devices_block` + allow `storaged`.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: babb614; storia-piano.md: "Versioni complete ... (punto "Sistema")"
- **Fonti**: git, storia

### SEL-27 · `platform_app` legge `bluetooth_lea_prop` (SystemUI)
- **Sintomo**: rifiuti `avc: denied { read }` a ogni avvio di SystemUI (8 nei registri di tablet-22..24; 2 su tablet-22) sulla proprietà `persist.bluetooth.leaudio_dynamic_switcher.mode`; citato in origine fra il rumore di enforcing.
- **Dove**: qualunque immagine AOSP in enforcing con Bluetooth; `system/sepolicy`, dominio `platform_app`.
- **Causa**: SystemUI (`platform_app`) legge la proprietà (tipo `bluetooth_lea_prop`) ma la policy non lo permette (difetto di AOSP).
- **Soluzione**: `device/sepolicy-system-ext/private/platform_app.te`: `get_prop(platform_app, bluetooth_lea_prop)`.
- **Stato**: risolto (2026-12-06, regola scritta; da riverificare nel giro completo di `rifiuti-selinux.sh`; il 2026-11-29 la fonte leggimi l'aveva ancora fra i rifiuti da lasciare)
- **Regola per altri dispositivi**: le proprietà AOSP lette da domini AOSP e non permesse (difetto di AOSP) si correggono con `get_prop` in `system-ext/private`.
- **Date**: 2026-11-29 (rumore); 2026-12-06 (regola)
- **Riferimenti**: difetti-di-terzi.md voce 10; selinux-6.1.md (tipi AOSP letti da domini AOSP); babb614; grafica/LEGGIMI.md, "Esito in enforcing (2026-11-29)"
- **Fonti**: analisi, git, leggimi, storia

### SEL-28 · Rifiuti residui di tablet-23 in uso: `system_app` binder e `kernel` perf_event
- **Sintomo**: `tablet-23`: 0 rifiuti subito, 84 durante l'uso (`system_app` binder, `kernel` perf_event, più i casi già trattati in altre schede: `system_server` su sysfs, `platform_app` su `bluetooth_finder_prop`).
- **Dove**: Chuwi Hi10 X1 (tablet-23).
- **Causa**: regole mancanti per i nostri componenti (il piano non specifica altro per questi due).
- **Soluzione**: "da trattare in 6.1"; regole strette 6-A unite in main (`4f4b9f8`). Nelle fonti non c'è una regola puntuale per `system_app` binder e `kernel` perf_event.
- **Stato**: risolto (in blocco dal piano; verifica puntuale non riportata, da riverificare nel giro completo di `rifiuti-selinux.sh`)
- **Date**: 2026-12-06
- **Vedi anche**: SEL-40 (`system_app` binder sul Max: rumore AOSP)
- **Riferimenti**: `log/avc-tablet23-uso.txt`, `log/scatola-nera-tablet23/`; PIANO.md: Registro dei gate (tablet-22, 23), Stato (6.1)
- **Fonti**: piano

### SEL-29 · Rifiuto `hal_audio_default` → `hal_audio_default` (binder) con gli effetti AEC/NS
- **Sintomo**: rifiuto SELinux (`hal_audio_default` → `hal_audio_default`, binder) solo sulla via "comunicazione vocale" con gli effetti AEC/NS.
- **Dove**: QEMU, prove M4.
- **Causa**: effetti software AEC/NS agganciati alla registrazione.
- **Soluzione**: sparito rimuovendo gli effetti (`device/audio_effects_config.xml`).
- **Stato**: risolto
- **Date**: 2026-12-05
- **Riferimenti**: storia-piano.md: "Dopo la dodicesima sessione (2026-12-05): microfono, binario M4"
- **Fonti**: storia

### SEL-30 · Il servizio health non legge `/sys/class/power_supply` in enforcing
- **Sintomo**: `avc: denied { read } name="type" ... tcontext=u:object_r:sysfs:s0` e `healthd: No battery devices found`. BAT-08 (stesso problema): healthd non vede nessuna batteria (denied read name=type) sull'HAL di salute con SELinux enforcing.
- **Dove**: Chuwi (registro della quinta sessione: due rifiuti) e QEMU con `test_power`.
- **Causa**: AOSP chiede ai vendor di etichettare `sysfs_batteryinfo` ogni file letto dall'HAL di salute, ma i percorsi cambiano da macchina a macchina.
- **Soluzione**: `sepolicy/file_contexts` con `/sys/devices/.*/power_supply(/.*)?` -> `sysfs_batteryinfo`; ueventd fa restorecon ricorsivo su `/sys` nel coldboot e poi a ogni dispositivo nuovo (`system/core/init/devices.cpp`). Provato in QEMU con `test_power` caricato dopo l'avvio (0 rifiuti); il caso del coldboot (nodi ACPI del tablet) è lo stesso meccanismo ma si vede solo sul tablet. Una prima versione con una regola `allow` su tutto sysfs è stata scartata (troppo larga). Con il servizio acceso, l'uevent lo sveglia prima che ueventd etichetti i nodi e si hanno rifiuti SELinux su `type`, innocui. Storia (da BAT-08): prima una regola per leggere power_supply (sysfs generico), poi sostituita dall'etichetta `sysfs_batteryinfo` ai nodi power_supply in `file_contexts`; LEGGIMI aggiornato; `prova-alimentazione.sh` in QEMU con `test_power`.
- **Stato**: risolto
- **Regola per altri dispositivi**: etichettare con espressione generica `power_supply` in `file_contexts`; i percorsi sysfs variano da macchina a macchina. L'HAL di salute deve poter leggere i nodi etichettati `sysfs_batteryinfo`.
- **Date**: 2026-12-04
- **Vedi anche**: sul Max (2026-12-08) un solo `read type` rifiutato a `hal_health_default` (3 righe, 17:00:46) per `hidpp_battery_0` (batteria di una periferica HID++ comparsa dopo l'avvio): è la corsa descritta sopra fra uevent e restorecon; la batteria `BAT1` si legge e `healthd` riporta il livello.
- **Riferimenti**: hal/alimentazione/LEGGIMI.md, sezione "Che cosa si e' trovato" (Difetto trovato e corretto: SELinux); commit 2c5ab96, 651efb3, 9c96f67, fccb8ad
- **Fonti**: leggimi, git

### SEL-31 · Le app di piattaforma non possono scrivere proprietà vendor: richiesta di raccolta tramite proprietà di sistema
- **Sintomo**: l'app non può avviare il raccoglitore scrivendo una proprietà vendor; init rifiuta ("unexported property trigger") un trigger su una proprietà che `vendor_init` non può leggere.
- **Dove**: app Diagnostica (`platform_app`) e raccoglitore in `/vendor`.
- **Causa**: AOSP vieta (neverallow in `system/sepolicy/private/property.te`) ai domini di piattaforma di scrivere proprietà vendor; il trigger `on property:` sta in un file `.rc` di `/vendor`.
- **Soluzione**: proprietà di sistema `sys.chuwi.diag.raccogli` e `sys.chuwi.diag.chiavetta` di tipo `chuwi_diagnostica_prop` = `system_restricted_prop` (non `internal`), sepolicy in `device/sepolicy-system-ext/private/diagnostica.te` e `property_contexts`; scritte solo da `platform_app_all`; l'app firmata con la chiave di piattaforma (`certificate: "platform"`, `platform_apis: true`).
- **Stato**: risolto
- **Regola per altri dispositivi**: un trigger `on property:` in `/vendor` richiede una proprietà leggibile da `vendor_init`; le proprietà che le app di piattaforma scrivono devono essere di sistema, non vendor.
- **Date**: non riportata
- **Riferimenti**: app/diagnostica/LEGGIMI.md, sezione "Come funziona"
- **Fonti**: leggimi

### SEL-32 · `persist.wm.debug.*` non scrivibile da vendor: forzatura delle finestre in `system_ext`
- **Sintomo**: il parametro `androidboot.chuwi.finestre=sempre` deve diventare `persist.wm.debug.force_desktop_first_on_default_display_for_testing=true`.
- **Dove**: immagine.
- **Causa**: le `persist.wm.debug.*` sono `system_restricted_prop` (`vendor_init` non può scriverle).
- **Soluzione**: `chuwi-finestre.rc` sta in `system_ext` (dominio `init`); applicata in `on load_persist_props_action` (dopo il caricamento di `/data`, prima dello zygote); senza il parametro la proprietà è riportata a `false` a ogni avvio, così una forzatura salvata non resta. Nessuna regola SELinux propria.
- **Stato**: risolto
- **Regola per altri dispositivi**: le proprietà `system_restricted_prop` (come `persist.wm.debug.*`) si scrivono da un `.rc` in `system_ext`, non da `vendor_init`.
- **Date**: non riportata
- **Riferimenti**: device/desktop/LEGGIMI.md, sezione "Cosa c'e'"
- **Fonti**: leggimi

### SEL-33 · Passaggio da permissive a enforcing: prove del capitolo 1 permissive, rifiuti e rumore nei registri
- **Sintomo**: tutte le prove del capitolo 1 giravano con SELinux in modalità permissive (`androidboot.selinux=permissive` in `device/cmdline.txt`); in enforcing rifiuti avc e rumore nei registri; sul banco Intel rifiuti SELinux non fatali sulla grafica da chiudere prima del tablet.
- **Dove**: QEMU e tablet; banco Intel (`tablet-5`).
- **Causa**: scelta provvisoria della modalità permissive; regole larghe o mancanti (la fonte non dà altro).
- **Soluzione**: enforcing predefinito dal 2026-11-29 (permissive solo per la diagnosi), prove ripetute; il servizio etichetta gli attributi sysfs della scheda (`sysfs_gpu`) e della retroilluminazione (`sysfs_backlight`); regole precise al posto di `r_dir_file(sysfs)`; `gpu_sphal_domain` di AOSP al posto delle regole duplicate; rietichettatura mirata del `discard` al posto di `restorecon` su radici fisse; `system_suspend` in `system_ext`; proprietà gpu non leggibile dagli isolati; etichette di userdata/metadata/zram, sysfs dei dischi e dei risvegli; `dontaudit` sul rumore in enforcing; regole SELinux per i driver grafici e per `chuwi_gpu_scelta` (commit 45ee54c, `tablet-5`); banco con `--selinux`.
- **Stato**: risolto
- **Regola per altri dispositivi**: usare enforcing come predefinito dell'immagine, con permissive solo per la diagnosi.
- **Date**: 2026-11-28 / 2026-12-03 (git, piano 2-H); 2026-11-29 (enforcing predefinito)
- **Riferimenti**: ed711ea, 1c43d1f, 767f07f, b179ec1, 064b1a5, 25057b8, 45ee54c; `log/ripetizione-gate-2026-11-29-084003/`; PIANO.md: Registro dei gate (1.5, Enforcing predefinito; 2-H, tablet-5)
- **Fonti**: git, piano

### SEL-34 · Policy della grafica mai compilata (revisione 1-F)
- **Sintomo**: nella prima consegna di 1-F: frammento incompleto, policy mai compilata, nessun ripiego se il driver non serve la scheda.
- **Dove**: server, binario 1-F.
- **Causa**: errore nostro.
- **Soluzione**: seconda consegna: policy compilata con controlli neverallow (`log/1F-sepolicy2.log`).
- **Stato**: risolto
- **Date**: 2026-11-28
- **Riferimenti**: PIANO.md: Registro dei gate (Binario 1-F)
- **Fonti**: piano

### SEL-35 · Policy SELinux di Android costruita per kernel Android sul 7.3; rischio bpf
- **Sintomo**: rischio alto previsto: il 7.3 ha classi/permessi leggermente diversi (può servire permissive per il primo avvio e correzioni di `genfscon`); rischio che il caricamento all'avvio dei programmi di rete nel kernel (bpf) fallisca e fermi l'avvio; SELinux va reso il sistema di sicurezza attivo nel kernel.
- **Dove**: kernel mainline 7.3, AOSP 17.
- **Causa**: la policy Android è costruita per i kernel Android; per bpf causa non osservata (rischio).
- **Soluzione**: previsione: primo avvio permissive; policy capability tutte presenti in 7.3 (`policycap_names.h`); da verificare avviando (fase 1.2).
- **Stato**: risolto per SELinux (enforcing predefinito dal 2026-11-29; l'immagine amici-4 in enforcing funziona sui due tablet veri); le fonti, tutte del 2026-11-27, davano il rischio come aperto e non riportano un esito esplicito per bpf
- **Date**: 2026-11-27
- **Riferimenti**: g-kernel.md (Rischi); `FATTIBILITA.md`, risposta g e "Cosa va costruito"
- **Fonti**: analisi, documenti

### SEL-36 · `init_dev_config` non può impostare la SKU (`ro.boot.product.vendor.sku`): divieto di AOSP
- **Sintomo**: con `set_prop(init_dev_config, exported_default_prop)` la policy non compila (controllo neverallow); senza la regola, in enforcing, "Unable to set property ... SELinux permission check failed".
- **Dove**: QEMU, prova di `init_dev_config` (AOSP 17, enforcing), 2026-12-08.
- **Causa**: in AOSP 17 la SKU è `exported_default_prop`; `system/sepolicy/private/domain.te:851` (e la gemella per `vendor_default_prop`, riga 853) la riservano a `init` e `vendor_init`. Vale per tutte le proprietà `exported_*`. Due osservazioni collegate: `/dev/kmsg` è 0600 root e il binario gira come `system` (si scrive su `/dev/kmsg_debug`, solo build debuggable); gli attributi PCI `vendor`/`device` diventano `sysfs_gpu` dopo il coldboot (letti presto vanno, letti tardi danno errno 13).
- **Soluzione**: il binario scrive una proprietà nostra (`ro.vendor.chuwi.hw.sku` (prototipo: `ro.vendor.chuwi.initdev.sku`), tipo `vendor_chuwi_hw_prop`); un ponte in `vendor_init` (`on property:ro.vendor.chuwi.hw.sku=*` → `setprop ro.boot.product.vendor.sku …`) imposta la SKU. Esito: `hi10max-v2` / `generico` a sistema avviato. Alternativa non adottata: patch a `system/sepolicy` che tolga `init_dev_config` dai due neverallow. `ro.boot.vendor.apex.*` invece è ammessa da AOSP.
- **Stato**: aggirato (resta da verificare che libvintf legga la SKU in tempo per `manifest_<sku>.xml`)
- **Regola per altri dispositivi**: ciò che il riconoscimento precoce deve decidere va scritto in proprietà vendor proprie e tradotto da `vendor_init`; leggere l'identità PCI prima del coldboot o dare le regole per `sysfs_gpu`.
- **Date**: 2026-12-08
- **Riferimenti**: ramo `binario-init-dev-config` (`cd4aee5`); `analisi/prova-init-dev-config.md`; `hal/riconoscimento/`
- **Fonti**: prova

### SEL-37 · Proprietà `vendor_public_prop` illeggibile da `system_server`, `zygote` e `shell`: l'overlay condizionato resta spento
- **Sintomo**: `ro.vendor.chuwi.hw.rotazione.auto=1` (letta da root) ma l'overlay con `requiredSystemPropertyName` non si applica: logcat `Skipping target and overlay pair ... overlay ignored due to required system property`; `getprop` da `shell` vuoto.
- **Dove**: QEMU, prova di `init_dev_config` (R-D3), 2026-12-08.
- **Causa**: `vendor_public_prop(...)` dichiara la proprietà ma non dà il `get_prop` ai domini di sistema: `avc: denied { read } ... vendor_chuwi_hw_prop` per `system_server` (controllo del package manager, `ApkLiteParseUtils`/`FrameworkParsingPackageUtils.checkRequiredSystemProperties`), `zygote` e `shell`. Il controllo vede una proprietà vuota e scarta l'overlay senza errore.
- **Soluzione**: `get_prop(system_server|zygote|shell, vendor_chuwi_hw_prop)` in `hal/riconoscimento/sepolicy/property.te`.
- **Stato**: risolto
- **Regola per altri dispositivi**: una proprietà vendor letta dal framework (condizione di un overlay, regola rc, app) richiede un `get_prop` esplicito per ogni dominio che la legge; con SELinux enforcing la mancanza non dà errori, solo un valore vuoto. Si prova con una scheda in enforcing e `logcat -b all | grep avc`.
- **Date**: 2026-12-08
- **Riferimenti**: ramo `binario-init-dev-config`; `hal/riconoscimento/LEGGIMI.md`
- **Fonti**: prova

### SEL-38 · Hi10 Max (amici-5): `chuwi_gpu_scelta` non legge la cartella `drm` del dispositivo, `drm_hwcomposer` non legge `bl_power`
- **Sintomo**: nel registro in enforcing del Max 600 righe `avc: denied { read } ... name="drm" ... tcontext=sysfs tclass=dir` (comm `chuwi-gpu-scelt`, 404 + 202 nei due registri), 33 `{ read } name="status" ... tcontext=sysfs tclass=file` e 6 `{ read } name="bl_power"` di `hal_graphics_composer_default`. Conseguenze nel logcat: `chuwi-gpu: status di card1-HDMI-A-1 non leggibile (EACCES): considerato non collegato`, `nodi DRM della card1: mancano renderD* dopo 10038 ms (presenti: card1)`, `diagnosi: sysfs della card1 dichiara: (niente)` (il nodo `renderD128` c'era, e `open` riuscita), `drmhwc: Could not read power from /sys/class/backlight/intel_backlight/bl_power`.
- **Dove**: Chuwi Hi10 Max dell'amico (Intel, `card1`, `intel_backlight`), immagine amici-5, avvio 2026-12-08.
- **Causa**: il servizio apre `/sys/class/drm/card1/device/drm` (`grafica/scelta/gpu_scelta.c`, elenco dei nodi render e diagnosi) e il collegamento porta al percorso vero `/sys/devices/pci.../drm`, che nessuna voce etichettava: `genfs_contexts` copre solo `/class/drm`, le voci di `file_contexts` solo file. Ogni controllo costava un tentativo fino alla scadenza di 10 s. La retroilluminazione di i915 (e amdgpu) è figlia del connettore (`.../drm/card1/card1-eDP-1/intel_backlight/bl_power`), senza cartella `backlight` nel percorso: la voce `/sys/devices/.*/backlight/...` non la prendeva. Letto da AOSP (`system/sepolicy`): nessun neverallow su `sysfs_gpu` e `sysfs_backlight` (tipi nostri); `r_dir_file(chuwi_gpu_scelta, sysfs_gpu)` e le regole di `hal_graphics.te` c'erano già.
- **Soluzione**: due voci in `grafica/sepolicy/file_contexts`: `/sys/devices/.*/drm` come `sysfs_gpu` (solo la cartella) e `/sys/devices/.*/drm/card[0-9]+/card[0-9]+-[^/]+/[^/]+/(brightness|actual_brightness|max_brightness|scale|bl_power|type)` come `sysfs_backlight`; nessuna regola `allow` nuova. Espressioni provate con Python e sintassi con `sefcontext_compile` dell'host; l'esistenza dei tipi si verifica alla prossima build. NON risolto in modo certo: `status` di `card1-HDMI-A-1` non letto pur essendo la voce già presente (le altre letture di `status` andarono a buon fine, un solo inode, 57490): ipotesi, ueventd non ha ancora fatto il restorecon dell'evento `add` del connettore quando il servizio parte (il servizio ritenta fino alla scadenza e poi dichiara "non collegato"; la scelta finale è comunque corretta, `card1 ... collegata, boot_vga`).
- **Effetto visibile all'utente**: su entrambi i tablet Intel (Hi10 X1 e Hi10 Max) il cursore della luminosità non regola lo schermo. `drm_hwcomposer` (`SysfsBacklightController.cpp`, `HasBacklight` in `ComposerClient.cpp`) non legge `bl_power` (`avc` scontext=`hal_graphics_composer_default` tcontext=`sysfs`, `drmhwc: Could not read power from /sys/class/backlight/intel_backlight/bl_power`), quindi non dichiara la capability Brightness e Android non mostra/applica la regolazione. Il difetto c'era già in amici-5 e si vede nei registri di entrambi i tablet (`avvio-0001-20261208-211450` del X1, `avvio-0001-20261208-170029` del Max).
- **Prova**: `grafica/prove/prova-scelta.sh`, caso «i915: retroilluminazione sotto il connettore» (struttura vera `.../0000:00:02.0/drm/card1/card1-eDP-1/intel_backlight/*`, anche card0): i sei file sono `sysfs_backlight`, `status`/`enabled`/`modes`/`edid`/`dpms` del connettore, `power`/`uevent` della retroilluminazione e `ddc/uevent` no. La voce resta larga sul nome della cartella (`[^/]+/`), ma la limitano i nomi dei file: sotto un connettore non esistono altri file con quei nomi.
- **Esito amici-7 (Hi10 X1, 2026-12-09)**: luminosità risolta (`drmhwc: Backlight ... intel_backlight`, nessun rifiuto su `bl_power`, cursore verificato dall'utente, valori da 1% a 100% nel registro); nessun rifiuto sulla cartella `drm`. Resta il rifiuto su `status` dei connettori: tutti (HDMI-A-1, DP-1/2/3, DSI-1) restano `sysfs` e il servizio perde ~4,7 s all'avvio in tentativi (c'era già in amici-6), indagine in corso.
- **Causa vera del rifiuto su `status` (R-A7, 2026-12-09)**: non la regex (corretta, `vendor_file_contexts`) ma una corsa con la coda di ueventd: dopo un coldboot di ~12 s (i915 caricato per modalias durante il coldboot) gli eventi `add` dei connettori sono gestiti dopo l'avvio del servizio, che parte in `on init`; il `restorecon` di `.../cardN-<conn>/status` arriva tardi e la lettura dà EACCES.
- **Soluzione status (R-A7)**: lo stato dei connettori si legge con le ioctl DRM (`GETRESOURCES` + `GETCONNECTOR`) su `/dev/dri/cardN`, senza libdrm; `GETCONNECTOR` con `count_modes = 1` così il kernel legge lo stato in cache e non rifà la rilevazione (da master, come siamo in `on init`, con `count_modes == 0` farebbe `fill_modes`, lento sui Type-C); sysfs `status` resta solo ripiego, con tentativi su EACCES/EPERM entro 1 s per scheda (come GRA-29) e avviso nel registro. Nessuna regola SELinux nuova: `rw_file_perms` su `gpu_device` comprende `ioctl` e il dominio non usa `allowxperm`. Nel registro compare «connettori via ioctl: cardN ...».
- **Esito amici-8 (Hi10 X1, 2026-12-09 13:34)**: l'ioctl non è mai usata: quando il servizio legge i connettori `/dev/dri/card1` non esiste ancora (`ioctl DRM non riuscita (No such file or directory), ripiego su sysfs status`): anche i nodi `/dev` li crea ueventd nella stessa coda arretrata. Il servizio finisce quando compaiono i nodi (`nodi DRM della card1 presenti ... dopo 3435 ms`, 34,99 s), quindi i ~4,7 s non erano persi per il rifiuto ma attesa dei nodi: `sys.boot_completed` 56,7 s contro 56,3 s di amici-7, nessun guadagno né peggioramento. Collo di bottiglia vero: la coda di ueventd (coldboot 11 s + moduli per modalias), da affrontare a parte (ueventd parallelo, moduli in blocklist). Da fare: leggere i connettori dopo l'attesa dei nodi, così l'ioctl serve davvero.
- **Stesso valore di sysfs**: anche sysfs `status` legge lo stato in cache (`status_show` usa `READ_ONCE(connector->status)`, kernel `drivers/gpu/drm/drm_sysfs.c:236`, nessuna rilevazione): l'ioctl con `count_modes = 1` dà esattamente lo stesso valore di prima, «unknown» compreso.
- **Stato status**: da verificare in amici-8 (nel logcat: riga «connettori via ioctl», nessun «status di ... non leggibile», servizio senza i ~4,7 s di attesa)
- **Stato**: aggirato (regola scritta nel ramo `binario-6-A-hw`; da verificare in enforcing: `renderD*` trovato subito, nessun rifiuto su `drm`, `bl_power` letto, nella scatola nera di amici-7 la riga `drmhwc: Backlight ... (powered=yes ...)` e il cursore che regola lo schermo; luminosità confermata sull'X1 con amici-7; il rifiuto su `status` ha causa trovata, corsa con ueventd, corretto in amici-8 con l'ioctl DRM)
- **Regola per altri dispositivi**: un collegamento in `/sys/class/...` porta a un percorso sotto il dispositivo: etichettare anche quel percorso (cartelle comprese), non basta `genfscon` sulla classe; i dispositivi figli di un connettore DRM (retroilluminazione) non stanno sotto `backlight/`.
- **Date**: 2026-12-08
- **Riferimenti**: SEL-18, GRA-* (scelta della grafica); registro `avvio-0001-20261208-170029` (logcat-001...004, kmsg-001)
- **Fonti**: registro, codice

### SEL-39 · Hi10 Max (amici-5): `netd` non scrive l'MTU delle interfacce (`/sys/devices/.../net/wlan0/mtu`)
- **Sintomo**: 29 righe in enforcing (netd, thread binder, `{ write } name="mtu" ... tcontext=sysfs tclass=file`) e nessuna scrittura riuscita dell'MTU di `wlan0`.
- **Dove**: Chuwi Hi10 Max, Wi-Fi `wlan0`, amici-5.
- **Causa**: `netd` scrive `/sys/class/net/<if>/mtu`. AOSP etichetta `sysfs_net` solo `/class/net` e `/devices/virtual/net` (`private/genfs_contexts`) e dà a `netd` `w_file_perms` su `sysfs_net` (`private/netd.te:96`); per un'interfaccia vera (PCI/USB/SDIO) il percorso vero sta sotto il bus e resta `sysfs` generico. Non è rumore: il vendor deve etichettare il percorso (come AOSP lascia fare alle schede dei produttori). Nessun neverallow tocca l'etichetta (solo `netd sysfs_net:dir` in scrittura, `netd.te:214`).
- **Soluzione**: `/sys/devices/.*/net/[^/]+/mtu` come `sysfs_net` in `device/sepolicy/file_contexts` (applicata da ueventd alla comparsa dell'interfaccia). Nessun `allow`.
- **Stato**: aggirato (regola scritta nel ramo `binario-6-A-hw`; da verificare sul Max con un MTU diverso da quello predefinito: il caso si presenta con DHCP/rete che impone l'MTU)
- **Regola per altri dispositivi**: le interfacce di rete vere hanno il file `mtu` sotto il bus: servono etichette `sysfs_net` per percorso generico, non per modello.
- **Date**: 2026-12-08
- **Riferimenti**: SEL-30 (stesso meccanismo di etichetta generica)
- **Fonti**: registro, sorgenti AOSP

### SEL-40 · Settings (`system_app`) a ogni apertura chiede a tutti i servizi: `call` verso HAL e `find` di servizi esclusi da AOSP
- **Sintomo**: in un secondo (17:02:49) 15 `{ call }` binder di `system_app` verso `hal_audio_default`, `hal_bluetooth_default`, `hal_authsecret_default` e 3 `{ find }` di `tracing.proxy`, `suspend_control`, `suspend_control_internal`. Mai più nei tre registri successivi (circa due ore).
- **Dove**: Chuwi Hi10 Max, processo `com.android.settings` (pid 1753, uid 1000), thread `AsyncTask #4`, subito dopo l'apertura di Settings dalla ricerca.
- **Causa**: difetto/abitudine di AOSP, non nostro: la regola `system_app` ottiene `find` su quasi tutti i `service_manager_type` ("TODO: scope this down? Too broad?", `private/system_app.te:107`) ma esclude di proposito `tracingproxy_service` e i due `system_suspend_control_*`; Settings li enumera comunque e prova a contattare ogni HAL. I rifiuti sono quelli che AOSP stesso si aspetta (i servizi esclusi non vanno aperti); nessuna funzione visibile si rompe nel registro.
- **Soluzione**: nessuna regola (consentire `call` a HAL audio/bluetooth/authsecret da un'app di sistema allargherebbe senza motivo; i `find` esclusi sono voluti da AOSP). Si segnala fra i difetti di terzi se il rumore disturba.
- **Stato**: limite noto
- **Regola per altri dispositivi**: non scrivere regole per i rifiuti di `system_app` verso HAL e servizi di tracciamento/sospensione: sono rumore AOSP. (vedi anche SEL-16, SEL-28)
- **Date**: 2026-12-08
- **Riferimenti**: SEL-28
- **Fonti**: registro, sorgenti AOSP

### SEL-41 · Hi10 Max (amici-5): `kernel` (kdevtmpfs) rifiutato su `device` per nodi `input` e `hidraw`
- **Sintomo**: 16 righe nei registri: `{ write }` su `device:dir` (`/` e `input`) e `{ setattr }` su `device:chr_file` (`event3`, `event5`, `hidraw1`), comm `kdevtmpfs`, all'avvio e a ogni nodo nuovo (tastiera/dispositivi HID collegati).
- **Dove**: Chuwi Hi10 Max, tutte le immagini con `CONFIG_DEVTMPFS=y`.
- **Causa**: il thread del kernel `kdevtmpfs` crea i nodi nella sua istanza di devtmpfs, mentre Android monta un proprio `tmpfs` su `/dev` e i nodi veri li crea `ueventd`: il rifiuto è quello che SEL-17 prevedeva ("da verificare in enforcing"). Non c'è nessun nodo mancante: tastiera, tocco e `hidraw` funzionano (registri del Max). `CONFIG_DEVTMPFS` serve solo alla fase zero della live (`live/stadio-zero/chuwi-live-init.c`, `kernel/prova/init-minimo.c`), quindi non si può spegnere senza rifare la fase zero.
- **Soluzione**: decisione del 2026-12-11: `dontaudit` STRETTO in `device/sepolicy/init.te`, solo i permessi visti nei registri e solo il tipo `device` (`kernel device:dir write`, `blk_file setattr`, `chr_file setattr`), come AOSP per `dm_user_device` (`private/kernel.te:193-194`). Un `dontaudit` largo (altri tipi, `create`, `add_name`...) resta escluso. Nei registri del giro c'e' anche `audit: rate limit exceeded` e `audit_log_lost: N callbacks suppressed`: i conteggi dei rifiuti sono per difetto.
- **Stato**: risolto (dontaudit stretto, verificato in QEMU: 0 righe `kdevtmpfs`)
- **Regola per altri dispositivi**: i rifiuti `kernel device` di kdevtmpfs sono innocui dove `ueventd` crea i nodi; si silenziano con un `dontaudit` limitato a tipo e permessi visti, mai largo.
- **Date**: 2026-12-08
- **Riferimenti**: SEL-17
- **Fonti**: registro, codice

### SEL-42 · Firefox (Gecko) lascia rifiuti `untrusted_app` su DMI, cgroup, `/proc/version` e netlink a ogni avvio
- **Sintomo**: nel giro 6.1 del 2026-12-10/11 (QEMU, Firefox aperto dalle prove): 136 `{ search }` su `sysfs_chuwi_dmi:dir` (`comm=Gecko`, nome `id`; poi `product_name`/`sys_vendor` sui file), 35 `{ search }` `untrusted_app cgroup:dir`, 23 `{ read }` `untrusted_app proc_version:file` (thread `SentryDeviceInf`), 24 `{ bind }` `untrusted_app netlink_route_socket` (thread `Netlink Monitor`).
- **Dove**: app `org.mozilla.firefox`, dominio `untrusted_app`.
- **Causa**: Firefox per desktop/Android legge a ogni avvio i dati hardware (DMI, versione del kernel, tabella di instradamento, cgroup) che AOSP vieta alle app (`neverallow all_untrusted_apps sysfs:file no_rw_file_perms`, `proc_version`, `netlink_route_socket` bind). Non c'e' una nostra regola mancante: con l'etichetta generica `sysfs` la lettura dei file DMI sarebbe rifiutata allo stesso modo (nel registro compare `sysfs_chuwi_dmi` perche' dal 6-A la cartella ha il nostro tipo per l'HAL dei sensori).
- **Soluzione**: nessuna regola (aprire DMI, `/proc/version` o netlink a tutte le app e' proprio quello che l'isolamento delle app vieta). Annotato in `analisi/difetti-di-terzi.md` (voce 12).
- **Stato**: limite noto (rumore di un'app di terzi, nessuna funzione persa)
- **Regola per altri dispositivi**: i rifiuti `untrusted_app` di Firefox/Gecko vanno annotati, non coperti da regole; il gate 6.1 li conta come "di terzi".
- **Date**: 2026-12-11
- **Riferimenti**: selinux-6.1.md "Giro 6.1 del 2026-12-10/11", SEL-40
- **Fonti**: registro, sorgenti AOSP

### SEL-43 · `shell` non legge `vendor.hwc.*` e `qemu.sf.lcd_density`: 1576 rifiuti per ogni `uiautomator` e `getprop` delle prove
- **Sintomo**: 1576 `{ read }` `shell qemu_sf_lcd_density_prop:file` (`comm=uiautomator`) e 8 `shell vendor_chuwi_hwc_prop:file` (`comm=getprop`) nel primo giro 6.1.
- **Dove**: dominio `shell` (adb, prove), build debuggable.
- **Causa**: la nostra scelta dello schermo imposta `qemu.sf.lcd_density` (DisplayMetrics la legge prima di `ro.sf.lcd_density`) e `uiautomator` (parte da zero, non eredita la densita' da zygote) la rilegge; `vendor.hwc.drm.device` e' di tipo `vendor_chuwi_hwc_prop`, interno al vendor.
- **Soluzione**: `get_prop(shell, qemu_sf_lcd_density_prop)` in `device/sepolicy/shell.te` e `get_prop(shell, vendor_chuwi_hwc_prop)` in `grafica/sepolicy/shell.te`, entrambe dentro `userdebug_or_eng`; `vendor_chuwi_hwc_prop` passa da `vendor_internal_prop` a `vendor_public_prop` (AOSP vieta alla shell di leggere le proprieta' internal: neverallow di `property.te:172`, la compilazione falliva). Verificato: 0 rifiuti nel secondo giro.
- **Stato**: risolto
- **Regola per altri dispositivi**: una proprieta' che le prove da adb devono leggere e' `vendor_public_prop` e si concede alla shell solo in `userdebug_or_eng`.
- **Date**: 2026-12-11
- **Riferimenti**: SEL-37, selinux-6.1.md
- **Fonti**: registro, compilazione

### SEL-44 · La riserva della diagnosi 2-C (`chuwi_diag_file`) montata dal dominio `su` lascia tre rifiuti a ogni avvio
- **Sintomo**: `{ mount relabelfrom relabelto }` `su chuwi_diag_file:filesystem` (`comm=mount`), permissive=1, a ogni avvio con la riserva.
- **Dove**: `live/diagnosi/sepolicy/chuwi_diag.te` (scatola nera e diagnostica avevano gia' la regola).
- **Causa**: il servizio monta con `context=chuwi_diag_file` e nel dominio `su` mancava il permesso; il rifiuto e' in permissive e non blocca nulla, ma sporca il registro del gate.
- **Soluzione**: `allow su chuwi_diag_file:filesystem { mount unmount remount relabelfrom relabelto getattr }` dentro `userdebug_or_eng`, come per `chuwi_nera_file` e `chuwi_rapporti_file`. Verificato con `prova-diagnosi.sh --ricomponi`: `DIAGNOSI: SI` e nessun rifiuto. Nota: i prodotti di prova della diagnosi (`lavoro/2-C/prodotti-prova`) sono una copia che non si aggiorna da sola: dopo ogni modifica alla policy serve `--ricomponi`, altrimenti la prova gira sulla policy vecchia (e il collaudo generale la usa cosi').
- **Stato**: risolto
- **Regola per altri dispositivi**: ogni dominio nostro che monta con `context=` ha bisogno delle regole `filesystem` sul proprio tipo.
- **Date**: 2026-12-11
- **Riferimenti**: SEL-11, SEL-22, STR-61
- **Fonti**: registro, prova

### SEL-45 · `ueventd` trova la radice di `/metadata` senza etichetta (`unlabeled`) a ogni avvio
- **Sintomo**: `{ search } ueventd unlabeled:dir` su `name="/"` del dispositivo di `metadata` (`loop0` nella live in RAM, `sda4`/`nvme0n1p4` nelle immagini disco), 4-17 righe per avvio a circa 0,6-8 s.
- **Dove**: partizione `metadata` (ext4 formattata da noi) montata prima del caricamento della policy.
- **Causa**: un ext4 appena formattato non ha l'attributo `security.selinux` sulla radice: finche' `init` non la rietichetta (`restorecon`), il kernel la vede `unlabeled`, e `ueventd` (che parte prima) vi cerca.
- **Soluzione**: l'attributo `u:object_r:metadata_file:s0` viene scritto (a) dallo stadio zero della live subito dopo il mount di `/metadata` (`setxattr`, vale anche per chiavette gia' formattate; `live/stadio-zero/chuwi-live-init.c`) e (b) alla creazione dell'immagine disco con `debugfs ea_set` (`avvio/crea-immagine.sh`). Verificato: nessuna riga nelle prove live del secondo giro; le immagini fatte dallo script vecchio di `main` (`check-capitolo-1.sh` crea la propria da `/media/CHUWI-ANDROID/progetto`) la mostrano ancora finche' il ramo non e' unito.
- **Stato**: risolto (da riverificare dopo l'unione in `main` con `check-capitolo-1.sh`)
- **Regola per altri dispositivi**: una partizione di sistema formattata dal costruttore dell'immagine va etichettata alla creazione, non lasciata a `restorecon` del primo avvio.
- **Date**: 2026-12-11
- **Riferimenti**: SEL-33
- **Fonti**: registro, prova

### SEL-46 · `system_server` non legge i contatori KSM (`/sys/kernel/mm/ksm/pages_*`)
- **Sintomo**: `{ read } system_server sysfs:file` con `name=pages_shared|pages_sharing|pages_unshared|pages_volatile` (thread binder) a ogni `dumpsys meminfo`: circa 100 righe nel giro.
- **Dove**: `ActivityManagerService.getKsmInfo`, kernel nostro con `CONFIG_KSM=y`.
- **Causa**: AOSP non etichetta `/sys/kernel/mm/ksm`; restano `sysfs` generico, e leggerli e' un rifiuto. E' una conseguenza della nostra configurazione del kernel.
- **Soluzione**: tipo `sysfs_chuwi_ksm` (`device/sepolicy/sysfs.te`), `genfscon sysfs /kernel/mm/ksm` (`genfs_contexts`), `r_dir_file(system_server, sysfs_chuwi_ksm)`. Verificato: `dumpsys meminfo` in QEMU, 0 rifiuti `pages_*`.
- **Stato**: risolto
- **Regola per altri dispositivi**: ogni opzione del kernel che crea file in sysfs letti da `system_server` ha bisogno di un'etichetta.
- **Date**: 2026-12-11
- **Riferimenti**: SEL-30, SEL-39
- **Fonti**: registro, sorgenti AOSP

### SEL-47 · `InputReader` legge `country` di una tastiera USB appena collegata prima che `ueventd` l'etichetti
- **Sintomo**: `{ read } system_server sysfs:file` `name="country"` (`comm=InputReader`): 2-12 righe nelle prove con tastiere USB a caldo (107 nella prova delle finestre, che le collega e scollega in continuazione).
- **Dove**: collegamento a caldo di una tastiera HID.
- **Causa**: gara. L'etichetta `sysfs_chuwi_hid_country` (SEL-25, `device/sepolicy/file_contexts`) funziona (verificato in QEMU: dopo il collegamento `ls -Z` da `sysfs_chuwi_hid_country`), ma `ueventd` rietichetta il dispositivo HID all'evento `add` e a volte lo elabora dopo che `InputReader` ha gia' aperto la tastiera (nel registro: la lettura 17 ms prima dei messaggi di `ueventd` per quel dispositivo). `InputReader` torna al layout predefinito.
- **Soluzione**: nessuna (un permesso su `sysfs` generico per `system_server` sarebbe la regola larga che il gate vieta). Annotato in `analisi/difetti-di-terzi.md` (voce 13).
- **Stato**: limite noto
- **Regola per altri dispositivi**: le etichette di `file_contexts` applicate da `ueventd` valgono dopo l'evento `add`: i dispositivi a caldo possono avere una finestra senza etichetta.
- **Date**: 2026-12-11
- **Riferimenti**: SEL-25
- **Fonti**: registro, prova

## Sicurezza e aggiornamenti

### SIC-01 · Aggiornamenti del sistema: chiavi di firma di prova di AOSP
- **Sintomo**: non è definito come si aggiorna il sistema; per distribuire aggiornamenti servono chiavi di firma proprie al posto delle chiavi di prova di AOSP.
- **Dove**: immagine nostra
- **Causa**: oggi si usano le chiavi di prova di AOSP (decisione del 2026-11-27 da rivedere).
- **Soluzione**: nessuna; da decidere con l'utente nel capitolo 6 / versione installabile. Idee: APK aggiornato sopra per le app, Chromium/WebView nell'aggiornamento di sistema o APK con stessa firma, live = riscrivere la chiavetta, installabile = A/B con `update_engine`.
- **Stato**: aperto
- **Date**: 2026-12-06
- **Riferimenti**: storia-piano.md "Versioni complete delle voci accorciate in PIANO.md" (questione aperta del 2026-12-06)
- **Fonti**: storia

### SIC-02 · Chiavi custodite solo in software (keymint/gatekeeper non sicuri) e solo DRM clearkey, niente Widevine
- **Sintomo**: le chiavi non sono in un ambiente protetto (nessun TEE; le versioni software di AOSP le custodiscono solo in software); nessun Widevine (proprietario).
- **Dove**: AOSP 17, tutti i dispositivi; HAL `keymint-service.nonsecure`, `gatekeeper-service.nonsecure`, drm clearkey
- **Causa**: scelta di usare i componenti software di AOSP; l'implementazione di riferimento è software.
- **Soluzione**: nessuna; accettato dall'utente il 2026-11-27 (non è un componente proprietario). Non si rispetta la matrice completa (CTS/VTS fuori obiettivo).
- **Stato**: limite noto
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md sezione 7, Rischi; `FATTIBILITA.md` risposta b; `ANALISI-TABLET.md` riga TPM
- **Fonti**: analisi, documenti
- **Vedi anche**: APP-07

### SIC-03 · Accesso remoto adb in rete attivo in partenza
- **Sintomo**: adb sulla porta 5555 attivo fin dall'avvio: chiunque sulla stessa rete può entrare nel tablet.
- **Dove**: build di sviluppo, tutti i dispositivi.
- **Causa**: scelta per il banco di prova.
- **Soluzione**: accettabile per il banco di prova; da rivedere prima di distribuire.
- **Stato**: limite noto
- **Date**: 2026-11-25
- **Riferimenti**: `FATTIBILITA.md`, "Limiti noti"; `USO.md` sezioni 6 e 7
- **Fonti**: documenti

## Compatibilità con altri dispositivi

### COM-01 · Riconoscimento hardware all'avvio per una sola immagine su tutti i computer x86_64 (casi reali: Wi-Fi, rotazione, fulmine, tastiera fantasma)
- **Sintomo**: casi reali raccolti su Hi10 Max e Hi10 X1: Wi-Fi, rotazione, fulmine della batteria, rotazione di serie, scatola nera, tastiera fantasma.
- **Dove**: Chuwi Hi10 Max e Hi10 X1
- **Causa**: non trovata nel messaggio di commit.
- **Soluzione**: documenti d'analisi sul riconoscimento hardware all'avvio e su una sola immagine per tutti i computer x86_64 (caso Hi10 Max), con revisione di Fable (`init_dev_config`, `allowAllRotations true`, segno di z, rotazione Hi10 Max).
- **Stato**: aperto (analisi)
- **Regola per altri dispositivi**: servirebbe un riconoscimento dell'hardware all'avvio per usare una sola immagine su tutti i computer x86_64.
- **Date**: 2026-12-07
- **Riferimenti**: d587fe9, 685d87d, 7ea0f9f
- **Fonti**: git

### COM-02 · Hardware non provato e parti legate al modello
- **Sintomo**: funziona "di sicuro" solo ciò che è provato (Chuwi Hi10 X1, grafica Intel; AMD solo in VM). Sospensione, sensori particolari, fotocamere integrate e audio con DSP variano da un dispositivo all'altro.
- **Dove**: dispositivi diversi dal Chuwi Hi10 X1.
- **Causa**: nessuna prova su altri dispositivi.
- **Soluzione**: prove su altri dispositivi quando capitano; le parti dipendenti dal modello sono garantite solo sul Chuwi.
- **Stato**: limite noto
- **Regola per altri dispositivi**: sugli altri dispositivi si arriva fin dove arrivano i componenti generici.
- **Date**: 2026-11-25
- **Riferimenti**: `FATTIBILITA.md`, "Limiti noti"; `USO.md` sezioni 2 e 7
- **Fonti**: documenti

## Compilazione

### CMP-01 · Ricostruzione da zero mai provata con una compilazione vera; tempo non misurato
- **Sintomo**: tempo stimato 6-8 ore (AOSP ~3 h, Chromium ~2 h, kernel e Mesa meno, più ~2 h di prove) ma non misurato; la ricostruzione di Mesa da zero è "mai provata con una compilazione vera".
- **Dove**: server.
- **Causa**: ancora non eseguita.
- **Soluzione**: nessuna; da sostituire con la misura vera dopo la prima `--esegui`.
- **Stato**: aperto
- **Date**: 2026-12-06 (circa)
- **Riferimenti**: `SERVER.md`, "Ricostruzione da zero" (Tempo, Stato accumulato)
- **Fonti**: documenti

### CMP-02 · Rischio di errori alla prima compilazione dei moduli camera (HAL, provider, libcamera)
- **Sintomo**: i moduli non erano ancora stati compilati su AOSP: da aspettarsi giri di correzioni a `modello-hal.bp`, `modello.bp`, `config/libcamera_config.h` (flag, librerie mancanti con `--no-undefined`, macro di bionic) e alla sepolicy; non verificati i sorgenti del provider (servono gli header AIDL generati) e il collegamento.
- **Dove**: server (AOSP android17-release).
- **Causa**: non compilato al momento della stesura; verificato solo senza compilare (`controlla-android-bp.py`, g++ `-fsyntax-only`, metodi AIDL V1).
- **Soluzione**: compilare prima i soli moduli dalla coda (`script/coda-build.sh fotocamera-moduli ...`, `libcamera-moduli ...`) per vedere gli errori presto. Nota: la stessa fonte riporta poi patch 0008-0011 provate sul tablet.
- **Stato**: aperto (stato non aggiornato nella fonte)
- **Date**: non indicata
- **Riferimenti**: hal/fotocamera/LEGGIMI.md e hal/libcamera/LEGGIMI.md, sezioni "Limiti e rischi"
- **Fonti**: leggimi

### CMP-03 · AOSP: sorgenti pubblicati solo due volte l'anno, `aosp-main` in sola lettura, ramo `android-latest-release` mobile
- **Sintomo**: dal 27/3/2025 lo sviluppo di Android avviene in rami interni e `aosp-main` è in sola lettura; dal 2026 i sorgenti vanno su AOSP solo nel Q2 e nel Q4. Effetti già reali: la QPR1 non è in AOSP e gli aggiornamenti intermedi arrivano in ritardo; per Android 17 QPR2 (26Q4) nessun ramo né tag al 27 nov 2026. `android-latest-release` è un ramo mobile: due scarichi a giorni di distanza possono dare sorgenti diversi e si sposterà alla QPR2 quando verrà pubblicata (probabile dicembre 2026, dedotto). Ultimo rilascio: `android-17.0.0_r1` (giugno 2026).
- **Dove**: sorgenti AOSP / `repo` (`android17-release`, tag `android-17.0.0_r1`, patch 2026-06-05)
- **Causa**: scelta di Google (annunci del 26 marzo 2025 e del 6 gennaio 2026); il manifest di `android-latest-release` segue sempre l'ultima release. Nessun annuncio di chiusura dei sorgenti: la voce "closed-source da gennaio 2027" è senza fonte attendibile; il rischio reale è la rarità delle pubblicazioni (rischio di ritiro futuro: dedotto non nullo ma non annunciato).
- **Soluzione**: scaricato il ramo `android17-release` (non `android-latest-release`; oggi i due coincidono) e meglio fissare il tag `android-17.0.0_r1` dopo il sync; annotare hash/tag; fare presto un `repo sync` completo sul server e conservare una copia/mirror con manifest fissato e il kernel scelto (i sorgenti restano in copia sul server); la versione esatta dei componenti si fissa nella fase 6.2 (passo `aosp-fissa`). Se passare a `android17-security-release` o alla QPR2 si decide con l'utente (fase 0.8).
- **Stato**: limite noto (aggirato per quanto riguarda il ramo mobile, fissando `android17-release`)
- **Regola per altri dispositivi**: non seguire `android-latest-release`: fissare il ramo/tag e conservare una copia dei sorgenti.
- **Date**: 2026-11-27
- **Riferimenti**: ricontrolli.md sezioni 1, 2 e Raccomandazione; `FATTIBILITA.md` "Da cosa si dipende comunque" e "Ricontrolli del 2026-11-27"
- **Fonti**: analisi, documenti

### CMP-04 · Componenti di build non fissati (depot_tools, repo, get-pip, LLVM 19)
- **Sintomo**: depot_tools (clone del ramo principale), strumento `repo` (sempre l'ultimo), `get-pip.py` (solo il programma di avvio), pacchetti Debian LLVM 19 per Mesa (`apt-get download` senza versione) non hanno versione fissata. AOSP è fissato solo dal passo `aosp-fissa` (manifest `script/ricostruisci/manifest-aosp.xml`).
- **Dove**: ricostruzione da zero (server).
- **Causa**: nessun pin.
- **Soluzione**: nessuna; i .deb di oggi sono in `lavoro/1-F/dl/debs`; pip, meson, mako, pyyaml, packaging, markupsafe sono fissati. (Anche la fonte storia, 2026-12-06, indica depot_tools, pip/LLVM .deb e pacchetti dell'host come residui non fissati.)
- **Stato**: limite noto (rischio noto)
- **Regola per altri dispositivi**: per ricostruzioni riproducibili le versioni dei componenti di build vanno fissate.
- **Date**: 2026-12-06 (circa)
- **Riferimenti**: `SERVER.md`, "Ricostruzione da zero" (Componenti non fissati); `versioni`
- **Fonti**: documenti, storia
- **Vedi anche**: CMP-05

### CMP-05 · `dopo-riavvio.sh` non fissa le versioni dei pacchetti
- **Sintomo**: installa la versione corrente di Debian trixie; un aggiornamento di Debian può cambiare l'esito. Non ha `--help`.
- **Dove**: server, script `dopo-riavvio.sh`.
- **Causa**: nessun pin delle versioni.
- **Soluzione**: nessuna; le versioni di oggi sono in `script/ricostruisci/pacchetti-host.txt`; `ffmpeg` e `python3-numpy` sono facoltativi (un fallimento è solo segnalato).
- **Stato**: limite noto (rischio noto)
- **Regola per altri dispositivi**: per ricostruzioni riproducibili le versioni dei pacchetti host vanno fissate.
- **Date**: 2026-12-06 (circa)
- **Riferimenti**: `SERVER.md`, "Ricostruzione da zero"
- **Fonti**: documenti
- **Vedi anche**: CMP-04

### CMP-06 · Una ricostruzione "da zero" non azzera lo stato accumulato
- **Sintomo**: restano cache e artefatti: `lavoro/1-F` (cache di Mesa), `libcamera/`, `kernel/src` e `kernel/out`, `kernel/esterni/linux-firmware`, `scaricati/`, `chromium/`, `aosp/vendor/chuwiandroid/*/prebuilt`, `aosp/device/chuwiandroid/x86_64/prebuilt`.
- **Dove**: server, `script/ricostruisci.sh`.
- **Causa**: le cartelle non sono ripulite dai passi (Mesa e libcamera invece lavorano da zero in `lavoro/mesa-da-zero` e `lavoro/libcamera-da-zero`, con `compila-mesa.sh --da-zero`).
- **Soluzione**: tolte a mano per una ricostruzione davvero pulita; il controllo `--a-secco` verifica che il passo Mesa contenga `--da-zero`.
- **Stato**: limite noto
- **Date**: 2026-12-06 (circa)
- **Riferimenti**: `SERVER.md`, "Ricostruzione da zero" (Stato accumulato)
- **Fonti**: documenti

### CMP-07 · `aggiorna.sh`: `KERNEL_RILASCIO` e `check-capitolo-1.sh` fermi a 7.3.0
- **Sintomo**: versioni fisse a 7.3.0
- **Dove**: server
- **Causa**: non trovata (valori rimasti fissi a 7.3.0)
- **Soluzione**: da riguardare a mano al primo aggiornamento del kernel
- **Stato**: limite noto
- **Date**: 2026-12-07
- **Riferimenti**: `script/aggiorna.sh`; PIANO.md: Stato (6.7)
- **Fonti**: piano

### CMP-08 · RAM del tablet (8 GB) insufficiente per compilare AOSP
- **Sintomo**: la RAM da 8 GB è sufficiente per l'uso, non per compilare AOSP.
- **Dove**: Chuwi Hi10 X1.
- **Causa**: limite hardware.
- **Soluzione**: la compilazione si fa sul server, non sul tablet.
- **Stato**: aggirato
- **Date**: 2026-11-25
- **Riferimenti**: `ANALISI-TABLET.md`, riga RAM; `FATTIBILITA.md`, "Scelte già prese"
- **Fonti**: documenti

### CMP-09 · Nessuna descrizione di dispositivo AOSP per un PC fisico (`device/generic`); VINTF e HAL di esempio stub
- **Sintomo**: in AOSP non esiste una descrizione di dispositivo per un PC fisico; goldfish ha cartelle `pc/` e `tablet/` ma solo configurazione dell'emulatore. La matrice 202604 elenca ~87 HAL e goldfish/Cuttlefish non la coprono; gli HAL di esempio power, thermal, memtrack, usb sono stub (temperature su PC solo con HAL nostro).
- **Dove**: sorgenti AOSP (`device/generic/goldfish`, Cuttlefish)
- **Causa**: AOSP ha solo dispositivi virtuali di riferimento; Cuttlefish è A/B, goldfish è a livello 8.
- **Soluzione**: la nostra descrizione si scrive partendo da quelle delle macchine virtuali di riferimento (device tree generico); partire dall'elenco di Cuttlefish; elenco minimo definitivo di HAL: health; keymint+secureclock+sharedsecret; gatekeeper; authgraph+secretkeeper; audio core+effect; bluetooth (+audio); supplicant+hostapd; sensors e light nostri; power; thermal; usb; memtrack; drm clearkey; boot solo se A/B. Un HAL mancante non rompe la build (`HalManifest.cpp:474-521`).
- **Stato**: aggirato
- **Date**: 2026-11-27
- **Riferimenti**: b-hal.md sezione 7 e Verifica 5, 6; `FATTIBILITA.md` risposta b
- **Fonti**: analisi, documenti

### CMP-10 · Il provider di Raspberry Vanilla compila solo la pipeline Raspberry Pi
- **Sintomo**: `Android.bp` generato da ninja-to-soong ("DO NOT MODIFY MANUALLY") contiene solo pipeline `rpi` (vc4, pisp); ninja-to-soong dà `libcamera-rpi` come unico bersaglio; ogni aggiornamento di libcamera va rigenerato. Non è determinabile se il provider compili su questo AOSP (nomi `camera.device-libcamera-impl` e `camera.libcamera` non definiti in quel file).
- **Dove**: sorgenti Raspberry Vanilla (`android_external_libcamera`, ramo `android-17.0`)
- **Causa**: il progetto è legato a ninja-to-soong, APEX e alla sola pipeline rpi; progetto piccolo.
- **Soluzione**: rigenerare Android.bp con ninja-to-soong per `-Dpipelines=simple,vimc`, IPA `simple`, EGL attivo, `uvcvideo` escluso; usare l'Android.bp del fork in `external/libcamera` come modello Soong (vedi anche `hal/libcamera/prepara-libcamera.sh`, citato in altre fonti).
- **Stato**: aggirato (da provare)
- **Date**: 2026-11-27
- **Riferimenti**: c-fotocamere.md sezione 1, Rischi 4, Verifica 11
- **Fonti**: analisi

### CMP-11 · `ro.build.date` non si aggiorna con una build incrementale
- **Sintomo**: la data di build mostrata dal tablet è rimasta quella delle 07:59 anche con la build delle 21:49.
- **Dove**: Chuwi Hi10 X1, build incrementale.
- **Causa**: una build incrementale non rigenera `ro.build.date`.
- **Soluzione**: per riconoscere `tablet-21` guardare il mixer a 1024 frame.
- **Stato**: aggirato
- **Regola per altri dispositivi**: non fidarsi di `ro.build.date` per distinguere le immagini; usare un marcatore funzionale o l'sha256 di `live.img`.
- **Date**: 2026-12-05
- **Riferimenti**: `RELAZIONE-2026-12-05.md`, "Avvertenze per chi riprende"
- **Fonti**: documenti

### CMP-12 · Le patch ad AOSP non devono restare nell'albero condiviso
- **Sintomo**: vincolo di processo: le patch grafica si applicano solo subito prima di una compilazione che le usa.
- **Dove**: server, albero AOSP condiviso.
- **Causa**: l'albero è condiviso; le patch non devono restarci.
- **Soluzione**: `patch-aosp/applica-patch.sh --componente grafica` prima e `--togli` subito dopo; gli `Android.bp` di `scelta/` e `prebuilt/` restano nell'albero e devono essere sempre analizzabili. Lo script è idempotente (`--stato`, `--verifica`, `--elenco`).
- **Stato**: aggirato
- **Date**: non indicata
- **Riferimenti**: grafica/LEGGIMI.md, sezione "Come si rifa tutto sul server"
- **Fonti**: leggimi

### CMP-13 · libyaml di AOSP con visibilità ristretta a `external/libcamera`
- **Sintomo**: libyaml non è usabile per la nostra libcamera.
- **Dove**: server, AOSP.
- **Causa**: la copia di AOSP ha visibilità ristretta a `external/libcamera`.
- **Soluzione**: ricompilata da una copia degli stessi file.
- **Stato**: aggirato
- **Date**: non indicata
- **Riferimenti**: hal/libcamera/LEGGIMI.md, sezione "Scelta: Soong con codice pre-generato..."
- **Fonti**: leggimi

### CMP-14 · `compila.sh` non si può usare dentro `coda-build.sh` (si bloccherebbe)
- **Sintomo**: lanciando `compila.sh` dentro `coda-build.sh` la build si bloccherebbe.
- **Dove**: server, coda delle build.
- **Causa**: `compila.sh` passa a sua volta dalla coda.
- **Soluzione**: dentro la coda usare `script/coda-build.sh 4-C -- bash <worktree>/script/prove/giro-app/costruisci.sh`.
- **Stato**: aggirato
- **Date**: non indicata
- **Riferimenti**: device/app-base/LEGGIMI.md, sezione "Provare una modifica di questo binario"
- **Fonti**: leggimi

### CMP-15 · Sorgenti vendor sincronizzati da un ramo e non da main
- **Sintomo**: i sorgenti in `aosp/vendor/chuwiandroid` vengono dal ramo dell'ultima build.
- **Dove**: server
- **Causa**: sincronizzazione dall'ultimo ramo.
- **Soluzione**: risincronizzare dal ramo giusto prima di ogni build.
- **Stato**: aggirato
- **Date**: 2026-12-07
- **Riferimenti**: PIANO.md: Punto di ripresa
- **Fonti**: piano

### CMP-16 · APK già firmato incluso con `android_app_import` (`presigned`/`preprocessed`); VLC con JNI compresse
- **Sintomo**: il percorso `presigned: true` senza `preprocessed` decomprime le librerie JNI (`app_import.go:445`) e rifà lo `zipalign` (:538-540): su un APK già firmato v2/v3 può invalidare la firma (il pacchetto perde la firma durante la compilazione). Caso VLC: l'APK ufficiale x86_64 era rifiutato dalla build (controllo di firma e JNI) e non si può includere così com'è.
- **Dove**: AOSP `build/soong/java/app_import.go`; importazione di Brave/Cromite e VLC; server (build dell'immagine; VLC in ogni variante dal 2026-12-09)
- **Causa**: comportamento del modulo Soong; le JNI di VideoLAN sono compresse, `presigned` e `preprocessed` non passano il controllo della build; `android_app_import` richiede `preprocessed` per APK con targetSdk >= 30 già firmati.
- **Soluzione**: per APK di terzi già firmati usare `preprocessed: true` (copia l'APK com'è; JNI e dex devono già essere non compressi: controllo `check_prebuilt_presigned_apk.py:35,41`; altrimenti `skip_preprocessed_apk_checks` a nostro rischio). Per VLC (JNI compresse): prima `preprocessed` obbligatorio (0b522ac), poi VLC firmato di nuovo dalla build con la chiave di sviluppo (`default_dev_cert`, 59e8185) con `android_app_import` in `/product`, senza precompilazione dex. Correzione del rapporto: dove si scriveva `presigned: true` leggere `preprocessed: true`.
- **Aggiornamento 2026-12-09 (R-A9)**: VLC è ora in `PRODUCT_PACKAGES`, quindi in ogni variante (non solo userdebug/eng), firmato di nuovo con la chiave di prova di AOSP (`default_dev_cert`) come tutto il resto dell'immagine (decisione dell'utente sulle chiavi di prova del 2026-11-27); resta solo nelle build di sviluppo lo spezzone di prova (non nell'immagine amici).
- **Aggiornamento 2026-12-10 (R-A10 punto 3)**: la frase "senza precompilazione dex" non vale più. Il blocco `dex_preopt { enabled: false }` è stato tolto da VLC, Firefox e ChuwiWebView: ora la precompilazione è accesa (filtro effettivo verify, letto con oatdump), con `optional_uses_libs` per il controllo delle librerie. La firma regge: Firefox resta `preprocessed` (copiato com'è, sha256 uguale a quello di Mozilla), VLC è rifirmato dopo il dexpreopt. Vedi AVV-18.
- **Stato**: risolto
- **Regola per altri dispositivi**: per importare APK firmati di terzi usare `preprocessed: true`; un APK con JNI compresse va rifirmato con la chiave di sviluppo.
- **Date**: 2026-11-27 (analisi); 2026-12-04 (VLC); 2026-12-10 (dexpreopt, AVV-18)
- **Riferimenti**: 0b522ac, 59e8185; AVV-18; d-chromium.md Verifica 9; `FATTIBILITA.md` risposta d (fase 4.1); app/vlc/LEGGIMI.md "Che cosa c'è", "Come entra nella build"
- **Fonti**: analisi, documenti, git, leggimi

### CMP-17 · Kernel: sorgenti da un clone non versionato di un altro progetto (`CHUWI-KERNEL`) e `kernel/src` vecchio
- **Sintomo**: `kernel/compila-kernel.sh` copiava i sorgenti da `/media/CHUWI-KERNEL/linux-7.3` (clone di un altro progetto), che aveva 2 file modificati non versionati (`intel_display_utils.h`, `intel_tc.c`, 6 righe di log ridotto di i915) finiti nel nostro kernel. Un `kernel/src` creato prima della modifica contiene già quelle righe e la nuova patch non si applica.
- **Dove**: server, sorgenti kernel nel progetto (scoperta del binario 6-B, 2026-12-06)
- **Causa**: dipendenza da una copia con modifiche non versionate di un altro progetto.
- **Soluzione**: decisione dell'utente (2026-12-06): le 6 righe restano e vanno in `kernel/patch/diagnostica/0001-...patch`; binario R1: `kernel/compila-kernel.sh` chiama `kernel/scarica-sorgenti.sh` se `kernel/src` manca (clone `--depth 1` del tag `v7.3` da git.kernel.org, controllo del commit, copia senza `.git`, `make mrproper`). Un `kernel/src` vecchio va tolto a mano prima della prossima compilazione.
- **Stato**: risolto (con avvertenza manuale; prove finali non riportate)
- **Regola per altri dispositivi**: i sorgenti del kernel devono venire da un tag fissato; ogni modifica va in `kernel/patch/`.
- **Date**: 2026-12-06
- **Riferimenti**: `kernel/compila-kernel.sh`, `kernel/scarica-sorgenti.sh`, `kernel/patch/`, `versioni`; `SERVER.md` "Ricostruzione da zero" (Kernel); storia-piano.md "Esiti della notte" (6-B), "Decisioni dell'utente del 2026-12-06 ..." (R1)
- **Fonti**: documenti, storia

### CMP-18 · Ricostruzione da zero con 11 passi a memoria, cache e sorgenti non fissati
- **Sintomo**: `ricostruisci.sh --a-secco` dava NO: 11 passi a memoria; `compila-mesa.sh` dipendeva dalla cache in `lavoro/1-F`; non fissati: depot_tools, pip/LLVM .deb, pacchetti dell'host.
- **Dove**: server, `script/ricostruisci.sh`
- **Causa**: passi non scritti negli script / aggiustamenti fatti a mano (obiettivo del gate 6.2).
- **Soluzione**: R1: da 11 a 1 passo, sorgenti kernel da kernel.org; R3, R4: Mesa e libcamera sanno ripartire da zero (`--da-zero`); manifest AOSP fissato; file `versioni`; `RICOSTRUISCI A SECCO: SI`.
- **Stato**: risolto (depot_tools, pip/LLVM .deb e pacchetti dell'host restano non fissati; ricostruzione vera del 2026-12-12 in `out-zero` riuscita fino al passo 19 di 22 (immagine e immagine live comprese), poi rinviata per decisione dell'utente al prossimo grosso aggiornamento di Android 17 o ad Android 18: si riprende con `ricostruisci.sh --esegui --nome ricostruzione-v1 --da prova-esc-apk`) Aggiunta del 2026-12-12 (prima della ricostruzione per la versione 1.0): il controllo a secco ha trovato 4 pacchetti installati a mano il 2026-12-08 (python3-venv, python3-dev, libdbus-glib-1-2, jq, uso non documentato); messi fra i facoltativi di `dopo-riavvio.sh`, a secco: SI. Alla ricostruzione per la 1.0 (2026-12-12) il passo mesa e' fallito nella fase sysroot: in un `out-zero` vuoto `m ndk` non costruisce gli oggetti `crtbegin_so`, `crtend_so`, `crtbegin_dynamic`, `crtend_android` della variante vendor che `compila-mesa.sh` copia; il passo ndk di `ricostruisci.sh` ora li chiede a ninja per percorso. Subito dopo, la fase verifica di `compila-mesa.sh` cercava le librerie in `out-zero/target/product/*`, che in una ricostruzione da zero non esiste ancora (Mesa si compila prima dell'immagine): senza immagine si ammettono gli stub NDK piu' libcutils e libhardware, e il controllo contro l'immagine lo rifa' Soong alla build (check_elf_files). Aggiunta del 2026-12-12 (prove del capitolo 1 nella ricostruzione, 2 NO non dell'immagine): ESC: l'app di prova ProvaEsc si compila a parte e in `out-zero` non c'era: nuovo passo `prova-esc-apk` (`m ProvaEsc` dalla coda, poi tolta la copia in `system/app`) prima di `prove-capitolo-1`; MODULI: `moduli-automatici.sh` contava come caricamento a mano una riga di commento di `init.moduli.rc` (che spiega il modprobe dell'ISH, R-A9 P4): ora le righe di commento non contano.
- **Date**: 2026-12-06
- **Riferimenti**: `script/ricostruisci.sh`, `versioni`, `log/ricostruisci-a-secco-2026-12-06-2200.log`; PIANO.md Stato (6.2); storia-piano.md "Esiti della notte" (6-B), "Lavori anticipati" (R3)
- **Fonti**: piano, storia

### CMP-19 · Meson esterna non adatta a libcamera: scelta Soong con codice pre-generato
- **Sintomo**: ostacolo di compilazione: libcamera ha una API C++ da linkare (provider AIDL + HAL) e vuole libc++ di sistema, libbinder_ndk, libcamera_metadata, libyuv, libexif, gralloc; i generatori (jinja, mojom, controlli) non sono riscrivibili in Soong.
- **Dove**: server, AOSP android17-release.
- **Causa**: una build meson esterna (come per Mesa) darebbe binari con libc++ statica per ognuno e un'interfaccia fragile.
- **Soluzione**: Soong (`Android.bp`) come Raspberry Vanilla; i generatori si fanno girare con meson "da host" una volta (due secondi, solo configurazione e generazione) e il risultato va in `prebuilt/generato/`; Soong compila C++ semplice con liste di file verificate da `controlla-android-bp.py` (se cambia la versione o le opzioni meson dice quali file mancano o sono in più). `meson` 1.12.1 (git clone del tag) e moduli Python di AOSP: niente pip, niente sudo. Il libcamera di AOSP (`external/libcamera`, fork ChromeOS senza softISP né IPU6) NON si usa.
- **Stato**: risolto
- **Date**: non indicata
- **Riferimenti**: hal/libcamera/LEGGIMI.md, sezione "Scelta: Soong con codice pre-generato, non meson esterna come Mesa"
- **Fonti**: leggimi

### CMP-20 · Senza libreria di firma libcamera isola ogni IPA in un processo a parte
- **Sintomo**: senza libreria di firma libcamera isola ogni IPA in un processo separato (servirebbero `ipa_proxy` e un secondo dominio SELinux).
- **Dove**: libcamera in AOSP.
- **Causa**: comportamento upstream senza firma dei moduli.
- **Soluzione**: patch 0001 `0001-ipa-in-processo-senza-firma.patch`: come Raspberry Vanilla i moduli IPA girano nel processo di chi li usa; stanno in `/vendor`, sola lettura, con dm-verity.
- **Stato**: risolto
- **Date**: non indicata
- **Riferimenti**: hal/libcamera/LEGGIMI.md, sezione "Scelta: Soong con codice pre-generato..."
- **Fonti**: leggimi

### CMP-21 · App di primo avvio: errore di compilazione (`i18n.timezone` non visibile alle app con API stable)
- **Sintomo**: la compilazione falliva
- **Dove**: server
- **Causa**: `i18n.timezone` non è visibile alle app con API stable.
- **Soluzione**: il fuso orario si legge da `android.timezone`; frammento di prodotto con interruttore `CHUWI_PRIMO_AVVIO`; inviato dal server con `invia-progetto.sh`; Provision opzionale nell'elenco.
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: 23711b0
- **Fonti**: git

### CMP-22 · Conflitto VINTF: HAL audio Bluetooth dichiarato due volte
- **Sintomo**: conflitto VINTF; fra le prime tre compilazioni del bersaglio nostro fallite (build poi `FINITO OK`).
- **Dove**: device tree generico (compilazione AOSP), server
- **Causa**: HAL audio Bluetooth dichiarato due volte.
- **Soluzione**: tolto l'HAL audio Bluetooth doppio.
- **Stato**: risolto
- **Date**: 2026-11-28
- **Riferimenti**: 5b7cf82; `log/compila-2026-11-28-1527.log`; PIANO.md Registro dei gate (1.1)
- **Fonti**: git, piano

### CMP-23 · `dtb.img` su x86 e flag `enable_bubble_bar`
- **Sintomo**: fra le prime tre compilazioni del bersaglio nostro fallite (sintomo preciso non detto).
- **Dove**: device tree generico x86_64, server
- **Causa**: `dtb.img` non previsto su x86 (causa non trovata nel dettaglio).
- **Soluzione**: `BOARD_INCLUDE_DTB_IN_BOOTIMG` non definita (niente `dtb.img` su x86); valore nostro del flag `enable_bubble_bar` (spento) con mappa di release config in `device/`. Con il kernel provvisorio il banco va usato con `QEMU_VGA=virtio`.
- **Stato**: risolto
- **Date**: 2026-11-28
- **Riferimenti**: 2572d85, 7396364; `log/compila-2026-11-28-1527.log`; PIANO.md Registro dei gate (1.1)
- **Fonti**: git, piano

### CMP-24 · Patch 0002 e 0005 in conflitto in `applica-patch.sh` (fuse)
- **Sintomo**: la verifica di `applica-patch.sh` dava conflitto fra le patch 0002 e 0005 (fuse).
- **Dove**: server (patch ad AOSP)
- **Causa**: le due patch toccavano le stesse righe.
- **Soluzione**: patch 0005 fusa nella 0002; corretto nel giro in enforcing (gate 1.5).
- **Stato**: risolto
- **Date**: 2026-11-29
- **Riferimenti**: f1370ee; PIANO.md Registro dei gate (1.5 gate)
- **Fonti**: git, piano

### CMP-25 · `OUT_DIR` non uniforme negli script
- **Sintomo**: non detto
- **Dove**: server
- **Causa**: non trovata
- **Soluzione**: `OUT_DIR` uniforme in compila, controllo-pacchetti, misure, prova-esc, prova-grafica, scheda-vera, prepara-per-aosp, compila-mesa.
- **Stato**: risolto
- **Date**: 2026-11-29
- **Riferimenti**: 26256b1
- **Fonti**: git

### CMP-26 · `prepara-per-aosp.sh` dipendeva da una build precedente per l'elenco dei firmware
- **Sintomo**: lo script dipendeva da una build precedente per l'elenco dei firmware.
- **Dove**: server, `kernel/prepara-per-aosp.sh`
- **Causa**: dipendenza da una build precedente.
- **Soluzione**: corretto: l'elenco dei firmware già installati legge anche `installed_location` dai sorgenti (provato con `OUT_DIR=out-zero` inesistente; commit f928d9d, vedi scheda sui firmware duplicati).
- **Stato**: risolto
- **Date**: 2026-11-29
- **Riferimenti**: `kernel/prepara-per-aosp.sh`; PIANO.md Registro dei gate (Check finale cap. 1); f928d9d
- **Fonti**: piano
- **Vedi anche**: KER-27

### CMP-27 · `super.img` non entra nello spazio previsto (bersaglio di riferimento userdebug)
- **Sintomo**: fallito solo l'ultimo passo `super.img` (1886 MiB contro 1800 MiB; immagine finale oltre di 90 MB lo spazio previsto).
- **Dove**: server, bersaglio di riferimento `sdk_phone64_x86_64-aosp_current-userdebug`
- **Causa**: partizioni di 1886 MiB contro i 1800 MiB previsti dal bersaglio (variante userdebug).
- **Soluzione**: compilare con `BOARD_EMULATOR_DYNAMIC_PARTITIONS_SIZE=2684354560`.
- **Stato**: risolto
- **Regola per altri dispositivi**: la variabile serve in ogni compilazione del riferimento.
- **Date**: 2026-11-27
- **Riferimenti**: `compila-2026-11-27-1734.log`, `...-2045.log`; `CLAUDE.md`; PIANO.md Registro dei gate (0.4); storia-piano.md "Fasi 0.4 e 0.5 chiuse il 2026-11-27"
- **Fonti**: piano, storia

### CMP-28 · La build integrata consuma tutta la RAM (20 lavori) e Claude Code ferma il processo in attesa
- **Sintomo**: alle 02:4x la build usava tutta la RAM (31 GB, 20 lavori) e Claude Code ha fermato per memoria scarsa il processo che ne attendeva la fine (la build no).
- **Dove**: server, build integrata di `main` (`7f2f766`) del 2026-12-06 02:31
- **Causa**: 20 lavori in parallelo (il server ha 31 GB di RAM, vedi scheda sulla RAM del server).
- **Soluzione**: se la build muore per memoria, rilanciarla con meno lavori; la build integrata è poi riuscita (`7f2f766`, `tablet-22`). Per AOSP 8 lavori e per Chromium 16 per la memoria.
- **Stato**: risolto
- **Regola per altri dispositivi**: limitare i lavori di compilazione in funzione della RAM (AOSP e Chromium richiedono numeri diversi).
- **Date**: 2026-12-06
- **Riferimenti**: `log/compila-2026-12-06-0231.log`; storia-piano.md "Build integrata di `main` (`7f2f766`) avviata alle 02:31", "Compilazione di misura di Chromium finita il 2026-11-27"
- **Fonti**: storia

### CMP-29 · Pacchetti installati mai messi nell'elenco approvato
- **Sintomo**: il controllo pacchetti dava NO: `ScatolaNeraSegnalibro`, `chuwi_overlay_scatola_nera_qs`, `chuwi_overlay_wifi` installati da tempo ma mai nell'elenco approvato.
- **Dove**: immagine nostra (giro-app del binario 4-C).
- **Causa**: difetto preesistente, non di 4-C.
- **Soluzione**: i tre pacchetti entrano nell'elenco approvato (pacchetti approvati dall'utente, commit cb133c8).
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: `controllo-pacchetti.sh`; cb133c8; storia-piano.md "Esiti della notte" (4-C), "Dove siamo (2026-12-06, 07:30)"
- **Fonti**: storia

### CMP-30 · Passo libcamera di `ricostruisci.sh`: il controllo `--da-zero` non funzionava con `--lavoro`
- **Sintomo**: il controllo `--da-zero` con `--lavoro` non funzionava.
- **Dove**: server.
- **Causa**: gli argomenti erano già consumati.
- **Soluzione**: correzione dell'ordine di lettura degli argomenti in `prepara-libcamera`.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: bbf6cdb, 5b97df0
- **Fonti**: git

### CMP-31 · `prepara-browser.sh`: lettura sbagliata dei campi di `aapt2` e SIGPIPE
- **Sintomo**: valori sbagliati letti dai campi di aapt2; controllo H.264 falliva.
- **Dove**: server (preparazione degli APK Chromium/WebView).
- **Causa**: `name=` confuso con `compileSdkVersionCodename`; `grep -q` con `pipefail` (SIGPIPE).
- **Soluzione**: lettura di `name=` senza confonderlo con `compileSdkVersionCodename`; estrazione dei campi di aapt2 con espressione regolare estesa; controllo H.264 senza `grep -q`.
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: 3cb07f5, 77e1770, 35f5c49
- **Fonti**: git

## Server

### SRV-01 · Radice del server in RAM: pacchetti e configurazioni persi al riavvio, va rilanciato `dopo-riavvio.sh`
- **Sintomo**: la radice è un `rootfs` da 32 GB in RAM; pacchetti e configurazioni installati nel sistema spariscono a ogni riavvio; alla scansione del 2026-11-25 mancavano git, python, java, repo, docker, podman. Dopo il riavvio la configurazione va rimessa a mano.
- **Dove**: server (192.168.0.2, i5-13500T, Debian Trixie).
- **Causa**: radice in RAM (non conserva nulla; la fonte storia non spiega altro).
- **Soluzione**: dopo ogni riavvio si lancia `sudo bash /media/CHUWI-ANDROID/dopo-riavvio.sh` (`script/dopo-riavvio.sh`), che reinstalla gli strumenti (versioni in `versioni`) e riporta il server pronto e pulito in pochi minuti (circa 3 minuti dal riavvio a `SERVER PRONTO`, provato il 2026-11-27). Niente contenitore. Per la fonte la radice in RAM è anche un vantaggio. Un tempo i comandi di ripresa in `CLAUDE.md` erano sbagliati (corretti dopo la prova: montaggio del disco, sudo con password).
- **Stato**: aggirato (strumenti mancanti: risolti dallo script)
- **Date**: 2026-11-25 (scansione); 2026-11-27 (sequenza provata)
- **Riferimenti**: `SERVER.md` "Cose da sapere", tabella risorse (riga Strumenti); `script/dopo-riavvio.sh`; storia-piano.md "Fasi 0.4 e 0.5 chiuse il 2026-11-27", "Dopo un riavvio del server va rilanciato"
- **Fonti**: documenti, storia

### SRV-02 · RAM del server sotto il consigliato (31 GB contro 64 GB)
- **Sintomo**: Google consiglia 64 GB per AOSP; il server ha 31 GB. Nella build completa di AOSP il picco è stato 31,7 GB + 20 GB di swap.
- **Dove**: server.
- **Causa**: limite hardware.
- **Soluzione**: swap da 31-32 GB (`/media/swapfile`, aggiunta il 2026-11-25) per coprire i picchi; limitare i lavori in parallelo (vedi scheda sulla build integrata).
- **Stato**: aggirato
- **Date**: 2026-11-25
- **Riferimenti**: `SERVER.md`, tabella risorse e "Misure reali"
- **Fonti**: documenti

### SRV-03 · Swap non in `/etc/fstab`
- **Sintomo**: la swap `/media/swapfile` non è in `/etc/fstab`.
- **Dove**: server.
- **Causa**: non c'è `fstab` (i dischi non si montano da soli).
- **Soluzione**: la attiva `dopo-riavvio.sh`.
- **Stato**: aggirato
- **Date**: 2026-11-25
- **Riferimenti**: `SERVER.md`, "Cose da sapere"
- **Fonti**: documenti

### SRV-04 · Dischi non montati automaticamente dopo il riavvio
- **Sintomo**: dopo un riavvio i dischi non si montano da soli (non c'è `fstab`).
- **Dove**: server.
- **Causa**: assenza di `fstab` (radice in RAM).
- **Soluzione**: la sessione di lavoro monta solo la partizione del progetto prima di `dopo-riavvio.sh`: `mount UUID=53daf650-6732-4c2a-b7b6-ad0b868bf361 /media` (NVMe, partizione 2, ext4). `/srv` (disco da 7,3 TB) e `/mnt` (partizione di avvio) non servono e non si toccano (decisione dell'utente 2026-11-27).
- **Stato**: aggirato
- **Date**: 2026-11-27
- **Riferimenti**: `SERVER.md`, "Cose da sapere"
- **Fonti**: documenti

### SRV-05 · `sudo` richiede la password di nicfio (prima vuota)
- **Sintomo**: dal riavvio del 2026-11-27 `sudo` chiede la password dell'utente `nicfio` (prima era vuota). Dal 2026-12-05 la password vuota non è più accettata. Dal server `scrivi-chiavetta.sh` va lanciato intero sotto sudo con `--si-sono-sicuro`.
- **Dove**: server, sessione di lavoro.
- **Causa**: cambio di configurazione del server (modifica dell'utente).
- **Soluzione**: la password si passa da stdin (`echo <password> | sudo -S comando`) e non è scritta nei documenti; `leggi-scatola-nera.sh` la prende da `CHUWI_SUDO_PASS`; `CLAUDE.md` aggiornato senza la password.
- **Stato**: aggirato
- **Date**: 2026-11-27; 2026-12-05
- **Riferimenti**: `SERVER.md`, "Cose da sapere"; `RELAZIONE-2026-12-05.md`, "Cose cambiate fuori dal binario M10"
- **Fonti**: documenti, storia

### SRV-06 · Dopo il riavvio la rete non tornava da sola; chiave di host e chiave ssh del tablet da rifare
- **Sintomo**: prima del 2026-11-27 dopo un riavvio la rete andava attivata a mano. Anche dopo, la chiave di host del server cambia (sul tablet: `ssh-keygen -R 192.168.0.2`), il primo accesso richiede utente e password, la chiave pubblica va rimessa in `~/.ssh/authorized_keys`, e il nome host risulta `lubuntu` invece di `NIC-OS`. Esempio: server spento per errore la sera del 2026-12-07 e riacceso alle 21:06, con chiave ssh del tablet da reinstallare (nessun lavoro interrotto).
- **Dove**: server; client: tablet Debian (dove non c'è `sshpass`).
- **Causa**: radice in RAM (stato ricreato a ogni avvio); la fonte non dà altro.
- **Soluzione**: dal 2026-11-27 il server torna raggiungibile via ssh da solo (modifica dell'utente). Sequenza dopo il riavvio: `ssh-keygen -R`, primo accesso con password (sul tablet con `SSH_ASKPASS` e `SSH_ASKPASS_REQUIRE=force`), rimettere la chiave pubblica, montare `/media`, lanciare `dopo-riavvio.sh`. Riavviare solo se concordato con l'utente e mai durante una compilazione.
- **Stato**: aggirato
- **Date**: 2026-11-27; 2026-12-07
- **Riferimenti**: `SERVER.md`, "Cose da sapere"; PIANO.md: Punto di ripresa
- **Fonti**: documenti, piano

### SRV-07 · Banco Intel: staccare la UHD 770 dal server per passarla a una VM
- **Sintomo**: per provare la grafica Intel in VM prima di scrivere la chiavetta, la UHD 770 (`0000:00:02.0`, gruppo IOMMU 0) va staccata a caldo da i915 (il server non usa lo schermo), inclusa la console framebuffer; il limite memlock richiede una NUOVA sessione ssh.
- **Dove**: server, QEMU (q35 + OVMF) con scheda integrata.
- **Causa**: scheda usata dal server; limite di memoria bloccata per sessione.
- **Soluzione**: `sudo bash script/prove/scheda-vera-prepara.sh 0000:00:02.0 --consenti-vga-avvio` (`--ripristina` rimette tutto), poi nuova sessione ssh; prova `grafica/prove/prova-banco-intel.sh --immagine <live.img> [--modo difetto|corretto]` -> `BANCO INTEL: SI/NO`. Lo script di avvio aggiunge `x-igd-opregion=on,x-igd-legacy-mode=off`. La RX 6800 (gruppo 15) non si tocca.
- **Stato**: aggirato (procedura stabilita; banco disponibile dal 2026-12-03)
- **Regola per altri dispositivi**: per provare una grafica integrata in VM serve staccarla dal driver host e passarla con le opzioni IGD di QEMU.
- **Date**: 2026-12-03
- **Riferimenti**: `SERVER.md`, "Banco Intel"
- **Fonti**: documenti

### SRV-08 · La RX 6800 del server è condivisa con Remotix: una VM alla volta
- **Sintomo**: la scheda AMD Radeon RX 6800 (1002:73bf, `vfio-pci`, IOMMU) serve da banco di prova AMD ma è condivisa con il progetto Remotix.
- **Dove**: server.
- **Causa**: risorsa condivisa fra due progetti.
- **Soluzione**: una VM alla volta.
- **Stato**: limite noto
- **Date**: 2026-11-25
- **Riferimenti**: `SERVER.md`, tabella risorse, riga Grafica; `FATTIBILITA.md`, "Risorse"
- **Fonti**: documenti

### SRV-09 · Permessi dei dispositivi (`/dev/kvm`, `vhost-net`, `/dev/snd`) persi dopo il riavvio del server
- **Sintomo**: `nicfio` non è nel gruppo `kvm` e, dopo il riavvio del 2026-11-25 sera, non ha accesso a `/dev/kvm` (verificato); il permesso andava ridato come amministratore a ogni riavvio. In seguito `/dev/kvm` ricreato il 2026-12-07 alle 07:28 aveva perso l'ACL (ACL del proprietario su `kvm`, `vhost-net` e `/dev/snd` assente / tolta) e le prove in QEMU fallivano.
- **Dove**: server.
- **Causa**: `/dev/kvm` ricreato senza l'ACL per l'utente (la radice è in RAM e i nodi si ricreano); la regola `uaccess` (`73-seat-late`) toglieva l'ACL.
- **Soluzione**: `dopo-riavvio.sh` scrive `/etc/udev/rules.d/99-chuwi-proprietario.rules` (ricreata a ogni avvio): regola udev numero 99, dopo `uaccess`, che a ogni (ri)creazione di `/dev/kvm`, `/dev/vhost-net` e dei nodi `/dev/snd/*` rimette l'ACL `rw` per `nicfio`; provata sul server.
- **Stato**: risolto
- **Regola per altri dispositivi**: su un host di prova con radice volatile i permessi di `/dev/kvm` vanno ridati da una regola udev (applicata dopo `uaccess`), non a mano.
- **Date**: 2026-11-25; 2026-12-07 (ACL persa e regola 99)
- **Riferimenti**: 6b7e960, 0066335; `dopo-riavvio.sh`; `SERVER.md` "Cose da sapere" (KVM e Permessi dei dispositivi); PIANO.md: 6-A
- **Fonti**: documenti, git, piano

### SRV-10 · Deriva delle copie sul server e build incrementale che perde i file modificati (copia di `kernel/` rimasta indietro)
- **Sintomo**: copie sul server fuori sincrono; ninja non vedeva file cambiati con data vecchia; un primo kernel è uscito senza vkms perché la copia di `kernel/` sul server era rimasta indietro.
- **Dove**: server
- **Causa**: copie con date dei file vecchie; confronto per data.
- **Soluzione**: `sincronizza.sh` porta anche `script/` e `kernel/` (`--verifica`: il check dà NO se le copie differiscono), `script/invia-progetto.sh`; la sincronizzazione conserva i binari generati; confronto per contenuto e data di copia nuova; nota su date dei file e build incrementale in DA-INTEGRARE.
- **Stato**: risolto
- **Regola per altri dispositivi**: sincronizzare per contenuto e dare ai file copiati una data nuova, altrimenti ninja non ricompila.
- **Date**: 2026-11-28 / 2026-12-06 (git); 2026-11-29 (copia kernel indietro)
- **Riferimenti**: 0862ffd, f9e5e84, 1ab1645, c9f1eaf; PIANO.md Registro dei gate (Check finale cap. 1); `DA-INTEGRARE.md`
- **Fonti**: git, piano

### SRV-11 · `ricostruisci.sh`: pacchetti tolti contati come installati a mano
- **Sintomo**: pacchetti rimossi dopo l'installazione risultavano ancora installati a mano.
- **Dove**: server
- **Causa**: lo storico di apt ricorda le installazioni ma non le rimozioni (caso: caddy, tolto il 2026-12-06).
- **Soluzione**: conta solo un pacchetto ancora installato secondo dpkg.
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: ed1b6ca
- **Fonti**: git

### SRV-12 · Bytecode Python nel repository
- **Sintomo**: file `__pycache__` nel repository
- **Dove**: repository
- **Causa**: non trovata
- **Soluzione**: bytecode tolto, `__pycache__` ignorato. Il file `script/prove/microfono-browser/__pycache__/confronta.cpython-313.pyc` era rimasto tracciato: tolto con `git rm` (soluzione precedente incompleta).
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: 7f2f766
- **Fonti**: git
- **Vedi anche**: STR-55

### SRV-13 · Processo di attesa lasciato da una sessione Remotix
- **Sintomo**: processo inerte (pid 8905) di Remotix
- **Dove**: server
- **Causa**: sessione Remotix
- **Soluzione**: terminato su indicazione dell'utente.
- **Stato**: risolto
- **Date**: 2026-11-27
- **Riferimenti**: PIANO.md: Registro dei gate (0.1)
- **Fonti**: piano

## Strumenti e prove

### STR-01 · Prove grafiche in QEMU: Venus richiede host recente; su Android provato solo nella CI Mesa
- **Sintomo**: Venus richiede virglrenderer >= 1.0.0, host Linux >= 6.13, guest >= 5.16, Mesa >= 24.2; su Android provato solo nella CI Mesa (ramo `android16-release+venus`); gfxstream/rutabaga sperimentale; la RX 6800 in passthrough serve per provare RADV.
- **Dove**: QEMU sul server.
- **Causa**: requisiti dell'emulazione grafica.
- **Soluzione**: ordine di prova: `-vga std`/simpledrm; virtio-gpu + Venus; RX 6800 passthrough; Intel Alder Lake-N su hardware; da controllare il server.
- **Stato**: aperto
- **Date**: 2026-11-27
- **Riferimenti**: e-grafica.md punto 7, Rischi
- **Fonti**: analisi

### STR-02 · Registri delle ultime prove sul tablet non sul server (rifiuti SELinux)
- **Sintomo**: i registri di tablet-25..31 non sono sul server (solo `scatola-nera-tablet21..24`); `rifiuti-selinux.sh` ha dato 25 rifiuti distinti, 3 nostri, sui registri più recenti disponibili.
- **Dove**: server, scatola nera.
- **Causa**: registri non copiati sul server.
- **Soluzione**: rileggere la scatola nera con `script/leggi-scatola-nera.sh` o raccogliere con `--adb`.
- **Stato**: aperto
- **Date**: 2026-12-07
- **Riferimenti**: selinux-6.1.md (Rifiuti nei registri già esistenti)
- **Fonti**: analisi

### STR-03 · Avvii bloccati dell'emulatore senza registro del guest (15 su 17)
- **Sintomo**: in 15 blocchi su 17 `adb` non risponde e i file del guest sono vuoti; per gli avvii riusciti non esiste cartella `.diag` (nessun confronto riga per riga; non si sa se il `WARNING` compaia anche negli avvii riusciti).
- **Dove**: server, script di prova `serie.sh`, `avvia-emulatore.sh`.
- **Causa**: lo script crea `.diag` solo in caso di insuccesso e il guest non scrive senza adb.
- **Soluzione**: proposti `-show-kernel` o `-logcat-output <file>` e salvare `.diag` anche per gli avvii riusciti. (Il blocco in sé è risolto con `-feature -GLAsyncSwap`: vedi scheda dedicata.)
- **Stato**: aperto
- **Date**: 2026-11-28
- **Riferimenti**: 1.0-blocco-emulatore.md sezioni 3.3, 3.4, 7
- **Fonti**: analisi

### STR-04 · Rapporto Diagnostica insufficiente per capire la rotazione
- **Sintomo**: il rapporto dice solo se un driver è caricato; non basta per capire la rotazione (rotazione invertita sul Hi10 Max).
- **Dove**: Hi10 Max.
- **Causa**: il rapporto dice solo se un driver è caricato.
- **Soluzione**: 4-G3 (modo completo guidato), approvata.
- **Stato**: aperto
- **Date**: 2026-12-07
- **Riferimenti**: `analisi/riconoscimento-hardware.md`; PIANO.md: 4-G3
- **Fonti**: piano

### STR-05 · Difetti intermittenti sul tablet (Wi-Fi instabile, microfono che registra solo rumore) senza registro
- **Sintomo**: difetti che vanno e vengono (Wi-Fi instabile, microfono che registra solo rumore) non lasciano tracce da leggere dopo la sessione.
- **Dove**: Chuwi (Android e Debian sullo stesso tablet; chiavette di sviluppo).
- **Causa**: non trovata (sono i difetti per cui la scatola nera è stata fatta).
- **Soluzione**: scatola nera (binario S): registra `kmsg`, `logcat` di tutti i buffer, fotografie ogni 60 s (Wi-Fi, rete, audio, ingressi, batteria, temperature), sulla partizione GPT `chuwi-log` della chiavetta, con tetto di 400 MiB; riquadro "Segnalibro" nelle impostazioni rapide (3 registrazioni da 10 s: via HAL sorgente MIC, via HAL sorgente comunicazione vocale, diretta con `tinycap`) per separare un guasto dell'HAL da uno della catena degli effetti; lettura da Debian con `script/leggi-scatola-nera.sh`.
- **Stato**: aperto (strumento di diagnosi; difetti non risolti nella fonte)
- **Date**: non riportata
- **Riferimenti**: app/scatola-nera/LEGGIMI.md (intestazione e "Segnalibro")
- **Fonti**: leggimi

### STR-06 · Su Android non c'è lo strumento `zip`: lo zip lo fa l'app
- **Sintomo**: nessuno strumento `zip` su Android (c'è solo `unzip`).
- **Dove**: Android; app di diagnostica.
- **Causa**: assenza dello strumento.
- **Soluzione**: il raccoglitore prepara la cartella `rapporto/` e l'app la comprime con `java.util.zip`; i dati verso l'app sono scritti nella sua cartella dati, con cambio di proprietario e contesto.
- **Stato**: aggirato
- **Date**: non indicate
- **Riferimenti**: app/diagnostica/LEGGIMI.md "Come funziona"
- **Fonti**: leggimi

### STR-07 · Pagine web non raggiungibili dai lettori automatici (gitlab.freedesktop.org con Anubis, altre)
- **Sintomo**: gitlab.freedesktop.org blocca i client automatici (Anubis): niente issue/MR Mesa/libcamera letti direttamente; baylibre e wiki ST in timeout; le pagine lette da un lettore di riassunto vanno riverificate sui sorgenti; pagine in cache fino a 15 minuti.
- **Dove**: strumenti di ricerca in rete.
- **Causa**: protezioni dei siti e uso di lettori riassuntivi (WebFetch).
- **Soluzione**: i dettagli di riga vanno riverificati sui sorgenti AOSP sul server (fatto nelle sezioni "Verifica sui sorgenti").
- **Stato**: aggirato
- **Regola per altri dispositivi**: i dettagli letti da un lettore riassuntivo vanno riverificati sui sorgenti.
- **Date**: 2026-11-27
- **Riferimenti**: e-grafica.md (Nota), c-fotocamere.md Rischi 7, ricontrolli.md (Nota)
- **Fonti**: analisi

### STR-08 · QEMU senza camere né webcam emulate: surrogati `vimc` e modulo di webcam finta
- **Sintomo**: nessuna camera emulata; `qemu-system-x86_64 -device help` non ha dispositivi video; `usb-host` servirebbe una webcam vera sul server. `vimc` ha una pipeline libcamera (9 entità, uscite RGB) e va in QEMU; `vivid` non ha pipeline libcamera. L'analisi proponeva un UVC finto con `dummy_hcd` + `f_uvc` "da provare": il gadget `f_uvc` sul controller finto non funziona (`uvc: Unable to allocate streaming EP`). La prova `WEBCAM: SI` (binario 5-D) vale solo con una webcam finta.
- **Dove**: server, QEMU, kernel 7.3.
- **Causa**: limiti dell'emulazione; `f_uvc` vuole un endpoint isocrono e `dummy_hcd` non li ha (nel kernel 7.3 `dummy_hcd.c` ha gli endpoint iso commentati).
- **Soluzione**: fase 1 con `vimc` + webcam UVC su external HAL. Surrogato: modulo del kernel nostro `prova/modulo/chuwi_webcam_finta.c` (fuori albero, non entra nell'immagine) che registra due nodi V4L2 come `uvcvideo` (cattura MJPEG 640x480 e 1280x720 a 30 e 15 fps, e metadati). `vimc` prova provider, APEX, SELinux, Chromium senza hardware ma non la trappola NV12 in sé. NON provati: `uvcvideo` vero (`=m`), lo stack USB e una webcam reale: restano da provare sul tablet. Dettagli di realizzazione (da FOT-16): webcam finta come modulo V4L2; funzione external senza `camera.any`; client con thread binder; strumento di prova che scrive a righe (il primo fotogramma si vede subito).
- **Stato**: aggirato (limite noto: uvcvideo e webcam reale solo sul tablet; la proposta dummy_hcd/f_uvc dell'analisi è superata)
- **Date**: 2026-11-27 (analisi); 2026-12-05 / 2026-12-06 (storia, git)
- **Riferimenti**: c-fotocamere.md sezione 5; hal/webcam/LEGGIMI.md, sezione "Prova (script/prove/prova-webcam.sh)"; `hal/webcam/`; storia-piano.md: "Esiti della notte" (5-D); commit d7e601d, 5528c70, 8e3f1ad
- **Fonti**: analisi, leggimi, storia, git

### STR-09 · In QEMU softISP e IPU6 non si esercitano (`vimc` non passa dal pipeline `simple`)
- **Sintomo**: la prova in QEMU non esercita softISP e IPU6: `vimc` usa la sua pipeline, `simple` serve a un sensore Bayer vero.
- **Dove**: QEMU, server.
- **Causa**: `vimc` non è nell'elenco di `simple`.
- **Soluzione**: la prova verifica solo che `simple` e softISP siano dentro `libcamera.so`, che `ipa_softisp` sia installato e che libcamera lo veda; verifica vera sul tablet (gate 5.2). Idea non fatta: patch di sola prova che aggiunge `vimc` a `simple`.
- **Stato**: limite noto
- **Date**: non riportata
- **Riferimenti**: hal/libcamera/LEGGIMI.md, sezione "Limiti e rischi"
- **Fonti**: leggimi

### STR-10 · Limiti della prova delle fotocamere in QEMU (microfono silenzioso, fotogramma fisso, videochiamata in loopback)
- **Sintomo**: nella prova in QEMU il microfono è una scheda virtuale silenziosa (picco -120 dB, avviso atteso); la webcam finta manda sempre lo stesso fotogramma (la prova dice che il percorso camera HAL, cameraserver, Chromium, WebRTC regge, non la qualità); la videochiamata è in loopback (non prova la rete, solo codifica, decodifica e stabilità).
- **Dove**: server, QEMU.
- **Causa**: limiti dell'ambiente di prova.
- **Soluzione**: la voce, la qualità e la sospensione si provano sul tablet.
- **Stato**: limite noto
- **Date**: non riportata
- **Riferimenti**: script/prove/pagina-fotocamera/LEGGIMI.md, sezione "Limiti"
- **Fonti**: leggimi

### STR-11 · Wi-Fi provato solo su radio simulate (`mac80211_hwsim`); softap non provato
- **Sintomo**: non provato su hardware vero; la prova in QEMU controlla solo la modalità stazione.
- **Dove**: server, QEMU (`mac80211_hwsim`, hostapd e dnsmasq di Android).
- **Causa**: limite della prova.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non riportata
- **Riferimenti**: hal/wifi/LEGGIMI.md, sezioni "Prova" e "Non fatto / limiti"
- **Fonti**: leggimi

### STR-12 · Il controllo dei pacchetti non copre moduli del kernel, ramdisk e firmware
- **Sintomo**: il controllo dei pacchetti non copre moduli del kernel, kernel, ramdisk e contenuto dei firmware.
- **Dove**: server.
- **Causa**: limite dello strumento.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non riportata
- **Riferimenti**: storia-piano.md: "Versioni complete ..." (punto "Sistema")
- **Fonti**: storia

### STR-13 · Limiti della scatola nera: solo build di sviluppo, perdita degli ultimi secondi, orologio, tile
- **Sintomo**: gira nel dominio `su` (permissive, assente nelle build `user`, dove non entra nulla); se si spegne di colpo si perdono al più gli ultimi secondi (scritture per aggiunta, `sync` ogni 15 s); l'orologio di Android può saltare (NTP; rimedio: righe `chuwi-nera: ORA` in `kmsg` e anno nel logcat); senza la partizione `chuwi-log` resta in RAM con dati limitati; il riquadro Segnalibro è visibile per predefinito solo finché `sysui_qs_tiles` non è stato scritto; il WAV dell'app passa dalla cartella dati dell'app (se disinstallata il WAV manca).
- **Dove**: chiavette di sviluppo.
- **Causa**: scelte e limiti del progetto.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non riportata
- **Riferimenti**: app/scatola-nera/LEGGIMI.md, sezioni "Cosa registra", "Accensione", "Limiti"
- **Fonti**: leggimi

### STR-14 · Esito della diagnosi automatico e può sbagliare; solo build di sviluppo; Download in RAM nella live
- **Sintomo**: gli esiti sono euristiche generiche (classe PCI, interfacce USB, nodi sysfs) e possono sbagliare (i dati grezzi ci sono sempre); il raccoglitore gira nel dominio `su` (permissive, solo userdebug/eng; per una futura build "user" servirà un dominio proprio con la 6.1); MediaStore/Download in live sta in RAM e vale per la sessione; un Wi-Fi/Bluetooth spento porta la nota "spento: accenderlo e rifare il rapporto".
- **Dove**: Chuwi, tutti i dispositivi.
- **Causa**: euristiche e scelte del progetto; l'abbinamento con `ANALISI-TABLET.md` (Wi-Fi Intel CNVi, accelerometro NSA2513 con la sua voce hwdb, IPU6 con due sensori, ALC269) va controllato sul tablet.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: non riportata
- **Riferimenti**: app/diagnostica/LEGGIMI.md, sezioni "Contenuto del rapporto" e "Limiti e da provare sul tablet vero"
- **Fonti**: leggimi

### STR-15 · Il giro delle app: crash di attività avviate "nude" e limiti
- **Sintomo**: i crash delle attività avviate senza i dati che il chiamante deve passare sono quasi tutti difetti di AOSP non raggiungibili dal menu; il tocco è classificato dalla gerarchia di uiautomator, non dal significato della pagina; non si toccano gli interruttori; non si percorre il terzo livello; in QEMU mancano batteria, modem, NFC, stampanti.
- **Dove**: QEMU, `script/prove/giro-app.sh`.
- **Causa**: difetti di AOSP e limiti della prova.
- **Soluzione**: `voci-accettate.txt` elenca le voci non rilevanti col loro motivo.
- **Stato**: limite noto
- **Date**: non riportata
- **Riferimenti**: device/app-base/LEGGIMI.md, sezione "Il giro delle app"
- **Fonti**: leggimi

### STR-16 · `giro-app.sh` dà NO sull'immagine disco (controllo pacchetti non eseguibile)
- **Sintomo**: `GIRO APP: NO` solo perché il controllo dei pacchetti non è eseguibile.
- **Dove**: `tablet-31`.
- **Causa**: immagine disco.
- **Soluzione**: nessuna.
- **Stato**: limite noto
- **Date**: 2026-12-07
- **Riferimenti**: PIANO.md: Registro dei gate (4.3)
- **Fonti**: piano

### STR-17 · Prove QEMU di `prepara-tablet` e delle immagini per amici (`amici-2`, `amici-4`) danno NO solo perché adb è chiuso
- **Sintomo**: le prove QEMU su immagini `amici-N` danno NO solo perché adb resta chiuso; la console mostra comunque `sys.boot_completed=1` a 12,6 s (`amici-4`).
- **Dove**: QEMU, immagini per amici (`amici-2`, `amici-4`).
- **Causa**: adb chiuso (variante amici: `ro.adb.secure=1`, niente adb in rete); atteso.
- **Soluzione**: nessuna; limite noto delle prove sulle immagini per amici.
- **Stato**: limite noto
- **Date**: 2026-12-06 / 2026-12-07
- **Riferimenti**: PIANO.md: Punto di ripresa; storia-piano.md: "2026-12-07, sera"
- **Fonti**: piano, storia

### STR-18 · QEMU non riproduce i difetti dell'hardware del Chuwi
- **Sintomo**: tutti i difetti delle sessioni 1-4 erano legati all'hardware e la VM non poteva vederli.
- **Dove**: QEMU sul server.
- **Causa**: QEMU non ha nulla dell'hardware del Chuwi: "una prova in QEMU non vale come prova dell'hardware".
- **Soluzione**: banco Intel (UHD 770 passata a una VM) e banco misto (Android in container sul tablet + VM sul server, approvato); kernel di Debian `7.3.0-binder`.
- **Stato**: aggirato
- **Regola per altri dispositivi**: la VM resta per la non regressione; ogni modifica legata all'hardware va provata su hardware simile; la chiavetta solo per ciò che il container non copre.
- **Date**: 2026-12-03
- **Riferimenti**: `banco/`; storia-piano.md: "Banco misto: Android in container sul tablet + VM sul server", "Dopo la prima sessione sul Chuwi"
- **Fonti**: storia

### STR-19 · La shell di adb in enforcing non legge `/vendor` (moduli, mappe dei tasti)
- **Sintomo**: la shell di adb in enforcing non riesce a leggere file di `/vendor`.
- **Dove**: immagini in enforcing.
- **Causa**: neverallow di AOSP.
- **Soluzione**: le prove usano `adb root`.
- **Stato**: aggirato
- **Regola per altri dispositivi**: in enforcing leggere `/vendor` dalle prove con `adb root`.
- **Date**: 2026-11-29
- **Riferimenti**: grafica/LEGGIMI.md, sezione "Esito in enforcing (2026-11-29) e passaggio del predefinito"
- **Fonti**: leggimi

### STR-20 · La shell di adb non può scrivere le proprietà vendor (correzione dei sensori)
- **Sintomo**: la shell normale non può scrivere le proprietà `persist.vendor.chuwi.sensori.*`.
- **Dove**: build userdebug/eng.
- **Causa**: neverallow di AOSP.
- **Soluzione**: usare `adb root`.
- **Stato**: aggirato
- **Regola per altri dispositivi**: per scrivere proprietà vendor dalle prove usare `adb root`.
- **Date**: non riportata
- **Riferimenti**: hal/sensori/LEGGIMI.md, sezione "Proprietà di correzione"
- **Fonti**: leggimi

### STR-21 · Prova con scheda vera in QEMU: connettori DisplayPort e assenza di monitor
- **Sintomo**: senza monitor il kernel senza EDID preferisce 640x480 sui connettori DisplayPort.
- **Dove**: server, prova di passthrough di una scheda vera in QEMU (RX 6800).
- **Causa**: kernel senza EDID.
- **Soluzione**: `scheda-vera-avvia.sh` costruisce un'immagine UEFI di prova con `video=<connettore>:<modo>e` (uscita forzata senza monitor: amdgpu crea un sink finto); evitare i connettori DisplayPort. Il passaggio richiede una parte da root (`scheda-vera-prepara.sh`: lega le funzioni a vfio-pci, accesso a /dev/vfio, limite memlock; riaprire la sessione ssh).
- **Stato**: aggirato
- **Date**: non riportata
- **Riferimenti**: grafica/LEGGIMI.md, sezione "Prova con una scheda vera (passthrough in QEMU)"
- **Fonti**: leggimi

### STR-22 · `test_power` rifiuta valori non precisi (0/1 al posto di on/off)
- **Sintomo**: nella prova in QEMU i parametri di `test_power` rifiutano un `0` o `1` al posto di `on`/`off`.
- **Dove**: QEMU, modulo `test_power` (`CONFIG_TEST_POWER=m`, `kernel/android.config` sezione 22, non si carica da solo).
- **Causa**: il modulo vuole parole precise: `ac_online`/`usb_online` `on`|`off`, `battery_present` `true`|`false`, `battery_status` `charging`|`discharging`|`not-charging`|`full`, `battery_capacity` 0-100.
- **Soluzione**: usare le parole esatte.
- **Stato**: aggirato
- **Date**: non riportata
- **Riferimenti**: hal/alimentazione/LEGGIMI.md, sezione "Che cosa si e' trovato" (Prova in QEMU)
- **Fonti**: leggimi

### STR-23 · QEMU del server senza adattatori Bluetooth: prova con controller simulato
- **Sintomo**: il QEMU del server non ha adattatori Bluetooth e quello fisico del server non si passa.
- **Dove**: server.
- **Causa**: limite dell'ambiente.
- **Soluzione**: controller simulato root-canal (AOSP `tools/rootcanal`) con due beacon BLE; nel guest `hci_vhci` crea `/dev/vhci` e `chuwi-bt-ponte-vhci` (`prova/ponte_vhci.c`) lo collega a root-canal via TCP (10.0.2.2:6402); app `ProvaBluetooth`. Nessuno dei tre entra nell'immagine.
- **Stato**: aggirato
- **Date**: non riportata
- **Riferimenti**: hal/bluetooth/LEGGIMI.md, sezione "Prova (prova-bluetooth.sh)"
- **Fonti**: leggimi

### STR-24 · Prova del microfono in QEMU: tono insufficiente, backend `wav` solo in uscita, voce a brandelli con file letto a tutta velocità
- **Sintomo**: la prova passava pur essendo l'ingresso pieno di buchi; il difetto da voce non si riproduceva in QEMU (M4); la prova col tono non misurava il parlato; la voce esce a brandelli anche con `tinycap` se l'audio è letto a tutta velocità; sull'host non c'è nessuna scheda audio; il backend `wav` di QEMU è solo in uscita.
- **Dove**: server, QEMU (`intel-hda` + `hda-duplex`).
- **Causa**: la prova misurava frequenza e finestre con segnale, non i buchi; con un file letto a tutta velocità il mixer di QEMU scarta pezzi (va bene per un tono, non per il parlato); il file letto dal plugin ALSA non regge il parlato.
- **Soluzione**: `prova-microfono.sh` ampliata (nessun buco); tono: backend `alsa` di QEMU puntato (con `ALSA_CONFIG_PATH` solo per quel processo) a un PCM `file` di libasound con `infile` un raw a 882 Hz; voce: frase sintetizzata con `flite` di ffmpeg più rumore di fondo, suonata in tempo reale da ffmpeg sulla scheda ALSA virtuale `Loopback` (modulo `snd-aloop`, caricato con sudo) e registrata da QEMU (`prova-microfono-voce.sh`, `misura-voce.py`); `prova-pagina-microfono-qemu.sh`.
- **Stato**: aggirato
- **Regola per altri dispositivi**: la prova del microfono deve misurare i buchi, non solo frequenza e finestre; per il parlato usare una voce sintetizzata suonata in tempo reale, non un file letto a tutta velocità.
- **Date**: 2026-12-05
- **Riferimenti**: hal/audio/LEGGIMI.md, sezione "Microfono (binario M)"; storia-piano.md: "Dopo l'undicesima sessione ... M3", "Dopo la dodicesima sessione ... M4"
- **Fonti**: leggimi, storia

### STR-25 · Prova della scatola nera: il tocco sul riquadro, marcatore nel logcat, `tinycap` oltre i 10 s in QEMU
- **Sintomo**: `cmd statusbar click-tile` non arriva al servizio (SystemUI scarta i tocchi senza gesto); la prova non vedeva il riquadro/marcatore; kmsg con data sbagliata; attesa su stdin senza fotografie; in QEMU `tinycap` registra più di 10 s di audio.
- **Dove**: server, QEMU.
- **Causa**: SystemUI scarta i tocchi senza gesto (`click-tile` da comando non basta); marcatore cercato in un solo pezzo del logcat; in QEMU l'ingresso virtuale scorre più in fretta del tempo reale.
- **Soluzione**: tocco vero sul riquadro con `input tap` a pannello aperto (aperto prima del tocco); marcatore cercato in tutti i pezzi del logcat; `grep` direttamente sui file (niente SIGPIPE); controllo di B sul servizio che esce subito; `kmsg` datato nel fuso di Android, nessuna attesa su stdin senza fotografie, funziona anche fuori da git; sul tablet la registrazione è di 10 s.
- **Stato**: aggirato (le correzioni degli script sono risolte; i 10 s in QEMU restano un effetto noto dell'ambiente)
- **Regola per altri dispositivi**: i riquadri delle impostazioni rapide si toccano con `input tap` a pannello aperto, non con `cmd statusbar click-tile`.
- **Date**: 2026-12-04
- **Riferimenti**: e8d0063, 24f67f1, 9f17b9c, 103fd75, 9e65109, b2bf05e; app/scatola-nera/LEGGIMI.md, sezione "Prova"
- **Fonti**: git, leggimi

### STR-26 · Pagine di prova sul tablet: serve `http://localhost` (contesto sicuro), Chromium non apre `file://` da intent
- **Sintomo**: la fotocamera e il microfono del browser funzionano solo in contesto sicuro; Chromium sul tablet può chiedere comunque il permesso per localhost anche dopo `pm grant`; Chromium non apre `file://` da intent, quindi la pagina di prova apribile da file non è stata provata.
- **Dove**: tablet (Chromium nostro sul Chuwi) e browser desktop (Debian).
- **Causa**: restrizione dei browser (contesto sicuro); Chromium non apre `file://` da intent.
- **Soluzione**: lo script serve la pagina dal server, collega il tablet con `adb reverse`, dà i permessi con `pm grant` e apre Chromium su `http://localhost` (`pagina-microfono-tablet.sh`, script `pagina-fotocamera`).
- **Stato**: aggirato
- **Regola per altri dispositivi**: per provare fotocamera o microfono nel browser servire la pagina su `http://localhost` con `adb reverse` e dare i permessi con `pm grant`.
- **Date**: 2026-12-05
- **Riferimenti**: script/prove/pagina-fotocamera/LEGGIMI.md, sezioni "Come si usa" e "Limiti"; `script/prove/pagina-microfono-tablet.sh`; storia-piano.md: "Dopo la tredicesima sessione ... M5", "Esito A e B"
- **Fonti**: leggimi, storia

### STR-27 · Misure sul tablet interrotte (standby, adb caduto, file perso)
- **Sintomo**: M8: il tablet è andato in standby, "permesso negato", due varianti non registrate; M9 (20:55): adb caduto, l'utente è tornato a Debian e il file scaricato (in RAM) è andato perso; `SEQUENZA RETE: NO` solo perché fermata a mano.
- **Dove**: Chuwi Hi10 X1, `tablet-20`.
- **Causa**: tablet in standby / adb caduto.
- **Soluzione**: schermo tenuto acceso per le letture adb; prove non ripetute per quel passo.
- **Stato**: aggirato
- **Regola per altri dispositivi**: tenere acceso lo schermo durante le letture adb sul tablet; le misure lunghe devono girare sul tablet e scrivere su file (vedi anche la scheda `raccogli-wifi.sh`).
- **Date**: 2026-12-05
- **Riferimenti**: `log/sequenza-rete-tablet-2026-12-05-194204.log`; storia-piano.md: "Esito passo 3", "Binario M9"
- **Fonti**: storia

### STR-28 · Prova `SENSORI` NO con cinque VM insieme (log vuoto)
- **Sintomo**: `SENSORI` NO per log vuoto alla prima esecuzione con 5 VM insieme; SI alla seconda.
- **Dove**: server, QEMU.
- **Causa**: non trovata (era in corso con 5 VM insieme).
- **Soluzione**: nessuna; "da tenere d'occhio".
- **Stato**: aggirato
- **Date**: 2026-12-03
- **Riferimenti**: storia-piano.md: "Dove siamo (2026-12-03, sera)"
- **Fonti**: storia

### STR-29 · YASDE non si abbina a una VM
- **Sintomo**: YASDE non si abbina a una VM.
- **Dove**: tablet / server.
- **Causa**: non riportata.
- **Soluzione**: `scrcpy` 5.0.1 via tunnel ssh.
- **Stato**: aggirato
- **Date**: 2026-11-29
- **Riferimenti**: PIANO.md: Registro dei gate (1.5)
- **Fonti**: piano

### STR-30 · Canale di diagnosi via tethering USB non ha mandato nulla al server (prima sessione)
- **Sintomo**: dopo la prima sessione sul Chuwi al server non è arrivato nulla.
- **Dove**: Chuwi Hi10 X1, `tablet-1`.
- **Causa**: non trovata (da cercare nei registri `diag.log`, `stato.log`).
- **Soluzione**: registri letti dalla partizione `chuwi-log`; binario 2-I.
- **Stato**: aggirato
- **Date**: 2026-12-03
- **Riferimenti**: binario 2-I (`live/diagnosi/`); storia-piano.md: "Dopo la prima sessione sul Chuwi (2026-12-03)", "Passi" di 2-G/2-H/2-I
- **Fonti**: storia

### STR-31 · Due sessioni di Claude Code insieme sul server; tmux non attivo
- **Sintomo**: la sera del 2026-12-05 per alcuni minuti hanno girato due sessioni sul server: quella delle 21:11 era rimasta viva dopo la caduta della connessione ssh. tmux non era attivo.
- **Dove**: server.
- **Causa**: la sessione precedente non terminata dopo la caduta di ssh; mancava tmux.
- **Soluzione**: sessione vecchia chiusa su richiesta dell'utente; prima di lavorare controllare con `pgrep -a claude`; avviare Claude Code in `tmux new -s claude`.
- **Stato**: aggirato
- **Regola per altri dispositivi**: valida per l'ambiente di lavoro: usare tmux per non perdere la sessione.
- **Date**: 2026-12-05
- **Riferimenti**: `RELAZIONE-2026-12-05.md`, "Avvertenze per chi riprende"
- **Fonti**: documenti

### STR-32 · File di prova di VLC non trovato dall'utente
- **Sintomo**: il file di prova di VLC non è stato trovato dall'utente (VLC riproduce comunque un mp4 scaricato con Chromium).
- **Dove**: Chuwi Hi10 X1, sessione 7 (`tablet-10`).
- **Causa**: percorso del file non indicato bene nel foglio ("da indicare meglio").
- **Soluzione**: il foglio della sessione successiva indica il file di prova con il percorso.
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: storia-piano.md "Dove siamo (2026-12-04, sera)", "Dopo la settima sessione ..." (punto 3)
- **Fonti**: storia

### STR-33 · Blocco saltuario dell'emulatore Android all'avvio (`GLAsyncSwap` / `goldfish_sync`)
- **Sintomo**: avvio dell'emulatore bloccato: il 2026-11-27, su 8 avvii del riferimento, 6 riusciti in 18-20 s e 2 bloccati (uno subito dopo il riavvio del server). In analisi: 17 su 120 senza vincoli con `adb kill-server` prima di ogni avvio; una o più vCPU al 95-98% sull'host, le altre ferme (QEMU al 100% su un core); `adb` in stato `device` ma senza risposta. Nel guest: `rcu_preempt detected stalls` (processore 3), `WARNING` in `goldfish_sync_interrupt` (`goldfish_sync.c:408`), "Fence ... didn't signal in 3000 ms" di SurfaceFlinger, RCU stall, soft lockup con `RenderEngine` su `_raw_spin_lock_irqsave` in `goldfish_sync_send_guestcmd`. Rilanciando parte. Stesso blocco visto sul bersaglio `sdk_phone64_x86_64-aosp_current-userdebug` (riferimento del capitolo 0): 2 avvii su 8 il 2026-11-27; anche nel check del capitolo 0 (server riavviato alle 22:57) il primo tentativo è rimasto bloccato e il secondo è riuscito in 19 s; in un caso un processore virtuale risultava bloccato.
- **Dove**: emulatore di Android 36.3.10 (guest kernel 6.12.58-android16-6), server (host ibrido con 12 core P e 8 E, i5-13500T); `goldfish_sync`.; kernel 7.3 del server e KVM esaminati fra le cause possibili
- **Causa**: difetto di tempi (incastro, spinlock con interruzioni spente) nella funzione `GLAsyncSwap` dell'emulatore, che usa il driver `goldfish_sync`: una vCPU gira a vuoto in attesa di un lucchetto dentro quel driver (`serie-killadb/avvio-30.diag/logcat.txt` righe 13669 e 13881; `serie-kill-mix/avvio-04.diag/logcat.txt` righe 11992-12353). Difetto dell'emulatore, non del nostro codice. Chi tiene il lucchetto resta non spiegato (causa fine non trovata). Compare solo con `adb kill-server` e thread liberi su core P+E. Ipotesi iniziali errate e ritirate: "le vCPU che girano a vuoto stanno sempre su core P" (smentita da `kill-mix/avvio-02`, CPU 15 core E) e "`adb kill-server` non c'entra" (smentita da 0/64 contro 4/40, p = 0,02); core ibridi e kill-server cambiano la frequenza (da circa 14% a circa 2%) ma non sono la causa. Altro errore d'analisi corretto: la blocklist dei moduli vale anche per ueventd (vedi "Da altre aree").
- **Soluzione**: `script/avvia-emulatore.sh` avvia con `-feature -GLAsyncSwap`: 60/60 nella condizione peggiore contro 17/120 con la funzione accesa (p circa 0,001); verifica finale 40/40 a core liberi e 20/20 con lo script predefinito (`script/prove/avvii-di-fila.sh`). Rimedi intermedi (adb acceso prima: 0 blocchi su 64; vincolo a un solo tipo di core: 0 su 80) riducevano la frequenza ma con entrambi e funzione accesa il blocco è ricomparso (1/20, 0/40, 2/100). Misure: adb già attivo 24/24 e 40/40; riavviato a ogni avvio 36/40; con 2 vCPU 32/40; core misti 35/40; solo P 40/40; solo E 40/40. Per prudenza restano adb acceso prima e vincolo ai core veloci letti da `/sys/devices/cpu_core/cpus` (`EMULATORE_CPU=libero` lo toglie). Ogni avvio fallito salva le diagnosi in `avvia-emulatore-<data>.diag/`. Per le prove in QEMU normale quel driver non c'è; per prudenza `script/prove/avvio-qemu.sh` accende adb prima e vincola QEMU a un solo tipo di core. Prova ripetibile `script/prove/avvio-qemu.sh` che risponde AVVIO: SI/NO con diagnosi dei fallimenti. Tentativi precedenti con il solo vincolo ai core e adb acceso prima: 19/20, 40/40, 98/100 (non sufficienti). Gate 1.0 chiuso con f46f5c0. Una fonte storia (2026-11-27) riportava il problema ancora aperto: stato superato dal rimedio del 2026-11-28.
- **Stato**: risolto (la causa fine non è stata trovata; resta aperta la scheda sui registri mancanti degli avvii bloccati)
- **Regola per altri dispositivi**: spegnere `GLAsyncSwap` dell'emulatore se l'avvio si blocca; il difetto riguarda solo l'emulatore Android, non l'hardware reale; con CPU ibride (P/E) vincolare QEMU a un solo tipo di core è una precauzione. Nelle prove in VM un "no" a caso va ricondotto a una causa dell'emulatore prima di inseguire errori nostri (nota di metodo del gate 1.0); sugli host con core di due tipi il banco QEMU parte vincolato a un tipo solo (rimedio previsto in 1-B).
- **Date**: 2026-11-27 (sintomo), 2026-11-28 (fase 1.0, causa e rimedio)
- **Riferimenti**: 1.0-blocco-emulatore.md (sezioni 1-5, Aggiornamento conclusivo); `SERVER.md`, voci "Emulatore di AOSP" e "Blocco saltuario dell'emulatore"; `/media/CHUWI-ANDROID/log/indagine-1.0/`; QEMU issue 777 "Hang on Alder Lake with multiple cores" (somiglianza di sintomi); commit ec78f64, c3d8778, f46f5c0, 06bb9b8; `analisi/1.0-blocco-emulatore.md`; `script/avvia-emulatore.sh`; `script/prove/avvio-qemu.sh`; `log/avvii-di-fila-2026-11-28-1121.log`, `...-1147.log`; `log/indagine-1.0/serie-kill-noasync/`; PIANO.md: Capitolo 1 / 1.0, Registro dei gate (1.0, check finale cap. 0); storia-piano.md "Fasi 0.4 e 0.5 chiuse il 2026-11-27"
- **Fonti**: analisi, documenti, git, piano, storia

### STR-34 · `orologio-uscita-qemu.sh`: con verdetto SI l'ultima riga diceva `NO ()`
- **Sintomo**: a verdetto SI l'ultima riga stampata era `NO ()`.
- **Dove**: `script/prove/orologio-uscita-qemu.sh`.
- **Causa**: difetto dello script (la fonte non dà dettagli).
- **Soluzione**: corretto nel commit `ae99fa0`.
- **Stato**: risolto
- **Date**: 2026-12-05
- **Riferimenti**: `RELAZIONE-2026-12-05.md`, "Cose cambiate fuori dal binario M10"
- **Fonti**: documenti

### STR-35 · `grep -q` in pipeline con `pipefail` (SIGPIPE) negli script
- **Sintomo**: controlli che falliscono o risultano casuali negli script.
- **Dove**: server (script di prova e preparazione).
- **Causa**: `grep -q` chiude la pipe prima della fine e provoca SIGPIPE con `pipefail`.
- **Soluzione**: `grep` direttamente sui file, o senza `-q`, negli script. Riscontrato di nuovo in `script/prove/prova-cattura.sh` (overlay e crash di SystemUI, `grep -q` in pipeline): riscritto con `grep -c` su variabile/file; `script/prove/prova-qsb.sh` controllato, senza il difetto. Ancora in `avvio/crea-immagine.sh` (rilettura dell'etichetta `metadata_file` di debugfs) e in `app/browser/prepara-browser.sh` (`aapt2 dump badging | grep -q`): l'uscita si salva in una variabile e si cerca lì (2026-12-11, binario A12).
- **Stato**: risolto
- **Regola per altri dispositivi**: negli script con `pipefail` evitare `grep -q` in pipeline.
- **Date**: 2026-12-03 / 2026-12-04
- **Riferimenti**: ba35ba5, 103fd75, 35f5c49
- **Fonti**: git
- **Vedi anche**: SEN-08

### STR-36 · `raccogli-wifi.sh`: misure di velocità fragili e registri
- **Sintomo**: misura di velocità interrotta dalla caduta di adb; righe finali in un file temporaneo; i CDN rifiutavano la chiusura immediata.
- **Dove**: server verso tablet.
- **Causa**: caduta di adb; chiusura riapre il registro; CDN che rifiutano la chiusura subito.
- **Soluzione**: misura di velocità robusta alla caduta di adb che gira sul tablet in background e scrive il risultato in un file; la chiusura riapre il registro; misura con stdin di `nc` aperto; durate leggibili; shellcheck pulito; riepilogo a consumo più compatto, nota se `iw` non vede schede; tre fasi (com'è, Bluetooth spento, power save spento); `RACCOGLI_SOTTORETE`.
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: 21335a4, 6af05cf, f170b62, 3deec5e, 2085ddf, 089eadf, d126e12, ab5c01a, e564503, 00af6a4
- **Fonti**: git

### STR-37 · `analizza-fase.py` conta il dmesg dall'inizio del buffer in una fase interrotta
- **Sintomo**: in una fase interrotta lo script conta il dmesg dall'inizio del buffer (la raffica delle 18:18 compariva anche nella fase C).
- **Dove**: server (`raccogli-wifi.sh`).
- **Causa**: difetto di `analizza-fase.py`.
- **Soluzione**: filtro del dmesg per orario (commit f154d52, `PROVA ANALIZZA-FASE: SI`).
- **Stato**: risolto
- **Date**: 2026-12-04
- **Riferimenti**: commit f154d52; storia-piano.md: "Dove siamo (2026-12-04, 18:52)", "Esiti della notte"
- **Fonti**: storia

### STR-38 · `prova-tastiera-schermo`: lettura dello stato della tastiera a schermo e del volume
- **Sintomo**: la prova dava risultati sbagliati sullo stato della tastiera a schermo e sul tasto volume.
- **Dove**: QEMU.
- **Causa**: `mInputShown` è vero anche con la tastiera fisica; la prima pressione del tasto volume mostra solo la finestra.
- **Soluzione**: lo stato si legge da `mIsInputViewShown` di LatinIME; il tasto volume si verifica con due pressioni a distanza sulle righe Current di `dumpsys audio`.
- **Stato**: risolto
- **Regola per altri dispositivi**: lo stato della tastiera a schermo si legge da `mIsInputViewShown`, non da `mInputShown` (vero anche con la tastiera fisica).
- **Date**: 2026-12-04
- **Riferimenti**: 1bc1fd3, 9df6cd3
- **Fonti**: git

### STR-39 · `prova-finestre`: stato del display e `info_task` fragili
- **Sintomo**: non detto.
- **Dove**: QEMU.
- **Causa**: sottoshell e finestre figlie della scrivania.
- **Soluzione**: stato del display e `info_task` a prova di sottoshell e di finestre figlie della scrivania; controllo g2 con tastiera finta verificata.
- **Stato**: risolto
- **Date**: 2026-12-05
- **Riferimenti**: 7519290
- **Fonti**: git

### STR-40 · `giro-app.sh`: attività sbagliata, posizioni non valide
- **Sintomo**: lo script prendeva la finestra vecchia o posizioni di scorrimento non più valide.
- **Dove**: QEMU / tablet.
- **Causa**: `uiautomator` può leggere la finestra vecchia.
- **Soluzione**: lavoratore in un unico blocco; riconosce la nuova attività anche se `uiautomator` legge la finestra vecchia; scorrimento lento (le posizioni restano valide); `vai_home` controlla anche l'attività in primo piano.
- **Stato**: risolto
- **Regola per altri dispositivi**: `uiautomator` può leggere la finestra vecchia: riconoscere la nuova attività prima di toccare.
- **Date**: 2026-12-06
- **Riferimenti**: 5a2d0f7, 4a096a2, 540ae68, 4cacb80
- **Fonti**: git

### STR-41 · `giro-app.sh`: tre pacchetti nostri fuori elenco
- **Sintomo**: 3 pacchetti nostri fuori elenco.
- **Dove**: server.
- **Causa**: non trovata (3 pacchetti nostri fuori dall'elenco approvato).
- **Soluzione**: approvazione utente (commit `cb133c8`).
- **Stato**: risolto
- **Date**: 2026-12-06
- **Riferimenti**: PIANO.md: Registro dei gate (4-C)
- **Fonti**: piano

### STR-42 · Diagnostica: `grep` con `\b` rifiutato da toybox
- **Sintomo**: `grep` con `\b` non funzionava sul tablet (regex `\b` rifiutata).
- **Dove**: app Diagnostica / tablet; Hi10 Max (`amici-2`).
- **Causa**: toybox grep non supporta `\b`.
- **Soluzione**: grep portabile per toybox (niente `\b`); corretto su `binario-4-G2`, unito in main `1ef18ce`.
- **Stato**: risolto
- **Regola per altri dispositivi**: negli script da eseguire sul dispositivo usare solo costrutti portabili per toybox (niente `\b`).
- **Date**: 2026-12-06 / 2026-12-07
- **Riferimenti**: f93edbc, 806ed72, 1ef18ce; PIANO.md: Punto di ripresa
- **Fonti**: git, piano

### STR-43 · Diagnostica: filtro di riservatezza incompleto
- **Sintomo**: il filtro lasciava passare IP di rete locale, Tailscale/CGNAT e IPv6 globali.
- **Dove**: app Diagnostica / tablet.
- **Causa**: il filtro non copriva quegli indirizzi.
- **Soluzione**: il filtro nasconde anche IP di rete locale, Tailscale/CGNAT e IPv6 globali (le versioni a quattro numeri restano).
- **Stato**: risolto
- **Date**: 2026-12-06 / 2026-12-07
- **Riferimenti**: f93edbc, 806ed72
- **Fonti**: git

### STR-44 · Diagnostica: Wi-Fi spento dato per "funziona"
- **Sintomo**: Wi-Fi spento dato per "funziona".
- **Dove**: Hi10 Max (`amici-2`).
- **Causa**: non riportata.
- **Soluzione**: corretto su `binario-4-G2`; nota Wi-Fi/Bluetooth spenti ("spento: accenderlo e rifare il rapporto").
- **Stato**: risolto
- **Date**: 2026-12-06 / 2026-12-07
- **Riferimenti**: PIANO.md: Punto di ripresa; f93edbc, 806ed72
- **Fonti**: git, piano

### STR-45 · Diagnostica: assi y/z del sensore mancanti
- **Sintomo**: assi y/z del sensore mancanti nel rapporto.
- **Dove**: Hi10 Max (`amici-2`).
- **Causa**: non riportata.
- **Soluzione**: corretto su `binario-4-G2`; letti tutti i file `in_accel_*`.
- **Stato**: risolto
- **Date**: 2026-12-06 / 2026-12-07
- **Riferimenti**: PIANO.md: Punto di ripresa; f93edbc, 806ed72
- **Fonti**: git, piano

### STR-46 · `prova-live`: ammessa solo la `chuwi-log` della chiavetta
- **Sintomo**: la prova poteva montare una `chuwi-log` non della chiavetta.
- **Dove**: server.
- **Causa**: non trovata.
- **Soluzione**: ammessa solo la `chuwi-log` della chiavetta montata dalla scatola nera o dalla diagnosi.
- **Stato**: risolto
- **Date**: 2026-12-05
- **Riferimenti**: 07c36b3
- **Fonti**: git
- **Vedi anche**: LIV-16

### STR-47 · Diagnosi a distanza impossibile senza far spedire la chiavetta (tablet di un amico)
- **Sintomo**: dalla prova sul tablet di un amico a 700 km (Wi-Fi che non si attiva, rotazione invertita) non era possibile ottenere un registro senza farsi spedire la chiavetta. Variante LIV-04 (stesso problema): i registri sulla partizione `chuwi-log` della chiavetta `amici-1` (a 700 km) non erano recuperabili a distanza.
- **Dove**: tablet dell'amico (Chuwi Hi10 Max).; Chuwi Hi10 Max dell'amico
- **Causa**: assenza di uno strumento di diagnosi per utenti. Registri solo sulla partizione della chiavetta dell'amico.
- **Soluzione**: app "Diagnostica" (binario 4-G) e partizione `CHUWI-RAPPORTI`: mappa l'hardware, lo confronta con quello che Android ne ha fatto e scrive `RAPPORTO-<modello DMI>-<data>.zip` (Download di Android e, se c'è, la partizione FAT32 `chuwi-rapporti` della chiavetta, apribile da Windows), con `RAPPORTO.txt`, `riepilogo.txt`, `dati/` e `registri/`; componenti: Grafica, Schermo, Tocco, Wi-Fi, Bluetooth, Audio, Fotocamere, Sensori, Batteria, Sospensione, USB, Moduli del kernel e una riga `Altro: ...` per ogni dispositivo senza driver. Riservatezza: filtro `sanea` che toglie numeri di serie, SSID/BSSID, MAC (resta l'OUI), `fe80::`. Il rapporto hardware sta in Download, in una partizione FAT leggibile da Windows e con "Salva altrove"; l'amico ha poi mandato `rotazione-amici2.txt` e la scatola nera, letta il 2026-12-07. Vedi anche la scheda sulla partizione dei rapporti non visibile da Windows.
- **Stato**: risolto (la rotazione resta da capire: vedi "Rapporto Diagnostica insufficiente") (LIV-04 lo dava "aggirato")
- **Regola per altri dispositivi**: per diagnosticare un tablet a distanza serve uno strumento per l'utente (app Diagnostica con rapporto e filtro di riservatezza), non la spedizione del supporto. Per testare a distanza servono anche la scatola nera e un rapporto autonomo con partizione FAT leggibile da Windows.
- **Date**: 2026-12-06 (strumento); 2026-12-07 (lettura della scatola nera)
- **Riferimenti**: app/diagnostica/LEGGIMI.md, intestazione e sezioni "Contenuto del rapporto", "Riservatezza"; `app/diagnostica/`; PIANO.md: 4-G; storia-piano.md "2026-12-06, notte - prova dell'amico e app Diagnostica"
- **Fonti**: leggimi, piano, storia

### STR-48 · Script 0-C: lucchetto ereditato, ramo predefinito, ritentativi di rete
- **Sintomo**: lucchetto ereditato dai processi figli, ramo predefinito, ritentativi di rete, due avvisi shellcheck.
- **Dove**: server.
- **Causa**: errori nostri.
- **Soluzione**: corretti alla seconda consegna.
- **Stato**: risolto
- **Date**: 2026-11-27
- **Riferimenti**: `log/prova-0C/`; PIANO.md: Registro dei gate (0-C)
- **Fonti**: piano

### STR-49 · Misura sbagliata della sessione principale (scrcpy)
- **Sintomo**: "nessun fotogramma", registro di scrcpy non scritto.
- **Dove**: server.
- **Causa**: misura sbagliata della sessione principale.
- **Soluzione**: corretta dopo verifica.
- **Stato**: risolto
- **Date**: 2026-11-29
- **Riferimenti**: `script/prove/prova-scrcpy.sh`; PIANO.md: Registro dei gate (1.5 giudizio)
- **Fonti**: piano

### STR-50 · Falso NO di `moduli-automatici.sh` in enforcing
- **Sintomo**: falso NO.
- **Dove**: QEMU.
- **Causa**: non riportata.
- **Soluzione**: corretto.
- **Stato**: risolto
- **Date**: 2026-11-29
- **Riferimenti**: PIANO.md: Registro dei gate (1.5 gate)
- **Fonti**: piano

### STR-51 · Caso "nessun video" dopo il messaggio di vkms
- **Sintomo**: il caso aspettava il messaggio precedente a vkms (16/17).
- **Dove**: QEMU.
- **Causa**: il caso aspettava ancora il messaggio di prima di vkms.
- **Soluzione**: attesa corretta e resa più severa.
- **Stato**: risolto
- **Date**: 2026-11-29
- **Riferimenti**: PIANO.md: Registro dei gate (Check finale cap. 1)
- **Fonti**: piano

### STR-52 · Guest QEMU che va in sospensione
- **Sintomo**: con `QEMU_SVEGLIO=0` la nostra immagine dà NO per sospensione.
- **Dove**: QEMU.
- **Causa**: guest non tenuto sveglio.
- **Soluzione**: `QEMU_SVEGLIO` (guest tenuto sveglio).
- **Stato**: risolto
- **Date**: 2026-11-28
- **Riferimenti**: `script/prove/avvio-qemu.sh`; PIANO.md: Registro dei gate (1-B)
- **Fonti**: piano

### STR-53 · Prove audio dipendenti dalla scheda Loopback (mancante, occupata, ffmpeg in chiusura)
- **Sintomo**: `prova-microfono-voce` e `prova-pagina-microfono-qemu` NO (o ferme) per scheda Loopback mancante o ancora occupata dalla prova precedente ("un altro ffmpeg suona già su hw:Loopback"); ffmpeg del Loopback in chiusura; file di stato bloccato su `IN CORSO` (esito SI al secondo lancio); pagina-microfono e sequenza-rete aspettano che non ci sia nessuna VM accesa, inservibili con agenti in parallelo.
- **Dove**: server (QEMU).
- **Causa**: scheda Loopback mancante (non installata da `dopo-riavvio.sh`) e prove senza rilascio/attesa reciproca.
- **Soluzione**: scheda Loopback ora in `dopo-riavvio.sh`; `loopback-comune.sh` (la prova rilascia la scheda, chi parte aspetta fino a 60 s; stato mai più bloccato su `IN CORSO`; commit f154d52). Difetto aperto sulle prove che aspettano zero VM. `prova-microfono-browser.sh` e `prova-sequenza-rete-qemu.sh` non eseguite (solo `bash -n`). Prima della correzione (documenti, 2026-12-05) l'unico rimedio era rilanciare dopo un'attesa.
- **Stato**: risolto (resta aperta la limitazione delle prove con zero VM; per data la correzione f154d52 supera la relazione che dava il difetto non corretto)
- **Regola per altri dispositivi**: le prove che condividono una risorsa (scheda Loopback) devono rilasciarla e attenderla a vicenda.
- **Date**: 2026-12-05 / 2026-12-06
- **Riferimenti**: commit f154d52; `loopback-comune.sh`; `RELAZIONE-2026-12-05.md`, "Avvertenze per chi riprende" e "Punti aperti" 3; storia-piano.md: "Esiti della notte" (piccoli), "2026-12-06, mattina"
- **Fonti**: documenti, storia
- **Vedi anche**: AUD-20

### STR-54 · Prove lanciate insieme: lo script di sequenza non aspettava la fine di ogni prova
- **Sintomo**: il primo tentativo di rilancio delle prove (07:18 del 2026-12-06) è stato fermato: partivano diverse prove insieme, nessun esito valido.
- **Dove**: server, prove su `tablet-22`.
- **Causa**: lo script di sequenza non aspettava la fine di ogni prova.
- **Soluzione**: sequenza rifatta una alla volta (rilancio dalle 07:24 in `log/prove-tablet22/`).
- **Stato**: risolto
- **Regola per altri dispositivi**: le prove sullo stesso dispositivo vanno eseguite una alla volta.
- **Date**: 2026-12-06
- **Riferimenti**: `log/prove-tablet22/riepilogo.txt`; storia-piano.md: "Dove siamo (2026-12-06, 07:30)", "2026-12-06, mattina"
- **Fonti**: storia

### STR-55 · Altri errori di strumenti: comandi composti a mano, `coda-build.sh`, bytecode Python committato, trappola ERR
- **Sintomo**: tre errori nel comporre a mano i comandi di creazione dell'immagine e delle prove; `coda-build.sh` vuole il percorso assoluto dello script; bytecode Python committato per errore; la trappola ERR della prova sospensione scattava nei sottoprocessi.
- **Dove**: server.
- **Causa**: procedure manuali / errori degli script.
- **Soluzione**: `script/prepara-tablet.sh` (unico script che crea l'immagine e lancia le prove); commit 7f2f766 toglie il bytecode; script della prova sospensione corretto; annotazione sul percorso assoluto.
- **Stato**: risolto
- **Date**: 2026-12-04 / 2026-12-06
- **Riferimenti**: commit 7f2f766; storia-piano.md: "Dove siamo (2026-12-04, primo pomeriggio)", "Esito M3", "Esiti della notte", "2026-12-06, pomeriggio"
- **Fonti**: storia
- **Vedi anche**: SRV-12

### STR-56 · `sincronizza.sh` non toglieva da `aosp/vendor/chuwiandroid` le cartelle assenti dal ramo
- **Sintomo**: dopo aver compilato un ramo con `hal/riconoscimento/`, passando a un altro ramo la cartella `aosp/vendor/chuwiandroid/riconoscimento/` restava e rompeva la sepolicy della build successiva.
- **Dove**: `script/sincronizza.sh`, server.
- **Causa**: ogni destinazione era uno specchio (`rsync --delete`) solo del proprio contenuto; le cartelle intere assenti dal ramo non erano più la destinazione di nessuna coppia e nessuno le toccava.
- **Soluzione**: `sincronizza.sh` toglie ora le cartelle di primo livello di `aosp/vendor/chuwiandroid/` che il progetto non gestisce (`--prova` e `--verifica` le elencano come "ORFANA" e le contano come differenze). Di una cartella orfana si lascia sempre `prebuilt/` (Mesa, libcamera, Chromium, VLC: generati sul server, non in git).
- **Stato**: risolto
- **Date**: 2026-12-08
- **Riferimenti**: ramo `binario-sincronizza`; PIANO.md "Riconoscimento hardware: lavori D1-D6"
- **Fonti**: sessione
- **Vedi anche**: SEL-36, STR-55

### STR-57 · `prepara-tablet.sh` non copiava `super.img`: il collaudo sulla copia dei prodotti non partiva
- **Sintomo**: `script/prove/collaudo.sh` (e `avvio-qemu.sh`) sulla cartella `lavoro/<nome>/prodotti` si fermava con "non sembra una cartella di prodotti (mancano super.img o kernel)"; la sera dell'8 dicembre `super.img` è stato copiato a mano per `tablet-34`.
- **Dove**: `script/prepara-tablet.sh`, server.
- **Causa**: `FILE_PRODOTTI` non contiene `super.img` (le immagini della live non lo usano, ma il collaudo e il banco QEMU sì).
- **Soluzione**: `super.img` è ora un file facoltativo (`FILE_FACOLTATIVI`): copiato con `cp --reflink=auto --sparse=always` e incluso in `SHA256-prodotti.txt` se c'è; se manca, avviso nel registro e si prosegue (la build ne produce uno solo a fine riuscita, quindi con `FINITO OK` di norma c'è).
- **Stato**: risolto
- **Date**: 2026-12-08
- **Riferimenti**: ramo `binario-prepara-super`; `script/prove/collaudo.sh`
- **Fonti**: sessione
- **Vedi anche**: STR-55

### STR-58 · Prove automatiche dipendenti da Chromium dopo il passaggio a Firefox
- **Sintomo**: dopo la sostituzione di Chromium con Firefox (`org.mozilla.firefox`) nell'immagine, cinque prove del collaudo (`prova-microfono-browser`, `orologio-uscita-qemu`, `prova-pagina-microfono-qemu`, `prova-sequenza-rete-qemu`, `prova-pagina-fotocamera-qemu`) avrebbero fallito: cercano il pacchetto `org.chromium.chrome.stable` o usano opzioni di `chrome-command-line`. Inoltre `ricostruisci.sh` non scaricava l'APK di Firefox (`prepara-browser.sh` si ferma con "Firefox: APK non trovato") e `frammento-prodotto.mk`, con `prebuilt/` parziale, saltava il frammento in silenzio: immagine senza browser e senza WebView.
- **Dove**: `script/prove/collaudo.sh`, `script/ricostruisci.sh`, `app/browser/frammento-prodotto.mk`
- **Causa**: la rete anti-regressione non era stata adeguata al cambio di browser; la condizione del frammento non distingueva "prebuilt/ assente" da "prebuilt/ incompleto".
- **Soluzione**: le cinque prove sono in una sezione `chromium` del catalogo di `collaudo.sh`: fuori dal collaudo automatico (partono solo con `--solo`), descrizione "richiede Chromium installato a mano (adb install ChromePublic.apk) finché non adeguata a Firefox", fuori da tabella e conteggi; da adeguare a Firefox in seguito. `ricostruisci.sh` ha il passo `firefox-scarica` prima di `browser-prepara` (i passi di Chromium restano: servono al WebView). Il frammento dà `$(error ... esegui app/browser/prepara-browser.sh)` se esiste `prebuilt/Android.bp` ma mancano `Android.mk` o `Firefox.apk`; senza `prebuilt/` il comportamento non cambia (avviso).
- **Stato**: risolto (le prove sono state adeguate a Firefox il 2026-12-10: STR-59)
- **Date**: 2026-12-09
- **Riferimenti**: commit 37233e6..3823e8f; APP-33; STR-35
- **Fonti**: sessione

### STR-59 · Prove del browser su Firefox: permessi, autoplay, deviceId anonimi, audio MMAP, soglie del microfono
- **Sintomo**: le cinque prove del browser (STR-58) aprivano Chromium con `chrome-command-line` (`--use-fake-ui-for-media-stream`, `--autoplay-policy`) e non giravano più; con Firefox (GeckoView) non ci sono parametri di avvio. Adattandole sono usciti quattro comportamenti diversi: (1) senza permesso Firefox dà una fotocamera anonima con `deviceId` vuoto e `getUserMedia({deviceId: {exact: ""}})` fallisce con OverconstrainedError; la pagina di prova saltava la ricerca perché l'elenco non era vuoto; (2) la schermata "Welcome to Firefox" del primo avvio, se resta aperta, blocca `getUserMedia` (la prova scadeva senza errori); (3) Firefox suona con AAudio MMAP esclusivo (thread `AudioMmapOut_*`): AudioFlinger non ha una traccia del mixer né contatori di underrun, `analizza.py` cercava solo quelli e la prova non avrebbe scoperto una regressione della patch audio/0004 (il mixer non è nel percorso); (4) l'AGC e la riduzione del rumore di Firefox allontanano la registrazione dall'originale più di Chromium (voce sintetica 0,80, reale 0,85-0,89, contro 0,98-0,99 di `nulla` e `dir`), e le voci con il colpo iniettato a flusso aperto danno cali e perdite nelle vie con elaborazione.
- **Dove**: `script/prove/firefox-comune.sh` (nuovo), `prova-microfono-browser.sh`, `prova-pagina-fotocamera-qemu.sh`, `pagina-fotocamera/pagina-fotocamera.sh` e `pagina.html`, `pagina-microfono-tablet.sh`, `orologio-uscita-qemu.sh` e `orologio-uscita/analizza.py`, `microfono-browser/confronta.py`, `collaudo.sh`
- **Causa**: le prove erano scritte per Chromium; Firefox concede i permessi e l'autoplay solo con le sue preferenze.
- **Soluzione**: `firefox-comune.sh`: con adb root (userdebug) scrive `user.js` nel profilo (`/data/data/org.mozilla.firefox/files/mozilla/<casuale>.default`): `media.navigator.permission.disabled`, `permissions.default.camera` e `.microphone` = 1 (servono per avere gli id e i nomi veri dei dispositivi), `media.autoplay.default` e `blocking_policy` = 0, `block-webaudio` = false; se il profilo non c'è avvia Firefox una volta (`monkey`) e chiude le schermate di benvenuto; alla fine toglie `user.js` e le preferenze dal `prefs.js`. Il permesso Android resta a `pm grant`. `pagina.html` ignora le fotocamere con id vuoto (la scheda nasce dopo il primo flusso). `orologio-uscita-qemu.sh` costringe AAudio a passare dal mixer con `aaudio.mmap_policy=1` (dopo `adb root` controlla `id -u` = 0, altrimenti NO subito), `analizza.py` accetta più pid del browser (Firefox suona dal processo dei contenuti), controlla i frame per giro dei thread del mixer (≤ 1536) e dà NO se il browser resta in MMAP. `prova-microfono-browser.sh` passa a `confronta.py` `--corr-minima 0.65 --margine-corr 0.30` per le vie con l'elaborazione (cali, perdite, guadagno instabile invariati) e la via `nulla` ha soglie assolute (correlazione ≥ 0,90, perdite ≤ 3%) e di serie usa le voci `sint,reale,reale-lp` (le voci `*-colpo` solo con `--voci`). Le cinque prove tornano nel collaudo (sezione `auto`). `media.navigator.streams.fake` non si usa: darebbe flussi finti di Gecko e salterebbe l'HAL.
- **Stato**: risolto. Limiti: il permesso si dà solo su build userdebug con adb root; sul tablet in consegna (adb chiuso) il permesso al microfono e alla fotocamera si consente a mano; la qualità dell'elaborazione di Firefox (AGC, riduzione del rumore) resta giudizio dell'utente; `firefox_prefs_togli` cancella dal `prefs.js` anche valori di quelle preferenze messi a mano dall'utente.
- **Regola per altri dispositivi**: le prove automatiche del browser non devono dipendere dai parametri di avvio di un solo browser: i permessi si concedono dal profilo o dalle preferenze; senza permesso gli id dei dispositivi sono anonimi.
- **Date**: 2026-12-10
- **Riferimenti**: STR-58; AUD-19; FOT-23..26, FOT-38; ramo `binario-A10-prove-firefox`
- **Fonti**: sessione

### STR-60 · `prepara-tablet.sh` rifiutava di partire dentro `coda-build.sh`; `collaudo.sh --a-secco` dava NO per il gate 4.7
- **Sintomo**: (1) lanciato nello stesso job di `script/coda-build.sh`, `prepara-tablet.sh` usciva con "una build è in corso o in coda (build.lock occupato)": il lucchetto era del job stesso. (2) `collaudo.sh --a-secco` e `--copertura` davano `COPERTURA: NO (il gate 4.7 di PIANO.md manca nella tabella)`.
- **Dove**: `script/prepara-tablet.sh`, `script/coda-build.sh`, `script/prove/collaudo.sh`, `script/prove/collaudo-manuale.md`
- **Causa**: (1) il controllo guarda `build.lock` senza distinguere chi lo tiene. (2) `PIANO.md` ha dal 2026-12-08 la fase `### 4.7 Aspetto e personalizzazione`, ma la tabella dei gate di `collaudo.sh` e il file delle prove manuali arrivavano a 4.6 (31 gate).
- **Soluzione**: (1) `coda-build.sh` esporta `CHUWI_CODA_BUILD=<pid della coda>` (prepara-tablet controlla che il pid sia vivo) ai comandi del job; con quella variabile `prepara-tablet.sh` salta il controllo di `build.lock` (resta quello di `compila.lock`) e gira in primo piano, così il lucchetto resta tenuto fino alla fine delle prove (`--interno` esisteva già: è il lavoratore staccato, non c'entrava). (2) Gate 4.7 aggiunto alla tabella (coperto da `giro-app`), voce "Gate 4.7" in `collaudo-manuale.md` con la tabella rigenerata (32 gate). `--copertura` e `--a-secco` tornano SI.
- **Stato**: risolto
- **Date**: 2026-12-10
- **Riferimenti**: ramo `binario-A10-consegna`; STR-55; STR-57
- **Fonti**: sessione
- **Vedi anche**: LIV-26

### STR-61 · Prove del collaudo generale: quattro difetti degli strumenti emersi nel giro 6.1
- **Sintomo**: nel collaudo del 2026-12-10 11 prove davano NO per cause degli strumenti, non del sistema: (1) `collaudo.sh` dentro `coda-build.sh` aspettava per sempre il proprio `build.lock`; (2) `hal/schermo/prova-schermo.sh` non era eseguibile (modo 644) e `prova-menu.sh`/`prova-schermo.sh` volevano la cartella di lavoro gia' creata; (3) `moduli-automatici.sh` finiva con "errore imprevisto" (codice 141); (4) `prepara-tablet.sh` copia solo le immagini, quindi un collaudo lanciato sulla sua cartella `prodotti` dava NO a sensori, giro-app e altre (mancano `vendor/` e `installed-files*.txt`).
- **Dove**: `script/prove/collaudo.sh`, `hal/schermo/prova-schermo.sh`, `avvio/menu/prova-menu.sh`, `script/prove/moduli-automatici.sh`.
- **Causa**: (1) il controllo "nessuna build in corso" contava anche il lucchetto del job; (2) permessi e `[ -d ]` senza `mkdir`; (3) `seriale_dopo` faceva `ls | while ... break`: con circa 7000 registri in `log/`, `ls` riceve SIGPIPE e con `pipefail` + `set -e` lo script esce; (4) il collaudo vuole la cartella `out/target/product/<nome>`.
- **Soluzione**: (1) `in_coda()` come in `prepara-tablet.sh`: dentro `coda-build.sh` il `build.lock` non conta; (2) `chmod +x` e `mkdir -p`; (3) lettura con sostituzione di processo, senza pipe; (4) il collaudo si lancia su `aosp/out/target/product/chuwiandroid_x86_64`. Restano NO per cause diverse: `check-capitolo-1` (da un worktree il controllo "copie in uso" confronta con `main`; `1.3` rifiuta `init.moduli.rc` introdotto da AVV-17), `cicli-sospensione` (comandi del mixer diversi dopo la sospensione), `prova-primo-avvio` e `prova-finestre` (Firefox).
- **Stato**: risolto per i punti 1-4 (i NO restanti sono aperti e non riguardano SELinux)
- **Regola per altri dispositivi**: le prove lanciate da un ramo (worktree) devono usare gli script del ramo; un controllo "il server e' libero" deve riconoscere il lucchetto del job che lo lancia.
- **Date**: 2026-12-11
- **Riferimenti**: STR-60, SEL-44
- **Fonti**: registro, prova

### STR-62 · `prova-microfono-browser` instabile in QEMU (voce reale con Firefox)
- **Sintomo**: sull'immagine R-A11 (2026-12-11), quattro giri di `script/prove/prova-microfono-browser.sh` danno esiti diversi: NO (reale-lp: guadagno instabile, +3,1 dB di deviazione), NO (reale-lp: 4 cali contro 0), NO (reale: guadagno instabile, +3,1 dB), SI. Le altre prove del microfono (`prova-microfono`, `prova-microfono-voce`, `prova-pagina-microfono-qemu`) restano SI.
- **Dove**: `script/prove/prova-microfono-browser.sh`, voci "reale" e "reale-lp" (voce parlata dalla scheda Loopback, AGC di Firefox).
- **Causa**: non accertata. Nei giri falliti non era stato salvato il dump della policy; per lo stesso build, in `prova-microfono` (stessa scheda HDA duplex) gli ingressi disponibili sono solo Built-In Mic più i tre sempre presenti (Telephony Rx, Remote Submix In, FM Tuner): nessun Wired Headset Mic né USB, perché in quelle VM non c'e' ne' xhci ne' eventi jack. La prova ora salva `audio-policy-finale.txt` per i prossimi giri. Ipotesi: la misura sul guadagno (soglie di correlazione allargate il 2026-12-10 per l'AGC di Firefox) e la voce in tempo reale sulla Loopback del server sono sensibili al carico della macchina.
- **Confronto del binario A12** (2026-12-11, 4 giri di `prova-microfono-browser.sh` a build, log in `log/a12/<A|B|C>/`; voci sint, reale, reale-lp; tutte le altre prove audio SI: prova-audio con e senza microfono, prova-jack, prova-usb): A = nostra build con le correzioni e il ramo audio di R-A11: NO, NO, NO, SI (giri 1-4; i tre NO su "guadagno instabile", +3,1 dB, voce reale). B = ramo audio di R-A11 tolto (policy primary, include usb, overlay `config_useDevInputEventForAudioJack`, flag aconfig, patch 0006 e anche `hal/audio/manifest/usb.xml`, senza il quale audioserver aspetta per sempre `IModule/usb` e la VM non completa l'avvio): SI, SI, SI, SI. C = come A ma con la sola `primary_audio_policy_configuration.xml` di d074699 (niente porte e rotte "Wired Headset", "Wired Headset Mic"): NO (sint, +4,1 dB, valore anomalo), SI, SI, SI. La misura che decide e' `guad_std_dB` di "tutto" meno quella di "nulla" (soglia 3 dB): sulla voce reale "tutto" vale 3,6 / 3,8 / 3,6 / 3,2 in A, 3,1 / 3,0 / 2,7 / 3,1 in B, 3,6 / 3,2 / 3,2 / 2,9 in C; in sint 3,0-3,4 in A, 2,7-3,1 in B. Quindi la prova non e' instabile per caso: con il ramo audio di R-A11 la variazione di guadagno dell'AGC di Firefox sale di circa 0,5 dB e supera la soglia, senza il ramo resta sotto. La causa e' nella policy primary di R-A11 (porte e rotte cuffie): togliendola da sola si recupera in parte (C), il resto non e' stato separato (con le cuffie nella policy serve la patch 0006, quindi gli altri pezzi non si isolano senza ricompilare l'HAL). Nessuna differenza di profili o di audio flinger trovata nei dump di `audio-policy-finale.txt` oltre alle porte aggiunte. Con 4 giri per build la differenza tra A e C non e' statisticamente solida.
- **Verifica del flusso di cattura e giri ripetuti** (binario A12, secondo passo; `prova-microfono-browser.sh` salva ora `audio-flinger-in-registrazione-N.txt` e `audio-policy-in-registrazione-N.txt` a ~5 s e ~20 s dall'inizio della registrazione, log in `log/a12/Adump` e `log/a12/Bdump`): durante la registrazione di Firefox il flusso e' IDENTICO con e senza il ramo audio di R-A11: stesso ingresso (`primary input`, flag AUDIO_INPUT_FLAG_NONE, niente MMAP ne' FAST), PCM 16 bit, 48000 Hz, stereo (maschera 0xc), HAL frame count 1024 (buffer 4096 byte), client float mono a 48000 Hz (nessun ricampionamento), dispositivo Built-In Mic `@:bottom`, sorgente VOICE_RECOGNITION, stessi I/O handle e Port ID; statistiche di timestamp e di lettura dell'HAL dello stesso ordine (jitter 2,0-3,4 ms). Giri ulteriori (2 per build): build A: SI, SI; build B (senza il ramo R-A11): NO (reale, +3,3 dB), NO (reale-lp, +3,1 dB). Totale: con il ramo R-A11 3 SI su 6, senza 4 SI su 6, con la sola policy primary di d074699 3 su 4: nessuna differenza significativa. Conclusione: il ramo audio di R-A11 NON cambia la cattura del microfono interno; il primo confronto (1/4 contro 4/4) era rumore: `guad_std_dB` della via "tutto" (AGC di Firefox) oscilla fra 2,7 e 3,8 dB, attorno alla soglia di 3 dB sopra "nulla", con qualunque build.
- **Soluzione** (taratura della soglia, 2026-12-11): `GUAD_MARGINE_DB` in `script/prove/microfono-browser/confronta.py` da 3 a 5 dB. Dati: differenza `guad_std_dB` "tutto" meno "nulla" su 83 misure di build sane (Firefox, voci sint, reale, reale-lp, giri del 10-11 dicembre, A/B/C/Adump/Bdump, senza le voci col colpo iniettato): media 2,2 dB, deviazione 0,56, minimo 0,9, massimo 4,2 (un solo valore sopra 3,6). Guasto vero misurabile con questa grandezza: il colpo d'apertura grezzo (prove del 5 dicembre, prima del filtro nell'HAL, `log/prova-microfono-browser-2026-12-05-112354/colpo-grezzo`): differenza 18,9 dB (correlazione -0,01, perdite 54%). Il caso sint con perdite 8,4% (`2026-12-05-103329`) non lo scopre il margine del guadagno (differenza circa -83, perche' "nulla" era rotta): lo scoprono la correlazione, le perdite e le soglie assolute di "nulla" (perdite 17,6%). La voce reale-colpo (differenza 15,9-17,0 dB) e' riportata solo per confronto: il colpo e' iniettato a flusso aperto e per costruzione resta NO, non e' un guasto del sistema. Le due fasce non si sovrappongono: 4,2 contro 18,9 (solo guasti veri). Soglia 5,0 = massimo sano + 0,8 dB (circa media + 5 sigma). Invariate le soglie assolute della via "nulla" (correlazione 0,90, perdite 3%) e tutte le altre del verdetto. Prova di chiusura: 4 giri consecutivi sulla build attuale con la nuova soglia, tutti SI (`log/a12/S`; differenze 1,2-3,6 dB). Limite noto della taratura: un guasto parziale che alzi la differenza solo tra 4,2 e 5 dB (sopra il massimo sano, sotto il margine) NON viene scoperto da questa misura; si affida alle altre (correlazione, perdite, cali, livello compresso).
- **Stato**: risolto (la causa non era R-A11: soglia dentro il rumore dell'AGC di Firefox in QEMU)
- **Date**: 2026-12-11
- **Riferimenti**: AUD-19; PIANO.md R-A10 punto 1
- **Fonti**: prove QEMU (`log/A11-job7.log`, `log/A11-job8.log`)

## Altro

### ALT-01 · Difetti di terzi trovati (AOSP, drm_hwcomposer, libcamera, systemd, Raspberry Vanilla)
- **Sintomo**: registro dei difetti di terzi (sintomi non detti nel messaggio).
- **Dove**: AOSP, drm_hwcomposer, libcamera, systemd, Raspberry Vanilla
- **Causa**: non trovata nel messaggio (il dettaglio è nel documento analisi).
- **Soluzione**: registro dei difetti di terzi trovati, in `analisi/`.
- **Stato**: aperto (registro)
- **Date**: 2026-12-06
- **Riferimenti**: 0132a6b
- **Fonti**: git

### ALT-02 · Chiavetta USB di dati non provata sul tablet
- **Sintomo**: la chiavetta USB di dati è fra le cose ancora da provare sul tablet.
- **Dove**: Chuwi Hi10 X1.
- **Causa**: non applicabile (prova non fatta).
- **Soluzione**: nessuna
- **Stato**: aperto
- **Date**: 2026-12-06
- **Riferimenti**: `USO.md`, sezione 7
- **Fonti**: documenti
## Regole generali per altri dispositivi

Queste regole sono le lezioni del catalogo che valgono oltre il Chuwi: servono a decidere, per un dispositivo x86_64 nuovo, che cosa va riconosciuto all'avvio (GPU, pannello, chassis, schede di rete, codec audio, sensori) e che cosa va solo provato o dichiarato come limite. Ogni regola rimanda ai codici delle schede che la sostengono; dove le schede sono ancora aperte o non provate sull'hardware vero lo si dice con "da verificare".

### Rilevamento all'avvio e scelta dell'hardware

- Una sola immagine per tutti i computer x86_64 richiede il riconoscimento dell'hardware all'avvio (produttore della GPU, tipo di chassis, DMI, modalias); sugli altri dispositivi si arriva fin dove arrivano i componenti generici. (COM-01, COM-02)
- Ogni correzione emersa dal primo avvio deve essere generica oppure, se riguarda un solo modello, isolata e dichiarata come tale; quando i dati dichiarati dall'hardware non bastano si offre un parametro di riga di comando, non un file per modello (rotazione, tastiera, matrice dei sensori, driver Vulkan). (AVV-11, TOC-07, TOC-20, SEN-03, GRA-17)
- I servizi di avvio che devono scegliere in base all'hardware (scheda grafica, densità, tastiera) girano in `init` prima dello zygote e scrivono l'esito in proprietà `vendor.*`; gli schermi collegati dopo l'avvio usano il valore scelto per il primario solo se interni. (TOC-08, GRA-25, TOC-18)
- Per gli esiti dei servizi di avvio usare proprietà leggibili dalla shell, non il logcat, perché logd perde i messaggi dei primi secondi. (AVV-04, AUD-13)

### Avvio, firmware UEFI e immagine live

- Spegnere Secure Boot su ogni dispositivo e verificare che il firmware sia UEFI x86_64. (AVV-06)
- Tenere a portata una tastiera USB (il menu di avvio, visibile 5 s con due voci, non risponde al tocco: serve per "Installa" e per i parametri; senza tastiera parte da sola la live) e conoscere il tasto del menu di avvio del produttore (Chuwi: F7). (AVV-05)
- Il disco di avvio è ritrovato tramite `boot_part_uuid` solo se è mmc, nvme o scsi (non virtio-blk). (AVV-13)
- Per avviare in permissive usare gli strumenti che sostituiscono `androidboot.selinux`: Android legge solo il primo parametro, l'override sostituisce e non aggiunge. (AVV-07)
- La live non A/B non dichiara l'HAL `boot` (muore senza `misc` e slot); non esiste una descrizione AOSP per un PC fisico, quindi si parte dai device virtuali di riferimento e si dichiarano solo gli HAL necessari. (AVV-03, CMP-09)
- Il fuso orario di fabbrica va impostato nell'immagine (`persist.sys.timezone`), perché la live riparte da capo a ogni avvio e la maschera di primo avvio è spenta. (AVV-02, AVV-08)
- Scegliere RAM o chiavetta anche dalla velocità di lettura della chiavetta, non solo dalla memoria: con una chiavetta o una porta lente (~40 MB/s) la copia in RAM di 3 GB costa più di un minuto; misurare con una lettura breve in O_DIRECT (o con fadvise) per non sporcare la page cache. (LIV-24)
- Con `quiet` sulla riga di comando le prove che leggono la seriale devono aggiungere `loglevel=7` dopo; dimensionare `log_buf_len` (16M) perché i registri coprano tutto l'avvio, e tenere a schermo solo poche righe di avanzamento. (AVV-16)
- Non accendere `parallel_ueventd_main_loop` senza provare che i nodi `/dev/dri` compaiano su ogni GPU (in QEMU con bochs restava vuota e Android non partiva); i moduli lenti o con timeout (ISH) vanno fuori dal coldboot con blocklist più caricamento esplicito in background subito dopo (`on init`, prima dell'HAL che li cerca). (AVV-17)
- Il modo "in RAM" richiede circa 5 GB di memoria (il firmware da solo pesa 3,1 GB); sotto usare "dalla chiavetta". (LIV-06)
- Nella live `/data` sta in RAM e parte vuota: dati, app e impostazioni spariscono allo spegnimento e i file di prova vanno ricopiati a ogni avvio; la persistenza richiede la versione installabile. (LIV-05, LIV-22)
- Perché vold veda i dischi USB rimovibili serve in fstab una voce `voldmanaged=usb:auto` (vale per ogni controller USB, non per NVMe, SATA, eMMC/SD); le app diverse dal file manager non vedono i volumi non adottabili e il disco di avvio compare fra i dischi di vold. (LIV-18, LIV-10, LIV-09)
- NTFS, ext4 e F2FS esterni non sono montabili da vold e lo slot microSD su bus MMC non è coperto (rischio di catturare l'eMMC). (LIV-08)
- Per scrivere la chiavetta dal server usare le porte USB 2: la USB 3 "2-9" la fa cadere. (LIV-02)
- La partizione di riserva dei registri si cerca solo sul disco di avvio, mai su altri dischi, ed è abbastanza grande per un logcat (512 MiB). (LIV-16, STR-46, LIV-15)

### Kernel, moduli e firmware

- Su ogni kernel mainline impostare `sys.use_memfd=true` (prima dello zygote, in `on early-init`) e `policycap memfd_class` nella policy vendor, perché `/dev/ashmem` non esiste più. (KER-04)
- Con un kernel mainline recente accendere `CONFIG_CPUSETS_V1` (con CGROUP_SCHED, BLK_CGROUP, MEMCG) e non usare `cgroup_no_v1=`, perché i cgroup v1 sono spenti di default. (KER-05)
- Le tre patch di compatibilità (drm render node, cgroup v1/`CAP_SYS_NICE`, PSI a 1 s) valgono per ogni kernel mainline usato con Android; confrontare i registri con lo stesso sistema sul kernel 6.12 di AOSP separa gli errori propri del nuovo kernel da quelli noti. (KER-25, KER-01)
- Le funzioni dei soli kernel Android (incfs, fuse-bpf, dm-user, xt_quota2, statistiche per app) mancano nel mainline: non impediscono l'avvio ma spengono funzioni secondarie (niente A/B virtuale, `ro.incremental.enable=false`); l'avviso "kernel non LTS" di Android 17 è innocuo. (KER-16, KER-17)
- Per eBPF servono `BPF_JIT`, `BPF_UNPRIV_DEFAULT_OFF` scrivibile (`unprivileged_bpf_disabled` non deve essere "1") e BTF: se `netbpfload` fallisce l'avvio si ferma su `bpf.progs_loaded` e non c'è rete. (KER-08)
- Elencare esplicitamente i devices di binderfs (`binder,hwbinder,vndbinder`) e usare il driver Binder in C, non quello in Rust. (KER-07)
- La stringa di versione del kernel deve avere tre numeri (`7.3.0-...`) per i controlli VINTF. (KER-09)
- I kernel di distro vanno riconfigurati con SELinux come LSM principale e senza apparmor, altrimenti `init` non carica la policy. (KER-10)
- Se il kernel in uso non espone la sua configurazione (niente `/boot/config` né `/proc/config.gz`), ricostruirla da quella della distro con `make olddefconfig` e verificarla confrontando l'elenco dei moduli. (KER-15)
- Moduli e firmware devono essere non compressi (`CONFIG_MODULE_COMPRESS_NONE=y`), perché init, ueventd e libmodprobe non decomprimono. (KER-06, KER-14)
- Il firmware va in `/vendor/firmware` non compresso, con `firmware_class.path=/vendor/firmware` nella riga di comando del kernel; nel pacchetto escludere i file già installati da AOSP, una sola copia per `regulatory.db`, e ricordare che i file con spazi nel nome sono stati esclusi. (KER-14, KER-27, WIF-06, WIF-05)
- I moduli caricati per modalias vanno in `/vendor/lib/modules` (o `/odm`), con `modalias_handling enabled` in `/vendor/etc/ueventd.rc`; ciò che serve a montare le partizioni resta built-in; la blocklist vale anche per il caricamento per modalias. (KER-12, KER-32)
- Non copiare dagli esempi vecchi il percorso `/vendor/ueventd.rc`: ueventd di Android 17 legge solo `/vendor/etc/ueventd.rc` (e `/odm/etc/ueventd.rc` è un file solo). (KER-13, AVV-15)
- Su Android non c'è modprobe (`request_module` fallisce): ogni driver che chiede altri moduli (`iwlwifi`, `brcmfmac`, codec HDA) va coperto da una riga `softdep` con `pre:`/`post:` per nome di driver, oppure reso fisso nel kernel. I casi lasciati scoperti (mt76/Airoha, ipw2200, protocolli Bluetooth) sono una scelta consapevole da rivedere se un dispositivo li richiede. (KER-21, KER-22, KER-19, AUD-10)
- I moduli non legati a un dispositivo (filesystem, netfilter, crypto, `cfg80211`, `ccm`, `bluetooth`) non si caricano da soli: vanno caricati esplicitamente all'avvio o resi fissi. (KER-18)
- I filesystem usati da vold (FAT, exFAT) vanno resi disponibili senza moduli caricabili al volo, e il set di caratteri predefinito di FAT non deve richiedere un modulo. (KER-23, KER-24)
- Provare l'ordine di caricamento dei moduli su ogni hardware (per esempio input prima di i2c): ueventd carica in modo sincrono e dipende da `modules.softdep` corretti (da verificare, nessuna misura). (AVV-01)
- Dopo ogni kernel nuovo controllare che gli alias di depmod con trattini non producano "not in dependency file" (da verificare). (KER-02)
- Su AMD il generatore di numeri casuali va fisso nel kernel (`CRYPTO_DEV_CCP_DD=y`). (KER-26)

### Grafica (scelta del driver per GPU)

- Non fidarsi che i nodi DRM esistano appena la scheda compare in sysfs: aspettare `/dev/dri/cardN` e `renderD*`, ripetere la verifica Vulkan prima di ripiegare sul software e, se si ripiega, dirlo in modo ben visibile nei registri restando comunque utilizzabili. (GRA-28, GRA-30)
- La lettura degli attributi dei connettori subito dopo il boot può essere negata finché ueventd non ha dato le etichette: leggere lo stato con le ioctl DRM sul nodo `/dev/dri/cardN` (nessuna etichetta sysfs necessaria); sysfs solo come ripiego, con tentativi e scadenza breve (1 s per scheda). (GRA-29, SEL-38)
- La scelta del driver Vulkan per produttore (Intel, AMD, Nvidia) letto all'avvio è l'unica scelta necessaria (EGL, gralloc e hwcomposer sono fissi); il loader di Android carica un solo driver `vulkan.<nome>.so`. (GRA-13)
- Con una GPU senza Vulkan, vecchia o sconosciuta, il comportamento atteso è il ripiego software lento, non un errore; per forzare il driver in diagnosi usare `androidboot.hardware.vulkan=<intel|radeon|nouveau|pastel>`. (GRA-17)
- I numeri `cardN` non sono stabili (la scheda del firmware può sparire): impostare `vendor.hwc.drm.device` in `on init`, prima dell'avvio del compositore, che la legge una sola volta; senza, resta "headless". (GRA-25, AVV-12)
- Con più schede DRM (iGPU più dGPU, simpledrm più GPU) scegliere quella che ha il monitor e passarla a hwcomposer, minigbm e SurfaceFlinger. (GRA-26)
- Ogni nuovo driver DRM va coperto in minigbm (backend nativo o dumb lineare), altrimenti l'allocazione fallisce; per driver sconosciuti o senza nodo di rendering si ripiega sul backend lineare generico. (GRA-21)
- Schede e driver con piani privi di ABGR8888 (virtio-gpu, bochs, simpledrm) richiedono la patch a drm_hwcomposer con copia e scambio R/B, perché uno schermo di base con solo XRGB8888 non mostra il framebuffer di SurfaceFlinger. (GRA-22)
- Se non c'è alcun nodo DRM si carica `vkms` come ripiego (kernel con `CONFIG_DRM_VKMS=m`); con `vkms` il servizio di scelta dello schermo non vede nulla (densità 160, orientamento 0). (GRA-27, TOC-08)
- I nodi sysfs della retroilluminazione vanno resi scrivibili all'utente `system` di drm_hwcomposer con regole ueventd generiche, non per modello; un errore di scrittura della luminosità non deve scartare il fotogramma. (GRA-24)
- L'HAL luci di AOSP non scrive su sysfs: serve un HAL che scelga a runtime il nodo `/sys/class/backlight/*` (tipo `firmware`, poi `platform`, poi `raw`) e non pubblicizzi la luce se non c'è. (TOC-12, TOC-19)
- Su amdgpu i buffer letti dalla CPU vanno in GTT con cache (altrimenti lettura lentissima); lo stesso vale per altri backend lineari con schede dedicate (nouveau). (GRA-20)
- Con driver Vulkan diversi da ANV (RADV, e NVK da provare) disattivare l'allocazione differita della swapchain di ANGLE (`debug.angle.feature_overrides_disabled=supportsSwapchainMaintenance1`), che vale per ogni driver; toglierla solo dopo aver verificato il bind della memoria nulla. (GRA-15, GRA-11)
- Il gralloc di minigbm (gralloc0) vale per tutte le schede, Intel recenti comprese, perché Mesa fuori da AOSP ha bisogno di un gralloc interrogabile per modifier, offset e stride; ogni modifica ai buffer grafici va riprovata anche su AMD, virtio e software. (GRA-23)
- In VM con grafica Intel passata usare un kernel senza PXP (nella VM il MEI manca); un banco con la stessa scheda Intel riproduce i difetti del tablet senza tornare sul tablet. (GRA-16, KER-28, SRV-07)
- Nvidia: solo NVK (nessun driver proprietario per Android x86), bene dalle serie recenti; da Turing in poi servono i file GSP nell'immagine; supporto mai verificato su scheda vera. (GRA-01)
- I driver Vulkan di Mesa (ANV, RADV, NVK) non hanno `Android.bp` in AOSP (solo lavapipe e gfxstream): vanno compilati fuori albero e mantenuti a ogni rilascio di Mesa. (GRA-12)

### Schermo, tocco e finestre

- Un pannello verticale di natura montato su un tablet orizzontale: se il kernel non dichiara l'orientamento o dichiara "Normal" su un pannello interno verticale, il ripiego è 90 gradi; il verso 90/270 non si ricava dai dati dichiarati, per altri montaggi usare `androidboot.chuwi.rotazione=0|90|180|270` o `video=<connettore>:panel_orientation=...`. (TOC-15, TOC-07)
- Il tocco deve seguire la rotazione di installazione del display per ogni touchscreen diretto (USB HID, I2C-HID, Goodix, Silead, ISH), senza file IDC per modello. (TOC-16)
- Un monitor touch USB collegato a una macchina con pannello proprio va assegnato con `touch.displayId` o con l'associazione di porta; il touchscreen interno va associato al display interno. (TOC-17)
- Un touchscreen USB interno standard è gestito dai driver generici `usbhid` e `hid-multitouch`; con hub e monitor esterni può sparire dal bus (alimentazione): provare il tocco senza hub e monitor, o con un hub alimentato, e prima di attribuire un dispositivo USB al tablet verificare quali spariscono scollegando le periferiche. (TOC-02, TOC-28)
- La densità decide per le app telefono, tablet o desktop: calcolarla dai dati dichiarati dall'hardware (EDID e pannello) senza valori per modello, impostarla una sola volta prima dello zygote e restare chiaramente sopra 600 dp (senza `ro.sf.lcd_density` si cade a 160 e taskbar e desktop spariscono). (TOC-18, TOC-15)
- Impostare le proprietà `persist.*` in `on load_persist_props_action`, non prima, altrimenti `/data` le sovrascrive. (TOC-06)
- Con il desktop windowing di Android 17 serve la feature `android.software.freeform_window_management` in `/vendor/etc/permissions/`, altrimenti SystemUI va in crash loop. (TOC-27, TOC-05)

### Tastiere, mouse e convertibili

- Sui tablet (chassis 30/32) la tastiera a schermo si nasconde perché la porta i8042 conta come tastiera fisica alfabetica: la i8042 non va scollegata (porta anche tasti di sistema, per esempio il volume) ma ridotta ai soli tasti di sistema; i portatili restano com'erano. (TOC-20, TOC-21)
- Sui convertibili (chassis 31) la tastiera non si tocca, ma si segue `SW_TABLET_MODE` staccando e riattaccando la tastiera interna e non contando i dispositivi interni per le finestre; per un convertibile senza tastiera vera si forza `androidboot.chuwi.tastiera=schermo`, per un tablet con tastiera vera su PS/2 `=fisica`. (TOC-22, TOC-20)
- Un PC con tastiera e mouse semplice (senza touchpad) ricade nel caso "tablet" del desktop windowing salvo la patch che conta anche `SOURCE_MOUSE`; il ritorno a tutto schermo aspetta 1,5 s per assorbire le riconnessioni Bluetooth (prova sul Chuwi ancora da fare). (TOC-25, TOC-26)
- La pressione lunga del tasto di accensione apre l'assistente (predefinito AOSP): un overlay la porta al menu di spegnimento. (BAT-10)

### Rete: Wi-Fi

- Con driver Wi-Fi che non dichiarano `NL80211_IFTYPE_P2P_DEVICE` (molte Realtek, MediaTek, Qualcomm) il P2P va inizializzato solo su un'interfaccia `p2p-dev-*`, mai sulla stazione; il Wi-Fi normale deve accendersi comunque. (WIF-13)
- Con una sola radio rifiutare le Beacon Request 802.11k attive e allungare gli intervalli di scansione da collegati: le scansioni fuori canale sono la prima causa da escludere nelle cadute; il codice paese non è da sospettare sulle schede con LAR; gli overlay Wi-Fi devono avere `targetName`, altrimenti idmap2 non applica nulla. (WIF-01)
- I driver Wi-Fi a due livelli (`iwlwifi` con `iwlmvm`/`iwlmld`/`iwldvm`, `brcmfmac` con il modulo del fornitore) non creano `wlan0` senza una riga `softdep ... post:`; una prova in QEMU con scheda simulata non vede il difetto. (WIF-11, STR-11)
- `cfg80211` va caricato all'avvio anche senza scheda (il framework apre `nl80211` una sola volta alla partenza di system_server) e `ccm` prima del Wi-Fi, altrimenti WPA2 non parte ("key addition failed"). (WIF-09, WIF-12)
- Non dichiarare il servizio `wifi` con la sola libreria di ripiego: serve una libreria vendor vera, e la libreria generica `libwifi-hal-desktop` va bene per qualunque scheda nl80211 (Intel, Realtek, MediaTek, Atheros, Broadcom). (WIF-10)
- Un chip Wi-Fi senza firmware in `/vendor/firmware` non produce nessuna interfaccia: il firmware va aggiunto al pacchetto del componente moduli. (WIF-04)
- Con l'HAL generico le funzioni di chip (gscan, RTT, NAN) sono "non supportate" (messaggio normale) e il SoftAP non riceve il country code. (WIF-03, WIF-02)
- Falsi allarmi da non inseguire: con Ethernet attivo il Wi-Fi non si collega da solo (comportamento standard), e il kernel chiama sempre `wlanN` le interfacce nl80211. (WIF-08, WIF-07)
- WoWLAN spento di serie: il risveglio dalla rete dipende dal firmware e su alcune schede (rtw89 8851BE) blocca ogni sospensione; Android si ricollega da solo al risveglio. (WIF-14, SOS-08)

### Rete: Bluetooth

- In AOSP servono le proprietà `bluetooth.profile.<profilo>.enabled` per ogni profilo da usare (HID host, A2DP source, AVRCP target, battery, GATT): l'abbinamento riesce anche con i profili spenti, quindi vanno controllati nel dumpsys. (BLU-08)
- Il microfono Bluetooth classico (HFP) è un canale voce mono di qualità telefonica: aprirlo fa crollare la qualità di ascolto; in AOSP HFP dipende dalla telefonia, richiede proprietà e porte SCO nell'HAL audio e nella policy, e per le registrazioni normali Android non passa al microfono Bluetooth. (BLU-04, BLU-01, BLU-03)
- Per LE Audio il controller deve avere le funzioni isocrone (CIS/ISO): leggere i bit con `hcitool cmd 0x08 0x0003`. (BLU-05)
- Il firmware Bluetooth lo carica il kernel dal pacchetto firmware in `/vendor/firmware`; i driver restano a carico di ueventd per modalias, senza elenchi di modelli; senza firmware l'adattatore è inutilizzabile e il Bluetooth resta "in accensione". (BLU-06)
- L'HAL Bluetooth di AOSP (pensato per cuttlefish e goldfish) non va su un PC: serve un HAL che parli con l'adattatore via `HCI_CHANNEL_USER`, sopravviva al riavvio del client, si registri solo con adattatore presente, veda anche i controller non configurati e riprovi su `EBUSY` durante il setup del firmware. (BLU-09, BLU-10, BLU-11, BLU-12, BLU-13)
- Il modulo `bluetooth` (con rfkill) va caricato a ogni avvio anche senza adattatore, `/dev/rfkill` ha bisogno dei permessi, e servono le funzioni `android.hardware.bluetooth` e `bluetooth_le` (dichiarate in modo statico: senza adattatore Impostazioni mostra l'interruttore ma l'accensione non finisce). (BLU-15, BLU-14)
- Dopo un riavvio fra sistemi un adattatore Intel AX201 può restare bloccato (`error -71`): fare i test Bluetooth da avvio freddo. (BLU-02)
- Si usa solo il primo adattatore e lo scollegamento a caldo fa cadere le connessioni (lo stack riparte da solo); l'accoppiamento con hardware vero non è provato. (BLU-07)

### Audio

- Su Android i driver dei codec HDA vanno caricati con `softdep` su `snd_hda_intel` (riga `pre:` generica con tutti i `snd_hda_codec_*`, senza elenchi per modello), altrimenti "Cannot probe codecs"; vale per tutti i codec, non solo il Realtek. (AUD-10)
- Non fidarsi della scheda ALSA 0: `snd-pcsp` (cicalino del PC) va in blocklist perché prende il numero 0, e la scheda con uscita analogica va scelta a ogni avvio perché l'HAL di AOSP ha scheda e dispositivo fissi a 0/0 (su un PC con l'HDMI della GPU come scheda 0 l'audio non esce). Dal 2026-12-08 la scelta la fa l'HAL (patch audio 0005: analogica HDA/SOF, mai HDMI/DP né USB, cattura della stessa scheda, ripiego 0/0, esito in `vendor.chuwi.audio.scheda`); la policy resta il sovrainsieme e l'HAL toglie le porte assenti (nome del modulo `default`). (AUD-11, AUD-02, AUD-21)
- Le schede HDA spesso partono mute: serve un servizio che accenda e regoli per nome i comandi standard (Master, Speaker, PCM, Headphone, Capture), senza riferimenti al modello. (AUD-12)
- Se l'ingresso HDA è solo stereo la policy audio deve offrire solo ingressi stereo a 44100/48000 Hz e il Capture Switch, che può partire muto, va acceso. (AUD-14)
- Leggere l'hardware prima di scrivere codice (codec, pin, tipo di collegamento, scale dei comandi) e verificare se il microfono interno è digitale (DMIC, "Conn = Digital") o analogico; con un DMIC il Mic Boost satura e si parte da Boost 0 (il microfono analogico delle cuffie potrebbe risultare basso, da verificare). (AUD-14, AUD-15)
- L'HAL audio di AOSP è tarato sull'emulatore: su una scheda ALSA vera l'ingresso va letto in modo bloccante col ritmo dell'hardware e con buffer d'ingresso da 20 ms, altrimenti buchi di silenzio e overrun. (AUD-16, AUD-17)
- La latenza nominale dichiarata dall'uscita dell'HAL primary (85 ms ereditati dall'emulatore) determina i frame del mixer e deve restare minore del buffer che i client tengono (Chromium: 1920 frame), altrimenti il Web Audio gira a metà velocità. (AUD-19)
- Togliere gli effetti AEC e NS dalla configurazione audio di AOSP: con la sorgente "comunicazione vocale" si agganciano alle registrazioni da browser (rischio: eco nelle app senza AEC propria). (AUD-07, SEL-29)
- I dispositivi con DSP (SOF) non sono coperti dall'HAL audio generico e richiedono un adattamento a parte (topologie e UCM); sulle schede HDA semplici funziona. (AUD-03)
- Una policy audio sbagliata può bloccare `audioserver` all'avvio: la prova `AUDIO: SI` deve restare verde dopo ogni modifica. (AUD-05)
- Un servizio in background riceve solo silenzio dal microfono (restrizione di Android): registrare da un'attività visibile. (AUD-09)

### Sensori e orientamento

- Un modulo che porta sensori (ISH Intel) va caricato prima della ricerca unica dei dispositivi IIO dell'HAL (qui a `on init`, in background), non dopo l'avvio; non riavviare l'HAL sensori a metà vita (può far cadere system_server). (AVV-17, SEN-01)
- I sensori vanno riconosciuti per nome di canale IIO con la `mount_matrix`: un HAL IIO generico elenca ciò che il kernel espone (con due accelerometri sceglie quello nello schermo), mentre l'HAL di AOSP è finto; sensori e rotazione dipendono dal modello (non è chiaro se l'hub ISH Intel espone altri sensori). (SEN-05, SEN-01)
- Le funzioni `android.hardware.sensor.*` sono dichiarate in file statici e non seguono i sensori presenti: allinearle all'hardware (di serie solo l'accelerometro). (SEN-02)
- Le matrici dell'hwdb di systemd (`60-sensor.hwdb`) sono in convenzione Linux e riferimento del pannello nativo, con x e y opposti ad Android: l'HAL applica `diag(-1,-1,1)` più la rotazione del pannello; se il verso è sbagliato si controlla la formula sui pannelli orizzontali. (SEN-04)
- La voce hwdb di un modello può non valere per tutte le revisioni di scheda con lo stesso nome (Hi10 Max N100 contro Core Ultra): serve una voce per scheda e revisione, con chiave da modalias e DMI, nel file `61-` letto per ultimo. (SEN-03)
- Le voci hwdb per modello vanno verificate sull'hardware vero (una voce sbagliata di 90 gradi fa girare male o non girare); le matrici si possono forzare da riga di comando del kernel (`androidboot.chuwi.sensori.matrice`, per ora solo nel ramo `binario-amici3-diag`, non in main) e il rapporto di Diagnostica deve riportare tutti gli assi, non solo la presenza del driver. (SEN-03, SEN-04, STR-04, STR-45)
- Il servizio sensori ha bisogno del gruppo `graphics` per leggere il pannello da DRM e, con SELinux, delle sole etichette `sysfs_chuwi_iio`, `sysfs_chuwi_dmi`, `sysfs_chuwi_modalias`; un HAL di prova con sysfs finto deve usare le stesse etichette. (SEN-06, SEN-09, SEL-19)

### Alimentazione e batteria

- L'HAL health deve esserci sempre (senza, `system_server` muore, anche su un PC senza batteria) e deve poter leggere `/sys/class/power_supply` con SELinux enforcing, con i nodi etichettati `sysfs_batteryinfo` da un'espressione generica. (BAT-09, BAT-08, SEL-30)
- Se il firmware non espone l'alimentatore (senza ADP né UCSI), dedurre il collegamento dallo stato della batteria (nessun alimentatore più batteria in carica significa AC collegato) e ignorare le batterie di periferiche (`scope` `Device`). (BAT-07)
- L'HAL health di esempio cerca batteria e alimentatori una sola volta all'avvio: gli alimentatori che compaiono dopo (USB-C/UCSI) non si vedono finché il servizio non riparte; `ac` e `battery` vanno caricati nel coldboot. (BAT-02)
- Senza batteria il framework considera il dispositivo alimentato e healthd scrive "No battery devices found": è il comportamento corretto, nessun intervento. (BAT-05)
- Il tasto di accensione potrebbe arrivare doppio (ACPI e intel-hid): da verificare sul dispositivo, filtrando per nome. (BAT-04)

### Sospensione

- Controllare `mem_sleep` e `mem_sleep_default`: l'HAL scrive sempre `mem` e il kernel decide se è s2idle (S0ix) o deep (S3); la sospensione è legata al modello e non è validata sull'hardware vero. (SOS-01)
- Sui dispositivi senza adattatore Bluetooth il Bluetooth va spento per consentire la sospensione, altrimenti il wakelock `bluetooth_gd_timer` resta preso. (SOS-03)
- Bluetooth USB Realtek: abilitare `power/wakeup` del dispositivo USB (`btusb` altrimenti imposta `reset_resume` e azzera il chip a ogni risveglio, con firmware ricaricato e stack Bluetooth riavviato); effetto: il Bluetooth puo' svegliare la macchina. (BLU-16)
- Abilitare `power/wakeup` lungo tutta la catena di antenati sysfs (interfaccia USB, hub, controller xHCI), non solo sul dispositivo: di serie il kernel abilita solo il tasto di accensione ACPI. (SOS-06)
- Le prove di sospensione in QEMU hanno limiti (niente tasto ACPI né coperchio in risveglio, adb da riaprire, S3 su virtio-gpu rotto per un difetto del driver kernel: usare la scheda `std`/bochs); risvegli da mouse, tocco, tasto e coperchio vanno confermati sul tablet. (SOS-04, SOS-05, GRA-19, SOS-02)

### Fotocamere

- Le fotocamere integrate sono legate al modello: ogni sensore nuovo richiede driver kernel (e il driver del VCM per la messa a fuoco, per esempio `dw9714`), voci in `ipu-bridge`/ACPI e in libcamera `CameraSensorHelper` e `camera_sensor_properties` (senza, immagini scure e verdastre). (FOT-08, FOT-30, FOT-29, KER-30)
- I driver dei sensori devono soddisfare libcamera: orientamento, selection API, HBLANK/VBLANK/PIXEL_RATE, altrimenti l'init fallisce con `-EINVAL` (da verificare). (FOT-05)
- cameraserver di Android 17 accetta solo provider camera AIDL: una HAL legacy come quella di libcamera richiede un provider AIDL (qui quello di Raspberry Vanilla) e la matrice di compatibilità va ricontrollata a ogni release. (FOT-17, FOT-06)
- Qualunque camera che non produca NV12 nativo (solo RGB o Bayer con ISP software) richiede la conversione verso NV12 nella HAL di libcamera. (FOT-18)
- Le camere con ISP software sotto i 30 FPS non vanno filtrate dalla HAL, altrimenti Chromium cade per mancanza di flussi IMPLEMENTATION_DEFINED. (FOT-23)
- Posizione e rotazione delle camere si leggono dal firmware tramite libcamera, senza elenchi né valori per modello; se il firmware è sbagliato (frequente nei tablet) si aggiunge una voce a `camera_hal.yaml` con l'id libcamera e i valori corretti. (FOT-31, FOT-32)
- L'orientamento delle fotocamere va verificato sul dispositivo (anteprima nelle quattro rotazioni), non preso dal solo valore dichiarato dal firmware. (FOT-01)
- Su ipu6 impostare la latenza PM QoS dell'ISYS a 100 us per evitare i FIFO overflow del CSI-2 con gli stati C6/C8. (FOT-27)
- I driver dei sensori camera devono avere `SYSTEM_SLEEP_PM_OPS` con `pm_runtime_force_suspend/resume`, e ipu6 deve riautenticare il firmware al risveglio, altrimenti le camere muoiono dopo ogni S3: provare la sospensione con la fotocamera in uso. (FOT-28, FOT-39)
- Le webcam USB funzionano solo se trasmettono in MJPEG (l'external HAL di AOSP accetta solo MJPEG e Z16); gli id `/dev/videoN` non sono stabili, quindi non basare liste `ignore` sugli id. (FOT-11, FOT-12, FOT-13)
- I nodi `/dev/video*` (e `/dev/media*`, `/dev/v4l-subdev*`) devono essere `0660 system camera` con una regola ueventd, altrimenti il provider non può aprirli; l'external HAL ha bisogno dell'accesso all'allocatore grafico (`hal_client_domain`) e `external_camera_config.xml` vuole `<ignore/>`. (FOT-37, AVV-15, FOT-34, FOT-36)
- Con gralloc in-process, cameraserver e `hal_camera_default` devono poter leggere le proprietà della grafica (`vendor.chuwi.gpu.*`, `vendor.minigbm.*`), e le proprietà della HAL camera non etichettate vanno etichettate (`ro.camera.*`). (FOT-35, SEL-10)
- Un prodotto senza fotocamere integrate (solo webcam USB) deve spegnere le funzioni camera dichiarate di serie (`CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI=false`). (FOT-15) Dal 2026-12-08 le funzioni sono in due APEX accesi o spenti all avvio secondo le fotocamere presenti (FOT-41); una camera USB è interna solo se il firmware dà `removable=fixed` (FOT-40).
- Il firmware IPU6 Intel proprietario (`ipu6epadln_fw.bin`) è necessario al probe del driver e va incluso nell'immagine. (FOT-33)

### Firmware e quirk dei produttori

- Non fidarsi dei dati dichiarati dal firmware senza una prova sul dispositivo: orientamento del pannello, posizione e rotazione delle camere, alimentatore assente, revisioni di scheda con lo stesso nome possono essere sbagliati o diversi. (TOC-15, FOT-32, FOT-01, BAT-07, SEN-03)
- Per i difetti legati a un solo produttore o modello tenere i rimedi isolati e dichiarati (voci per scheda e revisione, parametri di cmdline), così gli altri dispositivi non li ereditano. (AVV-11, SEN-03, TOC-20)
- Gli id dei sensori camera nei dati dei driver derivano dal firmware ACPI (LNK0/LNK1) e valgono per quel firmware. (FOT-14)
- I menu di avvio e i tasti per entrarvi dipendono dal produttore (Chuwi: F7); chiavette e porte USB possono comportarsi diversamente da porta a porta. (AVV-05, LIV-02)

### SELinux per componenti nuovi

- Etichettare i file sysfs specifici con `file_contexts`/`genfs_contexts` (applicati da ueventd) e dare permessi sui soli tipi mirati: non aprire `sysfs` in generale, non leggerlo tutto da un processo permanente e non usare `relabelfrom` su sysfs dal servizio. (SEL-01, SEL-18, SEL-19, SEL-20)
- I percorsi sysfs cambiano da macchina a macchina: usare espressioni generiche (per esempio `power_supply`, `wakeup`) in `file_contexts`; ueventd fa restorecon al coldboot e a ogni dispositivo nuovo. (SEL-30, SEL-23)
- In `file_contexts` vince la voce più specifica (più lunga): rendere esplicita la voce per non dipendere dall'etichetta di un altro componente. (SEL-23)
- I `wakeupN` sotto dispositivi con class del kernel vanno etichettati `sysfs_wakeup` (tipo che AOSP già permette a `system_suspend`), perché `system_suspend` li apre al percorso vero sotto il dispositivo. (SEL-23)
- Controllare i neverallow di AOSP prima di scrivere un `allow`: una regola che li viola non compila; cercare invece un'etichetta già permessa. (SEL-23, SEL-01)
- Un'espressione regolare non distingue la scheda grafica dagli altri dispositivi PCI: i domini grafici leggeranno gli attributi di tutti i PCI (conseguenza accettata, solo id di produttore e dispositivo). (SEL-18)
- Non scrivere regole per il rumore noto di AOSP (mappaggio delle aree di proprietà, cache ART di `com.android.se`). (SEL-16)
- Le proprietà AOSP lette da domini AOSP e non permesse (difetto di AOSP, come `bluetooth_lea_prop`) si correggono con `get_prop` in `system-ext/private`. (SEL-27, SEL-03)
- Non usare `dontaudit` larghi: nascondono guasti veri; toglierli e verificare in enforcing. (SEL-17, SEL-01, SEL-23)
- Concedere gli `ioctl` con `allowxperm` e liste corte di comandi; `allowxperm` confronta solo i 16 bit bassi, quindi non distingue il verso. (SEL-21)
- Una regola usata da più componenti va messa fuori dai componenti, così escluderne uno non la fa mancare agli altri. (SEL-09)
- Un trigger `on property:` in `/vendor` richiede una proprietà leggibile da `vendor_init`, e le proprietà che le app di piattaforma scrivono devono essere di sistema, non vendor. (SEL-31)
- Le proprietà `system_restricted_prop` (come `persist.wm.debug.*`) si scrivono da un `.rc` in `system_ext`, non da `vendor_init`. (SEL-32)
- Un collegamento in `/sys/class/...` porta al percorso vero sotto il dispositivo: etichettare anche quel percorso (cartelle comprese) in `file_contexts`; `genfscon` sulla classe non basta, e la retroilluminazione dei driver DRM sta sotto il connettore, non sotto `backlight/`. (SEL-38, SEL-39)
- Le etichette sysfs di `file_contexts` si provano sulla struttura vera di ogni driver (i915: retroilluminazione sotto il connettore, amdgpu: `backlight/amdgpu_bl0`), non su una struttura immaginata, e ogni voce larga ha un controllo negativo. (SEL-38)
- I servizi che partono in `on init` non devono dipendere dalle etichette sysfs dei dispositivi nati nel coldboot (ueventd le mette in ritardo): meglio le ioctl sul nodo `/dev`. (SEL-38)
- Non scrivere regole per i rifiuti `system_app` verso HAL e servizi di tracciamento/sospensione: sono rumore noto. I rifiuti `kernel device` di kdevtmpfs si silenziano solo con un `dontaudit` limitato a tipo e permessi visti, mai largo. (SEL-40, SEL-41)
- Un dominio vendor dedicato per i servizi di diagnosi non passa i neverallow: si usa il dominio `su` (solo userdebug); per una build `user` serve un dominio proprio con permessi stretti. (SEL-07)
- Il gate SELinux va eseguito su un'immagine senza servizi nel dominio `su` (permissive), elencando a parte le righe `permissive=1`. (SEL-11)
- I componenti di debug vanno copiati nell'immagine solo se la variante non è `user`. (SEL-22)
- Usare enforcing come predefinito dell'immagine, permissive solo per la diagnosi. (SEL-33)
- Le regole scritte dai sorgenti si verificano raccogliendo i rifiuti in permissive e aggiungendoli uno alla volta; un comando lanciato da `adb root` gira in `su` e non vale come prova SELinux. (SEL-02)
- Una partizione usata da più componenti deve avere un solo montaggio (stesso contesto); su una chiavetta USB vold monta da solo le partizioni vfat: scrivere sul suo montaggio invece di rimontare con un altro contesto, e dare a init il permesso di smontarla allo spegnimento (da verificare). (SEL-13, SEL-14, LIV-19)
- Un servizio che deve scrivere sui dischi non può usare `block_device` (neverallow di AOSP): si rietichettano con un tipo proprio solo i nodi dei dischi interi che servono, mai le partizioni di sistema, e il dominio si avvia da init con `init_daemon_domain`, non con `su`. (APP-34, APP-35)
- I rifiuti di app di terzi (Firefox: DMI, `/proc/version`, netlink, cgroup) si annotano, non si coprono con regole: sono proprio ciò che l'isolamento delle app vieta. (SEL-42)
- Le proprietà che le prove da adb leggono sono `vendor_public_prop`, concesse alla shell solo in `userdebug_or_eng`. (SEL-43)
- Una partizione formattata dallo strumento di creazione dell'immagine va etichettata (`debugfs ea_set` o `setxattr`) alla creazione. (SEL-45)
- Ogni opzione del kernel che aggiunge file in sysfs letti dai servizi di sistema (KSM) richiede la sua etichetta. (SEL-46)

### Browser, app e Impostazioni

- Includere sempre `media_codecs.xml` nel vendor, altrimenti `MediaCodecList` resta quasi vuoto e screenrecord, scrcpy e browser non hanno il codificatore H.264. (APP-19, APP-16)
- Su Android 17 un browser che apre pagine in rete locale ha bisogno del permesso di rete locale; dopo aver concesso i permessi si riavvia il browser. (APP-22)
- Le voci di Impostazioni verso funzioni assenti (telefonia, NFC, stampa, Backup, ecc.) si spengono con overlay di prodotto e `sysconfig` con `<component-override>`, altrimenti Impostazioni va in crash o porta a pagine vuote; l'overlay xml per togliere "System updates" non compila e richiede una patch ai sorgenti. (APP-20, APP-15, APP-21)
- Senza servizi Google restano limiti attesi: nessuno store (aggiornamenti a mano), niente sincronizzazione del browser senza chiavi API Google, niente push dei siti, app web "installate" che restano collegamenti, e senza Widevine i video protetti non funzionano. (APP-04, APP-09, APP-05, APP-06, APP-07, SIC-02)
- Su x86_64 le app solo ARM non girano senza traduttore. (APP-08)

### Compilazione e riproducibilità

- Non seguire `android-latest-release`: fissare ramo e tag (`android17-release`, `android-17.0.0_r1`), conservare una copia dei sorgenti (AOSP li pubblica solo due volte l'anno) e risincronizzare i sorgenti vendor dal ramo giusto prima di ogni build. (CMP-03, CMP-15)
- I sorgenti del kernel devono venire da un tag fissato e ogni modifica va in `kernel/patch/`. (CMP-17)
- Per ricostruzioni riproducibili fissare le versioni dei pacchetti host e dei componenti di build (depot_tools, repo, pip, LLVM) e togliere dagli script i passi fatti a memoria. (CMP-04, CMP-05, CMP-18)
- Per importare APK firmati di terzi usare `android_app_import` con `preprocessed: true`; un APK con JNI compresse va rifirmato con la chiave di sviluppo. (CMP-16)
- Limitare i lavori di compilazione in funzione della RAM (AOSP circa 8, Chromium circa 16 con 31 GB): con troppi lavori la build usa tutta la memoria. (CMP-28, SRV-02)
- Compilare il riferimento userdebug con `BOARD_EMULATOR_DYNAMIC_PARTITIONS_SIZE=2684354560`, altrimenti `super.img` non entra. (CMP-27)
- Le patch ad AOSP si applicano subito prima della compilazione e si tolgono subito dopo, perché l'albero è condiviso. (CMP-12)
- Dentro la coda delle build non lanciare `compila.sh` (passa a sua volta dalla coda e si blocca). (CMP-14)
- La compilazione di AOSP si fa sul server, non su un tablet da 8 GB di RAM. (CMP-08)
- Per libcamera non usare una build meson esterna: si usa Soong con il codice generato da meson tenuto in `prebuilt/generato/`. (CMP-19)
- Non fidarsi di `ro.build.date` per distinguere le immagini (non si aggiorna con una build incrementale): usare un marcatore funzionale o l'sha256 di `live.img`. (CMP-11)

### Server di lavoro e banco di prova

- Con la radice del server in RAM, dopo ogni riavvio rilanciare lo script di ripristino (`dopo-riavvio.sh`) e rifare chiavi ssh e montaggi. (SRV-01, SRV-06, SRV-04)
- Su un host di prova con radice volatile i permessi di `/dev/kvm` (e `vhost-net`, `/dev/snd`) vanno ridati da una regola udev applicata dopo `uaccess`, non a mano. (SRV-09)
- Sincronizzare le copie per contenuto e dare ai file copiati una data nuova, altrimenti ninja non ricompila. (SRV-10)
- Per provare una grafica integrata in VM staccarla dal driver host e passarla con le opzioni IGD di QEMU (`x-igd-opregion=on,x-igd-legacy-mode=off`). (SRV-07)
- Una scheda condivisa fra progetti (RX 6800) serve una VM alla volta. (SRV-08)

### Sviluppo e prove (lezioni di metodo)

- Una prova in QEMU non vale come prova dell'hardware: la VM serve per la non regressione e ogni modifica legata all'hardware va provata su hardware simile. (STR-18)
- In QEMU Wi-Fi, Bluetooth e camere si provano solo su dispositivi simulati (`mac80211_hwsim`, controller root-canal, `vimc` e webcam finta), softISP e IPU6 non si esercitano e il microfono è silenzioso: i difetti dei driver veri non emergono. (STR-11, STR-23, STR-08, STR-09, STR-10, FOT-16)
- Se l'avvio dell'emulatore Android si blocca saltuariamente, spegnere `GLAsyncSwap` (`-feature -GLAsyncSwap`): il difetto è dell'emulatore e non dell'hardware; con CPU ibride (P/E) vincolare QEMU a un solo tipo di core è una precauzione. (STR-33, AVV-09)
- Nelle prove in VM un "no" a caso va ricondotto a una causa dell'emulatore prima di inseguire errori nostri, e le prove di un avvio bloccato dovrebbero salvare il registro del guest anche quando riescono (proposto). (AVV-09, STR-03)
- In enforcing la shell di adb non legge `/vendor` né scrive proprietà vendor (neverallow di AOSP): per le prove usare `adb root`. (STR-19, STR-20, STR-50)
- Per provare fotocamera o microfono nel browser servire la pagina su `http://localhost` con `adb reverse` e dare i permessi con `pm grant`; Chromium non apre `file://` da intent. (STR-26)
- Negli script con `pipefail` evitare `grep -q` in pipeline (SIGPIPE). (STR-35, SEN-08)
- Negli script da eseguire sul dispositivo usare solo costrutti portabili per toybox (niente `\b`). (STR-42)
- Per diagnosticare un dispositivo a distanza serve uno strumento per l'utente (app Diagnostica con rapporto autonomo, partizione FAT leggibile da Windows e filtro di riservatezza), non la spedizione del supporto; gli esiti automatici sono euristici e un Wi-Fi o Bluetooth spento non va dato per "funziona". (STR-47, LIV-04, STR-14, STR-43, STR-44)
- I difetti intermittenti (Wi-Fi instabile, microfono che registra solo rumore) non lasciano tracce: serve una registrazione continua (scatola nera). (STR-05, LIV-20)
- La prova del microfono deve misurare i buchi, non solo frequenza e finestre; per il parlato usare una voce sintetizzata suonata in tempo reale (scheda Loopback), non un file letto a tutta velocità. (STR-24)
- Le prove che condividono una risorsa (scheda Loopback) devono rilasciarla e attenderla a vicenda, e le prove sullo stesso dispositivo vanno eseguite una alla volta. (STR-53, AUD-20, STR-54)
- I riquadri delle impostazioni rapide si toccano con `input tap` a pannello aperto, non con `cmd statusbar click-tile`. (STR-25)
- Lo stato della tastiera a schermo si legge da `mIsInputViewShown`, non da `mInputShown` (vero anche con la tastiera fisica). (STR-38)
- `uiautomator` può leggere la finestra vecchia: riconoscere la nuova attività prima di toccare. (STR-40)
- Durante le letture adb sul tablet tenere acceso lo schermo; le misure lunghe vanno fatte girare sul tablet in background scrivendo su file. (STR-27, STR-36)
- I dettagli letti da un lettore riassuntivo (WebFetch) vanno riverificati sui sorgenti. (STR-07)
- Nelle immagini per amici (adb chiuso) le prove QEMU danno NO solo per adb: è atteso. (STR-17)
- I parametri di `test_power` vogliono parole precise (`on`/`off`, `true`/`false`, `charging`), non 0/1. (STR-22)
- Usare tmux per le sessioni di lavoro sul server e controllare `pgrep -a claude` prima di lavorare. (STR-31)
- Un registratore continuo (scatola nera) deve scartare le righe ripetute (soglia per chiave e finestra, con riepilogo) e limitare ogni avvio a una quota del tetto: un solo sorgente rumoroso non deve poter cancellare gli avvii precedenti. (LIV-01)
- Gli script awk per il dispositivo vanno provati con più awk (almeno `mawk` e l'awk di AOSP, one-true-awk) e senza `systime`, `gensub` o `delete` di array interi. (LIV-01)
