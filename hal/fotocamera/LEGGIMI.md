# hal/fotocamera/ - binario 5-C (fase 5.3): HAL fotocamera

Collega libcamera (hal/libcamera, binario 5-B) al servizio fotocamera di Android (cameraserver), con la HAL di libcamera
(`src/android`) e il provider AIDL di Raspberry Vanilla (copiato nel progetto, in `terzi/`). Posizione (anteriore/posteriore) e rotazione si leggono dal firmware
tramite libcamera, senza valori fissi per il Chuwi. Niente componenti proprietari, niente Google.
La cartella viene copiata sul server in `aosp/vendor/chuwiandroid/fotocamera/` da `script/sincronizza.sh`; il prodotto raccoglie da
solo `frammento-prodotto.mk` e `sepolicy/`. I sorgenti della HAL e del provider NON stanno qui: `hal/libcamera/prepara-libcamera.sh`
li mette in `hal/libcamera/prebuilt/` (non in git; il provider e il dispositivo AIDL li copia da `terzi/raspberry-vanilla/`) e vi accoda `modello-hal.bp` di questa cartella.

## Architettura (verificata sui sorgenti di AOSP android17-release)

```
app (camera2) -> cameraserver -> provider AIDL  android.hardware.camera.provider V1, istanza libcamera/0
                                  (android.hardware.camera.provider-V1-libcamera-service, dominio SELinux hal_camera_libcamera)
                                    -> dispositivo AIDL (camera.device-libcamera-impl)       } sorgenti di Raspberry Vanilla
                                    -> HAL "legacy" camera3 (camera.libcamera.so, /vendor/lib64/hw) <- src/android di libcamera + patch 0002-0004 e 0007-0011
                                       -> libcamera (5-B): pipeline simple (IPU6 + ISP software) e vimc
cameraserver -> provider AIDL  android.hardware.camera.provider V1, istanza external/0  (webcam USB, hal/webcam, binario 5-D)
```

Perche' cosi' (alternative scartate):
- cameraserver di Android 17 accetta solo provider AIDL: le matrici di compatibilita' FCM 202604/202704 elencano
  `android.hardware.camera.provider` solo AIDL (HIDL 2.4-7 solo nella matrice 7). Nessun involucro AIDL "universale" per le HAL legacy
  in AOSP (c'e' solo il provider external).
- Il provider AIDL che avvolge la HAL legacy di libcamera esiste gia': Raspberry Vanilla (`android_external_libcamera`, ramo android-17.0),
  3500 righe Apache-2.0 derivate dal provider HIDL "legacy" di AOSP (`hardware/interfaces/camera/provider/2.4/default`). Verificato:
  implementa tutti i metodi di `ICameraProvider`, `ICameraDevice` e `ICameraDeviceSession` della versione 1 di AOSP. Scriverne uno
  nostro direttamente sulle API di libcamera sarebbe molto piu' lavoro e piu' lontano da AOSP. I file (commit 793e81e7733a) sono
  COPIATI nel progetto, in `terzi/raspberry-vanilla/` (con licenza Apache-2.0 e LEGGIMI di provenienza, decisione dell'utente
  2026-12-06): non si scarica nulla da Raspberry Vanilla. Origine anche in `versioni` (RASPBERRY_VANILLA_*).
- Niente APEX (Raspberry Vanilla ne ha uno vendor): tutto in /vendor come il provider delle webcam (5-D) e libcamera (5-B), senza
  chiavi di firma. IPA e dati sono gia' in /vendor (config.h di 5-B).
- La HAL usa le intestazioni e `libcamera_metadata` di AOSP (non la copia di libcamera), `libui` per allocare i buffer (gralloc).
- Il modulo si chiama `camera.libcamera` e `PRODUCT_VENDOR_PROPERTIES += ro.hardware.camera=libcamera` lo fa trovare a
  `hw_get_module("camera")` (come Raspberry Vanilla).

## Che cosa c'e'

| File | Che cosa fa |
|---|---|
| `modello-hal.bp` | modello Soong (accodato a `modello.bp` di 5-B in `prebuilt/Android.bp` da `prepara-libcamera.sh`): `camera.libcamera` (HAL), `camera.device-libcamera-impl`, `android.hardware.camera.provider-V1-libcamera-impl`, servizio `android.hardware.camera.provider-V1-libcamera-service`, licenza Apache-2.0 |
| `Android.bp` | `chuwi-fotocamera-vintf` (istanza `libcamera/0`, frammento VINTF proprio) e `chuwi-fotocamera-config` (`camera_hal.yaml`) |
| `fotocamera-libcamera.xml` | dichiarazione VINTF: `android.hardware.camera.provider` versione 1, `ICameraProvider/libcamera/0` |
| `android.hardware.camera.provider-V1-libcamera-service.rc` | servizio `vendor.camera.provider-libcamera`: utente `cameraserver`, gruppo `camera`, classe `hal`, `LIBCAMERA_LOG_FILE=syslog` |
| `camera_hal.yaml` | `/vendor/etc/libcamera/camera_hal.yaml` (vedi sotto) |
| `frammento-prodotto.mk` | pacchetti, `ro.hardware.camera=libcamera`, funzioni (interruttore) |
| `terzi/raspberry-vanilla/` | provider e dispositivo AIDL di Raspberry Vanilla, copia di provenienza con TRE correzioni nostre, marcate `CHUWI-ANDROID` (Apache-2.0, LICENSE e LEGGIMI di provenienza): `LibcameraDeviceSession::ResultBatcher::freeReleaseFences` liberava due volte l'handle del buffer di ingresso (Scudo `invalid chunk state when deallocating`, SIGABRT durante l'uso normale in Chromium; tombstone del 2026-12-06 16:29) e chiudeva i descrittori gia' dell'AIDL; la costruzione dei `releaseFence` dei risultati usa `makeToAidl` (la HAL cede la proprieta' dell'fd) invece di `dupToAidl`, che lasciava aperto l'fd originale; `LibcameraProvider::notifyDeviceStateChange` non controllava `mModule` nullo (SIGSEGV 0x10 se la HAL non si e' caricata) |
| `sepolicy/` | dominio `hal_camera_libcamera`, etichette, `service_contexts` |
| `../libcamera/patch/0002..0004`, `0007`..`0011` | patch alla HAL di libcamera (vedi sotto) |
| `../../script/prove/prova-fotocamera-hal.sh` | la prova in QEMU, `FOTOCAMERA HAL: SI/NO` |

## Posizione e rotazione: generiche, dal firmware

libcamera legge i controlli V4L2 `camera_orientation` e `camera_sensor_rotation` che il driver del sensore ricava dal firmware
(`v4l2_fwnode_device_parse`: ACPI/_PLD/SSDB di `ipu-bridge`, device tree) e li espone come `properties::Location` e `properties::Rotation`.
La HAL li usa gia' cosi' (`CameraDevice::initialize`: rotazione antioraria di libcamera -> orientamento orario di Android). Sul Chuwi
i driver dei sensori (binario 5-A) riportano: `gc5035` Front, `gc8034` Back, rotazione 0 (dati dei driver in
`chuwi-hi10x1-cameras/data/prima-cattura-2026-08-11`). Quindi per il tablet non serve nessuna configurazione.

Cio' che upstream non permette e questa cartella cambia (patch 0004):
1. Upstream esige `camera_hal.yaml` per ogni camera interna anche se il firmware dice tutto. Qui il file e' facoltativo se libcamera
   conosce la posizione: funziona su qualunque hardware, senza elencare le sue camere (generico per costruzione).
2. Upstream, se firmware e file discordano, vince il firmware (avviso). Qui vince il file (avviso): serve a correggere un
   firmware sbagliato (frequente nei tablet) con una riga di configurazione, senza ricompilare. E' una deviazione da upstream, piccola
   e motivata; senza voce nel file non cambia nulla.

Il file di serie (`camera_hal.yaml`) ha una sola voce attiva: la camera virtuale vimc (`"platform/vimc.0 Sensor B"`: anteriore, 0),
che il firmware non descrive (serve alla prova in QEMU; innocua altrove). Per il Chuwi ci sono due voci COMMENTATE (id libcamera
`\_SB_.PC00.LNK1` anteriore e `\_SB_.PC00.LNK0` posteriore, dati dai log dei test di `chuwi-hi10x1-cameras`): vanno attivate solo se il
gate 5.3 sul tablet (anteprima nelle quattro rotazioni) mostra un'immagine ruotata o capovolta; sono dati specifici del tablet e per questo
sono scritti a parte e non nel codice.

## Patch alla HAL di libcamera (`hal/libcamera/patch/`)

- `0002-android-hal-su-aosp.patch`: adattamenti di Raspberry Vanilla alla HAL di libcamera 0.8.0: buffer con `GraphicBufferAllocator`
  (libui) al posto del vecchio gralloc libhardware; modulo camera 2.5; camere senza `FrameDurationLimits` (vimc) non scartate;
  `ScalerCrop` e `FaceDetectMode` solo se la camera li ha; un fd per piano; almeno un buffer per flusso.
- `0003-android-hal-conversione-nv12.patch`: la "trappola NV12" (analisi 0.6c punto 7). La HAL accetta come YUV_420_888 e
  IMPLEMENTATION_DEFINED (formati obbligatori per Android) solo camere che producono NV12/NV21; l'ISP software ("simple") e vimc producono solo
  RGB: senza la patch "Failed to map mandatory Android format" e nessuna camera parte. La patch ripiega su RGB888/BGR888 e converte in NV12
  con libyuv (escursione piena, due passaggi RGB -> I420 -> NV12). Il flusso con sorgente RGB e' di tipo `Internal` (buffer lineari BLOB, la
  conversione e' il suo post processor `PostProcessorRgb`); altri flussi della stessa dimensione (anteprima + JPEG) sono `Mapped` su di
  esso. Il buffer interno torna al pool solo a fine richiesta (il JPEG lento legge lo stesso buffer dell'anteprima, gia' convertita).
  Corretto anche il formato del buffer di destinazione (NV12 o MJPEG, non quello libcamera).
- `0004-android-hal-configurazione-facoltativa.patch`: vedi sopra.
- `0007-android-hal-flussi-yuv-sotto-30fps.patch`: `camera_capabilities.cpp` scartava i flussi non JPEG sotto i 30 FPS (filtro da CTS/IPU3). I
  sensori gc5035/gc8034 con l'ISP software fanno 24 FPS (frontale) e 19 FPS (posteriore) alla massima risoluzione, quindi spariva
  tutto tranne il BLOB e Chromium cadeva con `At least one stream configuration for IMPLEMENTATION_DEFINED must exist`
  (trovato su tablet-26; il ripiego BGR888/RGB888 era valido, `cam -I` offre BGR888/RGB888). Ora il filtro vale solo se la camera ha
  almeno un flusso YUV/RGB a 30 FPS o piu'; altrimenti restano tutti (frame rate annunciato: quello reale del sensore).
- `0008-android-hal-numero-buffer-predefinito.patch`: le `StreamConfiguration` costruite dalla HAL (patch 0003) portano anche il
  `bufferCount` predefinito della camera: a 0 la pipeline `simple` lo corregge e la configurazione risulta "Adjusted", quindi
  `configureStreams` falliva (-EINVAL) e nessuna sessione di cattura si creava sul tablet (vimc non controlla bufferCount: in QEMU passava).
  Provato sul tablet (tablet-26 con la HAL sostituita a mano): 0x22/0x23 presenti, fotogrammi da entrambe le camere a 640x480, 1280x720, 1920x1080.
- `0009-android-hal-layout-gralloc-nv12.patch`: i buffer YCbCr_420_888 di destinazione non sono stretti: il gralloc allinea lo stride, e
  con larghezze non allineate (Chromium chiede 1300x982 e 2600x1964) l'anteprima usciva a strisce orizzontali. `CameraBuffer`
  (`mm/generic_camera_buffer.cpp`) chiede stride e offset del piano dei colori al mapper (`GraphicBufferMapper::lockYCbCr`, solo per
  leggere il layout); i post processor `yuv`/`rgb` usano stride e lunghezze reali a ogni fotogramma. Se il layout non e' NV12
  (chroma_step 2, Cr = Cb + 1) o la richiesta fallisce, ripiego sul layout stretto con un avviso nel logcat.
- `0010-android-hal-layout-gralloc-rifiniture.patch`: avviso di ripiego una sola volta, controllo stride >= larghezza, commento di `configure()` (osservazioni del revisore su 0009).
- `0011-android-hal-jpeg-blob-dimensione-logica.patch`: `camera3_jpeg_blob` va in fondo al buffer BLOB logico (larghezza gralloc, via `GraphicBufferMapper::getWidth`), non in fondo al dmabuf arrotondato alla pagina: prima il client riceveva l'intero buffer (1,6 MB per 1280x720) con una coda di zeri, ora il JPEG esatto (provato sul tablet, entrambe le camere, fino a 3272x2448).

## Webcam USB: come i due provider si escludono (da verificare con la prova)

- Istanze diverse: `external/0` (5-D) e `libcamera/0` (questo); cameraserver legge tutte le istanze dichiarate. Id: le webcam partono da
  100 (`CameraIdOffset`), le fotocamere integrate di libcamera da 0 (le "esterne" di libcamera, se ci fossero, da 1000).
- libcamera e' costruita con le sole pipeline `simple` e `vimc` (5-B): non ha la pipeline `uvcvideo` e `simple` aggancia solo i
  media device dei driver della sua lista (intel-ipu6, ...), non `uvcvideo`. Quindi una webcam USB non diventa mai una camera libcamera.
- Il provider external prende un nodo `/dev/videoN` solo se `V4L2_CAP_VIDEO_CAPTURE` e se il dispositivo offre MJPEG o Z16
  (`ExternalCameraProvider::deviceAdded`, `ExternalCameraDevice::initAvailableCapabilities`: senza formati supportati l'inizializzazione fallisce).
  Le fotocamere integrate (IPU6: Bayer grezzo; vimc: RGB/Bayer) non hanno MJPEG: scartate da sole, senza regole sui numeri dei nodi
  (che non sono stabili). `<ignore>` di `external_camera_config.xml` resta vuoto.
- La prova (fase 2) controlla che con vimc ci sia UN dispositivo `.../libcamera/N` e nessuno `.../external/N`.

## SELinux

Dominio proprio `hal_camera_libcamera` (da init con `init_daemon_domain`, `hal_server_domain(..., hal_camera)`), nessun permissive,
nessun "permetti tutto". Regole di base come `hal_camera_default` (gpu_sphal_use, proprieta' grafiche, dumpstate), `hal_client_domain` verso
l'allocatore (come per le webcam), proprieta' `vendor.chuwi.gpu.*` per il mapper, `libcamera_media_device` (tipo di 5-B, richiede hal/libcamera),
sysfs in lettura, memfd. Servizio `ICameraProvider/libcamera/0` etichettato `hal_camera_service` (AOSP etichetta solo internal/0 e virtual/0).
Sono regole scritte dalla lettura dei sorgenti, **non ancora provate**: la prova elenca i rifiuti di `hal_camera_libcamera` e si aggiungono uno
alla volta.

## Come si arriva alla prova (comandi)

1. `script/sincronizza.sh` (progetto -> aosp/vendor/chuwiandroid/{libcamera,fotocamera}/).
2. `aosp/vendor/chuwiandroid/libcamera/prepara-libcamera.sh` (in background, ultima riga `LIBCAMERA SORGENTI: SI`; copia il provider da `terzi/`; controlla che gli elenchi di sorgenti coincidano con meson `-Dandroid=enabled` e che ogni sorgente trovi le sue intestazioni).
3. Solo i moduli, per vedere gli errori presto, dalla coda:
   `script/coda-build.sh fotocamera-moduli -- bash -c 'vendor/chuwiandroid/patch-aosp/applica-patch.sh && source build/envsetup.sh && lunch chuwiandroid_x86_64-aosp_current-userdebug && m -j8 camera.libcamera camera.device-libcamera-impl android.hardware.camera.provider-V1-libcamera-impl android.hardware.camera.provider-V1-libcamera-service'`
4. L'immagine: `script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug $(nproc)` (dalla coda). Kernel con vimc come per 5-B.
5. `script/prove/prova-fotocamera-hal.sh [--modulo-vimc <vimc.ko>]` -> `FOTOCAMERA HAL: SI/NO` (in background, `--stato`, `--help`). Serve il client
   `chuwi-webcam-prova` di 5-D (build userdebug).

## Funzioni dichiarate (R-D5b, dal 2026-12-08)

`android.hardware.camera` (posteriore), `.front` e `.any` non sono file fissi: stanno in due APEX vendor di soli permessi, SEMPRE attivi,
`com.chuwiandroid.camera.front` (`camera.front` + `camera.any`) e `com.chuwiandroid.camera.back` (`camera` + `camera.any`),
firmati con la chiave `com.android.hardware` (come gli APEX di AOSP in /vendor/apex; `Android.bp`, `apex/`). SystemConfig legge
`etc/permissions` di ogni APEX attivo (`SystemConfig.java:827-838`). Quindi le funzioni sono dichiarate fisse (camera + camera.front + any,
come nello stato di prima, decisione D5), anche se una fotocamera manca. **Perche' non si spengono** (SN-1, FOT-44): la prima versione le
spegneva con `ro.boot.vendor.apex.<nome>=none` da un servizio in `post-fs`, ma `apexd-bootstrap` (`init.rc:91`, early-init) ha gia' montato
entrambi; poi `apexd` salta l'APEX "disabled via sysprop", lo trova gia' montato, va in SIGABRT e init riavvia con `reboot,apexd-failed`
(Android non partiva con una fotocamera mancante). La proprieta' va letta gia' da `apexd-bootstrap` (`apex_file_repository.cpp:85-137`):
`init_dev_config` potrebbe scriverla in early-init (`apexd_select_prop`), ma in quel momento le camere USB non sono ancora enumerate (xhci
c'e', ma i dispositivi compaiono dopo ~1-3 s; init non ha timeout e `init_dev_config` e' limitato a 700 ms), quindi per le camere USB la scelta
non e' possibile; resta possibile solo per i sensori ACPI (statici), da riprendere se servira (decisione D5: "APEX attivabili quando servira'").
Il servizio `chuwi-camere-funzioni` (`camere_funzioni.cpp`, `chuwi-camere-funzioni.rc`) gira ora in `on boot`, senza bloccare init, e RILEVA soltanto:
- aspetta che l'USB si assesti (nessun nuovo dispositivo per 500 ms, al massimo 3 s);
- camere USB interne (stesso codice del provider `external`, `hal/webcam/verso-usb`): frontale e/o posteriore;
- sensori di immagine ACPI presenti (`/sys/bus/acpi/devices/<HID>/status` bit 0, prefissi di HID in `camere_funzioni.cpp`: INT347x escluso il PMIC INT3472,
  GCTI, OVTI, HIMX, SONY, ...): uno = frontale, due o piu' = frontale + posteriore;
- ripiego manuale, riga di comando del kernel `androidboot.chuwi.camere=auto|nessuna|frontale|posteriore|entrambe` (`ro.boot.chuwi.camere`);
- esito in `vendor.chuwi.camere.frontale`, `.posteriore`, `.fonte`; registro `chuwi-camere` nel logcat (diagnosi, nessun effetto sulle funzioni).
Una webcam esterna collegata a caldo non cambia le funzioni: resta `camera.external` (`hal/webcam`). `CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI=false` toglie
APEX e servizio (prodotto senza fotocamere). SELinux: dominio `chuwi_camere_funzioni` (`sepolicy/`), `set_prop` solo su `vendor_chuwi_camere_prop`.
Prove: `script/prove/prova-verso-usb.sh` (host: la scelta automatica su alberi sysfs finti, `camere_funzioni --sys RADICE --stampa`), `prova-camere-funzioni.sh`
(QEMU, ripiego frontale / posteriore / nessuna: funzioni sempre tutte dichiarate, esito del rilevamento nelle proprieta') e i controlli di `prova-webcam.sh` (rilevamento automatico: nessuna, funzioni dichiarate lo stesso) e `prova-fotocamera-hal.sh` (ripiego entrambe).
Limite: un sensore con HID non in elenco non viene contato; non provato su tablet (Hi10 X1, Hi10 Max). Schede FOT-41, FOT-44, FOT-15.

## Limiti e rischi (da sapere prima della prima compilazione)

- Mai compilato su AOSP. Verificato senza compilare: elenchi di sorgenti e intestazioni (`controlla-android-bp.py`, preprocessore),
  sintassi dei file della HAL toccati dalle patch (g++ dell'host, solo `-fsyntax-only`), metodi AIDL V1 del provider contro AOSP. NON verificati:
  i sorgenti del provider (servono gli header AIDL generati), il collegamento delle librerie, la politica SELinux. Aspettarsi qualche giro di
  correzioni a `modello-hal.bp` e alla sepolicy.
- Non provato in QEMU: nulla finche' non si compila. Sul tablet (gate 5.3): l'ISP software su sensori veri, posizione e rotazione dal firmware,
  qualita' dell'immagine (rumorosa, niente autofocus ne' lens shading), anteprima nelle quattro rotazioni.
- L'ISP software `simple` ha un solo flusso elaborato: piu' flussi Android di dimensioni diverse nella stessa configurazione falliscono
  (stessa dimensione: ok, condividono il flusso). Anteprima + JPEG della stessa dimensione va; di dimensioni diverse no.
- Gli id dei sensori nei dati dei driver sono quelli dell'attuale firmware; ipu-bridge li chiama LNK0/LNK1.
- Layout dei buffer Android: la HAL assume NV12 con stride = larghezza e piani contigui (limite noto di libcamera: Android non offre una API
  per il layout). Con gralloc minigbm va per larghezze multiple di 64 (320, 640, 1280, 1920) e altezze 240-720; 1080 puo' avere l'altezza
  allineata: da provare.
- Nessuna miniatura JPEG per sorgenti RGB (il `Thumbnailer` vuole NV12); lo scatto JPEG non e' coperto dalla prova.
- Avvio: libcamera enumera i dispositivi una volta (sysfs, niente udev): se il provider parte prima che i driver dell'IPU6 abbiano creato i nodi,
  zero camere fino a un riavvio del servizio. Da osservare sul tablet; rimedi possibili (ordine di avvio, nuovo tentativo) fuori da questo binario.
- Camere concorrenti non supportate; torcia e camere logiche no.
- Licenze: provider e dispositivo Apache-2.0 (Raspberry Vanilla / AOSP), HAL LGPL-2.1+ (libcamera).
