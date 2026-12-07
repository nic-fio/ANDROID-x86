# Difetti trovati in componenti di terzi

Registro dei difetti di AOSP e degli altri progetti esterni emersi durante il lavoro, con la nostra correzione.
Decisione dell'utente (2026-12-06): **si annotano e basta**. Se e quando segnalarli (Google/AOSP, hostap, systemd,
libcamera, freedesktop, ChromeOS) lo si valuterà più avanti, come progetto a parte.

Per ogni voce: dove sta, cosa succede, come si riproduce, la nostra correzione, lo stato della verifica.
"Difetto" = comportamento sbagliato del componente; "adattamento" = il componente funziona, ma non copre un caso
(PC x86, schede non da telefono) che a noi serve. Gli adattamenti si segnalano con meno priorità.

## Difetti

| # | Progetto | Cosa succede | Riproduzione | Nostra correzione | Verifica |
|---|---|---|---|---|---|
| 1 | AOSP `external/wpa_supplicant_8` (anche hostap a monte, da controllare) | Con l'interfaccia AIDL e una scheda Wi-Fi **senza P2P Device dedicato** (rtw89 e molte Realtek/MediaTek/Qualcomm) `wpa_supplicant_init_iface()` inizializza il P2P su `wlan0`; `AidlManager` la registra come interfaccia P2P e `addStaInterface` fallisce: **il Wi-Fi non si accende** | QEMU, `mac80211_hwsim radios=3 support_p2p_device=0`, `hal/wifi/prova-wifi.sh --senza-p2p-device` | `patch-aosp/wifi/0002` (4 righe: con AIDL il P2P solo su `p2p-dev-*`) | QEMU SI (2026-12-06); tablet Hi10 Max (RTL8851BE) da confermare con `amici-2` |
| 2 | AOSP `external/wpa_supplicant_8` | Le Beacon Request 802.11k del router fanno fare scansioni fuori canale, respinte dal kernel (`ret=-22`), e destabilizzano il Wi-Fi | tablet Hi10 X1, misure A/B/C di `raccogli-wifi.sh` (PIANO, 2026-12-04) | `patch-aosp/wifi/0001` | tablet SI |
| 3 | AOSP `frameworks/av` (libaaudio, percorso legacy) | L'orario di cattura non è valido sul primo blocco di ogni registrazione | `prova-microfono*.sh` (PIANO, capitolo 3) | `patch-aosp/audio/0003` | QEMU e tablet |
| 4 | AOSP `frameworks/native` (inputflinger) e `frameworks/base` | Il touchscreen diretto non segue la rotazione di installazione del pannello (pannelli verticali di natura su tablet orizzontali): tocco sfasato senza un file IDC per modello | tablet Hi10 X1 (pannello DSI verticale) | `patch-aosp/tocco/0001`, `0002` | tablet SI |
| 5 | drm_hwcomposer (AOSP `external/drm_hwcomposer`, a monte freedesktop) | Il client target non va su piani senza ABGR8888 (virtio-gpu, bochs, simpledrm): schermo nero | QEMU con quelle schede | `patch-aosp/grafica/0003` | QEMU SI |
| 6 | drm_hwcomposer | Un errore di scrittura della retroilluminazione blocca la composizione | tablet | `patch-aosp/grafica/0005` | tablet SI |
| 7 | Provider AIDL della fotocamera di Raspberry Vanilla (`hal/fotocamera/terzi/`) | Doppia liberazione dei release fence (SIGABRT di Scudo), `mModule` nullo (SIGSEGV) | aperture ripetute della fotocamera (`prova` della 5-C) | commit 006b5af, 4414090 | tablet SI (`tablet-30`) |
| 8 | libcamera, HAL Android (`src/android`) | Layout dei buffer NV12 del gralloc ignorato (anteprima a strisce con larghezze non allineate), intestazione del blob JPEG nel punto sbagliato, nessun flusso YUV con sensori sotto 30 FPS, numero di buffer non impostato | tablet Hi10 X1 (GC5035/GC8034 su IPU6) | `hal/libcamera/patch/0007`-`0011` | tablet SI |
| 9 | systemd `hwdb.d/60-sensor.hwdb` | La voce `pnHi10Max` vale per l'Hi10 Max con N100; sulla revisione Core Ultra (scheda CW132M V2) la rotazione va al contrario | registro dell'HAL sensori sul tablet dell'amico (`analisi/hi10max.md`) | voce nostra in `hal/sensori/dati/61-sensor-chuwiandroid.hwdb` | da confermare con `amici-2` |
| 10 | AOSP `system/sepolicy` (dominio `platform_app`) | SystemUI (dominio `platform_app`) legge le proprietà `persist.bluetooth.leaudio_dynamic_switcher.mode` (tipo `bluetooth_lea_prop`) e quella del Bluetooth "finder" (tipo `bluetooth_finder_prop`), ma la policy non glielo permette: rifiuti `avc: denied { read }` a ogni avvio di SystemUI (8 + 4 nei registri di tablet-22..24) | avvio di qualunque immagine AOSP in enforcing con Bluetooth | `device/sepolicy-system-ext/private/platform_app.te`: `get_prop(platform_app, bluetooth_lea_prop)`; per `bluetooth_finder_prop` nessuna regola (solo annotato: da decidere in 6.1) | da riverificare nella prova in enforcing della 6.1 |
| 11 | AOSP `system/sepolicy` (dominio `vendor_modprobe`) | modprobe prova a scrivere sul proprio portachiavi del kernel (keyring: `vendor_modprobe self:key write`) e il kernel lo cerca (`kernel vendor_modprobe:key search`); la policy di AOSP non lo permette (a init lo dà con `init:key`) e a ogni caricamento di moduli compaiono rifiuti, benché il modulo si carichi comunque | caricamento di un modulo da un `.rc` vendor in enforcing (visto con cfg80211/ccm e col modulo bluetooth) | `device/sepolicy/modprobe.te` (una sola volta; prima era duplicata in `chuwi_wifi.te` e `chuwi_bluetooth.te`) | da riverificare nella prova in enforcing della 6.1 (prima: tablet e QEMU) |

## Adattamenti (priorità bassa)

- minigbm: piattaforma `x86`, backend lineari per amdgpu e schermo di base, nodo della scheda scelta (`patch-aosp/grafica/0001`, `0002`, `0004`).
- HAL audio di riferimento AOSP (`hardware/interfaces/audio/aidl/default`): ingresso ALSA vero, buffer da 20 ms (`patch-aosp/audio/0001`, `0002`, `0004`).
- libcamera: HAL Android su AOSP, IPA nel processo, conversione NV12, configurazione facoltativa (`hal/libcamera/patch/0001`-`0004`); helper e proprietà dei sensori GC5035/GC8034 (`0005`, `0006`, già in formato per la mailing list).
- WMShell, Esc come "indietro", Settings senza "System updates": scelte del progetto, non difetti.

## Da fare quando si deciderà
- Per ogni difetto: controllare se è già corretto nel ramo principale del progetto a monte, ridurre la patch al minimo, scrivere il testo in inglese con la riproduzione.
- Le voci 1 e 9 aspettano la conferma sul tablet dell'amico.
