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
| `webcam-esterna.xml` + `Android.bp` (`chuwi-webcam-vintf`) | dichiarazione VINTF dell'istanza `external/0` (AIDL, versione 1): frammento proprio, cosi' l'istanza delle fotocamere integrate (`libcamera/0`, binario 5-C) si aggiunge con un altro frammento senza toccare questo |
| `external_camera_config.xml` | `/vendor/etc/external_camera_config.xml`: offset degli id (100), elenco dei nodi da ignorare (oggi vuoto, configurabile), limiti di fps per dimensione, orientamento |
| `ueventd.rc` | `/dev/video*  0660 system camera`, installato come `/odm/etc/ueventd.rc` (importato dal ueventd.rc di sistema; `/vendor/etc/ueventd.rc` e' del componente "moduli") |
| `sepolicy/service_contexts` | `external/0` etichettato `hal_camera_service` (AOSP etichetta solo `internal/0` e `virtual/0`) |
| `sepolicy/hal_camera_default.te` | regole in piu' per il provider, solo quelle mostrate necessarie dalle prove (domini standard `hal_camera_default`/`cameraserver`, nessun permissive) |
| `prova/webcam_finta.c` | `chuwi-webcam-finta`: webcam UVC finta (solo prove), vedi sotto |
| `prova/webcam_prova.cpp` | `chuwi-webcam-prova`: client camera2 (NDK) che elenca le fotocamere e salva un fotogramma dell'anteprima |
| `../../script/prove/prova-webcam.sh` | la prova in QEMU, `WEBCAM: SI/NO` (aiuto: `--help`), con `script/prove/webcam/` |

## Come funziona (verificato sui sorgenti di AOSP, ramo android17-release)

- Il servizio parte sempre (`class hal`, utente `cameraserver`, gruppi `camera` ecc.), anche senza webcam: il suo
  `getCameraIdList` e' sempre vuoto e le webcam arrivano solo come `cameraDeviceStatusChange` (nome
  `device@1.1/external/<100+N>`, N = numero del nodo `/dev/videoN`). Senza webcam cameraserver ne conta zero.
- Scansione di `/dev/video*` all'avvio e `inotify` su `/dev/` per il collegamento a caldo (`ExternalCameraProvider.cpp`).
  Un nodo vale come webcam solo se `VIDIOC_QUERYCAP` dice `V4L2_CAP_VIDEO_CAPTURE` (campo `device_caps`) e il formato
  e' accettato: sono quindi scartati da soli i nodi di metadati di uvcvideo (`V4L2_CAP_META_CAPTURE`), le uscite
  del gadget UVC e le fotocamere integrate che non producono MJPEG.
- Fotocamera dichiarata di livello hardware `EXTERNAL`. **Solo MJPEG** (e Z16 per le camere di profondita'): una
  webcam che offre solo YUYV/NV12 non viene accettata (`ExternalCameraDevice.cpp`, "Only support MJPEG for now").
- Configurazione: `/vendor/etc/external_camera_config.xml`. Trappola: senza l'elemento `<ignore>` il lettore si ferma
  e non legge la sezione `<Device>`; per questo il file ha `<ignore/>` vuoto.
- Nodi dei dispositivi: ueventd li crea `root:root 0600`, e il provider (utente `cameraserver`, gruppo `camera`) non
  potrebbe aprirli: da qui `ueventd.rc`. L'etichetta SELinux `video_device` la da gia' `system/sepolicy/private/file_contexts`.
- Funzioni: si dichiara solo `android.hardware.camera.external` ("si possono collegare fotocamere esterne"), non
  `camera.any`/`.front`/`.back`: senza webcam Android dichiara zero fotocamere. Decisione da confermare.

## Convivenza con le fotocamere integrate (binario 5-C, non ancora scritto)

- Istanze diverse: questo binario usa `external/0`; il 5-C deve usare `libcamera/0` (o simili) e **non** `internal/0`
  se non vuole sovrapporre l'etichetta SELinux di AOSP. cameraserver legge tutte le istanze dichiarate
  (`CameraProviderManager.cpp`, `getDeclaredInstances`).
- Id: le webcam partono da 100 (`CameraIdOffset`), cosi' 0..99 restano alle camere integrate.
- Se una camera integrata dovesse comparire come nodo MJPEG, il 5-C aggiunge `<id>N</id>` all'elenco `<ignore>`; i
  numeri dei nodi pero' non sono stabili fra un avvio e l'altro (con IPU6 i nodi sono molti), quindi la regola
  stabile andra' pensata nel 5-C (di norma le camere integrate producono Bayer/NV12 e il filtro dei formati le scarta gia').
- File propri: `ueventd.rc` e' installato in `/odm/etc/ueventd.rc`; se il 5-C ha bisogno di regole proprie per i
  suoi nodi (`/dev/media*`, `/dev/v4l-subdev*`, `/dev/dma_heap`) le aggiunga a quel file o usi `import`.

## Prova (`script/prove/prova-webcam.sh`)

In QEMU non c'e' una webcam emulata (`qemu-system-x86_64 -device help` non ha dispositivi video; `usb-host` servirebbe
una webcam vera sul server, che non c'e'). La webcam della prova e' un **dispositivo UVC vero fatto dal kernel**: gadget
USB `f_uvc` (configfs) collegato al controller finto `dummy_hcd`, entrambi moduli gia' presenti nell'immagine; i
fotogrammi li da `chuwi-webcam-finta` (MJPEG da file, due dimensioni, 30 e 15 fps). Dall'altra parte tutto e' vero: xHCI/
`dummy_hcd`, `uvcvideo` con i suoi nodi `/dev/video*`, ueventd, provider, cameraserver, client camera2.
Collegare/staccare la webcam = scrivere/svuotare `UDC` del gadget (e' un vero distacco USB per il driver `uvcvideo`).

L'anteprima e' presa **attraverso il servizio fotocamera di Android** (client NDK `chuwi-webcam-prova`, flusso
`YUV_420_888`), non da V4L2. Il controllo (`script/prove/webcam/controlla-fotogramma.py`) vuole un fotogramma non nero,
non piatto e con la luminanza media vicina a quella dell'immagine trasmessa. Il caso negativo (webcam che trasmette
solo nero) deve dare NO, altrimenti la prova stessa fallisce.

## Limiti e da provare sul tablet con una webcam vera

- Solo MJPEG; webcam solo-YUYV non funzionano (nessuna conversione).
- Uso leggero: niente controlli dell'ISP, niente profili camcorder (limiti dichiarati di AOSP per le webcam esterne).
- Provato **con un surrogato**: il gadget `f_uvc` non e' una webcam di marca. Non provati: descrittori e stranezze reali,
  alimentazione e hub USB (sul Chuwi il touchscreen si scollega con l'hub), webcam USB 3, risoluzioni e fps veri
  (1080p, 60 fps), audio del microfono della webcam (altro capitolo), qualita' e orientamento dell'immagine,
  sospensione/ripresa con la webcam collegata, collegamento durante lo schermo spento.
- Il provider apre il nodo appena `inotify` segnala la creazione: una piccola gara con `chown` di ueventd e'
  possibile in teoria (se l'apertura fallisce la webcam non compare finche' non la si ricollega). Nelle prove non e' successa
  (vedere il rapporto); da tenere d'occhio con webcam vere.
- Gli id `/dev/videoN` crescono a ogni collegamento (i numeri non si riusano subito), quindi l'id della fotocamera cambia.
