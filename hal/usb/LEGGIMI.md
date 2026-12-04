# hal/usb/ - passo 3.7: chiavette e dischi USB, tastiera e mouse a caldo

Nessun HAL nostro: le chiavette sono gestite da `vold` (archivio rimovibile "public": FAT, FAT32, exFAT) e mostrate da
DocumentsUI tramite ExternalStorageProvider; tastiera e mouse USB passano dal kernel (xHCI, usbhid) a EventHub senza
altro. Questa cartella contiene solo la prova ripetibile e la spiegazione dei pezzi che stanno altrove.

## Che cosa serve e dove sta

| Pezzo | Dove | Perche' |
|---|---|---|
| Voce `voldmanaged=usb:auto` | `device/fstab.chuwiandroid` | senza, vold non conosce nessun disco rimovibile: `sm list-disks` e' vuoto anche con la chiavetta collegata (provato) |
| exFAT fisso nel kernel | `kernel/android.config`, sezione 22 | `vold` offre exFAT solo se `exfat` e' in `/proc/filesystems` (`system/vold/fs/Exfat.cpp`); da modulo non compare finche' non e' caricato e su Android nessun `request_module` funziona (come per il Wi-Fi) |
| Set di caratteri predefinito di FAT = `utf8` | `kernel/android.config`, sezione 22 | la base lo aveva su `ascii`, che e' il modulo `nls_ascii`, non caricabile su richiesta: ogni montaggio FAT falliva con `FAT-fs: IO charset ascii not found` (ENOENT, "failed to mount" nel registro di vold; visto in QEMU). Trovato dalla prova |
| USB storage, UAS, xHCI/EHCI, SCSI disk, FAT/VFAT, NLS 437/ISO8859-1/UTF-8 | `kernel/android.config`, sezioni 3 e 4 | gia' fissi dal capitolo 1 |
| `mkfs.exfat`, `fsck.exfat`, `fsck_msdos`, `newfs_msdos` | immagine di AOSP | gia' presenti |

La riga dell'fstab e' `/devices/*/usb*/*/block/sd*  auto  auto  defaults  voldmanaged=usb:auto`: `vold` la confronta
(`fnmatch`, il `*` passa anche le `/`) con il percorso sysfs di ogni disco nuovo. Vale per qualunque controller USB
(PCI o di piattaforma), con o senza hub, per chiavette, dischi, UAS e lettori di schede USB; non vale per i dischi
interni (NVMe, SATA, eMMC/SD su bus MMC) ne' per i lettori ottici USB (`sr*`). Nessun nome di modello.

## Come lo vede l'utente (progetto di AOSP, non nostro)

Un volume pubblico non adottabile, come una chiavetta USB, resta montato solo nella vista grezza `/mnt/media_rw/<uuid>`
(`mountFlags=0` in `dumpsys mount`: `StorageManagerService` lo rende visibile alle app in `/storage/<uuid>` solo se
adottabile o primario). Lo vede e lo usa il file manager (DocumentsUI), tramite il provider dei documenti
(ExternalStorageProvider), che lavora proprio su quel percorso: la radice compare con l'etichetta della chiavetta
(`content query --uri content://com.android.externalstorage.documents/root`) e se ne leggono, scrivono e copiano i
file con il selettore di file di sistema. Le altre app non vedono `/storage/<uuid>` (come sui telefoni con una USB OTG).

## Prova

`prova-usb.sh` (`--help`; ultima riga `USB: SI` / `USB: NO (motivo)`; porta adb 5602; registri in
`log/prova-usb-<data>/`), da lanciare sul server:
1. FAT32 con MBR gia' collegata all'avvio, FAT32 senza tabella, exFAT con MBR collegate a caldo dal monitor di QEMU
   (`drive_add` + `device_add usb-storage` su xHCI);
2. per ciascuna: volume pubblico montato (`sm list-volumes`), tipo di file system ed etichetta (`dumpsys mount`),
   radice e contenuto nel provider dei documenti (quello del file manager: LEGGIMI.TXT, Foto, prova.bin), lettura di
   un file preparato fuori, scrittura di 8 MiB sul montaggio grezzo con sha256 identico dopo `drop_caches`, espulsione (`sm unmount`) senza errori di vold, stacco e sparizione;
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
- Il disco da cui la live e' avviata (chiavetta USB) compare anch'esso come disco in `sm list-disks`: provato in QEMU
  avviando `live-seriale.img` da `usb-storage` (`avvio-qemu.sh --disco ... --uefi`, `QEMU_DISCO_TIPO=usb`): `sm list-disks`
  mostra `disk:8,0`, nessun volume pubblico, nessun montaggio in `/mnt/media_rw` (le sue partizioni non sono "Basic Data":
  ESP e Linux). Da controllare sul tablet che in Impostazioni/file manager non compaia nulla di strano.
- Lettore microSD interno e slot SD (bus MMC) non coperti: nel Chuwi l'eMMC di sistema sta sullo stesso bus e una voce
  generica `mmc*` lo catturerebbe. Se serve, va fatta con una regola per dispositivo rimovibile (attributo `removable`).
- Alimentazione di hub e dischi: il touchscreen del Chuwi si scollega con l'hub collegato (nota del 2026-12-03), non
  dipende da questo lavoro.
