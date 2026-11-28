# Elenco dei pacchetti di CHUWI-ANDROID — proposta da approvare

Stato: **PROPOSTA** (il file `elenco-approvato.txt` ha in testa `# STATO: PROPOSTA`).
Serve alla fase 1.6: «l'elenco dei pacchetti installati coincide con un elenco scritto e approvato dall'utente; un controllo automatico non trova componenti Google né proprietari».

Come leggerlo: la proposta parte dall'Android di riferimento già compilato (233 voci fra app, moduli aggiornabili e servizi HAL; 872 moduli in tutto) e tiene solo ciò che serve. Le tabelle dicono che cosa **resta**; in fondo c'è ciò che si **toglie** e le **domande** su cui deve decidere lei.

## Come si ottiene (in due righe)

AOSP non ha un comando per «togliere» un pacchetto da un prodotto: si può solo aggiungere. Quindi il nostro prodotto non parte dai prodotti completi di AOSP (quelli con telefono, rubrica, fotocamera, ecc.) ma dal loro strato più basso, il cuore di AOSP senza app visibili, e ci aggiunge solo ciò che è nelle tabelle (`frammento-prodotto.mk`). Il cuore di AOSP ha già dentro alcune app di servizio che non si possono togliere senza smontare il cuore: sono marcate «nucleo».

Categorie: **app visibile** (ha un'icona o è ciò che l'utente usa), **servizio** (app senza schermata propria, indispensabile al sistema), **nucleo** (servizio che AOSP stesso considera parte del cuore), **modulo aggiornabile** (APEX), **HAL** (programma che parla con l'hardware).

## 1. App visibili

| Pacchetto | Che cos'è | Categoria | Note |
|---|---|---|---|
| `Chromium` | il nostro browser, compilato da noi (cartella `app/browser/`) | app visibile | **non ancora in build**: voce `@opz`, il posto è la variabile `CHUWI_PACCHETTI_EXTRA`; nome del modulo da confermare |
| `webview` | WebView di sistema: il motore che le app usano per mostrare pagine web | servizio | già pronto in AOSP (`com.android.webview`, Chromium 145 di Google, precompilato): provvisorio, vedi dubbi |
| `DocumentsUI` | file manager (anche l'elenco «Download») | app visibile | |
| `PackageInstaller` | installa gli APK | app visibile | nucleo di AOSP |
| `LatinIME` | tastiera a schermo | app visibile | |
| `Settings` | Impostazioni | app visibile | |
| `Launcher3QuickStep` | schermata iniziale, con modalità a finestre e schermata dei Recenti | app visibile | è il Launcher3 di AOSP nella variante che gestisce i Recenti: la variante semplice (`Launcher3`) non li ha |
| `PrimoAvvio` | la nostra maschera di primo avvio (lingua, tastiera, fuso) | app visibile | **non ancora in build** (`app/primo-avvio/`): voce `@opz`; prende il posto di `Provision` |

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
| `android.hardware.bluetooth-service.default` | Bluetooth | HAL |
| `android.hardware.audio.service` | audio | HAL |
| `android.hardware.health-service.example`, `...health.storage-service.default` | batteria e stato della memoria | HAL (obbligatorio) |
| `android.hardware.security.keymint-service` | chiavi custodite in software (accettato 2026-11-27) | HAL |
| `android.hardware.drm-service-lazy.clearkey` | contenuti protetti di base | HAL |
| `android.hardware.usb-service.example` | USB | HAL |
| `android.hardware.lights-service.example` | luci e retroilluminazione (versione di prova di AOSP: l'HAL vero della luminosità è da scrivere) | HAL |
| `android.hidl.allocator@1.0-service` | memoria condivisa fra servizi vecchi | HAL |
| `android.system.suspend-service` | sospensione | nucleo (`base_system.mk:31`) |
| `android.hardware.sensors-service.multihal` (`@opz`) | sensori (versione dell'emulatore; l'HAL IIO è da scrivere) | HAL transitorio |
| `...graphics.composer3-service.ranchu`, `...graphics.allocator-service.ranchu`, `...allocator-service.minigbm` (`@opz`) | grafica dell'emulatore, finché non c'è quella nostra (fase 1.5) | HAL transitori |

## 5. Eccezioni al controllo Google/proprietari (approvarle è parte dell'approvazione)

Il controllo segnala quattro cose: componenti **Google**, **proprietari**, **senza sorgente** (precompilati), **firmware**. Sull'immagine di riferimento ne trova due, che l'elenco ammette:

| Componente | Perché lo segnala | Perché lo si ammette |
|---|---|---|
| `webview` | binario precompilato (Chromium 145 compilato da Google) | scelta già presa: WebView di AOSP per ora; sarà sostituito dal nostro Chromium |
| `Chromium` (futuro) | sarà importato come precompilato | lo compiliamo noi dai sorgenti ufficiali |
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
| Sistema che non serve (13) | `ManagedProvisioning`, `PrivateSpace`, `EyeDropper`, `ContactsPicker`, `CalendarProvider`, `BluetoothMidiService`, `BookmarkProvider`, `PartnerBookmarksProvider`, `SharedStorageBackup`, `DeviceDiagnostics`, `Traceur`, `EasterEgg`, `AccessibilityMenu` | invisibili o ridondanti con Chromium; senza una app che li usi |
| Solo emulatore o legati a un modello (62) | 3 app (`SdkSetup`, `MultiDisplayProvider`, `EmulatorRadioConfig`); 51 overlay (`*Emulation*` per i modelli Pixel, `DisplayCutout*`, `RanchuCommonOverlay`, `UwbOverlay`, `EmulatorTetheringConfigOverlay`, `TransparentNavigationBarOverlay`, `NotesRoleEnabledOverlay`, `FontNotoSerifSourceOverlay`, `NavigationBarMode2ButtonOverlay`, `goldfish_overlay_connectivity_gsi`); 6 HAL (radio, gnss, impronte e codec multimediali dell'emulatore, `identity-service.example`, `uwb-service`); 2 APEX (`hardware.uwb`, `hardware.threadnetwork-simulation-rcp`) | nessun valore fisso legato a un modello o a un emulatore |

Totale: 14 + 10 + 6 + 3 + 1 + 4 + 13 + 62 = 113. Il resto del riferimento (233 − 113 = 120 voci) resta.

(Il conteggio esatto, voce per voce, lo produce il controllo: `script/prove/controllo-pacchetti.sh <cartella>` sul riferimento elenca i 113 «estranei».)

## 7. Dubbi su cui deve decidere lei

Decisioni dell'utente del 2026-11-28 (l'elenco resta PROPOSTA fino all'approvazione complessiva, gate 1.6):
- dubbio 1, terminale: si sceglie un terminale libero già esistente (non uno scritto da noi); quale, si decide nel capitolo 4 (fase 4.3) su un confronto fra i candidati;
- dubbio 6, accessibilità: `AccessibilityMenu` per ora resta fuori;
- dubbio 3, motore del telefono: d'accordo a provare a toglierlo (`CHUWI_SECONDA_ONDATA=true`) appena c'è un'immagine che si avvia.

1. **Terminale.** Fra le app di base concordate c'era un terminale, ma AOSP non ne ha uno semplice: c'è solo `TerminalApp` in `packages/modules/Virtualization`, che avvia una macchina virtuale Linux (AVF), non adatta. Per ora **fuori**. Strade: scriverne uno nostro (app ad hoc), installarne uno da APK, o accontentarsi di `adb shell`.
2. **WebView e Chromium.** `webview` è un binario di Google (precompilato) e il controllo lo segnala: l'elenco lo ammette per ora. Va bene tenerlo così fino al nostro Chromium? Il nome del modulo del nostro browser va confermato.
3. **Seconda ondata della telefonia.** `TeleService`, `TelephonyProvider` e `CarrierConfig` sono il motore del telefono: senza modem non servono, ma senza provare l'avvio non si può dire che il sistema parta senza. Restano; quando c'è la prova d'avvio si impostano `CHUWI_SECONDA_ONDATA=true` e si prova a toglierli (si toglieranno anche dall'elenco).
4. **Cuore di AOSP che non si tocca.** Restano `ContactsProvider`, `E2eeContactKeysProvider`, `HTMLViewer`, `SecureElement`, `LocalTransport`, `WallpaperBackup` e simili perché sono dichiarati dal cuore (`base_system.mk`, `media_system.mk`). Per toglierli bisognerebbe scrivere un nostro cuore al posto di `media_system.mk`: vale la pena? (Guadagno: poche decine di MB; costo: manutenzione a ogni aggiornamento di AOSP.)
5. **Moduli aggiornabili inutili.** `adservices`, `healthfitness`, `ondevicepersonalization`, `virt`, `uwb`, `nfcservices`, `devicelock`, `telephonycore`, `neuralnetworks`, `npumanager` non servono all'uso previsto («NFC no» incluso), ma sono nelle liste di avvio del sistema; toglierli vuol dire cambiare quelle liste. Restano tutti; si possono studiare dopo le misure di dimensione.
6. **Accessibilità.** Ho tolto `AccessibilityMenu` (menu per chi ha difficoltà motorie): è invisibile ma è accessibilità. Lo rimettiamo?
7. **Verifica delle Impostazioni.** Ho tenuto `SettingsIntelligence`, `StorageManager`, `SoundPicker`, `CertInstaller`, `CredentialManager` perché le Impostazioni vi rimandano. Se vuole il minimo assoluto si tolgono, e si controlla che le voci relative non provochino errori (gate del capitolo 4).
8. **Navigazione.** Restano i due stili «tre tasti» e «gesti»; tolto il «due tasti».
9. **Avvio guidato.** Finché `PrimoAvvio` non è in build, nessuno segna il dispositivo come configurato: al momento dell'integrazione serve `Provision` (AOSP) o `PrimoAvvio` in `CHUWI_PACCHETTI_EXTRA`. Non l'ho messo nell'elenco per non avere due voci per lo stesso compito.
10. **Aggiornamenti.** Non ho incluso `update_engine`, `update_verifier` e simili (aggiornamenti A/B di un telefono): la live non li usa. Se l'immagine installabile li vorrà, tornano.
11. **Firmware.** Approvando l'elenco approva anche l'eccezione per i firmware Linux (blob senza sorgente): è già nelle scelte, ma il controllo li segnalerebbe.
12. **HAL.** La tabella 4 va allineata con il device tree (1-A): i servizi transitori `@opz` (grafica dell'emulatore, sensori) escono quando arrivano quelli nostri.

## 8. Controllo automatico

`script/prove/controllo-pacchetti.sh <cartella dei prodotti di build>` risponde `PACCHETTI: SI` o `PACCHETTI: NO (motivo)`:
(a) confronta app, moduli e HAL installati con `elenco-approvato.txt` nei due versi («estranei» e «mancanti»);
(b) segnala componenti Google (nomi `com.google.*`, `com.android.vending`, GMS e simili), proprietari (prefissi di produttori), senza sorgente (moduli precompilati, cartelle `vendor/` e `prebuilts/`), firmware e licenze registrate dalla build come proprietarie.
Con `--richiedi-approvato` risponde NO finché l'elenco è in stato PROPOSTA (è il modo per il gate 1.6). `--autoprova` verifica che la prova sappia dire sì e no.
