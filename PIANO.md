# Piano di sviluppo

Versione dettagliata del 2026-11-27, approvata dall'utente. Riguarda solo la versione live.
Rielaborata lo stesso giorno per lo sviluppo in parallelo con agenti Sonnet; rielaborazione approvata dall'utente, con tre precisazioni: capitoli in sequenza; lavori anticipabili autorizzati; tutto lo sviluppo a Sonnet.
Sostituisce la versione a grandi linee dello stesso giorno e il piano della sola fase zero del 2026-11-25.

## Punto di ripresa

- **2026-12-06, notte tarda — correzioni per l'Hi10 Max unite.** Cause trovate nei registri della scatola nera estratti dall'amico (`analisi/hi10max.md`). Unite a main: **W2** (patch wifi 0002 a wpa_supplicant: con AIDL il P2P si inizializza solo su `p2p-dev-*`; le schede senza P2P Device come rtw89 accendevano il Wi-Fi e `addStaInterface` falliva; `prova-wifi.sh --senza-p2p-device` e normale a SI), **S2** (l'HAL sensori legge tutti i `*.hwdb`; voce nostra `61-sensor-chuwiandroid.hwdb` per Hi10 Max `rnCW132M:rvrV2`, matrice a 180° da quella di systemd; da proporre a systemd dopo la conferma; se il verso restasse sbagliato, la causa sarebbe la formula sui pannelli orizzontali), **4-G** (app Diagnostica, `PROVA DIAGNOSTICA: SI`; filtro IP rinforzato), **R4** (passo libcamera in `ricostruisci.sh`, a secco SI). Build unica e `tablet-31` (PREPARA TABLET SI; `SENSORI: SI`; `WIFI: SI` sia normale sia `--senza-p2p-device`). **`amici-2` pronta**: `lavoro/amici-2/live.img`, sha256 `8fd59d7f…dab45`, partizione `RAPPORTI` FAT32 in coda, voce hwdb e `ro.adb.secure=1` verificate nel vendor. Le prove QEMU di `prepara-tablet` su amici danno NO solo perché adb resta chiuso (la console mostra Android avviato e in sospensione ripetuta, come amici-1): atteso, non un difetto. Prossimo: prova dell'amico (Wi-Fi, verso della rotazione, Diagnostica). L'amico usa Zorin (Linux): legge da sé `chuwi-log` e `RAPPORTI`.
- **2026-12-06, notte — prova dell'amico e app Diagnostica.** Chiavetta `amici-1` su un **Chuwi Hi10 Max (Core Ultra 5 125U, Meteor Lake)** a 700 km, esito riferito: si avvia, tocco, Bluetooth, luminosità e rotazione automatica funzionano, ma la rotazione è **invertita** (come sul Hi10 X1 prima della conversione diag(-1,-1,1); in hwdb c'è una voce `pnHi10Max` con MXC6655 0,-1,0;1,0,0, forse di un modello precedente) e il **Wi-Fi non si attiva** (driver e firmware Intel MTL, Realtek, MediaTek, Qualcomm presenti nell'immagine; causa ignota). Registri sulla `chuwi-log` della sua chiavetta, non recuperabili a distanza. Approvata l'app **Diagnostica** (4-G, sezione 4.6): rapporto hardware in Download, in una partizione FAT leggibile da Windows e "Salva altrove". Poi `amici-2`.
- **2026-12-06, sera — dove siamo.** `tablet-30` sul tablet (main ac93c78): fotocamere in Chromium con foto, sospensione OK, nessun crash. Gate 5.1 e 5.2 validati; 5.3 aspetta la prova nelle quattro rotazioni (e la decisione sull'app Fotocamera: nessuna nell'immagine, AOSP Camera2 o installata dall'utente). In costruzione l'**immagine per amici** `amici-1` (`CHUWI_IMMAGINE_AMICI=true`: `ro.adb.secure=1`, niente adb in rete; rivista APPROVATO; da verificare in QEMU che adb in rete sia chiuso, poi file `.img` + sha256 + istruzioni `dd` per un amico con un Chuwi di altro modello: genericità 6.4 non ancora provata). L'utente passa ora alla **correzione dei driver per mainline** (`/media/CONSEGNA-driver-sospensione.md`, sessione dedicata). Prossimi passi qui: 20 cicli di sospensione con fotocamera usata (5.5/3.6); rotazioni (5.3); consumo con il VCM sempre aperto; unire 5-E e 6-C dopo le prove; giro-app; prove microfono in QEMU; SELinux 6.1; passo libcamera in `ricostruisci.sh`; pulizia di `lavoro/` (cartelle dei binari chiusi, `kernel/src.prima`). Scritture della chiavetta: usare la porta USB 2 del server (la USB 3 "2-9" la fa cadere).
- **2026-12-06, pomeriggio — fotocamere nelle app (capitolo 5).** Su `tablet-29` (main db5d909): **frontale e posteriore funzionano in Chromium** (webcamtests.com, confermato dall'utente; ~29 FPS) attraverso il provider AIDL + HAL libcamera. Cammino: (1) `tablet-26`: frontale a piena risoluzione 2600x1964 10/10 fotogrammi buoni con la 0009 (QoS); (2) dopo la S3 la posteriore moriva (gc8034 I2C -121): il provider tiene aperto il subdev del dw9714 → device link → gc8034 sempre runtime active, i driver avevano solo RUNTIME_PM_OPS → patch kernel **0011** (`SYSTEM_SLEEP_PM_OPS(pm_runtime_force_suspend, pm_runtime_force_resume)` in gc5035 e gc8034; consegna per la sessione dei driver dell'utente in `/media/CONSEGNA-driver-sospensione.md`, urgente prima dell'accettazione in mainline); con `tablet-29` **prova sospensione 5/5 SI** (0010+0011); (3) Chromium in crash (solo BLOB annunciato): patch libcamera **0007** (filtro 30 FPS: i sensori fanno 24/19 FPS) e **0008** (bufferCount 0 → configurazione "Adjusted"); (4) anteprima a strisce: **0009** (layout NV12 reale dal gralloc). Poi ramo `binario-5-C-crash` (doppia liberazione nel codice Raspberry Vanilla, fd dei release fence, guardia `mModule`, libcamera 0010 rifiniture e 0011 JPEG BLOB) APPROVATO e unito (ac93c78); `tablet-30` scritta (porta USB 2 del server: la USB 3 "2-9" fa cadere la chiavetta) e provata: sospensione SI, Chromium con le due fotocamere e foto scattate, 0 crash. Da fare: consumo con il VCM sempre aperto; nota del revisore sul caso limite S3 annullata con stream aperto; script della prova sospensione corretto (trappola ERR nei sottoprocessi). Nessuna app Fotocamera nell'immagine (scelta minimale): da decidere con l'utente se serve.
- **Questione aperta (2026-12-06, posta dall'utente): come si aggiorna il sistema.** App di terzi: APK aggiornato installato sopra (nessun avviso senza store; F-Droid eventuale, da decidere). Chromium/WebView (app di sistema firmate da noi): dentro l'aggiornamento di sistema, oppure APK nostro con la stessa firma per gli aggiornamenti di sicurezza del browser (~ogni 2 settimane). Sistema: live = riscrivere la chiavetta con `scrivi-chiavetta.sh`; versione installabile = A/B di AOSP (`update_engine`), da prevedere nello schema delle partizioni. Prerequisito per distribuire aggiornamenti: chiavi di firma proprie al posto delle chiavi di prova di AOSP (decisione del 2026-11-27 da rivedere). Da decidere con l'utente nel capitolo 6 / versione installabile.
- **Decisione dell'utente (2026-12-06)**: Chromium resta alla 159.0.8154.33 per ora (la stabile è già alla 159.0.8154.58); aggiornamento e procedura del gate 4.1 rimandati alla "mega-ricompilata" finale (ricostruzione da zero della 6.2).
- **Decisione dell'utente (2026-12-06)**: nella versione definitiva il riquadro Segnalibro della scatola nera (`ScatolaNeraSegnalibro`, `chuwi_overlay_scatola_nera_qs`) va tolto; resta nelle chiavette di sviluppo. Da fare alla consegna (6.6), insieme alla scelta del tipo di build; in `device/pacchetti/elenco-approvato.txt` le due voci sono già `@opz`.
- **2026-12-06, mattina**: `tablet-23` (build `main` con R1, R2, R3, 6-D) scritta sulla chiavetta (`CHIAVETTA: SI`, sha256 `e227ced8…ffb0`, `PREPARA TABLET: SI`). Prove in QEMU su `tablet-22` (`log/prove-tablet22/riepilogo.txt`): tutto SI salvo i NO dovuti al rifiuto SELinux di `chuwi_sospensione` (corretto in R2), alla copia non sincronizzata e alla scheda Loopback mancante (ora in `dopo-riavvio.sh`; `prova-microfono-voce` e `prova-pagina-microfono-qemu` da rifare); giro-app fermato (lento), da rifare su `tablet-23`. Tasto Esc: era la prova (in modo finestre AOSP intercetta indietro sulla radice di un task), prova corretta, `ESC: SI`. **Decisione dell'utente**: in modo finestre si resta fedeli ad AOSP (indietro sulla radice di una finestra non la chiude; si chiude con la X). Nuovo rifiuto minore da sistemare: `platform_app` read `bluetooth_finder_prop`. In attesa: 5-B (libcamera, pacchetti approvati, codice pronto, da compilare), 6-C (collaudo.sh da provare con catalogo finto prima di unire).
- **Fotocamere (2026-12-06, notizia dall'utente)**: secondo il repository dell'utente (`kernel/esterni/chuwi-hi10x1-cameras`, aggiornato al 2026-11-15) sono state accettate le 2 patch di `ipu-bridge` della serie v2 (3/7 e 6/7: in media.git/next dal 2026-11-14, attese in Linux 7.5, non prima di marzo-aprile 2027), identiche a quelle che usiamo; le altre 5 (driver GC5035 e GC8034, crop, binning) risultano ancora aperte. libcamera non richiede modifiche (pipeline simple con ISP software, già ufficiale). Conseguenze: nessun allineamento da fare ora; al passaggio al 7.5 si tolgono le 2 patch di ipu-bridge da `kernel/patch/fotocamere/`, le altre restano finché non entrano.
- **Decisioni dell'utente del 2026-12-06 ("ok per tutti e 3 i punti")**: rilanciare le prove in QEMU su `tablet-22` (in corso dalle 07:24, `log/prove-tablet22/`); accettate le proposte aperte della notte: terminale = adb ora, Termux come APK esterno facoltativo (4-C); patch ad AOSP che toglie "System updates" (4-C, rimedio (a) di `device/app-base/DA-INTEGRARE.md` §6); le cinque scelte di 4-E così come sono; i 6 righe di log ridotto del kernel restano e vanno in `kernel/patch/` (6-B); proposte di `script/ricostruisci/PROPOSTE-DOCUMENTI.md` da applicare; correzione dei rifiuti SELinux visti su `tablet-22` e fuso orario predefinito. L'utente permette anche di riprendere la grafica Intel del server per le prove. Due binari in parallelo (worktree `lavoro/<binario>/progetto`, ramo `binario-<nome>`, **niente build né VM finché girano le prove in QEMU**):
  - **R1 documenti e ricostruzione** (`programmatore`): proposte di `PROPOSTE-DOCUMENTI.md` in `CLAUDE.md` (massimo una ventina di righe in più) e `SERVER.md`; `ffmpeg` e `python3-numpy` in `script/dopo-riavvio.sh`; diff del kernel in `kernel/patch/`; `compila-kernel.sh` scarica il tag da kernel.org se mancano i sorgenti; decisioni di 4-C (terminale) e 4-E registrate nei loro documenti. Completamento: `ricostruisci.sh --a-secco` con meno passi a memoria (quelli che restano spiegati), `shellcheck` pulito sugli script toccati.
  - **R2 rifiniture dell'immagine** (`programmatore`): patch Impostazioni per "System updates"; regole SELinux per i rifiuti di `tablet-22` (40 `system_suspend` read `sysfs_batteryinfo` file, 9 `system_server` read `sysfs` file, 8 `chuwi_sospensione` search `sysfs_chuwi_serio_i8042` dir, 2 `platform_app` read `bluetooth_lea_prop` file, 1 `storaged` read `sysfs` file), etichettando i file giusti invece di aprire `sysfs` in generale; fuso orario predefinito `Europe/Rome` modificabile dall'utente. Completamento dopo la build integrata: `giro-app.sh` SI, nessun rifiuto nuovo in QEMU, ora locale giusta; sul tablet, rifiuti spariti.
  - **Lavori anticipati (2026-12-06, "usa fino a 5 agenti sonnet")**, stessi vincoli (niente build né VM finché girano le prove; la build la lancia la sessione principale):
    - **R3 Mesa da zero** (`programmatore`): `grafica/compila-mesa.sh` sa ripartire da zero (opzione o cartella di lavoro pulita) invece di dipendere dalla cache in `lavoro/1-F`; completamento: `ricostruisci.sh --a-secco` → SI.
    - **6-C Collaudo generale** (`programmatore`): `script/prove/collaudo.sh` lancia in sequenza, una alla volta, tutte le prove automatiche dei capitoli 1-5 sull'immagine indicata, più l'elenco delle prove manuali; completamento: il numero di prove elencate coincide con i gate del registro, `--a-secco` elenca tutto, `shellcheck` pulito.
    - **6-D Pagina d'uso** (`programmatore`): `USO.md`, prima versione (scrivere la chiavetta, avviare, che cosa aspettarsi, limiti noti); completamento: la eseguo alla lettera in QEMU quando la coda è libera.
    - **5-B libcamera in AOSP** (`programmatore`, anticipato): `hal/fotocamera/libcamera/` con l'elaborazione software dell'immagine; completamento: si compila e in QEMU salva un fotogramma dalla fotocamera virtuale del kernel (vimc); la compilazione solo quando la sessione principale libera la coda.
    - **5-C HAL fotocamera** (`programmatore`, anticipato il 2026-12-06 su ramo da `binario-5-B`): ponte fra libcamera e il servizio fotocamera di Android (HAL di libcamera `src/android`, come Raspberry Vanilla), posizione e orientamento dai dati ACPI/firmware; completamento: in QEMU Android elenca la fotocamera virtuale e ne mostra l'anteprima; compila solo quando la sessione principale libera la coda; servizio nuovo da far approvare all'utente.
    - **5-E Pagina di prova delle fotocamere** (`programmatore`, anticipato il 2026-12-06): `script/prove/pagina-fotocamera/`, pagina web che mostra video e audio da ciascuna fotocamera con il microfono, per il gate 5.5; completamento: funziona nel browser di Debian sul tablet e in Chromium in QEMU con la webcam finta.
    - **5-F Regolazione dei sensori** (`programmatore`, 2026-12-06, autorizzato dall'utente a usare il tablet via adb per sole prove delle fotocamere, senza installazioni permanenti): helper e proprietà di gc5035/gc8034 in libcamera (guadagno, esposizione, ritardi), file di taratura softISP, frontale a piena risoluzione (`Transfer FIFO overflow`), posteriore ruotata di 180° (`camera_hal.yaml`, il firmware dichiara 0; l'utente: tablet orizzontale, scritta capovolta); completamento: scatti da entrambe con esposizione e colori plausibili, frontale anche a piena risoluzione, giudizio dell'utente sulle immagini.
    - **Scoperta del 2026-12-06 (5-F): dopo ogni sospensione S3 le fotocamere sono morte fino al riavvio.** Al risveglio `ipu6_resume()` (`drivers/media/pci/intel/ipu6/ipu6.c`, uguale upstream) chiama `pm_runtime_resume_and_get` sul figlio psys mentre il suo runtime PM è ancora disabilitato: fallisce ("Failed to get runtime PM"), ritorna 0 e non riautentica il firmware ISYS (secure mode) → `isys port open ready failed 0 / Device close failure -16`. Tutti e tre i blocchi del 2026-12-06 seguono questo schema (non la piena risoluzione). Il tablet va in S3 da solo dopo ~2 min a schermo spento, anche con l'alimentatore. Da correggere nel kernel (candidata: alimentare psys con `ipu6_buttress_power()` nel resume del PCI e poi autenticare) con prova di sospensione; proponibile a linux-media. Binario da aprire (5-G).
- **Dove siamo (2026-12-06, 07:30)**: build integrata della notte riuscita (`7f2f766`); chiavetta `tablet-22` sul Chuwi, controllata via adb, esito sopra nel registro dei gate. Pacchetti approvati dall'utente (`cb133c8`). Tabellone aggiornato con i binari della notte. **Prossimo passo**: rilanciare in sequenza le prove in QEMU sull'immagine integrata (il primo tentativo delle 07:18 è stato fermato: lo script di sequenza non aspettava la fine di ogni prova e ne sono partite diverse insieme; nessun esito valido); poi le decisioni aperte dell'utente: terminale e patch "System updates" (4-C), cinque scelte delle finestre (4-E), sorgenti del kernel (6-B), proposte per i documenti (6-B); correzione dei rifiuti SELinux e del fuso orario.
- **Dove siamo (2026-12-05, 23:30)**: sessione unica sul server (quella sul tablet è chiusa). Binario **M10** (mezzo orologio di Web Audio) corretto con `patch-aosp/audio/0004`, provato in QEMU e sul Chuwi con `tablet-21`; l'utente riferisce: risolto (dettagli in `RELAZIONE-2026-12-05.md` e nella sezione M10). Restano dal tablet: misura numerica dell'orologio (solo al via dell'utente), lettura della scatola nera di `tablet-21`. Binario H (cuffie Bluetooth) in sospeso finché non arrivano le cuffie. **Notte del 5-6 dicembre, in autonomia su richiesta dell'utente ("porta avanti per questa notte tutte le attività che non richiedono l'uso del tablet")**: ondata di cinque agenti in parallelo, ciascuno nel proprio worktree `lavoro/<binario>/progetto` e ramo `binario-<nome>`, porte adb 5591-5595: **3-F** sospensione (`hal/sospensione/`, `cicli-sospensione.sh`), **4-E** finestre automatiche con i convertibili 2-in-1 (`device/desktop/`, `patch-aosp/desktop/`, `prova-finestre.sh`), **5-D** webcam USB (`hal/webcam/`, `prova-webcam.sh`), **4-C** app di base (`device/app-base/`, `giro-app.sh`, confronto dei terminali: la scelta resta all'utente), **piccoli** (attesa sulla scheda Loopback nelle prove audio, `analizza-fase.py`). Le schede di lavoro non sono state mostrate prima all'utente (autorizzazione generale per la notte): revisione della sessione principale e integrazione in `main` dopo i rapporti; i gate di fase sul tablet restano da fare. `/quota-pacer:status` non disponibile in questa sessione: non controllato.
  - **Esiti della notte (aggiornato man mano)**: rivisti dalla sessione principale (APPROVATO) e uniti in `main`, ancora **senza build integrata** né prove sull'immagine integrata:
    - **piccoli** (`f154d52`): `loopback-comune.sh` (la prova rilascia la scheda prima della riga finale, chi parte aspetta fino a 60 s; stato mai più bloccato su `IN CORSO`), `analizza-fase.py` filtra il dmesg per orario (`PROVA ANALIZZA-FASE: SI`). Non eseguite: `prova-microfono-browser.sh` e `prova-sequenza-rete-qemu.sh` (stesse modifiche, solo `bash -n`). Difetto aperto: pagina-microfono e sequenza-rete aspettano che non ci sia NESSUNA VM accesa, inservibili con agenti in parallelo.
    - **4-E** (`0be4e99`): `FINESTRE: SI` (casi a-g, `log/prova-finestre-2026-12-05-233643.log`), `TASTIERA SCHERMO: SI`. Patch `patch-aosp/desktop/0001` (WMShell: mouse conta, modo tablet, attesa 1,5 s), overlay e feature freeform, `androidboot.chuwi.finestre=sempre`, `device/tastiera` segue `SW_TABLET_MODE`. *Da confermare con l'utente*: attesa 1,5 s; nessun valore "mai"; i8042 staccata del tutto in modo tablet; niente `DeviceState` laptop; servizio della tastiera residente su portatili.
    - **3-F** (`82b43e6`): `CICLI SOSPENSIONE: SI` 20/20 + riavvio e spegnimento (`log/cicli-sospensione-2026-12-06-003907.log`), s2idle forzato SI, tre casi negativi NO. Trovati: Bluetooth senza adattatore impediva ogni sospensione (wakelock `bluetooth_gd_timer`) → guardia che lo spegne; statistiche di risveglio etichettate (dontaudit tolto); init non smontava la scatola nera allo spegnimento (regola aggiunta). *Da confermare*: guardia del Bluetooth; mouse e tocco non svegliano; coperchio non spegne lo schermo. *Da rifare in 6.1*: spegnimento del Bluetooth tramite servizi init nel dominio `shell` (scorciatoia da build di sviluppo). Lista per il tablet in `hal/sospensione/LEGGIMI.md`.
    - **6-B** (`36a2a69`): file `versioni`, `script/ricostruisci.sh` (`--a-secco` → NO con 11 passi a memoria), manifest AOSP fissato, `script/ricostruisci/PROPOSTE-DOCUMENTI.md` (da applicare a `CLAUDE.md`/`SERVER.md`). **Scoperta**: `kernel/compila-kernel.sh` copia i sorgenti da `/media/CHUWI-KERNEL/linux-7.3` (altro progetto), che ha 2 file modificati non versionati (`intel_display_utils.h`, `intel_tc.c`, 6 righe di log) finiti nel nostro kernel: da portare in `kernel/patch/` o togliere (decisione dell'utente). Non fissati: depot_tools, pip/LLVM .deb, pacchetti dell'host.
    - **5-D** (`fcf9daa`): `WEBCAM: SI` ma con una webcam FINTA (modulo V4L2 di prova: QEMU non simula una webcam USB; `log/prova-webcam-2026-12-06-010320.log`): collegamento e distacco a caldo, anteprima via servizio fotocamera, avvio senza webcam = 0 fotocamere. Non provati `uvcvideo` vero (c'è, `=m`) e una webcam reale: sul tablet. HAL fotocamera esterna di AOSP (`hal/webcam/`). *Da confermare*: riga `hal:android.hardware.camera.provider-V1-external-service` aggiunta all'elenco approvato dalla sessione principale (`bcfc1e5`, si toglie con una riga); feature `camera.external` senza `camera.any`; ueventd in `/odm`; id fotocamere da 100.
    - **4-C** (`12edfbb`, più `7f2f766` che toglie il bytecode Python committato per errore): `script/prove/giro-app.sh` (apre le 5 app, installa un APK dal file manager, tocca le voci di Impostazioni a 2 livelli, avvia 322 attività e 184 azioni `android.settings.*`; `--autoverifica` SI). Overlay di Impostazioni (tolti Safety & emergency, Wallpaper) e sysconfig (spenti Backup vuoto e 8 attività di funzioni assenti che facevano crashare Impostazioni). Giro DOPO (`log/giro-app-2026-12-06-011611/`): app 5/5, APK 8/8, menu 92 OK su 98; dice NO per 2 motivi: (1) pacchetti — `ScatolaNeraSegnalibro`, `chuwi_overlay_scatola_nera_qs`, `chuwi_overlay_wifi` installati da tempo ma MAI messi nell'elenco approvato (difetto preesistente, non di 4-C); (2) "System updates" resta e non apre nulla: il flag non basta, serve una patch ad AOSP (~20 righe, proposta in `device/app-base/DA-INTEGRARE.md` §6). *Decisioni per l'utente*: terminale (`device/app-base/TERMINALE.md`, raccomandazione: adb ora, Termux come APK esterno facoltativo); aggiungere i 3 pacchetti all'elenco; nascondere "Passwords & passkeys > None selected" (vicolo cieco vero, per ora accettato); patch per "System updates".
    - **Build integrata** di `main` (`7f2f766`) avviata alle 02:31 (`log/compila-2026-12-06-0231.log`), con tutte le VM spente. Alle 02:4x la build usava tutta la RAM (31 GB, 20 lavori) e Claude Code ha fermato per memoria scarsa il processo che ne attendeva la fine (la build no). **Da fare alla ripresa**: guardare `script/compila.sh --stato`; se è riuscita, `script/prepara-tablet.sh tablet-22` (senza scrivere la chiavetta), poi in sequenza `controllo-pacchetti.sh`, `check-capitolo-1.sh`, `prova-finestre.sh`, `prova-tastiera-schermo.sh`, `cicli-sospensione.sh --disco lavoro/tablet-22/live-seriale.img`, `prova-webcam.sh`, `hal/audio/prova-audio.sh`, `prova-microfono.sh`, `prova-microfono-voce.sh`, `prova-pagina-microfono-qemu.sh`, `orologio-uscita-qemu.sh`, `prova-scatola-nera.sh`, `giro-app.sh`. Se è morta per memoria: rilanciarla con meno lavori.
- **Dove siamo (2026-12-05, 06:30)**: undicesima sessione (`tablet-15`), esito riferito dall'utente: tasti del volume e tastiera a schermo a posto (senza hub USB il tablet fa da tablet); resta il **microfono**. Scatola nera letta (`log/scatola-nera-20261205-0618/`, un avvio di 7 min, nessun segnalibro): causa trovata nell'HAL audio di AOSP (buchi di silenzio e overrun), binario **M3** avviato (sezione "Dopo l'undicesima sessione"). Wi-Fi: nessuna lamentela riferita.
- **Dove siamo (2026-12-05, 00:20)**: decima sessione (`tablet-14`), esito riferito dall'utente: tastiera a schermo a posto; **tasti del volume persi**, **microfono** ancora crepitii e voce incomprensibile, **Wi-Fi** di nuovo instabile. Misure su Debian: i tasti del volume arrivano dalla i8042 (scancode ae/b0), che il binario T scollegava; il microfono con i livelli di Android registra pulito da `hw:0,0` (guasto nel percorso di Android). Notte in autonomia (sezione "Dopo la decima sessione"): **V** (i8042 ridotta ai tasti di sistema con EVIOCSKEYCODE, `TASTIERA SCHERMO: SI` con volume da PS/2, `log/prova-tastiera-schermo-2026-12-04-233326.log`) e **S** (scatola nera: kmsg, logcat, fotografie ogni 60 s su `chuwi-log`, riquadro Segnalibro con due registrazioni HAL/diretta; `PROVA SCATOLA NERA: SI`, `log/prova-scatola-nera-2026-12-04-235626/`), rivisti e approvati dalla sessione principale. `prova-live.sh` ora ammette la sola `chuwi-log` della chiavetta montata. Build `log/compila-2026-12-05-0001.log`; `tablet-15`: `LIVE SCHERMO`, `SOFTDEP`, `BLUETOOTH` a SI (`log/prepara-tablet-2026-12-05-0002.log`), `LIVE: SI` rifatta dopo la correzione della prova (`log/prova-live-tablet15.out`); sha256 `c14405f0…ef71a`; **chiavetta scritta** (`CHIAVETTA: SI`, 00:19). **Prossimo**: undicesima sessione con `tablet-15`: tasti del volume + tastiera a schermo, uso normale con Wi-Fi, voce registrata con un'app, riquadro Segnalibro quando Wi-Fi o microfono sbagliano; poi da Debian `script/leggi-scatola-nera.sh` e analisi (M2, W).
- **Dove siamo (2026-12-04, 20:25)**: nona sessione sul Chuwi (`tablet-12`), esito riferito dall'utente: **pinch to zoom**, **Bluetooth**, **alimentazione** a posto; **seconda chiavetta USB** letta; **microfono inutilizzabile** (solo crepitii; registrazione dell'utente in `log/mic-tablet-12.ogg` sul server: rumore saturato, RMS -8 dB). Causa trovata su Debian, sul tablet stesso: il microfono interno è **digitale** (DMIC del Realtek, nodo 0x12, "Conn = Digital"), non analogico come scritto in M; con i valori di Android (Mic Boost 66% = +20 dB, Capture 75%) anche Debian registra solo crepitii saturati, mentre con Boost 0 il segnale è pulito (RMS -30 dB in ambiente). Correzione: `LIVELLO_MIC_BOOST` 0 (commit "Mic Boost a zero"), rivista dalla sessione principale; build `log/compila-2026-12-04-2023.log`, chiavetta `tablet-13` pronta: `PREPARA TABLET: SI` (`log/prepara-tablet-2026-12-04-2024.log`, sha256 `0465346a…640d`), `MICROFONO: SI` in QEMU (`log/M-prova-tablet13.log`); scritta (`CHIAVETTA: SI`, 21:10) ma superata. Difetto dimenticato dall'utente nella nona sessione: la tastiera a schermo compariva sempre, anche con tastiera fisica collegata; causa: il binario T accendeva `show_ime_with_hard_keyboard`. Tolto (778b071, rivisto e approvato dalla sessione principale); build `log/compila-2026-12-04-2111.log`, `prova-tastiera-schermo.sh` → `TASTIERA SCHERMO: SI` con il caso nuovo tablet + tastiera USB (`log/prova-tastiera-schermo-2026-12-04-211245.log`). Chiavetta `tablet-14` pronta e scritta: `PREPARA TABLET: SI` (`log/prepara-tablet-2026-12-04-2116.log`, sha256 `6c729f19…0788`), `CHIAVETTA: SI`. Prossimo: decima sessione con `tablet-14` (microfono, tastiera a schermo con e senza tastiera fisica). Da notare: con Boost 0 il microfono analogico delle cuffie potrebbe risultare basso (non provato). La raccolta Wi-Fi `raccogli-wifi-2026-12-04-195114` è ancora attiva (tablet ora su Debian). Prossimo: chiavetta `tablet-13`, gate del microfono (registrare la voce e riascoltarla).
- **Dove siamo (2026-12-04, 18:52)**: misura Wi-Fi dell'ottava sessione (`tablet-10`) finita; l'utente riferisce Wi-Fi **molto più stabile** (Impostazioni Wi-Fi chiuse). Dati: fase A (com'è) 1 caduta di 22 s alle 18:18:47 dopo una raffica di missed beacons, 14 scansioni (6 `ret=-22`), 13 chieste dalle Impostazioni aperte per 2,7 min; fase B (Bluetooth spento) 0 cadute, 0 missed beacons, 6 scansioni; fase C (power save spento) solo 6,5 min (tablet spento alle 18:50), 0 cadute. Velocità 16-33 Mbit/s in tutte le fasi. Lettura: le scansioni fuori canale (Impostazioni e 802.11k) sono la causa principale; Bluetooth e power save non provati come causa (un solo evento). Difetto di `analizza-fase.py`: in una fase interrotta conta il dmesg dall'inizio del buffer (la raffica delle 18:18 compare anche in C). Avviato `prepara-tablet.sh tablet-11` (patch 802.11k + overlay scansioni), registro `log/prepara-tablet-2026-12-04-1851.log`. Poi, su richiesta dell'utente (restano tre difetti: tastiera a schermo, microfono, fotocamere), avviati in parallelo i binari **T** (tastiera a schermo) e **M** (microfono), sezione "Dopo l'ottava sessione"; fotocamere rinviate al capitolo 5. T e M rivisti e approvati, build `log/compila-2026-12-04-1913.log`; `tablet-11` pronta ma superata; chiavetta `tablet-12` (Wi-Fi + T + M) pronta: `PREPARA TABLET: SI` (`LIVE`, `LIVE SCHERMO`, `SOFTDEP`, `BLUETOOTH` a SI, `log/prepara-tablet-2026-12-04-1921.log`), sha256 `1ef82060…6a09`. Scritta sulla chiavetta (`CHIAVETTA: SI`, 19:51); misura Wi-Fi in attesa del tablet: `raccogli-wifi.sh --fase-a 60m --fase-b 0 --fase-c 0 --attesa 90m`, registro `log/raccogli-wifi-2026-12-04-195114.log`, dati `log/wifi-tablet-2026-12-04-195114/`. Alla ripresa: leggere il riepilogo e le annotazioni dell'utente, controllare da Debian il disco intatto (2.6). Prossimo: nona sessione sul Chuwi con `tablet-12`. Foglio pronto: `prove/sessione-tablet-9.md` (raccoglie anche le prove mancanti per chiudere 2.5, 2.6, 3.1, 3.2, 3.4, 3.5, 3.7 e un assaggio di 3.6; impronta già scritta). `raccogli-wifi.sh` raccoglie ora anche sensori, batteria e tastiere viste da Android (per il gate 3.4).
- **Dove siamo (2026-12-04, 18:06)**: ottava sessione sul Chuwi in corso con la chiavetta **`tablet-10`** (immagine invariata) per la sola misura del Wi-Fi: rete SLOW, pagina Wi-Fi delle Impostazioni chiusa, ~45 min di uso. Sul server `raccogli-wifi.sh` (6af05cf, fasi A com'è / B Bluetooth spento / C power save spento, 15 min l'una) avviata alle 18:05: registro `log/raccogli-wifi-2026-12-04-180551.log`, dati `log/wifi-tablet-2026-12-04-180551/` (RIEPILOGO.txt con tabella A/B/C). Alla ripresa: leggere il riepilogo, controllare che gli orari di raffiche e cadute tornino. Pronta, compilata ma non provata sul tablet: patch `patch-aosp/wifi/0001` (wpa_supplicant non esegue le Beacon Request 802.11k passive/attive del router, causa delle scansioni fuori canale e dei `ret=-22`) e overlay `device/overlay-wifi` (scansioni da collegati 60/120/300 s); build `log/compila-2026-12-04-1759.log`, `prepara-tablet.sh tablet-11` non ancora lanciato.
- **Dove siamo (2026-12-04, sera)**: settima sessione sul Chuwi (`tablet-10`, avvio normale: la partizione `chuwi-log` è vuota, nessun registro), esito riferito dall'utente: **rotazione giusta**; **Bluetooth** a posto (rileva, abbina, mouse e tastiera funzionano); **video** YouTube 1440p in Chromium fluido, con audio dagli altoparlanti e volume regolabile; **VLC** riproduce un mp4 scaricato con Chromium; **luminosità** regolabile; il file di prova di VLC non è stato trovato dall'utente (da indicare meglio nel foglio). **Difetto: Wi-Fi** si collega e internet va, ma lento, e Chromium a volte va "offline"; all'inizio internet/Chromium non partono subito. Piano d'indagine nella sezione "Dopo la settima sessione". Non provati: batteria in enforcing, alimentatore, tasto di accensione, chiavetta USB.
- **Dove siamo (2026-12-04, 15:53)**: chiavetta `tablet-10` scritta e verificata (`CHIAVETTA: SI`, sha256 `8d09af37…8b36`; `LIVE`, `LIVE SCHERMO`, `SOFTDEP`, `BLUETOOTH` a SI, `log/prepara-tablet-2026-12-04-1518.log`). Contiene, tutti rivisti: rotazione corretta (218f97f), VLC + Big Buck Bunny (solo sviluppo), audio altoparlanti 3.3-a (`AUDIO: SI` in QEMU), Chromium 159 + WebView (`BROWSER: SI`), USB/alimentatore/tasti (`USB: SI`, `ALIMENTAZIONE: SI`, etichetta `sysfs_batteryinfo` per regex). Maschera di primo avvio pronta (`PRIMO AVVIO: SI`) ma spenta (`CHUWI_PRIMO_AVVIO=0`): nella live ricomparirebbe a ogni avvio; consiglio all'utente: spenta fino alla versione installabile. **Prossimo passo: settima sessione sul Chuwi**: rotazione nei 4 versi, video e audio da VLC, volume coi tasti, browser con siti veri, batteria in enforcing, alimentatore, tasto di accensione (breve/lungo), chiavetta USB.
- **Prima (2026-12-04, pomeriggio)**: sesta sessione sul Chuwi (`tablet-9`), esito riferito dall'utente: Wi-Fi si collega, Bluetooth funziona (tastiera e mouse abbinati e usabili), tocco a posto, luminosità dello schermo regolabile, percentuale della batteria visibile. Unico difetto: **rotazione nel verso sbagliato** (anti-orario → lo schermo gira in senso orario). Misura dei grezzi del da217 su Debian (`/tmp/.../accel2.log`, non conservata): dritto in orizzontale y≈-g, girato in senso orario x≈+g, piatto z≈+g. Causa: le matrici di systemd (e la convenzione di iio-sensor-proxy) hanno x e y opposti ad Android (rotazione di 180° nel piano); l'HAL non convertiva. Correzione generica affidata a un `programmatore` (conversione diag(-1,-1,1) dopo la matrice di montaggio, prove e LEGGIMI aggiornati, poi build, `prova-sensori.sh` e `prepara-tablet.sh tablet-10`). Restano da provare sul tablet: audio, tasti fisici, sospensione e spegnimento, collegamenti esterni; tabellone dei capitoli 2 e 3 da aggiornare con i gate. Su richiesta dell'utente avviati in parallelo anche: VLC e file di prova (solo build di sviluppo), audio 3.3-a (approvato), browser e WebView (4-A/4-B, anticipati), maschera di primo avvio (4-D, anticipata), USB/alimentatore/tasti in QEMU (3.5/3.7). `tablet-10` = rotazione + VLC + audio; gli altri entrano nella chiavetta successiva.
- **Dove siamo (2026-12-04, primo pomeriggio)**: quinta sessione sul Chuwi letta (`log/tablet/sessione-5-chiavetta/`): tocco e Wi-Fi a posto; mouse Bluetooth LE abbinato (BOND_BONDED) ma inutilizzabile, collegamento caduto dopo 4 s: tutti i profili Bluetooth spenti (`HID_HOST, enabled=false`) perché mancavano le proprietà `bluetooth.profile.*.enabled`. Corretto (commit 2fcd3e0: HID host, A2DP source, AVRCP target, BAS client, GATT; HFP AG escluso, richiede la telefonia). `prova-bluetooth.sh` ha il controllo 8 (profili davvero avviati nel dumpsys); `coda-build.sh` e `compila.sh` lavorano sempre nei sorgenti AOSP. Dopo il riavvio da Android a Debian il chip Bluetooth AX201 (usb 1-10) non risponde più (`error -71`, anche Debian senza controller): blocco del chip, si spera risolto da uno spegnimento completo; legame col nostro spegnimento da verificare. Build `log/compila-2026-12-04-1219.log`, prodotti `lavoro/dopo-5/prodotti`, immagine `lavoro/tablet-9/live.img` (sha256 `1ba57aea…3e39`); prove a SI: `LIVE` (sulla variante con console seriale, come da prassi), `LIVE SCHERMO`, `SOFTDEP` e `BLUETOOTH` (sui prodotti in `out/`, che hanno `super.img`). **Prossimo passo: sesta sessione sul Chuwi** con `prove/sessione-tablet-6.md` (mouse, riavvio, Bluetooth di Debian). Proposto all'utente: un unico script che crea l'immagine del tablet e lancia tutte le prove (oggi tre errori nel comporre i comandi a mano).
- **Dove siamo (2026-12-03, notte tarda)**: quarta sessione sul Chuwi letta (`log/tablet/sessione-4-chiavetta/`): tocco, fluidità (grafica Intel vera), rotazione, input USB, Bluetooth (vede i dispositivi) a posto; Wi-Fi senza reti perché `iwlmvm` non viene mai caricato (`request_module` non funziona su Android). Approvati dall'utente: correzione del Wi-Fi e **banco misto** (Android in container podman sul tablet + VM sul server), sezioni "Dopo la quarta sessione" e "Banco misto". Kernel di Debian `7.3.0-binder` compilato (ramo `banco-kernel-debian`, rivisto) e installato sulla ESP come voce in più (`vmlinuz-new-binder`, `initrd-new-binder`; `startup.nsb` intatto): **da avviare e verificare** (`uname -r`, `grep binder /proc/filesystems`, Debian funziona come prima). Correzione Wi-Fi fatta, rivista e unita (softdep nei `.ko` scritti da `prepara-per-aosp.sh`: `iwlwifi post: iwlmvm iwldvm iwlmld`, `brcmfmac post: …`, `mac80211 pre: ccm`; `CONFIG_IWLMLD=m`; `SOFTDEP`, `WIFI`, `CHECK CAPITOLO 1` a SI). **Prossimo passo: quinta sessione sul Chuwi** con `prove/sessione-tablet-5.md`, immagine `lavoro/tablet-8/live.img` (sha256 `70292b33…3bfb`, `LIVE`, `LIVE SCHERMO`, `SOFTDEP` a SI; prodotti in `lavoro/dopo-4/prodotti`, senza `super.img`). Nei registri cercare `iwlmvm`, `wlan0`, firmware `so-a0-hr-b0`. Da chiedere: rete alternativa per Debian (tethering USB o adattatore) per il passo 3b.
- **Dove siamo (2026-12-03, notte)**: terza sessione sul Chuwi letta (voce "dalla chiavetta": schermo fermo, input riconosciuto). Causa dello schermo fermo trovata e riprodotta in QEMU: `brightness`/`bl_power` della retroilluminazione scrivibili solo da root, drm_hwcomposer (utente system) fallisce e l'errore fa scartare ogni fotogramma a SurfaceFlinger (35 `presentOrValidate BAD_PARAMETER` su 35 preceduti dall'errore di luminosità). Corretto con regole ueventd generiche e patch `patch-aosp/grafica/0005`. Verifica Vulkan fallita (ripiego software): corsa con i nodi `/dev/dri` ipotizzata, non provata; ora la scelta aspetta i nodi, riprova, registra il motivo e segnala `ATTENZIONE: GRAFICA SOFTWARE`. Prove a SI: `CHECK CAPITOLO 1` (`log/check-capitolo-1-2026-12-03-2036.log`), `SCHERMO`, `LIVE SCHERMO`, `PROVA SCELTA` (63 casi), nodi-tardi, `RETROILLUMINAZIONE`. **Prossimo passo: quarta sessione sul Chuwi** con `prove/sessione-tablet-3.md`, immagine `lavoro/tablet-7/live.img` (sha256 `af590f83…0a95`); nei registri cercare `nodi DRM della card`, `vendor.chuwi.gpu.tentativi`, `ATTENZIONE: GRAFICA SOFTWARE`. Aperti: righe sporadiche `NOT_VALIDATED`; banco Intel non usato.
- **Dove siamo (2026-12-03, sera)**: seconda sessione sul Chuwi letta (home raggiunta solo con "dalla chiavetta"; schermo verticale e tocco sfasato; Wi-Fi e rotazione mai fatti). Su decisione dell'utente sviluppati in giornata, generici per tutti i dispositivi consumer: 3-A Wi-Fi, 3-B Bluetooth, 3-D sensori/rotazione, 2-J schermo e tocco (voce del Chuwi nelle quirk del kernel, tocco che segue l'orientamento di installazione con patch `patch-aosp/tocco/`, causa vera delle voci auto/ram: `vendor.hwc.drm.device` impostata troppo tardi). Tutto unito in `main`; build integrata `log/compila-2026-12-03-1638.log`; sull'immagine integrata `WIFI`, `BLUETOOTH`, `SENSORI` (SI alla seconda esecuzione: la prima, con 5 VM insieme, NO per log vuoto, da tenere d'occhio), `SCHERMO`, `LIVE SCHERMO`, `PACCHETTI`, `CHECK CAPITOLO 1` (`log/check-capitolo-1-2026-12-03-1751.log`) tutte a SI. **Prossimo passo: terza sessione sul Chuwi** con `prove/sessione-tablet-3.md`, immagine `lavoro/tablet-6/live.img` (sha256 `9635d27b…3cde`, mostra tocchi acceso). Limite noto: il touchscreen del Chuwi si scollega con l'hub USB collegato, anche su Debian (alimentazione). Da decidere: `CONFIG_CRYPTO_CCM=y`/`CFG80211=y` nel kernel (oggi caricati da `chuwi-wifi.rc`); rifiuto SELinux `system_server` su sysfs `country` da indagare.
- **Dove siamo (2026-12-03, mattina)**: prima sessione sul Chuwi fallita: schermo nero con il puntatore. Causa trovata nei registri: il driver Vulkan Intel rifiuta i buffer di minigbm (compressione CCS). Piano di correzione nel capitolo 2, sezione "Dopo la prima sessione sul Chuwi" (binari 2-G banco Intel in VM, 2-H minigbm, 2-I canale di diagnosi), in attesa dell'OK dell'utente.
- **Dove siamo (2026-12-03, notte)**: capitolo 2, tutti e sei i binari (2-A … 2-F) scritti, rivisti e uniti a main; gate 2.1 validato in QEMU. Build integrata `log/compila-2026-12-03-0020.log`; sull'immagine finale ripassate le prove: `LIVE: SI`, `DISCO INTATTO: SI`, `SCHERMO: SI` (modo vero), `CHECK CAPITOLO 1: SI` (`log/check-capitolo-1-2026-12-03-0030.log`, regressione anticipata); diagnosi sull'immagine del tablet in QEMU `LIVE DIAGNOSI: SI`. **Prossimo passo: prima sessione di prova sul Chuwi** seguendo `prove/sessione-tablet-1.md`: immagine `/media/CHUWI-ANDROID/lavoro/tablet-1/live.img` (3,6 GB, diagnosi sempre accesa, sha256 `606552db…6340`), da scrivere con `script/scrivi-chiavetta.sh --dal-server`; prima di spegnere Debian avviare sul server `live/diagnosi/ricevitore-diagnosi.sh` (copia in `/media/CHUWI-ANDROID/progetto/live/diagnosi/`). Alla ripresa: leggere `log/tablet/<data>/` e la partizione chuwi-log, validare 2.2-2.6. Decisioni aperte per l'utente: erofs (consiglio: lz4hc, cioè com'è); rotazione del tocco generica (oggi IDC specifico del Chuwi, dichiarato); tema grafico rimandato (`FATTIBILITA.md`). Note: diagnosi nel dominio `su`, esiste solo nelle build debuggable; `crea-immagine.sh` ora accetta `-` nei nomi di partizione.
- **Dove siamo (2026-11-29, sera)**: capitolo 0 chiuso il 2026-11-28. **Capitolo 1 chiuso il 2026-11-29 con l'OK dell'utente** (sette fasi validate, check finale in quattro parti superato). Dettagli e registri nel registro dei gate. Prossimo passo: apertura del capitolo 2 (live su chiavetta, primo avvio sul Chuwi), rileggendo con l'utente fasi e gate; alla 2.1 va confermato erofs.
- **Capitolo 2 aperto il 2026-11-29**: fasi e gate riletti e confermati dall'utente senza ritocchi. Decisioni dell'utente: (1) canale di diagnosi (2.2) = **tethering USB del telefono** (il telefono fa da scheda di rete USB del tablet; il tablet è dietro il NAT del telefono, quindi è il tablet che deve aprire il collegamento verso il server, non il contrario), con la riserva sempre inclusa dei registri salvati su una partizione della chiavetta; (2) la sessione di lavoro gira sul Chuwi stesso: durante le prove sul tablet (2.3-2.6) la sessione si interrompe, quindi servono istruzioni scritte passo per passo per l'utente e registri che si salvano da soli. **Lo sviluppo del capitolo 2 si fa in una nuova sessione** (decisione dell'utente del 2026-11-29): i quattro binari della prima ondata (2-A, 2-B, 2-C, 2-F) erano stati lanciati e sono stati fermati dopo pochi minuti senza lasciare nulla (nessun commit, nessun file sul server): nella nuova sessione vanno lanciati da capo, con agenti nuovi. Promemoria per chi riparte: (a) un solo binario per volta (il 2-A) modifica l'albero AOSP, usa la coda di compilazione e `script/invia-progetto.sh`; gli altri lavorano in `lavoro/2-X/` sul server con i prodotti di `out/` in sola lettura; (b) una porta adb di QEMU diversa per binario (5581-5584), mai spegnere VM altrui; (c) nessun agente usa sudo; sudo lo usa solo la sessione principale (dal 2026-12-02 la password è vuota); (d) ogni binario consegna anche la bozza delle istruzioni scritte per l'utente; (e) parametro concordato fra 2-A e 2-B: `chuwi.live=ram|chiavetta|auto`; voce di diagnosi `chuwi.diagnosi=1`; (f) seconda ondata: 2-D e 2-E; (g) telefono per il tethering: Samsung Galaxy S23+, Android (risposta dell'utente del 2026-12-02; driver RNDIS e NCM già moduli nel kernel); prima ondata rilanciata il 2026-12-02 (2-A consegna prima una proposta di progetto); alla 2.1 la conferma di erofs con i numeri (i firmware pesano 3,1 GB installati: conta per il modo in RAM con 4 GB); (h) partenza pulita (2026-11-29): worktree e rami degli agenti del capitolo 1 tolti (erano tutti uniti a `main`, resta solo `main`); sul server cancellate le immagini disco di prova rigenerabili; le cartelle `lavoro/1-*` restano perché alcuni script le usano (strumenti di Mesa, prove del kernel, controllo dei pacchetti); tunnel ssh del visualizzatore chiuso sul tablet.
- **Che cosa c'è**: immagine `chuwiandroid_x86_64` da AOSP `android17-release`, kernel nostro 7.3, moduli e firmware caricati da soli, avvio UEFI con systemd-boot (da disco e da USB), grafica con scelta automatica del driver (Mesa ANV/RADV/NVK, ANGLE, drm_hwcomposer, minigbm) e ripiego software, SELinux enforcing come predefinito, elenco dei pacchetti approvato dall'utente (telefonia tenuta, sfondo fisso), Esc come "indietro", barra di navigazione. Misure (in `SERVER.md`): 2873 MiB compressi, 1037 MiB di memoria a riposo, 5,4 s di avvio. Patch tenute: 5 ad AOSP (`patch-aosp/`: minigbm ×3, drm_hwcomposer, `frameworks/base` per Esc) e 11 al kernel (`kernel/patch/`: cgroup, psi, drm, 8 per le fotocamere).
- **Come si lavora** (dal 2026-11-29; comandi in `CLAUDE.md`): si modifica in git sul tablet; `script/invia-progetto.sh` porta tutto sul server e verifica le copie; `vendor/chuwiandroid/patch-aosp/applica-patch.sh && script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug 8` dalla coda (`OUT_DIR=out-zero` per una build separata; kernel e Mesa con i loro script se cambiano); `script/prove/check-capitolo-1.sh <cartella dei prodotti>` rilancia tutte le prove del capitolo 1 (circa 40 minuti); con la RX 6800: `scheda-vera-prepara.sh`, `scheda-vera-avvia.sh`, `grafica/prove/prova-scheda-vera.sh`, poi `--ripristina`. Per guardare una VM da remoto: `scrcpy` 5.0.1 sul tablet in `~/scrcpy-dl` (tunnel `ssh -f -N -L 5575:127.0.0.1:5575 nicfio@192.168.0.2`, `adb connect 127.0.0.1:5575`). La RX 6800 è rilasciata; nessuna VM accesa.
- **Pulizia del server** (2026-11-29, con l'OK dell'utente): cancellati `aosp/out-zero` (immagine da zero del check finale, 105 GB) e i salvataggi `*.prima` di kernel, moduli e Mesa (circa 28 GB); i registri del check restano in `log/`.
- **Questioni chiuse nel capitolo 1** (erano aperte dal gate 1.1 in poi): grafica software e sue proprietà nel ripiego (c); elenco dei pacchetti allineato (d); schermo nero nella finestra della VM (e); barra di navigazione (f, overlay `device/overlay-sistema`); pacchetti del server in `dopo-riavvio.sh` (g); schermata di blocco: resta (h, decisione dell'utente); SELinux portato a enforcing e gate ripetuti (l); Esc (n, strada A scelta dall'utente).
- **Questioni aperte, non bloccanti, da portare avanti**:
  - *Da far giudicare all'utente*: posizione dei tre tasti di navigazione nella home (a 1280x800 appaiono rialzati e a destra del centro, `prove/1.6-home-enforcing.png`).
  - *Da riguardare sul tablet al capitolo 2*: launcher a schermo spento e risveglio (a; in VM il percorso di spegnimento dello schermo è a posto, dopo una S3 vera lo schermo di una VM virtio-gpu resta fermo per un difetto del driver del kernel, solo VM); sorgente del generatore di numeri casuali, TPM/PTT (e4); YASDE come visualizzatore, serve il Wi-Fi (q); grafica Intel (la scelta del driver è provata solo su AMD e nel ripiego).
  - *Grafica*: RADV non gestisce l'allocazione differita della swapchain di ANGLE, aggirato con una proprietà valida per tutti i driver, NVK non verificato (m); `-vga vmware` (vmwgfx) non arriva alla home, riguarda solo ospiti VMware/VirtualBox, causa non trovata; ANR di SystemUI all'avvio col software forzato a 1920x1080 sulla RX 6800 in enforcing, non riprodotto senza la scheda; lettura lenta dei buffer dalla CPU possibile anche su altre schede dedicate (corretta solo per amdgpu); patch DRM del kernel per i dumb buffer da rivalutare; prova virtio una volta NO sotto carico (schermata nera), non riprodotta; soglia della prova dei codec a 15 fps con la grafica software (30 con la scheda vera).
  - *Sistema*: non si è trovato chi ricrea la taskbar all'avvio del launcher; il crash è tolto con un flag di rilascio nostro (`device/release/`) che vale per ogni prodotto compilato nell'albero, riferimento compreso (b); il riferimento del capitolo 0 non è stato ricompilato dopo le patch (oggi includerebbe flag e patch di Esc); `cgroup.kill` "Permission denied" 4 volte col kernel 7.3, non spiegato (e2); rifiuti SELinux residui in enforcing, tutti letture di aree di proprietà all'avvio (`mediaswcodec`, `system_server`, `platform_app`, shell), più la cache di `com.android.se`: da confrontare con il riferimento; statistiche di risveglio di `system_suspend` (3-F, c'è un `dontaudit`); il controllo dei pacchetti non copre moduli del kernel, kernel, ramdisk e contenuto dei firmware; Esc non provato con il menu di spegnimento; app che interrogano il telefono non provate.
  - *Rifiniture rimandate*: sfondo fisso, voci di Impostazioni che non aprono nulla (o, decisione dell'utente: "lo scopo era avere uno scheletro funzionante"); fuso orario UTC all'avvio, con la maschera di primo avvio (p); moduli aggiornabili inutili (94 MiB) da riguardare; telefonia da riguardare al capitolo 4 con il browser nostro; terminale da scegliere alla 4.3; 10 firmware brcm con spazi nel nome esclusi, da mettere fra i limiti noti in `FATTIBILITA.md` (e3).
- **Richiesta dell'utente (2026-12-04): convertibili 2-in-1** (cerniera a 360°, chassis DMI 31, tipo Lenovo Yoga): con la tastiera rivoltata dietro lo schermo devono comportarsi da tablet (tastiera a schermo, tocco, rotazione), con la tastiera davanti da portatile. Spunto tecnico: questi portatili segnalano la posizione con l'interruttore del kernel `SW_TABLET_MODE` (driver intel-vbtn, intel-hid, asus-wmi, ideapad-laptop…); il servizio della tastiera (`device/tastiera/`, oggi solo chassis 30/32) potrebbe seguirlo e staccare/riattaccare la i8042 o far ignorare ad Android la tastiera interna. Da collocare nella 4.5 (finestre automatiche: è lo stesso passaggio tablet/desktop); serve un convertibile vero o un interruttore simulato in QEMU per provarlo.
- **Decisione dell'utente (2026-12-05): cuffie e microfono Bluetooth** — quando sono collegati, si usano loro sia per l'ascolto sia per il microfono (oggi il microfono delle cuffie, HFP, è spento perché in AOSP dipende dalla telefonia). Rientra nel gate della 3.2 (cuffie in arrivo fra qualche giorno). **Richiesta collegata**: verificare se si può fare una gestione degli ingressi e delle uscite audio molto più sofisticata di quella di Android; studio di fattibilità in `analisi/h-audio-instradamento.md`.
- **In coda** (lavori anticipati dal capitolo 0): compilare e provare la maschera di primo avvio (4-D) e provare il browser (4-A).
- Accesso al server: la chiave ssh del tablet è installata e vale fino al prossimo riavvio del server; dopo un riavvio servono utente e password, che non sono scritti nei documenti (chiederli all'utente).
- Capitolo 0 aperto il 2026-11-27. Fase 0.1 chiusa: server pronto, progetto sotto git.
- Prima ondata conclusa: le sei analisi (parte in rete) sono consegnate in `analisi/`. Manca, per ciascuna, la verifica sui sorgenti scaricati (seconda ondata, dopo la 0.3) e il verdetto in `FATTIBILITA.md`.
- Decisioni dell'utente già prese (2026-11-27): firmware, si riusano quelli di Linux (pacchetto linux-firmware); chiavi di sicurezza solo in software, accettato.
- Decisione dell'utente del 2026-12-04: i firmware di Linux restano **tutti** nell'immagine (circa 2,1 GB compressi su 3,6 GiB della chiavetta), scelta di lungo periodo per la genericità; nessuno sfoltimento.
- Decisioni dell'utente del 2026-11-27 (sera): il nome della distribuzione è quello della cartella del progetto, CHUWI-ANDROID (quindi il nome di pacchetto `org.chuwiandroid…` resta); nel kernel vanno integrate le patch delle fotocamere dal repository dell'utente `https://github.com/nic-fio/chuwi-hi10x1-cameras` (lo stesso progetto di `../INTEL-CAMERA`), copia sul server in `/media/CHUWI-ANDROID/kernel/esterni/`. È il binario 5-A, anticipato: parte appena il binario 1-C consegna il kernel di base, affidato allo stesso `programmatore`.
- Firma dei pacchetti (decisione dell'utente del 2026-11-27): in questa fase si usano le chiavi di prova di AOSP per sistema, Chromium, WebView e app nostre; chiavi proprie solo se la distribuzione uscirà dall'uso personale o con la versione installabile. Secure Boot resta spento.
- Codec (decisione dell'utente del 2026-11-27): nel Chromium compilato da noi i codec H.264 e AAC sono accesi (`proprietary_codecs = true` in `app/browser/args.gn`), già dalla compilazione in coda.
- Fase 0.2 chiusa: ramo `android17-release`; nessuna chiusura dei sorgenti annunciata.
- Fase 0.3 chiusa: sorgenti scaricati (139 GB, 16 minuti). Compilazione del riferimento (0.4) avviata il 2026-11-27 alle 17:34, bersaglio `sdk_phone64_x86_64-aosp_current-userdebug`, 8 lavori: controllo con `/media/CHUWI-ANDROID/script/compila.sh --stato`.
- Fasi 0.4 e 0.5 chiuse il 2026-11-27: riferimento compilato (3 h 19 min in tutto) e avviato nell'emulatore in 20 secondi; schermata in `prove/0.5-home-riferimento.png`. Il bersaglio di riferimento va compilato con `BOARD_EMULATOR_DYNAMIC_PARTITIONS_SIZE=2684354560` (comando in `CLAUDE.md`): senza, l'ultimo passo fallisce perché l'immagine supera di 90 MB lo spazio previsto. Fase 0.8 chiusa il 2026-11-27 con la conferma dell'utente. Check finale: completezza e ripetizione fatte la notte del 2026-11-27 (server riavviato, Android riavviato nell'emulatore); manca solo l'OK dell'utente alla chiusura. Da portare nel capitolo 1: l'emulatore di AOSP si blocca in modo saltuario all'avvio (2 su 8), vedi `SERVER.md`. Dopo il riavvio sudo sul server chiede la password di `nicfio`.
- Compilazione di misura di Chromium finita il 2026-11-27 alle 22:54 (`chromium-compila-2026-11-27-2149.log`, `FINITO OK`), con i codec accesi e 16 lavori: prodotti `ChromePublic.apk` e `SystemWebView64.apk` in `/media/CHUWI-ANDROID/chromium/src/out/CHUWI/apks/`; misure in `SERVER.md`. Per Chromium si usano 16 lavori (per AOSP restano 8, per la memoria). Resta la seconda parte del binario 4-A: prova del browser in QEMU.
- Icone (decisione dell'utente del 2026-11-27): set predefinito = tema Kora, quello di YASDE; dettagli in `FATTIBILITA.md`. Da inserire nel piano come fase del capitolo 4 (testo e gate da far approvare all'utente all'apertura del capitolo).
- Seconda ondata conclusa: le sei analisi e quella sul kernel 7.3 sono verificate sui sorgenti e validate; verdetti in `FATTIBILITA.md`.
- Decisioni dell'utente del 2026-11-27: browser = Chromium compilato da noi; fase 4.5 = finestre automatiche (testo nuovo approvato e applicato).
- Lavori anticipati in corso (autorizzazione generale dell'utente): binario 1-C (kernel 7.3: configurazione, script di compilazione e di controllo; si compila fuori da AOSP, con pochi lavori per non disturbare la 0.4) e binario 4-D (maschera di primo avvio: sola scrittura, compilazione e prove dopo la 0.5). Valgono fino al gate di binario.
- Dopo un riavvio del server va rilanciato `dopo-riavvio.sh` (lo fa la sessione principale).
- Fase 0.7 chiusa: il touchscreen è un dispositivo USB multitocco standard e funziona; sparisce dal bus quando sono collegati hub e monitor esterno.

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

**Capitolo 2 — Live su chiavetta, primo avvio sul Chuwi** — validate 4 su 6

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 2.1 Immagine live | 2-A, 2-B, 2-F | ☑ | ☑ | ☑ |
| 2.2 Canale di diagnosi | 2-C | ☑ | ☑ | ☑ |
| 2.3 Primo avvio sul Chuwi | 2-D | ☑ | ☑ | ☑ |
| 2.4 Grafica sul Chuwi | 2-G, 2-H | ☑ | ☑ | ☑ |
| 2.5 Tocco e schermo | 2-E, 2-J | ☑ | ☑ | ☐ (manca la prova formale: quattro angoli, più dita) |
| 2.6 Disco intatto sul tablet | 2-F | — | — | ☐ (manca il controllo formale da Debian) |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

**Capitolo 3 — Periferiche** — validate 0 su 7

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 3.1 Wi-Fi | 3-A | ☑ | ☑ | ☐ (stabilità in corso: tablet-11) |
| 3.2 Bluetooth | 3-B | ☑ | ☑ | ☐ (mancano le cuffie Bluetooth) |
| 3.3 Audio | 3-C | ☐ (3.3-a altoparlanti ☑; microfono: binari M-M10 fatti, confermato dall'utente su `tablet-22` il 2026-12-06; resto della 3.3 da fare) | ☐ (3.3-a ☑) | ☐ (per il gate mancano cuffie con filo e la prova in QEMU con una scheda diversa) |
| 3.4 Sensori e rotazione | 3-D | ☑ | ☑ | ☐ (rotazione a posto; manca il confronto dell'elenco dei sensori) |
| 3.5 Batteria, luminosità, tasti | 3-E | ☑ | ☑ | ☐ (alimentatore a posto su `tablet-24` il 2026-12-06: AC powered, ADP1 Mains online, BAT0 Charging; manca il tasto di accensione) |
| 3.6 Sospensione e spegnimento | 3-F | ☑ | ☑ | ☐ (in QEMU 20/20; sul tablet 2026-12-06: 6 cicli S3 forzati con risveglio RTC, tutti OK (`prova-fotocamere-sospensione.sh`); mancano 20 cicli, consumo di una notte, spegnimento e riavvio dal menu) |
| 3.7 Collegamenti esterni | 3-G | ☑ | ☑ | ☐ (manca la chiavetta USB sul tablet) |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

**Capitolo 4 — Browser e app** — validate 1 su 6

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 4.1 Chromium | 4-A (anticipato) | ☑ | ☑ | ☐ (tastiera a schermo a posto dal 2026-12-05; manca la procedura di aggiornamento) |
| 4.2 WebView di sistema | 4-B (anticipato) | ☑ | ☑ | ☐ |
| 4.3 App di base | 4-C | ☑ | ☐ (decisioni prese il 2026-12-06: terminale = adb, Termux facoltativo; patch che toglie "System updates" unita (R2); giro-app da rifare su un'immagine nuova) | ☐ |
| 4.4 Maschera di primo avvio | 4-D (anticipato) | ☑ | ☑ | ☐ (spenta nella live) |
| 4.5 Finestre automatiche | 4-E | ☑ | ☑ | ☐ (5 scelte confermate dall'utente il 2026-12-06, fedeltà ad AOSP sul tasto indietro; manca la prova dell'utente sul Chuwi con tastiera e mouse Bluetooth) |
| 4.6 Altre app ad hoc | 4-F (anticipabili), 4-G | ☐ | ☐ | ☐ (riaperta il 2026-12-06 sera: app "Diagnostica" 4-G, decisione dell'utente) |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

**Capitolo 5 — Fotocamere** — validate 2 su 5

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 5.1 Driver nel kernel | 5-A (anticipato) | ☑ | ☑ | ☑ (2026-12-06: gc5035, gc8034 e dw9714 agganciati, catena IPU6 completa; prove QEMU di `prepara-tablet` SI fino a `tablet-30`; patch kernel 0009-0011 in più) |
| 5.2 Acquisizione con libcamera | 5-B | ☑ | ☑ (QEMU: LIBCAMERA SI) | ☑ (2026-12-06: `cam` salva fotogrammi dalle due fotocamere, dritti e ben esposti con helper e proprietà dei sensori; frontale anche a 2600x1964; visti dall'utente nella pagina "prima e dopo") |
| 5.3 HAL fotocamera | 5-C | ☑ | ☑ (QEMU vimc) | ☐ (`tablet-30`: due fotocamere elencate (frontale/posteriore), anteprima e foto in Chromium confermate dall'utente, nessun crash; mancano la prova nelle quattro rotazioni e la scelta dell'app Fotocamera) |
| 5.4 Webcam USB | 5-D | ☑ | ☑ (webcam finta in QEMU) | ☐ (manca una webcam USB vera) |
| 5.5 Uso reale | 5-E | ☐ (ramo `binario-5-E` con la pagina di prova, non unito: mai provato in un browser vero) | ☐ | ☐ (sospensione: 5+1 cicli con le fotocamere OK su `tablet-29`/`tablet-30`, il gate ne chiede 20 con la fotocamera usata; mancano videochiamata di 10 minuti e giudizio dell'utente) |

Check finale: ☐ completezza · ☐ ripetizione · ☐ regressione · ☐ chiusura

**Capitolo 6 — Chiusura della live** — validate 0 su 7

| Fase | Binari | Sviluppato | Testato | Validato |
|---|---|:-:|:-:|:-:|
| 6.1 SELinux bloccante | 6-A | ☐ | ☐ | ☐ |
| 6.2 Ricostruzione da zero | 6-B | ☑ | ☑ | ☐ (R1: `ricostruisci.sh` da 11 a 1 passo a memoria, sorgenti del kernel scaricati da kernel.org; R3: `compila-mesa.sh --da-zero` RICOSTRUISCI A SECCO: SI; passo libcamera in `ricostruisci.sh` unito (R4, 2026-12-06: `--da-zero` dà un prebuilt identico a quello in uso; caddy tolto su richiesta dell'utente, controllo dei pacchetti corretto per ignorare quelli rimossi: `RICOSTRUISCI A SECCO: SI`, `log/ricostruisci-a-secco-2026-12-06-2200.log`); la ricostruzione vera è la "mega-ricompilata" finale) |
| 6.3 Prova su AMD | — | — | — | ☐ |
| 6.4 Prova di genericità | — | — | — | ☐ (prima prova 2026-12-06 su Chuwi Hi10 Max, Core Ultra 5 125U, con `amici-1`: avvio, tocco, Bluetooth, luminosità a posto; rotazione invertita; Wi-Fi non si attiva; diagnosi a distanza con 4-G) |
| 6.5 Collaudo generale | 6-C | ☐ (ramo `binario-6-C`: `collaudo.sh` e `collaudo-manuale.md`, non unito; da provare con un catalogo finto) | ☐ | ☐ |
| 6.6 Consegna | 6-D | ☐ (`USO.md` in bozza unito, 14 punti dubbi da rivedere con l'utente; variante "immagine per amici" con adb chiuso, `CHUWI_IMMAGINE_AMICI=true`, 2026-12-06) | ☐ | ☐ |
| 6.7 Procedura di aggiornamento | 6-E | ☐ | ☐ | ☐ |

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

### Dopo la prima sessione sul Chuwi (2026-12-03)

**Esito**: schermo nero con il solo puntatore. Registri letti dalla partizione chuwi-log (al server non è arrivato nulla). Il sistema si avvia, riconosce la grafica Intel (Alder Lake-N) e sceglie il driver giusto (Vulkan Intel + ANGLE). Ma il driver Vulkan rifiuta i buffer preparati da minigbm (`vkCreateImage w/ native buffer failed`, codice `VK_ERROR_INVALID_DRM_FORMAT_MODIFIER_PLANE_LAYOUT_EXT`). Animazione di avvio, launcher e SystemUI non riescono a disegnare: 276 crash in 7 minuti ("drawRenderNode called on a context with no surface"). Ipotesi principale: la compressione CCS delle Intel recenti (Gen12, Xe-LP), descritta da minigbm in un modo che il driver non accetta. In QEMU e su AMD questo caso non esiste, per questo non era emerso. Registri in `log/tablet/2026-12-03-chiavetta/`.

**Decisione dell'utente (2026-12-03)**: si aggiunge un banco di prova con una grafica Intel vera in VM, usando la UHD 770 integrata del server (Alder Lake-S, stessa famiglia Xe-LP del Chuwi). Serve perché i difetti Intel emergano in QEMU prima di riscrivere la chiavetta, e resta come banco permanente: la grafica Intel integrata è la più diffusa sui PC.

| Binario | Fase | Chi | File propri | Prova in isolamento | Parte |
|---|---|---|---|---|---|
| 2-G Banco Intel | 2.4 | `programmatore` | `script/prove/scheda-vera-*.sh` (resi generici), `grafica/prove/` | la nostra immagine attuale, in VM con la UHD 770, riproduce lo stesso errore visto sul Chuwi | subito |
| 2-H Compressione Intel in minigbm | 2.4 | `programmatore` | `patch-aosp/` (minigbm), eventuale ritocco alla scelta del driver | nel banco Intel la home compare con il driver Intel in uso; la regressione su AMD, virtio e software resta a SI | dopo 2-G |
| 2-I Canale di diagnosi riparato | 2.2 | `programmatore` | `live/diagnosi/` | si trova perché il tablet non ha raggiunto il server; la prova in QEMU resta a SI | subito, in parallelo a 2-G |

**Passi**:
1. *2-G, verifica preliminare*. Il server non usa lo schermo, quindi si prova a staccare la UHD 770 dal driver i915 e a passarla a una VM a caldo, come per la RX 6800. Prima si controlla che Remotix non la usi; se la usa, ci si ferma e si avvisa l'utente. Se il passaggio a caldo non riesce, il ripiego è un riavvio con la Intel riservata dall'avvio, solo con l'OK dell'utente. Il sudo lo usa solo la sessione principale.
2. *2-G, schermo*. La scelta del driver vuole una scheda con uno schermo collegato. Se nella VM la Intel non vede nessuno schermo, si sceglie con l'utente fra un adattatore HDMI fittizio nella presa del server e una modalità di prova "solo calcolo" (Intel per disegnare, virtio per mostrare). Si sceglie la seconda solo se il banco riproduce comunque l'errore.
3. *2-G, gate di binario*: con l'immagine del tablet di oggi, nel banco Intel ricompaiono l'errore `vkCreateImage` e lo schermo nero. Se non ricompaiono, il banco non serve a questo difetto: ci si ferma e si rivede il piano con l'utente.
4. *2-H*: correzione in minigbm (togliere la compressione CCS su Intel oppure descriverla come il driver se l'aspetta; si decide in base a ciò che si trova nei sorgenti). La correzione deve valere per tutte le Intel Gen12 e successive, non solo per il Chuwi. Gate: home nel banco Intel con `vendor.chuwi.gpu.vulkan=intel`, nessun crash di RenderThread; `check-capitolo-1.sh` e la prova sulla RX 6800 restano a SI.
5. *2-I*: dai registri (`diag.log`, `stato.log`) si trova perché il collegamento col tethering del telefono non è partito; si corregge e si riprova in QEMU.
6. Nuova immagine del tablet, chiavetta riscritta, **seconda sessione sul Chuwi** con `prove/sessione-tablet-1.md` aggiornato.

**Correzione di rotta su 2-H (2026-12-03)**: il codice d'errore era stato decodificato male: è `VK_ERROR_INVALID_EXTERNAL_HANDLE`, non un problema di compressione CCS. Causa: la nostra Mesa, compilata fuori da AOSP, non trova un gralloc che sappia interrogare e ripiega su un gralloc "di ripiego" che restituisce un formato (modifier) sconosciuto. Il driver Vulkan Intel lo rifiuta (`anv_android.c`, `anv_image_init_from_gralloc`). minigbm non c'entra. **Decisione dell'utente: strada B**: nell'immagine entra il modulo gralloc0 di minigbm (`gralloc.minigbm`, nome "CrOS Gralloc"), che Mesa interroga per avere modifier, offset e stride veri di ogni buffer. Vale per tutte le schede e copre anche le Intel recenti. Scartata la strada A (patch a Mesa che accetta il formato sconosciuto e ricava il tiling dal kernel), che non regge su Meteor Lake e successive. Gate di 2-H invariati, più la prova sulla RX 6800, perché il cambiamento tocca tutte le schede.

**Rischi**: il passaggio di una grafica integrata a una VM è più delicato di quello di una scheda dedicata (può servire qualche opzione in più a QEMU, e può non riuscire). Il passo 1 lo verifica prima di investire altro. Se il banco Intel non si riesce a fare, il ripiego è la correzione di minigbm provata con un piccolo programma sul Debian del tablet, che usa la stessa Intel del Chuwi senza riavviare.

**Completamento**: banco Intel funzionante e documentato in `SERVER.md`; gate 2-G, 2-H e 2-I superati; chiavetta nuova pronta. Le fasi 2.2-2.6 si validano poi sul tablet, come previsto.

### Dopo la seconda sessione sul Chuwi (2026-12-03) — approvato

**Esito** (registri della chiavetta in `log/tablet/sessione-2-chiavetta/`): con "dalla chiavetta" si arriva alla home e la grafica va. Difetti: (1) voci "auto" e "in RAM": Android parte ma drm_hwcomposer non trova il pannello e va "headless", resta la console (probabile corsa con i915); (2) schermo sempre verticale e tocco sfasato: il kernel dichiara il pannello "normale", `chuwi-schermo-scelta` non ruota, l'IDC ruota il tocco di 90°; Debian usa `video=DSI-1:panel_orientation=right_side_up`; (3) il touchscreen (porta interna 1-4) si scollega quando c'è l'hub: succede **anche su Debian** (dmesg del 2026-12-03 13:37), quindi è hardware/alimentazione, non correggibile da noi: limite noto, ripiego hub alimentato. Wi-Fi e rotazione automatica: mai sviluppati (fasi 3.1, 3.4).

**Decisione dell'utente (2026-12-03, pomeriggio)**: entro stasera devono funzionare Wi-Fi, Bluetooth, orientamento dello schermo e touchscreen, con supporto **a tutti i dispositivi consumer** (PC fissi, portatili, 2-in-1, tablet). Si anticipano quindi 3.1, 3.2 e 3.4, generiche. Il kernel ha già quasi tutti i driver come moduli (Wi-Fi Intel/Realtek/MediaTek/Atheros/Broadcom, BT USB e UART, touch I2C-HID/Goodix/Silead, sensori IIO e HID sensor hub).

| Binario | Fase | Cartella propria | Contenuto | Prova in isolamento |
|---|---|---|---|---|
| 3-A Wi-Fi | 3.1 | `hal/wifi/` | HAL Wi-Fi, wificond, wpa_supplicant su nl80211, per qualunque driver | QEMU con `mac80211_hwsim`: Android vede una rete e si collega |
| 3-B Bluetooth | 3.2 | `hal/bluetooth/` | HAL Bluetooth sul canale HCI di Linux, per qualunque adattatore (USB, UART) | QEMU con adattatore virtuale (`hci_vhci` o simile): il Bluetooth si accende e cerca dispositivi |
| 3-D Sensori | 3.4 | `hal/sensori/` | HAL sensori su IIO e HID sensor hub (accelerometro, poi luce e giroscopio se ci sono), matrici dalla tabella `60-sensor.hwdb` di systemd | QEMU con accelerometro finto: la rotazione automatica segue l'inclinazione |
| 2-J Schermo e tocco | 2.3, 2.5 | `hal/schermo/`, `kernel/`, `live/` | voce del Chuwi nella tabella dei pannelli ruotati del kernel; pannello verticale "normale" ruotato comunque; tocco interno che segue la rotazione dello schermo per ogni touchscreen (non più IDC per modello); attesa del pannello prima del compositore (voci auto/ram) | QEMU: pannello verticale dritto, tocco allineato nei quattro angoli; voci auto e ram arrivano alla home; `prova-schermo.sh` a SI |

Poi: integrazione in `main`, build unica, `check-capitolo-1.sh`, prove dei quattro binari sull'immagine integrata, immagine `tablet-6` e `prove/sessione-tablet-3.md` (con "mostra tocchi" acceso).

**Rischi**: quattro binari che compilano nello stesso albero AOSP (ognuno copia solo la propria cartella; la coda serializza le build); il Bluetooth via canale HCI può non caricare i firmware di alcuni adattatori; il tempo.

### Dopo la terza sessione sul Chuwi (2026-12-03, sera) — eseguito, immagine tablet-7 pronta

**Esito** (registri della chiavetta, voce "dalla chiavetta", unico avvio registrato; copia in `log/tablet/sessione-3-chiavetta/`): schermo in orizzontale ma fermo; tocco, mouse e tastiera sembrano morti. Dai registri:
- Android ha riconosciuto touchscreen, mouse e tastiera: l'input c'è.
- Il controllo della grafica (`chuwi-gpu-scelta`) ha provato il driver Vulkan Intel: "nessun dispositivo fisico", quindi ripiego software (SwiftShader). Nella seconda sessione, stesso tablet e stessa voce, lo stesso controllo trovava "Intel(R) Graphics (ADL-N)".
- Con il ripiego software su i915 e il pannello ruotato, drm_hwcomposer rifiuta ogni composizione (`presentOrValidate ... BAD_PARAMETER`, 35 volte): l'immagine non si aggiorna più. Ecco perché tutto sembra morto.
- Confronto fra le due immagini (`tablet-5` / `tablet-6`): driver grafici, gralloc, programma di scelta, ueventd e regole SELinux della grafica sono **identici bit per bit**. Cambiano il kernel (voce del pannello ruotato, tre moduli di prova) e i servizi nuovi (Wi-Fi, Bluetooth, sensori). Causa più probabile: una **corsa a tempo**. Il controllo parte a circa 19,9 s, mentre ueventd sta ancora caricando i moduli (fino a 20,6 s) e forse non ha ancora creato `/dev/dri/renderD128`. Il programma guarda solo sysfs, non i nodi di `/dev`. Non è provato: il controllo registra l'esito ma non il motivo.

**Passi** (un binario Sonnet, cartella `grafica/`; poi la cartella `hal/schermo/` solo se serve il passo 3):
1. `gpu_scelta.c`: prima della verifica Vulkan aspetta che esistano i nodi `/dev/dri/cardN` **e** `renderD*` della scheda scelta (attesa limitata, per esempio 10 s). Se la verifica fallisce, riprova un paio di volte. Nel registro scrive cosa ha trovato in `/dev/dri` e il motivo del fallimento.
2. Su una scheda vera (Intel, AMD, NVIDIA) il ripiego software resta possibile, ma diventa ben visibile: `vendor.chuwi.gpu.motivo` e una riga di avviso evidente nel registro della diagnosi.
3. Ripiego software sicuro: in QEMU si riproduce "SwiftShader + pannello con orientamento 3" (kernel con `panel_orientation`). Se il compositore rifiuta come sul tablet, si corregge, perché anche senza accelerazione lo schermo deve aggiornarsi e l'input deve rispondere.
4. Prova della corsa in QEMU: si ritarda apposta la comparsa del nodo render (per esempio caricando i915/virtio-gpu più tardi). La scelta deve aspettare e trovare la scheda.
5. Nuova immagine `tablet-7`, `prove/sessione-tablet-3.md` aggiornato (stessa sequenza), quarta sessione sul Chuwi.

**Rischi**: se la causa non è la corsa, il passo 1 non basta. Il passo 1 però fa comparire il motivo vero nei registri della prossima sessione, e il passo 3 garantisce comunque uno schermo vivo.

**Completamento**: in QEMU la scelta trova la scheda anche con il nodo in ritardo; il ripiego software con pannello ruotato arriva alla home e risponde ai clic; `check-capitolo-1.sh`, `SCHERMO`, `LIVE SCHERMO` a SI sull'immagine nuova.

### Dopo la quarta sessione sul Chuwi (2026-12-03, notte) — in attesa dell'OK

**Esito** (annotazioni dell'utente e registri della chiavetta, un solo avvio registrato; copia in `log/tablet/sessione-4-chiavetta/`): tocco a posto, schermo fluido (grafica vera: `vendor.chuwi.gpu.card=/dev/dri/card1`, nessuna `ATTENZIONE: GRAFICA SOFTWARE`, nessun `BAD_PARAMETER`), rotazione automatica funzionante, tastiera e mouse USB funzionanti, Bluetooth acceso e vede i dispositivi (abbinamento non provato). **Wi-Fi: nessuna rete.**

**Causa del Wi-Fi**: il driver Intel è fatto di due pezzi: `iwlwifi` (base) e il "modo operativo" `iwlmvm` (o `iwlmld`, `iwldvm` per altre schede), che crea davvero `wlan0`. `iwlwifi` si carica, poi chiede al kernel di caricare `iwlmvm` (`request_module`): su Android questa richiesta non funziona (lo stesso problema già visto per `ccm`). Così `iwlmvm` non si carica mai, `wlan0` non esiste e l'HAL risponde `Unknown iface name: wlan0` finché il framework spegne il Wi-Fi. Su Debian, con lo stesso tablet, si vede `op_mode iwlmvm` e firmware `so-a0-hr-b0-89`, che c'è anche nella nostra immagine. In QEMU non era emerso perché la scheda simulata è un modulo solo.

**Passi** (un binario Sonnet, cartelle `kernel/` e `hal/wifi/`):
1. Elenco generico: si cercano nei sorgenti del kernel i driver di rete senza fili (e Bluetooth) che caricano altri moduli con `request_module` (modi operativi Intel, moduli per fornitore di `brcmfmac`, altri se ci sono).
2. Per ciascuno, una riga "carica insieme" (`softdep … post:`) aggiunta da `prepara-per-aosp.sh` a `modules.softdep`: quando ueventd carica `iwlwifi` per la scheda trovata, carica anche i suoi modi operativi. Nessun nome di dispositivo, solo di driver; sulle macchine senza quella scheda non si carica nulla in più.
3. Kernel: `CONFIG_IWLMLD=m` (le schede Intel Wi-Fi 7 recenti lo richiedono al posto di `iwlmvm`). Si decide anche `CONFIG_CRYPTO_CCM`/`CFG80211`, rimasti aperti.
4. Prova in QEMU: nell'immagine, `modprobe` di `iwlwifi` come lo fa ueventd deve portare con sé `iwlmvm`/`iwldvm`/`iwlmld` (senza scheda vera); `WIFI` (scheda simulata) e `CHECK CAPITOLO 1` di nuovo a SI.
5. Immagine `tablet-8`, foglio della quinta sessione: Wi-Fi (reti, collegamento, pagina web) e abbinamento Bluetooth, più un giro rapido sul resto.

**Rischi**: il `modprobe` di Android capisce solo parte della sintassi di `modules.softdep` (oggi stampa già un avviso): va verificato che le righe nuove siano lette. Se poi il firmware non partisse, i registri lo diranno (ora `iwlwifi` non arrivava nemmeno a quel punto).

**Completamento**: punti 4 a SI; sul tablet il Wi-Fi vede le reti e carica una pagina.

### Banco misto: Android in container sul tablet + VM sul server (approvato 2026-12-03, notte)

**Perché**: QEMU non ha nulla dell'hardware del Chuwi; tutti i difetti delle sessioni 1-4 erano legati all'hardware e la VM non poteva vederli. Una prova in QEMU **non vale** come prova dell'hardware.

**Passi**:
1. Correzione del Wi-Fi (sezione sopra), indipendente.
2. **Kernel di Debian con binder** (binario D-K): dalla configurazione del kernel attuale di Debian (procedura di `~/Documenti/INTEL-CAMERA/scripts`: `build-tablet-debug.sh`, `installa-kernel-prova.sh`) si aggiunge solo `CONFIG_ANDROID_BINDER_IPC=y` e `CONFIG_ANDROID_BINDERFS=y` (più quanto serve davvero ad Android in container, elencato e motivato). Compilazione sul server, installazione come voce in più sulla ESP; il kernel attuale e `startup.nsh` restano intatti. L'avvio lo fa l'utente.
3. **Android in container** (binario D-C, cartella `banco/`), per gradi:
   - 3a: senza schermo; grafica Intel vera dal nodo render; si guarda con `scrcpy`. Si provano Mesa ANV, ANGLE, minigbm, sensori, rotazione. Progetti esistenti (redroid e simili) solo come documentazione.
   - 3b: Wi-Fi (scheda passata allo spazio di rete del container) e Bluetooth. **Serve un'altra rete per Debian** (tethering USB o adattatore), altrimenti la sessione resta isolata.
   - 3c, facoltativo: schermo vero con Debian in console (compositore, luminosità).
4. **Regole**: ogni modifica che riguarda l'hardware si prova prima nel container; la VM resta per la non regressione; la chiavetta solo per ciò che il container non copre (avvio, ueventd e caricamento moduli, SELinux, sospensione). `CLAUDE.md` aggiornato: sul tablet anche il container, niente compilazioni.

**Rischi**: l'immagine è fatta per partire da sola su una macchina, non in un container (init, montaggi, proprietà di avvio): il 3a richiederà adattamenti, da tenere fuori dall'immagine della chiavetta o dietro una proprietà. Memoria: Android circa 1 GB a riposo, sul tablet 5 GB liberi + 8 GB di swap.

**Completamento**: 3a con la home visibile in `scrcpy` e `vendor.chuwi.gpu` su Vulkan Intel; 3b con una rete vista e collegata dal container.

### Dopo la settima sessione sul Chuwi (2026-12-04, sera): Wi-Fi lento e Chromium "offline" — in attesa dell'OK

**Sintomi** (riferiti dall'utente, nessun registro): collegamento alla rete di casa riuscito, ma prestazioni scarse; Chromium ogni tanto mostra "offline"; subito dopo il collegamento internet non va. Bluetooth (mouse e tastiera) era acceso nello stesso momento.

**Annotazioni dell'utente (dopo)**: la rete Wi-Fi risultava "a consumo" senza che nessuno l'avesse scelto (nel nostro codice nulla lo imposta: da capire se lo segnala il router o se è un predefinito sbagliato); prova suggerita all'utente: impostarla "non a consumo" e vedere se Chromium va ancora offline. Batteria: icona senza percentuale perché l'impostazione di AOSP è spenta e la live riparte da capo a ogni avvio; proposto di accenderla di serie: l'utente preferisce lasciarla com'è in AOSP (spenta, la sceglie l'utente).

**Ipotesi, dalla più probabile** (nessuna dipende dal browser in sé: Chromium dice "offline" quando Android gli segnala che la rete predefinita è sparita, anche per un istante):
1. *Paese non impostato*: senza telefonia nessuno dice al Wi-Fi in che paese siamo; il kernel resta sul dominio "mondo", in 5 GHz molti canali sono solo in ascolto e la scheda può scegliere male o perdere il collegamento. Collegato al rifiuto SELinux su sysfs `country`, già annotato e mai indagato.
2. *Risparmio energetico della scheda Intel* (`iwlwifi`/`iwlmvm` power save): su Linux con l'AX201 è una causa nota di lentezza e cadute brevi.
3. *Convivenza Wi-Fi/Bluetooth*: stesso chip AX201; mouse e tastiera Bluetooth tengono la radio occupata, soprattutto con la rete a 2,4 GHz.
4. *Validazione della rete*: Android controlla l'accesso a internet (connectivitycheck) e finché non ha finito, o se fallisce, la rete può risultare "senza internet"; insieme all'ora del sistema non ancora sincronizzata (certificati) spiegherebbe il "non parte subito".
5. *Android 17 / sicurezza* (domanda dell'utente): poco probabile. Chromium non ha permessi speciali da chiedere per internet; la nuova autorizzazione di Android 17 per la rete locale riguarda solo gli indirizzi di casa (192.168.x), non i siti.

**Esito dell'analisi (2026-12-04, sera)**, sul registro vero della sessione 5 (`log/tablet/sessione-5-chiavetta/`, rete "SLOW", 2,4 GHz canale 6), verificato a campione: il collegamento **cade ogni 1-2 minuti per perdita dei beacon** (`CTRL-EVENT-BEACON-LOSS`, poi `DISCONNECTED reason=4`, 11:06:57 e 11:08:59) e la rete resta assente circa 20 s, finché la scansione periodica la ritrova: in quei buchi Android non ha rete predefinita ed è lì che Chromium dice "offline". Le altre reti di casa (FRITZ, anche a 5 GHz e con segnale migliore) restano visibili: disturbo sul canale, sospetti Bluetooth (la prima caduta segue di 10 s l'abbinamento), il ricevitore 2,4 GHz e la chiavetta USB 3. **Smentite**: paese (il driver Intel lo imposta da solo a IT entro 1 s, schede con LAR), validazione e ora (validata in circa 4 s, NTP a posto), "a consumo" (quella rete non lo era: la rete metered della sessione 7 era probabilmente un'altra). Il rifiuto SELinux su `country` riguarda il codice paese delle tastiere HID, non il Wi-Fi. Correzioni al codice rinviate a dopo la misura; opzionali e a bassa priorità: overlay `config_wifiUpdateCountryCodeFromScanResultGeneric` per i driver senza LAR, regola SELinux per il layout tastiera.

**Misura con `raccogli-wifi.sh` (2026-12-04, 17:31-17:36, `log/wifi-tablet-2026-12-04-172603/` sul server)**: solo 5 minuti di fase A (l'utente ha confermato l'instabilità a occhio e chiuso). Rete "FAST", 5 GHz canale 36, segnale debole (-74 dBm), Bluetooth acceso senza dispositivi collegati, power save acceso. In 5 minuti: 16 raffiche di `missed beacons`, 2 cadute (`Connection to AP lost` / `reason=4`) con circa 18 s senza rete, ping 1,8% persi e 53 ms medi verso il router; 6 scansioni su 13 rifiutate dal driver (`Scan trigger failed: ret=-22`, con l'opzione 6 GHz co-located). Paese a posto (phy self-managed IT; il globale 00 non conta). La scheda è una **AX101** (una sola antenna), non AX201. **Confronto con Debian sullo stesso tablet**, stesso kernel 7.3, stesso firmware (`so-a0-hr-b0-89`, `iwlmvm`), power save acceso, rete SLOW a 2,4 GHz (-58 dBm): 3 ore con 5 righe di beacon persi e nessuna caduta. Conclusione: non è l'hardware né il firmware, è come Android usa la scheda. Sospetti, in ordine: scansioni frequenti da collegato (con una sola antenna ogni scansione porta la radio fuori canale; la pagina Wi-Fi delle Impostazioni aperta scansiona ogni 10 s), convivenza col Bluetooth acceso, segnale più debole della rete a 5 GHz.

**Passi**:
1. Sul server, in QEMU (scheda simulata), senza tablet: paese e dominio di regolamentazione con cui parte il Wi-Fi, il rifiuto SELinux su `country`, il risparmio energetico di `iwlwifi`, gli indirizzi di validazione e la sincronizzazione dell'ora. Correzioni generiche (nessun valore del Chuwi; il paese si ricava in modo generico, per esempio dal fuso orario/lingua o dalle reti vicine, come fa AOSP).
2. Script sul server `script/prove/raccogli-wifi.sh <IP del tablet>`: durante una sessione sul tablet si collega via adb in rete (già acceso sulle build userdebug, porta 5555) e registra ogni pochi secondi stato del collegamento, velocità, canale e banda, paese, eventi di caduta e logcat di rete e di Chromium, più una misura di velocità con e senza Bluetooth. Così la prossima sessione lascia registri anche con l'avvio normale.
3. Immagine `tablet-11` con le correzioni del punto 1 e foglio della sessione 8, breve e mirato: Wi-Fi con e senza Bluetooth, un'ora di uso, un download grande (gate 3.1), più le prove rimaste (batteria, alimentatore, tasto di accensione, chiavetta USB) e il file di prova di VLC indicato con il percorso.

**Rischi**: se la causa è solo nel chip (convivenza), la correzione sarà un compromesso (impostazioni della convivenza), da discutere con l'utente.

**Completamento**: sul tablet download grande e un'ora di uso senza "offline", con i registri dello script a conferma; gate 3.1 eseguito.

### Dopo l'ottava sessione (2026-12-04): tastiera a schermo e microfono — approvato (fotocamere rinviate al capitolo 5)

Richiesta dell'utente: restano tre punti, tastiera a schermo assente, microfono e fotocamere che non funzionano. Decisione dell'utente: le fotocamere restano al loro capitolo (lavoro pesante), prima tastiera a schermo e microfono. Due binari indipendenti, in parallelo (T e M); ognuno con un `programmatore` Sonnet, prova in QEMU, poi build unica e chiavetta `tablet-12`.

**T — Tastiera a schermo** (fa parte della 4.3; piccolo)
- *Causa trovata* (dal tablet sotto Debian, stesso hardware): il kernel crea sempre `AT Translated Set 2 keyboard` (porta i8042, `serio0`) anche se al tablet non è attaccata nessuna tastiera; Android la conta come tastiera fisica completa e quindi nasconde la tastiera a schermo (LatinIME è nell'immagine). Con la tastiera Bluetooth collegata è il comportamento normale di Android.
- *Correzione generica*: se il firmware dichiara la macchina tablet o convertibile (DMI `chassis_type` 30, 31 o 32; il Chuwi dice 30), la tastiera i8042 non si conta come tastiera fisica (file IDC o proprietà scelta all'avvio dal servizio che già legge l'hardware); in più l'opzione di Android "mostra la tastiera a schermo anche con quella fisica" accesa per predefinito sulle stesse macchine, così con la tastiera Bluetooth si possono avere tutte e due. Sui portatili veri (chassis 9/10) nulla cambia.
- *Prova in QEMU*: macchina con chassis 30 e tastiera PS/2 → tocco su un campo di testo, la tastiera a schermo compare (`dumpsys input_method`: `mInputShown=true`); con chassis 10 → non compare.
- *Gate sul tablet*: tocco sulla barra di Chromium → compare la tastiera; si scrive un indirizzo.

**M — Microfono** (resto della 3.3, solo microfono incorporato e microfono delle cuffie)
- *Situazione*: il microfono incorporato del Chuwi è analogico sul codec Realtek ALC269VC (pin fisso "Internal Mic"), registrazione dalla scheda 0 dispositivo 0; la policy audio lo dichiara già. Probabili cause, da verificare: comandi di registrazione del mixer spenti o a zero all'avvio (`Capture`, `Internal Mic Boost`, sorgente d'ingresso), regola SELinux o permesso, HAL che non apre l'ingresso.
- *Passi*: diagnosi in QEMU con una scheda HDA virtuale che riceve un file audio come ingresso; il servizio dei volumi (`hal/audio/audio_volumi.c`) accende e regola anche i comandi standard di registrazione, senza nomi legati al modello; passaggio automatico al microfono delle cuffie quando si inseriscono (evento "Mic" già presente nel kernel).
- *Prova in QEMU*: registrazione di 5 s da Android che contiene il suono iniettato (non silenzio).
- *Gate sul tablet*: con un'app di registrazione (o una pagina web di prova in Chromium) si registra la voce e la si riascolta.

**F — Fotocamere** (RINVIATO al capitolo 5, decisione dell'utente; appunti per allora) (apertura del capitolo 5, fasi e gate come scritti più sotto)
- *Situazione*: i driver dei sensori sono già nel nostro kernel (binario 5-A); sul Debian del progetto `../INTEL-CAMERA` le due fotocamere funzionano con libcamera (gestore "simple" con ISP software). Manca tutto il lato Android: libcamera recente dentro AOSP (5-B), il ponte verso il servizio fotocamera di Android (5-C, adattato da Raspberry Vanilla), l'HAL per le webcam USB (5-D).
- *Ordine*: 5-B e 5-D subito in parallelo, 5-C dopo 5-B; prova di tutto in QEMU con la fotocamera virtuale del kernel (`vivid`/`vimc`); la pagina di prova 5-E dopo.
- *Gate sul tablet*: quelli della 5.1-5.4 (sensori agganciati, fotogramma da riga di comando, anteprima nell'app Fotocamera di AOSP da tutte e due, webcam USB se disponibile).
- È il lavoro più lungo (più giorni): la chiavetta `tablet-12` può uscire con T e M senza aspettare F.

**Rischi**: la tastiera i8042 potrebbe servire su qualche convertibile con tastiera vera attaccata sulla porta PS/2 (raro: le tastiere staccabili sono quasi sempre USB; e l'opzione "mostra anche con quella fisica" copre il caso); ISP software di libcamera lento sull'N100 alle risoluzioni piene (si parte da 1280x720); libcamera 0.7 da compilare dentro AOSP (meson → Android.bp) è il pezzo più incerto.

**Completamento**: gate T e M eseguiti sul tablet con `tablet-12` e registrati.

### Dopo la decima sessione (2026-12-04, notte): tasti del volume, microfono, Wi-Fi — approvato (notte del 2026-12-04, lavoro in autonomia)

Esito riferito dall'utente con `tablet-14`: tastiera a schermo a posto; **tasti del volume non funzionano più**; **microfono** ancora crepitii, rumore di fondo, voce incomprensibile; **Wi-Fi** di nuovo instabile.

**V — Tasti del volume** (regressione del binario T)
- *Causa misurata* (Debian sul tablet, `evtest`, 2026-12-04): i tasti del volume del Chuwi arrivano dalla tastiera i8042 (`AT Translated Set 2 keyboard`, scancode `ae`/`b0` → `KEY_VOLUMEDOWN`/`KEY_VOLUMEUP`): il firmware li fa passare da lì. Il binario T scollega quella porta sui tablet, e con lei i tasti.
- *Correzione generica*: sui tablet la porta i8042 resta collegata; il servizio `chuwi-tastiera-scelta` (che già decide "tablet sì/no" all'avvio, prima di Android) toglie alla tastiera i8042 tutti i tasti da scrittura (lettere, numeri, ecc.) e lascia solo i tasti di sistema (volume, muto, accensione, luminosità…), con l'interfaccia standard del kernel per cambiare la tabella dei tasti (`EVIOCSKEYCODE`). Android la vede come "tastiera non alfabetica", quindi la tastiera a schermo resta e i tasti del volume funzionano. Nessun codice legato al modello; ripieghi da riga di comando invariati.
- *Prova in QEMU* (`prova-tastiera-schermo.sh`, ampliata): chassis 30 → tastiera a schermo compare e un tasto volume inviato da QEMU cambia il volume; chassis 30 + tastiera USB → tastiera a schermo nascosta; chassis 10/31 → tastiera i8042 completa come prima.

**M2 — Microfono: diagnosi su Android vero**
- *Dato misurato*: su Debian, stesso tablet, stessi livelli di Android (Capture 47/63, Boost 0), registrazione diretta dal dispositivo `hw:0,0` a 48 kHz stereo: pulita (voce fino a -5 dB, fondo -55 dB, nessuna saturazione, canali identici). Hardware e livelli sono quindi giusti: il guasto è nel percorso di Android (livelli che non arrivano davvero, formato o frequenza aperti dall'HAL, interruzioni del flusso che danno crepitii).
- *Passi*: nella prossima sessione, con Android acceso e adb via Wi-Fi dal server (come `raccogli-wifi.sh`), la sessione principale legge lo stato del mixer da Android, registra direttamente dal dispositivo (`tinycap`, salta l'HAL) e poi dall'HAL, e prende i registri dell'audio; confronta le tre cose. Poi correzione, prova in QEMU, chiavetta.

**S — Scatola nera** (proposta dall'utente, approvata): registrazione continua di cosa succede quando Android gira, nelle sole chiavette di sviluppo.
- *Cosa*: kernel e logcat di continuo; ogni 60 s una fotografia di Wi-Fi (collegamento, segnale, scansioni), audio (mixer, flussi, interruzioni), ingressi, batteria e temperatura; tutto con data e ora, sulla partizione `chuwi-log` della chiavetta (mai sul disco del tablet), con un tetto di spazio e cancellazione dei dati più vecchi.
- *Segnalibro*: un riquadro nelle impostazioni rapide. Al tocco segna il momento, fa una fotografia completa, registra 10 s di microfono passando dall'HAL di Android e poi 10 s direttamente dal dispositivo (`tinycap`), con avvisi "parla ora".
- *Lettura*: dopo la sessione, da Debian sul tablet, uno script copia la partizione nel progetto e sul server.
- *Accesa* per predefinito nelle chiavette di sviluppo (variabile di prodotto), spenta nelle immagini definitive; nasce dal canale di diagnosi esistente (2-C), che resta com'è.
- *Prova in QEMU*: avvio della live con la partizione, uso, segnalibro da comando, spegnimento; sulla partizione ci sono kernel, logcat, fotografie periodiche, segnalibro con due registrazioni non mute (ingresso audio iniettato come in `prova-microfono.sh`), SELinux enforcing senza nuovi rifiuti.

**W — Wi-Fi**: nella stessa sessione `raccogli-wifi.sh` (fase A, com'è), per vedere cosa è cambiato rispetto alla nona sessione (scansioni, cadute).

**Ordine**: V e S in parallelo (due `programmatore`), prove in QEMU, build unica, chiavetta `tablet-15` scritta nella notte; poi sessione sul tablet: uso normale, voce registrata, segnalibro quando Wi-Fi o microfono fanno i capricci; poi lettura della scatola nera e correzioni di M2 e W.

**Rischi**: alcuni tablet potrebbero mandare tasti utili diversi dal volume sulla i8042 (si tengono tutti quelli "di sistema", non solo il volume); se Android contasse ancora la i8042 come tastiera fisica, ripiego: un file di disposizione dei tasti caricato solo sui tablet.

**Completamento**: tasti del volume e tastiera a schermo funzionanti insieme sul tablet; dati del microfono e del Wi-Fi raccolti e letti.

### Dopo l'undicesima sessione (2026-12-05): microfono, binario M3 — fatto, in attesa del gate sul tablet

Esito riferito dall'utente con `tablet-15`: tasti del volume a posto; tastiera a schermo a posto (con l'hub USB staccato il tablet si comporta da tablet); **microfono** ancora inutilizzabile.

**Causa misurata** (scatola nera `log/scatola-nera-20261205-0618/`, registrazione da Chromium alle 05:13:20-05:14:00): livelli del mixer giusti (Capture 47, Boost 0, gli stessi che su Debian danno voce pulita). Il guasto è nell'HAL audio di AOSP (`hardware/interfaces/audio/aidl/default`, `StreamPrimary` + `StreamAlsaMonoPipe`), pensato per l'emulatore:
- `StreamPrimary::transfer` regola il ritmo con l'orologio della CPU e, quando resta indietro, salta un trasferimento e consegna 4096 frame (85 ms) di silenzio invece dei dati ("workaround for the emulator", b/302587331);
- `StreamAlsaMonoPipe` legge dalla scheda con un thread che chiede l'intero buffer ALSA (4096 frame) in un colpo solo e lo versa in un tubo grande quanto quel buffer; chi consuma prende quel che c'è e riempie il resto di silenzio.
- Effetto misurato: 62 buchi di silenzio da 4096 frame in 40 s ("incomplete data received, inserting 4096 frames of silence"), e la scheda in overrun (lettore 40 640 frame indietro su un buffer di 4096). Voce spezzettata, crepitii: il sintomo riferito.
- La prova in QEMU passava perché misurava frequenza e finestre con segnale, non i buchi.

**Correzione** (patch AOSP nuova, `patch-aosp/audio/`, generica: vale per ogni scheda ALSA vera):
1. Per l'ingresso su scheda vera, `StreamPrimary` legge direttamente dalla scheda in modo bloccante (come `StreamAlsa::transfer`): il ritmo lo dà l'hardware, niente orologio della CPU, niente trasferimenti saltati, niente tubo. L'uscita resta com'è (funziona).
2. Il comportamento originale resta per l'emulatore (scheda simulata / stub invariati).
3. Se serve, buffer ALSA d'ingresso con più periodi (almeno 4 × periodo, mai l'intero buffer letto in un colpo).

**Prova in QEMU** (`prova-microfono.sh`, ampliata): oltre al tono, nessun buco: nella registrazione nessuna sequenza di zeri più lunga di 5 ms dentro il tono, e nel logcat nessun "inserting … frames of silence" né "skipping transfer" per l'ingresso. Prima della correzione la prova nuova deve fallire (verifica che misuri davvero), dopo deve passare; `AUDIO: SI` invariata.

**Rischi**: la lettura bloccante tiene occupato il thread del flusso (è il modello normale degli HAL veri); se la scheda si blocca, `proxy_read_with_retries` ritorna con errore e si consegna silenzio con un avviso. In QEMU il ritmo della scheda HDA virtuale potrebbe essere irregolare: se la prova nuova fallisce per il banco e non per l'HAL, lo si dichiara.

**Completamento**: prova in QEMU a SI con il criterio nuovo, build, chiavetta `tablet-16`; gate dell'utente: voce registrata e riascoltata comprensibile, senza crepitii.

**Esito** (commit 186fa16, patch `patch-aosp/audio/0001-hal-audio-ingresso-alsa-lettura-diretta.patch`, rivista e approvata dalla sessione principale): ingresso letto in modo bloccante dalla scheda, buffer ALSA d'ingresso 8×1024 invece di 4×1024, uscita e stub invariati. Prova nuova PRIMA con `tablet-15`: `MICROFONO: NO` (11 buchi da 85 ms, 12 "inserting … silence", `log/prova-microfono-m3-prima.out`); DOPO: `MICROFONO: SI` (0 buchi, 0 messaggi, tono 880 Hz, 50/50 finestre, `log/prova-microfono-m3-dopo.out`); `AUDIO: SI` (`log/prova-audio-m3.out`); nessun nuovo rifiuto SELinux; build `log/compila-2026-12-05-0627.log`. Chiavetta `tablet-16`: `PREPARA TABLET: SI` (`LIVE`, `LIVE SCHERMO`, `SOFTDEP`, `BLUETOOTH` a SI, `log/prepara-tablet-2026-12-05-0633.log`), sha256 `d90d5003…39c7`, scritta (`CHIAVETTA: SI`, 06:54). Nota: `coda-build.sh` vuole il percorso assoluto dello script.

### Dopo la dodicesima sessione (2026-12-05): microfono, binario M4 — approvato (2026-12-05, "procedi"), in corso

Esito riferito dall'utente con `tablet-16`: "la voce adesso si intuisce, ma è spezzettata da micro-interruzioni" (nota vocale di WhatsApp Web registrata da Chromium, `log/m4/voce-0709.mpeg` sul server). M3 ha funzionato a metà: rispetto a prima la voce c'è.

**Cosa dicono i registri** (scatola nera `log/scatola-nera-20261205-0721/`, registrazioni di Chromium alle 06:05:45-06:05:55 e 06:06:59-06:07:06):
- L'HAL ora consegna l'ingresso senza buchi: 442 368 frame in 9,26 s (≈ 48 000 al secondo), nessun "inserting … silence", nessun "read failed".
- Chromium registra come per una chiamata (modo `IN_COMMUNICATION`, sorgente "comunicazione vocale"): Android vi aggancia la cancellazione d'eco e la soppressione del rumore **software** di AOSP (effetti `Acoustic Echo Canceler` e `Noise Suppression`, sessioni 561 e 601), e sopra c'è l'elaborazione di Chromium. Quando la piattaforma offre la cancellazione d'eco, Chromium usa quella e non la sua.
- L'HAL consegna i dati a blocchi grandi (4096 frame, 85 ms) e senza posizione dell'hardware (`hardware: Position{frames: -1}`): l'elaborazione della voce lavora a passi di 10 ms e stima i ritardi dai tempi.
- Nella registrazione non ci sono buchi di silenzio netti come prima: ci sono cali brevi e irregolari, tipici di un soppressore di rumore o d'eco che "taglia" la voce.
- Ipotesi principale: le micro-interruzioni nascono dall'elaborazione della voce (effetti software di AOSP, poco adatti, e/o blocchi da 85 ms), non dal microfono né dall'HAL. Da verificare con una misura, non da dare per buona.

**Passi**
1. Segnalibro della scatola nera: alle due registrazioni attuali (diretta dalla scheda e HAL con sorgente "microfono") se ne aggiunge una terza con sorgente "comunicazione vocale", come fanno i browser. Un tocco, tre file confrontabili.
2. Prova in QEMU con **voce vera** (non più un tono): una frase registrata iniettata nella scheda audio virtuale; si registra con le tre vie e si misura quanto ogni registrazione segue l'originale (cali brevi dentro il parlato). Prima della correzione la via "comunicazione vocale" deve risultare peggiore delle altre (la prova misura davvero); se in QEMU non si riproduce, lo si dichiara e si decide sul tablet.
3. Correzione, generica, nell'ordine e solo quanto basta: (a) togliere dall'immagine gli effetti software di cancellazione d'eco e soppressione del rumore di AOSP, così Chromium usa la sua elaborazione (la stessa di Chrome su PC); (b) se non basta, blocchi d'ingresso più piccoli (circa 20 ms) e posizione dell'hardware riportata dall'HAL.
4. Build, chiavetta `tablet-17`.

**Rischi**: senza cancellazione d'eco della piattaforma, un'app che non ha la sua (non i browser) in vivavoce potrebbe sentire eco; blocchi più piccoli significano più risvegli del processore (trascurabile).

**Completamento**: prova in QEMU a SI (la via "comunicazione vocale" segue l'originale come la via "microfono"; `AUDIO: SI` e `MICROFONO: SI` invariate); gate dell'utente con `tablet-17`: un tocco sul Segnalibro dicendo una frase, poi una nota vocale da WhatsApp Web, riascoltata comprensibile e senza interruzioni.

**Esito** (commit 0b25a7e, rivisto e approvato dalla sessione principale): Segnalibro con terza registrazione `app-comunicazione.wav` (VOICE_COMMUNICATION in MODE_IN_COMMUNICATION, modo ripristinato in `finally`); nuova prova `script/prove/prova-microfono-voce.sh` (frase sintetizzata con flite, suonata in tempo reale sulla scheda Loopback del server, `snd-aloop`, e registrata da QEMU; il file letto dal plugin ALSA non regge il parlato). PRIMA (immagine M3): **il difetto non si riproduce in QEMU** (vie dir/mic/com tutte con correlazione 0,99 e 0 cali, anche con rumore forte; `log/prova-voce-m4-prima*.out`); comparso però un rifiuto SELinux (`hal_audio_default` → `hal_audio_default`, binder) solo sulla via com con gli effetti. Correzione (a) applicata comunque: `device/audio_effects_config.xml` = copia AOSP senza AEC/NS e con `<preprocess>` vuoto, al posto di `audio_effects.mk`. DOPO: `MICROFONO VOCE: SI` (nessun AEC/NS offerto né agganciato, rifiuto SELinux sparito), `MICROFONO: SI`, `AUDIO: SI`, `PROVA SCATOLA NERA: SI`; build `log/compila-2026-12-05-0759.log`; `tablet-17`: `PREPARA TABLET: SI` (`log/prepara-tablet-2026-12-05-0811.log`). La (b) non fatta: se `tablet-17` non basta, la si decide confrontando sul tablet i tre file del Segnalibro.

### Dopo la tredicesima sessione (2026-12-05): microfono nel browser, binario M5 — approvato (2026-12-05, "ok"), fatto, in attesa del gate sul tablet

Esito con `tablet-17` (Segnalibro letto in `log/scatola-nera-20261205-0924/`, nota `log/m4/voce-0933.ogg`): le tre registrazioni del Segnalibro (diretta, "microfono", "comunicazione vocale") **si sentono bene** all'ascolto dell'utente; la nota di WhatsApp Web **no**. Misure: nessun buco in nessuna; nella nota il fondo fra le parole è schiacciato a zero (rms 10 contro 130 della diretta) e la voce ha un livello quasi costante, segni di un'elaborazione aggressiva. Il microfono e Android sono a posto: il guasto è nel tratto Chromium (elaborazione WebRTC: cancellazione dell'eco, riduzione del rumore, controllo automatico del volume) o WhatsApp.

- *Ipotesi*: tolti in M4 gli effetti di AOSP, Chromium usa la propria elaborazione software; il colpo saturato del microfono digitale all'apertura e il fischio a 20 kHz nel silenzio (presenti anche su Debian) possono mandarla fuori strada. Da misurare, non da dare per buona.

**Passi**
1. Pagina di prova nostra (in `script/prove/`), aperta in Chromium dentro Android: registra in contemporanea la stessa voce con elaborazione accesa (come WhatsApp) e spenta, e prova ciascuno dei tre effetti da solo; i file tornano al server. Prova automatica in QEMU con la voce vera iniettata come in `prova-microfono-voce.sh` → `MICROFONO BROWSER: SI/NO`. Prima del rimedio deve riprodurre il difetto (se non lo riproduce, lo si dice e si passa alla pagina sul tablet).
2. Rimedio secondo la misura, generico: togliere all'apertura il colpo iniziale e filtrare il fischio oltre l'udibile nell'HAL, oppure regolare l'elaborazione di Chromium dalla configurazione di sistema; scelta motivata dal programmatore.
3. Build, chiavetta `tablet-18`; la pagina di prova resta nell'immagine per il gate sul tablet.

**Rischi**: in QEMU il difetto potrebbe non comparire (successo con M4); in quel caso decide la pagina usata sul tablet, un tocco e un ascolto.

**Completamento**: `MICROFONO BROWSER: SI`, `MICROFONO VOCE`, `MICROFONO`, `AUDIO` a SI; gate dell'utente con `tablet-18`: nota vocale da WhatsApp Web comprensibile.

**Esito** (rivisto e approvato dalla sessione principale): passo 1, `prova-microfono-browser.sh` riproduce il difetto in QEMU (`log/prova-microfono-browser-completa.out`): la NS da sola toglie 15-18 dB di fondo (comportamento normale di WebRTC, ora solo informativo nel verdetto); il guasto vero è il colpo del microfono digitale acceso a freddo (164-328 ms saturi più coda di continua): con tutta l'elaborazione accesa la catena crolla (corr 0,02, 14-19 cali, guadagno ±17 dB). Fischio a 20 kHz innocuo. Su Debian non succede perché il microfono resta acceso fra una registrazione e l'altra. Passo 2: filtro d'apertura nell'HAL (`InputOpenFilter.h` nella patch 0001: passa-alto 20 Hz sempre attivo, silenzio finché dura il colpo, al massimo 1 s, poi dissolvenza 20 ms); `FILTRO APERTURA: SI` fuori linea sui WAV veri; `MICROFONO`, `MICROFONO VOCE`, `AUDIO` a SI; `MICROFONO BROWSER` SI per sint, sint-colpo, reale, reale-lp, NO atteso per reale-colpo (colpo iniettato a flusso aperto, non all'apertura); voce con colpo all'inizio passata nel filtro: il crollo sparisce (corr 0,974, restano 9 cali brevi da NS). Build `log/compila-2026-12-05-1102.log`; `tablet-18`: `PREPARA TABLET: SI` (`log/prepara-tablet-2026-12-05-1117.log`), sha256 `08229731…2a90`, scritta (`CHIAVETTA: SI`, 13:03). Pagina di prova apribile da file sul tablet: non provata (Chromium non apre `file://` da intent).

### Dopo la quattordicesima sessione (2026-12-05): microfono nel browser, binario M6 — passo 1 smentito, piano rivisto approvato (2026-12-05, "ok"), in corso

Esito con `tablet-18` (scatola nera `log/scatola-nera-20261205-1315/`, due registrazioni dal sito Online Voice Recorder in Chromium, 12:11:48-12:11:59 e 12:12:55-12:13:02 UTC): voce con **micro-interruzioni** ("stuttering", pezzi di voce che mancano) e all'inizio **5-6 s in cui la voce sembra non arrivare**. Le registrazioni del Segnalibro (AudioRecord diretto) erano pulite già con `tablet-17`.

**Cosa dicono i registri**:
- Il **filtro d'apertura di M5 non è mai intervenuto** sul tablet (nessuna riga "colpo d'apertura"): il colpo era stato iniettato da noi in QEMU, sul tablet non c'è o non viene riconosciuto. M5 non ha toccato la causa.
- Il microfono parte subito (HAL avviato 2 s dopo la richiesta della pagina) e consegna dati a ritmo giusto (532480 frame in 11 s): il vuoto iniziale non nasce in Android.
- **Orario di cattura sbagliato**: Chromium avvisa "Large audio delay, capture delay: 156281 ms", pari al tempo dall'accensione (lo stesso avviso c'è nelle prove M5 in QEMU). In Chromium (`media/audio/android/aaudio_stream_wrapper.cc:722-745`) se `AAudioStream_getTimestamp` fallisce l'orario di cattura diventa zero per **ogni** blocco: tutta la catena (elaborazione WebRTC, MediaRecorder) riceve blocchi con lo stesso orario. Lato HAL: il nostro `StreamPrimary::refinePosition` è quello dell'emulatore (vuoto) e la posizione "hardware" resta -1, mentre l'HAL ALSA di AOSP (`alsa/StreamAlsaBase.cpp:68-80`) la legge dalla scheda con `proxy_get_capture_position`.
- **Blocchi grandi**: Chromium chiede blocchi di 960 frame (20 ms), AAudio passa dalla via "legacy" con blocchi di 4096 frame (85 ms), dettati dalla dimensione del buffer d'ingresso del nostro HAL (4096 frame).

**Passi**:
1. Capire con precisione (sorgenti AOSP, AudioFlinger → AudioRecord → AAudio legacy) perché `AAudioStream_getTimestamp` fallisce in ingresso, e correggere l'HAL in modo generico: per la via ALSA diretta, posizione di cattura letta dalla scheda come fa `StreamAlsaBase` (l'emulatore resta com'è). Prova in QEMU: l'avviso "Large audio delay" sparisce e il ritardo di cattura riportato è plausibile (sotto 200 ms); `prova-microfono-browser.sh` conta i cali prima e dopo.
2. Solo se restano cali: buffer d'ingresso dell'HAL più piccolo (circa 20 ms), la vecchia opzione (b) di M4.
3. Filtro d'apertura di M5: resta (innocuo, passa-alto utile), ma si annota che sul tablet non è mai scattato.
4. Pagina di prova sul tablet senza ricompilare, per la prossima sessione: dal server `adb connect <IP del tablet>` e `adb reverse` della porta di `server.py`, così Chromium apre la pagina da `localhost` (contesto sicuro per il microfono) e i file tornano al server; registra la stessa voce senza trattamento, con ciascuno dei tre e con tutto acceso.
5. Build, prove `MICROFONO`, `MICROFONO VOCE`, `MICROFONO BROWSER`, `AUDIO`, chiavetta `tablet-19`.

**Rischi**: l'orario sbagliato potrebbe non essere la causa delle interruzioni (in QEMU le prove M5 erano quasi buone con lo stesso avviso); per questo il passo 4 misura sul tablet vero. Blocchi più piccoli: più risvegli del processore (trascurabile).

**Completamento**: in QEMU nessun "Large audio delay", prove a SI, cali non peggiori di prima; gate dell'utente con `tablet-19`: registrazione da Online Voice Recorder senza interruzioni e senza vuoto iniziale.

**Passo 1 smentito** (programmatore, verificato dalla sessione principale sul logcat): l'orario zero riguarda solo i primi 8 blocchi di ogni registrazione (tutti nello stesso millisecondo d'apertura, 12:11:48.264-.267 e 12:12:55.450-.454); è un transitorio di AAudio legacy (`AudioStreamRecord.cpp:506-519`: `getTimestamp` dà errore finché lo stato è STARTING, che diventa STARTED in `processCommands()` dopo la prima callback). A regime l'orario è valido: posizione "observable" dell'HAL (`Stream.cpp:178-182` → `StreamHalAidl.cpp:1513` → `Threads.cpp:8845-8860`); sonda in QEMU `AudioRecord.getTimestamp` rc=0 sempre, ritardo 0,2-0,5 ms (`/media/CHUWI-ANDROID/lavoro/tsprobe/`). Non è la causa. Base QEMU su `tablet-18`: `MICROFONO BROWSER: SI`, difetto non riprodotto (`log/prova-microfono-browser-m6-prima.out`).

**Piano rivisto** (passi 1 e 3 vecchi cadono):
- A. Script della pagina di prova sul tablet (vecchio passo 4): parte sul server prima della sessione, trova da solo il tablet in rete (logica di `raccogli-wifi.sh`), apre la pagina in Chromium via adb, raccoglie i file e li confronta.
- B. In parallelo: buffer d'ingresso dell'HAL a circa 20 ms (vecchio passo 2: oggi la voce arriva a raffiche da 85 ms), in una patch audio nuova; prove in QEMU senza regressioni; chiavetta `tablet-19`.
- C. Sessione sul tablet con `tablet-19`: registrazione da Online Voice Recorder (gate) e pagina di prova. Se il difetto resta, la pagina dice in quale trattamento nasce e si decide il passo successivo sui dati veri.

**Esito A e B** (rivisti e approvati dalla sessione principale, 2026-12-05):
- A: `script/prove/pagina-microfono-tablet.sh` (sul server, prima di avviare il tablet: lo trova in rete, solo dispositivi chuwiandroid, apre la pagina `guida=1` in Chromium via `adb reverse`, raccoglie i file, `confronta.py --senza-originale` → righe `SINTESI:`; ultima riga `PAGINA MICROFONO TABLET: SI/NO`, SI = procedura completa, non audio buono). Varianti in sequenza (`seq`, ~66 s di voce): nulla, aec, ns, agc, tutto, ovr (MediaRecorder come Online Voice Recorder). Prova in QEMU `script/prove/prova-pagina-microfono-qemu.sh` → `PAGINA MICROFONO QEMU: SI` (`log/prova-pagina-microfono-qemu-2.out`). Al primo uso Chromium può chiedere "Consenti".
- B: causa del 4096 = `ModulePrimary::getNominalLatencyMs` di AOSP (85 ms per il dispositivo virtuale → 4080 → 4096). Patch `patch-aosp/audio/0002-hal-audio-ingresso-buffer-20ms.patch`: ingresso non MMAP a 20 ms (1024 frame a 48 kHz; emulatore con `simulate_input` invariato), geometria ALSA invariata (periodi 1024 × 8, come Debian; periodo 256 provato e scartato: `read failed`). Blocchi a Chromium 4096 → 1024. `MICROFONO`, `MICROFONO VOCE`, `AUDIO` a SI, `MICROFONO BROWSER` come la base (NO atteso solo per reale-colpo). Build `log/compila-2026-12-05-1411.log`; `tablet-19`: `PREPARA TABLET: SI` (`log/prepara-tablet-2026-12-05-1428.log`), sha256 `36943f1c…da68`, scritta (`CHIAVETTA: SI`, 16:37).
- C, prima parte (sessione quindicesima, 2026-12-05 16:43-16:46, `tablet-19`): solo la pagina di prova, aperta dallo script appena il tablet è entrato in rete; Online Voice Recorder non provato. `PAGINA MICROFONO TABLET: SI` (`log/pagina-microfono-tablet-2026-12-05-163119.log` sul server; file anche in `log/pagina-microfono-tablet19/` sul tablet): 0 cali in tutte le varianti, voce/fondo 18-51 dB, blocchi 480/4096, zeri iniziali 619 ms solo in `nulla` (≤ 11 ms nelle altre), MediaRecorder +0 cali. "Large audio delay" ancora presente, solo all'apertura di ogni flusso (transitorio noto). Scatola nera `log/scatola-nera-20261205-1648/`. Ascolto dell'utente delle sei registrazioni (2026-12-05): "Si sentono bene!". **Manca il gate**: Online Voice Recorder ascoltato dall'utente, in una nuova sessione con `tablet-19` senza script in attesa.
- C, gate (sessione sedicesima, 2026-12-05 16:52-16:54, `tablet-19`): **NON superato**. Online Voice Recorder: "stessi problemi" (micro-interruzioni e vuoto iniziale). Scatola nera `log/scatola-nera-20261205-1655/avvio-0002-…`: registrazione 15:53:48,8-15:53:55,9 UTC, poi riascolto 15:53:56-15:54:06. **Differenza trovata rispetto alla pagina di prova (pulita)**: durante la registrazione il sito tiene aperta anche un'**uscita audio** sull'altoparlante (Chromium: prima un flusso MMAP chiuso subito, poi AAudio legacy, burst 960, 15:53:48,923, verosimilmente la Web Audio del visualizzatore); nella pagina di prova nessuna uscita era aperta. Filtro d'apertura scattato (618 ms), "Large audio delay" solo all'apertura. Ipotesi da misurare: cattura e riproduzione insieme sulla stessa scheda (o l'AEC di Chromium con un'uscita vera) generano le interruzioni.
  L'utente conferma anche il vuoto iniziale fra il tocco su "rec" e l'arrivo della voce. Tempi dai registri: tocco 15:53:48,709, microfono avviato 48,780, voce vera da ~49,40 (dopo i 618 ms del filtro d'apertura): Android consegna in ~0,7 s, quindi i secondi mancanti si perdono dopo, in Chromium. Ipotesi principale: con un'uscita aperta la cancellazione dell'eco di WebRTC lavora davvero e, con il ritardo di cattura assurdo dei primi blocchi ("Large audio delay" 121 s), stima male l'eco e sopprime la voce, prima del tutto e poi a tratti.


### Dopo la sedicesima sessione (2026-12-05): microfono nel browser, binario M7 — approvato (2026-12-05, "si"), in corso

Dati: esito C del gate in M6 qui sopra (uscita audio aperta dal sito durante la registrazione; Android consegna la voce in ~0,7 s, il vuoto nasce in Chromium).

**Passi**
1. Pagina di prova (`script/prove/microfono-browser/`, `prova-pagina-microfono-qemu.sh`, `pagina-microfono-tablet.sh`): nuove varianti con un'uscita audio aperta durante la registrazione, come Online Voice Recorder (Web Audio verso l'altoparlante: silenzio e suono basso), con e senza cancellazione dell'eco; misure in più: istante d'arrivo della voce rispetto all'avvio, cali, attenuazione nel tempo. Prova in QEMU prima di ogni correzione: deve dire se il difetto si riproduce.
2. Primo orario di cattura: oggi i primi blocchi di ogni registrazione arrivano a Chromium con orario zero (AAudio legacy, `getTimestamp` in errore finché lo stato è STARTING) → "Large audio delay" di 100+ s. Correzione generica (patch AOSP motivata dal programmatore, nel punto più basso possibile) perché l'orario sia valido dal primo blocco; prova: nessun "Large audio delay" in QEMU.
3. Se al passo 1 il difetto si riproduce, verificare che la correzione 2 lo tolga; se non basta, cercarne la causa sui dati della pagina e fermarsi a riferire prima di altre correzioni.
4. Build, prove `MICROFONO`, `MICROFONO VOCE`, `MICROFONO BROWSER`, `AUDIO`, `PAGINA MICROFONO QEMU`, chiavetta `tablet-20`.

**Rischi**: in QEMU il difetto potrebbe non comparire (l'uscita è virtuale); allora decide la pagina sul tablet, lanciata solo dopo le prove a mano dell'utente e al suo via. La patch ad AAudio tocca il framework audio: prove di uscita (`AUDIO`) obbligatorie.

**Completamento**: prove a SI, nessun "Large audio delay" in QEMU; gate dell'utente con `tablet-20`: registrazione da Online Voice Recorder senza interruzioni e senza vuoto iniziale.

**Esito** (programmatore, 2026-12-05 17:00-17:40; da rivedere dalla sessione principale):
- Passo 1, pagina di prova. Nuove varianti `<base>-sil` (AudioContext con oscillatore a gain zero verso l'altoparlante), `<base>-bas` (suono a 440 Hz, ampiezza 0,03) e `<base>-vis` (come sil, più il microfono nello stesso AudioContext con un AnalyserNode letto 20 volte al secondo, come un visualizzatore dell'onda), con base tutto, nulla, aec, ns, agc, ovr (`ovr-*` hanno anche il MediaRecorder). `confronta.py --senza-originale` stampa per ogni file "voce a" (istante d'arrivo), livello della voce per secondo, attenuazione dei primi 3 s e deriva (mediane) e una SINTESI "USCITA APERTA" contro la base senza uscita; `pagina-microfono-tablet.sh` conta nel logcat le righe "Large audio delay" (e quelle oltre 10 s) e i flussi AAudio d'uscita; `prova-pagina-microfono-qemu.sh --senza-ritardo-anomalo` dà NO se ce n'è una oltre 10 s; `confronta.py` e `prova-microfono-browser.sh` accettano `--varianti` (le varianti con uscita si stampano con il profilo di guadagno, non entrano nel verdetto).
- **Prova PRIMA della correzione (build `tablet-19`, QEMU): il difetto NON si riproduce.** `log/prova-pagina-uscita-qemu-prima.out` e `...-prima-vis.out` (dati sul server `log/pagina-microfono-tablet-2026-12-05-170413/`, `...-170825/`; copie in `log/m7/`): con uscita aperta (silenzio, suono basso, visualizzatore), con e senza AEC, cali entro ±2 della base (rumore della misura: la base stessa ne dà 4-6 in 8 s di voce), voce in arrivo entro 1 s in tutte (0,03-0,85 s, differenze dovute alla fase della frase iniettata), livello della voce uguale (±0,3 dB), nessun ritardo. Una sola anomalia, `tutto-sil` con attenuazione dei primi 3 s di -7/-10 dB (due serie su due), poi risultata un effetto di fase della frase iniettata: con la misura allineata all'originale (`prova-microfono-browser.sh --varianti tutto,nulla,tutto-sil,tutto-bas,tutto-vis,nulla-sil,ovr-sil`, `log/m7-uscita-voce-dopo.out`) il guadagno per secondo è +3 dB costante in tutte le varianti con AEC, con e senza uscita. In QEMU il suono dell'uscita non rientra nel microfono (uscita su "null"): resta non misurato l'eco vero; decide il tablet. Prima della correzione ogni apertura con elaborazione WebRTC (tutto, ovr, anche senza uscita) dava due righe "Large audio delay" da 43 a 135 s (12 righe in 6 aperture), primo orario dei campioni di Chromium negativo (-29,8 s).
- Passo 2, correzione: `patch-aosp/audio/0003-aaudio-legacy-registrazione-orario-dal-primo-blocco.patch` (frameworks/av, `AudioStreamLegacy::onMoreData` per AudioRecord). Causa: in AAudio legacy lo stato passa da STARTING a STARTED in `AudioStreamRecord::processCommands()`, chiamata solo DOPO la callback dei dati; `AudioStreamRecord::getTimestamp` accetta solo STARTED, quindi durante la callback del primo buffer dà `AAUDIO_ERROR_INVALID_STATE` e Chromium usa l'orario zero. Punto scelto: la macchina a stati di AAudio legacy, cioè dove nasce l'errore (AudioRecord, AudioFlinger e HAL pubblicano un orario valido); fix = una chiamata a `processCommands()` anche prima della callback (il buffer contiene già dati, la posizione è positiva, lo stato diventa STARTED); alternative scartate (getTimestamp che accetta STARTING; AudioFlinger; Chromium) motivate nell'intestazione della patch. Nessun orario inventato.
- Passo 3: il difetto non si riproduceva, quindi niente da verificare oltre al passo 2: dopo la correzione `log/prova-pagina-uscita-qemu-dopo.out` (12 varianti, 9 con elaborazione, sec 12, `--senza-ritardo-anomalo`): **0 righe "Large audio delay"**, primo orario dei campioni valido (es. 13,5 s, 26,5 s, 105,0 s contro -29,8 s di prima), `PAGINA MICROFONO QEMU: SI`. Non c'è un'attenuazione o un cambio di cali che dipenda dalla correzione. Il vuoto iniziale e le interruzioni di Online Voice Recorder restano quindi NON spiegati dai dati di QEMU: il gate con `tablet-20` dirà se togliere l'orario sbagliato basta.
- Passo 4: build `log/compila-2026-12-05-1710.log` (FINITO OK, 26 s: solo libaaudio e immagini). Prove: `MICROFONO: SI` (`log/m7-prova-microfono.out`), `MICROFONO VOCE: SI` (mic corr 0,993, com 0,990, 0 cali; `log/m7-prova-microfono-voce.out`), `MICROFONO BROWSER: SI` (`--voci sint,reale` come in M6; `log/m7-prova-microfono-browser.out`; una prima partenza era fallita per un ffmpeg del Loopback ancora in chiusura, rilanciata), `AUDIO: SI` (`log/m7-prova-audio.out`), `PAGINA MICROFONO QEMU: SI`. Ripetizioni di controllo di `tutto-vis` e `ovr-vis` con voce reale (`log/m7-vis-ripetuta-1.out`, `-2.out`): una serie con 4 cali e 3,9% di perdite in `tutto-vis` nel primo giro (`log/m7-uscita-voce-dopo.out`) non si è ripetuta (0 cali in due serie); `ovr-vis` 3 cali in una serie su due (stessa variabilità di `ns` già vista in M6).
- Chiavetta: `script/prepara-tablet.sh tablet-20` → `PREPARA TABLET: SI` (`log/prepara-tablet-2026-12-05-1730.log` sul server; `LIVE`, `LIVE SCHERMO`, `SOFTDEP`, `BLUETOOTH` a SI), sha256 `live.img` `f1cba451ed3b509f4689bb511adfdd490ebf65d59e86588bdde66af05fe1a68f` (`lavoro/tablet-20/live.img.sha256`). NON scritta sulla chiavetta; nessuno script ha agganciato il tablet.
- Per la sessione sul tablet: la pagina con uscita si lancia con `pagina-microfono-tablet.sh --varianti tutto,tutto-sil,tutto-bas,tutto-vis,ovr,ovr-sil,ovr-vis` (oltre alle varianti di sempre); il registro stampa le righe "Large audio delay" e i flussi d'uscita aperti.

Revisione della sessione principale (2026-12-05): patch 0003 e prove controllate, approvato. `tablet-20` scritta sulla chiavetta (`CHIAVETTA: SI`, 17:50). **Gate in attesa**: Online Voice Recorder con `tablet-20`, prove a mano dell'utente prima di qualunque script.

**Gate con `tablet-20` (diciassettesima sessione, 2026-12-05 17:55-17:57 locali): NON superato** ("sempre male"). Scatola nera `log/scatola-nera-20261205-1758/` (anche sul server). Due registrazioni di Online Voice Recorder: 16:56:25,13-16:56:32,81 UTC (filtro d'apertura scattato, 618 ms) e 16:56:52,90-16:57:10,79 (filtro NON scattato: microfono ancora caldo), ognuna con un'uscita AAudio legacy sull'altoparlante aperta insieme (burst 960), poi riascolto (burst 4098). **0 righe "Large audio delay"** (la patch 0003 funziona sul tablet, ma non era la causa), nessun xrun/overrun dell'HAL, nessun "inserting silence". Android consegna pulito anche qui; il difetto resta fra Chromium e il sito. Manca la misura decisiva: la pagina di prova CON uscita aperta sul tablet vero (`pagina-microfono-tablet.sh --varianti …`), al via dell'utente.

**Pagina di prova con uscita aperta sul tablet vero (2026-12-05 18:00-18:05, `tablet-20`)**: `PAGINA MICROFONO TABLET: SI`, registro `log/pagina-microfono-tablet-2026-12-05-180043.log` (sul server), 8 varianti (nulla, tutto, ovr, tutto-sil, tutto-bas, tutto-vis, ovr-sil, ovr-vis). **0 cali in tutte le varianti**, anche con l'uscita aperta e nei file MediaRecorder (webm/opus) di ovr; HAL con `xrunFrames: 0`; unico rilievo un'attenuazione iniziale di 8,7 dB in tutto-vis (primi 3 s, AGC). 2 righe "Large audio delay" (133 s) all'apertura di un solo flusso, alle 17:04:08 UTC: residuo della 0003 sul primo blocco, transitorio. Conclusione: la cattura in Chromium è pulita anche nelle condizioni di Online Voice Recorder; il difetto udito sta altrove (sito o riascolto). Prossima misura proposta: scaricare la registrazione di Online Voice Recorder e misurarla con `confronta.py` (file pulito → difetto nel riascolto, non nella registrazione).

**Registrazione di Online Voice Recorder misurata (2026-12-05 sera, agente Fable)**: i due file scaricati dall'utente sono sul server in `log/ovr-registrazioni-2026-12-05/` (analisi in `analisi/`, mappa leggibile `copie-fini.txt`, controllata a campione dalla sessione principale). `recording.webm` è troncato e non è la stessa registrazione: escluso. L'mp3 (256 kbit/s, mono, 48 kHz, 6,2 s), che secondo l'utente riproduce il difetto, è codificato dalla pagina stessa da PCM a blocchi di 2048/4096 campioni, quindi non viene dal MediaRecorder. Difetti misurati: zeri esatti per 1,05 s all'inizio, con l'inizio della parola tagliato; ogni 8192 campioni (170 ms) un tratto da 21 a 128 ms che è la copia esatta dell'audio di 4096 campioni prima (38% dell'audio), con lunghezza a dente di sega; buchi a metà parola da 43 a 341 ms. Nessuna attenuazione AGC/AEC, nessun clipping. Lettura: un buffer circolare letto più in fretta di quanto viene riempito (circa 5100-6100 campioni nuovi ogni 8192 letti), quindi a valle della cattura, nel percorso Web Audio a blocchi (ScriptProcessorNode o simile, nel filo principale della pagina). La nostra pagina di prova usa MediaStreamTrackProcessor, AudioWorklet e MediaRecorder e non ha mai misurato questo percorso: spiega perché la nostra pagina registra perfetta e i siti no.

### Microfono nei siti, binario M8 (2026-12-05) — approvato dall'utente ("la proposta 1 ... lì dovremmo capire il problema"), in corso

Dati: misura dell'mp3 di Online Voice Recorder qui sopra (copie periodiche a blocchi da 4096, buffer letto più in fretta di quanto si riempie).

**Passi**
1. Pagina di prova (`script/prove/microfono-browser/pagina.html`, `confronta.py`, `prova-pagina-microfono-qemu.sh`, `pagina-microfono-tablet.sh`): varianti che prelevano come i siti: `sp` (ScriptProcessorNode da 4096 collegato a `destination`, PCM accumulato in JavaScript come fa un codificatore mp3 nella pagina), `ctx` (AudioWorklet dentro AudioContext, già previsto) e le stesse con carico artificiale sul filo principale (`sp-carico`, `ctx-carico`), con e senza elaborazione (tutto/nulla). Misure: velocità dell'orologio di AudioContext (`currentTime`) contro l'orologio vero (`performance.now`) e contro i campioni ricevuti; `sampleRate`, `baseLatency`, `outputLatency`; callback al secondo e ritardi del filo principale; campioni ricevuti contro attesi; blocchi uguali all'audio di 4096 campioni prima (stessa firma dell'mp3, rilevatore come `copie-ovr.py`); zeri iniziali e buchi.
2. Prova in QEMU: deve dire se la firma compare e, se sì, quale dei due sospetti (orologi diversi o filo principale in ritardo) la spiega.
3. Se in QEMU non compare: pagina sul tablet al via dell'utente, dopo le sue prove a mano.
4. Fermarsi e riferire prima di qualunque correzione.

**Rischi**: in QEMU l'uscita audio è virtuale e l'orologio potrebbe non derivare; allora decide il tablet. Nessuna modifica all'immagine in questo binario: si cambia solo la pagina di prova.

**Completamento**: varianti nuove funzionanti in QEMU con le misure stampate nel registro; `PAGINA MICROFONO QEMU: SI` sulle varianti di sempre (nessuna regressione); verdetto sui due sospetti, dal QEMU o dal tablet.

**Esito passi 1 e 2** (programmatore, 2026-12-05 18:30-18:50; da rivedere dalla sessione principale):
- Passo 1, strumenti. `pagina.html`: varianti `<base>-sp`, `<base>-ctx`, `<base>-sp-carico`, `<base>-ctx-carico` (base tutto, nulla, anche aec/ns/agc/ovr), ognuna con un suo AudioContext e il microfono dentro: `-sp` ScriptProcessorNode da 4096 collegato a `destination` (PCM copiato e accumulato in JavaScript), `-ctx` AudioWorklet (messaggi da 128 campioni con `currentFrame`), `-carico` attesa attiva di 120 ms ogni 300 ms sul filo principale (`caricoms`/`caricoogni` nell'URL). Misure nel `.json` (`meta.prelievo`): sampleRate, baseLatency, outputLatency, `currentTime` contro `performance.now` (rapporto e pendenza ai minimi quadrati), campioni ricevuti contro attesi (sull'orologio vero e su quello di AudioContext), callback al secondo e intervalli, sonda del filo principale a 20 ms. `confronta.py`: rilevatore di copie a +4096 (finestre da 512, correlazione > 0,995, come `copie-ovr.py`, solo numpy; con controlli a +3072 e +6144; provato su dati sintetici con copie ogni 8192: trova 30,7% e periodo 8192, controlli a 0), zeri iniziali, buchi, e righe SINTESI `PRELIEVO`, `OROLOGI`, `LETTURA (dedotta)`. `pagina-microfono-tablet.sh` e `prova-pagina-microfono-qemu.sh`: accettano e documentano i nuovi nomi. Nessuna modifica all'immagine.
- Passo 2, QEMU (prodotti di `aosp/out`, uguali a `tablet-20`). Le due serie nuove: `log/m8/m8-prova-pagina-nuove-qemu.out` (12 s per variante, dati `log/pagina-microfono-tablet-2026-12-05-183740/`, misure ricalcolate in `log/m8/m8-misure-nuove-qemu.txt`) e `...-nuove-qemu-2.out` (25 s, dati `...-184324/`): `PAGINA MICROFONO QEMU: SI` entrambe. Varianti di sempre (nulla, tutto, aec, ns, agc, ovr, 10 s, con `--senza-ritardo-anomalo`): `PAGINA MICROFONO QEMU: SI`, `log/m8/m8-prova-pagina-disempre-qemu.out` (dati `...-184105/`), 0 righe "Large audio delay", copie a +4096 massimo 0,00%.
- **Misurato (QEMU)**: copie a +4096 = 0,0% in tutte le 16 registrazioni nuove (8 varianti x 2 serie, 620-980 finestre valide ciascuna), controlli a 0: la firma di Online Voice Recorder NON compare, né con ScriptProcessor né con AudioWorklet, né con il carico sul filo principale. Orologio di AudioContext contro l'orologio vero: 0,48-0,51 in tutte e 16 (la VM fa scorrere l'uscita a metà velocità, nota da M5); i campioni ricevuti seguono l'orologio del contesto (ricevuti/attesi sull'orologio di AudioContext 0,97-1,03; sull'orologio vero 0,47-0,51, cioè circa metà dell'audio). Carico: sonda del filo principale p95 100 ms, 12-14 ritardi oltre 100 ms su 6 s (senza carico p95 0,2-2,7 ms, max 15-39 ms); le callback ScriptProcessor arrivano a coppie (intervalli mediani da 0,3 a 256 ms, p95 ~430 ms, nominale 85 ms; 33-35 callback ravvicinate su ~69 in 6 s), con e senza carico. Zeri digitali iniziali: 164-691 ms in tutte le varianti Web Audio (0-11 ms nelle varianti di sempre). Buchi (cali): 5-31 per serie di 6-12 s di voce contro 5-10 nella base `nulla` di 12-25 s, quindi un po' più frequenti ma senza duplicazioni e senza una differenza netta fra con e senza carico (rumore della misura alto; serie corte).
- **Verdetto**: in QEMU la firma NON si riproduce, quindi nessuno dei due sospetti è dimostrato. **Dedotto, non misurato**: il filo principale in ritardo da solo non produce copie (ScriptProcessor e AudioWorklet con carico forte e callback in ritardo non ne danno); il meccanismo sospetto (buffer letto più in fretta di quanto si riempie) richiede un orologio del contesto PIÙ VELOCE di quello di ingresso, mentre qui è il doppio più lento (perde campioni, non duplica): resta il sospetto "orologi diversi", da misurare sul tablet vero, dove il rapporto `currentTime`/`performance.now` e le copie a +4096 si leggono nello stesso registro. QEMU non può decidere perché l'orologio dell'uscita è falsato.
- Passo 3 (tablet) non eseguito: va al via dell'utente, dopo le sue prove a mano; comando proposto `pagina-microfono-tablet.sh --varianti nulla,tutto-sp,nulla-sp,tutto-ctx,nulla-ctx,tutto-sp-carico,nulla-sp-carico,tutto-ctx-carico,nulla-ctx-carico --sec 20` (le righe `PRELIEVO` e `LETTURA` nel registro dicono subito se compare la firma e con quale orologio).

**Esito passo 3** (tablet, 2026-12-05 19:05; dati `log/pagina-microfono-tablet-2026-12-05-190025/` sul server, misure in `log/m8/m8-misure-tablet.txt`): 7 varianti su 9 registrate (mancano `tutto-ctx-carico` e `nulla-ctx-carico`: il tablet è andato in standby, permesso negato); prova fermata a mano, misure ricalcolate con `confronta.py --senza-originale`. **Misurato**: copie a +4096 = 0,0% in tutte e 6 le varianti nuove (firma assente); orologio di AudioContext contro l'orologio vero 0,478-0,490 in 6 su 6, **come in QEMU**: anche sul tablet vero il contesto Web Audio scorre a metà velocità e i siti ricevono circa metà dei campioni (ricevuti/attesi 0,47-0,49 sull'orologio vero, ~1 su quello del contesto). Nessun buco salvo 4 in `tutto-sp-carico`; filo principale senza carico p95 ≤ 0,3 ms. **Dedotto, non misurato**: il difetto è l'uscita audio vista da Chromium che avanza a metà velocità (non un artefatto della VM); un sito che preleva a tempo vero (come Online Voice Recorder) trova metà dell'audio e può riempire ripetendo blocchi, da cui le copie. Prossimo passo da decidere con l'utente: cercare la causa del mezzo orologio (frequenza o canali dell'uscita dichiarati in modo diverso da quelli reali).

**Binario M9, sessione sul tablet (2026-12-05 20:48-20:56, `sequenza-rete-tablet.sh`, registro `log/sequenza-rete-tablet-2026-12-05-194204.log` sul server)**: `SEQUENZA RETE: NO` solo perché fermata a mano. Prova A (Wi-Fi tranquillo) e prova B (carico Wi-Fi misurato: 4,4 MB/s in media, nessun secondo senza traffico) **uguali**: 0 cali in `nulla`, copie a +4096 0,0%, orologio di AudioContext contro l'orologio vero 0,486 (A) e 0,489 (B), callback ScriptProcessor a coppie ogni ~427 ms invece che ogni 85 ms. **Il carico Wi-Fi non c'entra.** Prova C (Online Voice Recorder) non raccolta: adb caduto alle 20:55, poi l'utente è tornato a Debian e il file scaricato, che stava in RAM, è andato perso. Osservazione dell'utente: durante la registrazione la forma d'onda del sito avanza **a piccoli scatti**. **Dedotto**: è il segno visibile del contesto Web Audio a metà velocità, con blocchi che arrivano a coppie ogni ~430 ms. Prossimo passo: la causa del mezzo orologio.

### Il "mezzo orologio" di Web Audio, binario M10 (2026-12-05) — causa trovata sul tablet (l'utente ha affidato il tablet alla sessione: "adesso è tutto tuo"); correzione da approvare

Dati: M8 e M9 qui sopra. Il contesto Web Audio di Chromium avanza a 0,48-0,51 del tempo vero, uguale in QEMU e sul tablet; i blocchi di ScriptProcessor arrivano a coppie ogni ~430 ms invece che uno ogni 85 ms. Il difetto si riproduce in QEMU, quindi la ricerca si fa lì.

**Obiettivo**: trovare in quale anello della catena d'uscita (pagina → Chromium → AAudio → AudioFlinger → HAL audio → scheda) il tempo si dimezza, con una misura per ogni anello presa nello stesso momento. Solo ricerca: nessuna correzione in questo binario.

**Ipotesi da confermare o scartare** (il rapporto vicino a 0,5 fa pensare a un fattore 2):
- (a) canali o dimensione dei campioni intesi in modo diverso in due punti (stereo scambiato per mono, 16 bit per 32 bit, float);
- (b) Chromium che a ogni richiesta di AAudio produce dati per metà delle richieste (dimensione dei blocchi, burst 960 di AAudio legacy contro il blocco interno di Chromium);
- (c) l'uscita dell'HAL (`StreamPrimary`: ritmo con l'orologio della CPU + tubo verso la scheda) che consuma a metà velocità solo con certi flussi;
- (d) un'altra frequenza (44100 contro 48000 non basta a fare 0,5: la si controlla comunque).

**Passi** (tutti in QEMU, con i prodotti di `aosp/out` uguali a `tablet-20`; nessuna modifica all'immagine)
1. **Riferimento senza Chromium**: un'app nativa (la nostra ProvaAudio, o `write_sine` degli esempi AOSP di AAudio) suona per 20 s in AAudio con callback, una volta in modo legacy e una in MMAP, e conta i frame richiesti contro il tempo vero. Se è a velocità giusta, Android è innocente e il difetto è in Chromium; se è a metà, il difetto è sotto Chromium.
2. **Fotografia di ogni anello durante la pagina**: mentre una variante Web Audio della pagina di prova suona (es. `nulla-sp`, `nulla-ctx`, 20 s), si raccolgono insieme: `dumpsys media.aaudio` e `dumpsys media.audio_flinger` due volte a 10 s di distanza (frequenza, canali, formato, burst, legacy/MMAP del flusso di Chromium; frame scritti e "underrun" della traccia), la posizione riportata dall'HAL, e l'uscita vera di QEMU registrata su wav (`-audiodev wav`, come fa già `prova-audio.sh`). Per ogni anello: quanti frame sono passati in 10 s veri. Il primo anello che segna circa la metà è il colpevole.
3. **Prove a esclusione** (una variabile per volta, ognuna con la stessa misura del rapporto): AudioContext a 44100 e a 48000 (`sampleRate` nella pagina); MMAP spento/acceso (`aaudio.mmap_policy`); Chromium con OpenSL ES invece di AAudio (flag nella riga di comando di Chromium, via `/data/local/tmp/chrome-command-line`, se il nostro Chromium la legge); policy d'uscita con solo stereo 48000.
4. **Lettura del codice** nel solo anello indicato dalle misure (sorgenti AOSP sul server; per Chromium i sorgenti pubblici di `media/audio/android/`), fino alla riga che spiega il fattore 2.
5. **Fermarsi e riferire**: causa misurata, punto del codice, proposta di correzione (generica, nel punto più basso possibile) da approvare prima di toccare l'immagine.
6. **Solo se QEMU e tablet dovessero dare risposte diverse**: la stessa fotografia del passo 2 sul tablet (solo letture via adb, schermo tenuto acceso), al via dell'utente.

**Strumento**: uno script `script/prove/orologio-uscita-qemu.sh` (in background, registro in `log/`, `--stato`, `--help`) che fa i passi 1-3 e stampa una tabella "anello → rapporto sul tempo vero" e l'ultima riga `OROLOGIO USCITA: SI` (tutto a ~1,0) / `NO (anello: …)`. Così lo stesso script servirà dopo la correzione come prova che il difetto è sparito.

**Rischi**: in QEMU l'uscita HDA virtuale ha un suo ritmo; per questo si confronta sempre con l'app nativa (passo 1) e con il wav registrato da QEMU. Il flag per OpenSL ES potrebbe non esistere più nel nostro Chromium: allora quella prova si salta e lo si scrive. Le richieste di `dumpsys` durante la riproduzione possono disturbare poco il ritmo: si usano due soli campioni.

**Completamento**: tabella dei rapporti per anello in QEMU (app nativa e Chromium, legacy e MMAP, le prove a esclusione), anello colpevole individuato con il numero misurato e la riga di codice che lo spiega, riferito all'utente prima di qualunque correzione.

**Esito M10 (2026-12-05 21:17, misura diretta sul tablet via adb, dati in `log/m10-tablet-2026-12-05/` sul server)**. Pagina di sola uscita (oscillatore, niente microfono), rapporto orologio di AudioContext / orologio vero: predefinito (`interactive`) **0,469**; a 44100 **0,49**; con ScriptProcessor 0,49 e callback a coppie ogni 341-426 ms; con `latencyHint: 'playback'` **1,003**. **Il microfono non c'entra: è l'uscita.** Fotografie di AudioFlinger: con `interactive` la traccia di Chromium ha un buffer ridotto a **1920 frame** (AAudio legacy, burst 960, Chromium ne tiene 2) su un mixer che preleva **4096 frame** per giro (85 ms); a ogni giro il mixer trova al massimo 1920 frame su 4096 e il resto è silenzio: underrun che crescono di continuo (117 504 → 304 640 → 478 720 frame in 16 s) e orologio a 1920/4096 = **0,469**, il numero misurato. Con `playback` la traccia ha 8196 frame, 0 underrun, orologio giusto. **Causa**: l'uscita dell'HAL "primary" dichiara ancora 85 ms (`ModulePrimary::getNominalLatencyMs`, valore di AOSP per il dispositivo virtuale → 4096 frame); la patch `audio/0002` ha portato a 20 ms solo l'ingresso. **Proposta di correzione** (generica, stesso punto della 0002): 20 ms anche per l'uscita del modulo "primary" (1024 frame a 48 kHz, sotto i 1920 di Chromium), tenendo larga la geometria ALSA dell'uscita come già fatto per l'ingresso; prova con uno script `orologio-uscita-qemu.sh` (rapporto ~1,0 con `interactive`, 0 underrun) più le prove audio esistenti, poi chiavetta. Passi 1-3 del piano in QEMU non più necessari per trovare la causa; lo script resta come prova della correzione. Nota a margine: nella stessa pagina il microfono ha dato `NotReadableError: Could not start audio source` (prova fatta con le opzioni automatiche, da non confondere con il difetto).

**Correzione M10 in QEMU (2026-12-05 21:50; commit 381b7ea, 8f39cae, ae99fa0)**. Patch `patch-aosp/audio/0004`: uscita dell'HAL "primary" a circa 20 ms (mixer a 1024 frame per giro), tubo e buffer ALSA d'uscita invariati a 85 ms. Build riuscita (21:49, `log/compila-2026-12-05-2139.log`). `orologio-uscita-qemu.sh` → **`OROLOGIO USCITA: SI`** (`log/orologio-uscita-qemu-2026-12-05-215041/`): rapporti `interactive` 1,000, `interactive` a 44100 1,005, `playback` 1,005, ScriptProcessor 0,994 con callback ogni ~85 ms (prima 0,46 e callback a coppie); mixer 1024 frame per giro, traccia di Chromium 1920 frame, underrun 0 → 0. Regressioni (`log/m10-regressioni.txt`, `log/m10-regr-*.txt`): `AUDIO: SI`, `MICROFONO: SI`, `MICROFONO VOCE: SI`, `PAGINA MICROFONO QEMU: SI` (al secondo lancio: il primo non era partito perché la scheda Loopback era ancora occupata dalla prova precedente). `MICROFONO BROWSER` (`log/m10-regr-prova-microfono-browser.txt`): SI per sint, sint-colpo, reale, reale-lp, con numeri uguali a prima; NO per reale-colpo, quello atteso e già noto (colpo iniettato a flusso aperto, corr 0,02 come nell'esito del filtro d'apertura): nessuna regressione. Chiavetta `tablet-21`: `PREPARA TABLET: SI` (`log/prepara-tablet-2026-12-05-2205.log`; `LIVE`, `LIVE SCHERMO`, `SOFTDEP`, `BLUETOOTH` a SI), sha256 `live.img` `377aa774…9645`, scritta dal server e riletta (`CHIAVETTA: SI`, 22:17; scatola nera della chiavetta precedente salvata prima in `log/scatola-nera-20261205-2209/`, 8 avvii). `scrivi-chiavetta.sh` ora accetta la radice in RAM del server (rootfs/tmpfs/ramfs: / non sta su nessun disco; `PROVA SCRIVI CHIAVETTA: SI`). **Sul tablet (2026-12-05 22:21, `tablet-21`)**: `dumpsys media.audio_flinger` letto via adb, mixer d'uscita a 1024 frame per giro (prima 4096), come in QEMU; **l'utente riferisce: risolto** (prova a orecchio). Misura dell'orologio sul tablet con `--indirizzo` non eseguita (solo al via dell'utente).

**Prova dell'utente sul tablet (2026-12-06 07:10, `tablet-22`, chiavetta scritta dal server alle 07:00, `CHIAVETTA: SI`)**: microfono provato di nuovo a mano, giudizio dell'utente "ok al 98%". Via adb: mixer d'uscita a 1024 frame per giro, underrun 0, nessun crash, nessun errore audio rilevante nel logcat. `prepara-tablet tablet-22`: LIVE, LIVE SCHERMO, SOFTDEP a SI; BLUETOOTH a SI rilanciata a mano dopo il riavvio del server (`lavoro/tablet-22/prove/prova-bluetooth.out`). Seguito: l'utente sente ogni tanto un minuscolo "tic" riascoltando la voce registrata con Online Voice Recorder. Misure (2026-12-06 07:12-07:16): `pagina-microfono-tablet.sh --varianti nulla,tutto --sec 30` → `PAGINA MICROFONO TABLET: SI`, 0 cali, 0 zeri, 0 salti (`log/pagina-microfono-tablet-2026-12-06-071158/`); nessuna discontinuita' sui confini dei blocchi audio (480-4096); tono 440 Hz in VLC e video YouTube 1440p: perfetti per l'utente, underrun 0. Con un'altra app di registrazione l'utente giudica tutto perfetto: **problema chiuso dall'utente**, il "tic" e' legato a Online Voice Recorder (non indagato oltre).

### Cuffie Bluetooth con microfono, binario H (2026-12-05) — in sospeso per decisione dell'utente, si riprende quando arrivano le cuffie (lavoro fermato prima di toccare file)

Decisione dell'utente (2026-12-05), dopo lo studio `analisi/h-audio-instradamento.md`: per ora la via semplice. **Con cuffie Bluetooth collegate tutto va su di loro, ascolto e microfono, sul canale voce (HFP/SCO, mono)**, anche la musica; la qualità stereo A2DP con le cuffie non si usa finché non si farà la gestione più sofisticata (servizio di regole, app "Gestione audio": fase successiva, da proporre). Senza cuffie: altoparlanti e microfono del tablet come oggi; cuffie col filo come oggi.

**Passi** (fonti e righe nello studio):
1. Proprietà del Bluetooth: `bluetooth.profile.hfp.ag.enabled=true`, `bluetooth.hfp.software_datapath.enabled=true`, `bluetooth.sco.managed_by_audio=true` (verificare sui sorgenti nomi e flag di rilascio effettivi del nostro bersaglio).
2. HAL audio: porte e rotte SCO (ingresso e uscita) nel modulo Bluetooth (patch in `patch-aosp/audio/`, dopo la 0001), così il modulo restituisce l'interfaccia HFP; porte e rotte SCO nella policy (`device/audio_policy_configuration.xml` o file nostro accanto a quello di AOSP).
3. Regola "tutto sulle cuffie": un componente nostro, generico e piccolo, che quando un dispositivo HFP si collega porta ascolto (tutte le strategie) e microfono (tutti i preset di cattura) sul dispositivo SCO e apre il canale voce; quando si scollega toglie le preferenze e torna tutto come prima. Il modo (servizio di sistema firmato con `MODIFY_AUDIO_ROUTING`, o `setCommunicationDevice` più preferenze) lo sceglie il programmatore motivandolo; nessun valore legato al modello.
4. Prove: `prova-bluetooth.sh` controlla anche che il servizio HFP parta senza telefonia; `AUDIO: SI` e `MICROFONO: SI` invariati (nessuna regressione senza cuffie); la logica della regola provata in QEMU con quanto si riesce a simulare (almeno: senza dispositivo HFP nessuna preferenza impostata, nessun rifiuto SELinux nuovo, nessun crash); dichiarato ciò che si prova solo con cuffie vere.

**Rischi**: comportamento di `HeadsetPhoneState` senza telefonia non verificato a runtime; flag di rilascio del bersaglio; qualità reale dell'SCO via USB (AX201); app che impongono la propria scelta del dispositivo.

**Completamento**: prove in QEMU a SI, build, chiavetta; gate (con la 3.2) quando arrivano le cuffie: abbinamento, musica e video in cuffia, microfono delle cuffie in una registrazione e in una videochiamata dal browser, scollegamento → tutto torna su altoparlanti e microfono del tablet, Wi-Fi in uso insieme.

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

Modifiche ai gate approvate dall'utente:
- 2026-11-29 — apertura del capitolo 2, fasi e gate riletti e confermati dall'utente senza ritocchi; precisata la 2.2: canale di diagnosi = tethering USB del telefono, più registri sulla chiavetta.
- 2026-11-27 — fase 4.5: "Modalità tablet e desktop" sostituita da "Finestre automatiche" (nuovo testo e nuovo gate), in seguito all'analisi 0.6f.
- 2026-11-28 — apertura del capitolo 1, fasi e gate riletti e confermati dall'utente con tre ritocchi al testo, gate invariati (banco di prova vincolato a un solo tipo di core; Mesa compilata a parte; fasi del capitolo 7) e la scelta di systemd-boot per la 1.4. Autorizzata la scrittura dei binari in parallelo alla fase 1.0.
- 2026-11-28 — capitolo 1: aggiunta la fase 1.0 "Blocco saltuario dell'emulatore" (testo e gate nuovi), in seguito alla riserva del check finale del capitolo 0.

Deroghe concesse dall'utente:
- 2026-11-28 — regola "la compilazione completa la lancia solo la sessione principale": per la messa a punto del primo avvio (gate 1.1) il `programmatore` del device tree ha potuto lanciarla da sé, attraverso la coda; proposta dalla sessione principale, confermata dall'utente ("va bene così").
