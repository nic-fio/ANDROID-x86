# hal/alimentazione/ - passo 3.5: alimentatore, batteria, tasti di accensione e volume

Nessun HAL nuovo: la batteria e l'alimentatore li legge l'HAL di salute di AOSP (`android.hardware.health-service.example`,
in `device/hal.mk`) dai `/sys/class/power_supply/*` del kernel (moduli `ac`, `battery`, ... per modalias), e i tasti
passano da EventHub con la mappatura generica `Generic.kl`. Questa cartella contiene la prova ripetibile e il ragionamento.

## Che cosa si e' trovato

- **Senza batteria** (VM, PC fissi): `healthd` scrive `No battery devices found`, `dumpsys battery` dice `present: false`,
  nessun alimentatore, e il framework considera il dispositivo alimentato (`BatteryService.isPoweredLocked`: stato della
  batteria sconosciuto = alimentato, `dumpsys power` `mIsPowered=true`). Nessun intervento necessario; la prova lo controlla.
- **Difetto trovato e corretto: SELinux**. In enforcing l'HAL di salute non poteva leggere nemmeno `type` dei file di
  `/sys/class/power_supply` (`avc: denied { read } name="type" ... tcontext=u:object_r:sysfs:s0`): AOSP chiede ai vendor di
  etichettare `sysfs_batteryinfo` ogni file letto dall'HAL (le regole per HAL e system_server ci sono gia'), ma i percorsi
  cambiano da macchina a macchina. Visto identico sul Chuwi (registro della quinta sessione: due rifiuti e `healthd: No battery
  devices found`) e in QEMU con `test_power`. Soluzione stretta e generica: `sepolicy/file_contexts` con
  `/sys/devices/.*/power_supply(/.*)?` -> `sysfs_batteryinfo`; ueventd fa restorecon ricorsivo su `/sys` nel coldboot e poi a ogni
  dispositivo nuovo (`system/core/init/devices.cpp`). Provato in QEMU con `test_power` caricato dopo l'avvio (0 rifiuti); il
  caso del coldboot (nodi ACPI del tablet) e' lo stesso meccanismo ma si vede solo sul tablet. (Una prima versione con una
  regola `allow` su tutto sysfs e' stata scartata: troppo larga.)
- **Alimentatore e batteria**: una volta letti i file, ogni cambiamento arriva da solo (uevent `power_supply` -> aggiornamento
  immediato: nella prova la latenza e' sotto il secondo). Limite dell'HAL di esempio di AOSP: batteria e alimentatori si
  cercano UNA volta all'avvio del servizio, quelli che compaiono dopo non si vedono finche' il servizio non riparte (nella
  prova, `test_power` caricato a sistema acceso richiede un riavvio del servizio: e' una NOTA, non un errore). Sul Chuwi e sui
  PC i moduli `ac` e `battery` si caricano nel coldboot, prima del servizio; da verificare sul tablet che anche i caricatori
  USB-C (`ucsi`), se esistono, ci siano gia' all'avvio (di solito la porta registra l'alimentatore anche senza cavo).
- **Prova in QEMU**: il modulo `test_power` del kernel (`CONFIG_TEST_POWER=m`, `kernel/android.config` sezione 22) crea
  `test_ac`, `test_battery`, `test_usb`; i parametri in `/sys/module/test_power/parameters/` li cambiano mandando gli uevent,
  con parole precise: `ac_online`/`usb_online` `on`|`off`, `battery_present` `true`|`false`, `battery_status`
  `charging`|`discharging`|`not-charging`|`full`, `battery_capacity` 0-100 (un `0` o `1` al posto di `on`/`off` viene
  rifiutato). Non si carica da solo.
- **Tasti**: nessun file `.kl`/`.idc` aggiuntivo serve. Sul Chuwi (registro della quinta sessione) i dispositivi sono
  "Power Button" (due: ACPI fisso e PNP0C0C), "Sleep Button", "Intel HID events" (volume e rotazione), "Lid Switch",
  "Video Bus", la tastiera PS/2: EventHub li classifica KEYBOARD e usa `Generic.kl`, che mappa KEY_POWER, KEY_VOLUMEUP,
  KEY_VOLUMEDOWN, KEY_SLEEP, KEY_WAKEUP (codici 116, 115, 114, 142, 143). Una mappatura per nome ("gpio-keys",
  "soc_button_array", "Intel HID events") non aggiungerebbe nulla e legherebbe il sistema ai nomi.
- **Pressione lunga del tasto di accensione**: il predefinito di AOSP era "assistente" (`config_longPressOnPowerBehavior`
  = 5); ora e' il menu di spegnimento (1) dall'overlay `device/overlay-sistema/res/values/config.xml`. La breve resta
  quella di AOSP: spegne/accende lo schermo.

## Prova

`prova-alimentazione.sh` (`--help`; ultima riga `ALIMENTAZIONE: SI` / `ALIMENTAZIONE: NO (motivo)`; porta adb 5601;
registri in `log/prova-alimentazione-<data>/`), da lanciare sul server:
- A. senza batteria: `present: false`, `mIsPowered=true`, servizio health in esecuzione, nessun errore di health;
- B. con `test_power` caricato a sistema acceso: alimentatore e USB scollegati e ricollegati, stato (in carica, carica
  completa, non in carica), percentuale (80, 15, 100) coincidente con sysfs, batteria tolta e rimessa, modulo scaricato:
  ogni cambiamento in `dumpsys battery` (e in `dumpsys power` per "alimentato") entro 10 s, con la latenza misurata;
- C. tasti: dal monitor di QEMU (`sendkey`, tastiera PS/2 del kernel) e con dispositivi uinput che hanno i nomi di quelli
  del Chuwi ("Power Button", "gpio-keys", "Intel HID events"): KEYCODE_POWER (breve: spegne e poi riaccende lo schermo),
  KEYCODE_VOLUME_UP/DOWN (arrivano al servizio dei volumi, `AudioService` riceve alza/abbassa), classificazione e `.kl` in
  EventHub, pressione lunga = finestra `GlobalActionsDialogLite` aperta.

## Da verificare sul tablet

- Percentuale e stato di carica coerenti con Debian a diversi livelli; collegare e scollegare l'alimentatore (prese
  ACPI `AC` o USB-C `ucsi`) e vedere `dumpsys battery`.
- Tasto di accensione e tasti volume veri: se il tasto di accensione arriva doppio (ACPI e intel-hid), una pressione
  potrebbe spegnere e riaccendere lo schermo subito: andrebbe filtrato per nome del dispositivo; qui non c'e' modo di vederlo.
- Che i tasti volume cambino davvero il volume (dipende dall'audio, passo 3.3).
