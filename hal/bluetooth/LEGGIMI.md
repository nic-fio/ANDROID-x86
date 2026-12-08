# Bluetooth (binario 3-B, fase 3.2)

Bluetooth generico: funziona con qualunque adattatore che il kernel Linux gestisce (USB con `btusb`, UART/serdev con `hci_uart`, ...). Nessun valore legato a un modello; il Chuwi Hi10 X1 (Intel USB 8087:0026, `btusb` + `btintel`) è solo il riferimento.

## Strada scelta

- **HAL**: `hal/` è un HAL Bluetooth AIDL che parla con l'adattatore tramite il **canale utente del socket HCI di Linux** (`HCI_CHANNEL_USER`), cioè il metodo "btlinux" che usano cuttlefish e i PC. Deriva da `hardware/interfaces/bluetooth/aidl/default` di AOSP (Apache 2.0, intestazioni mantenute) e prende il suo posto: `overrides: ["android.hardware.bluetooth-service.default"]` in `Android.bp`, quindi `device/hal.mk` non cambia. Stesso servizio init (`vendor.bluetooth-default`), stesso dominio SELinux, stessa dichiarazione VINTF; il file installato è `/vendor/bin/hw/android.hardware.bluetooth-service.chuwi`.
- **Perché non l'HAL di AOSP com'è.** Provato in QEMU, l'originale ha difetti che su un PC vero si vedono subito:
  1. gira con zero thread binder e non sa mai che il client è morto: se il processo Bluetooth viene riavviato (succede a ogni errore dello stack) la volta dopo risponde `ALREADY_INITIALIZED` e lo stack si ferma con un `abort` (`hci_backend_aidl.cc: status == SUCCESS`), per sempre, fino al riavvio;
  2. se l'adattatore non c'è (ancora) `initialize()` resta appeso sul thread binder per sempre e non si può fermare; se dopo gli errori di apertura chiama la callback ma poi prosegue lo stesso come se fosse andata bene;
  3. aspetta solo i controller "configurati": un controller `HCI_UNCONFIGURED` (alcuni UART senza indirizzo pubblico) non lo vede mai;
  4. ripiega su `/dev/hvc5` e fa un `reset` HCI "da cuttlefish/goldfish", valori che non c'entrano con un PC; fa `abort()` su pacchetti inattesi.
- **Cosa fa il nostro HAL**: (a) il servizio si **registra solo quando il kernel ha pronto un adattatore**: senza adattatore lo stack di Android resta in attesa del servizio senza errori né riavvii e parte da solo quando la chiavetta arriva; (b) un `initialize` nuovo ferma quello ancora in attesa e prende il posto di una sessione orfana; (c) attesa dell'adattatore limitata (10 s, poi errore pulito) e annullabile; (d) vede anche i controller non configurati; (e) riprova l'apertura del canale utente se il kernel risponde `EBUSY` (setup ancora in corso); (f) due thread binder, così arrivano chiusura e notifica di morte del client anche durante l'attesa; (g) niente ripiego cuttlefish.
- Il resto di questa cartella: le funzioni `android.hardware.bluetooth` e `android.hardware.bluetooth_le` (senza, `system_server` non avvia il servizio: "Bluetooth Hardware Not Present"; `frammento-prodotto.mk`); il caricamento del modulo `bluetooth` (con `rfkill`) a ogni avvio e i permessi di `/dev/rfkill` (`chuwi-bluetooth.rc`, `sepolicy/`): l'HAL usa rfkill per sbloccare e bloccare la radio, e il modulo deve esserci anche senza adattatore perché l'HAL possa aprire il socket HCI.
- I driver degli adattatori restano a carico di `ueventd` (caricamento per modalias, componente `moduli`): niente elenchi di modelli.

## Come il kernel carica i firmware (adattatori veri)

Il firmware lo carica sempre il **kernel**, non l'HAL, nella fase di "setup" del controller (`hdev->setup` di `btintel`, `btrtl`, `btbcm`, `btmtk`, ...), con `request_firmware` dalla cartella `/vendor/firmware` (parametro `firmware_class.path`, pacchetto linux-firmware del componente `moduli`). Verificato sul sorgente del kernel (`net/bluetooth/hci_core.c`, `hci_sync.c`, `hci_sock.c`, `mgmt.c`):

1. Quando il driver registra l'adattatore (`hci_register_dev`) il kernel lo accende da solo ed esegue il setup (firmware compreso). Finché il setup dura il controller ha i flag `HCI_SETUP`/`HCI_CONFIG` e il canale utente rifiuta di aprirlo (`EBUSY`).
2. L'HAL, prima di aprirlo, chiede al kernel l'elenco dei controller sul canale di controllo (`MGMT_OP_READ_INDEX_LIST` e `READ_UNCONF_INDEX_LIST`, e ascolta `INDEX_ADDED`): un controller compare in quegli elenchi solo a setup finito. Così l'apertura in modo utente avviene sempre dopo il caricamento del firmware, senza che serva portare l'adattatore su da fuori. Se nonostante tutto il kernel risponde `EBUSY`, l'HAL riprova.
3. I controller che perdono il firmware a ogni spegnimento (`HCI_QUIRK_NON_PERSISTENT_SETUP`, per esempio MediaTek e Qualcomm) rifanno il setup a ogni apertura anche in modo utente (`hci_dev_setup_sync`).

Se il firmware manca in `/vendor/firmware` l'adattatore resta inutilizzabile (in `dmesg`: `Bluetooth: hciN: ... firmware ... failed`) e il Bluetooth resta "in accensione". Il rimedio è aggiungere il file al pacchetto firmware (componente `moduli`), non toccare il Bluetooth.

## Sparizione del controller (BLU-16)

Il kernel chiude il canale utente con `EPIPE` quando il controller viene rimosso (scollegato, oppure ri-registrato: i chip Realtek USB perdono il firmware alla sospensione di sistema, `btusb` imposta `reset_resume` e, non avendo `.reset_resume`, il core USB rifa il probe con un nuovo `hciN`; sull'Hi10 Max succede a ogni risveglio). `H4Protocol` di AOSP su `EPIPE` abortisce: il nostro HAL legge il canale con `H4Sicuro::leggi` (stesso pacchettizzatore) e, alla sparizione, chiude in ordine ed esce con 0. L'AIDL non ha una callback "controller perso": il segnale previsto e' la fine del servizio, lo stack riparte pulito e il servizio, riavviato da init, si ri-registra solo quando c'e' un adattatore pronto (qualunque indice). Niente abort, tombstone o busy-loop; le connessioni cadono comunque (sono del controller vecchio). Rimedio kernel noto, non applicato: wakeup USB abilitato sul dispositivo (`/sys/bus/usb/devices/<porta>/power/wakeup`) tiene il firmware ma fa svegliare il tablet dal Bluetooth; da provare sul Max.

## Limiti noti

- Il caricamento dei firmware e il supporto ai controller non configurati sono verificati sul sorgente del kernel e simulati in QEMU, ma **non provati su adattatori veri** (il Chuwi non è stato usato in questa fase).
- La funzione `android.hardware.bluetooth` è dichiarata sempre (il file permessi è statico, come sui PC x86): su una macchina senza adattatore Impostazioni mostra l'interruttore ma l'accensione non finisce (resta "in accensione").
- Più adattatori: si usa il primo (indice più basso).
- Scollegando l'adattatore a Bluetooth acceso lo stack ripartirà da solo e tornerà acceso al ricollegamento (provato), ma le connessioni in corso cadono.
- L'accoppiamento di tastiere, mouse e cuffie non è provato in QEMU (il controller simulato ha solo beacon BLE): va provato sul tablet.
- (risolto) `modprobe` del guest scriveva `softdep lines in modules.softdep must have at least 4 entries`: righe senza `pre:`/`post:` (cifs); `kernel/prepara-per-aosp.sh` ora le porta a `pre:`.

## Prova (`prova-bluetooth.sh`)

Il QEMU del server non ha adattatori Bluetooth e quello fisico del server non si passa. Si usa quindi un controller simulato:

- fuori dal guest gira **root-canal** (controller simulato di AOSP, `tools/rootcanal`) con due beacon BLE;
- nel guest il modulo `hci_vhci` crea `/dev/vhci` e **`chuwi-bt-ponte-vhci`** (`prova/ponte_vhci.c`) collega il controller virtuale a root-canal via TCP (10.0.2.2:6402): il kernel vede un adattatore `hci0` normale, lo sistema da sé e lo concede all'HAL;
- l'app **ProvaBluetooth** (`prova/app/`) avvia la ricerca classica e BLE e scrive i risultati nel registro.

Nessuno dei tre strumenti entra nell'immagine. Uso, sul server:

    prova-bluetooth.sh --compila     # una volta: root-canal, ponte e app, dalla coda delle build
    prova-bluetooth.sh               # avvia la VM sui prodotti, prova, spegne; ultima riga BLUETOOTH: SI/NO
    prova-bluetooth.sh --gia-avviata --porta 5582   # su una VM già accesa

Controlli: funzioni dichiarate; sparizione e ritorno ripetuti del controller (punto 6b: nessun abort dell'HAL, Bluetooth di nuovo ON); senza adattatore nessun processo cade e, con il processo Bluetooth ucciso nell'attesa, l'adattatore che arriva dopo lo accende; `/dev/rfkill`; accensione a caldo (stato ON, indirizzo); ricerca che vede un dispositivo simulato; scollegamento e ricollegamento; spegnimento e riaccensione; nessun rifiuto SELinux del Bluetooth. Registri in `/media/CHUWI-ANDROID/log/prova-bluetooth-<data>/`.

`invia.sh` porta questa cartella nell'albero AOSP del server (il tablet non ha rsync): `bash hal/bluetooth/invia.sh`.
