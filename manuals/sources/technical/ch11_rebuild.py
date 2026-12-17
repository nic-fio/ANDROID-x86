"""Chapter 11 — Rebuilding from scratch. Sources: script/ricostruisci.sh (steps, options, checks), script/ricostruisci/ (manifest-aosp.xml,
pacchetti-host.txt, esito-a-secco.txt, PROPOSTE-DOCUMENTI.md), versioni (every version and its state), script/aggiorna.sh, grafica/compila-mesa.sh,
hal/libcamera/prepara-libcamera.sh, app/browser/ (LEGGIMI.md, VERSIONE, VERSIONE-FIREFOX, args.gn), app/vlc/scarica-vlc.sh, kernel/scarica-sorgenti.sh,
SERVER.md (section «Ricostruzione da zero»), PROBLEMI.md (CMP-01, CMP-04, CMP-05, CMP-06, CMP-07, CMP-17, CMP-18, CMP-19, CMP-30), PIANO.md (status of 12 December 2026)."""
from build import box, c, fig, h4, note, p, pill, rif, steps, sysf, table, term, ul, warn, zone

# ── Figure: the steps of the rebuild, in groups ──────────────────────────────
GROUPS = [
    ("Machine and sources", [("1 project", "clean copy, commit"), ("2 server", "dopo-riavvio.sh"), ("3 aosp-scarica", "repo sync"),
                              ("4 aosp-fissa", "manifest revisions"), ("5 sincronizza", "project into tree")]),
    ("Kernel and patches", [("6 kernel source", "tag v7.3"), ("7 kernel-compila", "bzImage, modules"), ("8 kernel-prepara", "kernel + firmware"),
                             ("9 patch-aosp", "our patches")]),
    ("Pieces outside the tree", [("10 libcamera", "v0.8.0 + Meson"), ("11 ndk", "m ndk + crt objects"), ("12 mesa", "ANV RADV NVK"),
                                  ("13 chromium-scarica", "gclient sync"), ("14 chromium-compila", "WebView APK"), ("15 firefox-scarica", "official APK"),
                                  ("16 browser-prepara", "APKs into tree"), ("17 vlc", "APK + demo clip")]),
    ("Image, tests, record", [("18 image", "m in out-zero"), ("19 live image", "prepara-tablet.sh"), ("20 ProvaEsc", "test app, m"),
                               ("21 chapter-1 tests", "check-capitolo-1.sh"), ("22 browser test", "in the VM"), ("23 record", "VERSIONI-USATE.txt")]),
]


def steps_figure():
    body, y = [], 14
    per_row = 5
    for title, items in GROUPS:
        rows = (len(items) + per_row - 1) // per_row
        h = 34 + rows * 62
        body.append(zone(20, y, 860, h, title))
        for i, (t, sub) in enumerate(items):
            r, k = divmod(i, per_row)
            w = (860 - 32 - (per_row - 1) * 12) / per_row
            x = 36 + k * (w + 12)
            by = y + 30 + r * 62
            col = "dark" if title.startswith("Machine") else "navy" if title.startswith(("Kernel", "Pieces")) else "green"
            body.append(box(round(x, 1), by, round(w, 1), 50, t, sub, col, 11.5))
        y += h + 10
    return fig("".join(body), 900, y, "«FIG» — The 23 steps of ricostruisci.sh --esegui, in the order they run")


# ── 11.1 ─────────────────────────────────────────────────────────────────────
S1 = p("A rebuild from scratch answers one question: does the project build by itself, from public sources, without any hand-made step or any "
       "leftover cache of the machine where it was developed? " + c("script/ricostruisci.sh") + " is the script that answers it. It strings together the "
       "scripts that already exist, with the versions of the file " + c("versioni") + ", into a single run that ends with a bootable image, its tests and a record of "
       "what was used.", lead=True) + \
    ul([
        "<b>Dry run (the default).</b> " + c("--a-secco") + " (dry) prints every step with its exact command and checks, in a few seconds and without building or downloading anything, that "
        "each script exists, that its " + c("--help") + " names the arguments the step uses, that the system prerequisites are there, that " + c("CLAUDE.md") + " mentions the script, and that "
        + c("versioni") + " agrees with the real state of the machine and with the values written in the scripts. It also looks for steps done from memory. Last line " + c("RICOSTRUISCI A SECCO: SI") + " or NO with the list of what is missing.",
        "<b>Real run.</b> " + c("--esegui") + " does it: hours of build, hundreds of gigabytes, in the background. Last line of its log " + c("RICOSTRUISCI: SI") + " or " + c("RICOSTRUISCI: NO") + " with the step and the reason.",
        "<b>Why it was made.</b> The rebuild is the guarantee that everything the image needs is in the repository, in " + c("versioni") + " or in a script. The first dry run found "
        "11 steps done by hand; they were turned into scripts or documented, and the dry run now says SI (CMP-18).",
    ]) + \
    warn("Version 1.0 was published before a full rebuild had run to the end. The rebuild reached the live image (step 19) and was then postponed, by decision of the project owner, "
         "until the next big update of Android 17 or Android 18. See " + rif("State of the rebuild at version 1.0") + ".")

# ── 11.2 ─────────────────────────────────────────────────────────────────────
S2 = p("The script is started on the build machine as the project owner, from the machine's copy of the project (the copy must be clean: " + c("--esegui") + " refuses if there are uncommitted changes "
       "or if it is started from another copy).", lead=True) + \
    table(["Option", "Meaning"], [
        [c("--a-secco"), "(default) the dry run described above; runs in the foreground; log " + sysf("log/ricostruisci-a-secco-<date>.log") + "; an example output is kept in " + c("script/ricostruisci/esito-a-secco.txt") + " as an example of its shape (the file is from the first dry run, 6 December 2026)"],
        [c("--esegui"), "the real rebuild, detached in the background. Refuses to start if the output folder " + sysf("out-zero") + " already exists (it is not a rebuild from nothing: resume with " + c("--da") + ", or remove the folder by hand), if the project copy is not clean, or if another rebuild runs"],
        [c("--nome NAME"), "name of the work folder " + sysf("lavoro/<NAME>") + " used by " + c("prepara-tablet.sh") + " (default " + sysf("ricostruzione-<date>") + ")"],
        [c("--da STEP"), "resume from the step with that id (ids as in " + c("--elenco") + ")"],
        [c("--elenco"), "print the step ids in order"],
        [c("--stato"), "state of the last real run and of the last dry run, and the last lines of the log"],
    ], "«TAB» — Options of ricostruisci.sh") + \
    p("Every step is one of three types. A <b>script</b> step runs a project script; if that script detaches in the background the rebuild waits for its status file to leave " + sysf("IN CORSO") + " and, for "
      "the steps that have one, also checks the last line of the newest log (for example " + c("PREPARA TABLET: SI") + "). An <b>inline</b> step is a command written in " + c("ricostruisci.sh") + " itself, because no project script does it "
      "(" + sysf("aosp-fissa") + ", " + sysf("ndk") + ", " + sysf("ProvaEsc") + "). A <b>control</b> step only checks or records. A step may have a prerequisite check (the work disk mounted, the "
      "tools and KVM, at least 350 GB free, the libcamera tools, ffmpeg when the demo clip is not cached): if it reports a problem, the run stops before the step.") + \
    p("The whole run uses the output folder " + sysf("out-zero") + " (it exports " + c("OUT_DIR=out-zero") + " to every step), the lunch target " + c("chuwiandroid_x86_64-aosp_current-userdebug") + ", "
      "all the machine's cores for AOSP and 16 jobs for Chromium. A failed step writes " + sysf("FALLITO: step N/M <id>") + " in the status file and the last log line " + c("RICOSTRUISCI: NO") + "; "
      "after fixing the cause, " + c("--da <id>") + " resumes.") + \
    term("""$ script/ricostruisci.sh --a-secco       # a few seconds, builds nothing
$ script/ricostruisci.sh --elenco
$ script/ricostruisci.sh --esegui --nome ricostruzione-v1
$ script/ricostruisci.sh --stato
$ script/ricostruisci.sh --esegui --nome ricostruzione-v1 --da prova-esc-apk   # resume after a fix""",
         "Typical use")

# ── 11.3 ─────────────────────────────────────────────────────────────────────
S3 = p("The current list has 23 steps. The figure groups them; the table gives, for each one, what it does and the command behind it. All the paths in the commands are under the work root.",
       lead=True) + steps_figure() + \
    table(["#", "Id", "What it does", "Command or script"], [
        "Machine and sources",
        ["1", c("progetto"), "checks that the project copy has no uncommitted changes and records the commit", sysf("git status --porcelain") + " must be empty"],
        ["2", c("server"), "machine ready: work disk mounted, packages, repo, KVM, swap. The only step that needs root and cannot be automated (the password is typed by a person; the disk is mounted by hand first)", c("script/dopo-riavvio.sh") + " (ends with SERVER PRONTO)"],
        ["3", c("aosp-scarica"), "downloads AOSP, branch android17-release", c("script/scarica.sh android17-release")],
        ["4", c("aosp-fissa"), "pins the tree to the saved revisions and checks it: the saved manifest is copied into the manifests folder, " + sysf("repo init -m") + " and " + sysf("repo sync -c --no-tags --no-clone-bundle --force-sync --detach") + " follow, then " + sysf("repo manifest -r") + " must be identical to the saved file", c("script/ricostruisci/manifest-aosp.xml")],
        ["5", c("sincronizza"), "copies the project into the tree and checks the copies", c("script/sincronizza.sh") + " then " + c("--verifica")],
        "Kernel and patches",
        ["6", c("kernel-sorgenti"), "clean kernel sources at tag v7.3, commit checked", c("kernel/scarica-sorgenti.sh")],
        ["7", c("kernel-compila"), "applies " + c("kernel/patch/") + ", merges the configuration, builds bzImage and modules", c("kernel/compila-kernel.sh") + " 6"],
        ["8", c("kernel-prepara"), "lays kernel, modules and linux-firmware 20261124 where AOSP reads them", c("kernel/prepara-per-aosp.sh")],
        ["9", c("patch-aosp"), "applies our patches to the AOSP tree and verifies", c("patch-aosp/applica-patch.sh") + " then " + c("--verifica")],
        "Pieces outside the tree",
        ["10", c("libcamera"), "libcamera v0.8.0 from the pinned tag, patches, code generated by Meson, " + sysf("prebuilt/") + " for Soong; works in a folder that is deleted and recreated", c("hal/libcamera/prepara-libcamera.sh") + " --da-zero"],
        ["11", c("ndk"), "NDK stubs and headers of AOSP (" + sysf("m ndk") + ") in " + sysf("out-zero") + ", plus four bionic start-up objects of the vendor variant that Mesa copies and " + sysf("m ndk") + " alone does not build in an empty output folder (" + sysf("crtbegin_so") + ", " + sysf("crtend_so") + ", " + sysf("crtbegin_dynamic") + ", " + sysf("crtend_android") + "), asked from ninja by path", "inline, through " + c("coda-build.sh")],
        ["12", c("mesa"), "the Vulkan drivers intel, amd, nouveau", c("grafica/compila-mesa.sh") + " --da-zero --driver intel,amd,nouveau 8"],
        ["13", c("chromium-scarica"), "Chromium sources at the exact tag in " + c("app/browser/VERSIONE"), c("app/browser/scarica-chromium.sh")],
        ["14", c("chromium-compila"), "builds browser and WebView, 64-bit, with codecs", c("app/browser/compila-chromium.sh") + " 16"],
        ["15", c("firefox-scarica"), "official Firefox APK, version of " + c("app/browser/VERSIONE-FIREFOX"), c("app/browser/scarica-firefox.sh")],
        ["16", c("browser-prepara"), "puts Firefox and the WebView into " + sysf("vendor/chuwiandroid/browser/prebuilt"), c("app/browser/prepara-browser.sh")],
        ["17", c("vlc"), "VLC and the demo clip", c("app/vlc/scarica-vlc.sh")],
        "Image, tests, record",
        ["18", c("immagine"), "the AOSP build, all cores", sysf("OUT_DIR=out-zero") + " " + c("script/compila.sh") + " " + sysf("chuwiandroid_x86_64-aosp_current-userdebug")],
        ["19", c("immagine-live"), "stick image and start-up tests", c("script/prepara-tablet.sh") + " " + sysf("<name>") + " (must end with PREPARA TABLET: SI)"],
        ["20", c("prova-esc-apk"), "the test app " + sysf("ProvaEsc") + " is built separately (it is not part of the image) and its copy in the system folder is removed", sysf("m ProvaEsc") + " through the queue"],
        ["21", c("prove-capitolo-1"), "the chapter-1 tests on the rebuilt products", c("script/prove/check-capitolo-1.sh") + " (must end with CHECK CAPITOLO 1: SI)"],
        ["22", c("prova-browser"), "browser and WebView in the VM on the copy of the products", c("app/browser/prova-browser.sh") + " --avvia ... --senza-esterna"],
        ["23", c("archivio-versioni"), "writes the record of what was used", sysf("lavoro/<name>/VERSIONI-USATE.txt") + ": the file " + c("versioni") + ", the project commit and the sha256 of the image"],
    ], "«TAB» — The steps of the rebuild") + \
    note("Steps 13 and 14 exist only for the WebView: Firefox is the browser, but the system WebView is still Chromium built by the project (" + c("app/browser/LEGGIMI.md") + "). "
         "The kernel and Mesa are built outside the queue; Mesa and libcamera use their own work folders.")

# ── 11.4 ─────────────────────────────────────────────────────────────────────
S4 = p("The file " + c("versioni") + " (in the repository root) is the single list of every external component, where it comes from, how it is checked, and whether it is really pinned. "
       "Its lines are " + sysf('KEY="value"') + ", readable by a shell with " + sysf(". versioni") + ", with the explanations in comments. The keys marked «[script]» have the same value also written in a "
       "script, and the two must stay equal; the dry run compares them.", lead=True) + \
    table(["Component", "Pinned to", "State"], [
        "Pinned",
        ["AOSP tree", "the 1084 revisions of " + c("script/ricostruisci/manifest-aosp.xml") + " (the output of " + sysf("repo manifest -r") + " on the tree used for 1.0)", pill("pinned", "ok") + " only after step «aosp-fissa»"],
        ["AOSP toolchain", "clang r584948 and Rust 1.93.1, both inside the manifest", pill("pinned", "ok")],
        ["Kernel", "Linux 7.3, tag v7.3, commit c03c1a14507d; fetched by " + c("kernel/scarica-sorgenti.sh") + " [script]; our changes are the files of " + c("kernel/patch/"), pill("pinned", "ok")],
        ["Linux firmware", "release 20261124, sha256 2cabe102…a1aa54 checked at download [script]", pill("pinned", "ok")],
        ["Mesa", "26.1.0-devel, commit 875160ed32cc, the one in the AOSP manifest; build tools Meson 1.12.1, Mako 1.4.3, pip 26.3, PyYAML 6.0.4, packaging 26.4, MarkupSafe 3.0.4 [script]", pill("pinned", "ok")],
        ["Chromium (WebView)", "tag 159.0.8154.33, commit ab2e5d8ad16c; the SDK, NDK and compiler come with the tag's DEPS", pill("pinned", "ok")],
        ["Firefox", "version 162.0 in " + c("app/browser/VERSIONE-FIREFOX") + "; the APK is checked (MD5 of the ETag, package, x86_64, Mozilla signature)", pill("pinned", "ok")],
        ["libcamera", "tag v0.8.0, commit df8e348d64b4 [script]; Meson 1.12.1 (commit 70598bb7825f) used only to generate code", pill("pinned", "ok")],
        ["Camera provider and device (AIDL)", "copied into the repository from Raspberry Vanilla, commit 793e81e7733a, Apache-2.0 (" + c("hal/fotocamera/terzi/raspberry-vanilla/") + ")", pill("pinned", "ok")],
        ["VLC for Android", "3.7.1 x86_64, sha256 of the APK and of the demo-clip archive fixed in " + c("app/vlc/scarica-vlc.sh") + " [script]", pill("pinned", "ok")],
        ["Wallpapers", "two source repositories at fixed commits, sha256 of every file fixed in " + c("device/sfondo-stile/prepara-sfondi.sh"), pill("pinned", "ok")],
        ["Our patches and configuration", "the repository commit; recorded in " + sysf("VERSIONI-USATE.txt"), pill("pinned", "ok")],
        "Not pinned (known risks)",
        ["AOSP, alone", "the branch android17-release: " + c("scarica.sh") + " alone follows the branch", pill("follows a branch", "snooze")],
        ["depot_tools", "a clone of the main branch (last seen commit 2e69d2953ddf)", pill("not pinned", "snooze")],
        ["repo tool", "the launcher, always the latest (seen 2.71)", pill("not pinned", "snooze")],
        ["get-pip.py", "only the bootstrap program; the pip it installs is pinned", pill("not pinned", "snooze")],
        ["LLVM 19 and friends for Mesa", "Debian packages fetched without a version, unpacked locally (llvm-19 19.1.7-3, spirv-tools, glslang-tools, bindgen, cbindgen, patchelf …)", pill("not pinned", "snooze")],
        ["Debian packages of the machine", "whatever Debian 13 has today; today's versions are listed in " + c("script/ricostruisci/pacchetti-host.txt"), pill("not pinned", "snooze")],
    ], "«TAB» — What is pinned and what is not (from versioni)") + \
    p("Two rules come out of this table, written in the catalogue as rules for any port: fix the versions of the host packages and of the build tools if the build must be reproducible (CMP-04, CMP-05, CMP-18); "
      "and keep every change to a source tree as a file in the repository (the kernel is a pinned tag plus " + c("kernel/patch/") + ", never a hand-modified clone: CMP-17).") + \
    h4("How the dry run checks the versions") + \
    p("The dry run reads " + c("versioni") + ", then compares it with the machine (the git revision of the tree, the version file of Chromium, the Mesa commit, the installed packages) and with the values "
      "written in the scripts (kernel tag in " + c("kernel/scarica-sorgenti.sh") + ", firmware in " + c("kernel/prepara-per-aosp.sh") + ", Meson and friends in " + c("grafica/compila-mesa.sh") + ", libcamera in "
      + c("hal/libcamera/prepara-libcamera.sh") + ", VLC in " + c("app/vlc/scarica-vlc.sh") + "). A difference is a problem and turns the verdict to NO. Each block of " + c("versioni") + " ends with the command that verifies it.")

# ── 11.5 ─────────────────────────────────────────────────────────────────────
S5 = p("Mesa has no build recipe in AOSP for the three drivers the image needs (ANV for Intel, RADV for AMD, NVK for Nvidia), so " + c("grafica/compila-mesa.sh") + " builds them outside the tree with the clang and rustc of AOSP "
       "and writes ready binaries, an " + sysf("Android.bp") + " and a package list in " + sysf("grafica/prebuilt/") + ".", lead=True) + \
    ul([
        "<b>Needs a built NDK.</b> It reads headers and stub libraries from the output folder of AOSP, so " + sysf("m ndk") + " must have run first (step 11). Without it the script stops with a message saying that a build of AOSP is needed.",
        "<b>The four start-up objects.</b> In a clean output folder " + sysf("m ndk") + " does not build the four " + sysf("crt*") + " objects of bionic's vendor variant that Mesa's sysroot copies. The first real rebuild failed here (CMP-18); step 11 now asks ninja for them by path.",
        "<b>Two work folders.</b> The normal work folder keeps a cache of the downloads and of the Mesa sources; " + c("--da-zero") + " (used by the rebuild) works in another, deleted and recreated at every run, so no cache can hide a missing step.",
        "<b>Tools.</b> Meson, Mako, pip, PyYAML, packaging and MarkupSafe are installed with pip at the pinned versions into a private folder (nothing is installed in the system). The LLVM 19 tools, SPIRV and glslang tools, bindgen, cbindgen and patchelf come from Debian packages fetched with " + sysf("apt-get download") + " and unpacked locally (not pinned).",
        "<b>Check.</b> " + c("--verifica") + " compares the libraries against what the image offers. In a rebuild the image does not exist yet (Mesa is built before it), so the check accepts the NDK stubs plus libcutils and libhardware, and the real check is left to Soong's " + sysf("check_elf_files") + " at build time.",
        "<b>Limits.</b> At most 8 jobs and low priority; it does not go through the build queue. The result is a set of " + sysf("vulkan.<name>.so") + " files (" + sysf("intel") + ", " + sysf("radeon") + ", " + sysf("nouveau") + "); the choice among them at boot is in " + rif("Graphics") + ".",
    ]) + \
    h4("libcamera") + \
    p(c("hal/libcamera/prepara-libcamera.sh") + " has phases (tools, sources, patch, generate, check, install), each repeatable. It clones libcamera at the pinned tag and commit (the commit is checked: it is the one the tag points to), applies "
      + c("hal/libcamera/patch/") + " (patches 0001-0011), uses Meson only to <i>generate</i> code (control headers, formats, IPA proxies; seconds, no C++ compilation) and writes " + sysf("prebuilt/") + " for Soong, which compiles it inside the AOSP build. "
      "It also prepares the AOSP camera HAL of libcamera and the AIDL provider copied from Raspberry Vanilla. Meson is cloned from its own repository at a pinned commit; the Python modules it needs (jinja, markupsafe, pyyaml, ply) and libyaml are those of the AOSP tree. "
      + c("--da-zero") + " works in a folder that is deleted and recreated. Last line " + c("LIBCAMERA SORGENTI: SI") + ". A plain external Meson build of libcamera was judged unsuitable; the choice of Soong with pre-generated code is recorded as CMP-19.")

# ── 11.6 ─────────────────────────────────────────────────────────────────────
S6 = p("Chromium is built only to provide the system WebView (the browser the user sees is Firefox). Firefox, VLC and the demo clip are fetched ready-made. All four write into the " + sysf("prebuilt/") + " folders that the product reads.",
       lead=True) + \
    table(["Piece", "How it gets into the image"], [
        ["Chromium sources", c("app/browser/scarica-chromium.sh") + ": " + sysf("gclient sync") + " of the exact tag in " + c("app/browser/VERSIONE") + " without history (13 minutes, 46 GB). The depot_tools it needs are a clone of the main branch (not pinned)."],
        ["Chromium build", c("app/browser/compila-chromium.sh") + " with " + c("app/browser/args.gn") + " (64-bit, H.264/AAC codecs on). About 2 hours at 8 then 16 jobs. Output: " + sysf("SystemWebView64.apk") + " (package " + sysf("com.android.webview") + ", the name AOSP expects). The browser APK is no longer used."],
        ["Firefox", c("app/browser/scarica-firefox.sh") + " [version] or " + c("--ultima") + ": the unmodified Mozilla APK, kept with its Mozilla signature (" + sysf("presigned") + " and " + sysf("preprocessed") + ": the build does not touch the zip). The script and " + c("prepara-browser.sh") + " check the certificate against " + c("app/browser/CERTIFICATO-FIREFOX") + " and stop if Java or the signing tool are missing."],
        ["Into the tree", c("app/browser/prepara-browser.sh") + ": Firefox, its native libraries (extracted, because system apps do not unpack compressed ones; they are installed by the group " + sysf("FirefoxLibs") + "), the WebView, a generated " + sysf("Android.bp") + " and " + sysf("VERSIONE.txt") + " with the sha256 sums. Without " + sysf("prebuilt/") + " the build warns and the image has no browser."],
        ["VLC", c("app/vlc/scarica-vlc.sh") + ": the official APK, sha256 checked; the demo clip is cut with ffmpeg from the pinned Big Buck Bunny archive unless it is cached."],
    ], "«TAB» — Browser, WebView and VLC in a rebuild") + \
    note("Updating Firefox is " + c("scarica-firefox.sh --ultima") + ", " + c("prepara-browser.sh") + " and a new image; it does not update itself (there is no store). Updating the WebView means rebuilding Chromium at the next stable version and changing " + c("app/browser/VERSIONE") + ".")

# ── 11.7 ─────────────────────────────────────────────────────────────────────
S7 = p("What is certain, from the catalogue and the plan: the dry run says SI (CMP-18), and a real rebuild was started on 12 December 2026 "
       "in the folder " + sysf("out-zero") + ". It ran correctly up to step 19, the live image, and was then stopped on purpose; what was not run to the end is the part after the image.", lead=True) + \
    table(["Fact", "Detail"], [
        ["Dry run", c("RICOSTRUISCI A SECCO: SI") + ". Before it, 11 steps were done by hand; they are now scripts (CMP-18). On 12 December four packages installed by hand on 8 December (" + sysf("python3-venv") + ", " + sysf("python3-dev") + ", " + sysf("libdbus-glib-1-2") + ", " + sysf("jq") + ") were found and added to the optional group of " + c("dopo-riavvio.sh") + "."],
        ["First real run", "reached step 19 of 22 (the list had 22 steps then; step 20 was added after), with the image and the live image built in " + sysf("out-zero") + ". Three defects of the rebuild itself were found and fixed on the way: the missing bionic start-up objects (step 11), a Mesa check that looked for libraries in a product folder that does not exist yet in a clean build, and the missing " + sysf("ProvaEsc") + " test app (new step 20)."],
        ["Chapter-1 tests on the rebuilt products", "two tests said NO, neither a defect of the image: " + c("prova-esc.sh") + " because " + sysf("ProvaEsc") + " had not been built, and " + c("moduli-automatici.sh") + " because it counted a comment line of " + c("device/moduli/init.moduli.rc") + " as a manual module load. Both fixed."],
        ["Where it stopped", "decision of 12 December 2026: the rebuild is postponed to the next big update of Android 17 or to Android 18, because it is not needed to publish (it only checks that the project rebuilds by itself). To resume: " + c("ricostruisci.sh --esegui --nome ricostruzione-v1 --da prova-esc-apk") + "."],
        ["Time", "not measured. The estimate in " + c("SERVER.md") + " is 6-8 hours (AOSP about 3, Chromium about 2, kernel and Mesa less) plus about 2 hours of tests. The catalogue card CMP-01, which still says that a full rebuild never ran and the time is not measured, was written before the first partial run and is out of date on the first point."],
        ["Release 1.0", "built from the normal output folder, not from the rebuild: the 1.0 image was produced by the delivery build of " + rif("Cutting a delivery image") + ", whose code is identical to the last friends image proven on the tablets."],
    ], "«TAB» — What is known about the rebuild at version 1.0") + \
    h4("What a rebuild does not wipe") + \
    p("Even a rebuild started \"from zero\" reuses some state of the machine (CMP-06). To be really clean the following must be removed by hand first: the Mesa cache folder of the normal build (the rebuild uses its own), the libcamera sources and generated files of the normal build, "
      "the kernel source and output folders, the cached linux-firmware download, the cache of downloaded files, the Chromium folder, and the " + sysf("prebuilt/") + " folders inside the AOSP tree and the device tree. "
      "A kernel source folder created before the diagnostic patch existed (with its six lines already in) must also be removed, or that patch does not apply.") + \
    warn("The first real full rebuild has not been verified to the end: the steps after the live image (the chapter-1 tests, the browser test, the record) ran only in part. Treat «the project rebuilds from scratch» as «proven up to the live image».")

# ── 11.8 ─────────────────────────────────────────────────────────────────────
S8 = p(c("script/aggiorna.sh") + " is the procedure to move the components to newer versions inside the same major version, and to produce a new image only if the tests pass. Jumps of major version (a kernel 7.4, Android 18, Chromium 160) are "
       "outside it: they are separate jobs.", lead=True) + \
    ul([
        "<b>Dry run (default).</b> Reads public sources only (git remotes, the Chrome version API, kernel.org and videolan.org listings), writes nothing but its log, and prints for each component «from -> to», «unchanged» or «major version jump: outside the procedure». Last line " + c("AGGIORNA A SECCO: <n> updates, <m> outside, <k> network errors") + ".",
        "<b>Real run.</b> " + c("--esegui") + " asks for a confirmation (only from a terminal), then in the background: update " + c("versioni") + " and the scripts that repeat its values (and the AOSP manifest if the branch moved; the kernel source folder is set aside if the kernel changes), commit; run " + c("ricostruisci.sh --esegui") + "; run " + c("script/prove/collaudo.sh") + " (the procedure stops before it starts if the general test is missing); only if " + c("COLLAUDO: SI") + " produce the image with its sha256 and a summary of the changes. Last line " + c("AGGIORNA: SI") + " or NO.",
        "<b>Rehearsal.</b> " + c("--versioni-finte FILE") + " replaces the network with invented newer versions and, with " + c("--esegui") + ", runs in the foreground in simulation on a temporary copy: no rebuild, no test; used to test the procedure itself.",
        "<b>Not checked.</b> depot_tools, the repo tool, the Debian packages, the pip packages of Mesa and our own patches.",
        "<b>Known gap.</b> After a kernel update the release string (7.3.0-aosp-live) fixed in " + c("script/aggiorna.sh") + " and in " + c("script/prove/check-capitolo-1.sh") + " must be changed by hand (CMP-07).",
    ])

CHAPTER = ("Rebuilding from scratch", [
    ("Why a rebuild from scratch exists", S1),
    ("The options of ricostruisci.sh", S2),
    ("The steps of the rebuild", S3),
    ("What is pinned and what is not", S4),
    ("Mesa and libcamera from scratch", S5),
    ("Chromium, Firefox and VLC in a rebuild", S6),
    ("State of the rebuild at version 1.0", S7),
    ("Moving to newer versions with aggiorna.sh", S8),
])
