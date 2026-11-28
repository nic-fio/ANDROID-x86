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
| `sepolicy/` | regole SELinux del servizio, proprieta', nodi DRM, gralloc e hwc |
| `frammento-prodotto.mk`, `frammento-board.mk` | pacchetti e proprieta' (PRODUCT_*), valore Soong di minigbm (board) |
| `patch/`, `applica-patch.sh` | due patch a `external/minigbm`, applicate in modo idempotente (`--stato`, `--elenco`, `--togli`) |
| `prove/prova-scelta.sh` | prova del servizio con finte cartelle sysfs |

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
Proprieta' scritte: `vendor.chuwi.gpu.{vulkan,card,motivo,pronto}`; init le copia in
`ro.hardware.vulkan` e `vendor.hwc.drm.device`.

Uscita di sicurezza: `androidboot.hardware.vulkan=<intel|radeon|nouveau|pastel>` sulla riga di
comando del kernel (come goldfish/Cuttlefish) forza il driver; la scheda resta quella scelta.

Limite noto: si riconosce il produttore, non il modello. Una scheda di un produttore noto ma troppo
vecchia per il driver Mesa (es. Intel precedente alla 9a generazione, Nvidia anteriore a Kepler)
non e' distinguibile da sysfs: il driver parte e non trova dispositivi. Rimedio futuro: elenco
di identificativi di modello nel servizio, o prova di `vkEnumeratePhysicalDevices`.

## Come si rifa tutto sul server

    ./compila-mesa.sh            # tutte le fasi, in background; --stato per seguirlo
    ./applica-patch.sh           # patch a external/minigbm (una volta)
    prove/prova-scelta.sh        # prova del servizio, senza Android

Le patch vanno applicate solo subito prima di una compilazione che le usa e tolte subito dopo
(`applica-patch.sh --togli`): nell'albero condiviso non devono restare. Gli `Android.bp` di
`scelta/` e `prebuilt/` restano nell'albero e devono sempre essere analizzabili.

poi copiare la cartella (compresa `prebuilt/`, esclusa dalla sincronizzazione `--delete`) in
`aosp/vendor/chuwiandroid/grafica/`.
