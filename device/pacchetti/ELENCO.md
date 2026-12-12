# Elenco dei pacchetti di CHUWI-ANDROID — proposta da approvare

Stato: **APPROVATO dall'utente il 2026-11-29** (il file `elenco-approvato.txt` ha in testa `# STATO: APPROVATO`).
Serve alla fase 1.6: «l'elenco dei pacchetti installati coincide con un elenco scritto e approvato dall'utente; un controllo automatico non trova componenti Google né proprietari».

Come leggerlo: la proposta parte dall'Android di riferimento già compilato (233 voci fra app, moduli aggiornabili e servizi HAL; 872 moduli in tutto) e tiene solo ciò che serve. Le tabelle dicono che cosa **resta**; in fondo c'è ciò che si **toglie** e le **domande** su cui deve decidere lei.

## Come si ottiene (in due righe)

AOSP non ha un comando per «togliere» un pacchetto da un prodotto: si può solo aggiungere. Quindi il nostro prodotto non parte dai prodotti completi di AOSP (quelli con telefono, rubrica, fotocamera, ecc.) ma dal loro strato più basso, il cuore di AOSP senza app visibili, e ci aggiunge solo ciò che è nelle tabelle (`frammento-prodotto.mk`). Il cuore di AOSP ha già dentro alcune app di servizio che non si possono togliere senza smontare il cuore: sono marcate «nucleo».

Categorie: **app visibile** (ha un'icona o è ciò che l'utente usa), **servizio** (app senza schermata propria, indispensabile al sistema), **nucleo** (servizio che AOSP stesso considera parte del cuore), **modulo aggiornabile** (APEX), **HAL** (programma che parla con l'hardware).

## 1. App visibili

| Pacchetto | Che cos'è | Categoria | Note |
|---|---|---|---|
| `Firefox` | il browser: Firefox ufficiale di Mozilla, APK x86_64 non modificato e con la firma di Mozilla (cartella `app/browser/`, `org.mozilla.firefox`), browser predefinito | app visibile | al posto di Chromium dal 2026-12-09 (R-A8, richiesta dell'utente; app di sistema in `/product`), se `scarica-firefox.sh` e `prepara-browser.sh` hanno preparato `prebuilt/`; non si aggiorna da solo |
| `ChuwiWebView` | WebView di sistema (`com.android.webview`), compilato da noi dai sorgenti di Chromium: il motore che le app usano per mostrare pagine web | servizio | prende il posto di `webview` di AOSP (`overrides`); `webview` resta nell'elenco come `@opz` solo per le build senza `prebuilt/` |
| `DocumentsUI` | file manager (anche l'elenco «Download») | app visibile | |
| `PackageInstaller` | installa gli APK | app visibile | nucleo di AOSP |
| `LatinIME` | tastiera a schermo | app visibile | |
| `Settings` | Impostazioni | app visibile | |
| `Launcher3QuickStep` | schermata iniziale, con modalità a finestre e schermata dei Recenti | app visibile | è il Launcher3 di AOSP nella variante che gestisce i Recenti: la variante semplice (`Launcher3`) non li ha; disposizione iniziale vuota (nessuna icona fissata di serie, overlay `chuwi_overlay_launcher`, TOC-31) |
| `PrimoAvvio` | la nostra maschera di primo avvio (lingua, tastiera, fuso) | app visibile | **non ancora in build** (`app/primo-avvio/`): voce `@opz`; prende il posto di `Provision` |
| `VLC` | riproduttore multimediale VLC per Android 3.7.1 (VideoLAN, GPL), APK ufficiale x86_64 precompilato (cartella `app/vlc/`) | app visibile | in ogni variante (`PRODUCT_PACKAGES`, dal 2026-12-09; prima solo build di sviluppo, deciso dall'utente il 2026-12-04): voce `@opz`; resta, solo nelle build di sviluppo (non nell'immagine amici, `CHUWI_IMMAGINE_AMICI=true`), lo spezzone di Big Buck Bunny (CC BY 3.0) che non è un pacchetto |

Nient'altro di visibile: nessun telefono, SMS, rubrica, calendario, e-mail, musica, galleria, fotocamera, sveglia, calcolatrice, sfondi animati.

## 2. Servizi di sistema (app senza schermata propria)

| Pacchetto | Che cos'è | Categoria | Perché resta |
|---|---|---|---|
| `framework-res` | testi, immagini e stili del sistema stesso | servizio | è «Android» |
| `SystemUI` | barra di stato, notifiche, impostazioni rapide, Recenti | servizio | senza non c'è interfaccia |
| `SettingsProvider` | archivio delle impostazioni | nucleo | |
| `SettingsIntelligence` | la ricerca dentro le Impostazioni | servizio | `Settings` la richiama (`packages/apps/Settings/res/values/config.xml:273`) |
| `ExternalStorageProvider` | fa vedere la memoria interna al file manager | servizio | senza, `DocumentsUI` non mostra i file |
| `DownloadProvider` | gestore dei download | nucleo | serve a browser e sistema (`base_system.mk:100`) |
| `ContactsProvider` | archivio contatti (nessuna app lo usa) | nucleo | `base_system.mk:91`: fa parte del cuore |
| `E2eeContactKeysProvider` | archivio di chiavi per i contatti | nucleo | `base_system.mk:105` |
| `UserDictionaryProvider` | dizionario personale della tastiera | servizio | la tastiera lo interroga |
| `Shell` | la shell che usa `adb` | nucleo | adb acceso in partenza (`base_system.mk:285`) |
| `InputDevices` | disposizioni di tastiera fisica | servizio | tastiere esterne |
| `KeyChain`, `CertInstaller` | archivio e installazione di certificati | servizio | Wi-Fi aziendali, VPN, siti |
| `FusedLocation` | posizione approssimata da Wi-Fi | servizio | caricato con `system_server` |
| `NetworkStack` | stato della rete (DHCP, controlli di connessione) | nucleo | `base_system.mk:246` |
| `CaptivePortalLogin` | pagina d'accesso dei Wi-Fi pubblici | servizio | Wi-Fi: sì |
| `VpnDialogs` | avvisi quando parte una VPN | servizio | |
| `PacProcessor`, `ProxyHandler` | proxy di rete automatico e manuale | servizio | |
| `MtpService` | trasferimento file via USB | servizio | USB: sì |
| `SoundPicker` | scelta dei suoni per le Impostazioni | servizio | `Settings` lo richiama |
| `ThemePicker` | "Sfondo e stile" di AOSP (include WallpaperPicker2): sfondo, colori, modo scuro, griglia (4-H2, approvato dall'utente il 2026-12-08) | app | `Settings` e Launcher3 (pressione lunga) lo richiamano |
| `ChuwiSfondi` | sfondi preinstallati, per ora Electric Blue (4-H3, approvato dall'utente il 2026-12-08) | app senza codice, nostra | `ThemePicker` ne legge le risorse |
| `ChuwiTemiStub` | colori predefiniti del selettore, con Electric Blue (4-H3, approvato dall'utente il 2026-12-08) | app senza codice, nostra | `ThemePicker` ne legge le risorse |
| `Diagnostica` | app con l'elenco dei componenti, il loro esito e il rapporto in zip (`app/diagnostica/`, binario 4-G) | app, nostra | voce `@opz`: solo build di sviluppo (userdebug/eng), spenta con `CHUWI_DIAGNOSTICA=0`, assente nelle varianti amici (`CHUWI_IMMAGINE_AMICI=true`, F5 di R-F, 2026-12-12) e di consegna (`CHUWI_CONSEGNA=true`, decisione del 2026-12-10); approvata il 2026-12-08 |
| `InstallaLive` | app "Installa AOSP Live": elenco dei dischi, doppia conferma, avanzamento e riavvio (`app/installa/`, R-I4); il lavoro sui dischi lo fa il motore in un dominio SELinux dedicato, non l'app | app, nostra | voce `@opz`: l'icona c'e' sempre, l'app lavora solo in live (`ro.boot.chuwi_live=1`), spenta con `CHUWI_INSTALLA=0`; approvata il 2026-12-11 (R-I) |
| `StorageManager` | gestione dello spazio | servizio | `Settings`, pagina Memoria |
| `CredentialManager` | gestione di password e chiavi d'accesso | servizio | il sistema lo dichiara (`android.software.credentials`) |
| `IntentResolver` | il selettore «apri con» | nucleo | `base_system.mk:143` |
| `TelecomShim` | gestione chiamate | servizio | serve anche senza telefono: `system_server` lo avvia se c'è il microfono (`SystemServer.java:1632-1637`), per il Bluetooth viva voce |
| `ModuleMetadata`, `StatementService`, `CompanionDeviceManager`, `HTMLViewer`, `SecureElement`, `ExtShared`, `BackupRestoreConfirmation`, `LocalTransport`, `WallpaperBackup`, `DynamicSystemInstallationService`, `AppSearchAiSealConfig` | piccoli servizi del cuore di AOSP | nucleo | dichiarati da `base_system.mk`, `base_product.mk`, `media_system.mk`, `media_system_ext.mk`: non si tolgono senza scrivere un cuore nostro (vedi dubbi) |
| `NavigationBarMode3ButtonOverlay`, `NavigationBarModeGesturalOverlay` | scelta fra tre tasti e gesti | servizio | richiesti dalle Impostazioni |
| `TeleService`, `TelephonyProvider`, `CarrierConfig` | il motore del telefono | servizio | **restano provvisoriamente**: non c'è modem, ma non si può dimostrare senza prova d'avvio che il sistema parta senza; vedi «seconda ondata» nei dubbi |

Voce speciale: `*__auto_generated_*` (`@opz`): piccoli file di configurazione che la build genera da sola per il nostro prodotto.

## 3. Moduli aggiornabili (APEX): restano tutti quelli del cuore

Sono i «mattoni» che Android aggiorna a pezzi. Non si tolgono a occhio: sono legati alle liste di avvio del sistema.

| Gruppo | Pacchetti |
|---|---|
| Esecuzione e lingua | `art`, `runtime`, `i18n`, `tzdata`, `conscrypt` |
| Rete | `wifi`, `bt`, `tethering`, `resolv`, `ipsec`, `adbd` |
| Contenuti e multimediale | `media`, `media.swcodec`, `mediaprovider`, `appsearch`, `permission`, `extservices` |
| Sistema | `os.statsd`, `profiling`, `uprobestats`, `scheduling`, `crashrecovery`, `configinfrastructure`, `sdkext`, `rkpd`, `webapp`, `devicelock` |
| Non usati ma legati al cuore | `adservices`, `healthfitness`, `ondevicepersonalization`, `neuralnetworks`, `npumanager`, `virt`, `uwb`, `nfcservices`, `telephonycore` |
| Prova richiesta da AOSP | `apex.cts.shim` (APEX di prova che i dispositivi con moduli aggiornabili devono avere) |
| Dal cuore (base_product, base_vendor) | `hardware.biometrics.fingerprint.virtual`, `hardware.cas` |
| HAL che ci servono (sistema, vendor) | `hardware.power`, `hardware.thermal`, `hardware.vibrator`, `hardware.gatekeeper.nonsecure`, `hardware.dumpstate` |
| HAL opzionali (`@opz`) | `hardware.contexthub`, `hardware.rebootescrow`, `hardware.authsecret`, `hardware.neuralnetworks` |

Tutti con prefisso `com.android.`.

## 4. HAL (servizi che parlano con l'hardware)

**Questa tabella va allineata con il device tree (binario 1-A)**, che decide l'elenco degli HAL: qui c'è la scelta fatta guardando l'Android di riferimento e le decisioni sugli HAL (FATTIBILITA.md, voce b).

| Pacchetto | Che cos'è | Categoria |
|---|---|---|
| `android.hardware.wifi-service`, `wpa_supplicant`, `hostapd` | Wi-Fi | HAL |
| `android.hardware.bluetooth-service.chuwi` | Bluetooth (derivato dall HAL di AOSP, `hal/bluetooth`) | HAL |
| `android.hardware.audio.service` | audio | HAL |
| `android.hardware.health-service.chuwi` (era `...health-service.example`, decisione dell'utente 2026-12-07; `hal/alimentazione`), `...health.storage-service.default` | batteria (con alimentatore dedotto se il kernel non ne espone) e stato della memoria | HAL (obbligatorio) |
| `android.hardware.security.keymint-service` | chiavi custodite in software (accettato 2026-11-27) | HAL |
| `android.hardware.drm-service-lazy.clearkey` | contenuti protetti di base | HAL |
| `android.hardware.usb-service.example` | USB | HAL |
| `android.hardware.lights-service.example` | luci e retroilluminazione (versione di prova di AOSP: l'HAL vero della luminosità è da scrivere) | HAL |
| `android.hidl.allocator@1.0-service` | memoria condivisa fra servizi vecchi | HAL |
| `android.system.suspend-service` | sospensione | nucleo (`base_system.mk:31`) |
| `android.hardware.sensors-service.chuwi` | sensori IIO (`hal/sensori`), con la tabella `60-sensor.hwdb` di systemd (LGPL, dato) e le nostre voci `61-sensor-chuwiandroid.hwdb` | HAL |
| `...graphics.composer3-service.ranchu`, `...graphics.allocator-service.ranchu`, `...allocator-service.minigbm` (`@opz`) | grafica dell'emulatore, finché non c'è quella nostra (fase 1.5) | HAL transitori |

## 5. Eccezioni al controllo Google/proprietari (approvarle è parte dell'approvazione)

Il controllo segnala quattro cose: componenti **Google**, **proprietari**, **senza sorgente** (precompilati), **firmware**. Sull'immagine di riferimento ne trova due, che l'elenco ammette:

| Componente | Perché lo segnala | Perché lo si ammette |
|---|---|---|
| `webview` | binario precompilato (Chromium 145 compilato da Google) | solo transitorio (`@opz`): sostituito da `ChuwiWebView` quando c'è `prebuilt/` di `app/browser` |
| `VLC` | APK ufficiale di VideoLAN, precompilato (`android_app_import`, firmato di nuovo con la chiave di sviluppo della build) | in ogni variante, firmato di nuovo con la chiave di prova di AOSP come tutto il resto (decisione dell'utente sulle chiavi di prova); GPL e senza servizi Google; sha256 fissato in `app/vlc/scarica-vlc.sh` e uguale a quello pubblicato da VideoLAN (decisione dell'utente del 2026-12-04) |
| `Firefox` | APK ufficiale di Mozilla, precompilato (`android_app_import`, `presigned` e `preprocessed`: la build non lo tocca, resta la firma di Mozilla) | richiesta dell'utente del 2026-12-09; MPL-2.0, nessun servizio Google obbligatorio; versione in `app/browser/VERSIONE-FIREFOX`, controlli in `app/browser/scarica-firefox.sh` |
| `ChuwiWebView` | importato come precompilato (`android_app_import`, firmato di nuovo con la chiave di sviluppo della build) | lo compiliamo noi dai sorgenti ufficiali di Chromium (`app/browser/`), codec H.264/AAC accesi (decisione del 2026-11-27) |
| `apex:com.android.apex.cts.shim` | precompilato di AOSP in `system/apex/shim/prebuilts` | APEX di prova vuoto che AOSP richiede |
| firmware (`firmware:*`, `modulo:linux_firmware_*`) | blob senza sorgente, licenze dei produttori | pacchetto completo dei firmware Linux: scelta già presa (capitolo 1.3); nell'immagine di riferimento non ce ne sono |

Nell'immagine di riferimento **non c'è nessun componente Google**: in AOSP i moduli aggiornabili si chiamano `com.android.*`, le varianti `com.google.android.*` esistono solo nelle build di Google. I nomi con «google» che compaiono (`libgooglecamerahal`, `android.hardware.camera.provider@2.7-service-google`) sono codice aperto di AOSP (`hardware/google/camera`) e comunque escono con la fotocamera.

## 6. Che cosa si toglie rispetto al riferimento (113 voci)

| Gruppo | Voci tolte | Motivo |
|---|---|---|
| Telefono, messaggi, rubrica (14) | app `Dialer`, `Contacts`, `messaging`, `MmsService`, `Stk`, `ONS`, `CarrierDefaultApp`, `SimAppDialog`, `CellBroadcastLegacyApp`, `CallLogBackup`, `BlockedNumberProvider`, `ImsServiceEntitlement`, `EmergencyInfo`; APEX `cellbroadcast` | niente modem; `system_server` avvia MMS e telefonia solo se il dispositivo dichiara la funzione (`SystemServer.java:3082, 3608`); l'APEX `cellbroadcast` arriva solo da `telephony_system.mk` |
| App visibili non concordate (10) | `Browser2` (browser di prova del WebView), `Calendar`, `DeskClock`, `Gallery2`, `Music`, `QuickSearchBox`, `PhotoTable`, `BasicDreams` (salvaschermo), `MusicFX` (equalizzatore), `DownloadProviderUi` | non sono nell'elenco delle app di base; i download li mostra già `DocumentsUI` (`packages/apps/DocumentsUI/AndroidManifest.xml:233`) |
| Fotocamera (6) | app `Camera2`, `CameraExtensionsProxy`, `DeviceAsWebcam`; HAL `camera.provider.ranchu`, `camera.provider.ranchu_minigbm`, `camera.provider@2.7-service-google` | arriva al capitolo 5 (`cameraserver` resta) |
| Stampa (3) | `BuiltInPrintService`, `PrintSpooler`, `PrintRecommendationService` | stampa: no |
| NFC (1) | `Tag` | NFC: no (il modulo `nfcservices` resta, vedi dubbi) |
| Sfondi e temi (4) | `LiveWallpapersPicker`, `ThemePicker`, `WallpaperCropper`, `AvatarPicker` | niente sfondi animati; sfondo fisso |
| Sistema che non serve (13) | `ManagedProvisioning`, `PrivateSpace`, `EyeDropper`, `ContactsPicker`, `CalendarProvider`, `BluetoothMidiService`, `BookmarkProvider`, `PartnerBookmarksProvider`, `SharedStorageBackup`, `DeviceDiagnostics`, `Traceur`, `EasterEgg`, `AccessibilityMenu` | invisibili o ridondanti con il browser; senza una app che li usi |
| Solo emulatore o legati a un modello (62) | 3 app (`SdkSetup`, `MultiDisplayProvider`, `EmulatorRadioConfig`); 51 overlay (`*Emulation*` per i modelli Pixel, `DisplayCutout*`, `RanchuCommonOverlay`, `UwbOverlay`, `EmulatorTetheringConfigOverlay`, `TransparentNavigationBarOverlay`, `NotesRoleEnabledOverlay`, `FontNotoSerifSourceOverlay`, `NavigationBarMode2ButtonOverlay`, `goldfish_overlay_connectivity_gsi`); 6 HAL (radio, gnss, impronte e codec multimediali dell'emulatore, `identity-service.example`, `uwb-service`); 2 APEX (`hardware.uwb`, `hardware.threadnetwork-simulation-rcp`) | nessun valore fisso legato a un modello o a un emulatore |

Totale: 14 + 10 + 6 + 3 + 1 + 4 + 13 + 62 = 113. Il resto del riferimento (233 − 113 = 120 voci) resta.

(Il conteggio esatto, voce per voce, lo produce il controllo: `script/prove/controllo-pacchetti.sh <cartella>` sul riferimento elenca i 113 «estranei».)

## 7. Dubbi su cui deve decidere lei

Decisioni dell'utente del 2026-11-28 (l'elenco resta PROPOSTA fino all'approvazione complessiva, gate 1.6):
- dubbio 1, terminale: si sceglie un terminale libero già esistente (non uno scritto da noi); quale, si decide nel capitolo 4 (fase 4.3) su un confronto fra i candidati;
- dubbio 6, accessibilità: `AccessibilityMenu` per ora resta fuori;
- dubbio 3, motore del telefono: d'accordo a provare a toglierlo (`CHUWI_SECONDA_ONDATA=true`) appena c'è un'immagine che si avvia.

Decisioni dell'utente del 2026-11-29 (applicate in questo file e nell'elenco):
- dubbio 2, WebView precompilato: resta, provvisorio fino al nostro Chromium (capitolo 4);
- dubbio 4, cuore di AOSP (`ContactsProvider`, `HTMLViewer`, `SecureElement`, `WallpaperBackup` e simili): restano, nessun cuore nostro; quindi `com.android.se` resta e il suo rifiuto sulla cache di compilazione è fra il rumore noto del registro SELinux (`grafica/LEGGIMI.md`), senza regole;
- dubbio 5, moduli aggiornabili inutili: restano ora; si riguardano dopo le misure di dimensione (peso: 96,6 MB, 94 MiB, circa l'1,8 % dei 5269 MiB di file installati);
- dubbio 7 (`SettingsIntelligence`, `StorageManager`, `SoundPicker`, `CertInstaller`, `CredentialManager`): restano;
- dubbio 9, avvio guidato: `Provision` di AOSP sta nell'immagine ora (già così: `CHUWI_PACCHETTI_EXTRA ?= Provision` in `device/chuwiandroid_x86_64.mk`, il dispositivo risulta configurato per quella via, nessun doppione) ed è sostituito da `PrimoAvvio` quando questo sarà integrato; in elenco è voce normale, non più opzionale;
- dubbio 11, firmware Linux: eccezione confermata;
- dubbio 3, telefonia: **resta** (decisione del 2026-11-29: guadagno minimo, app che interrogano il telefono non provate); se ne riparla al capitolo 4 con il browser nostro (misure sotto, §10);
- già decisi e invariati: 1, 6, 8, sfondo fisso.

1. **Terminale.** Fra le app di base concordate c'era un terminale, ma AOSP non ne ha uno semplice: c'è solo `TerminalApp` in `packages/modules/Virtualization`, che avvia una macchina virtuale Linux (AVF), non adatta. Per ora **fuori**. Strade: scriverne uno nostro (app ad hoc), installarne uno da APK, o accontentarsi di `adb shell`.
2. **WebView e Chromium.** `webview` è un binario di Google (precompilato) e il controllo lo segnala: l'elenco lo ammette per ora. Va bene tenerlo così fino al nostro Chromium? Il nome del modulo del nostro browser va confermato.
3. **Seconda ondata della telefonia.** `TeleService`, `TelephonyProvider` e `CarrierConfig` sono il motore del telefono: senza modem non servono, ma senza provare l'avvio non si può dire che il sistema parta senza. Restano; quando c'è la prova d'avvio si impostano `CHUWI_SECONDA_ONDATA=true` e si prova a toglierli (si toglieranno anche dall'elenco).
4. **Cuore di AOSP che non si tocca.** Restano `ContactsProvider`, `E2eeContactKeysProvider`, `HTMLViewer`, `SecureElement`, `LocalTransport`, `WallpaperBackup` e simili perché sono dichiarati dal cuore (`base_system.mk`, `media_system.mk`). Per toglierli bisognerebbe scrivere un nostro cuore al posto di `media_system.mk`: vale la pena? (Guadagno: poche decine di MB; costo: manutenzione a ogni aggiornamento di AOSP.)
5. **Moduli aggiornabili inutili.** `adservices`, `healthfitness`, `ondevicepersonalization`, `virt`, `uwb`, `nfcservices`, `devicelock`, `telephonycore`, `neuralnetworks`, `npumanager` non servono all'uso previsto («NFC no» incluso), ma sono nelle liste di avvio del sistema; toglierli vuol dire cambiare quelle liste. Restano tutti; si possono studiare dopo le misure di dimensione.
6. **Accessibilità.** Ho tolto `AccessibilityMenu` (menu per chi ha difficoltà motorie): è invisibile ma è accessibilità. Lo rimettiamo?
7. **Verifica delle Impostazioni.** Ho tenuto `SettingsIntelligence`, `StorageManager`, `SoundPicker`, `CertInstaller`, `CredentialManager` perché le Impostazioni vi rimandano. Se vuole il minimo assoluto si tolgono, e si controlla che le voci relative non provochino errori (gate del capitolo 4).
8. **Navigazione.** Restano i due stili «tre tasti» e «gesti»; tolto il «due tasti».
9. **Avvio guidato.** *(Deciso il 2026-11-29.)* Finché `PrimoAvvio` non è in build, `Provision` (AOSP) segna il dispositivo come configurato: sta già nell'immagine tramite `CHUWI_PACCHETTI_EXTRA` ed è voce dell'elenco; sarà sostituito da `PrimoAvvio` all'integrazione (una voce al posto dell'altra, mai due insieme).
10. **Aggiornamenti.** Non ho incluso `update_engine`, `update_verifier` e simili (aggiornamenti A/B di un telefono): la live non li usa. Se l'immagine installabile li vorrà, tornano.
11. **Firmware.** Approvando l'elenco approva anche l'eccezione per i firmware Linux (blob senza sorgente): è già nelle scelte, ma il controllo li segnalerebbe.
12. **HAL.** La tabella 4 va allineata con il device tree (1-A): i servizi transitori `@opz` (grafica dell'emulatore, sensori) escono quando arrivano quelli nostri.

## 8. Controllo automatico

`script/prove/controllo-pacchetti.sh <cartella dei prodotti di build>` risponde `PACCHETTI: SI` o `PACCHETTI: NO (motivo)`:
(a) confronta app, moduli e HAL installati con `elenco-approvato.txt` nei due versi («estranei» e «mancanti»);
(b) segnala componenti Google (nomi `com.google.*`, `com.android.vending`, GMS e simili), proprietari (prefissi di produttori), senza sorgente (moduli precompilati, cartelle `vendor/` e `prebuilts/`), firmware e licenze registrate dalla build come proprietarie.
Con `--richiedi-approvato` risponde NO finché l'elenco è in stato PROPOSTA (è il modo per il gate 1.6). `--autoprova` verifica che la prova sappia dire sì e no.

## 9. Allineamento fra elenco e immagine (2026-11-29, preparazione della 1.6)

Sull'immagine compilata il controllo dava 8 voci installate e non nell'elenco («estranei») e 8 nell'elenco e non installate («mancanti»). Decise così, con il motivo; non sono dubbi, sono scelte tecniche (lei le può rivedere):

| Voce | Esito del controllo | Decisione | Motivo |
|---|---|---|---|
| `Provision` | estraneo | **aggiunta all'elenco** (voce normale, decisione dell'utente del 2026-11-29) | segna il tablet come «già configurato» finché non c'è la nostra maschera di primo avvio (`PrimoAvvio`); poi esce al suo posto |
| `com.android.hardware.audio` (APEX) | estraneo | **aggiunta** | è l'audio: il sistema non parte senza un servizio audio |
| `...graphics.composer.drm_hwcomposer` (APEX) | estraneo | **aggiunta** | è la nostra grafica (composizione dello schermo) |
| `...keymint.rust_nonsecure` (APEX) | estraneo | **aggiunta** | chiavi custodite in software, già accettato il 2026-11-27 |
| `...hardware.memtrack` (APEX) | estraneo | **aggiunta** | contabilità della memoria grafica (la chiede il sistema) |
| `...security.authgraph`, `...security.secretkeeper` (APEX) | estranei | **aggiunte** | servizi di sicurezza di cui keymint e gatekeeper hanno bisogno |
| `...hardware.usb` (APEX) | estraneo | **aggiunta** | USB |
| `...hardware.vibrator` (APEX) | mancante | **tolta dall'elenco** | il tablet non ha il motorino di vibrazione; il sistema parte senza |
| `...hardware.dumpstate` (APEX) | mancante | **tolta dall'elenco** | serve solo ai rapporti d'errore completi (bugreport); il sistema parte senza (non provato `adb bugreport`) |
| `android.hardware.audio.service`, `...keymint-service`, `...usb-service.example` (HAL) | mancanti | **tolte dall'elenco** | sono i vecchi nomi: l'immagine ha gli stessi servizi dentro agli APEX qui sopra |
| `android.hardware.wifi-service` (HAL) | mancante | **resta, ma opzionale** | arriva con il Wi-Fi (capitolo 3); oggi l'immagine ha solo `wpa_supplicant` e `hostapd` |
| `android.hardware.lights-service.example` (HAL) | mancante | **resta, ma opzionale** | arriva con l'HAL vero della luminosità (capitolo 3) |
| `android.hardware.health.storage-service.default` (HAL) | mancante | **resta, ma opzionale** | stato di salute della memoria: non serve all'avvio |

Dopo questi cambi: 0 estranei, 0 mancanti.

## 10. Pacchetti dubbi: misure e decisioni

Nessuno di questi è stato tolto o aggiunto: li ho misurati e descritti (che cosa fa, quanto pesa, che cosa si perde togliendolo). **Decisioni dell'utente del 2026-11-29: restano tutti nell'immagine** (`SecureElement` e il cuore di AOSP, i moduli aggiornabili per ora, `webview` fino al nostro Chromium, gli strumenti `userdebug`); **resta in sospeso solo la telefonia**, che decide dopo le misure prima/dopo qui sotto. Spazio totale dell'immagine: misure di `script/prove/misure-gate.sh` (sotto e nel rapporto della sessione).

| Pacchetto | Che cos'è, in parole semplici | Peso | Che cosa si perde togliendolo | Altri effetti |
|---|---|---|---|---|
| **`SecureElement`** (`com.android.se`) | gestisce i «chip di sicurezza» (pagamenti con il telefono, carte intelligenti) | 164 KB | niente, finché non c'è un lettore NFC o una carta: il tablet non ha nulla del genere in programma | in `userdebug` parte da solo ad ogni avvio e prova a scrivere una cache di compilazione che SELinux non gli permette: nessun errore visibile, solo una riga nel registro |
| **`TeleService`, `TelephonyProvider`, `CarrierConfig`** («seconda ondata») | il motore del telefono: chiamate, SMS, SIM | circa 10,6 MB | niente su un tablet senza modem; le Impostazioni non mostrano più le voci del telefono | misurato e provato in enforcing: vedi sotto, «seconda ondata» |
| `ContactsProvider`, `E2eeContactKeysProvider` | archivio dei contatti e delle loro chiavi; nessuna app lo usa | 0,96 MB | se un giorno si vuole una rubrica, bisogna rimetterli | sono nel «cuore» di AOSP: per toglierli si cambia il cuore |
| `HTMLViewer` | mostra file HTML locali (aprire un `.html` dal file manager) | 276 KB | si apre il file con il browser (Firefox) o non si apre | |
| `LocalTransport`, `WallpaperBackup`, `BackupRestoreConfirmation` | copia di sicurezza e ripristino delle app e dello sfondo | 0,7 MB | niente backup dei dati delle app | la live non ha backup |
| `StatementService` | controlla che un sito «appartenga» a un'app (collegamenti diretti) | 2,0 MB | i link dei siti non aprono l'app giusta; con un solo browser nessuna differenza | |
| `CompanionDeviceManager` | associa accessori (orologi, cuffie, tastiere) con un permesso unico | 1,6 MB | alcune app di accessori non possono associarli | il Bluetooth normale funziona uguale |
| `DynamicSystemInstallationService` | installa un sistema Android di prova accanto al principale | 180 KB | niente prove di sistemi alternativi | |
| `AppSearchAiSealConfig` | configurazione di una ricerca interna del sistema | 16 KB | niente di visibile | |
| Moduli aggiornabili inutili: `adservices` (22 MB), `healthfitness` (17 MB), `ondevicepersonalization` (16 MB), `nfcservices` (10 MB), `uwb` (7 MB), `devicelock` (6 MB), `npumanager` (6 MB), `neuralnetworks` (6 MB), `telephonycore` (5 MB), `virt` (1 MB) | pubblicità, salute, personalizzazione, NFC, ultra-banda, blocco finanziato, acceleratori di calcolo, telefonia, macchine virtuali | circa 96 MB in tutto | niente di ciò che il tablet fa oggi | sono nelle liste di avvio del sistema: togliere un modulo vuol dire cambiare quelle liste |
| `webview` | il motore con cui le app mostrano pagine web (binario di Google) | 326 MB nell'immagine | le app che mostrano pagine web smetterebbero di farlo | provvisorio: lo sostituisce il nostro Chromium (dubbio 2) |
| Strumenti di sviluppo nella build `userdebug` (librerie dei controlli di memoria `libclang_rt.asan/ubsan`, `adb root`, `su`) | servono a provare e a trovare errori | alcuni MB | in una build «user» non ci sono | il controllo li ammette come eccezioni documentate |

### Seconda ondata della telefonia: misure prima/dopo

Prova del 2026-11-29: immagine compilata con `CHUWI_SECONDA_ONDATA=true` (tolti `TeleService`, `TelephonyProvider`, `CarrierConfig`), avviata in QEMU con SELinux enforcing. **Proposta, non attiva**: l'elenco e il predefinito restano con la telefonia.

| Misura (`script/prove/misure-gate.sh`, mediana di 3 avvii) | Con telefonia (predefinita) | Senza telefonia |
|---|---|---|
| File installati + kernel + ramdisk | 5269 MiB | 5258 MiB (-11 MiB) |
| Immagini di partizione compresse | 2873 MiB | 2868 MiB (-5 MiB) |
| Memoria occupata a riposo | 1040 MiB (1040 / 1039 / 1040) | 1019 MiB (1010 / 1019 / 1027): -21 MiB |
| Tempo fino alla home | 5,5 s (5,4 / 5,5 / 5,5) | 7,6 s (8,5 / 7,6 / 5,4) |

Il tempo di avvio oscilla di qualche secondo da un avvio all'altro (la VM gira su un server condiviso): la differenza di tempo non e' significativa e quella di memoria (21 MiB) e' dello stesso ordine della variazione fra avvii (1010-1027 MiB); quella di spazio e' certa ma piccola. Esiti senza telefonia: `avvio-qemu.sh` AVVIO: SI, `moduli-automatici.sh` MODULI: SI, nessuna `FATAL EXCEPTION` ne' ANR nel registro, `getenforce` = Enforcing; `controllo-pacchetti.sh` dice 3 mancanti (esattamente i tre tolti: si toglierebbero anche dall'elenco). Si perde: un tablet senza modem non perde nulla di visibile; non sono state provate app che interrogano il servizio telefonico (`TelephonyManager`), che senza il motore del telefono possono rispondere «nessun servizio». Guadagno piccolo (5 MiB di immagine compressa su 2,9 GiB, 11 MiB di file): decide l'utente se vale il rischio.

## 11. Aggiunta del 2026-12-08 (R-A6, screenshot)

| Pacchetto | Che cos'è | Categoria | Note |
|---|---|---|---|
| `chuwi_overlay_cattura` | nostro overlay di `SystemUI` (`device/overlay-cattura`): accende `config_enableLargeScreenScreencapture` | servizio | senza, sul tablet il riquadro "Registra schermo" registra soltanto; con l'overlay apre la barra di cattura (screenshot intero o di una porzione, registrazione). Approvato dall'utente con R-A6 |
