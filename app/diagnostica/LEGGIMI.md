# App "Diagnostica" (binario 4-G)

Diagnosi a distanza che chiunque sappia fare: si apre l'app, si tocca un pulsante, si manda un file. L'app mappa
l'hardware del dispositivo su cui gira, lo confronta con quello che Android ne ha fatto e scrive un rapporto in un file zip
che si apre anche da Windows. Nata dalla prova sul tablet di un amico (Wi-Fi che non si attiva, rotazione invertita, nessun
registro senza farsi spedire la chiavetta).

## Come funziona

```
app Diagnostica (platform_app)                      init                      raccoglitore (script vendor, dominio su)
  setprop sys.chuwi.diag.raccogli=<id> ------------> on property:... start ---> chuwi-diagnostica.sh raccogli
  attende il file "stato" = FINITO <id>  <------------------------------------- scrive <dati app>/rapporto/ e "stato"
  legge riepilogo.txt, mostra l'elenco, fa lo zip (java.util.zip) in <dati app>/rapporto.zip
  salva in Download (MediaStore)
  setprop sys.chuwi.diag.chiavetta=<id> -----------> start ------------------> chuwi-diagnostica.sh chiavetta
  attende "chiavetta.esito" = SI/NO ... <----------------------------------- monta chuwi-rapporti, copia, sync, smonta
```

- **Raccoglitore** (`chuwi-diagnostica.sh`, `init.diagnostica.rc`): due servizi di init, `chuwi_diag_raccogli` e
  `chuwi_diag_chiavetta`, disabilitati, che partono solo quando l'app scrive la proprieta' corrispondente. Come la scatola
  nera gira nel dominio SELinux `su` (permissive, esiste solo nelle build userdebug/eng, cioe' in tutte le immagini di oggi):
  per una futura build "user" servira' un dominio proprio con permessi stretti (da fare con la 6.1, limite annotato).
  Non c'e' nessun processo in attesa: tra una richiesta e l'altra non gira nulla. Si spegne con `chuwi.diagnostica=0` sulla
  riga di comando del kernel; `CHUWI_DIAGNOSTICA=0` in build lo toglie dall'immagine.
- **Proprieta' di richiesta**: `sys.chuwi.diag.raccogli` e `sys.chuwi.diag.chiavetta` (tipo `chuwi_diagnostica_prop`, sepolicy in
  `app/diagnostica/sepolicy-system-ext/private/diagnostica.te` e `property_contexts`). Sono proprieta' **di sistema**, non vendor:
  AOSP vieta (neverallow in `system/sepolicy/private/property.te`) ai domini di piattaforma di scrivere proprieta' vendor.
  Il tipo e' `system_restricted_prop` (non `internal`): il trigger `on property:` sta in un file `.rc` di `/vendor`, e init rifiuta
  ("unexported property trigger") un trigger su una proprieta' che `vendor_init` non puo' leggere (`get_prop(vendor_init, ...)`).
  Le scrive solo `platform_app_all`; l'app e' firmata con la chiave di piattaforma (`certificate: "platform"`,
  `platform_apis: true` per `android.os.SystemProperties`) e non chiede nessun permesso Android.
- **Dati verso l'app**: il raccoglitore scrive nella cartella dei dati dell'app (`/data/data/org.chuwiandroid.diagnostica/files/`),
  poi ne cambia proprietario e contesto SELinux per renderli leggibili all'app. Nessuna regola in piu' per il dominio dell'app.
- **Lo zip lo fa l'app**: su Android non c'e' uno strumento `zip` (c'e' solo `unzip`), quindi il raccoglitore prepara la
  cartella `rapporto/` e l'app la comprime con `java.util.zip` (e' poi lo stesso file che va in Download e sulla chiavetta).
- **App** (`DiagnosticaActivity`, icona nel launcher, interfaccia costruita in codice come il Segnalibro): all'apertura
  avvia da sola la raccolta (circa 10-30 s), mostra l'elenco per componente con l'esito e una riga di motivo, e dice in
  una riga cosa contiene il rapporto. Pulsanti: **Salva rapporto** (Download e, se c'e', la chiavetta), **Condividi**
  (`ACTION_SEND` sul file di Download), **Salva altrove…** (selettore di file, `ACTION_CREATE_DOCUMENT`), **Rifai**.
  Con l'extra booleano `automatico` (`am start -n org.chuwiandroid.diagnostica/.DiagnosticaActivity --ez automatico true`)
  raccoglie e salva da sola: serve alle prove. Righe di riscontro nel logcat con l'etichetta `ChuwiDiagnostica`.

## Dove finisce il rapporto

`RAPPORTO-<modello DMI>-<AAAAMMGG-HHMMSS>.zip`:
1. **Download** di Android (MediaStore): in live la cartella sta in RAM, vale per la sessione; il selettore di file di Chromium lo
   trova per allegarlo a un'email (webmail), e c'e' il pulsante Condividi.
2. **Chiavetta**: partizione FAT32 `chuwi-rapporti` (GPT tipo "dati Microsoft", `avvio/crea-immagine.sh`, 64 MiB, **etichetta di
   volume `RAPPORTI`**: FAT ammette 11 caratteri, `CHUWI-RAPPORTI` ne ha 14). Windows le da' una lettera: l'amico spegne,
   avvia Windows, attacca la chiavetta, trova lo zip e lo manda. Il raccoglitore la cerca **solo sul disco della ESP**
   (`androidboot.boot_part_uuid`, come la scatola nera, `PARTNAME=chuwi-rapporti`); mai altre partizioni, mai il disco interno.
   Come scrive dipende da chi l'ha gia' montata: su una chiavetta **USB** (il caso vero) **vold monta da solo la partizione vfat**
   come volume pubblico (`/mnt/media_rw/<id>`, con la cartella `LOST.DIR`; una seconda montatura con un altro contesto SELinux
   fallirebbe: "Same superblock, different security settings"), e il raccoglitore scrive li' (copia con nome provvisorio, `mv`,
   `sync`; non smonta, lo fa vold). Se nessuno l'ha montata (disco non gestito da vold, per esempio NVMe) la monta lui in
   `/dev/chuwi-rapporti` con `nosuid,nodev,noexec,sync` e contesto `chuwi_rapporti_file` solo per il tempo della scrittura, poi
   `sync` e smontaggio. Se la partizione manca (modo in RAM con la chiavetta staccata, immagine vecchia) l'app lo dice. Se resta poco
   spazio toglie i `RAPPORTO-*.zip` piu' vecchi. Effetto collaterale di vold: la chiavetta compare fra i volumi di memoria di Android.
3. **Altrove**: "Salva altrove…" (seconda chiavetta, scheda SD): l'unica strada quando il sistema sara' installato sul disco interno.

## Contenuto del rapporto

`RAPPORTO.txt` (in testa il riepilogo per componente: *funziona* / *driver con errori* / *nessun driver* / *non trovato*, con il motivo; per Wi-Fi e Bluetooth un *funziona* con la radio spenta porta la nota "spento: accenderlo e rifare il rapporto per provarlo": il driver c'è, la radio non è stata provata),
`riepilogo.txt` (la stessa tabella, `chiave|titolo|esito|motivo`) e `dati/`:
sistema (versione dell'immagine, kernel, riga di comando, SELinux, proprieta' di riconoscimento `ro.vendor.chuwi.hw.*`, `vendor.chuwi.audio.scheda`, `vendor.chuwi.tastiera.*`), DMI, processore e memoria, PCI, USB, ACPI, I2C/HID/SPI
(con il driver agganciato o assente), moduli (caricati e disponibili per dispositivi senza driver), errori di firmware e di
driver dal kernel, schermo e grafica (connettori DRM, modo, orientamento del pannello, renderer), ingressi e schermi tattili,
audio, sensori (IIO e la diagnosi dell'HAL: voce hwdb scelta e matrice finale, cioe' la diagnosi della rotazione, con tutti i file `in_accel_*`), `rotazione.txt` (impostazioni di rotazione e di modo finestre,
proprieta' chuwi, `dumpsys window` filtrato, `dumpsys sensorservice` con gli ultimi eventi, `device_state`, tablet mode di
`dumpsys input`; in fondo al riepilogo la riga informativa *Rotazione*: automatica on/off, rotazione del display, eventi recenti
del sensore), fotocamere
(video4linux, HAL, libcamera `cam -l`; per ogni camera USB `removable`, `physical_location`, nome ACPI e porta del root hub, e in `dati/acpi-tavole/` le tavole DSDT/SSDT in binario per leggere `_UPC`/`_PLD` con `iasl`), Wi-Fi, Bluetooth, batteria, `/sys/power`, partizioni, e `registri/` (dmesg e logcat dei
buffer system e crash dell'avvio corrente; kmsg degli ultimi due avvii precedenti della scatola nera, se c'e').

I componenti sono: Grafica, Schermo, Tocco (schermo e tocco separati), Wi-Fi, Bluetooth, Audio, Fotocamere, Sensori, Batteria,
Sospensione, USB, Moduli del kernel e una riga `Altro: ...` per ogni dispositivo PCI/USB/HID/I2C senza driver (esclusi bridge
PCI, hub USB e le classi che hanno gia' la loro riga). **L'esito e' automatico e puo' sbagliare**: i dati grezzi ci sono sempre
e la diagnosi vera si fa leggendoli. Esempio di riga: `Wi-Fi: scheda PCI 8086:7e40, driver iwlwifi caricato ma nessuna interfaccia
wireless; firmware non caricato: iwlwifi-ma-b0-gf-a0-89.ucode`.

## Riservatezza

Non contiene numeri di serie (DMI, USB, dischi), nomi delle reti Wi-Fi, indirizzi MAC completi (resta l'OUI: `98:3b:8f:xx:xx:xx`)
ne' dati delle app. Il filtro `sanea` (nello script) passa su ogni file di testo e sui registri: toglie le righe con numeri di
serie (`SerialNumber`, `product_serial`, `product_uuid`...) e con `SSID`/`BSSID`, nasconde `serialno=`, i `Uniq=` degli ingressi,
gli identificatori IPv6 `fe80::` (derivano dal MAC) e mette `xx` alle ultime tre coppie di ogni MAC. Dal DMI si leggono solo i
campi di una lista (niente `product_serial`, `product_uuid`, `board_serial`, `chassis_serial`); dal logcat solo i buffer `system` e `crash`
(non `main`, dove scrivono le app); della scatola nera solo il kmsg (il suo logcat ha tutti i buffer). La prova controlla che dei
valori riconoscibili iniettati in QEMU (serial DMI, USB, NVMe, MAC) non resti traccia.

## Prova

`script/prove/prova-diagnostica.sh` (server, in background, `--stato`, `--help`; ultima riga `PROVA DIAGNOSTICA: SI/NO (motivo)`):
vedi l'intestazione dello script. In breve: immagine live in QEMU, app aperta con `automatico`, zip in Download e nella partizione,
dispositivi virtuali col loro driver, un PCI di prova (`pci-testdev`) segnalato come "nessun driver", niente serial/MAC in chiaro, nessun
rifiuto SELinux nuovo legato alla diagnostica, e dopo lo spegnimento la partizione letta dall'immagine (tipo GPT, etichetta, `fsck.fat`,
zip integro e identico a quello di Download).

## Limiti e da provare sul tablet vero

- Solo build di sviluppo (dominio `su`), come la scatola nera.
- Windows: la lettera alla partizione e la lettura dello zip vanno viste su un Windows vero (la prova in QEMU controlla tipo GPT,
  etichetta e FAT, non Windows). La ESP non basta allo scopo perche' Windows non la mostra: per questo la partizione e' di tipo
  "dati Microsoft". Da vedere anche come Windows tratta una chiavetta con piu' partizioni (mostra solo quelle che riconosce).
- Gli esiti usano euristiche generiche (classe PCI, interfacce USB, nodi sysfs); l'abbinamento con `ANALISI-TABLET.md`
  (Wi-Fi Intel CNVi, accelerometro NSA2513 con la sua voce hwdb, IPU6 e due sensori, ALC269) si controlla sul tablet.
- MediaStore in live: Download sta in RAM e vale per la sessione.
