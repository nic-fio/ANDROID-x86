"""Chapter 3 — Boot chain and the live system.

What it covers: the disk image (GPT, EFI partition, partitions of the live stick), systemd-boot and the two-entry
menu, the kernel command line and the project's options, stage zero (the live /init), the decision between RAM
and stick, /metadata and /data in the live system, the installed system and the installer engine, and how the
images are built and tested.

Sources in the repository: avvio/crea-immagine.sh, avvio/immagine-da-prodotti.sh, avvio/prova-isolata.sh,
avvio/menu/ (voci.conf, genera-menu.sh, prova-menu.sh, istruzioni-utente.md), live/crea-immagine-live.sh,
live/costruisci-stadio-zero.sh, live/stadio-zero/chuwi-live-init.c, live/prove/, device/live/ (live.rc, sepolicy),
device/cmdline.txt, device/moduli/cmdline.txt, app/installa/ (motore/chuwi-installa.c, init.installa.rc),
script/prepara-tablet.sh, PROBLEMI.md (AVV, LIV families).
"""
from build import (arrow, box, c, code, diamond, fig, flow, note, p, path, rif, sysf, table, term, text, tip, tree, ui, warn, zone)

CHAIN = flow([
    ("UEFI firmware", "Secure Boot off", "grey"),
    ("systemd-boot", "boot manager", "navy"),
    ("Kernel 7.3", "EFI stub, bzImage", "dark"),
    ("Stage zero", "live /init, C", "blue"),
    ("Android init", "first stage, SELinux", "blue"),
    ("Home screen", "SystemUI, launcher", "light"),
], "«FIG» — The boot chain, from the firmware to the home screen", "From power-on to home")

PARTS_FIG = fig(
    zone(10, 8, 880, 150, "GPT of the live stick (disk order, left to right)")
    + box(22, 40, 100, 50, "esp", "FAT32 · EFI", "grey", 12)
    + box(128, 40, 90, 50, "super", "placeholder", "grey", 12)
    + box(224, 40, 90, 50, "system", "erofs", "blue", 12)
    + box(320, 40, 90, 50, "vendor", "erofs", "blue", 12)
    + box(416, 40, 90, 50, "product", "erofs", "blue", 12)
    + box(512, 40, 110, 50, "system_ext", "erofs", "blue", 12)
    + box(628, 40, 120, 50, "system_dlkm", "erofs", "blue", 12)
    + box(754, 40, 126, 50, "userdata", "1 MiB marker", "grey", 12)
    + box(22, 100, 140, 50, "chuwi-log", "ext4 512 MiB", "soft", 12)
    + box(170, 100, 140, 50, "metadata", "ext4 16 MiB", "navy", 12)
    + box(318, 100, 200, 50, "chuwi-rapporti", "FAT32 64 MiB", "soft", 12)
    + text(710, 130, "chuwi-log and chuwi-rapporti are absent from the", 11.5)
    + text(710, 146, "delivery image; the second only exists in development", 11.5),
    900, 170, "«FIG» — The partitions of the live stick; the order on the disk is the order of the GPT entries (placement of metadata is set by the image builder)")

DECISION = fig(
    box(10, 20, 150, 50, "Read the command line", "chuwi.live=…", "navy", 12)
    + diamond(260, 45, 150, 80, "mode = auto?")
    + diamond(480, 45, 150, 80, "RAM large enough?")
    + diamond(700, 45, 150, 80, "copy fast enough?")
    + box(380, 140, 160, 50, "From the stick", "partitions as they are", "grey", 12)
    + box(640, 140, 160, 50, "Copy to RAM", "files on tmpfs, loop devices", "blue", 12)
    + arrow(160, 45, 185, 45) + arrow(335, 45, 405, 45, "#0050C0", False, "yes", 370, 38) + arrow(555, 45, 625, 45, "#0050C0", False, "yes", 590, 38)
    + path([(260, 85), (260, 115), (700, 115), (700, 140)], "#475569", True, "ram", 400, 108)
    + path([(480, 85), (480, 140)], "#B45309", False, "no", 495, 118)
    + path([(700, 85), (700, 100), (460, 100), (460, 140)], "#B45309", False, "no", 600, 94),
    900, 205, "«FIG» — How stage zero decides between RAM and stick (the grey dashed path is an explicit ram request)")

S1 = p("A start from the stick goes through six steps. Four of them are ordinary Android or Linux; two belong to the project: a small boot "
       "manager configuration, and <i>stage zero</i>, a static C program that runs before Android's first-stage init and prepares everything "
       "Android would otherwise expect from a disk it does not have.", lead=True) + CHAIN + \
    table(["Step", "Who runs", "What happens", "Chapter or source"], [
        ["1", "UEFI firmware", "Loads " + sysf("EFI/BOOT/BOOTX64.EFI") + " from the EFI partition of the stick (UEFI fallback path, so no boot entry has to be created in the firmware). "
         "Secure Boot must be off because nothing is signed (AVV-06)", c("avvio/crea-immagine.sh")],
        ["2", "systemd-boot", "Shows the two-entry menu for five seconds, then starts the default entry: the kernel " + sysf("/android/bzImage") + " with the concatenated ramdisks "
         + sysf("/android/ramdisk.img") + " and the command line", c("avvio/menu/voci.conf")],
        ["3", "Linux kernel 7.3", "Starts as an EFI-stub image; unpacks the ramdisk; runs " + sysf("/init") + ". Almost nothing is built in but the storage, file system and Binder code, "
         "so the kernel itself is fast", rif("The kernel")],
        ["4", "Stage zero", "Finds the stick, decides RAM or stick, creates one device-mapper device per partition, builds " + sysf("/metadata") + " and a zram device for " + sysf("/data")
         + ", writes the first-stage fstab and executes " + sysf("/init.android"), c("live/stadio-zero/chuwi-live-init.c")],
        ["5", "Android first-stage init", "Mounts " + sysf("system") + ", " + sysf("vendor") + ", " + sysf("product") + ", " + sysf("system_ext") + " and " + sysf("system_dlkm")
         + " from the nodes stage zero made, switches to the real root, loads SELinux policy (enforcing), starts second-stage init", "AOSP"],
        ["6", "Second-stage init", "ueventd loads the modules by hardware alias, our choosers set graphics, screen and audio properties, zygote and system_server start, the launcher appears",
         rif("Hardware support")],
    ], "«TAB» — The six steps from power-on to the home screen") + \
    p("<b>Times.</b> The reference virtual machine with KVM and a direct kernel boot reaches the home screen in about 5.4 s. The complete chain of the delivery "
      "image, started from a disk image and measured through the serial console by " + c("live/prove/prova-live-seriale.sh") + ", took 17.8 s. These are QEMU figures: on a real "
      "tablet the copy of the system to RAM from the stick decides the time, and a slow stick can make it much longer (LIV-24, " + rif("Stage zero and the choice between RAM and stick") + ").") + \
    note("Stage zero is the only part of the chain that is the project's invention. Everything else uses a standard component: the UEFI stub in the kernel, "
         "systemd-boot for the menu, AOSP's own first-stage mount and SELinux load. The design goal is that <i>the same Android partitions</i> boot from "
         "the live stick, from the stick without copying, and from an installed disk, with only the very first program changed.", "Why a stage zero.")

S2 = p("<code>avvio/crea-immagine.sh</code> builds a complete bootable disk image from the products of an AOSP build and the project's kernel: a GPT "
       "table, an EFI partition with the boot manager, the kernel and the ramdisks, and the Android partitions. It needs no root: " + sysf("sfdisk")
       + ", " + sysf("mkfs.vfat") + " and mtools write directly into the image file. " + c("live/crea-immagine-live.sh") + " is the wrapper that builds "
       "the <i>live</i> image from it.", lead=True) + PARTS_FIG + \
    table(["Partition", "Type", "Size", "Content"], [
        [sysf("esp"), "FAT32, EFI System", "contents + 32 MiB, at least 64 MiB", "systemd-boot, " + sysf("loader/loader.conf") + ", the entries, " + sysf("android/bzImage") + " and " + sysf("android/ramdisk.img")
         + ". The cluster size is chosen so that the file system has at least 65 525 clusters, which UEFI firmware requires of FAT32"],
        [sysf("super"), "Linux data", "a few KiB", "A placeholder (" + sysf("super_empty.img") + "): the image builder demands one, but the live system never mounts it"],
        [sysf("system") + ", " + sysf("vendor") + ", " + sysf("product") + ", " + sysf("system_ext") + ", " + sysf("system_dlkm"), "Linux data", "image sizes", "The five read-only erofs partitions of the AOSP build, written one per partition"],
        [sysf("userdata"), "Linux data", "1 MiB", "A marker only. In the live system " + sysf("/data") + " is a zram device, so nothing is stored here"],
        [sysf("metadata"), "Linux data", "16 MiB", "An ext4 file system formatted when the image is built (first-stage init does not format it), copied to RAM at boot"],
        [sysf("chuwi-log"), "Linux data", "512 MiB", "ext4; the black box writes its logs here. Development and friends images only"],
        [sysf("chuwi-rapporti"), "Microsoft basic data", "64 MiB", "FAT32, volume label " + sysf("RAPPORTI") + ", last on the disk so that the other numbers do not move; Windows gives it a drive letter. Development image only"],
    ], "«TAB» — The partitions of the live image") + \
    p("<b>No fixed device name.</b> The builder gives the EFI partition a random partition UUID and passes it to the kernel as " + c("androidboot.boot_part_uuid")
      + ". Android's first-stage init and stage zero look for the partition carrying that UUID, take the disk that contains it and create "
      + sysf("/dev/block/by-name/<name>") + " links from the GPT names. The same image therefore boots from NVMe, eMMC, SATA, SCSI or USB storage; it does <b>not</b> boot "
      "from virtio-blk, which is why the QEMU rigs use NVMe, virtio-scsi or usb-storage (AVV-13).") + \
    p("The partition tables of the other builds differ: the installed disk gets a new GPT with fresh GUIDs and without " + sysf("chuwi-log") + ", " + sysf("chuwi-rapporti") + " and the old "
      + sysf("userdata") + " (" + rif("The installed system and the installer") + "), and a non-live disk image can be made from the products with " + c("avvio/immagine-da-prodotti.sh")
      + " (used by the kernel and graphics rigs).") + \
    term("$ bash live/crea-immagine-live.sh <product folder> live.img --consegna       # delivery: no chuwi-log, no RAPPORTI\n"
         "$ bash live/crea-immagine-live.sh <product folder> live.img --amici          # friends: no RAPPORTI\n"
         "$ bash live/crea-immagine-live.sh <product folder> live.img                  # development\n"
         "$ bash live/crea-immagine-live.sh --help", "Building the live image; the last line printed is IMMAGINE LIVE: OK or NO") + \
    p("The wrapper builds stage zero first (" + c("live/costruisci-stadio-zero.sh") + ": the C program is compiled statically with <code>gcc -static</code> together with the installer engine, "
      "packed as an lz4 cpio) and gives " + c("avvio/crea-immagine.sh") + " three ramdisks to concatenate byte for byte: " + sysf("vendor_ramdisk.img") + ", " + sysf("ramdisk.img") + " and "
      + sysf("stadio-zero.cpio.lz4") + ". The kernel reads them as one archive in which the later entries replace the earlier ones, so stage zero's " + sysf("/init") + " "
      "replaces AOSP's, which stays in the archive as " + sysf("/init.android") + ". The tablet-ready file is produced from the build products by " + c("script/prepara-tablet.sh")
      + " (" + rif("Building the image") + ").")

S3 = p("systemd-boot is the boot manager because it is small, ships with every Linux distribution, understands the UEFI fallback path and needs no installation "
       "step: one file in the EFI partition is enough. The menu is generated, not written by hand.", lead=True) + \
    table(["Entry", "Command-line parameter", "What it starts"], [
        ["AOSP Live (default)", c("chuwi.live=auto"), "Android live, from RAM if the machine allows it, otherwise from the stick"],
        ["Install AOSP Live", c("chuwi.installa=1"), "The text installer, without starting Android"],
    ], "«TAB» — The boot menu") + \
    p("The entries are defined in " + c("avvio/menu/voci.conf") + " (one line each: id, title, parameters; " + c("@TITOLO@") + " stands for the base title " + c("AOSP Live") + ") and written by "
      + c("avvio/menu/genera-menu.sh") + ". The generated " + sysf("loader/loader.conf") + " sets " + sysf("default android.conf") + ", " + sysf("timeout 5") + " (0 for an image built without a menu) and "
      + sysf("editor yes") + ": pressing <kbd>e</kbd> on an entry allows adding parameters, which stage zero reads <i>last wins</i>. The parameters of the entry come before the common command line, so an "
      "<code>e</code> edit prevails over them. Without a keyboard the default entry starts by itself after five seconds.") + \
    table(["Limit", "What it means", "Reference"], [
        ["No touch", "The menu answers only to the keyboard. On the Chuwi tablets the firmware's own boot-device key is F7", "AVV-05"],
        ["Secure Boot", "Must be off: the boot manager, kernel and ramdisk are not signed", "AVV-06"],
        ["One SELinux value", "Android reads only the <i>first</i> <code>androidboot.selinux</code> of the command line, so an override replaces the product's value instead of adding to it; the test rigs have options for it", "AVV-07"],
        ["No BIOS boot", "UEFI x86_64 only; the image has no legacy boot sector", "AVV-06"],
    ], "«TAB» — Limits of the boot menu") + \
    tip("The menu was hidden (timeout zero) between 9 and 11 December 2026 and is visible again with two entries since the installer exists. A key held at power-on "
        "is no longer needed: the five seconds are the window. " + c("avvio/menu/prova-menu.sh") + " checks the generated files and starts the image with parameters removed.", "History of the menu.")

S4 = p("The kernel command line is built in three layers: what the image builder writes for every image, what the product's makefiles add through "
       + c("kernel_cmdline.txt") + ", and what the menu entry carries. Options named " + c("chuwi.*") + " are read by stage zero from " + sysf("/proc/cmdline")
       + "; options named " + c("androidboot.*") + " are exported by Android init as " + sysf("ro.boot.*") + " properties, so that services can read them.", lead=True) + \
    table(["Layer", "Content"], [
        ["Image builder", c("androidboot.boot_part_uuid=<UUID of the EFI partition>") + " " + c("androidboot.verifiedbootstate=orange") + " " + c("androidboot.vbmeta.device_state=unlocked") + " "
         + c("quiet loglevel=3 log_buf_len=16M") + " (and " + c("androidboot.hardware=chuwiandroid") + " when the product's file names it)"],
        ["Product", c("androidboot.selinux=enforcing security=selinux firmware_class.path=/vendor/firmware printk.devkmsg=on") + " from " + c("device/cmdline.txt") + " and " + c("device/moduli/cmdline.txt")],
        ["Live image", c("androidboot.chuwi_live=1") + ", always added; for serial tests also " + c("console=ttyS0 loglevel=7")],
        ["Menu entry", c("chuwi.live=auto") + " or " + c("chuwi.installa=1")],
    ], "«TAB» — The layers of the kernel command line") + \
    table(["Option", "Values", "Read by", "Effect"], [
        [c("chuwi.live"), "auto, ram, chiavetta", "stage zero", "Live mode. <code>auto</code> decides by memory and speed; <code>ram</code> forces the copy and stops with an error if the memory is below the system size plus 512 MiB; <code>chiavetta</code> (Italian for stick) never copies"],
        [c("chuwi.installa"), "1", "stage zero", "Run the text installer instead of Android (confirmation by typing <code>ERASE</code>); the machine restarts when it ends"],
        [c("chuwi.installato"), "1", "stage zero", "An installed system: stick-like mount of the disk's partitions, real " + sysf("/data") + " and " + sysf("/metadata") + "; written by the installer, never by hand"],
        [c("androidboot.chuwi_live"), "1", "init", "Live system; the properties " + sysf("ro.boot.chuwi_live") + " switch on the zram data rule and the installer services"],
        [c("androidboot.chuwi_installato"), "1", "init", "Installed system; hides the installer application (" + rif("The installed system and the installer") + ")"],
        [c("chuwi.diagnosi"), "1", "diagnosis script", "Development: collect logs of one boot even if it does not reach the home screen (" + c("live/diagnosi/") + ")"],
        [c("chuwi.scatola_nera"), "0; tetto=MiB", "black box", "Switch the recorder off (<code>chuwi.scatola_nera=0</code>) or limit its RAM buffer (<code>chuwi.scatola_nera.tetto=400</code>, default 400 MiB)"],
        [c("chuwi.diagnostica"), "0", "Diagnostica", "Switch the Diagnostica application off"],
        [c("androidboot.chuwi.rotazione"), "0, 90, 180, 270", "screen chooser", "Force the rotation of the panel"],
        [c("androidboot.chuwi.finestre"), "sempre", "desktop rules", "Open every app in a window even without keyboard or mouse"],
        [c("androidboot.chuwi.camere"), "auto, nessuna, frontale, posteriore, entrambe", "camera chooser", "Choose which built-in cameras are offered"],
        [c("androidboot.chuwi.tastiera"), "fisica, schermo", "keyboard chooser", "Force the keyboard mode instead of detecting the hardware keyboard"],
        [c("androidboot.chuwi.mostra_tocchi"), "1", "screen chooser", "Show touches and pointer position (development builds only)"],
        [c("androidboot.hardware.vulkan"), "intel, radeon, nouveau, pastel", "graphics chooser", "Force the Vulkan driver (" + rif("Choosing the graphics driver at boot") + ")"],
        [c("androidboot.selinux"), "enforcing, permissive", "init", "SELinux mode; the product value is enforcing"],
    ], "«TAB» — The options the project reads from the kernel command line") + \
    note("Parameters that do not start with <code>androidboot.</code> are invisible to Android init: " + c("chuwi.diagnosi") + " is therefore read by a script that opens " + sysf("/proc/cmdline")
         + " itself. Anything a service needs from the command line should be named <code>androidboot.</code> something.", "Why two prefixes.")

S5 = p("Stage zero is " + c("live/stadio-zero/chuwi-live-init.c") + ": 724 lines of C compiled statically, the <code>/init</code> of the live ramdisk. Without a "
       + c("chuwi.live=") + " parameter it does nothing and passes control to " + sysf("/init.android") + " at once, so the same ramdisk also boots a non-live disk. "
       "It never touches an internal disk: it looks only at the disk that contains the EFI partition it started from.", lead=True) + \
    table(["#", "Step", "Detail"], [
        ["1", "Find the stick", "The partition whose PARTUUID equals " + c("androidboot.boot_part_uuid") + ", its disk and the sister partitions by GPT name. It waits up to 60 s for the stick to appear (slow USB)"],
        ["2", "Choose the mode", "From " + c("chuwi.live") + " (see the next section)"],
        ["3", "Make the partitions", "RAM mode copies each erofs partition into a file on a tmpfs (" + sysf("/postinstall") + ") and binds it to a loop device; stick mode uses the stick's partitions directly. "
         "Either way a device-mapper <i>linear</i> device with the partition name is created (vold looks for it) and a block node in " + sysf("/postinstall/dev")],
        ["4", "Metadata", "The 16 MiB ext4 partition is copied to a tmpfs file, mounted through a loop device on " + sysf("/metadata") + "; the SELinux label " + sysf("u:object_r:metadata_file:s0")
         + " is set by an extended attribute because the policy is not loaded yet"],
        ["5", "Userdata", "A zram device, " + sysf("zram1") + ": virtual size 75% of the RAM, memory cap 50%, zstd compression. " + c("device/live/live.rc") + " links it to " + sysf("/dev/block/by-name/userdata") + " "
         "when " + sysf("ro.boot.chuwi_live") + " is 1. " + sysf("zram0") + " stays Android's own swap, sized at 50% of the memory"],
        ["6", "First-stage fstab", "Writes " + sysf("/first_stage_ramdisk/fstab.<hardware>") + " with only the erofs entries that first-stage mount needs, pointing to the nodes of step 3"],
        ["7", "Hand over", "Executes " + sysf("/init.android"), ],
    ], "«TAB» — What stage zero does, in order") + \
    p("<b>Errors.</b> With a live parameter present, any failure prints the reason on the console and in " + sysf("/dev/kmsg") + ", waits 60 s (so that it can be read) and restarts. Messages "
      "are prefixed " + c("aosp-live:") + "; only a few progress lines go to the screen, the rest only to the kernel log. This prefix replaced the working name when the neutral product name was chosen (AVV-19).") + \
    warn("Nothing in stage zero names a disk or a model. The numbers that govern it (margin 2048 MiB, copy time 20 s, probe size 64 MiB, waits of 60 s) are constants at the top of the C file "
         "and are the only place to change them.", "Constants, not options.")

S6 = p("In <code>auto</code> mode stage zero copies the system to RAM only when both memory and speed allow it. The copy puts the whole read-only system in memory, so the stick can be removed "
       "afterwards and the system is fast; the cost is a wait at boot and about 3 GiB of RAM.", lead=True) + DECISION + \
    table(["Constant", "Value", "Meaning"], [
        [c("MARGINE_MIB"), "2048", "RAM that must stay free beyond the size of the system partitions: Android idles at about 1040 MiB, the rest is work for the system, the apps and the compressed data"],
        [c("COPIA_MAX_S"), "20 s", "The estimated time to copy all system partitions must not exceed this; otherwise the stick is used"],
        [c("VELOCITA_PROVA_MIB"), "64", "A probe reads this much from the " + sysf("system") + " partition (direct I/O, one 4 MiB buffer, at most 4 s) to estimate the speed"],
        [c("USERDATA_VIRTUALE_PERCENTO"), "75", "Virtual size of the data zram, in percent of the RAM"],
        [c("USERDATA_TETTO_PERCENTO"), "50", "Memory the data zram may use, in percent of the RAM"],
        [c("ATTESA_CHIAVETTA_S"), "60", "Seconds to wait for the stick to appear"],
        [c("PAUSA_ERRORE_S"), "60", "Seconds shown on the console before restarting after an error"],
    ], "«TAB» — The constants of the decision") + \
    p("With the 2873 MiB of compressed system partitions of this image, <code>auto</code> needs roughly 5 GiB: a 4 GB machine reads from the stick, a 6 GB or larger machine copies. If the probe fails, "
      "only the memory test applies and a log line says so. <code>ram</code> and <code>chiavetta</code> given explicitly skip both tests. On a tablet whose stick reads at about 40 MB/s the copy used to take "
      "over a minute before the speed test existed (LIV-24); in QEMU on the build machine, with 8 GB, the copy takes 2 to 4 s.") + \
    p("<b>What the choice means to the user.</b> In RAM mode the stick may be removed after the home screen appears; in stick mode it must stay in. In both modes " + sysf("/data") + " is in RAM and "
      "everything the user does is lost at power-off (LIV-05); the installed system is the answer to that limit.") + \
    note("A machine with 4 GB can only run from the stick, and the 3.1 GB of firmware files add to the size of the system partitions. That is the reason for the 4 GB minimum of the requirements and "
         "for the note in the catalogue that stick mode is the way for small machines (LIV-06).", "Why 4 GB is the floor.")

S7 = p("The live system is built so that a user can change anything and lose it at the next restart. Three pieces of the project make that work, and one extra piece of SELinux policy "
       "makes them acceptable to an enforcing system.", lead=True) + \
    table(["Piece", "Where", "What it does"], [
        [sysf("/metadata"), "stage zero", "A copy of the ext4 partition on a tmpfs (installed system: mounted directly). Android mounts it at first stage and expects it to be writable ext4"],
        [sysf("/data"), c("device/live/live.rc"), "On <code>init</code> with " + sysf("ro.boot.chuwi_live=1") + ": removes the by-name link to the stick's one-megabyte marker and links the zram device in its place; "
         "Android then formats the zram as ext4 on first boot, because the entry is <code>formattable</code>"],
        ["zram swap", c("device/fstab.chuwiandroid"), "Android's own " + sysf("zram0") + ", 50% of RAM, switched on after " + sysf("sys.boot_completed") + " when " + sysf("persist.sys.zram_enabled") + " is 1"],
        ["SELinux", c("device/live/sepolicy/"), "The zram block device gets the <code>userdata</code> block label; vendor init may unlink the by-name link; denials caused by vold on the tmpfs are not logged"],
    ], "«TAB» — How the live system stores its data in memory") + \
    p("Data created in a session survives a restart only if the installer has put it on a disk. The app list, the Wi-Fi networks, the files in Downloads and the settings all live in the zram device. "
      "The development images keep the logs of the black box on the " + sysf("chuwi-log") + " partition precisely because the zram would lose them.") + \
    note("On sticks without " + sysf("chuwi-log") + " (delivery) the black box does not exist and nothing is written to the stick during use. The stick is never written by the system: it is mounted read-only, "
         "or copied to RAM and not touched.", "The stick is not written.")

S8 = p("Installing means writing the same partitions to an internal disk and giving that disk its own boot entry. There are two front ends and one engine: " + c("app/installa/motore/chuwi-installa.c") + " is a "
       "static C program with three commands (<code>--elenca</code>, <code>--installa</code>, <code>--interattivo</code>), embedded in the boot ramdisk for the text version and installed in "
       + sysf("system_ext") + " for the application.", lead=True) + \
    table(["Front end", "How it starts", "Confirmation"], [
        ["Text", "Menu entry “Install AOSP Live” → " + c("chuwi.installa=1") + " → stage zero runs the engine <code>--interattivo</code> on the console", "Type <code>ERASE</code>"],
        [ui("AOSP INSTALLER"), "Icon in the live system. The application writes a system property; init starts a bridge (" + sysf("chuwi-installa-ponte") + ") which runs the engine in its own SELinux domain " + sysf("chuwi_installa"),
         "Two confirmations in the app"],
    ], "«TAB» — The two ways to install") + \
    table(["Rule of the engine", "Why"], [
        ["Never the disk the system started from, nor any disk whose GPT holds the same partition UUID as the boot EFI partition (so clones are covered as well)", "The stick must not be wiped by its own installer"],
        ["Never <code>mmcblk*boot*</code>, <code>*rpmb</code>, zram, loop, ram, device-mapper, md, sr, nbd, mtdblock, read-only disks, disks with something mounted or in swap, or partitions", "Only whole, ordinary, idle disks"],
        ["Only disks large enough: the space is computed from the source GPT (partitions aligned at 1 MiB, the backup GPT and at least 2 GiB for data), about 5.5 GB", "A fixed 16 GiB limit used to exclude a 14 GB stick (LIV-31)"],
        ["The new GPT (with fresh GUIDs, primary and backup, protective MBR) is written <b>after</b> the data are copied and verified", "An interruption leaves a disk without a table (empty and recognisable), never one that promises half a system"],
        ["It does not copy userdata, chuwi-log or chuwi-rapporti; it creates a new <code>userdata</code> to the end of the disk", "The installed system has real data space"],
        ["The boot entry is written straight into the FAT32 of the new EFI partition; there is one entry, with the new partition UUID, <code>chuwi.installato=1</code> and "
         "<code>androidboot.chuwi_installato=1</code>, and the menu is hidden", "No mount, no device node: the engine needs no capability"],
        ["Without the exact confirmation word the engine refuses and writes nothing", "A bug in a front end cannot erase a disk by itself"],
    ], "«TAB» — The safety rules of the installer engine (LIV-28, LIV-30)") + \
    p("<b>After the installation.</b> The disk boots with " + c("chuwi.installato=1") + ": stage zero uses the partitions of the disk as in stick mode (no copy), mounts " + sysf("/metadata") + " directly and leaves "
      "the real " + sysf("userdata") + " partition as " + sysf("/data") + "; " + c("device/live/live.rc") + " does not fire, because the live property is absent. The installer must not remain visible: "
      + sysf("/system_ext") + " is a faithful copy of the live partition, so the application cannot be left out of the build. Instead, " + c("app/installa/init.installa.rc") + " has a rule on " + sysf("post-fs") + " that, "
      "when " + sysf("ro.boot.chuwi_installato") + " is 1, bind-mounts an empty folder over " + sysf("/system_ext/app/InstallaLive") + " before the package manager scans the apps. The bridge services also start only when "
      + sysf("ro.boot.chuwi_live") + " is 1.") + \
    warn("The installer writes the whole disk. An installation on the internal flash of a tablet from the touch application was shown to work by the owner on the reference tablets with test builds; "
         "installing on an eMMC is the case the catalogue marks as still to be tried in the last review (LIV-28). The installed system is not encrypted and has no update path: a new version "
         "means a new stick and a new installation.", "Data safety.")

S9 = p("The boot chain is tested at four levels, from the engine in isolation to the stick on the tablet. Each script prints a final line with a fixed shape, so that a sequence of tests can be read at a glance.",
       lead=True) + \
    table(["Test", "Result line", "What it covers"], [
        [c("avvio/prova-isolata.sh"), "PROVA: SI/NO", "The chain systemd-boot, kernel, ramdisk and the first-stage mount in QEMU, with no Android system image (isolates the boot manager and kernel)"],
        [c("avvio/menu/prova-menu.sh"), "MENU: SI/NO", "The menu files, the default entry and the parameters, with images started with parameters removed"],
        [c("live/prove/prova-live.sh"), "LIVE: SI/NO", "The live image to the home screen with both modes and /data in RAM"],
        [c("live/prove/prova-live-seriale.sh"), "LIVE SERIALE: SI/NO", "As above but only through the serial console, for the delivery image (adb closed); <code>--amici</code> for the friends image"],
        [c("live/prove/prova-live-schermo.sh"), "LIVE SCHERMO: SI/NO", "The live image with a screenshot of the home screen"],
        [c("live/prove/prova-motore-installa.sh"), "PROVA MOTORE INSTALLA: SI/NO", "The installer engine on the host: disks are plain files, the real code runs, and results are compared with the expected GPT and boot entry"],
        [c("live/prove/prova-installa-testo.sh"), "PROVA INSTALLA TESTO: SI/NO", "The text installer in QEMU, with a scripted keyboard (" + c("live/prove/pilota-installa.py") + "), then a boot of the installed disk"],
        [c("app/installa/prova-installa-app.sh"), "PROVA INSTALLA APP: SI/NO", "The touch application, with the real engine"],
    ], "«TAB» — The tests of the boot chain and the installer") + \
    p("These are QEMU tests on the build machine; the final tests of every release are made on the tablets by hand, from the checklist in " + c("script/prove/collaudo-manuale.md") + " (" + rif("Testing") + "). "
      "The delivery image of version 1.0 was checked with the engine test, the serial live test in the delivery configuration and the package check.") + \
    tip("To see the whole chain with no tablet at hand, build a live image and start it in QEMU with an NVMe disk, OVMF firmware and a serial console; the live tests are exactly that, scripted.", "Trying it by hand.")

CHAPTER = ("Boot chain and the live system", [
    ("From power-on to the home screen", S1),
    ("The disk image and its partitions", S2),
    ("systemd-boot and the boot menu", S3),
    ("Kernel command-line options", S4),
    ("Stage zero", S5),
    ("Stage zero and the choice between RAM and stick", S6),
    ("Data in the live system", S7),
    ("The installed system and the installer", S8),
    ("Testing the boot chain", S9),
])
