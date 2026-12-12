# Piano di sviluppo

Versione dettagliata del 2026-11-27, approvata dall'utente. Riguarda solo la versione live.
Rielaborata lo stesso giorno per lo sviluppo in parallelo con agenti Sonnet; rielaborazione approvata dall'utente, con tre precisazioni: capitoli in sequenza; lavori anticipabili autorizzati; tutto lo sviluppo a Sonnet.
Sostituisce la versione a grandi linee dello stesso giorno e il piano della sola fase zero del 2026-11-25.

## Punto di ripresa

- **Ripresa (2026-12-09)**
  - **Da fare per primo**: leggere la scatola nera dell'Hi10 Max con `amici-5` (in `/media/DOWNLOAD/amici-5.img`, sha256 `4475c4db…0b022a12`; = `integrazione-35` con adb chiuso; una notte acceso, attaccato alla corrente, in sospensione da solo). Da verificare: niente ciclo di crash del Bluetooth (BLU-16), quante sospensioni, righe `STATO risveglio=` con `irq=`/`fonti=` (perché si sveglia), righe `EVENTO` del Wi-Fi con il motivo (LIV-23), Segnalibro se ha trovato il Wi-Fi scollegato. La batteria dell'amico regge 4-5 ore (consumata, non un nostro difetto).
  - **Lasciati in corso la sera dell'8**: collaudo generale di `tablet-34` (= `integrazione-35`, super.img copiato a mano perché `prepara-tablet` non lo copia: da correggere); nuovo giro dell'agente rifiniture (tolto l'overlay dei tasti, nascosti Riepilogo e Organizzatore notifiche). Leggere gli esiti in `log/` e `lavoro/4-H-rifiniture/`.
  - **Poi**: `integrazione-36` = `integrazione-35` + `binario-4-H-aspetto` + `binario-4-H-icone` + `binario-4-H-rifiniture` (APP-26/27 doppie da rinumerare; elenco pacchetti: segnare approvati ThemePicker, ChuwiSfondi, ChuwiTemiStub, ChuwiIconeKora e aggiungere Diagnostica), build, collaudo, e una sola immagine nuova per l'amico dopo le correzioni suggerite dai registri. Correggere anche `sincronizza.sh` (cartelle residue in `aosp/vendor/chuwiandroid`).

- **Ripresa (2026-12-08, sessione chiusa a metà giornata; si riprende la sera con i log dell'amico)**
  - **Da fare per primo**: analizzare la scatola nera dell'Hi10 Max (una giornata d'uso con `amici-4`, scatola nera VECCHIA senza LIV-01: se Opera ha ripetuto le righe ashmem i registri vecchi possono mancare). Problemi segnalati: alimentazione e batteria (BAT-01, icona sempre piena). **Batteria: falso allarme (utente, 2026-12-08 sera); BAT-01 chiuso.** Archivio estratto in `lavoro/rapporti-amici/hi10max-20261208-scatola` (un avvio, 2026-12-07 21:34 → 2026-12-08 11:50). Chiesti all'amico: Segnalibro nei momenti dei problemi, appunti con gli orari, mezz'ora staccato e poi in carica; e l'uscita del comando sulle fotocamere da Zorin (`removable`/`physical_location`, vedi `analisi/fotocamere-usb-verso.md` §3 sul ramo `binario-D5-fotocamere`).
  - **R-SN fatto (2026-12-08 pomeriggio)**: i 4 rami approvati dalla sessione principale e uniti in `integrazione-35` (= `integrazione-34` + main + `binario-D5-fotocamere` 17811fb + `binario-SN2-bluetooth` f8f1bd5 + `binario-SN34-registri` 1e25f9c + `binario-SN5-wifi-nera` 14c1aff; indice di PROBLEMI.md ricalcolato, scheda SN-3 rinumerata SEN-11). Esiti: SN-1 ripiego (funzioni di fotocamera fisse, APEX mai spenti; prove D5 tutte SI); SN-2 HAL che chiude in ordine alla sparizione del controller (prova vhci SI; la riregistrazione al risveglio è voluta da btusb per Realtek: rimedio possibile `power/wakeup` del dispositivo USB, da provare a mano sul Max); SN-3 il registro veniva da `binario-amici3-diag` (in amici-4, non in main), ora interruttore `CHUWI_ROTAZIONE_LOG` spento; SN-4 `/sys/kernel/wakeup_reasons` esiste solo nei kernel ACK: patch che toglie gli errori; il motivo del risveglio ora lo scrive la scatola nera (`pm_wakeup_irq`, `/sys/class/wakeup`); SN-5 cronaca Wi-Fi da `iw event` (prova scatola nera A-F SI). In corso: build, `prepara-tablet tablet-34`, collaudo, poi `amici-5`. Da sistemare: `sincronizza.sh` non toglie da `aosp/vendor/chuwiandroid` le cartelle che il ramo non ha.
  - **Esito dell'analisi (sera)**: trovati 5 difetti, piano R-SN approvato (sezione «Correzioni dalla scatola nera»), SN-1 e SN-2 in corso. Il collaudo D5 è fallito per un difetto vero (SN-1), non per l'interruzione.
  - **Integrazione `integrazione-34`** (worktree `lavoro/integrazione-34/progetto`): main + `binario-sincronizza` (STR-56, `bc87f9e`) + R-D1/R-D3 + R-D4 + R-D6 + aggiunte alla Diagnostica; build e `prepara-tablet integrazione-34` fatti (prodotti copiati in `lavoro/integrazione-34/prodotti`). **Il collaudo generale (`collaudo-2026-12-08-111540`) è stato interrotto dalla sessione principale**: girava su `aosp/out` mentre il job D5 ricompilava (`system.img` riscritto alle 11:39), quindi esiti non validi. Prove mirate concluse prima, tutte SI (su `aosp/out` prima della ricompilazione D5): PREPARA TABLET (live, live-schermo, softdep, bluetooth), PROVA DIAGNOSTICA, PROVA INIT_DEV_CONFIG, SCELTA SCHEDA (5 scenari), PROVA SCATOLA NERA (A-D: chiude le parti QEMU di LIV-01), TASTIERA SCHERMO (prova corretta in `7dc0d72`: il guest si sospende a ~30 s). Commit in più: `7259b5d` Diagnostica (APP-25 risolto, proprietà `ro.vendor.chuwi.hw.*`/audio/tastiera, dati camere USB, tavole ACPI), `a7fabc5` `prepara-tablet.sh` con `PROGETTO=<worktree>`. Impronta `live.img` 93bd70af…. **Per il collaudo**: la copia `lavoro/integrazione-34/prodotti` non ha `super.img`; ricompilare `integrazione-34` (incrementale, ~5 min) e lanciare il collaudo DENTRO lo stesso job sotto `coda-build.sh`.
  - **R-D5 fase 2** (ramo `binario-D5-fotocamere`, `48e3791`, `dc554c5`, schede FOT-40..43): codice fatto; il suo job sotto `coda-build.sh` (`scratchpad/D5/giro-d5.sh`, log `log/D5-*.txt`) era in corso alla chiusura e prosegue da solo: leggere gli esiti, rivedere, poi unirlo in una `integrazione-35`.
  - **Regola nuova per gli agenti**: ogni prova che usa i prodotti di `aosp/out` deve stare dentro lo stesso job sotto `coda-build.sh` della build, oppure usare una copia in `lavoro/<nome>/prodotti`.

- **Dove siamo (2026-12-07, sera)**
  - **`amici-4` funziona sui due tablet** (Hi10 X1 dell'utente e Hi10 Max dell'amico; per l'utente "quasi equivalenti"); immagine `lavoro/amici-4/live.img`, sha256 `109c19e0…cfa41b77`, ramo `integrazione-33`. Le prove QEMU di `prepara-tablet` danno NO solo per adb chiuso (console: `sys.boot_completed=1` a 12,6 s), come per `amici-2`.
  - **Confermati sull'hardware vero**: rotazione dell'Hi10 Max (S3, voce hwdb CW132M V2 = identità) e fulmine di ricarica (3-E2, alimentatore dedotto dallo stato della batteria).
  - **Portati in main** (decisione dell'utente: "se funziona su HW reale QEMU non serve"): S3 (`af057b4` + commento `bfa59f0`), 6-A SELinux (`4f4b9f8`), 3-E2 (`a6958a3`, conflitto in `file_contexts` risolto come in `integrazione-33`); revisore APPROVATO; `LOGICA SENSORI: SI`. Poi anche 4-G2, correzioni della Diagnostica (`1ef18ce`, revisore APPROVATO). Main = `integrazione-33` salvo `binario-amici3-diag` (strumenti di diagnosi della rotazione, esclusi di proposito).
  - **Aperto sull'Hi10 Max**: l'icona della batteria "sembra indicare sempre il massimo". Il servizio 3-E2 non tocca il livello; con `amici-2` healthd leggeva livelli veri (23%, 96→100). Chiesto all'amico: mezz'ora staccato dalla corrente, percentuale in Impostazioni → Batteria, scatola nera.
  - **Proposta a systemd** della voce hwdb dell'Hi10 Max V2: in attesa dell'OK dell'utente (pubblica, con il suo account GitHub). Prova utile: rotazione su Zorin con lo stesso tablet.
  - **Server**: spento per errore la sera del 2026-12-07 e riacceso alle 21:06; nessun lavoro interrotto (l'ultimo, `prepara-tablet amici-4`, era finito alle 19:18). La chiave ssh del tablet va reinstallata.
  - **Attenzione**: i sorgenti in `aosp/vendor/chuwiandroid` sono sincronizzati dal ramo dell'ultima build (`integrazione-33`), non da main: risincronizzare dal ramo giusto prima di ogni build.
  - **Prossimi passi**: causa dell'icona batteria sul Max; passo fotocamere della 6.1; prova in QEMU di `init_dev_config` (revisione di Fable) (fatta il 2026-12-08) e poi decisioni D1-D7 sull'architettura del riconoscimento hardware (ramo `binario-arch-hw`).
  - **2026-12-08 — scatola nera LIV-01 in main** (`ac365d9`): filtro delle righe ripetute (oltre 20 uguali per etichetta e testo in 60 s si scartano, resta un riepilogo) e potatura a metà tetto per l'avvio in corso. Provato sul registro vero dell'amico: un pezzo da 74.896 righe ashmem scende a 51; kmsg quasi intatto. Parti C e D di `prova-scatola-nera.sh` SI con mawk e one-true-awk di AOSP; le parti A e B (QEMU) vanno rilanciate alla prossima build.
  - **2026-12-08 — prova di `init_dev_config` in QEMU fatta** (ramo `binario-init-dev-config`, non unito; rapporto `analisi/prova-init-dev-config.md`): il binario vendor parte in early-init (0,7 s, enforcing, dura 1 ms), legge DMI/ACPI/PCI (Hi10 Max simulato con `-smbios` → `hi10max-v2`, senza → `generico`); se fallisce o va in crash l'avvio prosegue, se è lento lo ritarda (init non ha timeout). La SKU diretta è vietata da AOSP (SEL-36): aggirata con un ponte in `vendor_init`; `ro.boot.vendor.apex.*` ammessa. Da verificare: lettura della SKU da libvintf, APEX vero. **Decisioni D1-D6 approvate il 2026-12-08** (vedi sotto). Attenzione: `aosp/vendor/chuwiandroid` è ora sincronizzato da `binario-init-dev-config`.
  - **In attesa dell'utente**: cuffie Bluetooth (fra qualche giorno); risposta "prove non fatte alla consegna: limiti noti o bloccanti"; 20 cicli di sospensione quando il tablet resta su Android ~40 min.
  - **Rami aperti**: `binario-amici3-diag` (escluso da main), `binario-arch-hw`, `integrazione-amici-3`, `integrazione-32`, `integrazione-33` (6-A, 3-E2, S3, 4-G2 già in main).

- **Decisione dell'utente (2026-12-09)**: nella versione definitiva (consegna, 6.6) non ci devono essere le app preinstallate nostre con icona: `Diagnostica` e `ScatolaNera` (Segnalibro); restano nelle immagini di prova (`amici-*`) finché servono i registri. VLC invece resta anche nella definitiva ("è utile"): oggi è solo nelle build di sviluppo (`PRODUCT_PACKAGES_DEBUG`), da spostare in `PRODUCT_PACKAGES` per la consegna. Firefox al posto di Chromium (R-A8, approvato). Da fare nei prossimi giri: menu di avvio con una sola voce "Avvia live" (poi "Installa su disco" con l'installer), lingua predefinita en_US, meno messaggi a schermo e avvio più veloce.
- **Decisione dell'utente (2026-12-08 sera)**: resta Chromium; niente Google Chrome (senza servizi Google non darebbe l'accesso con l'account né la sincronizzazione, la licenza non ne permette l'inclusione nell'immagine e non si aggiornerebbe: "cambierebbe nulla").

- **Decisioni dell'utente (2026-12-08) sull'architettura del riconoscimento hardware**: approvate D1-D6 come raccomandate dopo la prova di `init_dev_config` (D1 `init_dev_config` per ciò che dipende dall'identità + servizi `scelta` per ciò che nasce dai driver, niente libreria nostra; D2 hwdb prima del kernel; D3 rotazione automatica accesa solo con matrice da fonte verificata; D4 scheda audio risolta dentro l'HAL; D5 funzioni dichiarate fisse per ora, APEX attivabili quando servirà; D6 prova in QEMU della tastiera `i8042` "ridotta" fino al primo tasto vero). SKU con il ponte `vendor_init` (SEL-36). D7 resta all'utente.

- **Decisioni dell'utente (2026-12-07)**: niente persistenza sulla chiavetta ("teniamo le cose semplici"); rotazione automatica accesa di serie (overlay di `def_accelerometer_rotation`, binario `rotazione-default`); cuffie Bluetooth in arrivo fra qualche giorno (binario H e gate 3.2 restano in attesa).

- **Decisioni dell'utente (2026-12-07)**: nella versione definitiva della live adb resta chiuso (come la variante amici); per la versione 1 si consegna quindi un'immagine di sviluppo con adb chiuso, con scatola nera e Diagnostica; la versione installabile va in coda a tutto: prima la live deve funzionare bene e senza difetti. Installazione di APK: già presente (PackageInstaller + DocumentsUI); limite: nella live i dati stanno in RAM e le app spariscono allo spegnimento (persistenza sulla chiavetta proposta, in attesa di risposta).

- **Decisioni dell'utente (2026-12-07, domande su `USO.md`)**: schermata di primo avvio spenta finché il progetto non è definitivo; nome dell'immagine `chuwiandroid-1.0-live.img` va bene per ora; Windows fuori tema (nessuna prova di scrittura da Windows). Pulizia del server approvata e fatta: tolti `tablet-1`…`tablet-28` e le cartelle di lavoro dei rami uniti (circa 260 GB; restano `tablet-29..31`, `amici-1..3`).
- **Decisione dell'utente (2026-12-07, pomeriggio; ribadita alle 17:30: "aspettare qualche ora, evitare di impazzire con le varie release")**: niente `tablet-32`/`tablet-33` all'amico; si aspetta una sola immagine `amici-4` (fulmine 3-E2 + eventuale ritocco della rotazione dai dati di `amici-3` + SELinux 6-A), da preparare dopo le prove in QEMU di `tablet-32` e dopo il rapporto Diagnostica (pose) di `amici-3`.
- **Decisione dell'utente (2026-12-07, 17:40)**: una sola immagine di Android per entrambi i tablet (Hi10 X1 dell'utente e Hi10 Max dell'amico): la variante `amici` (adb chiuso) è quella che si consegna e si prova sull'hardware; le build da sviluppo con adb aperto restano per QEMU sul server. Il tablet dell'utente "funziona di sicuro": il collaudo che conta è sul Max dell'amico (dati da scatola nera e Diagnostica).

- **2026-12-07 — prova dell'amico con `amici-2` (Hi10 Max, rtw89 8851BE)**: **Wi-Fi funziona** (W2 confermato sull'hardware vero); rapporto della Diagnostica in `lavoro/rapporti-amici/hi10max-20261207-0759/` (tutti i componenti a posto salvo due PCI senza driver non necessari); la voce hwdb nostra CW132M V2 è applicata, ma la rotazione "è da controllare meglio": chieste all'amico le quattro posizioni con rotazione automatica accesa. Difetti della Diagnostica trovati (regex `\b` rifiutata da toybox, Wi-Fi spento dato per "funziona", assi y/z del sensore mancanti): corretti sul ramo `binario-4-G2`, da provare nella prossima build.

- **2026-12-06, notte tarda — correzioni per l'Hi10 Max unite.** Cause trovate nei registri della scatola nera estratti dall'amico (`analisi/hi10max.md`). Unite a main: **W2** (patch wifi 0002 a wpa_supplicant: con AIDL il P2P si inizializza solo su `p2p-dev-*`; le schede senza P2P Device come rtw89 accendevano il Wi-Fi e `addStaInterface` falliva; `prova-wifi.sh --senza-p2p-device` e normale a SI), **S2** (l'HAL sensori legge tutti i `*.hwdb`; voce nostra `61-sensor-chuwiandroid.hwdb` per Hi10 Max `rnCW132M:rvrV2`, matrice a 180° da quella di systemd; da proporre a systemd dopo la conferma; se il verso restasse sbagliato, la causa sarebbe la formula sui pannelli orizzontali), **4-G** (app Diagnostica, `PROVA DIAGNOSTICA: SI`; filtro IP rinforzato), **R4** (passo libcamera in `ricostruisci.sh`, a secco SI). Build unica e `tablet-31` (PREPARA TABLET SI; `SENSORI: SI`; `WIFI: SI` sia normale sia `--senza-p2p-device`). **`amici-2` pronta**: `lavoro/amici-2/live.img`, sha256 `8fd59d7f…dab45`, partizione `RAPPORTI` FAT32 in coda, voce hwdb e `ro.adb.secure=1` verificate nel vendor. Le prove QEMU di `prepara-tablet` su amici danno NO solo perché adb resta chiuso (la console mostra Android avviato e in sospensione ripetuta, come amici-1): atteso, non un difetto. Prossimo: prova dell'amico (Wi-Fi, verso della rotazione, Diagnostica). L'amico usa Zorin (Linux): legge da sé `chuwi-log` e `RAPPORTI`.
- **Questione aperta (2026-12-06, posta dall'utente): come si aggiorna il sistema.** App di terzi: APK aggiornato installato sopra (nessun avviso senza store; F-Droid eventuale, da decidere). Chromium/WebView (app di sistema firmate da noi): dentro l'aggiornamento di sistema […] (testo completo in `analisi/storia-piano.md`)
- **Decisione dell'utente (2026-12-06)**: Chromium resta alla 159.0.8154.33 per ora (la stabile è già alla 159.0.8154.58); aggiornamento e procedura del gate 4.1 rimandati alla "mega-ricompilata" finale (ricostruzione da zero della 6.2).
- **Decisione dell'utente (2026-12-06)**: nella versione definitiva il riquadro Segnalibro della scatola nera (`ScatolaNeraSegnalibro`, `chuwi_overlay_scatola_nera_qs`) va tolto; resta nelle chiavette di sviluppo. Da fare alla consegna (6.6), insieme alla scelta del tipo di build; in `device/pacchetti/elenco-approvato.txt` le due voci sono già `@opz`.
- Storia dei punti di ripresa precedenti (sessioni sul Chuwi, notti di lavoro, capitoli 0-1): vedi `analisi/storia-piano.md`, sezione «Punto di ripresa — voci archiviate».
- **Questioni aperte, non bloccanti, da portare avanti**:
  - *Da far giudicare all'utente*: posizione dei tre tasti di navigazione nella home (a 1280x800 appaiono rialzati e a destra del centro, `prove/1.6-home-enforcing.png`).
  - *Da riguardare sul tablet al capitolo 2*: launcher a schermo spento e risveglio (a; in VM il percorso di spegnimento dello schermo è a posto, dopo una S3 vera lo schermo di una VM virtio-gpu resta fermo per un difetto del driver del kernel, solo VM) […] (testo completo in `analisi/storia-piano.md`)
  - *Grafica*: RADV non gestisce l'allocazione differita della swapchain di ANGLE, aggirato con una proprietà valida per tutti i driver, NVK non verificato (m); `-vga vmware` (vmwgfx) non arriva alla home, riguarda solo ospiti VMware/VirtualBox […] (testo completo in `analisi/storia-piano.md`)
  - *Sistema*: non si è trovato chi ricrea la taskbar all'avvio del launcher; il crash è tolto con un flag di rilascio nostro (`device/release/`) che vale per ogni prodotto compilato nell'albero, riferimento compreso (b) […] (testo completo in `analisi/storia-piano.md`)
  - *Rifiniture rimandate*: sfondo fisso, voci di Impostazioni che non aprono nulla (o, decisione dell'utente: "lo scopo era avere uno scheletro funzionante"); fuso orario UTC all'avvio, con la maschera di primo avvio (p) […] (testo completo in `analisi/storia-piano.md`)
- **Richiesta dell'utente (2026-12-04): convertibili 2-in-1** (cerniera a 360°, chassis DMI 31, tipo Lenovo Yoga): con la tastiera rivoltata dietro lo schermo devono comportarsi da tablet (tastiera a schermo, tocco, rotazione), con la tastiera davanti da portatile […] (testo completo in `analisi/storia-piano.md`)
- **Decisione dell'utente (2026-12-05): cuffie e microfono Bluetooth** — quando sono collegati, si usano loro sia per l'ascolto sia per il microfono (oggi il microfono delle cuffie, HFP, è spento perché in AOSP dipende dalla telefonia) […] (testo completo in `analisi/storia-piano.md`)
- Accesso al server: la chiave ssh del tablet è installata e vale fino al prossimo riavvio del server; dopo un riavvio servono utente e password, che non sono scritti nei documenti (chiederli all'utente).
- Decisioni dell'utente già prese (2026-11-27): firmware, si riusano quelli di Linux (pacchetto linux-firmware); chiavi di sicurezza solo in software, accettato.
- Decisione dell'utente del 2026-12-04: i firmware di Linux restano **tutti** nell'immagine (circa 2,1 GB compressi su 3,6 GiB della chiavetta), scelta di lungo periodo per la genericità; nessuno sfoltimento.
- Decisioni dell'utente del 2026-11-27 (sera): il nome della distribuzione è quello della cartella del progetto, CHUWI-ANDROID (quindi il nome di pacchetto `org.chuwiandroid…` resta) […] (testo completo in `analisi/storia-piano.md`)
- Firma dei pacchetti (decisione dell'utente del 2026-11-27): in questa fase si usano le chiavi di prova di AOSP per sistema, Chromium, WebView e app nostre; chiavi proprie solo se la distribuzione uscirà dall'uso personale o con la versione installabile. Secure Boot resta spento.
- Codec (decisione dell'utente del 2026-11-27): nel Chromium compilato da noi i codec H.264 e AAC sono accesi (`proprietary_codecs = true` in `app/browser/args.gn`), già dalla compilazione in coda.
- Icone (decisione dell'utente del 2026-11-27): set predefinito = tema Kora, quello di YASDE; dettagli in `FATTIBILITA.md`. Da inserire nel piano come fase del capitolo 4 (testo e gate da far approvare all'utente all'apertura del capitolo).
- Decisioni dell'utente del 2026-11-27: browser = Chromium compilato da noi; fase 4.5 = finestre automatiche (testo nuovo approvato e applicato).

## Rifiniture verso la versione definitiva (R-F, richiesta dell'utente del 2026-12-12, approvato il 2026-12-12)

Esito di `amici-14` (utente, 2026-12-12): installazione a testo e grafica su chiavetta USB riuscite, il sistema installato si avvia. Restano cinque rifiniture.
Decisioni dell'utente (2026-12-12): barra in basso **vuota**; voce del menu di avvio **resta "Installa AOSP Live"**; installatore a testo **in inglese**; diagnostica: tenere gli strumenti ma **nascosti** (proposta della sessione sotto).

- **F1 — Schermata principale pulita**: nessuna app fissata di serie, né nella barra in basso né sulla prima pagina (oggi c'è Firefox). Si sostituisce la disposizione iniziale del launcher di AOSP (Launcher3) con una vuota, con il meccanismo previsto da AOSP (overlay o pacchetto di personalizzazione). Firefox resta installato e predefinito, si apre dall'elenco delle app.
- **F2 — Nome dell'installer grafico "AOSP INSTALLER"**, uguale in ogni lingua (è un nome). La voce del menu di avvio resta "Installa AOSP Live".
- **F3 — Lingue dell'installer**: l'app segue la lingua del sistema: inglese di serie; se nella live l'utente cambia lingua, l'app parla la lingua scelta, anche se era già aperta (oggi l'app non ridisegna i testi al cambio di lingua). Traduzioni: inglese e italiano già fatte; si aggiungono francese, tedesco, spagnolo e portoghese (testi brevi); per le altre lingue resta l'inglese. L'installatore a testo del menu di avvio passa all'inglese.
- **F4 — Nel sistema installato l'installer non c'è**: né l'icona né l'app. Il vecchio metodo (icona accesa da un ricevitore all'avvio) sul tablet non ha funzionato, quindi serve un metodo che non dipenda da eventi di Android: nel sistema installato l'app viene tolta prima che Android la veda (all'avvio, nella modalità "sistema installato" che il primo stadio già riconosce). Il programmatore sceglie il meccanismo più semplice che regga, prova obbligatoria in QEMU: avvio dal disco installato, app assente (`pm list packages`), nessun rifiuto SELinux. Nella live l'app resta sempre visibile come oggi.
- **F5 — Diagnostica**: nell'immagine definitiva (`aosp-live-1.0.img`) non c'è nulla: niente app Diagnostica, scatola nera, Segnalibro, partizioni chuwi-log e RAPPORTI (variante di consegna, già pronta). Nelle immagini di prova per i tablet (`amici-N`) l'utente non vede nulla: via l'icona della Diagnostica e il riquadro Segnalibro; resta solo la scatola nera, invisibile, che scrive i registri sulla chiavetta e si legge dal server. (Un'app nascosta senza icona non si potrebbe avviare: adb è chiuso. La Diagnostica quindi nelle amici non c'è.) Spazio della scatola nera (dubbio dell'utente, 2026-12-12): nella definitiva non esiste; nelle amici scrive solo sulla sua partizione chuwi-log della chiavetta (512 MiB, tetto 400 MiB, cancella da sola i registri vecchi); senza quella partizione (sistema installato da un'amici, chiavetta senza chuwi-log) tiene in RAM solo gli ultimi 32 pezzi da 1 MiB per flusso. Mai /data, mai il disco interno.
- **Prove**: `prova-installa-app.sh` (nome, lingua inglese e cambio a italiano con l'app aperta, assenza nel sistema installato), `prova-installa-testo.sh` (testi in inglese), prova del launcher (schermata principale senza icone, Firefox nell'elenco), `prova-scatola-nera.sh` nella variante amici, `controllo-pacchetti.sh`, LIVE SERIALE; poi rete anti-regressione e `amici-15`.
- **Rischi**: F4 tocca l'avvio del sistema installato (prova obbligatoria dal disco installato); F1 se il meccanismo di AOSP per la disposizione iniziale non è disponibile in Android 17 si usa un overlay delle risorse del launcher.
- **Dopo l'esito di `amici-15`**: ricostruzione da zero, collaudo generale, consegna `aosp-live-1.0.img`.

## Nome neutro, installazione su disco, menu a due voci (R-I, richiesta dell'utente del 2026-12-11, approvato il 2026-12-11)

Esito di `amici-12` sui tablet (utente, 2026-12-11): cuffie USB-C OK, cuffie Bluetooth OK. Mancano tre cose per la versione 1.
Decisioni dell'utente (2026-12-11): nome **"AOSP Live"**; l'installazione **cancella tutto** il disco scelto; installer **come nelle live di Linux**: voce "Installa" nel menu di avvio (versione a testo) e app preinstallata nella live (versione grafica, a dito); dati installati **non cifrati** per ora. Supera la decisione del 2026-11-27 che rimandava l'installazione a dopo la versione 1 (FATTIBILITA §«Rimandato alla versione installata», da aggiornare).

**I5 — Correzioni dopo `amici-13` sui tablet (utente, 2026-12-12: "il lavoro e' da rifare")**
- **Difetto 1, nessuna icona dell'installer grafico** sul tablet (in QEMU, build di sviluppo, c'era). Causa: l'icona era spenta nel manifesto e la accendeva un ricevitore di `BOOT_COMPLETED` solo in live; sul tablet non e' successo. Correzione: si toglie il meccanismo. L'attivita' e' sempre accesa (niente `android:enabled="false"`, niente `LiveReceiver`); nel sistema installato l'app si apre e dice solo che l'installazione si fa dalla live (il ponte rifiuta gia' fuori dalla live: la sicurezza non cambia). Nome dell'icona uguale in ogni lingua: **"Installa AOSP Live"** (come la voce del menu di avvio).
- **Difetto 2, soglia di 16 GiB assurda**: una chiavetta da 14 GB veniva esclusa. Correzione: niente soglia fissa; lo spazio necessario si calcola dalla sorgente = partizioni copiate (allineate a 1 MiB, piu' tabella GPT) + 2 GiB minimi per i dati. Oggi il sistema occupa circa 4 GB, quindi bastano dischi da circa 6-7 GB (le chiavette da 8 GB vanno bene). Un disco troppo piccolo resta in elenco come escluso con la misura richiesta ("servono almeno N GB"), sia nel testo sia nell'app.
- Prove: `prova-motore-installa.sh` (disco appena sopra e appena sotto il necessario), `prova-installa-testo.sh` (chiavetta virtuale di dimensione normale, non piu' portata a 17 GiB), `prova-installa-app.sh` (icona presente senza attese; nel sistema installato l'app si apre con l'avviso e il ponte rifiuta); poi rete anti-regressione e `amici-14`.

**I1 — Nome neutro (piccolo, indipendente)**
- Si cambia solo ciò che si vede: titolo del menu di avvio (`CHUWI-ANDROID` → `AOSP Live`), righe di avanzamento e di errore del primo stadio a schermo (`chuwi-live:` → `aosp-live:`), marca, modello e produttore in Impostazioni → Informazioni (`PRODUCT_BRAND/MODEL/MANUFACTURER`), nome del file consegnato (`chuwiandroid-1.0-live.img` → `aosp-live-1.0.img`), testi di `USO.md`.
- Prima si fa l'elenco completo: avvio di `amici-12` in QEMU con schermata catturata e righe del registro che arrivano a schermo; tutto ciò che contiene "chuwi" e si vede va nella lista.
- Restano come sono i nomi interni (cartelle, pacchetti, proprietà `ro.vendor.chuwi.*`, parametri `chuwi.live=`, nomi GPT delle partizioni): cambiarli rompe prove e registri senza nulla di visibile. Le prove e la scatola nera che cercano `chuwi-live:` si adeguano.

**I2 — Motore di installazione (uno solo, usato da entrambe le versioni)**
- Programma C statico, nello stesso stile del primo stadio, presente nella ramdisk e nel sistema. Fa:
  1. elenca i dischi adatti: eMMC, NVMe, SATA, USB; **mai** il disco da cui è partita la live, mai le aree speciali dell'eMMC (`boot0/boot1/rpmb`), mai zram/loop; mostra modello e dimensione; rifiuta quelli sotto 16 GB;
  2. dopo la conferma scrive una tabella GPT nuova e copia dalla chiavetta: partizione EFI (con UUID nuovo), `super` (il sistema), `metadata` pulita; `userdata` occupa il resto del disco, vuota (la formatta Android al primo avvio: è già `formattable` nel fstab);
  3. riscrive la configurazione di avvio del disco installato: niente `chuwi.live=` (cioè avvio normale di Android con dati sul disco: il percorso esiste già nel primo stadio), una sola voce, menu nascosto;
  4. rilegge e confronta le impronte di quanto copiato; dà l'avanzamento in percentuale in righe leggibili da una macchina (le usa l'app).
- Fonte: le partizioni della chiavetta; se la live era partita in RAM e la chiavetta è stata tolta, chiede di rimetterla.
- Codice delicato (scrive sui dischi): lo scrive un agente Sonnet, la sessione principale controlla riga per riga la scelta dei dischi e le conferme.

**I3 — Versione a testo, dal menu di avvio**
- Menu di avvio **visibile** con due voci: **"AOSP Live"** (predefinita, parte da sola dopo 5 secondi) e **"Installa AOSP Live"** (`chuwi.installa=1`). Supera il menu nascosto a una voce di R-A9.
- Con `chuwi.installa=1` il primo stadio non avvia Android: lancia il motore in modo interattivo sullo schermo. Si scrive il numero del disco, poi `CANCELLA` per confermare; avanzamento; a fine lavoro "togli la chiavetta e premi Invio" e riavvio.
- Serve la tastiera (agganciata o USB). Tastiera USB e i8042 sono già nel kernel, non come moduli.

**I4 — Versione grafica, app nella live**
- App "Installa AOSP Live" con icona, **solo nella live**: nel sistema installato si nasconde da sola. Una schermata: elenco dei dischi, avviso rosso che il disco verrà cancellato, due conferme, barra di avanzamento, pulsante "Riavvia".
- Il lavoro vero lo fa il motore, lanciato da un servizio di init dedicato con regole SELinux strette: solo quel programma può scrivere sui dischi, e solo dopo la conferma; l'app gli passa il disco scelto e ne legge l'avanzamento.

**Prove (QEMU)**
- Installazione a testo e grafica dalla live (chiavetta USB virtuale) su un disco NVMe virtuale vuoto. Poi avvio dal solo disco installato: Android parte, un'app installata e un'impostazione cambiata restano dopo un riavvio.
- Sicurezza: la chiavetta della live non compare mai fra i dischi; un disco piccolo viene rifiutato; si annulla a ogni domanda senza toccare nulla (impronta del disco identica).
- Installazione su una seconda chiavetta USB virtuale e avvio da quella.
- Menu con due voci (`prova-menu.sh`); nome neutro in Impostazioni e a schermo.
- Prove esistenti tutte SI, rete anti-regressione, poi un'immagine `amici-13`.

**Sui tablet (dopo)**
- Il menu si usa con la tastiera. Da verificare se il firmware Chuwi fa muovere il menu anche con i tasti del volume. Se no, senza tastiera parte la live e si usa l'app.
- Installazione sull'eMMC interno: il firmware deve trovare l'avvio sul disco interno (percorso di riserva `EFI/BOOT/BOOTX64.EFI`). Se resta la vecchia voce "Windows Boot Manager" e il firmware non va avanti da solo, serve un'aggiunta per registrare la voce di avvio.

**Rischi e limiti**
- Il motore cancella dischi: un errore nella scelta del disco è il rischio più grave. Per questo ci sono le esclusioni fisse, due conferme e le prove con impronte dei dischi.
- Installazione su chiavetta USB: vold di Android potrebbe trattare le partizioni della chiavetta da cui si avvia come memoria rimovibile; va provato.
- Aggiornamento del sistema installato: per ora solo reinstallazione, che cancella i dati. Aggiornare mantenendo i dati sarà un lavoro successivo.

**Ordine e parallelo**
- I1 in parallelo a tutto il resto.
- I2 e I3 in sequenza, perché toccano gli stessi file (primo stadio, menu).
- I4 parte insieme a I2: l'interfaccia del motore (comandi e righe di avanzamento) si fissa prima.
- Schede in `PROBLEMI.md`; `USO.md` e `FATTIBILITA.md` vanno aggiornati.

## Cuffie USB-C e jack (R-A11, richiesta dell'utente del 2026-12-11)

- **Obiettivo**: auricolari USB-C digitali con microfono (il modello dell'utente funziona su Linux: è una scheda audio USB) usati da Android per ascolto e microfono; nello stesso giro AUD-01, cuffie con jack da 3,5 mm (uscita sulle cuffie e microfono delle cuffie al posto di quello interno).
- **Causa**: driver `snd-usb-audio` già nell'immagine; la nostra `audio_policy_configuration.xml` dichiara solo primary, r_submix e bluetooth, quindi il modulo `usb` dell'HAL AIDL di AOSP (`ModuleUsb`) non esiste per Android. Il jack: nella policy mancano i dispositivi `Wired Headset`/`Wired Headphones`/`Wired Headset Mic` e nessuno segue il rilevamento del jack.
- **Passi**: (1) includere la configurazione USB standard di AOSP (`usb_audio_policy_configuration.xml`) e verificare che l'HAL AIDL la carichi; sepolicy se serve; (2) jack: dispositivi cuffie nella policy e collegamento al rilevamento (evento `SW_HEADPHONE_INSERT`/`SW_MICROPHONE_INSERT` del kernel → servizio input di AOSP `config_useDevInputEventForAudioJack`), restando su componenti AOSP; (3) prove in QEMU: `-device usb-audio` (solo uscita) e, se possibile, una scheda USB con microfono simulata; (4) prova sul tablet con la prossima `amici`.
- **Rischi**: cambiare la policy può spostare il suono dove non serve (altoparlanti muti) → prova audio completa; il jack sul tablet non è provabile in QEMU.
- **Criteri**: in QEMU la scheda USB compare come `USB headset`/`USB device` e il suono ci va; prove audio esistenti tutte SI; sul tablet: ascolto e microfono con gli auricolari USB-C e con le cuffie col jack.

## Verso la versione 1 (R-A10, punti 1-2-3 chiesti dall'utente il 2026-12-10, piano in attesa di OK)

Obiettivo: prove del browser su Firefox, avvio ancora più rapido, poi la consegna (6.1 → 6.2 → 6.5 → 6.6) su un'unica immagine finale.

- **Punto 1 — prove del browser su Firefox** (ramo `binario-A10-prove-firefox`, subito: tocca solo le prove). `prova-microfono-browser.sh`, `prova-pagina-fotocamera-qemu.sh`, `pagina-fotocamera.sh`, `pagina-microfono-tablet.sh`, `orologio-uscita-qemu.sh` e le voci di `collaudo.sh` oggi aprono Chromium: passano a Firefox (`org.mozilla.firefox`), con i permessi di microfono e fotocamera concessi dalla prova e non a mano. Chiude le note "prova automatica sospesa" di AUD-19 e FOT-23/24/25/26/38. Rischio: Firefox non accetta i parametri di avvio di Chromium per i permessi finti → si usano le preferenze di Firefox (`media.navigator.permission.disabled`, flussi finti) scritte nel profilo dalla prova.
- **Punto 3 — avvio più rapido** (ramo `binario-A10-avvio`). Prima una misura (bootchart/`dmesg`/logcat di QEMU) di dove va il tempo fra init e `sys.boot_completed`; poi, solo per ciò che la misura giustifica: app di /product e /system_ext precompilate (dexpreopt) invece di compilarle al primo avvio; APEX che il tablet non usa fuori dall'immagine (solo se non toccano funzioni attive); rifiuti SELinux rumorosi. Stima 2-4 s. Rischio: togliere un APEX necessario → rete anti-regressione e tutte le prove QEMU.
- **Punto 2 — consegna**. (a) Variante di consegna `CHUWI_CONSEGNA=true` = amici (userdebug con adb chiuso, decisione del 2026-12-07) senza Diagnostica e senza riquadro Segnalibro (decisione del 2026-12-09); VLC resta. (b) 6.1: `rifiuti-selinux.sh` su un giro completo e controllo delle regole larghe. (c) 6.2: "mega-ricompilata" da zero con `ricostruisci.sh --esegui` e WebView/Chromium alla stabile del momento (decisione del 2026-12-06), dopo che 1 e 3 sono in main. (d) 6.5: `collaudo.sh` sull'immagine ricostruita. (e) 6.6: immagine archiviata con impronta e numero di versione, `USO.md` rivisto con l'utente (14 punti dubbi), limiti noti in `FATTIBILITA.md`; prova finale sui due tablet.
- **Decisione dell'utente (2026-12-10)**: punti 1-2-3 approvati; nella consegna si toglie tutta la scatola nera (registratore, partizioni `chuwi-log` e `RAPPORTI`) oltre a Diagnostica e Segnalibro.
- **Esiti (2026-12-10)**: punto 1 fatto (`binario-A10-prove-firefox` d4a7bc5, 5 prove SI in QEMU; soglie di correlazione del microfono allargate per l'AGC di Firefox). Punto 3: misura fatta (avvio diretto del kernel ~8 s; dexopt al primo avvio 1,75 s; init fermo ~1,4 s su `chuwi_gpu_scelta`/`chuwi_schermo_scelta`), dexpreopt `verify` per Firefox/VLC/WebView (`binario-A10-avvio` bb66a5d, -0,6 s di dexopt); proposte non applicate: APEX inutili, scelta GPU fuori dal percorso bloccante.
- **In main (2026-12-10 sera)**: punto 1 (`9db6119`), punto 3 dexpreopt (`39f30d6`), punto 2a variante di consegna (`878ba83`: `CHUWI_CONSEGNA=true`, `prepara-tablet.sh --consegna` → `chuwiandroid-1.0-live.img`, `prova-live-seriale.sh` per le immagini con adb chiuso; consegna in QEMU: boot_completed 14,6 s, partizioni senza chuwi-log/RAPPORTI). Revisore APPROVATO su tutti. Prossimo: 2b (SELinux 6.1).
- **Decisione dell'utente (2026-12-10 notte)**: per l'avvio si tolgono gli APEX inutili al tablet, a piccoli gruppi misurando dopo ognuno (prima i più isolati: uwb, nfcservices, healthfitness, ondevicepersonalization, virt, uprobestats); la scelta GPU in parallelo resta per dopo la versione 1.
- **Decisione dell'utente (2026-12-11)**: APEX lasciati tutti. Toglierli richiederebbe patch ad AOSP (bootclasspath, `base_system.mk`) e la misura vera dà ~0,1 s di guadagno; il punto 3 si chiude con il solo dexpreopt.
- **Ordine**: 1 e 3 in parallelo → revisore → main → 2a → 2b → rete anti-regressione → 2c (ore di build) → 2d → `amici-11`/immagine di consegna sui tablet → 2e.
- **Criteri**: prove del browser SI con Firefox in QEMU; boot_completed in QEMU sotto i ~17,5 s attuali con tutte le prove SI; collaudo generale SI sull'immagine ricostruita da zero; immagine di consegna avviata sui due tablet.

## Avvio più rapido e pulito, menu, lingua (R-A9, approvato dall'utente il 2026-12-09 tardi: P1-P6 tutti) → `amici-10`

**Stato al 2026-12-12 (sera): AOSP-17-V1.0 PUBBLICATA** in /media/DOWNLOAD/AOSP-17-V1.0.img (sha256 b549bad1…6f1f, 3,4 GB), build di consegna da main 3dc0431 (codice dell'immagine identico ad amici-15, provata sui tablet): PROVA MOTORE INSTALLA, controllo consegna (nessuna Diagnostica ne' scatola nera), LIVE SERIALE --consegna (17,8 s), PACCHETTI: SI; partizioni senza chuwi-log ne' RAPPORTI; app: Firefox, VLC, AOSP INSTALLER. amici-15 cancellata. Copia in lavoro/consegna-v1.

**Stato al 2026-12-12 (sera, decisione dell'utente)**: ricostruzione da zero rinviata al prossimo grosso aggiornamento di Android 17 o ad Android 18 (non serve a pubblicare: verifica solo che il progetto si ricostruisca da sé). Fino al passo 19 di 22 compreso tutto OK in `out-zero` (corretti oggetti crt del passo ndk, verifica Mesa, pacchetti facoltativi); prove del capitolo 1: 2 NO di prova, non dell'immagine (ESC: ProvaEsc non compilata; MODULI: commento contato come comando), corretti, riprendere con `ricostruisci.sh --esegui --nome ricostruzione-v1 --da prova-esc-apk`. Ora: build di consegna in `out` e pubblicazione di `AOSP-17-V1.0.img`.

**Stato al 2026-12-12 (consegna in corso)**: esito di `amici-15` (utente): funziona, installazione a testo e grafica riuscite (il primo riavvio continuo era una scrittura interrotta della chiavetta sulla porta USB 3 `2-9`, non un difetto dell'immagine). Decisione dell'utente: progetto al termine, pubblicare **`AOSP-17-V1.0.img`** dopo tutte le verifiche ("Tutto prima"): 1) ricostruzione da zero (`ricostruisci.sh --esegui --nome ricostruzione-v1`, avviata 12:39 da ffe6463); 2) collaudo generale sui prodotti di out-zero; 3) build di consegna (`CHUWI_CONSEGNA=true`) e `prepara-tablet.sh --consegna`; 4) copia in /media/DOWNLOAD come `AOSP-17-V1.0.img` con sha256, cancellando amici-15.

**Stato al 2026-12-12 (pomeriggio)**: esito di `amici-14` (utente): installazione a testo e grafica su chiavetta USB riuscite, il sistema installato si avvia. R-F (rifiniture) fatto, main 3011d61: home vuota (F1), "AOSP INSTALLER" con 6 lingue e ridisegno al cambio di lingua (F2/F3), installatore a testo in inglese con conferma ERASE, installer nascosto nel sistema installato da init (bind mount, F4), amici senza Diagnostica/Segnalibro/RAPPORTI con scatola nera invisibile, consegna anche senza canale di diagnosi (F5). Rete anti-regressione ffa69eb..b4725af: 4 confermati bassi, corretti (c68bd5d); in prova corretti anche pilota (righe del kernel) e sepolicy (sysfs_loop/sysfs_dm). `amici-15` pronta in /media/DOWNLOAD (sha256 05629ba8…550c): MOTORE, INSTALLA TESTO, INSTALLA APP, MENU, SCHERMATA VUOTA, SCATOLA NERA, PACCHETTI, LIVE SERIALE (15,9 s): SI. amici-14 cancellata. Poi: ricostruzione da zero, collaudo, consegna `aosp-live-1.0.img`.

**Stato al 2026-12-12 (mattina, dopo l'esito dell'utente)**: `amici-13` bocciata sul tablet (icona dell'installer grafico assente, chiavetta da 14 GB rifiutata dalla soglia di 16 GiB). Corretto in I5 (main ffa69eb): icona sempre accesa "Installa AOSP Live", spazio necessario calcolato dalla sorgente (~5,5 GB). Rete anti-regressione bda6e1c..3d94743: 3 confermati, tutti corretti (18078b0); prova del motore resa deterministica (363ecb0). `amici-14` pronta in /media/DOWNLOAD (sha256 9644d597…0013): PROVA MOTORE, INSTALLA TESTO, INSTALLA APP, MENU, PACCHETTI, LIVE SERIALE (15,8 s): SI. amici-13 cancellata. Da provare sui tablet: come per amici-13.

**Stato al 2026-12-12 (mattina)**: `amici-13` pronta in /media/DOWNLOAD (sha256 217d00b2…893a), da main eda4ca5: R-I completo (I1 nome neutro "AOSP Live", I2 motore `chuwi-installa` + installatore a testo dal menu, I3 menu a due voci, I4 app grafica InstallaLive) con le correzioni della rete (628c156). QEMU: PROVA INSTALLA TESTO, MENU, PACCHETTI, PREPARA TABLET, LIVE SERIALE: SI (16,4 s). Da provare sui tablet: menu a due voci (serve tastiera; senza, la live parte dopo 5 s), nome neutro, installazione a testo e da app su chiavetta USB e/o eMMC interna (cancella il disco), avvio del sistema installato e dati che restano dopo il riavvio, firmware che trova il disco installato (LIV-28). Poi: 2c ricostruzione da zero, 2d collaudo, consegna `aosp-live-1.0.img`.

**Stato al 2026-12-11 (sera)**: `amici-12` pronta in /media/DOWNLOAD (sha256 2c3177b3…42ec), codice di main f099ca3 (poi solo documenti, df7a2ef): SELinux 6.1 + cuffie R-A11 + correzioni della rete (binario-A12-rete: AUD-21 prune, STR-35, STR-62 soglia tarata 5 dB, AUD-02 copertura usb-prima, APP-32 dexpreopt reale). Rete anti-regressione b88e64a..f099ca3, terzo giro: solo CMP-16 (documento, corretto) e la deroga dichiarata SEL-10/17 su default_prop (non etichettabile, check_prop_prefix). QEMU LIVE SERIALE: SI (15,8 s). Da provare sui tablet: JBL Tune 310C (ascolto, cambio automatico, microfono, tre tasti), jack 3,5 mm del Hi10 X1, microfono in Firefox. Poi: 2c ricostruzione da zero, 2d collaudo, consegna.

**Stato al 2026-12-11 (pomeriggio)**: `amici-11` solo prova interna, NON per i tablet (decisione dell'utente: niente immagini incomplete; tolta da /media/DOWNLOAD). Prossima per i tablet: `amici-12` con le correzioni di `binario-A12-rete`, dopo revisore e rete. amici-11 era, da main 834d8c9: SELinux 6.1 (d074699, revisore APPROVATO) + R-A11 cuffie USB-C e jack (revisore APPROVATO); QEMU LIVE SERIALE: SI (boot_completed 15,4 s). Rete anti-regressione b88e64a..834d8c9: 4 confermati (AUD-21 prune con Wired Headset Mic, STR-35 grep -q in crea-immagine/prepara-browser, AUD-19/STR-62 microfono-browser instabile senza confronto) → ramo `binario-A12-rete` in corso; nessuno tocca i due Chuwi. Da provare sui tablet: JBL Tune 310C (ascolto, cambio automatico, microfono, tre tasti), jack 3,5 mm del Hi10 X1, microfono in Firefox.

**Stato al 2026-12-10 (giorno)**: l'utente riferisce esito positivo di `amici-10` sui tablet ("i feedback sono positivi"). `binario-A9` (con `integrazione-37`) unito in main (`40896d9`). R-A9 chiuso. Restano: prove audio/fotocamera del browser da adattare a Firefox; dopo: dexpreopt in /product, apex inutili, rifiuti SELinux rumorosi; consegna 6.6 senza Diagnostica e Segnalibro.

**Stato al 2026-12-09 sera**: `amici-9` (solo Firefox, integrazione-37 @ 3823e8f; rete anti-regressione 890063c..3823e8f senza regressioni di prodotto; correzioni strumenti 569a895+fe7aa39 approvate) è in /media/DOWNLOAD, sha256 2be85470…ddb1; amici-8 cancellata. Sessione chiusa dall'utente: alla ripresa chiedere l'OK su P1-P6 per `amici-10`. Da verificare sul tablet con amici-9: Firefox pagina router + Consenti a mano (APP-33), microfono/fotocamera in Firefox, tempo di avvio.

**Stato al 2026-12-10, notte**: `amici-10` pronta in /media/DOWNLOAD (sha256 32e53480…a561), dal ramo `binario-A9` @ b88e64a (base integrazione-37). Fatto: P1 menu nascosto a una voce, P2 en_US, P3 quiet + log_buf_len=16M + avanzamento a schermo, P4 ISH a `on init` in background, P5 scelta RAM/chiavetta con misura della velocità, P6 solo `parallel_restorecon` (il main loop parallelo lasciava /dev/dri vuota), VLC in ogni variante senza spezzone di prova in amici. QEMU: boot_completed da ~26,8 s a ~17,5 s; tutte le prove SI; revisore APPROVATO (tre giri); rete anti-regressione: 13 rilievi confermati, tutti corretti o annotati. Da verificare sui tablet: tempo di avvio (scatola nera), scelta automatica sul Max (attesi ~40-50 s), righe a schermo, menu con tasto premuto, Firefox (router, microfono/fotocamera). Dopo l'esito sui tablet: binario-A9 (con integrazione-37) in main. Prove audio/fotocamera nel browser da adattare a Firefox.

**Decisione dell'utente (2026-12-09, tarda sera)**: amici-9 non si prova sui tablet; si va direttamente a `amici-10` come versione "quasi definitiva" con P1-P6 tutti (P6 si toglie solo se le prove QEMU non lo reggono). Diagnostica e Segnalibro restano ancora in amici-10. Nello stesso giro: VLC in `PRODUCT_PACKAGES` (decisione del 2026-12-09). Le correzioni a `prepara-tablet` (`super.img`, STR-57) e `sincronizza.sh` (cartelle residue, STR-56) risultano già in `integrazione-37`: arrivano in main con essa. Ramo `binario-A9` da `integrazione-37`. Le verifiche su Firefox (router, microfono/fotocamera) passano ad amici-10.

Richieste dell'utente del 2026-12-09. Analisi dei registri (X1 e Max con amici-8, QEMU): X1 `sys.boot_completed` 56,7 s dall'avvio del kernel (21 s prima di init, coldboot 11 s di cui 7,8 s per `intel_ish_ipc` in timeout "ISH: hw start failed", 5,6 s di init fermo ad aspettare /dev/dri dietro la coda di ueventd); Max 95 s, di cui ~82 prima di init: la copia in RAM di ~3,1 GB va a ~40 MB/s (chiavetta o porta lenta); QEMU 14 s. A schermo passa tutto: nessun `quiet`/`loglevel`, il primo stadio scrive ogni riga due volte.
- **P1 Menu**: una sola voce "Avvia live" (`chuwi.live=auto`); menu nascosto (timeout 0: si apre tenendo premuto un tasto all'avvio). Le voci ram/chiavetta/diagnosi escono dal menu (restano i parametri, per le prove). Guadagno: 3 s.
- **P2 Lingua**: `PRODUCT_LOCALES := en_US it_IT` (predefinito inglese americano, italiano selezionabile).
- **P3 Messaggi**: riga di comando dei tablet con `quiet loglevel=3` (il buffer del kernel e la scatola nera restano completi), `log_buf_len=16M` (oggi 128 KiB: la scatola nera perde i primi 20-80 s), primo stadio con 4-5 righe di avanzamento a schermo e il resto solo nel registro; prove QEMU con `console=ttyS0 loglevel=7`.
- **P4 ISH**: `intel_ish_ipc` non caricato durante il coldboot ma in background dopo l'avvio (resta disponibile per i PC che hanno sensori sull'ISH). Guadagno misurato sull'X1: ~7,8 s.
- **P5 Scelta automatica RAM/chiavetta**: il primo stadio misura la velocità della chiavetta (lettura di 64 MiB) e sceglie la RAM solo se la copia sta sotto ~20 s, altrimenti avvia dalla chiavetta. Guadagno stimato sul Max: da 95 s a ~40-50 s; nessun cambiamento sull'X1 (chiavetta veloce).
- **P6 ueventd parallelo** (`parallel_ueventd_main_loop`, `parallel_restorecon`): stima 2-4 s, rischio medio-basso.
- **Dopo** (non in amici-9): dexpreopt delle app in /product e apex inutili al tablet fuori dall'immagine (stima 2-4 s), rifiuti SELinux rumorosi.
- **Rischi**: P5 tocca il primo stadio (codice delicato: lo scrivo/rivedo io); P6 cambia l'ordine degli eventi; con `quiet` le prove che leggono la seriale vanno adeguate.
- **Criteri**: QEMU con tutte le prove SI, menu con una voce, `ro.product.locale=en-US`; registro con l'avvio completo dal primo istante; rete anti-regressione; poi `amici-9`. Sui tablet: tempo di avvio misurato dalla scatola nera.

## Firefox al posto di Chromium come browser (R-A8, approvato e fatto) → `amici-9`

Richiesta dell'utente dopo la prova di `amici-8` (entrambi i tablet "va bene così").
- **Obiettivo**: il browser dell'immagine diventa Firefox ufficiale di Mozilla (`org.mozilla.firefox`, APK x86_64 della versione stabile da archive.mozilla.org, firma di Mozilla mantenuta: `PRESIGNED`), browser predefinito. Chromium browser (`org.chromium.chrome.stable`) esce dall'immagine.
- **Resta**: il WebView di sistema compilato da noi da Chromium (`com.android.webview`): serve alle app che mostrano pagine web, Firefox non lo sostituisce.
- **Passi**: script `app/browser/scarica-firefox.sh` (versione in `VERSIONE-FIREFOX`, sha256 verificato con i checksum di Mozilla) che prepara `prebuilt/` con modulo `Firefox`; `frammento-prodotto.mk` installa `Firefox` + `ChuwiWebView`; browser predefinito; elenco pacchetti (`device/pacchetti/`), LEGGIMI, licenze (MPL-2.0, marchio Mozilla: binario non modificato); prove (`prova-browser.sh` e prove che aprono pagine nel browser) con pacchetto Firefox; scheda in PROBLEMI.md.
- **Rischi**: Firefox fuori da Play Store non si aggiorna da solo (si aggiorna con l'immagine o installando l'APK nuovo); le prove automatiche di microfono/fotocamera nel browser vanno adattate ai permessi di Firefox; spazio: Firefox ~100 MB nella partizione product (controllare che ci stia).
- **Criteri**: in QEMU Firefox si apre, carica una pagina e risulta browser predefinito; WebView nostro ancora attivo; rete anti-regressione; poi `amici-9`.

## Avvio: stato dei connettori via ioctl DRM (R-A7, approvato dall'utente il 2026-12-09) → `amici-8`

Prova di `amici-7` sull'Hi10 X1 (2026-12-09): tutto funziona; nei registri `chuwi-gpu-scelta` perde ~4,7 s all'avvio perché legge `/sys/.../cardN-<conn>/status` prima che ueventd (coda arretrata dopo un coldboot di 12 s) ne faccia il restorecon: EACCES, tentativi fino alla scadenza, tutti i connettori "non collegati" (SEL-38, c'era già in amici-6).
- **Obiettivo**: il servizio legge lo stato dei connettori con `DRM_IOCTL_MODE_GETRESOURCES` + `DRM_IOCTL_MODE_GETCONNECTOR` su `/dev/dri/cardN` (senza libdrm, senza master); sysfs `status` resta solo come ripiego se l'ioctl fallisce, senza tentativi lunghi.
- **File**: `grafica/scelta/gpu_scelta.c` (`leggi_status_connettore`, `scansiona`), `grafica/sepolicy/chuwi_gpu_scelta.te` (ioctl su `gpu_device` limitati se possibile con `allowxperm`, senza violare i neverallow), prove host del servizio se presenti; scheda SEL-38 in `PROBLEMI.md` (causa vera: ordine degli eventi in ueventd, non la regex).
- **Rischi**: nodo `cardN` non ancora presente (il servizio lo aspetta già); ioctl rifiutato da SELinux → ripiego sysfs come oggi; QEMU virtio-gpu deve dare lo stesso esito.
- **Criteri**: build di sviluppo in QEMU senza rifiuti `status`/ioctl di `chuwi_gpu_scelta`, scelta della GPU invariata, nessun "non leggibile"; rete anti-regressione senza regressioni; poi `amici-8` (unica immagine per i due tablet, l'amico prova direttamente questa).

**`amici-8` pronta (2026-12-09, 10:43)**: `lavoro/amici-8/live.img` e `/media/DOWNLOAD/amici-8.img`, sha256 `5f93cc91…4ca638`, ramo `integrazione-37` (`890063c`). Revisore APPROVATO; rete anti-regressione (27 agenti) su `c3424be`: 5 confermati minori (ripiego con tentativi, prova isolata dalla /dev vera, schede GRA-29/SEL-38) corretti in `80f4798`/`890063c`; QEMU tablet-36: tutte le prove SI, nessun rifiuto di `chuwi_gpu_scelta`, servizio ~1,1 s. Da verificare sui tablet: nella scatola nera "connettori via ioctl", nessun rifiuto su `status`, avvio più rapido; sull'Hi10 Max anche Bluetooth e standby.

## Correzioni dalla prova di `amici-6` (R-A6, approvate dall'utente il 2026-12-08 sera)

Problemi riferiti dall'utente, uguali sui due tablet: (1) sfondo bianco intorno alle icone; (2) il cursore della luminosità non regola lo schermo; (3) barra di ricerca della home fissa e non eliminabile; (4) manca lo screenshot (intero o di una porzione): c'è solo la registrazione. Sfondi OK. Registri: Hi10 Max (`amici-5`) e Hi10 X1 (`amici-6`, `lavoro/x1-scatola-20261208`).

| Passo | Causa | Correzione |
|---|---|---|
| A6-1 icone | decisione dell'utente: per ora icone di Android | togliere da `integrazione-37` il ramo `binario-4-H-icone` (pacchetto ChuwiIconeKora e patch `patch-aosp/launcher/0001`); schede APP-28/29 aggiornate |
| A6-2 luminosità | la voce SELinux del 2026-12-07 prevede `.../backlight/<nome>/`; con i915 `intel_backlight` sta sotto il connettore (`.../drm/cardN/cardN-eDP-1/intel_backlight/`): i file restano `sysfs`, drm_hwcomposer non legge `bl_power` (rifiuto `avc` sui due tablet, `drmhwc: Could not read power`), non dichiara la luminosità e il cursore non fa nulla. C'era già in `amici-5` | già corretta in `binario-6-A-hw` (SEL-38); in più la prova `grafica/prove/prova-scelta.sh` con la struttura i915 |
| A6-3 barra di ricerca | QSB standard di Launcher3 nella fila in basso (`Hotseat.java:112`, `OseWidgetView`): senza servizi Google è una pillola che apre il browser e non si può togliere; c'era anche prima | overlay di risorse su Launcher3 con altezza 0 (`qsb_widget_height`, `qsb_shadow_height`, `qsb_default_widget_height`); se lascia un vuoto, patch minima che usa il QSB vuoto già previsto (`NoOpQsbFactory`) |
| A6-4 screenshot | il riquadro "Registra schermo" di Android 17 apre la barra unificata (screenshot o registrazione, schermo intero / porzione / finestra) solo con `config_enableLargeScreenScreencapture` = true, che AOSP accende per i desktop e non per i tablet; i flag sono già accesi | overlay di SystemUI con quella risorsa a true; in più restano la voce "Screenshot" del menu del tasto di accensione e Meta+Ctrl+S / Stamp da tastiera |

Insieme ai rami già pronti (`binario-bt-risveglio`, `binario-6-A-hw`, `binario-prepara-super`, `binario-uso`) in `integrazione-37`. Verifica: build di sviluppo per QEMU (foto della home senza barra, barra di cattura con "Screenshot" e "Porzione", etichette della retroilluminazione con la prova), poi una sola immagine `amici-7` per i due tablet.

**Rischi**: con la barra a altezza 0 può restare uno spazio vuoto in basso (si vede in QEMU); la barra di cattura per schermi grandi è nuova e va provata anche a schermo bloccato. Nota sul Wi-Fi dell'Hi10 X1: senza WoWLAN la scheda Intel si scollega a ogni standby e si ricollega in 1-2 s dal risveglio (atteso, WIF-14).

**Completato quando**: in `amici-7` icone di Android, luminosità regolabile, nessuna barra di ricerca fissa, screenshot intero e di una porzione dal riquadro rapido; nessun rifiuto `avc` su `bl_power` nella scatola nera.

**`amici-7` pronta (2026-12-08, 23:03)**: `lavoro/amici-7/live.img` e `/media/DOWNLOAD/amici-7.img`, sha256 `ef6b8217…0f76d`, ramo `integrazione-37` (`70ff61f`): R-A6 (icone Android, luminosità SEL-38, barra di ricerca TOC-30, screenshot APP-31) + Bluetooth solo Realtek (BLU-16) + SEL-38..41 + STR-57 + USO.md. Prove QEMU sulla build di sviluppo `tablet-35`: `QSB: SI`, `CATTURA: SI`; rete anti-regressione (23 agenti) 7 punti confermati e corretti, delta finale senza regressioni. Da verificare sui tablet: luminosità, home senza barra, screenshot, icona di Chromium con quadrato bianco (icona non adattiva?), Bluetooth senza reset e senza risvegli spuri sull'Hi10 Max.

## Correzioni dalla prova di `amici-5` sull'Hi10 Max (R-A5, proposta del 2026-12-08 sera, in attesa di OK)

Fonte: scatola nera di `amici-5` (un avvio, 2026-12-08 17:00 → 18:35), archivio `~/log-chiavetta-android-20261208.zip`. Problemi riferiti dall'amico: (1) gli APK non si installano; (2) il Wi-Fi continua a scollegarsi; (3) la ripresa dallo standby è molto lenta.

**Causa comune di (2) e (3)**: la sospensione con il Wi-Fi collegato fa entrare la scheda Realtek in WoWLAN (risveglio da rete), perché il nostro `hal/wifi/etc/wpa_supplicant.conf` (copiato dal modello di AOSP) contiene `wowlan_triggers=magic_pkt`. Il firmware della RTL8851BE (`rtw89_8851be`) non risponde: 6 `c2h reg timeout` da ~6 s per ogni ciclo (112 in tutto), cioè ~18 s per entrare e ~18 s per uscire, poi spesso "Some devices failed to suspend" e `Unknown wakeup reason 0`. Con il Wi-Fi scollegato i cicli non hanno timeout (17:42-17:56). Effetti: tasto di accensione premuto durante un ciclo → `Screen on took 18552 ms`; intanto il router non riceve risposte e scollega il tablet (beacon loss, deauth motivo 7 "Class 3 frame", "disassociated due to inactivity", `wiphy_resume returns -110`).

**(1) APK**: nei registri non c'è nessun tentativo di installazione (né PackageInstaller né file `.apk` aperti fra le 17:00 e le 18:35). PackageInstaller, DocumentsUI e il permesso `REQUEST_INSTALL_PACKAGES` di Chromium ci sono. Servono dall'amico: come ha provato (da Chromium o da File), quale app e il messaggio che compare.

| Passo | Cosa | Dove |
|---|---|---|
| A5-1 | Togliere `wowlan_triggers=magic_pkt` da `wpa_supplicant.conf`, per tutte le schede (come fanno le distribuzioni Linux: niente WoWLAN di serie). In sospensione la scheda si spegne davvero; al risveglio, se il router ha scollegato il tablet, Android si ricollega da solo in pochi secondi | ramo `binario-A5-wowlan` da `integrazione-35` |
| A5-2 | Prova in QEMU dell'installazione di un APK x86_64/universale scaricato con Chromium e aperto da Chromium e da File; se fallisce si corregge | prova nuova o a mano, rapporto in `lavoro/A5` |
| A5-3 | Schede in `PROBLEMI.md` nello stesso commit: WIF-14 (WoWLAN e firmware rtw89), SOS-08 (ripresa lenta, stessa causa), APP per gli APK quando la causa è nota; regola per altri dispositivi (WoWLAN spento di serie) | `PROBLEMI.md` |
| A5-4 | Build, `prepara-tablet`, collaudo; prova sul tablet dell'utente (Hi10 X1, Intel): sospensioni, risveglio rapido, Wi-Fi che resta o si ricollega; poi una sola immagine `amici-6` per l'amico | server, tablet |

**Rischi**: senza WoWLAN un pacchetto in arrivo non sveglia più il tablet (nessuna app nostra ne ha bisogno: niente push senza servizi Google); dopo un sonno lungo il Wi-Fi può ricollegarsi in qualche secondo. Non tocca il Bluetooth (riavvii dell'HAL e reset `usb 3-10` al risveglio ancora presenti: SN-2, da guardare a parte).

**Stato (2026-12-08, 19:00)**: OK dell'utente al piano. A5-1 e A5-3 fatti nel ramo `binario-A5-wowlan` (`f9f702b`, worktree `lavoro/A5/progetto`; schede WIF-14 e SOS-08), rivisti dalla sessione principale. Il giro di build (`scratchpad/A5/giro-a5.sh`, registro `log/A5-giro.txt`) aspetta la fine del collaudo di `tablet-34`, poi sincronizza dal ramo, compila e lancia `prepara-tablet amici-6` (variante amici: una sola immagine per entrambi i tablet, ribadito dall'utente). A5-2 (APK) chiuso: l'utente riferisce "apk a posto" (2026-12-08 sera), nessun difetto; nel collaudo di `tablet-34` `giro-app` installa e avvia già un APK dal file manager (OK).

**Aggiornamento (19:12)**: su richiesta dell'utente `amici-6` contiene anche i tre rami 4-H (sfondi e temi, icone Kora, rifiniture): unione in `integrazione-36` (`ccea1b5`, worktree `lavoro/integrazione-36/progetto`; APP doppie rinumerate: icone APP-28/29, rifiniture APP-30; indice ricalcolato senza le schede "Unita a": 412/58). Giro `scratchpad/A5/giro-a5.sh` + `lavoro-36.sh` (sfondi, sincronizza, Kora, patch, build con `CHUWI_IMMAGINE_AMICI=true` sotto `coda-build`, controlli adb/wowlan/pacchetti, poi `prepara-tablet amici-6`), registro `log/A5-giro.txt`.

**`amici-6` pronta (2026-12-08, 20:30)**: `lavoro/amici-6/live.img` e `/media/DOWNLOAD/amici-6.img`, sha256 `749c20cc…0632b`, ramo `integrazione-36` (`ccea1b5`); controlli adb chiuso, WoWLAN spento, `PACCHETTI: SI`; Android avviato in QEMU (`sys.boot_completed=1` a 12,2 s), prove QEMU a NO solo per adb chiuso (STR-17). Da provare sui due tablet: standby e risveglio rapidi, Wi-Fi stabile, sfondi/temi/icone; poi leggere la scatola nera (nessun `c2h reg timeout`).

**Pronti per la versione dopo `amici-6` (`integrazione-37`), rivisti dalla sessione principale**: `binario-bt-risveglio` (`5baff4d`, BLU-16: `power/wakeup` abilitato sui controller Bluetooth btusb da `chuwi_sospensione`, `chuwi.bt_risveglio=0` per spegnerlo, prova host SI), `binario-6-A-hw` (`b767e29`, SEL-38..41: etichette per `drm` (10 s d'attesa all'avvio), `bl_power`, `mtu`), `binario-prepara-super` (`3ac1e9d`, STR-57), `binario-uso` (`d813e8f`, USO.md aggiornato e `analisi/uso-punti-dubbi.md`: 4 punti aperti per l'utente). Dal collaudo di `tablet-34`: NO quasi tutti dello strumento (prodotti senza `installed-files`, APK di prova non compilati, `prova-schermo.sh` senza bit x, cartella `menu`); da verificare: tasto POWER da tastiera USB, crash di Settings su attività aperte direttamente, microfono con colpo, `prova-live-tablet` senza `sys.boot_completed`.

**Completato quando**: sul tablet dell'utente nessun ciclo di sospensione oltre 1-2 s di ingresso/uscita, schermo acceso in meno di 1 s; sull'Hi10 Max nessun `c2h reg timeout` nella scatola nera di `amici-6`; schede scritte.

## Correzioni dalla scatola nera dell'Hi10 Max (R-SN, approvate dall'utente il 2026-12-08)

Fonte: scatola nera di `amici-4` (un avvio, 2026-12-07 21:34 → 2026-12-08 11:50), in `lavoro/rapporti-amici/hi10max-20261208-scatola`; esiti D5 in `log/D5-*.txt`. Nessun crash di app o di sistema, nessun riavvio, nessun rifiuto SELinux.

**Obiettivo**: togliere i cinque difetti trovati, senza toccare ciò che funziona già.

| Passo | Difetto (prova) | Correzione proposta | Dove |
|---|---|---|---|
| SN-1 | **Fotocamere D5: Android non parte** se una fotocamera manca. `apexd` attiva subito entrambi gli APEX; poi `chuwi_camere_funzioni` (post-fs) ne spegne uno via proprietà; `apexd` trova un APEX spento già montato e va in crash → `reboot,apexd-failed` (seriale `avvio-qemu-2026-12-08-114221`:1495-1582; riesce solo `camere=entrambe`) | Scegliere le fotocamere **prima** di `apexd-bootstrap`: in early-init, con il ponte `vendor_init` già usato per `init_dev_config`. Ripiego, se l'ordine non regge: funzioni dichiarate fisse senza APEX (decisione D5 dell'utente) | ramo `binario-D5-fotocamere` |
| SN-2 | **Bluetooth in ciclo sull'Hi10 Max** (754 crash in 3,5 ore): a ogni risveglio il kernel registra di nuovo il chip RTL8851BU (hci0 ↔ hci1, firmware ricaricato 163 volte in `kmsg-002.log`), il canale del nostro HAL si chiude (`Broken pipe`), l'HAL abortisce, init lo riavvia; dopo ~3 s il tablet si riaddormenta: ciclo di ~6 s per tutta la notte (777 sospensioni). Probabile consumo di batteria | (a) l'HAL tollera la sparizione del controller: chiude in modo ordinato e lo riapre quando torna, invece di abortire; (b) capire perché il chip viene registrato di nuovo a ogni risveglio (`btusb`/`btrtl`: reset al risveglio, autosospensione USB) e, se c'è un rimedio noto, applicarlo; (c) prova in QEMU con il ponte vhci (controller che sparisce e ritorna) | `hal/bluetooth`, eventuale `device/` (parametri del modulo) |
| SN-3 | **Registro intasato**: `WindowOrientationListener` scrive ogni lettura dell'accelerometro a livello V (753.729 righe, prima etichetta del logcat). Con il Bluetooth ha fatto potare le prime ore della scatola nera | Trovare chi accende quel registro (proprietà di debug, build debuggable, Diagnostica) e spegnerlo; in subordine filtrarlo nella scatola nera | da cercare |
| SN-4 | **Motivo dei risvegli illeggibile**: `suspend-service: failed to read wakeup reasons: Bad file descriptor` (778 volte) | Rendere leggibile `/sys/kernel/wakeup_reasons/last_resume_reason` (file mancante nel kernel o permesso/etichetta SELinux) | kernel o `device/sepolicy` |
| SN-5 | **Wi-Fi**: l'amico l'ha trovato scollegato stamattina; nei registri c'è solo il riavvio di `wpa_supplicant` alle 07:06 (avviso `ieee80211_del_chanctx` del kernel, `rtw89 Update probe request failed`), ricollegato in 9 s; `wpa_supplicant` non registra le disconnessioni | La scatola nera registra gli eventi di connessione e disconnessione con il motivo (`CTRL-EVENT-*`, `reason=`) e lo stato di wlan0 a ogni risveglio, così la prossima volta si vede. Nessuna correzione del Wi-Fi finché la causa non è nota | scatola nera |

**Ordine**: SN-1 e SN-2 in parallelo (file diversi); poi SN-3, SN-4, SN-5 insieme (piccoli). Tutto allo stesso `programmatore` per passo, poi `revisore`. Unione in `integrazione-35` con `integrazione-34`; una sola immagine nuova per l'amico alla fine.

**Rischi**: SN-1, l'early-init potrebbe non avere ancora i dati delle USB (le camere USB compaiono più tardi) → allora vale il ripiego delle funzioni fisse; SN-2, il motivo della nuova registrazione a ogni risveglio può stare nel firmware o nel kernel e non avere un rimedio da noi: l'HAL tollerante basta comunque a fermare il ciclo di crash, ma non i risvegli; SN-4, se il file manca nel kernel serve ricompilarlo (ore di build).

**Criteri di completamento**: prove QEMU di D5 tutte SI (camere-funzioni nei tre casi, libcamera, webcam, pagina fotocamera) e collaudo generale SI; prova Bluetooth con controller che sparisce e ritorna: nessun crash dell'HAL; nel logcat di una VM nessuna riga `WindowOrientationListener` a livello V e nessun `Bad file descriptor` sul motivo dei risvegli; prova della scatola nera con una disconnessione Wi-Fi simulata che compare nel registro. Conferma finale sul Max dell'amico: una notte senza crash del Bluetooth.

## Catalogo dei problemi (`PROBLEMI.md`) — fatto il 2026-12-07

- Richiesto dall'utente per non avere informazioni sparse: "un database di conoscenza di enorme valore" per il supporto al maggior numero di dispositivi. 389 problemi distinti (56 aperti) in 20 aree con codici stabili, e 183 regole generali per altri dispositivi.
- Nato da 622 schede estratte in parallelo da sei fonti (piano, storia, analisi, documenti, `LEGGIMI.md`, git), unite per gruppi di aree, doppioni fusi; controllo a campione della sessione principale (hash dei commit tutti esistenti, quattro affermazioni verificate sulle fonti, una contraddizione risolta dalla cronologia dei commit). Lavori intermedi in `lavoro/problemi/`.
- Regola in `CLAUDE.md`: ogni problema trovato o risolto aggiorna la sua scheda nello stesso commit.

## Stato di avanzamento

Tre caselle per ogni fase, da leggere da sinistra a destra:

- **Sviluppato**: il lavoro è stato scritto e consegnato dagli agenti.
- **Testato**: gate di binario superato: prova in isolamento passata e revisore APPROVATO.
- **Validato**: gate di fase superato sul sistema integrato, con la traccia nel registro in fondo.

☐ da fare · ☑ fatto · — non previsto (la fase non ha nulla da scrivere: è solo una verifica).

Le caselle le aggiorna solo la sessione principale, nel momento in cui il fatto avviene. *Validato* si spunta solo se la traccia è nel registro. Se una verifica successiva rompe qualcosa di già validato, la casella torna vuota e il motivo va nel registro. Un capitolo è chiuso quando tutte le sue righe sono validate e le quattro caselle del check finale sono spuntate.

**Capitolo 0 — Fondamenta** — validate 14 su 14

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 0.1 Server pronto e git | 0-A | ☑ | ☑ | ☑ |
| 0.2 Ricontrolli alla ripresa | 0-B | ☑ | ☑ | ☑ |
| 0.3 Scaricamento dei sorgenti | 0-C | ☑ | ☑ | ☑ |
| 0.4 Compilazione del riferimento | 0-C | ☑ | ☑ | ☑ |
| 0.5 Avvio nell'emulatore | 0-C | ☑ | ☑ | ☑ |
| 0.6a Analisi: caricamento dei moduli | 0-D | ☑ | ☑ | ☑ |
| 0.6b Analisi: HAL generici | 0-E | ☑ | ☑ | ☑ |
| 0.6c Analisi: fotocamere | 0-F | ☑ | ☑ | ☑ |
| 0.6d Analisi: Chromium e WebView | 0-G | ☑ | ☑ | ☑ |
| 0.6e Analisi: grafica via Vulkan | 0-H | ☑ | ☑ | ☑ |
| 0.6f Analisi: modalità desktop | 0-I | ☑ | ☑ | ☑ |
| 0.6g Analisi: kernel 7.3 (aggiunta il 2026-11-27) | 0-M | ☑ | ☑ | ☑ |
| 0.7 Touchscreen del Chuwi | 0-L | — | — | ☑ |
| 0.8 Decisioni e documenti | — | — | — | ☑ |

Check finale: ☑ completezza · ☑ ripetizione (con una riserva, vedi registro) · — regressione · ☑ chiusura — **capitolo chiuso il 2026-11-28**

**Capitolo 1 — Il nostro sistema generico** — validate 7 su 7

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 1.0 Blocco saltuario dell'emulatore | — | ☑ | ☑ | ☑ |
| 1.1 Device tree e banco di prova | 1-A, 1-B | ☑ | ☑ | ☑ |
| 1.2 Kernel | 1-C (anticipato), 1-D | ☑ | ☑ | ☑ |
| 1.3 Moduli e firmware | 1-D | ☑ | ☑ | ☑ |
| 1.4 Avvio UEFI | 1-E | ☑ | ☑ | ☑ |
| 1.5 Grafica | 1-F | ☑ | ☑ | ☑ |
| 1.6 Scrematura | 1-G | ☑ | ☑ | ☑ |

Check finale: ☑ completezza · ☑ ripetizione (con riserve, vedi registro) · ☑ regressione · ☑ chiusura — **capitolo chiuso il 2026-11-29**

**Capitolo 2 — Live su chiavetta, primo avvio sul Chuwi** — validate 6 su 6

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 2.1 Immagine live | 2-A, 2-B, 2-F | ☑ | ☑ | ☑ |
| 2.2 Canale di diagnosi | 2-C | ☑ | ☑ | ☑ |
| 2.3 Primo avvio sul Chuwi | 2-D | ☑ | ☑ | ☑ |
| 2.4 Grafica sul Chuwi | 2-G, 2-H | ☑ | ☑ | ☑ |
| 2.5 Tocco e schermo | 2-E, 2-J | ☑ | ☑ | ☑ (2026-12-07: esito riferito dall'utente su `tablet-31`, "funziona tutto"; l'utente ha giudicato superflua la prova formale sul tablet di sviluppo) |
| 2.6 Disco intatto sul tablet | 2-F | — | — | ☑ (2026-12-07: parte Android `CONTROLLO TABLET: SI` su `tablet-31`; Debian ripartito senza problemi, riferito dall'utente) |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

**Capitolo 3 — Periferiche** — validate 1 su 7

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 3.1 Wi-Fi | 3-A | ☑ | ☑ | ☐ (stabilità a posto sul Chuwi dal 2026-12-05; W2 confermata sull'Hi10 Max dell'amico il 2026-12-07 con `amici-2`; per il gate manca la misura formale di stabilità) |
| 3.2 Bluetooth | 3-B | ☑ | ☑ | ☐ (mancano le cuffie Bluetooth) |
| 3.3 Audio | 3-C | ☐ (3.3-a altoparlanti ☑; microfono: binari M-M10 fatti, confermato dall'utente su `tablet-22` il 2026-12-06; resto della 3.3 da fare) | ☐ (3.3-a ☑) | ☐ (per il gate mancano cuffie con filo e la prova in QEMU con una scheda diversa) |
| 3.4 Sensori e rotazione | 3-D, S2, S3 | ☑ | ☑ | ☐ (2026-12-07: rotazione giusta nelle quattro posizioni su `tablet-31`, riferita dall'utente; sull'Hi10 Max rotazione sistemata con `amici-4` (S3), riferito dall'utente; Android elenca il solo accelerometro con eventi regolari; manca il confronto con `/sys/bus/iio` da Debian) |
| 3.5 Batteria, luminosità, tasti | 3-E, 3-E2 | ☑ | ☑ | ☐ (alimentatore a posto su `tablet-24` il 2026-12-06; 2026-12-07: fulmine di ricarica sull'Hi10 Max con `amici-4` (3-E2, firmware senza alimentatore esposto); aperto: sul Max l'icona della batteria sembra sempre piena, causa da trovare; manca il tasto di accensione) |
| 3.6 Sospensione e spegnimento | 3-F | ☑ | ☑ | ☐ (in QEMU 20/20; sul tablet 2026-12-06: 6 cicli S3 forzati con risveglio RTC, tutti OK (`prova-fotocamere-sospensione.sh`); mancano 20 cicli, consumo di una notte, spegnimento e riavvio dal menu) |
| 3.7 Collegamenti esterni | 3-G | ☑ | ☑ | ☑ (2026-12-09: chiavetta USB vista sul tablet, riferito dall'utente: prova già fatta) |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

**Capitolo 4 — Browser e app** — validate 1 su 6

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 4.1 Chromium | 4-A (anticipato) | ☑ | ☑ | ☐ (tastiera a schermo a posto dal 2026-12-05; manca la procedura di aggiornamento) |
| 4.2 WebView di sistema | 4-B (anticipato) | ☑ | ☑ | ☐ |
| 4.3 App di base | 4-C | ☑ | ☑ (2026-12-07: `giro-app.sh` su `tablet-31`, 184 voci delle Impostazioni, 0 problemi, `log/giro-app-2026-12-07-075340/`) | ☐ (manca il controllo pacchetti con `--pacchetti` e l'installazione di un APK di prova) |
| 4.4 Maschera di primo avvio | 4-D (anticipato) | ☑ | ☑ | ☐ (spenta nella live) |
| 4.5 Finestre automatiche | 4-E | ☑ | ☑ | ☐ (5 scelte confermate dall'utente il 2026-12-06, fedeltà ad AOSP sul tasto indietro; manca la prova dell'utente sul Chuwi con tastiera e mouse Bluetooth) |
| 4.6 Altre app ad hoc | 4-F (anticipabili), 4-G, 4-G2, 4-G3 | ☑ (4-G Diagnostica unita il 2026-12-06; correzioni 4-G2 compilate in `amici-3`/`amici-4` e unite in main il 2026-12-07 (`1ef18ce`, revisore APPROVATO); 4-G3 approfondita approvata per le prossime release) | ☑ (4-G: `PROVA DIAGNOSTICA: SI`; primo rapporto vero dall'Hi10 Max il 2026-12-07) | ☐ (manca un rapporto della Diagnostica nuova dal tablet) |
| 4.7 Aspetto e personalizzazione | 4-H1..4-H7 (decisioni 2026-12-08) | ☐ | ☐ | ☐ |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

**Capitolo 5 — Fotocamere** — validate 2 su 5

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 5.1 Driver nel kernel | 5-A (anticipato) | ☑ | ☑ | ☑ (2026-12-06: gc5035, gc8034 e dw9714 agganciati, catena IPU6 completa; prove QEMU di `prepara-tablet` SI fino a `tablet-30`; patch kernel 0009-0011 in più) |
| 5.2 Acquisizione con libcamera | 5-B | ☑ | ☑ (QEMU: LIBCAMERA SI) | ☑ (2026-12-06: `cam` salva fotogrammi dalle due fotocamere, dritti e ben esposti con helper e proprietà dei sensori; frontale anche a 2600x1964; visti dall'utente nella pagina "prima e dopo") |
| 5.3 HAL fotocamera | 5-C | ☑ | ☑ (QEMU vimc) | ☐ (`tablet-30`: due fotocamere elencate (frontale/posteriore), anteprima e foto in Chromium confermate dall'utente, nessun crash; mancano la prova nelle quattro rotazioni e la scelta dell'app Fotocamera) |
| 5.4 Webcam USB | 5-D | ☑ | ☑ (webcam finta in QEMU) | ☐ (manca una webcam USB vera) |
| 5.5 Uso reale | 5-E | ☑ (pagina di prova unita il 2026-12-07) | ☑ (QEMU, webcam finta: `PAGINA FOTOCAMERA QEMU: SI`, `log/prova-pagina-fotocamera-qemu-2026-12-07-072628.log`; voce non provabile in QEMU) | ☐ (sospensione: 5+1 cicli con le fotocamere OK su `tablet-29`/`tablet-30`, il gate ne chiede 20 con la fotocamera usata; mancano videochiamata di 10 minuti e giudizio dell'utente) |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

**Capitolo 6 — Chiusura della live** — validate 0 su 7

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 6.1 SELinux bloccante | 6-A | ☐ (2026-12-07: regole strette di 6-A unite in main (`4f4b9f8`); `amici-4`, enforcing, funziona sui due tablet; resta il passo fotocamere) | ☐ (`prova-scelta` 65/65, policy compilata; manca `rifiuti-selinux.sh` su un giro completo) | ☐ |
| 6.2 Ricostruzione da zero | 6-B | ☑ | ☑ | ☐ (R1: `ricostruisci.sh` da 11 a 1 passo a memoria, sorgenti del kernel scaricati da kernel.org; R3: `compila-mesa.sh --da-zero` RICOSTRUISCI A SECCO: SI; passo libcamera in `ricostruisci.sh` unito (R4, 2026-12-06: `--da-zero` dà un prebuilt identico a quello in uso; caddy tolto su richiesta dell'utente, controllo dei pacchetti corretto per ignorare quelli rimossi: `RICOSTRUISCI A SECCO: SI`, `log/ricostruisci-a-secco-2026-12-06-2200.log`); la ricostruzione vera è la "mega-ricompilata" finale) |
| 6.3 Prova su AMD | — | — | — | ☐ |
| 6.4 Prova di genericità | — | — | — | ☐ (Hi10 Max dell'amico, stessa immagine del tablet dell'utente (`amici-4`): home, grafica Intel MTL, tocco e penna, Wi-Fi rtw89, Bluetooth, audio, fotocamere USB, sospensione, rotazione (S3) e fulmine (3-E2) funzionano; aperto: icona della batteria sempre piena, da annotare con la causa o da correggere) |
| 6.5 Collaudo generale | 6-C | ☑ (unito il 2026-12-07: 44 prove, 31 gate coperti, `--copertura` SI) | ☑ (catalogo finto: `PROVA COLLAUDO FINTO: SI`; prove vere mai lanciate in tornata, tempi massimi stimati) | ☐ |
| 6.6 Consegna | 6-D | ☐ (`USO.md` in bozza unito, 14 punti dubbi da rivedere con l'utente; variante "immagine per amici" con adb chiuso, `CHUWI_IMMAGINE_AMICI=true`, 2026-12-06) | ☐ | ☐ |
| 6.7 Procedura di aggiornamento | 6-E | ☑ (`script/aggiorna.sh`, unito il 2026-12-07) | ☑ (a secco 2026-12-07: kernel v7.3 → v7.3.8, Chromium .33 → .58; versioni finte fermate a metà: si ferma con il motivo. Da riguardare a mano al primo aggiornamento del kernel: `KERNEL_RILASCIO` e `check-capitolo-1.sh` fermi a 7.3.0) | ☐ |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

## Il metodo

**Capitolo**: un traguardo che si può mostrare. **Fase**: un passo del capitolo con un risultato solo. **Gate**: la prova che chiude la fase. **Obiettivo del gate**: l'errore o la dimenticanza che quella prova serve a impedire. **Check finale**: la verifica che chiude il capitolo.

Regole:

1. **Un gate è una prova, non un'opinione.** Ha esito sì/no e lascia una traccia: un registro, una schermata, un rapporto del `meccanico` o del revisore, oppure la conferma dell'utente per ciò che solo una persona può giudicare (tocco, fluidità, audio).
2. **Una fase è chiusa solo a gate superato.** Se un gate non passa si corregge e si ripete; non si va avanti con un debito.
3. **Si sviluppa in parallelo, si integra in ordine.** Dentro un capitolo il lavoro è diviso in binari indipendenti, affidati ad agenti che lavorano nello stesso momento. I gate di fase invece si eseguono in ordine, uno alla volta, sul sistema integrato. I capitoli restano in sequenza.
4. **I gate non si cambiano in corsa.** Se un gate si rivela sbagliato o irraggiungibile, il lavoro si ferma e lo si rivede con l'utente. Solo l'utente può modificarlo, toglierlo o concedere una deroga; ogni deroga va nel registro con il motivo.
5. **Check finale di capitolo**, sempre in quattro parti:
   - *completezza*: ogni fase ha il gate superato e la traccia nel registro, nessuna esclusa;
   - *ripetizione*: i gate del capitolo si rieseguono tutti insieme sul prodotto finale, perché una fase chiusa presto può essere stata rotta da una successiva;
   - *regressione*: si rieseguono i gate ripetibili dei capitoli precedenti;
   - *chiusura*: documenti aggiornati, revisore APPROVATO, OK dell'utente.
6. **Apertura di capitolo.** Ciò che si scopre in un capitolo può cambiare i successivi. All'apertura di ogni capitolo le sue fasi e i suoi gate si rileggono alla luce di quanto appreso e l'utente li conferma o li corregge; da quel momento vale la regola 4.
7. **Registro.** In fondo a questo file: per ogni gate, data, esito e dove sta la traccia. A capitolo chiuso, il suo dettaglio si riduce a poche righe; il registro resta.
8. **L'hardware si legge, non si suppone** (lezione del microfono, 2026-12-04). Ogni binario che tocca un componente hardware comincia leggendo i dati reali dal tablet (da Debian: codec e pin, tipo di collegamento, scale dei comandi, driver, firmware) e la configurazione che ne fa Debian; i dati vanno in `ANALISI-TABLET.md` prima di scrivere codice. La prova in QEMU convalida il codice, non le ipotesi sull'hardware.

Dentro ogni fase: il `programmatore` scrive, il `meccanico` lancia build e prove e legge i registri, la sessione principale revisiona.

**Prove ripetibili.** Dove un gate è automatico, la prova è uno script in `script/prove/`, che risponde sì/no e scrive il suo registro. Sono questi script a rendere possibili la ripetizione e la regressione dei check finali senza rifare tutto a mano.

## Sviluppo in parallelo

**Principio.** Scrivere si può fare in tanti insieme; provare no. Il server compila una cosa alla volta, il tablet è uno, e certe prove le può fare solo l'utente. Perciò ogni capitolo è diviso in **binari**: pezzi di lavoro che non si toccano fra loro, scritti in parallelo da agenti Sonnet, e poi **integrati in ordine** con i gate di fase già descritti. Il parallelo accorcia la scrittura e la revisione; compilazione e prove sul tablet restano il passo lento.

**Ruoli.**

| Chi | Modello | Che cosa fa |
|---|---|---|
| Sessione principale | Opus | Coordinamento e controllo, niente sviluppo: apre il capitolo, prende le decisioni, scrive le schede di lavoro, **revisiona ogni binario**, integra, esegue i gate di fase, aggiorna caselle e registro. |
| `programmatore` | Sonnet, impegno alto | Uno per binario. Scrive tutto il codice, anche quello delicato (grafica, sospensione, regole di sicurezza), seguendo la scheda. Non prende decisioni di progetto: se la scheda non basta, si ferma e chiede. |
| Ricercatore | Sonnet, impegno alto | Uno per domanda di analisi (capitolo 0 e aperture di capitolo). Consegna un rapporto con le fonti; il verdetto lo scrive la sessione principale. |
| `meccanico` | Haiku | Lancia build e prove, legge i registri, riferisce. |

Decisioni dell'utente del 2026-11-27, che in questo progetto prevalgono sulle regole generali:
- lo sviluppo è tutto delegato a Sonnet, anche il codice delicato;
- **il revisore è la sessione principale**, non un agente separato. Dove questo piano dice "revisore" si intende la sessione principale che legge le differenze prodotte dal binario e le confronta con la scheda di lavoro e con il piano, con esito APPROVATO / DA CORREGGERE. Sul codice delicato (grafica, sospensione, sicurezza) la lettura è riga per riga.

**La scheda di lavoro.** Ogni binario parte con una scheda scritta dalla sessione principale, che è tutto ciò che l'agente sa del progetto:
- obiettivo, in due righe;
- le decisioni già prese che lo riguardano, con il rimando alla riga dell'analisi (capitolo 0) su cui poggiano;
- *file propri*: le cartelle che l'agente può creare e modificare;
- *file vietati*: tutto il resto; in particolare i file comuni, che tocca solo la sessione principale;
- la *prova in isolamento* con cui dimostrare che il binario funziona da solo;
- la regola "sul tablet solo testo, sul server tutto il resto", con l'indirizzo del server e le cartelle da usare là;
- il gate di fase a cui il binario dovrà reggere una volta integrato.

**Gate di binario.** Un binario è pronto per l'integrazione quando: (a) ha toccato solo i file propri; (b) la sua prova in isolamento passa; (c) il revisore lo ha approvato. Il gate di binario non sostituisce il gate di fase: lo precede. Va anch'esso nel registro.

**Dove gira il lavoro.** La sessione di lavoro e gli agenti partono dal tablet (Chuwi Hi10 X1: 4 core, 8 GB), che non regge carichi di sviluppo. Regola senza eccezioni: **sul tablet solo testo, sul server tutto il resto.**

| Sul tablet | Sul server (via SSH) |
|---|---|
| I file del progetto: documenti, script, codice nostro, schede di lavoro, rapporti | I sorgenti di AOSP e ogni ricerca al loro interno |
| Scrittura e modifica di quei file da parte degli agenti | Ogni compilazione: AOSP, kernel, moduli, app |
| git del progetto (file piccoli) | QEMU, emulatore, macchine virtuali, prove automatiche |
| Lettura dei rapporti brevi | Registri di build e di prova, che restano là e vengono letti là dal `meccanico` |
| | Scaricamenti, archivi, immagini, controlli d'impronta |

- Ogni agente riceve nella scheda di lavoro questa regola e l'indirizzo del server: scrive i file sul tablet, li copia sul server, e là compila e prova. Sul tablet non lancia compilatori, macchine virtuali né strumenti pesanti, e non vi scarica sorgenti o immagini.
- Dal server tornano al tablet solo rapporti di poche righe e, quando serve, una schermata.
- Il numero di agenti in parallelo si regola anche sulla memoria del tablet: se la macchina rallenta, si riduce l'ondata.
- **Il tablet è anche il banco di prova.** Durante una sessione di prova il tablet viene riavviato dalla chiavetta e la sessione di lavoro si interrompe. Perciò: prima di ogni sessione di prova tutto il lavoro è salvato e nessun agente è in corso; durante la prova i registri li raccoglie il server da solo (uno script lasciato in attesa, che si collega al tablet via rete appena compare) oppure finiscono sulla chiavetta; alla ripresa su Debian si leggono i registri e si aggiornano caselle e registro dei gate. L'elenco delle prove da fare lo si prepara prima, in una pagina che l'utente può seguire senza la sessione aperta.

**Come si evita che i binari si pestino i piedi.**
- *Una cartella per binario.* Il nostro codice sta in questo progetto, diviso per componente: `device/` (descrizione del dispositivo), `kernel/`, `avvio/`, `live/`, `grafica/`, `hal/<nome>/`, `app/<nome>/`, `script/`, `script/prove/`. La struttura definitiva si fissa nella fase 0.8, dopo l'analisi.
- *Nessun file comune da modificare.* La descrizione del dispositivo è fatta a frammenti: ogni componente porta il suo frammento nella propria cartella e il file principale li raccoglie da solo. Aggiungere un componente non richiede di toccare un file condiviso. Lo stesso vale per le regole SELinux: ogni binario consegna le proprie, nella sua cartella.
- *Una copia di lavoro per agente.* Ogni `programmatore` lavora in una propria copia del progetto (git worktree, sul tablet: sono solo file di testo), e sul server in una propria cartella di prova; la sessione principale unisce i binari approvati, nell'ordine di integrazione.
- *Documenti comuni* (`PIANO.md`, `FATTIBILITA.md`, `CLAUDE.md`, `SERVER.md`, `ANALISI-TABLET.md`): li scrive solo la sessione principale, a partire dai rapporti degli agenti.

**Le risorse che non si dividono.**

| Risorsa | Regola |
|---|---|
| Compilazione di AOSP sul server | Una alla volta. Uno script (`script/coda-build.sh`) mette in fila le richieste: gli agenti compilano solo il proprio modulo, attraverso la coda; la compilazione completa la lancia solo la sessione principale. |
| VM con la RX 6800 | Una alla volta, e mai se Remotix la sta usando. |
| Tablet e utente | Le prove manuali si raggruppano in **sessioni di prova**: un'immagine integrata, un elenco di prove, una sola seduta. Prima di una sessione tutto ciò che si può provare in QEMU deve essere già passato. |
| Quota degli agenti | Prima di ogni ondata si guarda `/quota-pacer:status`: verde o giallo, tutti i binari insieme; rosso, si riduce. |

**Prova in isolamento su hardware simulato.** Perché un binario sia verificabile senza il tablet, dove esiste si usa l'hardware simulato del kernel e di QEMU: scheda Wi-Fi simulata, batteria simulata, sensori simulati, fotocamera virtuale, schede audio virtuali diverse. È lo stesso principio che garantisce la genericità: ciò che funziona solo sul Chuwi non passa.

**Lavori anticipabili.** Un binario indipendente, i cui presupposti sono già soddisfatti, viene *scritto* prima che il suo capitolo si apra, appena ci sono agenti liberi (autorizzazione generale dell'utente del 2026-11-27). L'anticipo arriva fino al gate di binario, cioè alle caselle *sviluppato* e *testato*; il gate di fase, cioè *validato*, resta nel suo capitolo e nel suo ordine. I binari anticipabili sono segnati nelle tabelle; se all'apertura di un capitolo se ne scoprono altri, si anticipano allo stesso modo.

**Svolgimento di un capitolo.**
1. *Apertura* (sessione principale, con l'utente): rilettura di fasi e gate, decisioni, schede di lavoro.
2. *Ondata di scrittura*: tutti i binari senza dipendenze partono insieme; quelli che dipendono da un altro partono quando questo ha superato il gate di binario.
3. *Revisione* di ogni binario da parte della sessione principale, man mano che vengono consegnati.
4. *Integrazione in ordine*: un binario alla volta entra nel sistema, si compila, si esegue il gate di fase. Se il gate non passa, il difetto torna allo stesso `programmatore`.
5. *Sessioni di prova* sul tablet, dove previste.
6. *Check finale.*

## Mappa dei capitoli

Questo piano riguarda solo la versione live. La versione installabile è fuori dal piano: sarà oggetto di uno sviluppo successivo, con un piano suo (decisione del 2026-11-27).

| Cap. | Traguardo | Dove si prova | Fasi |
|---|---|---|---|
| 0 | Fondamenta: AOSP generico avviato, e le risposte su cui costruire | emulatore sul server | 8 |
| 1 | Il nostro sistema generico | QEMU sul server | 7 |
| 2 | Live su chiavetta: primo avvio sul Chuwi con grafica e tocco | QEMU, poi Chuwi | 6 |
| 3 | Periferiche | Chuwi | 7 |
| 4 | Browser e app | Chuwi | 6 |
| 5 | Fotocamere | Chuwi | 5 |
| 6 | Chiusura della live | Chuwi, VM con RX 6800, secondo dispositivo | 6 |

---

# Capitolo 0 — Fondamenta (chiuso il 2026-11-28)

**Traguardo raggiunto**: sul server c'è un ambiente che compila AOSP (Android 17, ramo `android17-release`) e un Android generico x86_64 di riferimento che si avvia nell'emulatore in una ventina di secondi. Le sette analisi sono chiuse, con i verdetti in `FATTIBILITA.md`.

- **Cosa resta in mano**: gli script in `script/` (comandi in `CLAUDE.md`), le misure in `SERVER.md`, le analisi in `analisi/`, le schermate in `prove/`.
- **Scelte**: Android 17; browser Chromium compilato da noi con i codec; kernel 7.3; ambiente allestito da `dopo-riavvio.sh`, senza contenitore; il riferimento si compila con `BOARD_EMULATOR_DYNAMIC_PARTITIONS_SIZE=2684354560`.
- **Lavori anticipati già arrivati al gate di binario o quasi**: kernel (1-C), Chromium compilato (4-A, manca la prova in QEMU), maschera di primo avvio (4-D, scritta e mai compilata), patch delle fotocamere nel kernel (5.1).
- **Riserva portata al capitolo 1**: l'emulatore si blocca all'avvio in modo saltuario (2 avvii su 8); è la fase 1.0.

Le prove di ogni gate sono nel registro in fondo.

---

# Capitolo 1 — Il nostro sistema generico

**Traguardo**: un Android nostro, ridotto all'essenziale, con il nostro kernel e la grafica accelerata, che si avvia in QEMU con UEFI. Ancora nessuna chiavetta e nessun tablet.

### Sviluppo in parallelo

| Binario | Fase | Chi | File propri | Prova in isolamento | Parte |
|---|---|---|---|---|---|
| 1-A Scheletro del device tree | 1.1 | `programmatore` | `device/` | il nostro bersaglio compare nell'elenco e la build supera la fase di controllo | apertura |
| 1-B Banco di prova QEMU | 1.1 | `programmatore` | `script/prove/avvio-qemu.sh` | su un'immagine che non parte risponde "no" entro il tempo limite, senza restare appeso; su un host con core di due tipi QEMU parte vincolato a un tipo solo (rimedio della 1.0) | apertura |
| 1-C Kernel | 1.2 | `programmatore` | `kernel/` | il kernel si compila; confronto con le opzioni obbligatorie: zero mancanze | apertura |
| 1-D Moduli e firmware | 1.3 | `programmatore` | `device/moduli/` | il frammento si compila dentro lo scheletro | dopo 1-A |
| 1-E Avvio UEFI | 1.4 | `programmatore` | `avvio/` | un'immagine disco di prova, sotto UEFI in QEMU, arriva a caricare un kernel | apertura |
| 1-F Grafica | 1.5 | `programmatore` (codice delicato) | `grafica/` | i driver Vulkan di Mesa si compilano a parte (strumento di Mesa e kit di sviluppo nativo di Android) e risultano installati nell'immagine; ANGLE e drm_hwcomposer si compilano dentro AOSP | apertura |
| 1-G Elenco dei pacchetti | 1.6 | `programmatore` | `device/pacchetti/`, `script/prove/controllo-pacchetti.sh` | sull'immagine di riferimento il controllo segnala i componenti estranei (prova che sa dire "no") | apertura |

Sei binari partono insieme all'apertura; 1-D li segue. Il kernel (1-C) si compila fuori da AOSP e non occupa la coda.

**Ordine di integrazione**: 1-A + 1-B → gate 1.1; poi 1-C → gate 1.2; 1-D → 1.3; 1-E → 1.4; 1-F → 1.5 (VM con RX 6800); 1-G → 1.6. Una compilazione incrementale per passo.

### 1.0 Blocco saltuario dell'emulatore

- **Cosa si fa**: si indaga perché l'Android di riferimento a volte non completa l'avvio nell'emulatore (2 volte su 8 il 2026-11-27; in un caso un processore virtuale risultava bloccato). Si raccolgono i registri di un avvio bloccato e di uno riuscito, si provano le cause possibili una alla volta (kernel 7.3 del server e KVM, numero di processori virtuali, opzioni dell'emulatore) e si applica il rimedio. Non si scrive codice nostro oltre al ritocco degli script di prova.
- **Gate**: la causa è scritta in `SERVER.md` con la prova che la dimostra; dopo il rimedio, 20 avvii di fila riescono tutti. Se la causa non si può togliere (per esempio un difetto del kernel del server), la strada si decide con l'utente prima di proseguire e resta scritta.
- **Obiettivo del gate**: tutti i gate dei capitoli seguenti si fondano su prove d'avvio in macchina virtuale. Se la prova fallisce a caso, un "no" non dice più nulla e si perde tempo a inseguire errori che non sono nostri; peggio, ci si abitua a rilanciare finché passa.

### 1.1 Device tree e banco di prova

- **Cosa si fa**: si scrive la nostra descrizione di dispositivo (partizioni, elenco degli HAL, proprietà), generica, per ora con il kernel già pronto fornito da AOSP e con la grafica software. Insieme nasce il banco di prova: uno script che avvia l'immagine in QEMU normale (non più nell'emulatore di Android), aspetta l'avvio completato, cattura la schermata e risponde sì/no.
- **Gate**: il nostro bersaglio si compila; la prova automatica d'avvio risponde sì; il revisore conferma che nel device tree non c'è nessun valore legato a un modello (risoluzione, densità, nomi di schede, identificativi di periferiche).
- **Obiettivo del gate**: fissare un punto di partenza nostro che funziona prima di toccare kernel e grafica, e fermare all'origine i valori fissi, che sono il modo più facile di tradire lo scopo "generico".

### 1.2 Kernel

- **Cosa si fa**: si parte da `config-7.3-custom` e la si fonde con l'elenco di opzioni che AOSP richiede; i pezzi vitali per l'avvio (file system, device-mapper, dischi, USB) diventano fissi invece che moduli; SELinux diventa il sistema di sicurezza attivo, in modalità che registra senza bloccare. Uno script di compilazione del kernel produce kernel e moduli per l'immagine.
- **Gate**: un confronto automatico fra la nostra configurazione e l'elenco delle opzioni obbligatorie di AOSP dà zero mancanze; la prova d'avvio risponde sì con il nostro kernel; nel registro del kernel non compaiono errori di Android per funzioni assenti.
- **Obiettivo del gate**: il kernel 7.3 è fuori dalle combinazioni provate da Google. Il gate separa i problemi di configurazione (che si vedono subito, qui) da quelli di compatibilità, che altrimenti emergerebbero come guasti strani nei capitoli successivi.

### 1.3 Moduli e firmware

- **Cosa si fa**: tutti i driver non vitali restano moduli e vengono caricati da soli in base all'hardware trovato, con il meccanismo individuato nella ricerca 0.6a; nell'immagine entra il pacchetto completo dei firmware Linux.
- **Gate**: in QEMU, aggiungendo una periferica virtuale il cui driver è un modulo (per esempio una scheda audio o una scheda di rete diversa), il modulo risulta caricato senza alcun intervento; nel sistema non esiste un elenco fisso di moduli legato all'hardware; un firmware richiesto da un driver viene trovato e caricato.
- **Obiettivo del gate**: è il cuore della promessa "riconosce l'hardware che trova". Se questo meccanismo non funziona, il sistema parte solo sulle macchine previste, e lo si scoprirebbe solo cambiando macchina.

### 1.4 Avvio UEFI

- **Cosa si fa**: il bootloader è systemd-boot (decisione dell'utente del 2026-11-28: solo UEFI come il nostro requisito, configurazione in due file di testo, menu già pronto per la live); si costruisce un'immagine disco completa: partizione di avvio, kernel, sistema. I parametri di avvio che Android si aspetta vengono passati dal bootloader.
- **Gate**: QEMU con firmware UEFI, partendo dalla sola immagine disco e senza passargli il kernel a mano, arriva alla home (prova automatica).
- **Obiettivo del gate**: fino alla 1.3 QEMU carica il kernel direttamente, cosa che nessun PC reale fa. Il gate verifica la catena d'avvio vera, quella che servirà su chiavetta.

### 1.5 Grafica

- **Cosa si fa**: si compilano a parte i driver Vulkan di Mesa (Intel, AMD, NVK), come stabilito dall'analisi 0.6e, e si portano nell'immagine; dentro AOSP si compilano ANGLE sopra di essi e drm_hwcomposer per portare l'immagine allo schermo; il sistema sceglie il driver all'avvio in base alla scheda trovata e ripiega sulla grafica software se non ne trova. La prova si fa in una VM con la RX 6800 in passthrough, dopo aver controllato che Remotix non la stia usando.
- **Gate**: nella VM con la RX 6800 il sistema dichiara in uso il driver della scheda e non quello software; l'utente giudica fluida l'interfaccia vista da remoto; nella VM senza scheda il ripiego software arriva comunque alla home; nessuna parte della scelta del driver è scritta a mano per un modello.
- **Obiettivo del gate**: la grafica è il punto in cui un Android su PC di solito si rompe. Provarla su AMD qui, e su Intel al capitolo 2, dimostra che la scelta del driver è davvero automatica e non funziona per caso su una sola scheda.

### 1.6 Scrematura

- **Cosa si fa**: dall'immagine si toglie tutto ciò che non serve; restano i componenti di sistema indispensabili e le app di base concordate. Si misurano dimensione dell'immagine, memoria occupata a riposo e tempo di avvio.
- **Gate**: l'elenco dei pacchetti installati coincide con un elenco scritto e approvato dall'utente; un controllo automatico non trova componenti Google né proprietari; le tre misure sono annotate in `SERVER.md`.
- **Obiettivo del gate**: rendere "ultraminimale" una cosa verificabile e non un'intenzione, e avere misure di partenza con cui accorgersi, più avanti, se il sistema ingrassa o rallenta.

### Check finale del capitolo 1

- *Completezza*: i sette gate nel registro.
- *Ripetizione*: su un'immagine compilata da zero, le prove 1.1-1.6 rieseguite in sequenza.
- *Regressione*: il riferimento del capitolo 0 si avvia ancora nell'emulatore.
- *Chiusura*: comandi di build e prova aggiornati in `CLAUDE.md`; revisore APPROVATO; OK dell'utente.

---

# Capitolo 2 — Live su chiavetta, primo avvio sul Chuwi

**Traguardo**: una chiavetta che avvia il sistema senza toccare il disco; sul Chuwi, home con grafica accelerata e tocco.

### Sviluppo in parallelo

| Binario | Fase | Chi | File propri | Prova in isolamento | Parte |
|---|---|---|---|---|---|
| 2-A Sistema in RAM | 2.1 | `programmatore` | `live/` | in QEMU il sistema parte dalla chiavetta virtuale e regge il distacco | apertura |
| 2-B Menu di avvio | 2.1 | `programmatore` | `avvio/menu/` | in QEMU il menu compare e il parametro scelto arriva al sistema | apertura |
| 2-C Diagnosi | 2.2 | `programmatore` | `live/diagnosi/` | in QEMU si recuperano i registri di un avvio fatto fallire apposta | apertura |
| 2-D Scrittura della chiavetta | 2.3 | `programmatore` | `script/scrivi-chiavetta.sh` | scrive su un file e rilegge per verifica; rifiuta un disco non rimovibile | apertura |
| 2-E Schermo e tocco | 2.5 | `programmatore` | `hal/schermo/` | in QEMU, con tocco virtuale e due schermi diversi, densità e orientamento sono scelti da soli | apertura |
| 2-F Prova del disco intatto | 2.1, 2.6 | `programmatore` | `script/prove/disco-intatto.sh` | rileva un disco modificato apposta (prova che sa dire "no") | apertura |

Sei binari insieme. La rifinitura della grafica sul tablet (2.4) non è un binario nuovo: le correzioni tornano allo stesso `programmatore` del binario 1-F, sui registri della sessione di prova letti dal `meccanico`.

**Ordine di integrazione**: 2-A + 2-B + 2-F → gate 2.1 in QEMU; 2-C → gate 2.2; poi una **sessione di prova sul Chuwi** con 2-D e 2-E integrati: gate 2.3 → 2.4 → 2.5 → 2.6, nella stessa seduta se non emergono correzioni.

### Sessioni sul Chuwi, microfono, binari M…M10 e H (storia spostata)

Storia: vedi `analisi/storia-piano.md`, sezione «Capitolo 2 — sessioni sul Chuwi, binari M…M10 e H» (dalla prima sessione sul Chuwi, 2026-12-03, alla decisione sul binario H).

**Ancora aperto: binario H (cuffie Bluetooth con microfono)**, in sospeso per decisione dell'utente (2026-12-05): con cuffie collegate tutto (ascolto e microfono) va su di loro in HFP/SCO; si riprende quando arrivano le cuffie. Passi, rischi e completamento nella sezione citata dell'archivio.

### 2.1 Immagine live

- **Cosa si fa**: l'immagine del capitolo 1 diventa avviabile da chiavetta: il sistema viene caricato in RAM se la memoria basta, altrimenti letto dalla chiavetta; i dati dell'utente stanno in RAM; un menu di avvio precede la partenza (senza scelta di modalità: vedi fase 4.5). I dischi interni non vengono montati.
- **Gate**: in QEMU il sistema si avvia da una chiavetta virtuale, sia con 8 GB sia con 4 GB di memoria (il minimo dichiarato); un disco virtuale collegato ha la stessa impronta prima e dopo la sessione; dopo l'avvio in RAM la chiavetta virtuale si può staccare senza che il sistema si blocchi.
- **Obiettivo del gate**: la promessa della live è "non tocca il disco". Va dimostrata con una misura in macchina virtuale prima di rischiare il disco vero del tablet.

### 2.2 Canale di diagnosi

- **Cosa si fa**: si prepara un modo per leggere i registri del tablet prima che il Wi-Fi funzioni: adattatore di rete USB con adb via rete, oppure, come riserva, registri salvati su una partizione della chiavetta. Si decide con l'utente in base a ciò che ha a disposizione.
- **Gate**: dal server, o dal tablet tornato a Debian, si leggono i registri completi di un avvio fatto su un PC reale o sul tablet, anche se l'avvio non è arrivato alla home.
- **Obiettivo del gate**: il primo avvio su hardware vero quasi mai riesce al primo colpo. Senza registri, uno schermo nero non dice nulla e ogni tentativo è alla cieca.

### 2.3 Primo avvio sul Chuwi

- **Cosa si fa**: uno script scrive l'immagine su una chiavetta reale, con controllo di ciò che è stato scritto; l'utente avvia il Chuwi dalla chiavetta. Si correggono i problemi che emergono dai registri.
- **Gate**: il Chuwi arriva alla home; i registri dell'avvio sono archiviati; ogni correzione fatta è generica (confermato dal revisore) oppure, se riguarda solo il Chuwi, è isolata e dichiarata come tale.
- **Obiettivo del gate**: è il passaggio dalla macchina virtuale al ferro. Il gate tiene sotto controllo anche la tentazione di far funzionare il Chuwi con una toppa che rompe la genericità.

### 2.4 Grafica sul Chuwi

- **Cosa si fa**: si verifica e si rifinisce l'accelerazione con la scheda Intel del tablet e con il suo pannello DSI.
- **Gate**: il sistema dichiara in uso il driver Intel e non quello software; nessun difetto visibile (sfarfallii, strappi, colori sbagliati); l'utente conferma che scorrimenti e animazioni sono fluidi.
- **Obiettivo del gate**: la home si raggiunge anche con la grafica software, che su un N100 è inutilizzabile nell'uso reale. Il gate distingue "si vede" da "funziona davvero".

### 2.5 Tocco e schermo

- **Cosa si fa**: tocco, orientamento di base del pannello (verticale di natura) e densità vengono rilevati all'avvio dai dati che l'hardware dichiara, senza valori scritti a mano.
- **Gate**: prova dell'utente: tocco preciso ai quattro angoli e al centro, gesti a più dita riconosciuti, immagine dritta e tocco allineato all'immagine, scritte e pulsanti di misura comoda. La stessa immagine in QEMU, con uno schermo diverso, sceglie da sola una densità sensata.
- **Obiettivo del gate**: un tocco sfalsato o ruotato rispetto all'immagine è l'errore tipico dei tablet con pannello verticale. La seconda prova assicura che la soluzione non sia tarata solo sul Chuwi.

### 2.6 Disco intatto sul tablet

- **Cosa si fa**: verifica sul tablet vero di ciò che la 2.1 ha misurato in macchina virtuale.
- **Gate**: durante la sessione live nessuna partizione del disco interno risulta montata; dopo lo spegnimento Debian sul tablet si avvia come prima e il suo controllo del file system non segnala nulla.
- **Obiettivo del gate**: garantire all'utente che provare la live non mette a rischio il sistema installato.

### Check finale del capitolo 2

- *Completezza*: i sei gate nel registro.
- *Ripetizione*: chiavetta riscritta da un'immagine compilata da zero; prove 2.3-2.6 rieseguite in una sola sessione.
- *Regressione*: la stessa immagine supera in QEMU le prove automatiche del capitolo 1 (avvio UEFI, moduli, grafica AMD, ripiego software).
- *Chiusura*: `ANALISI-TABLET.md` aggiornato con ciò che ora funziona sotto Android; revisore; OK dell'utente.

---

# Capitolo 3 — Periferiche

**Traguardo**: sul Chuwi, dalla live, funziona tutto l'hardware tranne le fotocamere. Tutti gli HAL sono nella variante generica scelta nella ricerca 0.6b.

### Sviluppo in parallelo

Il capitolo più adatto al parallelo: sette componenti, sette cartelle, nessun file in comune.

| Binario | Fase | Chi | File propri | Prova in isolamento (in QEMU) | Parte |
|---|---|---|---|---|---|
| 3-A Wi-Fi | 3.1 | `programmatore` | `hal/wifi/` | con la scheda Wi-Fi simulata del kernel: rete simulata vista e collegata | apertura |
| 3-B Bluetooth | 3.2 | `programmatore` | `hal/bluetooth/` | con un adattatore virtuale il servizio parte; senza adattatore nessun errore | apertura |
| 3-C Audio | 3.3 | `programmatore` | `hal/audio/` | suono in uscita con due schede virtuali diverse, senza modifiche fra l'una e l'altra | apertura |
| 3-D Sensori | 3.4 | `programmatore` | `hal/sensori/` | senza sensori il sistema parte; con un sensore simulato questo compare nell'elenco | apertura |
| 3-E Batteria, luminosità, tasti | 3.5 | `programmatore` | `hal/energia/` | senza batteria: dispositivo alimentato; con la batteria simulata del kernel: percentuale letta | apertura |
| 3-F Sospensione | 3.6 | `programmatore` (codice delicato) | `hal/sospensione/`, `script/prove/cicli-sospensione.sh` | cicli di sospensione e risveglio in QEMU | apertura |
| 3-G Collegamenti a caldo | 3.7 | `programmatore` | `script/prove/usb-a-caldo.sh` (più eventuali correzioni in `device/moduli/`, in coda dopo gli altri) | chiavetta e tastiera USB virtuali aggiunte a sistema acceso | apertura |

Sette binari insieme.

**Ordine di integrazione**: 3-A → 3-B → 3-C → 3-D → 3-E → 3-G → 3-F. La sospensione entra per ultima perché il suo gate controlla che tutti gli altri sopravvivano al risveglio.

**Sessioni di prova sul Chuwi**: due. *Prima*: gate 3.1, 3.2, 3.3, 3.4, 3.5, 3.7 con un'unica immagine. *Seconda*: gate 3.6, con la misura del consumo su una notte.

### 3.1 Wi-Fi

- **Cosa si fa**: HAL basato sulle interfacce standard del kernel, con il servizio di rete di Android; firmware già presente dal capitolo 1.
- **Gate**: dalle Impostazioni l'utente vede le reti, si collega a una rete protetta, apre una pagina web; il collegamento regge un'ora di uso e un trasferimento di grandi dimensioni; adb via Wi-Fi funziona; l'HAL non contiene nomi di schede.
- **Obiettivo del gate**: senza rete il sistema non serve allo scopo ("uso tramite browser"). La prova di durata intercetta i collegamenti che cadono dopo pochi minuti, che una prova veloce non vede.

### 3.2 Bluetooth

- **Cosa si fa**: HAL generico sopra l'interfaccia standard del kernel.
- **Gate**: tastiera, mouse e cuffie Bluetooth si abbinano dalle Impostazioni e funzionano; l'audio in cuffia è continuo; Wi-Fi e Bluetooth funzionano insieme senza disturbarsi.
- **Obiettivo del gate**: Wi-Fi e Bluetooth sul Chuwi condividono lo stesso chip: la prova d'insieme evita di dichiarare chiusa una funzione che ne rompe un'altra.

### 3.3 Audio

- **Cosa si fa**: HAL che elenca le schede audio e sceglie da solo uscita e ingresso; gestione dell'inserimento delle cuffie.
- **Gate**: prova dell'utente: altoparlanti, cuffie con filo (con passaggio automatico all'inserimento), microfono (registrazione riascoltata), volume regolabile; in QEMU, con una scheda audio diversa, il suono esce senza modifiche.
- **Obiettivo del gate**: l'audio è il punto più debole della genericità. Il gate chiede due schede diverse proprio per non accettare una soluzione che funziona solo con quella del Chuwi.

#### 3.3-a Primo passo: solo altoparlanti (approvato dall'utente il 2026-12-04, in sviluppo)

Decisione dell'utente: per ora bastano gli altoparlanti incorporati; cuffie, microfoni e periferiche multimediali in una fase successiva (resto della 3.3).

- **Situazione**: l'HAL audio di AOSP già incluso (modulo "primary") suona davvero su ALSA, scheda 0 dispositivo 0, che sul Chuwi è l'uscita analogica del codec Realtek ALC269VC (scheda HDA classica, non SOF). Ma sul tablet il kernel scrive `snd_hda_intel: Cannot probe codecs, giving up`: il controller parte prima che i driver dei codec siano caricabili (il modulo dell'ALC269 arriva 12 s dopo) e Android non sa caricarli su richiesta, come per il Wi-Fi. Quindi oggi la scheda non esiste e l'audio va nel vuoto.
- **Passi**:
  1. Far trovare i codec al primo colpo, per tutti i codec HDA e non solo il Realtek: dipendenze dichiarate (come la correzione del Wi-Fi) o driver dei codec dentro il kernel; scelta tecnica del programmatore, motivata.
  2. Volumi del mixer all'avvio: le schede HDA partono spesso mute; un piccolo servizio accende e regola i comandi standard (Master, Speaker, PCM, Headphone) dove esistono, senza nomi legati al modello.
  3. Uscita: scheda 0 dispositivo 0 come oggi (la disposizione tipica dei PC Intel e AMD: analogico su 0, HDMI dopo). La scelta automatica della scheda resta per il resto della 3.3: limite dichiarato.
- **File**: `kernel/` (configurazione o dipendenze dei moduli), nuova cartella `hal/audio/` per il servizio dei volumi e le sue regole SELinux; la configurazione audio attuale (`device/audio-stub.mk`) resta.
- **Rischi**: il controller audio viene caricato molto presto (prima di ueventd): bisogna capire da dove e portare con sé i codec; i volumi richiedono regole SELinux nuove (niente permissive).
- **Prova in QEMU**: scheda HDA virtuale con l'uscita registrata su file; si fa suonare il file di prova e il file registrato non deve essere silenzio. Nel registro del kernel nessun `Cannot probe codecs`.
- **Prova sul tablet (gate di questo passo)**: l'utente sente il video di prova dagli altoparlanti con VLC e il volume si regola con i tasti.

### 3.4 Sensori e rotazione

- **Cosa si fa**: HAL basato su IIO che elenca i sensori trovati; orientamento del sensore letto dai dati che il sistema dichiara; si chiarisce che cosa espone l'hub sensori Intel (ISH).
- **Gate**: lo schermo segue il tablet nelle quattro posizioni e nel verso giusto, con il tocco che resta allineato; l'elenco dei sensori di Android coincide con quelli realmente presenti; su una macchina senza sensori (QEMU) il sistema si avvia senza errori.
- **Obiettivo del gate**: una rotazione nel verso sbagliato è l'errore più comune; la prova senza sensori garantisce che l'HAL non sia un presupposto obbligato per l'avvio.

### 3.5 Batteria, ricarica, luminosità, tasti

- **Cosa si fa**: stato della batteria e dell'alimentatore, retroilluminazione, tasti fisici di accensione e volume.
- **Gate**: percentuale e stato di carica coerenti con quelli letti da Debian; collegare e scollegare l'alimentatore si vede entro pochi secondi; la luminosità si regola su tutta la scala; i tasti fisici fanno ciò che ci si aspetta; su una macchina senza batteria (QEMU) il sistema si comporta da dispositivo alimentato.
- **Obiettivo del gate**: una batteria letta male porta a spegnimenti improvvisi o a un sistema che si crede sempre scarico. La prova senza batteria copre i PC fissi.

### 3.6 Sospensione e spegnimento

- **Cosa si fa**: sospensione e risveglio, spegnimento e riavvio puliti; taratura sul Chuwi fra le due modalità che il tablet offre.
- **Gate**: venti cicli sospensione/risveglio di fila senza blocchi; al risveglio schermo, tocco, Wi-Fi, Bluetooth e audio funzionano; il consumo in sospensione su una notte è misurato e accettato dall'utente; spegnimento e riavvio dal menu funzionano.
- **Obiettivo del gate**: la sospensione fallisce di rado e a caso: un solo ciclo riuscito non prova nulla. Il gate chiede ripetizioni e controlla ciò che di solito non torna al risveglio.

### 3.7 Collegamenti esterni

- **Cosa si fa**: periferiche che si attaccano e staccano a sistema acceso: chiavette e dischi USB, tastiera e mouse USB, monitor esterno (non prioritario: si prova e si annota l'esito).
- **Gate**: una chiavetta USB compare nel file manager e si legge e scrive; tastiera e mouse USB funzionano appena collegati; l'esito con il monitor esterno è annotato, qualunque sia.
- **Obiettivo del gate**: verificare il caricamento automatico dei moduli su hardware vero e a caldo, non solo all'avvio.

### Check finale del capitolo 3

- *Completezza*: i sette gate nel registro.
- *Ripetizione*: in un'unica sessione sul Chuwi, tutte le prove in sequenza, con la sospensione a metà: ciò che funzionava prima deve funzionare dopo.
- *Regressione*: prove automatiche del capitolo 1 in QEMU; prove 2.4-2.6 sul Chuwi.
- *Chiusura*: documenti, revisore, OK dell'utente.

---

# Capitolo 4 — Browser e app

**Traguardo**: il sistema è usabile tutti i giorni per ciò che è stato pensato: navigare, e avere le app di base.

### Sviluppo in parallelo

| Binario | Fase | Chi | File propri | Prova in isolamento (in QEMU) | Parte |
|---|---|---|---|---|---|
| 4-A Chromium | 4.1 | `programmatore` | `app/browser/` | i sorgenti della versione stabile fissata sono scaricati e la configurazione di compilazione è accettata; poi: i due pacchetti (browser e WebView) si compilano e il browser si apre in QEMU | **anticipabile** (scaricamento e script subito; compilazione quando la coda è libera) |
| 4-B WebView | 4.2 | `programmatore` | `app/webview/` | l'app di prova mostra la pagina; il sistema indica quel WebView | apertura |
| 4-C App di base e Impostazioni | 4.3 | `programmatore` | `device/app-base/`, `script/prove/giro-app.sh` | lo script apre ogni app e ogni voce delle Impostazioni senza errori | apertura |
| 4-D Maschera di primo avvio | 4.4 | `programmatore` | `app/primo-avvio/` | prove automatiche dell'app: lingua, tastiera e fuso applicati | **anticipabile** dalla fine del capitolo 0 |
| 4-E Finestre automatiche | 4.5 | `programmatore` | `device/desktop/` | in QEMU: parte a tutto schermo con il solo tocco; tastiera e mouse virtuali aggiunti a caldo fanno passare a finestre, tolti fanno tornare indietro | apertura |
| 4-F App ad hoc | 4.6 | un `programmatore` per app | `app/<nome>/` | definita nella specifica di ciascuna app | **anticipabili**, se sono app a sé |

Browser e WebView escono dalla stessa compilazione di Chromium (binario 4-A); il binario 4-B si occupa solo dell'integrazione del WebView nel sistema. Cinque binari insieme, più uno per ogni app ad hoc.

**Ordine di integrazione**: 4-A → 4-B → 4-C → 4-D → 4-E → 4-F. Quasi tutti i gate si provano in QEMU.

**Sessione di prova sul Chuwi**: una, a fine capitolo, con il percorso intero del check finale (video accelerato, tastiera a schermo, maschera con il tocco).

### 4.1 Chromium

- **Cosa si fa**: Chromium puro, compilato da noi sul server dai sorgenti ufficiali del canale stabile (scelta dell'utente del 2026-11-27: non esiste un Chromium puro già pronto per Android x86_64). Il pacchetto entra nell'immagine come app di sistema; la "procedura di aggiornamento" è la ricompilazione sulla versione stabile successiva, da ripetere a ogni aggiornamento di sicurezza (circa ogni due settimane).
- **Gate**: navigazione, più schede, video a tutto schermo con accelerazione, tastiera a schermo nei campi di testo, accesso a Gmail e YouTube dal sito; la procedura di aggiornamento è stata eseguita una volta per davvero, passando da una versione alla successiva.
- **Obiettivo del gate**: il browser è l'app principale e la più esposta alla rete. Non basta che funzioni oggi: bisogna aver dimostrato di saperlo tenere aggiornato.

### 4.2 WebView di sistema

- **Cosa si fa**: il WebView si compila dagli stessi sorgenti e nella stessa versione del browser, con il nome di pacchetto che AOSP già si aspetta (`com.android.webview`), e prende il posto di quello vecchio incluso in AOSP.
- **Gate**: un'app di prova che mostra una pagina dentro di sé funziona; il sistema indica quel WebView come attivo; la stessa procedura di aggiornamento del browser vale per il WebView ed è stata provata.
- **Obiettivo del gate**: molte app non hanno un motore proprio e senza WebView si chiudono all'apertura. È un componente invisibile, facile da dimenticare.

### 4.3 App di base

- **Cosa si fa**: file manager e installer di APK di AOSP, tastiera a schermo, Impostazioni, terminale; adb attivo in partenza.
- **Gate**: ogni app si apre e svolge il suo compito; un APK di prova si installa dal file manager e si avvia; le voci delle Impostazioni che portano a funzioni tolte non provocano errori; l'elenco delle app coincide ancora con quello approvato nella 1.6.
- **Obiettivo del gate**: dopo la scrematura è facile lasciare menu che puntano a componenti rimossi. Il gate cerca proprio questi vicoli ciechi.

### 4.4 Maschera di primo avvio

- **Cosa si fa**: piccola app nostra che al primo schermo chiede lingua, tastiera e fuso orario, e poi porta alla home.
- **Gate**: scegliendo italiano, tastiera italiana e fuso di Roma, tutto il sistema risulta in italiano, la tastiera fisica e quella a schermo hanno la disposizione giusta, l'ora è corretta; la maschera si usa sia con il tocco sia con mouse e tastiera; l'immagine senza scelte resta in inglese.
- **Obiettivo del gate**: è la prima cosa che l'utente vede, e sostituisce la procedura guidata di Google. Deve funzionare con ogni tipo di ingresso, perché a quel punto non si sa ancora che macchina sia.

### 4.5 Finestre automatiche

Testo approvato dall'utente il 2026-11-27; sostituisce "Modalità tablet e desktop" (due voci al menu di avvio), superata dall'analisi 0.6f.

- **Cosa si fa**: una sola immagine, senza scelta al menu. Lo schermo interno viene dichiarato adatto alle finestre. Android passa da solo a finestre quando trova una tastiera fisica insieme a un touchpad o a un mouse (per il mouse serve una nostra modifica di poche righe), uno schermo esterno o un dispositivo a forma di portatile, e torna a tutto schermo quando spariscono. Un parametro di avvio facoltativo forza le finestre, come uscita di sicurezza.
- **Gate**: in QEMU, con il solo tocco, il sistema parte a tutto schermo; aggiungendo a caldo tastiera e mouse passa a finestre, e togliendoli torna a tutto schermo; avviato già con tastiera e mouse, parte a finestre; a finestre: si spostano, si ridimensionano, si affiancano, e il browser è usabile con mouse e tastiera; sul Chuwi, prova dell'utente con tastiera e mouse Bluetooth, compresa una disconnessione e riconnessione senza sfarfallii fastidiosi.
- **Obiettivo del gate**: verificare che il passaggio sia davvero automatico e reversibile, e che non rimbalzi avanti e indietro a ogni riconnessione.

### 4.6 Altre app ad hoc

- **Cosa si fa**: l'elenco si decide con l'utente all'apertura del capitolo (candidata nota: avvisi dei siti tramite il VPS, al posto delle notifiche di Google). Per ogni app si scrivono una specifica e un gate propri, aggiunti a questo piano.
- **Gate**: ogni app dell'elenco approvato ha superato il proprio gate; se l'elenco è vuoto, lo è per decisione scritta dell'utente.
- **Obiettivo del gate**: impedire che "le app che mancano" restino una voce aperta senza fine che non lascia mai chiudere il capitolo.

#### 4-G App "Diagnostica" (approvata dall'utente il 2026-12-06, sera; binario 4-G)

Richiesta dell'utente dopo la prima prova sul tablet di un amico (Chuwi Hi10 Max, Core Ultra 5 125U, a 700 km): Wi-Fi che non si attiva e rotazione invertita, ma nessun modo di avere i registri senza farsi spedire la chiavetta. Serve una **diagnosi a distanza** che chiunque sappia fare: aprire un'app, toccare un pulsante, mandare un file. Riapre la 4.6 (elenco non più vuoto: questa app, per decisione dell'utente).

- **Obiettivo**: un'app integrata in ogni immagine, "Diagnostica", che mappa l'hardware del dispositivo su cui gira e lo confronta con quello che Android ne ha fatto, e scrive un rapporto in un file che si apre anche da Windows.
- **Cosa mostra sullo schermo**: un elenco per componente (grafica, schermo e tocco, Wi-Fi, Bluetooth, audio, fotocamere, sensori, batteria, sospensione, USB) con un esito semplice: *funziona* / *driver presente ma con errori* / *nessun driver* / *non trovato*, e una riga di motivo (es. "Wi-Fi: scheda Intel 8086:7e40, driver iwlwifi caricato, firmware iwlwifi-ma-b0-gf-a0-89 non caricato").
- **Cosa raccoglie** (tutto in sola lettura): identità del dispositivo (DMI: produttore, modello, BIOS), processore e memoria; dispositivi PCI, USB, ACPI, I2C/HID con il driver agganciato o la sua mancanza; moduli caricati e moduli disponibili che corrispondono a un dispositivo ma non sono stati caricati; errori di firmware e di driver dal kernel; uscite video, orientamento del pannello e modo; schede audio e loro uscite e ingressi; sensori IIO con la voce della tabella di systemd usata e la matrice finale (la diagnosi della rotazione); fotocamere viste da kernel e libcamera; stato di Wi-Fi e Bluetooth; batteria e modi di sospensione; versione dell'immagine e riga di comando del kernel; un estratto di kmsg e logcat dell'avvio corrente e, se c'è, gli ultimi avvii della scatola nera (compressi, con tetto di qualche MB).
- **Riservatezza**: niente numeri di serie, indirizzi MAC mascherati, nessun nome di rete Wi-Fi, nessun dato delle app. L'app dice in una riga cosa contiene il rapporto prima di salvarlo.
- **Dove salva** (aggiunta dell'utente: in live, se la rete va, il file si manda per email dal browser):
  0. sempre anche nella cartella **Download** di Android, così il selettore di file di Chromium lo trova per allegarlo a un'email (webmail); in più il pulsante "Condividi" di Android. In live la cartella sta in RAM: vale per la sessione in corso;
  1. sulla chiavetta stessa da cui gira, in una **nuova piccola partizione FAT** (`CHUWI-RAPPORTI`, ~64 MB, tipo "dati Microsoft" perché Windows le dia una lettera; la ESP non va bene: Windows non la mostra). L'amico spegne, avvia Windows, attacca la chiavetta, trova `RAPPORTO-<modello>-<data>.zip` e lo manda per email. Serve una sola chiavetta, ed è l'unica strada quando il guasto è proprio la rete (il caso dell'Hi10 Max);
  2. in alternativa, "Salva altrove…" con il selettore di file di Android (seconda chiavetta, scheda SD): unica strada quando il sistema sarà installato sul disco interno.
- **Come è fatta** (sullo stesso schema della scatola nera, solo meccanismi di Android): un raccoglitore (script vendor avviato da init su richiesta, tramite una proprietà che solo l'app può scrivere) legge sysfs, kmsg e logcat e prepara il rapporto; l'app (privilegiata, in system_ext, Java come il Segnalibro) mostra il riepilogo e salva. Come la scatola nera, il raccoglitore gira nel dominio SELinux `su`: esiste solo nelle build userdebug, cioè in tutte le immagini di oggi, compresa quella per amici. Per una futura build "user" servirà un dominio proprio con permessi stretti (da fare con la 6.1, annotato come limite).
- **File**: `app/diagnostica/` (nuovo: app, raccoglitore, init .rc, sepolicy, LEGGIMI), `avvio/crea-immagine.sh` (partizione `CHUWI-RAPPORTI`), `script/prepara-tablet.sh` e `prova-live.sh` (nuova partizione ammessa), frammento di prodotto in `device/`.
- **Passi**: (1) raccoglitore + rapporto, provato in QEMU; (2) app con elenco ed esiti; (3) partizione FAT e salvataggio, provato in QEMU con un disco virtuale montato poi sul server come lo vedrebbe Windows (FAT leggibile, zip integro); (4) build, `prepara-tablet.sh`, prova sul tuo Chuwi: il rapporto deve tornare con `ANALISI-TABLET.md`; (5) nuova immagine per amici `amici-2`.
- **Rischi**: scrivere su una partizione della chiavetta di avvio mentre Android gira (si monta solo per il tempo della scrittura, `sync` e smontaggio subito; mai la ESP né le partizioni di Android); 64 MB tolti allo spazio della chiavetta (trascurabile); l'esito "funziona/non funziona" automatico può sbagliare: i dati grezzi restano sempre nel rapporto e la diagnosi vera la facciamo noi.
- **Gate**: in QEMU, rapporto completo con i dispositivi virtuali giusti, un dispositivo senza driver segnalato come tale, file leggibile dal server come FAT; sul tuo Chuwi, rapporto coerente con `ANALISI-TABLET.md` (Wi-Fi Intel CNVi, accelerometro NSA2513 con la sua voce hwdb, IPU6 e due sensori, ALC269); l'amico riesce a mandare il file senza aiuto.

#### 4-G3 Diagnostica approfondita (2026-12-07) — approvata dall'utente per le prossime release ("sarà di grande aiuto"); strumento per i collaboratori che provano modelli nuovi, si coordina con `analisi/riconoscimento-hardware.md`

- **Obiettivo**: dal rapporto di un amico a distanza capire la causa di un guasto senza dover tornare a chiedere. Oggi il rapporto dice solo se un driver è caricato; con l'Hi10 Max non è bastato per la rotazione.
- **Due modi**: *Rapido* (com'è oggi, 30 s, nessuna domanda) e *Completo guidato* (5-10 minuti: l'app mostra un passo alla volta, l'utente esegue e preme Avanti o "Non funziona"; ogni passo registra dati prima, durante e dopo).
- **Passi del modo completo**: (1) rotazione: quattro posizioni del tablet, per ciascuna valori dell'accelerometro grezzi e per Android, rotazione proposta e applicata dal sistema, stato del modo finestre e della modalità tablet; (2) tocco: toccare quattro angoli e centro, coordinate ricevute contro attese; (3) tasti: accensione breve, volume su e giù, eventi ricevuti; (4) audio: tono dall'altoparlante (l'utente dice se lo sente) e livello del microfono per 3 s, senza salvare la registrazione; (5) fotocamere: apertura di ciascuna, risoluzione, fotogrammi al secondo e luminosità media di 30 fotogrammi, senza salvare immagini; (6) Wi-Fi: stato, scansione (solo numero di reti e bande, nessun nome), connessione, velocità del collegamento, errori del driver; (7) Bluetooth: scansione (solo numero di dispositivi); (8) luminosità: tre livelli, valore scritto e riletto; (9) batteria e alimentatore: corrente per 30 s, staccare e riattaccare il cavo; (10) sospensione: una sospensione breve con risveglio automatico, tempi e sorgenti di risveglio.
- **Sempre, in entrambi i modi**: registro del kernel completo filtrato, firmware mancanti, errori ACPI, moduli senza dispositivo, rifiuti SELinux (riassunto da `rifiuti-selinux.sh`), stato del modo finestre e della rotazione.
- **Esito per passo**: funziona / non funziona con il dato che lo dimostra / saltato; nel riepilogo una riga "probabile causa" quando il dato la indica (es. "sensore senza eventi", "eventi presenti ma rotazione bloccata dal sistema").
- **Privacy**: come oggi (nessun SSID, MAC, seriale, IP); niente immagini né audio salvati.
- **Rischi**: l'app cresce (oggi 490 righe Java + 1040 di raccoglitore); i passi attivi (sospensione, luminosità, audio) cambiano lo stato del tablet e vanno sempre riportati come prima; ogni passo deve avere un tempo massimo per non bloccare l'app.
- **Completamento**: in QEMU il modo completo arriva in fondo con i passi che QEMU permette (gli altri "saltato" con motivo) e `PROVA DIAGNOSTICA: SI`; sul Chuwi Hi10 X1 tutti i passi danno un esito coerente con il collaudo; poi la chiavetta per l'amico.
- **Subito, prima dell'OK** (già in corso, 4-G2): la sezione rotazione del modo rapido, per la chiavetta `amici-3`.

### 4.7 Aspetto e personalizzazione (decisioni dell'utente del 2026-12-08; contenuto da approvare)

Decisione dell'utente (2026-12-08): "la live deve uscire completa", quindi anche l'aspetto. Predefiniti: tema, caratteri e suoni standard di AOSP; launcher standard (Launcher3). Tutto deve essere personalizzabile dall'utente.

Trovato il 2026-12-08: nell'immagine mancano il selettore "Sfondo e stile" (ThemePicker e WallpaperPicker2 sono nei sorgenti AOSP ma non nel prodotto) e tutti i suoni (nessuna suoneria o suono di notifica; nel logcat dell'Hi10 Max `Effect_Tick.ogg` e `ChargingStarted.ogg` ENOENT).

| Binario | Contenuto |
|---|---|
| 4-H1 Icone | Tema Kora (versione fissata, licenza GPL-3 inclusa) alle app di sistema e, con la tabella pacchetto → icona di YASDE (`data/icone-kora.txt`), alle app installate dopo (decisione 2026-11-27) |
| 4-H2 Sfondo e stile | ThemePicker + WallpaperPicker2 di AOSP nell'immagine: scelta di sfondo, colori Material You, modo scuro, griglia e forma delle icone |
| 4-H3 Electric Blue preinstallato, non predefinito | sfondo sfumato `#030c1a` → `#0b3d6b` fra gli sfondi e colore `#38c6ff` fra le opzioni di colore, selezionabili da "Sfondo e stile" (niente vetro né aloni di YASDE) |
| 4-H4 Sfondi | raccolta di sfondi con licenza libera (testi delle licenze inclusi); fonti e selezione da proporre all'utente |
| 4-H5 Suoni | suoni standard di AOSP (`frameworks/base/data/sounds`): suonerie, notifiche, sveglie, suoni dell'interfaccia; scelta da Impostazioni → Suono |
| 4-H6 Rifiniture | voci di Impostazioni che non aprono nulla nascoste o funzionanti; posizione dei tre tasti di navigazione (giudizio dell'utente); lingua italiana e fuso orario dal primo avvio (AVV-02, AVV-08) |
| 4-H7 Primo avvio | maschera di primo avvio (4.4) accesa nella versione di consegna |

**Stato (2026-12-08 sera)**: rami `binario-4-H-aspetto` (ThemePicker, ChuwiSfondi con Electric Blue + 8 sfondi scelti dall'utente: KDE Altai, Evening Glow, Fallen Leaf, Honeywave, Mountain, Nuvole, Scarlet Tree, elementary Odin; ChuwiTemiStub col colore #38c6ff; suoni AOSP), `binario-4-H-icone` (patch di una classe di Launcher3, pacchetto ChuwiIconeKora, Kora ff8ee3c), `binario-4-H-rifiniture` (italiano di serie; censimento di 97 voci di Impostazioni, nessun crash) approvati dalla sessione principale. Decisioni dell'utente: pacchetti ThemePicker, ChuwiSfondi, ChuwiTemiStub, ChuwiIconeKora e Diagnostica approvati nell'elenco; tasti di navigazione come in AOSP (overlay scartato); "Password e passkey" resta; "Riepilogo notifiche" e "Organizzatore notifiche" nascosti (servizio IA assente). Da unire in `integrazione-36` (attenzione: APP-26/APP-27 creati da tre rami diversi, da rinumerare).

**Gate 4.7**: prove in QEMU con schermate (icone, Sfondo e stile con Electric Blue selezionabile, suoni presenti e riproducibili, Impostazioni senza voci vuote) e giudizio dell'utente sul tablet; nessun avviso di licenza mancante in `controllo-pacchetti.sh`.

### Check finale del capitolo 4

- *Completezza*: i sei gate nel registro.
- *Ripetizione*: da una chiavetta nuova, il percorso intero come lo farebbe un utente: menu, maschera, Wi-Fi, browser, installazione di un APK; una volta con il solo tocco e una con tastiera e mouse.
- *Regressione*: prove automatiche del capitolo 1; prove del capitolo 3 in forma breve (una per periferica, sospensione compresa).
- *Chiusura*: misure di dimensione, memoria e avvio confrontate con quelle della 1.6 e differenze spiegate; revisore; OK dell'utente.

---

# Capitolo 5 — Fotocamere

**Traguardo**: le due fotocamere integrate del Chuwi e una webcam USB funzionano da Android.

### Sviluppo in parallelo

Qui la catena è in fila per natura (kernel → libcamera → HAL → browser), ma i pezzi si possono scrivere insieme, perché ognuno ha una prova in isolamento su una fotocamera virtuale.

| Binario | Fase | Chi | File propri | Prova in isolamento | Parte |
|---|---|---|---|---|---|
| 5-A Patch del kernel | 5.1 | `programmatore` | `kernel/patch/fotocamere/` | il kernel con le patch si compila e supera in QEMU le prove 1.2 e 1.3 | **anticipabile** dalla fine del capitolo 1 |
| 5-B libcamera in AOSP | 5.2 | `programmatore` | `hal/fotocamera/libcamera/` | si compila; in QEMU salva un fotogramma dalla fotocamera virtuale del kernel | apertura |
| 5-C HAL fotocamera | 5.3 | `programmatore` | `hal/fotocamera/` | in QEMU Android elenca la fotocamera virtuale e ne mostra l'anteprima | dopo 5-B |
| 5-D Webcam USB | 5.4 | `programmatore` | `hal/webcam/` | in QEMU, con una webcam USB passata alla macchina virtuale: anteprima, distacco senza errori | apertura |
| 5-E Pagina di prova | 5.5 | `programmatore` | `script/prove/pagina-fotocamera/` | la pagina funziona nel browser di Debian, sul tablet | apertura |

Quattro binari insieme, 5-C in coda a 5-B.

**Ordine di integrazione**: 5-A → 5-B → 5-C → 5-D → 5-E, ognuno con il suo gate.

**Sessioni di prova sul Chuwi**: due. *Prima*: gate 5.1, 5.2, 5.3, 5.4. *Seconda*: gate 5.5, con videochiamata e cicli di sospensione.

### 5.1 Driver nel kernel

- **Cosa si fa**: si applicano al nostro kernel le patch del progetto locale `../INTEL-CAMERA` per i sensori GC5035 e GC8034; si tiene nota di quali patch sono già entrate nel kernel ufficiale.
- **Gate**: sul Chuwi i due sensori risultano agganciati al loro driver e la catena di acquisizione è completa; il kernel con le patch supera ancora le prove 1.2 e 1.3 in QEMU.
- **Obiettivo del gate**: separare i problemi del kernel da quelli di Android. Se i sensori non sono agganciati, tutto il lavoro successivo sarebbe tempo perso.

### 5.2 Acquisizione con libcamera

- **Cosa si fa**: si compila libcamera dentro AOSP con l'elaborazione software dell'immagine e la si prova da riga di comando, senza passare da Android.
- **Gate**: da terminale si salva un fotogramma da ciascuna delle due fotocamere, e l'immagine è riconoscibile, dritta e con colori plausibili.
- **Obiettivo del gate**: verificare lo strato intermedio da solo. Un'immagine nera in un'app può avere dieci cause; qui se ne escludono otto.

### 5.3 HAL fotocamera

- **Cosa si fa**: si collega libcamera al servizio fotocamera di Android, con posizione (anteriore, posteriore) e orientamento dichiarati correttamente.
- **Gate**: Android elenca due fotocamere con la posizione giusta; un'app di prova mostra l'anteprima di ciascuna, dritta in tutte e quattro le rotazioni del tablet.
- **Obiettivo del gate**: l'immagine capovolta o specchiata è l'errore classico; la prova nelle quattro rotazioni lo intercetta.

### 5.4 Webcam USB

- **Cosa si fa**: si attiva l'HAL di AOSP per le webcam USB, in modo che conviva con quello delle fotocamere integrate.
- **Gate**: una webcam USB collegata a caldo compare e mostra l'anteprima; staccandola il sistema non va in errore; su una macchina senza fotocamere integrate (QEMU con webcam virtuale o PC) la webcam funziona da sola.
- **Obiettivo del gate**: è la parte generica del capitolo: su ogni altro dispositivo le fotocamere integrate del Chuwi non ci sono, e il sistema deve reggere lo stesso.

### 5.5 Uso reale

- **Cosa si fa**: prova dal browser, che è il modo in cui le fotocamere verranno usate.
- **Gate**: una pagina di prova mostra video e audio da ciascuna fotocamera con il microfono; una videochiamata di prova di dieci minuti regge; l'utente giudica accettabile la qualità; venti cicli di sospensione con la fotocamera usata prima e dopo.
- **Obiettivo del gate**: il requisito è "niente Android zoppo": conta l'uso vero, non l'anteprima. La prova di sospensione è qui perché i driver delle fotocamere sono fra quelli che più spesso la rompono.

### Check finale del capitolo 5

- *Completezza*: i cinque gate nel registro.
- *Ripetizione*: prove 5.1-5.5 in una sola sessione su un'immagine compilata da zero.
- *Regressione*: prove automatiche del capitolo 1; prove brevi dei capitoli 3 e 4, con attenzione a sospensione e audio.
- *Chiusura*: `ANALISI-TABLET.md` senza più componenti "da chiarire"; revisore; OK dell'utente.

---

# Capitolo 6 — Chiusura della live

**Traguardo**: un'immagine live finita, sicura quanto deve, provata su più di una macchina, ricostruibile.

### Sviluppo in parallelo

Capitolo di verifica più che di scrittura: poco da parallelizzare.

| Binario | Fase | Chi | File propri | Prova in isolamento | Parte |
|---|---|---|---|---|---|
| 6-A SELinux | 6.1 | `programmatore` (codice delicato) | regole già consegnate dai binari, più `device/sicurezza/` | in QEMU: modalità bloccante, prove automatiche senza rifiuti | apertura |
| 6-B Versioni e ricostruzione | 6.2 | `programmatore` | `versioni`, `script/ricostruisci.sh` | ogni componente esterno ha una versione fissata; lo script, provato a secco, elenca tutti i passi | apertura |
| 6-C Collaudo generale | 6.5 | `programmatore` | `script/prove/collaudo.sh`, elenco delle prove manuali | il numero di prove elencate coincide con il numero di gate nel registro | apertura |
| 6-D Pagina d'uso | 6.6 | `programmatore` | `USO.md` | il revisore esegue la pagina alla lettera in QEMU | apertura |
| 6-E Procedura di aggiornamento | 6.7 | `programmatore` | `script/aggiorna.sh` | a secco: elenca le versioni nuove di ogni componente e i passi; con versioni finte fermate a metà, si ferma con il motivo | dopo 6-B e 6-C |

Quattro binari insieme.

**Ordine di integrazione**: 6.1 → 6.2 → 6.3 e 6.4 insieme (macchine diverse) → 6.5 → 6.6.

**Sessioni di prova**: una sul secondo dispositivo (6.4) e una, lunga, sul Chuwi per il collaudo generale (6.5).

### 6.1 SELinux bloccante

- **Cosa si fa**: si raccolgono i rifiuti registrati nei capitoli precedenti, si scrivono le regole per i nostri componenti, si passa alla modalità che blocca.
- **Gate**: il sistema dichiara la modalità bloccante; durante un giro completo di prove non compare nessun rifiuto nei registri; nessuna regola del tipo "permetti tutto" per un nostro componente (confermato dal revisore).
- **Obiettivo del gate**: l'isolamento delle app è uno dei motivi per cui si è scelto Android. Lasciarlo spento, o accenderlo con regole di comodo, svuoterebbe quella scelta.

#### 6-A Piano (2026-12-07) — approvato dall'utente ("ok"), compresa la proposta sui rifiuti AOSP; in corso

- **Situazione**: l'immagine è già enforcing dall'inizio; la fase consiste nel dimostrare che è pulita e che le regole sono strette.
- **Passi**: (1) `script/prove/rifiuti-selinux.sh`: raccoglie i rifiuti da QEMU, dal tablet via adb e dalla scatola nera, li raggruppa per dominio/tipo/permesso e separa i nostri da quelli di AOSP → `RIFIUTI SELINUX: N`; (2) controllo statico delle nostre ~40 `.te`: ogni regola larga (sysfs generico, `domain`, capability da amministratore, `dontaudit` che nasconde rifiuti veri: 6 regole e 10 file con `dontaudit` da guardare) si stringe etichettando il file preciso o si giustifica con un commento; nessun dominio permissive; il dominio della diagnosi solo nelle build debuggable; (3) correzioni, ripetendo la prova della periferica toccata dopo ognuna; (4) build integrata e gate.
- **Fonti dei rifiuti sull'hardware vero**: la sessione `prove/sessione-collaudo-1.md` con `tablet-31`.
- **Rischi**: una regola stretta può rompere una periferica senza errori visibili → prova della periferica dopo ogni modifica.
- **Proposta da approvare**: i rifiuti di componenti AOSP puri si correggono solo se causati dal nostro hardware o dalla nostra configurazione; gli altri si annotano in `analisi/difetti-di-terzi.md`.
- **Completamento**: gate della 6.1; resoconto del controllo in `analisi/selinux-6.1.md`.
- **Decisioni dell'utente (2026-12-07, "sì, sì")**: (1) `chuwi_gpu_scelta` si stringe con etichette in `file_contexts` al posto di `relabelfrom` su tutto `sysfs` e `fowner`, accettando che i domini grafici leggano `vendor`, `device`, `class` e `boot_vga` di tutti i dispositivi PCI; passo separato, dopo la build delle prime correzioni, con `prova-scelta.sh`; (2) `dopo-riavvio.sh` rimette da sé i permessi di `nicfio` su `/dev/kvm` e sulle schede audio quando i dispositivi vengono ricreati (il 2026-12-07 alle 07:28 `/dev/kvm` era stato ricreato senza permessi e le prove in QEMU fallivano).

### 6.2 Ricostruzione da zero

- **Cosa si fa**: a server appena riavviato, seguendo solo i documenti, si ricostruisce l'intera immagine: allestimento, kernel, sistema, immagine live.
- **Gate**: l'immagine si ottiene con i soli comandi scritti in `CLAUDE.md`, senza passaggi a memoria; le versioni di tutti i componenti esterni (ramo AOSP, kernel, Mesa, browser, firmware) sono fissate e scritte.
- **Obiettivo del gate**: dopo mesi di lavoro il server contiene aggiustamenti fatti a mano e dimenticati. Il gate garantisce che il progetto stia nei file e non nello stato casuale di una macchina.

### 6.3 Prova su AMD

- **Cosa si fa**: l'immagine finale nella VM con la RX 6800 (controllato che Remotix sia spento).
- **Gate**: home con accelerazione sulla scheda AMD, browser con video, entrambe le modalità.
- **Obiettivo del gate**: confermare, sull'immagine finale e non su quella del capitolo 1, che la grafica funziona su un secondo produttore.

### 6.4 Prova di genericità

- **Cosa si fa**: la stessa chiavetta, senza alcuna modifica, su almeno un altro dispositivo reale scelto con l'utente. Si annota che cosa funziona e che cosa no.
- **Gate**: home, grafica accelerata, ingresso (tocco o mouse e tastiera), rete e audio funzionano; ciò che non funziona è annotato nei limiti noti con la causa; nessuna modifica all'immagine è stata necessaria per avviarla.
- **Obiettivo del gate**: è la sola prova diretta dello scopo del progetto. Tutto ciò che precede dimostra che il sistema è stato costruito in modo generico; questo dimostra che lo è.

### 6.5 Collaudo generale

- **Cosa si fa**: sull'immagine prodotta nella 6.2, tutte le prove dei capitoli 1-5 in un'unica tornata, automatiche e manuali, seguendo l'elenco del registro.
- **Gate**: tutti i gate dei capitoli 1-5 risultano superati sull'immagine finale; nessuno è stato saltato; le deroghe eventuali sono quelle già scritte, nessuna nuova.
- **Obiettivo del gate**: è il controllo contro le fasi saltate e le regressioni accumulate. Se una voce del registro non ha la sua spunta su questa immagine, la live non è finita.

### 6.6 Consegna

- **Cosa si fa**: l'immagine viene archiviata su `/srv` con la sua impronta e un numero di versione; si aggiornano i documenti e l'elenco dei limiti noti; si scrive una pagina d'uso (come scrivere la chiavetta, come avviare, che cosa aspettarsi).
- **Gate**: l'immagine archiviata, riscritta su chiavetta seguendo la pagina d'uso, si avvia sul Chuwi; l'impronta coincide; i limiti noti in `FATTIBILITA.md` corrispondono a ciò che il collaudo ha mostrato.
- **Obiettivo del gate**: assicurare che ciò che resta in archivio sia proprio ciò che è stato collaudato, e che fra sei mesi si sappia ancora usarlo.

### 6.7 Procedura di aggiornamento

Aggiunta il 2026-12-06 su proposta dell'utente ("una procedura da lanciare a mano che ricostruisce il tutto; il risultato è l'immagine da usare, ISO o altro si deciderà").

- **Cosa si fa**: `script/aggiorna.sh`, lanciata a mano: cerca le versioni nuove dei componenti esterni dentro la stessa versione principale (patch di sicurezza di AOSP sul ramo, Chromium stabile, kernel 7.3.y, Mesa, firmware), mostra l'elenco "da → a" e aspetta l'OK; aggiorna `versioni`; ricostruisce da zero con `ricostruisci.sh`; lancia `collaudo.sh`; se il collaudo dà SI produce l'immagine da usare (formato da decidere: immagine disco, ISO o altro) con impronta e riepilogo dei cambiamenti; se qualcosa si rompe si ferma dicendo dove. I salti di versione principale (kernel 7.5, Android 18) restano fuori: sono lavori a sé. Migrazione al kernel 7.5 (decisione dell'utente del 2026-12-06): lavoro ad hoc all'uscita del 7.5 (marzo-aprile 2027), perché porta le voci `ipu-bridge` delle fotocamere e forse i driver dei sensori; si rifanno le prove dei capitoli 1 e 5 e si tolgono le patch di `kernel/patch/fotocamere/` entrate nel kernel ufficiale.
- **Gate**: un giro vero, la "mega-ricompilata" finale con Chromium aggiornato, produce un'immagine che supera il collaudo e si avvia sul Chuwi; la procedura di aggiornamento del browser della 4.1 risulta eseguita in quel giro.
- **Obiettivo del gate**: che restare aggiornati sia un comando, non un lavoro di giorni, e che ogni aggiornamento passi dalle stesse prove.

### Check finale del capitolo 6

- *Completezza*: i sei gate nel registro.
- *Ripetizione e regressione*: coperte dal collaudo 6.5, che per costruzione riesegue tutto.
- *Chiusura*: revisore sull'insieme; OK dell'utente alla versione 1 della live; questo piano ridotto a riepilogo, con il registro conservato.

---

## Registro dei gate

| Gate (di binario o di fase) | Data | Esito | Traccia |
|---|---|---|---|
| 0.1 Server pronto e git | 2026-11-27 | superato | `SERVER PRONTO` in `/media/CHUWI-ANDROID/log/dopo-riavvio-2026-11-27-*.log` sul server; `/dev/kvm` apribile da `nicfio`; nessuna VM né build di Remotix attiva; un processo di attesa inerte lasciato da una sessione Remotix (pid 8905) è stato terminato su indicazione dell'utente (Remotix concluso), senza toccare alcun file; primo salvataggio git `8b5b1c9` |
| 0.2 Ricontrolli alla ripresa | 2026-11-27 | superato | `analisi/ricontrolli.md`; risposte in `FATTIBILITA.md`, sezione "Ricontrolli del 2026-11-27"; rami verificati sull'archivio dei manifest; ramo scelto `android17-release` |
| Binario 0-C (script) | 2026-11-27 | superato alla seconda consegna | prima revisione DA CORREGGERE (lucchetto ereditato dai processi figli, ramo predefinito, ritentativi di rete, due avvisi di shellcheck); seconda: APPROVATO; shellcheck senza avvisi sul server; prove in `/media/CHUWI-ANDROID/log/prova-0C/`. Le opzioni dell'emulatore e l'elenco dei bersagli si verificano dal vero nelle fasi 0.4 e 0.5 |
| 0.3 Scaricamento dei sorgenti | 2026-11-27 | superato | `/media/CHUWI-ANDROID/log/scarica-2026-11-27-1717.log`: `repo sync has finished successfully`, zero righe di errore; 1084 progetti nel manifest, tutti presenti su disco; tempo 16 min 33 s; spazio 139 GB |
| 0.4 Compilazione del riferimento | 2026-11-27 | superato | prima esecuzione (`compila-2026-11-27-1734.log`, 3 h 09 min): tutto compilato, fallito solo l'ultimo passo `super.img` (partizioni 1886 MiB contro i 1800 previsti dal bersaglio, variante userdebug); seconda esecuzione con `BOARD_EMULATOR_DYNAMIC_PARTITIONS_SIZE=2684354560`, senza toccare i sorgenti (`compila-2026-11-27-2045.log`, 10 min): `build completed successfully`, `FINITO OK`; `out/` 103 GB; picco RAM 31,7 GB + swap 20 GB; misure in `SERVER.md` |
| 0.5 Avvio nell'emulatore | 2026-11-27 | superato | `avvia-emulatore-2026-11-27-2056.log`: `AVVIO: SI` dopo 20 s; `sys.boot_completed=1`; impronta `Android/sdk_phone64_x86_64/emu64x:17/CP2A.260605.016/…userdebug/test-keys`; in primo piano il launcher (`com.android.launcher3`); schermata `prove/0.5-home-riferimento.png` mostrata all'utente |
| 0.6a Analisi: moduli | 2026-11-27 | superato | `analisi/a-moduli.md` con verifica sui sorgenti (14 punti, percorso:riga); verdetto in `FATTIBILITA.md`; controllo a campione della sessione principale su `ueventd.cpp:216-218`, `libmodprobe_ext.cpp:42-45` e sugli esempi in `device/` |
| 0.6c Analisi: fotocamere | 2026-11-27 | superato | `analisi/c-fotocamere.md` con verifica sui sorgenti (11 punti); verdetto in `FATTIBILITA.md`; controllo a campione su `ExternalCameraDevice.cpp:38-43`, `ExternalCameraUtils.cpp:49`, `compatibility_matrix.202604.xml:190-196`, `external/libcamera` |
| 0.6e Analisi: grafica | 2026-11-27 | superato | `analisi/e-grafica.md` con verifica sui sorgenti; verdetto in `FATTIBILITA.md`; controllo a campione su `swiftshader/src/Android.bp:272`, `angle_default.mk:21`, `vk_android.c:76`, assenza di Android.bp per ANV e RADV, `minigbm/Android.bp:102`, `init.ranchu.rc:16-29` |
| 0.6b Analisi: HAL generici | 2026-11-27 | superato | `analisi/b-hal.md` con verifica sui sorgenti (12 controlli); verdetto in `FATTIBILITA.md`; controllo a campione su `PrimaryMixer.h:27-28`, `WifiNative.java:1292-1300`, `BoardConfigCommon.mk:39` di goldfish, `BatteryService.java:528-535` |
| 0.6d Analisi: Chromium e WebView | 2026-11-27 | superato | `analisi/d-chromium.md` con verifica sui sorgenti; verdetto in `FATTIBILITA.md` (scelta del browser rinviata all'utente, fase 0.8); controllo a campione su `external/chromium-webview/145.0.7632.218/x86_64/webview.apk`, versione nei flag di rilascio, `config_webview_packages.xml:19-20` |
| 0.6f Analisi: modalità desktop | 2026-11-27 | superato | `analisi/f-desktop.md` con verifica sui sorgenti; verdetto in `FATTIBILITA.md`; controllo a campione su `DesktopDisplayModeController.kt:266-271`, flag `enable_desktop_windowing_mode` ENABLED/READ_ONLY in `build/release/aconfig/bp2a/`, `config.xml:7757-7760` |
| 0.6g Analisi: kernel 7.3 | 2026-11-27 | superato | analisi aggiunta su richiesta dell'utente; `analisi/g-kernel.md`; verdetto in `FATTIBILITA.md`; controllo a campione su `NetBpfLoad.cpp:1613-1640`, `ashmem-dev.cpp:58-63`, `kernel/configs/c/android-6.18/`, `cgroups.json` |
| 0.7 Touchscreen del Chuwi | 2026-11-27 | superato | il tocco funziona su Debian (l'utente scrive con la tastiera a schermo); dispositivo identificato: USB `1234:abcd` "NYM TCA9537-B32", driver `usbhid` + `hid-multitouch`; dati in `ANALISI-TABLET.md` |
| 0.8 Decisioni e documenti | 2026-11-27 | superato | script rivisti dalla sessione principale: APPROVATO dopo le correzioni; decisioni in `FATTIBILITA.md` (Android 17; browser Chromium compilato da noi, con codec H.264/AAC) confermate dall'utente il 2026-11-27 ("Confermo"); comandi in `CLAUDE.md`, misure in `SERVER.md` |
| Check finale cap. 0 — completezza | 2026-11-27 | superato | le 14 righe del capitolo 0 (0.1–0.8, con le sette analisi 0.6a–g) sono in questo registro, tutte `superato` |
| Check finale cap. 0 — ripetizione | 2026-11-27 | superato con riserva | server riavviato alle 22:57; rientro via ssh, montaggio di `/media`, `dopo-riavvio.sh` → `SERVER PRONTO` (`dopo-riavvio-2026-11-27-2300.log`); `avvia-emulatore.sh` senza ricompilare né riscaricare: primo tentativo bloccato (`avvia-emulatore-2026-11-27-2259.log`), secondo `AVVIO: SI` in 19 s con il launcher in primo piano (`avvia-emulatore-2026-11-27-2310.log`, `home-2026-11-27-2310.png`). Riserva: l'emulatore si blocca in modo saltuario (2 avvii su 8), descritto in `SERVER.md`. I comandi in `CLAUDE.md` sono stati corretti dopo la prova (montaggio del disco, sudo con password) |
| Check finale cap. 0 — regressione | 2026-11-27 | non applicabile | primo capitolo |
| Check finale cap. 0 — chiusura | 2026-11-28 | superato | in `FATTIBILITA.md` nessuna questione aperta che blocchi il capitolo 1; OK dell'utente ("chiudiamo il capitolo 0"), con la riserva sull'emulatore portata nel capitolo 1 come fase 1.0 |
| Binario 1-C (kernel, anticipato) | 2026-11-27 | superato | revisione APPROVATO; kernel `7.3.0-chuwi-android` compilato in 33 min 32 s con 6 lavori (`/media/CHUWI-ANDROID/log/compila-kernel-2026-11-27-1820.log`); `controlla-config.sh`: `CONFIG: OK` con 14 eccezioni motivate in `kernel/eccezioni.txt`; 3511 moduli non compressi; prova di fumo in QEMU fino al montaggio della radice (`log/kernel-qemu-fumo.log`); ricontrollato dalla sessione principale sul server |
| Binario 4-A, prima parte (Chromium, anticipato) | 2026-11-27 | superato per la parte di scaricamento e configurazione | sorgenti 159.0.8154.33 (46 GB), `gn gen` accettato, bersagli presenti, shellcheck pulito; compilazione di misura in coda (`log/chromium-compila-2026-11-27-1852.log`) |
| Binario 5-A (patch fotocamere, anticipato) | 2026-11-27 | superato | revisione APPROVATO; serie `upstream/driver-v2-invio7` del repository dell'utente (commit 03d4646), 7 patch più un adattamento locale al 7.3 (`0008`, sei righe tolte); righe aggiunte e tolte di 0003 e 0006 identiche agli originali (verificato); kernel compilato, `CONFIG: OK`, moduli `gc5035.ko` e `gc8034.ko` presenti, prova di fumo superata (`log/kernel-qemu-fumo-fotocamere.log`). L'aggancio dei sensori si prova sul tablet (gate 5.1) |
| Fase 1.0, rimedio in `script/avvia-emulatore.sh` (revisione) | 2026-11-28 | APPROVATO | due consegne dello stesso `programmatore` (vincolo ai core veloci con `EMULATORE_CPU` e `--stato`; poi diagnosi al fallimento), più due ritocchi della sessione principale (frase di aiuto; `adb start-server` prima dell'emulatore); shellcheck senza avvisi sul server; prove in `/media/CHUWI-ANDROID/log/prova-1.0/` |
| 1.0 Blocco saltuario dell'emulatore | 2026-11-28 | NON superato | causa e misure in `SERVER.md` e `analisi/1.0-blocco-emulatore.md`; 20 avvii di fila con il rimedio: 19/20 (`avvii-di-fila-2026-11-28-0922.log`, fallito il secondo, senza diagnosi); serie successiva 40/40 (`avvii-di-fila-2026-11-28-0936.log`). Resta un fallimento non spiegato su 60 |
| 1.0 Blocco saltuario dell'emulatore (ripetizione) | 2026-11-28 | superato | causa in `SERVER.md` con la prova: funzione `GLAsyncSwap` dell'emulatore (driver `goldfish_sync`); a funzione spenta 60/60 nella condizione peggiore (`log/indagine-1.0/serie-kill-noasync/`) contro 17 blocchi su 120 a funzione accesa. Dopo il rimedio (`-feature -GLAsyncSwap` in `script/avvia-emulatore.sh`, ritocco della sessione principale), con adb riavviato a ogni avvio e server sotto carico: 40/40 a core liberi (`avvii-di-fila-2026-11-28-1121.log`) e 20 avvii di fila tutti riusciti con lo script predefinito (`avvii-di-fila-2026-11-28-1147.log`). Tentativi precedenti con il solo vincolo ai core e adb acceso prima: 19/20, 40/40, 98/100 (non sufficienti, vedi riga sopra) |
| Binario 1-B (banco di prova QEMU) | 2026-11-28 | superato | quattro consegne dello stesso `programmatore`, tutte APPROVATO (script; tipo di disco `QEMU_DISCO_TIPO`; disco GPT unico super+metadata+userdata; metadata ext4, guest tenuto sveglio `QEMU_SVEGLIO`); solo `script/prove/avvio-qemu.sh`; shellcheck pulito; la prova sa dire "no" (immagine che non parte, firmware assente, parametri errati; con `QEMU_SVEGLIO=0` la nostra immagine dà NO per sospensione) e "sì" (nostra immagine, 22 s); prove in `/media/CHUWI-ANDROID/lavoro/1-B/` |
| Binario 1-E (avvio UEFI) | 2026-11-28 | superato | APPROVATO; `avvio/crea-immagine.sh` e `avvio/prova-isolata.sh`; systemd-boot 257.13 (Debian `systemd-boot-efi`); `prova-isolata.sh` → `PROVA: SI` (OVMF → systemd-boot → kernel 7.3 da disco NVMe, GPT valida per `sfdisk --verify` e `sgdisk -v`); prove negative; registri `log/prova-isolata-*`, `log/crea-immagine-*`. Da fare al gate 1.4: partizione `metadata` formattata nell'immagine |
| Binario 1-G (elenco dei pacchetti) | 2026-11-28 | superato | APPROVATO; `device/pacchetti/` e `script/prove/controllo-pacchetti.sh`; sul riferimento `PACCHETTI: NO (113 estranei)` (`log/controllo-pacchetti-2026-11-28-112418.log`); `--autoprova` 8/8. L'elenco è una PROPOSTA: l'approvazione dell'utente è il gate 1.6 |
| Binario 1-F (grafica) | 2026-11-28 | superato | due consegne (prima DA CORREGGERE: frammento incompleto rispetto alla grafica software, policy mai compilata, nessun ripiego se il driver non serve la scheda; seconda APPROVATO, letta riga per riga); Mesa 26.1 ANV/RADV/NVK compilati per Android in 2m53s (`grafica/compila-mesa.sh`), dipendenze verificate; ANGLE, drm_hwcomposer, minigbm (due patch) e `chuwi-gpu-scelta` compilati in AOSP; policy compilata con i controlli neverallow (`log/1F-sepolicy2.log`); `prove/prova-scelta.sh` 45 casi → `PROVA SCELTA: SI`. Non provato: driver veri dentro Android (gate 1.5) |
| Binario 1-A (device tree) | 2026-11-28 | superato | APPROVATO dopo le correzioni (funzioni dichiarate in più; commento; variabile `CHUWI_COMPONENTI_ESCLUSI`; `dtb.img`; più la messa a punto del primo avvio: montaggio di `/data` e `/metadata`, caricamento dei moduli del kernel provvisorio, etichette SELinux della grafica software, policy audio, proprietà di SurfaceFlinger, flag della barra delle bolle); `m nothing` e prova a secco di ninja (`log/1-A-asecco-1.out`); solo file propri, più voci motivate in `device/pacchetti/` |
| 1.1 Device tree e banco di prova | 2026-11-28 | superato | compilazione del bersaglio `chuwiandroid_x86_64-aosp_current-userdebug`: `FINITO OK` (`log/compila-2026-11-28-1527.log`; le prime tre erano fallite per `dtb.img`, HAL audio Bluetooth doppio, e risolte); prova d'avvio `QEMU_VGA=virtio script/prove/avvio-qemu.sh` → `AVVIO: SI` in 38 s (`log/gate-1.1.out`, `log/avvio-qemu-2026-11-28-152935.*`), launcher in primo piano; dopo 5 minuti stesso pid per system_server e launcher, 0 crash, 0 ANR, 0 interventi del watchdog; impronta `ChuwiAndroid/chuwiandroid_x86_64/…:17/CP2A.260605.016/…userdebug/test-keys`, `ro.hardware.vulkan=pastel`; schermata `prove/1.1-home-chuwiandroid.png`. Revisione dei valori: nel device tree nessuna risoluzione, densità, nome di scheda o identificativo di periferica; gli unici elenchi fissi sono i moduli virtio del kernel provvisorio di AOSP (`device/kernel-aosp-*`), dichiarati provvisori e destinati a sparire con le fasi 1.2-1.3. Nota: con il kernel provvisorio il banco va usato con `QEMU_VGA=virtio` (manca il driver della scheda video predefinita di QEMU) |
| Binario 1-D (kernel nostro, moduli, firmware) | 2026-11-28 | superato | quattro consegne dello stesso `programmatore`, riviste e APPROVATO: frammenti `device/moduli/`, `kernel/prepara-per-aosp.sh`, config (simpledrm, VMD, hwrng virtio/CCP fissi, BTF, mousedev spento), tre patch di compatibilità con Android approvate dall'utente (`kernel/patch/drm`, `cgroup`, `psi`), firmware linux-firmware 20261124 come `PRODUCT_COPY_FILES`, `init.moduli.rc`; `prova-kernel-qemu.sh` → `KERNEL: SI` (radice montata senza moduli su virtio, nvme, sata, usb, mmc); registri in `/media/CHUWI-ANDROID/lavoro/1-D/` |
| 1.2 Kernel | 2026-11-28 | superato | immagine compilata da `main` (`log/compila-2026-11-28-1802.log`, erofs): `controlla-config.sh` → `CONFIG: OK`; `avvio-qemu.sh` → `AVVIO: SI` in 12 s con `7.3.0-chuwi-android #9` (`log/gate-1.2b.out`); 5 minuti con gli stessi pid di system_server e launcher, 0 crash, 0 ANR, 0 watchdog. Errori per funzioni assenti: confronto dei registri con lo stesso sistema sul kernel 6.12 di AOSP (`lavoro/1-D/base-6.12/`, `lavoro/1-D/g12-finale/`); quelli propri del 7.3 corretti e verificati a zero nel registro del gate (`log/gate-1.2b-logcat.txt`: AddTidToCgroup negati 0, programmi BPF non caricati 0, trigger PSI falliti 0); restano solo i messaggi per funzioni dei soli kernel Android già accettate con l'analisi 0.6g (xt_quota2, incfs, fuse-bpf, tracepoint di lmkd, avviso NetBpfLoad sui kernel non LTS, permessi SELinux non definiti nella policy) e tre presenti anche col 6.12 (uprobestats, enter_default_mount_ns, project id). Non spiegato: `cgroup.kill` negato 4 volte nel confronto. Schermata `log/gate-1.2-home.png` |
| 1.3 Moduli e firmware | 2026-11-28 | superato | `script/prove/moduli-automatici.sh` sull'immagine di `main` → `MODULI: SI` (`log/gate-1.3.out`): caso A e1000e + snd_hda_intel, caso B snd_intel8x0 + pcnet32 + e100, ogni modulo caricato solo con la sua periferica; nessun elenco di caricamento nell'immagine, nessun modulo caricato dal primo stadio; firmware `e100/d101s_ucode.bin` caricato da `/vendor/firmware` |
| 1.4 Avvio UEFI | 2026-11-28 | superato | `avvio/immagine-da-prodotti.sh` → `IMMAGINE: OK` (`log/gate-1.4-immagine.out`, 4186 MiB, systemd-boot 257.13); `avvio-qemu.sh --disco … --uefi` senza kernel passato a mano → `AVVIO: SI` con disco NVMe in 13 s (`log/gate-1.4-nvme.out`) e con disco USB in 24 s (`log/gate-1.4-usb.out`), launcher in primo piano, kernel 7.3, partizioni trovate per nome (`esp metadata super userdata`) tramite `androidboot.boot_part_uuid`; schermata `prove/1.4-home-uefi-usb.png` |
| 1.5 Grafica, parte in QEMU senza scheda (revisione del binario 1-F, non è il gate) | 2026-11-28 | APPROVATO, unito a `main` | immagine compilata con la grafica nostra attiva (senza `CHUWI_COMPONENTI_ESCLUSI`); tre patch tenute applicate da `patch-aosp/applica-patch.sh` (minigbm ×2, drm_hwcomposer); `grafica/prove/prova-grafica-qemu.sh`: virtio-gpu, scheda standard (bochs), driver Intel forzato senza scheda, UEFI con schermo di base (simpledrm) → home con ripiego software, 5 minuti stabili, nessun crash; schermo nero nella finestra della VM risolto (due cause: formato dei colori del piano e master DRM preso dal gralloc). Non superati e portati avanti: nessun dispositivo DRM (serve vkms nel kernel), vmwgfx, schermo che non si riaccende dopo la sospensione S3 su virtio, minigbm non usa ancora la scheda scelta dal servizio. Resta la prova con la RX 6800 |
| 1.5 Grafica, prova con la RX 6800 (parte automatica del gate; manca il giudizio dell'utente) | 2026-11-28 | parte automatica superata al secondo tentativo | primo tentativo NON superato (`log/scheda-vera-prova-1.log`): scelta giusta (`radeon`) ma app in crash continuo (SIGSEGV in `radv_BindImageMemory2`: ANGLE chiede l'allocazione differita della swapchain, che in Mesa 26.1 solo il driver Intel gestisce); rimedio: `debug.angle.feature_overrides_disabled=supportsSwapchainMaintenance1` impostata da `grafica/scelta/chuwi-gpu-scelta.rc`; ripetizione eseguita dalla sessione principale (`log/gate-1.5-radeon.log`): VM con la scheda in passthrough (`script/prove/scheda-vera-prepara.sh`, `scheda-vera-avvia.sh`, uscita HDMI forzata 1920x1080 perché non c'è monitor), `vendor.chuwi.gpu.vulkan=radeon`, SurfaceFlinger su ANGLE sopra RADV NAVI21, 0 crash, schermata `prove/1.5-rx6800.png`, 120 fotogrammi in Impostazioni: 0,0% oltre 16,7 ms, mediana 4,5 ms (con il software forzato: 14,2% oltre, mediana 10,3 ms, `log/scheda-vera-prova-5.log`) → `SCHEDA VERA: SI`. Avvertenza: tutte le prove del capitolo 1 fin qui girano con SELinux in modalità permissiva (`androidboot.selinux=permissive` in `device/cmdline.txt`), vedi questioni aperte |
| 1.5 Grafica, giudizio dell'utente da remoto | 2026-11-29 | parte dell'utente: favorevole ("Bene", con due rilievi non di grafica); casella *validato* non ancora spuntata: prima le prove in enforcing | visualizzatore `scrcpy` 5.0.1 sul tablet attraverso il tunnel ssh (YASDE non si abbina a una VM): 60 fotogrammi al secondo durante lo scorrimento a 1280 (`script/prove/prova-scrcpy.sh` sul server: 60 fps anche a 1920x1080). Per arrivarci: tre difetti dei codec (mancavano `media_codecs.xml`, `media.c2.hal.selection=aidl`, `debug.stagefright.c2inputsurface=-1`; prova `script/prove/prova-codec.sh`) e la lettura lentissima dei buffer di amdgpu da parte della CPU (patch 0005 di minigbm: da 0,2 a 55 fps in registrazione). Una misura sbagliata della sessione principale ("nessun fotogramma", registro di scrcpy non scritto) corretta dopo la verifica dell'agente. Rilievi dell'utente: Esc non torna indietro (mappa dei tasti di AOSP 17: nessuna azione), lo sfondo non si cambia (nessuna app di scelta dello sfondo nell'immagine, voce di Impostazioni che non apre nulla). Schermate dell'utente del 2026-11-29 07:10 |
| **1.5 Grafica, gate** | 2026-11-29 | **superato** | Giro in enforcing dell'agente 1-F, rivisto e unito a `main`; ripetizione della sessione principale con `applica-patch.sh --verifica` (4 patch applicate) e SELinux enforcing verificato (`getenforce`, `androidboot.selinux=enforcing` nei registri). (1) Scheda vera: `log/gate-1.5-enforcing.log` → `vendor.chuwi.gpu.vulkan=radeon`, ANGLE su RADV NAVI21, etichette sysfs 23/23, 0 crash, 0 rifiuti SELinux sulla grafica, 120 fotogrammi: 0,0% oltre 16,7 ms, mediana 5,2 ms, `CODEC: SI` → `SCHEDA VERA: SI`. (2) Giudizio dell'utente: favorevole (riga sopra). (3) Senza scheda: `log/gate-1.5-enforcing-virtio.log` → ripiego `pastel`, home, 5 minuti senza crash/ANR → `PROVA GRAFICA virtio: SI`; dall'agente, sempre in enforcing: bochs, driver forzato senza scheda, simpledrm (UEFI), nessun dispositivo DRM (vkms caricato da solo, kernel ricompilato con `CONFIG_DRM_VKMS=m`), `moduli-automatici.sh` → SI (`log/enf-*`). (4) Niente di scritto per un modello: `prova-scelta.sh` 54 casi; due schede insieme (bochs+virtio; RX 6800+virtio-gpu): allocatore e SurfaceFlinger sulla scheda scelta (`log/due-schede-{1,2}.log`). Corretti nel giro: ciclo infinito di modprobe nel ripasso di vkms; conflitto fra le patch 0002 e 0005 (fuse); falso NO di `moduli-automatici.sh` in enforcing. Non superati, portati avanti come questione (r): vmwgfx, ANR di SystemUI col software forzato a 1920x1080 in enforcing, schermo dopo S3 su virtio-gpu. Esc: questione (n), non è grafica. RX 6800 rilasciata |
| Enforcing predefinito: ripetizione delle prove d'avvio 1.1-1.4; Esc; preparazione 1.6 | 2026-11-29 | superato (la 1.6 resta aperta: manca l'approvazione dell'utente) | Consegna dell'agente rivista e unita a `main`. Dall'agente, senza `QEMU_SELINUX`, `getenforce` = Enforcing in ogni registro (`log/ripetizione-gate-2026-11-29-084003/`): `avvio-qemu.sh` sui prodotti SI, `moduli-automatici.sh` SI, UEFI da disco nvme e da usb SI. Ripetizione della sessione principale sull'immagine finale (`log/gate-1.6-ripetizione.log`): 5 patch applicate, `PACCHETTI: SI` (0 estranei, 0 mancanti), `AVVIO: SI`, `ESC: SI` (Esc = indietro in Impostazioni; Alt+Esc = home; un'app che usa Esc lo riceve e non diventa indietro; Esc chiude notifiche e impostazioni rapide), misure: file installati 5269 MiB (di cui firmware Linux 3115), partizioni compresse 2873 MiB, memoria a riposo 1037 MiB su 4096, avvio 5,4 s. Barra di navigazione presente (`prove/1.6-home-enforcing.png`). Prova senza telefonia (`CHUWI_SECONDA_ONDATA=true`): avvio e moduli SI, −5 MiB compressi, circa −20 MiB di memoria (dentro il rumore). Non provato: menu di spegnimento con Esc. ANR di SystemUI col software forzato: non riprodotto senza la scheda vera |
| **1.6 Scrematura, gate** | 2026-11-29 | **superato** | Elenco dei pacchetti approvato dall'utente il 2026-11-29 (decisioni sui dubbi 2, 4, 5, 7, 9, 11 al mattino; telefonia: resta; approvazione complessiva: "approvo"), `STATO: APPROVATO` in `device/pacchetti/elenco-approvato.txt`; `controllo-pacchetti.sh --richiedi-approvato` sull'immagine in enforcing → `PACCHETTI: SI` (`log/controllo-pacchetti-2026-11-29-101740.log`): 0 estranei, 0 mancanti, nessun componente Google o proprietario oltre le eccezioni approvate (WebView precompilato provvisorio, firmware Linux, driver Mesa compilati da noi, runtime della toolchain). Il controllo non copre moduli del kernel, kernel, ramdisk e contenuto dei firmware (scritto nel registro del controllo). Tre misure in `SERVER.md` (2873 MiB compressi, 1037 MiB a riposo, 5,4 s) |
| **Check finale del capitolo 1** (completezza, ripetizione, regressione) | 2026-11-29 | superato; *chiusura*: comandi aggiornati in `CLAUDE.md`, lavoro rivisto e unito dalla sessione principale, OK dell'utente il 2026-11-29 ("chiudi") | *Completezza*: i sette gate 1.0-1.6 sono nel registro. *Ripetizione*: tutto ricompilato da zero in una cartella di uscita separata (`OUT_DIR=out-zero`): patch tolte e riapplicate, kernel da pulito 21 min 32 s, Mesa 2 min, Android 3 h 03 min 19 s (picco RAM 31,7 GB + swap 20,5 GB, 105 GB); `script/prove/check-capitolo-1.sh` sull'immagine da zero, SELinux enforcing, → `CHECK CAPITOLO 1: SI`, 18 prove su 18 (`log/check-capitolo-1-2026-11-29-1518.log`); prova con la RX 6800 sull'immagine da zero eseguita dalla sessione principale → `SCHEDA VERA: SI` (`log/check-finale-1.5-radeon.log`: radeon, 0 crash, 0,0% oltre 16,7 ms, mediana 5,4 ms), scheda rilasciata. Primo giro del check 16/17: il caso "nessun video" aspettava ancora il messaggio di prima di vkms; attesa corretta e resa più severa (vkms caricato, `senza_drm=1`, card0). Immagine da zero e incrementale: stessi 2476 file, stesse misure. *Regressione*: riferimento del capitolo 0 (compilato il 2026-11-27, prima delle patch; non ricompilato) → `AVVIO: SI` in 20 s e 10 avvii su 10 (`log/regressione-avvio.out`, `log/regressione-10avvii.out`). Difetti di metodo trovati dalla compilazione da zero e corretti: copia di `kernel/` sul server rimasta indietro (primo kernel senza vkms; ora `script/invia-progetto.sh` dal tablet, `sincronizza.sh --verifica`, e il check dà NO se le copie differiscono); `prepara-per-aosp.sh` dipendeva da una build precedente per l'elenco dei firmware. Riserve: il riferimento ricompilato oggi includerebbe la patch di Esc e il flag di rilascio (non provato); strumenti scaricati e archivio dei firmware presi dalla cache; prova virtio una volta NO sotto carico (schermata nera), non riprodotta |
| Binario 2-B (menu di avvio) | 2026-12-02 | superato | revisione APPROVATO (diff letta: `--menu` opzionale, comportamento invariato senza); `avvio/menu/prova-menu.sh` → `MENU: SI`, 5 avvii in QEMU/OVMF, ogni voce porta il suo parametro in `/proc/cmdline` (`/media/CHUWI-ANDROID/log/prova-menu-2026-12-02-222509.log`, schermata `lavoro/2-B/menu.png`); `avvio/prova-isolata.sh` → `PROVA: SI`; unito a main (6dadea5) |
| Binario 2-F (prova del disco intatto) | 2026-12-02 | superato | revisione APPROVATO; `script/prove/disco-intatto.sh` con l'immagine del capitolo 1 avviata da chiavetta USB virtuale e disco interno NVMe virtuale: `DISCO INTATTO: SI` a 8 GB (`log/disco-intatto-2026-12-02-222554.log`) e a 4 GB (`…-223410.log`); autoverifiche monta/byte/file → NO come atteso (`…-223053`, `…-223212`, `…-223307`); da rifare con la live del 2-A al gate 2.1; controllo dentro Android completo solo con root (build userdebug) |
| Binario 2-D (scrittura della chiavetta) | 2026-12-02 | superato | revisione APPROVATO (controlli del disco letti riga per riga: solo disco intero rimovibile o USB, mai nvme/mmcblk, mai il disco di `/` né con montaggi fuori da /media, /run/media, /mnt o con swap; conferma col nome del dispositivo); `script/prove/prova-scrivi-chiavetta.sh` → SI, 46 controlli OK, rilanciata dalla sessione principale (`log/prova-scrivi-chiavetta-verifica.out`, registro `log/prova-scrivi-chiavetta-20261202-225203.log`); non provati su chiavetta vera: scrittura reale, sudo, `--elenca` (si vedranno alla 2.3) |
| Binario 2-A (sistema in RAM) | 2026-12-02 | superato | proposta approvata dalla sessione principale, poi codice letto riga per riga (stadio zero in C come primo /init, innocuo senza `chuwi.live=`; `device/live/`: live.rc, sepolicy); `live/prove/prova-live.sh` → `LIVE: SI` (`log/prova-live-2026-12-02-233016.log`): 8 GB modalità RAM, chiavetta staccata con 81 pacchetti prima e dopo; 4 GB modalità chiavetta; `/data` su zram1, nessun disco montato, disco interno intatto; SELinux enforcing; unito a main (00c5c1d). Cambiamenti rispetto alla proposta: loop device invece del montaggio da file, dm lineari per vold, system montato dal primo stadio di Android |
| 2.1 Immagine live | 2026-12-02 | superato | immagine live nuova (`lavoro/gate-2.1/live.img`, `log/gate-2.1-crea.out`) eseguita dal `meccanico`, controllo a campione della sessione principale: `prova-live.sh` → `LIVE: SI` (`log/prova-live-2026-12-02-233411.log`): 8 GB modalità ram (soglia 4924 MiB, MemTotal 7931), chiavetta staccata con `device_del`, 81/81 pacchetti dopo il distacco; 4 GB modalità chiavetta (MemTotal 3904); `disco-intatto.sh --live` → `DISCO INTATTO: SI` a 8 GB (`log/disco-intatto-2026-12-02-233546.log`) e a 4 GB (`…-233753.log`) |
| Binario 2-E (schermo e tocco) | 2026-12-03 | superato | revisione APPROVATO (servizio C, .rc, sepolicy letti); compilato nei prodotti (build `log/compila-2026-12-02-2353.log`, senza la diagnosi); `hal/schermo/prova-schermo.sh` in modo vero (SELinux come nei prodotti) → `SCHERMO: SI` su 4 scenari: 10" 1200x1920 → 240 dpi e home in orizzontale dritta, 24" 1920x1080 → 160, rotazione forzata 270, EDID senza misure → ripiego 240; tocco ai 4 angoli, centro e due dita con errore < 0,1% (`log/2-E-prova-vera.out`, schermate in `lavoro/2-E/risultati/`); nessun rifiuto SELinux del servizio. Limite dichiarato: rotazione del tocco solo con l'IDC specifico del Chuwi (`Vendor_1234_Product_abcd.idc`), soluzione generica da decidere con l'utente |
| Binario 2-C (diagnosi) | 2026-12-03 | superato alla terza consegna | 1ª revisione DA CORREGGERE (riserva cercata su qualunque disco → solo sul disco di avvio); 2ª DA CORREGGERE (15 violazioni neverallow scoperte dalla compilazione vera → servizio nel dominio `su`, solo build debuggable); APPROVATO. Prove: `prova-diagnosi.sh` A/B/C → `DIAGNOSI: SI` (`log/2C-prova-FIN6.out`, con disco esca intatto); sull'immagine del tablet (`lavoro/tablet-1/live.img`, copia) in QEMU UEFI con usb-net → `LIVE DIAGNOSI: SI` (`log/2C-prova-live2.out`): home raggiunta, kmsg con le righe dello stadio zero, logcat e istantanee arrivati al ricevitore, stessi registri sulla partizione chuwi-log della chiavetta. Gate 2.2 da validare sul tablet vero (il gate chiede un PC reale o il tablet) |
| Gate di binario 2-G (banco Intel) | 2026-12-03 | SI | UHD 770 del server passata a una VM (vfio a caldo); dopo il kernel senza PXP (`kernel/android.config` sez. 19) il banco riproduce il difetto del tablet: `log/prova-banco-intel-2026-12-03-085322/logcat.txt:17262` (vkCreateImage 3294895293), crash RenderThread, `vendor.chuwi.gpu.vulkan=intel`; immagine `lavoro/tablet-2/live.img` sha256 `0d07fc1f…c4a6` |
| Gate di binario 2-I (diagnosi) | 2026-12-03 | SI | il telefono non era collegato (nessun dispositivo USB di rete nei registri); aggiunti wake lock e righe per ogni passo; `prova-diagnosi.sh` A, B, C, D (USB tardiva) SI: `log/2-I-prova-finale3.out` |
| Gate di binario 2-H (gralloc0 di minigbm, strada B) | 2026-12-03 | SI | banco Intel `BANCO INTEL: SI` (`log/prova-banco-intel-2026-12-03-090818/`, Mesa "Using gralloc0 CrOS API", home in `prove/2-H-home-banco-intel.png`); `CHECK CAPITOLO 1: SI` (`log/check-capitolo-1-2026-12-03-0909.log`); RX 6800 `SCHEDA VERA: SI`, 0% fotogrammi oltre 16,7 ms (`log/prova-scheda-vera-2026-12-03-094851`); restano rifiuti SELinux non fatali da chiudere prima del tablet |
| Immagine tablet-5 (prima della seconda sessione) | 2026-12-03 | SI | con le regole SELinux per `chuwi_gpu_scelta` (45ee54c); `BANCO INTEL: SI` (`log/banco-intel-tablet5.out`), `LIVE DIAGNOSI: SI` (`log/live-diag-tablet5.out`); `check-capitolo-1-2026-12-03-1035.log` 16/17 SI, NO saltuario su 1.5-simpledrm (screenrecord, file vuoto), ripetuta due volte da sola: SI e SI (`log/simpledrm-ripetizione-1.log`, `-2.log`, 149 e 147 fotogrammi); sha256 `8345a077…27fd` |
| **2.2 Canale di diagnosi, gate** | 2026-12-03 | **superato** | registri completi di avvii sul tablet letti dalla partizione `chuwi-log` della chiavetta anche senza home (prima sessione, schermo nero: causa CCS trovata nei registri); copie in `log/tablet/` sul server (`2026-12-03-chiavetta`, `sessione-2…5-chiavetta`). Il tethering USB non è stato usato (telefono non collegato): resta la riserva, che è bastata. Spunta messa il 2026-12-04, in ritardo |
| **2.3 Primo avvio sul Chuwi, gate** | 2026-12-03 | **superato** | home raggiunta (seconda sessione con la voce "dalla chiavetta", quarta con l'avvio normale); registri archiviati in `log/tablet/`; correzioni tutte generiche e rivedute dalla sessione principale (minigbm, retroilluminazione via ueventd, softdep, quirk del pannello nel kernel dichiarata). Spunta in ritardo |
| **2.4 Grafica sul Chuwi, gate** | 2026-12-03 | **superato** | quarta sessione: `vendor.chuwi.gpu.card=/dev/dri/card1`, nessuna `ATTENZIONE: GRAFICA SOFTWARE`, nessun `BAD_PARAMETER` (`log/tablet/sessione-4-chiavetta/`); l'utente conferma la fluidità (quarta sessione) e il video 1440p fluido in Chromium (settima). Spunta in ritardo |
| Gate di binario 3-A, 3-B, 3-D, 2-J (Wi-Fi, Bluetooth, sensori, schermo e tocco) | 2026-12-03 | SI | rivisti dalla sessione principale e uniti a `main`; build `log/compila-2026-12-03-1638.log`; `WIFI`, `BLUETOOTH`, `SENSORI`, `SCHERMO`, `LIVE SCHERMO`, `CHECK CAPITOLO 1` a SI (`log/check-capitolo-1-2026-12-03-1751.log`); poi softdep Wi-Fi (`SOFTDEP: SI`), profili Bluetooth (controllo 8), conversione dei sensori (`log/prova-sensori-2026-12-04-133450.log*`) |
| Gate di binario 3-C parziale (3.3-a altoparlanti), 3-E, 3-G, 4-A, 4-B, 4-D | 2026-12-04 | SI | rivisti dalla sessione principale e uniti a `main`; `AUDIO`, `ALIMENTAZIONE`, `USB` (`log/prova-usb-2026-12-04-150021`), `BROWSER`, `PRIMO AVVIO` a SI; chiavetta `tablet-10` (`log/prepara-tablet-2026-12-04-1518.log`) |
| Gate di binario T (tastiera a schermo) | 2026-12-04 | SI | revisione della sessione principale: DA CORREGGERE (chassis 31 tolto: convertibili con tastiera i8042 vera; scrittura su tutto sysfs ristretta all'etichetta `sysfs_chuwi_serio_i8042`), poi APPROVATO (4af1833); percorso `/sys/devices/platform/i8042/serio0` verificato sul tablet; build `log/compila-2026-12-04-1913.log` OK; `prova-tastiera-schermo.sh` → `TASTIERA SCHERMO: SI` con chassis 30 (tastiera a schermo visibile), 10 e 31 (i8042 resta fisica), nessun avc (`log/prova-tastiera-schermo-2026-12-04-191647.log`) |
| Gate di binario M (microfono incorporato) | 2026-12-04 | SI | revisione della sessione principale: APPROVATO (policy d'ingresso solo stereo 44100/48000, copia di cuttlefish con una sola differenza; servizio dei volumi accende Capture Switch, Capture Volume 75%, Mic Boost 66%, selettore d'ingresso se c'è; nessuna regola SELinux nuova); build `log/compila-2026-12-04-1913.log`; `prova-microfono.sh` → `MICROFONO: SI` (tono 882 Hz iniettato, misurati 890 Hz, 50/50 finestre con segnale, `log/M-prova2.log`), `AUDIO: SI` (`log/M-audio.log`). Non fatto, dichiarato: dispositivi cuffie nella policy (il microfono del jack lo commuta il kernel, auto-mic HDA), resto della 3.3 |
| Prove sul tablet dei capitoli 3 e 4, parziali (non chiudono le fasi) | 2026-12-04 | in corso | sesta-ottava sessione, esito riferito dall'utente: Bluetooth tastiera e mouse, rotazione nei versi giusti, altoparlanti e volume, luminosità, percentuale della batteria, Chromium con video e audio, VLC a posto, spegnimento automatico dello schermo e schermata di blocco funzionanti (chiude la questione aperta (a), launcher a schermo spento e risveglio; la sospensione vera della 3.6 resta da provare); Wi-Fi instabile poi molto migliorato (misura A/B/C, punto di ripresa); difetti aperti: tastiera a schermo, microfono, fotocamere. Mancanti per i gate: elencati nel tabellone accanto a ogni fase |
| Gate di binario 3-F, 4-E, 5-D, 6-B, piccoli (lavoro della notte) | 2026-12-06 | SI | revisione della sessione principale: APPROVATO per tutti; `CICLI SOSPENSIONE: SI` 20/20 (`log/cicli-sospensione-2026-12-06-003907.log`), `FINESTRE: SI` e `TASTIERA SCHERMO: SI` (`log/prova-finestre-2026-12-05-233643.log`), `WEBCAM: SI` con webcam finta (`log/prova-webcam-2026-12-06-010320.log`), 6-B: file `versioni` e `ricostruisci.sh` (a secco NO, 11 passi a memoria trovati, è l'esito atteso del binario); unioni `82b43e6`, `0be4e99`, `fcf9daa`, `36a2a69`, `f154d52` |
| Gate di binario 4-C (app di base) | 2026-12-06 | NO | revisione APPROVATO e unione `12edfbb`, ma `giro-app.sh` dice NO: (1) 3 pacchetti nostri fuori elenco, risolto il 2026-12-06 con l'approvazione dell'utente (`cb133c8`, `PACCHETTI: SI`); (2) "System updates" non apre nulla, serve la patch proposta in `device/app-base/DA-INTEGRARE.md` §6 (decisione dell'utente) |
| Prova sul tablet di `tablet-22` (build integrata della notte) | 2026-12-06 | parziale | chiavetta scritta dal server (`CHIAVETTA: SI`), `PREPARA TABLET` con LIVE, LIVE SCHERMO, SOFTDEP, BLUETOOTH a SI; sul Chuwi via adb: avvio completo, SELinux enforcing, Wi-Fi, Bluetooth, schermo, tocco, audio, scatola nera; 60 rifiuti SELinux minori (40 `system_suspend` su `sysfs_batteryinfo`, 8 `chuwi_sospensione` su `sysfs_chuwi_serio_i8042`); fuso orario non impostato (GMT). Utente: microfono a posto (il "tic" era di Online Voice Recorder: `log/pagina-microfono-tablet-2026-12-06-071158/` 0 cali, 0 salti), video YouTube 1440p e audio perfetti |
| 4.6 Altre app ad hoc | 2026-12-06 | superato | decisione scritta dell'utente: nessuna app ad hoc; niente app di avvisi via VPS ("Se un sito manda una notifica l'utente la vedrà quando apre il browser"); il limite "notifiche push dei siti" resta in `FATTIBILITA.md` |
| Prova sul tablet di `tablet-23` | 2026-12-06 | parziale | via adb: 0 rifiuti SELinux (kernel e logcat), fuso Europe/Rome, nessun crash; l'utente conferma "System updates" sparita e ora giusta. Fase 5.1: `gc5035` e `gc8034` legati ai sensori `GCTI5035:00`/`GCTI8034:00`, subdev `gc5035 3-003f` e `gc8034 2-0037`, `ipu_bridge` e `intel_ipu6_isys` caricati; manca il driver `dw9714` del motore di messa a fuoco (`GCTI8034:00-VCM`, `CONFIG_VIDEO_DW9714` non impostato): da accendere alla prossima compilazione del kernel. Per il gate 5.1 manca un fotogramma letto da un sensore (con libcamera, 5-B). Scatola nera di `tablet-23` (`log/scatola-nera-tablet23/`): 84 rifiuti SELinux comparsi durante l'uso (0 subito dopo l'avvio), raccolti in `log/avc-tablet23-uso.txt`: `system_app` verso binder di `hal_audio_default`/`hal_bluetooth_default` e i servizi `suspend_control*`/`tracing.proxy`, `kernel` perf_event cpu (cpuhp, alla sospensione), `system_server` su file sysfs generici (inode diversi da `country`), `platform_app` su `bluetooth_finder_prop`: da trattare nella 6.1. L'utente: monitor esterno collegato al tablet, funziona; da verificare alla prossima sessione se è esteso o duplicato (`dumpsys display`, Impostazioni > Dispositivi connessi) |
| Prova sul tablet di `tablet-24` (libcamera) | 2026-12-06 | parziale | `cam --list`: "Internal front camera" (`\_SB_.PC00.LNK1`, gc5035) e "Internal back camera" (`LNK0`, gc8034); `dw9714` caricato. Scatti in `log/fotocamere-tablet24/`: posteriore 3272x2448 a 24 fps, scena riconoscibile ma forse capovolta (scritta sottosopra: orientamento da confermare con l'utente); frontale 1280x960 a 24 fps riconoscibile e dritta; frontale a piena risoluzione 2600x1964: fotogrammi vuoti con `csi2 error: Transfer FIFO overflow` (modo o frequenza di collegamento). Immagini molto scure e verdastre: libcamera non ha helper né proprietà dei sensori gc5035/gc8034 ("Failed to create camera sensor helper", "No static properties"), quindi niente AGC; mancano anche i file di taratura softISP. Ordine delle camere in `cam` non stabile. Fase 5.1: sensori agganciati e leggibili (gate di fase da chiudere con l'utente); 5.2: immagine riconoscibile, colori ed esposizione da sistemare |
| Prove sul tablet di `tablet-26` | 2026-12-06 | parziale | Frontale 2600x1964: 10/10 fotogrammi buoni, nessun FIFO overflow (patch 0009). Sospensione: firmware riautenticato (0010), frontale OK, posteriore morta (gc8034 I2C -121) → patch 0011. Chromium: crash (solo BLOB) → 0007/0008, poi strisce → 0009 (provate con bind mount della HAL) |
| Prove sul tablet di `tablet-29` | 2026-12-06 | SI | `prova-fotocamere-sospensione.sh` 1 ciclo e 5 cicli: FOTOCAMERE SOSPENSIONE: SI. Chromium (webcamtests.com): frontale e posteriore visibili, confermato dall'utente |
| Prove sul tablet di `tablet-30` | 2026-12-06 | SI | main ac93c78 (crash del provider corretti, libcamera 0010-0011). Sospensione 1 ciclo: SI. Chromium (webcamtests.com): frontale e posteriore OK, foto scattate ("Take Photo"), confermato dall utente; provider sempre lo stesso processo, 0 tombstone, nessun crash. Agente (tablet-29 + HAL di prova): JPEG fino a 3272x2448, 20 aperture alternate senza crash |
| Gate 5.1 Driver nel kernel | 2026-12-06 | SI | Sensori gc5035 (frontale, LNK1), gc8034 (posteriore, LNK0) e VCM dw9714 agganciati, catena IPU6 ISYS completa (`cam --list` le vede entrambe); prove QEMU 1.2/1.3 dentro `prepara-tablet` SI su tutte le immagini fino a `tablet-30` |
| Gate 5.2 Acquisizione con libcamera | 2026-12-06 | SI | `cam` da terminale: fotogrammi da entrambe le fotocamere, dritti (la scritta "capovolta" era la scatola), esposizione e colori plausibili dopo helper/proprietà dei sensori (patch libcamera 0005-0006) e QoS 100 µs (kernel 0009); pagina "Fotocamere Chuwi, prima e dopo" vista dall'utente; frontale anche a 2600x1964 10/10 |
| 2.5 Tocco e schermo | 2026-12-07 | superato | esito riferito dall'utente su `tablet-31` ("funziona tutto"); prova formale ritenuta superflua dall'utente sul tablet di sviluppo; densità in QEMU già provata (capitolo 2) |
| 2.6 Disco intatto sul tablet | 2026-12-07 | superato | `script/prove/disco-intatto.sh --tablet 192.168.0.22:5555` → `CONTROLLO TABLET: SI` (nessun montaggio del disco interno durante la live); dopo lo spegnimento Debian si è avviato senza problemi (riferito dall'utente) |
| 4.3 App di base (giro app) | 2026-12-07 | testato | `giro-app.sh` su `tablet-31/live.img`: 0 problemi; `GIRO APP: NO` solo per il controllo pacchetti non eseguibile su un'immagine disco |
| 6.4 Genericità (Hi10 Max, `amici-2`) | 2026-12-07 | in corso | rapporto Diagnostica `lavoro/rapporti-amici/hi10max-20261207-0759/` e riferimento dell'utente: tutto funziona salvo la rotazione automatica |
| 6.5 Collaudo e 6.7 Aggiornamento | 2026-12-07 | testati | `PROVA COLLAUDO FINTO: SI`, `COPERTURA: SI` (31 gate, 44 prove); `aggiorna.sh --a-secco`: 2 aggiornamenti (kernel 7.3.8, Chromium .58) |
| Binario S3 (rotazione Hi10 Max V2) | 2026-12-07 | confermato sull'hardware | `amici-4` sull'Hi10 Max dell'amico: rotazione sistemata (riferito dall'utente); in main `af057b4`+`bfa59f0`, revisore APPROVATO, `LOGICA SENSORI: SI` |
| Binario 3-E2 (fulmine di ricarica) | 2026-12-07 | confermato sull'hardware | `amici-4` sull'Hi10 Max: il fulmine compare in carica (riferito dall'utente); in main `a6958a3`, revisore APPROVATO |
| `amici-4` sui due tablet (6.4, 6-A in main) | 2026-12-07 | funziona | stessa immagine su Hi10 X1 e Hi10 Max, "quasi equivalenti" (riferito dall'utente); 6-A in main `4f4b9f8` senza prove QEMU per decisione dell'utente; aperto: icona batteria sempre piena sul Max |
| 3.7 Collegamenti esterni, gate | 2026-12-09 | superato | chiavetta USB collegata al tablet vista da Android, riferito dall'utente (prova già fatta in una sessione precedente) |

Modifiche ai gate approvate dall'utente:
- 2026-11-29 — apertura del capitolo 2, fasi e gate riletti e confermati dall'utente senza ritocchi; precisata la 2.2: canale di diagnosi = tethering USB del telefono, più registri sulla chiavetta.
- 2026-11-27 — fase 4.5: "Modalità tablet e desktop" sostituita da "Finestre automatiche" (nuovo testo e nuovo gate), in seguito all'analisi 0.6f.
- 2026-11-28 — apertura del capitolo 1, fasi e gate riletti e confermati dall'utente con tre ritocchi al testo, gate invariati (banco di prova vincolato a un solo tipo di core; Mesa compilata a parte; fasi del capitolo 7) e la scelta di systemd-boot per la 1.4. Autorizzata la scrittura dei binari in parallelo alla fase 1.0.
- 2026-11-28 — capitolo 1: aggiunta la fase 1.0 "Blocco saltuario dell'emulatore" (testo e gate nuovi), in seguito alla riserva del check finale del capitolo 0.

Deroghe concesse dall'utente:
- 2026-11-28 — regola "la compilazione completa la lancia solo la sessione principale": per la messa a punto del primo avvio (gate 1.1) il `programmatore` del device tree ha potuto lanciarla da sé, attraverso la coda; proposta dalla sessione principale, confermata dall'utente ("va bene così").

## Riconoscimento hardware: lavori D1-D6 (approvati dall'utente il 2026-12-08)

Obiettivo: il sistema riconosce la macchina e si adatta da solo, per il supporto al maggior numero di dispositivi. D5 anticipata dall'utente ("non devo battere il record di velocità; se servono ore in più si usano"): le fotocamere su tablet non Chuwi non possono restare un limite.

| Lavoro | Cosa | Ramo | Dipende da |
|---|---|---|---|
| R-D1 | `init_dev_config` nell'immagine: identità (DMI/ACPI/PCI) → proprietà `ro.vendor.chuwi.*` e SKU (ponte `vendor_init`, SEL-36); a tempo limitato (nessun timeout di init: il binario si protegge da solo) | `binario-init-dev-config` | — |
| R-D3 | rotazione automatica accesa di serie solo se la matrice ha fonte verificata (hwdb o firmware), decisa da R-D1 prima di zygote; RRO con `requiredSystemPropertyName` | dopo R-D1, stesso ramo | R-D1 |
| R-D4 | audio: scheda e dispositivo ALSA risolti dentro l'HAL all'avvio, policy unica fissa; porte assenti non esposte | `binario-D4-audio` | — |
| R-D5a | fotocamere USB interne: frontale/posteriore dal firmware (`removable`, `physical_location`, nome); prima un'analisi di chi gestisce le USB (provider external o libcamera `uvcvideo`, trappola NV12 FOT-18), poi l'attuazione | `binario-D5-fotocamere` | — |
| R-D5b | funzioni dichiarate (`camera.any/front/back`, poi accelerometro…) coerenti con l'hardware presente, accese all'avvio (APEX attivabili o meccanismo equivalente) | dopo R-D5a | R-D1, R-D5a |
| R-D6 | tastiera `i8042` "ridotta" fino al primo tasto vero sui chassis 31 con touchscreen senza `SW_TABLET_MODE` (Hi10 Max); prova in QEMU | `binario-D6-tastiera` | — |

Stato (2026-12-08):
- **R-D1 + R-D3 fatti** sul ramo `binario-init-dev-config` (`2fd2215`, `a422db8`, `7f423ee`), rivisti dalla sessione principale: proprietà `ro.vendor.chuwi.hw.*` (LEGGIMI in `hal/riconoscimento/`), tempo limitato (500 ms + timer 700 ms, provato con `lento` e `blocca`), SKU via ponte `vendor_init`, rotazione di serie solo con voce hwdb (stesse classi dell'HAL sensori). QEMU: 8 scenari a SI, avvio invariato (6,6-7,0 s), `LOGICA SENSORI: SI`, `TASTIERA SCHERMO: SI`. Schede SEL-37 (proprietà vendor non leggibili da `system_server` senza `get_prop`: l'overlay veniva scartato in silenzio) e SEN-10. I due Chuwi hanno la loro voce hwdb (Hi10 X1 in `60-sensor.hwdb`, Hi10 Max V2 nella nostra): la rotazione resta accesa. Limiti: ROTM del firmware e sensori HID non decidibili in early-init (rotazione spenta di serie); la SKU `hi10max-v2` è solo di prova. Non unito: aspetta la build di integrazione e i tablet.
- **R-D4 fatto** sul ramo `binario-D4-audio` (`d45cef2`, patch `patch-aosp/audio/0005`), rivisto: l'HAL sceglie all'avvio scheda e dispositivo (HDA/SOF prima, mai HDMI/DP/iDisp, PCM "Analog" prima; cattura sulla stessa scheda, altrimenti microfono interno tolto dalle porte; nessun candidato → 0/0 come prima dopo 3 s di attesa del probe); esito in `vendor.chuwi.audio.scheda`. QEMU: `SCELTA SCHEDA: SI` (5 scenari: base, senza microfono, analogica come scheda 1, USB prima, due HDA) e prove audio esistenti a SI (browser: solo il NO noto AUD-04). Sui dati veri dei due tablet la regola dà 0:0:0 come oggi (Hi10 Max: SN6180 Analog su scheda 0; Hi10 X1: ALC269VC su scheda 0). Non provato: HDMI vero prima dell'analogica. Non unito: build di integrazione.
- **R-D6 fatto** sul ramo `binario-D6-tastiera` (`ad2d4b5`), rivisto: sui chassis 31 con touchscreen (`INPUT_PROP_DIRECT`) e senza `SW_TABLET_MODE` la i8042 parte ridotta (`vendor.chuwi.tastiera.provvisoria=1`); al primo `MSC_SCAN` di uno scancode rimappato (non tasti di sistema) la porta si stacca e riattacca e torna completa; solo chassis 31 (portatili con touchscreen esclusi: perderebbero il primo tasto). QEMU: `TASTIERA SCHERMO: SI` con il caso nuovo `convertibile-touch`. Dati veri dell'Hi10 Max coerenti (chassis 31, touchscreen `PROP=2`, tastiera del dock USB HAILUCK). Da confermare sul Max: che la riduzione arrivi prima che Android apra la i8042. Non unito: build di integrazione.
- **Attenzione per la build di integrazione**: `sincronizza.sh` non cancella in `aosp/vendor/chuwiandroid` le cartelle assenti dal ramo; una cartella di un altro ramo può rompere la sepolicy (visto con `riconoscimento/`). Da correggere in `sincronizza.sh` (scheda STR da aprire) prima dell'integrazione.
- **R-D5a analisi fatta** (`analisi/fotocamere-usb-verso.md`, ramo `binario-D5-fotocamere`, `ae6bf40`): raccomandata patch piccola al provider `external` (porta `fixed` → interna; `physical_location/panel` → verso; nome come ripiego); libcamera `uvcvideo` scartata per ora. Servono i dati `removable`/`physical_location` delle camere dell'Hi10 Max (comando per Zorin dato all'utente). Fase 2 decisa il 2026-12-08: l'utente affida la scelta tecnica ("l'importante è che le fotocamere vengano correttamente rilevate e identificate all'avvio e funzionino"). Scelte della sessione principale: strada (a); camera `fixed` senza indizi → FRONT; R-D5b fatta subito dopo R-D5a (funzioni coerenti con l'hardware), non rimandata.

Regole: ogni lavoro su un worktree suo; build e prove QEMU in un solo comando sotto `coda-build.sh` (sincronizzazione di `aosp/vendor/chuwiandroid` dal proprio ramo + build + prova), perché sorgenti vendor e prodotti sono condivisi; revisione della sessione principale; schede in `PROBLEMI.md` nello stesso commit. Criteri: prove QEMU a SI senza regressioni delle prove esistenti della stessa area; poi una build unica di integrazione e la conferma sui due tablet.
