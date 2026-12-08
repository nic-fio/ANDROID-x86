# Prova in QEMU di `init_dev_config` (ramo `binario-init-dev-config`, 2026-12-08)

Prototipo: `hal/riconoscimento/` (binario `chuwi_init_dev_config`, `frammento-prodotto.mk` con
`ro.vendor.init_dev_config.path=/vendor/bin/chuwi_init_dev_config`, `sepolicy/`, ponte rc). Prova:
`script/prove/prova-init-dev-config.sh` (cinque scenari: hi10max, generico, fallisci, crash, lento). Build
`chuwiandroid_x86_64-aosp_current-userdebug`, SELinux enforcing, nessun permissive. Il DMI dell'Hi10 Max e' simulato con
`-smbios type=1,...` e `type=2,...` (manufacturer "CHUWI Innovation And Technology", product "Hi10 Max" / "CW132M", version "V2").
Log completi: `/media/CHUWI-ANDROID/log/prova-init-dev-config-2026-12-08-073912/<scenario>/` (`dmesg.txt`, `getprop.txt`, `prop-prova.txt`, `dmi.txt`, `avc.txt`, `boot_progress.txt`) e le
console seriali `/media/CHUWI-ANDROID/log/avvio-qemu-2026-12-08-073912.seriale.log` e seguenti.

## Esito

| | Domanda | Esito |
|---|---|---|
| a | il binario viene eseguito da init in early-init? | SI |
| b | legge DMI, ACPI, PCI in quel momento? | SI (PCI solo se ci si limita ad allora: vedi sotto) |
| c | imposta proprieta' e scelta APEX con regole minime? | PARZIALE: SKU diretta NO (neverallow di AOSP), tutto il resto SI; la SKU passa da un ponte in vendor_init |
| d | costo e comportamento in caso di guasto | 2-4 ms; guasti non bloccano; un binario lento ritarda l'avvio di altrettanto |

## a) Esecuzione in early-init

Il punto `exec_start init_dev_config` c'e' nella nostra build e la proprieta' del percorso e' letta. Dal `dmesg` (scenario hi10max):

```
[    0.745664] init: starting service 'init_dev_config'...
[    0.747761] init: SVC_EXEC service 'init_dev_config' pid 119 (uid 1000 gid 0+0 context u:r:init_dev_config:s0) started; waiting...
[    0.750125] chuwi_init_dev_config: avvio (uid=1000, t=691 ms, kmsg_errno=0)
```

Il binario gira come utente `system` nel dominio `u:r:init_dev_config:s0`, a 0,69-0,75 s dall'avvio del kernel (apexd-bootstrap viene dopo).
Serve bionic di bootstrap (`bootstrap: true`, `vendor: true` in `Android.bp`).

## b) Identita' della macchina

Con `-smbios` (`hi10max/dmesg.txt`):

```
chuwi_init_dev_config: DMI sys_vendor='CHUWI Innovation And Technology' product_name='Hi10 Max' board_name='CW132M' board_version='V2'
chuwi_init_dev_config: ACPI: 45 dispositivi, primi: PNP0C0F:0f LNXCPU:03 device:06 PNP0C0F:06 PNP0C0F:0d LNXCPU:01
chuwi_init_dev_config: PCI: 8 dispositivi, primi: 0000:00:1f.2=0x8086:0x2922 0000:00:1f.0=0x8086:0x2918 0000:00:01.0=0x1234:0x1111 ...
chuwi_init_dev_config: SKU scelta: hi10max-v2
```

Senza `-smbios` (`generico`): `sys_vendor='QEMU' ... board_name='(errno 2)'` (QEMU senza type=2 non ha `board_name`) e SKU `generico`.
Regole SELinux sufficienti: `r_dir_file` su `sysfs_chuwi_dmi` (etichetta nostra per `/devices/virtual/dmi/id`, gia' in `device/sepolicy/genfs_contexts`) e su `sysfs`.
**Avvertenza:** nello scenario `lento` (stesso binario, ma lettura 3 s dopo) gli attributi PCI `vendor`/`device` danno `errno 13`: dopo
il coldboot sono etichettati `sysfs_gpu` (verificato con `ls -Z` a sistema avviato). In early-init sono ancora `sysfs`. Per leggere il PCI
dopo il coldboot servono regole in piu' sui tipi relativi; DMI e ACPI restano `sysfs`/`sysfs_chuwi_dmi`.

## c) Proprieta'

- **`ro.boot.product.vendor.sku` direttamente: RIFIUTATA.** In AOSP 17 la proprieta' e' `exported_default_prop`, e due neverallow
  (`system/sepolicy/private/property.te:299` e `private/domain.te:849`, `domain -init -vendor_init`) vietano a `init_dev_config` di scriverla:
  aggiungendo `set_prop(init_dev_config, exported_default_prop)` la policy NON compila (prima build, `sepolicy_neverallows`, 2 violazioni,
  `/media/CHUWI-ANDROID/log/compila-2026-12-08-0727.log`). Senza la regola, in enforcing:
  `init: Unable to set property 'ro.boot.product.vendor.sku' from uid:1000 ... SELinux permission check failed` e `setprop ... -> RIFIUTATA`.
  Lo stesso vale per tutte le proprieta' `exported_*_prop` / `vendor_default_prop`. `init_dev_config` puo' scrivere di serie solo
  `apexd_select_prop`, `media_variant_prop`, `telephony_config_prop` e le proprieta' di tipi nostri.
- **Proprieta' vendor nostra: OK.** `ro.vendor.chuwi.initdev.sku` (tipo `vendor_chuwi_initdev_prop`, `vendor_public_prop` + `set_prop(init_dev_config, ...)`):
  `setprop ro.vendor.chuwi.initdev.sku=hi10max-v2 -> OK`; lo stesso per `.dmi`, `.acpi`, `.pci`, `.t`.
- **Scelta APEX: OK.** `ro.boot.vendor.apex.com.chuwi.prova=none -> OK` (nome inesistente, accettata; regola di AOSP, nessuna riga nostra);
  `getprop` a sistema avviato: `[ro.boot.vendor.apex.com.chuwi.prova]: [none]`. Non verificato che apexd ne tragga l'effetto (nessun APEX di prova).
- **SKU via ponte (soluzione senza toccare AOSP):** `chuwi-init-dev-config.rc` (in `/vendor/etc/init`):
  `on property:ro.vendor.chuwi.initdev.sku=*` → `setprop ro.boot.product.vendor.sku ${ro.vendor.chuwi.initdev.sku}`, eseguito da `vendor_init`
  (che per AOSP puo' scrivere `exported_default_prop`; da noi serve solo `get_prop(vendor_init, vendor_chuwi_initdev_prop)`).
  Risultato (`prop-prova.txt`): hi10max `ro.boot.product.vendor.sku=hi10max-v2`, generico `generico`. Resta da provare che libvintf (`VintfObject.cpp:368`) la
  legga con questo valore (momento della lettura non verificato) e la scelta di `manifest_<sku>.xml`.
- Alternativa non provata: patch ad AOSP che aggiunge `-init_dev_config` ai due neverallow (cambio piccolo ma in `system/sepolicy`).
- Regole SELinux nostre in tutto (`sepolicy/`): lettura sysfs (2 righe), `kmsg_debug_device` solo `userdebug_or_eng`, `set_prop` sul nostro tipo,
  `get_prop(init_dev_config, bootloader_prop)` (modo di prova), `get_prop(vendor_init, ...)`, file_contexts, property_contexts. Nessun permissive.
- `/dev/kmsg` e' 0600 root: come utente `system` il binario non puo' scriverci (la prima prova non produceva righe); funziona `/dev/kmsg_debug`
  (0622), che esiste solo nelle build debuggable. In produzione servono le proprieta' (o il registro di init).

## d) Costo e guasti

Durata dall'inizio alla fine nel dmesg: **1 ms** (binario), `init: Service 'init_dev_config' ... waiting took 0.002-0.004 seconds`. Tempi `boot_progress_enable_screen`:
hi10max 6679 ms, generico 6632 ms, fallisci 6560 ms, crash 6610 ms (differenze nel rumore); lento 9302 ms (+3 s, quanti ne dorme il binario).

| scenario | cosa fa il binario | init | avvio |
|---|---|---|---|
| fallisci | `exit(1)` | `exited with status 1 waiting took 0.002000 seconds`, nessuna proprieta' impostata | SI |
| crash | `abort()` | `received SIGABRT waiting took 0.002000 seconds` | SI |
| lento | dorme 3 s | `exited with status 0 waiting took 3.007000 seconds` | SI, +3 s |

Quindi: un guasto del binario non blocca l'avvio, ma init non ha timeout: un binario che non finisce (loop, attesa) bloccherebbe l'avvio in
early-init (non provato: i casi sopra rientrano tutti). Il servizio non ha `reboot_on_failure`. SKU assente = `ro.boot.product.vendor.sku` non
impostata (il ponte non scatta). **Binario assente o proprieta' del percorso mancante: NON provato in QEMU**; dal sorgente
(`system/core/init/builtins.cpp:270-281`, `service.cpp:666-668`) `exec_start` restituisce un errore ("Service not found" o "Cannot find '<percorso>'"),
il comando viene registrato come fallito e init prosegue, senza riavvio.

## Altre note
- Sorgenti AOSP in uso prima della prova: nessun marcatore del ramo; `sincronizza.sh --verifica` dalla copia main dava 10 file diversi
  (hal/sensori: LEGGIMI.md, frammento-prodotto.mk, dati/61-sensor-chuwiandroid.hwdb, prova/logica_test.cpp, src/main.cpp, src/logica/Sensori.{cpp,h};
  app/diagnostica: LEGGIMI.md, chuwi-diagnostica.sh, DiagnosticaActivity.java), cioe' main piu' modifiche di sensori e Diagnostica di un altro ramo.
  Ora in uso: `binario-init-dev-config` (da main) - per tornare allo stato precedente ricopiare da quel ramo.
- Tempi di build: policy-only fallita 3 min; build vendor incrementale 3-4 min.

## R-D1 + R-D3 (servizio vero e rotazione con fonte verificata, 2026-12-08)

Il prototipo e' diventato servizio: proprieta' `ro.vendor.chuwi.hw.*` documentate in `hal/riconoscimento/LEGGIMI.md`, tempo limitato
(controllo a 500 ms + timer a 700 ms), niente kmsg in produzione, scenari di prova solo con `CHUWI_SVILUPPO` (`debuggable`), rotazione
automatica decisa da hwdb (stessa logica dell'HAL sensori, `libchuwisensorilogica`) e overlay `chuwi_overlay_impostazioni` condizionato
da `ro.vendor.chuwi.hw.rotazione.auto=1`. Giro unico sotto `coda-build.sh` (sincronizza dal ramo + `m` + prove): log `/media/CHUWI-ANDROID/log/prova-init-dev-config-2026-12-08-081814/<scenario>/`.

| scenario | esito (`PROVA INIT_DEV_CONFIG: SI`) |
|---|---|
| hi10max-acpi (DMI Hi10 Max V2 + ID ACPI finto MXC6655) | stato=ok, fonte=hwdb, auto=1, SKU hi10max-v2 (anche `ro.boot.product.vendor.sku`), `settings get system accelerometer_rotation`=1, init: 0,008 s |
| hi10max (stesso DMI, senza accelerometro) | auto=0, impostazione 0 |
| generico (DMI QEMU) | SKU generico, auto=0, impostazione 0 |
| generico-acpi (MXC6655 finto, DMI QEMU) | auto=0 (la voce vale solo per quel DMI) |
| fallisci / crash | avvio SI, nessuna proprieta' (stato assente = interrotto) |
| lento (sleep 3 s) / blocca (ciclo senza fine) | `received SIGALRM waiting took 0.703/0.704 seconds`: il timer li termina, avvio SI, nessun ritardo di 3 s |

`boot_progress_enable_screen` 6,6-7,0 s in tutti gli scenari. Nessun rifiuto avc di `init_dev_config` o sulle proprieta' nuove.
Regressioni: `hal/sensori/prova/logica.sh` 103 controlli, 0 errori (`LOGICA SENSORI: SI`); `prova-tastiera-schermo.sh` `TASTIERA SCHERMO: SI`
(`prova-tastiera-schermo-2026-12-08-082208.log`); avvio normale (scenario generico) SI.

Scoperta (SEL-37): `vendor_public_prop` non basta a farla leggere a `system_server`, `zygote`, `shell`; il controllo
`requiredSystemPropertyName` del package manager la vedeva vuota e scartava l'overlay in silenzio (logcat "overlay ignored due to
required system property"). Servono i `get_prop` espliciti (fatti). Limiti: l'accelerometro in QEMU non c'e' (si simula con
`androidboot.chuwi.initdev.acpi`, solo build di sviluppo); la matrice del firmware (ROTM) e i sensori HID non sono fonti decidibili in early-init.
