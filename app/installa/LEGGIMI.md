# App "Installa AOSP Live" (R-I4)

Versione grafica, a dito, dell'installazione su disco: come nelle live di Linux, un'icona nella live apre una schermata
dove si sceglie il disco, si conferma due volte e si guarda l'avanzamento. **Solo nella live**: nel sistema installato
l'icona non c'e'. Una sola schermata, tablet 1280x800 in orizzontale e in verticale, testi in inglese con la traduzione
italiana (`res/values-it`, lingua predefinita en_US come le altre app). L'altra versione (a testo, dal menu di avvio) e' I3.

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
  <tipo> <modello>`; le righe `ESCLUSO` non si mostrano). Il disco della live e le aree speciali li esclude il motore.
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
- **Icona solo in live**: l'attivita' e' **spenta nel manifesto** (`android:enabled="false"`); `LiveReceiver` (`BOOT_COMPLETED`)
  la accende se c'e' `ro.boot.chuwi_live=1` (la proprieta' che nasce da `androidboot.chuwi_live=1`, messa da `crea-immagine-live.sh`)
  e la tiene spenta altrimenti. In live `/data` sta in RAM, quindi a ogni avvio la accende di nuovo; nel sistema installato non
  la accende mai. Se qualcuno la apre lo stesso (`am start`), l'app dice che funziona solo dalla chiavetta e non fa nulla.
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

## Prova

`app/installa/prova-installa-app.sh` (server, in background, `--stato`, `--help`; ultima riga `PROVA INSTALLA APP: SI/NO (motivo)`),
da lanciare dopo la build dentro `script/coda-build.sh` (vedi l'intestazione dello script): live in QEMU con la chiavetta USB e un
NVMe vuoto da 20 GiB; icona fra le attivita' del launcher; elenco; strada dell'errore (disco "guasto" dello stub); strada buona
fino a "Installation complete" con il dominio `chuwi_installa` visto da `ps -AZ`; riapertura dopo `force-stop` in italiano; Riavvia
(la VM, con `-no-reboot`, si ferma); nessun `avc: denied` di `chuwi_installa`; l'attivita' e' spenta di serie nel manifesto (aapt2). L'avvio vero senza `androidboot.chuwi_live=1` non si fa con l'immagine live (senza la zram di `live.rc` Android non finisce l'avvio: `userdata` e' il segnaposto); l'assenza dell'icona nel sistema installato si controlla nella prova di avvio dal disco installato (R-I2).
`--motore-vero` (dopo il merge col motore): l'elenco deve avere solo l'NVMe e **mai** la chiavetta; alla fine il disco ha una GPT.

## Punti da cambiare al merge col motore vero (ramo `binario-I2-motore`)

1. **Stub**: togliere `stub/` e il modulo `chuwi-installa-stub` da `Android.bp` e da `frammento-prodotto.mk` (`PRODUCT_PACKAGES`).
   Il motore vero deve installarsi come **`/system_ext/bin/chuwi-installa`** (modulo `cc_binary` `system_ext_specific: true`; se
   invece va in `/system/bin` o `/vendor/bin` cambiano `MOTORE` e `file_contexts`, vedi sotto). Il file `stub/` sta in
   `app/installa/stub/` (e non in `live/installa/`) perche' `sincronizza.sh` copia solo `app/<nome>/` verso `vendor/chuwiandroid/<nome>/`.
2. **Percorso del motore**: una riga di `ponte/chuwi-installa-ponte.c` (`#define MOTORE`) e la riga
   `/system_ext/bin/chuwi-installa(-ponte)?` di `sepolicy-system-ext/private/file_contexts` (stessa etichetta del ponte).
3. **Il motore deve aprire solo i nodi dei dischi interi** (`/dev/block/nvme0n1`, `sda`, `mmcblk0`: `chuwi_installa_disco_device`),
   non quelli delle partizioni (`block_device`, vietati da AOSP: neverallow di `domain.te`): scrive la GPT e copia a scostamenti. Se serve
   altro (partizioni della chiavetta di partenza, `BLKRRPART`, mount della nuova EFI da un nodo di partizione), si guardano i rifiuti
   `avc: denied` di `chuwi_installa` della prova con `--motore-vero` e si aggiunge una regola alla volta: le ioctl del file `.te`
   sono quelle che il motore *probabilmente* usa. Il mount vfat di un nodo di partizione `block_device` potrebbe richiedere un'altra
   strada (loop device, o scrivere la FAT dal motore).
4. **Dischi senza modello**: se `DISCO` ha il modello vuoto l'app mostra "Disco senza nome (<nome>)".
5. Le **parole di `FASE`** note all'app (tradotte): `prepar*`, `partiz*`/`tabella*`/`gpt*`, `copi*`, `verific*`/`controll*`,
   `avvio*`/`boot*`/`config*` (`InstallaActivity.nomeFase`); le altre si mostrano com'e'.
6. `prova-installa-app.sh --motore-vero` al posto della prova con lo stub (l'elenco deve avere solo il NVMe e mai la chiavetta).

## Limiti

- Il motore vero non e' ancora provato con questo ponte e questa sepolicy (qui c'e' lo stub): i permessi sui dischi sono da completare
  con i rifiuti reali.
- La proprieta' di richiesta la puo' scrivere ogni `platform_app` (non solo questa app): la protezione vera e' che il motore esclude da
  se' il disco della live e i dischi non adatti, e che il ponte parte solo in live.
- Il riavvio usa `PowerManager.reboot(null)`; se il permesso fosse negato l'app lo dice e si spegne dal tasto di accensione.
