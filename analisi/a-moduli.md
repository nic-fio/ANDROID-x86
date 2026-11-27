# Analisi 0.6a - Caricamento automatico dei moduli del kernel (27 nov 2026)

Abbreviazioni: SC = https://android.googlesource.com/platform/system/core/+/android17-release/ (ramo `android17-release`, esiste ed e' leggibile). "V" = verificato leggendo la fonte; "D" = dedotto.

## Domanda
Come far restare moduli i driver non vitali e farli caricare da soli in base all'hardware trovato (modalias, come udev/kmod), in un'immagine AOSP con kernel mainline nostro, non GKI, senza elenchi fissi per modello?

## Risposta breve
Si': ueventd di AOSP ha ancora il caricamento per modalias (`modalias_handling enabled` in un `ueventd.rc`), anche in Android 17. Funziona in coldboot (ueventd riscrive "add" in /sys) e in hotplug, usa `modules.alias`/`modules.dep`/`modules.softdep` prodotti da depmod. Limite grosso: cerca SOLO in `/odm/lib/modules` e `/vendor/lib/modules`. Quindi tutti i moduli "automatici" vanno nella partizione vendor; i moduli vitali (disco, filesystem) restano built-in o nel ramdisk di first-stage con lista fissa `modules.load`.

## Verdetto proposto
**Si fa cosi':**
1. Kernel: `=y` per tutto cio' che serve a montare le partizioni e avviare init (NVMe/AHCI/USB storage, filesystem, dm-verity se usato, console). Tutto il resto `=m`. Niente compressione dei moduli (`CONFIG_MODULE_COMPRESS` spento), niente firma obbligatoria.
2. Moduli non vitali in `BOARD_VENDOR_KERNEL_MODULES` (cartella di .ko precompilati, `wildcard` ok perche' il kernel e' compilato prima di make) -> finiscono in `/vendor/lib/modules` con l'output di depmod (`modules.dep`, `.softdep`, `.alias`). Non usare system_dlkm.
3. File `ueventd.rc` nostro installato in `/vendor/etc/ueventd.rc` con `modalias_handling enabled` (il ueventd.rc di sistema lo importa gia').
4. Firmware: `linux-firmware` in `/vendor/firmware` (copiato con `PRODUCT_COPY_FILES` o `prebuilt_firmware` con `soc_specific: true`), non compresso; in piu' `firmware_class.path=/vendor/firmware` sulla riga di comando del kernel, cosi' il kernel carica diretto senza passare da ueventd.
5. Moduli non legati a un dispositivo (filesystem, netfilter, crypto) NON si caricano da soli: Android spegne l'autoload del kernel (`kernel.modprobe` vuoto). O built-in, o elencati in `modules.load`.
Se la prova su QEMU/tablet mostra che l'ordine o i tempi sono sbagliati: **ripiego su** `modules.load` completo generato dal build (tutto il vendor caricato in first-stage/early-init), con blocklist per i moduli dannosi; costa tempo e RAM ma e' deterministico.

## Dettagli con fonti

### 1. Come Android carica i moduli oggi
- First-stage init: `LoadKernelModules` in SC init/first_stage_init.cpp (V). Apre `/lib/modules` (ramdisk), se esiste la cartella `uname -r` usa solo quella; altrimenti cerca cartelle che iniziano con major.minor del kernel (es. "7.3"), le ordina e usa la prima che carica almeno un modulo; poi ripiega su `/lib/modules`. Legge `modules.load` (o `.recovery`/`.charger` per la modalita', con ripiego su `modules.load`). Se fallisce: "Failed to load kernel modules" (FATAL o console). Caricamento parallelo con `androidboot.load_modules_parallel` = true/performance/conservative nel bootconfig (V).
- libmodprobe: SC libmodprobe/module_config.cpp legge in ogni cartella base `modules.alias`, `modules.dep`, `modules.softdep`, il file load, `modules.options`, `modules.blocklist` (V). Legge anche opzioni `modulo.parametro=valore` dalla riga di comando kernel (V). Usa `finit_module`; NON gestisce moduli compressi (.zst/.xz/.gz non compaiono in libmodprobe/utils.cpp) (V). Converte `-` in `_` nei nomi (V, SC libmodprobe/utils.cpp).
- `LoadWithAliases` (SC libmodprobe/libmodprobe.cpp, V): confronta la stringa con ogni alias via `fnmatch`, carica prima le dipendenze (modules.dep), poi pre-softdep, modulo, post-softdep; in modo "strict" logga errore se non carica nulla.
- Documentazione ufficiale: partizioni e variabili in https://source.android.com/docs/core/architecture/kernel/kernel-module-support (V): `BOARD_VENDOR_RAMDISK_KERNEL_MODULES`, `BOARD_VENDOR_RAMDISK_KERNEL_MODULES_LOAD`, `BOARD_VENDOR_KERNEL_MODULES`, `BOARD_RECOVERY_KERNEL_MODULES(_LOAD)`; https://source.android.com/docs/core/architecture/partitions/vendor-odm-dlkm-partition (V): `BOARD_USES_VENDOR_DLKMIMAGE`, `BOARD_VENDOR_KERNEL_MODULES_LOAD`, `/vendor/lib/modules` e' un symlink a `/vendor_dlkm/lib/modules`, "mai usare /vendor_dlkm/lib/modules" nel codice; https://source.android.com/docs/core/architecture/partitions/gki-partitions (V): system_dlkm, `BOARD_SYSTEM_KERNEL_MODULES`, symlink `/system/lib/modules`.
- Il vecchio `modprobe -a` in init.rc descritto in https://source.android.com/docs/core/architecture/kernel/loadable-kernel-modules non e' piu' nel init.rc di sistema (SC rootdir/init.rc non ha righe modprobe/insmod) (V).

### 2. Caricamento su richiesta (modalias) - esiste ancora
- Parser: SC init/ueventd_parser.cpp registra `modalias_handling` con valori `enabled`/`disabled`; in SC init/ueventd_parser.h il default e' `enable_modalias_handling = false` (V). Il commit "ueventd: require opt-in for modalias handling" (gitlab.e.foundation/e/os/android_system_core, commit 457e28f1, pagina non leggibile per errore 429; titolo visto solo nei risultati di ricerca) lo ha reso opt-in (D sul contenuto).
- Nel README (SC init/README.ueventd.md) la voce NON e' documentata (V): si conosce solo da codice. Esempio d'uso in AOSP: https://android.googlesource.com/device/linaro/dragonboard/+/refs/heads/android11-dev/ueventd.common.rc contiene la riga `modalias_handling enabled` (V); anche device/ti/beagle-x15 (V solo da ricerca).
- Dove cerca: SC init/ueventd.cpp costruisce `ModaliasHandler({"/odm/lib/modules", "/vendor/lib/modules"})` (V). Non guarda `/lib/modules` (ramdisk) ne' `/system/lib/modules` (system_dlkm). Ordine dei gestori: Modalias, poi DeviceHandler, poi FirmwareHandler (V).
- Come: il `MODALIAS=` dell'uevent e' letto in SC init/uevent_listener.cpp (V); `ModaliasHandler::HandleUevent` (SC init/modalias_handler.cpp) chiama `LoadWithAliases(modalias, strict=true)` (V). In Android 17 c'e' anche `EnqueueUevent` con grafo delle dipendenze (SC libmodprobe/module_dependency_graph.cpp) e thread pool, usato dal coldboot a thread pool: flag di rilascio `enable_threadpool_coldboot` (SC init/ueventd.aconfig, sola lettura) / `RELEASE_UEVENTD_COLDBOOT_THREADPOOL` (V). Di default il coldboot usa processi figli (V da README).
- Coldboot: ueventd scrive "add" in tutti gli `uevent` sotto /sys/devices (SC init/uevent_listener.cpp; README: anche /sys/class e /sys/block) (V). Quindi i dispositivi gia' presenti all'avvio ricevono il modalias e i moduli si caricano. Ueventd parte in `on early-init` (SC rootdir/init.rc) e init aspetta la fine del coldboot (V, SC init/init.cpp `wait_for_coldboot_done`).
- Tempi: il README avverte che moduli con inizializzazione lunga "possono bloccare gli eventi seguenti" (V). Ciclo principale non parallelo di default; opzionale `parallel_ueventd_main_loop` con `parallel_ueventd_main_loop_max_workers` (V da README; nome esatto in parser da controllare). Non ho misure di tempo: D.
- SELinux: SC private/ueventd.te (sepolicy android17-release) ha `allow ueventd vendor_file:system module_load;`, `sys_module` e il commento "ueventd loads modules in response to modalias events" (V). Moduli in /vendor ok; altrove servirebbero regole nostre.
- Esperienza Android-x86 (solo esempio): https://groups.google.com/g/android-x86/c/5WG0tfojGhU (V, Android 6): script `0-auto-detect` nell'initrd + ueventd; problemi di ordine (dipendeva dall'ordine di `modules.alias`), moduli di troppo (es. driver Broadcom `wl`), `gpio_keys` caricato prima di `i2c_designware` (tasti non rilevati), blacklist ignorata. Altro thread (D, solo da riassunto di ricerca): https://groups.google.com/g/android-x86/c/svYCyJAX6eg trattini/underscore negli alias con kernel 5.4.

### 3. Firmware
- Ueventd serve le richieste `subsystem=firmware` via sysfs (`loading`/`data`), SC init/firmware_handler.cpp (V). Non decomprime nulla (V). Se non trova il file e `/dev/.booting` esiste, riprova ogni 100 ms (fino a dopo post-fs) (V).
- Cartelle: `firmware_directories /etc/firmware/ /odm/firmware/ /vendor/firmware/ /firmware/image/` e' scritto in SC rootdir/ueventd.rc (V; il parser non ha default propri); poi `/apex/*/etc/firmware` (V). Il ueventd.rc di sistema importa `/vendor/etc/ueventd.rc` e `/odm/etc/ueventd.rc` (V). `firmware_directories` si accumula, non si toglie (V). `external_firmware_handler` serve per scegliere il file da uno script (V, README).
- Lato kernel (V, https://docs.kernel.org/driver-api/firmware/fw_search_path.html): ricerca diretta in `/lib/firmware/...` e in `firmware_class.path=`. Il ripiego via ueventd (https://docs.kernel.org/driver-api/firmware/fallback-mechanisms.html, V) richiede `CONFIG_FW_LOADER_USER_HELPER`; senza `..._USER_HELPER_FALLBACK` vale solo per `request_firmware_nowait()` con uevent. Il defconfig x86 di android17-6.18 ha `CONFIG_FW_LOADER_USER_HELPER=y` (V, kernel/common gki_defconfig). Cuttlefish usa `BOARD_KERNEL_CMDLINE += firmware_class.path=/vendor/etc/` (V, device/google/cuttlefish shared/BoardConfig.mk, ramo main).
- Come mettere linux-firmware nell'immagine: `prebuilt_firmware` installa in `<partizione>/etc/firmware` (system), oppure in `vendor/firmware` con `soc_specific: true` (V, platform/build/soong etc/prebuilt_etc.go). In alternativa `PRODUCT_COPY_FILES` (D, meccanismo standard; da controllare). La dimensione del pacchetto intero e' grande: valutare selezione per famiglie (wifi, bluetooth, gpu, audio) (D).
- Scelta: `firmware_class.path=/vendor/firmware` e' piu' robusta del ripiego ueventd (niente fork/attese; D) e funziona anche se il driver chiede `request_firmware()` semplice.

### 4. Vincoli senza GKI (kernel mainline con config nostra)
- Nulla in AOSP obbliga a usare GKI per le variabili `BOARD_*_KERNEL_MODULES`; le pagine ufficiali non trattano il caso non-GKI (V per assenza). Con kernel e moduli compilati insieme, `CONFIG_MODVERSIONS` non e' necessario (D). La documentazione dice di non firmare i moduli vendor (V, loadable-kernel-modules).
- Moduli leggibili solo da partizione in sola lettura, mai in /system (V, loadable-kernel-modules); il symlink `/system/lib/modules` per system_dlkm esiste ma ueventd non lo guarda (V, vedi sopra).
- Soong `prebuilt_kernel_modules` (SC-soong: https://android.googlesource.com/platform/build/soong/+/android17-release/kernel/prebuilt_kernel_modules.go) genera `modules.load`, `modules.dep`, `.softdep`, `.alias` con depmod, supporta `Kernel_version` (cartella `lib/modules/<versione>`), `Blocklist_file`, `Options_file`, `System_dep` (V). Attenzione: `Kernel_version` crea un sottopercorso; ueventd guarda `/vendor/lib/modules` senza versione (V) -> NON impostarlo per i moduli automatici.
- Dipendenze fra ramdisk e vendor: un modulo vendor che dipende da uno nel ramdisk ha bisogno che depmod le conosca; ueventd ignora le dipendenze non presenti nel suo `modules.dep` (D). Soluzione: tenere i moduli del ramdisk autosufficienti o fornire `System_dep`.
- `kernel.modprobe` svuotato in SC rootdir/init.rc (V): niente `request_module()`.
- Esempi di progetti: Cuttlefish (V, BoardConfig.mk main): moduli in vendor_dlkm/system_dlkm + ramdisk, lista di load fissa, niente modalias; kernel "6.6-...-desktop". Android-x86/BlissOS: initrd con script + ueventd (V, thread sopra). GloDroid: nessuna fonte trovata (non verificato).

## Da verificare sui sorgenti scaricati
1. `system/core/init/ueventd.cpp`: stringa `"/odm/lib/modules", "/vendor/lib/modules"` (conferma base path, e che non ci sia un percorso con `uname -r`).
2. `system/core/init/ueventd_parser.cpp`: cercare `modalias_handling`, `parallel_ueventd_main_loop`, `parallel_ueventd_main_loop_max_workers`, `uevent_socket_rcvbuf_size`.
3. `system/core/libmodprobe/libmodprobe.cpp` e `libmodprobe_ext.cpp`: `LoadWithAliases`, comportamento su `EEXIST` in `InsmodWithDeps` (modulo gia' caricato da first-stage), canonicalizzazione del target degli alias (trattini).
4. `system/core/init/coldboot.cpp` e `coldboot_runner_subprocess.cpp`: se in modalita' sottoprocessi il `ModaliasHandler` gira nei figli (stato `module_loaded_` non condiviso: tentativi doppi).
5. `build/make/core/Makefile` (e `build/make/core/board_config.mk`): cercare `BOARD_VENDOR_KERNEL_MODULES`, `build-image-kernel-modules`, `depmod`, `modules.alias`, `modules.softdep`, `BOARD_VENDOR_KERNEL_MODULES_BLOCKLIST_FILE`, `BOARD_VENDOR_RAMDISK_KERNEL_MODULES_BLOCKLIST_FILE`, `BOARD_GENERIC_RAMDISK_KERNEL_MODULES_LOAD`, `BOARD_SYSTEM_KERNEL_MODULES`: verificare che `modules.alias` sia copiato davvero in `/vendor/lib/modules` con la variante Make (non solo Soong) e se serve la partizione `vendor_dlkm`.
6. `system/core/rootdir/ueventd.rc`: riga `firmware_directories`; `rootdir/init.rc`: `write /proc/sys/kernel/modprobe`.
7. `system/sepolicy/private/ueventd.te`, `private/file_contexts`: etichetta dei file in `/vendor/lib/modules` e `/vendor/firmware`.
8. `system/core/init/first_stage_init.cpp`: `LoadKernelModules`, `MODULE_BASE_DIR`, `modules.load`, come cambia con kernel "7.3" (sscanf "%d.%d").
9. `device/google/cuttlefish/shared/BoardConfig.mk` e `shared/config/ueventd*.rc`: se esiste `modalias_handling`; `device/linaro/dragonboard/ueventd.common.rc`.
10. `build/soong/kernel/prebuilt_kernel_modules.go` + `kernel_modules_builder/`: opzione per non creare sottocartella versione; uso con `soc_specific`/`vendor: true`.
11. Kernel: in `kernel/common` (android17-6.18) `arch/x86/configs/gki_defconfig`: `CONFIG_FW_LOADER_USER_HELPER`, `..._FALLBACK`; poi nel nostro mainline 7.3 impostare analoghi.

## Rischi
- Ueventd carica i moduli in modo sincrono nel ciclo eventi (README: moduli lenti bloccano gli eventi): avvio piu' lento su hardware con molti driver; da misurare in QEMU e sul tablet.
- Ordine di caricamento: Android-x86 ha avuto regressioni (input prima di i2c, audio) con questo schema; dipende da `modules.softdep`/`dep` corretti. Serve test su piu' hardware.
- Un solo albero di moduli per ueventd (/vendor, /odm): niente system_dlkm; il ramdisk e' invisibile al modalias (D).
- Moduli non-hardware non si caricano da soli (modprobe del kernel spento): rischio di funzioni mancanti (VPN, netfilter, filesystem esotici) se non built-in.
- Firmware: dimensione di linux-firmware; moduli e firmware non compressi per limiti di libmodprobe/ueventd (V); `firmware_class.path` letto una sola volta all'avvio.
- Opt-in di `modalias_handling` e flag `enable_threadpool_coldboot` possono cambiare fra release (flag di rilascio): fissare la versione AOSP.
- Fonti non lette: Makefile di build/make (troppo grande, risposta in base64 troncata) e commit 457e28f1 (errore 429): il comportamento lato build e' quindi in parte D.
