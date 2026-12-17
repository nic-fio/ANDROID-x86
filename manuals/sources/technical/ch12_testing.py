"""Chapter 12 — Testing. Sources: script/prove/ (collaudo.sh with its catalogue and gate table, collaudo-manuale.md, check-capitolo-1.sh,
collaudo-prova-finta.sh, avvio-qemu.sh, scheda-vera-prepara.sh, scheda-vera-avvia.sh, misure-gate.sh, rifiuti-selinux.sh, and the single tests),
script/avvia-emulatore.sh, script/leggi-scatola-nera.sh, live/prove/ (prova-live.sh, prova-live-seriale.sh, prova-installa-testo.sh, prova-motore-installa.sh),
grafica/prove/, the prova-*.sh scripts of the components, script/rete-anti-regressione/flusso.js, prove/sessione-*.md, SERVER.md (emulator hangs),
CLAUDE.md (command list), PROBLEMI.md (section «Strumenti e prove», STR-01..STR-05, STR-18, STR-33, AVV-09), PIANO.md (gate records)."""
from build import arrow, box, c, fig, h4, note, ol, p, rif, steps, sysf, table, tip, ul, warn, zone

# ── Figure ───────────────────────────────────────────────────────────────────
LAYERS = fig(
    zone(20, 14, 860, 76, "Build machine (no real hardware of the product)")
    + box(36, 40, 190, 40, "Reference emulator", "AOSP's own emulator", "dark", 12)
    + box(246, 40, 190, 40, "Plain QEMU bench", "our image, simulated devices", "blue", 12)
    + box(456, 40, 190, 40, "Start-up tests", "serial console, closed adb", "blue", 12)
    + box(666, 40, 198, 40, "General test", "collaudo.sh, one at a time", "navy", 12)
    + arrow(227, 60, 244, 60) + arrow(437, 60, 454, 60) + arrow(647, 60, 664, 60)
    + zone(20, 104, 860, 76, "Real graphics cards in a virtual machine (VFIO passthrough, optional)")
    + box(36, 130, 400, 40, "Intel integrated GPU of the machine", "test image + driver check", "green", 12)
    + box(456, 130, 408, 40, "AMD discrete GPU", "driver check, frames, codecs", "green", 12)
    + zone(20, 194, 860, 76, "The device under test (Chuwi tablets, written stick)")
    + box(36, 220, 400, 40, "Scripts from the machine over adb", "scripts that wait for the tablet", "amber", 12)
    + box(456, 220, 408, 40, "Manual tests by a person", "collaudo-manuale.md, one entry per gate", "amber", 12)
    + arrow(450, 92, 450, 102, "#94a3b8", True) + arrow(450, 182, 450, 192, "#94a3b8", True),
    900, 284, "«FIG» — The layers of testing: first on the build machine, then with real graphics, then on the tablet")

# ── 12.1 ─────────────────────────────────────────────────────────────────────
S1 = p("There is no unit-test suite for a whole operating system image; the tests are scripts that boot the image, ask it questions, and end with a verdict line. They are organised in layers, from the cheapest to the dearest, "
       "and a change goes up through them in order: a change is tried in QEMU on the build machine first, and on the tablet only after.", lead=True) + \
    LAYERS + \
    ul([
        "<b>The gate.</b> The development plan is divided into phases, and each phase ends with a <i>gate</i>: a test that must have been run and passed, a ticked box in the plan's board and a line in its gate log. "
        "A phase is not done until this is written. There are 32 gates (1.0 to 1.6, 2.1 to 2.6, 3.1 to 3.7, 4.1 to 4.7, 5.1 to 5.5), numbered after the chapters of the plan (boot and kernel, live image, hardware, apps, cameras).",
        "<b>Every test has a verdict line.</b> The last line of its output is a fixed phrase ending with SI or NO (" + rif("Reading a verdict") + ").",
        "<b>QEMU is not hardware.</b> A pass in QEMU means that the software did not regress; it does not prove a driver on a real chip (STR-18). Hardware-specific changes need a trial on similar hardware.",
        "<b>One at a time.</b> Tests share ports, the sound Loopback card, virtual-machine slots and the CPU; they run one after another, and a wrapper checks that no build or virtual machine is left running before starting the next.",
    ])

# ── 12.2 ─────────────────────────────────────────────────────────────────────
S2 = p("The first reference is AOSP's own emulator, built from the same tree with the reference target; it shows that the toolchain, the KVM setup and the machine are sound, independently of our product. "
       "The second is plain QEMU running our image, with the kernel and ramdisks of our build and virtual devices that stand in for the real ones.", lead=True) + \
    h4("The reference emulator") + \
    p(c("script/avvia-emulatore.sh") + " " + sysf("<target> [seconds]") + " starts the emulator included in AOSP (no window, no audio, KVM), waits for " + sysf("sys.boot_completed") + " and saves a screenshot; last line "
      + c("AVVIO: SI") + " or " + c("AVVIO: NO") + " with the reason; " + c("--ferma") + " stops it. It was an unreliable reference at first: in the first trials 2 boots in 8 hung. The cause, shown in 40-boot series and in two logs, is a timing defect in the emulator's "
      + sysf("GLAsyncSwap") + " function, which uses the " + sysf("goldfish_sync") + " driver of the emulator's own 6.12 kernel. The remedy built into the script: the emulator starts with " + sysf("-feature -GLAsyncSwap") + "; adb is started before the emulator; and on a hybrid CPU the emulator is pinned to the fast cores (read from "
      + sysf("/sys/devices/cpu_core/cpus") + ", no fixed list; " + c("EMULATORE_CPU=libero") + " removes it). Final series: 40 of 40 and 20 of 20 boots good. " + c("script/prove/avvii-di-fila.sh") + " repeats this (gate 1.0).") + \
    h4("The plain QEMU bench") + \
    p(c("script/prove/avvio-qemu.sh") + " is the bench used by almost every other test. It starts our image in QEMU with KVM and no window, waits until " + sysf("adb shell getprop sys.boot_completed") + " answers 1 (adb over a forwarded port) and saves a screenshot. Last line "
      + c("AVVIO: SI") + " or NO. The products are never modified: each disk is a qcow2 overlay, deleted at shutdown.") + \
    table(["Mode", "How it boots", "Used for"], [
        ["Products folder", "QEMU loads the kernel and ramdisks directly and the partitions from one composed GPT disk (" + sysf("super") + ", " + sysf("metadata") + ", " + sysf("userdata") + "), or from the four virtio disks of an emulator-style target", "gates 1.1 to 1.3 and most tests of later chapters"],
        [c("--disco <image> --uefi"), "one disk image booted by UEFI firmware (OVMF), no kernel handed over: the boot chain is the real one, with systemd-boot", "gate 1.4 and the live-image tests; the disk is attached as NVMe by default (Android finds its boot disk only for mmc, nvme or scsi, not virtio-blk, AVV-13)"],
    ], "«TAB» — The two modes of avvio-qemu.sh") + \
    ul([
        "<b>Defaults.</b> q35 machine, 4 virtual CPUs, 4096 MB of RAM, standard VGA, SELinux as the image sets it (enforcing). Variables " + c("QEMU_MEM") + ", " + c("QEMU_SMP") + ", " + c("QEMU_MACCHINA") + ", " + c("QEMU_DISCO_TIPO") + " (virtio, nvme, usb as a stick, sata), " + c("QEMU_VGA") + ", " + c("QEMU_PORTA_ADB") + " (default 5575), " + c("QEMU_EXTRA") + ", " + c("QEMU_CMDLINE") + ".",
        "<b>Overrides replace, they do not add.</b> Android reads only the first " + sysf("androidboot.selinux") + ": to boot permissive use the options that replace the parameter, such as " + c("QEMU_SELINUX=permissive") + " (AVV-07). The standard checks never set any of these variables, so that SELinux is enforcing in every test.",
        "<b>Hybrid hosts.</b> As for the emulator, QEMU is pinned to the fast cores and adb is started first (" + c("QEMU_CPU_HOST") + " changes it).",
        "<b>Simulated devices.</b> Wi-Fi is tested on " + sysf("mac80211_hwsim") + " radios, Bluetooth on a virtual controller (root-canal) bridged to " + sysf("vhci") + ", cameras on " + sysf("vimc") + " and a fake USB webcam module, sensors on simulated IIO devices, the backlight on a fake driver, the microphone on the Loopback card. "
        "The real drivers (the cameras' ISP and IPU6, the Wi-Fi firmware, the sound codec) are not exercised, and defects that only they show appear only on the tablet.",
    ]) + \
    note("A test that fails at random must be traced to an emulator cause before looking for faults in our code (AVV-09, STR-33). Tests of a boot that hangs should keep the guest log even when they pass; this is proposed, not done (STR-03).")

# ── 12.3 ─────────────────────────────────────────────────────────────────────
S3 = p("The catalogue of the general test (the function " + sysf("catalogo") + " inside " + c("script/prove/collaudo.sh") + ") lists 46 automatic tests and 2 that need real graphics hardware. Each row has a name, a script, the verdict "
       "line that means a pass and the gates it serves. The table groups them by chapter of the plan; paths are relative to the repository.", lead=True) + \
    table(["Script", "Verdict line", "What it proves", "Gate"], [
        "Boot and kernel",
        [c("script/prove/check-capitolo-1.sh"), "CHECK CAPITOLO 1: SI", "runs the chapter-1 tests in sequence (" + rif("The chapter-1 check") + ")", "1.1-1.6, 5.1"],
        [c("script/prove/avvii-di-fila.sh"), "AVVII DI FILA: SI", "20 boots in a row of the reference emulator", "1.0"],
        [c("kernel/prova-kernel-qemu.sh"), "KERNEL: SI", "our kernel in QEMU: disks, simpledrm, firmware", "1.2, 1.3"],
        "Live image, diagnosis, display",
        [c("avvio/menu/prova-menu.sh"), "MENU: SI", "every boot entry carries its parameter", "2.1"],
        [c("live/prove/prova-live.sh"), "LIVE: SI", "the live stick image with 8 GB (RAM mode, stick removed while running) and 4 GB of RAM", "2.1"],
        [c("script/prove/disco-intatto.sh"), "DISCO INTATTO: SI", "the internal disk has the same fingerprint before and after (run with 8 and 4 GB)", "2.1, 2.6"],
        [c("live/prove/prova-live-schermo.sh"), "LIVE SCHERMO: SI", "every boot entry reaches the home screen with the display", "2.1, 2.5"],
        [c("live/diagnosi/prova-diagnosi.sh"), "DIAGNOSI: SI", "diagnosis channel: broken boot, healthy boot, missing parameter, late USB network", "2.2"],
        [c("live/diagnosi/prova/prova-live-tablet.sh"), "LIVE DIAGNOSI: SI", "a real live image as on the tablet: logs to the receiver and on the stick", "2.2"],
        [c("script/prove/prova-scatola-nera.sh"), "PROVA SCATOLA NERA: SI", "black box on and off, records on the stick (with " + c("--solo B,C,D,E,F") + " for the friends variant)", "2.2"],
        [c("script/prove/prova-scrivi-chiavetta.sh"), "PROVA SCRIVI CHIAVETTA: SI", "the stick writer's safety checks and verification", "2.3"],
        [c("hal/schermo/prova-schermo.sh"), "SCHERMO: SI", "density, orientation and touch with different displays", "2.5"],
        "Hardware chapters",
        [c("hal/wifi/prova-wifi.sh"), "WIFI: SI", "scan, WPA2, WPA3, DHCP on simulated radios; also without a P2P device (" + c("--senza-p2p-device") + ")", "3.1"],
        [c("script/prove/prova-softdep.sh"), "SOFTDEP: SI", "module dependencies of the Wi-Fi drivers", "3.1"],
        [c("script/prove/prova-analizza-fase.sh"), "PROVA ANALIZZA-FASE: SI", "analysis of missed beacons on synthetic data", "3.1"],
        [c("hal/bluetooth/prova-bluetooth.sh"), "BLUETOOTH: SI", "Bluetooth with a virtual adapter", "3.2"],
        [c("hal/audio/prova-audio.sh"), "AUDIO: SI", "loudspeakers: virtual HDA card recorded to a file", "3.3"],
        [c("script/prove/prova-microfono.sh") + ", " + c("script/prove/prova-microfono-voce.sh"), "MICROFONO: SI, MICROFONO VOCE: SI", "built-in microphone with a known tone, then with spoken voice through the Loopback card, sources MIC and VOICE_COMMUNICATION", "3.3"],
        [c("hal/audio/prova-usb.sh") + ", " + c("hal/audio/prova-jack.sh"), "AUDIO USB: SI, JACK SIMULATO: SI", "USB sound card hot-plugged; wired headphones simulated with uinput", "3.3"],
        [c("script/prove/prova-filtro-apertura.sh"), "FILTRO APERTURA: SI", "the audio HAL's input filter on real WAV files", "3.3"],
        [c("hal/sensori/prova-sensori.sh"), "SENSORI: SI", "simulated IIO sensors: list, rotation, matrices", "3.4"],
        [c("hal/alimentazione/prova-alimentazione.sh"), "ALIMENTAZIONE: SI", "battery, charger and keys, also with no battery", "3.5"],
        [c("grafica/prove/prova-retroilluminazione.sh"), "RETROILLUMINAZIONE: SI", "a fake backlight over its whole range", "3.5"],
        [c("script/prove/cicli-sospensione.sh"), "CICLI SOSPENSIONE: SI", "20 suspend/resume cycles, reboot and shutdown from the menu", "3.6"],
        [c("hal/sospensione/prova/prova-host.sh"), "PROVA HOST SOSPENSIONE: SI", "the suspend service on a fake sysfs", "3.6"],
        [c("hal/usb/prova-usb.sh"), "USB: SI", "sticks, keyboard and mouse hot-plugged", "3.7"],
        "Apps",
        [c("app/browser/prova-browser.sh"), "BROWSER: SI", "Firefox and the system WebView: packages, active WebView, a page, the test app", "4.1, 4.2"],
        [c("script/prove/prova-tastiera-schermo.sh"), "TASTIERA SCHERMO: SI", "on-screen keyboard in text fields on four chassis types", "4.1"],
        [c("script/prove/giro-app.sh"), "GIRO APP: SI", "base apps, test APKs, Settings entries, dead ends", "4.3, 4.7"],
        [c("app/primo-avvio/prova-primo-avvio.sh"), "PRIMO AVVIO: SI", "first-run screen: touch, mouse, keyboard, skip", "4.4"],
        [c("script/prove/prova-finestre.sh"), "FINESTRE: SI", "automatic windowing with keyboard and mouse hot-plugged", "4.5"],
        [c("script/prove/prova-diagnostica.sh"), "PROVA DIAGNOSTICA: SI", "Diagnostica: zip report, FAT partition, no serial number, no MAC", "4.6"],
        [c("script/prove/prova-schermata-vuota.sh"), "PROVA SCHERMATA VUOTA: SI", "home screen without pinned icons, Firefox the default browser", "4.7"],
        [c("script/prove/prova-microfono-browser.sh") + ", " + c("script/prove/orologio-uscita-qemu.sh") + ", " + c("script/prove/prova-pagina-microfono-qemu.sh") + ", " + c("script/prove/prova-sequenza-rete-qemu.sh"), "MICROFONO BROWSER: SI, OROLOGIO USCITA: SI, PAGINA MICROFONO QEMU: SI, PROVA SEQUENZA RETE QEMU: SI", "browser audio: processing on and off, the Web Audio clock at real speed, the microphone page, the network sequence with voice and audio (all run on Firefox)", "3.3, 4.1"],
        "Cameras",
        [c("script/prove/prova-libcamera.sh"), "LIBCAMERA: SI", "libcamera lists and saves frames from the virtual camera, also in its own SELinux domain", "5.2"],
        [c("script/prove/prova-fotocamera-hal.sh"), "FOTOCAMERA HAL: SI", "one libcamera-type camera, preview from cameraserver, three opens", "5.3"],
        [c("script/prove/prova-webcam.sh"), "WEBCAM: SI", "fake USB webcam plugged and unplugged, preview", "5.4"],
        [c("script/prove/prova-pagina-fotocamera-qemu.sh"), "PAGINA FOTOCAMERA QEMU: SI", "a test page in Firefox: preview, photo, recording, local video call", "5.5"],
        "With real graphics (only with --hardware)",
        [c("grafica/prove/prova-banco-intel.sh"), "BANCO INTEL: SI", "the machine's Intel GPU passed to a virtual machine: driver intel, no crash", "2.4"],
        [c("grafica/prove/prova-scheda-vera.sh"), "SCHEDA VERA: SI", "the AMD card passed through: driver radeon, no crash, frames, codecs", "1.5"],
    ], "«TAB» — The automatic tests of the general test") + \
    p("Other scripts are not in the catalogue because they need a person, the tablet itself or a special set-up, or because they test the build and the installer: " + c("live/prove/prova-installa-testo.sh") + " (PROVA INSTALLA TESTO), "
      + c("live/prove/prova-motore-installa.sh") + " (PROVA MOTORE INSTALLA), " + c("app/installa/prova-installa-app.sh") + " (PROVA INSTALLA APP), " + c("script/prove/prova-init-dev-config.sh") + ", " + c("script/prove/rifiuti-selinux.sh") + ", " + c("script/prove/prova-esc.sh") + ", "
      + c("script/prove/prova-codec.sh") + ", " + c("script/prove/prova-scrcpy.sh") + ", " + c("script/prove/prova-camere-funzioni.sh") + ", " + c("script/prove/prova-qsb.sh") + ".") + \
    note("What each test checks in detail is written in the header comment of its script and in the " + c("LEGGIMI.md") + " of its component, and is not repeated here. The installer tests are described in " + rif("System apps") + ".")

# ── 12.4 ─────────────────────────────────────────────────────────────────────
S4 = p("Every test script follows the same contract, so that a wrapper can run any of them (" + rif("Conventions shared by the build scripts") + "). A script either stays in the foreground until it ends, or detaches into the background and leaves its verdict in its log.",
       lead=True) + \
    table(["Item", "Convention"], [
        ["Verdict", "the last line: a fixed phrase and SI (pass) or NO (fail) with a reason in brackets, for example " + c("LIVE SERIALE: SI (boot_completed at 17.8 s)") + ". Some tests append details in brackets after SI."],
        ["Exit code", "0 = pass, 1 = fail, 2 = wrong call. A failed step in a long script never turns into a pass."],
        ["Help and status", c("--help") + " on every script; " + c("--stato") + " on those that run in the background; " + c("--ferma") + " on those that start a virtual machine."],
        ["Test-only variables", c("QEMU_*") + ", " + c("LIVE_*") + " and so on, documented in each " + c("--help") + "; the standard runs do not set them."],
        ["Logs", "in the logs folder of the work root, with one folder per run for the tests that keep screenshots and guest logs."],
        ["Self-check", "some tests can check themselves: " + c("disco-intatto.sh --autoverifica") + " changes the disk on purpose and answers AUTOVERIFICA: SI only if it notices."],
    ], "«TAB» — How a test reports") + \
    warn("A status file that says FINITO OK means that the script ended, not that the test passed. Always read the verdict line.")

# ── 12.5 ─────────────────────────────────────────────────────────────────────
S5 = p(c("script/prove/check-capitolo-1.sh") + " " + sysf("<products folder>") + " repeats, on any products folder, the tests of gates 1.1 to 1.6 with the criteria written in the plan's gate log, plus the Esc and codec tests. "
       "It is the quickest way to see that a build still boots and still meets the basics; about an hour and a half; last line " + c("CHECK CAPITOLO 1: SI") + " or NO with the number of failed tests, preceded by a table test, verdict, log.", lead=True) + \
    table(["Part", "What it runs", "Pass criteria (summary)"], [
        ["0", c("sincronizza.sh --verifica"), "the copies in use equal the project copy (COPIE: SI); if not, the rest still runs but its results are not valid"],
        ["1.1", c("avvio-qemu.sh") + " on the products", "AVVIO: SI; the property AOSP/chuwiandroid_x86_64; the software Vulkan driver in use; the same process ids of system_server and launcher after 300 s; no crash, ANR or watchdog in the log"],
        ["1.2", "same boot", "running kernel 7.3.0-aosp-live and equal to the one built; the config checker says CONFIG: OK; no AddTidToCgroup errors, no failed PSI triggers, no unloaded BPF programs beyond the accepted ones"],
        ["1.3", c("moduli-automatici.sh"), "MODULI: SI (modules and firmware load by themselves)"],
        ["1.4", c("avvio/immagine-da-prodotti.sh") + " then " + c("avvio-qemu.sh --disco --uefi"), "IMMAGINE: OK and a UEFI boot from NVMe and from USB, with no kernel handed over by hand"],
        ["1.5", c("grafica/prove/prova-grafica-qemu.sh") + " cases virtio, std, forced, none (vkms), simpledrm; " + c("prova-scelta.sh"), "each case boots and the driver chosen is the expected one"],
        ["1.6", c("controllo-pacchetti.sh --richiedi-approvato") + " and " + c("misure-gate.sh"), "PACCHETTI: SI; the three measures: image size, RAM at rest, boot time"],
        ["extra", c("prova-esc.sh") + ", " + c("prova-codec.sh"), "Esc means back; codecs present"],
    ], "«TAB» — What the chapter-1 check runs") + \
    p("Every test that boots Android must show " + sysf("SELinux: Enforcing") + " in its log. The check does not set any of the variables that change the default and removes them if they are in the environment. The test with the real RX 6800 card is not included: the command is printed at the end.") + \
    h4("The package check") + \
    p(c("script/prove/controllo-pacchetti.sh") + " compares the packages of an image with " + c("device/pacchetti/elenco-approvato.txt") + " and looks for Google or proprietary components; last line " + c("PACCHETTI: SI") + ". "
      "It is the check that keeps the image «ultra-minimal and without Google services»: a package not in the approved list, or a Google one, fails it. It is part of delivering an image (" + rif("Cutting a delivery image") + ").")

# ── 12.6 ─────────────────────────────────────────────────────────────────────
S6 = p(c("script/prove/collaudo.sh") + " " + sysf("<products folder>") + " is the general test: it runs, in sequence and one at a time, all the automatic tests of the catalogue (" + rif("The catalogue of test scripts") + ") on the given products, waits for the real end of each, and writes a summary with one line per test, the gate table and the last line "
       + c("COLLAUDO: SI") + " or " + c("COLLAUDO: NO") + " with the failed tests. It detaches into the background, takes many hours (the chapter-1 check alone is about an hour and a half) and is the test that must pass before an image is declared good.", lead=True) + \
    ul([
        "<b>How it waits.</b> Test scripts are of two kinds: those that stay in the foreground (the verdict is the end of their output) and those that detach (the verdict is in the log, the status file only says that they ended). Before launching a detaching one, the wrapper sets its status to «waiting» so as not to trust an old file; if it is still «waiting» after the launch the script did not start (NO); "
        "if it stays «running» but its lock is free three checks in a row the process died (NO). Every test has a time limit.",
        "<b>Before every test.</b> It checks that no build or queue job holds a lock, that no QEMU machine is running and that the Loopback sound card is free, then pauses (30 seconds by default). If a machine is left running after a test the whole run stops with NO without switching off anything that is not its own.",
        "<b>Stick images.</b> The live images used by several tests are created once, in a work folder named after the date, with " + c("live/crea-immagine-live.sh") + " (or " + c("--live DIR") + " reuses ready ones).",
        "<b>Variants.</b> With delivery products (the marker file CONSEGNA in the folder) the Diagnostica, black-box and tablet-diagnosis tests are not run («not applicable») and the result stays complete; with friends products (AMICI) Diagnostica, the black box with its tile and the empty-home test are skipped, and the black-box test runs with its friends parts instead.",
        "<b>Hardware section.</b> " + c("--hardware --rx6800 <BDF>") + " adds the Intel bench and the AMD card, which need the cards prepared with root beforehand (" + rif("Tests that need real hardware") + ").",
        "<b>Partial runs.</b> " + c("--solo a,b") + ", " + c("--da <test>") + " and " + c("--salta a,b") + " select tests; the verdict is then " + c("COLLAUDO PARZIALE: SI") + " or NO.",
        "<b>Dry run.</b> " + c("--a-secco") + " lists tests and commands and checks that the scripts exist and that every gate has at least one test, without launching anything (last line COLLAUDO A SECCO: SI or NO).",
    ]) + \
    table(["Option", "Effect"], [
        [c("--stato"), "state of the last run, the current test, last log lines"],
        [c("--manuale"), "prints the list of manual tests"],
        [c("--copertura"), "gate-to-test table and a consistency check with the plan (COPERTURA: SI or NO)"],
        [c("--tabella"), "the same table in Markdown, the one pasted at the top of " + c("script/prove/collaudo-manuale.md") + "; regenerate after any change of the catalogue"],
        [c("--pausa S"), "pause between tests (default 30 s)"],
        [c("--riferimento NAME"), "emulator target used by the repeated-boot test"],
        [c("--catalogo FILE"), "use a catalogue of invented tests (only to test the wrapper itself)"],
    ], "«TAB» — More options of collaudo.sh") + \
    p(c("script/prove/collaudo-prova-finta.sh") + " tests the wrapper itself with a catalogue of invented tests: no virtual machine, about 3 minutes, last line " + c("PROVA COLLAUDO FINTO: SI") + ".") + \
    tip("A general test run is invalid if a build rewrites the products while it runs: the test reads the product folder. Run it on a copy of the products (the work folder made by " + c("prepara-tablet.sh") + ") or inside the same build-queue job.")

# ── 12.7 ─────────────────────────────────────────────────────────────────────
S7 = p("Two tests use real graphics cards, passed to a virtual machine with VFIO. They are separated from the rest because they need root once to detach the card from its host driver, because the machine's discrete card is shared "
       "with another project (one virtual machine at a time, and a check that nothing else is using it).", lead=True) + \
    steps([
        "Prepare the card, once, as root and by hand: " + c("script/prove/scheda-vera-prepara.sh <BDF>") + " binds it and all its functions to VFIO. For the integrated card " + c("--consenti-vga-avvio") + " is also needed (it detaches the framebuffer console). The script is generic: no address or name of a card is written in it.",
        "Open a <b>new</b> ssh session (group rights are read at login), then " + c("script/prove/scheda-vera-avvia.sh <BDF> [--prodotti DIR]") + " starts the virtual machine with the card; for an Intel card with the options " + sysf("x-igd-opregion=on,x-igd-legacy-mode=off") + " (SRV-07).",
        "Run the check: " + c("grafica/prove/prova-scheda-vera.sh") + " (SCHEDA VERA: SI) or " + c("grafica/prove/prova-banco-intel.sh --immagine <image> --bdf <BDF>") + " (BANCO INTEL: SI).",
        "Restore: " + c("script/prove/scheda-vera-prepara.sh <BDF> --ripristina") + " as root.",
    ]) + \
    ul([
        "<b>Why a bench.</b> The Intel bench reproduces tablet defects on the machine, with the same GPU family, without going back to the tablet (GRA-16, SRV-07). In a virtual machine with Intel graphics passed through, use a kernel without PXP (the MEI is missing there).",
        "<b>Optional section.</b> The hardware tests start only with " + c("--hardware") + "; without it the general-test summary warns that the real-hardware tests were not run.",
    ])

# ── 12.8 ─────────────────────────────────────────────────────────────────────
S8 = p("The tablet is the real device under test. The development session runs on the build machine and drives the tablet with adb over the network; the tablet's own Debian system (used to write the stick) is only a terminal and a git clone. "
       "When the tablet boots Android from the stick, Debian is not running, so work on the tablet is split into scripts that wait for it and written session sheets for the person at the keyboard.", lead=True) + \
    table(["Tool", "What it does"], [
        [c("script/prove/collaudo-manuale.md"), "the manual tests: 32 entries, one for each gate of chapters 1 to 5. Entries of gates that are fully automatic say so and ask nothing of the person. The table at the top maps each gate to its automatic tests, its hardware tests and its manual entry (" + c("collaudo.sh --copertura") + " checks that the entries are exactly the plan's gates)"],
        [c("prove/"), "records of the working sessions with the tablet (" + c("prove/sessione-tablet-1.md") + " and the following) and screenshots of the home screen at gates; each sheet says what changed since the last image and what to try"],
        [c("script/leggi-scatola-nera.sh"), "run on the tablet under Debian after an Android session from a development stick: finds the GPT partition " + sysf("chuwi-log") + " on removable or USB disks only (never the internal disk), mounts it read-only, copies everything and prints a summary (boots, duration, snapshots, bookmarks); last line SCATOLA NERA: SI"],
        [c("script/prove/raccogli-wifi.sh") + ", " + c("script/prove/sequenza-rete-tablet.sh"), "scripts that start on the build machine, wait for the tablet to appear on the network, and collect data without a person: Wi-Fi measurements, and the sequence that checks whether Wi-Fi traffic ruins the microphone in real websites"],
        [c("script/prove/prova-fotocamere-sospensione.sh") + ", " + c("script/prove/cicli-sospensione.sh"), "cameras after suspend (on the tablet only: IPU6 does not exist in QEMU), repeated suspend cycles"],
        [c("script/prove/orologio-uscita-qemu.sh") + " " + c("--seriale") + " / " + c("--indirizzo"), "the Web Audio clock test aimed at an already running device, the tablet"],
        [c("app/diagnostica/"), "the Diagnostica app of development images: a zip report with a per-component summary (works, driver with errors, no driver, not found), raw data and filtered logs, saved where the person chooses, in Download or on the FAT partition readable from Windows"],
    ], "«TAB» — Testing on the tablet") + \
    ul([
        "<b>Intermittent defects.</b> A Wi-Fi that drops or a microphone that records only noise leaves no trace by the time a person reports it. The black box (kernel and Android logs, periodic snapshots and a bookmark tile, written continuously to the " + sysf("chuwi-log") + " partition) exists for this (STR-05, LIV-20). It repeats lines at most 20 times per key and 60 seconds, keeps each boot under a share of its ceiling, and only the development and friends images have it.",
        "<b>Closed adb.</b> Friends and delivery images have no adb access, so a QEMU run of a test that logs in with adb says NO for that reason alone: it is expected (STR-17). For those images use the serial test.",
        "<b>Real hardware first.</b> A change proven on the real tablet is merged even if QEMU is not rerun: the project rule is «if it works on real hardware QEMU is not needed» (decision of the owner, 7 December 2026).",
    ])

# ── 12.9 ─────────────────────────────────────────────────────────────────────
S9 = p(c("live/prove/prova-live-seriale.sh") + " " + sysf("<live-seriale.img> [--consegna | --amici]") + " is the boot test for images whose adb is closed (friends and delivery). QEMU boots from a virtual USB stick (usb-storage on xhci, 8 GB of RAM) with a virtual NVMe disk standing for the internal one, and only the serial console is read: "
       "the image must have been made with " + c("--console-seriale") + ".", lead=True) + \
    ul([
        "<b>Boot completes.</b> the init line «processing action (sys.boot_completed=1)» must appear within the wait limit (" + c("LIVE_ATTESA") + ", default 120 s).",
        "<b>No error from the zero stage.</b> no line «aosp-live: ERRORE».",
        "<b>No SELinux denial naming one of our domains or types.</b> Other denials (kdevtmpfs included) are shown as warnings.",
        "<b>Variant rules.</b> with " + c("--consegna") + ": no mention of " + sysf("chuwi-log") + ", nor of the services chuwi_nera, chuwi_diag, chuwi_diag_raccogli; with " + c("--amici") + ": no mention of Diagnostica, " + sysf("chuwi-rapporti") + " or Segnalibro (the black box and its partition stay).",
        "<b>Internal disk untouched.</b> the NVMe disk has the same fingerprint before and after.",
    ]) + \
    p("Last line " + c("LIVE SERIALE: SI (boot_completed at N s)") + " or NO with the reason. The delivery image of 1.0 booted to the home in 17.8 s on this test. It is the only boot test that runs on the delivery image itself, and it is run by " + c("prepara-tablet.sh") + " (" + rif("From products to a live image with prepara-tablet.sh") + ").") + \
    h4("The installer tests") + \
    p("The text installer (the boot entry that installs) is tested end to end by " + c("live/prove/prova-installa-testo.sh") + ": it boots the live image with " + sysf("chuwi.installa=1") + " and drives the installer over the serial console on an empty 20 GiB NVMe disk. Round 1 answers 0 (cancel) and round 2 types the wrong word: the disk must stay untouched. "
      "Round 3 types ERASE: the installation runs; then a valid GPT, the expected partitions, a rewritten boot entry (new PARTUUID, no live or install parameter, " + sysf("chuwi.installato=1") + ") and an identical stick; round 4 boots from the installed NVMe alone and, with adb, checks that the installer package is absent. "
      + c("live/prove/prova-motore-installa.sh") + " tests the engine on a fake root with no root rights; " + c("app/installa/prova-installa-app.sh") + " tests the graphical app.")

# ── 12.10 ────────────────────────────────────────────────────────────────────
S10 = p("Before a definitive image goes to the tablets, one more check looks for regressions: things that the catalogue of problems says are solved and that a recent change might have reopened. It is a review flow, "
        + c("script/rete-anti-regressione/flusso.js") + " (a copy callable by the review tool is kept as a workflow), started with arguments " + sysf("{worktree, base, candidato}") + ": the candidate is the branch to be delivered, the base the last version proven on the tablets.", lead=True) + \
    ol([
        "<b>First pass, in parallel.</b> Eight reviewers, one per group of problem areas of " + c("PROBLEMI.md") + " (boot and kernel; live, Wi-Fi and Bluetooth; graphics, sensors and battery; touch, suspend and audio; cameras; apps, security, compatibility and other; SELinux; build, server and tools), "
        "each checks every solved or worked-around card of its areas: it reads the cause and the solution, finds the concrete element that keeps it solved (a file, a configuration line, a policy entry, a patch, an overlay, a property) and verifies it is still in the candidate. A ninth reviewer works from the changes: it lists the difference between base and candidate and, for each changed file or behaviour, looks for the solved cards it could threaten. "
        "A reviewer reports as a suspicion only what it checked with concrete evidence; an element moved or renamed but equivalent is not a suspicion; a solution that only the hardware can prove goes in the list of skipped cards.",
        "<b>Second pass, adversarial.</b> Every suspicion goes to two independent sceptics, one reading the candidate's code and files, the other the git history and the real behaviour of Android and the kernel. Each tries to <i>refute</i> it: it is dropped only if there is concrete proof that it is not a regression.",
        "<b>Result.</b> Suspicions are sorted into <i>confirmed</i> (no sceptic refuted it), <i>doubts</i> (they disagree) and <i>refuted</i> (both did). What is confirmed is fixed before the image is prepared.",
    ]) + \
    p("It was run twice on 12 December 2026, before the last two friends images: the first review confirmed 3 suspicions, all fixed; the second confirmed 4 of low severity, fixed too, and led to corrections of the test pilot and of two SELinux rules (PIANO.md). "
      "A review is a net, not a proof: it can only check what a card says about a solution.") + \
    note("The flow needs a source worktree of the candidate and reads the problem catalogue, so a clear catalogue (" + rif("The problem catalogue") + ") is what makes the net work.")

# ── 12.11 ────────────────────────────────────────────────────────────────────
S11 = p("The catalogue's «Tools and tests» area records what the testing cannot do. The open items at 1.0 are these; the rest of the area is solved or worked around.", lead=True) + \
    table(["Card", "Gap"], [
        ["STR-01", "graphics tests in QEMU: the Venus Vulkan path needs a recent host, and on Android it has been proven only in Mesa's own CI"],
        ["STR-02", "the logs of the last tablet tests, with SELinux denials, are not on the build machine"],
        ["STR-03", "hung boots of the emulator without a guest log (15 of 17 cases): the diagnosis cannot be completed"],
        ["STR-04", "the Diagnostica report is not enough to understand a rotation problem"],
        ["STR-05", "intermittent faults of the tablet (unstable Wi-Fi, a microphone that records only noise) leave no log unless the black box was on"],
        ["ALT-02", "a USB data stick has not been tried on the tablet"],
    ], "«TAB» — Open gaps of the testing") + \
    p("Also by construction: Wi-Fi, Bluetooth and cameras are tested only on simulated devices, so soft-ISP, IPU6 and real driver faults show only on the tablet (STR-11, STR-23); the microphone in QEMU is silent unless fed through Loopback; suspend in QEMU has no ACPI button or lid, adb must be reopened, "
      "and S3 on a virtio-gpu is broken by a kernel driver defect, so the " + sysf("std") + " card is used (SOS-04, GRA-19).")

CHAPTER = ("Testing", [
    ("Testing in layers", S1),
    ("The QEMU-first method", S2),
    ("The catalogue of test scripts", S3),
    ("Reading a verdict", S4),
    ("The chapter-1 check", S5),
    ("The general test with collaudo.sh", S6),
    ("Tests that need real hardware", S7),
    ("Testing on the tablet", S8),
    ("Start-up test for closed-adb images", S9),
    ("The regression net before an image", S10),
    ("Known gaps in the testing", S11),
])
