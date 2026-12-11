# Motore di installazione (`chuwi-installa`)

Programma C statico (`chuwi-installa.c`) che elenca i dischi e installa il sistema su uno di essi. Lo usano la versione
a testo (`--interattivo`, lanciata dallo stadio zero della live con `chuwi.installa=1`) e l'app grafica (ponte
`/system_ext/bin/chuwi-installa-ponte`, dominio SELinux `chuwi_installa`). Interfaccia e regole di sicurezza: commento in testa al sorgente.
Compilazione: `Android.bp` (cc_binary `chuwi-installa`, `system_ext_specific`, statico) per Android; `gcc -static` in
`live/costruisci-stadio-zero.sh` per la ramdisk della live.

## Che cosa tocca (tutto, per le regole SELinux)
Nessun `mount`, nessun `mknod`, nessun nodo di partizione: la voce di avvio si riscrive direttamente nella FAT32 della ESP,
sul nodo del disco intero con lo scostamento della partizione.

| Percorso | Uso | Obbligatorio |
|---|---|---|
| `/dev/block/<d>` (o `/dev/<d>` nella ramdisk della live) | solo dischi interi (`nvme0n1`, `mmcblk0`, `sda`): lettura della GPT, scansione per trovare il disco sorgente, copia, verifica; sul disco di destinazione anche scrittura e ioctl `BLKFLSBUF`, `BLKSSZGET`, `BLKRRPART` | si |
| `/proc/cmdline` | `androidboot.boot_part_uuid` (disco sorgente) | si (o `--sorgente`) |
| `/proc/self/mountinfo`, `/proc/swaps` | disco in uso (major:minor, swap) | si |
| `/sys/class/block/` (elenco) | nomi dei dischi e delle partizioni | si |
| `/sys/class/block/<n>/size`, `ro`, `dev`, `partition` (esistenza) | dimensione, sola lettura, major:minor, distinzione disco/partizione | si |
| `/sys/class/block/<p>/dev` e `<d>/<p>/partition` | partizioni del disco, per confrontare i major:minor con mountinfo | si |
| `/sys/class/block/<d>` (collegamento simbolico), `<d>/device/model`, `vendor`, `name`, `type` | tipo (usb/sata/emmc) e modello mostrati | no (senza: tipo "altro", "disco senza nome") |
| `/sys/class/block/<d>/holders`, `<d>/<p>/holders`, `loopN/loop/backing_file` | dischi sotto device-mapper o loop; servono solo nella ramdisk della live | no (se non leggibili si ignorano) |

Non si legge `removable`, ne' `/dev/urandom` (i GUID vengono da `getrandom(2)`), ne' si creano file o cartelle temporanee.
Il nodo del disco sorgente si apre in sola lettura; il disco di destinazione si apre con `O_EXCL`.

## Scritture sul disco di destinazione, in ordine
1. azzeramento di primo e ultimo MiB (la vecchia tabella sparisce); 2. copia a blocchi delle partizioni (CRC32); 3. testa e coda
di `userdata` azzerate; 4. rilettura senza cache e confronto; 5. voce di avvio nella FAT32 della ESP (una sola voce, `loader.conf` a
menu nascosto, `installa.conf` cancellata, FSInfo e FAT aggiornate) e rilettura; 6. GPT nuova (riserva, primaria, MBR protettivo);
7. `BLKRRPART` (non fatale: serve solo perche' il sistema in corso veda le partizioni nuove) e controllo finale della GPT.
La nuova voce deve stare nei cluster che `android.conf` ha gia' (la FAT32 non si allarga): altrimenti il motore si ferma con
`voce-troppo-grande-per-i-cluster-di-...` e il disco resta senza tabella (primo MiB vuoto), non a meta'.
