# grafica/ - binario 1-F (fase 1.5)

Grafica accelerata generica. La cartella viene copiata sul server in
`aosp/vendor/chuwiandroid/grafica/`; il device principale raccoglie da solo i due frammenti
`.mk` e le regole in `sepolicy/`.

## Catena

kernel DRM (i915/xe, amdgpu, nouveau, virtio-gpu, simpledrm/bochs) -> driver Vulkan
`vulkan.intel` (ANV) | `vulkan.radeon` (RADV) | `vulkan.nouveau` (NVK) | `vulkan.pastel`
(SwiftShader, ripiego) -> loader Vulkan (`ro.hardware.vulkan`) -> ANGLE (OpenGL ES) -> HWUI e
RenderEngine su `skiagl` -> minigbm (gralloc AIDL + mapper stable-c) -> drm_hwcomposer (HWC3) -> KMS.

## Contenuto

| Percorso | Che cosa |
|---|---|
| `compila-mesa.sh` | compila ANV/RADV/NVK fuori da AOSP (meson, clang e rustc di AOSP, sysroot assemblato da `out/soong`); scrive i prodotti in `prebuilt/` (non in git) |
| `prebuilt/` | generata dallo script: `x86_64/vulkan.<nome>.so`, `Android.bp`, `pacchetti.mk` |
| `scelta/` | servizio `chuwi-gpu-scelta` (C), suo `.rc` e `Android.bp` |
| `sepolicy/` | regole SELinux del servizio, proprieta', etichette sysfs della grafica, gralloc e hwc (vedi sotto: enforcing) |
| `frammento-prodotto.mk`, `frammento-board.mk` | pacchetti e proprieta' (PRODUCT_*), valore Soong di minigbm (board) |
| (fuori da questa cartella: `patch-aosp/grafica/`, `patch-aosp/applica-patch.sh`) | quattro patch (tre a `external/minigbm`, una a `external/drm_hwcomposer`), idempotenti (`--stato`, `--verifica`, `--elenco`, `--togli`); la 0004 sceglie il nodo DRM di minigbm da `vendor.chuwi.gpu.card`, la 0002 comprende l'allocazione in memoria di sistema in cache dei buffer amdgpu letti dalla CPU |
| `prove/prova-scelta.sh`, `prove/driver-finto.c` | prova del servizio con finte cartelle sysfs e con un driver Vulkan finto (65 casi, comprese le espressioni delle etichette sysfs e `senza_drm`) |
| `prove/prova-grafica-qemu.sh` | prova d'avvio in QEMU (casi virtio, std, forza, nessuna): driver scelto, launcher, stabilita', crash/ANR, schermata non nera, avc |

## Scelta della scheda (regola documentata)

`chuwi-gpu-scelta` gira in `on init` (dopo il coldboot di `/dev`), aspetta che le schede DRM
compaiano e restino invariate per 1 s (al massimo 10 s), poi sceglie **la scheda dello schermo**:

1. quella con almeno un connettore collegato;
2. fra queste, quella con un produttore che ha un driver Vulkan nostro (Intel 0x8086, AMD 0x1002,
   Nvidia 0x10de; classe PCI display);
3. quella con `boot_vga` = 1 (lo schermo acceso dal firmware);
4. il numero `cardN` piu' basso.

Il driver Vulkan e' quello del produttore della scheda scelta; se non ha un driver nostro
(virtio-gpu, schermo di base senza PCI come simpledrm, produttore sconosciuto) o non c'e'
nessuna scheda: `pastel`. drm_hwcomposer riceve sempre la scheda scelta
(`vendor.hwc.drm.device`), anche in ripiego. Il resto della grafica non dipende dalla scheda.

**Verifica del driver.** Scelto il driver di un produttore, un processo figlio del servizio lo
carica come HAL (`/vendor/lib64/hw/vulkan.<nome>.so`, simbolo `HMI`, `open("vk0")`), crea
un'istanza Vulkan 1.0 ed enumera i dispositivi fisici: deve trovarne uno con il produttore atteso
(Intel 0x8086, AMD 0x1002, Nvidia 0x10de). Altrimenti (libreria non caricabile, istanza non
creata, nessun dispositivo, dispositivo di un altro produttore, crash del driver, nessuna risposta
entro 8 s: il figlio viene ucciso) il ripiego e' `pastel` e il motivo e' in
`vendor.chuwi.gpu.motivo` (es. `vulkan.intel.so: nessun dispositivo trovato, ripiego software`).
Vale anche per il driver forzato. Cosi' una scheda di un produttore noto ma troppo vecchia per
Mesa ricade sul software senza elenchi di modelli. Non si verifica `pastel`.

**Nodi di `/dev/dri` e riprove (terza sessione sul Chuwi, 2026-12-03).** La scheda compare in sysfs
prima che ueventd (che carica i moduli per modalias e puo' lavorare per decine di secondi) abbia creato
i suoi nodi: senza `renderD128` ANV non vede nessun dispositivo ("nessun dispositivo fisico") e la
verifica ricadeva sul software. Ora, scelta la scheda, il servizio aspetta (al massimo `--attesa-nodi-ms`,
10 s) che esistano il suo `cardN` e, se deve verificare un driver di produttore, i suoi `renderD*` (i nomi
li dice sysfs: `/sys/class/drm/cardN/device/drm/`). Se la verifica fallisce in modo che puo' essere
transitorio (nessun dispositivo, istanza non creata, apertura fallita, dispositivo di un altro produttore)
la ripete, fino a 3 volte (`--tentativi`) con 0,7 s di pausa (`--riprova-ms`), sempre dentro la stessa
scadenza dei nodi; crash, blocco, libreria assente non si ripetono. Nel registro (`logcat`, tag
`chuwi-gpu`): `nodi DRM della cardN presenti: ... (dopo N ms)` oppure, se mancano, un avviso e le righe
`diagnosi:` (per ogni voce di `/dev/dri` modo, proprietario e, per i render, l'esito di `open()` col
dominio e l'utente del servizio; quel che dichiara sysfs), `verifica: tentativo i/n fallito (...)`, e,
se dopo l'attesa i nodi mancano ancora, il motivo diventa `vulkan.intel.so: nodi DRM assenti (renderD128),
ripiego software`. Il massimo che init resta fermo (guasti compresi): schede 10 s + nodi 10 s + una
verifica (8 s) o i tentativi rapidi dentro la scadenza dei nodi; all'avvio normale circa 1,2 s.
Nuove proprieta': `vendor.chuwi.gpu.nodi` (`ok` o `mancano <nodi>`, stato finale), `vendor.chuwi.gpu.tentativi`
(quante verifiche eseguite, 0 se non c'e' stata verifica), `vendor.chuwi.gpu.degradata`.

**Software su una scheda vera, ben visibile.** Se la scheda scelta e' di un produttore con driver nostro
(Intel, AMD, Nvidia) ma si finisce sul software (verifica fallita), `vendor.chuwi.gpu.degradata=1` e due righe
`ATTENZIONE: GRAFICA SOFTWARE su una scheda ...` a livello ERROR nel registro (finiscono anche in `logcat.log`
della diagnosi), con il motivo. Non vale se il software e' stato chiesto (`androidboot.hardware.vulkan=pastel`) ne'
per virtio-gpu, schermi di base e produttori senza driver nostro: li' il software e' la regola.

Proprieta' scritte dal servizio: `vendor.chuwi.gpu.{vulkan,card,motivo,cpuvulkan,
fence_inaffidabile,sfocatura,nodi,tentativi,degradata,pronto}` (`card`, `nodi` e `tentativi` solo se c'e' una scheda). Init le copia, una volta sola, in
`ro.hardware.vulkan`, `ro.cpuvulkan.version` (4206592 = Vulkan 1.3 solo per `pastel`, 0 con una
scheda), `ro.vendor.hwc.drm.present_fence_not_reliable` e `debug.sf.vsync_reactor_ignore_present_fences`
(true solo per `pastel`), `ro.surface_flinger.supports_background_blur` (0 per `pastel`, 1 con una
scheda: da verificare in 2.4) e `vendor.hwc.drm.device` (impostata in `on init` subito dopo la scelta della scheda, perche' il compositore la legge una volta sola alla partenza; la regola `on property:vendor.chuwi.gpu.card=*` resta per il secondo passaggio con vkms, non scatta senza scheda. Una regola sola `on property:` arrivava dopo la partenza del compositore, che senza la proprieta' usa `/dev/dri/card%` e si ferma al primo numero mancante: sul Chuwi card0 e' la scheda firmware, sparita, e i915 e' card1 -> compositore senza schermo; binario 2-J).
Il frammento di prodotto dichiara Vulkan livello 1 / versione 1.3 / compute 0 (minimo comune dei
quattro driver), `PRODUCT_REQUIRES_INSECURE_EXECMEM_FOR_SWIFTSHADER`, `service.sf.prime_shader_cache=0`,
`ro.surface_flinger.{has_HDR_display,has_wide_color_display,use_color_management,protected_contents}=false`
(per ogni scheda: configurazione piu' semplice).

## Schermi di base (virtio-gpu, bochs, simpledrm)

SurfaceFlinger compone in RGBA_8888 (DRM ABGR8888) e Skia/ANGLE non importano altri formati
(provato: con BGRA_8888 RenderEngine aborta). Il piano primario di questi schermi ha solo XRGB8888
(le schede vere hanno ABGR8888): ADDFB2 falliva e lo schermo restava nero. La patch 0003 a
drm_hwcomposer, solo se il piano primario non ha ne' ABGR8888 ne' XBGR8888 ma ha XRGB8888, copia
dal HWC il client target (R e B riordinati) in un buffer dumb XRGB8888 prima della scansione: una
copia dello schermo per fotogramma, solo nel ripiego software su schermo di base.

Uscita di sicurezza: `androidboot.hardware.vulkan=<intel|radeon|nouveau|pastel>` sulla riga di
comando del kernel (come goldfish/Cuttlefish) forza il driver; la scheda resta quella scelta.

Limite noto: si riconosce il produttore, non il modello; il modello lo giudica la verifica del
driver. Un driver che parte, trova il dispositivo ma poi si rompe in uso non e' coperto.

## Proprieta' di ANGLE: `debug.angle.feature_overrides_disabled=supportsSwapchainMaintenance1`

Impostata da `scelta/chuwi-gpu-scelta.rc` (in `on init`), per ogni driver. **Causa**: il caricatore
Vulkan di Android (`libvulkan`) annuncia VK_EXT_swapchain_maintenance1 a ogni driver che importa
fence sync-fd, e ANGLE, vedendola, crea le swapchain con allocazione differita della memoria.
`libvulkan` allora lega il buffer di gralloc alla prima `vkAcquireNextImage` con
`vkBindImageMemory2` senza memoria e con `VkNativeBufferANDROID` in `pNext`: lo sa fare solo ANV
(`resolve_anb_image`); RADV dereferenzia la memoria nulla e ogni processo con interfaccia grafica
cade (SIGSEGV a 0x60) sulla RX 6800. **Si toglie quando** il driver Mesa sa fare quel bind
(controllare `radv_BindImageMemory2` e `vk_android.c` a ogni aggiornamento di Mesa, e NVK prima di
fidarsene) oppure con una nostra patch a RADV che ricalcola il layout dal buffer di gralloc come
ANV: allora si cancella la riga dal `.rc` e si ripete `prove/prova-scheda-vera.sh` con la scheda
(nessun crash `0x60`). Costo della proprieta': ANGLE non ammortizza l'allocazione della swapchain e
non ricicla i semafori di presentazione (trascurabile alla misura: p99 6,4 ms contro 16,7).

## Retroilluminazione e schermo fermo (terza sessione sul Chuwi, 2026-12-03)

Sintomo: l'immagine si fermava dopo pochi secondi (tocco e tastiera sembravano morti, ma l'input c'era);
SurfaceFlinger scriveva `presentOrValidate failed for display 0: BAD_PARAMETER (4)` decine di volte. **Non era**
SwiftShader ne' il pannello ruotato. Nei registri (`log/tablet/sessione-3-chiavetta/20261203-183006-8513a7f2/logcat.log`)
ogni `presentOrValidate failed` segue di pochi millisecondi un `drmhwc: Failed to set brightness to N at
/sys/class/backlight/intel_backlight/brightness (13)` (EACCES): 35 su 35. Catena: i file `brightness` e `bl_power` della
retroilluminazione sono di root con modo 0644; drm_hwcomposer (utente `system`) non li puo' scrivere; ogni cambio di
luminosita' (l'attenuazione dello schermo prima dello spegnimento ne fa decine di fila) torna come errore del gruppo di
comandi che contiene anche `presentOrValidate`; SurfaceFlinger scarta il fotogramma e ripete. Nessun rifiuto SELinux (le
scritture sono permesse da `hal_graphics.te`, e `etichette sysfs 29/29`). Nella seconda sessione la stessa scrittura
falliva una volta, lo stesso errore una volta, e passava inosservata. Le prove in QEMU non lo vedevano perche' una VM non ha
una retroilluminazione (`HasBacklight()` falso, SurfaceFlinger non manda mai la luminosita').
Correzioni: (1) `device/moduli/ueventd.rc`: regole sysfs per `/sys/class/backlight/*` (`brightness`, `bl_power` 0664
system system), valide per qualunque retroilluminazione; (2) `patch-aosp/grafica/0005`: un errore di scrittura della
retroilluminazione resta nel registro ma non diventa piu' un errore del comando, quindi non puo' fermare lo schermo
nemmeno per un altro motivo. Prova in QEMU con una retroilluminazione finta (modulo `kernel/prova/backlight-finto/`):
`prove/prova-retroilluminazione.sh`.

## Nessun dispositivo DRM (vkms)

Se non c'e' nessun nodo DRM (nessun driver di scheda caricato, nessun framebuffer di base), il
servizio imposta `vendor.chuwi.gpu.senza_drm=1` e una regola del `.rc` carica il modulo `vkms`
(schermo virtuale, `CONFIG_DRM_VKMS=m` in `kernel/android.config` sezione 18, `blocklist vkms.ko`
per il caricamento automatico) e rilancia il servizio con `--ripasso`, che trova la scheda e imposta
`vendor.chuwi.gpu.card`. Provato (kernel con vkms, QEMU senza scheda video: `prova-grafica-qemu.sh nessuna`): vkms caricato
da init, `card0` e' vkms, `vendor.chuwi.gpu.senza_drm=1`, motivo "card0 schermo di base: nessun driver Vulkan, ripiego
software", driver pastel, avvio completo. La prova richiede tutto questo (motivo "schermo di base", `senza_drm=1`,
modulo `vkms` in `/proc/modules`, `card0` in `/sys/class/drm`) e da NO se vkms non si carica.

## SELinux: etichette precise invece di regole larghe (verso enforcing)

I domini grafici (app non isolate, SurfaceFlinger, bootanim, system_server, gralloc, composer)
ricevono da AOSP, come gruppo `gpu_sphal_domain`, l'accesso ai nodi DRM (`gpu_device`) e agli
attributi sysfs di tipo `sysfs_gpu`. Gli attributi veri della scheda (`uevent`, `vendor`, `device`,
... del dispositivo PCI, che libdrm legge per ogni scheda) nel kernel nascono `sysfs` generico, che le
app non possono leggere (neverallow di AOSP). Dalla 6.1 li etichetta ueventd (restorecon di `/sys` al coldboot e a ogni
add/bind/change di dispositivo) con le espressioni di `sepolicy/file_contexts`, e `/sys/class/drm` e' `sysfs_gpu` da
`sepolicy/genfs_contexts`; la retroilluminazione e' `sysfs_backlight`. Prima lo faceva il servizio con `lsetxattr`
(relabelfrom su tutto sysfs, capacita' FOWNER, proprieta' `vendor.chuwi.gpu.etichette`): tolto. Conseguenza accettata
dall'utente (2026-12-07): un'espressione regolare non distingue la scheda grafica dagli altri dispositivi PCI, quindi
`uevent`, `vendor`, `device`, `class`, `boot_vga`, `subsystem_*` e `revision` di OGNI dispositivo PCI sono leggibili dai
domini grafici (id di produttore e dispositivo, nessun dato dell'utente). Il servizio non ha piu' nessuna regola su `sysfs`
generico: legge solo `sysfs_gpu`. `prove/prova-scelta.sh` controlla le espressioni con `prove/etichette-prova.py`.
`vendor.chuwi.gpu.*` e' `vendor_public_prop` (la shell di
adb la legge nelle build debuggable); le righe `denied ... vendor_default_prop` sono il mappaggio
delle aree delle proprieta' fatto da ogni processo e non hanno proprieta' vere dietro: nessuna regola.

## Come si rifa tutto sul server

    ./compila-mesa.sh            # tutte le fasi, in background; --stato per seguirlo
    ../patch-aosp/applica-patch.sh --componente grafica   # patch a external/minigbm e drm_hwcomposer (una volta)
    prove/prova-scelta.sh        # prova del servizio, senza Android

Le patch vanno applicate solo subito prima di una compilazione che le usa e tolte subito dopo
(`patch-aosp/applica-patch.sh --componente grafica --togli`): nell'albero condiviso non devono restare. Gli `Android.bp` di
`scelta/` e `prebuilt/` restano nell'albero e devono sempre essere analizzabili.

poi copiare la cartella (compresa `prebuilt/`, esclusa dalla sincronizzazione `--delete`) in
`aosp/vendor/chuwiandroid/grafica/`.

## Prova con una scheda vera (passthrough in QEMU)

1. `sudo bash script/prove/scheda-vera-prepara.sh <BDF> --utente <utente>` (unica parte da root; lega
   tutte le funzioni a vfio-pci, accesso a /dev/vfio, limite memlock; `--prova` e `--stato` senza
   root; `--ripristina` a fine prova). Riaprire poi la sessione ssh (limite memlock).
2. `script/prove/scheda-vera-avvia.sh <BDF> [--connettore HDMI-A-1] [--modo 1920x1080@60]`: costruisce
   un'immagine UEFI di prova con `video=<connettore>:<modo>e` (uscita forzata senza monitor: amdgpu crea
   un sink finto; evitare i connettori DisplayPort, il kernel senza EDID preferisce 640x480) e avvia
   QEMU con le funzioni in vfio-pci e senza scheda emulata.
3. `grafica/prove/prova-scheda-vera.sh [--atteso radeon]`: driver scelto, DRM, renderer, crash,
   schermata, misura dei fotogrammi (stessa misura con `--atteso pastel` dopo un avvio con `--vulkan pastel`).

## Verso enforcing: come si prova

Dal 2026-11-29 `androidboot.selinux=enforcing` e' il predefinito (`device/cmdline.txt` e
`device/moduli/cmdline.txt`). Per avviare in permissive (diagnosi) senza toccare le immagini:
`scheda-vera-avvia.sh <BDF> --selinux permissive` (immagine UEFI di prova, scheda vera), oppure
`QEMU_SELINUX=permissive prova-grafica-qemu.sh <caso>` / `avvio-qemu.sh` (avvio diretto).
Android legge il primo `androidboot.selinux`: il banco sostituisce quello dei prodotti, non lo
aggiunge. `prova-scheda-vera.sh` stampa la modalita' (`getenforce`)
e le voci `BLOCCA` di `avc-dettaglio.txt` (rifiuti con `permissive=0`, da
`prove/avc-unici.py`); un rifiuto "BLOCCA" su tipi della grafica e' un problema. Controllo diretto
delle etichette: `ls -Z /sys/class/drm/card0/device/uevent` (deve essere `sysfs_gpu`).
Regole del resto (non grafica) in `device/sepolicy/`.

## Prove in sospeso (VM libera)

- **Risveglio dopo S3 su virtio, schermo spento senza sospensione (gate 1.1, sospetto (a))**:
  ipotesi dalla lettura del codice, tutte da provare. `HwcDisplay::SetPowerMode(kOn)` esce subito
  se `IsActive()` (stato in memoria di drm_hwcomposer), e `CommitFrame` toglie il `power_mode`
  quando lo stato in memoria dice che e' gia' uguale: se il kernel disattiva la CRTC mentre
  l'HWC la crede attiva (sospensione senza passare dallo spegnimento dello schermo: virtio-gpu
  fa `drm_mode_config_helper_suspend/resume`, `virtgpu_freeze/restore`) i fotogrammi falliscono con
  "Composite failed" e lo schermo non e' piu' attivo; oppure il vblank della CRTC non riparte
  dopo il resume e il ritmo di SurfaceFlinger si ferma. La patch 0003 non tiene stato fra un
  fotogramma e l'altro (swizzle senza cache fra spegnimento e accensione): non sembra c'entrare.
  Prova A (senza sospensione): con adb root `echo chuwi > /sys/power/wake_lock`, `svc power stayon
  false`, `input keyevent KEYCODE_SLEEP`, poi `KEYCODE_WAKEUP`; dopo ciascun passo `dumpsys power`,
  `dumpsys SurfaceFlinger | grep -i "power mode"`, `cat /sys/kernel/debug/dri/0/state` (CRTC
  `active` e framebuffer del piano), `logcat -b all | grep -iE "Failed to set display|Composite
  failed|hwc"` e una schermata. Se il launcher non risponde a schermo spento qui, il difetto e'
  nel percorso dello spegnimento (HWC/SurfaceFlinger), non nella sospensione.
  Prova B (con sospensione): rilasciare il wake lock, sospendere (`echo mem > /sys/power/state` con
  adb root, oppure KEYCODE_SLEEP con `QEMU_SVEGLIO=0`), `system_wakeup` dal monitor di QEMU, ripetere
  gli stessi controlli e confrontare `state` prima e dopo; `dmesg | grep -iE "virtio|drm|PM:"`.
- **vmwgfx**: `prova-grafica-qemu.sh vmware` (QEMU `-vga vmware`, driver `vmwgfx` modulo del kernel).
  Atteso: vulkan pastel, `minigbm` sul backend "dumb-generic" (patch 0002), launcher stabile e
  schermo non nero; finora il sistema ciclava. Un solo avvio, si registra l'esito.
- **Sfondo nero del caso (c)** (una prova con `forza`, Intel forzata senza scheda Intel): un solo
  avvio con `prova-grafica-qemu.sh forza`, poi `dumpsys window | grep -i wallpaper`, i layer di
  `dumpsys SurfaceFlinger` (c'e' il layer dello sfondo? ha buffer?) e la schermata; si registra
  se lo sfondo e' nero anche senza forzare (`std`) per distinguere lo scenario dal caso.
- **Nessun DRM** (`vkms`): vedi la sezione "Nessun dispositivo DRM"; serve la ricompilazione del
  kernel con `CONFIG_DRM_VKMS=m` e una VM con `QEMU_VGA=none`.

## Lettura dei buffer dalla CPU su amdgpu (parte della patch 0002)

I buffer "dumb" di amdgpu (backend lineare della patch 0002) il kernel li mette nella VRAM (mappata dalla
CPU in write-combining) o in GTT con USWC: scriverli e' veloce, **leggerli dalla CPU e' lentissimo**
(accessi non in cache attraverso il PCIe; in una VM con la scheda in passthrough, qualche MB/s). Lo ha
mostrato lo specchio con scrcpy sulla RX 6800: 1 fotogramma al secondo, `media.swcodec` al 100% di un core
con `ConvertRGBToPlanarYUV` (conversione RGBA -> YUV di Codec2) al 99% in `simpleperf`. La patch 0002 (parte aggiunta, gia' 0005 prima della fusione) fa
come il backend nativo di minigbm (`amdgpu.c`): i buffer con `BO_USE_SW_READ_OFTEN` e senza
`BO_USE_SCANOUT` si creano con `DRM_AMDGPU_GEM_CREATE` in GTT cacheable (senza USWC); scanout e buffer non
letti dalla CPU restano dumb, la composizione non cambia. Risultato misurato: da 0,2 a 55 fotogrammi
codificati al secondo a 1280x720, 53 fps anche a 1920x1080; `screencap` 0,45 s. `prova-codec.sh` controlla
la soglia (`--fps-min`, predefinita 30). Stesso schema per altri backend lineari (nouveau, ...): se un
giorno servono con una scheda dedicata vale lo stesso difetto.

## Codec multimediali (device, non grafica)

Senza `/vendor/etc/media_codecs.xml` il `MediaCodecList` resta quasi vuoto anche con i codec software
Codec2 dell'APEX `media.swcodec` (`Did not find media_codecs.xml in search path`, "XML parser no
good": solo l'AAC "inproc"), quindi niente codificatore H.264 per screenrecord, scrcpy e browser.
`device/media_codecs.xml` (copiato da `device/chuwiandroid_x86_64.mk`) rimette il file; la
descrizione dei codec e' gia' nell'APEX. Prova ripetibile: `script/prove/prova-codec.sh` (elenco con
avc e opus, e un MP4 H.264 da `screenrecord`), chiamata anche da `prova-scheda-vera.sh` e
`prova-grafica-qemu.sh`.

## Esito in enforcing (2026-11-29) e passaggio del predefinito

Provato con `androidboot.selinux=enforcing` (solo dal banco): RX 6800 con radeon e con `--vulkan pastel`,
virtio-gpu, schermo `std` (bochs), driver forzato (`forza`), schermo di base simpledrm (UEFI con ramfb),
`moduli-automatici.sh`: tutti passano, senza regole larghe. Restano nel registro, e vanno lasciati, solo
rifiuti che non sono permessi mancanti: il mappaggio delle aree delle proprieta' che ogni processo fa
all'avvio (`mediaswcodec`/`system_server` su `vendor_default_prop`, `platform_app` su `bluetooth_lea_prop`,
la shell di adb su `vendor_chuwi_hwc_prop`): identici su AOSP, il processo prosegue senza quelle proprieta'.
Decisione dell'utente del 2026-11-29: `com.android.se` (SecureElement) resta nell'immagine, quindi il suo rifiuto
fa parte del rumore noto: `secure_element` (thread `HeapTaskDaemon`) non puo' creare la cartella `oat_primary`
della cache di compilazione ART in `system_data_file` (`add_name`, `create` su `dir`); l'app parte e funziona
senza quella cache, e non si scrive nessuna regola (ne' larga ne' stretta).
Per leggere file di /vendor (moduli, mappe dei tasti) la shell di adb in enforcing non basta (neverallow di
AOSP): le prove usano `adb root`.

Il predefinito e' enforcing (applicato in `device/cmdline.txt` e `device/moduli/cmdline.txt`). Per avviare in
permissive (diagnosi): `scheda-vera-avvia.sh ... --selinux permissive`, `QEMU_SELINUX=permissive` con `avvio-qemu.sh`,
`prova-grafica-qemu.sh`, `moduli-automatici.sh`; con `avvio/immagine-da-prodotti.sh --cmdline
androidboot.selinux=permissive` per una chiavetta; da dispositivo acceso (build debuggable): `adb root` e
`setenforce 0`. Android legge il PRIMO `androidboot.selinux`: l'override dei parametri `androidboot.*` sostituisce
quello del file, non lo aggiunge.

## Tasto Esc come "indietro" (device/tastiera)

`device/tastiera` genera da AOSP `Generic.kcm` e `Virtual.kcm` con la sola riga `key ESCAPE { base: fallback
BACK }` e li installa in /vendor/usr/keychars (che il sistema cerca prima di /system). Da sole non bastano: in
Android 17 un Esc non gestito arriva a `InputManagerService.dispatchUnhandledKey`, che chiama prima
`KeyGestureController.interceptUnhandledShortcuts`; per Esc senza modificatori quella esegue "chiudi i dialoghi
di sistema" e consuma l'evento, quindi il ripiego della mappa non viene mai consultato. Serve la patch
`patch-aosp/tastiera/0001-frameworks-esc-indietro.patch` (frameworks/base, approvata dall'utente il 2026-11-29: Esc
non gestito smette di chiudere i dialoghi qui e passa alla mappa, che lo trasforma in BACK; BACK chiude comunque
pannelli e dialoghi). Si applica con `patch-aosp/applica-patch.sh` (come le patch di grafica; `--componente tastiera`
per le sole sue, `--verifica`, `--togli`). Un Esc che l'app gestisce da se' non diventa BACK. Scartata: mappare il
tasto Esc su BACK in un layout (`Generic.kl`), perche' le app non riceverebbero piu' ESCAPE.
`script/prove/prova-esc.sh` verifica le mappe, Esc = indietro, Alt+Esc = HOME, Esc consumato dall'app e Esc che
chiude pannello delle notifiche e dialoghi di sistema.

## Diagnosi: schermo spento, S3, vmware, sfondo nero

- Schermo spento senza sospensione (virtio, `script/prove/diagnosi-schermo-spento.sh A`): SurfaceFlinger va
  `powerMode=Off` e poi `On`, schermata normale, il launcher non viene terminato e risponde al tocco in 0,02 s:
  nessun difetto nel percorso di spegnimento (HWC/SurfaceFlinger).
- S3 vera su virtio-gpu (`... B`): Android al risveglio e' a posto (stesso system_server e launcher, schermata
  giusta), ma il kernel segnala di continuo `virtio_gpu ... *ERROR* response 0x1203 (command 0x103/0x104/0x105)`:
  RESOURCE_ID non valido per SET_SCANOUT, FLUSH e TRANSFER. `virtgpu_freeze` azzera il dispositivo (`virtio_reset_device`)
  e `virtgpu_restore` ricrea gli oggetti solo se `hibernated` (ibernazione), non per S3: i buffer sono spariti sul
  lato QEMU e lo schermo della VM resta fermo. Il difetto e' del driver virtio-gpu del kernel (non di HWC ne' della
  patch 0003) e vale per le sole VM; correzione possibile: trattare anche S3 come ibernazione in `virtgpu_freeze`.
- vmware (`-vga vmware`, vmwgfx): `vendor.graphics.allocator` esce con stato 1 a ogni avvio
  (`cros_gralloc_driver::get_instance()` nullo: nessun driver minigbm creato su vmwgfx nemmeno col ripiego
  "dumb-generic"); il sistema non arriva alla home. Causa non trovata (adb resta offline senza system_server).
- Sfondo nero del caso `forza`: non riprodotto, lo sfondo predefinito c'e'.
