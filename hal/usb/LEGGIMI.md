# hal/usb/ - passo 3.7: chiavette e dischi USB, tastiera e mouse a caldo

Nessun HAL nostro: le chiavette sono gestite da `vold` (archivio rimovibile "public": FAT, FAT32, exFAT) e mostrate da
DocumentsUI tramite ExternalStorageProvider; tastiera e mouse USB passano dal kernel (xHCI, usbhid) a EventHub senza
altro. Questa cartella contiene solo la prova ripetibile e la spiegazione dei pezzi che stanno altrove.

## Che cosa serve e dove sta

| Pezzo | Dove | Perche' |
|---|---|---|
| Voce `voldmanaged=usb:auto` | `device/fstab.chuwiandroid` | senza, vold non conosce nessun disco rimovibile: `sm list-disks` e' vuoto anche con la chiavetta collegata (provato) |
| exFAT fisso nel kernel | `kernel/android.config`, sezione 22 | `vold` offre exFAT solo se `exfat` e' in `/proc/filesystems` (`system/vold/fs/Exfat.cpp`); da modulo non compare finche' non e' caricato e su Android nessun `request_module` funziona (come per il Wi-Fi) |
| USB storage, UAS, xHCI/EHCI, SCSI disk, FAT/VFAT, NLS 437/ISO8859-1/UTF-8 | `kernel/android.config`, sezioni 3 e 4 | gia' fissi dal capitolo 1 |
| `mkfs.exfat`, `fsck.exfat`, `fsck_msdos`, `newfs_msdos` | immagine di AOSP | gia' presenti |

La riga dell'fstab e' `/devices/*/usb*/*/block/sd*  auto  auto  defaults  voldmanaged=usb:auto`: `vold` la confronta
(`fnmatch`, il `*` passa anche le `/`) con il percorso sysfs di ogni disco nuovo. Vale per qualunque controller USB
(PCI o di piattaforma), con o senza hub, per chiavette, dischi, UAS e lettori di schede USB; non vale per i dischi
interni (NVMe, SATA, eMMC/SD su bus MMC) ne' per i lettori ottici USB (`sr*`). Nessun nome di modello.

## Prova

`prova-usb.sh` (`--help`; ultima riga `USB: SI` / `USB: NO (motivo)`; porta adb 5592; registri in
`log/prova-usb-<data>/`), da lanciare sul server:
1. FAT32 con MBR gia' collegata all'avvio, FAT32 senza tabella, exFAT con MBR collegate a caldo dal monitor di QEMU
   (`drive_add` + `device_add usb-storage` su xHCI);
2. per ciascuna: volume pubblico montato (`sm list-volumes`), tipo di file system ed etichetta (`dumpsys mount`),
   radice nel provider dei documenti (quello del file manager), lettura di un file preparato fuori, scrittura di
   8 MiB con sha256 identico dopo `drop_caches`, espulsione (`sm unmount`) senza errori di vold, stacco e sparizione;
3. exFAT staccata di colpo (senza espulsione) e ricollegata: il file scritto prima e' intatto; FAT32 ricollegata:
   idem;
4. a fine prova, fuori dalla VM: `fsck.vfat -n` / `fsck.exfat -n` puliti e sha256 del file letto con mtools uguale a
   quello scritto dalla VM;
5. tastiera e mouse USB collegati a caldo: compaiono in EventHub (KEYBOARD|ALPHAKEY, CURSOR), tasti e movimento
   arrivano dal kernel (`getevent`), KEYCODE_POWER dalla tastiera USB spegne e riaccende lo schermo, staccati spariscono;
6. vold sempre lo stesso processo, nessun crash, nessun rifiuto SELinux per vold/fsck/rimovibili.

## Limiti noti, da verificare sul tablet

- NTFS non e' offerto da vold (nessun supporto in AOSP): una chiavetta NTFS compare ma "non montabile" (si puo' solo
  formattare). Ext4/F2FS esterni idem.
- Il disco da cui la live e' avviata (chiavetta USB) compare anch'esso come disco in `sm list-disks`: le sue partizioni
  non sono "Basic Data" (ESP e Linux), quindi vold non ne monta nessuna come pubblica; da controllare sul tablet che nel
  file manager non compaia nulla di strano e che non si possa "espellere" la chiavetta di sistema.
- Lettore microSD interno e slot SD (bus MMC) non coperti: nel Chuwi l'eMMC di sistema sta sullo stesso bus e una voce
  generica `mmc*` lo catturerebbe. Se serve, va fatta con una regola per dispositivo rimovibile (attributo `removable`).
- Alimentazione di hub e dischi: il touchscreen del Chuwi si scollega con l'hub collegato (nota del 2026-12-03), non
  dipende da questo lavoro.
