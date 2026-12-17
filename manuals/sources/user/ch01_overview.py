"""User Manual, chapter 1 — what AOSP Live is, what it needs, what it has and does not have, where it was tried.
Sources: USO.md (sections 1, 2, 4, 7: partly out of date, used only where PIANO.md and the code agree),
PIANO.md (state of 12 Dec 2026: release 1.0, delivery image), FATTIBILITA.md (requirements, limits),
device/chuwiandroid_x86_64.mk, device/pacchetti/ELENCO.md and frammento-prodotto.mk, app/browser/frammento-prodotto.mk,
app/browser/VERSIONE-FIREFOX, app/vlc/frammento-prodotto.mk, app/installa/frammento-prodotto.mk and LEGGIMI.md,
device/sfondo-stile/, live/crea-immagine-live.sh, live/stadio-zero/chuwi-live-init.c (choice of RAM or stick),
avvio/menu/voci.conf, ANALISI-TABLET.md, analisi/hi10max.md, PROBLEMI.md (LIV-05, LIV-06, LIV-07, LIV-10, GRA-01,
GRA-17, COM-02, BLU-01, BAT-07, SOS-08, WIF-15, AUD-01, AUD-22, FOT-09), versioni, app/browser/LICENZE.txt,
app/vlc/LICENZE.txt."""
from build import arrow, box, c, fig, note, p, pill, rif, sysf, table, ui, ul, warn, zone

PICTURE = fig(
    zone(20, 12, 250, 190, "USB stick")
    + box(40, 50, 210, 54, "AOSP Live image", "boot loader, kernel, Android", "navy")
    + box(40, 124, 210, 54, "Read-only system", "never modified by use", "soft")
    + zone(330, 12, 550, 190, "Your computer")
    + box(350, 50, 150, 54, "UEFI firmware", "starts from the stick", "dark")
    + box(530, 50, 150, 54, "Boot loader", "5-second boot screen", "light")
    + box(710, 50, 150, 54, "Android 17", "no Google services", "blue")
    + box(350, 124, 250, 54, "Internal disk", "not mounted, never written", "soft")
    + box(630, 124, 230, 54, "RAM", "your apps, files, settings", "light")
    + arrow(252, 77, 348, 77, "#0050C0")
    + arrow(502, 77, 528, 77, "#0050C0")
    + arrow(682, 77, 708, 77, "#0050C0")
    + arrow(785, 106, 760, 122, "#475569", True),
    900, 212, "«FIG» — AOSP Live runs from a USB stick and keeps what you do in memory; the computer's own disk is left alone")

S_SHORT = p("<b>AOSP Live</b> is Android 17 built from the plain AOSP source code (the Android Open Source Project) for PCs "
            "and tablets with an x86_64 processor. It starts from a USB stick, the way a “live” Linux distribution does: "
            "you plug the stick in, start the computer from it, and Android runs without touching the computer's own "
            "disk. There are no Google services in it. You browse the web with a browser, and you add programs by hand "
            "as APK files.", lead=True) + PICTURE + \
    p("What to know before you go on:") + \
    ul([
        "<b>One image for every computer.</b> The same image is meant to start on any x86_64 computer with a 64-bit "
        "UEFI firmware; the hardware is recognised when the system starts. The device it was tried and polished on is "
        "the <b>Chuwi Hi10 X1</b> tablet; it was also tried on the Chuwi Hi10 Max (see " + rif("Hardware tried so far")
        + ").",
        "<b>This manual describes version 1.0</b>, published on 12 December 2026 as the file "
        + c("AOSP-17-V1.0.img") + ": Android 17 on Linux kernel 7.3, with Firefox, VLC and an installer. "
        "Nothing else is described here.",
        "<b>Pure AOSP.</b> The look and the behaviour are those of AOSP: its launcher, its Settings, its icons, its "
        "sounds. Only what the hardware needs, or what was asked for, was added.",
        "<b>The computer's disk is safe.</b> In live mode the internal disk is never mounted and never written to. "
        "What you do is kept in memory and is gone when you switch off (see " + rif("Live and installed compared") + ").",
    ]) + \
    p("<b>The way through this manual.</b> Write the stick (" + rif("Writing the USB stick") + "), start the computer "
      "from it (" + rif("Starting AOSP Live") + "), use it (" + rif("Everyday use") + "); if you want to keep your "
      "apps and files, install it on a disk (" + rif("Installing on a disk") + "). When something does not work, "
      "read " + rif("When something does not work") + ".") + \
    note("the source code and the scripts that build the image are in the public repository "
         "<code class=\"sys\">https://github.com/nic-fio/ANDROID-x86</code>. The image file is not in the "
         "repository itself: it is published, compressed, on the repository's Releases page (see " + rif("Getting the image and its fingerprint")
         + ").", "Where the files are.")

S_REQ = p("AOSP Live needs a computer, a stick and a few settings. Read this table <b>before you write the stick</b>.",
          lead=True) + \
    table(["", "Requirement", "Details"], [
        ["1", "<b>A PC or tablet with an x86_64 processor and a 64-bit UEFI firmware.</b>",
         "The stick starts only through UEFI. Machines with ARM processors, and machines that start only in the old "
         "“BIOS/legacy/CSM” way, are not supported."],
        ["2", "<b>Secure Boot switched off.</b>",
         "It is a setting of the firmware (the “BIOS setup”). The image is not signed for Secure Boot, so the "
         "firmware refuses to start it while Secure Boot is on."],
        ["3", "<b>4 GB of memory at least; 6 GB or more is better.</b>",
         "With 6 GB or more (and a stick that is quick enough) the system is copied entirely into memory: it is more "
         "responsive and you may pull the stick out. With less, the system keeps running from the stick, which has "
         "to stay plugged in. See " + rif("Starting AOSP Live") + ". 4 GB is the design minimum: it was tried in "
         "virtual machines, and <b>not verified</b> on a real computer with so little memory."],
        ["4", "<b>A graphics chip with a Vulkan driver in Mesa</b>: Intel, AMD or a recent NVIDIA.",
         "Intel and AMD are included in the image. NVIDIA works only with the free NVK driver, well only on recent cards "
         "(about GTX 16 and RTX 20 onwards); it is included but <b>not verified</b> on a real card. A graphics chip "
         "without Vulkan, or older than about ten years, falls back to software drawing, which is slow."],
        ["5", "<b>A USB stick of 8 GB or more.</b>",
         "The image is about 3.4 GB. <b>Writing it erases everything on the stick.</b> See " + rif("Choosing the stick and the USB port") + "."],
        ["6", "<b>The image file and its fingerprint.</b>",
         "The file " + c("AOSP-17-V1.0.img") + " and its SHA-256 fingerprint, from the Releases page of the GitHub repository (see "
         + rif("Getting the image and its fingerprint") + ")."],
        ["7", "<b>A keyboard, only to change something at the boot screen.</b>",
         "The boot screen starts Android by itself after 5 seconds, so a normal start needs no keyboard. The boot "
         "screen does not answer to touch: to choose another entry or change an option you need a keyboard (the "
         "tablet's own, or a USB one). You may also need a key to open the firmware's boot-device list (on the Chuwi, "
         + ui("F7") + "; on other computers the key depends on the maker)."],
    ], "«TAB» — What you need to start AOSP Live") + \
    warn("if the computer has a disk with Windows or Linux, you do not have to do anything to it: it is not touched. "
         "But writing the stick erases the stick, so move anything you want to keep off it first.",
         "The stick is erased, the disk is not.")

S_GET = p("AOSP Live comes with a short, fixed list of apps. The 1.0 image is the <b>delivery image</b>: it carries "
          "no diagnostic tools and no remote access, only what is below.", lead=True) + \
    table(["App", "What it is", "Notes"], [
        [ui("Firefox") + " 162.0", "The browser: the official Firefox of Mozilla, not modified. <b>It is the default "
         "browser.</b>", "It is the way to reach Gmail, YouTube and every other service of the web. No sync of "
         "bookmarks or passwords from a Google account. It does not update by itself: a newer Firefox comes with a new "
         "image or as an APK you install."],
        [ui("VLC") + " 3.7.1", "The VLC player of VideoLAN, for video and audio.", "The official x86_64 build."],
        [ui("Files"), "The file manager of AOSP (it also lists the Downloads).", "It opens APK files, so it is how you install "
         "an app. It also shows the USB sticks you plug in; other apps do not see them."],
        [ui("Settings"), "The Settings of AOSP.", "Wi-Fi, Bluetooth, sound, display, language and time zone, and "
         + ui("Wallpaper & style") + "."],
        [ui("Wallpaper & style"), "The AOSP selector for the wallpaper, the system colours, the dark mode and the grid "
         "of icons.", "Opened from Settings or by touching and holding the wallpaper of the home screen. Nine wallpapers "
         "are included: Electric Blue and eight with free licences (see " + rif("Licences and third-party components") + ")."],
        [ui("AOSP INSTALLER"), "The app that copies the system from the stick to a disk.", "Present <b>only while the "
         "system runs from the stick</b>; it is not in an installed system. See " + rif("Installing on a disk") + "."],
        ["Home screen and keyboard", "The AOSP launcher (Launcher3) and the AOSP on-screen keyboard.",
         "The home screen is empty at first: no app is pinned, and every app, Firefox included, is opened from the launcher's list of all apps."],
    ], "«TAB» — The apps of the 1.0 image") + \
    p("Behind the scenes there is also the <b>system WebView</b> (the engine that other apps use to show web pages), "
      "built from the sources of Chromium 159. It is not a browser app: you never open it, but it is why some apps show "
      "web content. Installing an APK also uses the system's package installer, which has no icon: it opens by "
      "itself when you open an APK file.") + \
    ul([
        "<b>Standard AOSP, in English.</b> The system starts in English (US), with the time zone Europe/Rome. You change "
        "the language and the time zone in " + ui("Settings") + "; the other languages of AOSP are available.",
        "<b>Screenshots and screen recording</b> are in the quick settings (swipe down from the top): touch the "
        + ui("Screen record") + " tile and choose a screenshot or a recording.",
        "<b>Lock screen without a PIN.</b> At start the screen shows the lock screen and you unlock it by swiping.",
        "<b>The system is closed to debugging.</b> The delivery image has Android's debug bridge (adb) closed: nothing "
        "can reach the device from the network or from a computer without an authorisation given on the device itself.",
    ]) + \
    note("if you were given a different image, one with a name like “amici-N” or an installed copy of an older build, "
         "it may carry diagnostic tools that this manual does not describe.", "A different image.")

S_NOT = p("What AOSP Live deliberately is not, and what it does not do:", lead=True) + \
    ul([
        "<b>No Google.</b> No Play Store, no Google account in the system, no Google apps and no Google Play services. "
        "Gmail, YouTube, Google Maps and similar services are used from their web sites, in the browser, like on any "
        "computer.",
        "<b>No app store at all.</b> Other apps are installed by hand from APK files (see " + rif("Everyday use") + "). "
        "Nothing updates by itself: apps from APK are updated by installing the new APK; the system, Firefox and VLC "
        "are updated only by a new image.",
        "<b>No apps made only for ARM.</b> There is no translation layer. Only apps built for <b>x86_64</b>, or "
        "“universal” ones that include x86_64, install and run.",
        "<b>No permanent storage in live mode.</b> Apps you install, files you save and settings you change live in "
        "memory and disappear when you switch off. It was a decision, to keep things simple; the way to keep them is to "
        "install the system on a disk (see " + rif("Live and installed compared") + ").",
        "<b>No telephone, contacts, calendar, mail, music, gallery, clock or calculator apps</b>, and no camera app. Web pages and "
        "apps you install can use the cameras (see " + rif("Hardware tried so far") + "), but the system brings no "
        "app to take photos.",
        "<b>No terminal app.</b> A terminal such as Termux can be installed as an APK; it is optional and not part "
        "of the image.",
        "<b>No protected video.</b> Streaming services that need Widevine (Netflix and similar) do not play: there is no "
        "Widevine in the system.",
        "<b>No push notifications from closed web sites.</b> A web site notifies you only while it is open; a web app "
        "“installed” from the browser is a full-screen shortcut.",
        "<b>No encrypted disk and no TEE.</b> The system keeps its keys in software, and an installed system is not "
        "encrypted.",
        "<b>No Secure Boot.</b> The image is not signed for it, so Secure Boot has to be off (see " + rif("Requirements") + ").",
        "<b>Not tested for compliance.</b> AOSP Live follows AOSP but is not a certified Android device, and does not "
        "aim to be.",
    ])

S_HW = p("The honest picture of where the system was tried. “Verified” means that a person used it on the real device; "
         "“virtual machine only” means that it passes the project's tests in a virtual machine but was not checked on "
         "the real hardware.", lead=True) + \
    table(["", "Chuwi Hi10 X1", "Chuwi Hi10 Max"], [
        "The two tablets",
        [ "<b>Device</b>", "Intel N100, 8 GB, Intel UHD graphics, 800x1280 touch screen, Intel Wi-Fi and Bluetooth. "
         "The reference device.", "Intel Core Ultra 5 125U, 12 GB, Intel Arc graphics, 2880x1920 touch screen with pen, "
         "Realtek RTL8851BE Wi-Fi and Bluetooth. Used with the same image as the X1."],
        "Parts that were tried on the real tablets",
        ["Starting from the stick, graphics, home screen", pill("Verified", "ok"), pill("Verified", "ok")],
        ["Touch screen (and pen)", pill("Verified", "ok"), pill("Verified", "ok") + " touch and pen"],
        ["Wi-Fi", pill("Verified", "ok"),
         pill("Verified", "ok") + " It needed a specific fix for this chip. Errors of the chip's firmware were seen "
         "in use and recovered by themselves; a long stability test was not concluded."],
        ["Bluetooth", pill("Verified", "ok") + " keyboard and mouse", pill("Verified", "ok")],
        ["Sound: speakers", pill("Verified", "ok"), pill("Verified", "ok")],
        ["Sound: built-in microphone", pill("Verified", "ok"), pill("Not verified", "off")],
        ["Sound: wired headphones (jack) and USB earphones", pill("Verified", "ok") + " (author, December 2026, 1.0)",
         pill("Not verified", "off")],
        ["Screen rotation, brightness, battery level", pill("Verified", "ok"), pill("Verified", "ok") + " including the charging bolt"],
        ["Suspend and wake-up (sleep)", pill("Verified", "ok") + " many cycles", pill("Verified", "ok")],
        ["Cameras", pill("Verified", "ok") + " the two built-in cameras gave a preview and photos in a browser, on an "
         "earlier build", pill("Verified", "ok") + " the USB cameras"],
        ["Installing on a USB stick and starting the installed system",
         pill("Verified", "ok") + " on one of the two tablets (the text and the touch installer); which one is not recorded",
         pill("Verified", "ok") + " on one of the two tablets (see the left cell)"],
        "Not verified",
        ["Bluetooth headphones", pill("Not verified", "off"), pill("Not verified", "off")],
        ["Installing on the computer's internal disk", pill("Virtual machine only", "wait"), pill("Virtual machine only", "wait")],
    ], "«TAB» — What was tried on the two Chuwi tablets") + \
    p("<b>Other computers.</b> The system is generic by construction (no value is tied to one model where a generic way "
      "exists), but <b>nothing else has been tried on a real computer</b>:") + \
    ul([
        "<b>AMD graphics:</b> tried only with a Radeon RX 6800 passed through to a virtual machine. <b>NVIDIA:</b> "
        "<b>not verified</b>.",
        "<b>Sound with a DSP</b> (many laptops of recent years): not handled; it is the weakest point of the system.",
        "<b>Parts tied to the model</b> (suspend, special sensors, built-in cameras, the audio) vary from one computer to "
        "another and are guaranteed only on the Chuwi tablets. Elsewhere the system goes as far as the generic "
        "components go.",
        "<b>Memory cards and some file systems:</b> USB sticks formatted as FAT or exFAT are seen by " + ui("Files")
        + "; NTFS, ext4 and F2FS media cannot be mounted; the built-in SD card reader of a computer is not covered.",
    ]) + \
    note("a computer you try may start with a black or a slow screen, no Wi-Fi, no sound. It is not a surprise and it "
         "is not a failure of your stick; " + rif("When something does not work") + " tells you what to do, and your "
         "report of what worked and what did not is what lets the system grow.", "If your computer is not in the table.")

S_LIVE = p("The same system can run in two ways. The difference is one thing: <b>what is kept</b>.", lead=True) + \
    table(["", "Live (from the stick)", "Installed (on a disk)"], [
        ["Where the system is", "On the stick. It is read from the stick as it runs, or copied into memory at start (then you "
         "may pull the stick out).", "On the disk you chose. The stick is no longer needed."],
        ["What is kept after switching off", "<b>Nothing.</b> Apps you installed, files, Wi-Fi passwords and settings are in "
         "memory and are gone.", "<b>Everything</b>: apps, files, settings."],
        ["The computer's own disk", "Never mounted, never written to.", "<b>Erased.</b> The disk you choose for the "
         "installation is wiped completely."],
        ["How it starts", "Boot screen with two entries, started by itself after 5 seconds; the stick has to be chosen "
         "from the firmware's boot list if the computer does not do it.", "By itself from the disk, with the boot screen "
         "hidden. If the firmware keeps an old entry (for example “Windows Boot Manager”) and does not start the new disk, "
         "choose the disk from the firmware's boot list."],
        [ui("AOSP INSTALLER"), "Its icon is on the home screen apps.", "Not present: no icon and no app."],
        ["Encryption", "Not applicable: nothing is saved.", "<b>Not encrypted</b>, for now."],
        ["Updating", "Write a new image on the stick.", "Install again: it erases the data on the disk."],
        ["Both", "Same system, same apps, same lock screen without a PIN.", "Same system, same apps."],
    ], "«TAB» — Live and installed side by side") + \
    p("<b>Installing</b> copies the system from the stick to a disk you pick, erasing it. There are two ways: the "
      + ui("AOSP INSTALLER") + " app (by touch), and the text installer started from the boot screen (with a "
      "keyboard, in English). The installer shows only disks that are big enough, which is the system plus 2 GiB for "
      "your data, and never shows the stick you started from. Both are described in " + rif("Installing on a disk") + ".") + \
    warn("the installer erases the whole disk you choose, and asks twice (the app) or asks you to type ERASE (the text "
         "version). Check the model and the size of the disk before you confirm.", "It erases the disk you choose.")

S_LICENCE = p("AOSP Live is made of open-source components. This is the list of the main ones, with the licence of each. "
              "The texts of the licences are the ones published by their authors; this table is a summary, not the licences.",
              lead=True) + \
    table(["Component", "Version", "Licence", "Where it comes from"], [
        ["Android (AOSP)", "Android 17, branch " + c("android17-release"), "Apache 2.0, with BSD for parts such as "
         "wpa_supplicant", "android.googlesource.com"],
        ["Linux kernel", "7.3", "GPL 2.0", "kernel.org (the project adds a few patches, in " + c("kernel/patch/") + ")"],
        ["Linux firmware (drivers' blobs)", "20261124", "Various redistributable licences of the makers (no source)",
         "kernel.org; all of it is included, for generality"],
        ["Mesa (Intel, AMD and NVIDIA graphics)", "26.1.0-devel", "MIT", "From the AOSP sources"],
        ["libcamera (cameras)", "0.8.0", "LGPL 2.1 or later", "libcamera.org, with patches in " + c("hal/libcamera/patch/")],
        ["systemd-boot (boot loader)", "257", "LGPL 2.1 or later", "systemd project"],
        ["Firefox", "162.0", "Mozilla Public License 2.0 (the official binary, not modified, with the Mozilla "
         "trademark)", "archive.mozilla.org"],
        ["System WebView (from Chromium)", "159.0.8154.33", "BSD (3 clauses); ffmpeg decoders under LGPL 2.1", "Built from the "
         "official Chromium sources"],
        ["VLC for Android", "3.7.1", "GPL 2 or later; LGPL 2.1 or later for libvlc", "videolan.org"],
        ["Wallpapers", "8 + Electric Blue", "CC BY-SA 4.0 and LGPL 3.0 (authors and texts in the credits)",
         "KDE Plasma's wallpapers"],
    ], "«TAB» — Main components and licences") + \
    ul([
        "<b>Credits of the wallpapers</b> are in the system, in " + sysf("/product/etc/chuwiandroid/sfondi")
        + ", with the texts of the licences. The authors are named there.",
        "<b>Firefox</b> shows its own list of licences at " + sysf("about:license") + " in the browser.",
        "<b>The scripts and the patches of AOSP Live</b> are in the public repository; the terms of their use are those "
        "stated there. The delivery image is © 2026 Nicola Fiorillo.",
        "<b>Trademarks.</b> Android is a trademark of Google LLC; Firefox and Mozilla are trademarks of the Mozilla "
        "Foundation. AOSP Live is not made by, and is not endorsed by, either of them.",
    ])

CHAPTER = ("What AOSP Live is", [
    ("AOSP Live in short", S_SHORT),
    ("Requirements", S_REQ),
    ("What you get", S_GET),
    ("What AOSP Live is not", S_NOT),
    ("Hardware tried so far", S_HW),
    ("Live and installed compared", S_LIVE),
    ("Licences and third-party components", S_LICENCE),
])
