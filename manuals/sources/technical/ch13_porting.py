"""Chapter 13 — Porting to other devices. Sources: PROBLEMI.md (section «Regole generali per altri dispositivi» and the cards it cites), FATTIBILITA.md
(reference device, parts tied to the model), the LEGGIMI.md of grafica/, hal/riconoscimento/, hal/schermo/, hal/sensori/, hal/sospensione/, hal/fotocamera/,
hal/wifi/, hal/bluetooth/, device/tastiera/, the hwdb files of hal/sensori/dati/, kernel/prepara-per-aosp.sh, device/moduli/, script/prove/scheda-vera-prepara.sh."""
from build import arrow, box, c, fig, h4, note, p, pill, rif, steps, sysf, table, term, tip, ul, warn, zone

# ── Figure: generic core and model-dependent ring ────────────────────────────
FIG = fig(
    zone(20, 14, 860, 150, "Chosen at boot from what the hardware declares (generic)")
    + box(36, 44, 190, 52, "Graphics driver", "vendor of the GPU, DRM nodes", "navy", 12)
    + box(236, 44, 190, 52, "Display", "density, panel orientation", "navy", 12)
    + box(436, 44, 190, 52, "Keyboard", "chassis type, tablet switch", "navy", 12)
    + box(636, 44, 228, 52, "Recognition service", "DMI, ACPI and PCI to properties", "navy", 12)
    + box(36, 104, 190, 50, "Sensors", "IIO channels, mount matrix", "blue", 12)
    + box(236, 104, 190, 50, "Wi-Fi and Bluetooth", "any nl80211 card, raw HCI", "blue", 12)
    + box(436, 104, 190, 50, "Audio", "card scan, HDA codecs", "blue", 12)
    + box(636, 104, 228, 50, "Health and USB", "battery, hot-plug, webcams", "blue", 12)
    + zone(20, 180, 860, 98, "Tied to the model (a port needs work and a test on the device)")
    + box(36, 210, 190, 54, "Suspend", "S3 or s2idle, wake sources", "amber", 12)
    + box(236, 210, 190, 54, "Rotation entries", "hwdb per board and revision", "amber", 12)
    + box(436, 210, 190, 54, "Integrated cameras", "sensor driver, IPU, helper", "amber", 12)
    + box(636, 210, 228, 54, "Firmware quirks", "wrong ACPI data, DSP audio", "amber", 12),
    900, 292, "«FIG» — What a new device inherits and what has to be done for it")

# ── 13.1 ─────────────────────────────────────────────────────────────────────
S1 = p("AOSP Live is built to start on any x86_64 computer with UEFI firmware, the way a Linux live stick does: one image, the hardware recognised at boot. The Chuwi Hi10 X1 is the reference device, "
       "the one on which everything is tried and refined. The promise is therefore in two halves, and this chapter keeps them apart.", lead=True) + \
    FIG + \
    ul([
        "<b>Generic parts</b> work as far as the generic components reach: they read the vendor of the graphics card, the chassis type, the declared panel size, the card list, and choose. On a machine whose hardware is standard (a recent Intel or AMD graphics card, Intel or Realtek Wi-Fi, HDA audio) nothing has to be written.",
        "<b>Model-dependent parts</b> (suspend, rotation of the sensors, integrated cameras, audio behind a DSP) vary from one device to another; they are guaranteed on the reference tablet only (" + c("FATTIBILITA.md") + ").",
        "<b>The rule of the project.</b> Every fix that came out of the first boot must be generic or, if it concerns one model, isolated and declared as such: when the data the hardware declares is not enough, a command-line parameter is offered, never a file per model. "
        "The exceptions are written down: per-board lines in two hwdb files, one kernel table entry, camera sensor drivers.",
    ]) + \
    note("A port is judged in three steps: it boots to the home screen in QEMU (always true for the generic parts), it boots on the device from the stick, and each hardware group is tried on the device. A pass in the first step proves nothing about the others (" + rif("The QEMU-first method") + ").")

# ── 13.2 ─────────────────────────────────────────────────────────────────────
S2 = p("This is what a new device gets without any change, and the mechanism that decides it. All of it is read at boot, on the device, by small services that start in " + sysf("init") + " before the zygote and write their result into " + sysf("vendor.*") + " properties.", lead=True) + \
    table(["Area", "How the choice is made", "Where"], [
        ["Graphics driver", "reads the PCI vendor of each display adapter and sets the Vulkan driver (intel, radeon, nouveau); waits for the DRM nodes, falls back to software rendering with a visible log line, loads a virtual display if there is no DRM device; picks the card that has the monitor for the compositor", c("grafica/scelta/gpu_scelta.c") + ", " + c("grafica/LEGGIMI.md")],
        ["Display density and orientation", "physical size declared by the panel gives the density once, before the zygote, always clearly above 600 dp; a vertical panel on a landscape device gets a 90-degree fallback if the kernel does not say; external screens use their own values", c("hal/schermo/schermo_scelta.c") + ", " + c("hal/schermo/LEGGIMI.md")],
        ["Touch", "follows the installation rotation of the display for every direct touchscreen, without a per-model configuration file; a touchscreen goes to the internal display if there is one", c("patch-aosp/tocco/")],
        ["On-screen keyboard", "the chassis type decides: tablet and detachable hide the physical-keyboard flag of the PS/2 port, laptops and desktops are left alone, convertibles follow the tablet-mode switch", c("device/tastiera/tastiera_scelta.c")],
        ["Hardware recognition", "a program run by init reads the DMI, ACPI and PCI identities, never waits more than 500 ms and is killed after 700 ms, and publishes " + sysf("ro.vendor.chuwi.hw.*") + " properties (for example " + sysf("ro.vendor.chuwi.hw.rotazione.auto") + ", which switches on automatic rotation only when a verified matrix exists)", c("hal/riconoscimento/LEGGIMI.md")],
        ["Sensors", "an IIO sensor HAL lists what the kernel exposes, matches sensors by channel name and applies the mount matrix, from the kernel or from the hwdb tables, plus the panel orientation read from DRM", c("hal/sensori/")],
        ["Modules and firmware", "ueventd loads the module of each device by its alias; all modules and firmware are uncompressed; dependencies of two-level drivers come from " + sysf("softdep") + " lines; no list of modules per model", c("device/moduli/") + ", " + c("kernel/prepara-per-aosp.sh")],
        ["Wi-Fi", "one library for every nl80211 card (Intel, Realtek, MediaTek, Atheros, Broadcom); the supplicant is patched not to ask for router-requested scans and to start without a P2P device", c("hal/wifi/libwifi_hal_generica.cpp") + ", " + c("patch-aosp/wifi/")],
        ["Bluetooth", "a HAL that talks to the first adapter over the user HCI channel, registered only when an adapter exists", c("hal/bluetooth/")],
        ["Audio", "chooses the ALSA card with an analogue output at every boot, switches on and sets the standard controls by name, loads HDA codec drivers through one generic dependency line", c("hal/audio/") + ", " + c("patch-aosp/audio/")],
        ["Battery and chargers", "a health HAL that is always present, reads the power-supply class under the right labels, and deduces the mains from the battery state when the firmware does not show a charger", c("hal/alimentazione/")],
        ["USB", "hot-plugged sticks (volume daemon with the USB rule), keyboards, mice, sound cards and webcams (MJPEG) work for every controller", c("hal/usb/") + ", " + c("hal/webcam/")],
    ], "«TAB» — The parts that adapt by themselves") + \
    p("The graphics choice shows the rule: it is the only graphics choice the system makes, because EGL, gralloc and the composer are the same for every card, and Android's loader takes exactly one " + sysf("vulkan.<name>.so") + ". "
      "For diagnosis it can be forced with the kernel parameter " + sysf("androidboot.hardware.vulkan=<intel|radeon|nouveau|pastel>") + " (see " + rif("Graphics") + ").")

# ── 13.3 ─────────────────────────────────────────────────────────────────────
S3 = p("These parts cannot be decided from the declared data alone. They need a test on the new device, and sometimes a new entry in the project.", lead=True) + \
    table(["Part", "Why it depends on the model", "What a port may need"], [
        ["Suspend", "the kernel chooses between S3 (deep) and s2idle from the firmware; the sleep modes, wake-up sources and the lid differ; some Wi-Fi chips block the suspend if the network wake is on", "check the sleep modes, run " + c("script/prove/cicli-sospensione.sh") + " on the device, turn on the wake-up of the right input devices; the service " + c("hal/sospensione/") + " does this by class, not by model"],
        ["Sensor orientation", "the mount matrix of the accelerometer depends on how the board was made, even between revisions of the same product name", "a hwdb line keyed on the sensor alias and the DMI board and revision, in " + c("hal/sensori/dati/61-sensor-chuwiandroid.hwdb")],
        ["Panel orientation", "a vertical panel in a landscape tablet; the kernel may say «normal»", "the kernel's panel table (" + c("kernel/patch/schermo/") + "), or the parameter " + sysf("androidboot.chuwi.rotazione=0|90|180|270")],
        ["Integrated cameras", "every sensor needs a kernel driver (and the focus motor driver), a firmware-bridge entry and a libcamera sensor helper; firmware data on position and rotation is often wrong in tablets", "see " + rif("Adding a camera sensor")],
        ["Audio behind a DSP", "devices with a sound DSP (SOF) are not covered by the generic audio HAL: topologies and use-case files are needed", "not done; plain HDA cards work"],
        ["Firmware and quirks", "ACPI tables with wrong values, a charger that never appears, a power button seen twice, a touchscreen that vanishes from the bus with hubs", "isolate the remedy, state it, and offer a parameter"],
        ["Wi-Fi and Bluetooth chips", "each chip needs its firmware in the firmware folder; some need a dependency line; a few misbehave in power save or after a warm restart between systems", "see " + rif("Adding a driver, firmware or dependency")],
        ["Boot menu keys and USB ports", "the key to open the boot menu is the maker's; some USB 3 ports drop the stick while writing", "tell the user; write the stick on a USB 2 port"],
    ], "«TAB» — The parts tied to the model") + \
    warn("Hardware recognised by Linux is not necessarily usable by Android: the sensors, the camera provider and the audio HAL of AOSP are written for emulators, and the project replaces them with generic ones. A new device may still hit an emulator assumption that is not yet known.")

# ── 13.4 ─────────────────────────────────────────────────────────────────────
S4 = p("The first boot of a new device goes best in this order. The steps use what the image already offers: the black box, the Diagnostica report and the serial console.", lead=True) + \
    steps([
        "<b>Firmware.</b> Turn Secure Boot off and check that the firmware is UEFI x86_64. Keep a USB keyboard at hand: the boot menu does not answer touch, and the maker's key for the boot menu is needed once (AVV-05, AVV-06).",
        "<b>Stick.</b> Write the image with the stick writer on a USB 2 port; boot the entry that keeps the system in RAM if the device has about 5 GB or more of memory, otherwise the entry that runs from the stick (LIV-06).",
        "<b>Get a record.</b> Use a development image with the black box and the Diagnostica app: they record the kernel and Android logs and produce a report with, for each component, works, driver with errors, no driver or not found. Without them, use the serial console or the boot diagnosis channel.",
        "<b>Graphics.</b> If the screen stays black, boot with " + sysf("androidboot.hardware.vulkan=pastel") + " (software rendering) to confirm that the rest works, then look at the log of the driver choice before blaming the driver.",
        "<b>Touch and rotation.</b> Check the display is the right way up with the touch following it. If not, give the parameter " + sysf("androidboot.chuwi.rotazione=<degrees>") + " first, and only then add a table entry.",
        "<b>Keyboard.</b> The on-screen keyboard appears on tablets and hides when a physical keyboard is connected. If the chassis type is wrong, force " + sysf("androidboot.chuwi.tastiera=schermo") + " or " + sysf("=fisica") + ".",
        "<b>Network and sound.</b> Look at the Diagnostica entries for Wi-Fi, Bluetooth and audio: a missing firmware file or a missing dependency line shows as «driver with errors» (" + rif("Adding a driver, firmware or dependency") + ").",
        "<b>Sensors.</b> If automatic rotation turns the wrong way or not at all, read the matrix the HAL applied and add a board-and-revision line to the hwdb file (" + rif("Adding a sensor orientation entry") + ").",
        "<b>Suspend, battery, cameras.</b> Try them last; they are the model-dependent ones.",
        "<b>Write it down.</b> Every problem found gets a card in the catalogue, in the same commit as the fix (" + rif("The problem catalogue") + ").",
    ])

# ── 13.5 ─────────────────────────────────────────────────────────────────────
S5 = p("The parameters on the kernel command line are the intended way to adapt to a device without changing the image. They are read by init services and published as properties. Those that adapt the hardware are these (the live and diagnosis parameters are described in " + rif("Boot chain and the live system") + ").", lead=True) + \
    table(["Parameter", "Effect"], [
        [sysf("androidboot.hardware.vulkan=<intel|radeon|nouveau|pastel>"), "forces the Vulkan driver, for diagnosis; " + sysf("pastel") + " is software rendering"],
        [sysf("androidboot.chuwi.rotazione=0|90|180|270"), "sets the orientation of the panel when the kernel does not declare it; touch follows by itself"],
        [sysf("androidboot.chuwi.tastiera=schermo|fisica"), "forces the keyboard case: tablet (on-screen) or laptop (physical)"],
        [sysf("androidboot.chuwi.camere=auto|nessuna|frontale|posteriore|entrambe"), "manual choice of the integrated cameras the system declares, when the detection is not right"],
        [sysf("androidboot.chuwi.finestre=sempre"), "keeps desktop windowing on even without a keyboard and mouse"],
        [sysf("androidboot.chuwi.mostra_tocchi=1"), "shows touches and pointer location, for testing touch (development images)"],
        [sysf("chuwi.sospensione=auto|deep|s2idle"), "chooses the suspend mode; the default leaves the choice to the kernel (s2idle if the firmware declares low-power idle, deep otherwise)"],
        [sysf("chuwi.bt_risveglio=0"), "turns off the Bluetooth wake-up set up by the suspend service"],
        [sysf("chuwi.scatola_nera=0"), "turns the black box off"],
        [sysf("chuwi.diagnostica=0"), "turns the Diagnostica app off"],
    ], "«TAB» — Command-line parameters that adapt the hardware") + \
    p("The most important rule is that of the project: <i>when what the hardware declares is not enough, offer a parameter, never a file per model</i> (COM-01). A parameter proved on one device can later become an automatic choice, as happened to the keyboard of convertibles.")

# ── 13.6 ─────────────────────────────────────────────────────────────────────
S6 = p("Most failures on a new device are missing modules, firmware or dependencies. Android has no " + sysf("modprobe") + " that a driver can call, and its init loads modules only by alias, so the following rules decide whether a card works.", lead=True) + \
    table(["Need", "What to do", "Why"], [
        ["A new built-in or module option", "edit " + c("kernel/base.config") + " or " + c("kernel/android.config") + ", run " + c("kernel/controlla-config.sh") + " on the result; AOSP options the mainline kernel lacks are listed in " + c("kernel/eccezioni.txt") + " with the reason", "the checker compares with AOSP's requirements and the project's decisions"],
        ["Modules", "keep them uncompressed; install in the vendor module folder; things needed to mount partitions stay built in", "init, ueventd and the module library do not decompress (KER-06, KER-12)"],
        ["Firmware", "uncompressed in the firmware folder, one copy of each file, the firmware path on the kernel command line", "the firmware package is built by " + c("kernel/prepara-per-aosp.sh") + " from a pinned linux-firmware release (KER-14)"],
        ["A driver that asks for other modules", "add a " + sysf("softdep") + " line (pre: for the first modules, post: for those after), by driver name; verified by " + c("script/prove/prova-softdep.sh"), "without it the interface is not created (iwlwifi, brcmfmac, HDA codecs: WIF-11, AUD-10)"],
        ["A module without a device", "load it at boot or make it built in (filesystems, crypto, cfg80211, ccm, bluetooth)", "nothing loads it by alias (KER-18)"],
        ["A module that must not load", "add it to " + c("device/moduli/blocklist.txt") + " with the reason", "for example the PC speaker as card 0, or a module that blocks the cold boot"],
        ["A slow or time-out module", "block by alias and load explicitly in the background right after the cold boot", "a slow module in the cold boot delays ueventd and init (AVV-17)"],
    ], "«TAB» — Adding a driver, firmware or dependency") + \
    tip("After changing the kernel, rebuild it with " + c("kernel/compila-kernel.sh") + ", run " + c("kernel/prepara-per-aosp.sh") + " (it checks the dependency files) and then the kernel test in QEMU, before building AOSP.")

# ── 13.7 ─────────────────────────────────────────────────────────────────────
S7 = p("Sensors are recognised by channel name; their orientation comes from a mount matrix. When the matrix declared by the kernel is missing or wrong for a board, the project adds one line, keyed on the board and its revision, to its own hwdb file, which is read after systemd's.", lead=True) + \
    steps([
        "Read the board identity the recognition service published (the DMI properties of the family " + sysf("ro.vendor.chuwi.hw.*") + ": vendor, product, board and board version) and the ACPI alias of the accelerometer.",
        "See whether systemd's table already has an entry for the model, in " + c("hal/sensori/dati/60-sensor.hwdb") + " (it is systemd's file, kept unchanged).",
        "Add a block to " + c("hal/sensori/dati/61-sensor-chuwiandroid.hwdb") + ": a key line of the form " + sysf("sensor:modalias:acpi:<alias>*:dmi:*:svn<vendor>*:pn<product>:*:rn<board>:rvr<revision>:*") + ", then " + sysf("ACCEL_MOUNT_MATRIX=") + " with the nine numbers. Write why in a comment: which tablet, which revision, how it was measured.",
        "Check that the new line wins over systemd's and that our reader agrees with systemd's: " + c("hal/sensori/prova/confronta-hwdb.sh") + " (last line CONFRONTO HWDB: SI).",
        "Build, and verify on the real device in landscape and portrait (a matrix wrong by 90 degrees is the usual error). When the entry is right, it should be offered to systemd upstream and later dropped here.",
    ]) + \
    p("The hwdb files are read from the vendor folder " + sysf("/vendor/etc/chuwi-sensori/") + " in file-name order, so " + c("hal/sensori/dati/61-sensor-chuwiandroid.hwdb") + " wins over systemd's " + c("hal/sensori/dati/60-sensor.hwdb") + " for the same property. "
      "Two cautions from the catalogue: a systemd entry for a model may not hold for every board revision under the same name (SEN-03), and a line wrong by 90 degrees makes rotation turn wrongly, so it must be checked on the real device (SEN-04). "
      "The matrices of systemd are in Linux convention with x and y opposite to Android's; the HAL applies the conversion itself.")

# ── 13.8 ─────────────────────────────────────────────────────────────────────
S8 = p("The integrated cameras of a tablet are the least portable part. A camera works only when a chain of five links is complete; each is a separate piece of work.", lead=True) + \
    table(["Link", "What it is", "Where it lives"], [
        ["1. Kernel driver", "a driver for the image sensor (and for the focus motor, if any), written to the interface libcamera expects: orientation, selection API, blanking and pixel-rate controls, power-down across suspend", c("kernel/patch/fotocamere/")],
        ["2. Firmware bridge", "an entry that tells the Intel IPU bridge the sensor's link frequencies and lanes", c("kernel/patch/fotocamere/")],
        ["3. Camera ISP firmware", "the proprietary IPU6 firmware file, needed by the driver at probe", c("kernel/prepara-per-aosp.sh")],
        ["4. libcamera helper", "a sensor helper (gain model) and a properties entry (without them, dark and greenish images)", c("hal/libcamera/patch/")],
        ["5. Position and rotation", "the firmware's values are used; if they are wrong, an entry in the HAL configuration with the libcamera id of the camera and the correct values", c("hal/fotocamera/camera_hal.yaml")],
    ], "«TAB» — The links of the camera chain") + \
    ul([
        "<b>USB webcams</b> need nothing beyond the generic path: they work if they send MJPEG, because AOSP's external camera HAL accepts only MJPEG and Z16. Their " + sysf("/dev/video*") + " ids are not stable, so no lists by id.",
        "<b>A product with no integrated cameras</b> must turn off the declared camera features with the build switch " + c("CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI") + " (set to false); on the image the features are in two APEX modules and a service decides per camera at boot (FOT-41, FOT-44).",
        "<b>Verify on the device</b>, not on the declared value: the preview in the four rotations, and a photo after a suspend, because the sensors and the IPU must be powered down and up again across system sleep (FOT-28, FOT-39).",
    ])

# ── 13.9 ─────────────────────────────────────────────────────────────────────
S9 = p("A product other than the Chuwi reference can be added by building another target that inherits the same components, without copying them. This is a plan from how the tree is organised, not a procedure that has been exercised: the second device tried, the Hi10 Max, runs the same image.", lead=True) + \
    steps([
        "Create a product definition next to " + c("device/chuwiandroid_x86_64.mk") + " and register it in " + c("device/AndroidProducts.mk") + "; the board file in " + c("device/chuwiandroid_x86_64/BoardConfig.mk") + " sets partition sizes, kernel and modules, and can be reused.",
        "Leave the components collected by " + c("device/raccolta.mk") + " as they are; exclude with " + c("CHUWI_COMPONENTI_ESCLUSI") + " the ones that do not apply (for example the integrated cameras on a PC).",
        "Switch the product features to the hardware with the build switches (" + c("CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI") + ", " + c("CHUWI_SENSORI_FUNZIONI") + "), and add the board's hwdb lines and kernel table entry only after seeing the problem on the device.",
        "Build, write the stick, and walk through " + rif("First boot on a new device") + ". Run the tests that can run (" + rif("The catalogue of test scripts") + ").",
    ]) + \
    h4("Limits to state") + \
    ul([
        "<b>The work root.</b> The scripts use one fixed work root path, held in a variable at the top of each (" + sysf("LAVORO") + "). Moving the project to another machine or folder means changing it in every script; there is no common configuration file yet.",
        "<b>The build machine.</b> The tests assume an Intel host with KVM; the hybrid-CPU pinning and the passthrough bench are written for the reference machine.",
        "<b>Not guaranteed.</b> Suspend, rotation entries and integrated cameras on other models; Nvidia cards (NVK, never tried on a real card); audio behind a DSP; ARM-only apps (no translator).",
        "<b>The installed system.</b> The installer (" + rif("System apps") + ") was tested in QEMU; its use on devices other than the reference is not verified.",
    ])

CHAPTER = ("Porting to other devices", [
    ("What a port means", S1),
    ("What adapts by itself", S2),
    ("What depends on the model", S3),
    ("First boot on a new device", S4),
    ("Parameters that adapt the hardware", S5),
    ("Adding a driver, firmware or dependency", S6),
    ("Adding a sensor orientation entry", S7),
    ("Adding a camera sensor", S8),
    ("Defining a new product", S9),
])
