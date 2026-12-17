"""Chapter 8 — System apps.

What it covers: every app and tool of our own that the image carries or that the test tools use, one by one:
AOSP INSTALLER (app, C bridge, engine), the first-boot app, browser and WebView, VLC, the black box, Diagnostics,
the test helper apps; then launcher, wallpapers, themes and sounds, base apps and the approved package list; and
the table of build variants (development, friends, delivery) and the switches that decide what each one contains.

Sources (repository): app/installa/LEGGIMI.md, app/scatola-nera/LEGGIMI.md, app/diagnostica/LEGGIMI.md,
app/browser/LEGGIMI.md, app/vlc/LEGGIMI.md, app/primo-avvio/ (PROVE.md, frammento-prodotto.mk), app/prova-esc/,
device/raccolta.mk, device/chuwiandroid_x86_64.mk, device/pacchetti/ (ELENCO.md, elenco-approvato.txt), device/app-base/,
device/sfondo-stile/, device/suoni/, device/overlay-launcher/, live/prove/, script/prove/giro-app.sh,
PROBLEMI.md (APP, LIV, AVV, SEL cards quoted), PIANO.md.
"""
from build import arrow, box, c, fig, flow, h4, note, p, rif, seq, sysf, table, term, text, tip, ul, warn, zone

# ── 8.1 Variants ─────────────────────────────────────────────────────────
S1 = p("The same sources produce three kinds of image, chosen by environment variables of the build. What differs is "
       "which of our apps are in, how adb is configured and whether the development tools are visible. This section is the "
       "map; the following ones describe each app.", lead=True) + \
    table(["Variant", "How it is built", "adb", "Our apps inside", "Partitions of the stick"], [
        ["<b>Development</b>", "default (<code>userdebug</code>)", "network adb on port 5555 (<code>ro.adb.secure=0</code>), USB adb",
         "all: AOSP INSTALLER, Diagnostics, black box with its Segnalibro tile, VLC with a test clip, Firefox",
         "boot, system, data, <code>chuwi-log</code>, <code>chuwi-rapporti</code>"],
        ["<b>Friends</b>", "<code>CHUWI_IMMAGINE_AMICI=true</code>", "USB only, with authorisation (<code>ro.adb.secure=1</code>), no network adb",
         "AOSP INSTALLER, black box <b>invisible</b> (no Segnalibro tile), VLC without the test clip, Firefox; no Diagnostics",
         "boot, system, data, <code>chuwi-log</code>"],
        ["<b>Delivery</b>", "<code>CHUWI_CONSEGNA=true</code> (implies friends)", "as friends",
         "AOSP INSTALLER, VLC, Firefox; components <code>scatola-nera diagnostica diagnosi</code> excluded entirely", "boot, system, data"],
    ], "«TAB» — The three variants of the image") + \
    p("Version 1.0 (published 12 December 2026 as <code>AOSP-17-V1.0.img</code>, the file <code>aosp-live-1.0.img</code>) is the "
      "delivery variant, prepared with " + c("script/prepara-tablet.sh") + " <code>--consegna</code> from a build with "
      "<code>CHUWI_CONSEGNA=true</code>. It is still a <code>userdebug</code> build (that is the build type for which the "
      "project has the whole stack proven); what is closed is adb, as the next table says, and the development tools. "
      "The security consequences are in " + rif("Security and SELinux") + ".") + \
    table(["Switch", "Default", "Effect"], [
        [c("CHUWI_IMMAGINE_AMICI"), "false", "Friends variant (see above)"],
        [c("CHUWI_CONSEGNA"), "false", "Delivery variant; sets friends"],
        [c("CHUWI_COMPONENTI_ESCLUSI"), "empty", "Names of components (folders of " + c("hal/") + " and " + c("app/") + ") treated as absent for the whole build"],
        [c("CHUWI_INSTALLA"), "1", "0 = no AOSP INSTALLER, no bridge, no policy"],
        [c("CHUWI_SCATOLA_NERA"), "1 (development)", "0 = no black box; also <code>ro.vendor.chuwi.scatola_nera=0</code>"],
        [c("CHUWI_DIAGNOSTICA"), "1 (development)", "0 = no Diagnostics app and collector"],
        [c("CHUWI_PRIMO_AVVIO"), "0", "1 = first-boot app instead of AOSP's setup (not in version 1.0)"],
        [c("CHUWI_SVILUPPO"), "per build type", "Development-only hooks (test scenarios, test clip)"],
        [c("CHUWI_SENSORI_FUNZIONI") + ", " + c("CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI"), "see " + rif("Hardware support"),
         "Which sensor and camera features are declared"],
    ], "«TAB» — The build switches that decide what an image contains") + \
    p("Some of the same choices can also be made at boot, without rebuilding, with the kernel command line of the boot "
      "entry: <code>chuwi.scatola_nera=0</code> and <code>chuwi.diagnostica=0</code> switch the corresponding service off "
      "even in an image that contains it. Command-line options for hardware are in " + rif("Hardware support") + ".") + \
    h4("Where an app lives in the repository") + \
    ul([
        "<code>app/&lt;name&gt;/</code> with its <code>Android.bp</code>, its <code>frammento-prodotto.mk</code> (adds the packages if "
        "the switch is on), its init file, <code>sepolicy/</code> and a <code>LEGGIMI.md</code>.",
        "Apps that are part of AOSP's own product definition are not here: they come from AOSP and are listed in "
        + rif("Base apps, Settings and the package list") + ".",
        "Anything that lives under <code>app/</code> but is not in the image is a test helper, see "
        + rif("Test helper apps outside the image") + ".",
    ])

# ── 8.2 AOSP INSTALLER ───────────────────────────────────────────────────
S2 = p("<b>AOSP INSTALLER</b> installs the system from the live stick to an internal disk. It exists in two forms that share "
       "one engine: an Android app that appears only in the live system, and a text version in the boot menu (entry "
       "<i>Installa AOSP Live</i>), for machines where the user cannot or does not want to boot Android first. The "
       "engine is a static C program, " + c("chuwi-installa") + ", and is the only code that writes to the disk.",
       lead=True) + \
    fig(
        zone(10, 40, 330, 150, "App (platform_app)")
        + box(30, 70, 140, 50, "InstallaLive", "disks, confirmations", "navy")
        + box(190, 70, 130, 50, "System properties", "sys.chuwi.installa.*", "soft")
        + arrow(172, 95, 188, 95)
        + zone(360, 40, 250, 150, "init (system_ext)")
        + box(380, 70, 210, 50, "chuwi_installa_elenca/installa", "oneshot, root, no caps", "blue")
        + arrow(322, 95, 378, 95)
        + zone(630, 40, 260, 150, "Domain chuwi_installa")
        + box(650, 70, 100, 50, "bridge", "chuwi-installa-ponte", "amber")
        + box(770, 70, 100, 50, "engine", "chuwi-installa", "green")
        + arrow(592, 95, 648, 95) + arrow(752, 95, 768, 95)
        + text(760, 150, "writes /data/chuwi-installa/*.txt", 11, "#334155")
        + text(760, 168, "and the target disk", 11, "#334155"),
        900, 210, "«FIG» — AOSP INSTALLER: the app asks through properties, init runs the bridge and the engine") + \
    h4("Pieces") + \
    table(["Piece", "File", "Role"], [
        ["App", c("app/installa/src/"), "<code>InstallaLive</code>: platform_app signed with the platform certificate; languages English, Italian, "
         "French, German, Spanish, Portuguese, following the system language (it redraws when the language changes); same name in every language"],
        ["Init file", c("app/installa/init.installa.rc"), "Two services, <code>chuwi_installa_elenca</code> and <code>chuwi_installa_installa</code>, "
         "<code>oneshot</code>, started by a change of the properties <code>sys.chuwi.installa.elenca</code> and <code>.installa</code>, only if "
         "<code>ro.boot.chuwi_live=1</code>; user <code>root</code> with an <b>empty capability set</b>"],
        ["Bridge", c("app/installa/ponte/chuwi-installa-ponte.c"), "Small C program in system_ext that reads the request, checks it and runs the engine in "
         "domain <code>chuwi_installa</code>; the app itself has no access to block devices"],
        ["Engine", c("app/installa/motore/chuwi-installa.c"), "Static C program: lists disks, copies the system, creates the partition table, writes the boot entry"],
        ["Policy", c("app/installa/sepolicy-system-ext/private/chuwi_installa.te"), "Domain <code>chuwi_installa</code> (<code>coredomain</code>, "
         "<code>init_daemon_domain</code>): may open whole-disk block nodes and the stick, nothing else; see " + rif("Our SELinux domains")],
        ["Product fragment", c("app/installa/frammento-prodotto.mk"), "Switch <code>CHUWI_INSTALLA</code> (default 1) and the empty folder used to hide the app after installation"],
    ], "«TAB» — The pieces of AOSP INSTALLER") + \
    h4("What the engine does") + \
    ul([
        "<b>Lists</b> only whole-disk nodes (never a partition), leaving out the live disk and devices too small (the engine needs room for the copied "
        "partitions, 2 GiB for data and a spare GPT; a too-small disk is shown as such); the result is written to "
        + sysf("/data/chuwi-installa/elenca.txt") + " and read by the app.",
        "<b>Installs</b> in a fixed, deliberately cautious order: it zeroes the first and last MiB of the target; copies the partitions of the stick "
        "with a CRC32 of each; zeroes the head and tail of the data partition; <b>verifies</b> what it wrote; writes a boot entry in the FAT32 "
        "EFI system partition; and only then creates the new GPT, so a machine that loses power in the middle does not look bootable. Asking the kernel "
        "to re-read the table (<code>BLKRRPART</code>) is not fatal if it fails.",
        "<b>Confirms twice</b> in the app (disk, then explicit erase); in the text version the user types <code>ERASE</code>; the internal argument "
        "the app passes is <code>--conferma CANCELLA</code> so the engine itself refuses to write without it.",
        "<b>Reports progress</b> in " + sysf("/data/chuwi-installa/installa.txt") + ", which the app shows and ends with a Restart button.",
    ]) + \
    p("<b>Absent from the installed system.</b> The app is in " + sysf("/system_ext/app/InstallaLive") + " in every image, but when "
      "the installed system boots with <code>ro.boot.chuwi_installato=1</code> (the engine writes <code>androidboot.chuwi_installato=1</code> in the boot entry of the installed disk), init mounts an empty "
      "folder (the <code>vuota/</code> folder of the component) on top of it, so the launcher shows no installer icon in the installed system (APP-40). "
      "The installed system is otherwise the same image.") + \
    p("<b>Tests.</b> " + c("app/installa/prova-installa-app.sh") + " runs the app in QEMU with a real second disk and drives it with UI automation "
      "(<code>PROVA INSTALLA APP: SI/NO</code>); " + c("live/prove/prova-installa-testo.sh") + " drives the text version on the serial console "
      "(<code>PROVA INSTALLA TESTO: SI/NO</code>); " + c("live/prove/prova-motore-installa.sh") + " exercises the engine on the build host with loop "
      "devices. The cards are APP-34 to APP-40 and LIV-27, LIV-28, LIV-30, LIV-31. <b>Limits:</b> only the images the project builds are "
      "installable; there is no dual-boot partitioning (the whole target disk is erased) and no update path from one installed version to the next.") + \
    note("the component's <code>LEGGIMI.md</code> contradicts itself on the privileges of the service (one paragraph speaks of root with "
         "<code>SYS_ADMIN</code>); the init file and the engine's own section both say the capability set is empty and "
         "<code>BLKRRPART</code> then fails with <code>EPERM</code>, which the engine tolerates. This manual follows the init file.",
         "Source disagreement.")

# ── 8.3 First boot ───────────────────────────────────────────────────────
S3 = p("The first-boot app (" + c("app/primo-avvio/") + ") replaces AOSP's <code>Provision</code> package with one short screen that asks for language, "
       "keyboard layout and time zone. It is written and has tests, but it is <b>not in version 1.0</b>: the switch "
       + c("CHUWI_PRIMO_AVVIO") + " defaults to 0.", lead=True) + \
    ul([
        "<b>What it is.</b> An app declared with <code>overrides: [Provision]</code> in its <code>Android.bp</code>. Without the switch the product "
        "adds AOSP's own <code>Provision</code> through <code>CHUWI_PACCHETTI_EXTRA</code> (" + c("device/chuwiandroid_x86_64.mk") + "); with the switch "
        "on the app takes its place.",
        "<b>How it is enabled.</b> <code>CHUWI_PRIMO_AVVIO=1</code> in the environment of <code>compila.sh</code> adds it; nothing else needs to change. "
        "The sources do not state why the default is 0; it is an opt-in switch not used for the first release.",
        "<b>Tests.</b> Unit tests of the logic (<code>LogicTest</code>, 12 cases) and of the applier (<code>ApplierTest</code>, 2 cases), plus "
        + c("app/primo-avvio/prova-primo-avvio.sh") + " in QEMU; the card is AVV-02.",
    ]) + \
    note("<code>device/pacchetti/ELENCO.md</code> still says the app is “not yet in the build”; it is in the build with the switch on. "
         "The approved package list accepts it for that reason.", "Old note in the package list.")

# ── 8.4 Browser ──────────────────────────────────────────────────────────
S4 = p("The browser is <b>Firefox</b>, the official Mozilla package for x86_64, and the system WebView is a <b>Chromium</b> built by the project. "
       "Android has no browser engine in AOSP's own tree beyond a stub, so both are external components, and the way they enter the image is "
       "part of the supply-chain story (" + rif("Security and SELinux") + ").", lead=True) + \
    table(["Part", "How it enters", "Files"], [
        ["Firefox APK", "Downloaded by " + c("scarica-firefox.sh") + " at the version in " + c("VERSIONE-FIREFOX") + " (the certificate of Mozilla's package is recorded in "
         + c("CERTIFICATO-FIREFOX") + "); installed <i>presigned</i> and preprocessed as a system app; native libraries are extracted at build time by "
         + c("prepara-browser.sh") + " into the module <code>FirefoxLibs</code>", c("app/browser/")],
        ["WebView", "Chromium built from source by " + c("scarica-chromium.sh") + " and " + c("compila-chromium.sh") + " with " + c("args.gn")
         + "; module <code>ChuwiWebView</code>, which <code>overrides</code> <code>webview</code> and <code>com.android.webview</code>, is registered as the "
         "system WebView provider", c("app/browser/")],
        ["Default browser", "<code>config_defaultBrowser=org.mozilla.firefox</code> in the system overlay; Firefox's default permissions in "
         + c("default-permissions-firefox.xml"), c("device/overlay-sistema/")],
        ["Policy", c("app/browser/sepolicy/browser.te") + " silences denials of the isolated process", c("app/browser/sepolicy/")],
    ], "«TAB» — How the browser and the WebView get into the image") + \
    ul([
        "<b>Why Firefox and not Chromium as the browser.</b> A request of the project's owner (APP-32); Chromium stays as the system WebView engine "
        "that every app uses for web content. Firefox brings its own engine (Gecko), so the two do not share state.",
        "<b>WebView registration.</b> Android accepts a WebView provider only if its package is in <code class='sys'>config_webview_packages.xml</code> and, in "
        "<code>user</code> builds, validated against the signature (APP-12). The image is <code>userdebug</code>, so the validation is relaxed; the package "
        "is signed with AOSP's public development certificate, which is the known weakness APP-01, and a release signed with a project key is a "
        "pre-requisite before distributing widely.",
        "<b>Denials.</b> Gecko reads files AOSP forbids to apps (DMI fields, <code>/proc/version</code>, a netlink socket) at every start: 100 to 200 "
        "denials per start, no feature lost (SEL-42). They are accepted and not silenced, because opening those files to every app would break "
        "isolation.",
        "<b>Build cost.</b> Chromium is a long build of its own, done once by <code>compila-chromium.sh</code> and kept as a prebuilt in the build tree (see "
        + rif("Rebuilding from scratch") + ").",
    ]) + \
    p("<b>Test.</b> " + c("app/browser/prova-browser.sh") + " with <code>--avvia &lt;products&gt; --senza-esterna</code> boots the image in QEMU, opens a local page "
      "in Firefox and in a <code>WebView</code> test app (<code>ProvaWebView</code>) and checks the engine versions and that nothing crashes.")

# ── 8.5 VLC ──────────────────────────────────────────────────────────────
S5 = p("<b>VLC for Android</b> (version 3.7.1, x86_64 APK) is the media player. It is not open-source code built by the project: the package "
       "is downloaded by " + c("app/vlc/scarica-vlc.sh") + ", checked, and <b>re-signed with the development key</b> (the same limitation as "
       "the WebView). Since 9 December 2026 it is in every variant, delivery included.", lead=True) + \
    ul([
        "<b>Video clip.</b> Development images also carry a 45-second excerpt of <i>Big Buck Bunny</i> (CC BY 3.0, licence file "
        + c("LICENZE.txt") + ") kept in " + sysf("/product/media/prova/") + " and copied by " + c("chuwi-prova-video.rc") + " into " + sysf("/sdcard/Movies/") + " so playback can be tested without a download. The "
        "friends and delivery images do not carry it.",
        "<b>Download.</b> <code>scarica-vlc.sh</code> uses <code>ffmpeg</code> only to make the clip when no cached copy exists (an optional package "
        "of the build machine's setup).",
        "<b>Not a goal.</b> Hardware video decoding in VLC depends on the graphics stack (" + rif("Graphics") + "); software decoding works.",
    ])

# ── 8.6 Black box ────────────────────────────────────────────────────────
S6 = p("The <b>black box</b> (" + c("app/scatola-nera/") + ") records continuously what the machine does, so that a failure the user cannot "
       "reproduce can be read afterwards. It exists to find defects that come and go (unstable Wi-Fi, a microphone that records noise), and it is the "
       "reason most of this project's field problems have a catalogue card with a cause.", lead=True) + \
    table(["File in each boot folder", "Content"], [
        [c("kmsg-NNN.log"), "<code>/dev/kmsg</code> continuously; every 30 s a line that ties kernel time to wall-clock time"],
        [c("logcat-NNN.log"), "logcat of all buffers, with year and zone"],
        [c("foto-NNN.txt"), "A snapshot every 60 s: Wi-Fi, network, audio mixer, power, wake-up reasons"],
        [c("wifi-NNN.txt"), "A chronicle of Wi-Fi events from <code>iw event</code>: connected, disconnected (by the access point or locally, with the reason), "
         "roamed, beacon loss"],
        [sysf("segnalibro-N/"), "A bookmark: a marker the user sets from a quick-settings tile to say “it happened now”"],
    ], "«TAB» — What the black box writes (per boot, under chuwi-log)") + \
    ul([
        "<b>Where.</b> On the GPT partition <code>chuwi-log</code> (ext4) at the end of the stick, one folder per boot; a cap of 400 MiB "
        "(<code>chuwi.scatola_nera.tetto=&lt;MiB&gt;</code> changes it) with a two-step prune so a single noisy boot cannot erase the older ones. Without the "
        "partition it keeps about 104 MiB in RAM only.",
        "<b>Repetition filter</b> (LIV-01): the first 20 equal lines per 60 s window pass, the rest are replaced by one line saying how many were dropped; "
        "bookmark lines and the black box's own lines are never dropped. This is what keeps one noisy log line from hiding everything else.",
        "<b>How it runs.</b> A shell script, " + c("chuwi-scatola-nera.sh") + ", as a service in the <code>su</code> domain (permissive in <code>userdebug</code>, "
        "which is why it needs no rules and why it is listed among the open items of " + rif("Our SELinux domains") + "); writes append-only with a "
        "<code>sync</code> every 15 s, so a sudden power-off loses a few seconds at most.",
        "<b>Read from Debian.</b> " + c("script/leggi-scatola-nera.sh") + " mounts the partition and prints <code>SCATOLA NERA: SI/NO</code>.",
        "<b>Variants.</b> Development: on, with the Segnalibro tile. Friends: on and invisible (the stick keeps the partition and the records, no tile). "
        "Delivery: excluded. <code>CHUWI_SCATOLA_NERA=0</code> or <code>chuwi.scatola_nera=0</code> switch it off.",
        "<b>Test.</b> " + c("script/prove/prova-scatola-nera.sh") + " (<code>PROVA SCATOLA NERA: SI/NO</code>). Cards LIV-01, LIV-23, LIV-32.",
    ])

# ── 8.7 Diagnostics ──────────────────────────────────────────────────────
S7 = p("<b>Diagnostics</b> (" + c("app/diagnostica/") + ") is an app that produces a report of what the hardware did on a machine the project "
       "has not seen. A tester opens it, taps one button and gets a zip file to send; no one needs adb. It is in development images only.",
       lead=True) + \
    ul([
        "<b>Content.</b> A summary per component with one of four outcomes (works, driver with errors, no driver, not found), the raw data, and "
        "the logs filtered so that serial numbers, network names and MAC addresses are replaced.",
        "<b>How it collects.</b> The app sets a property (<code>sys.chuwi.diag.raccogli</code>, a restricted system property, SEL-31); init runs the collector "
        + c("chuwi-diagnostica.sh") + " as root in the <code>su</code> domain; the app picks up the finished zip. Without root privileges the app could not read "
        "sysfs, dmesg or the sound cards.",
        "<b>Where it saves.</b> In Download, on the stick's FAT32 partition <code>chuwi-rapporti</code> (volume <code>RAPPORTI</code>, readable by Windows) "
        "or in a place the user picks.",
        "<b>Switch and variants.</b> <code>CHUWI_DIAGNOSTICA=0</code> or <code>chuwi.diagnostica=0</code>; absent from friends and delivery images.",
        "<b>Test.</b> " + c("script/prove/prova-diagnostica.sh") + " (<code>PROVA DIAGNOSTICA: SI/NO</code>). Card SEL-44.",
    ])

# ── 8.8 Test helper apps ─────────────────────────────────────────────────
S8 = p("Several small apps exist only to drive tests; none is in the image. The build produces them on demand and the test scripts "
       "install them over adb in QEMU.", lead=True) + \
    table(["App or tool", "Source", "Used by", "What for"], [
        ["<code>ProvaEsc</code>", c("app/prova-esc/"), c("script/prove/prova-esc.sh"), "Receives Esc and reports whether it was seen as Back or as Escape (TOC-14, TOC-23); built with <code>m ProvaEsc</code>"],
        ["<code>ProvaAudio</code>, <code>ProvaMicrofono</code>", c("hal/audio/"), "audio tests", "Play a 440 Hz tone; record and measure"],
        ["<code>ProvaBluetooth</code>", c("hal/bluetooth/prova/"), c("prova-bluetooth.sh"), "Start discovery on the simulated controller"],
        ["<code>ProvaTastiera</code>", c("device/tastiera/"), c("prova-tastiera-schermo.sh"), "Shows whether the on-screen keyboard appears"],
        ["<code>ProvaWebView</code>", c("app/browser/prova/"), c("prova-browser.sh"), "Loads a page in the system WebView"],
        [c("chuwi-webcam-prova"), c("hal/webcam/"), c("prova-webcam.sh"), "Native client that takes a frame through the camera service"],
    ], "«TAB» — Test helper apps (outside the image)") + \
    p("The test of the application tour, " + c("script/prove/giro-app.sh") + ", belongs here too: it boots an image in QEMU, opens every app that has a launcher "
      "icon in the foreground, builds a minimal APK with tools already in AOSP, installs it from the file manager, walks the Settings menus with "
      "UI automation and classifies each tap (<code>GIRO APP: SI/NO</code>). It is the gate that catches dead ends of the base apps, see the next section.")

# ── 8.9 Base apps ────────────────────────────────────────────────────────
S9 = p("Beyond our own apps the image has the AOSP base apps and a small number of looks-and-sounds packages. The product does "
       "<b>not</b> inherit any of AOSP's monolithic products: the list is built from the media core layers and packages are only added, "
       "each one approved in a file.", lead=True) + \
    table(["Item", "Folder", "What it does"], [
        ["Package list", c("device/pacchetti/"), c("elenco-approvato.txt") + " (approved on 29 November 2026) is the list the product may contain; "
         + c("ELENCO.md") + " explains each entry; " + c("script/prove/controllo-pacchetti.sh") + " checks the built image against it (<code>PACCHETTI: SI/NO</code>, "
         "see " + rif("Security and SELinux") + ")"],
        ["Settings and the base apps", c("device/app-base/"), "Product overlay that hides entries for missing functions; a sysconfig file that disables activities which "
         "crashed Settings; the patch for “System updates” (" + rif("The AOSP patch catalogue") + ")"],
        ["Launcher", c("device/overlay-launcher/"), "No search pill in the dock, no pinned icons on first start (TOC-30, TOC-31); checked by "
         + c("script/prove/prova-schermata-vuota.sh")],
        ["Wallpapers and themes", c("device/sfondo-stile/"), "AOSP <code>ThemePicker</code>, <code>ChuwiSfondi</code> (Electric Blue gradient and eight wallpapers, "
         "licences in the image), <code>ChuwiTemiStub</code>; images prepared by " + c("prepara-sfondi.sh") + " from pinned revisions (APP-26)"],
        ["Sounds", c("device/suoni/"), "AOSP's <code class='sys'>AllAudio.mk</code> set and the default ringtone, notification and alarm (APP-27)"],
        ["Terminal", c("device/app-base/"), "None in the image: adb now, Termux as an optional external APK (decision of 6 December 2026)"],
    ], "«TAB» — Base apps and look-and-feel packages") + \
    tip("to add an app to a custom image, put its module in <code>PRODUCT_PACKAGES</code> through <code>CHUWI_PACCHETTI_EXTRA</code>; the package check "
        "will then fail until the app is listed and justified in the approved list: this is deliberate.", "Adding a package.")

CHAPTER = ("System apps", [
    ("System apps and build variants", S1),
    ("AOSP INSTALLER: app, bridge and engine", S2),
    ("First-boot app", S3),
    ("Browser and WebView", S4),
    ("VLC media player", S5),
    ("Black box: continuous recording on the stick", S6),
    ("Diagnostics app", S7),
    ("Test helper apps outside the image", S8),
    ("Base apps, Settings and the package list", S9),
])
