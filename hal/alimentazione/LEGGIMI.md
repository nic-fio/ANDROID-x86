# hal/alimentazione/ - passo 3.5: alimentatore, batteria, tasti di accensione e volume

Nessun HAL nuovo: la batteria e l'alimentatore li legge l'HAL di salute di AOSP (`android.hardware.health-service.example`,
in `device/hal.mk`) dai `/sys/class/power_supply/*` del kernel (moduli `ac`, `battery`, ... per modalias), e i tasti
passano da EventHub con la mappatura generica `Generic.kl`. Questa cartella contiene la prova ripetibile e il ragionamento.

## Che cosa si e' trovato

- **Senza batteria** (VM, PC fissi): `healthd` scrive `No battery devices found`, `dumpsys battery` dice `present: false`,
  nessun alimentatore, e il framework considera il dispositivo alimentato (`BatteryService.isPoweredLocked`: stato della
  batteria sconosciuto = alimentato, `dumpsys power` `mIsPowered=true`). Nessun intervento necessario; la prova lo controlla.
- **Alimentatore e batteria a caldo**: l'HAL di salute riceve gli uevent `power_supply` e scopre da solo i caricatori nuovi
  (`updateChargerPresence`), quindi i cambiamenti compaiono subito. Per provarlo in QEMU si usa il modulo `test_power` del
  kernel (`CONFIG_TEST_POWER=m`, `kernel/android.config` sezione 22): crea `test_ac`, `test_battery`, `test_usb` e i suoi
  parametri in `/sys/module/test_power/parameters/` (`ac_online`, `usb_online`, `battery_status`, `battery_capacity`,
  `battery_present`) li cambiano mandando gli uevent. Non si carica da solo.
- **Tasti**: nessun file `.kl`/`.idc` aggiuntivo serve. Sul Chuwi (registro della quinta sessione) i dispositivi sono
  "Power Button" (due: ACPI fisso e PNP0C0C), "Sleep Button", "Intel HID events" (volume e rotazione), "Lid Switch",
  "Video Bus", la tastiera PS/2: EventHub li classifica KEYBOARD e usa `Generic.kl`, che mappa KEY_POWER, KEY_VOLUMEUP,
  KEY_VOLUMEDOWN, KEY_SLEEP, KEY_WAKEUP (codici 116, 115, 114, 142, 143). Una mappatura per nome ("gpio-keys",
  "soc_button_array", "Intel HID events") non aggiungerebbe nulla e legherebbe il sistema ai nomi.
- **Pressione lunga del tasto di accensione**: il predefinito di AOSP era "assistente" (`config_longPressOnPowerBehavior`
  = 5); ora e' il menu di spegnimento (1) dall'overlay `device/overlay-sistema/res/values/config.xml`. La breve resta
  quella di AOSP: spegne/accende lo schermo.

## Prova

`prova-alimentazione.sh` (`--help`; ultima riga `ALIMENTAZIONE: SI` / `ALIMENTAZIONE: NO (motivo)`; porta adb 5593;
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
