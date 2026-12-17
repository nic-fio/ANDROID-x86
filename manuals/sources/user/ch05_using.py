"""User Manual, chapter 5 — everyday use.
Sources: USO.md (sections 1 and 5-7, partly out of date: checked against the code and PROBLEMI.md), PROBLEMI.md (status of each
function: AUD, BLU, WIF, SOS, BAT, TOC, SEN, FOT, APP, LIV, ALT), device/overlay-launcher/ (empty home screen),
device/overlay-sistema/ (default browser, power button), device/overlay-impostazioni/ (automatic rotation),
device/pacchetti/elenco-approvato.txt (what is installed), device/sfondo-stile/ (Wallpaper & style),
device/desktop/ and device/tastiera/ (automatic windows, on-screen keyboard), app/browser/ (Firefox, system WebView),
app/vlc/, hal/wifi/, hal/bluetooth/, hal/audio/, hal/fotocamera/, hal/webcam/, hal/sensori/, hal/schermo/,
hal/alimentazione/, hal/sospensione/, hal/usb/, hal/riconoscimento/, PIANO.md (state of the 1.0 delivery)."""
from build import arrow, box, fig, key, note, p, pill, rif, steps, table, tip, ui, ul
from build import path as route

# ── Figures ──────────────────────────────────────────────────────────────

def fig_windows():
    body = (
        box(20, 50, 270, 50, "Touch screen only", "like any tablet", "dark")
        + box(20, 125, 270, 50, "Full keyboard + mouse or touchpad", "USB or Bluetooth", "dark")
        + box(20, 200, 270, 50, "External display connected", "cable or adapter", "dark")
        + box(610, 50, 270, 62, "Full screen", "one app at a time", "blue")
        + box(610, 160, 270, 90, "Windows", "several apps, like a desktop", "navy")
        + arrow(292, 75, 608, 80)
        + arrow(292, 150, 608, 200)
        + arrow(292, 225, 608, 225)
        + route([(745, 160), (745, 114)], "#475569", True, "back after about 1.5 s", 745, 142)
    )
    return fig(body, 900, 270, "«FIG» — When the system switches between full screen and windows (by itself, with nothing to set)")


def fig_audio():
    body = (
        box(20, 90, 180, 70, "App sound", "browser, VLC, ...", "dark")
        + box(280, 90, 200, 70, "Android audio", "chooses the output", "blue")
        + box(600, 30, 280, 46, "Speakers", "built in, the default", "soft")
        + box(600, 96, 280, 46, "Wired headset (3.5 mm)", "output and microphone", "navy")
        + box(600, 162, 280, 46, "USB headset or sound card", "output and microphone", "navy")
        + box(600, 228, 280, 46, "Bluetooth headphones", "listening only", "navy")
        + arrow(202, 125, 278, 125)
        + arrow(482, 110, 598, 55)
        + arrow(482, 120, 598, 119)
        + arrow(482, 130, 598, 185)
        + arrow(482, 140, 598, 251)
    )
    return fig(body, 900, 290, "«FIG» — Sound follows whatever you plug in, and returns to the speakers when you unplug it")


# ── Sections ─────────────────────────────────────────────────────────────

S_HOME = p("AOSP Live starts at a <b>lock screen</b> and then shows a <b>home screen that is empty on purpose</b>: no icon "
           "is pinned, neither in the bottom row nor on the page. Everything is reached from the list of apps.",
           lead=True) + \
    ul([
        "<b>Unlocking.</b> Swipe up on the lock screen. No PIN is set, in line with a normal Android tablet that has "
        "no lock method. You can set one in Settings, but see " + rif("What survives a restart") + ": in the live system "
        "it would be forgotten at the next start.",
        "<b>The list of apps.</b> Swipe up from the bottom of the home screen. Firefox, VLC, Files, Settings, "
        "Wallpaper &amp; style and AOSP INSTALLER are there (see " + rif("What is installed, and what is not") + "). "
        "Touch and hold an icon to drag it to the home screen if you want it there.",
        "<b>The three buttons.</b> Back, Home and Recents are where Android puts them. On the 1280×800 screen of "
        "the Chuwi tablets they appear a little to the right of the centre and, with an app in full screen, slightly "
        "raised. This is how AOSP draws them and it was left as it is on purpose (TOC-03).",
        "<b>Wallpaper.</b> Touch and hold an empty part of the home screen, or see " + rif("Wallpaper, style and language") + ".",
        "<b>The notification shade and quick settings.</b> Swipe down from the top edge, as on any Android: Wi-Fi, "
        "Bluetooth, rotation lock, brightness and the screen-recording tile are there.",
        "<b>Switching off and restarting.</b> Touch and hold the power button for the power menu (Power off, "
        "Restart, Screenshot). A short press only turns the screen on or off. Switching the screen off lets the "
        "system go to sleep by itself after a short while (see " + rif("Battery, sleep and brightness") + ").",
    ]) + \
    tip("with a physical keyboard, " + key("Esc") + " works as Back, " + key("Alt", "Esc") +
        " goes Home, and " + key("Alt", "Tab") + " switches between apps.",
        "Keyboard shortcuts.")

S_APPS = p("AOSP Live is deliberately small. It contains the components that Android itself needs and a handful of apps. "
           "There is nothing from Google: no Play Store, no Google account, no Google app.", lead=True) + \
    table(["App", "What it is for", "Notes"], [
        ["<b>Firefox</b>", "The web browser, and the default one.",
         "Mozilla's official build for Android (version 162.0 in this release), not modified. See " + rif("The web with Firefox") + "."],
        ["<b>VLC</b>", "Video and music player.", "VLC for Android 3.7.1, official build. See " + rif("Video and music with VLC") + "."],
        ["<b>Files</b>", "File manager: Downloads, internal storage and USB sticks.",
         "AOSP's own file manager. Also shows what you downloaded. See " + rif("Files, downloads and USB sticks") + "."],
        ["<b>Settings</b>", "Everything about the system.",
         "Android's own. A few entries of features this system does not have were hidden; a few remaining ones may "
         "open nothing, for example the choice of a password manager (APP-15)."],
        ["<b>Wallpaper &amp; style</b>", "Wallpaper, system colours, dark mode, icon grid.", "AOSP's own picker. See "
         + rif("Wallpaper, style and language") + "."],
        ["<b>AOSP INSTALLER</b>", "Writes AOSP Live to a disk of the computer.",
         "Present only in the live system, never in an installed one. Same name in every language. See "
         + rif("Installing on a disk") + "."],
        ["Keyboard", "The on-screen keyboard (AOSP's), with the usual languages.", "Appears by itself when you touch a text field; see "
         + rif("Keyboards and windows") + "."],
    ], "«TAB» — The apps you will see") + \
    p("<b>What is not there:</b> telephone, contacts, messages, calendar, clock and alarm, email, camera, gallery, music "
      "player, calculator and a terminal. The web has a counterpart for almost all of them; for the others, install an "
      "app yourself (see " + rif("Installing apps from APK files") + "). The cameras work, but you reach them from a "
      "web page or from an app you install (see " + rif("Cameras") + ").")

S_WEB = p("<b>Firefox</b> is the browser of the system and the one that opens any link. Nothing in it depends on Google.",
          lead=True) + \
    ul([
        "<b>It is the real Firefox.</b> Mozilla's own Android package for x86_64, with Mozilla's signature, unchanged. "
        "Whether Mozilla's own account and sync work from this "
        "system was <b>not verified</b>.",
        "<b>The local network is allowed.</b> Android 17 asks apps for permission to reach devices on the local "
        "network (your router's page, a printer, a NAS). Firefox has it already: you can withdraw it in Settings, under "
        "Apps, Firefox, Permissions.",
        "<b>Camera and microphone</b> work from web pages. Firefox asks, for each site, whether to allow them, and "
        "Android may ask once more. For what to expect from the cameras and the sound, see " + rif("Cameras") + " and "
        + rif("Sound: speakers, headphones and microphone") + ".",
        "<b>System WebView.</b> Apps that show web content inside themselves use a second component, the system "
        "WebView, built from the Chromium sources (version 159) with the H.264 and AAC formats enabled. You never open it directly.",
        "<b>What does not work.</b> Videos with copy protection (Netflix and the like) do not play: there is no Widevine "
        "(APP-07). Without Google services, a site's \"installed\" web app is just a full-screen shortcut (APP-06). "
        "Notifications that arrive when the site is not open were <b>not verified</b>.",
        "<b>Video playback is done in software.</b> Very high resolutions on a slow processor may stutter; this was "
        "not measured on every model (APP-10).",
        "<b>Updates.</b> Firefox does not update itself, because there is no store. A newer version arrives only with a "
        "new image of AOSP Live.",
    ])

S_VLC = p("<b>VLC</b> plays video and music from the tablet, from a USB stick opened in Files, and from the network.",
          lead=True) + \
    ul([
        "The first time it asks for permission to read your media. Allow it, or it will show an empty library.",
        "There is <b>no sample clip</b> in this release: bring your own files (copy them into the Download folder or "
        "open them from a USB stick).",
        "It is the official VideoLAN build for Android, x86_64, without changes except Android's re-signing. It uses "
        "no Google service. Like Firefox, it does not update itself.",
        "Decoding is done by the processor, as for the browser. Common formats play; very large 4K files on weak "
        "hardware may not, and this was not measured for every model.",
        "Music works the same: VLC is also the only audio player. For where the sound goes, see "
        + rif("Sound: speakers, headphones and microphone") + ".",
    ])

S_APK = p("Other apps come from <b>APK files</b>, installed by hand. There is no store, and nothing updates itself.",
          lead=True) + \
    steps([
        "Get the APK. Download it with Firefox (it lands in the Download folder) or copy it from a USB stick.",
        "Open it: touch the file in <b>Files</b>, or touch the notification when Firefox finishes the download.",
        "The first time, Android says that the app you are using (Files or Firefox) is not allowed to install apps. "
        "Touch " + ui("Settings") + " in the message and turn on " + ui("Allow from this source") + ", then go back. "
        "(The page is also under Settings, Apps, Special app access, " + ui("Install unknown apps") + ".)",
        "Confirm the installation. The app appears in the list of apps.",
    ]) + \
    table(["Rule", "Why"], [
        ["Only <b>x86_64</b> apps, or <b>universal</b> ones (which contain an x86_64 version).",
         "The computer's processor is x86_64. There is no translator for apps built only for ARM: they do not install or "
         "do not start (APP-08). On sites that offer APKs, look for \"x86_64\" or \"universal\"."],
        ["Apps that need <b>Google services</b> do not work properly or at all.",
         "There are no Google services or account in the system. Apps whose main job needs them (Google Maps, Gmail, "
         "many banking apps) will not run well; use their web site."],
        ["<b>To update</b> an app, install the newer APK over the old one.", "There is no store to do it for you."],
        ["In the live system, installed apps <b>disappear at power off</b>.",
         "The user data lives in memory (see " + rif("What survives a restart") + ")."],
    ], "«TAB» — Rules for installed apps") + \
    p("A store such as F-Droid is itself an APK and can be installed in the same way; none was tried for this release "
      "(<b>not verified</b>). A terminal is not installed; Termux, as an APK for x86_64, is an option, "
      "again not tried here.")

S_FILES = p("<b>Files</b> is the file manager. It shows the internal storage, the Download folder and any USB stick you plug in.",
            lead=True) + \
    ul([
        "<b>Where things land.</b> Downloads from Firefox go to the " + ui("Download") + " folder. In the live system this "
        "folder is in memory (see " + rif("What survives a restart") + ").",
        "<b>USB sticks and disks:</b> FAT, FAT32 and exFAT volumes are mounted and appear in Files. Disks formatted "
        "for Windows (NTFS) or Linux (ext4, F2FS) show up but cannot be opened (LIV-08). To remove one, use the eject "
        "entry in Files before unplugging.",
        "<b>Only Files sees them.</b> Other apps cannot read a USB stick directly (LIV-10); to use a file from it, "
        "open it with Files, or copy it into the Download folder first.",
        "<b>The stick you started from</b> is not offered as a volume.",
        "<b>The card reader inside the computer</b> (microSD) is not covered for this release, and a plain data USB "
        "stick was <b>not yet tried on the tablet</b> (ALT-02), only in a virtual machine.",
    ])

S_NET = p("<b>Wi-Fi</b> and <b>Bluetooth</b> are set up as on any Android: from the quick settings or from Settings, under "
          "Network &amp; internet and Connected devices.", lead=True) + \
    table(["", "What works", "What to know"], [
        ["Wi-Fi",
         "Scan, connect (WPA2 and WPA3, with or without a password), automatic reconnection, sites that ask you to sign "
         "in. Used on the Chuwi Hi10 X1 (Intel) and the Hi10 Max (Realtek).",
         "After a long sleep the connection may take a few seconds to come back by itself. The system was made much "
         "more stable than the stock one, but a long formal test is not finished (WIF-01). Not offered: sharing the "
         "connection as a hotspot, Wi-Fi Direct and Wi-Fi Aware (WIF-02, WIF-03). A very new Wi-Fi chip may lack "
         "its firmware; see " + rif("Wi-Fi or Bluetooth is missing") + "."],
        ["Bluetooth keyboards and mice",
         "Pair them from Connected devices, as usual. Tested on the Chuwi.",
         "A keyboard and a mouse together switch the system to windows (see " + rif("Keyboards and windows") + ")."],
        ["Bluetooth headphones",
         "Pair and listen. Tested on the tablets: music plays through them and the volume keys work.",
         "The <b>microphone of a Bluetooth headset is not used</b> (BLU-01, BLU-03); recordings and calls use the "
         "tablet's own microphone, or a wired or USB one. LE Audio is not possible with the Intel adapter of the Chuwi "
         "(BLU-05)."],
        ["Mobile data and SIM", "Not present.", "The system has no modem support: no telephone, no SMS."],
        ["Ethernet", "A USB or built-in network adapter appears as a wired network if Linux has a driver for it.",
         "Not tried on a tablet."],
    ], "«TAB» — Network and Bluetooth")

S_SOUND = p("The speakers work and so do the headphones, with a cable or over USB. Android picks the output by itself.",
            lead=True) + \
    fig_audio() + \
    ul([
        "<b>Speakers and volume.</b> The volume keys of the tablet and the volume slider work. The sound of video and "
        "music, in Firefox and VLC, comes out of the speakers.",
        "<b>Headphones with a cable (3.5 mm jack).</b> When you plug them in, the sound and the microphone of the headset "
        "replace the built-in ones; when you unplug them, the speakers return. Confirmed by the user on the Hi10 X1 "
        "(AUD-01).",
        "<b>USB headsets and sound cards</b> (for example USB-C earphones with a microphone). Plug in and they take "
        "over, including the microphone, and the play and volume buttons of the headset work as media keys. Confirmed on the tablets (AUD-22).",
        "<b>Bluetooth headphones</b> for listening only (see " + rif("Wi-Fi and Bluetooth") + ").",
        "<b>The built-in microphone</b> records, for example for a voice message or a call in the browser. Firefox "
        "asks permission for each site. Occasionally a very short \"tick\" may be heard with one particular online "
        "recorder; with other recorders recordings were clean.",
        "<b>Not supported:</b> sound over HDMI or DisplayPort is never selected, and computers with a \"DSP\" audio chip "
        "(many recent laptops, called SOF) may have no sound at all: this is the weakest point of the system (AUD-03).",
    ]) + \
    note("the sound system is chosen at start-up from what the machine has: the real sound card with analogue "
         "speakers comes first; the PC speaker, loopback cards and HDMI outputs are never chosen as speakers. A USB or "
         "wired headset does not need to be plugged in before the start.", "How the output is chosen.")

S_CAM = p("The built-in cameras of the Chuwi Hi10 X1 (front and back) work. They are used by web pages (photo, video, "
          "video calls) and by any app you install. The system has <b>no camera app</b> of its own.", lead=True) + \
    ul([
        "<b>From the browser.</b> Open a site that uses the camera. Firefox asks permission for that site; Android may "
        "ask once more. Preview, photos, recordings and video calls were tried on the tablet.",
        "<b>The picture is processed by the processor</b> (a \"software\" image pipeline), so it is noisier than on a "
        "phone, there is <b>no autofocus</b>, and colour is basic. It is good enough for video calls and the web; it is not "
        "meant for photographs of quality (FOT-09, FOT-30).",
        "<b>Back camera orientation.</b> The back camera of the Hi10 X1 was reported once as upside down; this was "
        "not confirmed and a correction is prepared but not switched on. If your picture is turned, tell us (FOT-01).",
        "<b>After sleep</b> the cameras keep working (they used to stay dead until the next start: fixed, FOT-28).",
        "<b>The Hi10 Max</b> has two USB cameras inside. The system treats them as external cameras and works out "
        "which is the front one from the firmware's hints; this was <b>not confirmed on the real tablet</b> (FOT-40, FOT-43).",
        "<b>USB webcams</b> work only if they send MJPEG video, which is what most of them do, and were tried only in a "
        "virtual machine (FOT-11, FOT-12). Other computers: integrated cameras work only if Linux and the camera "
        "library know the sensor.",
    ])

S_SCREEN = p("Brightness, automatic rotation, the screen-off timer and the lock screen all work. The screen picks its "
             "own size of text and icons from the panel's dimensions.", lead=True) + \
    ul([
        "<b>Brightness</b> is the usual slider in the quick settings or in Settings, Display. The system writes the value to the panel's backlight.",
        "<b>Automatic rotation</b> is on by default on the Chuwi tablets and follows the way you hold them, in all four "
        "positions (confirmed on the Hi10 X1 and the Hi10 Max). It is switched on at the start only when the system "
        "knows how the sensor is mounted in your machine; on any other computer it starts off, and Android shows the "
        "usual button to rotate by hand. Other sensors (gyroscope, ambient light) are used if the machine has them.",
        "<b>The touch screen</b> follows the picture. On the Hi10 X1, if you connect a hub together with an external monitor "
        "the touch screen may disappear from the USB bus until you disconnect them (TOC-02): try without the hub.",
        "<b>Screenshots</b>: touch and hold the power button and choose " + ui("Screenshot") + ", or open the quick settings, "
        "touch the screen-record tile and pick Screenshot or a part of the screen; from a keyboard press "
        + key("Meta", "Ctrl", "S") + ". This was checked in a virtual machine, not yet on a tablet.",
        "<b>Display size</b> and text size are in Settings, Display. On an external monitor the density is chosen from "
        "the monitor's real size.",
    ])

S_INPUT = p("A tablet with nothing attached uses the on-screen keyboard and full-screen apps. As soon as you attach a real "
            "keyboard and a mouse, the system turns into a desktop of windows. You set nothing.", lead=True) + \
    fig_windows() + \
    ul([
        "<b>On-screen keyboard.</b> It appears when you touch a text field. The built-in keyboard port of a tablet is "
        "ignored on purpose, so the on-screen keyboard is not hidden by a keyboard that is not really there. The "
        "volume keys of such tablets keep working. With a physical keyboard attached (USB or Bluetooth), Android "
        "normally hides the on-screen keyboard; the option to show it anyway is in Settings, in the keyboard "
        "pages (<b>not verified</b>).",
        "<b>Physical keyboard and mouse.</b> Both USB and Bluetooth work. The layouts of Android are available in "
        "Settings, Languages &amp; input.",
        "<b>Windows.</b> They appear when a complete keyboard <i>and</i> a mouse or touchpad are present, or when an external "
        "display is connected. A keyboard alone or a mouse alone is not enough. When the keyboard or mouse go away (or the "
        "monitor is unplugged) the system returns to full screen after about a second and a half; a Bluetooth keyboard that "
        "briefly reconnects does not cause a switch.",
        "<b>Convertibles (2-in-1).</b> With the keyboard folded behind the screen, the built-in keyboard is ignored and the "
        "tablet behaviour returns: on-screen keyboard and full-screen apps. Tested only in a virtual machine for the folding case.",
        "<b>Not yet tried on the tablets:</b> the full change to windows with a Bluetooth keyboard and mouse, and "
        "the behaviour of windows that were already open when the keyboard was removed (they follow AOSP's own rule).",
    ])

S_STYLE = p("The look of the system is AOSP's standard one: Launcher3, standard icons, AOSP sounds and fonts.",
            lead=True) + \
    ul([
        "<b>Wallpaper and style.</b> Touch and hold the home screen, or open " + ui("Wallpaper & style") + ". From there "
        "you pick the wallpaper, the system colours, dark mode and the icon grid. Pre-installed are <b>Electric Blue</b> "
        "(a deep blue gradient; selectable, not the default) and eight wallpapers with free licences taken from KDE "
        "Plasma. Each has a single picture, without a version for upright screens, and there are no animated "
        "wallpapers.",
        "<b>Sounds.</b> Ringtones, notifications and alarms are AOSP's own and are chosen in Settings, Sound.",
        "<b>Language.</b> The system starts in <b>English (United States)</b>. Italian and all the other languages of "
        "Android are in Settings, <b>System</b>, <b>Languages &amp; input</b>. The time zone starts as Europe/Rome; change it in "
        "Settings, System, Date &amp; time. The clock is set from the network when the Wi-Fi is on.",
        "<b>These choices are not kept.</b> In the live system, language, time zone, wallpaper and the other settings go back "
        "to the defaults at the next start (see " + rif("What survives a restart") + "). An installed system keeps them.",
        "<b>The settings pages.</b> Some entries of features that do not exist here were hidden; a couple that remain "
        "may open nothing (APP-15).",
    ])

S_POWER = p("The tablet shows the battery level and charges. Sleep works on both Chuwi tablets.", lead=True) + \
    ul([
        "<b>Battery and charging.</b> The level is in the status bar and in Settings, Battery, and a charging bolt "
        "appears when the charger is connected. Without a battery (a desktop PC) the system considers itself plugged in. "
        "The percentage is not shown next to the icon by default (AOSP's choice); it can be turned on in Settings. "
        "The charger and the power button were not tested formally in the notes (BAT-03).",
        "<b>Sleep.</b> Turn the screen off with a short press of the power button, or leave the tablet alone: it goes to "
        "sleep by itself. A press of the power button, or a key, wakes it. On the Hi10 X1 about thirty cycles in a row were "
        "recorded, with the screen back on in about three seconds and the Wi-Fi reconnecting in a few seconds. "
        "Waking by touch or by moving the mouse, closing and opening a lid, and a full night's battery consumption have "
        "<b>not been tested</b> on the tablet (SOS-01, SOS-02): if something does not wake up, tell us.",
        "<b>Brightness.</b> Use the slider. There is no adaptive brightness promise in this manual.",
        "<b>Switching off.</b> Touch and hold the power button and choose Power off. In the live system there is "
        "nothing to save to the stick: switching off loses what is in memory.",
    ])

S_KEEP = p("In the live system the <b>user data is in memory</b>. This is by design (the stick is not written to), and it matters "
           "for a few things you may take for granted.", lead=True) + \
    table(["What you do", "At the next start"], [
        ["Install an app, save a download, take a photo or a screenshot", "<b>Lost.</b> Copy what you want to keep to a USB stick (FAT32 or exFAT) before shutting down."],
        ["Pair Bluetooth devices, save Wi-Fi passwords", "<b>Lost.</b> You pair and sign in again."],
        ["Change language, time zone, wallpaper, sound or any setting", "<b>Lost.</b> The defaults come back."],
        ["Set a PIN", "<b>Lost.</b> The lock screen goes back to a plain swipe."],
        ["Use an <b>installed</b> system (see " + rif("Installing on a disk") + ")", "<b>Kept.</b> Data, apps and settings stay on the disk, which is <b>not encrypted</b> for now."],
    ], "«TAB» — What is kept after a restart") + \
    p("The computer's own disk is never touched by the live system: it is not mounted and not written to.")

S_STATUS = p("This is how far each function was checked for this release. “On the tablets” means tried on the Chuwi "
             "Hi10 X1 and Hi10 Max; on other computers the same parts \"should\" work, and the ones that depend on the "
             "model (sleep, sensors, built-in cameras, audio with a DSP) may differ.", lead=True) + \
    table(["Function", "Status", "Note"], [
        "Starting and installing",
        ["Live system from a USB stick, home screen, Firefox, VLC", pill("Confirmed on the tablets", "ok"), "Version 1.0 was delivered after tests on the two tablets."],
        ["Install on a disk (text or app)", pill("Confirmed on the tablets", "ok"), "Both ways worked on a USB stick; the built-in disk was not the target in the tests that were reported."],
        "Connectivity",
        ["Wi-Fi", pill("Confirmed on the tablets", "ok"), "Long-run stability test not finished."],
        ["Bluetooth keyboard, mouse, headphones (listening)", pill("Confirmed on the tablets", "ok"), "Headset microphone: not supported."],
        ["Wi-Fi hotspot, Wi-Fi Direct, mobile data", pill("Not supported", "off"), ""],
        "Sound",
        ["Speakers, volume, built-in microphone", pill("Confirmed on the tablets", "ok"), ""],
        ["Headphones with a 3.5 mm jack", pill("Confirmed on the Hi10 X1", "ok"), ""],
        ["USB headsets and sound cards", pill("Confirmed on the tablets", "ok"), ""],
        ["Sound over HDMI or DisplayPort", pill("Not supported", "off"), ""],
        ["Laptops with a DSP audio chip", pill("Not verified", "snooze"), "Weakest point (AUD-03)."],
        "Camera and display",
        ["Built-in cameras of the Hi10 X1", pill("Confirmed on the tablets", "ok"), "Basic image quality, no autofocus."],
        ["Built-in cameras of the Hi10 Max", pill("Not verified", "snooze"), "USB cameras seen as external."],
        ["USB webcams", pill("Virtual machine only", "wait"), "MJPEG webcams only."],
        ["Brightness, rotation, touch, lock screen", pill("Confirmed on the tablets", "ok"), "Rotation starts on only where the sensor is known."],
        ["Screenshots", pill("Virtual machine only", "wait"), ""],
        "Power and storage",
        ["Battery level, charger icon, sleep and wake-up with the power button", pill("Confirmed on the tablets", "ok"), "Wake by touch, lid, a night of consumption: not tested."],
        ["USB data stick", pill("Virtual machine only", "wait"), "FAT32 and exFAT only; seen by Files only."],
        ["Windows with Bluetooth keyboard and mouse", pill("Virtual machine only", "wait"), ""],
        "Apps",
        ["Install an APK (x86_64 or universal)", pill("Confirmed on the tablets", "ok"), "No store, no updates."],
        ["Apps that need Google services", pill("Not supported", "off"), ""],
        ["Apps built only for ARM", pill("Not supported", "off"), ""],
    ], "«TAB» — What has been checked") + \
    p("What is open or limited, in plain words and with the codes of the problem catalogue, is in " + rif("When something does not work") + ".")

CHAPTER = ("Everyday use", [
    ("The home screen and the app list", S_HOME),
    ("What is installed, and what is not", S_APPS),
    ("The web with Firefox", S_WEB),
    ("Video and music with VLC", S_VLC),
    ("Installing apps from APK files", S_APK),
    ("Files, downloads and USB sticks", S_FILES),
    ("Wi-Fi and Bluetooth", S_NET),
    ("Sound: speakers, headphones and microphone", S_SOUND),
    ("Cameras", S_CAM),
    ("Screen, rotation and touch", S_SCREEN),
    ("Keyboards and windows", S_INPUT),
    ("Wallpaper, style and language", S_STYLE),
    ("Battery, sleep and brightness", S_POWER),
    ("What survives a restart", S_KEEP),
    ("What has been checked, and how far", S_STATUS),
])
