"""Chapter 2 — Overall architecture.

What it covers: the product chuwiandroid_x86_64 and how it hooks into AOSP (device description, board
description, the fragment mechanism, overlays, release flags, SELinux directories, VINTF manifests); the minimal
base product and the approved package list; the layers from firmware to applications; the partitions and where
each component lands; how the repository is copied into the AOSP tree.

Sources in the repository: device/AndroidProducts.mk, device/chuwiandroid_x86_64.mk,
device/chuwiandroid_x86_64/BoardConfig.mk, device/raccolta.mk, device/hal.mk, device/fstab.chuwiandroid,
device/init.chuwiandroid.rc, device/manifest.xml, device/release/, device/overlay-*/, device/pacchetti/
(frammento-prodotto.mk, elenco-approvato.txt, ELENCO.md), device/moduli/, device/live/, device/desktop/,
device/sfondo-stile/, device/tastiera/, the Android.bp files of hal/ and app/, script/sincronizza.sh,
FATTIBILITA.md and PROBLEMI.md.
"""
from build import (arrow, box, c, code, dl, fig, flow, note, p, rif, sysf, table, term, text, tree, ui, warn, zone)

# ---------------------------------------------------------------------------------------------------------------
# Figure 1: layers
LAYERS = fig(
    box(20, 12, 860, 38, "Applications", "Firefox · VLC · Settings · Launcher3 · AOSP INSTALLER · Files · keyboard", "light", 13)
    + box(20, 58, 860, 38, "Android framework and system_server", "AOSP, unmodified apart from the patches listed in “Changes to AOSP”", "blue", 13)
    + box(20, 104, 280, 38, "Native services", "SurfaceFlinger · audioserver · cameraserver", "blue", 13)
    + box(310, 104, 280, 38, "Our small services", "choosers · health · sensors · suspend", "navy", 13)
    + box(600, 104, 280, 38, "AIDL HALs", "graphics · audio · camera · sensors · BT · power", "blue", 13)
    + box(20, 150, 430, 38, "Libraries from outside AOSP", "Mesa Vulkan drivers · libcamera · Firefox · VLC · WebView", "soft", 13)
    + box(460, 150, 420, 38, "init, ueventd, SELinux", "Android init after stage zero; policy enforcing", "dark", 13)
    + box(20, 196, 430, 38, "Kernel 7.3 and modules", "DRM, input, sound, Wi-Fi, camera drivers as modules + firmware", "dark", 13)
    + box(460, 196, 420, 38, "Stage zero and ramdisk", "finds the partitions, copies to RAM, builds /data in zram", "navy", 13)
    + box(20, 242, 430, 38, "systemd-boot", "reads two entries, passes the kernel command line", "grey", 13)
    + box(460, 242, 420, 38, "UEFI firmware, USB stick", "GPT with an EFI partition and the Android partitions", "grey", 13),
    900, 292, "«FIG» — The layers of AOSP Live, from the firmware (bottom) to the applications (top)")

# Figure 2: fragment mechanism
FRAGMENTS = fig(
    zone(10, 10, 300, 230, "In the repository")
    + box(30, 44, 260, 40, "hal/audio/", "frammento-prodotto.mk · sepolicy/ · manifest/", "light", 12)
    + box(30, 94, 260, 40, "grafica/", "frammento-prodotto.mk · frammento-board.mk", "light", 12)
    + box(30, 144, 260, 40, "app/installa/", "frammento-prodotto.mk · sepolicy/", "light", 12)
    + box(30, 194, 260, 36, "device/moduli/ ...", "and every other component", "light", 12)
    + zone(340, 10, 200, 230, "Copied by sincronizza.sh")
    + box(355, 100, 170, 56, "vendor/chuwiandroid/", "device/chuwiandroid/x86_64/", "soft", 12)
    + zone(570, 10, 320, 230, "Read by the build")
    + box(585, 40, 290, 44, "raccolta.mk", "list of components, minus the excluded ones", "navy", 12)
    + box(585, 98, 290, 44, "chuwiandroid_x86_64.mk", "includes every frammento-prodotto.mk", "blue", 12)
    + box(585, 152, 290, 44, "BoardConfig.mk", "frammento-board.mk, sepolicy, manifest", "blue", 12)
    + box(585, 204, 290, 30, "PRODUCT_*, BOARD_*, SELinux, VINTF", "", "dark", 12)
    + arrow(292, 110, 353, 124) + arrow(527, 128, 583, 62, "#475569") + arrow(527, 128, 583, 120) + arrow(527, 128, 583, 174, "#475569"),
    900, 250, "«FIG» — How a component joins the product without touching the main product file")

# Figure 3: partitions and where things go
PLACES = fig(
    zone(10, 8, 880, 54, "On the stick: GPT")
    + box(24, 30, 90, 28, "esp", "", "grey", 11) + box(120, 30, 130, 28, "super", "(placeholder)", "navy", 11)
    + box(256, 30, 90, 28, "system", "", "blue", 11) + box(352, 30, 90, 28, "vendor", "", "blue", 11)
    + box(448, 30, 90, 28, "product", "", "blue", 11) + box(544, 30, 110, 28, "system_ext", "", "blue", 11)
    + box(660, 30, 110, 28, "system_dlkm", "", "blue", 11) + box(776, 30, 104, 28, "userdata", "", "grey", 11)
    + box(10, 80, 210, 110, "vendor", "our HAL services and choosers · kernel modules and firmware · init and ueventd rules · vendor SELinux · "
          "RRO overlays (soc_specific)", "light", 11)
    + box(236, 80, 210, 110, "system_ext", "AOSP INSTALLER and its bridge · Diagnostica · black box · first boot · "
          "window rules of the desktop mode", "light", 11)
    + box(462, 80, 210, 110, "product", "Firefox · VLC · system WebView · wallpapers and themes · "
          "AOSP apps (Settings, Launcher3, Files)", "light", 11)
    + box(688, 80, 202, 110, "system and system_dlkm", "AOSP platform and APEX modules · system_dlkm is kept for AOSP but carries none of our modules", "light", 11),
    900, 200, "«FIG» — The Android partitions of the live stick and what each one carries of the project's own")

S1 = p("The product is one build target, <code>chuwiandroid_x86_64</code>, defined in " + c("device/") + ". It is a <i>generic</i> 64-bit "
       "x86 device: no value in it belongs to one machine model. It does not inherit any of AOSP's complete products; it starts from the "
       "lowest layer (" + sysf("core_64_bit_only.mk") + ") and adds what it needs in the positive. Everything that is specific to a function "
       "(graphics, audio, Wi-Fi, a camera) lives in its own folder and joins the product through a <i>fragment</i>.", lead=True) + \
    table(["File", "Role"], [
        [c("device/AndroidProducts.mk"), "Declares the product and the lunch target " + c("chuwiandroid_x86_64-aosp_current-userdebug")
         + ": the second word is the release configuration, " + c("aosp_current") + ", which is what AOSP's trunk calls " + c("cp2a")],
        [c("device/chuwiandroid_x86_64.mk"), "The product: name, brand, model, characteristics, locales, properties, which pieces to inherit, "
         "and, last of all, the inclusion of every component's fragment"],
        [c("device/chuwiandroid_x86_64/BoardConfig.mk"), "The board: CPU variant, partition layout, file system types, boot header, Wi-Fi drivers, "
         "SELinux directories, VINTF manifests. It sits in a sub-folder named after " + sysf("TARGET_DEVICE")
         + " because the build looks for " + sysf("device/*/<TARGET_DEVICE>/BoardConfig.mk") + " at a fixed depth"],
        [c("device/raccolta.mk"), "Collects the components and implements the build variants; included by the two files above so that both see the same list"],
        [c("device/hal.mk"), "The stock AOSP HALs the system needs to start (health, keystore and friends, power, thermal, USB, memtrack, DRM clear-key, Bluetooth, "
         "wpa_supplicant, hostapd). No Wi-Fi HAL is declared: the framework works without one over nl80211"],
        [c("device/fstab.chuwiandroid"), "The fstab: read-only partitions as erofs (with an ext4 line as the fallback), "
         + sysf("/metadata") + ", " + sysf("/data") + " as ext4, zram swap sized at half of the memory, USB sticks managed by vold"],
        [c("device/init.chuwiandroid.rc"), "The device's init file (read because the command line carries " + c("androidboot.hardware=chuwiandroid")
         + "): mounts the fstab, starts swap after boot, opens adb over TCP on port 5555 in the development variant"],
        [c("device/manifest.xml"), "The common part of the VINTF manifest, with target level 202604 (Android 17); each HAL declares itself, components add their own files"],
        [c("device/chuwiandroid_core_hardware.xml"), "The software-only feature list of the device; hardware features are declared by the component that provides them"],
        [c("device/media_codecs.xml"), "The codec list; without it the list is empty even though the software codecs of the media APEX are installed"],
    ], "«TAB» — The core files of the device description") + LAYERS + \
    table(["Property or variable", "Value", "Why"], [
        [sysf("PRODUCT_SHIPPING_API_LEVEL"), "37", "Android 17, as the reference virtual device (Cuttlefish) declares it; VINTF level 202604"],
        [sysf("PRODUCT_CHARACTERISTICS"), "tablet", "The reference device is a tablet; the same image runs on PCs"],
        [sysf("PRODUCT_BRAND / MODEL / MANUFACTURER"), "AOSP / AOSP Live / AOSP", "What Settings shows: a neutral name, chosen so that no model name appears (" + c("analisi/nome-neutro.md") + ")"],
        [sysf("TARGET_ARCH_VARIANT"), "x86_64", "The baseline instruction set, no extensions assumed: the image must start on any x86_64 machine"],
        [sysf("BOARD_AVB_ENABLE"), "false", "No Android Verified Boot: the boot chain is not signed (the stick is meant to be rewritten and the keys are AOSP's test keys)"],
        [sysf("PRODUCT_USE_DYNAMIC_PARTITIONS"), "true", "Partitions live in one " + sysf("super") + " partition, sized to the contents (3.5 GiB by default, " + sysf("CHUWIANDROID_DYNAMIC_PARTITIONS_SIZE") + ")"],
        [sysf("CHUWIANDROID_RO_PARTITION_FS"), "erofs", "Compressed read-only partitions, so the image and the copy to RAM stay small; ext4 is the fallback line of the fstab"],
        [sysf("BOARD_BOOT_HEADER_VERSION"), "4", "Boot image header v4, with the vendor ramdisk in " + sysf("vendor_boot") + " (kernel and the two ramdisks are glued later by " + c("avvio/crea-immagine.sh") + ")"],
        [sysf("PRODUCT_LOCALES"), "en_US it_IT", "English first, Italian second; every other AOSP language stays available"],
        [sysf("persist.sys.timezone"), "Europe/Rome", "Starting value only: the user's choice, stored in " + sysf("/data") + ", prevails"],
        [sysf("sys.use_memfd"), "true", "The mainline kernel has no ashmem; libcutils uses memfd. It must be a <i>system</i> property read before the zygote starts, because " + "vendor init is not allowed to set it"],
        [sysf("media.c2.hal.selection"), "aidl", "Codec2 clients look for the software codecs through AIDL; the default (hidl) shows none of them"],
        [sysf("PRODUCT_ENFORCE_RRO_TARGETS"), "*", "Every package with resources has its overlay target built, as AOSP's generic products do"],
        [sysf("PRODUCT_ENABLE_UFFD_GC"), "true", "ART's userfaultfd garbage collector; the 7.3 kernel supports it"],
    ], "«TAB» — Product and board settings that shape everything else") + \
    note("The folder is called " + c("device/") + " in the repository and ends up as " + sysf("device/chuwiandroid/x86_64/")
         + " in the AOSP tree. All the paths inside the makefiles are written for the tree, not for the repository; "
         + rif("The repository is copied into the AOSP tree") + " gives the mapping.", "Two names for one folder.")

S2 = p("AOSP lets a product <i>inherit</i> another product but, in this release, not take anything away from what it inherited: a package "
       "listed by an inherited makefile is a label that is expanded later, so a <code>filter-out</code> in the child does nothing. For a "
       "minimal image this is the central constraint, and the whole structure of " + c("device/") + " is built around it.", lead=True) + \
    p("The answer has two parts. First, the base product inherits only the bottom layer (" + sysf("core_64_bit_only.mk") + ") and none of the "
      "monolithic products (" + sysf("generic_system.mk") + ", the handheld and telephony products and the emulator products are all left out). "
      "Second, the package list is written in the positive in " + c("device/pacchetti/frammento-prodotto.mk") + ", in layers (media, system, system "
      "extension, product), with the pieces that AOSP's core already brings listed in " + c("device/pacchetti/ELENCO.md") + " so that the reader knows why "
      "they cannot be removed.") + \
    table(["File", "What it holds"], [
        [c("device/pacchetti/frammento-prodotto.mk"), "The positive package list, and the variable " + c("CHUWI_PACCHETTI_EXTRA") + " that adds, for instance, " + sysf("Provision") + " while no first-boot screen exists"],
        [c("device/pacchetti/elenco-approvato.txt"), "The same list in machine-readable form, approved by the owner on 29 November 2026 with a header line "
         + c("# STATO: APPROVATO") + ". One entry per line (" + c("apk:") + ", " + c("apex:") + ", " + c("hal:") + "); " + c("@opz") + " marks an entry allowed but "
         "not required; " + c("eccezione") + " lines admit a component the check would otherwise flag as Google, proprietary, without source, firmware or non-free"],
        [c("device/pacchetti/ELENCO.md"), "The explanation of each entry: what it is, its category (visible app, service, core, updatable module, HAL) and why it stays"],
        [c("script/prove/controllo-pacchetti.sh"), "Builds the list from the product images and compares it with the approved one; fails on anything Google, proprietary "
         "or unlisted → " + c("PACCHETTI: SI") + " or " + c("PACCHETTI: NO")],
    ], "«TAB» — The package list and its check") + \
    p("What remains is small. The approved list has 66 application entries, 55 APEX modules and 16 HAL services, with 11 exceptions. The visible "
      "applications are only these: the browser, files, the package installer, the on-screen keyboard, Settings, the launcher with its window mode, the "
      "style picker, and the project's own installer and tools. There is no telephone, messages, contacts, calendar, e-mail, music, gallery, camera, "
      "clock or calculator app.") + \
    note("An entry that is added after approval needs a new approval: the file says so at its head, and the check enforces it. This is the mechanism "
         "that keeps “nothing proprietary, nothing from Google” a property of the build rather than a promise.", "Why there is an approved list.") + \
    p("The check has one more role: because a package list is the only thing that makes an Android image big, the list is also where "
      "space is saved. The firmware files of the kernel (about 3 GiB) are the largest single item of the image and are kept in full by decision of "
      "the owner, so that unknown hardware works (" + rif("The kernel") + ").")

S3 = p("A component is a folder that brings one function to the image. To add one nothing in the main product file changes: the folder "
       "carries small files of fixed names and the build collects them. This is why the repository can grow by folders while "
       + c("device/chuwiandroid_x86_64.mk") + " stays short.", lead=True) + FRAGMENTS + \
    table(["File in the component folder", "Collected into", "What it may contain"], [
        [c("frammento-prodotto.mk"), "the product, at the end of " + c("chuwiandroid_x86_64.mk"), "Only <code>PRODUCT_*</code> variables and inherits: packages, properties, files to copy. No rules"],
        [c("frammento-board.mk"), "the board, at the end of " + c("BoardConfig.mk"), "Only <code>BOARD_*</code> variables"],
        [sysf("sepolicy/"), sysf("BOARD_VENDOR_SEPOLICY_DIRS"), "The vendor part of the SELinux policy of that component"],
        [sysf("sepolicy-system-ext/private/"), sysf("SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS"), "Rules on the platform's <i>private</i> types, which the vendor policy cannot name"],
        [sysf("manifest/*.xml"), sysf("DEVICE_MANIFEST_FILE"), "VINTF fragments with root <code>&lt;manifest version=\"1.0\" type=\"device\"&gt;</code> and no target level"],
        [sysf("Android.bp"), "Soong, directly", "The modules of the component (Soong reads every <code>Android.bp</code> it finds, even in an excluded component)"],
    ], "«TAB» — What a component can contribute, and where it ends up") + \
    p("<b>Excluding a component.</b> The variable " + c("CHUWI_COMPONENTI_ESCLUSI") + " is a space-separated list of component names. The helper functions "
      "of " + c("device/raccolta.mk") + " (" + c("chuwi-raccogli") + " collects files, " + c("chuwi-ha-frammento") + " tells whether a component has a "
      "fragment) filter the list out everywhere, so an excluded component counts as absent: no package, no init rule, no SELinux type, no manifest, no "
      "overlay. This is how the delivery image has no black box (" + rif("Vocabulary and the three variants") + ").") + \
    p("<b>Placeholders that switch themselves off.</b> Three starting pieces exist so that the product could build before the real components did: a "
      "provisional kernel (" + c("device/kernel-aosp-prodotto.mk") + ", the prebuilt kernel of AOSP's emulator), a software-only graphics set "
      "(" + c("device/grafica-software.mk") + ") and an audio stub (" + c("device/audio-stub.mk") + "). Each is included only when the real "
      "component's fragment is missing: the kernel when " + c("device/moduli/") + " has none, the graphics when " + c("grafica/") + " has none, the "
      "audio when " + c("hal/audio/") + " has none. In the current repository all three are inactive; they remain in the tree as the smallest working starting point.") + \
    note("A fragment that wants to remove something cannot. If a package has to disappear, the right place is the approved list, not the "
         "fragment: see " + rif("A minimal base product and the approved package list") + ".", "Fragments only add.")

S4 = p("The base values of a product are the values the user sees in Settings and the values a component can change without recompiling. "
       "The project changes AOSP's own resources through <i>runtime resource overlays</i> (RRO), compiled as static overlays in the vendor partition, "
       "so that no AOSP source file is edited for a configuration change.", lead=True) + \
    table(["Overlay folder", "Target", "What it sets"], [
        [c("device/overlay-sistema/"), "framework", sysf("config_showNavigationBar") + " true (the tablet has no hardware keys); " + sysf("config_longPressOnPowerBehavior") + " 1 (power menu); "
         + sysf("config_defaultBrowser") + " " + sysf("org.mozilla.firefox") + "; " + sysf("config_useDevInputEventForAudioJack") + " true (headphone jack events read from the input device); "
         "two notification adjustment keys declared unsupported"],
        [c("device/overlay-wifi/"), "Wi-Fi resources", "Scan intervals while connected: 60, 120 and 300 s for several networks, 120, 300 and 600 s for a single one (fewer scans once connected)"],
        [c("device/overlay-launcher/"), "Launcher3", "No search bar in the bottom row (its height is set to zero) and an <i>empty</i> default workspace: no icon is pinned; apps are opened from the list (TOC-30, TOC-31)"],
        [c("device/overlay-impostazioni/"), "Settings provider", "Automatic rotation on by default, but only when the hardware chooser found an accelerometer (" + sysf("ro.vendor.chuwi.hw.rotazione.auto") + " is 1)"],
        [c("device/overlay-cattura/"), "framework", sysf("config_enableLargeScreenScreencapture") + ": the screenshot tool for large screens"],
        [c("device/desktop/overlay/"), "framework", "Desktop mode enabled and allowed on the internal display (" + sysf("config_isDesktopModeSupported") + ", " + sysf("config_canInternalDisplayHostDesktops") + ")"],
        [c("device/app-base/overlay/"), "Settings (product)", "Settings changes that belong to the product layer (see " + c("device/app-base/LEGGIMI.md") + ")"],
    ], "«TAB» — The resource overlays") + \
    p("<b>Release flags.</b> AOSP's feature flags (aconfig) have values chosen by the <i>release configuration</i>. The folder " + c("device/release/")
      + " adds a value set to the one the target uses (" + c("release_configs/cp2a.textproto") + "), and only two flags are touched:") + \
    table(["Flag", "Value", "Reason"], [
        [sysf("com.android.wm.shell/enable_bubble_bar"), "DISABLED, read-only", "With the bubble bar the launcher's taskbar crashes with a null pointer on this build; the flag is fixed off so no setting can bring it back"],
        [sysf("com.android.server.usb.flags/wait_for_alsa_scan_results_if_has_audio_interface"), "ENABLED, read-only", "Makes the USB service wait for the sound card scan before it announces an audio device; without it a USB headset connected before the scan ended was lost (AUD-22)"],
    ], "«TAB» — The two release flags that differ from AOSP") + \
    p("<b>Other product-layer pieces.</b> " + c("device/sfondo-stile/") + " packages the style picker (ThemePicker) with a wallpaper and a colour set "
      "of the project; " + c("device/suoni/") + " brings AOSP's standard ringtones, notifications and alarms into the product layer (without them the system logs a missing-file error for every interface sound); " + c("device/tastiera/") + " holds the key layout that makes "
      "the Esc key act as Back and a tiny service that chooses between the physical and the on-screen keyboard; " + c("device/desktop/")
      + " enables free-form windows and the rules that open every app in a window when a keyboard or mouse is present (" + rif("System apps") + ").")

S5 = p("AOSP's build packs the Android partitions into one <code>super</code> partition; the live image writes them instead as separate GPT partitions "
       "(erofs, read by stage zero) and keeps an empty <code>super</code> only because the image builder requires one. Where a file of the project lands decides who may read it, which "
       "SELinux domain it runs in and whether an upgrade of AOSP would overwrite it, so the project follows AOSP's own rule: <i>vendor</i> for "
       "what talks to this hardware, <i>system_ext</i> for what extends the platform, <i>product</i> for what the user sees.", lead=True) + PLACES + \
    table(["Partition", "What of ours it holds", "Soong property that puts it there"], [
        ["<code>vendor</code>", "Every HAL service of " + c("hal/") + " and the graphics chooser " + c("grafica/scelta/") + "; the keyboard chooser; kernel modules ("
         + sysf("/vendor/lib/modules") + ") and firmware (" + sysf("/vendor/firmware") + "); the device init files; the vendor SELinux policy; the static overlays",
         sysf("vendor: true") + " or " + sysf("soc_specific: true")],
        ["<code>system_ext</code>", "Applications that extend the platform: the installer " + c("app/installa/") + " with its bridge and engine, Diagnostica, the black box, the "
         "first-boot screen; the init file for the window rules of the desktop mode", sysf("system_ext_specific: true")],
        ["<code>product</code>", "Firefox (" + sysf("/product/app/Firefox") + ", native libraries under " + sysf("lib/x86_64/") + "), VLC, the system WebView module " + sysf("ChuwiWebView")
         + " (which <code>overrides</code> AOSP's <code>webview</code>), the wallpaper and theme packages", sysf("product_specific: true")],
        ["<code>system</code> and <code>system_dlkm</code>", "Nothing of ours; AOSP's platform, plus the modules AOSP builds itself", "—"],
        ["<code>userdata</code>", "A one-MiB placeholder in the image; at run time the live system points " + sysf("/data") + " at a zram device (" + rif("Boot chain and the live system") + ")", "—"],
    ], "«TAB» — Where the project's components land") + \
    p("<b>Component by component.</b> The table below is the short form of what the next chapters detail.") + \
    table(["Component", "Folder", "What it does", "Chapter"], [
        ["Kernel and modules", c("kernel/") + ", " + c("device/moduli/"), "Linux 7.3, almost everything as a module, loaded by hardware alias at boot", rif("The kernel")],
        ["Boot chain", c("avvio/") + ", " + c("live/"), "systemd-boot, stage zero, RAM copy, installed mode", rif("Boot chain and the live system")],
        ["Graphics", c("grafica/"), "Mesa Vulkan drivers, the driver chooser, ANGLE, gralloc and the composer", rif("Graphics")],
        ["Recognition of hardware", c("hal/riconoscimento/"), "Properties " + sysf("ro.vendor.chuwi.hw.*") + " that say what the machine has", rif("Hardware support")],
        ["Audio, Bluetooth, Wi-Fi, USB", c("hal/audio/") + ", " + c("hal/bluetooth/") + ", " + c("hal/wifi/") + ", " + c("hal/usb/"), "Services and configuration on top of AOSP's stack", rif("Hardware support")],
        ["Sensors, screen, power, suspend", c("hal/sensori/") + ", " + c("hal/schermo/") + ", " + c("hal/alimentazione/") + ", " + c("hal/sospensione/"), "IIO sensor HAL, rotation and density, a health service, S3 handling", rif("Hardware support")],
        ["Cameras", c("hal/fotocamera/") + ", " + c("hal/libcamera/") + ", " + c("hal/webcam/"), "Camera provider on libcamera with a software ISP; USB webcams", rif("Hardware support")],
        ["Applications", c("app/"), "Installer, first boot, browser packaging, VLC, development tools", rif("System apps")],
        ["Changes to AOSP", c("patch-aosp/"), "Small patches with reasons, applied by script", rif("Changes to AOSP")],
    ], "«TAB» — The components and the chapters that describe them") + \
    note("<code>system_dlkm</code> is declared by the board and mounted like the other read-only partitions, but the project puts no module in it: "
         "the modules are copied flat into " + sysf("/vendor/lib/modules") + ", because ueventd looks only there (" + c("device/moduli/frammento-board.mk")
         + ") and the kernel is built outside the tree.", "Why system_dlkm carries nothing of ours.")

S6 = p("The repository is not the AOSP tree. Components are copied into the tree by one script, " + c("script/sincronizza.sh")
       + ", and the copy in the tree is the one the build reads. The script is run on the build machine, after every change and before every build or "
       "script that lives in the tree.", lead=True) + \
    table(["In the repository", "In the AOSP tree", "Notes"], [
        [c("device/"), sysf("device/chuwiandroid/x86_64/"), "The device description and its sub-folders (moduli, live, desktop, ...)"],
        [c("grafica/"), sysf("vendor/chuwiandroid/grafica/"), "Mesa build and chooser; " + sysf("prebuilt/") + " is generated, not in git"],
        [c("avvio/"), sysf("vendor/chuwiandroid/avvio/"), "Disk image builder and menu"],
        [c("patch-aosp/"), sysf("vendor/chuwiandroid/patch-aosp/"), "The patches and the script that applies them"],
        [c("hal/") + sysf("<name>/"), sysf("vendor/chuwiandroid/<name>/"), "One folder per hardware component; the level " + sysf("hal/") + " disappears"],
        [c("app/") + sysf("<name>/"), sysf("vendor/chuwiandroid/<name>/"), "Same for the applications; " + sysf("prebuilt/") + " holds downloaded or compiled third-party files"],
        [c("live/diagnosi/"), sysf("vendor/chuwiandroid/diagnosi/"), "The diagnosis channel is the only part of " + c("live/") + " that goes to the tree; stage zero is built outside it"],
        [c("kernel/"), "(not copied)", "Built outside the tree; the products go to " + sysf("device/chuwiandroid/x86_64/prebuilt/moduli/") + " via " + c("kernel/prepara-per-aosp.sh")],
    ], "«TAB» — The mapping done by sincronizza.sh") + \
    p("Changes to the AOSP tree itself are not made by hand: " + c("patch-aosp/applica-patch.sh") + " applies each patch with <code>patch -p1</code> "
      "without fuzz, is idempotent, and has options to list, check, apply one component or remove (" + rif("Changes to AOSP") + "). The build then "
      "runs through a queue that allows one build at a time, " + c("script/coda-build.sh") + " (" + rif("Building the image") + ").") + \
    term("$ bash script/sincronizza.sh --verifica         # compare the repository with the tree, no copy\n"
         "$ bash script/sincronizza.sh                    # copy\n"
         "$ bash patch-aosp/applica-patch.sh\n"
         "$ script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug $(nproc)", "Typical sequence on the build machine") + \
    warn("Folders named " + sysf("prebuilt/") + " in a component folder are produced on the build machine (Mesa drivers, libcamera sources, the kernel with its "
         "modules and firmware, the downloaded Firefox and VLC) and are <b>not in git</b>. A fresh clone cannot build the image until they exist: "
         "the order of the steps that make them is in " + rif("Rebuilding from scratch") + ".", "What a clone does not have.")

CHAPTER = ("Overall architecture", [
    ("The product and how it hooks into AOSP", S1),
    ("A minimal base product and the approved package list", S2),
    ("Components and fragments", S3),
    ("Overlays and release flags", S4),
    ("Layers and where each component lives", S5),
    ("The repository is copied into the AOSP tree", S6),
])
