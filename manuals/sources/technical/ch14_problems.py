"""Chapter 14 — The problem catalogue. Sources: PROBLEMI.md (index, cards by area, general rules at the end), CLAUDE.md (the rule of
updating the catalogue), PIANO.md. The counts of the table are computed at generation time by reading the cards of PROBLEMI.md (not copied
from its index table, which is kept by hand and differs by one card); the English summaries of the open problems are written here by code."""
import collections
import re

from build import ROOT, c, note, p, pill, rif, sysf, table, ul, warn, h4

TEXT = (ROOT / "PROBLEMI.md").read_text(encoding="utf-8")

AREAS = [
    ("AVV", "Boot"), ("KER", "Kernel and modules"), ("LIV", "Live image and stick"), ("GRA", "Graphics"),
    ("TOC", "Touch, display and windows"), ("WIF", "Wi-Fi"), ("BLU", "Bluetooth"), ("AUD", "Audio"), ("SEN", "Sensors"),
    ("BAT", "Battery and power"), ("SOS", "Suspend"), ("FOT", "Cameras"), ("APP", "Browser and apps"), ("SEL", "SELinux"),
    ("SIC", "Security and updates"), ("COM", "Compatibility with other devices"), ("CMP", "Building"), ("SRV", "Build machine"),
    ("STR", "Tools and tests"), ("ALT", "Other"),
]


def parse():
    """Cards of PROBLEMI.md: [(code, state text, merged)] read from the area sections (before the general rules)."""
    corpo = TEXT[TEXT.index("\n## Avvio"):TEXT.index("\n## Regole generali")]
    schede = []
    for blocco in re.split(r"\n### ", corpo)[1:]:
        testa = blocco.split("\n", 1)[0]
        m = re.match(r"([A-Z]{3}-\d+) · ", testa)
        if not m:
            continue
        st = re.search(r"\*\*Stato\*\*: (.*)", blocco)
        schede.append((m.group(1), st.group(1) if st else "", "**Unita a**" in blocco))
    return schede


def classe(stato):
    s = stato.strip().lower().lstrip("*_ ")
    for chiave, nome in (("aperto", "open"), ("aggirato", "worked around"), ("limite noto", "known limit"), ("risolto", "solved")):
        if s.startswith(chiave):
            return nome
    return "other"


CARDS = [x for x in parse() if not x[2]]
PER_AREA = collections.OrderedDict((cod, collections.Counter()) for cod, _ in AREAS)
for cod, st, _ in CARDS:
    PER_AREA[cod[:3]][classe(st)] += 1
TOT = collections.Counter()
for cnt in PER_AREA.values():
    TOT.update(cnt)
N_CARDS = len(CARDS)
OPEN = [cod for cod, st, _ in CARDS if classe(st) == "open"]

# ── English summaries of the open cards ──────────────────────────────────────
OPEN_EN = {
    "AVV-01": "ueventd loads modules one after another: slow start and a fragile load order; the parallel main loop was dropped (AVV-17)",
    "KER-01": "kernel 7.3 is outside the combinations Google tests (the 6.18 series); the errors of 7.3 itself were brought to zero in QEMU, the general risk stays",
    "KER-02": "module aliases with hyphens may give «not in dependency file»",
    "KER-03": "cgroup.kill denied four times with kernel 7.3",
    "LIV-23": "Hi10 Max: Wi-Fi found disconnected in the morning and no trace of the cause in the black box",
    "GRA-01": "Nvidia cards: only the free NVK driver, partial support, never verified on a real card",
    "GRA-02": "with a vmware virtual card (vmwgfx) the system does not reach the home screen and loops; concerns VMware and VirtualBox guests only",
    "GRA-03": "SystemUI ANR with software graphics forced to 1920x1080 on the RX 6800 in enforcing",
    "GRA-04": "virtio graphics test: a black screen once under load",
    "GRA-05": "occasional NO of the simpledrm test (screen recording gives an empty file)",
    "GRA-06": "sporadic NOT_VALIDATED lines in SurfaceFlinger",
    "GRA-07": "black wallpaper when the Intel driver is forced without an Intel card; not reproduced",
    "GRA-08": "background blur to verify with a real card",
    "GRA-09": "memtrack returns a fixed «virtio_gpu» as GPU information",
    "GRA-10": "no public proof of ANV and RADV on Android 17, no CTS run on x86 (the RX 6800 and Intel tests were done later)",
    "TOC-01": "risks of AOSP's desktop mode: a status class being retired, flicker, low RAM, resource overlays",
    "TOC-02": "USB touchscreen missing from the bus when a hub and an external monitor are connected (power hypothesis); blocks nothing",
    "TOC-03": "three navigation keys raised and to the right of the centre at 1280x800",
    "TOC-04": "desktop mode: behaviours not verified and known limits (bar, open windows, Bluetooth keyboard, 2-in-1, density, RAM)",
    "WIF-01": "unstable Wi-Fi (drops every 1-2 minutes, slowness, Chromium «offline»): patch applied, the long stability test is not concluded",
    "BLU-01": "Bluetooth headset microphone (HFP) off: SCO ports and audio policy missing",
    "SEN-01": "Intel sensor hub (ISH): not clear whether it exposes other sensors",
    "BAT-01": "battery icon always full on the Hi10 Max",
    "BAT-02": "a charger that appears after the health service started (late USB-C) is not seen",
    "BAT-03": "charger and power button not formally tested; battery gauge to calibrate",
    "BAT-04": "the power button may arrive twice (ACPI and intel-hid)",
    "SOS-01": "suspend on the tablet not validated: s2idle or deep to choose and measure",
    "SOS-02": "wake-up from mouse, touch, power button and lid not tested; the lid is not handled",
    "FOT-01": "rear camera of the Hi10 X1 rotated 180 degrees, or a false alarm (orientation not verified)",
    "FOT-02": "order of the cameras in the libcamera list is not stable",
    "FOT-03": "zero cameras if the provider starts before the IPU6 drivers have created their nodes",
    "FOT-04": "possible race between the provider opening a video node and the ownership change of ueventd (hypothesis)",
    "FOT-05": "libcamera requirements on the sensor driver (selection API, orientation, blanking and pixel-rate controls); not re-verified",
    "FOT-06": "compatibility matrix of the camera provider: AIDL up to V4 against the 1-3 range of the provider copied from Raspberry Vanilla",
    "APP-01": "the system WebView may be signed with AOSP's public development key; to re-verify before distributing",
    "APP-02": "WebView on a 64-bit-only image: the prebuilt APK sets use32bitAbi",
    "APP-03": "a friend's Opera browser fills the log with millions of identical ashmem errors",
    "SEL-01": "SELinux rules too wide (gate 6.1): mostly solved, the camera step and a full run of the denial counter remain",
    "SEL-02": "camera HAL and libcamera domains: rules written from the sources, not proven",
    "SEL-03": "platform_app reads bluetooth_finder_prop: a minor denial without a rule",
    "SEL-04": "the kernel reads all of vendor_file to load firmware",
    "SEL-05": "dlkm_loader: sys_module and module_load permissions are provisional",
    "SEL-06": "the audio volume service reads and watches /dev",
    "SEL-07": "diagnosis and black-box services run in the su domain: a dedicated vendor domain breaks AOSP's neverallow rules; the decision for a user build is pending",
    "SIC-01": "system updates are signed with AOSP's test keys",
    "COM-01": "one image for every x86_64 computer needs hardware recognition at boot (real cases: Wi-Fi, rotation, lightning, ghost keyboard)",
    "CMP-01": "full rebuild never tried with a real build (out of date: a partial real rebuild ran on 12 December 2026)",
    "CMP-02": "risk of errors at the first build of the camera modules (HAL, provider, libcamera); state not updated",
    "STR-01": "graphics tests in QEMU: Venus needs a recent host and on Android is proven only in Mesa's own CI",
    "STR-02": "logs of the last tablet tests (SELinux denials) are not on the build machine",
    "STR-03": "hung emulator boots without a guest log (15 of 17)",
    "STR-04": "the Diagnostica report is not enough to understand a rotation problem",
    "STR-05": "intermittent tablet faults (unstable Wi-Fi, microphone recording only noise) leave no log",
    "ALT-01": "register of defects found in third parties (AOSP, drm_hwcomposer, libcamera, systemd, Raspberry Vanilla)",
    "ALT-02": "a USB data stick has not been tried on the tablet",
}

# ── 14.1 ─────────────────────────────────────────────────────────────────────
S1 = p("The catalogue is the project's memory of what went wrong: every problem met during development, with its cause and its solution, in one file, " + c("PROBLEMI.md") + ". It is a knowledge base for recognising hardware: "
       "whoever ports the system to a new device looks here first, before investigating. The rule that keeps it alive: every problem found or solved adds or updates its card in the same commit as the fix.", lead=True) + \
    ul([
        "<b>How it was made.</b> On 7 December 2026 622 cards extracted from all the project's sources (the plan, the analysis notes, the root documents, the component READMEs, the git history) were merged by symptom and cause, and then verified. Cards reduced to a pointer «Unita a» (merged into another) are duplicates and are not counted.",
        "<b>The code.</b> Three letters for the area and a number: " + sysf("GRA-07") + ". Codes are stable and never renumbered; a new card takes the next number of its area, even if that breaks the order by state. Other documents and the source comments cite problems by code.",
        "<b>The state.</b> " + pill("open", "wait") + " cause or solution still to find; " + pill("worked around", "snooze") + " and " + pill("known limit", "off") + " we live with it, with the reason; " + pill("solved", "ok") + ". Inside an area the open cards come first, then the worked-around, then the solved (at the time the card was created).",
        "<b>Disagreeing sources.</b> Where the project's documents contradict each other, the card says so and says which version it chose.",
        "<b>The general rules.</b> At the end of the file, a section turns the lessons into rules for other devices, each with the codes of the cards it comes from (" + rif("Rules that come from the catalogue") + ").",
    ])

# ── 14.2 ─────────────────────────────────────────────────────────────────────
S2 = p("Every card has the same fields. A reader should be able to find a card from a symptom, understand the cause, and know what to do on another machine.", lead=True) + \
    table(["Field", "Content"], [
        ["Title", "the code, then a one-line description of the problem"],
        ["Symptom", "what is seen: messages, behaviour, the log lines to look for"],
        ["Where", "the device, image or component it was found on"],
        ["Cause", "what produces it, as far as it is known"],
        ["Solution", "what was done: the file, the patch or the setting that fixes it, and what proves it"],
        ["State", "open, worked around, known limit or solved, with a note when needed (some states carry free text such as «to verify», «superseded» or «observed»)"],
        ["Rule for other devices", "the general lesson, when there is one; these are gathered at the end"],
        ["Dates and references", "when it was found and solved, commits, plan phases, documents"],
        ["Sources", "the documents where it was recorded (analysis, plan, history, git)"],
    ], "«TAB» — The fields of a catalogue card") + \
    p("Searching is plain text: the code, a message copied from a log, a file name. Because every fix lands in the same commit as its card, " + sysf("git log -S<code>") + " finds the change that closed a problem.")

# ── 14.3 ─────────────────────────────────────────────────────────────────────
rows = []
for cod, nome in AREAS:
    k = PER_AREA[cod]
    n = sum(k.values())
    rows.append([nome, sysf(cod), str(n), str(k["open"]), str(k["worked around"]), str(k["known limit"]), str(k["solved"]), str(k["other"])])
rows.append(["<b>Total</b>", "", f"<b>{N_CARDS}</b>", f"<b>{TOT['open']}</b>", f"<b>{TOT['worked around']}</b>", f"<b>{TOT['known limit']}</b>", f"<b>{TOT['solved']}</b>", f"<b>{TOT['other']}</b>"])

S3 = p(f"The file holds {N_CARDS} cards in 20 areas. The table counts them from the cards themselves at generation time, by the first word of each card's State field; "
       "cards whose state is a longer free sentence («to verify», «superseded», «observed», solved only in part) are counted in the last column.", lead=True) + \
    table(["Area", "Code", "Cards", "Open", "Worked around", "Known limit", "Solved", "Other"], rows, "«TAB» — The catalogue by area and state") + \
    note("The index at the top of " + c("PROBLEMI.md") + " is kept by hand and says 456 cards and 56 open. The count above, from the cards, gives "
         f"{N_CARDS} and {TOT['open']}: the index is one card ahead of the cards (for example its touch row says 5 open where the cards give 4); the file says its totals were recalculated by hand on 12 December 2026. Trust the card counts; the open total changes whenever a card is closed.") + \
    p("Reading the table: the areas with most cards are the ones where the hardware varies (cameras, SELinux) and where the method itself was tuned (tools and tests, 62 cards); audio, the build machine and security have almost no open cards, because their problems were closed or turned into rules. "
      "Most open cards in graphics are single sporadic observations, not blocking problems.")

# ── 14.4 ─────────────────────────────────────────────────────────────────────
S4 = p("These are the cards still in state «open» in the catalogue at version 1.0, each summarised in one line; the full card, with symptom and sources, is in " + c("PROBLEMI.md") + ". "
       "None of them blocks the use of the image on the reference tablet; they are risks, unverified behaviours and observations.", lead=True)
grp = collections.OrderedDict((cod, []) for cod, _ in AREAS)
for cod in OPEN:
    grp[cod[:3]].append(cod)
righe_aperte = []
for area, nome in AREAS:
    if grp[area]:
        righe_aperte.append(nome)
        for cod in grp[area]:
            righe_aperte.append([sysf(cod), OPEN_EN.get(cod, "see the card")])
S4 += table(["Card", "Summary"], righe_aperte, f"«TAB» — The {len(OPEN)} open cards at version 1.0") + \
    warn("Several open cards are stale in the file itself: for example CMP-01 (a full rebuild never tried) was written before the partial real rebuild of 12 December 2026, and some «open» cards are recorded as closed in the plan. "
         "The card text says when the sources disagree. The delivery image of 1.0 was built with the catalogue in this state.") + \
    h4("Where the open problems cluster") + \
    ul([
        "<b>Graphics.</b> Ten cards, mostly one-off observations in virtual machines and the limits of Nvidia support.",
        "<b>Suspend, battery and power button.</b> Behaviour that only a real tablet can confirm: modes, wake-up sources, the lid.",
        "<b>Cameras.</b> Ordering and timing at start-up, and the requirements the sensor drivers must satisfy for libcamera.",
        "<b>SELinux.</b> Rules that are wider than needed or not proven, all with a plan or a decision pending.",
        "<b>Tests.</b> Gaps in what QEMU can show and logs not kept (" + rif("Known gaps in the testing") + ").",
    ])

# ── 14.5 ─────────────────────────────────────────────────────────────────────
S5 = p("The section " + sysf("Regole generali per altri dispositivi") + " at the end of " + c("PROBLEMI.md") + " (about 260 lines) distils the cards into rules for anyone who ports the system to another device. Each rule ends with the codes of the cards that support it, so the reasoning can be checked. "
       "It is grouped by subject:", lead=True) + \
    table(["Group", "Examples of what it fixes"], [
        ["Detection at boot and choice of hardware", "one image for all computers; boot services choose by hardware and write results in properties; a command-line parameter instead of a per-model file when the declared data is not enough"],
        ["Boot, firmware and live image", "turn Secure Boot off; the boot disk is found by partition UUID only for mmc, nvme or scsi; RAM or stick chosen by stick speed; the live system keeps data in RAM"],
        ["Kernel, modules and firmware", "memfd instead of ashmem; cgroup v1; uncompressed modules and firmware; modules by alias with softdep lines; Binder in C"],
        ["Graphics", "wait for the DRM nodes before choosing; one Vulkan driver per vendor; every new DRM driver needs a gralloc backend; backlight nodes writable by the compositor"],
        ["Display, touch and windows", "panel orientation; touch follows the installation rotation without per-model files; density from declared data; the freeform feature"],
        ["Keyboards, mice and convertibles", "chassis type decides the on-screen keyboard; tablet-mode switch; keyboard override parameters"],
        ["Wi-Fi, Bluetooth and audio", "two-level drivers need softdep lines; the generic Wi-Fi HAL; the Bluetooth HAL over the user HCI channel; HDA codecs, card choice and muted cards"],
        ["Sensors, battery and suspend", "match sensors by channel name and mount matrix; the health HAL is mandatory; check the suspend mode and the wake-up sources"],
        ["Cameras", "each integrated sensor needs a kernel driver, a firmware bridge entry and a libcamera helper; MJPEG for USB webcams; device node permissions"],
        ["Manufacturer quirks", "do not trust firmware data without a test on the device; keep per-model remedies isolated and declared"],
        ["SELinux for new components", "label sysfs precisely; check neverallow rules first; no broad dontaudit; enforcing is the default"],
        ["Browser, apps and Settings", "include the codec list; the local-network permission; switch off Settings entries for missing functions; expected limits without Google services"],
        ["Building and reproducibility", "pin branch, tag and tools; every kernel change is a patch file; apply AOSP patches just before the build; limit jobs by RAM"],
        ["Build machine and bench", "restore the machine after a reboot; one virtual machine per shared card"],
        ["Development and test method", "QEMU is not hardware; fake devices only prove the software side; one test at a time; a continuous recorder for intermittent faults"],
    ], "«TAB» — The groups of general rules") + \
    p("The chapter " + rif("Porting to other devices") + " is built on these rules.")

CHAPTER = ("The problem catalogue", [
    ("Purpose and rules of the catalogue", S1),
    ("The cards", S2),
    ("The catalogue in numbers", S3),
    ("Problems open at version 1.0", S4),
    ("Rules that come from the catalogue", S5),
])
