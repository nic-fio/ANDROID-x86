"""User Manual, chapter 4 — installing AOSP Live on a disk: what is erased, the AOSP INSTALLER app, the text version
from the boot menu, what the installer writes, the first start of the installed system, updating and going back.
Sources: app/installa/LEGGIMI.md, app/installa/res/values/strings.xml (the exact English labels),
app/installa/src/org/chuwiandroid/installa/InstallaActivity.java, app/installa/motore/chuwi-installa.c (rules, text
version, order of the writes, space needed), app/installa/init.installa.rc (installer hidden after installation),
live/stadio-zero/chuwi-live-init.c (installed start), avvio/menu/voci.conf (entry names), FATTIBILITA.md
("Rimandato alla versione installata"), USO.md (section 4: partly superseded), PROBLEMI.md (LIV-05, LIV-10, LIV-27,
LIV-28, LIV-30, LIV-31, APP-39, APP-40), PIANO.md (R-I, R-F: tests on the tablets).
The sizes are read from the partition table of the released 1.0 image (see S_ERASED) and from MIN_USERDATA in the engine."""
from build import arrow, box, c, fig, key, note, p, rif, steps, table, term, text, tip, ui, ul, warn, zone

# ── Figure: the six steps with the app ───────────────────────────────────────────────
_nodes = [
    ("Open the app", "AOSP INSTALLER", "navy"),
    ("Choose a disk", "stick never listed", "blue"),
    ("Confirm twice", "warning, then a tick", "amber"),
    ("Wait", "bar and phases", "light"),
    ("Restart", "remove the stick first", "green"),
]
_w, _gap = 143.2, 36
_body = []
for _i, (_t, _s, _col) in enumerate(_nodes):
    _x = 20 + _i * (_w + _gap)
    _body.append(box(_x, 26, _w, 64, _t, _s, _col))
    if _i < len(_nodes) - 1:
        _body.append(arrow(_x + _w + 2, 58, _x + _w + _gap - 2, 58))
PIC_STEPS = fig("".join(_body), 900, 100, "«FIG» — Installing with the app: the five steps")

# ── Figure: the disk before and after ─────────────────────────────────────────────────
PIC_DISK = fig(
    zone(20, 12, 860, 96, "Before")
    + box(40, 44, 820, 50, "Everything that was on the disk", "other systems, files, old partitions", "soft")
    + arrow(450, 110, 450, 148, "#d97706", False, "erased and written again", 560, 134)
    + zone(20, 152, 860, 120, "After")
    + box(40, 186, 100, 60, "Boot (ESP)", "64 MiB", "navy", 12)
    + box(146, 186, 330, 60, "System", "about 3.1 GiB, read-only", "blue")
    + box(482, 186, 88, 60, "Metadata", "16 MiB", "light", 11)
    + box(576, 186, 284, 60, "Data", "the rest of the disk, 2 GiB or more", "green"),
    900, 282, "«FIG» — What the disk looks like after the installation")

S_ERASED = p("Installing copies AOSP Live from the stick onto a disk of the computer so that it starts without the stick and keeps "
             "its apps, files and settings. <b>It erases the whole disk you choose.</b> Read this section before you "
             "start.", lead=True) + \
    warn("<b>Everything</b> on the chosen disk is destroyed: the system that was there (Windows, Linux or other), your "
         "files, the recovery partitions. The disk is repartitioned from the beginning and <b>there is no undo</b>. "
         "AOSP Live takes the <b>whole disk</b>: it cannot be installed next to another system on the same disk, "
         "and the project does not offer a way to share the disk.", "The whole disk is erased.") + \
    ul([
        "<b>Back up first.</b> Copy what you want to keep to another disk or a USB drive from the system that is "
        "on the disk now, before you start from the AOSP Live stick.",
        "<b>Choose the disk with care.</b> The installer lists internal disks (eMMC, NVMe, SATA) and other USB drives, with "
        "model and size, and never lists the stick you started from. If you have a spare USB drive, installing on "
        "it is a way to try the installed system without touching the computer's disk.",
        "<b>Keep the power on.</b> Plug in the charger and do not switch off during the installation. If it is "
        "interrupted, the disk is left <b>unusable until installed again</b> (see "
        + rif("What the installer does to the disk") + ").",
        "<b>Space.</b> The disk must hold the system, the boot partition and at least 2 GiB for your data: about "
        "<b>5.6 GB</b> in all for the 1.0 image. A disk that is too small is shown in the list with the space it would "
        "need, rounded up to whole gigabytes, and cannot be chosen.",
        "<b>The stick stays as it is.</b> The installer only reads from it. You can use the same stick to install on "
        "another computer or to run the live system again.",
        "<b>A keyboard is useful</b> (necessary for the text version). The app works by touch alone.",
    ]) + \
    table(["", "What the installer will accept", "What it refuses"], [
        ["Disks", "Internal eMMC, NVMe and SATA disks, and other USB drives, big enough for the system.",
         "The stick AOSP Live started from (and any copy of it); read-only disks; disks with a mounted partition or in use as "
         "swap; the special areas of an eMMC; virtual disks."],
        ["The computer", "A computer where AOSP Live is running <b>from the stick</b>, in live mode.",
         "Any request made when the system is already installed: the installer is not even present there."],
    ], "«TAB» — Which disks are offered") + \
    note("the project tested the installation on <b>USB drives</b> on the tablets (text version and app, and the installed system "
         "started and kept its data) and on a virtual NVMe disk. The installation on the Chuwi's <b>internal "
         "eMMC</b> has <b>not been confirmed</b> on the real hardware in the project's records; the firmware has to find "
         "the new boot partition (see " + rif("If the installation fails or the disk does not start") + ").", "What was tested.")

S_CHOOSE = p("There are two installers. They do the same thing with the same engine and the same safety rules; they differ in how "
             "you talk to them.", lead=True) + \
    table(["", "AOSP INSTALLER app", "Text version"], [
        ["Where", "An icon in the list of apps of the live system.", "An entry of the boot menu, " + ui("Installa AOSP Live") + "."],
        ["Controls", "Touch, or mouse and keyboard.", "<b>Keyboard only</b>: numbers, letters and Enter."],
        ["Language", "Follows the system language: English, Italian, French, German, Spanish, Portuguese (other languages "
                     "show English).", "English only."],
        ["Confirmation", "A warning screen, then a window with a tick box (" + ui("I understand") + ").",
         "You type the word <b>ERASE</b>."],
        ["Progress", "A bar and the name of the phase.", "A line for each phase and a percentage every 10%."],
        ["Needs", "Android running in live mode.", "Nothing but the stick: Android is not started."],
        ["Use it when", "Normally.", "The app does not open, or you prefer the keyboard."],
    ], "«TAB» — The two installers") + \
    p("The text version does not start Android: it runs straight after the boot menu, which makes it the installer to "
      "try if the live system itself has a problem on your computer.")

S_APP = p("This is the usual way. Start AOSP Live from the stick (see " + rif("Starting AOSP Live") + ") and wait for the home "
          "screen. The app is called <b>AOSP INSTALLER</b>, in every language, and has an icon in the list of apps.",
          lead=True) + PIC_STEPS + \
    steps([
        "<b>Open the app.</b> Swipe up from the bottom of the home screen to see all the apps and touch " + ui("AOSP INSTALLER") + ". "
        "The screen says " + ui("Install AOSP Live on a disk of this device, so that it starts without the USB stick.") + ". "
        "The app works with the screen in either orientation.",
        "<b>Wait for the list.</b> " + ui("Looking for disks…") + " is shown for a moment, then " + ui("Choose the disk to install on")
        + ". Each disk is a button showing its <b>model</b> and, on the next line, its size and type, for example "
        + ui("128 GB · eMMC") + " (types: eMMC, NVMe, USB, SATA, Other). A disk without a name is shown as "
        + ui("Unnamed disk (name)") + ".",
        "<b>Check that it is the right disk</b> and touch it. If nothing suitable is found, you get "
        + ui("No disk available") + " and the button " + ui("Search again") + "; plug the drive in and touch it. "
        "Disks that are too small are written in red below the list, as "
        + ui("name: too small, at least 6 GB needed") + ".",
        "<b>First warning.</b> A red screen asks " + ui("Erase this disk?") + " and says " + ui("All the contents of … will be erased.")
        + " with the model, and " + ui("Everything stored on this disk (system, files, apps) will be lost for good. This cannot be undone.")
        + " Touch " + ui("Back") + " to change your mind, or " + ui("Continue") + ".",
        "<b>Last confirmation.</b> A window " + ui("Last confirmation") + " repeats the model and size: "
        + ui("… will be erased and AOSP Live will be installed on it.") + " The button " + ui("Erase and install")
        + " is <b>switched off</b> until you tick " + ui("I understand") + ". Touch " + ui("Cancel") + " to give up. "
        "Nothing has been written until you touch " + ui("Erase and install") + ".",
        "<b>Wait.</b> The title becomes " + ui("Installing…") + " with a bar and the current phase. The message "
        + ui("Do not turn off the device and do not remove the USB stick.") + " stays on screen, the screen "
        "stays awake and the back button does not work. The app has translated names for " + ui("Checking the copy")
        + ", " + ui("Setting up the boot") + " and " + ui("Writing the partitions") + "; for the other phases of the 1.0 "
        "image (cleaning the disk, then one phase for each partition being copied, then the data space) it shows the "
        "<b>installer's own word</b> instead, for example <i>pulizia</i> or the name of a partition such as "
        "<i>system</i>. This is cosmetic: follow the <b>bar</b>, not the words. The time was not measured on the "
        "tablets; the copy is the long part.",
        "<b>Restart.</b> At the end the screen says " + ui("Installation complete") + ": "
        + ui("Installation complete: remove the USB stick and restart") + ". <b>Remove the stick</b>, then touch "
        + ui("Restart") + ". If the restart fails, the app says " + ui("The device could not be restarted: switch it off with the power button.")
        + " and you switch off with the power button.",
    ]) + \
    p("<b>If you leave the app during the installation</b> (the home button, the app list), the installation goes on in "
      "the background. Open the app again and it picks up where the installation is, and after it has "
      "finished it shows " + ui("Installation complete") + " again. <b>Do not remove the stick</b> until it does.") + \
    p("<b>If it fails</b>, the app shows " + ui("Installation failed") + " with the reason after " + ui("Nothing more was done. Reason:")
      + " (for example " + ui("the installer did not answer") + " when the engine stops talking for too long), and a button "
      + ui("Back to the disk list") + ". See " + rif("If the installation fails or the disk does not start") + ".") + \
    tip("the app changes language at once if you change the system language while it is open, without losing "
        "what you had chosen. The name of the app and of the menu entry stay the same.", "Language.")

S_TEXT = p("The text version runs <b>instead of Android</b>, straight from the boot menu. You need a keyboard: the tablet's, or a "
           "USB one.", lead=True) + \
    steps([
        "Start the computer from the stick (" + rif("Opening the firmware's boot menu") + ").",
        "In the boot menu stop the countdown with any key, select " + ui("Installa AOSP Live") + " with " + key("↓")
        + " and press " + key("Enter") + ". The screen shows the progress lines of the start-up stage, then "
        "<b>=== Install AOSP Live on a disk ===</b>. The program waits up to a minute for the stick and a few "
        "seconds more for the other disks to be recognised.",
        "Read the numbered list, for example:",
    ]) + \
    term("Disks you can install on:\n"
         "  1) Example eMMC 128G - 128.0 GB - emmc (mmcblk0)\n"
         "  2) Example USB Drive - 16.0 GB - usb (sda)\n"
         "Not suitable: sdb (too small, needs at least 6 GB)\n"
         "\n"
         "Type the disk number (0 to cancel, R to refresh the list): ", "The list of disks (example)") + \
    p("Each line has the model, the size, the type (<i>emmc</i>, <i>nvme</i>, <i>usb</i>, <i>sata</i> or <i>other</i>) and, in "
      "brackets, the name Linux gives the disk. <b>The stick you started from never appears.</b> Disks listed under "
      "<i>Not suitable</i> cannot be chosen; <i>too small</i> says how many gigabytes would be needed.") + \
    steps([
        "Type the <b>number</b> of the disk and press " + key("Enter") + ". <b>0</b> cancels and <b>R</b> reads the list again "
        "(useful if you plug in a drive now). A wrong entry is refused with <i>Invalid choice.</i> and the list stays.",
        "The screen warns: <b>WARNING: ALL the contents of &lt;model&gt; (&lt;size&gt; GB) will be erased.</b> Type "
        "<b>ERASE</b>, in capitals, and press " + key("Enter") + ". Anything else cancels: you get <i>Cancelled: no disk "
        "was touched.</i> and, after " + key("Enter") + ", the computer restarts.",
        "Wait. The program prints <i>Installing on &lt;disk&gt;: do not switch off.</i> and then the phases, with a "
        "percentage every ten per cent.",
    ]) + \
    term("Preparing the disk...\n"
         "Copying partition esp...\n"
         "Copying partition super...\n"
         "Copying partition system...\n"
         "  10%\n"
         "  20%\n"
         "  ...\n"
         "Preparing the data space...\n"
         "Verifying...\n"
         "Setting up the boot...\n"
         "Writing the partition table...\n"
         "Verifying...\n"
         "  100%\n"
         "\n"
         "Installation complete.\n"
         "Remove the USB stick and press Enter to restart.", "The phases (the exact lines and percentages vary)") + \
    steps([
        "<b>Remove the stick</b>, then press " + key("Enter") + ". The computer restarts and starts from the disk.",
    ]) + \
    p("If something fails, the program writes <b>ERROR: installation failed (reason). The disk may be incomplete.</b> and "
      "waits for " + key("Enter") + " to restart. If it cannot find the stick or the disks, it says so and also waits "
      "for " + key("Enter") + ".") + \
    warn("typing <b>ERASE</b> starts the writing at once: after that line there is no further question.",
         "No second chance.")

S_DOES = p("The installer works on the <b>whole disk</b> and in a fixed order, built so that a failure leaves a disk that is "
           "clearly empty, never one that is half-written and looks usable.", lead=True) + PIC_DISK + \
    table(["Order", "What is written", "If it stops here"], [
        ["1", "The first and last megabyte of the disk are zeroed: the old partition table disappears.", "The old system is "
                                                                                                         "gone; no new one."],
        ["2", "The partitions of the stick (boot, system and the others) are copied block by block, with a checksum, "
              "and the beginning and end of the data partition are cleared.", "No partition table yet: "
                                                                                          "the disk is empty."],
        ["3", "Everything copied is read back, without the memory's cache, and compared with the stick.", "Same: no table."],
        ["4", "The boot entry is written in the new boot partition: one entry, no menu, marked as <i>installed</i>.", "Same."],
        ["5", "<b>Only now</b> the new partition table is written (backup copy, main copy, protective record).",
         "—"],
        ["6", "The system is asked to re-read the table and the table is checked.", "—"],
    ], "«TAB» — The order of the writes on the disk") + \
    p("The new system takes <b>the whole disk</b>: the boot partition (64 MiB), the system partitions (about 3.1 GiB together, "
      "the same as on the stick), a small metadata partition (16 MiB) and a <b>data partition that fills what is left</b>, not "
      "less than 2 GiB. Your files, apps and settings will go in that data partition (see "
      + rif("The first start of the installed system") + ").") + \
    note("the sizes of the partitions and the 2 GiB for data are what the 1.0 image and the installer contain at the time of "
         "writing; the 5.6 GB total is the sum of those, computed by the installer from the stick itself, so it will follow "
         "any future image.", "Where the numbers come from.")

S_FIRSTINST = p("When the installation is complete, <b>remove the stick</b> and restart. The computer boots from the disk, with no "
                "stick and no boot menu: the new entry has no countdown, so the system starts straight away.", lead=True) + \
    ul([
        "<b>The first start is a little longer.</b> Android formats the empty data partition (ext4) the first time. The extra time "
        "was not measured.",
        "<b>The same system.</b> The installed system is a byte-for-byte copy of the live one: same apps (Firefox, VLC, Files, "
        "Settings), same empty home screen, same lock screen without a PIN, the same closed debugging access. The language is "
        "English and the time zone is Europe/Rome, as on the stick (see " + rif("The first start") + ").",
        "<b>No installer.</b> The AOSP INSTALLER icon and the app are <b>not present</b> in the installed system: it is "
        "hidden at start, so nothing can be erased from there by mistake. To reinstall, use the stick (see "
        + rif("Updating, reinstalling and going back") + ").",
        "<b>Your data stay.</b> Apps from APK files, files, Wi-Fi passwords, language, the wallpaper: everything you set is "
        "kept after a power-off, on the data partition.",
        "<b>No stick needed.</b> The system is read from the disk, and the stick can be kept in a drawer.",
        "<b>Not encrypted.</b> The data partition is <b>not encrypted</b> for now: whoever has the disk can read it. "
        "There is also no PIN on the lock screen.",
    ]) + \
    table(["", "Live (stick)", "Installed (disk)"], [
        ["Needs the stick", "Always at the start; in stick mode all the time.", "No."],
        ["Boot menu", "Visible for 5 seconds.", "None: starts at once."],
        ["Apps, files and settings", "Lost at power-off.", "Kept."],
        ["First start", "At every start.", "Once (a little longer: the data partition is formatted)."],
        ["AOSP INSTALLER", "In the list of apps.", "Not present."],
        ["Secure Boot", "Must be off.", "Must be off."],
        ["Encryption", "Not applicable (data in memory).", "Not encrypted."],
    ], "«TAB» — Live system and installed system") + \
    note("to make the firmware start from the disk, the installer relies on the standard boot file of the boot partition. A computer "
         "that keeps an older entry (for example <i>Windows Boot Manager</i>) may keep trying it: choose the disk by hand from the "
         "firmware's boot menu, as in " + rif("Opening the firmware's boot menu") + ".", "Which entry does the firmware use?")

S_FAILS = p("Most of the problems at this stage have a short list of causes.", lead=True) + \
    table(["What you see", "What it means, and what to do"], [
        ["The list has no disk, or only " + ui("No disk available"),
         "No disk is both big enough and allowed. Check the size (see " + rif("Before you install: what is erased and what is needed")
         + ") and that the drive is plugged in; use " + ui("Search again") + " (app) or <b>R</b> (text version)."],
        ["The disk you want appears under <i>Not suitable</i> or in red", "It is too small, read-only or in use: the line says "
                                                                           "which. Use another disk."],
        ["The stick does not appear as a choice", "On purpose: the stick the system was started from is never offered."],
        ["The app says " + ui("Installation failed") + " or the text version <i>ERROR: installation failed</i>",
         "The disk is left <b>empty or incomplete</b>: nothing on it works. Read the reason, restart from the stick and install "
         "again, on the same disk or another one."],
        ["The installation seems stuck", "Wait: the copy is slow on slow drives. After a very long silence the app gives up with "
                                          + ui("the installer did not answer") + " and offers " + ui("Back to the disk list") + "."],
        ["After the restart the computer starts its old system, or shows nothing", "The firmware did not pick the new disk. "
                                                                                    "Open the firmware's boot menu, choose the disk by "
                                                                                    "its name, and check Secure Boot is still off. "
                                                                                    "The firmware starting the installed disk by itself "
                                                                                    "is not confirmed for the Chuwi's internal eMMC."],
        ["The installed system does not start at all", "Start from the stick (still intact) and install again."],
    ], "«TAB» — Problems at the installation") + \
    p("For anything not here, see " + rif("When something does not work") + ".")

S_UPDATE = p("<b>There is no update of an installed system.</b> This is a limit of the 1.0 release, stated in the project's "
             "own notes: updating the system while keeping the data is <b>not done</b>. What exists is to install again, "
             "which erases the data partition together with everything else.", lead=True) + \
    ul([
        "<b>A new version of AOSP Live</b> comes as a new image to write to a stick (see " + rif("Writing the USB stick")
        + "). To move an installed system to it, start from the new stick and install again: it erases the disk, "
        "including your files and apps.",
        "<b>Before you reinstall,</b> copy what you want to keep. In the installed system, use <b>Files</b> to copy it to a USB "
        "drive formatted FAT32 (only Files can see USB drives; NTFS, ext4 and F2FS drives are not usable). Then, after "
        "reinstalling, copy it back.",
        "<b>Apps and the browser</b> installed from an APK are updated by hand, with a new APK; there is no store. Firefox and "
        "the system itself change only with a new image.",
        "<b>To reinstall</b> the same system, start from the stick and follow " + rif("Installing with the AOSP INSTALLER app")
        + " or " + rif("Installing with the text version from the boot menu") + ". The installer lists the installed disk "
        "like any other disk and erases it.",
        "<b>To go back to your previous system</b> there is <b>no way inside AOSP Live</b>: no uninstaller, no restore of the "
        "old partitions, no copy of them. You have to install the old system again with its own installer or from your own "
        "backup. The disk is whole, so no earlier system survives.",
        "<b>If you just want to try</b>, do not install: the live system leaves the computer's disk untouched and the "
        "computer goes back to its own system when you remove the stick.",
    ]) + \
    note("the project has a script for the people who build the system, to update some components of the image. It is not "
         "meant for the person who uses the stick and does not update an installed system.", "For builders.")

CHAPTER = ("Installing on a disk", [
    ("Before you install: what is erased and what is needed", S_ERASED),
    ("Choosing between the app and the text version", S_CHOOSE),
    ("Installing with the AOSP INSTALLER app", S_APP),
    ("Installing with the text version from the boot menu", S_TEXT),
    ("What the installer does to the disk", S_DOES),
    ("The first start of the installed system", S_FIRSTINST),
    ("If the installation fails or the disk does not start", S_FAILS),
    ("Updating, reinstalling and going back", S_UPDATE),
])
