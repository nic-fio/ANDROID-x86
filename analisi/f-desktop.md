# Analisi 0.6f - Modalità desktop a finestre in AOSP

Data: 27 nov 2026. Rami letti: `android17-release` (tag `android-17.0.0_r1`, giu 2026) e `main`. Android 16 ha le stesse chiavi (da `DesktopModeStatus.java` di `main`).
Legenda: [V] verificato alla fonte (pagina letta), [D] dedotto, [N] non trovato. Le pagine sono su `android.googlesource.com` (AGS) e `source.android.com` (SAC).

## Domanda
Quanto è completa la modalità desktop (desktop windowing, freeform, connected displays) nei sorgenti AOSP e non solo nei Pixel? Come si accende, e che cosa si può scegliere all'avvio con un parametro del kernel? Come va con mouse e tastiera, quali alternative esistono, come cambia l'interfaccia con la densità?

## Risposta breve
- La modalità desktop è dentro AOSP (WMShell, SystemUI, Launcher3QuickStep con taskbar desktop) ed è molto più matura che in Android 15. Non è riservata ai Pixel: i Pixel usano gli stessi sorgenti con i flag attivi [V].
- Tre cose la accendono: risorse `config_*` (fisse alla compilazione, o tramite RRO), flag aconfig (fissi alla compilazione, scelti dalla release config) e proprietà `persist.wm.debug.*` / comando `wm` (a runtime).
- Un parametro `androidboot.xxx` diventa `ro.boot.xxx`, che init può leggere. Non esiste però un parametro del kernel che accenda il desktop: serve uno script init che traduca.
- Le risorse `config_*` non si possono cambiare da una proprietà, salvo con un RRO statico con `requiredSystemPropertyName` (confermato nei sorgenti, vedi verifica).
- CORREZIONE dopo la verifica: il passaggio automatico a finestre ESISTE in 17 (display windowing mode switching) e funziona con `aosp_current`; la scelta da menu non serve più.

## Verdetto proposto (definitivo, dopo la verifica sui sorgenti)
**Si fa così:** una sola immagine, release config `aosp_current` (non serve `trunk_staging`), senza voci di menu. Parte da tablet e passa da sola a finestre grazie al codice che già c'è in AOSP 17 (`DesktopDisplayModeController`), con una piccola patch per il mouse.
1. Prodotto: un RRO statico sul pacchetto `android` con `config_isDesktopModeSupported=true` e `config_canInternalDisplayHostDesktops=true` (compilazione, nessuna proprietà); file feature `android.software.freeform_window_management.xml` (non installato di default); Launcher3QuickStep (già in `handheld_system_ext.mk`).
2. Patch di 3 righe in `DesktopDisplayModeController.kt` (`hasAnyTouchpadDevice`): accettare anche `SOURCE_MOUSE`, perché di serie un mouse semplice NON fa scattare il desktop (vedi verifica, punto 3).
3. Opzionale, solo come uscita di sicurezza: `androidboot.chuwi_mode=desktop` -> `ro.boot.chuwi_mode` -> init imposta `persist.wm.debug.force_desktop_first_on_default_display_for_testing=true` in `on load_persist_props_action`. Non è nel menu: serve solo se la patch non basta su un PC senza touchpad.
4. Densità: un solo valore fisso (`qemu.sf.lcd_density` o `ro.sf.lcd_density` in build.prop); vedi punto 5.
Ripiego se il desktop AOSP risultasse instabile: Taskbar di farmerbb (punto 4).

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
| feature `android.software.freeform_window_management` | solo permission XML (`config_freeformWindowManagement` NON esiste nell'albero 17) o `Settings.Global.enable_freeform_support` | compilazione |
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

## Rischi
- (corretto) Con `aosp_current` i flag desktop sono accesi in sola lettura: non serve `trunk_staging`; scegliere `trunk_staging` aggiungerebbe circa 136 flag in 5 pacchetti, tutti ancora in sviluppo.
- Ramo 17: `DesktopModeStatus` in dismissione, nomi e file si spostano a ogni release; il piano va riconfermato sul ramo scelto (17 o 16).
- Lo switch automatico è il comportamento voluto; rischio residuo: sfarfallio al ricollegarsi di una tastiera Bluetooth (ogni evento `onInputDeviceChanged` ricalcola la modalità).
- `persist.wm.debug.*` sono proprietà di debug e possono cambiare tra release; `wm set-display-windowing-mode` NON si usa (cambia il windowing mode del display in `DisplayWindowSettings`, un livello diverso da quello del Shell, e viene poi riscritto dal controller).
- Il Hi10 X1 ha poca RAM: SAC esclude i dispositivi `isLowRam` dal desktop; da controllare la soglia (RAM, `ro.config.low_ram`).
- Desktop interno su schermo piccolo: densità e dimensioni minime delle finestre vanno provate in QEMU e sul tablet.
- Fonti di mirror (e Foundation, OmniROM, GitHub) citate per il comportamento di `requiredSystemProperty`: non sono AOSP, da riconfermare nell'albero scaricato.

## Verifica sui sorgenti (2026-11-27)
Albero: `/media/CHUWI-ANDROID/aosp`, ramo `android17-release` (abbr. `fb`=`frameworks/base`, `WMS`=`fb/libs/WindowManager/Shell`). Sola lettura, nessuna build toccata.

**Punto 1 - flag con `aosp_current`: CONFERMATO acceso, SMENTITA la mia ipotesi "spento".**
- `aosp_current`=`cp2a` (`build/release/release_config_map.textproto:1-4`); catena `cp2a`->`mainline_2026_04`->`..._03`->`..._02`->`..._01`->`bp4a`->`bp3a`->`bp2a`->`bp1a`->`ap4a` (e `cp1a`->`bp4a`) (`build/release/release_configs/*.textproto`).
- `enable_desktop_windowing_mode`: ENABLED, READ_ONLY, in `build/release/aconfig/bp2a/com.android.window.flags/enable_desktop_windowing_mode_flag_values.textproto` (il mio controllo web guardava solo `cp1a`/`cp2a`, non le cartelle ereditate). Stesso stato (ENABLED, READ_ONLY) per: `enable_display_windowing_mode_switching`, `enable_projected_display_desktop_mode`, `enter_desktop_by_default_on_freeform_displays`, `enable_desktop_first_based_default_to_desktop_bugfix`, `enable_desktop_taskbar_on_freeform_displays` (tutti `bp4a`), `show_desktop_windowing_dev_option` (`ap4a`), `show_desktop_experience_dev_option` (`bp3a`), `enable_desktop_first_laptop_state_bugfix`, `disable_display_force_freeform_on_pc` (`cp2a`), `enable_display_content_mode_management` (`cp1a`, pacchetto `com.android.server.display.feature.flags`).
- Sola lettura = fissi alla compilazione: non modificabili a runtime con `aconfig`/`device_config`.
- `trunk_staging` (`release_configs/trunk_staging.textproto`): stessi flag ENABLED ma READ_WRITE, più circa 136 flag in più nei pacchetti `window.flags` (59), `launcher3` (17), `wm.shell` (7), `systemui` (49), `display` (4); fra questi `enable_desktop_mode_through_dev_option`, `enable_scalability_for_desktop_experience` (Launcher per PC), `enable_taskbar_pinning`, `taskbar_overflow`. Non necessari per far partire il desktop; conseguenza: build meno stabile.
- Il dev option oggi può solo forzare ON: `fb/core/java/android/window/DesktopModeFlags.java:174-178` (con `show_desktop_experience_dev_option` si legge solo `persist.wm.debug.desktop_experience_devopts`); il vecchio override OFF di `Settings.Global.override_desktop_mode_features` non è più usato. Quindi il desktop non si spegne a runtime con le impostazioni.

**Punto 2 - proprietà + `wm set-display-windowing-mode`: SMENTITO come meccanismo principale.**
- `wm set-display-windowing-mode` esiste (`fb/services/core/java/com/android/server/wm/WindowManagerShellCommand.java`, handler `runSetDisplayWindowingMode`) ma chiama `WindowManagerService.setWindowingMode` (`WindowManagerService.java:8086-8114`), che scrive `DisplayWindowSettings` (livello display). Lo stato "desktop-first" che usano Shell e Launcher è invece quello del TaskDisplayArea, impostato dal Shell (`WMS/src/.../desktopmode/desktopfirst/DesktopFirstUtils.kt:26-35`, `DesktopDisplayModeController.kt:211-213`). Non basta, e il controller lo può riscrivere.
- Il meccanismo giusto è il controller stesso. Per forzare desktop-first senza input: `DesktopDisplayModeController.kt:79-83` legge `persist.wm.debug.force_desktop_first_on_default_display_for_testing` (a ogni avvio di SystemUI), usata a `:241-247`. Il controller gira all'aggiunta del display (`DesktopDisplayEventHandler.kt:266-278`), quindi la proprietà basta all'avvio, senza `wm`.
- Per saltare i `config_*` esiste `persist.wm.debug.desktop_mode_enforce_device_restrictions=false` (`DesktopStateImpl.kt:41-42,95,108`; `DesktopModeHelper.java:36-37,89-91`; `DesktopExperienceFlags.java:153`): CONFERMATO che rende ogni display idoneo. Non serve se si imposta il config con un RRO.
- Freeform serve davvero: senza feature o `enable_freeform_support`, il windowing mode freeform è rifiutato (`TaskDisplayArea.java:1322`, `ActivityTaskManagerService.java:927-931`). Il file `frameworks/native/data/etc/android.software.freeform_window_management.xml` esiste ma nessun prodotto letto lo installa (grep in `build/make/target/product`, `device/generic/goldfish`, `device/google/cuttlefish`: nessun riferimento; `out/.../system/etc/permissions` senza freeform). `config_freeformWindowManagement` NON esiste (smentito il nome della documentazione).
- Proprietà impostate da init prima di `load_persist_props` vengono sovrascritte se `/data` ha un valore salvato (`system/core/init/property_service.cpp:1447-1462`); usare `on load_persist_props_action` (`system/core/rootdir/init.rc:720-730`), che precede `zygote-start` (`init.rc:543`). `androidboot.X` -> `ro.boot.X`: CONFERMATO (`property_service.cpp:1386-1400`).

**Punto 3 - passaggio automatico: ESISTE (come dedotto), con condizioni più strette.**
- (a) Codice: `WMS/src/com/android/wm/shell/desktopmode/desktopfirst/DesktopDisplayModeController.kt`. Ricalcola a ogni `onInputDeviceAdded/Changed/Removed` (`:85-98`), al cambio di stato del dispositivo (`:103-128`), al cambio utente (`:140-157`), all'aggiunta e rimozione di display (`DesktopDisplayEventHandler.kt:266-293,311`). Decisione: `canDesktopFirstModeBeEnabledOnDefaultDisplay` (`:240-288`) e `getTargetWindowingModeForDefaultDisplay` (`:293-299`): freeform (desktop-first) o fullscreen (touch-first) (`DesktopFirstUtils.kt:26-29`).
- (b) Condizioni esatte, tutte dopo il controllo di idoneità del display (`:249-254`):
  - schermo esterno collegato e idoneo, oppure estensione abilitata (`:263-265,301-318`); oppure
  - almeno un touchpad abilitato E almeno una tastiera fisica completa, non virtuale, abilitata (`:266-275,320-332`); oppure
  - stato del dispositivo "laptop" (cerniera aperta/chiusa/dock), solo con `enable_desktop_first_laptop_state_bugfix` (`:100-128,277-285`).
  - Un mouse semplice NON basta: si cerca `SOURCE_TOUCHPAD` (`:323`); il touchpad dichiara `MOUSE|TOUCHPAD` (`frameworks/native/services/inputflinger/reader/mapper/TouchpadInputMapper.cpp:320`), un mouse comune solo `MOUSE` [D, non letto `CursorInputMapper`]. Una tastiera Bluetooth sola non basta.
- (c) Per il display interno servono: `config_isDesktopModeSupported=true` e `config_canInternalDisplayHostDesktops=true` (`DesktopStateImpl.kt:47-51,106-112`; default `false` in `fb/core/res/res/values/config.xml:7757-7760`), flag `enable_display_windowing_mode_switching` (`DesktopExperienceFlags.java:95`, `DesktopDisplayModeController.kt:171-172`, già acceso), freeform come sopra. Per un tablet o un PC non cambia niente: conta solo il display.
- (d) Funziona con `aosp_current`: tutti i flag necessari sono ENABLED/READ_ONLY (punto 1).
- (e) PC senza tocco che parte già con tastiera e mouse: il controller gira all'aggiunta del display (`DesktopDisplayEventHandler.kt:277`) e vede i dispositivi già presenti. Con tastiera + touchpad parte a finestre. Con tastiera + mouse (senza touchpad) parte a tutto schermo: di serie ricade nel caso "tablet". `FEATURE_PC` non aiuta: `disable_display_force_freeform_on_pc` è ENABLED, quindi il display non nasce più freeform (`DisplayWindowSettings.java:159-161`). Soluzioni, dalla più semplice: patch di 3 righe che conta anche `SOURCE_MOUSE` in `hasAnyTouchpadDevice` (`:320-325`); oppure la proprietà di forzatura per i PC (si può dare come parametro kernel).
- Distacco: a ogni rimozione o cambio di dispositivo si ricalcola (`:95-97`); senza più touchpad+tastiera il target torna fullscreen e il display passa a touch-first subito, senza ritardo. Le finestre freeform già aperte restano nella scrivania ("con multi-desks il windowing mode del display non cambia i task freeform", commento `:218-220`) [D, comportamento da provare in QEMU].
- Per un "tablet che resta tablet con tastiera Bluetooth" basta non avere un touchpad con quella tastiera (tastiera sola non scatta); nel mix tastiera+touchpad Bluetooth scatta di proposito.

**Altri punti**
- `requiredSystemPropertyName` negli RRO: CONFERMATO. Il pacchetto overlay viene scartato se la proprietà non ha il valore (`fb/core/java/android/content/pm/parsing/ApkLiteParseUtils.java:802-809`, `FrameworkParsingPackageUtils.java:202-230`; più nomi separati da virgola). Non serve più nel piano.
- `isTaskbarEnabled`: CONFERMATO banale: solo `SYSUI_STATE_NAVIGATION_BAR_DISABLED` non attivo (`packages/apps/Launcher3/quickstep/src/com/android/launcher3/taskbar/PerDisplayTaskbarResource.kt:116-120`). Presenza: `isLargeScreen` (`src/.../deviceprofile/DeviceProperties.kt:93-95`). Non esiste un `enable_taskbar` qui.
- Soglie dp: CONFERMATE. `MIN_TABLET_WIDTH=600` (`src/.../util/window/WindowManagerProxy.java:75`), ma `:167` usa `>` 600 e `:316` usa `>=`; `LauncherDisplayInfo.kt:145-148` considera "grande" anche lo schermo esterno e `FEATURE_PC` (solo con `enable_scalability_for_desktop_experience`, acceso solo in `trunk_staging`, `DisplayInfoContainer.kt:37-39`). SystemUI/WMShell: `WindowManager.LARGE_SCREEN_SMALLEST_SCREEN_WIDTH_DP=600` (`fb/core/java/android/view/WindowManager.java:869`). Consiglio: restare chiaramente sopra 600 dp.
- Densità: CONFERMATA la precedenza `qemu.sf.lcd_density` > `ro.sf.lcd_density` > 160 (`fb/core/java/android/util/DisplayMetrics.java:508-514`), e in SurfaceFlinger `frameworks/native/services/surfaceflinger/SurfaceFlinger.cpp:480-482,1237-1241`. La densità dello schermo interno viene da SurfaceFlinger (`LocalDisplayAdapter.java:587-598`, `:802`), letta al suo avvio: va impostata prima (`on early-init`) o in build.prop. `ro.sf.lcd_density` è scrivibile una volta sola: per cambiarla da init serve la `qemu.` oppure non definirla in build.prop. Non determinato: se esiste una scelta per modalità senza riavvio (`wm density` riavvia le app).
- Taskbar desktop per display idonei: `TaskbarManagerImpl.java` + `enable_desktop_taskbar_on_freeform_displays` (acceso); non provato su schermo reale.
- Launcher3QuickStep: CORREZIONE, è in `build/make/target/product/handheld_system_ext.mk` ed è già in `out/.../system_ext/priv-app/`; il mio "non incluso" era sbagliato.
