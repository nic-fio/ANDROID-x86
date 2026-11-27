# Analisi 0.6e - Grafica Vulkan: Mesa + ANGLE + drm_hwcomposer (27 nov 2026)

Legenda: [V] = verificato alla fonte (pagina letta oggi); [D] = dedotto. Base URL abbreviate: AGS = https://android.googlesource.com/platform
Nota: gitlab.freedesktop.org blocca i client automatici (Anubis): niente issue/MR Mesa letti direttamente.

## Domanda
Come si ottiene grafica accelerata generica (Intel, AMD, Nvidia/NVK, ripiego software) su Android 17 (ripiego 16) x86_64 con kernel mainline, da AOSP puro: Mesa, ANGLE, scelta del driver Vulkan all'avvio, gralloc, hwcomposer, ripiego, video, prova in QEMU.

## Risposta breve
- Mesa dentro AOSP: `external/mesa3d` (android17-release = Mesa 26.1.0-devel) e' costruito da Soong, ma i soli driver Vulkan con moduli Soong sono lavapipe e gfxstream. ANV, RADV, NVK NON hanno Android.bp in AOSP. [V]
- Per ANV/RADV/NVK la strada documentata da Mesa e' meson fuori albero con NDK, poi librerie copiate in `prebuilts/` con `cc_prebuilt_library_shared`. Esistono prove di terzi che ANV e RADV compilano per Android x86_64. [V per le fonti, D per la resa]
- ANGLE (`external/angle`, ramo android17-release, backend Vulkan attivo) come unico GLES: il loader EGL di Android lo seleziona con `persist.graphics.egl=angle` / `ro.hardware.egl=angle`. [V]
- Il driver Vulkan lo sceglie il loader da `ro.hardware.vulkan` -> `vulkan.<nome>.so`: la scelta per scheda si fa con un piccolo servizio init precoce che imposta la proprieta'. E' l'unica scelta per-scheda necessaria (EGL, gralloc e hwcomposer sono fissi). [V il meccanismo, D lo script]
- Gralloc: minigbm AIDL (allocator V3 + mapper stable-c v5) sceglie il backend a runtime dal nome del driver DRM; hwcomposer: drm_hwcomposer HWC3 (composer3 V5). [V]

## Verdetto proposto
SI FA COSI':
Catena DEFINITIVA (aggiornata dopo la verifica sui sorgenti, vedi ultima sezione): kernel DRM (i915 / amdgpu / nouveau) -> `vulkan.intel.so` (ANV) | `vulkan.radeon.so` (RADV) | `vulkan.nouveau.so` (NVK), scelto da `ro.hardware.vulkan` -> loader `/system/lib64/libvulkan.so` -> ANGLE (`libEGL_angle`, `libGLESv1_CM_angle`, `libGLESv2_angle`, gia' in `base_system.mk`; unico GLES con `persist.graphics.egl=angle` da `angle_default.mk`) -> HWUI `skiagl` e RenderEngine `skiaglthreaded` (stessa configurazione di goldfish e Cuttlefish; skiavk come passo successivo) -> gralloc `android.hardware.graphics.allocator-service.minigbm` + `mapper.minigbm` (backend i915/xe nativo per Intel; "dumb" lineare per amdgpu, nouveau, simpledrm; virtio_gpu nativo) -> `android.hardware.composer.hwc3-service.drm` in APEX `com.android.hardware.graphics.composer.drm_hwcomposer` -> KMS.
1. Mesa: un solo build meson con NDK (cross file android-x86_64, `-Dplatforms=android`, `-Dplatform-sdk-version=37`, `-Dvulkan-drivers=intel,amd,nouveau,virtio`, `-Dgallium-drivers=` vuoto o `llvmpipe`, `-Dandroid-strict=true`), librerie in `prebuilts/mesa/x86_64`, sonames rinominati con patchelf come nella guida Mesa. NVK richiede rustc con target `x86_64-linux-android` e `mesa_clc` nativo.
2. Scelta all'avvio: servizio nativo `gpu-detect` (oneshot, fase early-init/post-fs, dopo `wait /dev/dri/card0`) che legge vendor PCI da `/sys/class/drm/card*/device/vendor` (0x8086 intel, 0x1002 radeon, 0x10de nouveau, 0x1af4 virtio) e scrive `vendor.gpu.driver`; regole `on property:vendor.gpu.driver=intel` -> `setprop ro.hardware.vulkan intel` ecc. Stesso schema di Cuttlefish (`setprop ro.hardware.vulkan ${ro.boot.hardware.vulkan}` in early-init). Si puo' forzare dalla riga comando del kernel (`androidboot.hardware.vulkan=...`).
3. Ripiego: nessun vulkan.* utilizzabile -> `ro.hardware.vulkan=pastel` (SwiftShader, modulo `vulkan.pastel`, ricetta identica a Cuttlefish `guest_swiftshader`: egl=angle, gralloc=minigbm, hwcomposer drm, `ro.cpuvulkan.version`=1.3) con lavapipe (`vulkan.lvp`) come seconda scelta; display via drm_hwcomposer su `simpledrm`/efifb con gralloc dumb lineare.
RIPIEGO SU:
- Se HWUI/RenderEngine su skiagl+ANGLE non bastano o si vuole meno traduzione: skiavk (`TARGET_USES_VULKAN := true` => `ro.hwui.use_vulkan=true`, `debug.renderengine.backend=skiavkthreaded`).
- Se il build meson fuori albero non regge: build dentro AOSP con i makefile Kati di GloDroid `aospext/meson_mesa3d.mk` (licenza e stato da verificare).
- Se minigbm non basta (modificatori, AMD): gralloc `gbm_gralloc` non mantenuto, o patch a minigbm con DRV_AMDGPU + radeonsi (da evitare).
- Se NVK non e' pronto (firmware GSP, Rust): Nvidia solo lavapipe/SwiftShader.

## Dettagli per punto

### 1. Mesa dentro AOSP
- `external/mesa3d` ramo `android17-release`: VERSION = `26.1.0-devel`, ultimo commit 24 mar 2026 (snapshot 26Q2). [V] AGS/external/mesa3d/+/refs/heads/android17-release/VERSION e `/+/refs/heads/android17-release` (lista file: niente Android.mk, niente `android/`).
- Il mirror ha rami `upstream-26.0..26.3`, `upstream-main` e tag `upstream-mesa-26.3.1`, `26.3.0`: Mesa upstream a fine 2026 e' 26.3. [V] AGS/external/mesa3d/+refs
- Il ramo `main` letto oggi mostrava Android.bp con PACKAGE_VERSION 24.2 e ultimi commit "1 anno 9 mesi fa" (pagina forse in cache): non usarlo come riferimento. [V sul fatto, interpretazione incerta]
- Sistema di build: `README.aosp.md` dice che gli Android.bp sono generati da "meson2hermetic" (`meson convert android aosp_mesa3d`). [V] .../android17-release/README.aosp.md. Nel ramo `main` c'e' la cartella `meson_to_hermetic/` con `aosp.toml` e `build-android-turnip.sh`. [V]
- Moduli Soong presenti: lavapipe (`vulkan.lvp`, `src/gallium/targets/lavapipe/Android.bp`, vendor, `hw/`), gfxstream guest (`Android.bp` radice). ANV, RADV, turnip: `src/intel/vulkan`, `src/amd/vulkan`, `src/freedreno/vulkan` NON hanno Android.bp. [V] (listing delle tre cartelle). NVK: dir `src/nouveau` esiste, Android.bp non cercato oltre il livello superiore [parziale].
- Commit lavapipe: "ANDROID: mesa3d: complete Lavapipe build" (3 mar 2025), prova `launch_cvd --gpu_mode=gfxstream_guest_angle_host_lavapipe`. [V] AGS/external/mesa3d/+/84db3e6
- Documentazione ufficiale Mesa: due modi, ndk-build (vecchi Android, non testato in CI) o meson fuori albero con NDK (usato da Chrome OS). Esempi: Turnip, NVK, panvk, llvmpipe, lavapipe; ANV e RADV non citati. NVK: serve `mesa_clc` nativo (`-Dmesa-clc=system`, `-Dallow-fallback-for=libdrm`) e rust target `aarch64-linux-android` (per noi `x86_64-linux-android`, [D]). [V] https://docs.mesa3d.org/android.html
- Opzioni meson: `android-strict` (default true, "disabling may cause CTS failures"), `android-stub`, `platform-sdk-version` (default 35), `vulkan-drivers` include `intel, amd, nouveau, swrast, virtio, gfxstream`. [V] .../android17-release/meson.options
- Sorgenti Android nei driver: ANV usa `anv_android.c` e `u_gralloc` quando `with_platform_android`; RADV `radv_android.c`. `src/util/u_gralloc/` ha backend `imapper4`, `imapper5`, `cros_api`, `libdrm`, `fallback`. [V]
- Terzi: (a) `h3c-hexin/mesa-android-x86_64`: iris + anv per Android 16 x86-64, Mesa 26.0.4, NDK r29, "modify libc++ ABI", installa `vulkan.intel.so` in `/vendor/lib64/hw`, `libgallium_dri.so` in `/vendor/lib64`, IMapper5; testato su Panther Lake, 4 commit, 0 stelle. (b) `holtdroid/holtdroid-redroid`: radv e anv cross-compilati con NDK (`-Dandroid-strict=false`, target `x86_64-linux-android30`), sostituiscono `vulkan.radeon.so`/`vulkan.intel.so`, verificato solo su Intel UHD 630; segnala che Android 16 su kernel mainline non parte in 3 punti e serve ashmem. [V letto README, non provato]
- Mesa 26.1 note di rilascio: "ANV: SkQP regression in Android CTS", "vulkan: update ALLOWED_ANDROID_VERSION for api level 37" (= Android 17). [V] https://docs.mesa3d.org/relnotes/26.1.0.html
- GloDroid: org GitHub con `aospext` (makefile Kati che lanciano meson in AOSP; `meson_mesa3d.mk` passa `-Dplatforms=android -Dvulkan-drivers=$(BOARD_MESA3D_VULKAN_DRIVERS)` con alias radeon->amd, `-Dgbm=enabled`). Ultimo aggiornamento `aospext` 7 ago 2025; schede supportate: PinePhone, RPi4 (ARM). Nessuna prova x86. [V]
- Cuttlefish: modi gfxstream, drm_virgl, SwiftShader (default senza accelerazione host); lavapipe usato nel modo `gfxstream_guest_angle_host_lavapipe`; Venus solo nella CI Mesa (ramo `android16-release+venus`). [V] source.android.com/docs/devices/cuttlefish/gpu, docs.mesa3d.org/drivers/venus.html
- Progetti x86 (Android-x86, BlissOS): non trovati sorgenti recenti per Android 14-16 con ANV/RADV; Android-x86 usa `gbm_gralloc` + `drmfb-composer`/vecchi HAL. [V assenza in ricerca]

### 2. ANGLE unico GLES
- Loader EGL (`Loader.cpp`, android17-release): ordine = ANGLE se `GraphicsEnv::shouldUseAngle()`, poi driver aggiornato, poi `ro.hardware.egl`; chiavi suffisso: `persist.graphics.egl`, `ro.hardware.egl`, `ro.board.platform`; file `libEGL_angle.so`, `libGLESv1_CM_angle.so`, `libGLESv2_angle.so`. [V] AGS/frameworks/native/+/refs/heads/android17-release/opengl/libs/EGL/Loader.cpp
- `persist.graphics.egl=angle` come default di sistema: documentato in commit di e/OS e in AOSP build ("angle_supported" + `ro.gfx.angle.supported`). [V indiretto] AGS/build/+/d38244210f. Pagina ufficiale source.android.com/docs/core/graphics/angle: 404; la pagina `implement-opengl-es` non copre ANGLE.
- `external/angle` android17-release: backend Vulkan con `ANGLE_ENABLE_VULKAN`, `VK_USE_PLATFORM_ANDROID_KHR`; `angle_in_vendor` => install in `egl`. [V] AGS/external/angle/+/refs/heads/android17-release/Android.bp. ANGLE richiede Vulkan 1.1 minimo (commit ANGLE). [V indiretto]
- Cuttlefish usa ANGLE come driver di sistema su SwiftShader (SwANGLE). [V] DevSetupAndroid.md di external/angle.
- HWUI: `ro.hwui.use_vulkan` letto con `.value_or(false)`; renderer = `debug.hwui.renderer` con default `skiavk` se use_vulkan, altrimenti `skiagl`. Quindi senza impostazioni HWUI usa GL, cioe' ANGLE. [V] AGS/frameworks/base/+/refs/heads/android17-release/libs/hwui/Properties.cpp
- RenderEngine: `chooseRenderEngineType()` accetta `skiagl`, `skiaglthreaded`, `skiavk`, `skiavkthreaded`; senza proprieta' usa Vulkan se il flag `vulkan_renderengine` o Graphite sono attivi, altrimenti GL; il backend GL e' stato dichiarato deprecabile quando GraphiteVk sara' stabile (commento nel codice). [V] AGS/frameworks/native/+/refs/heads/android17-release/services/surfaceflinger/SurfaceFlinger.cpp (stringa esatta della proprieta' non letta: [D] `debug.renderengine.backend`).
- Buon funzionamento: Collabora (10 set 2026) riferisce skiavk su Turnip e CTS con ANGLE su lavapipe/Venus in CI. Nessuna fonte analoga per ANV/RADV. Problema noto: image ANB/AHB alias, i driver devono usare `vk_android_init_deferred_image()` e non calcolare layout a `vkCreateImage`. [V] https://www.collabora.com/news-and-blog/news-and-events/mesa-on-android-how-we-brought-turnip,-skiavk,-and-cuttlefish-to-ci.html
- Problema noto RADV: issue Mesa 10177 (Android 14 vuole `VK_EXT_swapchain_maintenance1`, RADV la espone solo con `RADV_USE_WSI_PLATFORM`). Nel codice android17-release l'estensione e' ancora dentro `#ifdef RADV_USE_WSI_PLATFORM`; stato dell'issue non verificabile. [V parziale] .../src/amd/vulkan/radv_physical_device.c

### 3. Scelta del driver Vulkan
- Loader `libvulkan` (`driver.cpp`): chiavi `ro.hardware.vulkan` poi `ro.board.platform`; nome `vulkan.<valore>.so`; un solo driver (`HWVULKAN_DEVICE_0`); `ro.vulkan.apex` per caricare da APEX; ripiego = driver stub. [V] AGS/frameworks/native/+/refs/heads/android17-release/vulkan/libvulkan/driver.cpp; https://source.android.com/docs/core/graphics/implement-vulkan
- `hw_get_module` cerca `/odm|/vendor|/system/lib64/hw/<id>.<variante>.so`, varianti `ro.hardware.<id>`, `ro.hardware`, `ro.product.board`, `ro.board.platform`, `ro.arch`, poi `default`. [V] AGS/hardware/libhardware/+/refs/heads/android17-release/hardware.c (il loader Vulkan usa pero' solo le due chiavi sopra).
- Android 16+: Vulkan 1.4 obbligatorio per nuovi dispositivi (CDD, utile come riferimento). [V] source.android.com/docs/core/graphics/implement-vulkan. Android 17: pagina non lo dice.
- Precedenti di impostazione precoce: Cuttlefish `init.vendor.rc` in `on early-init` imposta `ro.hardware.egl/gralloc/vulkan/hwcomposer` da `ro.boot.hardware.*`; goldfish "Set egl property on early-init". [V]
- Un solo ICD "mesa" con piu' driver: NON esiste in Android (un solo `vulkan.<nome>.so`). Strada pulita e generica = tre `.so` + proprieta' scelta all'avvio [D]. Alternativa scartata: HAL shim che fa dlopen dei driver (codice nostro da mantenere).
- Dove sta `HAL_MODULE_INFO_SYM` in Mesa: non trovato in `anv_android.c` / `radv_android.c` [da verificare nei sorgenti].

### 4. Buffer e composizione
- minigbm AOSP (`external/minigbm`, android17-release): `cros_gralloc/aidl` = `android.hardware.graphics.allocator-service.minigbm` (allocator V3-ndk, 26 mar 2026), `cros_gralloc/mapper_stablec` = `mapper.minigbm` (VINTF mapper 5.0 istanza `minigbm`), anche `gralloc4`, `gralloc0`. Licenza BSD (Chromium OS). [V] .../cros_gralloc/aidl/Android.bp, mapper_stablec/mapper.minigbm.xml. Interfacce AOSP: allocator congelato fino a V3, composer3 fino a V5, mapper stable-c v5. [V] AGS/hardware/interfaces
- Backend scelto a runtime dal nome del driver DRM (`drmGetVersion`), con `DRV_*` a compile time: Intel `DRV_I915`/`DRV_XE` solo nel modulo `libminigbm_gralloc_intel` (x86/x86_64); `libminigbm_gralloc` generico non ha DRV_AMDGPU. Nessun ripiego se il nome non e' in lista (`drv_create` fallisce). [V] drv.c, Android.bp
- Backend "dumb" (solo lineare) presenti: evdi, komeda, marvell, meson, nouveau, radeon (vecchio), sun4i-drm, synaptics, udl, vkms. NON presenti: amdgpu (solo con DRV_AMDGPU + `dri.c`, che carica un driver DRI Mesa), simpledrm, bochs, virtio_gpu come dumb. [V] dumb_driver.c, dri.c => servono patch minigbm di una riga (`INIT_DUMB_DRIVER(simpledrm)` ecc.) e un modulo con tutte le `DRV_*` [D].
- Mesa lato client usa `u_gralloc` con imapper5; ANV legge tiling/modificatori dal gralloc. [V]
- drm_hwcomposer (`external/drm_hwcomposer`, android17-release, 27 mar 2026): servizio `android.hardware.composer.hwc3-service.drm` (composer3-V5-ndk), APEX `com.android.hardware.graphics.composer.drm_hwcomposer`, Apache 2.0, upstream su gitlab.freedesktop.org/drm-hwcomposer. Usa buffer DUMB per il modeset (commit). [V] .../Android.bp
- Richiede KMS atomico: i915, amdgpu, nouveau, simpledrm, virtio-gpu lo hanno [D]. Storico Android-x86 2017: "la maggior parte delle GPU x86 non puo' lavorare con drm_hwcomposer per mancanza di atomic" (obsoleto). Collabora usa drm_hwcomposer + ANGLE + Venus in Cuttlefish per la CI. [V]
- Combinazioni con kernel mainline: GloDroid (RPi4, PinePhone: Mesa + minigbm/gbm_gralloc + drm_hwcomposer, kernel quasi mainline) [D, repo non letto]; Mesa CI (virtio-gpu, drm_hwcomposer). Per x86 nessun progetto pubblico con la catena completa trovato.

### 5. Ripiego software
- lavapipe: modulo `vulkan.lvp` in AOSP, proprieta' `ro.hardware.vulkan=lvp`; guida Mesa aggiunge `ro.hardware.egl=lp`, `mesa.libgl.always.software=true`, `ro.gfx.angle.supported=false` (per GLES nativo llvmpipe, non per ANGLE), `ro.vendor.hwcomposer.mode=client`. [V] docs.mesa3d.org/android.html. Richiede LLVM (Android.bp dice LLVM 16, da ricontrollare).
- SwiftShader: `external/swiftshader` ramo android17-release esiste (20 mar 2026), ancora il ripiego di Cuttlefish; nome modulo Vulkan non confermato (storico `vulkan.pastel`, [D]). Licenza Apache 2.0. [V esistenza]
- Scelta: lavapipe (Mesa unico, stessa base di ANV/RADV, sviluppo attivo per Android) con SwiftShader come seconda riserva [D].
- Visualizzazione senza driver Vulkan: kernel `simpledrm` (usa il framebuffer EFI) + drm_hwcomposer + minigbm con backend dumb simpledrm (patch) + composizione client. Nessuna fonte che lo provi: [D, da provare per primo in QEMU con `-vga std`].

### 6. Video (cenno)
Solo decodifica software: Codec2 in `frameworks/av/media/codec2/components` (avc, hevc, vpx, aom, dav1d, mpeg2, ...). [V] Mattoni VA-API in AOSP: `external/libva`, `external/rust/cros-libva`, `system/cros-codecs`; nessun componente Codec2-VA-API pronto trovato. [V parziale] Decisione: si parte con software; VA-API dopo.

### 7. Prova in QEMU
- Venus: `-device virtio-gpu-gl,hostmem=4G,blob=true,venus=true -display sdl,gl=on` (docs Mesa) / hostmem=8G (docs QEMU); host virglrenderer >= 1.0.0, host Linux >= 6.13, guest Linux >= 5.16, Mesa >= 24.2. Su Android: provato solo nella CI Mesa, non in Cuttlefish upstream; il renderer host richiede Vulkan 1.1 + `VK_EXT_external_memory_dma_buf`, `VK_EXT_image_drm_format_modifier`, `VK_EXT_queue_family_foreign`. [V] https://www.qemu.org/docs/master/system/devices/virtio/virtio-gpu.html, https://docs.mesa3d.org/drivers/venus.html
- Driver guest: `-Dvulkan-drivers=virtio` (`libvulkan_virtio`, `vn_android.c`). [V meson.options, D resa]
- gfxstream in QEMU: `virtio-gpu-rutabaga` con capset `x-gfxstream-gles`/`x-gfxstream-composer` per guest Android, sperimentale; catena diversa (gralloc/HWC ranchu): non adatto come scheda "generica". [V]
- Passthrough RX 6800: prova reale di RADV (host con vfio-pci). DRM native context AMDGPU: host kernel 6.13+, virglrenderer 1.1+, guest kernel 6.14+, Mesa 25+ (opzione futura). [V]
- Ordine di prova: (1) `-vga std`/simpledrm = ripiego software; (2) virtio-gpu + Venus = scheda generica; (3) RX 6800 passthrough = RADV; (4) Intel Alder Lake-N su hardware = ANV. NVK: nessuna prova prevista in QEMU senza GPU Nvidia.

## Da verificare sui sorgenti scaricati
- Sull'albero AOSP android17-release: `grep -rn "HAL_MODULE_INFO_SYM" external/mesa3d/src` (dove Mesa espone l'HAL Vulkan e quale nome di libreria si aspetta); `grep -rn "RADV_USE_WSI_PLATFORM" external/mesa3d/src/amd/vulkan/meson.build`; `grep -rn "rust" external/mesa3d/meson.build external/mesa3d/src/intel external/mesa3d/src/amd` (Rust richiesto da ANV/RADV?).
- `external/mesa3d/src/nouveau/**/Android.bp` (esiste?), `ls external/mesa3d/src/*/vulkan/Android.bp`.
- `external/mesa3d/src/util/u_gralloc/u_gralloc.c`: ordine dei backend (imapper5 prima di fallback?).
- `external/minigbm/drv.c` e `virtgpu*.c`: nome driver `virtio_gpu`, `simpledrm`; `dumb_driver.c` per aggiungere `INIT_DUMB_DRIVER(amdgpu|simpledrm|bochs)`; `Android.bp` per un modulo con `-DDRV_I915 -DDRV_XE`.
- Mapper/allocator: `external/minigbm/cros_gralloc/mapper_stablec/Android.bp` linka `allocator-V2-ndk` mentre il servizio `allocator-V3-ndk`: controllare coerenza e VINTF `device/*/manifest`.
- `frameworks/native/opengl/libs/EGL/Loader.cpp` e `frameworks/native/libs/graphicsenv/GraphicsEnv.cpp`: funzione `shouldUseSystemAngle`, proprieta' `ro.gfx.angle.supported`, `persist.graphics.egl`.
- `frameworks/native/services/surfaceflinger`: valore di `PROPERTY_DEBUG_RENDERENGINE_BACKEND`, flag `vulkan_renderengine`; `frameworks/base/libs/hwui`: `HWUIProperties.sysprop` (`ro.hwui.use_vulkan`).
- `build/make/target/product/*angle*.mk`, `external/angle/Android.bp` (`angle_in_vendor`, `angle_android_dma_buf`), `device/google/cuttlefish/shared/**` (come attiva ANGLE e `ro.hardware.*`).
- `external/swiftshader` Android.bp: nome modulo Vulkan e dipendenza LLVM/Subzero.
- `external/drm_hwcomposer/hwc3/` e `bufferinfo/`: dipendenza da `IMapper4` metadata (`-DUSE_IMAPPER4_METADATA_API`) con il mapper stable-c v5 di minigbm.

## Rischi
- Alto: nessun Android.bp per ANV/RADV/NVK in AOSP; build fuori albero con NDK (libc++ da allineare: il progetto h3c modifica l'ABI libc++), da mantenere a ogni rilascio di Mesa.
- Alto: nessuna fonte che provi ANV/RADV con Android 17 e CTS su x86 (solo prove di terzi su Android 15/16, una sola scheda); RADV con `swapchain_maintenance1` su Android.
- Alto: kernel mainline: Android 16 si aspetta Android Common Kernel e ashmem (fonte redroid); tema di un'altra analisi ma blocca ogni prova.
- Medio: minigbm AOSP non copre amdgpu/simpledrm/nouveau senza patch; backend lineare puo' perdere prestazioni (DCC/tiling) su AMD.
- Medio: NVK: Rust (rustc x86_64-linux-android, mesa_clc); firmware nouveau/GSP e firmware amdgpu/i915 sono blob proprietari di linux-firmware [D, non verificato qui]: serve decisione esplicita (regola del progetto "niente componenti proprietari").
- Medio: ANGLE come unico GLES non e' documentato come configurazione supportata su dispositivi non-Google; HWUI/RenderEngine su skiavk con Mesa provati solo su Turnip.
- Medio: Venus su Android funziona solo nel ramo CI Mesa; QEMU richiede host 6.13+ e virglrenderer 1.0+ (controllare il server).
- Basso: licenze: Mesa MIT, minigbm BSD, drm_hwcomposer Apache 2.0, ANGLE BSD, SwiftShader Apache 2.0, LLVM Apache 2.0 con eccezioni (lavapipe) [V per file LICENSE/MODULE_LICENSE_MIT presenti, D per le altre].
- Basso: `main` di external/mesa3d mostrato come vecchio (24.2): usare `android17-release`.
