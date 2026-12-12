# App "AOSP INSTALLER" (R-I4, rifiniture R-F2/F3/F4)

Versione grafica, a dito, dell'installazione su disco: come nelle live di Linux, un'icona nella live apre una schermata
dove si sceglie il disco, si conferma due volte e si guarda l'avanzamento. **Solo nella live**: nel sistema installato
l'app non esiste (F4, sotto). Una sola schermata, tablet 1280x800 in orizzontale e in verticale. Il nome, "AOSP INSTALLER", e'
lo stesso in ogni lingua (F2; la voce del menu di avvio resta "Installa AOSP Live"). **Lingua**: l'app segue la lingua di
sistema (F3): `res/values` inglese (predefinito), `values-it`, `values-fr`, `values-de`, `values-es`, `values-pt`; per le
altre lingue resta l'inglese. L'attivita' dichiara `configChanges` con `locale|layoutDirection` e in `onConfigurationChanged`
richiama `mostra(fase)`: cambiando la lingua con l'app aperta l'interfaccia si ridisegna subito, rileggendo tutte le stringhe
da `getString`, senza perdere lo stato (fase, disco scelto, installazione in corso: il sondaggio non si tocca; l'eventuale
dialogo di seconda conferma si riapre nella lingua nuova). Il motivo di un errore, gia' scritto nel campo, resta nella lingua
in cui e' nato. L'altra versione (a testo, dal menu di avvio) e' I3 e dal 2026-12-12 e' in inglese: la parola di conferma
da digitare e' `ERASE` (l'interfaccia macchina `--conferma CANCELLA` usata dal ponte non cambia).

## Come funziona

```
app InstallaLive (platform_app)              init                         ponte (dominio chuwi_installa)        motore
  setprop sys.chuwi.installa.elenca=<id> -----> on property:... start -----> chuwi-installa-ponte elenca <id>
                                                                               chuwi-installa --elenca  ------------> DISCO ... / ELENCO: SI
  legge /data/chuwi-installa/elenca.txt  <----- (ID <id>, righe del motore, FINE <codice>)
  setprop sys.chuwi.installa.disco=<nome>
  setprop sys.chuwi.installa.installa=<id> ---> start ----------------------> chuwi-installa-ponte installa <id> <nome>
                                                                               chuwi-installa --installa <nome> --conferma CANCELLA
  legge /data/chuwi-installa/installa.txt <---- FASE / AVANZAMENTO / ESITO: SI|NO (motivo)
  PowerManager.reboot()  (pulsante Riavvia)
```

- **L'app non scrive sui dischi** e non decide quali sono adatti: mostra quello che dice il motore (`DISCO <nome> <byte>
  <tipo> <modello>`; delle righe `ESCLUSO` si legge solo `ESCLUSO <nome> troppo-piccolo:<byte-necessari>`, mostrato fra i dischi
  non scegliibili come "troppo piccolo, servono almeno N GB"; gli altri motivi non si mostrano). Il disco della live e le aree
  speciali li esclude il motore. Lo spazio necessario (niente soglia fissa) lo calcola il motore dalla GPT della sorgente:
  partizioni copiate a 1 MiB + 2 GiB per i dati + GPT di riserva (`spazio_necessario`, usata da `--elenca`, `--interattivo` e `--installa`).
- **Doppia conferma**: toccato un disco compare l'avviso rosso "Tutto il contenuto di <modello> verra' cancellato"; poi un
  dialogo con il pulsante "Cancella e installa" **spento finche' non si spunta "Ho capito"**. Solo allora l'app scrive le
  proprieta'. La conferma `--conferma CANCELLA` al motore la mette il ponte (l'utente l'ha gia' data nell'app).
- **Avanzamento**: barra e fase (`FASE <parola>`, tradotte se la parola e' una di quelle note, altrimenti mostrata com'e'),
  schermo tenuto acceso, tasto indietro disattivato. A fine lavoro "Installazione completata: togli la chiavetta e riavvia" e
  il pulsante **Riavvia**; in errore il motivo (testo fra parentesi di `ESITO: NO (...)`) e il ritorno all'elenco. Se l'app
  viene chiusa e riaperta durante l'installazione, riprende a seguirla (e dopo il successo mostra ancora "completata").
- **Il ponte** (`ponte/chuwi-installa-ponte.c`, C, `cc_binary` in system_ext): controlla gli argomenti (id numerico, disco di
  sole minuscole e cifre), **rifiuta di installare se non si e' in live** (`ro.boot.chuwi_live` != 1: nel sistema installato
  il motore non ha un disco "della live" da escludere), lancia il motore e ne copia l'uscita in `/data/chuwi-installa/<azione>.txt`
  preceduta da `ID <id>` e seguita da `FINE <codice>` (124 se il motore tace per troppo tempo e viene fermato).
- **Servizi di init** (`init.installa.rc`, in `/system_ext/etc/init/`): `chuwi_installa_elenca` e `chuwi_installa_installa`,
  oneshot e disabled, avviati dai trigger `on property:sys.chuwi.installa.{elenca,installa}=* && property:ro.boot.chuwi_live=1`.
  Il dominio viene dall'etichetta dell'eseguibile (`init_daemon_domain`), nessun `seclabel`, nessuna shell; root con la sola
  capacita' `SYS_ADMIN`. Il disco passa come argomento (`${sys.chuwi.installa.disco}`).
- **Icona sempre presente in live** (I5, APP-39): l'attivita' e' sempre accesa, niente `android:enabled="false"`, niente ricevitore
  di `BOOT_COMPLETED`: sul tablet vero quel meccanismo non faceva comparire l'icona. Il nome e' "AOSP INSTALLER" in ogni lingua.
  `InstallaActivity.inLive()` guarda `ro.boot.chuwi_live` (nata da `androidboot.chuwi_live=1`, messa da `crea-immagine-live.sh`):
  il ramo `NON_LIVE` (avviso tradotto, nessun comando) resta solo come difesa, perche' nel sistema installato l'app non c'e' piu;
  il ponte e il trigger init rifiutano comunque ogni richiesta fuori dalla live (la sicurezza sta li', non nell'icona).
- **Nel sistema installato l'app non esiste** (F4, APP-40). Il sistema installato e' una copia byte per byte della live
  (`system_ext` compreso): l'APK non si puo' escludere in build, e niente eventi di Android (il ricevitore non aveva funzionato).
  Il motore scrive nella voce di avvio del disco installato `chuwi.installato=1` (lo legge lo stadio zero) e
  `androidboot.chuwi_installato=1` (diventa `ro.boot.chuwi_installato`); `init.installa.rc` ha `on post-fs && property:
  ro.boot.chuwi_installato=1` con `mount none /system_ext/etc/chuwi-installa-vuota /system_ext/app/InstallaLive bind`: sopra
  la cartella dell'app compare una cartella senza APK (`vuota/LEGGIMI.txt`, copiata in `system_ext/etc/chuwi-installa-vuota/`
  da `frammento-prodotto.mk`), PackageManager non trova nulla e il pacchetto non esiste (`pm list packages`, icona, `am start`).
  Perche' cosi': lo stadio zero non puo' (`system_ext` lo monta il primo stadio di Android dopo di lui); un tmpfs non va (senza
  `context=` e' `tmpfs`, che `system_server` non puo' leggere; con `context=` servirebbero un tipo nuovo e regole in piu); il
  bind di una cartella gia' presente ha etichetta `system_file` come l'APK e non chiede **nessuna regola SELinux nuova**
  (`allow init system_file:dir mounton` c'e' gia' in `private/init.te`; `system_file` non e' `exec_type`, quindi il neverallow di
  `domain.te` sul mounton non scatta). Nella live non succede nulla (condizione falsa); se il mount fallisse l'avvio prosegue.
- **Niente permessi inutili**: app firmata con la chiave di piattaforma (`certificate: "platform"`, `platform_apis: true` per
  `android.os.SystemProperties`), non privilegiata; il solo permesso e' `REBOOT` (signature, dato dalla firma).

## SELinux (`sepolicy-system-ext/private/`, tutto lato system_ext: Treble rispettato)

- Dominio **`chuwi_installa`** (coredomain, non permissive, non `su`): ponte e motore, tipo dell'eseguibile
  `chuwi_installa_exec` (stesso per i due, il ponte lancia il motore senza cambiare dominio).
- Proprieta' `sys.chuwi.installa.*` (`chuwi_installa_prop`, `system_internal_prop`: le legge init, il trigger sta in /system_ext):
  le scrive solo `platform_app`.
- **Neverallow di AOSP che contano** (APP-35): `neverallow { domain -kernel -init -recovery } block_device:blk_file { open read write }`
  (`system/sepolicy/private/domain.te`): nessun dominio nuovo puo' aprire i dischi come `block_device`; AOSP chiede di rietichettare
  con un tipo piu' specifico. I nodi dei dischi **interi** (`nvme0n1`, `mmcblk0`, `sd?`) hanno quindi il tipo
  `chuwi_installa_disco_device` (`file_contexts`); le **partizioni** restano `block_device` (le usano init, dm, vold, fsck: non si
  toccano). Conseguenza per il motore: lavora sui nodi interi, con gli scostamenti (GPT, copie, impronte). E `mknod` e' ristretto
  a kernel/init/ueventd/vold/apexd: il motore non puo' crearsi nodi, usa quelli di ueventd.
- Permessi: lettura e scrittura dei nodi interi (+ ioctl `BLKGETSIZE64 BLKSSZGET BLKRRPART BLKFLSBUF BLKDISCARD BLKZEROOUT`...),
  `sys_admin`, mount vfat temporaneo della nuova EFI su `/dev/chuwi-installa` (tipo `chuwi_installa_mnt_file`, `context=` al mount),
  lettura di sysfs e `/proc/cmdline`, scrittura dell'uscita in `/data/chuwi-installa` (`chuwi_installa_data_file`, `core_data_file_type`,
  letta dall'app). Niente `dontaudit` larghi (solo quello di `installd` sulle quote, come per la scatola nera).

## Il motore (`motore/`)

Programma C statico (`motore/chuwi-installa.c`, `cc_binary` `chuwi-installa`, `system_ext_specific`, installato come
`/system_ext/bin/chuwi-installa`; lo stesso sorgente si compila con `gcc -static` per la ramdisk della live, versione a testo
`--interattivo` lanciata con `chuwi.installa=1`). Interfaccia e regole di sicurezza: commento in testa al sorgente. Il percorso
installato e' `MOTORE` in `ponte/chuwi-installa-ponte.c` e la riga `/system_ext/bin/chuwi-installa(-ponte)?` di
`sepolicy-system-ext/private/file_contexts`: se cambia, vanno cambiati insieme.

### Che cosa tocca (tutto, per le regole SELinux)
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

### Scritture sul disco di destinazione, in ordine
1. azzeramento di primo e ultimo MiB (la vecchia tabella sparisce); 2. copia a blocchi delle partizioni (CRC32); 3. testa e coda
di `userdata` azzerate; 4. rilettura senza cache e confronto; 5. voce di avvio nella FAT32 della ESP (una sola voce, `loader.conf` a
menu nascosto, `installa.conf` cancellata, FSInfo e FAT aggiornate) e rilettura; 6. GPT nuova (riserva, primaria, MBR protettivo);
7. `BLKRRPART` (non fatale: serve solo perche' il sistema in corso veda le partizioni nuove) e controllo finale della GPT.
La nuova voce deve stare nei cluster che `android.conf` ha gia' (la FAT32 non si allarga): altrimenti il motore si ferma con
`voce-troppo-grande-per-i-cluster-di-...` e il disco resta senza tabella (primo MiB vuoto), non a meta'.

### Come la sepolicy copre quello che il motore legge
- **Nessun mount, nessun mknod**: niente tipo di punto di montaggio, niente regole `filesystem`, niente `SYS_ADMIN` (il servizio ha
  `capabilities` vuoto: `BLKRRPART` fallisce con EPERM, non e' fatale; la ioctl resta consentita a livello SELinux).
- Nodi dei dischi interi: `chuwi_installa_disco_device` (APP-35); ioctl `BLKFLSBUF`, `BLKSSZGET`, `BLKRRPART`.
- sysfs: i `coredomain` non leggono file `sysfs` generici (neverallow di `coredomain.te`): `size`, `ro`, `dev`, `removable`, `partition`
  del disco e delle sue partizioni, `model`/`vendor`/`type` (SCSI/USB/SATA), `model` (NVMe), `name`/`type` (MMC) hanno l'etichetta
  `sysfs_devices_block` (`file_contexts`: i dischi sd e mmc stanno sotto `.../block/<d>/`, gli NVMe sotto `.../nvme/nvme<N>/<d>/`);
  `/sys/class/block` e le cartelle `holders` sono dir/collegamenti (`sysfs_block`, `sysfs`); i `loop*/loop/backing_file` e i dischi virtuali
  stanno sotto `/sys/devices/virtual/block/`, gia' `sysfs_devices_block` per AOSP.
- `/proc/cmdline` (`proc_cmdline`), `/proc/swaps` (`proc_swaps`); `/proc/self/mountinfo` ha l'etichetta del processo stesso (regola di AOSP per `self`).
- La rietichettatura dei nodi interi non toglie permessi a nessuno: nella policy di AOSP e nostra nessun dominio usa i nodi interi di
  `block_device` (vold crea i suoi in `/dev/block/vold`, fsck/gsid/apexd usano tipi specifici o le partizioni, init/ueventd/kernel
  sono esenti dal neverallow e ueventd ha regole su `dev_type`); le prove non mostrano rifiuti nuovi (vedi PROBLEMI APP-38).

## Prova

`app/installa/prova-installa-app.sh` (server, in background, `--stato`, `--help`; ultima riga `PROVA INSTALLA APP: SI/NO (motivo)`),
da lanciare dopo la build dentro `script/coda-build.sh`: live in QEMU con la chiavetta USB e un NVMe vuoto da 20 GiB; icona fra le
attivita' del launcher subito in live, con nome "AOSP INSTALLER" e testi inglesi (lingua di sistema en_US); l'elenco ha SOLO l'NVMe e **mai** la chiavetta;
**cambio della lingua di sistema con l'app aperta** (sull'elenco e a fine installazione): `cmd locale set-device-locale it-IT` (Android 17,
`LocaleManagerShellCommand`: passa da `LocalePicker.updateLocale`, come la schermata Lingua di Impostazioni; `settings put system system_locales`
da solo non fa ridisegnare nulla) e i testi diventano italiani senza riaprire e senza perdere lo stato, poi di nuovo `en-US`; avviso, doppia conferma,
avanzamento, "Installation complete"; il motore gira nel dominio `u:r:chuwi_installa:s0`; dopo `force-stop` l'app riprende l'esito (sistema in italiano);
Riavvia ferma la VM; nessun `avc: denied` di `chuwi_installa`; il disco ha una GPT; poi avvio dal SOLO NVMe: `boot_completed`, riga di comando
con `androidboot.chuwi_installato=1` e senza parametri di live, `/data` ext4 su userdata; **l'app e' assente** (`pm list packages` senza
`org.chuwiandroid.installa`, nessuna attivita' LAUNCHER, `am start` fallisce, la cartella vuota montata sopra `/system_ext/app/InstallaLive`)
e nessun avc legato all'installer o ai mount. (`--stub` per provare con uno stub del motore finto, non piu' nell'albero.)

## Limiti

- La proprieta' di richiesta la puo' scrivere ogni `platform_app` (non solo questa app): la protezione vera e' che il motore esclude da
  se' il disco della live e i dischi non adatti, e che il ponte parte solo in live.
- Il riavvio usa `PowerManager.reboot(null)`; se il permesso fosse negato l'app lo dice e si spegne dal tasto di accensione.
