# hal/sospensione/ - passo 3.6: sospensione, risveglio, spegnimento e riavvio

Sospensione generica per PC e tablet x86 (S3 "deep" e s2idle). Il lavoro vero lo fanno componenti di AOSP che c'erano già;
qui c'è un piccolo servizio che colma i buchi dipendenti dalla macchina, le regole SELinux e la prova ripetibile
(`script/prove/cicli-sospensione.sh`). Nessun valore legato a un modello.

## Che cosa faceva già l'immagine (verificato in QEMU sulla `tablet-21`)

- `android.system.suspend` (HAL AIDL di AOSP, `device/hal.mk`) scrive `mem` in `/sys/power/state` quando PowerManager non ha
  più wakelock (`mUseAutoSuspend=true`): dopo lo spegnimento dello schermo la macchina si sospende da sola, in 1-3 s.
  Con `mem_sleep` = `s2idle [deep]` (QEMU) il kernel sceglie S3: `PM: suspend entry (deep)`, `suspend_stats/success` cresce,
  il monitor di QEMU dice `paused (suspended)`, e al risveglio (tasto PS/2 o `system_wakeup`) il sistema riparte: adb, schermo,
  rete, audio e servizi a posto.
- Spegnimento e riavvio dal menu di accensione (pressione lunga, `config_longPressOnPowerBehavior=1`) funzionano: `Power off` ->
  `reboot: Power down`, `Restart` -> `reboot: Restarting system`.

## Che cosa mancava (difetti trovati e corretti qui)

1. **Il Bluetooth senza adattatore impedisce la sospensione per sempre.** Se il Bluetooth è acceso (lo è di partenza) e non c'è
   nessun controller (VM, PC senza Bluetooth, adattatore USB staccato), lo stack di Android resta in `BLE_TURNING_ON` tenendo
   preso il wakelock `bluetooth_gd_timer` (lo prende all'avvio dello stack, `main/shim/stack_impl.cc`, e lo rilascia solo a
   avvio finito): `dumpsys suspend_control_internal` lo mostra `Active` per sempre, `suspend_stats/success` resta 0 e la
   macchina, con lo schermo spento, non si sospende mai. Provato: sull'immagine senza correzione 0 sospensioni in minuti;
   con `cmd bluetooth_manager disable` si sospende subito. Correzione: `chuwi-sospensione` (sotto) spegne il Bluetooth se
   20 s dopo `boot_completed` non c'è nessun `hciN`, e lo riaccende se l'adattatore compare dopo.
2. **Le sorgenti di risveglio restano "disabled".** Il kernel abilita `power/wakeup` solo del tasto di accensione ACPI e di poco
   altro; tastiere USB e PS/2 no: una macchina sospesa non si sveglierebbe con la tastiera (in QEMU non si vede, perché QEMU
   sveglia comunque; sul tablet e sui PC sì). `chuwi-sospensione` abilita `power/wakeup` per ogni dispositivo di input che sia un
   tasto di accensione/sospensione/risveglio, un coperchio o una tastiera con le lettere, **e di tutti i suoi antenati** in
   sysfs (interfaccia USB, hub, controller xHCI: la catena deve essere abilitata per intero). Mouse e touch non svegliano
   (un tablet in tasca non deve riaccendersi); dispositivi comparsi dopo (USB) sono visti entro 3 s.
3. **Rifiuto SELinux di `system_suspend` sulle statistiche di risveglio.** `system_suspend` apre `/sys/class/wakeup/wakeupN/*`
   attraverso il collegamento, cioè al percorso vero sotto il dispositivo (`/sys/devices/pci0000:00/.../wakeup/wakeupN`), che nel
   kernel è `sysfs` generico: rifiuto a ogni lettura (nascosto da un `dontaudit` in `device/sepolicy-system-ext`) ed errori
   `Error opening kernel wakelock stats` nel logcat, statistiche di risveglio vuote in `dumpsys suspend_control_internal`. Una
   regola `allow` non compila (neverallow di AOSP sui domini della piattaforma). Correzione: `sepolicy/file_contexts` etichetta
   `/sys/devices/.*/[^/]+/wakeup[0-9]+(/.*)?` come `sysfs_wakeup` (il tipo che AOSP già permette a `system_suspend`); ueventd
   fa restorecon a ogni dispositivo. Il `dontaudit` è tolto (vedi `DA-INTEGRARE.md`). L'espressione è generale (2026-12-06):
   se il genitore del dispositivo ha una *class* del kernel (power_supply: batteria, AC, USB-C; rtc) la cartella `wakeupN` sta
   direttamente sotto di lui (`.../power_supply/BAT0/wakeup5/`, senza la cartella `wakeup/`) e prima ricadeva
   nell'etichetta `sysfs_batteryinfo` di `hal/alimentazione`: sul Chuwi 40 rifiuti `system_suspend read sysfs_batteryinfo file`.
   Il servizio `chuwi-sospensione` ha inoltre `r_dir_file` su `sysfs_chuwi_serio_i8042` (la i8042 è etichettata per intero da
   `device/tastiera/sepolicy/genfs_contexts`): prima 8 rifiuti `search` sulla cartella `i8042`.
4. **Spegnimento non pulito della partizione dei registri** (scatola nera, componente di altri): `init` non poteva smontarla
   (`avc denied { unmount } ... chuwi_nera_file`, `Cannot umount ... Permission denied` per 6 s, partizione lasciata montata e
   sporca). Regola proposta in `DA-INTEGRARE.md`.

## `chuwi-sospensione` (`sospensione.c`, `chuwi-sospensione.rc`)

Servizio nativo vendor, avviato da init a `boot_completed` e rimasto in esecuzione, come root ma senza capability (proprietario dei
file di sysfs). Fa tre cose:

- **Modo di sospensione.** Cosa sia `mem` lo decide `/sys/power/mem_sleep` (`s2idle` = S0ix, `deep` = S3). Il kernel sceglie il
  modo giusto da solo: s2idle se il firmware dichiara *Low Power S0 Idle* (LPS0: i PC e i tablet Intel moderni, dove S3 di
  solito non c'è o non regge), deep se la macchina ha S3 e nessun S0ix. Criterio `auto` (predefinito): **si tiene la scelta del
  kernel** e si registra con il motivo; la riga di comando del kernel la sovrascrive con `chuwi.sospensione=auto|deep|s2idle`
  (modo non offerto dalla macchina: avviso e si tiene quello del kernel; valore non valido: auto; l'ultimo parametro vince).
  Esito in `vendor.chuwi.sospensione.modo` (`deep`, `s2idle`) e `vendor.chuwi.sospensione.motivo`: `auto-s0ix` (kernel ha scelto
  s2idle e il firmware dichiara S0ix, c'è `cpuidle/low_power_idle_system_residency_us`), `auto-s3`, `auto-kernel` (s2idle senza
  S0ix dichiarato), `auto-unico` (una sola modalità), `cmdline`, `cmdline-non-disponibile`, `cmdline-scrittura-fallita`,
  `mem_sleep-assente`. Il parametro `mem_sleep_default=` del kernel resta valido (auto non lo tocca).
- **Sorgenti di risveglio** (punto 2 sopra). `vendor.chuwi.sospensione.risvegli` = quante sorgenti ha riconosciuto.
- **Bluetooth USB: `power/wakeup` del dispositivo** (BLU-16). Per i chip Realtek `btusb` imposta `reset_resume` alla sospensione di
  sistema se `device_may_wakeup()` e' falso: il chip viene azzerato a ogni risveglio (`usb 3-10: reset full-speed USB device`), il
  firmware ricaricato e lo stack Bluetooth riparte. Il servizio, per ogni controller `/sys/class/bluetooth/hciN` (senza `:`) il cui
  genitore con collegamento `driver` e' `btusb` **ed e' Realtek** (`idVendor` `0bda` oppure `manufacturer` che contiene "Realtek",
  maiuscole indifferenti; gli altri, come l'Intel dell'Hi10 X1, non si toccano), scrive `enabled` in `power/wakeup` del solo
  dispositivo USB (il genitore dell'interfaccia; non serve la catena) e ripete il controllo a ogni giro (hotplug, controller
  ricomparso). Spento con `chuwi.bt_risveglio=0` sulla riga di comando. Esito in `vendor.chuwi.sospensione.btrisveglio` = numero di
  controller con risveglio abilitato, oppure `nessuno`, `non-realtek` (solo controller non Realtek: nulla da fare),
  `non-supportato` (il dispositivo Realtek non ha `power/wakeup`), `spento`. Gli avvisi nel log compaiono solo al cambio di stato.
  Effetto collaterale: il Bluetooth Realtek (mouse, tastiera, telefono) puo' svegliare il tablet: deroga limitata alla regola
  "mouse e touch non svegliano" (SOS-06), da verificare sul tablet (nessun risveglio spurio). Nessuna regola SELinux nuova: il file ha
  gia' l'etichetta `sysfs_chuwi_sospensione` (`/sys/devices/.*/power/wakeup`, scrittura permessa) e il resto e' lettura di sysfs.
- **Bluetooth senza adattatore** (punto 1 sopra), spegnibile con `chuwi.sospensione.bt=0`. Il servizio non può parlare con il
  framework (è un dominio vendor): scrive `vendor.chuwi.sospensione.bt=spegni|accendi` e init lancia, come la shell,
  `cmd bluetooth_manager disable|enable`. Limite: il comando è persistente (scrive `bluetooth_on`); nella live l'utente è in
  RAM e riparte a ogni avvio, in un'installazione servirà ricordare lo stato precedente. Un utente che riaccende il Bluetooth a
  mano senza adattatore rimette il wakelock (e la macchina non si sospende finché non lo rispegne).

Non cambia: `power` HAL di esempio, `android.system.suspend`, kernel (nessuna opzione nuova: `mem_sleep`, ACPI S3, `power/wakeup` ci sono).

## SELinux (`sepolicy/`)

Dominio `chuwi_sospensione` (mai permissive): lettura di sysfs, scrittura solo dei file con l'etichetta propria `sysfs_chuwi_sospensione`
(`/sys/power/mem_sleep` e `/sys/devices/.../power/wakeup`, assegnata da `file_contexts` e applicata da ueventd), lettura della
riga di comando, scrittura delle proprietà `vendor.chuwi.sospensione.*` (`vendor_public_prop`, leggibili da init e dalla shell).
In più l'etichetta `sysfs_wakeup` per le statistiche di risveglio.

## Prove

- `prova/prova-host.sh` (sul server, senza Android né QEMU): compila `sospensione.c` con `-DCHUWI_PROVA` e lo prova su un finto sysfs:
  scelta del modo (S0ix, S3, unico, forzato, non disponibile, non valido), risvegli abilitati su accensione, coperchio, tastiera PS/2 e
  USB con tutta la catena e NON su mouse, touch e tasti del solo volume, tastiera collegata dopo, guardia Bluetooth (spegni; spegni e poi
  accendi; adattatore già presente; `bt=0`; `hci0:1` non è un adattatore), risveglio del dispositivo USB del controller btusb
  (presente, assente, comparso dopo, `chuwi.bt_risveglio=0`, driver diverso, senza `power/wakeup`). Ultima riga `PROVA HOST SOSPENSIONE: SI/NO`.
- `script/prove/cicli-sospensione.sh [N]` (`--help`; ultima riga `CICLI SOSPENSIONE: SI/NO (motivo)`; porta adb 5591): N cicli (20) in
  QEMU con SELinux enforcing; per ogni ciclo schermo spento, VM davvero sospesa (monitor di QEMU `paused (suspended)`,
  `suspend_stats`, `PM: suspend entry/exit` nel dmesg), risveglio da tastiera PS/2 e da `system_wakeup` a rotazione, e controlli di adb, avvio
  completato, pid dei servizi, crash/ANR, schermo (Android sveglio, screencap, fotogrammi di SurfaceFlinger, screendump del monitor), tasti
  del volume, rete, audio (scheda HDA virtuale, tono con `ProvaAudio`, wav registrato che cresce); poi riavvio e spegnimento dal menu di
  accensione verificati dalla console seriale. Con `--modo s2idle` (immagine creata con `crea-immagine-live.sh --cmdline
  chuwi.sospensione=s2idle`) prova anche s2idle: QEMU resta "running", la sospensione si legge dalla console del guest (`PM: suspend
  entry (s2idle)`), si sveglia solo la tastiera PS/2 e solo se `power/wakeup` e' abilitato lungo la catena: e' la prova che il servizio
  abilita davvero i risvegli e che la riga di comando sovrascrive il modo. Casi negativi (la prova deve dare NO): `--simula
  suspend-bloccata` (wakelock del kernel), `--simula servizio-morto` (audioserver ucciso durante la sospensione), `--simula
  risveglio-disabilitato` (con s2idle, `power/wakeup` spento a mano: la tastiera non sveglia piu' la VM).
  Con virtio-gpu lo schermo dopo una S3 vera resta fermo per un difetto del driver del kernel (solo VM): la prova usa la scheda `std`
  (bochs) e lo dichiara.

## Limiti e cosa NON si prova in QEMU

- QEMU non inoltra il tasto di accensione ACPI (`system_powerdown`) né il coperchio a una VM sospesa: il risveglio da quelli resta da
  provare sul tablet. Wi-Fi, Bluetooth e tocco non esistono nella VM (nessun adattatore, nessun touchscreen): la prova controlla solo che
  `dumpsys wifi` e `bluetooth_manager` rispondano e che i processi non siano stati ricreati.
- QEMU prova il meccanismo in entrambi i modi (S3 e s2idle con `--modo s2idle`), ma non misura consumi né dice quale dei due convenga sul tablet: il criterio `auto` è solo ragionato.
- `chuwi.sospensione.bt` e la guardia del Bluetooth non sono provate con un adattatore vero; in QEMU l'adattatore simulato arriva con
  `prova-bluetooth.sh` (root-canal), non con questa prova.
- Le lettere `KEY_*` delle tastiere sono riconosciute dalle capacità del dispositivo (Invio, Q e spazio insieme): una tastiera con una mappa
  insolita potrebbe non essere vista (si vedrebbe in `vendor.chuwi.sospensione.risvegli` e nel logcat, tag `chuwi-sospensione`).

## Da provare sul tablet (lista per il foglio di sessione)

1. `getprop vendor.chuwi.sospensione.modo` / `.motivo` / `.risvegli`; `cat /sys/power/mem_sleep` (atteso: solo `s2idle`, S0ix) e
   `logcat -d -s chuwi-sospensione`.
2. Venti cicli: schermo spento col tasto di accensione, attesa 30 s, risveglio col tasto; poi `cat /sys/power/suspend_stats/success` (cresce
   di 20), `fail` = 0; con s2idle verificare che la CPU entri davvero in S0ix (`cat /sys/devices/system/cpu/cpuidle/low_power_idle_system_residency_us`
   cresce tra un ciclo e l'altro; senza, il consumo non scende).
3. Dopo ogni risveglio: schermo, **tocco**, **Wi-Fi** (riconnessione e traffico), **Bluetooth** (tastiera e mouse ancora collegati o ricollegati),
   **audio** (suono dagli altoparlanti), batteria (percentuale coerente).
4. Risveglio da: tasto di accensione, tastiera USB/Bluetooth, coperchio/cover (se c'è), nessun risveglio spurio da touch o mouse; se il tasto
   arriva doppio (ACPI e intel-hid) controllare che lo schermo non si riaccenda e spenga di colpo.
5. **Consumo su una notte** con schermo spento, Wi-Fi collegato: percentuale persa in 8 ore e `dumpsys suspend_control_internal` /
   `dumpsys batterystats` per le sorgenti che svegliano; confronto con `chuwi.sospensione=s2idle` (e `deep` se il tablet lo offre).
6b. Hi10 Max con la scatola nera (BLU-16): `getprop vendor.chuwi.sospensione.btrisveglio` = 1, `cat /sys/class/bluetooth/hci0/device/../power/wakeup`
   = `enabled`; dopo alcuni cicli nel `kmsg` nessun `usb 3-10: reset full-speed USB device` ne' `rtl_bt/rtl8851bu_fw.bin` ricaricato al
   risveglio, nessun `Reason is CRASH` dello stack; controllare che il Bluetooth non produca risvegli spuri (mouse/tastiera BT).
6. Con la guardia del Bluetooth: tablet col Bluetooth acceso deve sospendersi (c'è l'adattatore interno: la guardia non deve scattare, nel
   logcat niente `spengo il Bluetooth`).
7. Spegnimento e riavvio dal menu (pressione lunga): nessun `Cannot umount` nella console o nella scatola nera.
8. Il comportamento del coperchio/cover (`config_lidControlsSleep`, non toccata): se il tablet ha un contatto di cover, decidere se la sua chiusura
   deve spegnere lo schermo.
