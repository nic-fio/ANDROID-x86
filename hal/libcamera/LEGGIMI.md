# hal/libcamera/ - binario 5-B (fase 5.2): libcamera dentro AOSP

Compila libcamera v0.8.0 dentro AOSP, con la pipeline `simple` e l'elaborazione software dell'immagine (softISP, IPA `softisp`), la
pipeline `vimc` (fotocamera virtuale del kernel, per provare in QEMU) e lo strumento da riga di comando `cam`. Il collegamento al
servizio fotocamera di Android e' il binario 5-C (`hal/fotocamera`, che usa anche questa cartella), niente componenti proprietari (niente IPU6 HAL di Intel: l'IPU6 si pilota con
`simple` + softISP, tutto libero).
La cartella viene copiata sul server in `aosp/vendor/chuwiandroid/libcamera/` da `script/sincronizza.sh`; il prodotto raccoglie da solo
`frammento-prodotto.mk` e `sepolicy/`. Perche' `hal/libcamera/` e non `hal/fotocamera/libcamera/` come nel piano: sincronizza.sh e
raccolta.mk guardano solo `hal/<nome>/` (un livello); `hal/fotocamera/` e' il binario 5-C.

## Come si arriva alla prova (comandi)

1. `script/sincronizza.sh` (progetto -> aosp/vendor/chuwiandroid/libcamera/).
2. `aosp/vendor/chuwiandroid/libcamera/prepara-libcamera.sh` (in background; ultima riga del registro `LIBCAMERA SORGENTI: SI`): scarica,
   genera, controlla e scrive `prebuilt/` (circa 5 MB). Senza `prebuilt/` il frammento di prodotto non aggiunge nulla e la build non cambia.
3. Kernel con vimc: `kernel/compila-kernel.sh` e `kernel/prepara-per-aosp.sh` (`CONFIG_VIDEO_VIMC=m` e' in `kernel/android.config`, sezione 23).
4. Compilazione, dalla coda: prima i soli moduli, per vedere gli errori presto:
   `script/coda-build.sh libcamera-moduli -- bash -c 'vendor/chuwiandroid/patch-aosp/applica-patch.sh && source build/envsetup.sh && lunch chuwiandroid_x86_64-aosp_current-userdebug && m -j8 libcamera libcamera-base ipa_softisp ipa_vimc libcamera-cam'`
   poi l'immagine: `script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug $(nproc)` (dalla coda, come sempre).
5. `script/prove/prova-libcamera.sh` -> `LIBCAMERA: SI/NO` (in background, `--stato`, `--help`). `--modulo-vimc <vimc.ko>` per usare un modulo
   compilato a parte se il kernel dell'immagine non e' ancora quello nuovo.

## Che cosa c'e'

| File | Che cosa fa |
|---|---|
| `prepara-libcamera.sh` | scarica libcamera al tag fissato (commit controllato), applica `patch/`, genera con meson il codice generato, controlla, installa in `prebuilt/`. Fasi ripetibili (`--fase`), `--stato`, `--help` |
| `modello.bp` | il file Soong (diventa `prebuilt/Android.bp`): `libcamera`, `libcamera-base`, `ipa_softisp`, `ipa_vimc`, `libcamera-cam` (`/vendor/bin/cam`), dati degli IPA, copia di libyaml |
| `controlla-android-bp.py` | controllo senza compilare: le liste di sorgenti di `modello.bp` coincidono con i bersagli di meson; ogni sorgente trova le sue intestazioni (preprocessore dell'host) |
| `config/libcamera_config.h` | il `config.h` di libcamera scritto per Android (valori di bionic, percorsi in `/vendor`) |
| `patch/0001-ipa-in-processo-senza-firma.patch` | modifica ai sorgenti del nucleo di libcamera (vedi sotto) |
| `patch/0002..0004` | HAL Android (`src/android`), binario 5-C: vedi `hal/fotocamera/LEGGIMI.md` |
| `patch/0007`..`patch/0010` | binario 5-C: flussi YUV/RGB mantenuti anche se il sensore e' sotto i 30 FPS; bufferCount predefinito nelle configurazioni della HAL; stride reale dei buffer NV12 dal gralloc (vedi `hal/fotocamera/LEGGIMI.md`) |
| `patch/0005`, `patch/0006` | binario 5-F: `CameraSensorHelper` (guadagno esponenziale, black level) e voci di `camera_sensor_properties` (pixel 1,12 um, ritardi) per gc5035 e gc8034, scritte nello stile upstream (candidate a libcamera; i messaggi sono bozze, il testo upstream lo scrive l'utente) |
| `libcamera-cam.rc` | cartella `/data/vendor/libcamera` e servizio di prova `chuwi-libcamera-scatto` (cam nel suo dominio SELinux) |
| `sepolicy/` | dominio `libcamera_cam`, tipi per i nodi media e per la cartella di lavoro, etichette |
| `frammento-prodotto.mk` | pacchetti: `libcamera libcamera-base ipa_softisp ipa_vimc` + dati; `libcamera-cam` solo userdebug/eng |
| `../../script/prove/prova-libcamera.sh` | la prova in QEMU, `LIBCAMERA: SI/NO` (con `script/prove/libcamera/controlla-fotogramma.py`) |

Fuori da questa cartella: `kernel/android.config` (+ `controlla-config.sh`): vimc come modulo; `hal/webcam/ueventd.rc`: due righe in piu'
(`/dev/media*` e `/dev/v4l-subdev*`, `0660 system camera`) perche' `/odm/etc/ueventd.rc` e' un file solo e le regole delle fotocamere
stanno li'; `versioni`; `device/pacchetti/elenco-approvato.txt`: solo commenti con la proposta.

## Scelta: Soong con codice pre-generato, non meson esterna come Mesa

Mesa si compila fuori da AOSP perche' i suoi driver si caricano come librerie standalone. libcamera invece ha una API C++ che il
binario 5-C (provider AIDL + HAL `src/android`) deve linkare, e vuole libc++ di sistema, libbinder_ndk, libcamera_metadata, libyuv,
libexif, gralloc: tutto roba che Soong da' gia' fatta. Una build meson esterna darebbe binari precompilati con libc++ statica per
ognuno e un'interfaccia fragile. Quindi Soong (`Android.bp`), come fa Raspberry Vanilla (`android_external_libcamera`, ninja-to-soong).
Il pezzo difficile di Soong sono i generatori (jinja, mojom, controlli): non si riscrivono, si fanno girare con meson "da host" una
volta (due secondi, e' solo configurazione + generazione, non compila C++) e il risultato va in `prebuilt/generato/`; Soong compila
solo C++ semplice con liste di file verificate da `controlla-android-bp.py`. Il libcamera di AOSP (`external/libcamera`, fork ChromeOS
senza softISP ne' IPU6) NON si usa: i nomi dei moduli sono diversi, nessun conflitto.

- Versione: v0.8.0 (2026-11-01), non 0.7.2 dell'analisi: e' l'ultima e quella su cui e' scritto il provider di Raspberry Vanilla che
  il 5-C riprendera'; `simple` conosce ancora `intel-ipu6` (verificato nei sorgenti).
- libyaml: la copia di AOSP ha visibilita' ristretta a `external/libcamera`: si ricompila qui da una copia degli stessi file.
- `meson` 1.12.1 (puro Python, git clone del tag) e i moduli Python di AOSP: niente pip, niente sudo, niente installazioni.
- GPU (EGL/GLES) nella softISP: spenta. La softISP gira su CPU (default `LIBCAMERA_SOFTISP_MODE=cpu`). Si riprende dopo, se serve
  (richiede EGL/GLES di Mesa/ANGLE nel processo, da provare).
- Patch 0001: senza una libreria di firma libcamera isola ogni IPA in un processo a parte (con `ipa_proxy` da installare e un secondo dominio
  SELinux). Come fa Raspberry Vanilla, i moduli IPA girano nel processo di chi li usa: stanno in `/vendor`, sola lettura, con dm-verity.
- Liste di sorgenti: se si cambia versione di libcamera (o le opzioni di meson in `prepara-libcamera.sh`), `controlla-android-bp.py` dice
  quali file mancano o sono in piu' in `modello.bp`.

## SELinux

Dominio proprio `libcamera_cam` (entrato da init con `init_daemon_domain`), nessun permissive, nessun "permetti tutto". Regole scritte dalla
lettura dei sorgenti (nodi V4L2/media, sysfs in lettura, dma_heap, memfd, cartella di lavoro): **non ancora provate**; la prova elenca i
rifiuti `avc: denied` di `libcamera_cam` e dei suoi tipi, si aggiungono una per una. `cam` lanciato a mano da `adb root` gira nel dominio `su`
(senza vincoli): per questo la prova lo lancia anche come servizio. I nodi `/dev/media*` e `/dev/v4l-subdev*` hanno etichetta
`libcamera_media_device`; `/dev/video*` ha gia' `video_device` da AOSP.

## Limiti e rischi (da sapere prima della prima compilazione)

- Mai compilato su AOSP: aspettarsi qualche giro di correzioni in `modello.bp` e `config/libcamera_config.h` (flag, librerie mancanti con
  `--no-undefined`, macro di bionic). La parte a basso rischio e' il resto: sorgenti, generati e include sono verificati dal controllo.
- In QEMU la softISP NON si esercita: vimc usa la sua pipeline, `simple` serve a un sensore Bayer vero (sul tablet: gate 5.2 sul Chuwi).
  Si verifica che `simple` e la softISP siano dentro `libcamera.so`, che il modulo `ipa_softisp` sia installato e che libcamera lo veda.
  (Idea non fatta: una patch di sola prova che aggiunge `vimc` all'elenco di `simple` farebbe passare i "Raw Capture" di vimc dalla softISP.)
- Trappola NV12 (analisi 0.6c punto 7): riguarda l'HAL Android (`src/android`) e quindi il 5-C, non questo binario.
- Sul tablet restano da fare: gli id ACPI dei sensori, helper e proprieta' libcamera per GC5035/GC8034 (qualita', non avvio), `camera_hal.yaml`.
- Licenze: libcamera LGPL-2.1+, `cam` GPL-2.0+, libyaml MIT; il modulo `license` e' in `modello.bp`.

## Per il binario 5-C (fatto, vedi `hal/fotocamera/LEGGIMI.md`)

`prepara-libcamera.sh` ora prepara anche la HAL Android: `meson -Dandroid=enabled` (con finti file .pc di libexif, libjpeg, libyuv e libui,
solo per la configurazione e per controllare gli elenchi di sorgenti), le patch `0002`-`0004` (HAL su Android 17, conversione RGB -> NV12,
`camera_hal.yaml` facoltativo), la copia di `src/android` in `prebuilt/src/android/` e del provider e dispositivo AIDL di Raspberry Vanilla
(copia nel progetto, `hal/fotocamera/terzi/raspberry-vanilla`, niente rete) in `prebuilt/src/android/hal/`. `prebuilt/Android.bp` e' `modello.bp` + `hal/fotocamera/modello-hal.bp`;
`controlla-android-bp.py` controlla anche il modulo `camera.libcamera` (bersaglio meson `libcamera-hal`).
