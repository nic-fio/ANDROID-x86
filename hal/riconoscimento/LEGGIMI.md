# Riconoscimento hardware all'avvio: `init_dev_config`

`chuwi_init_dev_config` e' il binario che init lancia in early-init (`exec_start init_dev_config`, prima di apexd-bootstrap)
tramite `ro.vendor.init_dev_config.path` (`frammento-prodotto.mk`), come utente `system` nel dominio `init_dev_config`.
Legge l'identita' della macchina (DMI, ID ACPI, PCI: in quel momento i driver non ci sono ancora) e pubblica proprieta'
`ro.vendor.chuwi.hw.*`. Prova e analisi: `analisi/prova-init-dev-config.md`, schede SEL-36 e simili in `PROBLEMI.md`.

## Protezione dalla lentezza (init non ha timeout per `exec_start`)
Nessuna attesa e nessun ciclo senza fine; tra un passo e l'altro si controlla il tempo (500 ms: oltre, `stato=parziale`);
un timer (`ITIMER_REAL`, 700 ms) termina il processo se qualcosa si blocca. Esce sempre con 0. Se il processo e' terminato
dal timer o fallisce, `ro.vendor.chuwi.hw.stato` NON c'e' (e' l'ultima proprieta' scritta): chi legge deve trattare
l'assenza come "riconoscimento interrotto".

## Proprieta' pubblicate (tutte `ro.`, tipo `vendor_chuwi_hw_prop`, leggibili da shell e Diagnostica; max 91 caratteri)
| Proprieta' | Significato |
|---|---|
| `ro.vendor.chuwi.hw.dmi.sys_vendor` / `.product` / `.board` / `.board_version` | `sys_vendor`, `product_name`, `board_name`, `board_version` del DMI (`n/d` se assenti) |
| `ro.vendor.chuwi.hw.acpi.count` / `.pci.count` | numero di dispositivi in `/sys/bus/acpi/devices` e `/sys/bus/pci/devices` |
| `ro.vendor.chuwi.hw.sku` | SKU scelta dal DMI (di prova: `hi10max-v2` o `generico`); il ponte `chuwi-init-dev-config.rc` (vendor_init) la copia in `ro.boot.product.vendor.sku` |
| `ro.vendor.chuwi.hw.rotazione.fonte` | `hwdb` se un dispositivo ACPI ha una `ACCEL_MOUNT_MATRIX` valida in una voce hwdb per questo DMI, altrimenti `nessuna` |
| `ro.vendor.chuwi.hw.rotazione.id` | modalias ACPI del dispositivo che ha dato la fonte (`n/d` se nessuno) |
| `ro.vendor.chuwi.hw.rotazione.auto` | `1` se la fonte e' verificata, altrimenti `0`: e' la condizione dell'overlay `chuwi_overlay_impostazioni` (rotazione automatica accesa di serie) |
| `ro.vendor.chuwi.hw.ms` | durata del binario in ms |
| `ro.vendor.chuwi.hw.stato` | `ok` oppure `parziale` (tempo superato); assente = interrotto |

## Rotazione automatica (R-D3)
Il confronto e' quello dell'HAL sensori: stesse classi `Hwdb`/`Matrice` (libreria `libchuwisensorilogica` di `hal/sensori`), stesse
tabelle (`/vendor/etc/chuwi-sensori/*.hwdb`, di systemd e nostre, i file piu' avanti vincono), stessa chiave
`sensor:modalias:<modalias>:<dmi modalias>`. La modalias e' quella del dispositivo ACPI (`/sys/bus/acpi/devices/*/modalias`,
`acpi:MXC6655:`), non il dispositivo IIO, che in early-init puo' non esserci ancora. L'overlay (`device/overlay-impostazioni`)
usa `requiredSystemPropertyName=ro.vendor.chuwi.hw.rotazione.auto` / valore `1`: senza fonte resta il predefinito di AOSP
(rotazione spenta, pulsante di suggerimento). **Limiti**: la matrice del firmware (ROTM, `mount_matrix` del kernel) si vede
solo a driver caricato: non e' una fonte decidibile qui; i sensori HID (`platform:HID-SENSOR-*`) non sono cercati.

## Solo build di sviluppo (`CHUWI_SVILUPPO`, `debuggable`)
Scenari di prova da riga di comando del kernel `androidboot.chuwi.initdev=fallisci|crash|lento|blocca`, ID ACPI finto
`androidboot.chuwi.initdev.acpi=<ID>` (es. `MXC6655`: in QEMU non c'e' l'accelerometro) e righe in `/dev/kmsg_debug`.
Nelle build `user` il codice non c'e' e la regola SELinux non c'e'. Prova: `script/prove/prova-init-dev-config.sh <prodotti> [scenari]`.
