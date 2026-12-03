# Bluetooth (binario 3-B, fase 3.2)

Bluetooth generico: funziona con qualunque adattatore che il kernel Linux gestisce (USB con `btusb`, UART/serdev con `hci_uart`, ...). Nessun valore legato a un modello; il Chuwi Hi10 X1 (Intel USB 8087:0026, `btusb` + `btintel`) è solo il riferimento.

## Strada scelta

- **HAL**: quello di AOSP, `android.hardware.bluetooth-service.default` (`hardware/interfaces/bluetooth/aidl/default`, già in `device/hal.mk`). Parla con l'adattatore tramite il **canale utente del socket HCI di Linux** (`HCI_CHANNEL_USER`): è il metodo "btlinux" che usano anche cuttlefish e i PC. Non c'è codice nostro nell'HAL: è la soluzione generica già pronta.
- Questa cartella aggiunge ciò che mancava perché il Bluetooth si accendesse:
  1. le funzioni `android.hardware.bluetooth` e `android.hardware.bluetooth_le` (senza, `system_server` non avvia il servizio: "Bluetooth Hardware Not Present"; `frammento-prodotto.mk`);
  2. il caricamento del modulo `bluetooth` (con `rfkill`) a ogni avvio (`chuwi-bluetooth.rc`): senza, l'HAL non riesce ad aprire il socket HCI, risponde con un errore e lo stack di Android, che lo considera fatale, si riavvia in ciclo. Col modulo presente l'HAL aspetta l'adattatore: senza adattatore il Bluetooth resta "in accensione" senza errori e, se una chiavetta USB arriva dopo, si accende da solo (provato);
  3. i permessi e l'etichetta SELinux di `/dev/rfkill`, che l'HAL usa per sbloccare e bloccare la radio (`chuwi-bluetooth.rc`, `sepolicy/`).
- I driver degli adattatori restano a carico di `ueventd` (caricamento per modalias, componente `moduli`): niente elenchi di modelli.

## Come il kernel carica i firmware (adattatori veri)

Il firmware lo carica sempre il **kernel**, non l'HAL, nella fase di "setup" del controller (`hdev->setup` di `btintel`, `btrtl`, `btbcm`, `btmtk`, ...), con `request_firmware` dalla cartella `/vendor/firmware` (parametro `firmware_class.path`, pacchetto linux-firmware del componente `moduli`). Verificato sul sorgente del kernel (`net/bluetooth/hci_core.c`, `hci_sync.c`, `hci_sock.c`, `mgmt.c`):

1. Quando il driver registra l'adattatore (`hci_register_dev`) il kernel lo accende da solo ed esegue il setup (firmware compreso). Finché il setup dura il controller ha i flag `HCI_SETUP`/`HCI_CONFIG` e il canale utente rifiuta di aprirlo (`EBUSY`).
2. L'HAL, prima di aprirlo, chiede al kernel l'elenco dei controller sul canale di controllo (`MGMT_OP_READ_INDEX_LIST`, e aspetta `MGMT_EV_INDEX_ADDED`): un controller compare in quell'elenco solo a setup finito. Così l'apertura in modo utente avviene sempre dopo il caricamento del firmware, senza che serva portare l'adattatore su da fuori.
3. I controller che perdono il firmware a ogni spegnimento (`HCI_QUIRK_NON_PERSISTENT_SETUP`, per esempio MediaTek e Qualcomm) rifanno il setup a ogni apertura anche in modo utente (`hci_dev_setup_sync`).

Se il firmware manca in `/vendor/firmware` l'adattatore resta senza essere utilizzabile (in `dmesg`: `Bluetooth: hciN: ... firmware ... failed`) e il Bluetooth resta "in accensione". Il rimedio è aggiungere il file al pacchetto firmware (non al Bluetooth).

## Limiti noti

- Adattatori che il kernel dichiara **non configurati** (`HCI_UNCONFIGURED`, per esempio alcuni controller UART senza indirizzo pubblico, o con `HCI_QUIRK_INVALID_BDADDR`): compaiono nell'elenco "non configurati" del kernel e l'HAL di AOSP non li vede (aspetta per sempre). Non provato per mancanza di hardware; se capitasse su una macchina vera, la correzione è nell'HAL (accettare anche `MGMT_EV_UNCONF_INDEX_ADDED`), non nel kernel.
- La funzione `android.hardware.bluetooth` è dichiarata sempre (il file permessi è statico, come sui PC x86): su una macchina senza adattatore Impostazioni mostra l'interruttore ma l'accensione non finisce.
- Più adattatori: si usa il primo (indice più basso).
- L'accoppiamento di tastiere, mouse e cuffie non è provato in QEMU (il controller simulato ha solo beacon BLE): va provato sul tablet.
- `modprobe` del guest scrive `softdep lines in modules.softdep must have at least 4 entries`: il file `modules.softdep` del kernel ha righe che il modprobe di Android non capisce. Innocuo (i moduli si caricano), ma riguarda il componente `moduli`.

## Prova (`prova-bluetooth.sh`)

Il QEMU del server non ha adattatori Bluetooth e quello fisico del server non si passa. Si usa quindi un controller simulato:

- fuori dal guest gira **root-canal** (controller simulato di AOSP, `tools/rootcanal`) con due beacon BLE;
- nel guest il modulo `hci_vhci` crea `/dev/vhci` e **`chuwi-bt-ponte-vhci`** (`prova/ponte_vhci.c`) collega il controller virtuale a root-canal via TCP (10.0.2.2:6402): il kernel vede un adattatore `hci0` normale, lo sistema da sé e lo concede all'HAL;
- l'app **ProvaBluetooth** (`prova/app/`) avvia la ricerca classica e BLE e scrive i risultati nel registro.

Nessuno dei tre strumenti entra nell'immagine. Uso, sul server:

    prova-bluetooth.sh --compila     # una volta: root-canal, ponte e app, dalla coda delle build
    prova-bluetooth.sh               # avvia la VM sui prodotti, prova, spegne; ultima riga BLUETOOTH: SI/NO
    prova-bluetooth.sh --gia-avviata --porta 5582   # su una VM già accesa

Controlli: funzioni dichiarate; senza adattatore nessun processo cade; `/dev/rfkill`; accensione a caldo (stato ON, indirizzo); ricerca che vede un dispositivo simulato; spegnimento e riaccensione; nessun rifiuto SELinux del Bluetooth. Registri in `/media/CHUWI-ANDROID/log/prova-bluetooth-<data>/`.

`invia.sh` porta questa cartella nell'albero AOSP del server (il tablet non ha rsync): `bash hal/bluetooth/invia.sh`.
