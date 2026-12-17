"""User Manual, chapter 6 — when something does not work.
Sources: PROBLEMI.md (state of every problem: only what an ordinary user can notice is repeated here, with its code),
FATTIBILITA.md ("Limiti noti" and the choices already made), PIANO.md (state of the 1.0 delivery, what was tried on
the tablets), live/stadio-zero/chuwi-live-init.c (messages and the 60-second pause of the first stage),
avvio/menu/voci.conf (the two start-up choices), live/istruzioni-utente.md and avvio/menu/istruzioni-utente.md (modes,
parameters), grafica/LEGGIMI.md and grafica/scelta/gpu_scelta.c (software graphics as a safety exit), hal/wifi/,
hal/bluetooth/, hal/audio/, hal/fotocamera/, hal/sospensione/, hal/alimentazione/, hal/usb/, device/pacchetti/ELENCO.md."""
from build import arrow, box, c, diamond, fig, note, p, pill, rif, steps, table, term, tip, ui, ul, warn
from build import code, text


def fig_start():
    y = 70
    body = (
        box(20, y - 28, 130, 56, "Switch on", "pick the USB stick", "dark")
        + arrow(152, y, 173, y)
        + diamond(250, y, 150, 76, "Stick listed?")
        + arrow(326, y, 353, y, label="yes", ly=y - 8)
        + diamond(430, y, 150, 76, "Boot list shown?")
        + arrow(506, y, 533, y, label="yes", ly=y - 8)
        + diamond(610, y, 150, 76, "Home screen?")
        + arrow(686, y, 713, y, label="yes", ly=y - 8)
        + box(715, y - 28, 165, 56, "All good", "swipe up to unlock", "green")
        + arrow(250, y + 38, 250, 160, "#d97706", False, "no", 262, 140)
        + arrow(430, y + 38, 430, 160, "#d97706", False, "no", 442, 140)
        + arrow(610, y + 38, 610, 160, "#d97706", False, "no", 622, 140)
        + box(170, 162, 160, 56, "Not listed", "port, Secure Boot, UEFI", "amber", 13)
        + box(350, 162, 160, 56, "No boot list", "rewrite the stick", "amber", 13)
        + box(530, 162, 160, 56, "Stuck or black", "wait, then see below", "amber", 13)
    )
    return fig(body, 900, 232, "«FIG» — Where a start-up stops, and which part of this chapter to read")


_STATUS = {
    "open": pill("Open", "snooze"),
    "limit": pill("Known limit", "off"),
    "around": pill("Worked around", "wait"),
}

S_KNOWN_SYS = p("Version 1.0 is finished and published, but it is not free of rough edges. The catalogue of problems of the "
                "project lists 56 as still open at the time of writing; most of them concern development tools and tests. "
                "These are the ones <b>you could notice</b>, in plain words, with the code to quote if you write to "
                "us (see " + rif("Asking for help") + ").", lead=True) + \
    table(["What you may notice", "In plain words", "What to do", "Status"], [
        "Starting",
        ["The start-up choice does not answer to touch (AVV-05)",
         "The boot list is driven by the keyboard only.",
         "Plug in a keyboard, or do nothing: the first entry starts by itself after 5 seconds.", _STATUS["limit"]],
        ["The computer does not offer the stick, or starts something else (AVV-06)",
         "The image is not signed for Secure Boot and needs UEFI.",
         "Switch Secure Boot off in the firmware; see " + rif("Starting AOSP Live") + ".", _STATUS["limit"]],
        ["The system is slow to start (LIV-06)",
         "With about 5 GB of memory or more and a fast stick, the system is first copied into memory; otherwise it is read "
         "from the stick as it runs.",
         "Wait. If the system started from the stick, never pull it out.", _STATUS["limit"]],
        ["The stick written from Windows or macOS (LIV-07)",
         "Only Linux was tried for writing.", "See " + rif("Writing the USB stick") + "; check the checksum.", _STATUS["limit"]],
        ["Everything you did is gone after a restart (LIV-05)",
         "The live system keeps your data in memory only.",
         "Copy what you need to a USB stick; or install to a disk (see " + rif("Installing on a disk") + ").", _STATUS["limit"]],
        "Network and Bluetooth",
        ["Wi-Fi drops now and then, or a long test is not finished (WIF-01)",
         "A known stock Android problem with some routers was fixed and the system is much steadier, but a formal "
         "long test of stability is not complete.",
         "Reconnect; tell us your router if it keeps happening.", _STATUS["open"]],
        ["Wi-Fi takes a few seconds to return after sleep",
         "Normal: the radio is shut down while asleep (wake-on-wireless is off on purpose, WIF-14, SOS-08).",
         "Wait a few seconds.", _STATUS["around"]],
        ["No hotspot, no Wi-Fi Direct (WIF-02, WIF-03)", "Not provided.", "Use a router.", _STATUS["limit"]],
        ["The microphone of Bluetooth headphones does not work (BLU-01, BLU-03, BLU-04)",
         "Listening works; the voice channel of Bluetooth headsets is not enabled.",
         "Use the tablet's microphone, or a wired or USB headset.", _STATUS["open"]],
        "Sound, camera and screen",
        ["No sound on a recent laptop (AUD-03)",
         "Some laptops route sound through a DSP chip that the system does not know how to configure.",
         "Try a USB or Bluetooth headset; tell us the laptop model.", _STATUS["limit"]],
        ["The camera picture is dark or noisy, or no autofocus (FOT-09, FOT-30)",
         "The picture is processed by the processor, with a basic pipeline.", "Use more light.", _STATUS["limit"]],
        ["The picture of the back camera is upside down (FOT-01)",
         "Reported once and never settled.", "Tell us which edge of the tablet is up.", _STATUS["open"]],
        ["On the Hi10 Max, the front and back cameras are mixed up (FOT-40, FOT-43)",
         "Its cameras are USB devices and the firmware hints may be missing.", "Tell us.", _STATUS["open"]],
        ["USB webcam not found (FOT-11)", "Only webcams that send MJPEG are used.", "Try another webcam.", _STATUS["limit"]],
        ["The touch screen of a Hi10 X1 stops working with a hub and an external monitor attached (TOC-02)",
         "The panel is seen to disconnect from the USB bus; it looks like a power problem.",
         "Unplug the hub and the monitor.", _STATUS["open"]],
        ["The three buttons sit off-centre and, at full screen, slightly raised (TOC-03)",
         "This is how AOSP lays them out on a 1280×800 panel; kept on purpose.", "Nothing to do.", _STATUS["limit"]],
        ["Sluggish graphics on an old or Nvidia card (GRA-01, GRA-17)",
         "Old cards fall back to a slow software drawing; Nvidia cards are supported only through a free driver that was never tested.",
         "Nothing to do; tell us the card model.", _STATUS["open"]],
        "Power, sleep and storage",
        ["The tablet does not wake from sleep, or not as expected (SOS-01, SOS-02)",
         "Waking by touch or mouse, and closing a lid, were never tested on the tablet.",
         "Press the power button. If nothing happens, hold it until the tablet switches off, then start again "
         "(the live system loses its data).", _STATUS["open"]],
        ["The charging bolt is missing, or the power button seems to act twice (BAT-02, BAT-04)",
         "The charger is looked for once at start; the double press is only suspected.", "Unplug and plug the charger; tell us.", _STATUS["open"]],
        ["The battery level or the charger were never measured formally (BAT-03)", "Only used in everyday tests.", "Tell us what you see.", _STATUS["open"]],
        ["A USB stick cannot be opened, or an app cannot see it (LIV-08, LIV-10, ALT-02)",
         "Only FAT32 and exFAT are mounted and only Files sees them; a data stick was not tried on the tablet.",
         "Use a FAT32 or exFAT stick and open it from Files.", _STATUS["open"]],
        "Other",
        ["Some machines show surprises (COM-01, COM-02)",
         "One image has to recognise the hardware of every PC. Only the Chuwi Hi10 X1 is guaranteed, the Hi10 Max "
         "was also tried.", "Tell us the model.", _STATUS["open"]],
        ["The system is signed with the test keys of AOSP (SIC-01)",
         "Fine for personal use; do not use it as a locked-down public system.", "Nothing to do.", _STATUS["open"]],
    ], "«TAB» — Things you may notice in version 1.0: system and hardware")

S_KNOWN_APPS = p("The same, for the apps and the web.", lead=True) + \
    table(["What you may notice", "In plain words", "What to do", "Status"], [
        ["Some entries of Settings open nothing (APP-15)",
         "They belong to features that do not exist here; most of them were hidden, a few remain.", "Leave them.", _STATUS["limit"]],
        ["Netflix and similar services do not play (APP-07)", "There is no copy-protection component (Widevine).", "Use another source.", _STATUS["limit"]],
        ["Sites do not notify you when closed; installed web apps are only shortcuts (APP-05, APP-06)",
         "Both depend on Google services.", "Keep the site open, or use an app.", _STATUS["limit"]],
        ["Video stutters at very high resolution (APP-10)", "Video is decoded by the processor.", "Pick a lower resolution.", _STATUS["limit"]],
        ["An APK does not install or does not start (APP-08)", "It is built only for ARM processors.", "Get its x86_64 or universal build.", _STATUS["limit"]],
        ["An app complains about Google services",
         "There are none in this system.", "Use the web version of the service.", _STATUS["limit"]],
        ["Firefox, VLC and the apps stay at the version you got (APP-04)",
         "There is no store and no automatic update.", "Install a newer APK by hand; Firefox changes only with a new image.", _STATUS["limit"]],
    ], "«TAB» — Things you may notice in version 1.0: apps and web")

S_START = p("If the computer does not reach the home screen, find the step where it stops.", lead=True) + \
    fig_start() + \
    ul([
        "<b>The stick is not listed in the firmware's boot choices.</b> Use another USB port, preferably one directly on the "
        "computer and not on a hub (one USB 3 port was once seen to drop a stick during a write). Make sure the firmware is "
        "UEFI and <b>Secure Boot is off</b>. On a Chuwi tablet the key for the firmware's boot choices is " + ui("F7") +
        " (on other computers it depends on the maker; see " + rif("Starting AOSP Live") + ").",
        "<b>The stick is listed but the AOSP Live boot list never shows</b>, or the computer restarts again and again. "
        "The writing of the stick was probably interrupted or the stick or its port is faulty (this happened once with a USB 3 "
        "port on the build machine). Write it again, check that the script ends with its success line and that the "
        "checksums agree (see " + rif("Writing the USB stick") + "), and try a different port or a different stick.",
        "<b>A message beginning with " + c("aosp-live: ERRORE") + "</b> appears. The first stage stops, lets you read it, "
        "and restarts after <b>60 seconds</b>. Two causes are known: the stick did not appear within the waiting time "
        "(loose connector, slow or faulty stick or port, or the stick was pulled out), or the computer has too little memory for the "
        "start-up mode that was forced (see below).",
        "<b>The boot list shows but the keyboard does nothing</b>: try a USB keyboard on a port of the computer itself. "
        "Without a keyboard the first entry starts by itself after 5 seconds.",
    ]) + \
    note("the stick is only read: the internal disk of the computer is never mounted nor written to, so none of these "
         "problems can damage what is on it (the installer is the one exception, and it asks for a long confirmation).",
         "Your disk is safe.")

S_BLACK = p("Most apparent hangs are just a slow start. Give it time before you decide the system is stuck.", lead=True) + \
    ul([
        "<b>A normal start takes from about twenty seconds up to a couple of minutes</b>, depending on the stick, the port and "
        "the memory. A few lines of progress are shown on the screen. A slow stick on a slow port can add a minute or more "
        "when the system is copied into memory (about 3 GB). Wait at least two minutes.",
        "<b>You pulled the stick out too early.</b> Only when the screen says that the system was loaded into memory, and "
        "only once the home screen is up, may you take the stick out. Otherwise the system stops (it reads from the stick as "
        "it runs). Restart with the stick in place.",
        "<b>The screen stays black, or the picture is broken, after the logo.</b> Some graphics cards cannot be driven yet. "
        "At the boot list press " + ui("e") + " on the first entry, go to the end of the line, add "
        + c("androidboot.hardware.vulkan=pastel") + " (a space before it), and press " + ui("Enter") + ": the system then "
        "draws on the processor, which is slow but works on almost any card. You can also try " + c("chuwi.live=chiavetta") +
        " to run from the stick without the copy into memory.",
        "<b>Only 4 GB of memory.</b> The system then stays on the stick and is slower; this is normal.",
        "<b>It is slow once running.</b> A card without Vulkan support falls back to software graphics (see the table above).",
        "<b>The tablet freezes completely.</b> Hold the power button until it goes off (this loses the live data) and start "
        "again.",
    ]) + \
    tip("the parameters are written after the line already there, and the one at the end wins over the earlier ones. "
        "The change lasts for that start only, which is what you want while testing.", "About editing the line.")

S_TOUCHMENU = p("The boot list <b>does not answer to touch</b> (AVV-05). It is the firmware's own list: a keyboard is needed "
                "to choose, and nothing you do on the screen will change it.", lead=True) + \
    ul([
        "Without any keyboard, leave it alone: <b>AOSP Live</b> is the first entry and starts after 5 seconds. "
        "That is enough for ordinary use.",
        "To choose <b>Install AOSP Live</b>, you need a keyboard: use the arrow keys and " + ui("Enter") + " (any key first stops the countdown). "
        "The graphical AOSP INSTALLER is an alternative without a keyboard: start the live system and open it (see "
        + rif("Installing on a disk") + ").",
        "A keyboard connected by Bluetooth normally does not work here, because the firmware does not know it: use a wired one or one with a USB dongle.",
        "Under the two entries there may be " + ui("Reboot Into Firmware Interface") + ": it restarts into the firmware's "
        "settings, to change the boot order or Secure Boot.",
    ])

S_RADIO = p("<b>Wi-Fi</b> is turned on from the quick settings or from Settings, and a Bluetooth adapter is used as soon as the "
            "system sees it, even if it is plugged in afterwards.", lead=True) + \
    steps([
        "Check the basics: the Wi-Fi tile on, the airplane mode off, the right network, the right password.",
        "<b>No Wi-Fi tile, or it will not turn on.</b> The machine's chip needs a driver that the system does not have, or "
        "firmware that is missing. All the firmware of Linux is on the stick, but a very new chip may still not be known. "
        "Restart once; if it does not return, write to us with the make and model of the computer and the chip of its "
        "Wi-Fi (WIF-04).",
        "<b>Wi-Fi is connected but there is no internet.</b> Check from another device that the network itself works. "
        "Some networks ask you to sign in on a page: Android shows a notification for it.",
        "<b>Wi-Fi drops often.</b> Note the router make and the distance, and tell us (WIF-01). A short pause after "
        "sleep is normal.",
        "<b>Bluetooth does not turn on, or finds nothing.</b> The adapter may need firmware that is missing (BLU-06). "
        "Switch Bluetooth off and on once, and restart. Several adapters at once, or hot unplugging, were not tried (BLU-07).",
        "<b>A Bluetooth device pairs but does nothing.</b> Remove it and pair it again. For headphones only listening is "
        "supported, not their microphone.",
    ]) + \
    note("the pairings and the Wi-Fi passwords are lost at every start of the live system, so after a restart "
         "everything has to be set up again.", "Live system.")

S_SOUND = p("When there is no sound, the usual cause is where the sound goes, not the speakers.", lead=True) + \
    steps([
        "Raise the media volume, not only the ringer. Use the slider that appears when you press a volume key.",
        "Look at what is plugged in: a headset in the jack, a USB headset or a Bluetooth pair still connected takes "
        "over from the speakers. Unplug it or disconnect it.",
        "Plug the headset out and in again: the system re-chooses the output when something appears or disappears.",
        "In the browser, check that the tab is not muted and that the site has permission to use the microphone.",
        "<b>Microphone.</b> The built-in one works in Firefox once you allow it for the site. A Bluetooth headset's microphone "
        "is not used; use the built-in, wired or USB one.",
        "<b>No sound at all on a laptop.</b> Recent laptops with a DSP audio chip are the weakest point (AUD-03). There is "
        "no setting that fixes it; a USB or Bluetooth headset is the way round it, and the laptop model is useful to us.",
        "<b>Sound over HDMI or DisplayPort</b> is not offered (AUD-02).",
    ])

S_OTHER = p("A few more symptoms, with the first thing to try.", lead=True) + \
    table(["Symptom", "Try this"], [
        ["An app does not install: " + ui("App not installed") + " or similar",
         "It is built for ARM only, or it needs Google services. Get the x86_64 or universal APK. If Android refuses the first time, "
         "allow the app you are installing from (see " + rif("Installing apps from APK files") + ")."],
        ["A page loads but the camera or microphone do not start", "Allow the site in Firefox, and, if Android asks, allow Firefox. See " + rif("Cameras") + "."],
        ["The picture is turned the wrong way when you rotate", "Use the rotation lock button in the quick settings. Rotation starts on only on machines whose sensor is known."],
        ["Touch is offset or dead", "On the Hi10 X1 unplug a hub and a second monitor. Touch is made to follow the picture; tell us if it is offset (TOC-02)."],
        ["The on-screen keyboard does not appear", "Touch a text field; if a physical keyboard is connected, Android hides the on-screen one. Switch the physical keyboard off or unplug it."],
        ["Windows appear, or do not appear, by themselves",
         "Windows come with a full keyboard <i>and</i> a mouse or an external monitor. See " + rif("Keyboards and windows") + "."],
        ["Something I saved is gone", "The live system does not keep data after power off. See " + rif("What survives a restart") + "."],
        ["The AOSP INSTALLER app is missing", "It exists only in the live system, not in an installed one (see " + rif("Installing on a disk") + ")."],
        ["I need a log or a terminal", "Not in this release: adb is closed, there is no terminal and nothing records logs. See " + rif("Asking for help") + "."],
    ], "«TAB» — Quick fixes for other symptoms")

S_HELP = p("If you cannot solve the problem, ask on GitHub. The project is public:", lead=True) + \
    p("<b><code class=\"sys\">https://github.com/nic-fio/ANDROID-x86</code></b> — open an <i>issue</i> there. You need a GitHub account; "
      "write in English or in Italian.") + \
    p("The 1.0 image has <b>no diagnostic app, no black-box recorder and no adb</b>: it records nothing, so what you can tell us "
      "is the main help. Please give:") + \
    ul([
        "<b>The image</b>: " + c("AOSP-17-V1.0.img") + " and whether you checked its checksum (sha256). In Settings, About, the "
        "model shows " + ui("AOSP Live") + " and the Android version 17.",
        "<b>The computer</b>: make and model, the processor, the memory size, the graphics (for example Intel UHD, AMD, Nvidia), "
        "and the firmware version if you know it. For Wi-Fi or Bluetooth also the chip, which you can read on that same computer "
        "under Windows (Device Manager, hardware IDs) or under Linux (" + c("lspci -nn") + " and " + c("lsusb") + ").",
        "<b>How you started it</b>: which stick and which port, whether you chose the first entry or edited the line "
        "(and what you added), and how long you waited.",
        "<b>What happened and what you expected</b>, step by step, and whether it repeats every time.",
        "<b>A photo or a screenshot</b> of the screen, especially of lines starting with " + c("aosp-live:") +
        ". A screenshot is lost when the live system is switched off, so copy it to a USB stick or take a photo.",
        "<b>The code of the problem</b> if you found it in " + rif("Known problems of version 1.0: system and hardware") + ".",
    ]) + \
    code("Image: AOSP-17-V1.0.img (checksum checked: yes/no)\n"
         "Computer: make, model, CPU, RAM, graphics, firmware version\n"
         "Started: stick and port, start-up entry, anything added to the line\n"
         "What I did:\n"
         "What happened:\n"
         "What I expected:\n"
         "Does it repeat? (always / sometimes / once)", lang="text", title="A short form for an issue") + \
    warn("do not publish serial numbers, your Wi-Fi network names or the hardware addresses (MAC) of your devices: "
         "they are not needed and a photo of the screen may show them.", "Privacy.") + \
    p("If the problem needs logs, the maintainer may ask you to try a separate development image that records them. The "
      "1.0 image does not.")

S_CHOICES = p("Some things are missing <b>by choice</b>. They are not defects, and no later bug fix will change them.",
              lead=True) + \
    table(["What", "The choice and the reason"], [
        ["No Google services, no Play Store, no Google account", "AOSP is built as it is, with nothing of Google. Apps that need those services do not work, and nothing updates itself."],
        ["No updates of the system", "A new version is a new image. Updating an installed system means installing again, which erases the disk."],
        ["The live system keeps nothing", "The stick is never written to, which keeps it simple. Install to a disk to keep data (not encrypted for now)."],
        ["No app for ARM processors", "There is no translator. Only x86_64 or universal APKs."],
        ["No telephone, no SMS, no mobile data", "No modem support. Android here is a tablet and desktop system."],
        ["Secure Boot off", "The image is not signed for it; UEFI is required."],
        ["No adb, no terminal, no logs in the 1.0 image", "The delivered image closes every development door. Logging tools exist only in separate development images."],
        ["One image for every computer", "The hardware is detected at start; nothing is tailored to a model, so a model that is not tried may behave in unexpected ways."],
        ["Only the Chuwi Hi10 X1 is guaranteed", "The Hi10 Max was tested as well. Sleep, sensors, built-in cameras and audio with a DSP can differ on other machines."],
        ["The lock screen has no PIN", "It unlocks with a swipe, as on a tablet with no lock method, in line with how the live system works."],
        ["The firmware of Linux is all included", "For the widest hardware recognition, even though the image is large."],
        ["A plain look", "Android's own launcher, icons and sounds; one design per wallpaper and no animated ones."],
    ], "«TAB» — What AOSP Live does not do, by choice")

CHAPTER = ("When something does not work", [
    ("Known problems of version 1.0: system and hardware", S_KNOWN_SYS),
    ("Known problems of version 1.0: apps and the web", S_KNOWN_APPS),
    ("The computer does not start from the stick", S_START),
    ("A black screen, or a very long wait", S_BLACK),
    ("The boot list ignores touch", S_TOUCHMENU),
    ("Wi-Fi or Bluetooth is missing", S_RADIO),
    ("No sound, or sound in the wrong place", S_SOUND),
    ("Other symptoms and quick fixes", S_OTHER),
    ("Asking for help", S_HELP),
    ("What AOSP Live does not do, by choice", S_CHOICES),
])
