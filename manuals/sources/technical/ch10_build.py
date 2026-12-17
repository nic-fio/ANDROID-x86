"""Chapter 10 — Building the image. Sources: script/ (scarica.sh, coda-build.sh, compila.sh, sincronizza.sh, invia-progetto.sh,
dopo-riavvio.sh, prepara-tablet.sh), patch-aosp/applica-patch.sh, kernel/compila-kernel.sh and kernel/prepara-per-aosp.sh,
live/crea-immagine-live.sh, avvio/crea-immagine.sh, device/raccolta.mk and device/chuwiandroid_x86_64.mk (variants),
the frammento-prodotto.mk of the components (switches), SERVER.md (machine, measured times), CLAUDE.md (command list),
USO.md section 8 (delivery image), PIANO.md (release 1.0), PROBLEMI.md (CMP-11, CMP-12, CMP-14, CMP-27, CMP-28)."""
from build import arrow, box, c, fig, h4, note, p, rif, steps, sysf, table, term, tip, ul, warn, zone

# ── Figure ───────────────────────────────────────────────────────────────────
PIPELINE = fig(
    zone(20, 14, 860, 92, "1 · Machine and sources (once, or after a change of branch)")
    + box(36, 44, 190, 50, "dopo-riavvio.sh", "packages, KVM, swap, repo", "dark", 12)
    + box(246, 44, 190, 50, "scarica.sh", "AOSP, branch android17-release", "dark", 12)
    + box(456, 44, 190, 50, "sincronizza.sh", "project into the AOSP tree", "dark", 12)
    + box(666, 44, 198, 50, "applica-patch.sh", "our patches on AOSP", "dark", 12)
    + arrow(227, 69, 244, 69) + arrow(437, 69, 454, 69) + arrow(647, 69, 664, 69)
    + zone(20, 118, 860, 92, "2 · Pieces built outside the tree (only when their version changes)")
    + box(36, 148, 190, 50, "compila-kernel.sh", "kernel 7.3, modules", "navy", 12)
    + box(246, 148, 190, 50, "prepara-per-aosp.sh", "kernel, modules, firmware", "navy", 12)
    + box(456, 148, 190, 50, "compila-mesa.sh", "Vulkan drivers", "navy", 12)
    + box(666, 148, 198, 50, "libcamera, browser, VLC", "prebuilt/ folders", "navy", 12)
    + arrow(227, 173, 244, 173) + arrow(437, 173, 454, 173) + arrow(647, 173, 664, 173)
    + zone(20, 222, 860, 92, "3 · The image (every build)")
    + box(36, 252, 190, 50, "compila.sh", "lunch + m, through the queue", "blue", 12)
    + box(246, 252, 190, 50, "out/.../chuwiandroid_x86_64", "kernel, ramdisks, 5 images", "blue", 11)
    + box(456, 252, 190, 50, "prepara-tablet.sh", "live.img + start-up tests", "green", 12)
    + box(666, 252, 198, 50, "aosp-live-1.0.img", "the file to write on the stick", "green", 12)
    + arrow(227, 277, 244, 277) + arrow(437, 277, 454, 277) + arrow(647, 277, 664, 277)
    + arrow(450, 108, 450, 116, "#94a3b8", True) + arrow(450, 212, 450, 220, "#94a3b8", True),
    900, 326, "«FIG» — The build pipeline: from the sources to the file written on the stick")

# ── 10.1 ─────────────────────────────────────────────────────────────────────
S1 = p("AOSP Live is built on a Linux build machine, never on the device it runs on: AOSP needs hundreds of gigabytes, tens of gigabytes of RAM and "
       "hours of CPU time, which a tablet cannot give (PROBLEMI.md, CMP-08). The whole path from the AOSP sources to a bootable USB image is a "
       "short chain of shell scripts in " + c("script/") + " and in the component folders, each of which starts in the background, writes "
       "a log, keeps a one-line status file and ends with a line that says SI (yes) or NO (no) and why.", lead=True) + \
    PIPELINE + \
    table(["Stage", "What it produces", "Script", "Where it is described"], [
        ["Build machine", "a Debian machine with the packages, KVM access, swap and the " + sysf("repo") + " tool", c("script/dopo-riavvio.sh"), rif("Preparing the build machine with dopo-riavvio.sh")],
        ["Sources", "the AOSP tree at the branch " + c("android17-release"), c("script/scarica.sh"), rif("Fetching AOSP with scarica.sh")],
        ["Project into the tree", "our device tree, HALs, apps and patches inside the AOSP tree", c("script/sincronizza.sh") + ", " + c("patch-aosp/applica-patch.sh"), rif("Copying the project into the AOSP tree")],
        ["Kernel and firmware", "the kernel, its modules and the firmware, laid out where the AOSP build reads them", c("kernel/compila-kernel.sh") + ", " + c("kernel/prepara-per-aosp.sh"), rif("Pieces built outside the AOSP tree")],
        ["Outside drivers and apps", "Vulkan drivers, libcamera, the system WebView, Firefox, VLC", "several, see the table in that section", rif("Pieces built outside the AOSP tree")],
        ["Image", "the product folder: kernel, ramdisks, five partition images", c("script/compila.sh"), rif("The build queue and compila.sh")],
        ["Live image", "the GPT disk image to write on a stick, and its start-up tests", c("script/prepara-tablet.sh"), rif("From products to a live image with prepara-tablet.sh")],
    ], "«TAB» — The stages of the build, in order") + \
    note("Every script has a fixed work root, set in the variable " + c("LAVORO") + " at the top of the file; the folders below it (the AOSP tree, the logs, the "
         "kernel work folder, the work folder of each build) are created by " + c("dopo-riavvio.sh") + ". To use another machine, mount the work disk "
         "at the same place or change that variable in every script. The rest of this chapter names folders relative to the work root.")

# ── 10.2 ─────────────────────────────────────────────────────────────────────
S2 = p("The machine on which the 1.0 image was built is a desktop-class PC running Debian 13 with the kernel 7.3. Its resources are what the "
       "measured times of the next section refer to; they are not minimum requirements, except where the table says so.", lead=True) + \
    table(["Resource", "Reference machine", "What AOSP needs"], [
        ["Operating system", "Debian 13 (trixie), kernel 7.3", "a 64-bit Linux that can run the AOSP build tools; the scripts assume Debian package names"],
        ["CPU", "Intel Core i5-13500T, 14 cores, 20 threads (a hybrid part: fast and efficient cores)", "more cores shorten the build; see the job counts below"],
        ["RAM", "31 GB, plus 31 GB of swap", "Google recommends 64 GB; the swap covers the peaks. The first full AOSP build measured a peak of 31.7 GB of RAM plus 20 GB of swap"],
        ["Fast disk", "NVMe SSD, 2 TB, about 1.5 TB free", "300-400 GB for the build tree and outputs; " + c("script/ricostruisci.sh") + " refuses to start a rebuild with less than 350 GB free"],
        ["Archive disk", "a second, large SATA SSD", "optional: only a place to keep produced images"],
        ["Virtualisation", sysf("/dev/kvm") + " present, QEMU 10.0.13", "needed by every test that boots Android (" + rif("The QEMU-first method") + ")"],
        ["Graphics", "Intel integrated GPU plus an AMD discrete GPU reserved for VFIO passthrough to virtual machines", "optional: two real-GPU test benches (" + rif("Tests that need real hardware") + ")"],
        ["Network", "wired, 10 Gbit", "AOSP and Chromium are fetched from the Internet: tens of gigabytes"],
    ], "«TAB» — The build machine") + \
    ul([
        "<b>Tools.</b> " + c("dopo-riavvio.sh") + " installs them (next section): the AOSP build prerequisites, QEMU/KVM with UEFI firmware and the FAT and "
        "GPT tools used to assemble images, the kernel build tools, and a few optional packages (" + sysf("ffmpeg") + " to cut the demo video clip when it is "
        "not cached, " + sysf("python3-numpy") + " for the microphone tests). Versions of the machine's packages are not pinned: today's versions are "
        "recorded in " + c("script/ricostruisci/pacchetti-host.txt") + " for comparison (" + rif("What is pinned and what is not") + ").",
        "<b>One build at a time.</b> The build queue allows a single AOSP build on the machine (" + rif("The build queue and compila.sh") + "). "
        "Tests that boot virtual machines also run one at a time, and the machine is shared with another project, so a build or a virtual "
        "machine that uses the discrete GPU is started only after checking that nothing else is using it.",
        "<b>Not a tablet.</b> A tablet with 8 GB of RAM cannot compile AOSP (CMP-08). The tablet is only the device under test, reached with adb over the network.",
    ])

# ── 10.3 ─────────────────────────────────────────────────────────────────────
S3 = p("These figures were measured on the reference machine in November 2026 (" + c("SERVER.md") + ", table «Misure reali»), mostly on the first full builds. "
       "They give an order of magnitude; a clean rebuild of everything has not been timed (" + rif("State of the rebuild at version 1.0") + ").", lead=True) + \
    table(["Operation", "Time", "Space or size"], [
        ["Download of AOSP, branch android17-release, shallow (depth 1)", "16 min 33 s", "139 GB"],
        ["Download of Chromium 159 for Android, no history", "13 min 24 s", "46 GB"],
        ["Full build of the AOSP reference target (8 jobs, kernel built in parallel for half an hour)", "3 h 19 min (3 h 09 min, then 10 min to redo the last step)", "the output folder 103 GB; peak 31.7 GB RAM + 20 GB swap"],
        ["Chromium 159 for Android: browser and WebView, 64-bit, with codecs (51 min at 8 jobs up to 44 %, then 65 min at 16 jobs)", "about 1 h 56 min in all", "output 12 GB; peak 19 GB RAM + 5 GB swap at 16 jobs (12 GB at 8)"],
        ["Kernel 7.3 for Android (6 jobs, low priority, while AOSP was building)", "33 min 32 s", "bzImage 14 MB, 3511 modules 358 MB"],
        ["Boot of the reference emulator (KVM, no window)", "20 s", "—"],
        ["Our image in plain QEMU (gate 1.6, median of 3 boots, 4 CPUs, 4096 MB, SELinux enforcing)", "5.4 s from kernel to a lit home screen", "installed files + kernel + ramdisks 5269 MiB (Linux firmware 3115 MiB of them); compressed partitions 2873 MiB; " + sysf("super.img") + " 3080 MiB; 1037 MiB of RAM used at rest"],
    ], "«TAB» — Measured times and sizes (reference machine, November 2026)") + \
    ul([
        "<b>Jobs and memory.</b> The default of " + c("compila.sh") + " is 8 jobs; the reference command passes all the cores (" + c("$(nproc)") + "). With 20 jobs and 31 GB of RAM "
        "a build used all the memory and had to be restarted with fewer (CMP-28). Rule of thumb on this machine: about 8 jobs for AOSP, about 16 for Chromium.",
        "<b>The last step.</b> The first full build failed only at " + sysf("super.img") + ": the partitions (1886 MiB) did not fit the 1800 MiB planned by the userdebug reference target. "
        "The reference target is built with " + c("BOARD_EMULATOR_DYNAMIC_PARTITIONS_SIZE=2684354560") + " in the environment (CMP-27). Our own product sets the size of its dynamic partitions itself (" + c("CHUWIANDROID_DYNAMIC_PARTITIONS_SIZE") + " in " + c("device/chuwiandroid_x86_64/BoardConfig.mk") + ", 3758096384 bytes by default).",
        "<b>The 1.0 image.</b> The delivery image published as 1.0 is 3.4 GB.",
    ])

# ── 10.4 ─────────────────────────────────────────────────────────────────────
S4 = p(c("script/dopo-riavvio.sh") + " prepares a Debian 13 machine for AOSP and QEMU/KVM. It must run as root, is idempotent, and ends with the line "
       "SERVER PRONTO (ready) or SERVER NON PRONTO: reason. On the reference machine the root file system lives in RAM, so the script is run after every reboot; "
       "on a machine with a normal disk it is run once.", lead=True) + \
    table(["Step", "What it does"], [
        ["Packages", "installs, with " + c("apt-get install --no-install-recommends") + ", five groups: the essential ones (git, GnuPG, flex, bison, build-essential, zip, curl, 32-bit libc headers, "
         "X11 and GL development headers, xsltproc, rsync, Python 3, ACL tools) which stop the script if they fail; the virtual-machine group (QEMU, OVMF UEFI firmware, mtools, dosfstools, gdisk, "
         "systemd-boot-efi and some libraries); a few conveniences (tmux, htop, shellcheck); the kernel build tools (bc, libelf, libssl, dwarves, cpio, kmod, zstd, xz); "
         "and the optional group (ffmpeg, numpy, venv, dev headers, jq). Failures of the last four groups are only reported in the summary. The Chromium build dependencies listed in "
         + c("app/browser/pacchetti.txt") + " are installed too."],
        ["KVM access", "adds the owner to the " + sysf("kvm") + " group, loads " + sysf("vhost_net") + " and the " + sysf("snd-aloop") + " Loopback sound card (used by the microphone tests), sets an ACL "
         "on " + sysf("/dev/kvm") + ", " + sysf("/dev/vhost-net") + " and " + sysf("/dev/snd/*") + ", and writes the udev rule " + sysf("99-chuwi-proprietario.rules") + " so that the ACL is put back whenever "
         "the nodes are re-created. The number 99 matters: the rule must run after the seat rules that rewrite ACLs (PROBLEMI.md, SRV-09)."],
        ["Swap", "activates the swap file if it exists and belongs to root with mode 600."],
        ["Work folders", "creates the work root with " + sysf("aosp") + ", " + sysf("log") + " and " + sysf("bin") + " (a non-recursive chown: the AOSP tree is huge)."],
        ["repo", "downloads Google's " + sysf("repo") + " launcher (always the latest, not pinned) into " + sysf("bin") + " and links it into the path."],
    ], "«TAB» — What dopo-riavvio.sh does") + \
    p("After a reboot of a machine with a volatile root, the sequence is: log in, re-install the ssh key, mount the work partition, run " + c("dopo-riavvio.sh") + " "
      "(about 3 minutes from reboot to the ready line in the 2026-11-27 trial).") + \
    warn("The script installs the current Debian versions of its packages; it does not pin them. A Debian update can change the outcome of a later build (CMP-05).")

# ── 10.5 ─────────────────────────────────────────────────────────────────────
S5 = p("Every long-running script of the project follows the same pattern, so that one learns it once. It is described here because the next sections "
       "refer to it, and because the tests (" + rif("Testing") + ") rely on it.", lead=True) + \
    ul([
        "<b>Background.</b> The script locks, writes " + sysf("IN CORSO") + " (running) to its status file, starts a detached worker (" + c("setsid nohup") + ") and returns at once, printing "
        "the log path and the way to follow it. It survives the end of the ssh session.",
        "<b>Log and status.</b> The log is " + sysf("log/<name>-<date>-<time>.log") + " under the work root; the one-line status file is " + sysf("log/<name>.stato") + ", with the values "
        + sysf("IN CORSO") + ", " + sysf("FINITO OK") + " or " + sysf("FALLITO: <reason>") + ". Careful: FINITO OK means that the script finished, not that the test passed.",
        "<b>The verdict is the last line.</b> Scripts that judge something end with a fixed line, " + c("COLLAUDO: SI") + ", " + c("LIVE SERIALE: SI") + ", " + c("PREPARA TABLET: SI") + " and so on, or "
        "the same word followed by NO and the reason in brackets. Wrappers read that line, never the status file alone.",
        "<b>Lock.</b> A lock file (" + sysf("log/<name>.lock") + ", taken with " + c("flock") + ") says whether the worker is really alive; a second start is refused.",
        "<b>Options.</b> " + c("--stato") + " prints status, process state and the last lines of the log; " + c("--help") + " prints the usage. A wrong call exits with code 2.",
        "<b>Shared environment.</b> " + c("OUT_DIR") + " (as in AOSP: relative to the tree or absolute) chooses the output folder, so that a build for another purpose, for example "
        + c("OUT_DIR=out-zero") + " for a rebuild from scratch, does not touch the normal one.",
    ])

# ── 10.6 ─────────────────────────────────────────────────────────────────────
S6 = p(c("script/scarica.sh") + " downloads the AOSP sources with " + sysf("repo init") + " (depth 1, only the current branch, no tags) and " + sysf("repo sync") + ". "
       "The default branch is " + c("android17-release") + " of the manifest at android.googlesource.com. It uses 8 network jobs (variable " + c("SCARICA_LAVORI") + "), "
       "can be resumed by running the same command again, and refuses to start while another download runs.", lead=True) + \
    warn("Alone, " + c("scarica.sh") + " follows the branch: two downloads some days apart give different sources. AOSP publishes its sources only twice a year (CMP-03). "
         "The exact revisions of the tree used for the 1.0 image are in " + c("script/ricostruisci/manifest-aosp.xml") + " and are put back by the step «aosp-fissa» of "
         + c("ricostruisci.sh") + " (" + rif("What is pinned and what is not") + ").") + \
    p("Branch tag to build for production: the project records " + c("android17-release") + " in " + c("versioni") + " (key " + c("AOSP_RAMO") + ") "
      "and 1084 projects in the manifest (key " + c("AOSP_PROGETTI") + ").")

# ── 10.7 ─────────────────────────────────────────────────────────────────────
S7 = p("The project lives in a git repository; the AOSP tree is a different, huge tree. Three scripts move our sources into it.", lead=True) + \
    table(["Script", "Role"], [
        [c("script/invia-progetto.sh"), "from a git clone elsewhere (a development tablet or a laptop) to the build machine: " + c("git push") + " to the machine's copy of the project, then writes a version marker and runs " + c("sincronizza.sh") + " and its check (last line COPIE: SI or NO). It refuses to run with uncommitted changes in tracked files. On the build machine itself there is nothing to push and it only synchronises."],
        [c("script/sincronizza.sh"), "copies, with rsync, the project into the places the build and the tools read from. Each destination is an exact mirror of its source (rsync with delete, limited to that folder), so what is removed from the project disappears from the tree. " + c("--prova") + " shows what would change, " + c("--verifica") + " checks that the copies are identical."],
        [c("patch-aosp/applica-patch.sh"), "applies, and with " + c("--togli") + " removes, our patches to AOSP (" + c("patch-aosp/") + ", one folder per component). Idempotent: an already applied patch is recognised and skipped; if a patch does not apply (a " + sysf("repo sync") + " changed the sources) it stops with an error before the build starts with half the patches. " + c("--stato") + ", " + c("--verifica") + " and " + c("--elenco") + " (the files the patches touch)."],
    ], "«TAB» — Moving the project into the AOSP tree") + \
    table(["Source in the repository", "Destination"], [
        [c("device/"), sysf("device/chuwiandroid/x86_64/") + " in the AOSP tree"],
        [c("grafica/") + ", " + c("avvio/") + ", " + c("patch-aosp/"), sysf("vendor/chuwiandroid/grafica/") + ", " + sysf(".../avvio/") + ", " + sysf(".../patch-aosp/")],
        [c("hal/") + "&lt;name&gt;" + sysf("/"), sysf("vendor/chuwiandroid/<name>/")],
        [c("app/") + "&lt;name&gt;" + sysf("/"), sysf("vendor/chuwiandroid/<name>/")],
        [c("live/diagnosi/"), sysf("vendor/chuwiandroid/diagnosi/")],
        [c("script/"), "the scripts' folder under the work root, from which the build and test scripts are started; " + c("script/dopo-riavvio.sh") + " also goes to the work root"],
        [c("kernel/"), "the kernel work folder under the work root; the folders " + sysf("src/") + ", " + sysf("out/") + " and " + sysf("esterni/") + " (sources, products and caches) are never touched"],
    ], "«TAB» — What sincronizza.sh copies where") + \
    ul([
        "<b>Names are unique.</b> A component name must be unique between " + c("hal/") + " and " + c("app/") + " and different from grafica, avvio and patch-aosp.",
        "<b>Not copied.</b> " + c("analisi/") + ", " + c("prove/") + " and the top-level documents are not copied to the tree.",
        "<b>Generated, not in git.</b> The " + sysf("prebuilt/") + " folders of the components (Mesa drivers, libcamera, browser APKs, kernel modules) are produced on the machine and are not touched by the mirror. "
        "Folders of the tree that the project no longer has are removed (reported as «ORFANA» with " + c("--prova") + "), but their " + sysf("prebuilt/") + " is kept.",
        "<b>Patches and the shared tree.</b> Patches are applied just before a build that needs them. Where the tree is shared with other work, the catalogue (CMP-12) asks to remove them afterwards with " + c("--togli") + "; the script is idempotent either way.",
    ])

# ── 10.8 ─────────────────────────────────────────────────────────────────────
S8 = p("AOSP builds are heavy, so the machine runs one at a time. " + c("script/coda-build.sh") + " " + sysf("<label> -- <command>") + " runs the command while holding a lock; "
       "a second caller waits in line, or with " + c("--subito") + " exits at once with code 75. Who holds the lock is written in a small info file. The command starts in the root of the AOSP "
       "tree whatever the current folder is, and inherits the environment plus " + c("CHUWI_CODA_BUILD") + " = the process id of the queue (used by " + c("prepara-tablet.sh") + " to recognise that the build lock is its own).", lead=True) + \
    h4("compila.sh") + \
    p(c("script/compila.sh") + " " + sysf("<target> [jobs]") + " is the usual way to build. It detaches into the background, passes through the queue, and runs "
      + sysf("source build/envsetup.sh") + ", " + sysf("lunch <target>") + " and " + sysf("m -j<jobs>") + ". It samples the memory of the whole system every 10 seconds and at the end reports the total time "
      "(queue wait included), the size of the output folder and the peaks of RAM and swap. " + c("--elenco") + " lists the lunch targets without building.") + \
    term("""$ script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug $(nproc)
$ script/compila.sh --stato
$ OUT_DIR=out-zero script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug $(nproc)   # a clean build in a separate folder""",
         "Our image (the lunch target is product-release-variant); the patches are applied just before, see above") + \
    table(["Part of the target", "Value", "Meaning"], [
        ["product", c("chuwiandroid_x86_64"), "defined by " + c("device/chuwiandroid_x86_64.mk") + " (the only entry of " + c("COMMON_LUNCH_CHOICES") + " in " + c("device/AndroidProducts.mk") + ")"],
        ["release", c("aosp_current"), "the AOSP release configuration; ours adds a release-config folder (" + c("device/release/") + ") with the flag values we need"],
        ["variant", c("userdebug"), "debuggable build; the delivery image is still userdebug, with adb closed (" + rif("Build variants and switches") + ")"],
    ], "«TAB» — The lunch target of the image") + \
    ul([
        "<b>The output.</b> Products are written under the output folder, in " + sysf("target/product/chuwiandroid_x86_64") + ": the kernel, " + sysf("ramdisk.img") + ", " + sysf("vendor_ramdisk.img")
        + ", " + sysf("super_empty.img") + " and the images " + sysf("system.img") + ", " + sysf("vendor.img") + ", " + sysf("product.img") + ", " + sysf("system_ext.img") + ", " + sysf("system_dlkm.img")
        + " (plus " + sysf("super.img") + " and " + sysf("kernel_cmdline.txt") + ").",
        "<b>The reference target.</b> The emulator target " + c("sdk_phone64_x86_64-aosp_current-userdebug") + " is built to check the tools and the emulator (" + rif("The QEMU-first method") + "); it needs "
        + c("BOARD_EMULATOR_DYNAMIC_PARTITIONS_SIZE=2684354560") + " or its " + sysf("super.img") + " does not fit.",
        "<b>Do not nest.</b> " + c("compila.sh") + " itself goes through the queue, so it cannot be started inside a " + c("coda-build.sh") + " job: it would wait for its own lock (CMP-14). Inside a job write the "
        + sysf("source build/envsetup.sh && lunch ... && m ...") + " sequence directly.",
        "<b>Build date.</b> An incremental build does not refresh " + sysf("ro.build.date") + " (CMP-11); to tell two images apart use the sha256 of the image, not the build date.",
    ])

# ── 10.9 ─────────────────────────────────────────────────────────────────────
S9 = p("The product is a set of components, each a folder with its own pieces: a product fragment, board fragment, SELinux policy folders, init scripts, overlays. "
       + c("device/raccolta.mk") + " is the collector, included both by " + c("device/chuwiandroid_x86_64.mk") + " and by " + c("device/chuwiandroid_x86_64/BoardConfig.mk") + ": "
       "it finds every folder of the device tree and of " + sysf("vendor/chuwiandroid/") + " that is not excluded, and the product picks up their " + c("frammento-prodotto.mk") + ", "
       + c("frammento-board.mk") + " and " + c("sepolicy/") + " by itself.", lead=True) + \
    table(["Name", "Meaning"], [
        [c("CHUWI_DEVICE_DIR"), "the device-tree folder in the AOSP tree (" + sysf("device/chuwiandroid/x86_64") + ")"],
        [c("CHUWI_COMPONENTI_ESCLUSI"), "list of component names (space separated) left out of every collection point: product and board fragments, SELinux policy, manifest, and the presence tests that switch " + c("device/grafica-software.mk") + " and " + c("device/audio-stub.mk") + " on or off. An excluded component counts as absent. Example: " + c("CHUWI_COMPONENTI_ESCLUSI=grafica m ...") + ". Soong still reads the Android.bp files of an excluded component."],
        [c("chuwi-raccogli"), "make function " + sysf("$(call chuwi-raccogli,<path>)") + ": the existing files or folders of that relative path in every non-excluded component"],
        [c("chuwi-ha-frammento"), "make function: non-empty when a component has a product fragment"],
    ], "«TAB» — The collector in device/raccolta.mk") + \
    p("This is what makes the variants below possible: a variant is mostly a list of components left out, never a pile of conditionals inside the components. "
      "Adding a component is adding a folder with a fragment; no central list has to change. The package list of the image itself is controlled by "
      + c("device/pacchetti/elenco-approvato.txt") + " and its commentary " + c("device/pacchetti/ELENCO.md") + "; " + c("script/prove/controllo-pacchetti.sh") + " compares an image with it (" + rif("The catalogue of test scripts") + ").") + \
    note("Where the architecture of the product (what each component contains) is explained, see " + rif("Overall architecture") + ". This chapter only describes how the pieces are selected at build time.")

# ── 10.10 ────────────────────────────────────────────────────────────────────
S10 = p("Three kinds of image come out of the same tree: the <b>development</b> image, the <b>friends</b> image and the <b>delivery</b> image. They differ in "
        "which components are present and in whether adb is open. The choice is made with build variables in the environment of " + c("compila.sh") + " (and, "
        "for the preparation step, of " + c("prepara-tablet.sh") + ").", lead=True) + \
    table(["", "Development", "Friends (" + c("CHUWI_IMMAGINE_AMICI=true") + ")", "Delivery (" + c("CHUWI_CONSEGNA=true") + ")"], [
        ["adb", "open, also over the network (port 5555 when " + sysf("ro.adb.secure") + " is 0)", "closed: " + sysf("ro.adb.secure=1") + ", authorisation required, no network adb", "same as friends"],
        ["Diagnostica app and the " + sysf("RAPPORTI") + " partition", "yes", "no", "no"],
        ["Black box recorder (kmsg, logcat, snapshots) and the " + sysf("chuwi-log") + " partition", "yes, with the Segnalibro (bookmark) tile", "yes, invisible: no tile, no app", "no (component excluded)"],
        ["Diagnosis channel (" + c("live/diagnosi/") + ")", "yes", "yes", "no (component excluded)"],
        ["Demo video clip of the VLC fragment", "yes", "no", "no"],
        ["Firefox, VLC, AOSP INSTALLER", "yes", "yes", "yes"],
        ["Used for", "tests in QEMU, work on the tablet", "images given to testers on real tablets", "the published release"],
    ], "«TAB» — The three variants of the image") + \
    p("How the variables chain: " + c("CHUWI_CONSEGNA=true") + " sets " + c("CHUWI_IMMAGINE_AMICI") + " to true and adds " + sysf("scatola-nera diagnostica diagnosi") + " to "
      + c("CHUWI_COMPONENTI_ESCLUSI") + "; " + c("CHUWI_IMMAGINE_AMICI=true") + " adds " + sysf("diagnostica") + " and sets " + sysf("ro.adb.secure=1") + " in the product properties "
      "(all in " + c("device/raccolta.mk") + " and " + c("device/chuwiandroid_x86_64.mk") + "). The black box fragment (" + c("app/scatola-nera/frammento-prodotto.mk") + ") drops only its tile and app "
      "when the friends variable is true. The stick image is shaped to match: " + c("live/crea-immagine-live.sh") + " takes " + c("--amici") + " (no RAPPORTI partition) and " + c("--consegna") + " (no chuwi-log, no RAPPORTI).") + \
    table(["Variable", "Default", "Effect"], [
        [c("CHUWI_CONSEGNA"), "false", "delivery image (above); " + c("prepara-tablet.sh") + " has the matching " + c("--consegna") + " option"],
        [c("CHUWI_IMMAGINE_AMICI"), "false", "friends image (above); " + c("prepara-tablet.sh") + " has " + c("--amici")],
        [c("CHUWI_COMPONENTI_ESCLUSI"), "empty", "components to leave out (previous section)"],
        [c("CHUWI_DIAGNOSTICA"), "1", "0: no Diagnostica app in the image (also " + c("chuwi.diagnostica=0") + " on the kernel command line turns it off at run time)"],
        [c("CHUWI_SCATOLA_NERA"), "1", "0: no black box in the image, " + sysf("ro.vendor.chuwi.scatola_nera=0") + " (also " + c("chuwi.scatola_nera=0") + " on the command line)"],
        [c("CHUWI_INSTALLA"), "1", "0: no AOSP INSTALLER app"],
        [c("CHUWI_PRIMO_AVVIO"), "0", "1: the first-run screen is in the image; off in the live system because it would reappear at every start"],
        [c("CHUWI_PACCHETTI_EXTRA"), "Provision", "extra packages appended to the product package list"],
        [c("CHUWI_SECONDA_ONDATA"), "unset", "true: tries to remove three more telephony packages (CarrierConfig, TeleService, TelephonyProvider)"],
        [c("CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI"), "true", "false for a product with no built-in cameras: no camera features, no APEX, no service"],
        [c("CHUWI_SENSORI_FUNZIONI"), "accelerometer", "the sensor features declared; add " + sysf("light") + " or " + sysf("gyroscope") + " for a device that has them"],
        [c("CHUWI_ROTAZIONE_LOG"), "0", "1: rotation diagnosis logging (development only)"],
        [c("CHUWI_FIRMWARE_ESCLUDI"), "empty", "top-level folders of the firmware to leave out (read by " + c("kernel/prepara-per-aosp.sh") + "), for example a family of chips the target does not have"],
        [c("CHUWI_MODULI_PREBUILT"), "see the script", "folder where " + c("prepara-per-aosp.sh") + " lays kernel, modules and firmware, and from which the build reads them"],
        [c("CHUWI_VERSIONE"), "1.0", "version used in the delivery image file name (read by " + c("prepara-tablet.sh") + ")"],
    ], "«TAB» — Build variables") + \
    note("Which of these exist in the repository is checked mechanically when this manual is generated. The variables of the test scripts (" + c("QEMU_*") + ", " + c("LIVE_*") + " and so on) are not build switches and are described in " + rif("Testing") + ".")

# ── 10.11 ────────────────────────────────────────────────────────────────────
S11 = p("Several parts of the image cannot be produced by the AOSP build alone, because AOSP has no recipe for them or because the project needs a specific version. "
        "They are prepared before " + c("compila.sh") + " and leave their output in a " + sysf("prebuilt/") + " folder beside the script that made it, which the build then picks up. "
        "None of these steps is repeated for an ordinary change; they are run again when the version of the component changes.", lead=True) + \
    table(["Piece", "Script", "Output", "Notes"], [
        ["Kernel 7.3", c("kernel/compila-kernel.sh") + " [jobs]", sysf("kernel/out/") + " (bzImage, modules)", "if the sources are missing it fetches the tag by itself; merges " + c("kernel/base.config") + " and " + c("kernel/android.config") + ", checks the result with " + c("kernel/controlla-config.sh") + ", applies " + c("kernel/patch/") + "; 6 jobs at low priority; not through the queue"],
        ["Kernel, modules and firmware for AOSP", c("kernel/prepara-per-aosp.sh"), sysf("prebuilt/moduli") + " in the device tree", "lays kernel, uncompressed modules and linux-firmware 20261124 (version and sha256 fixed in the script) where the build reads them; " + c("--senza-firmware") + " skips the firmware"],
        ["Vulkan drivers (ANV, RADV, NVK)", c("grafica/compila-mesa.sh"), sysf("grafica/prebuilt/"), "built with AOSP's own clang and rustc, from the Mesa copy inside the AOSP tree (needs " + sysf("m ndk") + " first); " + c("--da-zero") + " works in a folder that is deleted and recreated; " + c("--driver") + " chooses the drivers"],
        ["libcamera", c("hal/libcamera/prepara-libcamera.sh"), sysf("libcamera/prebuilt/"), "clones the pinned tag, applies our patches, generates code with Meson (seconds); the compilation itself is Soong's. Last line LIBCAMERA SORGENTI: SI"],
        ["System WebView", c("app/browser/scarica-chromium.sh") + ", " + c("app/browser/compila-chromium.sh"), sysf("chromium/src/out/CHUWI/apks/"), "Chromium 159.0.8154.33 built with " + c("app/browser/args.gn") + " (codecs on); 16 jobs"],
        ["Firefox", c("app/browser/scarica-firefox.sh"), "the official APK, checked", "version in " + c("app/browser/VERSIONE-FIREFOX") + " (162.0); signature checked against " + c("app/browser/CERTIFICATO-FIREFOX")],
        ["Browser APKs into the tree", c("app/browser/prepara-browser.sh"), sysf("browser/prebuilt/"), "puts Firefox and the WebView in place; extracts Firefox's native libraries because system apps do not unpack them"],
        ["VLC", c("app/vlc/scarica-vlc.sh"), sysf("vlc/prebuilt/"), "VLC for Android 3.7.1 x86_64, sha256 fixed; the demo clip needs " + sysf("ffmpeg") + " unless cached"],
    ], "«TAB» — Pieces built or fetched outside the AOSP tree") + \
    p("How these steps are strung together for a rebuild from nothing, and which versions are pinned, is the subject of " + rif("Rebuilding from scratch") + ".") + \
    warn("The scripts that live under " + sysf("vendor/chuwiandroid/") + " (Mesa, libcamera, browser, VLC, patches) are run from the copy in the AOSP tree, so " + c("sincronizza.sh") + " must be run before them.")

# ── 10.12 ────────────────────────────────────────────────────────────────────
S12 = p(c("script/prepara-tablet.sh") + " " + sysf("[--consegna | --amici] <name>") + " turns the product folder of a finished build into the image to write on a stick and runs the "
        "start-up tests on it. It works in a new folder " + sysf("lavoro/<name>/") + " (the name must not exist) and refuses to start if the last build did not finish OK, a build is running or queued, "
        "or the test port 5588 is in use. Inside a " + c("coda-build.sh") + " job it runs in the foreground, so that the build lock stays held until the tests are over.", lead=True) + \
    steps([
        "<b>Copy the products</b> " + sysf("kernel kernel_cmdline.txt product.img ramdisk.img super_empty.img system_dlkm.img system_ext.img system.img vendor.img vendor_ramdisk.img") + " (an error if one is missing) and, if present, "
        + sysf("super.img") + "; writes " + sysf("SHA256-prodotti.txt") + ".",
        "<b>Check the variant.</b> With " + c("--consegna") + " it looks in the build's " + sysf("installed-files*.txt") + " for Diagnostica, black box or diagnosis components and stops if any is there "
        "(rebuild with " + c("CHUWI_CONSEGNA=true") + "); with " + c("--amici") + " it requires the black box and forbids Diagnostica and Segnalibro. It writes a marker file (" + sysf("CONSEGNA") + " or " + sysf("AMICI") + ") beside the products, which the general test run reads.",
        "<b>Create the images</b> with " + c("live/crea-immagine-live.sh") + ": the stick image " + sysf("live.img") + " (" + sysf("aosp-live-<version>.img") + " for the delivery variant) with its " + sysf(".sha256") + ", and "
        + sysf("live-seriale.img") + ", the same with the serial console on for tests.",
        "<b>Run the tests</b>, one at a time on port 5588: for development images " + c("prova-live.sh") + ", " + c("prova-live-schermo.sh") + ", " + c("prova-softdep.sh") + ", " + c("prova-bluetooth.sh") + " and "
        + c("prova-diagnostica.sh") + "; for friends and delivery images, whose adb is closed, only " + c("prova-live-seriale.sh") + " (it reads the serial console) (" + rif("Start-up test for closed-adb images") + ").",
        "<b>Summary.</b> One line per test, the sha256 of the image, and the last line " + c("PREPARA TABLET: SI") + " or " + c("PREPARA TABLET: NO") + " with the failed tests.",
    ]) + \
    h4("The stick image") + \
    p(c("live/crea-immagine-live.sh") + " builds a GPT disk image with " + c("avvio/crea-immagine.sh") + " (no root: " + sysf("sfdisk") + ", " + sysf("mkfs.vfat") + " and mtools write straight into the file). "
      "Partitions: the EFI system partition with systemd-boot, its menu, the kernel and the three ramdisks; the five system partitions " + sysf("system") + ", " + sysf("vendor") + ", " + sysf("product") + ", " + sysf("system_ext") + ", "
      + sysf("system_dlkm") + " as separate EROFS partitions (no dynamic " + sysf("super") + ": the zero stage mounts them itself); a 16 MiB " + sysf("metadata") + "; placeholders for " + sysf("super") + " and " + sysf("userdata") + " (the real data partition is in RAM). "
      "Variant partitions: " + sysf("chuwi-log") + " (512 MiB, ext4: black box records) and " + sysf("chuwi-rapporti") + " (64 MiB, FAT32, volume " + sysf("RAPPORTI") + ", readable from Windows). The boot sequence that uses them is in " + rif("Boot chain and the live system") + ".") + \
    table(["Option of crea-immagine-live.sh", "Effect"], [
        [c("--console-seriale"), "adds " + sysf("console=ttyS0 loglevel=7") + " to the kernel command line (test images)"],
        [c("--amici"), "no " + sysf("chuwi-rapporti") + "; " + sysf("chuwi-log") + " stays"],
        [c("--consegna"), "neither " + sysf("chuwi-log") + " nor " + sysf("chuwi-rapporti")],
        [c("--selinux enforcing|permissive"), "diagnosis only; SELinux is enforcing by default"],
        [c("--mostra-tocchi"), "shows touches (debuggable builds)"],
        [c("--cmdline") + ", " + c("--timeout") + ", " + c("--titolo") + ", " + c("--bootloader"), "passed on to " + c("avvio/crea-immagine.sh") + ": extra kernel arguments, boot menu wait, title, boot loader file"],
    ], "«TAB» — Options of the stick image script") + \
    note("Writing the image on a real stick is a separate, user-facing script (" + c("script/scrivi-chiavetta.sh") + ", with its instructions " + c("script/scrivi-chiavetta-istruzioni.md") + "), which refuses unsafe targets; "
         "it is covered in the User Manual.")

# ── 10.13 ────────────────────────────────────────────────────────────────────
S13 = p("The published release 1.0 (file " + sysf("AOSP-17-V1.0.img") + ", 3.4 GB, 12 December 2026) was cut with this sequence. It is the procedure for any later delivery image.", lead=True) + \
    steps([
        "Put the project and the patches in place: " + c("script/sincronizza.sh") + " and " + c("patch-aosp/applica-patch.sh") + " (in the tree it is " + sysf("vendor/chuwiandroid/patch-aosp/applica-patch.sh") + ").",
        "Build with the delivery variable in the environment, through the queue: " + c("CHUWI_CONSEGNA=true script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug $(nproc)") + ". With " + c("OUT_DIR=out-consegna") + " in front the build stays in a separate folder.",
        "Prepare the image: " + c("CHUWI_CONSEGNA=true script/prepara-tablet.sh --consegna <name>") + " (also inside " + c("coda-build.sh") + "). It checks that the products hold nothing of the excluded components, creates " + sysf("aosp-live-1.0.img") + " and its sha256, and runs the serial start-up test.",
        "Check the package list: " + c("script/prove/controllo-pacchetti.sh") + " on the product folder, last line " + c("PACCHETTI: SI") + ".",
        "Check the delivery rules on the image itself: no " + sysf("chuwi-log") + " or " + sysf("RAPPORTI") + " partition; the expected partitions are the ESP, the five system partitions, " + sysf("metadata") + " and the placeholders " + sysf("super") + " and " + sysf("userdata") + ".",
        "Give the file its release name and publish its sha256 beside it.",
    ]) + \
    p("For the 1.0 release the checks that passed were: the install-engine test, the delivery check (no Diagnostica, no black box), the serial start-up test with the delivery option (17.8 s to boot completed), and the package list. "
      "The code of the image was identical to the last friends image that had been proven on the tablets (PIANO.md, status of 12 December 2026).") + \
    tip("A delivery image has closed adb, so none of the tests that log in with adb can run on it: those run on the development or friends build of the same code, and only the serial test runs on the delivery image.")

CHAPTER = ("Building the image", [
    ("The build in one picture", S1),
    ("Build machine requirements", S2),
    ("Measured build times and sizes", S3),
    ("Preparing the build machine with dopo-riavvio.sh", S4),
    ("Conventions shared by the build scripts", S5),
    ("Fetching AOSP with scarica.sh", S6),
    ("Copying the project into the AOSP tree", S7),
    ("The build queue and compila.sh", S8),
    ("The product collector and its components", S9),
    ("Build variants and switches", S10),
    ("Pieces built outside the AOSP tree", S11),
    ("From products to a live image with prepara-tablet.sh", S12),
    ("Cutting a delivery image", S13),
])
