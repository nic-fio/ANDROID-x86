"""Chapter 6 — Hardware support.

What it covers: every hardware area the image supports beyond the kernel and the graphics stack: audio, Wi-Fi,
Bluetooth, sensors and rotation, the integrated cameras (libcamera), USB webcams, display density and touch,
keyboard, suspend, battery and power keys, USB storage, and the boot-time recognition service.

Sources (repository): hal/<area>/LEGGIMI.md for each area (audio, wifi, bluetooth, sensori, fotocamera, libcamera,
webcam, schermo, sospensione, alimentazione, usb, riconoscimento), device/tastiera/LEGGIMI.md, device/desktop/LEGGIMI.md,
patch-aosp/<component>/*.patch (headers), device/moduli/ (blocklist, init), device/raccolta.mk, PROBLEMI.md (codes and
status of each area, in particular AUD, WIF, BLU, SEN, BAT, SOS, FOT, TOC, COM), analisi/b-hal.md, analisi/c-fotocamere.md,
analisi/fotocamere-usb-verso.md, PIANO.md. Numbers (periods, thresholds, sizes) are those written in those files.
"""
from build import (arrow, box, c, fig, flow, h4, note, p, rif, sysf, table, term, text, tip, ul, warn, zone)

# ── 6.1 How a hardware area is packaged ──────────────────────────────────
S1 = p("Hardware support is not one driver layer but a set of small components, one folder per area under "
       + c("hal/") + " (plus " + c("device/tastiera/") + " for the keyboard and " + c("grafica/") + " for graphics). "
       "Each component carries what Android needs on top of the kernel driver: a service or HAL, its init file, its "
       "SELinux policy, a product fragment and a repeatable test. The rule of the whole project is that nothing is "
       "tied to a device model where a generic alternative exists: the component looks at what the hardware declares "
       "(sysfs, " + sysf("/proc/asound") + ", DMI, ACPI, the firmware) and decides at run time.", lead=True) + \
    flow([("Coldboot", "ueventd: modalias", "dark"),
          ("early-init", "init_dev_config", "blue"),
          ("on init", "choice services", "blue"),
          ("boot_completed", "suspend, cameras", "navy"),
          ("Hot-plug", "inotify on /dev", "light")],
         "«FIG» — The five moments at which hardware is recognised") + \
    p("At <b>coldboot</b> " + sysf("ueventd") + " loads the kernel modules whose alias matches a device found on a "
      "bus (the module side is described in " + rif("The kernel") + "). In <b>early-init</b> the vendor binary "
      + c("init_dev_config") + " reads the identity of the machine before any driver exists (see "
      + rif("Boot-time hardware recognition (init_dev_config)") + "). In <b>on init</b> small C services ("
      + c("chuwi-schermo-scelta") + ", " + c("chuwi-tastiera-scelta") + ", " + c("chuwi-gpu-scelta")
      + ") read what the drivers exposed and publish properties before the zygote starts. At <b>boot_completed</b> "
      "the services that must not delay boot start (" + c("chuwi-sospensione") + ", " + c("chuwi-camere-funzioni")
      + "). <b>Hot-plug</b> is handled by services that watch " + sysf("/dev") + " or " + sysf("/dev/snd")
      + " with inotify: audio volumes, the USB webcam provider, keyboards.") + \
    h4("Anatomy of a component") + \
    table(["File or folder", "Role"], [
        [c("Android.bp"), "Soong modules: the service binary, libraries, VINTF fragments, data files"],
        [c("frammento-prodotto.mk"), "Product fragment: " + c("PRODUCT_PACKAGES") + ", properties, the hardware feature "
         "XML files. Picked up by " + c("device/raccolta.mk") + " without being listed anywhere"],
        [c("frammento-board.mk"), "Board fragment, only where a build variable is needed (Wi-Fi, graphics)"],
        ["<code>*.rc</code>", "init file of the service (class, user, group, triggers)"],
        [c("sepolicy/"), "Domain (" + c(".te") + "), labels (" + c("file_contexts") + ", " + c("genfs_contexts") + ", "
         + c("property_contexts") + "); collected automatically, see " + rif("SELinux policy layout")],
        [c("LEGGIMI.md"), "The component's own notes: causes found, choices, limits, what is not verified"],
        [c("prova-*.sh") + " or " + c("prova/"), "Repeatable test that ends with a line <code>NAME: SI</code> or "
         "<code>NAME: NO (reason)</code> (see " + rif("Testing") + ")"],
    ], "«TAB» — What a folder under hal/ contains") + \
    p("<b>Collection.</b> " + c("script/sincronizza.sh") + " copies each component into the AOSP tree under "
      + sysf("vendor/chuwiandroid/<name>/") + ". The main device makefile includes " + c("device/raccolta.mk") + ", "
      "which finds every " + c("frammento-prodotto.mk") + ", every " + c("sepolicy/") + " folder and every manifest "
      "of the components present, in alphabetical order. A component can be left out of a build by name with "
      + c("CHUWI_COMPONENTI_ESCLUSI") + " (this is how the delivery "
      "image drops two components, see " + rif("System apps and build variants") + "); an excluded component counts as absent "
      "for the whole build, including the existence tests that switch off the default audio and software-graphics "
      "includes.") + \
    table(["Area", "Folder", "Main piece", "Outcome published", "Repeatable test"], [
        ["Audio", c("hal/audio/"), "Patched AOSP audio HAL, " + c("chuwi-audio-volumi"),
         "<code>vendor.chuwi.audio.scheda</code>, <code>.volumi</code>, <code>.ingresso</code>", c("prova-audio.sh")],
        ["Wi-Fi", c("hal/wifi/"), c("libwifi-hal-desktop") + ", two AOSP patches", "logcat", c("prova-wifi.sh")],
        ["Bluetooth", c("hal/bluetooth/"), "HCI user-channel HAL", "logcat", c("prova-bluetooth.sh")],
        ["Sensors", c("hal/sensori/"), "IIO sensors HAL", "log tag <code>chuwi-sensori</code>", c("prova-sensori.sh")],
        ["Cameras", c("hal/fotocamera/") + ", " + c("hal/libcamera/"), "libcamera + AIDL provider",
         "<code>vendor.chuwi.camere.*</code>", c("prova-fotocamera-hal.sh")],
        ["USB webcams", c("hal/webcam/"), "AOSP external camera provider", "camera ids from 100", c("prova-webcam.sh")],
        ["Display and touch", c("hal/schermo/"), c("chuwi-schermo-scelta") + ", touch patch", "<code>vendor.chuwi.schermo.*</code>",
         c("prova-schermo.sh")],
        ["Keyboard", c("device/tastiera/"), c("chuwi-tastiera-scelta"), "<code>vendor.chuwi.tastiera.*</code>",
         c("prova-tastiera-schermo.sh")],
        ["Suspend", c("hal/sospensione/"), c("chuwi-sospensione"), "<code>vendor.chuwi.sospensione.*</code>",
         c("cicli-sospensione.sh")],
        ["Battery and power", c("hal/alimentazione/"), "Health service derived from AOSP", "<code>vendor.chuwi.health.alimentatore</code>",
         c("prova-alimentazione.sh")],
        ["USB storage", c("hal/usb/"), "vold fstab entry (no code)", "<code>sm list-disks</code>", c("prova-usb.sh")],
        ["Recognition", c("hal/riconoscimento/"), c("init_dev_config"), "<code>ro.vendor.chuwi.hw.*</code>",
         c("prova-init-dev-config.sh")],
    ], "«TAB» — The hardware areas, where they live and how each is checked") + \
    note("every status statement in this chapter distinguishes what was verified on the real tablets (Chuwi Hi10 X1, "
         "and a Hi10 Max used by a tester) from what was verified only in QEMU or on the source code. The "
         "<code>LEGGIMI.md</code> files are older than some of the fixes they describe; where they disagree with "
         + c("PROBLEMI.md") + " this chapter follows the catalogue (see " + rif("The problem catalogue") + ").",
         "How to read the status notes.")

# ── 6.2 Audio ────────────────────────────────────────────────────────────
S2 = p("Audio is the area with the most changes to AOSP. Android's reference audio HAL is written for the "
       "emulator; on a real PC it needs a card chosen at run time, a mixer that is not muted, an input path that does "
       "not lose samples, and codec drivers that are loaded before the controller probes. The result is a stock AIDL "
       "audio HAL (module <code>primary</code> on ALSA through tinyalsa) with six patches, one fixed audio policy and "
       "one small service.", lead=True) + \
    fig(
        box(20, 50, 120, 56, "App", "AudioTrack / Record", "dark")
        + box(170, 50, 140, 56, "audioserver", "AudioFlinger, policy", "navy")
        + box(340, 50, 190, 56, "Audio HAL (AIDL)", "primary module, 6 patches", "blue")
        + box(560, 50, 140, 56, "ALSA card", "snd-hda-intel", "dark")
        + box(730, 50, 150, 56, "Codec and pins", "speaker, mic, jack", "grey")
        + arrow(142, 78, 168, 78) + arrow(312, 78, 338, 78) + arrow(532, 78, 558, 78) + arrow(702, 78, 728, 78)
        + box(170, 150, 140, 52, "Audio policy", "one fixed XML", "soft")
        + box(340, 150, 190, 52, "chuwi-audio-volumi", "mixer levels, inotify", "amber")
        + box(560, 150, 140, 52, "ueventd + softdep", "codec modules first", "soft")
        + arrow(240, 148, 240, 108, "#475569")
        + arrow(435, 148, 600, 108, "#d97706")
        + arrow(630, 148, 630, 108, "#475569")
        + text(435, 140, "reads /proc/asound", 11, "#334155")
        + text(780, 150, "kernel auto-mute / auto-mic", 11, "#334155")
        + text(780, 166, "switches the pins", 11, "#334155"),
        900, 220, "«FIG» — The audio path and the three pieces that prepare it (policy, volumes service, codec modules)") + \
    h4("Codec drivers must load before the controller") + \
    p("On the reference tablet the HDA controller probes at coldboot and looks for its codec driver; Android cannot "
      "call modprobe on demand (the kernel's usermode-helper path is empty), so the codec modules were not loaded yet "
      "and the card never appeared (" + sysf("snd_hda_intel: Cannot probe codecs, giving up") + ", AUD-10). The fix is a "
      "<code>softdep</code> line that " + c("kernel/prepara-per-aosp.sh") + " writes into the module information of "
      + sysf("snd_hda_intel") + " (and of the ASoC equivalent), listing <b>every</b> " + sysf("snd_hda_codec_*") + " module "
      "present, so that libmodprobe loads them first. The list comes from the modules, not from a model name; the cost "
      "is a few dozen small modules in memory, the benefit is that no kernel option changes. The same mechanism serves "
      "Wi-Fi and Bluetooth (" + rif("Wi-Fi without vendor code") + "). The PC speaker module is blocklisted in "
      + c("device/moduli/blocklist.txt") + " together with " + sysf("snd-aloop") + ": it would otherwise take card 0 "
      "and the HAL would play on the beeper (AUD-11).") + \
    h4("The card is chosen by the HAL") + \
    p("The audio policy is a single fixed XML, a superset (speaker, built-in microphone, wired headset, USB). The HAL "
      "reads " + sysf("/proc/asound") + " when it starts (patch " + c("0005") + ", AUD-02): it excludes USB cards (they "
      "have their own module), Loopback, PC-Speaker and Dummy; it never uses a digital-output PCM (HDMI, DP, iDisp) as the "
      "speaker; among the candidates it prefers HDA or SOF, then the lowest number, and inside the card the "
      "<code>Analog</code> PCM first. Capture is the first capture PCM of the same card; if the card has none, "
      "the HAL removes the built-in microphone, its routes and its input mix ports from the module "
      "(the policy XML stays untouched, AUD-21). If nothing qualifies it falls back to card 0 device 0 and logs a "
      "warning (" + term("$ logcat -s AHAL_AlsaSelection") + "). The outcome is the property "
      "<code>vendor.chuwi.audio.scheda</code> = <code>card:playback-device:capture-device[:fallback]</code>, which the "
      "Diagnostics app also reads. An explicit <code>CARD_x_DEV_y</code> address in the policy still wins.") + \
    h4("Mixer levels: chuwi-audio-volumi") + \
    p("HDA codecs start with outputs muted and capture switches off. " + c("audio_volumi.c") + " (plain libc and liblog) "
      "starts at <code>logd.ready</code>, as user <code>system</code> in group <code>audio</code>, talks to "
      + sysf("/dev/snd/controlC<n>") + " with the control ioctls and, for every card present and every card that appears "
      "later (inotify on " + sysf("/dev/snd") + "), sets by name and type: <code>Playback Switch</code> on, "
      "<code>Playback Volume</code> to 100 % (Master, Master Mono, PCM) or 90 % (Speaker, Headphone, Front, Line Out, "
      "Bass Speaker), <code>Capture Switch</code> on, <code>Capture Volume</code> to 75 %, microphone boost to 0 % and "
      "an <code>Input Source</code> selector on the internal microphone when one exists. It reads each value back. "
      "A control that does not exist is skipped: there is no model name anywhere. The microphone boost is 0 because "
      "+20 dB saturated the digital microphone of the reference tablet and recorded only crackle (AUD-15). The "
      "result is published as <code>vendor.chuwi.audio.volumi</code> and <code>.ingresso</code>, formatted "
      "<code>card:written/confirmed</code>, because <code>logd</code> loses the messages of services in the first seconds "
      "(AUD-13). The domain " + c("chuwi_audio_volumi") + " may only touch the sound device nodes and its own property.") + \
    h4("The six patches to the audio HAL and libaaudio") + \
    table(["#", "Project", "What it changes", "Why", "Code"], [
        [c("0001"), sysf("hardware/interfaces/audio/aidl/default"), "Input on a real ALSA card is read directly in "
         "<code>transfer()</code>; the ALSA buffer has twice the periods; an opening filter removes the start-up burst",
         "The emulator-oriented code skipped transfers and delivered 4096 frames of silence (62 holes in 40 s); the "
         "digital microphone has a saturated burst and a DC tail when opened cold", "AUD-16, AUD-08"],
        [c("0002"), "same", "Input buffers of about 20 ms (1024 frames at 44.1 and 48 kHz)",
         "The 85 ms nominal latency gave AAudio bursts of 4096 frames: voice arrived in clumps", "AUD-17"],
        [c("0003"), sysf("frameworks/av/media/libaaudio"), "In the legacy path, <code>processCommands()</code> runs "
         "before the data callback too", "The capture timestamp was invalid on the first block (a “large audio delay” "
         "of minutes)", "AUD-18"],
        [c("0004"), sysf("hardware/interfaces/audio/aidl/default"), "Output buffer of about 20 ms; the ALSA geometry "
         "(4096 frames, 4 periods) does not change", "Web Audio's clock ran at 0.469 of real time with the default "
         "“interactive” hint: the mixer found 1920 frames out of 4096 per cycle", "AUD-19"],
        [c("0005"), "same", "Card and device chosen at HAL start (above)", "Card 0 is not always the analog output", "AUD-02"],
        [c("0006"), "same", "<code>ModulePrimary</code> accepts analog external devices", "Without it, connecting wired "
         "headphones failed with error -38", "AUD-01"],
    ], "«TAB» — Audio patches (details in " + "the patch catalogue)") + \
    h4("Microphone, effects, headset jack and USB audio") + \
    ul([
        "<b>Input profile.</b> HDA input is stereo only and the HAL opens the card with exactly the stream format. "
        + c("device/primary_audio_policy_configuration.xml") + " is a copy of the emulator's file whose inputs are stereo "
        "44100 or 48000 Hz only; AudioFlinger converts channels and rate for the app. Before this, a mono request made "
        "<code>AudioRecord.read()</code> block for ever (AUD-14).",
        "<b>Effects.</b> " + c("device/audio_effects_config.xml") + " removes AOSP's software echo cancellation and noise "
        "suppression from the image (AUD-07); the browser's own processing is enough.",
        "<b>Wired headset.</b> The policy has <code>Wired Headset</code>, <code>Wired Headphones</code> and "
        "<code>Wired Headset Mic</code>; the system overlay sets <code>config_useDevInputEventForAudioJack</code>, so "
        "<code>WiredAccessoryManager</code> follows the input switches of the HDA driver; the physical switch of "
        "output and microphone is the kernel's (auto-mute, auto-mic). Patch " + c("0006") + " makes the HAL accept it "
        "(AUD-01, confirmed on the tablet with version 1.0).",
        "<b>USB audio.</b> The policy includes AOSP's USB profile, the HAL instantiates a <code>usb</code> module "
        "(declared in " + c("hal/audio/manifest/usb.xml") + "), and the aconfig flag "
        "<code>wait_for_alsa_scan_results_if_has_audio_interface</code> (set in " + c("device/release/") + ") makes "
        "<code>UsbAlsaManager</code> wait for the card that appears after the USB device (AUD-22, confirmed on the "
        "tablet with version 1.0). The internal-card choice excludes USB cards.",
    ]) + \
    p("<b>Tests.</b> " + c("prova-audio.sh") + " boots the whole image in QEMU with an Intel HDA controller recording to a "
      "WAV file, plays a 440 Hz tone with a test app and checks the file, the absence of the codec error, the loaded codec "
      "modules, the volumes service and zero SELinux denials (<code>AUDIO: SI/NO</code>). "
      + c("prova-scelta-scheda.sh") + " repeats it with five virtual card layouts, " + c("prova-microfono.sh") + " and "
      + c("prova-microfono-voce.sh") + " record a tone and a synthesised sentence, " + c("prova-usb.sh") + " and "
      + c("prova-jack.sh") + " cover hot-plugged USB audio and a simulated jack. "
      "<b>Open points.</b> SOF laptops with a DSP need topologies and UCM that are not handled (AUD-03, known limit); "
      "headset-microphone and A2DP/HFP at the same time are limited by Bluetooth (BLU-03, BLU-04).")

# ── 6.3 Wi-Fi ────────────────────────────────────────────────────────────
S3 = p("Wi-Fi works with any card that has an nl80211 driver, with no vendor code: AOSP's own HAL, supplicant and "
       "hostapd, one small library of ours that satisfies the HAL, a few init lines and two patches to "
       + sysf("wpa_supplicant") + ".", lead=True) + \
    table(["Piece", "From", "Note"], [
        [sysf("android.hardware.wifi-service"), "AOSP", "AIDL <code>IWifi</code>, “legacy” flavour; creates the interfaces"],
        [c("libwifi_hal_generica.cpp") + " → <code>libwifi-hal-desktop</code>", "ours, about 170 lines",
         "The AOSP HAL does not start with the fallback library (every call “not supported”, WIF-10). Ours waits up to "
         "10 s for a wireless interface, lists them from " + sysf("/sys/class/net/*/phy80211") + " and runs an event loop; "
         "it does not talk to the chip. Selected by <code>BOARD_WLAN_DEVICE := desktop</code> in "
         + c("frammento-board.mk")],
        [sysf("wpa_supplicant") + ", " + sysf("hostapd"), "AOSP", "Station and access point on nl80211; the model "
         + c("wpa_supplicant.conf") + " files in " + c("hal/wifi/etc/") + " are needed or the supplicant creates no "
         "configuration"],
        [sysf("regulatory.db"), "AOSP (wireless-regdb)", "Allowed channels per country, installed in " + sysf("/vendor/firmware")],
        [c("chuwi-wifi.rc"), "ours", "Data folders; loads <code>cfg80211</code> and <code>ccm</code> in post-fs-data"],
    ], "«TAB» — The Wi-Fi stack") + \
    h4("Modules that must exist before the framework looks") + \
    ul([
        "<b><code>cfg80211</code></b> must be present when <code>system_server</code> starts: the framework opens the "
        "<code>nl80211</code> netlink family once; if it is missing (no card yet, a slow driver) Wi-Fi stays "
        "“not initialised” until reboot (WIF-09). So the rc file loads it unconditionally.",
        "<b><code>ccm</code></b>: mac80211 allocates <code>ccm(aes)</code> for every CCMP key even when the card "
        "encrypts in hardware; as a module it is not auto-loaded on Android and WPA2 failed with “key addition "
        "failed” (WIF-12). It is also a <code>softdep</code> of <code>mac80211</code>, so the rc line is now redundant but harmless.",
        "<b>softdep chains</b> written by " + c("kernel/prepara-per-aosp.sh") + ": <code>iwlwifi</code> loads "
        "<code>iwlmvm iwldvm iwlmld</code> after itself (without it there is no <code>wlan0</code>, WIF-11) and "
        "<code>brcmfmac</code> its vendor sub-module. The test is " + c("prova-softdep.sh") + ". Not covered: "
        "<code>mt76</code> Airoha, <code>ipw2200</code>, the Bluetooth protocol modules (KER-19).",
    ]) + \
    h4("Behaviour changes") + \
    ul([
        "<b>802.11k</b> (patch <code>wifi/0001</code>, WIF-01): the supplicant now declares only the table-based beacon "
        "report and answers “incapable” to active or passive beacon requests. Before, each router request caused an "
        "off-channel scan on a single-antenna card and beacons were lost. Together with the Wi-Fi resource overlay "
        "(connected scans every 60, then 120, then 300 s; 120, 300, 600 s with one saved network) this made the link stable.",
        "<b>No dedicated P2P device</b> (patch <code>wifi/0002</code>, WIF-13): cards such as the Realtek 8851BE "
        "(<code>rtw89</code>) have P2P client and group but not P2P device; the supplicant initialised P2P on "
        "<code>wlan0</code> itself and <code>addStaInterface</code> failed, so Wi-Fi turned itself off. With the AIDL "
        "interface P2P is now initialised only on <code>p2p-dev-*</code>. Cards without it have no Wi-Fi Direct, normal "
        "Wi-Fi works. Confirmed on the real Hi10 Max.",
        "<b>No WoWLAN</b> (WIF-14, SOS-08): the line <code>wowlan_triggers=magic_pkt</code> copied from AOSP's template was "
        "removed from " + c("wpa_supplicant.conf") + ": the 8851B firmware did not answer in suspend and the resume took "
        "8 to 18 s. Confirmed on both tablets.",
        "<b>Interface name.</b> The HAL property <code>wifi.interface</code> is fixed to <code>wlan0</code>; the "
        "kernel always names nl80211 interfaces <code>wlanN</code>, and with several cards the first is used (WIF-07).",
    ]) + \
    p("<b>Limits.</b> The HAL declares no chip functions (gscan, RTT, NAN): the message “Failed to get chip capabilities "
      "from legacy HAL” is normal (WIF-03). A card whose firmware is missing creates no interface and Wi-Fi does not "
      "turn on (WIF-04). With an active Ethernet cable Android does not ask for Wi-Fi (WIF-08). The test "
      + c("prova-wifi.sh") + " uses <code>mac80211_hwsim</code> with two real access points (WPA2 and WPA3-SAE) "
      "and, with " + c("--senza-p2p-device") + ", radios without P2P device; it was not run on real hardware but the "
      "behaviour above was observed on the tablets. Residual: firmware errors of the 8851BE in power save are recovered "
      "by the driver (WIF-15, watched).")

# ── 6.4 Bluetooth ────────────────────────────────────────────────────────
S4 = p("The Bluetooth HAL talks to the adapter through the <b>user channel of Linux's HCI socket</b> "
       "(<code>HCI_CHANNEL_USER</code>), the same way PC Bluetooth stacks and cuttlefish do. It is derived from AOSP's "
       "AIDL HAL, which it replaces (<code>overrides</code> in " + c("Android.bp") + "), keeping service name, SELinux "
       "domain and VINTF declaration, so " + c("device/hal.mk") + " is unchanged.", lead=True) + \
    p("AOSP's original is written for a virtual device and failed on a real PC in four ways, each catalogued: it runs with "
      "zero binder threads and never learns that its client died, so after an error of the Bluetooth stack it answered "
      "<code>ALREADY_INITIALIZED</code> and the stack aborted for ever (BLU-09); with no adapter "
      "<code>initialize()</code> hung on the binder thread (BLU-10); it waited only for configured controllers and never "
      "saw <code>HCI_UNCONFIGURED</code> ones (BLU-11); and it fell back to " + sysf("/dev/hvc5") + " with a "
      "goldfish reset, aborting on unexpected packets (BLU-12).") + \
    table(["Behaviour of our HAL", "Detail"], [
        ["Registers only when an adapter is ready", "Without an adapter Android's stack waits for the service with no "
         "error or restart, and starts by itself when a dongle arrives"],
        ["Waits for the kernel, not for hardware", "It reads the controller list on the management channel (<code>READ_INDEX_LIST</code>, "
         "<code>READ_UNCONF_INDEX_LIST</code>, <code>INDEX_ADDED</code>); a controller appears there only after its "
         "setup, firmware included, so the user channel opens after the firmware. On <code>EBUSY</code> it retries"],
        ["Bounded, cancellable wait", "10 s then a clean error; a new <code>initialize</code> stops the one still waiting "
         "and replaces an orphan session"],
        ["Two binder threads", "Closing and the death notification of the client arrive even during a wait"],
        ["Controller disappears (BLU-16)", "The kernel closes the user channel with <code>EPIPE</code> when a controller is "
         "removed or re-registered; the HAL reads through " + sysf("H4Sicuro::leggi") + ", closes in order and exits "
         "with 0. AIDL has no “controller lost” callback; the intended signal is the end of the service, the stack "
         "restarts clean, init restarts the service and it registers again when an adapter is ready"],
    ], "«TAB» — What the HAL does differently from AOSP's") + \
    h4("Everything around the HAL") + \
    ul([
        "<b>Features.</b> The files for <code>android.hardware.bluetooth</code> and <code>bluetooth_le</code> are static "
        "(without them <code>system_server</code> does not start the service: “Bluetooth Hardware Not Present”, BLU-14). "
        "Consequence: on a machine with no adapter Settings shows the switch and turning it on never finishes.",
        "<b>Module and rfkill.</b> " + c("chuwi-bluetooth.rc") + " loads <code>bluetooth</code> (and <code>rfkill</code>) at "
        "every boot and sets the permissions of " + sysf("/dev/rfkill") + " (BLU-15). The module must exist even with no "
        "adapter so the HAL can open the HCI socket.",
        "<b>Adapter drivers and firmware</b> are the kernel's: <code>ueventd</code> loads <code>btusb</code>, "
        "<code>btintel</code>, <code>btrtl</code>… by modalias, and the kernel loads the firmware from "
        + sysf("/vendor/firmware") + " in the controller's setup phase. A missing firmware leaves the adapter unusable and "
        "Bluetooth “turning on” (BLU-06): the remedy is to add the file to the firmware package, not to touch Bluetooth.",
        "<b>Profiles.</b> Properties <code>bluetooth.profile.*.enabled</code> switch on HID host, A2DP source, AVRCP target, "
        "battery client and GATT (BLU-08); HFP audio gateway is off because it needs telephony.",
        "<b>Suspend interplay.</b> On Realtek USB adapters the kernel re-registers the controller at every system resume; "
        "see " + rif("Suspend, wake-up sources and shutdown") + " for the wake-up enable that stops this (BLU-16).",
    ]) + \
    p("<b>Test.</b> The QEMU host has no Bluetooth, so " + c("prova-bluetooth.sh") + " runs AOSP's <code>root-canal</code> "
      "simulated controller outside the guest with two BLE beacons, and in the guest the <code>hci_vhci</code> module plus "
      "a bridge (" + c("hal/bluetooth/prova/ponte_vhci.c") + ") that presents it to the kernel as <code>hci0</code>. A test "
      "app starts classic and BLE discovery. Checks include repeated disappearance and return of the controller (no abort), "
      "no crash without an adapter, hot turn-on and no SELinux denial (<code>BLUETOOTH: SI/NO</code>). None of the three "
      "tools is in the image. <b>Not verified on real adapters:</b> unconfigured controllers, several adapters (the first "
      "is used), pairing of keyboards, mice and headsets beyond what was seen on the tablets; LE Audio is impossible with "
      "the Intel AX201 (no isochronous support, BLU-05).")

# ── 6.5 Sensors ──────────────────────────────────────────────────────────
S5 = p("The sensors HAL (<code>android.hardware.sensors-service.chuwi</code>, about 800 lines under "
       + c("hal/sensori/src/") + ") serves the accelerometer, the gyroscope and the light sensor of Linux's IIO subsystem. AOSP "
       "has only a sample HAL with fake sensors, so the AIDL call pattern and the FMQ queue were reused (Apache-2.0) and "
       "everything else is ours. One thread polls the sysfs files of the sensors that are switched on; there is no IIO "
       "buffer and no " + sysf("/dev/iio:device*") + ". The service always starts: with no sensor it returns an empty list.",
       lead=True) + \
    h4("Finding the sensors") + \
    p("Under " + sysf("/sys/bus/iio/devices/iio:device*") + " it looks for <code>in_accel_{x,y,z}_raw</code>, "
      "<code>in_anglvel_*</code> and <code>in_illuminance_input</code> (or <code>_raw</code>); value = "
      "<code>(raw + offset) × scale</code>. At most one of each is exposed. With two accelerometers (display and keyboard "
      "base of a 2-in-1) the one in the display wins: label <code>accel-display</code>, or no label; "
      "<code>base</code> is discarded. A gyroscope without its own matrix inherits the accelerometer's.") + \
    h4("The mount matrix") + \
    p("The matrix is chosen in this order: (1) a record of the hwdb tables installed in "
      + sysf("/vendor/etc/chuwi-sensori/") + ", read in file-name order so the later file wins per property: systemd's "
      + c("60-sensor.hwdb") + " (copied unmodified, LGPL-2.1, licence in " + c("hal/sensori/dati/") + ") and our "
      + c("61-sensor-chuwiandroid.hwdb") + "; (2) the kernel's <code>mount_matrix</code>; (3) identity. The key is built "
      "as udev does: <code>sensor:[label:]modalias:&lt;ancestor modalias&gt;:&lt;DMI modalias&gt;</code>. The reader is "
      "ours and agrees with <code>systemd-hwdb query</code> on all 300 entries (" + c("confronta-hwdb.sh") + "). Where "
      "systemd's table is wrong for hardware we verified we add a record in our file instead of editing the copy; today "
      "there is one: the Hi10 Max with Core Ultra 5 (board CW132M V2), for which systemd's entry made rotation run "
      "180 degrees wrong (SEN-03, confirmed on the tablet).") + \
    h4("The axes: Linux and Android disagree") + \
    p("This is the delicate point. Android never composes the panel's install rotation with the sensor data: the "
      "sensors must be expressed in the device's natural frame, the logical display at rotation 0 (x to the right, y up, "
      "z out of the screen). systemd's matrices are written for a different convention (upright means <code>y &lt; 0</code>; "
      "Windows-style), which differs by a 180-degree rotation in the screen plane: <code>C = diag(-1, -1, 1)</code>. The "
      "total applied to the raw values is <code>R(installOrientation) × C × M</code>, where <code>M</code> is the mount "
      "matrix and <code>R</code> brings a vector from the panel to the natural frame. <code>R</code> is read like "
      "SurfaceFlinger reads it (the connector's <i>panel orientation</i> from DRM, or "
      "<code>ro.surface_flinger.primary_display_orientation</code> when <code>debug.sf.ignore_hwc_physical_display_orientation=1</code>). "
      "<code>C</code> applies only to real IIO accelerometer and gyroscope. A first version passed raw values through and "
      "automatic rotation ran backwards on the Hi10 X1 (SEN-04); the measured raw values on that tablet (upright "
      "<code>y ≈ −4000</code>, flat <code>z ≈ +3880</code>) are what fixed the sign.") + \
    table(["Property (needs <code>adb root</code>, debuggable builds)", "Effect"], [
        ["<code>persist.vendor.chuwi.sensori.correzione</code> = 90, 180, 270", "Extra rotation applied last: the simplest remedy"],
        ["<code>persist.vendor.chuwi.sensori.schermo</code> = 0…270 or <code>auto</code>", "Panel install rotation instead of the detected one"],
        ["<code>persist.vendor.chuwi.sensori.matrice</code>", "Replaces hwdb and kernel (panel frame, Linux convention; <code>C</code> still applies)"],
        ["<code>persist.vendor.chuwi.sensori.matrice_finale</code>", "Replaces the whole chain, <code>C</code> included"],
        ["<code>persist.vendor.chuwi.sensori.hwdb</code> = 0", "Ignore the hwdb tables"],
    ], "«TAB» — Run-time overrides of the sensors HAL (re-read every 2 s)") + \
    p("<b>Features and rotation default.</b> Hardware feature files are static, sensors are not: only "
      "<code>android.hardware.sensor.accelerometer</code> is declared by default (variable "
      + c("CHUWI_SENSORI_FUNZIONI") + ", a list of <code>accelerometer</code>, <code>light</code>, <code>gyroscope</code>); "
      "a PC with no accelerometer still declares it (SEN-02). Automatic rotation is switched on at first start by "
      "an overlay of <code>def_accelerometer_rotation</code>, but only when " + c("init_dev_config") + " found a verified "
      "mount matrix for this DMI (SEN-10); otherwise AOSP's default (off, with the rotation suggestion button) stays. The "
      "rotation log line of <code>WindowOrientationListener</code> once filled the black box with 753,729 lines and was removed (SEN-11).") + \
    p("<b>Verification on a tablet.</b> Hold the tablet upright in the orientation the home screen is drawn; "
      "<code>android.hardware.sensors-service.chuwi --diag 30</code> must print about <code>(0, +9.8, 0)</code> for "
      "Android; flat face up gives z ≈ +9.8, right edge down gives x ≈ −9.8. Logic is tested off Android with fake sysfs trees "
      "(" + c("logica.sh") + ": Hi10 X1, Hi10 Max V2 and non-V2, HID, 2-in-1, no entry); " + c("prova-sensori.sh") + " adds QEMU "
      "with a simulated accelerometer (<code>SENSORI: SI/NO</code>). <b>Open:</b> whether the Intel sensor hub exposes other "
      "sensors (SEN-01); the proposal of the Hi10 Max record to systemd is pending.")

# ── 6.6 Cameras ──────────────────────────────────────────────────────────
S6 = p("The integrated cameras of the reference tablet (Intel IPU6 with a GalaxyCore GC5035 front and a GC8034 back "
       "sensor, raw Bayer output) have no vendor ISP in the image: libcamera drives them with its <i>simple</i> pipeline and a "
       "software ISP, and an AIDL provider connects libcamera to Android's <code>cameraserver</code>. Everything is free "
       "software; the IPU6 proprietary firmware is a firmware blob like Wi-Fi's (FOT-33).", lead=True) + \
    fig(
        box(20, 50, 100, 56, "camera2 app", "browser, apps", "dark")
        + box(150, 50, 130, 56, "cameraserver", "AOSP", "navy")
        + box(310, 50, 180, 56, "Provider libcamera/0", "AIDL, from Raspberry Vanilla", "blue")
        + box(520, 50, 150, 56, "camera.libcamera", "libcamera src/android", "blue")
        + box(700, 50, 180, 56, "libcamera 0.8.0", "simple pipeline + softISP", "blue")
        + arrow(122, 78, 148, 78) + arrow(282, 78, 308, 78) + arrow(492, 78, 518, 78) + arrow(672, 78, 698, 78)
        + box(310, 160, 180, 52, "Provider external/0", "USB webcams, MJPEG", "light")
        + box(520, 160, 150, 52, "chuwi-camere-funzioni", "detects, publishes", "amber")
        + box(700, 160, 180, 52, "Kernel", "ipu6, V4L2, media", "dark")
        + arrow(215, 108, 340, 158, "#3b82f6")
        + arrow(790, 158, 790, 108, "#475569")
        + text(600, 148, "vendor.chuwi.camere.*", 11, "#334155"),
        900, 230, "«FIG» — From an app to the sensor: two providers, one camera service") + \
    h4("Why this structure") + \
    ul([
        "<b>AIDL only.</b> Android 17's <code>cameraserver</code> accepts only AIDL camera providers (the compatibility "
        "matrices list HIDL camera providers only in a legacy matrix), and AOSP has no generic wrapper for legacy HALs "
        "except the external provider (FOT-17). libcamera's own Android HAL is a legacy camera3 HAL.",
        "<b>The provider is copied.</b> Raspberry Vanilla ships an AIDL provider that wraps libcamera's legacy HAL "
        "(about 3500 lines, Apache-2.0, derived from AOSP's own legacy provider). Its files are copied into "
        + c("hal/fotocamera/terzi/raspberry-vanilla/") + " with licence and provenance (commit recorded in the "
        + c("versioni") + " file); nothing is downloaded from there at build time.",
        "<b>No APEX for the code.</b> Everything lives in " + sysf("/vendor") + ", like the webcam provider; IPA modules "
        "and data are in " + sysf("/vendor") + " too. The module is called <code>camera.libcamera</code> and "
        "<code>ro.hardware.camera=libcamera</code> makes <code>hw_get_module(\"camera\")</code> find it.",
        "<b>Soong with pre-generated code, not an external meson build.</b> libcamera has a C++ API that the HAL must link, "
        "and needs the system libc++, libbinder_ndk, libcamera_metadata, libyuv, libexif and gralloc, all of which Soong "
        "provides. The hard part of Soong is the generators (jinja, mojom); they are run once with meson from the host "
        "(two seconds, configuration only) by " + c("hal/libcamera/prepara-libcamera.sh") + " and the result goes into "
        + sysf("prebuilt/generato/") + "; " + c("controlla-android-bp.py") + " checks that the source lists in "
        + c("modello.bp") + " match meson's targets and that every source finds its headers. AOSP's own "
        + sysf("external/libcamera") + " (a ChromeOS fork without softISP or IPU6) is not used (FOT-07, CMP-19).",
    ]) + \
    h4("Position and rotation come from the firmware") + \
    p("libcamera reads the V4L2 controls <code>camera_orientation</code> and <code>camera_sensor_rotation</code> that the "
      "sensor driver derives from the firmware (ACPI <code>_PLD</code>/SSDB through <code>ipu-bridge</code>, or device tree) "
      "and exposes them as <code>Location</code> and <code>Rotation</code>; the HAL converts libcamera's counter-clockwise "
      "rotation to Android's clockwise orientation. On the tablet the drivers report GC5035 front and GC8034 back, rotation "
      "0, so no configuration is needed. Two deviations from upstream live in patch <code>0004</code> (FOT-31, FOT-32): the "
      "file " + sysf("/vendor/etc/libcamera/camera_hal.yaml") + " (our copy: " + c("hal/fotocamera/camera_hal.yaml") + ") is "
      "optional when libcamera already knows the position, and when firmware and file disagree the <b>file</b> wins, which "
      "corrects a wrong firmware with one line and no rebuild. The shipped file has one active entry, the virtual "
      "<code>vimc</code> camera used by the QEMU test; two entries for the tablet are commented out and would be activated "
      "only if the preview showed a rotated image. Whether the rear camera is upside down was never confirmed (FOT-01).") + \
    h4("Which camera functions are declared") + \
    p("<code>android.hardware.camera</code> (rear), <code>.front</code> and <code>.any</code> are declared <b>always</b>, "
      "by two vendor APEXes of permission files only, <code>com.chuwiandroid.camera.front</code> and "
      "<code>com.chuwiandroid.camera.back</code> (" + c("hal/fotocamera/apex/") + "). The first design switched them off "
      "when a camera was missing by setting <code>ro.boot.vendor.apex.&lt;name&gt;=none</code>, but "
      + sysf("apexd-bootstrap") + " mounts both in early-init, so " + sysf("apexd") + " found them mounted, aborted and init "
      "rebooted with <code>reboot,apexd-failed</code>: Android did not start without a camera (FOT-44). The service "
      + c("chuwi-camere-funzioni") + " (" + c("camere_funzioni.cpp") + ") therefore only <b>detects</b>, in <code>on boot</code>, "
      "after waiting up to 3 s for USB to settle: USB cameras (same code as the external provider, "
      + c("hal/webcam/verso-usb/") + "), ACPI image sensors (status bit 0 of the device, HID prefixes such as INT347x without "
      "the PMIC INT3472, GCTI, OVTI, HIMX, SONY), and a manual override on the kernel command line "
      "<code>androidboot.chuwi.camere=auto|nessuna|frontale|posteriore|entrambe</code>. The result is "
      "<code>vendor.chuwi.camere.frontale</code>, <code>.posteriore</code> and <code>.fonte</code>, for diagnosis only. "
      "A sensor whose HID is not in the list is not counted. <code>CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI=false</code> removes "
      "the APEXes and the service (a product with USB webcams only).") + \
    p("<b>Status.</b> The camera chain was exercised on the Hi10 X1: preview from both cameras at 640×480, 1280×720 and "
      "1920×1080, JPEG capture up to 3272×2448, and suspend and resume (FOT-23 to FOT-28, FOT-30). The stack has hard limits "
      "that are properties of the design: the software ISP gives noisy images with no autofocus-by-image and no lens "
      "shading (FOT-09); the <i>simple</i> pipeline produces <b>one</b> processed stream, so several Android streams of "
      "<i>different</i> sizes in one configuration fail (same size works: they share, FOT-10); there are no concurrent "
      "cameras, torch or logical cameras. Open: libcamera enumerates once, so if the provider starts before the IPU6 driver "
      "created its nodes there are zero cameras until the service restarts (FOT-03, watched); the order of cameras in "
      + c("cam") + " is not stable (FOT-02). The tests are " + c("prova-libcamera.sh") + " (QEMU with the <code>vimc</code> "
      "virtual camera: checks that <i>simple</i> and the software ISP are inside <code>libcamera.so</code>) and "
      + c("prova-fotocamera-hal.sh") + " (a camera device <code>libcamera/N</code> and none <code>external/N</code>, with "
      "a frame check); in QEMU the software ISP itself is not exercised because <code>vimc</code> uses its own pipeline.")

# ── 6.7 libcamera patches ────────────────────────────────────────────────
S7 = p("libcamera 0.8.0 (tag and commit fixed in " + c("versioni") + ") is downloaded and patched by "
       + c("hal/libcamera/prepara-libcamera.sh") + "; the eleven patches live in " + c("hal/libcamera/patch/")
       + ". They are patches to libcamera, not to AOSP (those are in " + rif("The AOSP patch catalogue") + "), and "
       "the two for the sensors are written in upstream style as candidates for libcamera.", lead=True) + \
    table(["#", "Subject", "Why", "Code"], [
        [c("0001"), "IPA modules run in the process that uses them", "Without a signing library libcamera isolates every IPA "
         "in a separate process (needing a proxy and a second SELinux domain); the modules sit in the read-only, "
         "dm-verity " + sysf("/vendor") + ", as in Raspberry Vanilla", "CMP-20"],
        [c("0002"), "Android HAL on AOSP 17", "Buffers from <code>GraphicBufferAllocator</code>, camera module 2.5, cameras "
         "without <code>FrameDurationLimits</code> kept, <code>ScalerCrop</code> and <code>FaceDetectMode</code> only if "
         "the camera has them, one fd per plane", "FOT-19"],
        [c("0003"), "RGB to NV12 conversion", "The HAL accepted <code>YUV_420_888</code> and <code>IMPLEMENTATION_DEFINED</code> only "
         "from cameras producing NV12; the software ISP and <code>vimc</code> produce RGB, so no camera started. The patch "
         "falls back to RGB888/BGR888 and converts with libyuv through an internal stream", "FOT-18"],
        [c("0004"), "Optional camera configuration", "See above: the file is optional, the file wins over the firmware", "FOT-31"],
        [c("0005"), "Sensor helpers for GC5035 and GC8034", "Gain model and black level; without them images were very dark and green", "FOT-30"],
        [c("0006"), "Sensor properties for GC5035 and GC8034", "Pixel size 1.12 µm and delays", "FOT-30"],
        [c("0007"), "Keep YUV/RGB streams under 30 FPS", "The sensors with the software ISP give 24 FPS (front) and 19 FPS (back) at full "
         "size; the filter dropped everything but BLOB and Chromium crashed", "FOT-23"],
        [c("0008"), "Default <code>bufferCount</code>", "Streams built by the HAL had 0, the pipeline adjusted them and "
         "<code>configureStreams</code> failed with <code>-EINVAL</code>", "FOT-24"],
        [c("0009"), "Real NV12 layout from gralloc", "Destination buffers are not tight; with unaligned widths the preview "
         "had horizontal stripes", "FOT-25"],
        [c("0010"), "Polish of 0009", "One fallback warning, <code>stride ≥ width</code> check", "FOT-25"],
        [c("0011"), "JPEG blob at the logical size", "The <code>camera3_jpeg_blob</code> went at the end of the rounded dma-buf; "
         "clients got 1.6 MB with a zero tail", "FOT-26"],
    ], "«TAB» — Patches to libcamera") + \
    p("The provider copied from Raspberry Vanilla also carries three corrections of ours, marked <code>CHUWI-ANDROID</code> in "
      "the sources: a double release of the input buffer handle in <code>ResultBatcher::freeReleaseFences</code> (a Scudo "
      "<code>SIGABRT</code> in normal use, FOT-20), the release-fence descriptors built with <code>makeToAidl</code> "
      "instead of <code>dupToAidl</code> (FOT-21), and a null <code>mModule</code> in "
      "<code>notifyDeviceStateChange</code> (<code>SIGSEGV</code> when the HAL failed to load, FOT-22). They are listed in "
      + rif("Defects found in third-party components") + ".") + \
    note("the camera kernel patches (IPU6 resume, the PM QoS latency of the ISYS, the sensor system-sleep operations, the "
         "autofocus driver) are kernel work and are described in " + rif("The kernel") + "; FOT-27 to FOT-29 and FOT-39 "
         "record them. Without the QoS patch full-resolution front frames were empty with a CSI-2 FIFO overflow.",
         "Where the rest is.")

# ── 6.8 Webcams ──────────────────────────────────────────────────────────
S8 = p("USB cameras use AOSP's own <b>external camera provider</b> "
       "(<code>android.hardware.camera.provider.ICameraProvider/external/0</code>), which watches "
       + sysf("/dev/video*") + " and makes webcams appear and disappear at every plug. The folder " + c("hal/webcam/")
       + " holds only product configuration and test tools; one small AOSP patch handles built-in USB cameras.", lead=True) + \
    table(["File", "Role"], [
        [c("frammento-prodotto.mk"), "Installs the provider, the VINTF fragment, the configuration, the ueventd rules and the "
         "feature <code>android.hardware.camera.external</code>; test tools only in debuggable builds"],
        [c("external_camera_config.xml"), "Id offset (100), nodes to ignore (empty), fps limits, orientation. "
         "<b>Trap:</b> without the <code>&lt;ignore&gt;</code> element the reader stops before the <code>&lt;Device&gt;</code> section, "
         "so the file has an empty <code>&lt;ignore/&gt;</code> (FOT-36)"],
        [c("ueventd.rc"), "<code>/dev/video*  0660 system camera</code>, installed as " + sysf("/odm/etc/ueventd.rc") + " (a single "
         "file: it also holds the <code>/dev/media*</code> and <code>/dev/v4l-subdev*</code> rules of libcamera, AVV-15, FOT-37)"],
        [c("webcam-esterna.xml"), "VINTF instance <code>external/0</code>, in its own fragment so the integrated-camera instance "
         "(<code>libcamera/0</code>) adds another without touching it"],
    ], "«TAB» — The webcam component") + \
    ul([
        "<b>How the providers exclude each other</b> without rules on node numbers (which are not stable): libcamera is built "
        "with the pipelines <i>simple</i> and <i>vimc</i> only (no <code>uvcvideo</code>), so a USB webcam never becomes a "
        "libcamera camera; the external provider takes a node only if it reports <code>V4L2_CAP_VIDEO_CAPTURE</code> "
        "and offers MJPEG or Z16, which discards the IPU6 raw Bayer nodes, <code>vimc</code>, metadata nodes and gadget "
        "outputs by itself. Ids: webcams from 100, integrated cameras from 0.",
        "<b>Built-in USB cameras</b> (patch <code>fotocamere/0001</code>, FOT-40, FOT-43): the provider always declared USB cameras "
        "EXTERNAL. A three-file patch calls <code>chuwi::versousb::versoDelNodo()</code> from a header-only library "
        "(" + c("hal/webcam/verso-usb/include/chuwi/verso_usb.h") + ", shared with <code>chuwi-camere-funzioni</code>) that "
        "climbs from the node to the USB device in sysfs: <code>removable=fixed</code> means built-in; the panel from "
        "<code>physical_location/panel</code> (ACPI <code>_PLD</code>); otherwise the name (a word starting with "
        "<code>front</code>, or <code>rear</code>/<code>back</code>); a built-in camera without hints is FRONT, and of exactly two "
        "built-in cameras the unlabelled one is the opposite of the labelled one. Built-in cameras report "
        "<code>android.lens.facing</code> FRONT or BACK and device type BUILT_IN; the hardware level stays EXTERNAL; if nothing is "
        "found the camera is external as before. Tested on fake sysfs trees (14 cases, " + c("prova-verso-usb.sh") + ").",
    ]) + \
    p("<b>Limits and verification.</b> Only MJPEG (and Z16): a webcam that offers only YUYV or NV12 is not accepted (FOT-11). "
      "Light use: no ISP controls, no camcorder profiles; the camera id changes at each plug because node numbers grow "
      "(FOT-12). QEMU has no emulated webcam and the kernel's UVC gadget does not work on the dummy controller (no "
      "isochronous endpoints, FOT-16), so " + c("prova-webcam.sh") + " uses a small out-of-tree kernel module "
      "(" + c("chuwi_webcam_finta.c") + ") that registers V4L2 capture and metadata nodes as <code>uvcvideo</code> does and "
      "serves a JPEG; the preview is taken through Android's camera service by an NDK client and must be neither black nor flat. "
      "<b>Not verified:</b> the real <code>uvcvideo</code> driver, USB 3 and hubs (the touchscreen of the Hi10 X1 drops off the bus "
      "with a hub attached, TOC-02), suspend with a webcam, 1080p at 60 fps, the audio of the webcam microphone. A small race "
      "between the provider's open and ueventd's <code>chown</code> is possible in theory and was never observed (FOT-04).")

# ── 6.9 Display and touch ────────────────────────────────────────────────
S9 = p("Density, base orientation and touch are chosen at boot from what the hardware declares; no per-model file. "
       "Graphics itself is " + rif("Graphics") + "; this section covers what sits between the panel and the input stack.",
       lead=True) + \
    flow([("DRM connectors", "mm_width, orientation", "dark"),
          ("chuwi-schermo-scelta", "density, rotation", "blue"),
          ("init rc", "ro.sf.lcd_density, ...", "blue"),
          ("SurfaceFlinger", "installOrientation", "navy"),
          ("InputReader", "touch rotated", "light")],
         "«FIG» — From panel data to rotated touch") + \
    table(["Question", "Mechanism", "Who"], [
        ["Panel size", "<code>mm_width</code>/<code>mm_height</code> of the DRM connector (EDID or panel)", "kernel"],
        ["Density of the <b>internal</b> screen", "<code>ro.sf.lcd_density</code> (mandatory: without it SurfaceFlinger uses 160)",
         c("chuwi-schermo-scelta") + " and " + c("chuwi-schermo-scelta.rc")],
        ["Density of an external screen", "<code>calculateBaseDensity</code> from the HWC dpi", "framework"],
        ["Vertical panel orientation", "DRM property <i>panel orientation</i> → <code>installOrientation</code>", "kernel + drm_hwcomposer, if the kernel declares it"],
        ["Orientation when the kernel says nothing or “Normal”", "<code>ro.surface_flinger.primary_display_orientation</code> + "
         "<code>debug.sf.ignore_hwc_physical_display_orientation</code>", c("chuwi-schermo-scelta") + " (fallback)"],
        ["The reference tablet in the kernel's rotated-panel table", "<code class='sys'>drm_panel_orientation_quirks.c</code> (DMI match, 800×1280, RIGHT_UP)", "kernel patch in " + c("kernel/patch/schermo/")],
        ["Touch follows the panel's install rotation", "<code>DisplayViewport.installOrientation</code> added to <code>touch.orientation</code>", "framework patches <code>tocco/0001</code>, <code>0002</code>"],
    ], "«TAB» — Display and touch decisions") + \
    h4("The selection service") + \
    p(c("schermo_scelta.c") + " (C, libc and liblog) runs in <code>on init</code> through <code>exec_start</code>, before the "
      "zygote (<code>DisplayMetrics</code> reads the density during preload). It waits at most 6 s for a connected connector, "
      "then re-reads every 0.3 s (at most 2 s) until two consecutive readings of all connected connectors of all cards agree, "
      "so the compositor starts on stable connectors (GRA-25 was a different cause: the property "
      "<code>vendor.hwc.drm.device</code> set too late). Rules: the primary screen is the first connected <i>internal</i> "
      "connector (LVDS, eDP, DSI, DPI, SPI, Virtual: drm_hwcomposer's list), otherwise the first connected one. "
      "<b>Density:</b> dpi = pixel width / width in inches; if plausible (70–800 and axes within 35 %) the standard Android "
      "density nearest to dpi + 6 % is taken (120, 160, 213, 240, 280, 320, 360, 400, 420, 440, 480, 560, 640), minimum 160; "
      "without usable measures (virtio-gpu without EDID) from the resolution assuming a 800 dp short side; no screen: 160. "
      "Examples: 10.1\" 1200×1920 gives 240; 24\" 1080p gives 160. <b>Orientation:</b> an internal portrait panel is "
      "left alone if the kernel declares a non-Normal orientation; if it declares nothing or Normal (i915 always exposes "
      "Normal when it does not know the panel) the fallback is 90 degrees, the same sense as RIGHT_UP. "
      "<code>androidboot.chuwi.rotazione=0|90|180|270</code> forces a value; whether a given panel is 90 or 270 cannot "
      "be derived from the declared data (TOC-07), so 90 is a hypothesis that held on the reference tablet. A debuggable-build "
      "switch <code>androidboot.chuwi.mostra_tocchi=1</code> turns on <code>show_touches</code> and <code>pointer_location</code>.") + \
    h4("Touch without per-model IDC files") + \
    p("With a panel rotated at install time the touch did not rotate with the picture: a touch at the top left landed at "
      "<code>(1−y, x)</code> (TOC-16). <code>DisplayDeviceInfo</code> width and height, the viewport, window transforms and the "
      "logical display are in the <i>installed</i> orientation, while a touchscreen reports in its panel's coordinates; "
      "InputReader could compensate only the logical rotation and <code>touch.orientation</code> from an IDC file, one per "
      "model, which a vendor service cannot write (Treble data isolation). Two patches (5 files, "
      + rif("The AOSP patch catalogue") + "): in " + sysf("frameworks/native") + " the C++ <code>DisplayViewport</code> gets "
      "<code>installOrientation</code> and <code>TouchInputMapper</code> adds it to <code>touch.orientation</code> for "
      "touchscreens in DIRECT mode; in " + sysf("frameworks/base") + " <code class='sys'>DisplayViewport.java</code>, "
      "<code>DisplayDevice.populateViewportLocked</code> and the JNI fill and pass it. Association rule (TOC-17): a direct "
      "touchscreen (including USB and Bluetooth ones, which Android labels external) is bound to the <b>internal</b> display "
      "if there is one and to the external one only otherwise; a touch monitor on a machine with its own panel is assigned "
      "with <code>touch.displayId</code> or a port association. The alternative of a system service writing an IDC "
      "for every touchscreen was rejected: it needs system_ext policy, one file per device, ordering against system_server, "
      "and does nothing for hot-plugged devices.") + \
    p("<b>Windowed mode on a tablet</b> belongs here too: the internal screen is declared fit for desktop windowing by an "
      "overlay (<code>config_isDesktopModeSupported</code>, <code>config_canInternalDisplayHostDesktops</code> in "
      + c("device/desktop/") + "), the system starts full-screen and switches to windows when a full physical keyboard plus a "
      "mouse or touchpad, or an external display, appears (patch <code>desktop/0001</code>: a plain mouse also counts; in "
      "tablet mode internal devices do not count; a 1.5 s delay before going back to full screen; log tag "
      "<code>ChuwiFinestre</code>), and returns when they go. <code>androidboot.chuwi.finestre=sempre</code> forces windows. "
      "The feature <code>android.software.freeform_window_management</code> must be installed or SystemUI crash-loops "
      "(TOC-27). Below 600 dp of smallest width the desktop is not allowed; on low-RAM devices it is excluded (TOC-04, not "
      "verified on the tablet). Test: " + c("prova-finestre.sh") + ". <b>Status:</b> rotation, density and touch confirmed on the "
      "Hi10 X1; the 2-in-1 paths are tested with simulated switches only. Open: the tablet test with a Bluetooth keyboard and "
      "mouse (TOC-04).")

# ── 6.10 Keyboard ────────────────────────────────────────────────────────
S10 = p("Two separate things, both generic: Esc must mean “back”, and a tablet must show the on-screen keyboard even "
        "though the kernel always creates the PS/2 keyboard port.", lead=True) + \
    h4("Esc as Back") + \
    p("In Android 17 an Esc that the app does not handle reaches <code>InputManagerService.dispatchUnhandledKey</code>, whose "
      "first step runs <code>KeyGestureController.interceptUnhandledShortcuts</code>; its <code>KEYCODE_ESCAPE</code> case "
      "executes <code>CLOSE_ALL_DIALOGS</code> and <b>consumes</b> the event, so a key map is never consulted (TOC-14, TOC-23). "
      "Two pieces fix it: the key character maps <code>Generic.kcm</code> and <code>Virtual.kcm</code> generated from AOSP's "
      "by " + c("device/tastiera/Android.bp") + " and " + c("gen-kcm.sh") + " (<code>key ESCAPE { base: fallback BACK }</code>), and "
      "patch <code>tastiera/0001</code>, which stops that case from consuming the event. Alt+Esc (Home) and Meta+Esc (Back) are "
      "unchanged. The alternative of mapping Esc to Back in a layout file was rejected because apps would stop receiving "
      "Escape even when they handle it. Test: " + c("prova-esc.sh") + " with a test app (see " + rif("Test helper apps outside the image") + ").") + \
    h4("On-screen keyboard on tablets") + \
    p("The kernel always creates <code>AT Translated Set 2 keyboard</code> on the i8042 port, Android counts it as a physical "
      "alphabetic keyboard and hides the on-screen keyboard (LatinIME); no IDC can remove “alphabetic” without removing the "
      "characters (TOC-20). Unplugging the port removed the volume keys too, which on the Chuwi come from it (scancodes "
      "<code>ae</code> and <code>b0</code>, TOC-21). So the port stays and the keyboard is <i>reduced</i>: " + c("tastiera_scelta.c") + " "
      "(service <code>chuwi-tastiera-scelta</code>) reads <code>/sys/class/dmi/id/chassis_type</code>; 30 (tablet) and 32 "
      "(detachable) mean a tablet. It finds the input node under the serio port <code>i8042 KBD port</code> (no fixed name), "
      "opens it read-only and, with <code>EVIOCGKEYCODE_V2</code>/<code>EVIOCSKEYCODE_V2</code>, maps to <code>KEY_RESERVED</code> every scancode "
      "whose keycode is not on a whitelist: power, suspend and wake, volume and mute, microphone mute, screen and keyboard "
      "brightness, display switch, media keys, rotation lock, home and back, rfkill. The kernel removes a keycode from "
      "the device's key bitmap when no scancode uses it, and EventHub treats an internal device without the Q key as a "
      "<i>non-alphabetic</i> keyboard: the on-screen keyboard stays and the volume keys work. The service starts in "
      "<code>on init</code> and searches for 10 s, because the framework opens input devices seconds later; a keyboard that "
      "appears after the window stays complete (TOC-09). A real USB or Bluetooth keyboard hides the on-screen one, which is "
      "the intended behaviour. Fallback: <code>androidboot.chuwi.tastiera=fisica|schermo</code> overrides the firmware. "
      "Outcome properties: <code>vendor.chuwi.tastiera.tablet</code> and <code>.ridotte</code>.") + \
    h4("Convertibles") + \
    ul([
        "<b>With a tablet-mode switch</b> (<code>SW_TABLET_MODE</code>, from intel-vbtn, intel-hid, asus-wmi, ...). On other "
        "chassis types the service stays resident and polls " + sysf("/dev/input") + " every second for a device with that "
        "switch. Android alone does nothing with it (only <code>KeyboardUI</code> consumes it, TOC-22). Switch on: the serio port is detached "
        "(<code>bind_mode=manual</code>, <code>drvctl=none</code>) and the internal keyboard disappears for Android; off: <code>bind_mode=auto</code>, "
        "<code>drvctl=rescan</code> and the full keyboard returns. Property <code>vendor.chuwi.tastiera.rivoltata</code>. This is why "
        + c("device/tastiera/sepolicy/genfs_contexts") + " labels only the i8042 as <code>sysfs_chuwi_serio_i8042</code>.",
        "<b>Without a switch</b> (chassis 31, for example the Hi10 Max: detachable keyboard but a permanent i8042 port). If a "
        "touchscreen is present (an evdev node with <code>INPUT_PROP_DIRECT</code> and absolute multitouch axes) and no switch device, the "
        "keyboard is reduced at once but <b>provisionally</b>: the node stays open and the service remembers the remapped scancodes; "
        "at the first <code>MSC_SCAN</code> of a remapped scancode (a real key, which <code>atkbd</code> reports even when the "
        "keycode is reserved) the port is detached and re-attached so the full keyboard returns, and <b>that first key is lost</b>. "
        "Laptops (chassis 8, 9, 10) with a touchscreen are left alone, because their keyboard is real.",
    ]) + \
    p("<b>Limits.</b> Only keyboards on the i8042 port are handled (typical of Yoga-like convertibles); an internal keyboard on "
      "I2C-HID or USB stays as it is (the automatic windows ignore it in tablet mode but the on-screen keyboard will not "
      "appear). Test: " + c("prova-tastiera-schermo.sh") + " (QEMU with chassis 30 plus volume key and USB keyboard, 10, 31, and 31 with a "
      "multitouch screen) and " + c("prova-finestre.sh") + " for the switch. The behaviour on the real Hi10 X1 (chassis 30/32 path) "
      "was confirmed in use; the convertible paths are verified in QEMU only.")

# ── 6.11 Suspend ─────────────────────────────────────────────────────────
S11 = p("Suspend itself is AOSP's: <code>android.system.suspend</code> writes <code>mem</code> to "
        + sysf("/sys/power/state") + " when PowerManager holds no wake lock, and the power-off menu (long press, "
        "<code>config_longPressOnPowerBehavior=1</code> in the system overlay) powers off and restarts. The kernel picks "
        "the mode: s2idle when the firmware declares Low Power S0 Idle (modern Intel PCs and tablets), deep (S3) otherwise. "
        "What was missing is a small service for the machine-dependent gaps.", lead=True) + \
    table(["Gap found", "Cause", "Correction", "Code"], [
        ["Machine never suspends with Bluetooth on and no adapter", "The stack stays in <code>BLE_TURNING_ON</code> holding the "
         "<code>bluetooth_gd_timer</code> wake lock", c("chuwi-sospensione") + " turns Bluetooth off if there is no <code>hciN</code> 20 s "
         "after <code>boot_completed</code> and back on if one appears (property <code>vendor.chuwi.sospensione.bt</code> makes init run "
         "<code>cmd bluetooth_manager</code>); off with <code>chuwi.sospensione.bt=0</code>", "SOS-03"],
        ["Keyboards do not wake the machine", "<code>power/wakeup</code> is “disabled” for all but the power button", "The service enables "
         "<code>power/wakeup</code> for every input device that is a power, sleep or wake key, a lid, or a keyboard with letters, "
         "<b>and all its ancestors</b> (interface, hub, xHCI). Mouse and touch do not wake it", "SOS-06"],
        ["Realtek USB Bluetooth re-registers at every resume", "<code>btusb</code> sets <code>reset_resume</code> unless "
         "<code>device_may_wakeup()</code>: firmware reloaded, new <code>hciN</code>, the HAL died 754 times in 3.5 h", "For a "
         "<code>btusb</code> controller that is Realtek (vendor <code>0bda</code> or manufacturer containing “Realtek”) the service "
         "writes <code>enabled</code> to the USB device's <code>power/wakeup</code>; others are untouched; "
         "<code>chuwi.bt_risveglio=0</code> disables. Side effect: a Realtek Bluetooth device can wake the tablet", "BLU-16, SOS-06"],
        ["SELinux denial of <code>system_suspend</code> on wake-up statistics", "It opens the real sysfs path, which is generic "
         "<code>sysfs</code>; an <code>allow</code> does not compile (AOSP neverallow)", "<code>file_contexts</code> labels "
         "<code>/sys/devices/.*/[^/]+/wakeup[0-9]+(/.*)?</code> as <code>sysfs_wakeup</code>, which AOSP already permits; "
         "ueventd restorecons at every device", "SOS-06, SEL-23"],
        ["Repeated errors at every wake", "<code>/sys/kernel/wakeup_reasons</code> exists only in the Android common kernel; the "
         "service held fd −1 and re-read it", "Patch <code>sospensione/0001</code>: with an invalid fd return “unknown reason” and "
         "zero times. The real wake reason remains unavailable", "SOS-07"],
        ["Wi-Fi resume took 8–18 s", "WoWLAN with the 8851B firmware", "WoWLAN trigger removed from the supplicant configuration", "WIF-14, SOS-08"],
    ], "«TAB» — Suspend problems and their corrections") + \
    p("<b>Suspend mode.</b> The default criterion is <code>auto</code>: keep the kernel's choice and record the reason; "
      "<code>chuwi.sospensione=auto|deep|s2idle</code> overrides it (an unavailable mode is reported and ignored; the last "
      "parameter wins). The outcome is <code>vendor.chuwi.sospensione.modo</code> and <code>.motivo</code> "
      "(<code>auto-s0ix</code>, <code>auto-s3</code>, <code>auto-kernel</code>, <code>auto-unico</code>, <code>cmdline</code>, ...), "
      "<code>.risvegli</code> (how many wake sources were recognised) and <code>.btrisveglio</code>. The service runs as root "
      "without capabilities and its domain <code>chuwi_sospensione</code> may write only the two labelled types "
      "<code>sysfs_chuwi_sospensione</code> (<code>mem_sleep</code> and the <code>power/wakeup</code> files).") + \
    p("<b>Tests.</b> " + c("prova-host.sh") + " compiles the service with <code>-DCHUWI_PROVA</code> and runs it on a fake sysfs "
      "(S0ix, S3, forced and invalid modes; wake-ups on power button, lid, PS/2 and USB keyboards and <i>not</i> on mouse, touch "
      "or volume-only keys; Bluetooth guard cases). " + c("cicli-sospensione.sh") + " runs N cycles (20) in QEMU with SELinux "
      "enforcing: screen off, the VM really suspended, wake from the PS/2 keyboard and from <code>system_wakeup</code> in "
      "turn, then checks adb, services, crashes, screen, network and audio; reboot and shutdown from the power menu are "
      "checked on the serial console. <b>Status.</b> S3 cycles were run on the real tablets (33 cycles on the Hi10 X1 with a "
      "kernel resume of 1.9–2.8 s and screen-on in 2.9–3.7 s; 6 s2idle cycles on the Hi10 Max). Open (SOS-01, SOS-02): "
      "which mode is better on the tablet is not measured, and wake from mouse, touch, the ACPI power button and the lid was "
      "not tested; QEMU cannot forward the ACPI button or the lid to a suspended VM, and after S3 a virtio-gpu VM's screen "
      "stays frozen (a kernel driver defect, VM only: SOS-05, GRA-19; the test uses the <code>std</code> adapter).")

# ── 6.12 Battery ─────────────────────────────────────────────────────────
S12 = p("Battery and charger are read from "
        + sysf("/sys/class/power_supply") + " through a health service of ours, "
        "<code>android.hardware.health-service.chuwi</code> (" + c("hal/alimentazione/servizio/main.cpp") + "), which "
        "replaces AOSP's example (<code>overrides</code>; " + c("device/hal.mk") + " no longer lists it). It is the AOSP "
        "example with one class, <code>HealthChuwi</code>, overriding <code>UpdateHealthInfo()</code>, the extension point "
        "that cuttlefish and the car device also use. Same libraries, same <code>--charger</code> mode, same init file and "
        "same VINTF <code>IHealth/default</code>.", lead=True) + \
    ul([
        "<b>Charger inferred.</b> On the Hi10 Max the kernel exposes only <code>BAT1</code> (<code>Charging</code>) and no "
        "adapter (ACPI <code>ADP1</code> at 0, no UCSI), so Android showed no lightning bolt (BAT-07). The rule, generic, "
        "evaluated at every <code>getHealthInfo</code>: if some supply has a <code>type</code> other than <code>Battery</code> "
        "or <code>Unknown</code> and is not of <code>scope</code> <code>Device</code> (a mouse battery does not count) "
        "the kernel decides as before; with no adapter and the battery <code>CHARGING</code> set <code>chargerAcOnline</code>; "
        "<code>FULL</code> keeps it only if it was already connected; otherwise no correction.",
        "<b>Trace.</b> <code>vendor.chuwi.health.alimentatore</code> is <code>vero</code>, <code>dedotto</code> or "
        "<code>nessuno</code>, plus a log line on the first inference. Confirmed on the Hi10 Max (the bolt appears).",
        "<b>Labels.</b> In enforcing the health HAL could not even read <code>type</code> of the supplies, because AOSP asks "
        "vendors to label every file it reads as <code>sysfs_batteryinfo</code> and paths differ per machine (BAT-08). The fix "
        "is one generic line in <code>file_contexts</code>, <code>/sys/devices/.*/power_supply(/.*)?</code>, applied by "
        "ueventd's recursive restorecon at coldboot and at each new device.",
        "<b>Keys.</b> No <code>.kl</code> or <code>.idc</code> is added: EventHub classifies the Chuwi's devices (two Power "
        "Buttons, Sleep Button, Intel HID events, Lid Switch, Video Bus, PS/2 keyboard) as keyboards and AOSP's "
        "<code>Generic.kl</code> maps power, sleep, wake and the volume keys. A per-name mapping would only bind the system "
        "to names. The long press of power opens the shutdown menu (BAT-10).",
        "<b>Without a battery</b> (VMs, desktops) <code>healthd</code> logs <code>No battery devices found</code>, "
        "<code>dumpsys battery</code> says <code>present: false</code> and the framework treats the device as powered: correct "
        "(BAT-05). Without any health HAL <code>system_server</code> dies (BAT-09), which is why the service exists in every image.",
    ]) + \
    p("<b>Limits and open points.</b> Supplies and batteries are looked up once at service start in AOSP's example; an adapter "
      "that appears later (late USB-C/UCSI) is seen only after a service restart (BAT-02, to verify on the tablet). "
      "A <code>Not charging</code> state with the cable attached gives no bolt, as before; only <code>chargerAcOnline</code> is "
      "corrected. The power key might arrive twice (ACPI and intel-hid) and flicker the screen (BAT-04, to verify). The "
      "battery gauge may need calibration (BAT-03). <b>Test:</b> " + c("prova-alimentazione.sh") + " with the kernel's "
      "<code>test_power</code> module (<code>CONFIG_TEST_POWER=m</code>): no battery; AC and battery changes reaching "
      "<code>dumpsys battery</code> within 10 s; battery without adapter with the supplies hidden by a tmpfs; and keys sent "
      "from the QEMU monitor and from uinput devices named like the tablet's (<code>ALIMENTAZIONE: SI/NO</code>).")

# ── 6.13 USB storage ─────────────────────────────────────────────────────
S13 = p("There is no USB HAL of ours: USB sticks and disks are managed by <code>vold</code> and shown by the file manager, "
        "and USB keyboards and mice reach EventHub through the kernel's xHCI and <code>usbhid</code>. The folder "
        + c("hal/usb/") + " holds the test and the explanation of the pieces that live elsewhere.", lead=True) + \
    table(["Piece", "Where", "Why"], [
        ["<code>voldmanaged=usb:auto</code> entry", c("device/fstab.chuwiandroid"), "Without it <code>vold</code> knows no removable disk and "
         "<code>sm list-disks</code> is empty (LIV-18). The pattern <code>/devices/*/usb*/*/block/sd*</code> matches any USB "
         "controller, hub or UAS; NVMe, SATA, eMMC and SD on MMC are not matched"],
        ["exFAT built into the kernel", c("kernel/android.config"), "<code>vold</code> offers exFAT only if <code>exfat</code> is in "
         "<code>/proc/filesystems</code>; as a module it would not appear (no <code>request_module</code> on Android, KER-24)"],
        ["FAT default charset <code>utf8</code>", c("kernel/android.config"), "The base had <code>ascii</code>, a module that cannot be "
         "loaded on demand: every FAT mount failed (KER-23)"],
    ], "«TAB» — What makes USB sticks work") + \
    p("<b>How the user sees it</b> (AOSP's design): a public, non-adoptable volume stays mounted only in the raw view "
      + sysf("/mnt/media_rw/<uuid>") + " and is used through <code>DocumentsUI</code> and the external storage provider; other "
      "apps do not see " + sysf("/storage/<uuid>") + " (LIV-10). <b>Limits:</b> NTFS, ext4 and F2FS external media are not "
      "mountable (LIV-08); the microSD slot on the MMC bus is not covered because the internal eMMC sits on the same bus and a "
      "generic <code>mmc*</code> pattern would capture it; the boot stick itself appears in <code>sm list-disks</code> with no "
      "volume (LIV-09). <b>Test:</b> " + c("prova-usb.sh") + " attaches FAT32 and exFAT media at boot and hot (monitor "
      "<code>device_add usb-storage</code>), mounts, copies 8 MiB with matching sha256 after <code>drop_caches</code>, ejects, "
      "pulls without ejecting and checks <code>fsck</code> from the host, then hot-plugs a USB keyboard and mouse and checks "
      "that power from the USB keyboard toggles the screen (<code>USB: SI/NO</code>).")

# ── 6.14 init_dev_config ─────────────────────────────────────────────────
S14 = p(c("chuwi_init_dev_config") + " is the vendor binary that init runs in early-init (<code>exec_start init_dev_config</code>, "
        "before <code>apexd-bootstrap</code>) through <code>ro.vendor.init_dev_config.path</code>, as user <code>system</code> in domain "
        + c("init_dev_config") + ". It reads the identity of the machine (DMI, ACPI ids, PCI) when no driver exists yet and publishes "
        "read-only properties <code>ro.vendor.chuwi.hw.*</code>. It exists for the few decisions that depend on <i>who the machine "
        "is</i> and cannot wait for a driver.", lead=True) + \
    table(["Property", "Meaning"], [
        ["<code>.dmi.sys_vendor</code>, <code>.product</code>, <code>.board</code>, <code>.board_version</code>", "The DMI fields (<code>n/d</code> if absent)"],
        ["<code>.acpi.count</code>, <code>.pci.count</code>", "Number of devices in <code>/sys/bus/acpi/devices</code> and <code>/sys/bus/pci/devices</code>"],
        ["<code>.sku</code>", "SKU chosen from the DMI (a trial: <code>hi10max-v2</code> or <code>generico</code>); the "
         "<code>vendor_init</code> bridge in " + c("chuwi-init-dev-config.rc") + " copies it to <code>ro.boot.product.vendor.sku</code>, "
         "which AOSP forbids setting directly (SEL-36)"],
        ["<code>.rotazione.fonte</code>, <code>.rotazione.id</code>, <code>.rotazione.auto</code>", "<code>hwdb</code> if an ACPI device has a valid "
         "<code>ACCEL_MOUNT_MATRIX</code> for this DMI, the modalias of that device, and <code>1</code> if verified: the condition of the "
         "overlay that switches automatic rotation on"],
        ["<code>.ms</code>, <code>.stato</code>", "Duration; <code>ok</code> or <code>parziale</code>. <b>Absent = interrupted</b>"],
    ], "«TAB» — Properties published by init_dev_config") + \
    ul([
        "<b>Slowness protection.</b> <code>init</code> has no timeout for <code>exec_start</code>, so the binary never waits or "
        "loops: it checks time between steps (500 ms; beyond it <code>stato=parziale</code>) and an <code>ITIMER_REAL</code> "
        "timer of 700 ms kills it if anything blocks. It always exits 0. <code>stato</code> is the <i>last</i> property written, so "
        "its absence means “recognition interrupted”.",
        "<b>The rotation comparison is the sensors HAL's:</b> same <code>Hwdb</code> and <code>Matrice</code> classes (library "
        + c("libchuwisensorilogica") + "), same tables, same key, with the ACPI device's modalias because the IIO device may not exist yet. "
        "Limits: the firmware's own matrix (ROTM, kernel <code>mount_matrix</code>) is visible only once the driver is loaded, and "
        "HID sensors are not searched.",
        "<b>Policy.</b> The properties are <code>vendor_public_prop</code> and must be readable by <code>system_server</code>, "
        "<code>zygote</code> and <code>shell</code>, otherwise the package manager silently skips the overlay that depends on them (SEL-37).",
        "<b>Development builds only</b> (<code>CHUWI_SVILUPPO</code>, debuggable): test scenarios via <code>androidboot.chuwi.initdev=fallisci|crash|lento|blocca</code> and a "
        "fake ACPI id <code>androidboot.chuwi.initdev.acpi=&lt;ID&gt;</code>. In <code>user</code> builds neither the code nor the "
        "SELinux rule exist.",
    ]) + \
    p("The decision behind this binary (project decisions D1 to D6, December 2026): <i>init_dev_config</i> for what depends on the "
      "machine's identity, plus “choice” services for what comes from drivers, and no library of ours; hwdb before the "
      "kernel for the mount matrix; automatic rotation on only with a verified source; the audio card resolved inside the HAL; camera "
      "functions declared fixed; a QEMU test of the reduced i8042 keyboard. <b>Test:</b> " + c("prova-init-dev-config.sh") + " "
      "(a simulated Hi10 Max by <code>-smbios</code> gives <code>hi10max-v2</code>, none gives <code>generico</code>; failing, "
      "crashing and hanging scenarios; start at 0.7 s taking 1 ms). Open: reading the SKU from libvintf, and a real APEX "
      "selection (COM-01 is an analysis card, still open).")

# ── 6.15 Summary ─────────────────────────────────────────────────────────
S15 = p("A one-page picture of what is confirmed on real hardware and what rests on simulation, from "
        + c("PROBLEMI.md") + " as of version 1.0. “Tablets” means the Chuwi Hi10 X1 and a Hi10 Max.", lead=True) + \
    table(["Area", "Confirmed on tablets", "Verified only in QEMU or on source", "Known open or limited"], [
        ["Audio", "Speakers, internal microphone, wired headset (AUD-01), USB earphones (AUD-22), levels", "Card choice with odd layouts, "
         "hot USB, simulated jack", "SOF DSP laptops (AUD-03); Bluetooth headset microphone (BLU-01, BLU-03)"],
        ["Wi-Fi", "Intel AX101 (after WIF-01), Realtek 8851BE (WIF-13), resume without WoWLAN (WIF-14)", "Two APs with <code>mac80211_hwsim</code>",
         "Long stability measurement not formalised (WIF-01); firmware errors of 8851BE watched (WIF-15)"],
        ["Bluetooth", "Mouse and keyboard on the Hi10 X1, no re-registration loop on the Hi10 Max (BLU-16)", "Root-canal simulated controller",
         "Several adapters, unconfigured controllers, LE Audio impossible with AX201 (BLU-05, BLU-07)"],
        ["Sensors", "Rotation on both tablets (SEN-03, SEN-04)", "Fake sysfs and simulated accelerometer", "Intel sensor hub (SEN-01)"],
        ["Cameras", "Both cameras, preview and JPEG, suspend (FOT-23 to FOT-28)", "<code>vimc</code> virtual camera", "Rear orientation (FOT-01), "
         "enumeration timing (FOT-03), image quality (FOT-09)"],
        ["USB webcams", "—", "Fake V4L2 module, fake sysfs trees", "Real <code>uvcvideo</code>, hubs, USB 3 (FOT-12)"],
        ["Display and touch", "Density, orientation, touch rotation (TOC-15, TOC-16)", "2-in-1 switches, windows", "Bluetooth keyboard and mouse windowing (TOC-04)"],
        ["Keyboard", "Reduced keyboard and volume keys on the Hi10 X1 (TOC-20, TOC-21)", "Convertible paths", "Non-i8042 internal keyboards"],
        ["Suspend", "S3 cycles, Wi-Fi resume, Bluetooth resume", "s2idle mode, wake sources on a fake sysfs", "Mode choice not measured (SOS-01); wake from lid and mouse (SOS-02)"],
        ["Battery", "Charging bolt on the Hi10 Max (BAT-07)", "<code>test_power</code> module", "Late adapter (BAT-02), double power key (BAT-04)"],
        ["USB storage", "—", "FAT32 and exFAT media in QEMU", "NTFS, ext4, microSD (LIV-08)"],
    ], "«TAB» — Hardware status at version 1.0") + \
    warn("An area marked “only in QEMU” was exercised against simulated devices that share the kernel driver family; it "
         "is not a promise for every machine. The general advice for another device is in " + rif("Porting to other devices")
         + ", and the cards that explain each limit are in " + rif("The problem catalogue") + ".", "No hardware matrix.")

CHAPTER = ("Hardware support", [
    ("How a hardware area is packaged", S1),
    ("Audio: card choice, mixer, microphone, jack and USB", S2),
    ("Wi-Fi without vendor code", S3),
    ("Bluetooth HAL over the HCI user channel", S4),
    ("Sensors and automatic rotation", S5),
    ("Integrated cameras: libcamera and the camera HAL", S6),
    ("libcamera patches", S7),
    ("USB webcams and camera feature flags", S8),
    ("Display density, panel orientation and touch", S9),
    ("Keyboard: Esc, on-screen keyboard and convertibles", S10),
    ("Suspend, wake-up sources and shutdown", S11),
    ("Battery, charger and power keys", S12),
    ("USB storage and hot-plugged input", S13),
    ("Boot-time hardware recognition (init_dev_config)", S14),
    ("Hardware status at a glance", S15),
])
