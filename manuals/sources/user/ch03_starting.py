"""User Manual, chapter 3 — starting AOSP Live: firmware boot menu, Secure Boot, the AOSP Live boot menu, RAM or
USB stick, the first start, what is kept, switching off.
Sources: avvio/menu/voci.conf, avvio/menu/genera-menu.sh, avvio/menu/istruzioni-utente.md,
avvio/crea-immagine.sh (boot menu timeout, kernel command line), live/istruzioni-utente.md,
live/stadio-zero/chuwi-live-init.c (RAM/stick choice, thresholds, on-screen lines, errors),
device/live/live.rc, device/chuwiandroid_x86_64.mk (locale, time zone), app/primo-avvio/ (wizard, switched off),
app/installa/LEGGIMI.md, USO.md (sections 2, 4, 5, 7: partly superseded), ANALISI-TABLET.md (firmware),
PROBLEMI.md (AVV-02, AVV-05, AVV-06, LIV-05, LIV-06, LIV-08, LIV-10, LIV-24, LIV-25, BAT-10), PIANO.md (boot times).
The partition sizes quoted for the RAM threshold are read from the partition table of the released 1.0 image."""
from build import arrow, box, c, diamond, fig, key, note, p, path, rif, steps, sysf, table, term, text, tip, ui, ul, warn, zone

# ── Figure: the path from the power button to the lock screen ───────────────────────────
_nodes = [
    ("Firmware", "UEFI, Secure Boot off", "dark", ["Boot list of the", "computer: F7 on", "the Chuwi"]),
    ("Boot choice", "5 s, AOSP Live first", "navy", ["Arrows and Enter;", "a keyboard is", "needed to change"]),
    ("Start-up stage", "RAM or USB stick?", "blue", ["Decides alone;", "a few lines", "on the screen"]),
    ("Android 17", "drivers and services", "light", ["The screen", "stays dark for", "a while"]),
    ("Lock screen", "swipe to unlock", "green", ["No PIN;", "home screen", "is empty"]),
]
_w, _gap = 143.2, 36
_body = []
for _i, (_t, _s, _col, _notes) in enumerate(_nodes):
    _x = 20 + _i * (_w + _gap)
    _body.append(box(_x, 26, _w, 64, _t, _s, _col))
    if _i < len(_nodes) - 1:
        _body.append(arrow(_x + _w + 2, 58, _x + _w + _gap - 2, 58))
    for _j, _line in enumerate(_notes):
        _body.append(text(_x + _w / 2, 118 + _j * 16, _line, 11, "#475569"))
PIC_PATH = fig("".join(_body), 900, 176,
               "«FIG» — From the power button to the lock screen")

# ── Figure: how the start-up stage chooses between RAM and the stick ───────────────────────
PIC_CHOICE = fig(
    box(20, 94, 150, 60, "Start-up stage", "looks at the stick", "navy")
    + arrow(172, 124, 212, 124)
    + text(300, 52, "usable memory at least", 11, "#475569") + text(300, 67, "5.2 GiB?", 11, "#475569")
    + diamond(300, 124, 170, 100, "Enough RAM?")
    + arrow(387, 124, 427, 124, "#16a34a", False, "yes", 407, 114)
    + text(515, 52, "copy estimated at", 11, "#475569") + text(515, 67, "20 s or less?", 11, "#475569")
    + diamond(515, 124, 170, 100, "Fast stick?")
    + arrow(602, 124, 652, 124, "#16a34a", False, "yes", 627, 114)
    + box(654, 94, 226, 60, "RAM mode", "copied; the stick can go", "green")
    + arrow(300, 176, 300, 212, "#d97706", False, "no", 316, 198)
    + arrow(515, 176, 515, 212, "#d97706", False, "no", 531, 198)
    + box(220, 214, 380, 52, "Stick mode", "read as needed; the stick must stay in", "amber"),
    900, 282, "«FIG» — The automatic choice between RAM mode and stick mode")

S_PATH = p("Starting AOSP Live means asking the computer to boot from the USB stick instead of from its own disk. "
           "You do this each time you want to use the system: nothing is written to the computer's disk, so "
           "without the stick the computer starts as it always did.", lead=True) + PIC_PATH + \
    table(["Stage", "What happens", "What you do"], [
        ["1. Firmware", "The computer's firmware (UEFI) looks for something to boot. By default it picks its own "
                        "disk, so you ask it for the stick.",
         "Open the firmware's boot menu and choose the stick (" + rif("Opening the firmware's boot menu") + "). "
         "Secure Boot has to be off (" + rif("Switching Secure Boot off") + ")."],
        ["2. Boot choice", "The boot menu of AOSP Live appears with two entries and a five-second countdown. When it "
                           "reaches zero the first entry starts.",
         "Normally nothing. A keyboard lets you stop the countdown, install, or change the mode (" +
         rif("The AOSP Live boot menu") + ")."],
        ["3. Start-up stage", "A small program decides whether to copy the system into memory or read it from the "
                              "stick, and shows a few lines of progress.",
         "Nothing. Do not remove the stick yet (" + rif("RAM or USB stick: how the choice is made") + ")."],
        ["4. Android", "The kernel and Android 17 start. The screen may stay dark or show text for a while.",
         "Wait."],
        ["5. Lock screen", "The lock screen appears, then the empty home screen.",
         "Swipe to unlock (" + rif("The first start") + ")."],
    ], "«TAB» — The five stages of a start") + \
    note("how long it takes depends on the stick, the USB port and the amount of memory. The only measurements in the "
         "project are older and were taken on test images before the automatic choice existed: about 57 seconds "
         "from kernel start to a finished boot on the Chuwi Hi10 X1, about 95 seconds on the Hi10 Max with a "
         "slow stick (the copy into memory ran at about 40 MB/s). The 1.0 image has <b>not</b> been timed on "
         "the tablets, so take these as an order of magnitude.", "How long?")

S_FIRMWARE = p("To start from the stick you have to interrupt the normal start and tell the firmware which device to use. "
               "The key to press, and the moment, depend on the manufacturer; the project documents only the "
               "Chuwi.", lead=True) + \
    steps([
        "Switch the computer off. <b>Plug in the stick.</b> On a tablet, also plug in a USB keyboard (through a hub if "
        "the tablet has one port): the keys below need a keyboard, and so does the AOSP Live menu.",
        "Switch on and, <b>straight away</b>, press the key for the firmware's boot menu. "
        "On the <b>Chuwi Hi10 X1</b> (and on the Chuwi tablets the project saw) it is " + key("F7") + ". "
        "On other computers it depends on the maker (often " + key("Esc") + ", " + key("F2") + ", " + key("F10") + ", "
        + key("F12") + " or " + key("Del") + "; this list is general knowledge, not tested by the project).",
        "In the list that appears, choose the <b>USB stick</b> with the arrow keys and press " + key("Enter") + ". If the "
        "stick is listed twice, choose the entry marked <b>UEFI</b>.",
        "If no boot menu appears, use the firmware's setup screen instead (on the Chuwi, " + key("Esc") + " or " + key("F2")
        + " if " + key("F7") + " does nothing) and put the USB stick first in the boot order.",
    ]) + \
    p("<b>A shortcut, once AOSP Live is running.</b> The boot menu of AOSP Live can restart the computer straight into "
      "the firmware's setup: see " + rif("The AOSP Live boot menu") + ".") + \
    note("if you have installed AOSP Live on the computer's disk (see " + rif("Installing on a disk") + "), the computer "
         "starts from that disk by itself and the firmware's boot menu is needed only to start from a stick again. "
         "If the firmware keeps an older entry (for example <i>Windows Boot Manager</i>) and the new disk does not "
         "start, choose the disk by hand from the same firmware menu.", "After installing.")

S_SECURE = p("The AOSP Live stick is <b>not signed for Secure Boot</b>, so the firmware refuses to start it while Secure Boot is "
             "on. Secure Boot must be <b>off</b>, on every computer. The project also requires a 64-bit <b>UEFI</b> "
             "firmware (x86_64); a computer with an old-style BIOS (legacy mode) cannot start the stick.", lead=True) + \
    ul([
        "<b>On the Chuwi Hi10 X1</b>, the reference tablet, the project found Secure Boot already off when it analysed "
        "the unit (firmware version SA10C.N1195.24071902.014) and had nothing to change. This does not mean that "
        "every unit leaves the factory this way: check.",
        "<b>On other computers</b>, the option is in the firmware's setup screen, usually under a <i>Security</i> or "
        "<i>Boot</i> tab, as <i>Secure Boot</i>, set to <i>Disabled</i>. Names and places vary, and some firmwares "
        "ask you to set an administrator password first. The project did not document any computer other than the "
        "Chuwi: look in the computer's own manual if you do not find it.",
        "To reach the setup screen, use the key from " + rif("Opening the firmware's boot menu") + " (the setup key, "
        "not the boot-list key), or choose <i>Reboot Into Firmware Interface</i> from the AOSP Live boot menu when the "
        "firmware offers it.",
    ]) + \
    warn("some computers ask for a recovery key the next time Windows starts after a firmware setting has been "
         "changed (BitLocker, for example). This is behaviour of that operating system, not of AOSP Live, and the "
         "project did not test it: make sure you have the recovery key before you change the setting on a computer that "
         "has an encrypted Windows.", "Encrypted Windows.") + \
    p("Secure Boot can be switched on again whenever you finish using AOSP Live. If you install AOSP Live on the "
      "computer's disk (see " + rif("Installing on a disk") + "), Secure Boot has to stay off for as long as that "
      "installation is used.")

S_MENU = p("A few seconds after the firmware hands over to the stick, the <b>AOSP Live boot menu</b> appears: a black screen with "
           "two entries and a countdown. If you do nothing, the first entry starts when the countdown ends, after "
           "<b>5 seconds</b>.", lead=True) + \
    table(["Entry", "What it does"], [
        [ui("AOSP Live") + " (the default)", "Starts AOSP Live. The start-up stage chooses by itself between RAM mode "
                                              "and stick mode (" + rif("RAM or USB stick: how the choice is made") + ")."],
        [ui("Installa AOSP Live"), "Starts the <b>text version of the installer</b> instead of Android, to install on a disk "
                                    "(see " + rif("Installing with the text version from the boot menu") + "). The first word of the "
                                    "name is Italian (<i>Install</i>); the program that runs is in English."],
        [ui("Reboot Into Firmware Interface"), "Under the two entries, only when the firmware supports it: restarts the "
                                               "computer into the firmware's setup screen (useful for the boot order or Secure Boot)."],
    ], "«TAB» — The entries of the boot menu") + \
    p("<b>The menu does not answer to touch</b>: you need a keyboard, the tablet's own or a USB one. Without a keyboard "
      "nothing is lost: after five seconds AOSP Live starts by itself, and you can still install with the app "
      "(see " + rif("Installing with the AOSP INSTALLER app") + ").") + \
    table(["Key", "What it does in the menu"], [
        ["any key", "Stops the countdown, so that you can read and choose."],
        [key("↑") + " " + key("↓"), "Move between the entries."],
        [key("Enter"), "Starts the selected entry."],
        [key("e"), "Opens the selected entry's command line for editing, to add a parameter (see below). "
                   "Press " + key("Enter") + " when you have finished to start with the change."],
    ], "«TAB» — Keys of the boot menu") + \
    p("<b>Forcing a mode.</b> Two parameters, not offered as menu entries, are still understood. To use one: stop the countdown, "
      "select " + ui("AOSP Live") + ", press " + key("e") + ", go to the <b>end</b> of the line, type a space and the "
      "parameter, press " + key("Enter") + ". What you type last wins over what the entry already contains.") + \
    table(["Parameter", "Effect"], [
        [c("chuwi.live=ram"), "Copies the whole system into memory, whatever the speed of the stick. If the memory is "
                              "really not enough the system does not start and says so."],
        [c("chuwi.live=chiavetta"), "Keeps the system on the stick, whatever the memory. The stick must stay in all "
                                    "the time."],
    ], "«TAB» — Parameters that force a mode") + \
    note("the parameters are typed by hand and nothing checks them for you: a mistyped one may simply have no "
         "effect. They are rarely needed; leave the default unless the automatic choice does not "
         "suit the computer (for example, a stick known to be slow on a computer with plenty of memory).",
         "Rarely needed.")

S_CHOICE = p("The default entry decides alone how to run: <b>in memory</b> (RAM mode) or <b>from the stick</b> "
             "(stick mode). The two behave differently with respect to the stick, which is why you may "
             "want to know which one was chosen.", lead=True) + \
    table(["", "RAM mode", "Stick mode"], [
        ["What happens", "The whole system (about 3.1 GiB) is copied into memory at start.",
         "The system stays on the stick and is read as it is needed."],
        ["Start", "A little longer: the copy depends on the speed of the stick.", "Starts at once."],
        ["The stick", "<b>Can be removed</b> once the home screen appears.", "<b>Must stay in</b> for the whole session."],
        ["Memory left to Android", "The memory beyond the copied system.", "More: the system itself is not held in memory."],
        ["Chosen when", "Enough memory <b>and</b> a fast stick (see below).", "Little memory, or a slow stick."],
    ], "«TAB» — RAM mode and stick mode") + PIC_CHOICE + \
    p("<b>The two conditions.</b> The first is the memory: the system partitions of the 1.0 image take "
      "3,160 MiB, and the start-up stage wants <b>2 GiB more</b> free, so it needs about <b>5.2 GiB</b> of usable memory "
      "(the figure the kernel reports, a little below the amount printed on the box). A computer with 6 GB of memory or "
      "more qualifies; with 4 GB it always reads from the stick. The second is the speed: before deciding, the start-up stage "
      "reads up to 64 MiB from the stick (for at most 4 seconds), estimates how long copying the whole system would take "
      "and chooses RAM only if the estimate is <b>20 seconds or less</b> (a stick that reads at roughly 160 MiB/s or "
      "better). If the speed cannot be measured, only the memory condition counts.") + \
    tip("a stick plugged into a slow port, or a slow stick, ends up in stick mode even on a computer with plenty of "
        "memory. If you want RAM mode, try another USB port (a USB 3 port, when there is one) or a faster stick before "
        "forcing it with " + c("chuwi.live=ram") + ".", "Slow stick?") + \
    p("<b>If the memory is not enough.</b> With " + c("chuwi.live=ram") + " forced and less than the system plus half a "
      "gigabyte of usable memory, the start-up stage stops with a message, waits <b>60 seconds</b> so that you can read it, "
      "and restarts. The same happens if the stick is not found within 60 seconds (see "
      + rif("Messages on the screen while it starts") + ").") + \
    p("<b>Your files and apps live in memory too.</b> In both modes the user's data are kept in a compressed area of memory "
      "of about half of the computer's RAM at the most, so a machine with little memory has little room for downloads and "
      "apps. When the area is full you get a “storage full” error, not a crash (see "
      + rif("What stays and what is lost in live mode") + ").")

S_MESSAGES = p("While the start-up stage works, a few lines appear on the screen. They start with <b>aosp-live:</b>; their text is "
               "in the project's own words and, in the 1.0 image, partly in Italian. They are progress reports: you do "
               "not have to do anything.", lead=True) + \
    term("aosp-live: chiavetta trovata (disco sda)\n"
         "aosp-live: lettura chiavetta 420 MiB/s, copia stimata 8 s (limite 20 s)\n"
         "aosp-live: modalita' RAM (automatica: RAM sufficiente e copia rapida)\n"
         "aosp-live: copia del sistema in RAM in corso (3160 MiB)\n"
         "aosp-live: copia in RAM finita in 9 s\n"
         "aosp-live: avvio di Android", "A start in RAM mode (example values)") + \
    table(["Line", "Meaning"], [
        ["stick found (disk <i>name</i>)", "The start-up stage found the stick and the system partitions on it."],
        ["reading speed and estimated copy", "The speed test of " + rif("RAM or USB stick: how the choice is made")
         + "; absent if the measurement failed or if a mode was forced."],
        ["mode RAM or mode stick, with the reason", "The decision. This is the line to read if you want to know whether you "
                                                    "may remove the stick."],
        ["copy of the system into RAM, then “finished in <i>N</i> s”", "Only in RAM mode. When the second line appears "
                                                                         "the copy is done."],
        ["start of Android", "The system takes over: the screen changes to the Android logo and then to the lock screen."],
    ], "«TAB» — The lines of the start-up stage") + \
    p("The kernel's own messages are kept out of the screen (only errors are shown), and a full log of everything is "
      "written to the kernel's log, in memory.") + \
    warn("if something goes wrong, a line starting <b>aosp-live: ERRORE:</b> tells what, the start-up stage waits "
         "<b>60 seconds</b> and the computer <b>restarts by itself</b>. The two errors you may meet: <i>stick not found "
         "within 60 s</i> (the stick was not recognised in time, or it was removed: check it is plugged in and try another "
         "port) and <i>RAM mode impossible</i> (forced RAM mode with too little memory: restart and let the "
         "automatic choice decide).", "Errors.") + \
    p("If the screen stays black with no line at all, the problem is earlier (the firmware or the boot menu) or later "
      "(graphics): see " + rif("When something does not work") + ".")

S_FIRST = p("The first start of AOSP Live behaves like switching on any Android tablet that is already set up: there is no "
            "welcome wizard, no account to create. You arrive at the lock screen and then at the home screen.",
            lead=True) + \
    ul([
        "<b>Lock screen.</b> It is shown as on any Android tablet, but <b>without a PIN</b>: swipe up to unlock.",
        "<b>Home screen.</b> It is <b>empty</b> on purpose: no icon is pinned. Open the list of all the apps (swipe up from "
        "the bottom of the home screen) to find them: Firefox, VLC, Files, Settings, <b>AOSP INSTALLER</b> and the others "
        "described in " + rif("Everyday use") + ".",
        "<b>Language.</b> The interface starts in <b>English (United States)</b>; Italian and the other languages that "
        "Android offers are in <i>Settings</i>, <i>System</i>, <i>Languages</i>.",
        "<b>Time zone and clock.</b> The time zone is preset to <b>Europe/Rome</b> (the project's home) and <b>does not follow "
        "your position</b>: outside that zone set it in <i>Settings</i>, <i>System</i>, <i>Date &amp; time</i>. The clock "
        "corrects itself over the network; until you are connected it may be wrong.",
        "<b>Wi-Fi.</b> Connect in <i>Settings</i>, <i>Network &amp; internet</i>, as on any tablet. Without it there is "
        "no network at all: the clock is not corrected and the browser has nothing to show.",
        "<b>Keyboard.</b> The on-screen keyboard appears when you touch a text field, even with a physical keyboard "
        "connected. The physical keyboard layout can be changed in the same <i>Languages</i> settings.",
        "<b>No accounts.</b> There is no Google account, no Play Store and no sign-in to create. What the system is and "
        "is not is in " + rif("What AOSP Live is") + ".",
    ]) + \
    warn("in live mode every choice you make at the first start (language, time zone, Wi-Fi network and password, "
         "keyboard layout, apps you install) is <b>forgotten at the next power-off</b>: you do it again at every start. "
         "Installing on a disk makes the choices permanent (see " + rif("Installing on a disk") + ").",
         "Every start is a first start.") + \
    note("the project has a small <i>First boot setup</i> app that asks for the language, the physical keyboard layout "
         "and the time zone (with a " + ui("Skip") + " button), but it is <b>switched off</b> in the 1.0 image "
         "(build option " + c("CHUWI_PRIMO_AVVIO") + ", default off): in live mode it would come back at every "
         "start, so it was kept out. You will not see it.", "The setup wizard is not in 1.0.")

S_KEPT = p("In live mode, <b>everything you create lives in memory</b> and is gone when the computer is switched off or restarted. "
           "The stick and the computer's disk are not changed.", lead=True) + \
    table(["What", "In live mode"], [
        "Lost at power-off or restart",
        ["Apps installed from an APK", "Gone."],
        ["Files you create or download (the Download folder, the documents, the pictures)", "Gone."],
        ["Settings: language, time zone, Wi-Fi networks and passwords, wallpaper, sounds", "Gone: the system starts again with its defaults."],
        ["Browser data (Firefox bookmarks, history, logins)", "Gone. The browser does not synchronise with an account."],
        "Never changed",
        ["The USB stick", "It keeps the system as you wrote it; nothing of yours is saved on it."],
        ["The computer's internal disk", "<b>Never mounted and never written</b>: this is the promise of the live system, checked in the "
                                         "project's tests with a virtual disk whose contents were identical before and after."],
    ], "«TAB» — What is kept and what is lost in live mode") + \
    p("<b>Keeping a file.</b> Before switching off, copy what you want to keep to a USB drive with the <b>Files</b> app (it is the "
      "only app that sees USB drives, as on a phone with an OTG cable; in other apps the drive does not appear). "
      "Use a drive formatted <b>FAT32</b>: drives formatted NTFS, ext4 or F2FS are offered only for formatting. "
      "The tablet's microSD slot is not covered either (see " + rif("Everyday use") + ").") + \
    p("<b>Room for data.</b> The user's area is compressed memory capped at about half of the RAM; when it is full, saving a "
      "file or installing an app fails with a “storage full” message. On a computer with little memory, avoid "
      "large downloads.") + \
    p("<b>The permanent alternative.</b> If you want apps, files and settings to survive, install AOSP Live on a disk "
      "(see " + rif("Installing on a disk") + "). The installed system keeps its data, and it is <b>not encrypted</b>.")

S_OFF = p("Switch off AOSP Live from the system, not by pulling the plug: <b>press and hold the power button</b> until the power "
          "menu appears, then choose the option to <b>power off</b> or to <b>restart</b>.", lead=True) + \
    ul([
        "<b>Power off.</b> The screen goes dark and the computer switches off. In RAM mode you may then remove the "
        "stick; in stick mode remove it only after the screen is off.",
        "<b>Restart.</b> The computer restarts and shows the AOSP Live boot menu again, with a new five-second countdown "
        "(" + rif("The AOSP Live boot menu") + "). Everything in memory is lost, as for a power-off. The stick has to be plugged "
        "in for the restart, even if you removed it after a start in RAM mode.",
        "<b>The computer is frozen.</b> Hold the power button for about <b>10 seconds</b> until it switches off, then start "
        "again from the firmware's boot menu. Nothing you did is kept anyway, so the only loss is the work you had not "
        "copied out.",
    ]) + \
    warn("never remove the stick while the system runs in <b>stick mode</b>: the system is read from it, and the "
         "computer will freeze or fail. If you are not sure which mode is running, look at the start-up lines "
         "(" + rif("Messages on the screen while it starts") + ") or leave the stick in.", "Stick mode.") + \
    p("To leave AOSP Live and return to the computer's own system, switch off, remove the stick and switch on: the "
      "computer starts from its disk as it did before.")

CHAPTER = ("Starting AOSP Live", [
    ("From power-on to the lock screen", S_PATH),
    ("Opening the firmware's boot menu", S_FIRMWARE),
    ("Switching Secure Boot off", S_SECURE),
    ("The AOSP Live boot menu", S_MENU),
    ("RAM or USB stick: how the choice is made", S_CHOICE),
    ("Messages on the screen while it starts", S_MESSAGES),
    ("The first start", S_FIRST),
    ("What stays and what is lost in live mode", S_KEPT),
    ("Switching off and restarting", S_OFF),
])
