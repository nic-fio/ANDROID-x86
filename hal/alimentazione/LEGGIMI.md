# hal/alimentazione/ - passo 3.5: alimentatore, batteria, tasti di accensione e volume

Nessun HAL nuovo, ma un servizio health nostro (`android.hardware.health-service.chuwi`, vedi sotto) derivato dall'HAL di
salute di AOSP (`android.hardware.health-service.example`, che sostituisce): la batteria e l'alimentatore li legge dai
`/sys/class/power_supply/*` del kernel (moduli `ac`, `battery`, ... per modalias), e i tasti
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
  prova, `prova-alimentazione.sh` ferma il servizio prima di caricare `test_power` e lo fa ripartire dopo, come sul tablet; con il
  servizio acceso, l'uevent lo sveglia prima che ueventd etichetti i nodi e si avrebbero rifiuti SELinux su `type`, innocui). Sul Chuwi e sui
  PC i moduli `ac` e `battery` si caricano nel coldboot, prima del servizio; da verificare sul tablet che anche i caricatori
  USB-C (`ucsi`), se esistono, ci siano gia' all'avvio (di solito la porta registra l'alimentatore anche senza cavo).
  **Caso aperto**: un alimentatore che compare dopo l'avvio del servizio (USB-C/UCSI tardivo) lo vede solo un nuovo avvio del
  servizio; da verificare sul tablet.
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

## Servizio health nostro: alimentatore dedotto (binario 3-E2, decisione dell'utente 2026-12-07)

- **Difetto**: sul Chuwi Hi10 Max il kernel espone solo `BAT1` (status `Charging`) e nessun alimentatore (ACPI `ADP1` a 0,
  nessun UCSI). Android disegna il fulmine da `chargerAcOnline/Usb/Wireless/Dock`, quindi `dumpsys battery` dava AC, USB e
  Wireless `false` e niente fulmine, pur con batteria in carica. Sull'Hi10 X1 `ADP1` c'e' e tutto funziona.
- **Soluzione, come AOSP prevede**: `servizio/main.cpp` e' l'esempio di AOSP (`hardware/interfaces/health/aidl/default`,
  stesse librerie `libhealth_aidl_impl` e `libhealthloop`, stessa modalita' `--charger`, stesso `.rc`, stessa dichiarazione
  VINTF `IHealth/default`) con una classe `HealthChuwi : public Health` che ridefinisce `UpdateHealthInfo(HealthInfo*)`
  (il punto di estensione di `health-impl/Health.h`; lo usano anche `device/google/cuttlefish` e `device/generic/car`).
  `Android.bp` lo fa subentrare all'esempio e a `charger` (`overrides`); `device/hal.mk` non lo elenca piu'.
- **Regola** (generica, nessun nome di modello): a ogni `getHealthInfo` si guarda `/sys/class/power_supply` (poche voci;
  vale anche per quelle che compaiono a sistema acceso). Un alimentatore e' una voce con `type` diverso da `Battery`/`Unknown`
  e non di `scope` `Device` (le periferiche, come la batteria del mouse `hidpp_battery_0`, non contano).
  - almeno un alimentatore: nessuna correzione, decide il kernel come prima (anche se risulta scollegato);
  - nessun alimentatore, batteria presente, `CHARGING`: `chargerAcOnline = true`;
  - nessun alimentatore, `FULL`: `chargerAcOnline = true` solo se prima era "collegato" (`CHARGING` o `FULL` gia' collegato:
    memoria nel processo), per non tenere il fulmine su un tablet carico e staccato;
  - `DISCHARGING`, `NOT_CHARGING`, `UNKNOWN`, batteria assente: nessuna correzione.
- **Traccia per la Diagnostica**: proprieta' `vendor.chuwi.health.alimentatore` = `vero` (c'e' un alimentatore nel kernel),
  `dedotto` (nessun alimentatore, collegamento dedotto dallo stato della batteria), `nessuno` (nessun alimentatore e nessuna
  correzione in questo momento); una riga di log (`No power supply exposed by the kernel ... reporting AC online`) alla prima
  attivazione dopo ogni avvio del servizio. Tipo SELinux `vendor_chuwi_health_prop` (pubblica, `sepolicy/property.te`).
- **SELinux**: il servizio gira nel dominio di AOSP `hal_health_default` (`file_contexts` etichetta il nuovo eseguibile
  come `hal_health_default_exec`, quindi anche la transizione verso `charger_vendor` con `--charger` resta); in piu'
  `set_prop` per la proprieta' (`sepolicy/hal_health_chuwi.te`).
- **Limiti noti**: (1) con carica completa e tablet gia' collegato quando il servizio parte, o riavviato in quello stato, il
  fulmine non compare finche' lo stato non passa da `Charging` (sul Chuwi `Full` arriva dopo `Charging`, quindi di norma
  non succede); (2) uno stato `Not charging` con il cavo collegato (alcuni controller lo usano a batteria piena o a
  temperatura alta) non da' fulmine, come prima; (3) la correzione e' solo `chargerAcOnline`: USB e Wireless restano
  quelli del kernel.
- Il file `.rc` e il `.xml` VINTF sono copie di quelli di AOSP con il nuovo nome del binario (`servizio/`).

## Prova

`prova-alimentazione.sh` (`--help`; ultima riga `ALIMENTAZIONE: SI` / `ALIMENTAZIONE: NO (motivo)`; porta adb 5601;
registri in `log/prova-alimentazione-<data>/`), da lanciare sul server:
- A. senza batteria: `present: false`, `mIsPowered=true`, servizio health in esecuzione, nessun errore di health;
- B. con `test_power` caricato a sistema acceso: alimentatore e USB scollegati e ricollegati, stato (in carica, carica
  completa, non in carica), percentuale (80, 15, 100) coincidente con sysfs, batteria tolta e rimessa, modulo scaricato:
  ogni cambiamento in `dumpsys battery` (e in `dumpsys power` per "alimentato") entro 10 s, con la latenza misurata;
- D. batteria senza alimentatore (dentro B, con `test_power`): si nascondono `test_ac` e `test_usb` (tmpfs sulle cartelle di
  sysfs) e si riavvia il servizio health; `AC powered` deve essere `true` con `charging` e con `full` subito dopo,
  `false` con `discharging`, con `full` dopo `discharging` e con `not-charging`, e la proprieta'
  `vendor.chuwi.health.alimentatore` deve valere `dedotto` / `nessuno`; ripristinati gli alimentatori la proprieta' e'
  `vero` e con alimentatore scollegato `AC powered` resta `false` anche in carica. Se il montaggio non riesce, il caso e'
  saltato con una NOTA;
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
- Sul Chuwi Hi10 Max (senza alimentatore nel kernel): `dumpsys battery` in carica deve dare `AC powered: true` (fulmine), `getprop vendor.chuwi.health.alimentatore` = `dedotto`; staccato il cavo `false`; a carica completa e staccato nessun fulmine.
