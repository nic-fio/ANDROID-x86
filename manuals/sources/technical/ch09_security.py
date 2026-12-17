"""Chapter 9 — Security and SELinux.

What it covers: the security posture of AOSP Live (what is protected, what is not, and why); SELinux in enforcing
mode and how our policy is laid out; the domains we add; the rules that AOSP's own policy needed; how sysfs is
labelled; the denials that are accepted on purpose; adb and the three image variants; what the delivery image
closes; the absence of Google services and the package check; and the open security items.

Sources (repository): device/sepolicy/, device/sepolicy-system-ext/, device/sepolicy-kernel-aosp/, device/live/sepolicy/,
the sepolicy/ folder of each component under hal/, app/, grafica/ and device/tastiera/, live/diagnosi/sepolicy/,
device/raccolta.mk, device/chuwiandroid_x86_64.mk, device/init.chuwiandroid.rc, device/pacchetti/, script/prove/controllo-pacchetti.sh,
analisi/selinux-6.1.md, analisi/difetti-di-terzi.md, PROBLEMI.md (SEL and SIC cards, APP-01, LIV-26).
"""
from build import arrow, box, c, fig, flow, h4, note, p, rif, sysf, table, term, text, tip, ul, warn, zone

# ── 9.1 Security posture ─────────────────────────────────────────────────
S1 = p("AOSP Live is a general-purpose Android that boots from a stick on machines the project did not choose. Its security "
       "posture is the one of an <b>AOSP <code>userdebug</code> build with SELinux enforcing</b>, with a few additions that this "
       "chapter lists. It is not hardened like a production phone image, and the manual says which differences are known.",
       lead=True) + \
    table(["Area", "State in version 1.0", "Where it is explained"], [
        ["Mandatory access control", "SELinux <b>enforcing</b> in every variant, since 29 November 2026; none of our <code>.te</code> files has a <code>permissive</code> line",
         rif("SELinux policy layout")],
        ["Our own services", "One domain per service, minimal rules; labels for sysfs nodes instead of broad permissions", rif("Our SELinux domains")],
        ["adb", "Network adb in development builds only; friends and delivery images: USB adb with authorisation", rif("adb and the three image variants")],
        ["Packages", "Only approved packages; no Google services, no proprietary components without a decision", rif("No Google services and the package check")],
        ["Signing", "AOSP's public test keys sign the image and the packages that are re-signed (VLC, WebView): <b>known weakness</b>", rif("Open security items")],
        ["Hardware-backed keys", "None: software KeyMint and gatekeeper only; ClearKey DRM only, no Widevine", rif("Open security items")],
        ["Verified boot and encryption", "Not documented as working in the project's sources: no data encryption in the live system, and encryption of installed data is deferred", rif("Open security items")],
    ], "«TAB» — Security posture of the 1.0 image at a glance") + \
    warn("version 1.0 is meant for tablets and PCs that belong to the person using them and for testers. It must not be treated as a hardened "
         "image: a person with physical access to the stick or with an unlocked screen has the same power as with any <code>userdebug</code> AOSP.",
         "Intended use.")

# ── 9.2 SELinux layout ───────────────────────────────────────────────────
S2 = p("SELinux is in <b>enforcing</b> mode as the default. The project's rule is that every denial is understood: either a rule or a "
       "label is added with a stated reason, or the denial is accepted on purpose and written in the register. There is no global "
       "<code>permissive</code> and no “allow everything” rule.", lead=True) + \
    fig(
        zone(10, 40, 270, 150, "AOSP policy")
        + box(30, 70, 230, 40, "platform + vendor + system_ext", "from the source tree", "dark")
        + box(30, 124, 230, 40, "neverallow rules", "cannot be overridden", "grey")
        + zone(310, 40, 290, 150, "Our additions (vendor)")
        + box(330, 70, 250, 40, "components: sepolicy/ in each", "one .te per service, labels", "blue")
        + box(330, 124, 250, 40, "device/sepolicy/", "shared types and rules", "navy")
        + zone(630, 40, 260, 150, "system_ext private")
        + box(650, 70, 220, 40, "rules on AOSP private types", "platform_app, storaged, ...", "amber")
        + box(650, 124, 220, 40, "chuwi_installa, diagnostica", "coredomain services", "amber")
        + arrow(282, 90, 308, 90) + arrow(602, 90, 628, 90),
        900, 210, "«FIG» — Where the policy sources live and how they combine") + \
    h4("Layout") + \
    table(["Place", "Contents", "Who collects it"], [
        [c("device/sepolicy/"), "Rules and types shared by several components: <code>sysfs.te</code> (types of sysfs nodes), <code>modprobe.te</code>, "
         "<code>kernel.te</code>, <code>init.te</code>, <code>shell.te</code>, <code>security.te</code> (software keystore services)", "<code>device/chuwiandroid_x86_64.mk</code>"],
        [c("sepolicy/") + " in a component", "Its own domain and labels: <code>*.te</code>, <code>file_contexts</code>, <code>genfs_contexts</code>, "
         "<code>property_contexts</code>, <code>service_contexts</code>, <code>vendor_init.te</code>", c("device/raccolta.mk") + " (every present component, alphabetical)"],
        [c("device/sepolicy-system-ext/private/"), "Rules whose subject is a type that AOSP keeps private to the platform (<code>platform_app</code>, "
         "<code>storaged</code>, <code>system_suspend</code>)", "<code>SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS</code>"],
        [c("app/installa/sepolicy-system-ext/") + ", " + c("app/diagnostica/sepolicy-system-ext/"), "Domains of apps' helper services that run in the "
         "platform side", "the same variable"],
        [c("device/sepolicy-kernel-aosp/"), "Rules for AOSP's ready-made kernel path (<code>dlkm_loader</code>, provisional, as in the emulator's policy)", "board fragment"],
        [c("device/live/sepolicy/"), "Rules for the live system (userdata placeholder link, mount points of the live ramdisk)", "device fragment"],
    ], "«TAB» — Policy sources") + \
    ul([
        "<b>A component that is excluded takes its policy with it.</b> Types that several components use (sysfs labels) are declared in "
        + c("device/sepolicy/sysfs.te") + ", not in the component that creates them, so excluding a component never leaves a rule that names "
        "a type nobody declares.",
        "<b>Neverallow rules are respected.</b> A rule that would break one of AOSP's <code>neverallow</code> lines does not compile; the answer is "
        "never to remove the neverallow but to change the rule: for example the vendor services must not give platform domains vendor properties, "
        "so what they publish for the framework is a <b>system</b> property (<code>sys.chuwi.*</code>, of type <code>system_restricted_prop</code> "
        "or <code>system_internal_prop</code>).",
        "<b>Properties are labelled.</b> Every property of ours has a <code>property_contexts</code> entry; the ones the framework reads "
        "(<code>ro.vendor.chuwi.hw.*</code>, SEL-37) are <code>vendor_public_prop</code>, and the vendor-to-system hand-over is done by a small "
        "<code>vendor_init</code> bridge in the rc file (SEL-36).",
        "<b>Review.</b> The review of the whole policy (gate 6.1, December 2026) found rules that were too wide, which are listed in "
        + c("analisi/selinux-6.1.md") + " in categories A to H; the 6-A work merged the corrections and the card is SEL-01. "
        "The analysis file is older than the merge and partly out of date.",
    ])

# ── 9.3 Domains ──────────────────────────────────────────────────────────
S3 = p("Each of our services runs in a domain of its own with only the rules it needs. The table gives the domain, what it may do, the "
       "file that defines it and where the service is described.", lead=True) + \
    table(["Domain", "Service", "May touch (summary)", "Policy file"], [
        ["<code>chuwi_audio_volumi</code>", "mixer levels", "Sound device nodes, its own property", c("hal/audio/sepolicy/chuwi_audio_volumi.te")],
        ["<code>chuwi_gpu_scelta</code>", "choice of the graphics card", "DRM nodes and the PCI sysfs it reads; no <code>relabelfrom</code> on sysfs",
         c("grafica/sepolicy/chuwi_gpu_scelta.te")],
        ["<code>chuwi_schermo_scelta</code>", "density and orientation", "DRM connector properties; its outcome properties", c("hal/schermo/sepolicy/chuwi_schermo_scelta.te")],
        ["<code>chuwi_tastiera_scelta</code>", "reduced keyboard, convertibles", "The i8042 sysfs folder (type <code>sysfs_chuwi_serio_i8042</code>), input nodes",
         c("device/tastiera/sepolicy/chuwi_tastiera_scelta.te")],
        ["<code>chuwi_sospensione</code>", "suspend preparation", "<code>mem_sleep</code> and <code>power/wakeup</code> files (own types)", c("hal/sospensione/sepolicy/chuwi_sospensione.te")],
        ["<code>chuwi_camere_funzioni</code>", "camera detection", "Read-only on USB sysfs and, by a justified broad rule, on generic sysfs (ACPI and video4linux nodes have no type of their own)", c("hal/fotocamera/sepolicy/chuwi_camere_funzioni.te")],
        ["<code>hal_camera_libcamera</code>", "camera provider", "Camera nodes, media nodes, gralloc; no catch-all rule", c("hal/fotocamera/sepolicy/hal_camera_libcamera.te")],
        ["<code>libcamera_cam</code>", "test command-line tool", "Same device nodes, debug builds", c("hal/libcamera/sepolicy/libcamera_cam.te")],
        ["<code>hal_sensors_default</code> (extended)", "sensors HAL", "IIO sysfs (own types), DRM node for the panel orientation", c("hal/sensori/sepolicy/hal_sensors_chuwi.te")],
        ["<code>hal_health_default</code> (extended)", "health HAL", "Power supply sysfs (type <code>sysfs_batteryinfo</code>)", c("hal/alimentazione/sepolicy/hal_health_chuwi.te")],
        ["<code>init_dev_config</code>", "hardware recognition", "DMI, ACPI and PCI sysfs (read), its properties", c("hal/riconoscimento/sepolicy/init_dev_config_chuwi.te")],
        ["<code>chuwi_installa</code>", "installer bridge and engine", "Whole-disk block nodes and the stick; nothing else", c("app/installa/sepolicy-system-ext/private/chuwi_installa.te")],
        ["<code>dlkm_loader</code>", "AOSP's module loader for virtual machines", "Module loading from <code>/vendor</code>; provisional", c("device/sepolicy-kernel-aosp/dlkm_loader.te")],
        ["<code>su</code> (permissive in userdebug)", "<code>chuwi_nera</code>, diagnostics collector, live diagnosis channel", "everything in a development image", c("app/scatola-nera/sepolicy/chuwi_nera.te")],
    ], "«TAB» — The domains that our services use") + \
    ul([
        "<b>The services that run as root</b> do it for a reason written in the policy: the suspend service writes to sysfs files owned by root, the "
        "installer engine opens block devices, the init-time recognition reads sysfs before any driver exists. None has capabilities beyond what "
        "its function needs, and the installer has none at all (an empty capability set).",
        "<b>Domain <code>su</code>.</b> The black box, the diagnostics collector and the live diagnosis channel (" + c("live/diagnosi/sepolicy/chuwi_diag.te") + ") "
        "run in AOSP's <code>su</code> domain, which exists only in <code>userdebug</code> and <code>eng</code> builds and is permissive and exempt "
        "from the neverallow lines. That is why they need no rules, why they cannot be in a <code>user</code> build, and why the delivery "
        "image excludes them entirely (SEL-07, SEL-11).",
        "<b>The extended AOSP domains</b> (<code>hal_sensors_default</code>, <code>hal_health_default</code>, <code>hal_camera_default</code>, "
        + "<code>hal_audio_default</code>) get only the rules for the nodes our versions read; the audio extension also lets the HAL read "
        + sysf("/proc/asound") + ".",
    ])

# ── 9.4 AOSP-type rules ──────────────────────────────────────────────────
S4 = p("A few denials come from AOSP's own components and are corrected with a rule on a type AOSP keeps private. Those rules go "
       "in the system_ext private policy, which is the one place a product may legitimately extend private types.", lead=True) + \
    table(["Subject", "Rule", "Why", "Card"], [
        [c("platform_app.te"), "<code>get_prop(platform_app, bluetooth_lea_prop)</code>", "SystemUI reads the LE Audio switch property at every start; "
         "AOSP's policy lacks the rule", "SEL-01, third-party defect 10"],
        [c("storaged.te"), "<code>allow storaged sysfs_devices_block:file r_file_perms</code>", "Disk statistics: AOSP gives no rule for the true path under the device", "SEL-01"],
        [c("system_suspend.te"), "none (a <code>dontaudit</code> was removed)", "The wake-up statistics files now carry <code>sysfs_wakeup</code>, which AOSP already permits", "SOS-06, SEL-23"],
        [c("device/sepolicy/modprobe.te"), "<code>vendor_modprobe</code> key rules, once", "modprobe writes its kernel keyring; the denial shows at every module load", "third-party defect 11"],
        [c("device/sepolicy/security.te"), "<code>hal_client_domain(keystore, hal_gatekeeper)</code>; <code>get_prop(hal_keymint_default, serialno_prop)</code>",
         "The software gatekeeper registers a shared-secret service name AOSP does not know; as in the emulator's own policy", "none"],
    ], "«TAB» — Rules on AOSP types, kept in the system_ext private policy") + \
    p("The <b>vendor-versus-system</b> boundary is the main source of difficulty: a vendor service may not set a system property and a "
      "platform domain may not read a vendor property. Three solutions are used: the service writes a <code>vendor.*</code> property that only it and the "
      "tests read (outcome trace); a <code>vendor_init</code> bridge in the rc file copies a value from a vendor property to a system property "
      "(SKU, SEL-36); and a system-side service in <code>system_ext</code> publishes <code>sys.chuwi.*</code> properties (installer and diagnostics, "
      "SEL-31).")

# ── 9.5 sysfs labelling ──────────────────────────────────────────────────
S5 = p("Many hardware nodes live in sysfs and are labelled as generic <code>sysfs</code>, which no service should read. Rather than "
       "giving a domain a broad permission on that generic type, the project gives the exact nodes their own type and lets the service read only "
       "that type. The labels are applied by <code>ueventd</code> through <code>restorecon</code> when a device is added, "
       "so they work for hardware that is plugged in later too.", lead=True) + \
    table(["Type", "Nodes", "Used by", "Declared in"], [
        ["<code>sysfs_chuwi_iio</code>", "IIO device attributes", "sensors HAL", c("hal/sensori/sepolicy/")],
        ["<code>sysfs_chuwi_dmi</code>", "<code>/sys/class/dmi/id/*</code>", "recognition, keyboard choice", c("hal/riconoscimento/sepolicy/")],
        ["<code>sysfs_chuwi_modalias</code>", "ACPI and PCI modalias", "recognition", c("hal/riconoscimento/sepolicy/")],
        ["<code>sysfs_chuwi_ksm</code>", "<code>/sys/kernel/mm/ksm/*</code>", "<code>system_server</code> (SEL-46)", c("device/sepolicy/")],
        ["<code>sysfs_chuwi_hid_country</code>", "<code>country</code> of HID devices", "<code>system_server</code> (InputReader)", c("device/sepolicy/sysfs.te")],
        ["<code>sysfs_chuwi_serio_i8042</code>", "the i8042 serio folder", "keyboard choice, suspend", c("device/sepolicy/sysfs.te")],
        ["<code>sysfs_wakeup</code>", "wake-up source statistics", "<code>system_suspend</code>, suspend service", "AOSP type; rule in <code>file_contexts</code>"],
        ["<code>sysfs_batteryinfo</code>", "<code>/sys/devices/.*/power_supply/*</code>", "health HAL", "AOSP type; rule in <code>file_contexts</code>"],
        ["<code>sysfs_devices_block</code>", "block device attributes behind <code>/sys/block</code>", "<code>storaged</code>", c("device/sepolicy/")],
        ["<code>chuwi_installa_disco_device</code>", "whole-disk block nodes", "installer", c("app/installa/sepolicy-system-ext/")],
    ], "«TAB» — Labels given to sysfs and device nodes") + \
    tip("to find the label of a node on a running development image: <code>ls -Z</code> on the node, and <code>dmesg | grep avc</code> to see what "
        "was denied. Before widening a rule, ask whether the node can have its own label.", "Debugging a denial.")

# ── 9.6 Accepted denials ─────────────────────────────────────────────────
S6 = p("Not every denial is corrected. A few are accepted on purpose, because the only alternatives are to widen a rule too far "
       "or to patch AOSP for something harmless. They are written down so nobody has to rediscover them.", lead=True) + \
    table(["Denial", "Source", "Why it is accepted", "Card"], [
        ["100 to 200 <code>untrusted_app</code> denials per start", "Firefox reads DMI, <code>/proc/version</code>, cgroups, a netlink socket", "Opening those files to "
         "every app would break isolation; no feature is lost", "SEL-42"],
        ["<code>system_server</code> reads <code>country</code> of a hot-plugged HID device before it is labelled", "ueventd and InputReader race", "Harmless: the "
         "default keyboard layout is used", "SEL-47"],
        ["<code>modprobe</code> asks <code>sys_admin</code> once when no graphics card is found", "kmod", "No module is missing; AOSP does not grant the capability", "SEL-01"],
        ["Hundreds of lines at start from the <code>su</code> domain", "services of development images", "Permissive by design", "SEL-07, SEL-11"],
        ["Remaining one-off denials in the camera step of the review", "provider and tools", "Not yet closed in the 6.1 review", "SEL-01 (open)"],
    ], "«TAB» — Denials accepted on purpose") + \
    p("<b>How a denial is judged.</b> A denial that shows on every start is read in the log with the target type; if the node can have its own label "
      "that is done (the preferred answer); if AOSP's own domain misses a rule, a rule is added in the system_ext private policy with a comment that says "
      "which AOSP component asks and why; if neither fits, the denial is accepted and written here and in " + c("analisi/difetti-di-terzi.md") + ".")

# ── 9.7 adb and variants ─────────────────────────────────────────────────
S7 = p("adb is the main way into a running system, and what it allows is the main difference between the variants. All three are "
       "<code>userdebug</code> builds, so <code>adbd</code> can run as root once adb is allowed; what changes is who may connect.", lead=True) + \
    table(["", "Development", "Friends", "Delivery (version 1.0)"], [
        ["<code>ro.adb.secure</code>", "0", "1", "1"],
        ["adb over USB", "yes, no key check", "yes, after the user accepts the computer's key", "same as friends"],
        ["adb over the network (TCP 5555)", "yes: init opens the port when <code>ro.debuggable=1</code> and <code>ro.adb.secure=0</code>", "no", "no"],
        ["Black box", "on, with Segnalibro tile", "on, invisible", "excluded"],
        ["Diagnostics app", "yes", "excluded", "excluded"],
        ["Live diagnosis channel", "yes", "yes", "excluded"],
        ["Test video clip", "yes", "no", "no"],
        ["Partitions <code>chuwi-log</code> and <code>chuwi-rapporti</code>", "both", "<code>chuwi-log</code> only", "none"],
    ], "«TAB» — adb and the diagnostic tools in the three variants") + \
    p("The rule that opens adb on the network is a single line in " + c("device/init.chuwiandroid.rc") + ", conditional on the two "
      "properties above. AOSP's generic system image sets <code>ro.adb.secure=0</code> in its system_ext properties; the friends and delivery "
      "variants set <code>ro.adb.secure=1</code> in the <code>product</code> properties, which are read last and win (" + c("device/chuwiandroid_x86_64.mk")
      + "). A development image therefore has an unauthenticated adb on the local network: it is a bench tool, never to be put "
      "on a shared network (SIC-03).") + \
    p("<b>Testing without adb.</b> The delivery image closes adb, so its boot test uses the serial console: " + c("live/prove/prova-live-seriale.sh") + " "
      "(<code>LIVE SERIALE: SI/NO</code>), with <code>--amici</code> for the friends variant; the whole chain is checked with " + c("script/prove/controllo-pacchetti.sh")
      + " (<code>PACCHETTI: SI/NO</code>).")

# ── 9.8 What delivery closes ─────────────────────────────────────────────
S8 = p("The delivery image of version 1.0 is built to be handed to people who are not developers. The table lists what is closed or "
       "absent compared with the development image, and why each item matters for security or for privacy.", lead=True) + \
    fig(
        box(20, 60, 190, 56, "Development image", "all tools, adb on network", "dark")
        + box(255, 36, 200, 44, "Friends: adb with key", "no network adb, no Diagnostics", "navy")
        + box(255, 100, 200, 44, "Friends: black box hidden", "kept for support", "navy")
        + box(500, 60, 200, 56, "Delivery", "friends + components removed", "green")
        + box(745, 36, 135, 44, "No black box", "no chuwi-log", "amber")
        + box(745, 100, 135, 44, "No diagnosis", "no RAPPORTI", "amber")
        + arrow(212, 80, 253, 58) + arrow(212, 96, 253, 120)
        + arrow(457, 58, 498, 80) + arrow(457, 122, 498, 100)
        + arrow(702, 80, 743, 58) + arrow(702, 96, 743, 120),
        900, 190, "«FIG» — From the development image to the delivery image: what is progressively removed") + \
    table(["Closed or removed", "How", "Effect"], [
        ["Network adb", "<code>ro.adb.secure=1</code>", "No remote shell on any network; the rule that opens port 5555 never fires"],
        ["Unauthenticated adb over USB", "same property", "The user must accept the computer's key on the screen"],
        ["Diagnostics app and collector", "<code>diagnostica</code> excluded as a component", "No code that gathers hardware data into a report; no <code>RAPPORTI</code> partition; no property that the app can set"],
        ["Black box and its Segnalibro tile", "<code>scatola-nera</code> excluded", "No continuous recording of kernel log, logcat and Wi-Fi events; no <code>chuwi-log</code> partition; no related policy"],
        ["Live diagnosis channel", "<code>diagnosi</code> excluded", "No debug service in the <code>su</code> domain on the stick"],
        ["Test video clip", "VLC fragment skips it", "Nothing to ship that is not needed"],
    ], "«TAB» — What the delivery image closes") + \
    note("because components are excluded whole, the policy and init rules of an excluded component are not compiled either: there is no dormant "
         "code and no unused SELinux type in the delivery image. The remaining <code>userdebug</code> properties (the build can still enable adb as root "
         "if a user sets the properties by other means with physical access) are the reason the tool is not called hardened.",
         "Excluded means absent.")

# ── 9.9 No Google ────────────────────────────────────────────────────────
S9 = p("The project's rule is <b>no Google services and no proprietary component without an explicit decision</b>. It is enforced by a check, not by "
       "good will: the built image is inspected package by package.", lead=True) + \
    ul([
        "<b>The list.</b> " + c("device/pacchetti/elenco-approvato.txt") + " is the list of packages the product may contain (approved on 29 November 2026). "
        + c("ELENCO.md") + " explains every entry. The list grows only by an explicit change of the file.",
        "<b>The check.</b> " + c("script/prove/controllo-pacchetti.sh") + " takes a product folder, reads the installed-file lists, the APKs (with <code>aapt2</code>) "
        "and the build's compliance database, and flags five criteria: <code>GOOGLE</code> (a package or APEX starting with <code>com.google.</code> and "
        "similar names), <code>PROPRIETARIO</code> (vendor prefixes such as <code>com.qualcomm.</code> or <code>com.samsung.</code>), "
        "<code>SENZA-SORGENTE</code> (an installed module with no source), <code>FIRMWARE</code> (binary blobs in a <code>firmware</code> folder, "
        "which must be on the approved list) and <code>LICENZA</code> (a module with a proprietary licence recorded by the build). "
        "The last line is <code>PACCHETTI: SI</code> or <code>NO</code>, and the check is part of the collaudo and of the preparation of every image.",
        "<b>The base.</b> The product inherits no monolithic AOSP product, only the media core layers, so apps AOSP bundles for phones "
        "(Play-adjacent services, telephony apps) are simply not there; the list is built by adding.",
        "<b>External components are explicit.</b> Firefox and VLC are official packages recorded with source and version; the WebView is built from "
        "Chromium sources by the project; Wi-Fi, Bluetooth, graphics and camera firmware are firmware blobs loaded by the kernel and are not "
        "Android packages (" + rif("The kernel") + ").",
        "<b>No tracking by design.</b> There is no analytics client; the black box and the diagnostics app write to the stick, never to the network; "
        "and the empty “System updates” row was removed from Settings (" + rif("The AOSP patch catalogue") + ").",
    ])

# ── 9.10 Open items ──────────────────────────────────────────────────────
S10 = p("This section lists what is known to be weak or unfinished in the security area at the end of version 1.0. It is the list "
        "to read before deciding to widen the audience of the image.", lead=True) + \
    table(["Item", "What is weak", "Consequence", "Card"], [
        ["Test signing keys", "The image uses AOSP's public test keys, and VLC and the WebView are re-signed with the development certificate; "
         "the project has no update mechanism yet", "The keys are public: a signature proves nothing about the origin of a package. Distributing updates needs "
         "keys of the project's own, a decision still open", "SIC-01, APP-01"],
        ["Software keystore", "KeyMint and gatekeeper run in software in the same machine, without a secure element", "Keys stored in the keystore are "
         "protected by file permissions and SELinux only; no hardware attestation", "SIC-02"],
        ["DRM", "ClearKey only, no Widevine", "Protected streaming services do not play", "SIC-02"],
        ["Network adb in development", "Open on port 5555 from boot, without authentication", "Never for a shared network; to be reviewed before distributing", "SIC-03"],
        ["The <code>su</code> domain", "Permissive services in development images", "Development images are open by design", "SEL-07, SEL-11"],
        ["Policy review", "Gate 6.1 merged, but a complete pass over all denials of the camera step is still to be done", "Residual denials are logged, not exploitable "
         "by themselves", "SEL-01"],
        ["Device encryption", "No file-based encryption in the live system; encryption of installed data is among the topics deferred to the installed version", "Data on the stick "
         "or the disk is readable by whoever has the medium", "not catalogued"],
        ["Verified boot", "Not documented in the sources (not verified)", "Assume the system partition can be changed by someone with physical access", "not catalogued"],
    ], "«TAB» — Open security items") + \
    note("the last row is a statement of what the sources do <b>not</b> say: the repository does not document verified boot as working, and this "
         "manual does not claim it. A reader who needs it should treat it as absent until it is proven.",
         "What this table cannot say.")

CHAPTER = ("Security and SELinux", [
    ("Security posture of the 1.0 image", S1),
    ("SELinux policy layout", S2),
    ("Our SELinux domains", S3),
    ("Rules on AOSP types: the system_ext private policy", S4),
    ("Labelling sysfs and device nodes", S5),
    ("Denials accepted on purpose", S6),
    ("adb and the three image variants", S7),
    ("What the delivery image closes", S8),
    ("No Google services and the package check", S9),
    ("Open security items", S10),
])
