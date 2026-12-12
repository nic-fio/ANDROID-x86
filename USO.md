# AOSP Live: come si usa

Prima versione scritta il 2026-12-06 (fase 6.6), aggiornata il 2026-12-08 all'immagine `amici-6` (ramo `integrazione-36`). Si legge in circa 10 minuti. Descrive il sistema così com'è oggi: dove una cosa non è ancora provata lo dice.

**Una sola immagine per tutti i tablet** (Chuwi Hi10 X1 e Hi10 Max): è la variante con adb chiuso, quella che si consegna e si prova sull'hardware.

## 1. Che cos'è e che cosa non è

AOSP Live è Android costruito da noi dai sorgenti AOSP (Android 17) per PC e tablet x86_64. Si avvia da una chiavetta USB, come una distribuzione Linux "live", senza toccare il disco del computer. Il dispositivo su cui è provato e rifinito è il **Chuwi Hi10 X1**.

- **Niente Google**: nessun Play Store, nessun account Google nel sistema, nessuna app Google. Gmail, YouTube e simili si usano dal sito, nel browser.
- **Browser**: Chromium, compilato da noi. Resta questo (decisione dell'utente del 2026-12-08: niente Google Chrome, niente account Google). Non sincronizza preferiti, password e cronologia.
- **App presenti**: Chromium, Files (gestione dei file), installatore di APK, tastiera a schermo, Impostazioni, **Sfondo e stile**, schermata iniziale (vuota: nessuna icona fissata di serie, le app, Firefox compreso, si aprono dall'elenco), **Diagnostica** (rapporto sull'hardware, vedi sezione 6). Nelle chiavette di oggi (immagine di sviluppo) c'è anche VLC (video e audio) e il riquadro "Segnalibro" (vedi sezione 6). Non ci sono telefono, rubrica, calendario, posta, fotocamera, calcolatrice, musica.
- **Aspetto**: Android standard di AOSP (launcher Launcher3, caratteri e suoni di AOSP) con le icone standard di Android. Interfaccia **in italiano** di serie (restano disponibili le altre lingue).
- **Altre app**: si installano da file APK, a mano (da Files o dal browser, vedi sezione 5). Servono app **x86_64 o universali**. Non c'è uno store e non si aggiornano da sole.
- **Installazione su disco**: dal menu di avvio, voce "Installa" (sezione 4, versione a testo; l'app grafica è in lavorazione). Finché non installi, esiste solo la versione live: tutto ciò che fai (app installate, file, impostazioni) sta in memoria (`/data` è in RAM) e **sparisce allo spegnimento** (decisione dell'utente del 2026-12-07: niente persistenza sulla chiavetta, per tenere le cose semplici).
- **Non esegue app solo per ARM.**

## 2. Che cosa serve

- Un PC o tablet **x86_64 con UEFI** e **Secure Boot spento** (si spegne nelle impostazioni del firmware).
- **4 GB di RAM** come minimo. Con 6 GB o più il sistema si copia tutto in memoria; con meno resta sulla chiavetta (vedi sezione 4).
- Una scheda grafica con driver Vulkan (Intel, AMD, Nvidia recente). Le schede più vecchie di circa dieci anni vanno con la grafica software, lenta.
- Una **chiavetta USB da almeno 8 GB**. L'immagine pesa circa 4,4 GB. **La scrittura cancella tutto il contenuto della chiavetta.**
- Il file dell'immagine (`live.img`) e la sua impronta (sha256). Chi ti consegna il sistema ti dà entrambi.
- Una tastiera (anche USB) per scegliere dal menu di avvio: il menu non risponde al tocco.

Provato davvero solo sul Chuwi Hi10 X1 (grafica Intel); la grafica AMD solo in una macchina virtuale. Su altri computer "dovrebbe" funzionare, ma non è stato verificato.

## 3. Scrivere la chiavetta

### Da Linux, con lo script del progetto (consigliato)

Lo script è `script/scrivi-chiavetta.sh`. Rifiuta da solo tutto ciò che non è una chiavetta: dischi interni (`nvme`, `mmcblk`), partizioni, il disco su cui gira Linux. Dopo la scrittura rilegge la chiavetta e confronta l'impronta.

1. **Prima di collegare** la chiavetta, annota l'elenco dei dischi: `lsblk`.
2. Collega la chiavetta. Se Linux la apre da sola, lascia stare: lo script la smonta.
3. Guarda quali dischi lo script considera possibili: `bash script/scrivi-chiavetta.sh --elenca`. Deve comparire **solo la tua chiavetta**, con modello e dimensione giusti. Se non la vedi, fermati.
4. Scrivi (sostituisci `sdb` col nome visto al passo 3):
   `bash script/scrivi-chiavetta.sh /percorso/di/live.img sdb`
5. Lo script mostra modello e dimensione e chiede di **scrivere il nome del dispositivo** (`sdb`). Controlla che siano quelli della chiavetta, poi scrivilo. Chiede anche la tua password (serve amministratore solo per scrivere sul dispositivo).
6. Aspetta qualche minuto (scrittura con barra di avanzamento, poi rilettura).
7. L'ultima riga deve essere **`CHIAVETTA: SI`**. Con `CHIAVETTA: NO (motivo)` non usare la chiavetta. Quando compare "puoi estrarre la chiavetta", estraila normalmente.

Altri comandi utili: `--stato` dice l'esito dell'ultima scrittura; `--help` spiega tutte le opzioni. Il registro (impronte comprese) resta in `~/chuwi-log/scrivi-chiavetta-<data>.log` (o nella cartella `log/` del progetto, se esiste e si può scrivere).

Chi lavora sul server del progetto può prendere l'immagine direttamente da lì con `--dal-server PERCORSO` (vedi `--help`); non serve a chi ha già il file.

### Il controllo dell'impronta

È quello che fa lo script: calcola lo sha256 del file e quello degli stessi byte riletti dalla chiavetta, e le due impronte devono coincidere. Confronta anche l'impronta del file con quella che ti ha dato chi te lo ha consegnato: `sha256sum live.img`.

Se vuoi ripeterlo a mano dopo aver scritto la chiavetta (`DIM` è la dimensione in byte del file, la dà `stat -c %s live.img`):
`sudo head -c DIM /dev/sdb | sha256sum`
Il risultato deve essere uguale a `sha256sum live.img`.

Attenzione: se la chiavetta è più grande dell'immagine, lo script sposta, **dopo** il controllo, la tabella di partizioni di riserva in fondo alla chiavetta (con `sgdisk -e`, se è installato). Dopo questa correzione un secondo controllo dell'impronta non coincide più: è normale. Per saltare la correzione: `--non-correggi-gpt`.

### Metodo generico con `dd` (senza lo script)

Funziona, ma **nessun controllo ti protegge dagli errori**: se sbagli il nome del dispositivo cancelli un altro disco.

1. Trova il nome della chiavetta con `lsblk` (disco intero, per esempio `/dev/sdb`, **non** una partizione come `/dev/sdb1`). Confronta dimensione e modello.
2. Smonta le sue partizioni, se montate.
3. `sudo dd if=live.img of=/dev/sdb bs=4M conv=fsync status=progress`, poi `sync`.
4. Controlla l'impronta come sopra.

Da Windows o macOS non abbiamo provato nulla: l'immagine è un disco intero con tabella GPT, da scrivere così com'è (non da copiare come file su una chiavetta già formattata).

## 4. Avviare

1. Spegni il computer, collega la chiavetta, accendi e apri il **menu di avvio del firmware** (sul Chuwi: tasto **F7**; su altri computer il tasto dipende dal produttore). Scegli la chiavetta.
2. Compare il **menu di avvio** con due voci: **AOSP Live** (predefinita: parte da sola dopo 5 secondi; un tasto qualsiasi ferma il conto) e **Installa AOSP Live** (vedi "Installare su disco" sotto). La voce predefinita sceglie da sola come avviare:

| Modalità | Che cosa fa |
|---|---|
| **automatica** (predefinita) | Va in RAM se la memoria basta (la dimensione del sistema più 2 GB di margine, circa 5 GB) **e** se la copia è rapida (la chiavetta viene misurata con una lettura di prova: la copia deve durare meno di circa 20 secondi); altrimenti legge dalla chiavetta. |
| **in RAM** (`chuwi.live=ram`) | Copia tutto il sistema in memoria. Dopo si può staccare la chiavetta. Se la memoria non basta il sistema non parte e lo dice. |
| **dalla chiavetta** (`chuwi.live=chiavetta`) | Il sistema resta sulla chiavetta e viene letto man mano: parte subito, ma la chiavetta **non si può togliere** finché è acceso. |
| **con diagnosi** (`chuwi.diagnosi=1`) | Avvio normale più la raccolta di registri per capire un problema. Da usare solo quando ti viene chiesto. |

3. **Come si cambia modalità**: le voci "in RAM", "dalla chiavetta" e "con diagnosi" non sono più nel menu. Per usarle, nel menu (premi un tasto per fermare il conto) sulla voce premi **e**, vai in fondo alla riga e aggiungi `chuwi.live=ram`, `chuwi.live=chiavetta` oppure `chuwi.diagnosi=1`, poi **Invio**. Il parametro aggiunto in fondo vince su quello della voce. Il menu non risponde al tocco: serve una tastiera. Sotto la voce può esserci "Reboot Into Firmware Interface": riavvia nelle impostazioni del firmware.
4. **Quanto dura**: con "dalla chiavetta" il sistema parte subito; con "in RAM" c'è in più la copia in memoria, che dipende dalla velocità della chiavetta (in modalità automatica una chiavetta lenta fa scegliere la chiavetta). I tempi sul tablet non sono ancora stati misurati e scritti qui.
5. **Primo avvio, che cosa aspettarsi**: il sistema parte **in inglese** (italiano selezionabile da Impostazioni), con fuso orario Europe/Rome, e arriva alla schermata di blocco, che si sblocca scorrendo (nessun PIN). La lingua (inglese o italiano) e il fuso si cambiano da Impostazioni. Non c'è una maschera di primo avvio (esiste ma è spenta finché il progetto non è definitivo, decisione dell'utente del 2026-12-07). Con la rete l'ora si aggiorna da sola.
6. **Quando staccare la chiavetta**: solo se hai scelto "in RAM" (o se l'avvio automatico ha scelto la RAM: lo dice una riga sullo schermo), e solo quando compare la schermata iniziale. Con "dalla chiavetta", mai. Il disco interno del computer non viene mai montato né scritto.

### Installare su disco (versione a testo)

Serve una tastiera (quella agganciata o una USB). Dal menu di avvio scegli **Installa AOSP Live**: lo schermo, **in inglese**, mostra l'elenco numerato dei dischi adatti (eMMC, NVMe, SATA, USB; di grandezza sufficiente per il sistema: il disco troppo piccolo compare fra i non adatti con scritto "too small, needs at least N GB"; **mai** la chiavetta da cui sei partito), con modello e dimensione. Scrivi il numero del disco (0 annulla, R rilegge l'elenco), poi **scrivi ERASE** per confermare: **tutto il contenuto del disco scelto viene cancellato**. Si vede l'avanzamento; a fine lavoro compare "Remove the USB stick and press Enter to restart". Il sistema installato parte da solo dal disco (menu nascosto, nessuna chiavetta), tiene app, file e impostazioni dopo lo spegnimento, e **non è cifrato** (per ora). Aggiornare vuol dire reinstallare (cancella i dati). Se il firmware tiene una vecchia voce di avvio (per esempio "Windows Boot Manager") e non parte il disco nuovo, scegli il disco dal menu di avvio del firmware (F7 sul Chuwi).

## 5. Uso di tutti i giorni

**Finestre automatiche.** Una sola immagine, nessuna scelta al menu. Android parte a tutto schermo, come un tablet. Passa **da solo a finestre** quando trova una tastiera fisica completa **insieme a** un mouse o un touchpad, oppure uno schermo esterno. Quando li spegni o li stacchi torna a tutto schermo dopo circa un secondo e mezzo; una tastiera o un mouse Bluetooth che si ricollegano in meno non provocano il passaggio. Una tastiera da sola, o un mouse da solo, non bastano. Il passaggio è provato in macchina virtuale; la prova sul Chuwi con tastiera e mouse Bluetooth non è ancora fatta.

**Tastiera a schermo.** Compare quando tocchi un campo di testo, anche con la tastiera Bluetooth collegata. Sui portatili convertibili 2-in-1 con la tastiera rivoltata dietro lo schermo, la tastiera interna viene ignorata (modo tablet): provato solo in macchina virtuale.

**Wi-Fi.** Si collega dalle Impostazioni, come su un tablet qualunque. Funziona (provato su Hi10 X1 e Hi10 Max) e dopo le correzioni è molto più stabile; la prova di stabilità lunga non è ancora conclusa. Il risveglio dalla rete (WoWLAN) è **spento** di proposito: su alcune schede (rtw89 8851BE) bloccava la sospensione. Dopo un sonno lungo il Wi-Fi può quindi impiegare qualche secondo a ricollegarsi da solo (problemi WIF-14 e SOS-08 in `PROBLEMI.md`).

**Bluetooth.** Tastiera e mouse Bluetooth si abbinano e funzionano (provato sul Chuwi). Le cuffie Bluetooth non sono ancora provate.

**Audio.** Altoparlanti con volume regolabile (anche con i tasti del volume), video con audio in Chromium e microfono incorporato funzionano sul Chuwi. Per usare il microfono in un sito, Chromium chiede il permesso: Consenti. Auricolari USB-C con microfono (scheda audio USB): collegandoli, il suono e il microfono passano a loro da soli e tornano agli altoparlanti quando si scollegano; i tasti del telecomando (volume, pausa) funzionano come tasti multimediali. Anche le cuffie con il jack da 3,5 mm sono gestite (uscita e microfono delle cuffie al posto di quelli incorporati quando sono inserite). Entrambe sono nuove e **ancora da confermare sul tablet**: provate finora solo in QEMU (USB) e in simulazione (jack).

**Schermo e batteria.** Luminosità regolabile, percentuale della batteria visibile, rotazione automatica nei versi giusti, schermo che si spegne da solo e schermata di blocco. L'alimentatore e il tasto di accensione non sono ancora provati formalmente.

**Screenshot.** Dalle impostazioni rapide (scorri dall'alto) tocca il riquadro **Registra schermo**: si apre la barra di cattura, dove scegli Screenshot o registrazione e, per lo screenshot, schermo intero o porzione. In alternativa tieni premuto il tasto di accensione e tocca **Screenshot**, oppure da tastiera premi Meta+Ctrl+S.

**Sospensione.** Provata in macchina virtuale (20 cicli su 20). Sul tablet la sospensione vera non è ancora validata (mancano i 20 cicli di prova e il consumo di una notte): se qualcosa non si risveglia, segnalalo.

**Sfondo e stile.** Tieni premuto sullo sfondo della schermata iniziale, oppure Impostazioni, voce **Sfondo e stile** (selettore di AOSP, ThemePicker). Da qui si scelgono lo sfondo, i colori del sistema, il modo scuro e la griglia delle icone. Sono preinstallati **Electric Blue** (sfumatura blu scuro, con il suo colore fra le opzioni; selezionabile, non predefinito) e otto sfondi con licenza libera, presi dai fondali di KDE Plasma: Altai (Alesya Khoteeva, CC-BY-SA-4.0), Evening Glow (Ian Hex, LGPL-3.0), Fallen Leaf (Martin Klapetek, LGPL-3.0), Honeywave (Ken Vermette, CC-BY-SA-4.0), Mountain (Andy Betts, CC-BY-SA-4.0), Nuvole (Krystian Zajdel, CC-BY-SA-4.0), Scarlet Tree (axo1otl, CC-BY-SA-4.0) e Odin chiaro (Ryan Gorley su opera di Brendon Porter, CC-BY-SA-4.0); i dettagli e i testi delle licenze sono nel file dei crediti `device/sfondo-stile/sfondi/CREDITI.txt` (nell'immagine in `/product/etc/chuwiandroid/sfondi`). Gli sfondi hanno un solo disegno, senza versione verticale. Niente sfondi animati.

**Suoni.** Suonerie, notifiche, sveglie e suoni dell'interfaccia sono quelli standard di AOSP; si scelgono da Impostazioni, Suoni.

**Tasti di navigazione.** I tre tasti (indietro, home, recenti) stanno dove li mette AOSP: sullo schermo del Chuwi (1280x800) appaiono a destra del centro e, a tutto schermo, un po' rialzati. È una scelta (decisione dell'utente del 2026-12-08).

**Installare un'app.** Funziona. Scarica o copia l'APK (cartella Download), aprilo da **Files** o direttamente dal **browser** a fine download, e conferma gli avvisi (la prima volta Android chiede di consentire l'installazione da quella app). Valgono solo app **x86_64 o universali**: quelle solo ARM non si installano o non partono. Le app installate **spariscono allo spegnimento** perché `/data` sta in RAM.

**Terminale.** Sul tablet non c'è nessuna app terminale e adb è chiuso (sezione 6). Termux, scaricato come APK x86_64, è facoltativo.

**Installare su disco (app "AOSP INSTALLER").** Nella live c'è un'icona **AOSP INSTALLER** (il nome è uguale in ogni lingua; nel sistema installato l'app non esiste: né icona né app). L'app parla la lingua del sistema (inglese, italiano, francese, tedesco, spagnolo, portoghese; per le altre lingue l'inglese) e, se cambi lingua con l'app aperta, si aggiorna subito. Si apre, si tocca il disco su cui installare (modello, dimensione e tipo: eMMC, NVMe, USB, SATA; la chiavetta da cui è partita la live non compare mai), compare l'avviso rosso (in italiano **"Tutto il contenuto di … verrà cancellato"**), si tocca Continua e nel dialogo si spunta la casella di conferma (in italiano **"Ho capito"**) per accendere il pulsante finale (**"Cancella e installa"**). Una barra mostra la fase e l'avanzamento; a fine lavoro compare l'invito a togliere la chiavetta e il pulsante **Riavvia** (in italiano "Installazione completata: togli la chiavetta e riavvia"). Cancella tutto il disco scelto. Non togliere la chiavetta durante il lavoro. Dettagli in `app/installa/LEGGIMI.md`.

## 6. Quando qualcosa non va

**Nota sull'immagine di consegna** (`aosp-live-1.0.img`, vedi sezione 8): non ha la scatola nera, il riquadro Segnalibro, l'app Diagnostica né le partizioni `chuwi-log` e `RAPPORTI`. Le tre sottosezioni seguenti valgono per le chiavette di sviluppo; le immagini `amici-N` hanno la scatola nera ma invisibile (niente riquadro Segnalibro, niente app Diagnostica, niente partizione `RAPPORTI`): i registri si leggono dal server con `script/leggi-scatola-nera.sh`, vedi "Leggerla da Linux".

### Scatola nera e segnalibro

Le chiavette di oggi (build di sviluppo) hanno una **scatola nera**: registra di continuo, sulla partizione `chuwi-log` della chiavetta di avvio, i messaggi del kernel, il logcat e una fotografia ogni 60 secondi (Wi-Fi, rete, audio, batteria, memoria). Non scrive mai sul disco interno.

**Segnalibro** (solo chiavette di sviluppo; nelle `amici-N` non c'è): quando il difetto accade sotto i tuoi occhi (per esempio il microfono che gracchia), apri le impostazioni rapide (scorri dall'alto) e tocca il riquadro **Segnalibro**. Segui gli avvisi: parla quando lo dice (tre volte per circa 10 secondi). L'app salva il momento e le registrazioni accanto ai registri.

### Leggerla da Linux

Con la chiavetta collegata, sotto Linux (Debian sul tablet): `script/leggi-scatola-nera.sh` (`--help` per le opzioni). Trova da solo la partizione `chuwi-log` (solo su chiavette USB o dischi rimovibili), la monta in sola lettura, copia tutto in `log/scatola-nera-<data>/` e stampa un riassunto. L'ultima riga è `SCATOLA NERA: SI` oppure `SCATOLA NERA: NO (motivo)`. Con `--senza-server` non cerca di copiare sul server del progetto.

Per spegnerla: aggiungi `chuwi.scatola_nera=0` alla riga di comando dal menu di avvio (tieni premuto un tasto all'avvio, **e** sulla voce, poi Invio).

### Diagnostica

Solo nelle chiavette di sviluppo (nelle `amici-N` e nella consegna non c'è). L'app **Diagnostica** prepara un rapporto zip: riepilogo per componente (funziona, driver con errori, nessun driver, non trovato), dati grezzi e registri senza numeri di serie, nomi delle reti Wi-Fi e indirizzi MAC. Lo salva in Download, sulla partizione `RAPPORTI` della chiavetta (si legge anche da Windows) o dove scegli tu. È il modo normale per mandare a chi ti ha consegnato il sistema le informazioni su un problema.

### adb

**adb è chiuso** nell'immagine che si consegna: non c'è accesso dalla rete né dal computer senza autorizzazione sul tablet (`ro.adb.secure=1`). Non serve a chi usa il sistema. Chi sviluppa usa le build con adb aperto, solo in macchina virtuale.

## 7. Limiti noti oggi

Da `FATTIBILITA.md` (tabella dei limiti) e dal registro dei gate in `PIANO.md`.

- **Fotocamere: non ancora.** Quelle integrate del Chuwi sono previste nel capitolo 5, non ancora fatte. Una webcam USB è provata solo con una finta in macchina virtuale; funziona solo se trasmette in MJPEG (la maggior parte).
- **Lingua e ora**: italiano ed Europe/Rome di serie, provati in macchina virtuale; da guardare sul tablet.
- **Dati in RAM**: app, file e impostazioni spariscono allo spegnimento. Si risolve installando il sistema su disco (sezione 4).
- **Hardware non provato**: sicuro solo ciò che è provato (Chuwi Hi10 X1). Parti legate al modello (sospensione, sensori, audio con DSP, fotocamere) variano da un computer all'altro.
- **Schede Nvidia**: solo con il driver libero, bene dalle serie recenti (indicativamente GTX 16 / RTX 20); supporto incluso ma non provato. Schede senza Vulkan: grafica software, lenta.
- **App solo ARM**: non girano.
- **Siti**: le notifiche push funzionano solo a sito aperto; le app web "installate" restano collegamenti a tutto schermo; i video protetti (Netflix e simili) non funzionano.
- **Browser**: nessuna sincronizzazione.
- **Aggiornamenti**: nessuno store; le app da APK si aggiornano a mano; browser e sistema solo con una nuova immagine.
- **Schermata di blocco** senza PIN: si sblocca scorrendo.
- **Impostazioni**: le voci di funzioni assenti sono state tolte o nascoste; resta "Password e passkey", che non ha un gestore di password da scegliere (decisione dell'utente del 2026-12-08). Il censimento in macchina virtuale non ha trovato altre voci che non aprono nulla.
- **Wi-Fi dopo un sonno lungo**: può servire qualche secondo per ricollegarsi (WoWLAN spento).
- **Aspetto**: Sfondo e stile, suoni, icone e tasti di navigazione sono provati in macchina virtuale; il giudizio sul tablet è ancora da dare.
- **Ancora da provare sul tablet**: cuffie Bluetooth, auricolari USB-C e cuffie con filo, sospensione vera, chiavetta USB di dati, finestre con tastiera e mouse Bluetooth.

## 8. Come si ottiene l'immagine di consegna (per chi costruisce)

L'immagine di consegna è la variante amici (userdebug con adb chiuso e `ro.adb.secure=1`, niente spezzone video di prova) **senza** l'app Diagnostica, **senza** tutta la scatola nera (registratore, riquadro Segnalibro, partizione `chuwi-log`) e **senza** la partizione `RAPPORTI` e senza il canale di diagnosi. Restano VLC e Firefox. La si chiede con la variabile di build `CHUWI_CONSEGNA=true`, che implica `CHUWI_IMMAGINE_AMICI=true`. Sul server, dalla coda di build:

1. `script/sincronizza.sh` e `vendor/chuwiandroid/patch-aosp/applica-patch.sh`;
2. `CHUWI_CONSEGNA=true script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug $(nproc)` (la variabile va nell'ambiente di `compila.sh`; con `OUT_DIR=out-consegna` davanti la build sta in una cartella a parte);
3. `CHUWI_CONSEGNA=true script/prepara-tablet.sh --consegna <nome>` (anche dentro `script/coda-build.sh`). Controlla che nei prodotti non ci sia nulla di ciò che deve mancare, crea `lavoro/<nome>/aosp-live-1.0.img` (con la sua impronta sha256, senza `chuwi-log` e senza `chuwi-rapporti`) e `live-seriale.img`, e lancia la prova d'avvio dalla console seriale (`live/prove/prova-live-seriale.sh`: con adb chiuso le altre prove, che entrano con adb, darebbero sempre NO; la prova controlla `sys.boot_completed`, l'assenza di rifiuti SELinux nostri e di riferimenti a `chuwi-log`, scatola nera e Diagnostica, e che il disco interno resti intatto). Nella cartella dei prodotti copiata mette il file `CONSEGNA`: `script/prove/collaudo.sh` ne tiene conto e non esegue `prova-scatola-nera`, `prova-diagnostica` e `prova-live-tablet` ("NON APPLICABILE"). Per un'immagine amici normale c'è `prepara-tablet.sh --amici <nome>` (build con `CHUWI_IMMAGINE_AMICI=true`): senza app Diagnostica, riquadro Segnalibro e partizione `chuwi-rapporti`, ma con la scatola nera invisibile e la sua partizione `chuwi-log`; controlla l'elenco dei file installati, scrive il file `AMICI` nei prodotti (`collaudo.sh` non esegue `prova-diagnostica` e `prova-scatola-nera`) e lancia `prova-live-seriale.sh --amici`. Senza la partizione `chuwi-log` (sistema installato da un'amici) la scatola nera tiene in RAM al massimo circa 104 MiB (ultimi 32 pezzi da 1 MiB per kmsg e logcat, fotografie e cronache con tetto); mai `/data` né il disco interno. Il numero di versione si cambia con `CHUWI_VERSIONE`.

Le partizioni attese sulla chiavetta sono: ESP, le cinque di sistema (`system`, `vendor`, `product`, `system_ext`, `system_dlkm`), `metadata`, `super` e `userdata` segnaposto.
