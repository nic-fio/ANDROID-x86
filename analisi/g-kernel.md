# 0.6g - Android 17 su kernel mainline 7.3

Data: 27 nov 2026. Sorgenti: `/media/CHUWI-ANDROID/aosp` (ramo `android17-release`, snapshot "26Q2-release" del 20 mar 2026). Sigle: [V] verificato (sorgente o pagina letta), [D] dedotto.

## Domanda
Android 17 puo' partire e funzionare su un kernel Linux mainline 7.3 compilato da noi (configurazione Debian, Binder acceso)? Che cosa manca rispetto ai kernel Android, che cosa si rompe? Va verificata l'affermazione di redroid ("si ferma in 3 punti, manca ashmem").

## Risposta breve
- Si', parte. Niente nel sistema rifiuta un kernel 7.x: gli unici controlli sul numero di versione sono avvisi, non blocchi [V].
- Il solo pezzo che manca e blocca davvero e' **ashmem** (rimosso dal mainline in Linux 5.18). Android 17 lo usa ancora per default, ma ha il ricambio **memfd**, attivabile con la proprieta' `sys.use_memfd=true` [V].
- Mancano altri pezzi presenti solo nei kernel Android (incfs, dm-user, fuse-bpf, xt_quota2, uid_sys_stats, cpufreq_times, dm-default-key, vendor hooks): nessuno impedisce l'avvio, ognuno spegne una funzione secondaria [V].
- Le due trappole di configurazione sono: cgroup v1 (cpuset) spento di default dal 6.12 e kernel `.ko` compressi (init di Android non li legge) [V].
- Il numero "3 punti" di redroid non e' confermato da nessuna fonte trovata. Quello che si trova di redroid sono 3 problemi diversi (vedi sotto); due non valgono per noi.

## Verdetto
**Si fa cosi': kernel 7.3 con questi accorgimenti.**
1. Binder C (non Rust) built-in, binderfs, `ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"`.
2. Nessun ashmem: nel `init.rc` del nostro dispositivo, in `on early-init`, `setprop sys.use_memfd true`; nella policy vendor `policycap memfd_class;` (il 7.3 lo conosce).
3. `CONFIG_CPUSETS_V1=y` (e cgroup `cpu`, `blkio` v1), PSI acceso, SELinux come LSM principale.
4. Moduli non compressi (`CONFIG_MODULE_COMPRESS_NONE=y`) oppure tutto built-in.
5. `ro.incremental.enable=false`; niente A/B virtuale, niente cifratura FBE, niente AVB al primo giro.
6. Nome della release del kernel: `7.3.0-...` (servono due punti); aggiungere il suffisso `-mainline` salta il confronto VINTF dei requisiti kernel [V].
Ripiego se qualcosa si rivelasse invivibile (non previsto): kernel Android `android17-6.18` dai prebuilt AOSP (`kernel/prebuilts/6.18/x86_64`, 6.18.16, ha ashmem, incfs ecc.) [V].

## Che cosa Android 17 pretende dal kernel

| Android 17 pretende | c'e' nel mainline 7.3? | conseguenza se manca | rimedio |
|---|---|---|---|
| Binder C + binderfs, protocollo 8 (`libbinder ProcessState.cpp:579-588`, `init.rc:231-245`) | Si' [V] (`drivers/android/Kconfig` v7.3: BINDER_IPC, BINDERFS, DEVICES) | senza: nessun servizio parte | built-in; DEVICES esplicito (con valore vuoto binderfs non crea i nodi) |
| `/dev/ashmem` (`CONFIG_ASHMEM=y` nel base 6.12; `libcutils/ashmem-dev.cpp:242-262`) | **No**: tolto in 5.18, `drivers/staging/android` assente in v7.3 [V] | `ashmem_create_region` ritorna -1; falliscono SharedMemory, CursorWindow, Parcel blob | `sys.use_memfd=true` (memfd usato per tutti, ashmem-dev.cpp:61) |
| SELinux con `memfd_class` (`ashmem-dev.cpp:68-102`, `config.mk:469-482`) | Si' [V]: presente in 7.3, assente in 6.17 (arrivato 6.18 o 6.19 [D]) | memfd senza classe propria: regole `memfd_file` della policy inattive | `policycap memfd_class;` come Cuttlefish (`device/google/cuttlefish/shared/sepolicy/vendor/policy_capabilities`) |
| Policy capability platform: network_peer_controls, open_perms, extended_socket_class, nnp_nosuid_transition, functionfs_seclabel, netlink_xperm (`system/sepolicy/private/policy_capabilities`) | Tutte si' [V] (`policycap_names.h` v7.3) | policy non si carica: `init` si ferma (`selinux.cpp:650`) | nessuno |
| cgroup v1 `cpuset` con `noprefix,cpuset_v2_mode`, `cpu`, `blkio`; v2 `freezer`, `memory` (`cgroups.json`, `cgroup_map_write.cpp:193-210`) | Si' [V], ma `CPUSETS_V1` e `MEMCG_V1` esistono come opzioni separate (default spento) | `init` logga "Failed to setup cgroups" (`init.cpp:659-666`), priorita'/gruppi dei processi non applicati | `CPUSETS_V1=y`, `CGROUP_SCHED`, `FAIR_GROUP_SCHED`, `BLK_CGROUP`, `CGROUP_FREEZER`, `MEMCG` |
| eBPF per netd/tethering, minimo kernel 5.10 per 26Q2 (`KernelUtils.h`, `NetBpfLoad.cpp:1569-1590`) | Si' [V] | `netbpfload` fallisce, `wait_for_prop bpf.progs_loaded` si blocca (`netbpfload.rc`), niente rete | vedi elenco opzioni BPF; `unprivileged_bpf_disabled` non deve essere "1" (`NetBpfLoad.cpp` ~1735, errore 23) |
| userfaultfd per ART (GC mark-compact, `mark_compact.cc:135,1113`) | Si' (`mm/Kconfig` v7.3: USERFAULTFD; `UFFDIO_MOVE` dal 6.8) [V] | ART ripiega su altro GC [D] | `USERFAULTFD=y` |
| PSI per lmkd (`lmkd.cpp`) | Si' [V] (PSI, PSI_DEFAULT_DISABLED) | lmkd senza segnali di pressione, uccide male | `PSI=y`, non `PSI_DEFAULT_DISABLED` |
| dm-verity per APEX non pre-installati (`apexd.cpp:502-505`) | Si' [V] | APEX decompressi in /data non montano | `DM_VERITY=y`; i pre-installati in /system non lo usano |
| Moduli kernel non compressi (`libmodprobe/utils.cpp:68`, `finit_module(...,0)`) | n/a | `.ko.zst`/`.ko.xz` Debian non caricabili da `init` | `MODULE_COMPRESS_NONE=y` |
| incfs (`incfs.cpp:124-152`) | **No** [V] | `isFsAvailable()` falso: installazione incrementale spenta, nessun errore | `ro.incremental.enable=false` |
| fuse-bpf (`vold/Utils.cpp:1953-1968`) | **No**; `FUSE_PASSTHROUGH` si' [V] | vold lo disattiva da solo | nulla |
| dm-user / snapuserd (OTA virtual A/B) | **No** [V] (`DM_USER` assente) | solo aggiornamenti VAB impossibili | niente A/B nella live |
| `xt_quota2` (`BandwidthController.cpp:59,341`, base 6.12) | **No** [V] | avvisi/limiti di dati falliscono; netd parte (`Controllers.cpp:325-351` esce solo per le regole iniziali) [D] | modulo fuori albero dal kernel Android, o rinunciare |
| `UID_SYS_STATS`, `CPU_FREQ_TIMES` (`KernelCpuUidTimeReader.java`) | **No** [V] | statistiche CPU per app vuote in BatteryStats [D] | rinunciare (c'e' il BPF `timeInState`) |
| `DM_DEFAULT_KEY` (base 6.12) | **No** [V] | solo cifratura metadata/FBE | non cifrare |
| `cpu.uclamp.latency_sensitive` (`task_profiles.json:91-94`) | **No** (solo ACK) [D] | un attributo di profilo non applicabile | ignorabile |
| `CONFIG_ANDROID_PARANOID_NETWORK`, `ANDROID_LOW_MEMORY_KILLER`, `DEVKMEM`, `USELIB` | rimossi da tempo [D] | il base 6.12 li vuole spenti: ok | nulla |
| Vendor hooks, FIPS140, CFI_CLANG, KFENCE, `AS_IS_LLVM` del base | solo ACK / compilatore | contano solo per VINTF/GKI, non all'avvio | non servono |

## Opzioni di configurazione

**Da accendere (fisse, non modulo):**
- Binder: `ANDROID_BINDER_IPC=y`, `ANDROID_BINDERFS=y`, `ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"`; `ANDROID_BINDER_IPC_RUST` spento.
- Memoria: `MEMFD_CREATE`, `USERFAULTFD=y`, `SWAP`, `ZRAM`, `PSI=y`, `ANON_VMA_NAME`, `DMABUF_HEAPS` + `DMABUF_HEAPS_SYSTEM`, `SYNC_FILE`.
- Cgroup: `CGROUPS`, `CGROUP_FREEZER`, `CGROUP_SCHED`, `FAIR_GROUP_SCHED`, `UCLAMP_TASK`, `UCLAMP_TASK_GROUP`, `CPUSETS`, `CPUSETS_V1`, `BLK_CGROUP`, `MEMCG`, `CGROUP_CPUACCT`, `CGROUP_BPF`.
- BPF: `BPF_SYSCALL`, `BPF_JIT`, `BPF_JIT_ALWAYS_ON`, `BPF_UNPRIV_DEFAULT_OFF` (valore 2: scrivibile), `BPF_EVENTS`, `NET_CLS_BPF`, `NET_ACT_BPF`, `NET_CLS_ACT`, `NET_SCH_INGRESS`, `NETFILTER_XT_MATCH_BPF`, `DEBUG_INFO_BTF` (per gli iteratori, facoltativo), `TRACE_GPU_MEM`.
- Sicurezza: `SECURITY`, `SECURITY_SELINUX`, `AUDIT`, `SECCOMP`, `SECCOMP_FILTER`; `CONFIG_LSM` con `selinux` (da solo come principale, senza apparmor) e riga di comando `security=selinux`; al primo giro `androidboot.selinux=permissive` [D].
- Storage: `EXT4_FS` (+POSIX_ACL), `F2FS_FS` (+POSIX_ACL), `EROFS_FS`, `FS_VERITY`, `FS_ENCRYPTION` (+INLINE_CRYPT), `QUOTA`, `QFMT_V2`, `QUOTACTL`, `FUSE_FS`, `FUSE_PASSTHROUGH`, `DM_VERITY`, `DM_SNAPSHOT`, `BLK_DEV_DM`, `BLK_DEV_LOOP`, `BLK_DEV_INITRD`, `RD_LZ4`, `CONFIGFS_FS`, `OVERLAY_FS`.
- Rete: tutte le `NETFILTER_XT_*`, `NF_CONNTRACK*`, `IP_NF_*`, `IP6_NF_*`, `INET_DIAG_DESTROY`, `XFRM_*`, `TUN`, `VETH`, `IFB`, `NETFILTER_XT_TARGET_IDLETIMER`, `NETFILTER_XT_MATCH_QUOTA`, `NETFILTER_XT_MATCH_OWNER` come nel base 6.12 (tutte presenti nel mainline salvo quota2).
- Altro: `INPUT_EVDEV`, `UHID`, `INPUT_UINPUT`, `HIDRAW`, `TIMERFD`, `EVENTFD`, `SIGNALFD`, `EPOLL`, `FUTEX`, `POSIX_TIMERS`, `HIGH_RES_TIMERS`, `PM_WAKELOCKS`, `SUSPEND`, `MODULES`, `MODULE_UNLOAD`, `MODVERSIONS`, `MODULE_COMPRESS_NONE`, `IKCONFIG` + `IKCONFIG_PROC`, `VMAP_STACK`, `INIT_STACK_ALL_ZERO`, `STACKPROTECTOR_STRONG`, `STRICT_KERNEL_RWX`, `HARDENED_USERCOPY`, `PREEMPT`, `NO_HZ`.
- Da x86 del base: `MITIGATION_PAGE_TABLE_ISOLATION`, `MITIGATION_RETPOLINE`, `RANDOMIZE_BASE`, `KFENCE` (richieste solo da VINTF).

**Da tenere spente (il base Android le vuole spente):** `ANDROID_PARANOID_NETWORK`, `BPFILTER`, `DEVMEM`, `FHANDLE`, `FW_CACHE`, `IP6_NF_NAT`, `MODULE_FORCE_UNLOAD`, `NFSD`, `NFS_FS`, `PM_AUTOSLEEP`, `RT_GROUP_SCHED`, `SYSVIPC`, `USELIB` (alcune non esistono piu' in 7.3: `STATIC_USERMODEHELPER`, `USELIB`, `MODULE_FORCE_UNLOAD`, `SCHED_DEBUG` non risultano in `init/Kconfig`, ma possono stare in altri file [D]).

## Punti di rottura noti

1. **Nessun controllo "kernel troppo nuovo"** [V]. `NetBpfLoad.cpp:1613-1640`: per Android V+ il kernel non-LTS genera solo `ALOGW "only supports LTS kernels"` e `ALOGE "Unsupported kernel version"`, senza `return`; 7.3 non e' nell'elenco LTS (`KernelUtils.h:94-105`, ultimo 6.18) ma l'avvio prosegue. Il vincolo `REQUIRE(6,18,9)` riguarda solo il 6.18. Gli intervalli `[min,max)` dei programmi BPF (`netd.c:1193,1314,1324`, `offload.c`, `clatd.c`) hanno un massimo solo per le varianti vecchie: sul 7.3 si caricano le varianti "da X in poi" e `netd@funcs.o` (richiede 6.6.118+, `NetBpfLoad.cpp:1354`). Rifiuto per kernel 32 bit o userspace 32 bit su 6.13+: non ci riguarda (64 bit).
2. **Nome della release** [V]: `libvintf RuntimeInfo-target.cpp:100-123` deve poter leggere `X.Y.Z` (due punti); `-mainline` salta i requisiti kernel (`RuntimeInfo.cpp:101-104`, `:226-231`). `init` (`first_stage_init.cpp:225`, `init.cpp:741`), ART (`utils.cc:162-174`, `sscanf "%d.%d:"`, ok con 7.3), `mmd pidfd.rs:83` (gia' prevede `>= 7`) non hanno problemi. Il confronto VINTF gira solo in OTA/VTS, non all'avvio [D].
3. **ashmem**. [V] `ashmem-dev.cpp:58-106`: ordine di scelta = `sys.use_memfd` a true; altrimenti serve `memfd_class` + `ro.vendor.api_level>=202604` + app con targetSdk>=37; altrimenti ashmem. Dove ashmem manca: `__ashmem_open` fallisce, `ashmem_create_region` ritorna -1. L'unico altro riferimento a `/dev/ashmem` fuori da libcutils e' la copia col `boot_id` fatta da `init/devices.cpp:690,848` (innocua). `sys.use_memfd` e' una proprieta' ufficiale (`property_contexts:1374`, `domain.te:474`); e' letta una sola volta per processo (`static`): va impostata prima di zygote. Con `ro.vendor.api_level` < 202604 la policy permette ancora ashmem alle app (`system/sepolicy/Android.bp:418`, `config.mk:469-482`).
   Nota: nei kernel Google `android17-6.18` ashmem **esiste ancora** e riscritto in Rust (`AshmemModule`, 139 simboli in `kernel/prebuilts/6.18/x86_64/System.map`) per le app vecchie; il mainline non ha equivalente [V].
4. **Binder**. [V] Il mainline 7.3 ha il driver C, il driver Rust (alternativo, mutuamente esclusivo) e `ANDROID_BINDER_DEVICES`. `libbinder` usa `BINDER_FREEZE`, `GET_FROZEN_INFO`, `ONEWAY_SPAM_DETECTION`, `GET_EXTENDED_ERROR`, `SET_CONTEXT_MGR_EXT`; le due interfacce piu' nuove (`FREEZE_USE_FLUSH_EAGERLY`, `DEFER_BC_REQUEST_FREEZE_NOTIFICATION`) sono dietro macro `LIBBINDER_*` e non nei header uapi di bionic (`IPCThreadState.cpp:90-98`): opzionali. Netlink di binder: Android non lo usa [D]. **Rust binder**: Arch 6.18.1 lo ha acceso e Waydroid ha avuto audio rotto, tornando al C ha funzionato (una segnalazione, non confermata): usare il C.
5. **cgroup** [V]: `CPUSETS_V1` e `MEMCG_V1` esistono come opzioni (7.3 `init/Kconfig`); `noprefix` e `cpuset_v2_mode` esistono ancora (`cgroup-v1.c` v7.3); nessun avviso di v1 deprecato; il solo interruttore e' il parametro `cgroup_no_v1=` (non metterlo). Memory e freezer sono v2 (`cgroups.json`, `memory` opzionale).
6. **eBPF all'avvio** [V]: `netbpfload` esce con errore 23 se non riesce a scrivere `unprivileged_bpf_disabled=0` su kernel >=5.13; errori 24/25 se `bpf_jit_enable`/`bpf_jit_kallsyms` non scrivibili (serve `BPF_JIT`, `HAVE_EBPF_JIT`). `bpfloader` di sistema: solo `bpfRingbufProg` e' critico (`bpfloader.rs:333`), gli altri (tracepoint, dmabuf iter) solo errore registrato (`:731`).
7. **fs**. [V] `ext4`, `f2fs`, `fs-verity`, `fscrypt`, `quota`, `FUSE passthrough`, `erofs` sono nel mainline. Casefold/FBE/metadata encryption non servono nella live [D]. Verificare solo all'avvio che il mount di `/data` e la FUSE di MediaProvider funzionino.
8. **Moduli**: `libmodprobe` non gestisce moduli compressi [V] (vedi tabella).
9. **Quota2 / uid stats**: assenti, vedi tabella; effetti [D].

### Esperienze in rete (2025-2026)
- redroid-doc #44: il guasto classico e' binder: con `ANDROID_BINDER_DEVICES=""` (kernel zen) binderfs contiene solo `binder-control` e `/dev/binder` non si apre; funziona con `binder,hwbinder,vndbinder` [V pagina]. Vale per noi (e lo abbiamo nel rimedio).
- redroid-doc #859 e #865 (immagini 10-16): "`/dev/binder` could not be opened" perche' redroid si aspetta un carattere e trova binderfs, o perche' il container non ha i nodi. **Non vale per noi**: Android gira da `init`, non in container, e monta binderfs da solo (`init.rc:233`).
- redroid-doc README: "`androidboot.use_memfd`: usa memfd al posto di ashmem (deprecato), default false" [V]. Conferma il rimedio: stesso meccanismo (`sys.use_memfd`). Un forum Proxmox dice che ashmem per redroid e' facoltativo. Un solo report (non verificato) dice che redroid 16 arm64 non parte con `gpu_mode=guest`: problema grafico, non kernel.
- I "3 punti" (binder, ashmem, + uno non identificato) non compaiono in nessuna fonte letta: tratta la cifra come non verificata. Dei tre candidati, per noi contano ashmem (risolto con memfd) e binder (risolto con config); non conta il terzo tipo di errore del container.
- Cuttlefish: l'albero AOSP include `kernel/prebuilts/mainline` (android-mainline di Google, con patch ACK) e `6.18`; non e' un mainline puro. Nessuna prova pubblica trovata di Android 16/17 su kernel Linux vanilla 6.18-7.x. Questo progetto sarebbe il primo caso noto [D].
- Waydroid: ashmem non serve piu' (memfd); Arch 6.18.1 con Rust binder: audio rotto (vedi sopra).

## Rischi
- **Alto**: SELinux. Policy Android costruita per kernel Android; il 7.3 ha classi/permessi leggermente diversi: puo' servire permissive per il primo avvio e correzioni di `genfscon` [D].
- **Medio**: `sys.use_memfd=true` costringe le app vecchie (targetSdk<37) a memfd, che si comporta quasi ma non del tutto come ashmem (pin/unpin ignorati, protezione via sigilli): una app vecchia con ipotesi sbagliate puo' rompersi [D].
- **Medio**: ordine LSM del kernel Debian (apparmor al posto di selinux): se non corretto `init` non carica la policy (`selinux.cpp:650` fatale).
- **Medio**: BPF: un solo oggetto `netd`/`offload` che non si carica blocca tutto il boot (hang su `bpf.progs_loaded`). Probabile ok con 7.3 (nessun limite superiore) ma da provare.
- **Basso**: perdita di quota dati (`xt_quota2`), statistiche CPU per app, uclamp.latency_sensitive.
- **Basso**: la base `kernel/configs/c/android-6.18/android-base.config` e' **vuota** in questo snapshot (solo `minlts 6.18.0`): i requisiti ufficiali 6.18 non sono pubblicati; ho usato come riferimento il file del 6.12 [V].

## Che si potra' provare solo avviando davvero
1. Se `init` arriva alla seconda fase con SELinux caricato (policy vs kernel 7.3).
2. Se `bpf.progs_loaded` diventa 1 (log di `netbpfload`).
3. Se zygote e system_server partono con `sys.use_memfd=true` e se SurfaceFlinger/gralloc non usano ashmem in qualche percorso non visto.
4. Se la FUSE di MediaProvider e `vold` montano `/data`/`sdcard` senza fuse-bpf e senza incfs.
5. Se lmkd e ART (userfaultfd) sono stabili sotto carico; se i profili cgroup scrivono tutti i file.
6. Il comportamento delle app vecchie con memfd; la durata della batteria e le statistiche.
7. Il comportamento reale dell'hardware del tablet con i moduli Debian (non compressi).

## Fonti web
- Ashmem rimosso in 5.18: https://lkml.iu.edu/2203.1/09240.html ; https://android-kvm.googlesource.com/linux/+/dfdc1de64248b5e1024d8188aeaf0e59ec6cecd5
- Kconfig/header del mainline v7.3 (raw.githubusercontent.com/torvalds/linux/v7.3/...): `drivers/android/Kconfig`, `init/Kconfig`, `mm/Kconfig`, `fs/fuse/Kconfig`, `net/netfilter/Kconfig`, `drivers/md/Kconfig`, `drivers/cpufreq/Kconfig`, `kernel/cgroup/cgroup-v1.c`, `security/selinux/include/policycap_names.h` (v7.3 si', v6.17 no).
- memfd_class patch: https://patchew.org/linux/20250918020434.1612137-1-tweek@google.com
- redroid: https://github.com/remote-android/redroid-doc/issues/44 , /859 , /865 ; https://github.com/remote-android/redroid-doc (README)
- Rust binder e Waydroid: https://gitlab.archlinux.org/archlinux/packaging/packages/linux/-/issues/173 (riassunto da ricerca, pagina non leggibile)
- Talk LPC 2025 "Transitioning Android from ashmem to memfd" (PDF non leggibile in testo).
