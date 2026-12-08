# hal/webcam/ - binario 5-D (fase 5.4): webcam USB

Attiva l'HAL "external camera" di AOSP: un provider AIDL (`android.hardware.camera.provider.ICameraProvider/external/0`,
eseguibile `android.hardware.camera.provider-V1-external-service`, sorgenti in `hardware/interfaces/camera/provider/default`)
che osserva `/dev/video*` e fa comparire e sparire le webcam UVC a ogni collegamento. Non c'e' codice di AOSP copiato
o modificato: la cartella contiene solo la configurazione del prodotto e gli strumenti di prova (nostri).
La cartella viene copiata sul server in `aosp/vendor/chuwiandroid/webcam/`; il prodotto raccoglie da solo
`frammento-prodotto.mk` e `sepolicy/`.

## Che cosa c'e'

| File | Che cosa fa |
|---|---|
| `frammento-prodotto.mk` | installa il provider, il frammento VINTF, la configurazione, `ueventd.rc` e la funzione `android.hardware.camera.external`; negli userdebug/eng anche gli strumenti di prova |
| `webcam-esterna.xml` + `Android.bp` (`chuwi-webcam-vintf`) | dichiarazione VINTF dell'istanza `external/0` (AIDL, versione 1): frammento proprio, cosi' l'istanza delle fotocamere integrate (`libcamera/0`, binario 5-C, `chuwi-fotocamera-vintf`) si aggiunge con un altro frammento senza toccare questo |
| `external_camera_config.xml` | `/vendor/etc/external_camera_config.xml`: offset degli id (100), elenco dei nodi da ignorare (oggi vuoto, configurabile), limiti di fps per dimensione, orientamento |
| `ueventd.rc` | `/dev/video*  0660 system camera`, installato come `/odm/etc/ueventd.rc` (importato dal ueventd.rc di sistema; `/vendor/etc/ueventd.rc` e' del componente "moduli") |
| `sepolicy/service_contexts` | `external/0` etichettato `hal_camera_service` (AOSP etichetta solo `internal/0` e `virtual/0`) |
| `sepolicy/hal_camera_default.te` | regole in piu' per il provider, solo quelle mostrate necessarie dalle prove (domini standard `hal_camera_default`/`cameraserver`, nessun permissive) |
| `android.hardware.camera.external.xml` | la sola funzione `android.hardware.camera.external` (il file di AOSP dichiara anche `camera.any`; `.any`/`.front`/`camera` sono dichiarate da `hal/fotocamera`) |
| `prova/modulo/` | `chuwi_webcam_finta.c`: modulo del kernel che finge una webcam MJPEG (solo prove, non entra nell'immagine), `compila.sh` per compilarlo fuori albero |
| `prova/webcam_prova.cpp` | `chuwi-webcam-prova`: client camera2 (NDK) che elenca le fotocamere e salva un fotogramma dell'anteprima; con `--jpeg f.jpg` fa anche uno scatto JPEG con l'anteprima in corso |
| `../../script/prove/prova-webcam.sh` | la prova in QEMU, `WEBCAM: SI/NO` (aiuto: `--help`), con `script/prove/webcam/` |

## Come funziona (verificato sui sorgenti di AOSP, ramo android17-release)

- Il servizio parte sempre (`class hal`, utente `cameraserver`, gruppi `camera` ecc.), anche senza webcam: il suo
  `getCameraIdList` e' sempre vuoto e le webcam arrivano solo come `cameraDeviceStatusChange` (nome
  `device@1.1/external/<100+N>`, N = numero del nodo `/dev/videoN`). Senza webcam cameraserver ne conta zero.
- Scansione di `/dev/video*` all'avvio e `inotify` su `/dev/` per il collegamento a caldo (`ExternalCameraProvider.cpp`).
  Un nodo vale come webcam solo se `VIDIOC_QUERYCAP` dice `V4L2_CAP_VIDEO_CAPTURE` (campo `device_caps`) e il formato
  e' accettato: sono quindi scartati da soli i nodi di metadati di uvcvideo (`V4L2_CAP_META_CAPTURE`), le uscite
  dei gadget UVC e le fotocamere integrate che non producono MJPEG.
- Fotocamera dichiarata di livello hardware `EXTERNAL`. **Solo MJPEG** (e Z16 per le camere di profondita'): una
  webcam che offre solo YUYV/NV12 non viene accettata (`ExternalCameraDevice.cpp`, "Only support MJPEG for now").
- Configurazione: `/vendor/etc/external_camera_config.xml`. Trappola: senza l'elemento `<ignore>` il lettore si ferma
  e non legge la sezione `<Device>`; per questo il file ha `<ignore/>` vuoto.
- Nodi dei dispositivi: ueventd li crea `root:root 0600`, e il provider (utente `cameraserver`, gruppo `camera`) non
  potrebbe aprirli: da qui `ueventd.rc`. L'etichetta SELinux `video_device` la da gia' `system/sepolicy/private/file_contexts`.
- Funzioni (vedi `hal/fotocamera/LEGGIMI.md`, R-D5b): questo componente dichiara solo `android.hardware.camera.external` ("si possono collegare fotocamere esterne"), non
  `camera.any`/`.front`/`.back`. Quelle delle fotocamere integrate le dichiara, di serie, il componente `hal/fotocamera` (5-C; decisione
  dell'utente, 2026-12-06); un prodotto con solo webcam USB le spegne con `CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI=false`.

## Convivenza con le fotocamere integrate (binario 5-C, `hal/fotocamera`)

- Istanze diverse: questo binario usa `external/0`, il 5-C `libcamera/0` (non `internal/0`, per non sovrapporre l'etichetta SELinux di AOSP).
  cameraserver legge tutte le istanze dichiarate (`CameraProviderManager.cpp`, `getDeclaredInstances`). VINTF: due frammenti, uno per provider.
- Id: le webcam partono da 100 (`CameraIdOffset`), le fotocamere integrate di libcamera da 0.
- Nessuna sovrapposizione, senza regole sui numeri dei nodi (che non sono stabili): libcamera e' costruita con le sole pipeline `simple` e
  `vimc` (niente `uvcvideo`), quindi non prende mai una webcam USB; questo provider scarta da solo i nodi senza MJPEG/Z16 (IPU6: Bayer
  grezzo; vimc: RGB/Bayer). `<ignore>` resta vuoto. `script/prove/prova-fotocamera-hal.sh` controlla che con vimc ci sia un dispositivo
  `libcamera/N` e nessuno `external/N`; `prova-webcam.sh` controlla che senza webcam non ci siano dispositivi esterni.
- File propri: `ueventd.rc` e' installato in `/odm/etc/ueventd.rc` e contiene anche le regole dei nodi di libcamera (`/dev/media*`,
  `/dev/v4l-subdev*`, decisione di 5-B); il 5-C non ne ha aggiunte.

## Verso delle camere USB interne (R-D5a, 2026-12-08)

Il provider `external` di AOSP dichiara sempre le camere EXTERNAL (`ExternalCameraDevice.cpp:423-424`). Una patch di tre file
(`patch-aosp/fotocamere/0001-...`, componente `fotocamere` di `applica-patch.sh`) chiama `chuwi::versousb::versoDelNodo()` di
`verso-usb/include/chuwi/verso_usb.h` (solo libreria standard di C++17, `cc_library_headers` `chuwi-verso-usb-headers` in `Android.bp`,
condiviso con il servizio `chuwi-camere-funzioni` di `hal/fotocamera`). Dal nodo `/dev/videoN` sale al dispositivo USB in sysfs e decide:
1. `removable` (`fixed` = camera interna; `removable`, `unknown`, assente = esterna: un hub esterno comune dà `unknown`);
2. se interna, `physical_location/panel` (`front` / `back`, dal `_PLD` ACPI);
3. altrimenti il nome (V4L2, `product`, `interface`): parola che comincia per `front`, oppure `rear` / `back`;
4. interna senza indizi = FRONTALE; fra esattamente due camere interne, se una è indicata esplicitamente e l'altra no, l'altra è l'opposta.
Per le interne `android.lens.facing` è FRONT o BACK e `android.info.deviceType` BUILT_IN; il livello hardware resta EXTERNAL. Le altre
restano come in AOSP (EXTERNAL). Se la funzione non trova nulla il risultato è "esterna": nessuna regressione. SELinux: `hal_camera_default`
legge `sysfs` e `sysfs_usb`. Analisi e scelte in `analisi/fotocamere-usb-verso.md`; schede FOT-40, FOT-42, FOT-43.
Prove: `script/prove/prova-verso-usb.sh` (host, alberi sysfs finti, 14 casi) e la sezione 5b di `script/prove/prova-webcam.sh` (QEMU: il
modulo finto espone `idVendor`, `product`, `removable`, `physical_location/panel` e `nome_v4l2` scrivibili prima di "collegare"; sono i file,
non il kernel: la catena `_UPC`/`_PLD` -> sysfs la produce il kernel vero). Non provato: una tavola ACPI vera in QEMU (livello 2: serve `iasl`,
non installato sul server) e l'Hi10 Max (il suo BIOS potrebbe dare `unknown`).

## Prova (`script/prove/prova-webcam.sh`)

In QEMU non c'e' una webcam emulata (`qemu-system-x86_64 -device help` non ha dispositivi video; `usb-host` servirebbe
una webcam vera sul server, che non c'e'). Provato anche il gadget USB UVC del kernel (`f_uvc`) sul controller finto
`dummy_hcd`: **non funziona**, perche' `f_uvc` vuole un endpoint isocrono e `dummy_hcd` non li ha (log:
`uvc: Unable to allocate streaming EP`, nel kernel 7.3 `dummy_hcd.c` ha gli endpoint iso commentati).

**Surrogato usato**: un modulo del kernel nostro (`prova/modulo/chuwi_webcam_finta.c`, compilato fuori albero dalla
prova contro il kernel dell'immagine, senza toccare `kernel/`) che registra due nodi V4L2 come `uvcvideo`: cattura
(`V4L2_CAP_VIDEO_CAPTURE`, MJPEG 640x480 e 1280x720 a 30 e 15 fps, buffer vb2) e metadati (`V4L2_CAP_META_CAPTURE`).
Il fotogramma trasmesso e' un JPEG scritto dalla prova in sysfs; collegare/staccare = registrare/cancellare i nodi
(uevent, ueventd, `/dev/videoN`, `inotify` del provider, come con una UVC). Provati cosi' con le componenti vere del
prodotto: ueventd e permessi, SELinux, provider "external camera" di AOSP, cameraserver, client camera2.
**NON provati**: `uvcvideo` e lo stack USB (restano da provare con una webcam vera sul tablet).

L'anteprima e' presa **attraverso il servizio fotocamera di Android** (client NDK `chuwi-webcam-prova`, flusso
`YUV_420_888`), non da V4L2. Il controllo (`script/prove/webcam/controlla-fotogramma.py`) vuole un fotogramma non nero,
non piatto e con la luminanza media vicina a quella dell'immagine trasmessa. Il caso negativo (webcam che trasmette
solo nero) deve dare NO per "fotogramma nero", altrimenti la prova stessa fallisce.

## Limiti e da provare sul tablet con una webcam vera

- Solo MJPEG; webcam solo-YUYV non funzionano (nessuna conversione).
- Uso leggero: niente controlli dell'ISP, niente profili camcorder (limiti dichiarati di AOSP per le webcam esterne).
- Provato **con un surrogato** (modulo V4L2 finto, vedi sopra), non con `uvcvideo`. Non provati: driver `uvcvideo` e stack USB, descrittori e stranezze reali,
  alimentazione e hub USB (sul Chuwi il touchscreen si scollega con l'hub), webcam USB 3, risoluzioni e fps veri
  (1080p, 60 fps), audio del microfono della webcam (altro capitolo), qualita' e orientamento dell'immagine,
  sospensione/ripresa con la webcam collegata, collegamento durante lo schermo spento.
- Il provider apre il nodo appena `inotify` segnala la creazione: una piccola gara con `chown`/`restorecon` di ueventd e'
  possibile in teoria (se l'apertura fallisce la webcam non compare finche' non la si ricollega). E' solo un'ipotesi dal
  codice di AOSP, non l'ho osservata ne' cercata in modo mirato; da tenere d'occhio con webcam vere.
- Gli id `/dev/videoN` crescono a ogni collegamento (i numeri non si riusano subito), quindi l'id della fotocamera cambia.
