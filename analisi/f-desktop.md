# Analisi 0.6f - Modalità desktop a finestre in AOSP

Data: 27 nov 2026. Rami letti: `android17-release` (tag `android-17.0.0_r1`, giu 2026) e `main`. Android 16 ha le stesse chiavi (da `DesktopModeStatus.java` di `main`).
Legenda: [V] verificato alla fonte (pagina letta), [D] dedotto, [N] non trovato. Le pagine sono su `android.googlesource.com` (AGS) e `source.android.com` (SAC).

## Domanda
Quanto è completa la modalità desktop (desktop windowing, freeform, connected displays) nei sorgenti AOSP e non solo nei Pixel? Come si accende, e che cosa si può scegliere all'avvio con un parametro del kernel? Come va con mouse e tastiera, quali alternative esistono, come cambia l'interfaccia con la densità?

## Risposta breve
- La modalità desktop è dentro AOSP (WMShell, SystemUI, Launcher3QuickStep con taskbar desktop) ed è molto più matura che in Android 15. Non è riservata ai Pixel: i Pixel usano gli stessi sorgenti con i flag attivi [V].
- Tre cose la accendono: risorse `config_*` (fisse alla compilazione, o tramite RRO), flag aconfig (fissi alla compilazione, scelti dalla release config) e proprietà `persist.wm.debug.*` / comando `wm` (a runtime).
- Un parametro `androidboot.xxx` diventa `ro.boot.xxx`, che init può leggere. Non esiste però un parametro del kernel che accenda il desktop: serve uno script init che traduca.
- Le risorse `config_*` non si possono cambiare da una proprietà, salvo con un RRO statico con `requiredSystemPropertyName` [V in un esempio reale, comportamento attuale D].

## Verdetto proposto
**Si fa così:** immagine unica con desktop windowing sempre abilitato (config e flag fissi alla compilazione, come "tablet con estensione desktop" della tabella SAC) e modalità scelta all'avvio dal display windowing mode.

Meccanismo:
1. Compilazione: `config_isDesktopModeSupported=true`, `config_canInternalDisplayHostDesktops=true`, `config_enterDesktopByDefaultOnFreeformDisplay=false`, `config_freeformWindowManagement=true` e `config_supportsMultiWindow=true`, tutto in un RRO statico o nel `config.xml` del prodotto. Release config `trunk_staging` (o valori copiati da lì), con Launcher3QuickStep nel prodotto.
2. Kernel: parametro `androidboot.chuwi_mode=tablet|desktop` (nome da scegliere), che diventa `ro.boot.chuwi_mode`.
3. Init, un file `.rc` della distro:
   - `on early-init && property:ro.boot.chuwi_mode=desktop`: `setprop persist.wm.debug.enter_desktop_by_default_on_freeform_display true` (gestisce la modalità desktop-first) e la densità `setprop qemu.sf.lcd_density 160` (valore da provare, vedi punto 5).
   - `on property:sys.boot_completed=1 && property:ro.boot.chuwi_mode=desktop`: `exec_background -- /system/bin/wm set-display-windowing-mode -d 0 5` (5 = freeform).
   - In modalità `tablet` non si fa niente: resta touch-first, tutto schermo (default dei tablet, SAC).
4. Piano B se (3) non basta: stessa immagine, ma RRO statici distinti per modalità con `requiredSystemPropertyName="ro.boot.chuwi_mode"` (esempio reale: `device/google/raviole`, `SettingsOverlayGR1YH`). Attenzione: il parametro è letto solo al caricamento dei pacchetti, e va provato che `OverlayConfig` lo accetti nel nostro `partition/overlay/config/config.xml`.
Ripiego se il desktop AOSP risultasse instabile: vedi punto 4 (Taskbar di farmerbb).

## Dettagli per punto

### 1. Stato nei sorgenti
- SAC "Desktop windowing" elenca barra delle applicazioni migliorata, intestazioni, finestre ridimensionabili, modalità desktop-first / touch-first per display (Android 17: `Display.canHostTasks`, `WindowManager.isEligibleForDesktopMode`). [V] https://source.android.com/docs/core/display/desktop-windowing
- SAC "Support multi-window": tabella config per tipo di dispositivo. "Tablet che estende su display": `config_isDesktopModeSupported=true`, `config_canInternalDisplayHostDesktops=true`, `config_enterDesktopByDefaultOnFreeformDisplay=false`; desktop-first su schermo grande: tutti e tre `true`. Condizioni: schermo almeno 600 dp, non `isLowRam`. [V] https://source.android.com/docs/core/display/multi-window
- Codice: Launcher3QuickStep contiene taskbar (`TaskbarManagerImpl.java`, `TaskbarDesktopModeController.kt`, `TaskbarPinningController.kt`, `OverflownApps*`) [V] https://android.googlesource.com/platform/packages/apps/Launcher3/+/refs/heads/android17-release/quickstep/src/com/android/launcher3/taskbar/
- WMShell: `libs/WindowManager/Shell/shared/src/.../shared/desktopmode/` con `DesktopState(Impl).kt`, `DesktopConfig(Impl).kt`; `DesktopModeStatus.java` è `@Deprecated(forRemoval)` in 17 [V] .../android17-release/libs/WindowManager/Shell/shared/src/com/android/wm/shell/shared/desktopmode/
- Flag: `core/java/android/window/flags/lse_desktop_experience.aconfig` (decine di flag, namespace `lse_desktop_experience`; quasi nessuno `is_fixed_read_only`, quindi riscrivibili a runtime) [V, ramo `main`, numero esatto non rilevante].
- Valori dei flag: in 17 le dichiarazioni non hanno `state`; il valore sta in `build/release/aconfig/<release>/com.android.window.flags/*_flag_values.textproto`.
  - `trunk_staging`: `enable_desktop_windowing_mode` = ENABLED, `enter_desktop_by_default_on_freeform_displays` = ENABLED, `enable_desktop_first_based_default_to_desktop_bugfix` = ENABLED, tutti READ_WRITE [V].
  - `cp2a` (= alias `aosp_current`, [V] `release_config_map.textproto`): la sua cartella ha 113 file e NESSUNO per `enable_desktop_windowing_mode`, `enable_desktop_mode_through_dev_option` o `show_desktop_experience_dev_option`; anche `cp1a` e `bp4a` no [V]. Dedotto: con `aosp_current` quei flag restano al default (spenti). Quindi il desktop "gratis" arriva con `trunk_staging`; con `aosp_current` o `android16-release` va impostato a mano. [D, da verificare con `aconfig dump` dopo la build]
- Non c'è nulla di esclusivo Pixel nelle classi lette; i flag `com.google.android.desktop.*` e `vendor.google.desktop.*` sono di Google e fuori da AOSP [V elenco, contenuto N].
- Taskbar: compare solo se `taskbarConfiguration.isTaskbarPresent()` e `resource.isTaskbarEnabled()` [V `TaskbarManagerImpl.java`]; il corpo di `isTaskbarEnabled` e dell'eventuale "enable_taskbar" non è stato letto [N]. Un progetto ROM terzo riporta "ROM sets enable_taskbar=0" (https://github.com/ashfall-rom/ashfall/issues/131, fonte secondaria, nota: il progetto poi ha tolto il desktop interno).

### 2. Come si accende
Chiavi lette in `DesktopModeStatus.java`(main) e `DesktopStateImpl.kt`(17) [V]:
| Chiave | Tipo | Fissa o runtime |
|---|---|---|
| `config_isDesktopModeSupported` | risorsa bool | compilazione / RRO |
| `config_canInternalDisplayHostDesktops` | risorsa bool | compilazione / RRO |
| `config_enterDesktopByDefaultOnFreeformDisplay` | risorsa bool | compilazione / RRO |
| `config_isDesktopModeDevOptionSupported` | risorsa bool | compilazione / RRO |
| `config_maxDesktopWindowingActiveTasks`, `...Desks` | risorse int | compilazione, ma c'è la proprietà sotto |
| `persist.wm.debug.desktop_mode_enforce_device_restrictions` (default true) | proprietà | runtime: se `false`, `isDeviceEligibleForDesktopMode` torna `true` senza leggere i `config_*` |
| `persist.wm.debug.enter_desktop_by_default_on_freeform_display` | proprietà | runtime (letta all'avvio della classe) |
| `persist.wm.debug.desktop_max_task_limit`, `..._max_desk_limit` | proprietà | runtime |
| `persist.wm.debug.desktop_mode_density_enabled` / `..._density` (default 284, ammessi 100-1000) | proprietà | runtime, vedi punto 5 |
| `persist.wm.debug.desktop_use_rounded_corners`, `..._shadows`, `desktop_veiled_resizing` | proprietà | runtime, estetica |
| `Settings.Global.override_desktop_mode_features` (`DEVELOPMENT_OVERRIDE_DESKTOP_MODE_FEATURES`) | setting | runtime, ma solo se il flag `show_desktop_windowing_dev_option` è attivo; letto una volta e messo in cache fino al riavvio [V `DesktopModeFlags.java`] |
| `Settings.Global.enable_freeform_support`, `force_desktop_mode_on_external_displays` | setting | runtime; `WindowManagerService` li legge, il secondo viene azzerato se `isDesktopExperienceDevOptionSupported` [V] |
| feature `android.software.freeform_window_management` | permission XML o `config_freeformWindowManagement` | compilazione [V SAC] |
| feature `android.hardware.type.pc` | permission XML | compilazione: se presente e c'è freeform, il display nasce in freeform (`DisplayWindowSettings.getWindowingModeLocked`, salvo `disable_display_force_freeform_on_pc`) [V] |
Percorso minimo per forzare l'accensione a runtime (da userdebug): `setprop persist.wm.debug.desktop_mode_enforce_device_restrictions false`, poi comunque serve il flag `enable_desktop_windowing_mode` (o il dev option). Il flag non si imposta da riga di comando kernel.
- `canEnterDesktopMode` (17) = (idoneo e (`ENABLE_PROJECTED_DISPLAY_DESKTOP_MODE` o `canInternalDisplayHostDesktops`)) e `ENABLE_DESKTOP_WINDOWING_MODE`, oppure forzato dal dev option [V].
- Da riga di comando kernel: `androidboot.X=Y` -> `ro.boot.X` [D, noto; SAC bootconfig lo dà per scontato ma non lo spiega]. `on property:ro.boot.X=Y && property:sys.boot_completed=1` è sintassi valida (README init: trigger multipli con `&&`) [V https://android.googlesource.com/platform/system/core/+/refs/heads/android17-release/init/README.md]. `import /init.${ro.boot.X}.rc` ha precedenti con `${ro.hardware}` [V], quindi con `ro.boot.X` [D].
- `persist.*` impostata da init prima di `load_persist_props` può essere sovrascritta da `/data` se esiste un valore salvato [D]: in live conviene usare proprietà senza `persist.` dove esiste scelta (per ora le chiavi desktop lette sono solo `persist.wm.debug.*`: vanno impostate DOPO il montaggio di `/data`, per esempio in `on post-fs-data`/`on property:sys.boot_completed=1`, e comunque prima che SystemUI le legga: da provare).
- RRO e proprietà: il manifest `<overlay>` ha `requiredSystemPropertyName/Value`; esempio reale con `ro.boot.hardware.sku` e `isStatic=true` [V https://android.googlesource.com/device/google/raviole/+/2433315/oriole/overlay_packages/SettingsOverlayGR1YH/AndroidManifest.xml]. Il controllo avviene in `ParsingPackageUtils` ("Skipping target and overlay pair") [V solo da commit di mirror, N sul codice 17]. Con `partition/overlay/config/config.xml` presente, `isStatic` e `priority` NON hanno effetto [V SAC https://source.android.com/docs/core/runtime/rros]: o niente `config.xml` (allora vale `isStatic`, [V `OverlayConfig.java`]), o si elenca l'overlay come `enabled`. Un RRO mutabile si può accendere con `cmd overlay enable`, ma dopo l'avvio e senza riavviare SystemUI non vale: sconsigliato.

### 3. Mouse e tastiera
- `desktop-first`: finestre freeform di default, taskbar sempre desktop, trascinare al bordo alto massimizza. Un display passa a desktop-first quando tastiera e mouse/touchpad sono entrambi collegati e attivi [V SAC desktop-windowing]. Questo può cambiare modalità da solo anche in "tablet": va deciso se lo si vuole.
- Scorciatoie [V https://developer.android.com/develop/adaptive-apps/guides/support-desktop-windowing]: `Meta+Ctrl+Giù` entra nel desktop, `Meta+H` esce; maniglia/menu con clic. Flag `enable_task_resizing_keyboard_shortcuts`, `enable_move_to_next_display_shortcut`, `enable_tile_resizing` (affiancamento), `enable_windowing_edge_drag_resize` (ridimensionare dal bordo) [V nome nel file aconfig di `main`; stato nel nostro ramo da controllare].
- Puntatore, clic destro = Indietro nelle app, hover, ecc.: comportamento standard del framework di input [D, non verificato qui].
- Senza tocco: dal materiale letto tutto è raggiungibile con mouse, ma non è stato provato [D].

### 4. Alternative (solo ripiego)
- Taskbar di farmerbb: Apache-2.0, finestre freeform su Android 7+, modalità desktop su display esterno Android 10+; stato di manutenzione non chiaro (README senza release) [V https://github.com/farmerbb/Taskbar]. Non sostituisce intestazioni e snap del sistema: è solo launcher più avvio in freeform.
- Launcher3 senza QuickStep (`Launcher3`, `Launcher3Go`): niente taskbar desktop. Non consigliato [D].
- Fork Trebuchet/Lawnchair: non letti per licenza e stato [N]; Lawnchair è GPL (non verificato qui).
- Valutazione: il vero ripiego è la barra di Launcher3QuickStep con desktop AOSP; i launcher esterni coprono solo una parte.

### 5. Densità e modalità
- `DisplayMetrics.getDeviceDensity()` legge prima `qemu.sf.lcd_density`, poi `ro.sf.lcd_density`, poi 160 [V https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android17-release/core/java/android/util/DisplayMetrics.java]. `qemu.sf.lcd_density` non è `ro.`: init può impostarla in `early-init` leggendo `ro.boot.*` [D].
- `wm density N` salva il valore forzato in `Settings.Secure.DISPLAY_DENSITY_FORCED` (valore minimo 72) [V `WindowManagerShellCommand.java`, `DisplayWindowSettings.java`]. Riavvia le app: va fatto presto o evitato.
- Launcher3: tablet se la dimensione minima in dp è almeno 600 (`MIN_TABLET_WIDTH = 600`, `WindowManagerProxy`, `TouchInteractionService.isTablet`) [V da risultati di ricerca; ramo 17 non letto]. Taskbar solo su tablet. SAC: desktop windowing richiede almeno 600 dp.
- Esempio (calcoli miei, [D]): schermo 1920x1200. A 160 dpi sono 1920x1200 dp; a 240 dpi 1280x800 dp; a 320 dpi 960x600 dp (dimensione minima 600: al limite). Il progetto Ashfall ha scelto 320 dpi su 1920x1080, cioè 960x540 dp [V issue citata]. Sotto i 600 dp di dimensione minima il taskbar desktop scompare e il desktop non è ammesso: la densità è quindi il vero comando telefono/tablet/desktop per le app.
- `persist.wm.debug.desktop_mode_density_enabled=true` + `..._density` applica una densità solo alle finestre desktop (default 284) [V `DesktopConfigImpl.kt`].

## Da verificare sui sorgenti scaricati
- `grep -rn "canInternalDisplayHostDesktops\|config_isDesktopModeSupported" frameworks/base/core/res frameworks/base/libs/WindowManager/Shell/res` (valori e commenti di default; questa sessione non ha potuto leggere `config.xml`, 600 KB).
- `libs/WindowManager/Shell/shared/src/com/android/wm/shell/shared/desktopmode/DesktopStateImpl.kt`: ordine di lettura delle proprietà e se vengono lette una sola volta.
- `build/release/aconfig/*/com.android.window.flags/` e `com.android.launcher3/`: quali flag sono ENABLED in `aosp_current` e in `trunk_staging`; poi `aconfig dump` sul risultato.
- `services/core/java/com/android/server/wm/WindowManagerService.java`: `setWindowingMode`, controlli di permesso, e se serve `enable_display_windowing_mode_switching`.
- `packages/apps/Launcher3/quickstep/.../taskbar/PerDisplayTaskbarResource.kt` e `DeviceProfile`/`DisplayController`: da dove viene `isTaskbarEnabled` e se esiste un `enable_taskbar`.
- `frameworks/base/core/java/android/content/pm/parsing/ParsingPackageUtils.java`: gestione di `requiredSystemPropertyName`; `core/java/com/android/internal/content/om/OverlayConfigParser.java`.
- `frameworks/native/data/etc/android.hardware.type.pc.xml` e `android.software.freeform_window_management.xml`.
- `frameworks/base/libs/WindowManager/Shell/src/.../desktopmode/`: come si decide desktop-first (tastiera + mouse), cioè se il passaggio automatico si può spegnere.
- Prodotto: dove si inserisce `Launcher3QuickStep` (non è in `handheld_system.mk` né `handheld_product.mk`, [V]; compare nei `device/google/*`).

## Rischi
- Valori dei flag con `aosp_current` probabilmente spenti: senza `trunk_staging` il desktop non parte, e `trunk_staging` può includere altre funzioni instabili (D).
- Ramo 17: `DesktopModeStatus` in dismissione, nomi e file si spostano a ogni release; il piano va riconfermato sul ramo scelto (17 o 16).
- Switch automatico desktop-first con tastiera e mouse può contraddire la modalità "tablet" scelta al menu.
- `persist.wm.debug.*` e `wm set-display-windowing-mode` sono strumenti di debug: possono cambiare, `wm` a boot-completed fa un salto visibile (rilayout); `persist.*` può essere sovrascritta da `/data`.
- Il Hi10 X1 ha poca RAM: SAC esclude i dispositivi `isLowRam` dal desktop; da controllare la soglia (RAM, `ro.config.low_ram`).
- Desktop interno su schermo piccolo: densità e dimensioni minime delle finestre vanno provate in QEMU e sul tablet.
- Fonti di mirror (e Foundation, OmniROM, GitHub) citate per il comportamento di `requiredSystemProperty`: non sono AOSP, da riconfermare nell'albero scaricato.
