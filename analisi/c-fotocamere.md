# Analisi 0.6c - Fotocamere in Android puro tramite libcamera

Data: 27 nov 2026. Legenda: [V] verificato alla fonte (pagina letta oggi), [D] dedotto.
Sigle fonti: DS = https://sources.debian.org/data/main/libc/libcamera/0.7.2-1/ (sorgenti libcamera 0.7.2, ultima in Debian sid);
RV = https://github.com/raspberry-vanilla/android_external_libcamera (ramo `android-17.0`);
HI = https://android.googlesource.com/platform/hardware/interfaces/+/refs/heads/main/ ;
GH = https://raw.githubusercontent.com/torvalds/linux/master/ (kernel mainline).

## Domanda
Come far funzionare le fotocamere (integrate IPU6 con GC5035/GC8034, USB UVC, virtuali per i test) in Android 17 puro con libcamera, senza componenti proprietari, e come le usa Chromium.

## Risposta breve
1. La HAL Android di libcamera esiste ancora (`src/android`, modulo legacy `camera_module_t`), ma Android 16/17 vuole solo il provider AIDL. Esiste già un provider AIDL pronto sopra quella HAL, con file Soong (Android.bp generati da ninja-to-soong), nel ramo `android-17.0` di Raspberry Vanilla. Compila solo la pipeline Raspberry Pi: va rigenerato per `simple`.
2. IPU6: libcamera 0.7.2 lo supporta con la pipeline `simple` + ISP software (CPU, e GPU via EGL/GLES 2.0). Il driver `intel-ipu6` carica un firmware binario (`intel/ipu/ipu6epadln_fw.bin`): accettato dall'utente (informazione del coordinatore).
3. GC5035 e GC8034: nessuno dei due ha un driver nel kernel mainline, né una voce in libcamera, né una voce in `ipu-bridge`. I driver li abbiamo già in un progetto nostro (non è un blocco); restano da aggiungere helper/proprietà in libcamera e le voci `ipu-bridge`.
4. Webcam USB: l'HAL "external camera" di AOSP funziona in Android 17, ma accetta solo MJPEG (e Z16). Convive con un secondo provider (istanze diverse).
5. Prove senza hardware: `vimc` ha una pipeline libcamera dedicata e va in QEMU; `vivid` no.
6. Chromium usa sempre camera2; non pretende FULL, ma vuole YUV_420_888 e alcune chiavi di metadati.
7. Trovata una trappola certa: la HAL di libcamera accetta solo camere che producono NV12/NV21 nativi; l'ISP software produce solo RGB, le UVC danno YUYV/MJPEG. Senza una patch (conversione in NV12) non si avvia nessuna camera.

## Verdetto (definitivo, dopo la verifica sui sorgenti del 27 nov 2026)
Si fa così:
- Due provider AIDL, con istanze diverse nel manifest VINTF: `external/0` (AOSP, webcam USB) e `libcamera/0` (libcamera, camere integrate e `vimc`). Il precedente c'è in AOSP (Cuttlefish auto) e cameraserver legge tutte le istanze dichiarate.
- libcamera 0.7.x ufficiale (non quello in `external/libcamera`, che è un fork ChromeOS senza softISP né IPU6) aggiunto al manifest come nuovo progetto; per il provider AIDL si parte dal ramo `android-17.0` di Raspberry Vanilla (Apache-2.0 il provider; libcamera LGPL). Si rigenera Android.bp con ninja-to-soong per `-Dpipelines=simple,vimc`, IPA `simple`, EGL attivo, `uvcvideo` escluso. Come modello Soong si può usare l'Android.bp del fork in `external/libcamera` (genrule, host tool python, libyuv/libexif/libyaml/libjpeg/libgbm già in `external/`).
- Patch nostra obbligatoria: conversione RGB (XRGB8888) -> NV12 nella HAL (libyuv) o uscita NV12 dalla softISP.
- Vanno scritte da noi: righe SELinux (`service_contexts` e `file_contexts` per `libcamera/0` e `external/0`) e frammento VINTF.
- Fase 1: `vimc` in QEMU + webcam UVC su external HAL. Fase 2: camere IPU6 del Hi10 X1; driver GC5035/GC8034 già disponibili in un progetto nostro di patch kernel, firmware IPU6 accettato dall'utente; restano da fare helper/proprietà libcamera, voci `ipu-bridge`/ACPI, `camera_hal.yaml`.
Ripiego su: se patch NV12 o provider si rivelano ingestibili, solo external HAL (webcam USB) e camere integrate fuori dalla v1.

## Dettagli per punto

### 1. libcamera Android HAL
- [V] `src/android` in 0.7.2 contiene `camera3_hal.cpp`, `camera_device.cpp`, `camera_hal_manager.cpp`... e `meson.build`; nessun Android.bp/Android.mk. DS `src/android/` (https://sources.debian.org/src/libcamera/0.7.2-1/src/android/). Non è stata abbandonata: è ancora in 0.7.2.
- [V] Esporta `HAL_MODULE_INFO_SYM`, `camera_module_t`, `module_api_version = CAMERA_MODULE_API_VERSION_2_4`, nome "libcamera camera HALv3 module" (DS `src/android/camera3_hal.cpp`). È l'interfaccia legacy (libhardware), non AIDL. Con meson viene `libcamera-hal.so` (DS `src/android/meson.build`).
- [V] Il provider HIDL con caricamento legacy esiste ancora nel ramo main di AOSP (`hw_get_module(CAMERA_HARDWARE_MODULE_ID...)` in HI `camera/provider/2.4/default/LegacyCameraProviderImpl_2_4.cpp`), ma le matrici di compatibilità FCM livello 8, 202404, 202504, 202604 elencano `android.hardware.camera.provider` solo AIDL, versioni 1-2 (liv. 8) / 1-3 (202404, 202504) / 1-4 (202604 e 202704; corretto dopo la verifica sul ramo android17-release); solo la matrice 7 ha anche HIDL 2.4-7 (HI `compatibility_matrices/compatibility_matrix.{7,8,202404,202504,202604}.xml`). [D] Quindi per Android 16/17 il provider HIDL non è utilizzabile.
- [V] Nessun involucro AIDL "universale" per HAL legacy in AOSP: in `hardware/interfaces/camera/provider/default` c'è solo `ExternalCameraProvider` (AIDL, V1) (HI `camera/provider/default/`). Il provider di riferimento Google è in `hardware/google/camera/common/hal/aidl_service` e poggia su un livello HWL (esempio: `devices/EmulatedCamera`) (https://android.googlesource.com/platform/hardware/google/camera/+/refs/heads/main/). Strada più pesante: non adatta.
- [V] Soluzione esistente: RV ha `src/android/hal/provider` (`LibcameraProvider.cpp`, `service.cpp`, `.rc`, `.xml` VINTF con istanza `libcamera/0`, `Android.bp`, apex_manifest) e `src/android/hal/device` (`LibcameraDevice*.cpp`, `LibcameraDeviceSession*.cpp`, `convert.cpp`). Il provider: implementa `BnCameraProvider`, carica il modulo con `hw_get_module(CAMERA_HARDWARE_MODULE_ID...)`, accetta device 1.0, 3.2-3.5 (3.6 con modulo >= 2.5) (https://raw.githubusercontent.com/raspberry-vanilla/android_external_libcamera/android-17.0/src/android/hal/provider/LibcameraProvider.cpp). È impacchettato in un APEX vendor `com.android.hardware.camera.libcamera` (Android.bp provider). Camere concorrenti non supportate (disabilitate).
- [V] Il registro modifiche del progetto Raspberry Vanilla (Android 16): "convert libcamera HAL to AIDL", "convert libcamera makefiles to soong blueprint (ninja-to-soong)", libcamera 0.7.0 ad aprile 2026 (https://forums.raspberrypi.com/viewtopic.php?t=389025).
- [V] Build: `Android.bp` in RV è generato da ninja-to-soong ("DO NOT MODIFY MANUALLY") e contiene solo pipeline `rpi` (vc4, pisp); modulo `camera.libcamera` in `hw` (RV `Android.bp`). Il README di ninja-to-soong dà `libcamera-rpi` come unico bersaglio libcamera; per aggiungerne uno si scrive un file progetto in Rust e uno script `gen-ninja.sh` (https://github.com/raspberry-vanilla/android_external_rust_ninja-to-soong). Altro approccio noto: STMicroelectronics genera Android.bp con uno script Python (https://wiki.st.com/stm32mpu/wiki/Camera_subsystem_for_Android; pagina non caricata in pieno, solo riassunto da ricerca).
- [V] `platform/external/libcamera` esiste su android.googlesource.com con rami `android17-release`, e il ramo main è vuoto (https://android.googlesource.com/platform/external/libcamera/+/refs/heads/main/). SMENTITO per android17-release: sul server `external/libcamera` ha contenuto (fork ChromeOS "mtkisp7"), vedi sezione di verifica. Non è però la base giusta (niente softISP/IPU6): libcamera 0.7.x va aggiunto a parte.
- [V] GloDroid non cita libcamera nella pagina letta (https://github.com/GloDroid/glodroid_manifest): nessuna prova che lo usi.

### 2. IPU6 + software ISP
- [V] libcamera 0.7.2: IPU6 nella pipeline generica `simple`, con ISP software (`{ "intel-ipu6", {}, true }`; c'è anche `intel-ipu7`) (DS `src/libcamera/pipeline/simple/simple.cpp`; DS `Documentation/platform_support.rst`). Doppio flusso: raw + processato.
- [V] Opzioni a runtime: `LIBCAMERA_SOFTISP_MODE=cpu|gpu` (gpu cade su cpu senza EGL), `software_isp.threads` (default 2), `LIBCAMERA_PIPELINES_MATCH_LIST` (DS `Documentation/runtime_configuration.rst`).
- [V] CPU: debayer in `debayer_cpu.cpp`; uscite solo RGB888, BGR888, XRGB8888, ARGB8888, XBGR8888, ABGR8888. GPU: `debayer_egl.cpp`, uscite solo XRGB/ARGB/XBGR/ABGR8888 (DS `src/libcamera/software_isp/`). Nessuna uscita NV12 (punto 7 sotto).
- [V] Algoritmi IPA `simple`: BlackLevel, Awb, Ccm (spento di default, "significant performance impact"), Adjust, Agc (DS `src/ipa/simple/algorithms/`, `data/uncalibrated.yaml`). Mancano: autofocus, riduzione rumore, pixel difettosi, lens shading (in lavorazione), black level dopo il debayer "scorretto" (https://ftp.fau.de/fosdem/2026/ud2120/TKSK3G-libcamera-softisp.vtt; DS `software_isp/TODO.md`). La CPU a bassa potenza fatica; su x86 recente va bene (stesso VTT). GPU ISP: in 0.7 "preliminare" (https://scour.ing/@emschwartz/p/https://www.phoronix.com/news/libcamera-0.7, da ricerca, non letta in pieno).
- [V] Qualità: immagine rumorosa, saturazioni (FOSDEM 2026, link sopra). [D] Per una tavoletta N100 è sufficiente per videochiamate/browser; non per foto di qualità.
- [V] Kernel mainline: `intel-ipu6` con varianti `ipu6`, `ipu6se`, `ipu6ep` (ADLP, RPLP), `ipu6epadln` (ADL-N), `ipu6epmtl` (GH `drivers/media/pci/intel/ipu6/ipu6.c`). L'N100 è ADL-N: coperto.
- [V] Firmware richiesto: nomi `intel/ipu/ipu6epadln_fw.bin` ecc. definiti in GH `drivers/media/pci/intel/ipu6/ipu6.h`; l'autenticazione con il CSE (`ipu6_buttress_authenticate`) è in `ipu6-buttress.c`. [D] Il driver non completa il probe senza quel file (da confermare sul sorgente: cercare `request_firmware` in `ipu6.c`). Il file viene da linux-firmware (blob Intel, ridistribuibile ma proprietario). Questo contrasta con "niente componenti proprietari senza decisione esplicita": va chiesta.
- [V] `ipu-bridge` (GH `drivers/media/pci/intel/ipu-bridge.c`): 33 HID, tra cui l'unico GalaxyCore è `INT0310` (GC0310). Nessun GC5035/GC8034. Fedora spedisce IPU6 con softISP da Fedora 42 (FOSDEM 2026).

### 3. Sensori GC5035 e GC8034
- [V] Mainline `drivers/media/i2c`: presenti `gc0308, gc0310, gc05a2, gc08a3, gc2145`; assenti `gc5035.c` e `gc8034.c` (https://github.com/torvalds/linux/tree/master/drivers/media/i2c). Attenzione: GC05A2/GC08A3 sono sensori diversi dai nostri.
- [V] GC5035: serie v4 del settembre 2020 mai entrata (https://lkml.iu.edu/hypermail/linux/kernel/2009.0/03400.html): solo DT (`galaxycore,gc5035`), nessun ACPI, nessuna selection API, nessun orientamento. Esiste `gc5035.c` fuori albero nel repo Intel `ipu6-drivers` (https://github.com/intel/ipu6-drivers/tree/master/drivers/media/i2c), con segnalazioni di problemi su ADL-M (issue #279). [D] Probabile fonte più adatta (ACPI), ma da adattare a kernel 7.3 e a libcamera.
- [V] GC8034: nessun driver mainline; copia Rockchip del 2017 in kernel vendor 5.10 (https://cgit.radix-linux.su/orangepi/linux-orangepi-5.10.y.git/trunk/drivers/media/i2c/gc8034.c). [D] Va riscritto/portato (GPL, uso licenziabile ma fuori standard).
- [V] libcamera 0.7.2: nessun `CameraSensorHelper` per gc5035/gc8034 (ci sono solo gc05a2, gc08a3, ov01a10...) (DS `src/ipa/libipa/camera_sensor_helper.cpp`) né voce nelle proprietà (DS `src/libcamera/sensor/camera_sensor_properties.cpp`: `get()` avvisa e restituisce nullptr).
- [V] Senza helper la softISP NON si ferma: avviso "Failed to create camera sensor helper" e uso del guadagno V4L2 grezzo (DS `src/ipa/simple/soft_simple.cpp`); senza proprietà mancano solo dimensione cella, test pattern, ritardi (default "unverified") (DS `camera_sensor_raw.cpp`). Il tuning è `uncalibrated.yaml`. Perciò gli helper (livello nero, curva guadagno) si scrivono dopo, per la qualità.
- [V] Requisiti libcamera sul driver: controlli obbligatori analogue gain, exposure (in righe), HBLANK, VBLANK, PIXEL_RATE; obbligatori in `camera_sensor_raw.cpp` anche `V4L2_CID_CAMERA_ORIENTATION` e le selection CROP_BOUNDS/DEFAULT/CROP, altrimenti init -EINVAL (DS `camera_sensor_raw.cpp`, `Documentation/sensor_driver_requirements.rst`). [D] Il driver GC5035 del 2020 non ha selection né orientamento: da completare. Il codice in `camera_sensor.cpp` sceglie tra `raw` e `legacy` (da verificare quale ramo è usato).
- Ipotesi da controllare sul tablet (non verificata): gli ID ACPI dei due sensori (HID) e la presenza della tabella `SSDB`; senza, `ipu-bridge` non crea il grafo.

### 4. Webcam USB (UVC)
- [V] AIDL external provider in AOSP: `ExternalCameraProvider.cpp` scansiona `/dev/video*`, hotplug con inotify su `/dev/`, accetta nodi con `V4L2_CAP_VIDEO_CAPTURE`, nome `device@<ver>/external/<id>`, config via `ExternalCameraConfig::loadFromCfg()` (HI `camera/provider/default/ExternalCameraProvider.cpp`). Binario `android.hardware.camera.provider-V1-external-service` (HI `camera/provider/default/Android.bp`).
- [V] Livello hardware riportato: EXTERNAL. Formati accettati solo MJPEG (colore) e Z16 (profondità): "Only support MJPEG for now"; YUYV non supportato (https://android.googlesource.com/platform/hardware/interfaces/+/android17-release/camera/device/default/ExternalCameraDevice.cpp). Webcam senza MJPEG non funzionano.
- [V] Configurazione: `/vendor/etc/external_camera_config.xml` (percorso predefinito secondo copie storiche; da confermare in `ExternalCameraConfig.cpp` ramo 17) con lista `ignore` dei video interni da scartare, `FpsList`, `MaxJpegBufferSize`, `NumVideoBuffers`; nel manifest `external/0`; kernel `CONFIG_USB_VIDEO_CLASS`, `CONFIG_MEDIA_USB_SUPPORT`; SELinux `hal_camera_service` (https://source.android.com/docs/core/camera/external-usb-cameras). Limiti dichiarati: uso leggero, niente controllo ISP, niente profili camcorder.
- [V] Convivenza: la matrice FCM accetta istanze con regex `[^/]+/[0-9]+` (HI matrici); RV dichiara `libcamera/0` come istanza distinta. [D] Due servizi con istanze `external/0` e `libcamera/0` sono possibili. Per non avere camere doppie: libcamera senza pipeline `uvcvideo`, e nel config esterno `ignore` per i nodi IPU6 (che probabilmente verrebbero comunque scartati perché non MJPEG).
- [V] Alternativa "libcamera per tutto": la sua HAL tratta le UVC come `Location=External` (id da 1000) (DS `camera_hal_manager.cpp`), ma serve la patch NV12 (le UVC danno YUYV/MJPEG) e una RFC del 2023 per YUYV->NV12 via libyuv (https://lists.libcamera.org/pipermail/libcamera-devel/2023-September/039127.html) non risulta verificata come integrata. Scartata: più lavoro, nessun vantaggio.

### 5. Fotocamere virtuali
- [V] `vimc` è nei dispositivi supportati da libcamera (DS `platform_support.rst`); pipeline `vimc.cpp` richiede 9 entità, usa solo il ramo B (Sensor B, Debayer B, Scaler), uscite RGB888/BGR888 (DS `src/libcamera/pipeline/vimc/vimc.cpp`). Kernel: `CONFIG_V4L_TEST_DRIVERS` + `CONFIG_VIDEO_VIMC` (modulo) (GH `drivers/media/test-drivers/Kconfig`, `vimc/Kconfig`).
- [V] `vivid`: esiste in kernel, ma libcamera non ha pipeline per esso nell'elenco letto (DS `platform_support.rst`). [D] Utile solo con l'external HAL se esporta MJPEG (da verificare; probabilmente no).
- [D] In QEMU niente camera emulata: si caricano `vimc` nel guest. Per UVC reale: `-device usb-host` della webcam del server. Un UVC finto con gadget `dummy_hcd` + `f_uvc` è possibile ma da provare.
- [D] `vimc` NON copre la trappola NV12 (esce RGB): serve la patch di conversione anche lì. Serve però a provare provider, APEX, SELinux, Chromium senza hardware.

### 6. Chromium e camera2
- [V] `VideoCaptureFactory.java` crea sempre `VideoCaptureCamera2` (https://chromium.googlesource.com/chromium/src/+/refs/heads/main/media/capture/video/android/java/src/org/chromium/media/VideoCaptureFactory.java).
- [V] `VideoCaptureCamera2.java` (stessa cartella): legge `REQUEST_AVAILABLE_CAPABILITIES` (BACKWARD_COMPATIBLE, MANUAL_SENSOR), `INFO_SUPPORTED_HARDWARE_LEVEL` (mappa anche EXTERNAL), `SCALER_STREAM_CONFIGURATION_MAP` (YUV_420_888 per anteprima, JPEG per foto), `SENSOR_INFO_ACTIVE_ARRAY_SIZE`, `SENSOR_ORIENTATION`, `LENS_FACING`. Richiede `CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES` non vuoto; dereferenzia direttamente `CONTROL_AE_COMPENSATION_STEP` e le modalità di stabilizzazione (null = rischio crash). Usa TEMPLATE_PREVIEW e TEMPLATE_STILL_CAPTURE.
- [V] La HAL libcamera dichiara sempre LIMITED, BACKWARD_COMPATIBLE (+RAW se 16 bit), AE {ON}, AWB {AUTO}, AF {OFF} (DS `camera_capabilities.cpp`). [D] Basta per Chromium (non chiede FULL). Formati: YCbCr_420_888/IMPLEMENTATION_DEFINED da NV12/NV21 e BLOB (JPEG) generato dalla HAL. L'external HAL dà EXTERNAL.
- [D] Serve anche il file `camera_hal.yaml` (cartella `LIBCAMERA_SYSCONF_DIR`) con `location` e `rotation` per ogni camera interna; senza, la camera interna viene rifiutata (DS `camera_hal_config.cpp`, `camera_hal_manager.cpp`). Per il Hi10 X1 (due camere, fronte e retro) lo si scrive a mano.

### 7. Trappola formato NV12 (verificata)
- [V] `camera3FormatsMap`: YCbCr_420_888 e IMPLEMENTATION_DEFINED = {NV12, NV21}, "mandatory"; senza mappatura: "Failed to map mandatory Android format" e `-EINVAL` (DS `camera_capabilities.cpp`).
- [V] Il post-processore YUV accetta solo ingresso = uscita = NV12, solo riduzione (DS `src/android/yuv/post_processor_yuv.cpp`).
- [D] Conseguenza: softISP (RGB) e UVC (YUYV) non producono mai la camera visibile. Soluzione: patch con conversione libyuv (ARGBToNV12 o equivalente) o uscita NV12 dall'ISP. Costo da stimare: CPU del N100, un frame in più.

## Da verificare sui sorgenti scaricati
- Albero AOSP 17: `hardware/interfaces/camera/provider/default/` (ExternalCameraProvider, `external-service.cpp`); `camera/device/default/ExternalCameraConfig.*` (cercare `kDefaultCfgPath`, `<ignore>`); `compatibility_matrices/compatibility_matrix.202604.xml` (voce `android.hardware.camera.provider`); `hardware/interfaces/camera/device/aidl` (`ICameraDevice.aidl` versione).
- Se il provider RV compila su vero AOSP 17: cercare `camera.device-libcamera-impl`, `libcamera_aidl_defaults`, `soong_config_module_type` `libcamera.ipa` in `src/android/hal/*/Android.bp`; verificare dipendenze `libyuv`, `libexif`, `libjpeg`.
- `LibcameraDeviceSession.cpp`: come usa `camera3_device_t`, gestione buffer gralloc (`buffer_handle_t` -> dmabuf).
- kernel 7.3: `grep -n request_firmware drivers/media/pci/intel/ipu6/ipu6.c`; `grep -n "INT0310\|GCT" drivers/media/pci/intel/ipu-bridge.c`; `ls drivers/media/i2c | grep -i gc`; `CONFIG_VIDEO_INTEL_IPU6`, `CONFIG_INTEL_IPU6_...`; `drivers/media/pci/intel/ipu6/ipu6-isys*.c`.
- libcamera: `grep -rn "NV12" src/libcamera/software_isp src/libcamera/pipeline/simple`; `src/libcamera/sensor/camera_sensor.cpp` (scelta raw/legacy); `src/ipa/libipa/camera_sensor_helper.cpp` (modello per aggiungere gc5035/gc8034); `meson_options.txt` (`pipelines`, `ipas`, `android`, opzione GPU/EGL, `-Dgstreamer`, `-Dpycamera` da spegnere).
- Sul tablet (solo lettura): `cat /sys/firmware/acpi/tables/DSDT` e `SSDB`, `ls /sys/bus/acpi/devices | grep -i gc` per gli HID dei sensori; `lspci -nn | grep -i 462e`.

## Rischi
1. Firmware IPU6 proprietario: senza di esso niente camere integrate. Decisione utente (alternativa: solo UVC). Gravità: alta.
2. Driver GC5035/GC8034 non mainline, da portare e completare (selection API, orientamento, ACPI, ipu-bridge). Lavoro di kernel non banale. Alto.
3. Patch NV12 obbligatoria nella HAL; manutenzione fuori dall'upstream libcamera. Medio.
4. Provider AIDL RV: progetto piccolo (Raspberry Vanilla), legato a APEX e a ninja-to-soong; ogni aggiornamento di libcamera va rigenerato. Medio.
5. Qualità softISP (rumore, no autofocus, no lens shading): immagini mediocri; la CPU N100 deve reggere. Medio-basso.
6. L'external HAL accetta solo MJPEG: webcam solo-YUYV non funzionano. Basso (la maggior parte lo ha).
7. Dati ricavati da pagine web lette tramite un modello di riassunto (WebFetch): i dettagli di riga vanno riverificati sui sorgenti prima della decisione. Pagine non raggiungibili: gitlab.freedesktop.org (Anubis), baylibre, wiki ST (timeout).
8. [D] Android 17 potrebbe cambiare AIDL camera (versione 4+) oltre l'intervallo 1-3 del provider RV: ricontrollare `compatibility_matrix.202604.xml` all'inizio.
