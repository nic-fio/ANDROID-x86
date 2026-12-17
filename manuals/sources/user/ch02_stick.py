"""User Manual, chapter 2 — getting the image, checking it, writing the USB stick, what ends up on the stick, reusing it.
Sources: USO.md section 3 (partly out of date: the image is not "live.img" any more), script/scrivi-chiavetta.sh (options,
safety checks, messages, log), script/prepara-tablet.sh (delivery image: name aosp-live-1.0.img, .sha256, CHUWI_VERSIONE),
live/crea-immagine-live.sh (partitions of the live image; --consegna drops chuwi-log and chuwi-rapporti),
avvio/crea-immagine.sh (GPT, ESP, systemd-boot, UUID of the ESP, partition types), avvio/menu/voci.conf and
avvio/menu/istruzioni-utente.md (boot screen), live/istruzioni-utente.md, PIANO.md (release 1.0: AOSP-17-V1.0.img, size,
sha256 start and end, partitions without chuwi-log and RAPPORTI), the partition table read from the published
AOSP-17-V1.0.img itself (sfdisk), PROBLEMI.md (LIV-02, LIV-03, LIV-06, LIV-07, LIV-12)."""
from build import arrow, box, c, fig, flow, note, p, pill, rif, steps, sysf, table, term, ui, ul, warn, zone

FLOW = flow([
    ("Get the file", "image and fingerprint", "navy"),
    ("Check it", "SHA-256 fingerprint", "blue"),
    ("Write it", "whole stick, erased", "light"),
    ("Check the stick", "optional, recommended", "dark"),
    ("Start from it", "next chapter", "soft"),
], "«FIG» — Writing the stick, from the file to the first start", width=900)

S_SHORT = p("The stick is made by writing the image file <b>as it is</b>, byte for byte, onto the whole stick. It is not a "
            "file you copy onto a stick you already use, and it is not an ISO to unpack: it is a complete disk, with its own "
            "partition table, and a program that writes disk images has to put it on the stick.", lead=True) + FLOW + \
    p("The steps, with the section of this chapter that explains each:") + \
    steps([
        "<b>Get the image and its fingerprint</b>, and check that the file is whole (" + rif("Getting the image and its fingerprint") + ").",
        "<b>Choose the stick</b>: 8 GB or more, with nothing on it you want to keep (" + rif("Choosing the stick and the USB port") + ").",
        "<b>Write it.</b> From Linux, with the project's script (" + rif("Writing from Linux with the project's script")
        + ") or with " + c("dd") + " (" + rif("Writing with dd") + "). From Windows or macOS, see "
        + rif("Writing from Windows or macOS") + ".",
        "<b>Check the stick</b> if you wrote it with " + c("dd") + " or if the computer will not start from it ("
        + rif("Checking the stick after writing") + ").",
        "<b>Eject it</b> as you would any stick, and start the computer from it (" + rif("Starting AOSP Live") + ").",
    ]) + \
    warn("writing the image <b>erases everything on the stick</b>, and a wrong device name erases another disk. Take "
         "your time at the step where the device is chosen.", "The stick is erased.")

S_GET = p("The image is published on the <b>Releases</b> page of the project's GitHub repository, "
          "<code class=\"sys\">https://github.com/nic-fio/ANDROID-x86/releases</code>, under release <b>v1.0</b>. "
          "It comes compressed, because GitHub does not accept files as large as the image itself.", lead=True) + \
    table(["File", "Size", "What it is"], [
        ["<code class=\"sys\">AOSP-17-V1.0.img.xz</code>", "about 1.9 GB (1,893,558,460 bytes)",
         "The image, compressed with xz. This is what you download."],
        ["<code class=\"sys\">AOSP-17-V1.0.img.xz.sha256</code>", "one line",
         "The <b>SHA-256 fingerprint</b> of the compressed file: a 64-character code that identifies its content exactly."],
        ["<code class=\"sys\">AOSP-17-V1.0.img.sha256</code>", "one line",
         "The fingerprint of the image once decompressed."],
    ], "«TAB» — The files of release v1.0") + \
    p("<b>Step 1 — check the download.</b> The fingerprint of " + "<code class=\"sys\">AOSP-17-V1.0.img.xz</code>" + " is "
      "<code class=\"sys\" style=\"word-break:break-all\">69ac3aa7ca1862e3d86f0a70f41c2e11ffa08b82df595ddad0ce04fba5b70927</code>. Compute the fingerprint of the file "
      "you downloaded and compare the whole of it, not only the first characters:") + \
    term("$ sha256sum -c AOSP-17-V1.0.img.xz.sha256\n"
         "AOSP-17-V1.0.img.xz: OK", "Linux: check the compressed file") + \
    p("<b>Step 2 — decompress it.</b> The result is " + c("AOSP-17-V1.0.img") + ", about 3.4 GB (3,401,580,544 bytes): "
      "a whole disk image, not an archive to open further. Keep at least 6 GB free for the two files.") + \
    term("$ xz -d -k -v AOSP-17-V1.0.img.xz", "Linux: decompress, keeping the .xz file (-k)") + \
    ul([
        "<b>Linux</b>: " + c("xz") + " is installed on almost every distribution (package " + c("xz-utils") + " on Debian and Ubuntu).",
        "<b>Windows</b>: 7-Zip opens " + c(".xz") + " files (<i>Extract here</i>). Not tried by the project.",
        "<b>macOS</b>: the Archive Utility that comes with the system, or " + c("xz") + " from a package manager. Not tried by the project.",
    ]) + \
    p("<b>Step 3 — check the image.</b> The fingerprint of the decompressed image is "
      "<code class=\"sys\" style=\"word-break:break-all\">b549bad1b79e3e3aa60a09635aa5bdfb88cb742c4ae6ba9788ca2b852b7d6f1f</code>:") + \
    term("$ sha256sum -c AOSP-17-V1.0.img.sha256\n"
         "AOSP-17-V1.0.img: OK", "Linux: check the decompressed image") + \
    table(["System", "Command", "Notes"], [
        ["Linux", c("sha256sum AOSP-17-V1.0.img"), "Prints the fingerprint. With " + c("-c") + " and the "
         + c(".sha256") + " file it compares by itself and prints OK."],
        ["macOS", c("shasum -a 256 AOSP-17-V1.0.img"), "Same output format as Linux. Not tried by the project."],
        ["Windows (PowerShell)", c("Get-FileHash AOSP-17-V1.0.img -Algorithm SHA256"), "Prints the fingerprint in capital "
         "letters; compare ignoring the case. Not tried by the project."],
    ], "«TAB» — Computing the SHA-256 fingerprint on each system") + \
    note("a fingerprint published in the same place as the file protects you from a damaged download, not from a "
         "place that has been tampered with. The fingerprints are also printed in this manual.", "What a fingerprint proves.") + \
    p("If the two do not match, the file is damaged or incomplete: download it again, and do not write it to a stick. "
      "A stick written from a bad file will not start, or will start and then fail in odd ways.") + \
    note("on Linux the script described in " + rif("Writing from Linux with the project's script") + " computes the "
         "fingerprint of the file and compares it with what it reads back from the stick; it does <b>not</b> know the "
         "published fingerprint. The check of the downloaded file, here, is yours to make.", "Two different checks.")

S_CHOOSE = p("Almost any USB stick will do, with two conditions: it must be big enough, and it must be <b>yours to erase</b>.",
             lead=True) + \
    ul([
        "<b>Size.</b> The image is 3.17 GiB (about 3.4 GB). Write it on a stick of <b>8 GB or more</b>, as recommended by the "
        "project. A smaller stick may be big enough for the file but is not the tested case.",
        "<b>Speed.</b> A quicker stick makes the start quicker. In the automatic mode the system is copied into memory "
        "only if the copy is fast (less than about 20 seconds in a test the start makes); with a slow stick or port the "
        "system keeps running from the stick, which then has to stay plugged in (see " + rif("Starting AOSP Live") + ").",
        "<b>Content.</b> Everything on the stick is lost, and the whole stick is used for the image: the part of a "
        "bigger stick that the image does not fill is left empty and is not used by the system.",
        "<b>The port.</b> If you can, write the stick on a port you know to be reliable. The project saw a stick whose "
        "writing was cut short on one USB 3 port: it wrote without a visible error, then the tablet restarted over and "
        "over right after the boot screen, as if the image were broken. The same file written on a USB 2 port worked. "
        "If a stick does not behave, check it (" + rif("Checking the stick after writing") + ") and write it again on "
        "another port before suspecting the image.",
    ]) + \
    warn("write on a stick with a name you can recognise by its size and make, and take the other USB disks off the "
         "computer while you do it. External disks and sticks look alike to a program that lists devices.",
         "Unplug what you want to keep.")

S_LINUX = p("On Linux the easiest and safest way is a small script that is part of the repository, "
            + c("script/scrivi-chiavetta.sh") + ". It refuses anything that does not look like a stick, asks you to "
            "type the device's name, writes, then <b>reads the stick back and compares</b> its SHA-256 fingerprint with "
            "the file's. It is a Bash script and needs " + c("sudo") + " only to write to the device.", lead=True) + \
    p("Get the script by cloning the repository (or by downloading it from the repository's page), and put the image "
      "file somewhere on your computer, <b>not on the stick</b>:") + \
    term("$ git clone https://github.com/nic-fio/ANDROID-x86\n"
         "$ cd ANDROID-x86", "Get the script") + \
    steps([
        "<b>Note the disks before you plug the stick in.</b> Run " + c("lsblk") + " and keep the list.",
        "<b>Plug the stick in.</b> If your desktop opens it by itself, leave it alone: the script unmounts it.",
        "<b>Ask the script which disks it would accept</b>, and check that <b>only your stick</b> is listed, with the "
        "right model and size. If it is not there, stop. Nothing has been modified at this point.",
        "<b>Write.</b> Replace " + c("sdb") + " with the name seen in the step before and give the path of the image.",
        "<b>Read what the script shows and answer.</b> It prints the model and the size of the device and asks you to "
        "<b>type the device's name</b> (here " + c("sdb") + "). Check that they are those of your stick, then type it. It "
        "also asks for your password: administrator rights are needed only to write to the device.",
        "<b>Wait a few minutes.</b> You see a progress line while it writes, then the read-back.",
        "<b>The last line must be</b> " + c("CHIAVETTA: SI") + ". With " + c("CHIAVETTA: NO (…)") + " and a reason, do not use the "
        "stick. When it says that you can remove the stick, remove it as you normally would.",
    ]) + \
    term("$ lsblk\n"
         "$ bash script/scrivi-chiavetta.sh --elenca\n"
         "$ bash script/scrivi-chiavetta.sh ~/Downloads/AOSP-17-V1.0.img sdb", "Write the stick (sdb is an example)") + \
    note("the script was written for the project's own use: <b>its messages and its help text are in Italian</b>. The "
         "words you need are these. The line that lists the candidate disks begins with " + c("Dischi candidati") + ". The "
         "warning says that the content of the device will be erased: " + c("verrà CANCELLATO") + ". The request is "
         + c("Per confermare scrivi il nome del dispositivo") + " (to confirm, type the device's name). The result is the "
         "line " + c("CHIAVETTA: SI") + " or " + c("CHIAVETTA: NO (motivo)") + " (the reason follows). The command "
         + c("bash script/scrivi-chiavetta.sh --help") + " prints the full text.", "The script speaks Italian.") + \
    table(["The script refuses…", "…because"], [
        ["a partition (such as " + c("sdb1") + ")", "the image has to go on the whole disk."],
        ["internal disks: " + c("nvme…") + ", " + c("mmcblk…") + ", and any disk that is neither removable nor on USB",
         "a mistake on these would erase your system."],
        ["the disk that holds " + c("/") + ", has anything mounted outside " + c("/media") + ", " + c("/run/media")
         + " or " + c("/mnt") + ", has an active swap, or holds the image file", "it is in use, or it is the disk you are "
         "working on. Partitions of the stick mounted under those three folders are unmounted for you."],
        ["an image bigger than the stick", "it would not fit."],
        ["loop, RAM, device-mapper and similar devices", "they are not sticks."],
    ], "«TAB» — What the script will not write to") + \
    p("<b>If the stick is bigger than the image</b>, the script moves the backup copy of the partition table to the end of "
      "the stick when it has finished (with " + c("sgdisk -e") + ", if " + c("sgdisk") + " is installed; on Debian "
      "and Ubuntu it is in the package " + c("gdisk") + "). Without it the firmware usually still starts the stick. "
      "This happens <b>after</b> the check, so computing the fingerprint of the stick again later will <b>not</b> match "
      "the image's: it is expected. To skip it, add " + c("--non-correggi-gpt") + ".") + \
    p("<b>Other options.</b> " + c("--elenca") + " lists the candidate devices and stops; " + c("--stato")
      + " prints the result of the last run; " + c("--si-sono-sicuro") + " skips the typed confirmation (do not use "
      "it by hand). The script keeps a log, with the fingerprints, in a folder named " + sysf("chuwi-log")
      + " in your home folder, in a file called " + sysf("scrivi-chiavetta-<date>.log") + ".")

S_DD = p("This is the generic way, which works on every Linux and on macOS with small changes. It has <b>no protection "
         "against mistakes</b>: if you give the wrong device, you erase another disk. Use it only if you cannot use the "
         "script, and read the device name twice.", lead=True) + \
    steps([
        "<b>Find the stick's name</b> with " + c("lsblk") + ". It is the <b>whole disk</b>, such as " + c("/dev/sdb") + ", "
        "<b>never a partition</b> such as " + c("/dev/sdb1") + ". Compare the size and the model with those of your stick.",
        "<b>Unmount its partitions</b>, if they are mounted (your file manager can do it, or " + c("umount") + ").",
        "<b>Write</b> with the command below, with the right device in " + c("of=") + ".",
        "<b>Wait</b> for the command to return its prompt, then run " + c("sync") + " and only then unplug the stick.",
    ]) + \
    term("$ lsblk\n"
         "$ sudo dd if=AOSP-17-V1.0.img of=/dev/sdb bs=4M conv=fsync status=progress\n"
         "$ sync", "Write the stick with dd (sdb is an example)") + \
    p("The option " + c("bs=4M") + " makes the writing quick, " + c("conv=fsync") + " forces the data out of the memory "
      "before the command ends, and " + c("status=progress") + " shows how far it has got. It takes a few minutes.") + \
    p("The same command with your own file name is also how you <b>write a new image</b> over an older stick: you "
      "do not need to wipe it first.") + \
    note("the only check that " + c("dd") + " gives you is that it did not report an error. See "
         + rif("Checking the stick after writing") + " to read the stick back.", "No check.")

S_OTHER = p("<b>Not verified.</b> The project has never written the stick from Windows or from macOS, and it does not "
            "claim that any program does it correctly. What is known is what the image is, so that you can pick a suitable "
            "tool.", lead=True) + \
    ul([
        "The image is a <b>whole disk with a GPT partition table</b>, to be written as it is. You need a program that "
        "writes a <b>raw disk image</b> byte for byte onto a whole device, in the mode often called “DD Image”. A "
        "program that expects an ISO, or that formats the stick first, or that copies the file onto an existing "
        "partition, is not the right one.",
        "<b>Windows.</b> Programs of this kind include Rufus (when it asks how to write, in its DD Image mode) and balenaEtcher. Choose the "
        "<b>whole device</b>, not a drive letter, and the file " + c("AOSP-17-V1.0.img") + ". They are examples, not an "
        "endorsement, and the project has not tried them.",
        "<b>macOS.</b> balenaEtcher is an example of a graphical tool. With the command line, the " + c("dd") + " method "
        "applies with two changes that the system itself requires: find the device with " + c("diskutil list")
        + ", unmount it with " + c("diskutil unmountDisk /dev/diskN") + ", write to the " + c("/dev/rdiskN")
        + " device (the “r” makes it fast) and use " + c("bs=4m") + ". Not tried by the project.",
        "<b>After writing</b>, the system may tell you that the stick contains partitions it cannot read, and offer to "
        "format them or to fix them. <b>Do not format and do not repair</b>: refuse, and eject the stick.",
        "<b>Compute the fingerprint of the file first</b> (see " + rif("Getting the image and its fingerprint") + ").",
    ]) + \
    p("A computer with Linux, even a live Linux session started from another stick, is the way the project knows works. "
      "If you have no Linux and no way of trying one, ask someone who has one to write the stick for you.")

S_CHECK = p("Because a stick can fail without a message, reading it back and comparing is worth the minute it takes. The "
            "script does it for you; with " + c("dd") + ", or when a stick does not start, do it by hand.", lead=True) + \
    p("Find the image's size in bytes and its fingerprint, then read exactly that many bytes from the stick and compute "
      "their fingerprint. The two fingerprints must be equal:") + \
    term("$ stat -c %s AOSP-17-V1.0.img\n"
         "3401580544\n"
         "$ sha256sum AOSP-17-V1.0.img\n"
         "$ sudo head -c 3401580544 /dev/sdb | sha256sum", "Compare the image with the stick (sdb is an example)") + \
    ul([
        "<b>The same fingerprint</b>: the stick has the image. If it still does not start, the cause is not the writing "
        "(see " + rif("When something does not work") + ").",
        "<b>A different fingerprint</b>: the writing was damaged. Write the stick again, <b>on another USB port</b> if "
        "possible, or use another stick.",
    ]) + \
    note("this check is for a stick written with " + c("dd") + " or by a program of another system. After the script of "
         + rif("Writing from Linux with the project's script") + " on a stick bigger than the image, the first sectors "
         "have been changed on purpose (the backup of the partition table is moved to the end of the stick) and the "
         "comparison will not match even though the stick is good: trust the script's own " + c("CHIAVETTA: SI") + ".",
         "After the script.")

PARTS = fig(
    zone(20, 12, 860, 98, "Partitions 1 to 5")
    + box(40, 40, 152, 54, "esp", "64 MiB, FAT32", "navy")
    + box(202, 40, 152, 54, "super", "1 MiB, placeholder", "soft")
    + box(364, 40, 152, 54, "system", "542 MiB", "blue")
    + box(526, 40, 152, 54, "vendor", "2 GiB", "blue")
    + box(688, 40, 172, 54, "product", "454 MiB", "blue")
    + zone(20, 122, 860, 98, "Partitions 6 to 9, and the rest of the stick")
    + box(40, 150, 152, 54, "system_ext", "105 MiB", "blue")
    + box(202, 150, 152, 54, "system_dlkm", "1 MiB", "soft")
    + box(364, 150, 152, 54, "userdata", "1 MiB, placeholder", "soft")
    + box(526, 150, 152, 54, "metadata", "16 MiB, ext4", "light")
    + box(688, 150, 172, 54, "unused space", "if the stick is bigger", "white"),
    900, 232, "«FIG» — The nine partitions of the 1.0 image, in the order they have on the stick (sizes not to scale)")

S_AFTER = p("Writing the image makes the stick a small disk of its own: a partition table, nine partitions, and nothing "
            "else. You do not need to know this to use it, but it explains what you see if you plug the stick into a "
            "computer, and why the stick cannot be used as an ordinary one at the same time.", lead=True) + PARTS + \
    table(["Partition", "Size", "What it holds"], [
        [c("esp"), "64 MiB, FAT32", "The <b>EFI system partition</b>: what the firmware reads. It holds the boot loader "
         "(systemd-boot), the entries of the boot screen, the Linux kernel and the start-up RAM disks. It is what makes the "
         "stick start. The two entries of the boot screen are <b>AOSP Live</b> and <b>Install AOSP Live</b> (see "
         + rif("Starting AOSP Live") + ")."],
        [c("super"), "1 MiB", "A placeholder that the tools which build the image expect. The system is not kept in a "
         "“super” partition on this stick but in the separate partitions that follow."],
        [c("system"), "542 MiB", "The Android system. A read-only, compressed file system (erofs): use never modifies it."],
        [c("vendor"), "2 GiB", "The parts that depend on the hardware, among them the firmware files for Wi-Fi, Bluetooth, "
         "graphics and sound. It is the largest part of the image: all the firmware is included, so that the stick is generic."],
        [c("product"), "454 MiB", "Apps and settings of the product (Firefox, for one) and the wallpapers."],
        [c("system_ext"), "105 MiB", "System extensions. The live installer app and its helper programs are here."],
        [c("system_dlkm"), "1 MiB", "A place that Android expects for kernel modules; here it is a placeholder."],
        [c("userdata"), "1 MiB", "A placeholder. The real data partition of the live system is created in memory at each "
         "start (compressed, in RAM), which is why nothing you do is kept."],
        [c("metadata"), "16 MiB, ext4", "A small partition that Android keeps for its own bookkeeping."],
    ], "«TAB» — The partitions of the 1.0 image") + \
    ul([
        "<b>The delivery image has no log or report partitions.</b> The development sticks have extra ones, named "
        + c("chuwi-log") + " and " + c("chuwi-rapporti") + ": they are not in the 1.0 image, and "
        "you will not see them.",
        "<b>The partitions are labelled by name</b> in the partition table; the boot loader and Android find them "
        "through the unique identifier of the " + c("esp") + " partition, so no device name is built in and the stick "
        "works on any USB port, on any computer.",
        "<b>The rest of a bigger stick is empty.</b> The live system never uses it: it is not storage, and it is not "
        "visible to Android as space for your files.",
        "<b>If you plug the stick into a computer</b>, the system may offer to format or repair partitions it cannot "
        "read. Do not. If you format one, the stick will not start any longer and you will have to write the image again.",
        "<b>The computer's own disk is not part of any of this.</b> The live system never mounts it and never writes to it.",
    ])

S_REUSE = p("The stick is not changed by use: you can write the image again whenever you like, to update it or to fix a "
            "damaged one, and nothing has to be done to it first. To get a <b>normal stick</b> back, erase the image's "
            "partition table and make a new one. These are standard procedures of each system, not specific to AOSP "
            "Live, and the project has not tried them one by one.", lead=True) + \
    warn("both procedures below erase the whole stick. Check the device twice: you must not name an internal disk.",
         "It erases the stick.") + \
    p("<b>On Linux.</b> Give the stick a new partition table with the tool you like (the Disks utility of GNOME, "
      "GParted, or the command line). To erase the old table first, and to remove the signatures that the image left:") + \
    term("$ sudo wipefs --all /dev/sdb\n"
         "$ sudo parted /dev/sdb mklabel gpt\n"
         "$ sudo parted /dev/sdb mkpart stick fat32 1MiB 100%\n"
         "$ sudo mkfs.vfat -F 32 /dev/sdb1", "Make a normal FAT32 stick (sdb is an example)") + \
    p("Use " + c("mkfs.exfat") + " (package " + c("exfatprogs") + ") instead of " + c("mkfs.vfat") + " for an "
      "exFAT stick that holds files bigger than 4 GB. With " + c("sgdisk") + " installed, " + c("sudo sgdisk --zap-all /dev/sdb")
      + " also erases the partition table and its backup.") + \
    p("<b>On Windows.</b> Open a Command Prompt or PowerShell as administrator, run " + c("diskpart") + ", then "
      + c("list disk") + ", " + c("select disk N") + " (the number of the stick, <b>checked by its size</b>), "
      + c("clean") + ", " + c("create partition primary") + ", " + c("format fs=fat32 quick") + " (this command makes FAT32 only "
      "up to 32 GB: for a bigger stick use " + c("fs=exfat") + "). Alternatively, use the Disk Management tool after the "
      "stick has been “cleaned”.") + \
    p("<b>On macOS.</b> Disk Utility: pick the stick as a <b>device</b> (View, Show All Devices), choose Erase and a format "
      "(MS-DOS FAT or ExFAT) with the scheme “GUID Partition Map” or “Master Boot Record”. Not tried by the project.") + \
    note("a stick that carries the image has about 3.2 GiB of partitions, and the rest of its capacity is free but "
         "unusable until the stick gets a new partition table. Erasing the image's table, as above, gives the whole "
         "capacity back.", "A stick that looks small.")

CHAPTER = ("Writing the USB stick", [
    ("Writing the stick in short", S_SHORT),
    ("Getting the image and its fingerprint", S_GET),
    ("Choosing the stick and the USB port", S_CHOOSE),
    ("Writing from Linux with the project's script", S_LINUX),
    ("Writing with dd", S_DD),
    ("Writing from Windows or macOS", S_OTHER),
    ("Checking the stick after writing", S_CHECK),
    ("What is on the stick afterwards", S_AFTER),
    ("Reusing the stick", S_REUSE),
])
