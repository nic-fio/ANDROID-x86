"""Chapter 7 — Changes to AOSP.

What it covers: the policy of touching AOSP as little as possible; how the patches in patch-aosp/ are applied
(applica-patch.sh); the catalogue of the 20 patches with the AOSP project each one touches and the reason; the
changes that need no patch (system overlays, aconfig values, sysconfig, product fragments); the AOSP components
that the image replaces; the defects found in third-party components; and how the patches are kept alive when
AOSP moves.

Sources (repository): patch-aosp/ (applica-patch.sh and the headers of every patch), device/overlay-sistema/,
device/overlay-wifi/, device/overlay-cattura/, device/overlay-impostazioni/, device/overlay-launcher/,
device/desktop/, device/app-base/, device/release/, device/sfondo-stile/, device/suoni/, device/pacchetti/,
device/raccolta.mk, analisi/difetti-di-terzi.md, PROBLEMI.md (CMP-12, CMP-24 and the cards quoted in the tables),
versioni.
"""
from build import arrow, box, c, fig, flow, h4, note, p, rif, sysf, table, term, text, tip, ul

# ── 7.1 Policy ───────────────────────────────────────────────────────────
S1 = p("The image is built from AOSP's own sources, on the branch <code>android17-release</code>, with the least "
       "possible change to them. There is a fixed order of preference for every need that the stock sources do not meet, "
       "and a patch is the last resort: a patch must be rebased every time AOSP moves, a product fragment never must.",
       lead=True) + \
    flow([("1. Configuration", "properties, product variables", "blue"),
          ("2. Overlay", "runtime resource overlay (RRO)", "blue"),
          ("3. Own component", "service, HAL, app next to AOSP", "navy"),
          ("4. Patch", "small, in patch-aosp/", "amber"),
          ("5. Fork", "not used", "grey")],
         "«FIG» — The order of preference for a change (a fork of an AOSP project is never made)") + \
    p("The project's principle is a system as pure and as close to AOSP as possible: nothing parallel to Android is "
      "added, and only what the hardware needs, or the product explicitly asks for, is added on top of it, preferring AOSP's "
      "own components. The result is the following balance (the numbers come from the tree of version 1.0):") + \
    table(["Kind of change", "Where it lives", "How many", "Cost when AOSP moves"], [
        ["Patches to AOSP sources", c("patch-aosp/"), "20 patches in 9 components, 42 distinct AOSP files in 9 projects "
         "(the table of " + rif("The AOSP patch catalogue") + ")", "Rebase by hand if the context changes"],
        ["System overlays (RRO)", c("device/overlay-sistema/") + ", " + c("device/overlay-wifi/") + ", ...", "6 overlay packages",
         "None, unless a resource is renamed"],
        ["Release configuration (aconfig)", c("device/release/"), "2 flag values", "Check that the flag still exists"],
        ["Product fragments", c("frammento-prodotto.mk") + " in each component", "one per component", "None"],
        ["Components of our own that replace AOSP ones", c("hal/") + ", " + c("app/"), "see " + rif("AOSP components that the image replaces"),
         "Their interfaces follow AOSP's (AIDL, VINTF)"],
        ["Patches to libcamera (not AOSP)", c("hal/libcamera/patch/"), "11 patches", "Rebased against the pinned libcamera tag only"],
    ], "«TAB» — How much of the image is a change to AOSP") + \
    note("each patch is also the answer to a catalogued problem (the code in the third column of the patch catalogue) and "
         "is recorded in " + c("analisi/difetti-di-terzi.md") + " when the cause is a defect of the original component. "
         "None has been proposed upstream yet: the project's decision is to annotate and report later.",
         "Why this is traceable.")

# ── 7.2 Applying patches ─────────────────────────────────────────────────
S2 = p("All patches live in " + c("patch-aosp/") + ", one folder per component and one file per patch, "
       "<i>NNNN-name</i><code class='sys'>.patch</code>, in <code>diff -u</code> format with <i>a/</i> and <i>b/</i> paths relative "
       "to the root of the AOSP tree and a descriptive header at the top of every file. " + c("patch-aosp/applica-patch.sh")
       + " applies them in order (component, then file name) with <code>patch -p1 -F0</code>: no fuzz is tolerated on the "
       "context lines, so a patch either applies exactly or it is reported.", lead=True) + \
    fig(
        box(20, 60, 150, 56, "patch-aosp/", "20 patch files", "dark")
        + box(210, 60, 170, 56, "applica-patch.sh", "idempotent", "blue")
        + box(420, 60, 190, 56, "AOSP tree", "aosp/ (shared)", "navy")
        + box(650, 60, 220, 56, "compila.sh", "starts only if all are in", "green")
        + arrow(172, 88, 208, 88) + arrow(382, 88, 418, 88) + arrow(612, 88, 648, 88)
        + box(210, 160, 170, 50, "Already applied?", "reverse dry run", "amber")
        + arrow(295, 118, 295, 158, "#d97706")
        + text(470, 150, "yes: skipped, no: patch -p1 -F0", 11, "#334155")
        + text(470, 190, "conflict: stop, exit 1, later ones untouched", 11, "#334155"),
        900, 230, "«FIG» — From the patch folder to a build: applying is repeatable and stops on a conflict") + \
    table(["Option", "Effect"], [
        [c("--aosp DIR"), "AOSP tree to work on (default: the build machine's tree)"],
        [c("--componente NAME"), "Only the patches of one folder of " + c("patch-aosp/")],
        [c("--stato"), "Prints, for each patch, <code>applicata</code>, <code>non-applicata</code> or <code>conflitto</code>"],
        [c("--verifica"), "Touches nothing; exit 0 only if <b>all</b> patches are applied. Used by the checks"],
        [c("--elenco"), "Lists the AOSP files each patch touches"],
        [c("--togli"), "Removes the applied patches, in reverse order"],
        ["<i>(no option)</i>", "Applies those not yet applied"],
    ], "«TAB» — Options of applica-patch.sh") + \
    ul([
        "<b>Idempotent.</b> A patch is recognised as already applied if it would apply <i>backwards</i> without errors; it is then "
        "skipped. A patch that neither applies nor reverses (the sources changed after a <code>repo sync</code>) makes the script stop "
        "with an error, without touching the following ones: a build never starts with half of the patches in.",
        "<b>Exit codes.</b> 0 done; 1 a patch does not apply, or not all are applied; 2 wrong usage.",
        "<b>Where it runs.</b> In front of every build command: <code>patch-aosp/applica-patch.sh &amp;&amp; compila.sh ...</code> "
        "(see " + rif("Building the image") + ").",
        "<b>The patches must never stay half-applied in the shared tree</b> when someone else builds a different product from the "
        "same AOSP checkout (CMP-12): <code>--togli</code> or <code>git checkout --</code> on the files that <code>--elenco</code> "
        "prints restores the original.",
    ]) + \
    term("$ patch-aosp/applica-patch.sh --stato\n$ patch-aosp/applica-patch.sh --componente tocco\n$ patch-aosp/applica-patch.sh --verifica; echo $?")

# ── 7.3 Patch catalogue ──────────────────────────────────────────────────
S3 = p("Twenty patches in nine components, listed here in the order they are applied. Each row gives the AOSP project "
       "(the repository inside the tree) that is touched, what is changed and the catalogued problem that required it. "
       "Detailed behaviour is in the chapter that owns the component (the last column).", lead=True) + \
    table(["Component", "Patch", "AOSP project touched", "What and why", "Problem", "See"], [
        "audio",
        ["audio", c("0001-hal-audio-ingresso-alsa-lettura-diretta.patch"), sysf("hardware/interfaces"), "Input is read straight from the ALSA "
         "device; start-up burst filter (<code class='sys'>InputOpenFilter.h</code>)", "AUD-16, AUD-08", rif("Audio: card choice, mixer, microphone, jack and USB")],
        ["audio", c("0002-hal-audio-ingresso-buffer-20ms.patch"), sysf("hardware/interfaces"), "Input buffers of 20 ms instead of 85 ms", "AUD-17", "same"],
        ["audio", c("0003-aaudio-legacy-registrazione-orario-dal-primo-blocco.patch"), sysf("frameworks/av"), "libaaudio legacy path: valid capture "
         "timestamp from the first block", "AUD-18", "same"],
        ["audio", c("0004-hal-audio-uscita-buffer-20ms.patch"), sysf("hardware/interfaces"), "Output buffers of 20 ms (Web Audio clock)", "AUD-19", "same"],
        ["audio", c("0005-hal-audio-scheda-alsa-scelta-all-avvio.patch"), sysf("hardware/interfaces"), "Sound card and PCM chosen from "
         + sysf("/proc/asound") + " at HAL start", "AUD-02", "same"],
        ["audio", c("0006-hal-audio-primary-dispositivi-esterni-analogici-jack.patch"), sysf("hardware/interfaces"), "Primary module accepts the "
         "analog headset as external device", "AUD-01", "same"],
        "desktop",
        ["desktop", c("0001-wmshell-finestre-mouse-modo-tablet.patch"), sysf("frameworks/base"), "WMShell: a plain mouse counts, tablet mode "
         "ignores internal devices, 1.5 s delay before leaving windows", "TOC-25, TOC-26", rif("Display density, panel orientation and touch")],
        "fotocamere",
        ["fotocamere", c("0001-external-camera-verso-dalle-informazioni-del-firmware.patch"), sysf("hardware/interfaces"), "External camera "
         "provider reports front/back of built-in USB cameras", "FOT-40, FOT-43", rif("USB webcams and camera feature flags")],
        "grafica",
        ["grafica", c("0001-minigbm-piattaforma-x86.patch"), sysf("external/minigbm"), "Builds minigbm for the <code>x86</code> platform",
         "GRA-21", rif("Graphics")],
        ["grafica", c("0002-minigbm-backend-lineari-amdgpu-schermo-di-base.patch"), sysf("external/minigbm"), "Linear backends for amdgpu and "
         "basic display drivers, generic dumb-buffer fallback, drop DRM master, cached GTT for software reads", "GRA-20, GRA-21", "same"],
        ["grafica", c("0003-drm_hwcomposer-piano-primario-senza-alfa.patch"), sysf("external/drm_hwcomposer"), "Client target on planes without "
         "ABGR8888 (virtio-gpu, bochs, simpledrm)", "GRA-22", "same"],
        ["grafica", c("0004-minigbm-nodo-della-scheda-scelta.patch"), sysf("external/minigbm"), "minigbm opens the card chosen by "
         "<code>vendor.chuwi.gpu.card</code>", "GRA-26", "same"],
        ["grafica", c("0005-drm_hwcomposer-retroilluminazione-non-blocca.patch"), sysf("external/drm_hwcomposer"), "A backlight write error no "
         "longer blocks composition", "GRA-24", "same"],
        "impostazioni",
        ["impostazioni", c("0001-settings-senza-system-updates.patch"), sysf("packages/apps/Settings"), "Removes the "
         "System updates row (an overlay cannot)", "APP-21", rif("Base apps, Settings and the package list")],
        "sospensione",
        ["sospensione", c("0001-suspend-senza-wakeup_reasons-niente-errori-ripetuti.patch"), sysf("system/hardware/interfaces"), "No repeated "
         "errors when <code>wakeup_reasons</code> does not exist", "SOS-07", rif("Suspend, wake-up sources and shutdown")],
        "tastiera",
        ["tastiera", c("0001-frameworks-esc-indietro.patch"), sysf("frameworks/base"), "Esc is no longer consumed by "
         "<code>KeyGestureController</code>, so Back through the key map works", "TOC-14, TOC-23", rif("Keyboard: Esc, on-screen keyboard and convertibles")],
        "tocco",
        ["tocco", c("0001-inputflinger-tocco-segue-orientamento-di-installazione.patch"), sysf("frameworks/native"), "Touch follows the panel's "
         "install orientation (<code>DisplayViewport.installOrientation</code>)", "TOC-16", rif("Display density, panel orientation and touch")],
        ["tocco", c("0002-frameworks-base-viewport-con-orientamento-di-installazione.patch"), sysf("frameworks/base"), "Fills and passes "
         "<code>installOrientation</code> from Java and JNI", "TOC-16, TOC-17", "same"],
        "wifi",
        ["wifi", c("0001-wpa-supplicant-rrm-senza-scansioni-richieste-dal-router.patch"), sysf("external/wpa_supplicant_8"), "No off-channel "
         "scans on 802.11k beacon requests", "WIF-01", rif("Wi-Fi without vendor code")],
        ["wifi", c("0002-wpa-supplicant-senza-p2p-device-wifi-normale.patch"), sysf("external/wpa_supplicant_8"), "With AIDL, P2P only on "
         "<code>p2p-dev-*</code>; ordinary Wi-Fi works without a P2P device", "WIF-13", "same"],
    ], "«TAB» — Catalogue of the patches to AOSP (20)") + \
    p("The graphics patches were once a different count: a fifth patch was fused into the second (CMP-24), so a tree prepared "
      "before that merge must be restored with <code>--togli</code> or from a clean checkout. The patches never touch a file of "
      "the kernel: the kernel has its own set (" + c("kernel/patch/") + ", see " + rif("The kernel") + "). The patch to libcamera "
      "are in " + rif("libcamera patches") + ".")

# ── 7.4 Changes without patches ──────────────────────────────────────────
S4 = p("Most of the product-level customisation needs no patch: AOSP exposes a configuration surface of "
       "runtime resource overlays, release flags and system configuration files, and the project uses it.", lead=True) + \
    h4("System overlays") + \
    p("Overlays are vendor RRO packages (<code>soc_specific</code>, static) kept in <code>device/overlay-*/</code>; each folder "
      "has its own " + c("frammento-prodotto.mk") + ", picked up by " + c("device/raccolta.mk") + ".") + \
    table(["Overlay package", "Target", "Values set", "Why"], [
        ["<code>chuwi_overlay_framework</code> (" + c("device/overlay-sistema/") + ")", "framework", "<code>config_showNavigationBar=true</code>; "
         "<code>config_longPressOnPowerBehavior=1</code>; <code>config_defaultBrowser=org.mozilla.firefox</code>; "
         "<code>config_useDevInputEventForAudioJack=true</code>; <code>config_notificationDefaultUnsupportedAdjustments</code> = "
         "<code>key_summarization</code>, <code>key_type</code>", "Navigation bar on PCs and tablets; power long press opens the "
         "menu (BAT-10); default browser; headset jack from the input subsystem (AUD-01); notification summary and organiser rows "
         "hidden because no service provides them"],
        ["<code>chuwi_overlay_wifi</code> (" + c("device/overlay-wifi/") + ")", "framework", "Connected-scan intervals 60, 120, 300 s "
         "(and 120, 300, 600 s with a single saved network)", "Fewer scans on single-antenna cards (WIF-01)"],
        ["<code>chuwi_overlay_cattura</code> (" + c("device/overlay-cattura/") + ")", "framework", "<code>config_enableLargeScreenScreencapture=true</code>",
         "Screenshot UI for large screens"],
        ["<code>chuwi_overlay_impostazioni</code> (" + c("device/overlay-impostazioni/") + ")", "Settings provider", "<code>def_accelerometer_rotation=true</code>",
         "Automatic rotation on, but only when <code>ro.vendor.chuwi.hw.rotazione.auto</code> says a verified matrix exists (SEN-10, SEL-37)"],
        ["<code>chuwi_overlay_launcher</code> (" + c("device/overlay-launcher/") + ")", "<code>com.android.launcher3</code>", "Search bar heights "
         "0 dp; the seven <code>default_workspace_*.xml</code> files replaced by an empty <code>&lt;favorites/&gt;</code>", "No search pill and "
         "no pinned icons by default (TOC-30, TOC-31)"],
        ["<code>chuwi_overlay_desktop</code> (" + c("device/desktop/") + ")", "framework", "<code>config_isDesktopModeSupported</code>, "
         "<code>config_canInternalDisplayHostDesktops</code>", "Desktop windows on the internal screen (TOC-25)"],
    ], "«TAB» — The system overlays") + \
    h4("Other places where AOSP is configured, not patched") + \
    ul([
        "<b>Release flags.</b> " + c("device/release/") + " declares two aconfig values: the bubble bar of the window-manager shell "
        "is turned off, and the USB audio flag <code>wait_for_alsa_scan_results_if_has_audio_interface</code> is turned on (AUD-22).",
        "<b>Settings.</b> A product overlay (" + c("device/app-base/") + ") hides the entries whose function is missing (Safety and emergency, "
        "Wallpaper) and a <code>sysconfig</code> file (" + c("chuwi-app-base.xml") + ", installed in " + sysf("/product/etc/sysconfig/")
        + ") disables activities that crashed Settings (mobile network, APN, NFC payments, print, hearing devices, Backup). The row "
        "System updates is the one that needed a patch" + " (above).",
        "<b>Modules and fstab.</b> " + c("device/moduli/blocklist.txt") + " (modules that must not load) and " + c("device/fstab.chuwiandroid")
        + " (USB storage entry) replace what a phone's board files would do.",
        "<b>Wallpapers, themes and sounds.</b> " + c("device/sfondo-stile/") + " brings AOSP's <code>ThemePicker</code> and a "
        "partner-customisation package with the Electric Blue gradient and eight wallpapers (licences in the image, APP-26); "
        + c("device/suoni/") + " inherits AOSP's <code class='sys'>AllAudio.mk</code> sound set (APP-27).",
        "<b>SELinux.</b> The policy is additions only, in " + c("device/sepolicy/") + " and in the components' own folders; the few rules "
        "that AOSP's policy needs to accept our hardware live in the system_ext private policy (see " + rif("SELinux policy layout") + ").",
    ]) + \
    p("The package list is a policy of its own: the product does not inherit any of AOSP's monolithic products, it is "
      "built from the media core layers and only the approved packages are added (" + c("device/pacchetti/elenco-approvato.txt") + ", "
      "verified by " + c("script/prove/controllo-pacchetti.sh") + ", see " + rif("Security and SELinux") + ").")

# ── 7.5 Replaced components ──────────────────────────────────────────────
S5 = p("Some AOSP components could not be reached by patching: they are replaced, or supplemented, by components of "
       "ours that keep the same interface so the rest of Android does not notice.", lead=True) + \
    table(["AOSP component", "Replaced or extended by", "Interface kept", "Why", "Problem"], [
        [sysf("android.hardware.bluetooth-service.default"), "own AIDL HAL over the HCI user channel (" + c("hal/bluetooth/hal/") + ")",
         "AIDL <code>IBluetoothHci</code>, service name, SELinux domain", "Original written for a virtual device", "BLU-09 to BLU-12"],
        [sysf("android.hardware.health-service.example"), "<code>android.hardware.health-service.chuwi</code> (" + c("hal/alimentazione/servizio/main.cpp") + ")",
         "AIDL <code>IHealth</code>", "Charger not exposed by the kernel", "BAT-07"],
        ["sensors sample HAL", "<code>android.hardware.sensors-service.chuwi</code> (" + c("hal/sensori/src/") + ")", "AIDL sensors", "AOSP has "
         "only a fake-sensor sample", "SEN-02, SEN-04"],
        ["audio policy of the emulator", c("device/audio_policy_configuration.xml") + ", " + c("device/primary_audio_policy_configuration.xml"),
         "AudioPolicy XML", "Real cards, stereo capture only", "AUD-14"],
        ["Wi-Fi HAL fallback library", c("libwifi_hal_generica.cpp") + " (<code>libwifi-hal-desktop</code>)", "<code>wifi_hal</code> C interface",
         "The fallback library refuses every call", "WIF-10"],
        ["<code>WallpaperPicker2</code>", "<code>ThemePicker</code> + <code>ChuwiSfondi</code> (" + c("device/sfondo-stile/") + ")", "package names",
         "Wallpaper and theme choice", "APP-26"],
        ["WebView stub", "WebView built from Chromium (<code>ChuwiWebView</code>, " + c("app/browser/") + ")", "<code>com.android.webview</code>",
         "AOSP ships no WebView engine", "APP-01 (signing), APP-32"],
        ["No browser in AOSP", "Firefox, official APK (" + c("app/browser/") + ")", "default browser by overlay", "Only apps with real engines",
         "APP-12"],
        ["<code>external/libcamera</code> (ChromeOS fork)", "libcamera 0.8.0 built in Soong (" + c("hal/libcamera/") + ")", "AIDL camera provider",
         "No softISP, no IPU6", "FOT-07, CMP-19"],
        ["Legacy camera providers", "AIDL provider copied from Raspberry Vanilla (" + c("hal/fotocamera/terzi/") + ")", "AIDL <code>ICameraProvider</code>",
         "Android 17 accepts only AIDL providers", "FOT-17"],
        ["Hardware database for sensors", "systemd's <code>60-sensor.hwdb</code> copied as is (LGPL) plus our own table", "key format of udev",
         "No sensor database in AOSP", "SEN-03"],
    ], "«TAB» — AOSP components the image replaces") + \
    note("third-party code that is included in the repository (the Raspberry Vanilla provider, systemd's hardware database, the "
         "Firefox and VLC packages) is recorded with its licence and its version or commit in " + c("versioni") + " and the folder "
         "of the component; nothing is downloaded from those projects during a build except the packages that the "
         + c("script/prove/controllo-pacchetti.sh") + " check approves.", "Provenance.")

# ── 7.6 Third-party defects ──────────────────────────────────────────────
S6 = p("While building and proving the system some defects were found in AOSP and in other projects. They are listed in "
       + c("analisi/difetti-di-terzi.md") + ", each with where it is, how to reproduce it, our correction and how it was "
       "verified. The decision (6 December 2026) is to <b>annotate only</b>: whether and when to report them to Google, the "
       "wpa_supplicant project, systemd, libcamera or ChromeOS is left to a later, separate work.", lead=True) + \
    table(["#", "Project", "Defect", "Our correction", "Verified"], [
        ["1", sysf("external/wpa_supplicant_8"), "Cards with no dedicated P2P device (rtw89 and many Realtek, MediaTek, Qualcomm) cannot turn "
         "Wi-Fi on over AIDL", c("patch-aosp/wifi/"), "QEMU; Hi10 Max tablet"],
        ["2", sysf("external/wpa_supplicant_8"), "802.11k beacon requests cause off-channel scans that the kernel rejects and that destabilise the link",
         c("patch-aosp/wifi/"), "tablet"],
        ["3", sysf("frameworks/av") + " (libaaudio)", "Capture timestamp invalid on the first block of each recording", c("patch-aosp/audio/"), "QEMU and tablet"],
        ["4", sysf("frameworks/native") + ", " + sysf("frameworks/base"), "Direct touchscreen ignores the panel's install rotation", c("patch-aosp/tocco/"), "tablet"],
        ["5", sysf("external/drm_hwcomposer"), "Client target does not work on planes without ABGR8888: black screen", c("patch-aosp/grafica/"), "QEMU"],
        ["6", sysf("external/drm_hwcomposer"), "A backlight write error blocks composition", c("patch-aosp/grafica/"), "tablet"],
        ["7", "Raspberry Vanilla camera provider", "Double release of release fences (Scudo abort), null <code>mModule</code> (SIGSEGV)",
         "three fixes marked CHUWI-ANDROID in " + c("hal/fotocamera/terzi/"), "tablet"],
        ["8", "libcamera Android HAL", "Gralloc NV12 layout ignored, JPEG blob header misplaced, no YUV stream under 30 FPS, buffer count unset",
         c("hal/libcamera/patch/"), "tablet"],
        ["9", "systemd <code>60-sensor.hwdb</code>", "Entry of the Hi10 Max valid for the N100 model; the Core Ultra board rotates backwards",
         "own record in " + c("61-sensor-chuwiandroid.hwdb"), "tablet"],
        ["10", sysf("system/sepolicy") + " (<code>platform_app</code>)", "SystemUI reads Bluetooth LE Audio and finder properties not allowed by the policy",
         c("device/sepolicy-system-ext/private/platform_app.te"), "enforcing run"],
        ["11", sysf("system/sepolicy") + " (<code>vendor_modprobe</code>)", "modprobe writes its kernel keyring: denials at every module load",
         c("device/sepolicy/modprobe.te"), "enforcing run"],
        ["12", "Firefox (Gecko)", "About 100 to 200 denials per start (DMI, <code>/proc/version</code>, netlink)", "none: opening those files to every app "
         "would break isolation (SEL-42)", "enforcing run"],
        ["13", sysf("system/core/init") + " (<code>ueventd</code>) and InputReader", "HID device plugged at run time read before it is labelled: "
         "default layout (SEL-47)", "none", "enforcing run"],
        ["14", sysf("ActivityManagerService"), "<code>getKsmInfo</code> reads a sysfs folder with no label", "type <code>sysfs_chuwi_ksm</code> (SEL-46)", "QEMU"],
        ["15", "kmod (<code>vendor_modprobe</code>)", "Requests <code>sys_admin</code> when no graphics card is found", "none", "enforcing run"],
    ], "«TAB» — Defects found in third-party components (the register of analisi/difetti-di-terzi.md)") + \
    p("The same register lists the <b>adaptations</b>, which are not defects but cases AOSP does not cover on x86 PCs: "
      "minigbm platform and linear backends, the reference audio HAL with real ALSA input and 20 ms buffers, libcamera on AOSP "
      "(in-process IPA, NV12 conversion, optional configuration, sensor helpers already written for upstream), and the "
      "choices of the project (windowing shell, Esc as Back, Settings without System updates). Items 1 and 9 were still awaiting "
      "confirmation on a second tablet when the register was last updated.")

# ── 7.7 Keeping patches alive ────────────────────────────────────────────
S7 = p("Patches rot: when the AOSP branch moves, context lines change and a patch stops applying. The project handles "
       "this with a few firm rules rather than with tooling.", lead=True) + \
    ul([
        "<b>The branch is pinned by revisions.</b> " + c("script/ricostruisci/manifest-aosp.xml") + " records the exact "
        "revision of every project, so two downloads on different days give the same sources, and the patches are written "
        "against them (see " + rif("Rebuilding from scratch") + ").",
        "<b>No fuzz.</b> <code>patch -F0</code> turns any drift in the context into a visible conflict instead of a patch that lands in the "
        "wrong place.",
        "<b>Small patches.</b> Most patches change a few dozen lines; the largest (audio, input path) add a new header or source "
        "file rather than rewrite existing code, so a conflict is limited to the lines that call it.",
        "<b>Fusing.</b> When two patches touch the same lines they become one (the fifth graphics patch into the second, CMP-24): a numbered "
        "series is easier to rebase than a dependent chain.",
        "<b>Verification step.</b> <code>--verifica</code> is part of the checks that precede an image preparation, and the "
        "regression network (" + rif("Testing") + ") runs it too.",
        "<b>Upstream.</b> The register of defects (above) is the starting list for reporting; the project's own choices (Esc, windows, Settings) "
        "are not defects and will stay patches.",
    ]) + \
    tip("to add a patch: edit the file in the AOSP tree, produce <code>diff -u</code> with paths relative to the tree root, write "
        "the header (what, why, problem code), put it in the component folder with the next number, check <code>--stato</code> "
        "twice (applied, then still applied) and add the problem card to " + c("PROBLEMI.md") + " in the same commit.",
        "Adding a patch.")

CHAPTER = ("Changes to AOSP", [
    ("Policy: how little AOSP is changed", S1),
    ("Applying the patches: applica-patch.sh", S2),
    ("The AOSP patch catalogue", S3),
    ("Changes that need no patch: overlays and flags", S4),
    ("AOSP components that the image replaces", S5),
    ("Defects found in third-party components", S6),
    ("Keeping patches alive across AOSP updates", S7),
])
