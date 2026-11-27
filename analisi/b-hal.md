# Analisi 0.6b - HAL generici (esclusi grafica e fotocamere)

Data: 27 novembre 2026. Legenda: VERIFICATO = letto alla fonte oggi; DEDOTTO = ricavato da più indizi, non letto in una fonte unica.
Abbreviazioni degli indirizzi (tutti letti in rete, nessun clone):
- `HI` = https://android.googlesource.com/platform/hardware/interfaces/+/refs/heads/android17-release/
- `HIm` = lo stesso con `main` al posto di `android17-release` (dove lo dico).
- `CF` = https://android.googlesource.com/device/google/cuttlefish/+/refs/heads/main/
- `GF` = https://android.googlesource.com/device/generic/goldfish/+/refs/heads/main/
- `ZD` = https://github.com/Project-Zendroid/vendor-hardware-interfaces (ramo `zendroid16`, Android 16)
- `GD` = https://github.com/GloDroid/glodroid_configuration (cartella `common/`)

## Domanda
Per Wi-Fi, Bluetooth, audio, sensori, batteria, luci/tasti/sospensione e gli altri HAL obbligatori di Android 16/17 su un PC x86_64 con kernel mainline: quale HAL usare, se è già in AOSP o va preso fuori (licenza, manutenzione, interfacce AIDL), con il Chuwi N100 come banco di prova.

## Risposta breve
- In AOSP (ramo `android17-release`) ci sono già, in AIDL e con licenza Apache-2.0: Bluetooth (davvero generico), health, power, thermal, usb, boot, memtrack, keymint/gatekeeper software, audio core+effetti, sospensione. VERIFICATO.
- Wi-Fi: non serve l'HAL vendor. Il framework Wi-Fi sa lavorare senza (usa `wifi.interface`, default `wlan0`) e GloDroid fa così. Servono solo `wpa_supplicant`, `hostapd`, `wificond`, tutti in AOSP. VERIFICATO.
- Audio: l'HAL AIDL di AOSP usa tinyalsa ma ha scheda 0 / dispositivo 0 scritti nel codice: serve una piccola patch nostra per renderlo generico. Il resto (USB audio, Bluetooth audio, r_submix) è già generico.
- Sensori: l'HAL di AOSP è finto (valori costanti). Va scritto un HAL IIO nostro; esiste un riferimento AIDL con licenza Apache-2.0 (Intel/Zendroid), da leggere, non da includere così com'è.
- Luci (retroilluminazione): l'HAL di AOSP non scrive su sysfs. Va scritto il nostro (50-100 righe: scegliere `/sys/class/backlight/*`).
- Sospensione: `android.system.suspend` scrive sempre `mem`; s2idle o deep si sceglie col kernel (`mem_sleep`). Nessun HAL da scrivere.
- Il matrice di compatibilità (FCM 202604) non impone la presenza degli HAL: nel controllo della build il manifest del dispositivo viene confrontato col matrice solo per sepolicy e (se richiesto) kernel; un HAL mancante non fa fallire la build. CONFERMATO sui sorgenti (vedi "Verifica sui sorgenti"). Non servono tutti gli HAL del matrice: né goldfish né Cuttlefish li dichiarano tutti.

## Tabella riassuntiva
| Componente | HAL proposto | Dove sta | Licenza | Stato | Certezza |
|---|---|---|---|---|---|
| Wi-Fi | nessun `IWifi`; solo `wpa_supplicant`+`hostapd`+`wificond` (nl80211) | `external/wpa_supplicant_8`, framework Wi-Fi | BSD / Apache-2.0 | mantenuto da Google | alta |
| Bluetooth | `android.hardware.bluetooth-service.default` + `bluetooth.audio-impl` | AOSP `HI`bluetooth/aidl/default | Apache-2.0 | mantenuto | alta |
| Audio | `com.android.hardware.audio` (AIDL) con patch scheda/dispositivo | AOSP `HI`audio/aidl/default | Apache-2.0 | mantenuto; patch nostra | media |
| Sensori | HAL IIO nostro su base `Sensors`/`Sensor` AOSP; riferimento Zendroid | `HI`sensors/aidl/default + `ZD`/sensors/aidl | Apache-2.0 (libiio LGPL-2.1+ evitare) | riferimento attivo ma piccolo | media |
| Batteria | `android.hardware.health-service.example` | AOSP `HI`health/aidl/default | Apache-2.0 | mantenuto | alta |
| Luci | HAL lights nostro (sysfs backlight) | modello: `HI`light/aidl/default (Rust) + `ZD`/lights/aidl | Apache-2.0 | da scrivere | alta |
| Sospensione | `android.system.suspend-service` + `mem_sleep` del kernel | `system/hardware/interfaces/suspend/aidl/default` | Apache-2.0 | mantenuto | alta |
| Power/PowerStats | `android.hardware.power-service.example` (+ stats) | `HI`power/aidl/default, `HI`power/stats/aidl/default | Apache-2.0 | mantenuto | alta |
| Keymint/gatekeeper | `keymint-service.nonsecure` (Rust) + `gatekeeper-service.nonsecure` | `HI`security/keymint/aidl/default, `HI`gatekeeper/aidl/software | Apache-2.0 | mantenuto | alta |
| Boot control | NON dichiarato su un dispositivo non A/B (come goldfish) | `HI`boot/aidl/default solo se A/B con `misc` | Apache-2.0 | confermato dai sorgenti | alta |
| Altri (thermal, usb, memtrack, drm clearkey...) | esempi AOSP | vedi sezione 7 | Apache-2.0 | mantenuti | media |

## 1. Wi-Fi
Verdetto: si fa così: niente HAL `android.hardware.wifi` (non lo dichiariamo nel manifest); si installano `wpa_supplicant` (con il servizio AIDL `android.hardware.wifi.supplicant`), `hostapd`, `wificond`, `libwpa_client`, proprietà `wifi.interface=wlan0`, file `android.hardware.wifi.xml`. Ripiego su: HAL `android.hardware.wifi-service` con la libreria vendor minimale di goldfish (`libwifi-hal-emu`) resa generica (oggi elenca solo "wlan0","wlan1").
Fatti:
- Il framework controlla se l'HAL è dichiarato (`ServiceManager.isDeclared`); se no, in `WifiNative` stampa "Vendor Hal not supported" e restituisce il nome da `wifi.interface` (default `wlan0`). VERIFICATO: https://android.googlesource.com/platform/packages/modules/Wifi/+/refs/heads/android17-release/service/java/com/android/server/wifi/WifiNative.java (funzione `handleIfaceCreationWhenVendorHalNotSupported`, 8 occorrenze della stringa) e `.../service/java/com/android/server/wifi/hal/WifiHalAidlImpl.java` (`serviceDeclared`).
- `libwifi-hal` sceglie la parte vendor in base a `BOARD_WLAN_DEVICE`; senza valore usa `libwifi-hal-fallback`, che risponde `WIFI_ERROR_NOT_SUPPORTED`. VERIFICATO: https://android.googlesource.com/platform/frameworks/opt/net/wifi/+/refs/heads/main/libwifi_hal/Android.bp e `.../libwifi_hal/wifi_hal_fallback.cpp`.
- Quindi il servizio `android.hardware.wifi-service` con il solo fallback NON parte bene: `init_wifi_vendor_hal_func_table` risponde NOT_SUPPORTED e il caricamento della libreria vendor viene scartato; anche con le funzioni a stub, `WifiLegacyHal::start()` fallirebbe in `wifi_initialize` ("Failed to retrieve global handle"). VERIFICATO leggendo `HIm`wifi/aidl/default/wifi_legacy_hal.cpp, `wifi_legacy_hal_stubs.cpp`, `wifi_legacy_hal_factory.cpp`. Non mettere il servizio senza una libreria vendor vera.
- `wpa_supplicant` ha già `Android.bp` in AOSP, compila `driver_nl80211*.c` sempre; il macro `nl80211_driver` (Cuttlefish usa `CONFIG_DRIVER_NL80211_QCA`) è facoltativo. VERIFICATO: https://android.googlesource.com/platform/external/wpa_supplicant_8/+/refs/heads/main/wpa_supplicant/Android.bp (righe con `driver_nl80211.c`, `soong_config_variable("wpa_supplicant","nl80211_driver")`). Servizio AIDL `android.hardware.wifi.supplicant-V4`. Licenza BSD (file `MODULE_LICENSE_BSD_LIKE`).
- Precedenti: GloDroid installa solo `libwpa_client wpa_supplicant hostapd wificond` e nessun `wifi-service` (`GD`/wifi/device.mk). Cuttlefish usa invece l'HAL con la libreria goldfish (`CF`shared/device.mk: `com.android.hardware.wifi`, `ro.vendor.wifi_impl=...`); la libreria è in `GF`wifi/wifi_hal (Apache-2.0, usa libnl, nome interfaccia fisso). VERIFICATO.
- Per iwlwifi (mainline) serve solo che il modulo e il firmware siano caricati: l'interfaccia compare come `wlan0` (nome per senza udev: DEDOTTO). Il caricamento moduli/firmware è nella ricerca 0.6a.
- Cosa si perde senza HAL (DEDOTTO): statistiche del collegamento, filtri pacchetti, modalità chip simultanee, motivi di risveglio, regole di paese via HAL (da verificare come passa il country code: vedi "Da verificare").
Certezza: alta per il comportamento senza HAL; media per le funzioni perse.

## 2. Bluetooth
Verdetto: si fa così: `android.hardware.bluetooth-service.default` di AOSP (generico) più `android.hardware.bluetooth.audio-impl` per A2DP software; nessun HAL esterno.
- Come parla al kernel: socket `AF_BLUETOOTH`/`BTPROTO_HCI`, canale di controllo `HCI_CHANNEL_CONTROL` per leggere la lista dei controller (`MGMT_OP_READ_INDEX_LIST`) e aspettare `INDEX_ADDED`, poi `HCI_CHANNEL_USER` sul controller; sblocca il Bluetooth con `/dev/rfkill`; accetta `hci0` o un indice più alto; se fallisce prova un percorso `/dev` predefinito. VERIFICATO: `HI`bluetooth/aidl/default/net_bluetooth_mgmt.cpp, `BluetoothHci.cpp` (messaggio "Unable to open Linux interface, trying default path"), `net_bluetooth_mgmt.h` (`openHci(int hci_interface = 0)`).
- Servizio vendor con `NET_ADMIN`, manifest `android.hardware.bluetooth` `IBluetoothHci/default`. VERIFICATO: `bluetooth-service-default.rc` e `.xml` nella stessa cartella.
- Cuttlefish e GloDroid lo installano così (`CF`shared/device.mk, `GD`/bluetooth/device.mk: `bluetooth-service.default`, `bluetooth.audio-impl`). GloDroid porta una patch "HCI: Fix improper rfkill handling" su `hardware/interfaces` (nome letto, contenuto no): da confrontare con il codice attuale.
- Il matrice 202604 elenca anche `bluetooth.audio` 3-6, `ranging`, `socket`, `gatt`, `finder`, `lmp_event`: sono HAL per funzioni facoltative (DEDOTTO), non per il Bluetooth di base. VERIFICATO l'elenco: `HI`compatibility_matrices/compatibility_matrix.202604.xml.
- Per l'AX201 servono `btusb`, `btintel` e il firmware (`intel/ibt-*`): ricerca 0.6a.
Certezza: alta.

## 3. Audio
Verdetto: si fa così: `com.android.hardware.audio` (HAL AIDL `android.hardware.audio.core` + `audio.effect`, moduli primary/usb/r_submix/bluetooth/stub, tinyalsa v2) con UNA patch nostra (15-25 righe, vedi verifica): scheda e dispositivo del modulo "primary" letti da proprietà impostate all'avvio da uno script init (non più fissi a 0/0). Ripiego su: un nostro modulo derivato da `ModuleAlsa` (come fa `ModuleUsb`) che enumera tutte le schede.
- Cosa offre AOSP (VERIFICATO, `HI`audio/aidl/default): cartelle `alsa/` (Mixer, ModuleAlsa, StreamAlsa), `usb/` (ModuleUsb, riconosce schede USB collegate a caldo), `primary/` (StreamPrimary su tinyalsa), `r_submix/`, `bluetooth/`, `stub/`, `apex/com.android.hardware.audio`; servizio `android.hardware.audio.service-aidl.example` che crea i moduli dal file `audio_policy_configuration.xml`.
- Limite: `PrimaryMixer::kAlsaCard = 0` e `kAlsaDevice = 0` (`primary/PrimaryMixer.h`); `StreamPrimary` usa `kDefaultCardAndDeviceId` a meno che l'indirizzo della periferica contenga `CARD_%d_DEV_%d` (`primary/StreamPrimary.cpp`). Su un PC dove la scheda 0 è l'HDMI della GPU l'audio non esce dall'altoparlante. VERIFICATO nel codice; l'effetto su altre macchine è DEDOTTO.
- Mixer: cerca i controlli standard `Master Playback Volume/Switch`, `Headphone|Headset|PCM Playback Volume`, `Capture Switch/Volume` (`alsa/Mixer.cpp`): vanno bene per le schede HDA. VERIFICATO.
- Rilevamento cuffie: lo fa il framework, non l'HAL: il kernel espone il jack come dispositivo di input con `EV_SW`, `EventHub` lo legge (`frameworks/native/services/inputflinger/reader/EventHub.cpp`, `case EV_SW`), `WiredAccessoryManager` (usa `SW_HEADPHONE_INSERT`, `SW_MICROPHONE_INSERT`) avvisa la audio policy, che chiama `setConnectedDevices` sull'HAL. VERIFICATO i pezzi, il percorso completo è DEDOTTO.
- Cuttlefish: stesso HAL in APEX (`CF`shared/device.mk: `com.android.hardware.audio`, `audio_effects_config.xml` da AOSP), policy con "Speaker" e "Built-In Mic" senza indirizzo `CARD_` (`CF`shared/config/audio/policy/primary_audio_policy_configuration.xml). Goldfish ha un proprio HAL (`GF`hals/audio, `talsa.cpp`) ma è HIDL 7.x e non serve. GloDroid usa HIDL 7.1 + tinyhal (`GD`/audio/device.mk): non più adatto ad Android 17. VERIFICATO.
- Scelta automatica: all'avvio uno script (init) legge `/proc/asound/cards`, sceglie la prima scheda con uscita analogica (preferire non-HDMI), scrive una proprietà letta dall'HAL (la patch); il file di policy resta statico (sta in partizione di sola lettura) ed elenca altoparlante, cuffie, microfono. Percorso alternativo senza patch al flusso: indirizzo `CARD_n_DEV_m` nel file di policy (parsato davvero), ma il mixer resta comunque fisso sulla scheda 0 e il file dovrebbe essere generato all'avvio. Scelta: proprietà.
Certezza: media (la patch è piccola ma i portatili con DSP SOF restano il punto debole, già noto in FATTIBILITA.md).

## 4. Sensori
Verdetto: si fa così: scrivere il nostro `android.hardware.sensors` AIDL che scandisce `/sys/bus/iio/devices/iio:device*` e riconosce i canali per nome (`in_accel_*`, `in_anglvel_*`, `in_illuminance_*`, `mount_matrix`), partendo dalle classi `Sensors`/`Sensor` dell'HAL di AOSP; leggere il progetto Zendroid come riferimento, non includerlo.
- AOSP: `HI`sensors/aidl/default ha `Sensors.cpp`, `Sensor.cpp`, APEX `com.android.hardware.sensors`, versione 3; ma i sensori sono finti: accelerometro fisso (0,0,9.8), luce fissa 80. Elenco: accel, giroscopio, temperatura, pressione, magnetometro, luce, prossimità, umidità, cerniera. VERIFICATO (`Sensor.cpp`, `include/sensors-impl/Sensors.h`). Esiste anche `multihal/` (HalProxyAidl) per caricare sub-HAL HIDL 2.x.
- Intel `android-iio-sensors-hal`: vecchia interfaccia `sensors.h`, Apache-2.0, ARCHIVIATO (ultimo push 2022-08-04). GloDroid ne ha un fork non aggiornato dal 2020 (`GloDroid/android-iio-sensors-hal`). VERIFICATO via API GitHub. Non compatibile con AIDL: non usare.
- Zendroid (fork Intel di Android 16): `ZD`/sensors/aidl, servizio `android.hardware.sensors@aidl-service.intel`, Apache-2.0 (file LICENSE), legge IIO; la scansione è per nome di canale e usa la mount matrix (`iioClient.cpp`, `iioInit`): va bene per il `da280` del Chuwi e per sensori HID dell'ISH. MA contiene una copia di libiio (LGPL-2.1+, intestazione di `libiio_client/context.c`), il progetto è piccolo (14 repository) e il codice è stato modificato il 21 nov 2026: instabile. VERIFICATO.
- ST-MEMS HAL (Apache-2.0, attivo, adattatore AIDL per Android 13+): solo per sensori ST. Non adatto.
- Il Chuwi: accelerometro `da280` su IIO, ISH presente (ANALISI-TABLET.md). Rotazione automatica e luce dipendono da questo HAL. Senza HAL il sistema parte, senza rotazione (DEDOTTO; criterio del piano 3-D lo prova).
Certezza: media.

## 5. Batteria e alimentazione
Verdetto: si fa così: `android.hardware.health-service.example` di AOSP (con la variante `_recovery`); su un PC basta.
- Legge `/sys/class/power_supply` (`POWER_SUPPLY_SYSFS_PATH`) tramite `BatteryMonitor` e trova da solo percorsi di stato, capacità, tensione, caricatore. VERIFICATO: https://android.googlesource.com/platform/system/core/+/refs/heads/android17-release/healthd/BatteryMonitor.cpp, `HI`health/aidl/default (main.cpp, Health.cpp, `libhealth_aidl_impl`).
- Senza batteria: scrive "No battery devices found" e disattiva i controlli periodici; `batteryPresent=false`. Il framework gestisce `batteryPresent` (`frameworks/base/services/core/java/com/android/server/BatteryService.java`). VERIFICATO.
- Cuttlefish usa una versione propria (`com.google.cf.health`), GloDroid l'esempio AOSP (`GD`/other-hals/device.mk). VERIFICATO.
- Tarature (capacità di progetto, soglie) vanno con proprietà; ACPI BAT0/ADP1 del Chuwi sono standard (ANALISI-TABLET.md).
Certezza: alta.

## 6. Retroilluminazione, tasti, power, sospensione
Verdetto (luci): si fa così: scrivere il nostro HAL `android.hardware.light` (Rust o C++) che al primo avvio sceglie il dispositivo in `/sys/class/backlight/*` (tipo `firmware`, poi `platform`, poi `raw`), legge `max_brightness`, scrive `brightness`; non pubblicizza BACKLIGHT se non ce n'è.
- AOSP `HI`light/aidl/default (Rust, `lights.rs`): tiene lo stato in memoria, nessun accesso a sysfs (0 occorrenze di `sys/class`). VERIFICATO.
- Zendroid `ZD`/lights/aidl/lights.rs fa già qualcosa di simile ma con 4 percorsi fissi (`intel_backlight`, `acpi_video0`, `lcd-backlight`) e il commit del 2026-07-15 "Do not advertise BACKLIGHT when no sysfs device is available": buon modello, non generico. VERIFICATO.
- Il framework (`LocalDisplayAdapter` con `BacklightAdapter`) usa la luce BACKLIGHT oppure la luminosità della composizione. VERIFICATO l'esistenza della classe; scelta fra i due percorsi DEDOTTA.
Verdetto (tasti): si fa così: nessun HAL; i tasti arrivano dal kernel via evdev; `Generic.kl` mappa già POWER (116), VOLUME_UP/DOWN (115/114), BRIGHTNESS_UP/DOWN (225/224), WAKEUP (143). VERIFICATO: https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android17-release/data/keyboards/Generic.kl
Verdetto (power): si fa così: `android.hardware.power-service.example` (`HI`power/aidl/default, APEX `com.android.hardware.power`, versioni del matrice 5-7) e `power.stats` esempio; sono stub senza effetto sull'hardware; le prestazioni si regolano col governor del kernel. VERIFICATO l'esistenza; stub DEDOTTO dalla lettura parziale (nei rami diversi alcune funzioni rispondono "non supportato").
Verdetto (sospensione): si fa così: `android.system.suspend-service` di AOSP (cartella `system/hardware/interfaces/suspend/aidl/default`): scrive sempre `mem` in `/sys/power/state` dopo aver letto/scritto `/sys/power/wakeup_count` (`kSleepState[] = "mem"`). VERIFICATO. Che cosa sia `mem` lo decide il kernel con `/sys/power/mem_sleep` (`s2idle` / `deep`) e il parametro di avvio `mem_sleep_default=`. VERIFICATO: https://www.kernel.org/doc/html/latest/admin-guide/pm/sleep-states.html
- Sul Chuwi N100 il firmware è quasi certamente solo S0ix: s2idle (DEDOTTO; si misura con `cat /sys/power/mem_sleep` su Debian). In QEMU `deep` richiede S3 attivo nel firmware virtuale (da verificare).
Certezza: alta per sospensione, tasti; media per luci (da scrivere).

## 7. Altri HAL per far partire Android 16/17 su un dispositivo nudo
Verdetto: si fa così: partire dall'elenco di Cuttlefish (il riferimento AOSP più completo) tolto tutto ciò che non serve, con le implementazioni predefinite di AOSP.
Elenco minimo proposto (elenco di Cuttlefish letto in `CF`shared/device.mk, righe "Authsecret, Gatekeeper, Health, KeyMint, AuthGraph, Secretkeeper, Power, Thermal, USB, BootControl, Memtrack, Drm"; l'idea di "minimo" è DEDOTTA):
| HAL | Implementazione predefinita | Percorso | Nota |
|---|---|---|---|
| keymint + secureclock + sharedsecret | `android.hardware.security.keymint-service.nonsecure` (Rust, TA nello stesso processo) | `HI`security/keymint/aidl/default, `system/keymint` | chiavi protette solo da software, niente TEE |
| gatekeeper | `android.hardware.gatekeeper-service.nonsecure` | `HI`gatekeeper/aidl/software | schermata di blocco e cifratura |
| authgraph, secretkeeper | non sicuri, AOSP | `HI`security/authgraph/default, `HI`security/secretkeeper/default | richiesti dal matrice 202604 |
| authsecret | esempio | `HI`authsecret/aidl/default | |
| weaver | esempio (facoltativo) | `HI`weaver/aidl/default | CF: "TODO real weaver" |
| drm | clearkey | `frameworks/av/drm/mediadrm/plugins/clearkey/aidl` | nessun Widevine (proprietario) |
| memtrack | esempio | `HI`memtrack/aidl/default | `getGpuDeviceInfo` restituisce "virtio_gpu" fisso: da patchare con la grafica (0.6e) |
| thermal | esempio (APEX) | `HI`thermal/aidl/default | stub; su PC le temperature vanno da `/sys/class/thermal` solo con HAL nostro (facoltativo) |
| usb | esempio | `HI`usb/aidl/default | usa `/sys/class/typec/`; `usb.gadget` solo se c'è un UDC (GloDroid ha il suo) |
| boot | esempio, SOLO se A/B | `HI`boot/aidl/default + `boot/1.1/default/boot_control/libboot_control.cpp` | richiede `ro.boot.slot_suffix` e `misc` (`CHECK(impl_.Init())` altrimenti il processo muore). Dispositivo non A/B: non dichiararlo (come goldfish) |
| input.processor, net.nlinterceptor, contexthub, dumpstate, oemlock, identity, audio.parameter_parser | esempi AOSP | in `HI` e `CF` | presenti in Cuttlefish; per il boot minimo sono DEDOTTI come facoltativi |
Altre note:
- Matrice 202604 (Android 17): `optional` non conta più dopo Android 15, il controllo è nei test (VERIFICATO: https://source.android.com/docs/core/architecture/vintf/comp-matrices e `.../match-rules`). Android 16 = livello 202504 (VERIFICATO nella pagina `.../vintf/fcm`). Quindi nessun obbligo di build per gli HAL non presenti: da confermare con `check-vintf` al primo build.
- Per il kernel mainline: GloDroid imposta `PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false` (`GD`/base/device.mk) per saltare il controllo della versione kernel nel manifest. VERIFICATO.
- Riferimenti di dispositivo: `device/generic/goldfish` ha cartelle `pc/` e `tablet/` ma contengono solo configurazione dell'emulatore (config.ini, overlay), non un dispositivo PC reale. Non esiste un `device/generic/...` per PC fisico. VERIFICATO (elenchi letti). Android 16 ha `x86_64` e `mini-emulator-x86_64` solo per l'emulatore.
- Cuttlefish impacchetta quasi tutti gli HAL come APEX `com.android.hardware.*`; seguire lo stesso schema.

## Da verificare sui sorgenti scaricati
[Eseguiti il 27/11, esiti nella sezione finale]
1. `grep -rn "isDeclared\|Vendor Hal not supported" packages/modules/Wifi/service/java` e controllare che nessun altro punto (SoftAP, P2P, country code) richieda `IWifi`. Cercare `setCountryCode` in `WifiNative.java` e `WifiCountryCode.java`.
2. `grep -rn "wifi.interface" frameworks/opt/net/wifi system/netd` e come `wificond` prende il nome dell'interfaccia.
3. `grep -n "kAlsaCard\|kAlsaDevice\|kDefaultCardAndDeviceId" hardware/interfaces/audio/aidl/default -r` e quali `audio_policy_configuration` usare (file `device/google/cuttlefish/shared/config/audio/policy/*.xml` come modello).
4. `grep -rn "libaudioserviceexampleimpl\|aidlaudioservice_defaults" hardware/interfaces/audio/aidl/default/Android.bp` per l'elenco di librerie e `typeFromString` in `Module.cpp` per i nomi dei moduli.
5. `grep -rn "ro.hardware.audio.tinyalsa" hardware/interfaces/audio` per le proprietà tinyalsa e `ro.boot.audio.tinyalsa.simulate_input` / `ignore_output` (letti in `StreamPrimary.cpp`).
6. `grep -n "hci_interface\|ro.product.board" hardware/interfaces/bluetooth/aidl/default/BluetoothHci.cpp` e confronto con la patch GloDroid `0002-HCI-Fix-improper-rfkill-handling.patch` (repo `GloDroidCommunity/raspberry-pi`, cartella `patches-aosp/hardware/interfaces/`).
7. `grep -rn "FakeSensor\|AddSensor" hardware/interfaces/sensors/aidl/default` per sostituire i sensori finti; `sensors-default.xml` dichiara versione 3, il matrice chiede 2-3.
8. `grep -rn "backlight\|LIGHT_ID_BACKLIGHT" frameworks/base/services/core/java/com/android/server/display/LocalDisplayAdapter.java frameworks/base/services/core/java/com/android/server/lights` per sapere quale luce usa il framework.
9. `grep -rn "kSleepState\|\"mem\"" system/hardware/interfaces/suspend`; poi su Debian del tablet `cat /sys/power/mem_sleep`.
10. `grep -rn "virtio_gpu" hardware/interfaces/memtrack` e `grep -rn "Init()" hardware/interfaces/boot` per vedere cosa succede senza partizione `misc`.
11. `vintf`: lanciare `check-vintf` sul primo prodotto e leggere i HAL richiesti ma mancanti; confrontare con `compatibility_matrix.202604.xml`.
12. Le righe di `PRODUCT_PACKAGES` per APEX (`com.android.hardware.*`) in `build/make/target/product/` e `device/google/cuttlefish/shared/device.mk` per il nome esatto di ciascun pacchetto nel ramo scelto.

## Rischi
- Audio: la patch del modulo primary è nostra e va tenuta a ogni aggiornamento AOSP; su portatili con DSP (SOF) servono topologie e UCM che questo HAL non conosce (fuori dalla ricerca).
- Sensori: nessun HAL IIO AIDL stabile e mantenuto da grande progetto; scriverlo è lavoro nostro. Zendroid e GloDroid sono progetti piccoli, possono sparire.
- Wi-Fi senza HAL: si perdono funzioni avanzate, in particolare il country code di SoftAP e chip (passano dall'HAL, vedi verifica 1); se servono (concorrenza STA+AP, statistiche) si passa al ripiego con libreria goldfish generalizzata, lavoro maggiore.
- keymint/gatekeeper non sicuri: le chiavi non sono in un ambiente protetto (decisione per l'utente, ma non è un componente proprietario).
- `boot` HAL: DECISO dalla verifica: la live non A/B non lo dichiara (come goldfish); i consumatori (vold, RecoverySystemService) tollerano l'assenza. Resta da provare in QEMU quanto aspetta il ripiego HIDL.
- Controlli VINTF/CTS: non si rispetta il matrice completo (CTS/VTS fuori obiettivo).
- Fonti lette tramite lettori automatici e API GitHub; i rami `main` (non `android17-release`) per wifi legacy, `libwifi_hal`, `wpa_supplicant_8`, Cuttlefish e goldfish possono differire dal ramo 17 (DEDOTTO uguali in sostanza).
- Il progetto Zendroid e le sue date (14 repository, ultimo push 21 nov 2026) non sono garanzia di manutenzione futura.

## Verifica sui sorgenti (2026-11-27)
Albero: `/media/CHUWI-ANDROID/aosp`, ramo `android17-release`, sola lettura via ssh. Percorsi relativi alla radice dell'albero. Esiti: confermato / smentito / non determinabile.
1. Wi-Fi senza `IWifi`: CONFERMATO.
   - `packages/modules/Wifi/service/java/com/android/server/wifi/hal/WifiHalAidlImpl.java:160-168` (`isSupported()` = `ServiceManager.isDeclared`); `hal/WifiHal.java:137-139`.
   - `.../wifi/WifiNative.java:749` e `:767` (avvio e arresto ignorati), `:1292-1300` (`handleIfaceCreationWhenVendorHalNotSupported`: nome da `wifi.interface`, default `wlan0`), `:1317-1318` (STA), `:1337-1338` (AP), `:1461`, `:1489`, `:1503`. P2P: `.../wifi/p2p/WifiP2pNative.java:210,222,294`.
   - Parzialmente SMENTITO: il country code dello STA passa dal supplicant (`WifiNative.java:2848-2849`), ma quello di AP e chip passa dall'HAL (`WifiNative.java:4550-4566`, `mWifiVendorHal.setApCountryCode/setChipCountryCode`). Senza HAL il SoftAP non riceve il country code: da provare in QEMU; ripiego = libreria vendor goldfish generalizzata.
   - Fallback: `frameworks/opt/net/wifi/libwifi_hal/wifi_hal_fallback.cpp:19-20` (NOT_SUPPORTED); `hardware/interfaces/wifi/aidl/default/wifi_legacy_hal_factory.cpp:224-232` (libreria scartata se `initfn` non riesce); `wifi_legacy_hal.cpp:573,598` (`start()` fallisce senza `wifi_initialize`). Quindi: nessun `wifi-service` senza libreria vendor vera. Confermato.
2. `wifi.interface`/`wificond`: CONFERMATO. Il nome viene solo dalla proprietà (`WifiNative.java:1300`); in `system/connectivity/wificond` "wlan0" compare solo nei test. Il nome lo passa il framework.
3. Audio: CONFERMATO e dimensionato.
   - Punti fissi: `hardware/interfaces/audio/aidl/default/primary/PrimaryMixer.h:27-28` (`kAlsaCard = 0`, `kAlsaDevice = 0`) e `:33` (`PrimaryMixer() : alsa::Mixer(kAlsaCard)`); `include/core-impl/StreamPrimary.h:61-62` (`kDefaultCardAndDeviceId` costante); usata in `primary/StreamPrimary.cpp:181` e `:189`. Il mixer è usato in `StreamPrimary.cpp:224-288`.
   - Il modulo `default` è `ModulePrimary` (`Module.cpp:130-142`, `typeFromString`).
   - L'indirizzo `CARD_%d_DEV_%d` del policy XML viene davvero letto (`primary/StreamPrimary.cpp:176-190`, `XsdcConversion.cpp:235-237`), ma il mixer no: serve comunque la patch.
   - Misura della patch (DEDOTTA): `kAlsaCard/kAlsaDevice` e `kDefaultCardAndDeviceId` diventano valori letti da `GetIntProperty` (due proprietà) con default 0/0; 3 file (`PrimaryMixer.h`, `StreamPrimary.h`, `StreamPrimary.cpp`), 15-25 righe. Nota: il costruttore del mixer è un singleton: va creato dopo che la scheda esiste.
   - Non verificato: dove cerca il file di policy `audio_find_readable_configuration_file` (cartelle in sola lettura, `system/media/audio/include/system/audio_config.h:68-100`), quindi niente generazione del file all'avvio senza trucchi.
4. Boot HAL e `misc`: CONFERMATO; un dispositivo non A/B può non dichiararlo.
   - goldfish: `device/generic/goldfish/board/BoardConfigCommon.mk:39` (`AB_OTA_UPDATER := none`) e nessun riferimento a `hardware.boot` in tutta `device/generic/goldfish`. Cuttlefish: A/B (`device/google/cuttlefish/shared/BoardConfig.mk:449`), partizione `misc` (`shared/config/fstab.in:12`), installa `com.android.hardware.boot` (`shared/device.mk:502`).
   - `hardware/interfaces/boot/1.1/default/boot_control/libboot_control.cpp:195-213`: `Init()` fallisce senza `ro.boot.slot_suffix` o senza dispositivo `misc`; `boot/aidl/default/BootControl.cpp:27-29` ha `CHECK(impl_.Init())`.
   - Consumatori tolleranti: `system/vold/Checkpoint.cpp:143,236,269,282` (modulo nullo: log, nessun errore fatale); `hardware/interfaces/boot/aidl/client/BootControlClient.cpp:391-407` (non dichiarato: prova HIDL, poi `nullptr`); `frameworks/base/services/core/java/com/android/server/recoverysystem/RecoverySystemService.java:324-345` (restituisce null). Fastbootd e update_engine sono solo recovery/A/B. Non determinabile: quanto dura la ricerca HIDL se `hwservicemanager` manca (goldfish lo installa: `product/generic.mk:45`).
5. Elenco minimo ricavato dal matrice: PARZIALMENTE SMENTITO il metodo, elenco rivisto.
   - Il livello più recente chiuso è 202604 (= Android 17; Cuttlefish ha `target-level="202604"`, `device/google/cuttlefish/shared/config/manifest.xml:19`); esiste anche `compatibility_matrix.202704.xml` (sviluppo). Goldfish è ancora a `target-level="8"` (`device/generic/goldfish/manifest.xml`).
   - Il matrice 202604 elenca circa 87 HAL, ma presenza non obbligatoria (punto 6). Confronto per nome (euristica `grep` su `*.mk/*.xml/*.bp/*.rc`): HAL del matrice che né goldfish né Cuttlefish citano: `weaver` (Cuttlefish: commento "TODO real weaver", `device/google/cuttlefish/shared/device.mk:285`), `usb.gadget`, `soundtrigger3`, `security.see.*`, `virtualization.capabilities`; goldfish non cita `boot`, `memtrack`, `authgraph`, `secretkeeper`, `secureclock`, `sharedsecret`. Cioè i due riferimenti non coprono il matrice.
   - Letto nel codice: SENZA health HAL `system_server` muore (`frameworks/base/services/core/java/com/android/server/BatteryService.java:528-535`, rilancia `NoSuchElementException`): health è obbligatorio. Tollerati: luci (`lights/LightsService.java:788,906` solo log), sensori (`frameworks/native/services/sensorservice/AidlSensorHalWrapper.cpp:110`, controllo `isDeclared`), Wi-Fi e boot (punti 1 e 4). `keystore2` ritenta `get_interface` (`system/security/keystore2/src/utils.rs:715-733`) e `gatekeeperd` aspetta il servizio (`system/core/gatekeeperd/gatekeeperd.cpp:60,117`): richiesti per blocco schermo e cifratura, non determinabile se bloccano il boot senza.
   - Elenco minimo DEFINITIVO per far partire e usare il sistema: health; keymint+secureclock+sharedsecret; gatekeeper; authgraph+secretkeeper (come Cuttlefish); audio core+effect; bluetooth (+audio); supplicant+hostapd (non `IWifi`); sensors (nostro); light (nostro); power; thermal; usb; memtrack; drm clearkey; più grafica e media (altre ricerche). Boot solo se A/B. Weaver, oemlock, identity, contexthub, ecc.: facoltativi.
6. VINTF: CONFERMATO, con una correzione al piano.
   - `build/make/core/config.mk:796` : `PRODUCT_ENFORCE_VINTF_MANIFEST` ora è sempre attivo; il controllo `checkvintf --check-compat` gira sempre e blocca la build (`build/make/core/Makefile:5703-5750`).
   - Ma `system/libvintf/HalManifest.cpp:474-521`: per un manifest del dispositivo contro il matrice si controllano solo sepolicy e (su host) kernel; nessun controllo che gli HAL siano presenti. Un HAL mancante non rompe la build.
7. Requisiti del kernel: CONFERMATO. `build/make/core/product_config.mk:523-528`: diventa `true` da solo se `PRODUCT_SHIPPING_API_LEVEL >= 29` e la variabile è vuota; nel `Makefile:5572` e `:5711` il kernel entra nel controllo solo se è `true`. Basta impostare `PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false` (come GloDroid) o non definire `PRODUCT_SHIPPING_API_LEVEL`. Non verificato in build.
8. Bluetooth: CONFERMATO e correzione. La patch GloDroid sul rfkill è già nel ramo: `hardware/interfaces/bluetooth/aidl/default/net_bluetooth_mgmt.cpp:257-258` (`rfkill(0)` in `openHci`) e `:298-299` (`rfkill(1)` in `closeHci`). `BluetoothHci.cpp:163` apre con indice 0 (`openHci(int hci_interface = 0)` in `.h`), `:168` ripiego su percorso `/dev`, `:180` `ro.product.board` (solo emulatori).
9. Sensori: CONFERMATO. `hardware/interfaces/sensors/aidl/default/include/sensors-impl/Sensors.h:50-59` crea 10 sensori finti (non 9: c'è anche `LowLatencyOffBodyDetectSensor`); `sensors-default.xml:4` versione 3.
10. Luci: CONFERMATO. `frameworks/base/services/core/java/com/android/server/display/LocalDisplayAdapter.java:1882-1912`: `BacklightAdapter` usa la luminosità di SurfaceControl se il display la supporta (`:1899-1900`), altrimenti la luce `LIGHT_ID_BACKLIGHT` (`:1904`). Quindi l'HAL luci serve solo se il compositore non espone la luminosità.
11. Sospensione: CONFERMATO. `system/hardware/interfaces/suspend/aidl/default/SystemSuspend.cpp:72` (`kSleepState = "mem"`), scritto a `:287` e `:421`.
12. Memtrack e nomi dei pacchetti: CONFERMATO. `hardware/interfaces/memtrack/aidl/default/Memtrack.cpp:40` ("virtio_gpu" fisso). Nomi Cuttlefish in `device/google/cuttlefish/shared/device.mk`: `com.android.hardware.audio` (:300), `...drm.clearkey.lazy` (:334), `...gatekeeper.nonsecure` (:375), `...keymint.rust_nonsecure` (:439), `...security.authgraph` (:453), `...security.secretkeeper` (:459), `...power` (:464), `...thermal` (:475), `...usb` (:498), `...boot` (:502), `...memtrack` (:508), `...wifi` (:537).
Cambiamenti ai verdetti: audio (patch via proprietà, 15-25 righe); boot (non dichiarato se non A/B); Wi-Fi (country code AP/chip dall'HAL, rischio nuovo); VINTF (check sempre attivo ma senza obbligo di HAL; kernel disattivabile); elenco minimo rivisto (health obbligatorio, verificato).
