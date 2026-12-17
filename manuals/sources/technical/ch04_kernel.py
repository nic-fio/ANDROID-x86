"""Chapter 4 — The kernel.

What it covers: which kernel and where it comes from, how its configuration is built (a Debian-derived base
plus an Android fragment) and checked, the patches the project applies, the build, how the products are
prepared for AOSP (flat modules, firmware, softdep lines), how modules are loaded by hardware alias at boot,
and the known gaps against the Android common kernels.

Sources in the repository: versioni, kernel/scarica-sorgenti.sh, kernel/compila-kernel.sh,
kernel/prepara-per-aosp.sh, kernel/controlla-config.sh, kernel/base.config, kernel/android.config,
kernel/eccezioni.txt, kernel/patch/ (every group and fotocamere/ORIGINE.md), kernel/prova/,
kernel/prova-kernel-qemu.sh, device/moduli/, PROBLEMI.md (KER family, AVV-01, AVV-17), FATTIBILITA.md.
"""
from build import (arrow, box, c, code, fig, flow, note, p, rif, sysf, table, term, tip, ui, warn, zone)

PIPE = flow([
    ("Tag v7.3", "git.kernel.org", "grey"),
    ("Patches", "16, in groups", "navy"),
    ("Config merge", "base + android", "blue"),
    ("Build", "bzImage + modules", "blue"),
    ("Prepare", "flat .ko, firmware", "navy"),
    ("AOSP image", "/vendor/lib/modules", "light"),
], "«FIG» — From the kernel.org tag to the modules in the image", "The kernel pipeline")

S1 = p("The kernel is <b>Linux 7.3</b>, built by the project outside the AOSP tree from the unmodified tag " + c("v7.3") + " plus sixteen small patches. Google's own Android 17 kernels "
       "are 6.12 and 6.18 builds, and the Android common kernel carries many changes that mainline does not have; the project chose a current mainline kernel because the hardware it targets "
       "(a 2023-24 Intel tablet with MIPI cameras, a new Wi-Fi card, a Meteor Lake graphics unit) needs recent drivers, and found that the Android 17 userspace runs on it with a short list of known gaps.",
       lead=True) + PIPE + \
    table(["Item", "Value", "Source"], [
        ["Tag and commit", c("v7.3") + ", commit " + c("c03c1a14507dfaf8b856c2608f9ac216021fc222") + " (18 October 2026)", c("versioni") + ", " + c("kernel/scarica-sorgenti.sh")],
        ["Where from", "The mainline repository on git.kernel.org; <code>git clone --depth 1</code> of the tag, check of the commit, <code>rsync</code> without <code>.git</code>, <code>make mrproper</code>. Ends with " + c("SORGENTI KERNEL: SI"), c("kernel/scarica-sorgenti.sh")],
        ["Release string", c("7.3.0-aosp-live") + ": <code>CONFIG_LOCALVERSION</code> is <code>-aosp-live</code>. VINTF checks need three numbers in the release, so “7.3” alone would fail (KER-09)", c("kernel/android.config")],
        ["Compiler", "The build machine's <code>gcc</code> (not AOSP's clang). Options that depend on clang are therefore on the exceptions list", c("kernel/compila-kernel.sh")],
        ["Config", c("kernel/base.config") + " (about 11,000 lines) merged with " + c("kernel/android.config") + " (about 540 lines)", c("kernel/compila-kernel.sh")],
        ["Firmware", "linux-firmware 20261124 (the kernel.org archive, its SHA-256 written in the script and checked at download) plus the AOSP subset of " + sysf("external/linux-firmware"), c("kernel/prepara-per-aosp.sh")],
        ["Build time", "33 min 32 s with 6 jobs on the build machine (27 November 2026): a 14 MB <code>bzImage</code> and 3511 modules of 358 MB", "build log"],
    ], "«TAB» — The kernel at a glance") + \
    warn("Linux 7.3 is outside the combinations Google proves for Android 17: Google tests up to 6.18 and publishes an empty required-options list for 6.18 in the snapshot of the tree. Android 17 prints a notice "
         "at boot that the kernel is not an LTS one but does not block (KER-01, KER-11, KER-17). Everything that depends on the Android common kernel is listed at the end of this chapter.", "Outside the proven set.")

S2 = p("The configuration is the result of a merge, and the merge is checked. " + c("kernel/base.config") + " is the starting point: Debian 13's 6.12.113 configuration migrated to 7.3 with every driver kept, so that "
       "unknown hardware finds its driver. " + c("kernel/android.config") + " is a fragment of 24 numbered sections that turn on what Android needs and turn off what harms it.", lead=True) + \
    table(["Step", "Command", "What it gives"], [
        ["Merge", sysf("scripts/kconfig/merge_config.sh -m base.config android.config"), "The fragment wins over the base where they overlap"],
        ["Complete", sysf("make olddefconfig"), "New 7.3 options at their defaults"],
        ["Check", c("kernel/controlla-config.sh"), "Compares the final <code>.config</code> with AOSP's required options for 6.12 (<code>kernel/configs/b/android-6.12</code>) and prints " + c("CONFIG: OK") + " when the only differences are in " + c("kernel/eccezioni.txt")],
    ], "«TAB» — From two files to one configuration") + \
    table(["Sections", "What the fragment sets"], [
        ["1–2", "Identity (<code>-aosp-live</code>); modules are <b>uncompressed and unsigned</b>: Android's ueventd and libmodprobe cannot decompress or verify them (KER-06)"],
        ["3–4", "Built in, because the root file system and the disks need them before any module can load: ext4, erofs, f2fs, vfat, overlayfs, loop, device-mapper, zram, fs-verity; NVMe, SATA, SCSI, MMC, VMD, xHCI/EHCI, USB storage and UAS, virtio"],
        ["5", "Binder: the C driver with binderfs, devices <code>binder,hwbinder,vndbinder</code>. The device list must not be empty or <code>/dev/binder</code> cannot be opened; the Rust Binder is off because it broke audio (KER-07)"],
        ["6–8", "Memory (memfd, userfaultfd, PSI, dmabuf heaps, memory cgroups), cgroups including the v1 controllers Android still uses (cpuset, uclamp), and BPF"],
        ["9", "SELinux as the only security module, with the usual hardening; the Debian module order did not load the policy (KER-10)"],
        ["10–12", "Netfilter and IPsec built in (they cannot be loaded by alias: KER-18); input, USB gadget, audio, HID; miscellaneous and diagnostics"],
        ["13–15", "Options kept off on purpose; the camera drivers (IPU6 and the GC5035 and GC8034 sensors, all modules); <code>simpledrm</code> built in so there is always a framebuffer"],
        ["16–24", "BTF; no <code>mousedev</code>; <code>vkms</code> as a module for the no-GPU fallback; no Intel PXP (KER-28); IIO software test devices and the Wacom I2C pen; Intel's new Wi-Fi mode driver; exFAT built in (KER-24) and a power test module; the <code>vimc</code> virtual camera for QEMU tests; the DW9714 focus motor (KER-30)"],
    ], "«TAB» — The sections of " + "android.config") + \
    p("<b>Why everything is a module.</b> The base keeps about 3,500 options as modules and 2,650 built in. The built-in set is what mounting the root and starting Android needs; hardware drivers are modules "
      "so that one kernel serves many machines and the memory cost of unused drivers is nil. A consequence is that anything that <i>asks the kernel to load a module on demand</i> does not work on Android, "
      "which has no modprobe path: " + sysf("CONFIG_STATIC_USERMODEHELPER_PATH") + " is empty. File systems, netfilter matches and crypto algorithms are therefore built in, and the drivers that call "
      + sysf("request_module") + " get explicit help (" + rif("Preparing the products for AOSP") + ").") + \
    table(["Required by AOSP and absent here", "Effect"], [
        [sysf("ASHMEM"), "Removed from the kernel in 5.18; libcutils uses memfd, switched on by the system property " + sysf("sys.use_memfd") + " (KER-04)"],
        [sysf("DM_DEFAULT_KEY"), "Only for metadata encryption, which the live system does not use"],
        [sysf("UID_SYS_STATS") + ", " + sysf("CPU_FREQ_TIMES"), "Per-application statistics in BatteryStats are empty; the BPF time-in-state exists instead"],
        [sysf("NETFILTER_XT_MATCH_QUOTA2"), "Data-usage limits and warnings are not available"],
        [sysf("CC_IS_CLANG") + ", " + sysf("CFI_CLANG") + ", " + sysf("LD_IS_LLD"), "The kernel is built with gcc; no control-flow integrity"],
        [sysf("FW_CACHE"), "AOSP wants it off; nouveau selects it, and nouveau stays as a module"],
    ], "«TAB» — The main entries of " + "eccezioni.txt")

S3 = p("The project carries sixteen patches against the mainline tag, in six groups. Each is small, all are applied by " + c("kernel/compila-kernel.sh") + ", and the camera group is meant to be removed "
       "when its drivers reach the mainline.", lead=True) + \
    table(["Group", "Patch", "Why it exists"], [
        [c("kernel/patch/cgroup/"), "0001", "A task with " + sysf("CAP_SYS_NICE") + " may move other users' tasks between cgroup v1 groups. Without it Android's process manager gets " + sysf("EACCES") + " about 180 times per boot"],
        [c("kernel/patch/diagnostica/"), "0001", "The Intel Type-C pin assignment code warns on every call on this hardware; the macro is changed to warn once (log noise on the tablet)"],
        [c("kernel/patch/drm/"), "0001", "Allows the dumb-buffer ioctls on render nodes, which the graphics allocator (minigbm) uses when it opens the render node only"],
        [c("kernel/patch/psi/"), "0001", "Unprivileged PSI triggers with one-second windows, for Android's low-memory detector (KER-25)"],
        [c("kernel/patch/schermo/"), "0001", "DRM panel-orientation quirk for the Chuwi Hi10 X1: the 800×1280 panel is mounted rotated; the DMI strings are matched exactly"],
        [c("kernel/patch/fotocamere/"), "0001, 0002", "Drivers for the two GalaxyCore sensors of the Hi10 X1, <code>gc5035</code> and <code>gc8034</code>, which mainline lacks"],
        ["", "0003", "ACPI ids of the two sensors in the IPU bridge so that the camera graph is built"],
        ["", "0004, 0005", "Crop support in the two drivers"],
        ["", "0006, 0007", "A 175.2 MHz link frequency and 2×2 binning for the GC5035 (a lower link rate through binning)"],
        ["", "0008", "Local: drops an argument of the pad operations that 7.3 no longer passes (the earlier patches came from 6.x)"],
        ["", "0009", "IPU6: limits the CPU idle latency to 100 µs while streaming; without it the input FIFO overflows on the N100"],
        ["", "0010", "IPU6: re-authenticates the firmware after resume without runtime PM of the child device"],
        ["", "0011", "The sensors are powered down and up around system sleep (S3)"],
    ], "«TAB» — The kernel patches and the reason for each") + \
    p("The camera series comes from the project author's separate repository of Hi10 X1 camera patches (see " + c("kernel/patch/fotocamere/ORIGINE.md") + " for the commit and for the originals kept in "
      + c("kernel/patch/fotocamere/originali/") + "). The patches are carried here so that the kernel can be rebuilt from a clean tag with nothing outside the repository. When a patch is applied the script copies it to " + sysf("src/.chuwi-patch") + ": if the set changes, it unapplies the old ones and applies the new set from the start.") + \
    note("A patch that changes behaviour rather than adds a driver is listed here with its reason on purpose: a mainline kernel with a different cgroup rule, a different PSI rule and a different render-node rule is the "
         "main place where the project departs from what Google tests, and each departure must be possible to defend.", "Why the reasons are written down.")

S4 = p("The build is one script. It is started on the build machine, detaches into the background, runs at low priority so that it can share the machine, and leaves its state in a file that " + sysf("--stato")
       + " prints.", lead=True) + \
    table(["Step", "What happens"], [
        ["0", "If the source folder is missing, " + c("kernel/scarica-sorgenti.sh") + " creates it from the pinned tag; then every patch of " + c("kernel/patch/*/*.patch") + " is applied in order, once"],
        ["1", "The two configuration files are merged and completed (" + rif("The kernel configuration and its checks") + ")"],
        ["2", c("kernel/controlla-config.sh") + " compares the result with AOSP's required options"],
        ["3", "<code>make -j&lt;jobs&gt; bzImage modules</code> at <code>nice 10</code>; default 6 jobs"],
        ["4", "<code>modules_install</code> with <code>INSTALL_MOD_STRIP=1</code> into an output folder; <code>depmod</code> is run"],
        ["5", "Elapsed time, sizes and the release string are written to the state file"],
    ], "«TAB» — The steps of compila-kernel.sh") + \
    term("$ bash kernel/compila-kernel.sh            # 6 jobs, in the background\n"
         "$ bash kernel/compila-kernel.sh 10         # 10 jobs\n"
         "$ bash kernel/compila-kernel.sh --stato    # where it is, and the last lines of the log\n"
         "$ bash kernel/prepara-per-aosp.sh          # then, copy everything where AOSP reads it", "Building the kernel") + \
    p("The script requires <code>make gcc flex bison bc rsync depmod python3 git</code> on the host and refuses to start otherwise. It does not go through the queue that serialises AOSP builds (" + c("script/coda-build.sh") + ")"
      ": a kernel build is much lighter and is run with few jobs so that it can proceed while something else builds.") + \
    tip("Test rigs for the kernel exist outside the full image: " + c("kernel/prova-kernel-qemu.sh") + " starts the new kernel in QEMU with a minimal init (" + c("kernel/prova/init-minimo.c") + "), "
        + c("kernel/prova/prova-drm.c") + " exercises the graphics device from user space, " + c("kernel/prova/backlight-finto/") + " is a fake backlight module for testing the brightness path, and "
        + c("kernel/prova-secco-aosp.sh") + " dry-runs the AOSP side without a build. " + c("kernel/componi-prodotti-prova.sh") + " builds a product folder from an older image and the new kernel, to try a kernel without a full AOSP build.",
        "Rigs.")

S5 = p("<code>kernel/prepara-per-aosp.sh</code> takes the kernel build and puts into the device folder what AOSP reads: the kernel, the modules (as a <i>flat</i> list of <code>.ko</code> files), the firmware and the "
       "lists that the build and the checks need. The result is not in git: it is the folder " + sysf("device/chuwiandroid/x86_64/prebuilt/moduli/") + ".", lead=True) + \
    table(["Output", "What it is"], [
        [sysf("kernel"), "The bzImage that becomes the product's kernel"],
        [sysf("moduli/*.ko"), "All modules, flat (no sub-folders: ueventd reads one folder), uncompressed, stripped"],
        [sysf("firmware/"), "The whole linux-firmware tree (kept in full by the owner's decision of 4 December 2026, about 3115 MiB in the image), plus the AOSP subset"],
        [sysf("firmware.stamp") + ", " + sysf("firmware.list") + ", " + sysf("firmware.esclusi") + ", " + sysf("firmware.moduli-aosp"), "The firmware version and checksum; the files to copy; the files with spaces in the name, which a copy rule cannot carry; the firmware modules AOSP already builds (KER-27)"],
        [sysf(".find-ignore"), "Hides the prebuilt folder from Soong's source scan (it contains thousands of files)"],
    ], "«TAB» — What prepara-per-aosp.sh writes") + \
    p("<b>Why firmware is not shrunk.</b> The firmware is the single largest part of the image: it is the reason why the system partitions are about 2.9 GiB and why RAM mode needs about 5 GiB. Keeping it "
      "whole means an unknown Wi-Fi, graphics or sound card finds its firmware. The variable " + c("CHUWI_FIRMWARE_ESCLUDI") + " (a list of top-level entries such as <code>qcom</code>) exists to build a smaller private image; the default is the complete package.") + \
    p("<b>The softdep lines.</b> Because the Android kernel cannot call modprobe, a driver that asks for another module (" + sysf("request_module") + ") fails. The script adds a <i>softdep</i> record to the "
      "metadata of the right modules, which the AOSP <code>depmod</code> turns into lines of " + sysf("modules.softdep") + "; the loader then brings the helper module in together with the driver.") + \
    table(["Driver", "Helper modules", "Relation", "Why (KER-21, KER-19)"], [
        [sysf("iwlwifi"), sysf("iwlmvm") + ", " + sysf("iwldvm") + ", " + sysf("iwlmld"), "post", "The Intel Wi-Fi core asks for the “operation mode” module after the firmware is read; without it " + sysf("wlan0") + " does not appear"],
        [sysf("brcmfmac"), sysf("brcmfmac-wcc") + ", " + sysf("-cyw") + ", " + sysf("-bca"), "post", "The vendor-specific module is requested by the probe"],
        [sysf("mac80211"), sysf("ccm"), "pre", "The WPA2 (CCM) cipher is allocated through the crypto API, which asks for the module by name"],
        [sysf("snd_hda_intel") + ", " + sysf("snd_soc_hdac_hda"), "every " + sysf("snd_hda_codec_*"), "pre", "The HDA controller looks for a codec driver during probe; if the codec modules are not already loaded the sound card never appears (the ALC269 module of the tablet arrived 12 s too late)"],
    ], "«TAB» — The module dependencies that the kernel cannot satisfy by itself") + \
    p("The script checks its own work: it parses the generated <code>modules.softdep</code> with the same rules as AOSP's <code>libmodprobe</code> (at least four entries per line, a single space between words, a first word "
      "of <code>softdep</code>), looks for cycles between <code>pre:</code> and hard dependencies, and verifies that the lines it intended are present. The syntax is strict: a bad line is silently dropped by "
      "the loader with a warning on the log (KER-22).")

S6 = p("The loader is Android's <code>ueventd</code>. It is not enabled for this by default, so the project switches it on; the rest is a consequence of what the kernel and AOSP allow.", lead=True) + \
    table(["Setting", "Where", "Effect"], [
        [sysf("modalias_handling enabled"), c("device/moduli/ueventd.rc"), "ueventd loads the module that matches the " + sysf("MODALIAS") + " of every device it sees, from the alias table of " + sysf("/vendor/lib/modules") + ". Without it nothing is loaded by hardware (KER-12)"],
        [sysf("parallel_restorecon enabled"), c("device/moduli/ueventd.rc"), "The SELinux relabelling of the device nodes is done in parallel; the parallel main loop of ueventd was tried and removed because on QEMU it left <code>/dev/dri</code> empty (AVV-17)"],
        [sysf("BOARD_VENDOR_KERNEL_MODULES_LOAD := false"), c("device/moduli/frammento-board.mk"), "No fixed <code>modules.load</code>: nothing is loaded blindly"],
        ["Module blocklist", c("device/moduli/blocklist.txt"), sysf("vkms") + ", " + sysf("intel-ish-ipc") + ", " + sysf("snd-aloop") + ", " + sysf("snd-pcsp") + ", " + sysf("pcspkr") + " are not loaded by alias (KER-32: the list also holds for alias loading)"],
        ["Backlight permissions", c("device/moduli/ueventd.rc"), sysf("/sys/class/backlight/*/brightness") + " and " + sysf("bl_power") + " are made writable by the system user"],
        ["ISH", c("device/moduli/init.moduli.rc"), "The Intel Sensor Hub driver is blocklisted (its probe could hold ueventd for 7.8 s on the tablet) and then loaded in the background on <code>init</code>, before the sensor service searches for devices (AVV-17, SEN-01)"],
        ["Kernel command line", c("device/moduli/cmdline.txt"), sysf("firmware_class.path=/vendor/firmware") + " so the kernel finds the firmware in the vendor partition"],
    ], "«TAB» — How the modules reach the running system") + \
    p("<b>What loads when.</b> The kernel registers a device and sends a uevent with its alias. During the cold boot, ueventd replays all existing devices; for each it asks the module loader for the alias and loads the "
      "module and its dependencies from " + sysf("modules.dep") + " (and the soft ones from " + sysf("modules.softdep") + "). Modules that no device announces (file systems, network matches, crypto) are built "
      "in: nothing would ever ask for them (KER-18). The firmware, which is never compressed, is read by the kernel through the " + sysf("firmware_class.path") + " above (KER-14).") + \
    warn("Boot order is fragile on a machine with many drivers: on Android-x86 a pin-control module loaded before the I2C bus broke the keys. The project relies on dependency information and on measured behaviour: "
         "the tablet and a virtual machine with several graphics devices were tried, other machines were not (AVV-01 is still listed as open for this reason).", "A thing to test on every new machine.")

S7 = p("The gaps are the places where Android's common kernel does something that mainline does not. They were found by reading the kernel requirements of Android 17 against the configuration and by running the "
       "system; none blocks the live system, and each is listed with its effect.", lead=True) + \
    table(["Missing feature", "Effect", "Handled by"], [
        ["ashmem", "None for apps", "memfd and the system property " + sysf("sys.use_memfd") + " (KER-04)"],
        ["incfs and fuse-bpf", "Incremental installs and some app file access features are absent", "Known gap (KER-16)"],
        ["dm-user", "No virtual A/B snapshots; the image has no A/B", "Not applicable"],
        ["xt_quota2, per-app statistics", "Data-usage limits and per-app battery statistics are empty", "Known gap (KER-16)"],
        ["Rust Binder", "Not used; it broke audio in testing", "C Binder with binderfs (KER-07)"],
        ["Compressed modules and firmware", "Not loadable by ueventd or libmodprobe", "Everything is uncompressed (KER-06, KER-14)"],
        ["Kernel LTS status", "Android prints a warning that 7.3 is not LTS", "No action (KER-17)"],
    ], "«TAB» — What the mainline kernel does not have for Android") + \
    p("A new kernel version is adopted by changing the tag in " + c("versioni") + " and in " + c("kernel/scarica-sorgenti.sh") + ", rebuilding, running the configuration check and the QEMU rigs, and then building the image: "
      "the steps are the same every time and the first run takes about half an hour of compilation.") + \
    note("Where mainline gains the camera drivers (the project expects it with Linux 7.5), the fotocamere group is removed. Nothing else in the image depends on the patches being present: the "
         "sensors simply stop being found.", "When to drop the camera patches.")

CHAPTER = ("The kernel", [
    ("Which kernel and where it comes from", S1),
    ("The kernel configuration and its checks", S2),
    ("Patches to the kernel", S3),
    ("Building the kernel", S4),
    ("Preparing the products for AOSP", S5),
    ("How modules are loaded by hardware", S6),
    ("Known gaps against the Android common kernel", S7),
])
