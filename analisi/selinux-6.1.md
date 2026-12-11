# Controllo statico delle regole SELinux nostre (fase 6.1, binario 6-A, passo 2)

Data: 2026-12-07. Solo lettura e analisi: nessuna `.te` è stata modificata (le correzioni le decide la sessione principale).
Perimetro: le 39 `.te` del progetto (576 righe in tutto), i loro `file_contexts` / `genfs_contexts` / `property_contexts`, i `.rc`
che usano `seclabel`, i `frammento-prodotto.mk` dei componenti con servizi di debug. Nessuna `.te` ha `permissive`,
`typeattribute`, `mlstrustedsubject`, `neverallow`, `allowxperm` o capability di amministratore.

Come si legge: ogni voce ha un codice (A1, B1, C1...), dove sta (`file:riga`), cosa permette e la proposta. "Giustificata" = la regola
resta, con il motivo già scritto nel commento (o da aggiungere). "Stringere" = esiste un modo per ridurla senza rompere la periferica.

## Riepilogo

| Categoria | Regole | Note |
|---|---|---|
| A. Allow su tipi generici (`sysfs`, `device`, `vendor_file`, `system_file`) | 9 | 5 su `sysfs` intero, di cui 1 con `relabelfrom`; 4 stringibili con etichette |
| B. Attributi larghi come soggetto (`appdomain`, ...) | 3 | tutte su proprietà/file di sola lettura senza dati riservati: giustificate |
| C. Capability | 2 | `sys_module` (dlkm_loader, provvisoria), `fowner` (chuwi_gpu_scelta, eliminabile) |
| D. `ioctl` senza `allowxperm` | 3 | tastiera, schermo/sensori/gpu su `gpu_device`, audio |
| E. `dontaudit` | 15 in 10 file | 3 che nascondono rifiuti potenzialmente veri (`kernel device:*`) |
| F. `permissive` | 0 nelle nostre `.te` | ma 5 definizioni di servizio girano in `su`, permissive in userdebug/eng (AOSP) |
| G. `mlstrustedsubject` / attributi di scappatoia | 0 | |
| H. Domini `su`/debug fuori da `userdebug_or_eng` | 1 problema | la diagnosi (2-C) entra anche nelle build `user` |

## A. Allow su tipi generici

**A1 — `chuwi_tastiera_scelta`: lettura di tutto `sysfs`** (`device/tastiera/sepolicy/chuwi_tastiera_scelta.te:10`, `r_dir_file(..., sysfs)`).
Permette di leggere ogni attributo di sysfs. Serve per `/sys/class/dmi/id/chassis_type` e per la i8042 (già etichettata `sysfs_chuwi_serio_i8042`,
riga 20). Proposta: **stringere**. Il solo accesso generico rimasto è DMI; si etichetta `genfscon sysfs /devices/virtual/dmi/id` con un tipo proprio
(`sysfs_chuwi_dmi`) e si toglie `sysfs` generico. Rischio basso, prova: scelta tastiera su tablet e in QEMU. L'ordine con A4 conviene deciderlo insieme,
perché anche i sensori leggono `/sys/class/dmi/id/modalias`: lo stesso tipo serve a entrambi.

**A2 — `chuwi_gpu_scelta`: lettura di tutto `sysfs` e `relabelfrom` su ogni file sysfs** (`grafica/sepolicy/chuwi_gpu_scelta.te:12,19`).
È la regola più larga del progetto: un servizio che parte una volta per avvio, con `relabelfrom` su qualunque file di sysfs (con `fowner` di B2) può
ri-etichettare file di sysfs a piacere. Il commento dice che è "l'unica regola larga su sysfs" e la motiva col non sapere in anticipo dove sia la scheda.
Proposta: **stringere eliminando la causa**. `device/sepolicy/file_contexts` usa già il metodo giusto per `discard_max_bytes` (espressione regolare su
`/sys/devices/.*` + `restorecon` in `init.chuwiandroid.rc`). Si fa lo stesso per `.../drm/card[0-9]+(/.*)?`, `.../boot_vga`, `.../class`, `.../vendor`,
`.../device` della scheda e si lascia a `init` il `restorecon_recursive /sys/class/drm /sys/devices/pci*`: il servizio non deve più rietichettare né
leggere `sysfs` generico, e spariscono A2 e B2. Rischio medio (l'etichettatura deve avvenire prima che il servizio legga; ordine in `init.rc`): prova
con la scheda vera (Intel, AMD) e QEMU. Se la sessione principale preferisce non toccarlo ora: giustificata, ma è la prima da riprendere.

**A3 — `chuwi_sospensione`: lettura di tutto `sysfs` + `lnk_file`** (`hal/sospensione/sepolicy/chuwi_sospensione.te:13,14`).
Legge `class/input/*/capabilities`, `class/bluetooth`, file cpuidle. Servizio one-shot a `boot_completed`. Proposta: **giustificata**; la
stringatura è possibile solo con un'etichetta per tutta la famiglia `input`/`bluetooth`, che AOSP non ha. Valutare dopo A1/A2 se un unico tipo
`sysfs_chuwi_letto` (lettura sola) etichettato da `file_contexts` basta a più servizi: oggi tre servizi nostri (A1, A3, A4) ripetono la stessa regola.

**A4 — `hal_sensors_default`: lettura di tutto `sysfs`** (`hal/sensori/sepolicy/hal_sensors_chuwi.te:5-7`, dir, file, lnk_file).
HAL sempre in esecuzione che può leggere ogni attributo di sysfs. Serve per `/sys/bus/iio/devices`, gli antenati dei dispositivi per il modalias,
`/sys/class/dmi/id/modalias`. È la regola larga più grave per esposizione (processo permanente, esposto a input dei sensori). Proposta: **stringere**:
`file_contexts` per `/sys/bus/iio/devices/...` (`iio:device*`) e per il DMI (insieme ad A1); gli antenati per il modalias si risolvono leggendo
l'`uevent`/`modalias` dei soli dispositivi IIO. Rischio medio (non è chiaro quanti antenati leggano): prova di raccolta rifiuti in permissive sul tablet.

**A5 — `hal_camera_libcamera` e `libcamera_cam`: lettura di tutto `sysfs`** (`hal/fotocamera/sepolicy/hal_camera_libcamera.te:44`,
`hal/libcamera/sepolicy/libcamera_cam.te:33`). libcamera percorre `/sys/class/media/devices`, `/sys/dev/char/<maj>:<min>/uevent` e il percorso del
firmware dei sensori. Proposta: **giustificata, con riserva**: l'enumerazione di libcamera attraversa collegamenti verso `/sys/devices/...` e ogni
etichetta andrebbe a coprire pezzi diversi per ogni piattaforma. Da riconsiderare solo dopo la prova della periferica: i rifiuti reali (script
`rifiuti-selinux.sh`) diranno quali tipi servono. Il dominio `libcamera_cam` (strumento `cam`) è per le prove: verificare che entri solo nelle build
non `user` (vedi H).

**A6 — `kernel`: lettura di `vendor_file` e `firmware_load`** (`device/sepolicy/kernel.te:6-8`). Il kernel carica i firmware da `/vendor/firmware`
senza ueventd. Le regole sono su tutto `vendor_file`. Proposta: **stringere se si può**: dare a `/vendor/firmware(/.*)?` un tipo proprio
(`chuwi_vendor_firmware_file`, `vendor_file_type`) con `file_contexts`, e permettere `kernel` solo su quello. AOSP non ha un tipo per `/vendor/firmware`
(verificato: nessuna riga nei `file_contexts` di `system/sepolicy`). Rischio basso, ma attenzione alla regola `firmware_load` (permesso `system`
su un file: va dato sul nuovo tipo).

**A7 — `dlkm_loader`: `module_load` su `system_file` e `vendor_file`** (`device/sepolicy-kernel-aosp/dlkm_loader.te:13,14`). Copiate da goldfish.
Proposta: **giustificata, provvisoria**: il file dice già "sparisce con la fase 1.3" (caricamento dei moduli per hardware trovato; il kernel nostro ha
3511 moduli non compressi e non passa da questo servizio). Da verificare che nell'immagine finale il servizio sia davvero tolto (vedi anche B1).

**A8 — `chuwi_audio_volumi`: lettura e `watch` della cartella `/dev`** (`hal/audio/sepolicy/chuwi_audio_volumi.te:13`, tipo `device`).
Permette di elencare `/dev` (già `domain device:dir search` per tutti) e di mettere un controllo inotify. Serve ad aspettare la comparsa di `/dev/snd`.
Proposta: **stringere eliminando la causa**: attendere `/dev/snd/controlC0` con `wait` in `chuwi-audio-volumi.rc` (init lo fa già senza regole del
servizio) invece che dal servizio. Rischio basso. Se non si vuole toccare il servizio: giustificata (la lettura di `/dev` non espone nulla di riservato).

**A9 — `chuwi_gpu_scelta`: `vendor_file:dir r_dir_perms`** (`grafica/sepolicy/chuwi_gpu_scelta.te:33`). Serve a caricare il driver Vulkan per la verifica.
Proposta: **giustificata** (sola lettura di cartelle; i file sono `same_process_hal_file`, specifici).

## B. Attributi larghi come soggetto (giustificate)

**B-1** `get_prop({ ... appdomain -isolated_app_all }, vendor_chuwi_gpu_prop)` (`grafica/sepolicy/hal_graphics.te:19`), **B-2** idem per
`vendor_chuwi_gfxdbg_prop` (riga 23), **B-3** `r_dir_file({ ... appdomain -isolated_app_all }, proc_i915_perf)` (riga 30). Tutte le app non isolate leggono due
proprietà e un file sysctl che non contengono dati dell'utente (nome del driver scelto, opzioni di debug di Mesa, un numero 0/1). Servono per far
caricare il driver Vulkan a ogni app. Proposta: **giustificata**; il commento dice già perché non si usa `gpu_sphal_domain` (isolati esclusi con `-isolated_app_all`).

Tipi AOSP letti da domini AOSP per cause nostre: `platform_app` legge `bluetooth_lea_prop` (`device/sepolicy-system-ext/private/platform_app.te:7`),
`storaged` legge `sysfs_devices_block` (`.../storaged.te:4`), `system_server` legge `sysfs_chuwi_hid_country` (`device/sepolicy/sysfs.te:15`). Sono
tre regole mirate, sola lettura, motivate: **giustificate**. La prima è un difetto di AOSP (SystemUI non può leggere la sua proprietà): da
annotare in `analisi/difetti-di-terzi.md` secondo la regola del piano 6-A.

## C. Capability

**C1 — `dlkm_loader` `sys_module`** (`dlkm_loader.te:9`). Necessaria per caricare i moduli. Giustificata e provvisoria (A7).

**C2 — `chuwi_gpu_scelta` `fowner`** (`chuwi_gpu_scelta.te:21`, dato dal `.rc` con `capabilities FOWNER`). Serve solo a rietichettare gli
attributi di sysfs (A2). Se A2 viene stretta con `file_contexts`, **la capability sparisce**.

Nessuna `sys_admin`, `dac_override`, `dac_read_search`, `sys_rawio`, `sys_ptrace`, `net_admin`, `setuid` nelle nostre `.te`.

## D. `ioctl` concesso come permesso semplice (senza `allowxperm`)

**D1** `chuwi_tastiera_scelta`: `input_device:chr_file { r_file_perms ioctl }` (`chuwi_tastiera_scelta.te:16`). **D2** `chuwi_schermo_scelta`, `chuwi_gpu_scelta`,
`hal_sensors_default`: `gpu_device:chr_file rw_file_perms` (che include `ioctl`) su `/dev/dri/*`. **D3** `chuwi_audio_volumi`: `audio_device:chr_file rw_file_perms`.
Il tipo è specifico, ma `ioctl` senza lista di comandi concede *tutti* gli ioctl del nodo. Proposta: **stringere** con `allowxperm` sulla lista di
comandi usata (EVIOCGKEYCODE_V2/EVIOCSKEYCODE_V2/EVIOCGBIT/EVIOCGSW per D1; DRM_IOCTL_MODE_GETRESOURCES/GETCONNECTOR/GETPROPERTY per D2; SNDRV_CTL_IOCTL_ELEM_*
per D3). Non urgente, miglioramento di profondità: la prima sul nodo che può scrivere la mappa dei tasti (D1) e su DRM (D2: un `DRM_IOCTL_MODE_*` di scrittura
da un servizio di scelta non serve). Rischio: un comando dimenticato rompe silenziosamente la periferica, quindi con prova dopo ognuna.

## E. `dontaudit` (15 regole in 10 file) e cosa nascondono

| # | Dove | Cosa nasconde | Giudizio / proposta |
|---|---|---|---|
| E1 | `app/browser/sepolicy/browser.te:8` | `isolated_app app_data_file:file setattr` | il processo isolato di Chromium prova a cambiare attributi a file passati aperti: nessun danno. **Giustificata** (non si apre il permesso per tutte le app isolate) |
| E2 | `browser.te:9` | `isolated_app content_capture_service find` | ricerca di servizio innocua. **Giustificata** (difetto minore di AOSP/Chromium) |
| E3 | `app/diagnostica/sepolicy/chuwi_rapporti.te:12` | `installd chuwi_rapporti_file:filesystem quotaget` | misura quote su FS non suo. **Giustificata** |
| E4 | `app/scatola-nera/sepolicy/chuwi_nera.te:11` | idem per `chuwi_nera_file` | **Giustificata** |
| E5 | `live/diagnosi/sepolicy/chuwi_diag.te:19` | idem per `chuwi_diag_file` | **Giustificata**; E3-E5 sono la stessa regola ripetuta 3 volte: un solo attributo sui tre tipi toglierebbe la ripetizione |
| E6 | `device/live/sepolicy/live.te:8` | `vold tmpfs:file getattr` | solo attributi dei file della live. **Giustificata** |
| E7 | `device/sepolicy/init.te:14` | `init debugfs_bootreceiver_tracing:dir { write add_name }` | init.rc prova a creare un file che il kernel non ha. **Giustificata** (come AOSP per altri tracefs) |
| E8 | `init.te:20` | `kernel device:dir { write add_name create }` | **NASCONDE POSSIBILI ROTTURE**: il kernel (devtmpfs) non può creare cartelle in `/dev`; i nodi li crea ueventd, "IPOTESI da verificare in enforcing" (commento). Proposta: **togliere il `dontaudit` e guardare i rifiuti veri** nella prova di 6.1; poi o si lascia (con la prova che nessun nodo manca) o si spegne `CONFIG_DEVTMPFS` (già annotato nel commento) |
| E9 | `init.te:21` | `kernel device:blk_file { create setattr }` | idem E8 |
| E10 | `init.te:22` | `kernel device:chr_file { create setattr }` | idem E8 |
| E11 | `device/sepolicy-kernel-aosp/dlkm_loader.te:20` | `dlkm_loader debugfs_bootreceiver_tracing:dir search` | provvisoria con dlkm_loader. **Giustificata** |
| E12 | `dlkm_loader.te:21` | `dlkm_loader debugfs_mm_events_tracing:dir search` | idem |
| E13 | `device/sepolicy/shell.te:5` | `shell adbd:tcp_socket { read write }` | la shell eredita il socket; come cuttlefish. **Giustificata** |
| E14 | `grafica/sepolicy/chuwi_gpu_scelta.te:42` | `chuwi_gpu_scelta default_prop:file read` | il driver Vulkan legge `ro.build.*` senza etichetta (default_prop) e fallisce senza conseguenze. **Giustificata**; si può stringere dando un'etichetta a `ro.build.*` letti, ma è un'etichetta globale |
| E15 | `hal/fotocamera/sepolicy/hal_camera_libcamera.te:51` | `hal_camera_libcamera default_prop:file read` | lettura di `ro.camera.req.fmq.size` ecc. Nei registri già raccolti ci sono 20 rifiuti di questo tipo (registri prima della regola): da verificare nella prossima raccolta che il rifiuto sia sparito. **Giustificata** (la proprietà vera va però etichettata `ro.camera.*` per non dipendere da `default_prop`, come fa cuttlefish) |

Le "regole `allow` che tacciono un rumore di AOSP" (non `dontaudit`, ma stesso effetto) sono **`vendor_modprobe self:key write`** (ripetuta in
`hal/bluetooth/.../chuwi_bluetooth.te:12` e `hal/wifi/.../chuwi_wifi.te:8`) e `kernel vendor_modprobe:key search` (`chuwi_wifi.te:9`), `dlkm_loader self:key
write` (A7). Concedono il portachiavi proprio del processo: innocuo. Proposta: **giustificata**, ma spostare la prima in un solo file (duplicata) e annotare il
difetto di AOSP (modprobe che prova a scrivere sul proprio keyring) in `difetti-di-terzi.md`.

## F. `permissive` e domini `su`

Nelle `.te` nostre: nessun `permissive`. Ma `su` **è permissive in userdebug/eng** (`system/sepolicy/private/su.te:34`, `permissive su;`, più
`mlstrustedsubject` e quasi tutto il resto delle autorizzazioni di debug). Cinque definizioni di servizio nostre scelgono `seclabel u:r:su:s0`:

| Servizio | Dove | Gating |
|---|---|---|
| `chuwi_nera` (scatola nera) | `app/scatola-nera/init.scatola-nera.rc:17` | `frammento-prodotto.mk`: solo `TARGET_BUILD_VARIANT != user` e `CHUWI_SCATOLA_NERA=1`; `.rc` entra solo allora. OK |
| `chuwi_diag_raccogli` e `chuwi_diag_chiavetta` (App Diagnostica) | `app/diagnostica/init.diagnostica.rc:21,28` | `frammento-prodotto.mk`: solo non `user` e `CHUWI_DIAGNOSTICA=1`. OK |
| `chuwi_diag` (diagnosi 2-C) | `live/diagnosi/init.diagnosi.rc:18` | **NO**: vedi H |

Conseguenza per il gate 6.1: finché l'immagine è `userdebug` e questi servizi sono accesi, **il registro conterrà rifiuti `permissive=1` di
dominio `su` e il "giro senza rifiuti" non vale per quei servizi** (non sono sottoposti a enforcing). Lo script `rifiuti-selinux.sh` li conta
separatamente (colonna `permissive`). Proposta: il gate si esegue (a) su una build con `CHUWI_SCATOLA_NERA=0 CHUWI_DIAGNOSTICA=0` e senza
`chuwi.diagnosi=1`, e (b) in ogni caso si elencano separatamente le righe `permissive=1`. Il caso della App Diagnostica in una build `user` (ora il
servizio non esiste, il commento di `frammento-prodotto.mk` dice "servirà un dominio proprio con permessi stretti, da fare con la 6.1"): **decisione da
prendere** (dominio proprio con `neverallow` da rispettare — la diagnosi 2-C ne violava 15 — oppure componente solo debuggable, dichiarato nei limiti noti).

Servizi `seclabel u:r:shell:s0` (dominio `shell`, non permissive): `chuwi_mostra_tocchi` (`hal/schermo/chuwi-schermo-scelta.rc:36`, parte solo con `ro.debuggable=1`),
`chuwi_bt_spegni`/`chuwi_bt_accendi` (`hal/sospensione/chuwi-sospensione.rc:23,30`, **anche in build `user`**: eseguono `cmd bluetooth_manager`
come la shell, innescati da `vendor.chuwi.sospensione.bt`, proprietà scrivibile solo da `chuwi_sospensione`) e `chuwi_prova_video` (`app/vlc/...`, solo debuggable).
Proposta: **giustificate**; per i servizi che restano in `user` (`chuwi_bt_*`) annotare nel commento che il dominio `shell` è il minimo che parla col framework, e che la
catena è: dominio `chuwi_sospensione` → proprietà `vendor_chuwi_sospensione_prop` → `vendor_init` → servizio `shell`.

## G. `mlstrustedsubject`, `typeattribute`, tipi con attributi di scappatoia

Nessuna occorrenza nelle nostre `.te`. I tipi dichiarati usano solo `file_type`, `dev_type`, `fs_type`, `sysfs_type`, `proc_type`, `data_file_type`,
`exec_type`, `vendor_file_type`, `domain`: sono dichiarazioni, non concessioni. (L'`mlstrustedsubject` di `su` è di AOSP, solo userdebug.)

## H. Diagnosi e scatola nera: esistono solo nelle build debuggable?

- **Scatola nera**: sì. `app/scatola-nera/frammento-prodotto.mk` mette tutto dentro `ifneq ($(TARGET_BUILD_VARIANT),user)` e `ifeq ($(CHUWI_SCATOLA_NERA),1)`;
  le regole su `su` stanno dentro `userdebug_or_eng(`...`)` (`chuwi_nera.te:15-17`). Resta nella policy anche in `user` solo il tipo `chuwi_nera_file`
  e `allow init chuwi_nera_file:filesystem unmount`: tipi senza consumatori, innocui.
- **App Diagnostica**: sì, stessa struttura (`ifneq user` + `CHUWI_DIAGNOSTICA`; `userdebug_or_eng` per le regole `su`). Restano il tipo
  `chuwi_rapporti_file`, le regole di `init` e le proprietà `chuwi_diagnostica_prop` (lette da `vendor_init`, scrivibili dall'app `platform_app_all`): le proprietà sono
  nella policy anche in `user`, senza nessuno che le ascolti.
- **Diagnosi 2-C: NO.** `live/diagnosi/frammento-prodotto.mk` copia `chuwi-diagnosi.sh` e `init.diagnosi.rc` in `/vendor` **senza nessuna condizione** sulla variante.
  Il commento del `.rc` dice che in `user` "il servizio non parte e va bene così" (init non può passare al dominio `su`), ma lo script (raccoglie kmsg e logcat e li invia a un server in rete, con `chuwi.diagnosi=1` sulla riga di comando) e la regola `start chuwi_diag` stanno comunque
  nell'immagine `user`. Non è sfruttabile oggi (dominio senza transizione), però è un
  componente di debug presente in una build di produzione e contraddice il commento del `.rc` e la regola del piano. **Correzione evidente e banale
  (non applicata, come da istruzioni): avvolgere il blocco `PRODUCT_COPY_FILES` di `live/diagnosi/frammento-prodotto.mk` in `ifneq ($(TARGET_BUILD_VARIANT),user)`**,
  come negli altri due componenti. Va fatta prima della build di gate; la sessione principale decide.

## Ordine di intervento proposto

1. **H** (diagnosi nelle build `user`): 3 righe, nessun rischio.
2. **E8-E10** (`dontaudit kernel device:*`): togliere il `dontaudit` e guardare nella prossima prova in enforcing se compaiono rifiuti veri; è l'unica regola che nasconde un possibile guasto.
3. **A2 + C2** (`chuwi_gpu_scelta`: `sysfs:file relabelfrom` + `fowner`): è la più larga; con `file_contexts` + `restorecon` si toglie insieme alla capability.
4. **A4** (HAL sensori su tutto `sysfs`): processo permanente, regola larga; etichette IIO/DMI (condivise con A1).
5. **D1** (`ioctl` sulla tastiera) e **D2** (`gpu_device` rw), poi A6, A8 e il resto.

## Rifiuti nei registri già esistenti (fonte: `script/prove/rifiuti-selinux.sh`)

Eseguita sui registri più recenti sul server (scatola nera di tablet-22/23/24, avvii QEMU e registri di prova del 2026-12-06): 25 rifiuti distinti, 3 nostri.
I registri di tablet-25..31 non sono sul server (solo `scatola-nera-tablet21..24`): per le ultime prove sul tablet vero serve rileggere la scatola nera
con `script/leggi-scatola-nera.sh` o raccogliere con `--adb`. Esito completo nel rapporto della sessione e in `log/rifiuti-selinux-2026-12-07-073806.{log,tsv}`
(sul server).

## Correzioni applicate (passo 3, 2026-12-07, ramo binario-6-A) — NON ancora compilate né provate

Nessuna build, VM o prova su tablet è stata eseguita: la policy va compilata e le periferiche provate (vedi "Controllo" sotto).

| Voce | Cosa è cambiato | File |
|---|---|---|
| H | La diagnosi 2-C entra solo nelle build non `user` (`ifneq ($(TARGET_BUILD_VARIANT),user)` attorno a `PRODUCT_COPY_FILES`) | `live/diagnosi/frammento-prodotto.mk` |
| E8-E10 | Tolti i tre `dontaudit kernel device:{dir,blk_file,chr_file}`; resta un commento col motivo. Da verificare in enforcing: se compaiono rifiuti veri o solo rumore | `device/sepolicy/init.te` |
| (nuova, rivista) | Prima versione: `r_dir_file(system_suspend, sysfs_batteryinfo)`; **ritirata**, perche' viola un neverallow di AOSP (`private/domain.te:1638`: la piattaforma non legge `sysfs_batteryinfo`, solo l'HAL di salute). Causa vera: i 162 rifiuti dei registri di tablet-22 (sessione delle 07:06 del 6 dicembre) vengono da prima della voce `sysfs_wakeup` di `hal/sospensione` (commit babb614, 07:43). Quella voce (`/sys/devices/.*/[^/]+/wakeup[0-9]+(/.*)?`, 40 caratteri) batte gia' `/sys/devices/.*/power_supply(/.*)?` (34) a parita' di prefisso. Aggiunta comunque, esplicita, `/sys/devices/.*/power_supply/[^/]+/wakeup[0-9]+(/.*)?` → `sysfs_wakeup` (52 caratteri), cosi' la precedenza non dipende dal componente sospensione | `hal/alimentazione/sepolicy/file_contexts` |
| A4 | HAL sensori: tolta la lettura di tutto `sysfs`. Nuovi tipi `sysfs_chuwi_iio` (`/sys/bus/iio/devices` con genfscon e `iio:deviceN` con tutto ciò che contengono, con file_contexts), `sysfs_chuwi_dmi` (`/sys/devices/virtual/dmi/id`, genfscon), `sysfs_chuwi_modalias` (`/sys/devices/.*/modalias`, file_contexts). Le cartelle intermedie e i collegamenti restano coperti da `domain sysfs:dir search` e `sysfs:lnk_file {getattr read}` di AOSP. Letture verificate in `hal/sensori/src/logica/Sensori.cpp` (elenco IIO, `name`, `label`, `in_*_raw/_scale/_offset`, `*mount_matrix`, `modalias` dell'antenato usb/i2c/platform, `dmi/id/modalias`) | `device/sepolicy/{sysfs.te,file_contexts,genfs_contexts}` (nuovo `genfs_contexts`), `hal/sensori/sepolicy/hal_sensors_chuwi.te` |
| D | `allowxperm` dove la lista è corta e nota dal codice: sensori su `gpu_device` (0x64a0, 0x64a7, 0x64aa, 0x64b9: GETRESOURCES, GETCONNECTOR, GETPROPERTY, OBJ_GETPROPERTIES), `chuwi_schermo_scelta` su `gpu_device` (0x64a0, 0x64a7, 0x64aa), `chuwi_audio_volumi` su `audio_device` (ELEM_LIST/INFO/READ/WRITE, 0x5510-0x5513), `chuwi_tastiera_scelta` su `input_device` (0x4504 get/set keycode V2, 0x451b EVIOCGSW, 0x4520 e 0x4525 EVIOCGBIT) | `hal/sensori/.../hal_sensors_chuwi.te`, `hal/schermo/.../chuwi_schermo_scelta.te`, `hal/audio/.../chuwi_audio_volumi.te`, `device/tastiera/.../chuwi_tastiera_scelta.te` |
| E (allow di rumore AOSP) | `vendor_modprobe self:key write` (era in `chuwi_wifi.te` e in `chuwi_bluetooth.te`) e `kernel vendor_modprobe:key search` (era in `chuwi_wifi.te`) ora una volta sola in `device/sepolicy/modprobe.te` (non in uno dei due componenti: un componente escluso con `CHUWI_COMPONENTI_ESCLUSI` farebbe mancare la regola all'altro) | `device/sepolicy/modprobe.te` (nuovo), `hal/wifi/...`, `hal/bluetooth/...` |
| Difetti di terzi | Annotati `bluetooth_lea_prop` / `bluetooth_finder_prop` (platform_app) e il keyring di `vendor_modprobe` (voci 10 e 11) | `analisi/difetti-di-terzi.md` |

Come dedurre i numeri `allowxperm`: `allowxperm` confronta solo i 16 bit bassi del comando (tipo<<8 | numero), quindi non distingue il verso: `EVIOCGKEYCODE_V2` ed `EVIOCSKEYCODE_V2` hanno lo stesso valore 0x4504. I DRM sono `DRM_IOCTL_BASE` 'd' = 0x64 con numeri 0xA0, 0xA7, 0xAA, 0xB9 (`external/libdrm/include/drm/drm.h`); ALSA 'U' = 0x55 con 0x10-0x13.

## Non applicate, con il motivo (da decidere)

- **A2 + C2 (`chuwi_gpu_scelta`)**: ora FATTA (vedi sezione "Passo 3, parte 2" qui sotto, approvata dall'utente il 2026-12-07).
- **A5 (HAL fotocamera e `libcamera_cam`).** I sorgenti di libcamera non sono sul server (c'è solo la cartella `build`), e nei registri non ci sono rifiuti su sysfs (la lettura di tutto `sysfs` li nasconde): quello che leggono davvero non si può verificare nel codice. Procedura proposta: build di prova senza le due righe `r_dir_file(..., sysfs)`, QEMU/tablet con SELinux permissive, `rifiuti-selinux.sh --adb ...` elenca esattamente cosa serve, poi un tipo per ognuno (probabili: `/sys/class/media`, `uevent` dei nodi in `/sys/dev/char`, percorso del firmware dei sensori). Per ora: giustificate, come in A5.
- **A1 (tastiera) e A3 (sospensione).** Non richieste in questo giro. Per la tastiera `tastiera_scelta.c` legge `description` di tutte le porte serio (`/sys/bus/serio/devices`), anche non i8042: etichettare solo la i8042 romperebbe i PC con altre porte; per ora giustificata.
- **C2 `fowner`** e gli `ioctl` rimasti senza `allowxperm`: `chuwi_gpu_scelta` (carica il driver Vulkan nel proprio processo per la verifica: tutti gli ioctl DRM del driver; resta aperto), `gpu_device` per i driver, `hal_graphics_composer`/app (AOSP). `fowner` serve finché `chuwi_gpu_scelta` etichetta da sé (vedi A2).

## Metodo per il gate (deciso)

Giro completo di prove su un'immagine con `CHUWI_SCATOLA_NERA=0 CHUWI_DIAGNOSTICA=0` (nessun servizio nostro in dominio `su`) e senza `chuwi.diagnosi=1` sulla riga di comando. I registri (kmsg e logcat del giro, via `--adb` o `--file`) passano per `script/prove/rifiuti-selinux.sh`; l'esito vale se `RIFIUTI SELINUX` conta zero rifiuti *nostri* e se i rifiuti AOSP restanti sono annotati (voci di `analisi/difetti-di-terzi.md` o regole nostre motivate). L'elenco delle righe `permissive=1` si legge a parte nel TSV (colonna `permissive`, `awk -F'\t' '$7=="1"'`): in questa configurazione ci si aspetta nessuna; se ce ne sono, vengono da un dominio permissive e vanno spiegate. La questione "App Diagnostica in una build `user`" non è toccata: la decide l'utente.

## Controllo che la policy compili (comando proposto, NON lanciato)

Dalla sessione principale, dopo `script/sincronizza.sh` (porta il worktree in `aosp/vendor/chuwiandroid/`), con la stessa forma di `lavoro/1-F/build-sepolicy.sh` e la coda di build:

`script/coda-build.sh policy-6.1 -- bash -c 'cd /media/CHUWI-ANDROID/aosp && source build/envsetup.sh && lunch chuwiandroid_x86_64-aosp_current-userdebug && m -j8 selinux_policy'`

Compila la policy con i controlli `neverallow` e `neverallowxperm` (sono quelli che fanno fallire un `allowxperm` sbagliato, un tipo senza attributi o una regola su un tipo privato). Una seconda passata con `CHUWI_COMPONENTI_ESCLUSI=sensori` (e una con `schermo`, `audio`) controlla che l'esclusione di un componente non lasci riferimenti a tipi mancanti: i tipi nuovi stanno in `device/sepolicy/sysfs.te` apposta. Poi prove di periferica dopo la build integrata: `hal/sensori/prova-sensori.sh`, `hal/schermo/prova-schermo.sh`, `hal/audio/prova-audio.sh`, scelta tastiera, `script/prove/cicli-sospensione.sh` (statistiche dei risvegli, `dumpsys suspend_control_internal`), e `rifiuti-selinux.sh` sui registri del giro.

## Passo 3, parte 2: `chuwi_gpu_scelta` senza relabel e senza `fowner` (2026-12-07)

Approvata dall'utente, con l'accettazione esplicita che i domini grafici (`gpu_sphal_domain`: app non isolate, SurfaceFlinger,
bootanim, gralloc, composer, system_server...) leggano `uevent`, `vendor`, `device`, `class`, `boot_vga`, `subsystem_vendor`,
`subsystem_device` e `revision` di **tutti** i dispositivi PCI, non solo della scheda grafica: sono id di produttore e di
dispositivo, nessun dato dell'utente, ma e' un allargamento di lettura in cambio di togliere una scrittura larga.

| Cosa | Dove |
|---|---|
| Etichette con espressioni regolari in `file_contexts`, applicate da ueventd (restorecon di `/sys` al coldboot e a ogni add/bind/change, `system/core/init/devices.cpp`): attributi PCI (anche dietro VMD) e `virtio[0-9]+/uevent` → `sysfs_gpu`; `uevent` dei dispositivi di piattaforma simple-framebuffer, simpledrm, efi-framebuffer, vkms → `sysfs_gpu`; `status`, `modes`, `enabled` dei connettori → `sysfs_gpu`; file della retroilluminazione → `sysfs_backlight` | `grafica/sepolicy/file_contexts` |
| `/sys/class/drm` (cartella e collegamenti) → `sysfs_gpu` per prefisso, applicato dal kernel | `grafica/sepolicy/genfs_contexts` |
| Tolti `relabelfrom` (su `sysfs` e su `sysfs_gpu`/`sysfs_backlight`), `relabelto`, `fowner`, `r_dir_file(..., sysfs)` e `r_dir_file(..., sysfs_backlight)`; resta `r_dir_file(chuwi_gpu_scelta, sysfs_gpu)` | `grafica/sepolicy/chuwi_gpu_scelta.te` |
| Tolta `capabilities FOWNER` dai due servizi | `grafica/scelta/chuwi-gpu-scelta.rc` |
| Tolta l'etichettatura dal servizio (`etichetta_sysfs` e funzioni collegate, `lsetxattr`, proprieta' `vendor.chuwi.gpu.etichette`) | `grafica/scelta/gpu_scelta.c`, `grafica/prove/prova-scheda-vera.sh` |
| Prova: la sezione 8 non esegue piu' il servizio per le etichette ma controlla le espressioni su finte cartelle sysfs (`grafica/prove/etichette-prova.py` simula la risoluzione di libselinux: prefisso letterale piu' lungo, poi stringa piu' lunga, poi ultima); aggiunti VMD, vkms e "il servizio non etichetta piu' nulla" | `grafica/prove/prova-scelta.sh` |

Esito della prova senza VM: `grafica/prove/prova-scelta.sh` → `PROVA SCELTA: SI`, 65 casi, 0 falliti (prima 63; due casi in piu'). La prova ha trovato e fatto correggere due errori delle espressioni (connettori sotto `drm/cardN/`; dispositivi PCI annidati in un dominio VMD).

Rischi da controllare sul dispositivo (non provabili senza VM o tablet):
1. **Ordine**: il servizio legge `/sys/class/drm`, `vendor`, `class`, `boot_vga` e `status` dei connettori prima o subito dopo che ueventd li ha etichettati. I dispositivi PCI sono etichettati al coldboot (init aspetta la fine del coldboot prima di `on init`); i connettori e la scheda DRM compaiono quando il driver si carica (fino a 20 s sul Chuwi) e ueventd li etichetta nello stesso gestore che poi crea i nodi `/dev/dri/*`, che il servizio gia' aspetta. Se una lettura avviene prima, fallisce con un rifiuto e il servizio vede un connettore non collegato: sintomo da cercare nei registri (`avc: denied ... sysfs`, `chuwi_gpu_scelta`). Rimedio, se serve: breve attesa o `restorecon` esplicito da init prima di `exec_start`.
2. **Verifica del driver nel servizio**: il driver Vulkan caricato dal servizio legge sysfs come nei processi grafici; da AOSP quelli hanno solo `sysfs_gpu` (`gpu_sphal_domain`), quindi il servizio ora ha lo stesso accesso delle app. Un attributo letto da Mesa fuori da quelli etichettati dara' un rifiuto (e basta, il driver prosegue).
3. L'espressione sui dispositivi di piattaforma e' un elenco di nomi (simple-framebuffer, simpledrm, efi-framebuffer, vkms): schede di piattaforma di altro nome non sono coperte (non c'e' un caso x86 noto).

## Giro 6.1 del 2026-12-10/11 (binario A10-selinux, ramo `binario-A10-selinux`)

Base: `main` b42ff88 (contiene gia' tutte le correzioni della 6-A elencate sopra, che prima di questo giro non erano mai state compilate in un'immagine intera).
Immagine: build di sviluppo normale (`userdebug`, `CHUWI_CONSEGNA=false`), scatola nera e Diagnostica accese: i servizi in dominio `su` (permissive) ci sono e i loro rifiuti si
leggono nella colonna `permissive` (nessuna riga `permissive=1` e' rimasta nel giro finale tranne quelle spiegate sotto).

### 1. Controllo statico delle `.te` (49 file)

Rifatto con `grep` su tutto il progetto (permissive, `typeattribute`, `mlstrustedsubject`, `dac_override`, `sys_admin`, `dontaudit`, `sysfs` generico, `relabel`, `fowner`, `neverallow`).
Nessun dominio permissive, nessun `mlstrustedsubject`, nessuna capability da amministratore, nessun `relabelfrom` su `sysfs` (chuwi_gpu_scelta: fatto nella 6-A, provato ora in QEMU).

| Regola | Stato dopo il giro |
|---|---|
| `chuwi_gpu_scelta`: `relabelfrom` su tutto `sysfs`, `fowner` | **stretta** (6-A): etichette `sysfs_gpu` da `file_contexts`/`genfs_contexts`; `prova-scelta.sh` 65/65; ora anche in QEMU (live, grafica std/simpledrm/nessuna) senza rifiuti nostri |
| HAL sensori: lettura di tutto `sysfs` | **stretta** (6-A): `sysfs_chuwi_iio`, `sysfs_chuwi_dmi`, `sysfs_chuwi_modalias`; `prova-sensori.sh` SI |
| `allowxperm` su tastiera, schermo, sensori, audio | **strette** (6-A); `prova-schermo`, `prova-sensori`, `prova-audio`, `prova-tastiera-schermo` SI |
| `dontaudit kernel device:*` | **tolti** (6-A); restano visibili: vedi sotto (kdevtmpfs, SEL-41) |
| `vendor_modprobe self:key`, `kernel vendor_modprobe:key` | unificate in `device/sepolicy/modprobe.te` (6-A) |
| `r_dir_file(..., sysfs)` di `chuwi_tastiera_scelta`, `chuwi_sospensione`, `chuwi_camere_funzioni`, `init_dev_config`, `hal_camera_default` (webcam), `hal_camera_libcamera`, `libcamera_cam` | **giustificate con un commento** (7 file, questo giro): sola lettura, servizi one-shot o dominio solo per prove, e per tastiera/camere un tipo specifico romperebbe i PC con porte/sensori diversi; `libcamera_cam` e' gia' solo nelle build non `user` |
| `dlkm_loader`: `sys_module`, `module_load` | giustificate e provvisorie (A7/C1), invariate |
| `get_prop({... appdomain ...})` della grafica, `platform_app`, `storaged`, `system_server`: regole mirate di sola lettura | giustificate, invariate |
| `dontaudit` rimasti (browser, `installd` su tre tipi nostri, `vold tmpfs`, `init debugfs_bootreceiver`, `dlkm_loader`, `shell adbd`, `chuwi_gpu_scelta`/`hal_camera_libcamera default_prop`) | giustificati (E1-E7, E11-E15 sopra): tutti su un tipo/permesso preciso, nessuno su un dominio intero |
| Diagnosi 2-C solo nelle build debuggable | confermato (H sopra, `frammento-prodotto.mk` con `ifneq user`); anche scatola nera e Diagnostica; nessuna build `user` provata in questo giro |
| `su` (permissive in userdebug): servizi `chuwi_nera`, `chuwi_diag*`, Diagnostica | solo non-`user`, regole in `userdebug_or_eng` |

### 2. Il giro completo

Job unico sotto `coda-build.sh` (`script/coda-build.sh A10-selinux-N`), `PROGETTO` = il worktree, `sincronizza.sh` e `applica-patch.sh` prima della build, registri in `log/A10-selinux-job*.log`:

1. build di sviluppo; 2. `prepara-tablet.sh prova-A10-selinux*` (live, live-schermo, softdep, bluetooth, diagnostica: **tutte SI**, tre volte); 3. `collaudo.sh` su `aosp/out/target/product/chuwiandroid_x86_64` (42 prove, 4 h 07 min); 4. `rifiuti-selinux.sh` sui soli registri nati durante il giro.

I registri dei tablet in `lavoro/rapporti-amici/` (Hi10 Max, scatola nera del 2026-12-07/08, con immagini precedenti alle correzioni della 6-A): **7 rifiuti distinti, 0 nostri** (`system_app` -> HAL e servizi: SEL-40; `netd` su `sysfs` `mtu`: SEL-39, corretto nella 6-A; `kdevtmpfs`; nessun altro).

Esiti del collaudo del secondo giro (log `log/collaudo-2026-12-11-060055.log`): **36 prove SI e 6 NO**; i NO non hanno rifiuti SELinux dietro (cause in STR-61): `check-capitolo-1` (da un worktree "copie in uso" confronta con `main`; `1.3` rifiuta `init.moduli.rc` di AVV-17), `cicli-sospensione` (mixer diverso dopo la sospensione), `prova-primo-avvio`, `prova-finestre`; `prova-menu` e `prova-schermo` erano NO per la cartella di lavoro e sono SI dopo la correzione (job 4: `MENU: SI`, `SCHERMO: SI`, `SENSORI: SI`, `USB: SI`, `BROWSER: SI`, `TASTIERA SCHERMO: SI`, `PROVA DIAGNOSTICA: SI`, `LIVE: SI`, `PROVA SCATOLA NERA: SI`, `MICROFONO BROWSER: SI`; `DIAGNOSI: SI` con `--ricomponi`).

### 3. Rifiuti trovati e come sono stati trattati

Conteggi in occorrenze (righe distinte per evento), da `rifiuti-selinux.sh`: primo giro `RIFIUTI SELINUX: 33`; secondo giro (collaudo intero) `29`; verifica finale delle correzioni (job 4) `16`.

| Rifiuto | Giro | Nostro? | Esito |
|---|---|---|---|
| `untrusted_app` (Firefox) -> `sysfs_chuwi_dmi` `search` / DMI, `cgroup`, `proc_version`, netlink bind | 136 / 145 / 67 | AOSP/terzi (Firefox) | **annotato** (SEL-42, difetti di terzi n.12); la classificazione dello script lo conta "nostro" solo per il nome del tipo DMI |
| `shell` -> `qemu_sf_lcd_density_prop` (`uiautomator`) | 1576 | nostro (la densita' la imposta la nostra scelta schermo) | **corretto** (SEL-43), 0 nel giro 2 |
| `shell` -> `vendor_chuwi_hwc_prop` (`getprop`) | 8 | nostro | **corretto** (SEL-43; la proprieta' passa a `vendor_public_prop`) |
| `su` -> `chuwi_diag_file` `mount/relabelfrom/relabelto` (permissive) | 3x3 | nostro | **corretto** (SEL-44), provato con `prova-diagnosi --ricomponi` |
| `ueventd` -> `unlabeled:dir search` sulla radice di `metadata` (`loop0`/`sda4`/`nvme0n1p4`) | 17 / 4 | nostro (immagine) | **corretto** (SEL-45): 0 nelle prove live del giro 2 e 4; restano nelle immagini che `check-capitolo-1.sh` crea con gli script di `main` |
| `system_server` -> `sysfs` `pages_*` (KSM) | ~100 | nostro (`CONFIG_KSM=y`) | **corretto** (SEL-46), 0 dopo la correzione |
| `kernel` (`kdevtmpfs`) -> `device` `dir write`, `blk_file`/`chr_file setattr` | 550 / 628 / 358 | nostro (`CONFIG_DEVTMPFS=y`, serve alla fase zero della live) | **dontaudit stretto** (decisione del 2026-12-11, `init.te`: `kernel device:dir write`, `blk_file setattr`, `chr_file setattr`, come AOSP per `dm_user_device`, `kernel.te:193-194`); nessun nodo manca (li crea `ueventd`); SEL-17, SEL-41. Nei registri compaiono `audit: rate limit exceeded` e `audit_log_lost: N callbacks suppressed`: i conteggi sono per difetto |
| `system_server` -> `sysfs` `country` (`InputReader`) | 107 / 105 / 2 | AOSP (gara con `ueventd`) | **annotato** (SEL-47, difetti di terzi n.13) |
| `mediaprovider_app` -> `shell_data_file` `/data/local/tmp` | 40 | AOSP: MediaProvider scansiona la cartella dove le prove mettono i file | annotato qui, nessuna regola; non compare nel giro 4 |
| `platform_app` -> `bluetooth_lea_prop` (6) / `bluetooth_finder_prop` (1) | 6+1 | AOSP (SystemUI); la lea e' gia' corretta in `platform_app.te` | i 6 vengono dalla policy composta dai prodotti di prova della diagnosi (copia del 3 dicembre); finder: difetti di terzi n.10 |
| `storaged` -> `sysfs` `stat` | 3 | AOSP/gara (la `stat` e' etichettata da `ueventd` dopo il primo giro di `storaged` a 3,6 s) | annotato |
| `kernel` -> `su:key search` (`kworker`) | 2-4 | test (moduli caricati da `adb root`) | annotato |
| `vendor_modprobe` -> `capability sys_admin` | 1 | AOSP/kmod (senza GPU) | annotato, difetti di terzi n.15 |
| `shell` -> `*_exec getattr` (`ls /system/bin/...`) | 10 | test (`prova-live` fa `ls` dalla shell) | annotato |

### 4. Cosa manca per spuntare il gate

1. **`kdevtmpfs`**: risolto con un `dontaudit` stretto (decisione del 2026-12-11), vedi sopra e SEL-41; resta la regola "niente `dontaudit` largo".
2. **Firefox**: se il revisore non accetta "rifiuto di app di terzi" come non dovuto a noi, l'unica via e' togliere il tipo `sysfs_chuwi_dmi` dalla cartella (i file DMI tornano `sysfs` generico, comunque rifiutati alle app) e dare all'HAL sensori solo il file `modalias`.
3. **Riverifica dopo l'unione in `main`**: `check-capitolo-1.sh` (usa gli script di `main`), `prova-primo-avvio`, `prova-finestre`, `cicli-sospensione` (NO per cause non SELinux, STR-61), e una build `user` (mai provata: le regole `su` sono dentro `userdebug_or_eng`).
4. Verifica sui tablet: nessun rifiuto nuovo atteso, ma i registri dei tablet sono precedenti alle correzioni; con la prossima immagine vanno letti con `rifiuti-selinux.sh --adb`.
