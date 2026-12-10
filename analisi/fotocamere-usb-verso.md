# Fotocamere USB interne: come dare il verso (frontale/posteriore) e tenere le webcam esterne come esterne

Lavoro R-D5a, fase 1: **solo analisi e proposta**, nessun codice nell'immagine. Data: 2026-12-08.
Ramo `binario-D5-fotocamere`. Ogni affermazione sui sorgenti ha il suo `file:riga`; dove non ho potuto verificare lo dico
(`[non verificato]`). I percorsi sono relativi a `/media/CHUWI-ANDROID/aosp` (AOSP), `/media/CHUWI-ANDROID/kernel/src` (kernel 7.3 che
compiliamo) e `/media/CHUWI-ANDROID/libcamera/src` (libcamera v0.8.0 pulita, prima delle nostre patch).

## 1. Raccomandazione in breve

1. **Strada (a): tenere il provider `external` di AOSP come unico gestore delle fotocamere USB e dargli una patch piccola** (circa 60-80
   righe in `hardware/interfaces/camera/device/default`, in `patch-aosp/fotocamere/`). La patch legge dal `sysfs` se la camera è
   saldata (`removable=fixed`), la posizione (`physical_location/panel`) e, come ripiego, un'indicazione nel nome ("front", "rear").
   Se la camera è interna dichiara FRONT o BACK, altrimenti resta EXTERNAL come oggi.
2. **Strada (b) (libcamera con `uvcvideo`): non adesso.** Costa molto di più, perde il collegamento a caldo delle webcam e
   non risolve da sola il problema (la pipeline `uvcvideo` conosce solo "frontale" ed "esterna", mai "posteriore"). Va tenuta come
   progetto a parte, se un giorno servirà supportare webcam solo-YUYV.
3. **Niente camere doppie, senza regole sui numeri dei nodi**: con la strada (a) le USB hanno un solo provider; libcamera resta senza
   `uvcvideo` come oggi (`hal/libcamera/prepara-libcamera.sh:338`).
4. **R-D5b**: le funzioni `camera.front/back` per le USB interne si possono decidere solo **dopo** che l'USB è enumerata, quindi non
   in `init_dev_config` in early-init. Si sceglie con un passo breve e a tempo limitato **prima del riavvio di apexd in `post-fs-data`**
   (dettagli al §5). L'APEX non è obbligatorio: basta la sola finestra temporale giusta.
5. **Prova in QEMU**: sì, in due livelli (§6). Il primo (modulo finto che imita `removable` e `physical_location`) è sicuro e
   basta a provare la logica; il secondo (porta ACPI vera con `_PLD`) è un'estensione da tentare.
6. **Prima di scrivere codice servono i dati veri dell'Hi10 Max** (§3): oggi non sappiamo se il suo firmware dica `fixed` e `panel`.
   La Diagnostica va estesa (poche righe) e l'amico deve rilanciarla, oppure eseguire 3 comandi da Linux.

## 2. Gli indizi e quanto valgono

| Indizio | Dove si legge | Come nasce | Affidabilità | Nota |
|---|---|---|---|---|
| `removable` (`fixed` / `removable` / `unknown`) | `/sys/bus/usb/devices/<porta>/removable` (sul `usb_device`) | Prima il firmware: da `_UPC`+`_PLD` della porta (`connectable` + `user_visible` → `removable`; `connectable` senza `user_visible` → `fixed`), poi il descrittore dell'hub se è "compound"; altrimenti `unknown` (`drivers/usb/core/hub.c:2580-2632`, `usb-acpi.c:203-243`) | **Buona quando c'è `fixed`; `unknown` non vale niente** | Un hub esterno comune dà `unknown`: quindi `unknown` va trattato come esterno |
| `physical_location/panel` (`front`, `back`, `top`, `unknown`…) | `.../<porta>/physical_location/panel` | Dal `_PLD` ACPI del dispositivo (`drivers/base/physical_location.c:14-34`); creato per qualunque `struct device` con companion ACPI e `_PLD` (`drivers/base/core.c:3002-3012`) | **Ottima se il produttore la compila; assente o `unknown` spesso** | Il `usb_device` della camera condivide il companion ACPI della porta (`usb-acpi.c:290-322`), quindi l'attributo compare anche sul dispositivo. Niente `rotation` fra gli attributi esposti: la rotazione del sensore non si ricava da qui |
| Nome ("Front Cam", "rear", "back") | `/sys/class/video4linux/videoN/name`, stringhe `product` e `interface` del dispositivo USB | Scritto dal produttore della camera (il suffisso ": Front Cam" viene dalla stringa dell'interfaccia di streaming; il nome V4L2 è tagliato a 31 caratteri, vedi "HY 8M 8058 Came") | **Debole**, ma utile come ripiego; di regola ha senso solo se la camera è già interna | Mai da solo per decidere "interna": una webcam esterna potrebbe chiamarsi "Front" |
| Posizione sulla catena USB (porta diretta del root hub, profondità 1) | percorso `3-8`, `3-9` | Topologia | Debole | Le porte esterne del tablet sono porte dirette come le altre: non distingue |
| Nome ACPI del nodo (es. `\_SB_.PC00.XHCI.RHUB.HS09.FCAM`) | `/sys/bus/usb/devices/<porta>/firmware_node/path` | Nome scelto dal BIOS | Solo un indizio, specifico del singolo BIOS | Sull'Hi10 Max c'è `FCAM` sotto `HS09` (`dati/acpi.txt:242`): conferma che il BIOS conosce la camera, ma non è una regola generale |

Fonti di AOSP/libcamera sullo stesso indizio: libcamera usa solo `removable` (`libcamera/pipeline/uvcvideo/uvcvideo.cpp:573-598`: `fixed` →
frontale, qualunque altro valore → esterna) e dice nel commento che `_PLD` "may be even more unreliable" e che distinguere frontale e
posteriore è un `\todo`. Il provider `external` di AOSP non legge nessun indizio e dichiara sempre EXTERNAL
(`hardware/interfaces/camera/device/default/ExternalCameraDevice.cpp:423-424`).

**Verifica del kernel 7.3**: `removable` e `physical_location` sono comuni a qualunque dispositivo (non solo USB) e li scrive il core
(`drivers/base/core.c:3002-3012`); non servono configurazioni particolari. Controprova: sul server (kernel 7.3 di Debian, firmware
Gigabyte) `/sys/bus/usb/devices/1-9/removable` dà `removable` e `.../physical_location/panel` dà `top` (comando eseguito oggi). Il nostro kernel ha
`CONFIG_ACPI=y` (`kernel/base.config:631`), `CONFIG_USB_VIDEO_CLASS=m` (riga 5558) e `CONFIG_MEDIA_CONTROLLER=y` (riga 5456).
**Cosa non so**: se l'AMI dell'Hi10 Max compili `_UPC`/`_PLD` sulle porte HS08 e HS09.

## 3. Cosa sappiamo dell'Hi10 Max e cosa manca

Dal rapporto dell'amico (`/media/CHUWI-ANDROID/lavoro/rapporti-amici/hi10max-20261207-0759/`):

- Due camere USB UVC interne, entrambe sul bus 3 (xHCI), porte dirette del root hub: `3-8` `1bcf:2d27` "HY USB2.0 2MIC" (card V4L2 "HY 8M
  8058 Came[ra]", nodi video0 e video1) e `3-9` `1bcf:2d28` "HY QSXGA 8908 Camera" (card "…: Front Cam", video2 e video3)
  (`dati/fotocamere.txt`, `dati/usb.txt`). Due nodi per camera: uno di cattura, uno di metadati (`V4L2_CAP_META_CAPTURE`), il provider scarta il secondo
  (`hal/webcam/LEGGIMI.md`, "Come funziona").
- Android le vede come due fotocamere "esterne" 100 e 102 (`dumpsys media.camera`, `dati/fotocamere.txt`): vengono dal provider `external` con
  `CameraIdOffset` 100 + numero del nodo (`ExternalCameraProvider.cpp:56-60`, `ExternalCameraDevice.cpp:55-61`). Se Android le vede, **offrono MJPEG** (filtro in `initOutputCharsKeys`).
- `cam -l` è vuoto (`dati/fotocamere.txt`): normale, libcamera è compilata senza `uvcvideo`.
- ACPI: il BIOS ha un nodo `\_SB_.PC00.XHCI.RHUB.HS09.FCAM` (`dati/acpi.txt:242`) sotto la porta 9 (dove sta la "Front Cam") e **nessun** nodo analogo
  sotto HS08. I nodi `CAM0`/`CAM1` su I2C (`dati/acpi.txt:62,82`) sono fotocamere MIPI non presenti (stato 0) e non c'entrano.
- Fuori da una "hub" esterna: la porta `3-5` è un hub USB 2.0 dell'amico (Samsung, ricevitore Logitech): è il caso tipico di dispositivi esterni.

**Non abbiamo**: `removable`, `physical_location`, `connect_type`/`location` della porta, `firmware_node/path` e le stringhe USB per
nessuno dei due dispositivi (la Diagnostica non li raccoglie). Quindi **non possiamo ancora dire** se la strada (a) funzionerà sull'Hi10
Max senza ripiego sul nome.

### Cosa far raccogliere (nuova sezione "fotocamere USB" in `app/diagnostica/chuwi-diagnostica.sh`, circa 40 righe di shell)

Per ogni `/sys/class/video4linux/video*` che abbia un antenato USB (si sale da `device` fino alla cartella con `idVendor`):
percorso reale; `removable`; tutti i file di `physical_location/`; `idVendor`, `idProduct`, `manufacturer`, `product`; stringa `interface`
dell'interfaccia; `firmware_node/path` (nome ACPI); per la porta del root hub (`usbN/N-0:1.0/usbN-portM/`) `connect_type`, `location` e
`physical_location/*`; infine il file `uevent`. In più, per capire il caso `unknown`: gli stessi attributi del dispositivo padre (hub)
e `bDeviceClass`. In più (facoltativo, ma prezioso): copia **binaria** di `/sys/firmware/acpi/tables/DSDT` e `SSDT*` in un file a parte (il
filtro finale `sanea` va escluso per i binari; la tavola non contiene numeri di serie) così posso leggere `_UPC`/`_PLD` di HS08/HS09 offline con `iasl` (ora non
installato sul server, pacchetto `acpica-tools`). Servirebbe una nuova immagine con la Diagnostica estesa.

### Alternativa subito, senza nuova immagine (se l'amico sa usare un terminale)

Da un Linux live sullo stesso tablet (o da `adb shell` se ha `su`):

    for d in /sys/bus/usb/devices/3-8 /sys/bus/usb/devices/3-9; do
      echo "== $d"; cat $d/product $d/removable $d/physical_location/* 2>&1
      readlink -f $d/firmware_node; cat $d/firmware_node/path 2>&1
    done

Da Windows: Gestione dispositivi → proprietà della camera → "Località" / "Posizione fisica" dicono se Windows la considera interna e il pannello.

## 4. Chi gestisce le fotocamere USB

### 4.a Strada (a): patch al provider `external` di AOSP — raccomandata

**Dove si agisce.** Il provider chiama `ExternalCameraDevice(devPath, cfg)` a ogni nodo trovato (`ExternalCameraProvider.cpp:189-216`; scansione iniziale
righe 244-262, collegamento a caldo con `inotify` righe 285-300). Le caratteristiche statiche si riempiono in
`ExternalCameraDevice::initDefaultCharsKeys` (`ExternalCameraDevice.cpp:357`); alle righe 423-424 c'è `facing = ANDROID_LENS_FACING_EXTERNAL`.
Il percorso del nodo è già in `mDevicePath` (riga 55).

**La patch (stima).**
- Una funzione nuova, `facingFromSysfs(devicePath)` (circa 40-50 righe): sale da `/sys/class/video4linux/videoN/device` fino al `usb_device`
  (cartella con `idVendor`), legge `removable`; se `fixed` guarda `physical_location/panel` (`front`→FRONT, `back`→BACK) e, se manca,
  il nome ("front"→FRONT; "rear"/"back"→BACK); se `fixed` e nessun indizio → FRONT (stessa scelta di libcamera, `uvcvideo.cpp:573-598`).
  `removable`/`unknown` e nessun nome inequivocabile → EXTERNAL. Tutta la funzione sta in un file nostro (`vendor/chuwiandroid/...`,
  linkato dal provider) e il file di AOSP cambia solo di 4-6 righe: la manutenzione a ogni salto di AOSP è quindi di fatto
  "controllare che quelle righe applichino ancora".
- Le righe 423-424 diventano `facing = facingFromSysfs(...)`. Il livello hardware resta EXTERNAL (le capacità reali sono quelle) e la
  documentazione delle metadata non vieta camere interne con livello EXTERNAL (`system/media/camera/docs/metadata_definitions.xml:13538-13541`:
  `deviceType` EXTERNAL non implica livello EXTERNAL; il contrario non è vietato).
- `deviceType`: se la HAL non lo scrive, `cameraserver` lo deduce dal livello e per una camera di livello EXTERNAL scrive `EXTERNAL`
  (`frameworks/av/services/camera/libcameraservice/common/CameraProviderManager.cpp:3144-3170`, dietro il flag `camera_device_type_api`).
  Per una camera interna sarebbe `BUILT_IN`: nella patch si può scriverlo esplicitamente (altre 8-10 righe, con l'aggiunta delle chiavi
  disponibili). **Da decidere**: conta solo per chi legge `INFO_DEVICE_TYPE`; non per Chromium. Proposta: farlo nella stessa patch, ma come
  seconda tappa.
- Il framework non guarda il nome del provider per decidere il verso: usa solo `ANDROID_LENS_FACING` (`CameraProviderManager.cpp:3180-3190`, 3267-3277);
  per le API vecchie `EXTERNAL` viene già mappato a FRONT (riga 3185-3188). Quindi non servono modifiche a `cameraserver`.
- Orientamento: `ANDROID_SENSOR_ORIENTATION` resta il valore di configurazione (`ExternalCameraDevice.cpp:471-477`, `external_camera_config.xml`, default 0). `_PLD` ha
  un campo rotazione ma il kernel non lo espone (§2): per un tablet con camera USB ruotata resta un valore da fissare per modello (nel
  file `<Orientation>` o in un'eccezione per `vid:pid`), da misurare con l'anteprima in prova sul tablet.
- SELinux: il dominio `hal_camera_default` oggi non legge `sysfs`; basta `r_dir_file(hal_camera_default, sysfs)` (1 riga in
  `hal/webcam/sepolicy/hal_camera_default.te`; `hal_camera_libcamera` la ha già, `hal/fotocamera/sepolicy/hal_camera_libcamera.te:44`).
  Non ho trovato `neverallow` su `sysfs` generico in `system/sepolicy/private|public` `[verifica finale in build]`.
- Totale stimato: patch AOSP 8-15 righe + file nostro 60-80 righe + 1 riga sepolicy + prove. **Costo di sviluppo: circa mezza giornata di
  codice, una build, la prova in QEMU.** Rischio: basso (se la funzione fallisce, il ripiego è EXTERNAL come oggi: comportamento invariato).
- Cosa non cambia: formati (solo MJPEG, FOT-11), id (`100+N`, FOT-12), nessun ISP: le webcam solo-YUYV restano non supportate.

**Perché la revisione la sconsigliava, e cosa risponde il costo reale.** La revisione (`analisi/riconoscimento-hardware-revisione-fable.md`, D5b, §1.9)
temeva una patch al codice di AOSP; in realtà il punto di intervento è una sola riga di un'unica funzione e il resto vive in un file nostro, come già
facciamo con `patch-aosp/`. La manutenzione è paragonabile a quella delle altre patch sistemate (audio, wifi, impostazioni).
Resta valido l'avvertimento di non patchare AOSP *più del necessario*: per questo la logica sta fuori dal file di AOSP.

### 4.b Strada (b): libcamera con la pipeline `uvcvideo` — non adesso

Cosa ci sarebbe da fare, voce per voce:

1. **Compilare la pipeline**: `-Dpipelines=simple,vimc` (`hal/libcamera/prepara-libcamera.sh:338`) → aggiungere `uvcvideo`, i suoi sorgenti nel modello Soong e il controllo
   degli elenchi: poche decine di righe. Facile.
2. **Posizione**: la pipeline assegna solo FRONT (se `removable`=`fixed`) o EXTERNAL (`uvcvideo.cpp:587-598`); il posteriore è un `\todo` dichiarato. Per il verso
   giusto serve **comunque** lo stesso codice di classificazione della strada (a) dentro libcamera (altre 20-30 righe in una pipeline di terzi) oppure voci in
   `camera_hal.yaml` per modello (la HAL fa vincere il file, `camera_device.cpp:297-345`, patch 0004), cioè dati specifici per tablet, non generici.
3. **Trappola NV12 (FOT-18)**: la HAL accetta come `YUV_420_888` solo camere NV12/NV21 (`libcamera/src/android/camera_capabilities.cpp:68-100`, errore
   "Failed to map mandatory Android format" alle righe 606-614). Le UVC danno YUYV e/o MJPEG. La nostra patch 0003 ripiega su RGB888/BGR888; qui servirebbe
   estenderla: YUYV → NV12 (`libyuv::YUY2ToNV12`, presente in `external/libyuv/include/libyuv/planar_functions.h:458`, circa 60-100 righe di nuovo
   post-processore sul modello di `post_processor_rgb`) e, per le MJPEG-only, la decodifica MJPEG → NV12 a ogni fotogramma (`MJPGToNV12`,
   `external/libyuv/include/libyuv/convert.h:1054`, richiede libjpeg: `external/libyuv/Android.bp:73,81`), con costo CPU a 1080p/30 da misurare sul N100,
   buffer sorgente di dimensione variabile (diverso da RGB/YUV a dimensione fissa), `bufferCount` (patch 0008), `StreamFormats`, scatto JPEG e
   miniature. **Stima: 200-300 righe e il lavoro di prova più lungo**, su un terreno che libcamera stessa non ha ancora (FOT-11: la RFC YUYV→NV12 non
   verificata come integrata).
4. **Collegamento a caldo**: libcamera è costruita con `-Dudev=disabled` (`prepara-libcamera.sh:339`): l'enumerazione dei dispositivi è fatta
   una volta all'avvio, da `sysfs`. La pipeline `uvcvideo` gestisce solo lo **scollegamento** (`hotplugMediaDevice`, `uvcvideo.cpp:492`), non
   un nuovo collegamento. Una webcam collegata dopo l'avvio del provider **non comparirebbe**; oggi con `external` compare (provata in `prova-webcam.sh`).
   Rimedio: un enumeratore con uevent netlink dentro libcamera (centinaia di righe, LGPL, più SELinux per `netlink_kobject_uevent_socket`) oppure riavviare
   il provider a ogni collegamento: entrambi pesanti.
5. **Avvio**: "libcamera enumera i dispositivi una volta: se il provider parte prima che i driver abbiano creato i nodi, zero camere fino a un riavvio"
   (`hal/fotocamera/LEGGIMI.md`, "Limiti e rischi"); l'USB UVC arriva in ritardo ancora più facilmente (moduli `m`).
6. **Doppioni**: il provider `external` vedrebbe le stesse camere MJPEG (`deviceAdded`, `ExternalCameraProvider.cpp:189-216`): per escluderle servirebbe comunque una patch
   o una lista `<ignore>` (numeri di nodo non stabili, FOT-13). Quindi con (b) la patch al provider `external` **c'è lo stesso**.

**Conclusione sul costo di (b)**: oltre 300 righe di codice di libcamera/HAL, un enumeratore con hotplug nuovo, una patch al provider
`external` in più, e perdita (o rifacimento) del collegamento a caldo; il guadagno (YUYV-only e interne/esterne "come libcamera") non pareggia.
Il suo unico vantaggio reale è la copertura delle webcam solo-YUYV: è un altro progetto (candidato per FOT-11), non questo.

### 4.c Niente camere doppie

- **Con (a)**: un solo gestore per le USB. libcamera resta senza `uvcvideo` (`prepara-libcamera.sh:338`), e non prende mai le USB; il provider `external` scarta i
  nodi non MJPEG (IPU6, vimc) da solo (`hal/fotocamera/LEGGIMI.md`, "Webcam USB: come i due provider si escludono"). Non serve nessuna
  lista di numeri di nodo (FOT-13). Da tenere come controllo di regressione: `prova-fotocamera-hal.sh` (un `libcamera/N` e nessun `external/N` con vimc).
  Un caso residuo reale, **non coperto**: un tablet con IPU6 *e* una camera USB interna avrebbe, giustamente, due camere "frontali"
  (id 0 e 100+N); va bene, è la realtà dell'hardware.
- **Con (b)**: servirebbe disattivare `external` per i nodi `uvcvideo` oppure `<ignore>`: vedi 4.b punto 6.

## 5. Come si combina con R-D5b (funzioni `camera.any/front/back`)

**Fatti verificati.**
- Le funzioni sono file letti **una volta** all'avvio di `system_server`: `etc/permissions` e `etc/sysconfig` di vendor/odm (`SystemConfig.java:745-757`),
  la cartella `sku_<valore>` **unica**, scelta da `ro.boot.product.vendor.sku` (`SystemConfig.java:111,751-760`), e quelle di **ogni APEX attivo** con `ALLOW_FEATURES`
  (`SystemConfig.java:827-838`). Una funzione non si può aggiungere dopo, a caldo.
- Cartelle SKU: una sola dimensione. Per "front sì/no × back sì/no × any" servirebbero più cartelle (`VintfObject`/`SystemConfig` come da revisione §1.7). **Sconsigliato.**
- APEX vendor/odm selezionabili: `ro.boot.vendor.apex.<nome>` = nome del file (o `none`) vale solo per APEX in `/vendor/apex` o `/odm/apex`
  (`system/apex/apexd/apex_file_repository.cpp:85-137`; `none` alla riga 110). La proprietà va impostata **prima che apexd legga i dati**.
- **Finestra temporale**: `init_dev_config` gira prima di `apexd-bootstrap` (`system/core/rootdir/init.rc:1270-1285`, `exec_start apexd-bootstrap` riga 91). Gli APEX **non**
  di bootstrap vengono scansionati e attivati però da `restart apexd` in `post-fs-data` (`init.rc:750-751`) e init aspetta `apexd.status=activated`
  (riga 1027) prima di far partire il resto. Quindi **c'è una seconda finestra**, più tarda, per la scelta: tra l'enumerazione USB e `restart apexd`. `[non verificato]`
  se i nostri APEX di funzioni risultino "bootstrap" o no (di norma no: un APEX di sole funzioni non lo è); da controllare quando si fa R-D5b.
- **Problema dell'USB in early-init**: a quel punto l'USB può non essere ancora enumerata (nel rapporto dell'amico `zygote-start` parte 1 s dopo i `modprobe` dei moduli,
  `registri/dmesg.txt.gz` righe 344-615, ed `uvcvideo` è `=m`). Quindi una decisione sulle camere USB presa in `init_dev_config` sarebbe cieca.
- Al momento nessun APEX di funzioni esiste (le funzioni della fotocamera sono file in `/vendor/etc/permissions`, `hal/fotocamera/frammento-prodotto.mk`); la
  scelta D5 è "funzioni fisse per ora".

**Proposta per R-D5b, in due livelli.**
1. **Fotocamere note da firmware prima dell'USB** (MIPI/IPU6 sull'Hi10 X1): decisione in `init_dev_config` come D1, da ACPI/PCI già letti in early-init. Nessuna novità.
2. **Fotocamere USB interne**: un passo breve, `exec_start`, eseguito in `post-fs-data` **dopo** che `modprobe` ha caricato `uvcvideo` e **prima di `restart apexd`**,
   che attende l'enumerazione dell'USB con un tempo massimo (proposta: finché per 1 s non compaiono nuovi dispositivi, massimo 3 s; init non ha timeout, ci pensa il
   binario) e poi imposta la proprietà di selezione (`ro.boot.vendor.apex.<camera-front>` ecc., stesso "ponte" `vendor_init` di SEL-36). Usa **la stessa funzione di
   classificazione** del provider (un solo file sorgente condiviso), così le funzioni dichiarate e il verso delle camere non possono contraddirsi.
   Costo: da 0 a 3 s di avvio sulle macchine con USB lente, un APEX per funzione (3 piccoli APEX di soli permessi) e il suo lavoro di firma e di prova. Alternativa
   più semplice se gli APEX pesano: dichiarare **sempre** `camera.any`, `camera` e `camera.front` come oggi (limite noto già scritto), e dichiararlo nel LEGGIMI. **Giudizio**: le funzioni contano
   solo per le app che le richiedono come obbligatorie nel manifest, e le nostre app sono fatte da noi: il rischio concreto è basso. Quindi R-D5b per le USB si fa
   **dopo** R-D5a e solo se si vuole la coerenza completa; R-D5a non dipende da R-D5b.
3. Collegamento a caldo (webcam esterna dopo l'avvio): non cambia funzioni; resta `camera.external` fissa (`hal/webcam/android.hardware.camera.external.xml`).

## 6. Prova in QEMU

**Stato di oggi.** La webcam finta è un modulo del kernel (`hal/webcam/prova/modulo/chuwi_webcam_finta.c`) che crea due nodi V4L2 su un **dispositivo
platform** (`platform_device_register_simple`, riga 540; `v4l2_device_register(&pdev->dev…)`, riga 402). Quindi `/sys/class/video4linux/videoN/device` punta a un
dispositivo platform: **non** ha antenato USB, né `removable`, né `physical_location`. Nessun dispositivo video in QEMU (`prova-webcam.sh`, intestazione) e `dummy_hcd`
non fa iso. Conseguenza utile: la prova di oggi è già il caso "webcam esterna": la patch deve lasciarla EXTERNAL (nessuna regressione).

**Livello 1 (consigliato, sicuro): finto antenato USB nel modulo.** Aggiunte al modulo (circa 40-60 righe), tramite un parametro (`modo=esterna|fissa-davanti|fissa-dietro|fissa-senza-posizione|nome-front`):
- `dev_set_removable(&pdev->dev, DEVICE_FIXED)` prima di registrare il dispositivo: è una funzione `inline` (`include/linux/device.h:1142-1146`) e il core crea da solo il file
  `removable` (`drivers/base/core.c:3002-3006`); per `esterna` si imposta `DEVICE_REMOVABLE` oppure `DEVICE_REMOVABLE_UNKNOWN`;
- una cartella `physical_location/` con il file `panel` creata a mano con `sysfs_create_group` (il vero `physical_location` nasce solo da ACPI `_PLD`, che qui manca: lo imita nel formato);
- un file `idVendor` (il marcatore che la patch cerca per riconoscere "ecco il `usb_device`").
È un test della **logica** e dei file letti, non del kernel: il tragitto kernel → sysfs lo garantiscono la lettura dei sorgenti (§2) e la prova di livello 2. La prova controlla poi
`dumpsys media.camera`/camera2: facing FRONT/BACK/EXTERNAL e che l'anteprima funzioni ancora.
Casi: esterna (unknown) → EXTERNAL; fissa + `panel=front` → FRONT; fissa + `panel=back` → BACK; fissa senza `panel` ma nome "Front Cam" → FRONT; fissa senza indizi → FRONT; **due camere insieme**
(il caso Hi10 Max: una fissa-davanti e una fissa-dietro) e una esterna contemporanea.

**Livello 2 (da tentare, non garantito): vera porta ACPI con `_UPC`/`_PLD` in QEMU.** Si può aggiungere una tavola ACPI con `-acpitable file=ssdt.aml` (si passa con `QEMU_EXTRA`,
`script/prove/avvio-qemu.sh:114,679-682`, come già `-smbios` per `init_dev_config`) che descriva, sotto il controller xHCI di QEMU (`qemu-xhci`), un `RHUB` con una porta che abbia `_UPC` (connettibile) e `_PLD`
(`user_visible`=0, `panel`=front) e collegarvi un dispositivo USB emulato da QEMU (`usb-kbd`, `usb-storage`: **non c'è nessun dispositivo video USB** fra quelli di QEMU 10.0.13). In questo modo il kernel produce davvero `removable=fixed` e
`physical_location/panel=front` sul `usb_device` (`usb-acpi.c:203-243, 290-322`, `hub.c:2580-2632`), cioè la prova dell'intera catena kernel → sysfs. Costi e rischi: serve `iasl` per compilare l'SSDT
(non installato sul server: pacchetto `acpica-tools`, da aggiungere come facoltativo a `dopo-riavvio.sh`, oppure AML scritta a mano con uno script); l'`_ADR` della tavola deve coincidere con lo slot PCI
dell'xHCI e con la tavola che QEMU genera già `[non verificato]`; la camera resta finta (il nodo V4L2 del modulo non può avere il dispositivo USB come genitore senza trucchi: nel modulo si cerca
l'interfaccia di un `usb-kbd` per nome e si usa il suo `dev` come genitore di `v4l2_device_register`, come test, `[non verificato]`). Un tentativo di 1-2 ore dice se vale la pena: se non riesce, resta il livello 1.

**Domande esplicite.** *Si può simulare `removable`?* Sì (livello 1, `dev_set_removable`; livello 2, ACPI). *Si può simulare `_PLD`?* Solo il suo risultato in sysfs a livello 1; il vero `_PLD` a livello 2 con SSDT.
Senza ACPI, `removable` di una porta root di `qemu-xhci` sarà verosimilmente `unknown` `[non verificato: non ho misurato una VM]`; è il caso utile "esterna".

**Prova host senza VM (quasi gratis).** Mettere la funzione di classificazione in un'intestazione senza dipendenze da Android, con parametro "radice di sysfs", e provarla su alberi di file finti
(una cartella per caso, compresi i valori veri dell'Hi10 Max quando arrivano): `script/prove/prova-verso-usb.sh`, qualche secondo, nessun avvio.

## 7. Piano proposto per la fase 2 (dopo il tuo OK; niente di questo è ancora fatto)

1. Estendere la Diagnostica e farla rilanciare dall'amico (o 3 comandi da Linux): serve per sapere se l'Hi10 Max dà `fixed`/`panel`.
2. Scrivere la funzione di classificazione (un'intestazione, testata su alberi finti) e la patch al provider `external` (`patch-aosp/fotocamere/0001-...patch`), 1 riga sepolicy.
3. Estendere il modulo finto (livello 1) e `prova-webcam.sh` con i casi del §6; poi, solo se riesce, il livello 2.
4. Scheda `PROBLEMI.md` (area FOT, numero successivo a FOT-38) e aggiornare FOT-11/FOT-13/FOT-15; LEGGIMI di `hal/webcam`.
5. Build e prova QEMU sotto `script/coda-build.sh` (una volta, con le altre D), poi conferma sull'Hi10 Max dell'amico.
6. R-D5b per le USB: dopo R-D5a, con la decisione presa sul §5 (passo pre-apexd oppure funzioni fisse).

## 8. Rischi e punti aperti

- **Il dato che manca**: se il BIOS dell'Hi10 Max dice `unknown`, la strada (a) vede due camere "esterne" e non fa nulla, a meno che il nome non basti (una sola ha "Front Cam"; la posteriore non ha un nome utile).
  In quel caso resta un'eccezione per `vid:pid` (`1bcf:2d28` frontale, `1bcf:2d27` posteriore) in un file di configurazione, che per costruzione non è "generica" ma è la stessa soluzione di `camera_hal.yaml`.
- Il ripiego "fissa senza indizi → FRONT" può dare due frontali; è meglio di due esterne? Credo di sì per la maggior parte dei tablet e dei portatili (una sola camera, frontale), ma va deciso.
- Una camera interna con livello EXTERNAL e verso FRONT: nessun problema noto per Chromium (usa `LENS_FACING`); non provato con CTS (non lo eseguiamo).
- `physical_location` non porta la rotazione del sensore: l'orientamento delle immagini USB interne resta una configurazione da misurare sul tablet.
- Il ritardo di avvio del passo pre-apexd (§5) è da misurare; se pesasse, si ripiega sulle funzioni fisse.
