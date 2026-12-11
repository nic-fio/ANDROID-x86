# Studio di fattibilità

Scritto il 2026-11-25, a partire dalla discussione preliminare. Scopo allargato la sera stessa: da "su misura per il Chuwi" a "generica, in versione live".

## L'idea

Una distribuzione Android per PC e tablet x86_64, costruita direttamente dai sorgenti AOSP, senza passare da distribuzioni x86 di terze parti (Android-x86, BlissOS). Funziona come le distro Linux live: si avvia da chiavetta e riconosce l'hardware che trova, senza essere legata a un dispositivo. Il Chuwi Hi10 X1 è il dispositivo di riferimento, su cui viene provata e rifinita.

## Scelte già prese

- **Base**: AOSP puro (Android 17), con una descrizione del dispositivo ("device tree") scritta da noi.
- **Generica per costruzione**: nessun valore fisso dove esiste l'alternativa generica. L'hardware si riconosce all'avvio.
- **Versione live** per prima: avvio da chiavetta, senza toccare il disco. I dati dell'utente stanno in RAM e si perdono allo spegnimento. La live è il banco di prova di tutto il sistema.
- **Versione installabile**: fatta il 2026-12-11 (R-I, decisione dell'utente): installer (versione a testo dal menu di avvio, app grafica nella live), dati permanenti non cifrati, avvio dal disco; l'installazione cancella tutto il disco scelto. Restano rimandati l'aggiornamento mantenendo i dati e la convivenza con altri sistemi.
- **Dispositivo di riferimento**: Chuwi Hi10 X1. È l'unico su cui garantiamo anche le parti che dipendono dal modello (sospensione, rotazione, fotocamere integrate). Sugli altri si arriva fin dove arrivano i componenti generici.
- **Nome**: CHUWI-ANDROID, come la cartella del progetto (decisione del 2026-11-27); nei nomi di pacchetto `org.chuwiandroid`.
- **Ultraminimale**: solo ciò che serve.
- **Niente servizi Google.**
- **Niente Android zoppo**: tutto l'hardware del dispositivo di riferimento deve funzionare, fotocamere comprese. Le fasi sono passi di sviluppo, non un ordine di importanza.
- **Uso pratico tramite browser**: quasi ogni app ha una controparte web. Il browser è **Chromium puro, compilato da noi** sul server dai sorgenti ufficiali del canale stabile, insieme al WebView di sistema (decisione del 2026-11-27: un Chromium puro già pronto per Android x86_64 non esiste; scartati i derivati Brave e Cromite). Va ricompilato a ogni aggiornamento di sicurezza. Ai servizi Google (Gmail, YouTube) si accede dal sito, come a qualunque servizio web. Nessun componente proprietario.
- **App di base**: Chromium, file manager e installer di APK (quelli di AOSP), tastiera a schermo, Impostazioni, terminale, accesso remoto con adb attivo in partenza. Il terminale: AOSP non ne ha uno adatto (quello che c'è avvia una macchina virtuale), quindi se ne sceglie uno libero già esistente, da decidere nella fase 4.3 (decisione del 2026-11-28). Nient'altro: lettori multimediali e simili li sceglie e li installa l'utente da APK.
- **App ad hoc**: quello che manca lo sviluppiamo noi.
- **Progetto personale e privato** (2026-11-25): nessuna pubblicazione prevista per ora.
- **Lingua**: l'immagine parte in inglese; al primo schermo della live una maschera chiede lingua, tastiera e fuso orario. È una piccola app nostra (la procedura guidata di Android è di Google e non la usiamo).
- **Tablet e desktop, in automatico** (decisione del 2026-11-27, sostituisce le due voci al menu di avvio): una sola immagine; Android passa da solo a finestre quando trova tastiera fisica con touchpad o mouse, uno schermo esterno o un portatile, e torna a tutto schermo quando spariscono.
- **Schermata di blocco** (decisione dell'utente del 2026-11-28): resta, come in un tablet Android qualunque (senza PIN: si sblocca scorrendo), anche nella live.
- **Requisiti minimi**: x86_64, UEFI (Secure Boot spento), 4 GB di RAM, scheda grafica con un driver Vulkan in Mesa.
- **Grafica basata su Vulkan**: driver Vulkan di Mesa per Intel, AMD e Nvidia (quest'ultima con il driver libero NVK), e sopra ANGLE, il componente di AOSP che fornisce OpenGL ES appoggiandosi a Vulkan. Da verificare nella fase 0; ripiego: driver OpenGL di Mesa per Intel e AMD.
- **Scelte tecniche di partenza**: solo 64 bit; build "da sviluppo" con accesso completo via adb; SELinux prima in modalità che registra senza bloccare, poi bloccante; sistema caricato in RAM all'avvio se la memoria basta.
- **Compilazione sul server**, non sul tablet.
- **Icone** (decisione dell'utente del 2026-11-27): il set di icone predefinito è il tema **Kora** di bikass (`https://github.com/bikass/kora`, licenza GPL-3, icone SVG), lo stesso usato dal progetto YASDE dell'utente. Da YASDE si riprendono il metodo (versione del tema fissata, testo della licenza incluso) e la tabella «pacchetto Android → icona Kora» (`data/icone-kora.txt`). Come applicarlo alle app del sistema e a quelle installate dopo si decide nel capitolo 4.

## Giudizio

Fattibile. I motivi:

- AOSP si compila ufficialmente per x86_64.
- Il legame di Android con un hardware preciso è una convenzione dei produttori, non una necessità tecnica: quasi tutti i componenti generici che servono esistono già dentro AOSP o accanto.
- Il kernel è il punto di forza: lo conosciamo già, lo compiliamo noi, e la configurazione di partenza copre gran parte dell'hardware x86.
- L'hardware del Chuwi è Intel comune, già funzionante con driver mainline (vedi `ANALISI-TABLET.md`).
- La scelta ultraminimale toglie le parti più problematiche (servizi Google, traduttore ARM).

## Da cosa si dipende comunque

"Senza dipendere da scelte altrui" vale per gli intermediari, non per le fondamenta:

- AOSP (Google), che dal 2025 sviluppa in privato e dal 2026 pubblica i sorgenti due volte l'anno;
- kernel Linux e Mesa;
- il motore Chromium, per il browser e per il WebView di sistema.

## Cosa va costruito

1. **Device tree generico**: partizioni, kernel, elenco degli HAL, senza valori legati a un modello.
2. **Kernel**: mainline con la configurazione richiesta da Android.
   - Base di partenza: `config-7.3-custom` (derivata da Debian, generica, copre gran parte dell'hardware x86; Binder già acceso). Da fondere con l'elenco di opzioni che AOSP richiede per la versione scelta; i pezzi vitali per l'avvio (file system, device-mapper, dischi, USB) vanno resi fissi invece che moduli; SELinux va reso il sistema di sicurezza attivo.
   - Tutti gli altri driver restano moduli, caricati automaticamente in base all'hardware trovato (Android lo prevede come opzione: da verificare su Android 17).
   - Firmware: il pacchetto completo dei firmware Linux.
   - Fotocamere del Chuwi: patch dal progetto dell'utente `../INTEL-CAMERA`, pubblicato in `https://github.com/nic-fio/chuwi-hi10x1-cameras` (driver dei sensori GC5035 e GC8034, voci in ipu-bridge). Si integrano nel kernel fin da subito (decisione del 2026-11-27).
   - Patch alla grafica del kernel (decisione dell'utente del 2026-11-28): `kernel/patch/drm/0001`, tre righe, permette i buffer semplici sui nodi di rendering come fanno i kernel di Android; senza, il gestore della memoria grafica di AOSP (minigbm) non alloca nulla con la grafica senza driver proprio. Si tiene; l'alternativa (correggere minigbm e lasciare intatto il kernel) si rivaluta alla fase 1.5.
   - Patch di compatibilità con Android (decisione dell'utente del 2026-11-28: categoria ammessa, purché piccole e documentate; l'elenco si ripresenta a ogni chiusura di capitolo). Oltre a quella della grafica: `kernel/patch/cgroup/0001` (chi ha il privilegio sulle priorità può spostare i thread delle app nei gruppi di priorità: senza, Android non applica mai le priorità) e `kernel/patch/psi/0001` (avvisi di pressione sulla memoria con finestra di 1 secondo: senza, Android non riceve gli avvisi di memoria scarsa). Ognuna riporta ciò che i kernel di Android permettono e il kernel ufficiale no.
   - Progetto locale collegato: `../CHUWI-KERNEL`.
3. **HAL** (i ponti fra Android e l'hardware), tutti nella variante generica:
   - grafica: driver Vulkan di Mesa (Intel, AMD, Nvidia) + ANGLE + drm_hwcomposer, con ripiego software;
   - tocco, tastiere, mouse, batteria: già generici in Android;
   - Wi-Fi e Bluetooth: HAL basati sulle interfacce standard del kernel;
   - sensori e rotazione: HAL basato su IIO che elenca ciò che trova;
   - densità e orientamento dello schermo: rilevati all'avvio;
   - audio: HAL che sceglie la scheda da solo — il punto più debole (bene le schede HDA semplici, lavoro modello per modello sui portatili con DSP);
   - sospensione: generica, rifinita sul Chuwi;
   - fotocamere: webcam USB con l'HAL di AOSP; quelle integrate del Chuwi con libcamera e ISP software.
4. **Avvio live**: bootloader UEFI, immagine avviabile da chiavetta, dati in RAM o su file.
5. **Browser e app ad hoc.**
6. **Installazione su disco**: fatta (R-I, 2026-12-11): cancella tutto il disco scelto; aggiornamento con i dati e convivenza con altri sistemi restano rimandati.

## Limiti noti

| Limite | Conseguenza | Possibile rimedio |
|---|---|---|
| Hardware non provato | funziona "di sicuro" solo ciò che proviamo; sul resto vale "dovrebbe" | prove su altri dispositivi quando capitano |
| Parti legate al modello | sospensione, sensori particolari, fotocamere integrate, audio con DSP variano da un dispositivo all'altro | garantite solo sul Chuwi |
| Schede Nvidia | il driver proprietario di Nvidia per Android x86 non esiste; con il driver libero NVK sono coperte bene solo le schede recenti (indicativamente dalla serie GTX 16 / RTX 20), le più vecchie in parte o per niente | nessuno oltre NVK; non abbiamo una scheda Nvidia e non se ne compra una per le prove: il supporto resta incluso ma non provato |
| Schede grafiche senza Vulkan | Intel più vecchie di circa dieci anni e simili restano fuori | ripiego software, lento |
| App solo ARM | non girano senza traduttore | si parte senza; si valuta solo se serve davvero |
| Notifiche push dei siti | passano dai servizi Google: senza, un sito avvisa solo finché è aperto | piccola app nostra collegata al VPS |
| App web "installate" | senza servizi Google restano collegamenti a tutto schermo | accettabile |
| Video protetti (Widevine) | Netflix e simili non funzionano dal browser | nessuno previsto |
| Chromium senza account Google nel browser | preferiti, password e cronologia non si sincronizzano | accettato |
| Nessuno store | le app installate da APK le aggiorna l'utente a mano; browser e WebView, che stanno nell'immagine, li aggiorniamo noi pubblicando un'immagine nuova | per la versione installata si valuterà uno strumento libero di aggiornamento (F-Droid, Obtainium) |
| App installate dall'utente nella live | spariscono allo spegnimento (dati in RAM) | accettato; si risolve con la versione installata |
| Accesso remoto attivo in partenza | chi è sulla stessa rete può entrare nel sistema | accettabile per il banco di prova; da rivedere prima di distribuire |
| Aggiornamenti | patch e nuove versioni da riportare a mano | browser e WebView vanno tenuti aggiornati per primi |

## Risorse

- Compilazione sul server (vedi `SERVER.md`): prima build completa stimata in 2-4 ore, 300-400 GB di disco.
- Prove in macchina virtuale (QEMU) sul server prima di toccare il tablet.
- Hardware grafico disponibile per le prove: Intel (Chuwi; grafica integrata del server) e AMD (RX 6800 del server, data in passthrough a una macchina virtuale, come già si fa per Remotix). Nvidia: nessuna.
- Tempi stimati: sistema che si avvia con grafica e touch in qualche settimana; tablet usabile tutti i giorni in mesi.

## Fasi

L'elenco delle fasi che stava qui è superato: vale `PIANO.md` (capitoli 0-6, solo versione live). La versione installabile è fuori dal piano attuale e sarà oggetto di uno sviluppo successivo (decisione del 2026-11-27).

## Rimandato alla versione installata

Decisione del 2026-11-25, confermata il 2026-11-27: di questi temi ci si occupa solo quando si svilupperà l'installazione su disco, con un piano a parte. Dal 2026-12-11 (R-I, decisione dell'utente) l'installazione su disco è fatta: installer (a testo dal menu di avvio e app grafica nella live), dati permanenti non cifrati, avvio dal disco; l'installazione cancella tutto il disco scelto. Restano rimandati:

- Cifratura dei dati installati.
- Convivenza con altri sistemi sullo stesso disco.
- Aggiornamento del sistema installato mantenendo i dati (oggi solo reinstallazione, che cancella).
- Aggiornamento delle app dell'utente (store o strumento libero come F-Droid o Obtainium, oppure scelta lasciata all'utente).
- Accesso remoto attivo in partenza: da rivedere prima di distribuire.

## Ricontrolli del 2026-11-27 (fase 0.2)

Rapporto completo con le fonti: `analisi/ricontrolli.md`. Rami e tag verificati anche direttamente sull'archivio dei manifest di AOSP.

- **Ultimo rilascio di Android 17 nei sorgenti**: la versione base, `android-17.0.0_r1` (giugno 2026). L'aggiornamento di fine anno (QPR2) non è ancora pubblicato; per analogia con il 2025 è atteso a dicembre.
- **Ramo scelto per lo scaricamento**: `android17-release`. Non `android-latest-release`, che oggi coincide ma si sposterà sulla QPR2 appena esce, cambiandoci i sorgenti sotto i piedi. Esiste anche `android17-security-release` (sole patch di sicurezza): se e quando passarci si decide nella fase 0.8; la versione esatta di ogni componente si fissa comunque nella fase 6.2.
- **Voce sulla chiusura dei sorgenti da gennaio 2027**: nessuna fonte attendibile trovata; nessuna chiusura è stata annunciata. I fatti: dal marzo 2025 Google sviluppa in privato; dal gennaio 2026 pubblica i sorgenti due volte l'anno (versione base nel secondo trimestre, QPR2 nel quarto), sempre con licenza Apache 2.0. Il rischio reale è la rarità delle pubblicazioni, non la sparizione. Per prudenza, una volta scaricati, i sorgenti restano in copia sul server.
- **Kernel**: Android 17 è provato da Google con kernel fino alla serie 6.18 (`android17-6.18`). Il nostro 7.3 resta fuori dalle combinazioni provate: confermato come rischio noto, da affrontare nella fase 1.2.

## Risposte dell'analisi (fase 0.6)

Una voce per ricerca: risposta, verdetto, fonte. I rapporti completi, con percorso e riga dei sorgenti, sono in `analisi/`.

### a. Caricamento automatico dei moduli — verdetto: si fa così

- Android 17 ha ancora il caricamento dei moduli in base all'hardware trovato. È spento in partenza; si accende con la riga `modalias_handling enabled` in un file `ueventd.rc` nostro, installato in `/vendor/etc/`.
- I moduli vanno in `/vendor/lib/modules`, non compressi, insieme agli indici prodotti da `depmod`; la compilazione di AOSP li installa lì da sola se li si elenca in `BOARD_VENDOR_KERNEL_MODULES`. Va impostato `BOARD_VENDOR_KERNEL_MODULES_LOAD := false`, altrimenti si genera un elenco fisso inutile.
- Ciò che serve per montare le partizioni, più file system, rete e cifratura, deve essere fisso nel kernel: Android spegne il caricamento su richiesta fatto dal kernel stesso.
- Firmware: pacchetto linux-firmware in `/vendor/firmware`, non compresso.
- Ripiego: elenco completo dei moduli generato dalla compilazione e caricato tutto all'avvio.
- Fonte: `analisi/a-moduli.md`; verificato sui sorgenti scaricati (`system/core/init/ueventd.cpp`, `system/core/libmodprobe/`, `build/make/core/Makefile`), con controllo a campione della sessione principale.
- Da provare solo dal vero (fase 1.3): tempi di avvio e nomi di modulo con trattino.

### b. HAL generici — verdetto: si fa così; quasi tutto è già in AOSP

| Componente | Si usa | Lavoro nostro |
|---|---|---|
| Wi-Fi | i componenti standard di AOSP (wpa_supplicant, hostapd, wificond), senza HAL specifico: il sistema lo prevede | nessuno di rilievo |
| Bluetooth | HAL predefinito di AOSP sopra l'interfaccia standard del kernel | nessuno |
| Audio | HAL di AOSP sopra ALSA | modifica piccola: oggi scheda e dispositivo sono fissi nel codice; vanno letti da una proprietà impostata all'avvio |
| Sensori | — | HAL da scrivere, basato su IIO; quello di AOSP crea solo sensori finti. Il progetto Zendroid si legge come modello |
| Batteria | HAL predefinito di AOSP; è obbligatorio, senza il sistema non parte | nessuno |
| Luminosità | — | HAL da scrivere: quello di AOSP non regola lo schermo |
| Sospensione | servizio di AOSP più il kernel | taratura |
| Sicurezza (chiavi) | versioni software di AOSP | nessuno; chiavi custodite solo in software, accettato dall'utente il 2026-11-27 |
| Altri obbligatori (alimentazione, temperatura, USB, memoria, contenuti protetti di base) | esempi di AOSP | integrazione |

- Tutto con licenza libera (Apache 2.0; BSD per wpa_supplicant).
- Servizio di avvio "da telefono" (boot HAL): la live non ha la doppia serie di partizioni dei telefoni, quindi non lo si dichiara, come fa già l'emulatore di AOSP. Il sistema lo tollera.
- In AOSP non esiste una descrizione di dispositivo per un PC fisico: la nostra si scrive partendo da quelle delle macchine virtuali di riferimento.
- Limite noto: usare il dispositivo come punto di accesso Wi-Fi potrebbe non ricevere l'impostazione del paese. Non è un uso previsto.
- Fonte: `analisi/b-hal.md`; verificato sui sorgenti scaricati (12 controlli con percorso e riga), con controllo a campione della sessione principale.
- Da provare solo dal vero (capitoli 1 e 3): che l'avvio non si blocchi per un HAL mancante; audio sui portatili con elaborazione dedicata (DSP), che resta il punto debole.

### c. Fotocamere — verdetto: si fa così (è l'area con più lavoro nostro)

- Due fornitori di fotocamere affiancati, cosa che Android prevede: quello di AOSP per le webcam USB e uno basato su libcamera per le fotocamere integrate.
- Webcam USB: componente già in AOSP. Accetta solo webcam che trasmettono in MJPEG (la gran parte); le altre non funzionano.
- Fotocamere integrate: libcamera recente (serie 0.7) aggiunta ai sorgenti, perché la copia dentro AOSP è una variante vecchia e inadatta. Il ponte fra libcamera e Android si prende da un progetto libero che l'ha già scritto per Android 17 (Raspberry Vanilla), da adattare.
- Lavoro nostro certo: i file di compilazione per i componenti che ci servono; una modifica di conversione del formato dell'immagine, senza la quale nessuna fotocamera parte; regole SELinux e dichiarazione del servizio.
- Le librerie di appoggio necessarie sono già tutte in AOSP.
- Sensori del Chuwi (GC5035, GC8034): driver non presenti nel kernel ufficiale; si usano le patch del progetto locale `../INTEL-CAMERA`. Serve il firmware binario Intel IPU6, che fa parte dei firmware di Linux.
- Ordine di lavoro: prima fotocamera virtuale in QEMU e webcam USB, poi le integrate sul Chuwi.
- Ripiego: solo webcam USB nella prima versione (contrasta con il requisito "niente Android zoppo": ultima risorsa).
- Fonte: `analisi/c-fotocamere.md`; verificato sui sorgenti scaricati (`hardware/interfaces/camera/`, matrice di compatibilità 202604, `external/libcamera`), con controllo a campione della sessione principale.
- Da provare solo dal vero (capitolo 5): che il ponte di Raspberry Vanilla si compili su questo AOSP; resa dell'elaborazione software dell'immagine.

### d. Chromium e WebView — verdetto: WebView di AOSP; browser già pronto per la prima immagine, da confermare con l'utente

- **Chromium puro già pronto non esiste**: Google non pubblica una versione stabile e firmata di Chromium per Android x86_64. Esistono solo archivi automatici di sviluppo (uno per ogni modifica al codice, non rilasciati, firma di prova, nessun aggiornamento): buoni per una prova in QEMU, non per l'uso quotidiano.
- **WebView**: quello già pronto dentro AOSP (`com.android.webview`, versione 145, marzo 2026, presente per x86_64). È già il fornitore predefinito del sistema e viene firmato con la nostra chiave: nessuna configurazione da toccare. È indietro rispetto alla versione corrente (158): va aggiornato appena si decide la strada del browser.
- **Browser, tre strade**:
  1. *derivato già pronto e aggiornato*: Brave (pubblica x86_64, segue il canale stabile entro pochi giorni, codice libero; porta servizi propri — ricompense, assistente, annunci, VPN, portafoglio — da spegnere);
  2. *derivato già pronto senza servizi di terzi*: Cromite (libero e pulito, ma fermo a settembre 2026, cinque versioni indietro: aggiornamenti di sicurezza in ritardo);
  3. *Chromium compilato da noi*: l'unico modo di averlo puro. Il server basta per i requisiti ufficiali; tempo stimato 3-8 ore per pacchetto (stima, non misurata); andrebbe ricompilato ogni due settimane per seguire gli aggiornamenti di sicurezza. Senza le chiavi di Google mancano sincronizzazione e accesso con account Google nel browser, già messi fra i limiti accettati.
- **Decisione dell'utente (2026-11-27): strada 3, Chromium compilato da noi**, browser e WebView dagli stessi sorgenti. Il WebView già pronto di AOSP serve solo finché il nostro non è compilato.
- Nota tecnica per la fase 4.1: un pacchetto già firmato va incluso con l'opzione che lo lascia intatto (`preprocessed`), altrimenti la compilazione ne rompe la firma.
- Fonte: `analisi/d-chromium.md`; verificato sui sorgenti scaricati (`external/chromium-webview/`, `config_webview_packages.xml`, `build/soong/java/app_import.go`), con controllo a campione della sessione principale.
- Da provare solo dal vero (capitolo 4): avvio del WebView su un'immagine solo a 64 bit; uso con tastiera e mouse dei singoli browser.

### e. Grafica via Vulkan — verdetto: si fa così; ripiego software già pronto in AOSP

- Catena: driver del kernel (Intel, AMD, Nvidia) → driver Vulkan di Mesa (ANV, RADV, NVK) → ANGLE, che fornisce OpenGL ES sopra Vulkan → interfaccia di Android → minigbm per la memoria grafica → drm_hwcomposer per lo schermo.
- Già pronto in AOSP, senza lavoro nostro: ANGLE come fornitore di OpenGL ES (installato e attivabile con una proprietà), drm_hwcomposer, minigbm, e il driver Vulkan software (SwiftShader).
- Scelta della scheda all'avvio: un piccolo servizio nostro legge il produttore della scheda e imposta la proprietà che indica il driver Vulkan. È l'unico punto che dipende dalla scheda; lo schema è lo stesso che usa Cuttlefish.
- Lavoro nostro:
  - i driver Vulkan di Mesa per Intel, AMD e Nvidia sono nei sorgenti ma senza file di compilazione per Android: si compilano a parte (con lo strumento di Mesa e il kit di sviluppo nativo di Android) e si portano nell'immagine. Per Nvidia serve anche il compilatore Rust;
  - minigbm: una variante "x86" e due modifiche piccole, per AMD e per lo schermo di base senza driver.
- Interfaccia di Android: si parte con OpenGL ES sopra ANGLE (come fanno le macchine virtuali di riferimento); il passaggio diretto a Vulkan è un passo successivo, facoltativo.
- Ripiego: grafica software con SwiftShader sullo schermo di base. Lento, ma arriva alla home.
- Nvidia: il driver libero vuole un firmware binario di Nvidia per le schede dalla serie RTX 20 / GTX 16 in poi; sta nei firmware di Linux (da fonte secondaria). Sulle schede più vecchie il supporto è parziale. Resta incluso e non provato, come già deciso.
- Fonte: `analisi/e-grafica.md`; verificato sui sorgenti scaricati (`external/mesa3d`, `external/minigbm`, `external/drm_hwcomposer`, `external/swiftshader`, `build/make/target/product/angle_default.mk`, `device/generic/goldfish/init/init.ranchu.rc`), con controllo a campione della sessione principale.
- Da provare solo dal vero (fasi 1.5 e 2.4): resa dei driver Intel e AMD su Android 17, di cui non esistono prove pubbliche; decodifica video accelerata, per ora non prevista (si parte con quella software).

### f. Modalità desktop — verdetto: una sola immagine, passaggio automatico, senza scelta al menu

- La modalità a finestre è nei sorgenti di Android 17 ed è già accesa nella configurazione di compilazione normale (`aosp_current`): non serve la configurazione di sviluppo.
- Android decide da solo. Passa a finestre quando trova un touchpad insieme a una tastiera fisica, oppure uno schermo esterno, oppure un dispositivo a forma di portatile; quando queste condizioni spariscono torna a tutto schermo. Un PC che parte già così, parte a finestre.
- Perché valga sullo schermo interno servono due impostazioni che decidiamo noi alla compilazione (schermo interno adatto alle finestre; modalità desktop supportata) e un file che dichiara il supporto alle finestre libere.
- Limite: un PC con tastiera e mouse semplice, senza touchpad, resterebbe a tutto schermo. Rimedio: una modifica nostra di poche righe perché conti anche il mouse.
- Il comando proposto nella prima stesura per forzare le finestre non funziona (smentito dalla verifica). Esiste invece una proprietà che forza la partenza a finestre: la si può legare a un parametro di avvio, come uscita di sicurezza facoltativa.
- Densità dello schermo: un solo valore, fissato all'avvio prima che parta la grafica.
- Conseguenza: la specifica "due modalità scelte al menu di avvio" è superata (orientamento dell'utente del 2026-11-27; testo nuovo della fase 4.5 da approvare).
- Fonte: `analisi/f-desktop.md`; verificato sui sorgenti scaricati (`DesktopDisplayModeController.kt`, valori dei flag in `build/release/aconfig/bp2a/`, `frameworks/base/core/res/res/values/config.xml`), con controllo a campione della sessione principale.
- Da provare solo dal vero (fase 4.5): comportamento della barra delle applicazioni; che cosa succede alle finestre aperte quando si stacca la tastiera; eventuale sfarfallio con una tastiera Bluetooth che si ricollega.

### g. Kernel mainline 7.3 — verdetto: si fa così, con accorgimenti noti

Analisi aggiunta il 2026-11-27 su richiesta dell'utente, dopo una segnalazione emersa nella ricerca sulla grafica.

- Android 17 non rifiuta un kernel 7.x: nei sorgenti non c'è alcun controllo che blocchi una versione più nuova di quelle provate da Google (al più scrive un avviso nei registri).
- Che cosa manca al kernel ufficiale rispetto a quelli di Android, e come si rimedia:

| Che cosa | Conseguenza | Rimedio |
|---|---|---|
| ashmem (memoria condivisa "vecchio stile"), tolto dal kernel ufficiale dalla 5.18 | Android 17 lo usa ancora in partenza: senza, le app non scambiano memoria | una proprietà impostata all'avvio (`sys.use_memfd`) fa usare ad Android il meccanismo moderno, che il 7.3 ha; più una riga nelle regole di sicurezza |
| gruppi di controllo "versione 1" per i processori | spenti in partenza nel 7.3; Android li usa | accendere l'opzione nella configurazione del kernel |
| moduli compressi (come li fa Debian) | Android non li sa caricare | moduli non compressi |
| Binder | con l'elenco dei dispositivi vuoto non compaiono i punti di accesso | driver tradizionale, fisso nel kernel, con i tre nomi di dispositivo elencati |
| funzioni solo dei kernel Android (file system incrementale, statistiche per app, limiti sul traffico dati) | non bloccano l'avvio; mancano avvisi sul consumo dati e alcune statistiche | nessuno: si accettano |

- La versione del kernel deve avere tre numeri (`7.3.0-…`), altrimenti alcuni componenti la leggono male.
- Rischi da provare solo avviando (fase 1.2): le regole SELinux di Android su un kernel 7.3; il caricamento all'avvio dei programmi di rete nel kernel (se uno fallisce, l'avvio si ferma).
- Non risultano prove pubbliche di Android 16 o 17 su un kernel ufficiale 6.18-7.x: saremmo fra i primi. Ripiego, se la fase 1.2 non passa: kernel della serie 6.18, l'ultima provata da Google; decisione da prendere con l'utente.
- Fonte: `analisi/g-kernel.md`; verificato sui sorgenti scaricati (`NetBpfLoad.cpp`, `system/core/libcutils/ashmem-dev.cpp`, `kernel/configs/`, `libprocessgroup`) e sulla configurazione del kernel 7.3, con controllo a campione della sessione principale.

## Questioni aperte

- Chromium compilato da noi: tempi reali di compilazione sul server, da misurare. I codec H.264 e AAC sono inclusi (decisione dell'utente del 2026-11-27; sono soggetti a brevetti: da rivedere solo se la distribuzione uscirà dall'uso personale).
- Alternativa scartata per ora: Debian con shell touch e Chromium, oppure Waydroid. Android è preferito per l'interfaccia nata per il touch, la gestione dell'energia e l'isolamento delle app.
- Aspetto visivo (idea rimandata, decisione dell'utente del 2026-12-02): per ora si resta sull'aspetto standard di AOSP. In futuro si potrà adottare come predefinito il tema «Electric Blue» di YASDE (`~/Documenti/YASDE/src/config/tema_fabbrica.c`): sfondo sfumato in diagonale `#030c1a` → `#0b3d6b`, colore di partenza di Material You fisso a `#38c6ff`, modo scuro predefinito; si aggancia all'overlay in `device/overlay-sistema/`. Il vetro e gli aloni di YASDE non si riproducono.
