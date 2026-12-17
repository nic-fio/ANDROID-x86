"""Chapter 1 — Introduction and concepts.

What it covers: what AOSP Live is and what it promises; the principles the code follows; what was verified and
what was not; the vocabulary and the three build variants (development, friends, delivery); the repository folder
by folder; the project in numbers (counted from the sources at every generation).

Sources in the repository: FATTIBILITA.md (the choices and the limits), versioni (versions and provenance),
PIANO.md (state of the project and of the delivery of 1.0), PROBLEMI.md (state of the problems, codes quoted
here), CLAUDE.md (the principles, without the part about the internal organisation of the work),
device/chuwiandroid_x86_64.mk, device/raccolta.mk, avvio/crea-immagine.sh, live/crea-immagine-live.sh,
script/prepara-tablet.sh, analisi/nome-neutro.md, USO.md (only the requirements; the rest is partly superseded).
"""
from build import VERSION, box, c, conta, fig, note, numeri, p, rif, righe, sorgenti, sysf, table, tree, warn, zone, arrow, flow


def _n(pred):
    return sum(1 for f in sorgenti() if pred(f))


N_FILES = len(sorgenti())
N_KPATCH = _n(lambda f: f.startswith("kernel/patch/") and f.endswith(".patch") and "/originali/" not in f)
N_APATCH = _n(lambda f: f.startswith("patch-aosp/") and f.endswith(".patch"))

OVERVIEW = fig(
    zone(20, 12, 250, 250, "The device (any x86_64 PC or tablet)")
    + box(40, 46, 210, 54, "UEFI firmware", "Secure Boot off", "dark")
    + box(40, 116, 210, 54, "USB stick", "the live image, 3.4 GB", "navy")
    + box(40, 186, 210, 54, "Internal disk", "left alone until \"Install\"", "grey")
    + zone(330, 12, 550, 250, "What runs once the stick is started")
    + box(350, 46, 230, 54, "Boot chain", "systemd-boot, kernel 7.3, stage zero", "navy")
    + box(350, 116, 230, 54, "Android 17 from AOSP", "system, vendor, product, system_ext", "blue")
    + box(350, 186, 230, 54, "Our hardware layer", "services that pick what they find", "blue")
    + box(630, 46, 230, 54, "Applications", "Firefox, VLC, Settings, installer", "light")
    + box(630, 116, 230, 54, "Graphics", "Mesa Vulkan + ANGLE, or software", "light")
    + box(630, 186, 230, 54, "/data in RAM", "gone at power-off, as on a live distro", "grey")
    + arrow(252, 143, 348, 143, "#0050C0", False, "boot", 300, 134)
    + arrow(465, 102, 465, 114, "#475569") + arrow(465, 172, 465, 184, "#475569")
    + arrow(582, 73, 628, 73) + arrow(582, 143, 628, 143) + arrow(582, 213, 628, 213, "#475569", True),
    900, 270, "«FIG» — AOSP Live: a USB stick that starts Android on the device, with the internal disk untouched")

S1 = p("<b>AOSP Live</b> is Android 17 built straight from the AOSP sources for x86_64 PCs and tablets. It starts from a "
       "USB stick, the way a live Linux distribution does, recognises the hardware it finds while it boots and leaves the "
       "internal disk alone until the user chooses to install. It has no Google services at all; the browser is "
       "Firefox, and everything else a user needs is either part of AOSP or a small application written for the "
       "project. This manual describes version " + c(VERSION) + ", published on 12 December 2026 as "
       + c("AOSP-17-V1.0.img") + " (the file that " + c("script/prepara-tablet.sh") + " writes with " + c("--consegna")
       + " is called " + c("aosp-live-1.0.img") + "). The reference device, on which everything is tried and "
       "polished, is the <b>Chuwi Hi10 X1</b> tablet; a second tablet, the Hi10 Max, was also used.", lead=True) + OVERVIEW + \
    p("<b>The product promises less than a phone does, and says so.</b> " + c("FATTIBILITA.md") + " records the choices and "
      "the limits in the owner's terms; this manual says <i>how the code keeps those promises</i>: which folder, which "
      "script, which property, and what was measured. The user's side (writing the stick, starting, installing, daily "
      "use) is in the User Manual and is not repeated here.") + \
    table(["Item", "Value"], [
        ["Version", c(VERSION) + ", the default of " + c("CHUWI_VERSIONE") + " in " + c("script/prepara-tablet.sh")],
        ["Base", "AOSP, branch " + c("android17-release") + ": 1084 projects pinned by " + c("script/ricostruisci/manifest-aosp.xml")
         + " (" + c("versioni") + "); clang " + c("clang-r584948") + " and Rust 1.93.1 come with the tree"],
        ["Product", "One build target, " + c("chuwiandroid_x86_64-aosp_current-userdebug") + ", described in " + c("device/")
         + " (" + rif("Overall architecture") + "); 64 bit only; the name is the working name of the project, kept inside the "
         "code, while what the user sees is “AOSP Live”"],
        ["Kernel", "Linux 7.3 (tag " + c("v7.3") + ", commit " + c("c03c1a14507d") + "…), built by us, local version "
         + c("7.3.0-aosp-live") + "; all drivers that are not needed to find the root are modules, loaded by hardware found "
         "(" + rif("The kernel") + ")"],
        ["Boot", "UEFI 64 bit, Secure Boot <b>off</b>; systemd-boot with a two-entry menu; a small <i>stage zero</i> program "
         "runs before Android's own init (" + rif("Boot chain and the live system") + ")"],
        ["Memory", "At least 4 GB of RAM. With about 5 GiB or more and a fast stick the system is copied to RAM; with less it "
         "is read from the stick. <code>/data</code> is always in RAM (zram) in the live system"],
        ["Graphics", "Mesa 26.1.0-devel Vulkan drivers (ANV for Intel, RADV for AMD, NVK for Nvidia) built outside the AOSP tree, "
         "ANGLE for OpenGL ES on top, SwiftShader as the software fallback (" + rif("Graphics") + ")"],
        ["Applications", "Firefox (official Mozilla build) as default browser, VLC, the AOSP apps that are left after trimming, "
         "the system WebView built from Chromium 159, and “AOSP INSTALLER” (live only) (" + rif("System apps") + ")"],
        ["Installation", "To a whole disk, erasing it: a text version from the boot menu and a touch version in the live system. "
         "The installed system keeps its data, is not encrypted, and cannot be updated in place"],
        ["Languages", "English by default, Italian second; every AOSP language remains available"],
        ["Size", f"{N_FILES} files and {righe(sum(sorgenti().values()))} lines under version control "
         "(counted when the manual is generated, " + rif("The project in numbers") + ")"],
        ["Licence", "The code of the project is the author's; AOSP, the kernel, Mesa, Firefox, VLC and the wallpapers keep their own "
         "licences (the wallpapers' texts are in " + c("device/sfondo-stile/sfondi/licenze/") + ")"],
    ], "«TAB» — AOSP Live at a glance") + \
    note("Minimum requirements as the project states them: an x86_64 PC or tablet with UEFI and Secure Boot off, 4 GB of RAM, "
         "a graphics card with a Vulkan driver in Mesa (Intel, AMD, a recent Nvidia), a keyboard to choose in the boot menu "
         "(the menu does not answer to touch, AVV-05) and a stick of at least 8 GB. Older graphics cards run on the software "
         "fallback, which works but is slow (GRA-17).", "Requirements.")

S2 = p("The same few rules decide almost every choice in the code. They are listed here once, with the place where each one "
       "can be seen, so that the later chapters need not repeat them.", lead=True) + \
    table(["Principle", "What it means in practice", "Where it shows"], [
        ["<b>Pure AOSP</b>", "The system is as close to AOSP as it can be: nothing parallel to Android is added; what is added is "
         "needed by the hardware or asked for explicitly, and AOSP's own components are preferred. Changes to AOSP are small "
         "patches, each with its reason, applied by a script and removable",
         c("patch-aosp/") + ", " + rif("Changes to AOSP")],
        ["<b>No Google</b>", "No Play Store, no account, no Google application, no proprietary component without an explicit decision. "
         "Chromium is built from source for the system WebView; Firefox is Mozilla's own APK, unmodified",
         c("app/browser/") + ", " + c("versioni")],
        ["<b>Generic by construction</b>", "No value tied to a machine model where a generic alternative exists. Hardware is recognised at boot: "
         "the kernel loads modules by alias, small services read sysfs and choose the graphics card, the audio card, the "
         "screen rotation. Model-specific work (sleep, rotation, built-in cameras) is guaranteed only on the reference device",
         c("grafica/scelta/") + ", " + c("hal/") + ", " + rif("Porting to other devices")],
        ["<b>Nothing from Android-x86 or BlissOS</b>", "Those projects may be read as documentation; no code or binary is taken from them. "
         "The device description, the kernel configuration and the hardware services are written here",
         c("device/") + ", " + c("kernel/")],
        ["<b>Ultra-minimal</b>", "Only what is needed. The packages of the image are an <i>approved list</i>, built in the positive "
         "because this AOSP has no way to remove an inherited package; a script compares the built image with the list",
         c("device/pacchetti/") + ", " + c("script/prove/controllo-pacchetti.sh")],
        ["<b>Live first</b>", "Everything is tried in the live system first, in QEMU on the build machine and then on the tablet; "
         "installing to disk is a later layer that reuses the same partitions",
         c("live/") + ", " + c("app/installa/")],
        ["<b>SELinux enforcing</b>", "The policy is enforcing from the first boot of the delivered image; services are given precise labels "
         "instead of wide permissions, and what is left over is listed",
         c("device/sepolicy/") + ", " + rif("Security and SELinux")],
        ["<b>Pinned and rebuildable</b>", "Every external component has a version or a commit written in one file; a script can rebuild the "
         "whole tree from nothing (not yet completed end to end, see below)",
         c("versioni") + ", " + rif("Rebuilding from scratch")],
        ["<b>Every problem is written down</b>", "A problem found or solved gets a card with a stable code (for example GRA-15) in one catalogue, "
         "in the same change as the fix; general rules for other devices are collected at its end",
         c("PROBLEMI.md") + ", " + rif("The problem catalogue")],
    ], "«TAB» — The principles of the project")

S3 = p("Two kinds of statement are made in this manual and they are kept apart. What was <b>verified</b> was run, by the checks in "
       + c("script/prove/") + " and in the component folders, in QEMU on the build machine, and by hand on two tablets; what was "
       "<b>not verified</b> is said every time it matters and collected below. The codes are the cards of "
       + c("PROBLEMI.md") + " (" + rif("The problem catalogue") + "), which are the reference for the state of each point; at the "
       "time of writing the catalogue has 456 cards, 56 of them open.", lead=True) + \
    table(["Area", "Verified", "Not verified or open"], [
        ["Boot and live system",
         "The delivery image reaches <code>sys.boot_completed</code> in about 18 s in QEMU (17.8 s measured by the serial-console check); "
         "it starts on the Hi10 X1 and on the Hi10 Max; both the text installer and the touch installer wrote a stick and the "
         "installed system booted (owner's report on test builds, 12 December 2026); the internal Debian disk stays intact",
         "Writing the stick from Windows or macOS (LIV-07); NTFS, ext4 and F2FS sticks (LIV-08); Secure Boot; legacy BIOS; "
         "an update that keeps user data"],
        ["Graphics",
         "Intel Alder Lake-N (Hi10 X1) and Meteor Lake (Hi10 Max) on the tablets; an Intel UHD 770 and an AMD RX 6800 passed through to a virtual "
         "machine on the build machine; virtio-gpu, bochs and simpledrm base screens; the software fallback; forced and missing drivers",
         "Nvidia with NVK is built but never tried (GRA-01); vmwgfx (GRA-02); no public test of ANV or RADV on Android 17 exists (GRA-10); "
         "a driver that starts and then breaks in use is not covered (GRA-17)"],
        ["Touch, screen, windows",
         "Touch and rotation on both tablets; the panel-orientation quirk of the Hi10 X1; automatic windows with keyboard and pointer",
         "Hot-plug of external displays (TOC-08); some desktop-mode behaviours (TOC-04); the exact verse of rotation on a new panel "
         "(TOC-07)"],
        ["Wi-Fi and Bluetooth",
         "Intel CNVi (iwlwifi) and Realtek rtw89 cards; Bluetooth headphones with an Intel AX201; radios simulated with "
         "mac80211_hwsim in QEMU",
         "A long stability measurement (WIF-01); the access-point mode (STR-11, WIF-02); LE Audio (BLU-05); the headset microphone over HFP (BLU-01)"],
        ["Audio",
         "Speakers, built-in digital microphone, wired headphones and USB headsets, confirmed by the owner on the tablet (AUD-01, AUD-22)",
         "Laptops with a DSP (SOF) need topologies the project does not handle (AUD-03)"],
        ["Cameras",
         "Both built-in cameras of the Hi10 X1 through libcamera with the software ISP; a USB webcam on a virtual machine; the camera page in Firefox in QEMU",
         "Orientation of the rear camera in all four rotations (FOT-01); quality is that of a software ISP (FOT-09); a real USB webcam; MJPEG only (FOT-11)"],
        ["Power and sleep",
         "A battery and charger on both tablets; 20 of 20 sleep cycles in QEMU and 6 forced S3 cycles on the tablet",
         "Sleep is not validated on the tablet (SOS-01, SOS-02); the battery icon of the Hi10 Max (BAT-01); a night of consumption"],
        ["Build and rebuild",
         "A full build of the image from the pinned tree; a dry run of the whole rebuild; the rebuild itself ran to step 19 of 22",
         "A complete rebuild from nothing was not finished: the owner deferred it to the next major Android 17 update or to Android 18 (CMP-18)"],
    ], "«TAB» — What has been checked, and where the checking stops") + \
    warn("The state of the project is recorded in " + c("PIANO.md") + " as a table of phases with three boxes each (developed, tested, "
         "validated). At the time of writing several phases of the chapters on peripherals, apps and cameras are developed and "
         "tested but not validated, because a measurement or a piece of hardware is missing (for example a night of sleep, or a real "
         "USB webcam). This manual follows the code and the catalogue; where " + c("PIANO.md") + ", " + c("FATTIBILITA.md") + " or "
         + c("USO.md") + " disagree with the code (they were written before the delivery and talk, for instance, of Chromium as the "
         "browser), the code wins.", "Documents and code.")

S4 = p("A handful of words recur in every chapter. Their names in the code are given in code spans so that they can be searched for. "
       "Many identifiers, folders and scripts keep Italian names (the project was written in Italian); they are quoted as they are "
       "and explained the first time they matter.", lead=True) + \
    table(["Word", "What it is", "In the code", "More"], [
        ["<b>Stage zero</b>", "A small static C program that is the <code>/init</code> of the live ramdisk. It finds the stick, decides RAM or stick, prepares "
         "the partitions and then hands over to the real Android first-stage init, which stays in the ramdisk as "
         + sysf("/init.android"), c("live/stadio-zero/chuwi-live-init.c"), rif("Boot chain and the live system")],
        ["<b>Live</b>", "The system as started from the stick, with <code>/data</code> in RAM", c("live/"), rif("Boot chain and the live system")],
        ["<b>Installed system</b>", "A copy of the same partitions on a disk, with a real <code>/data</code>; marked by the kernel option "
         + c("chuwi.installato=1") + " (property " + c("ro.boot.chuwi_installato") + ")", c("app/installa/motore/chuwi-installa.c"),
         rif("Boot chain and the live system")],
        ["<b>Fragment</b>", "A file " + c("frammento-prodotto.mk") + " (product variables) or " + c("frammento-board.mk") + " (board variables) "
         "that a component drops in its own folder; the product collects them all by itself, so adding a component never touches the main "
         "product file", c("device/raccolta.mk"), rif("Overall architecture")],
        ["<b>Component</b>", "A folder of the repository that brings one function to the image: a hardware service under " + c("hal/")
         + ", an application under " + c("app/") + ", a piece of the device description under " + c("device/")
         + ". <code>script/sincronizza.sh</code> copies each to its place in the AOSP tree", c("script/sincronizza.sh"), rif("Overall architecture")],
        ["<b>Chooser (“scelta”)</b>", "A small service run by init that reads what the kernel found and sets properties: graphics driver, "
         "screen rotation and density, keyboard mode, camera functions", c("grafica/scelta/") + ", " + c("hal/schermo/") + ", " + c("device/tastiera/"),
         rif("Graphics")],
        ["<b>Black box</b>", "A recorder of kernel messages, logcat and periodic snapshots on a spare partition, for development sticks",
         c("app/scatola-nera/"), rif("System apps")],
        ["<b>Build machine</b>", "The computer that compiles AOSP: a Debian 13 machine with about 31 GB of RAM plus swap, a fast NVMe disk with 300-400 GB free, "
         "KVM for QEMU, and optionally a spare graphics card for the passthrough tests", c("SERVER.md"), rif("Building the image")],
        ["<b>Binder, VINTF, APEX, RRO</b>", "Android's inter-process mechanism, the manifest that declares which HALs exist, the updatable modules, and the "
         "resource overlays that change a package's values without rebuilding it", "", rif("Glossary of terms")],
    ], "«TAB» — Basic vocabulary") + \
    p("<b>Three variants of one image.</b> All are built from the same sources; two environment variables decide what is left out. Nothing is "
      "edited between them.") + \
    table(["Variant", "How it is built", "What it contains", "What it is for"], [
        ["<b>Development</b>", "Default: " + c("script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug"),
         "userdebug build; adb over the network on port 5555 (the rule in " + c("device/init.chuwiandroid.rc") + " fires when "
         + sysf("ro.adb.secure") + " is 0); the black box and its two partitions (" + c("chuwi-log") + ", " + c("chuwi-rapporti")
         + "); the Diagnostica application and the diagnosis channel; a 45-second test clip for VLC",
         "Work on the build machine and in QEMU; sticks for the developer"],
        ["<b>Friends</b> (“amici”)", c("CHUWI_IMMAGINE_AMICI=true"),
         "userdebug, but adb needs authorisation and is not offered over the network; no Diagnostica, no Segnalibro tile, no "
         + c("chuwi-rapporti") + " partition, no test clip; the black box stays, invisible, with " + c("chuwi-log"),
         "Test images given to people who try the system and whose logs are read afterwards"],
        ["<b>Delivery</b> (“consegna”)", c("CHUWI_CONSEGNA=true") + " (implies the friends variant), then "
         + c("script/prepara-tablet.sh --consegna"),
         "As friends, and also no black box, no diagnosis channel, no " + c("chuwi-log") + " partition. Firefox, VLC and AOSP INSTALLER stay",
         "The published image, " + c("AOSP-17-V1.0.img")],
    ], "«TAB» — The three variants") + \
    p("The variables that switch components off are read by " + c("device/raccolta.mk") + ", which keeps a list of excluded components "
      "(" + c("CHUWI_COMPONENTI_ESCLUSI") + ") and ignores them everywhere: product fragments, board fragments, SELinux directories, manifests. Other "
      "switches exist for single components: " + c("CHUWI_SCATOLA_NERA=0") + ", " + c("CHUWI_DIAGNOSTICA=0") + " and " + c("CHUWI_INSTALLA=0")
      + " remove the black box, the Diagnostica app and the installer from a build.")

S5 = p("The repository holds the product description, the kernel recipe, the graphics, the hardware services, the applications, the boot "
       "chain, the patches to AOSP, the build and test scripts, the working documents and these manuals. It is public at "
       "github.com/nic-fio/ANDROID-x86 (branch " + c("main") + "). On the build machine its folders are copied into the AOSP tree by "
       + c("script/sincronizza.sh") + " (" + rif("Overall architecture") + ").", lead=True) + tree([
    "ANDROID-x86/",
    "├── device/        # the product: chuwiandroid_x86_64.mk, BoardConfig, fragments, overlays, release flags, base SELinux",
    "│   ├── moduli/    # kernel modules and firmware: ueventd rules, blocklist, board and product fragments",
    "│   ├── live/      # the init rule that points /data at zram; one SELinux file",
    "│   ├── pacchetti/ # the approved list of packages and its explanation",
    "│   └── overlay-*/ # resource overlays: system, wifi, launcher, settings, screen capture",
    "├── kernel/        # base.config, android.config, patch/, build and check scripts for Linux 7.3",
    "├── grafica/       # Mesa build, the graphics chooser service, graphics SELinux, graphics tests",
    "├── hal/           # one folder per hardware function: audio, bluetooth, wifi, sensori, schermo, fotocamera, libcamera, ...",
    "├── app/           # our applications and the packaged ones: installa, primo-avvio, browser, vlc, diagnostica, scatola-nera",
    "├── avvio/         # the disk image builder (GPT, ESP, systemd-boot) and the boot menu",
    "├── live/          # stage zero, the live image builder, the diagnosis channel, live tests",
    "├── patch-aosp/    # patches to the AOSP tree, by component, with the script that applies them",
    "├── script/        # build, sync, rebuild, image preparation, stick writer; prove/ holds the tests",
    "├── banco/         # a Debian kernel with Binder, built to try Android in containers",
    "├── analisi/       # the research notes written before the choices were made",
    "├── prove/         # screenshots and notes of the sessions on the tablet",
    "├── manuals/       # this manual and the User Manual, generated from manuals/sources/",
    "├── versioni       # versions and provenance of every external component",
    "├── PROBLEMI.md · PIANO.md · FATTIBILITA.md · SERVER.md · ANALISI-TABLET.md · USO.md",
], "«FIG» — The repository's folders") + \
    table(["Path", "Contents"], [
        [c("device/"), "The device tree: " + c("AndroidProducts.mk") + ", " + c("chuwiandroid_x86_64.mk") + " (the product), "
         + c("chuwiandroid_x86_64/BoardConfig.mk") + " (the board), " + c("raccolta.mk") + " (how fragments are collected), "
         + c("hal.mk") + " (the stock HALs), " + c("manifest.xml") + ", " + c("fstab.chuwiandroid") + ", the base init file "
         + c("init.chuwiandroid.rc") + ", the sepolicy and the overlays. Details in " + rif("Overall architecture")],
        [c("kernel/"), c("base.config") + " (11,000 lines, derived from Debian's), " + c("android.config") + " (24 numbered sections that "
         "turn Android's needs on), " + c("eccezioni.txt") + " (requirements AOSP has that 7.3 cannot meet), " + c("compila-kernel.sh") + ", "
         + c("prepara-per-aosp.sh") + ", " + c("controlla-config.sh") + ", the patches and QEMU tests. " + rif("The kernel")],
        [c("grafica/"), c("compila-mesa.sh") + ", the service " + c("scelta/") + ", " + c("sepolicy/") + ", " + c("prove/") + ". " + rif("Graphics")],
        [c("hal/"), "Hardware services written for the project, each with a " + c("LEGGIMI.md") + " and a test script: power, audio, Bluetooth, "
         "cameras, libcamera, hardware recognition, screen, sensors, suspend, USB, webcam, Wi-Fi. " + rif("Hardware support")],
        [c("app/"), "Applications: the installer, the first-boot screen (off in the live system), the browser packaging, VLC, the Diagnostica app, "
         "the black box. " + rif("System apps")],
        [c("avvio/"), c("crea-immagine.sh") + " (GPT, EFI partition, systemd-boot, ramdisk), " + c("immagine-da-prodotti.sh") + ", the boot menu "
         "(" + c("menu/voci.conf") + "). " + rif("Boot chain and the live system")],
        [c("live/"), c("stadio-zero/chuwi-live-init.c") + ", " + c("crea-immagine-live.sh") + ", " + c("diagnosi/") + " and the live tests"],
        [c("patch-aosp/"), f"{N_APATCH} patches to AOSP in nine component folders and " + c("applica-patch.sh") + ". " + rif("Changes to AOSP")],
        [c("script/"), "Build, queue, sync, prepare, rebuild, stick writer; " + c("prove/") + " has the tests and the general acceptance run. "
         + rif("Building the image") + ", " + rif("Testing")],
        [c("banco/"), "A Debian kernel with Binder support, built to try Android in containers before the real image existed; not used by the image"],
        [c("analisi/"), "Research notes: module loading, HALs, cameras, Chromium, graphics, desktop mode, the kernel; and a list of defects found in "
         "AOSP and other projects, with our corrections (" + c("difetti-di-terzi.md") + ")"],
    ], "«TAB» — What is in the repository") + \
    note("The working rules of the repository are in " + c("CLAUDE.md") + ". Two of them matter to a reader: the development machine builds and "
         "tests, the tablet is only the device under test; and no change to AOSP is left in the shared tree after a build (" + c("CMP-12")
         + " in " + rif("The problem catalogue") + ").", "Rules of the working copy.")

PARTS = [
    ("Kernel configuration", c("kernel/*.config"), "the Debian-derived base, the Android fragment, the exceptions list",
     lambda f: f.startswith("kernel/") and f.endswith((".config", "eccezioni.txt"))),
    ("Kernel patches", c("kernel/patch/"), f"{N_KPATCH} patches: compatibility, panel orientation, cameras, one logging change",
     lambda f: f.startswith("kernel/patch/")),
    ("Kernel scripts and rigs", c("kernel/"), "build, check, prepare for AOSP, QEMU tests, a fake backlight module",
     lambda f: f.startswith("kernel/")),
    ("Device tree", c("device/"), "product, board, fragments, overlays, SELinux, release flags, wallpapers, keyboard service",
     lambda f: f.startswith("device/")),
    ("Graphics", c("grafica/"), "Mesa build, the chooser, SELinux, tests", lambda f: f.startswith("grafica/")),
    ("Hardware services", c("hal/"), "audio, Bluetooth, Wi-Fi, sensors, screen, power, suspend, cameras, libcamera, recognition",
     lambda f: f.startswith("hal/")),
    ("Applications", c("app/"), "installer, first boot, browser packaging, VLC, Diagnostica, black box",
     lambda f: f.startswith("app/")),
    ("Boot and live", c("avvio/") + ", " + c("live/"), "disk image, menu, stage zero, live builder, diagnosis channel",
     lambda f: f.startswith(("avvio/", "live/"))),
    ("Patches to AOSP", c("patch-aosp/"), "audio, camera, desktop, graphics, settings, suspend, keyboard, touch, Wi-Fi",
     lambda f: f.startswith("patch-aosp/")),
    ("Scripts and tests", c("script/"), "build, sync, rebuild, stick writer, and the tests in " + c("script/prove/"),
     lambda f: f.startswith("script/")),
    ("Debian kernel bench", c("banco/"), "a Debian kernel with Binder", lambda f: f.startswith("banco/")),
    ("Documents and notes", c("PROBLEMI.md") + ", " + c("analisi/") + ", " + c("prove/"),
     "the catalogue, plan, feasibility study, research notes, session notes, " + c("versioni"),
     lambda f: f.startswith(("analisi/", "prove/")) or "/" not in f),
    ("Manual sources", c("manuals/sources/"), "these manuals' generator, style and chapters", lambda f: True),
]

S6 = p("How big AOSP Live is, part by part. The lines are counted from the sources every time the manual is generated: every file kept by git "
       "(binary files and screenshots are left out), plus the manuals' own sources. The AOSP, kernel, Mesa, Chromium and Firefox sources are not "
       "in the repository: it holds what is added to them.", lead=True) + \
    numeri(PARTS, "«TAB» — The project's parts and their line counts") + \
    p(f"By language, the repository has {righe(conta('.c') + conta('.cpp') + conta('.h'))} lines of C and C++, {righe(conta('.sh'))} lines of shell, "
      f"{righe(conta('.java'))} lines of Java, {righe(conta('.mk') + conta('.bp'))} lines of makefiles and Soong files, "
      f"{righe(conta('.patch'))} lines of patches and {righe(conta('.te'))} lines of SELinux rules. The largest single file is the kernel "
      "configuration, which is mostly generated text; the largest body of hand-written code is the set of tests in " + c("script/prove/") + ". "
      "Most files carry comments that give the reason, the measurement or the decision behind a non-obvious line, often with the date; where a "
      "comment and the code disagree, this manual follows the code.")

CHAPTER = ("Introduction and concepts", [
    ("What AOSP Live is and what it promises", S1),
    ("The principles of the project", S2),
    ("What was verified and what was not", S3),
    ("Vocabulary and the three variants", S4),
    ("The repository, folder by folder", S5),
    ("The project in numbers", S6),
])
