# hal/sensori/ - binario 3-D (fase 3.4): sensori e rotazione automatica

HAL sensori AIDL (`android.hardware.sensors.ISensors/default`) generico sui sensori **IIO** di Linux:
accelerometri dei driver i2c (da280, bmc150, kxcjk, mxc4005, st_accel, ...) e degli HID sensor hub
(`hid-sensor-accel-3d`, frequenti sui 2-in-1), poi, se ci sono, giroscopio e sensore di luce. La cartella
viene copiata sul server in `aosp/vendor/chuwiandroid/sensori/`; il prodotto raccoglie da solo
`frammento-prodotto.mk` e `sepolicy/`.

## Che cosa c'e' di riusato e che cosa e' nostro

AOSP ha un HAL di esempio (`hardware/interfaces/sensors/aidl/default`) con sensori finti e un `multihal` che
inoltra a librerie del fornitore: nessun HAL IIO. Non c'e' niente di riusabile "a scatola chiusa" (il
costruttore dell'esempio aggiunge dieci sensori finti e non si puo' sovrascrivere), quindi: **riuso** dello schema
delle chiamate AIDL e della coda FMQ dell'esempio (Apache-2.0), **codice nostro** per tutto il resto
(`src/`, circa 800 righe). Un solo thread legge a intervalli (polling, come `iio-poll-accel` di
iio-sensor-proxy) i file sysfs dei sensori accesi: nessun buffer IIO, nessun `/dev/iio:device*`.

Il servizio parte sempre. Senza sensori restituisce una lista vuota (su un PC senza accelerometro non resta
nessun errore) e la dichiarazione VINTF e' fissa (`chuwi-sensori.xml`).

## Come trova i sensori

`src/logica/Sensori.cpp`, sotto `/sys/bus/iio/devices/iio:device*`:
- accelerometro: `in_accel_{x,y,z}_raw`; giroscopio: `in_anglvel_{x,y,z}_raw`; luce: `in_illuminance_input`
  (lux gia' pronti) oppure `in_illuminance_raw`. Valore = `(raw + offset) * scale`, con `scale`/`offset` per asse o
  comuni (`in_accel_scale`, `in_accel_x_scale`, ...); le unita' IIO sono quelle di Android (m/s^2, rad/s, lux).
- Si espone **al piu' un** accelerometro, un giroscopio, una luce (il primo). Con due accelerometri (display e
  base, 2-in-1) vale quello nello schermo: `label` = `accel-display`, oppure senza etichetta; e' scartato quello con
  etichetta `base` o con `ACCEL_LOCATION=base` nella tabella di systemd.
- Un giroscopio senza matrice propria (hwdb o kernel) eredita quella dell'accelerometro scelto.

## Matrice di montaggio: ordine di scelta

1. voce delle tabelle hwdb installate in `/vendor/etc/chuwi-sensori/`: `60-sensor.hwdb` di systemd
   (`dati/60-sensor.hwdb`) e i nostri file in piu' (`dati/61-sensor-chuwiandroid.hwdb`), proprieta' `ACCEL_MOUNT_MATRIX`.
   L'HAL legge **tutti i `*.hwdb` della cartella in ordine di nome** (come udev con `hwdb.d`): a parita' di
   proprieta' vince il record del file con il nome piu' avanti, quindi `61-` batte `60-`. Chiave costruita come fa udev
   (`60-sensor.rules`): `sensor:[<label>:]modalias:<modalias dell'antenato usb|i2c|platform>:<dmi>`, dove `<dmi>` e'
   `/sys/class/dmi/id/modalias` (`dmi:bvn...:svn...:pn...:`). Esempio del Chuwi:
   `sensor:modalias:acpi:NSA2513:NSA2513::dmi:bvnAmerican...:svnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:pnHi10X1:...`
   corrisponde a `sensor:modalias:acpi:NSA2513:*:dmi:*:svnCHUWIInnovationAndTechnology*:pnHi10X1:*` e dice
   `0, 1, 0; -1, 0, 0; 0, 0, 1`. Il lettore e' nostro (non usa codice di systemd) e coincide con `systemd-hwdb query` su tutte le
   300 voci del file (`prova/confronta-hwdb.sh`). Se piu' record corrispondono, per la stessa proprieta' vince quello piu' in basso nel file (e, fra file, quello dell'ultimo file in ordine di nome).
2. `mount_matrix` del kernel (`in_accel_mount_matrix`, `in_anglvel_mount_matrix` o `in_mount_matrix`);
3. identita'.

**Voci nostre (`dati/61-sensor-chuwiandroid.hwdb`).** Dove la tabella di systemd sbaglia per un hardware che abbiamo
verificato, non si modifica la sua copia: si aggiunge un record nel nostro file, che vince. Oggi c'e' una voce, il
**Chuwi Hi10 Max con Core Ultra 5, scheda CW132M V2** (BIOS CW132M.V01.13, 2026; sensore mxc4005 = ACPI MXC6655):
la voce di systemd `pnHi10Max` (`0, -1, 0; 1, 0, 0; 0, 0, 1`, scritta per la versione con N100) su quel tablet
faceva girare la rotazione automatica al contrario (180 gradi nel piano; registro dell'HAL del tablet di un amico,
2026-12-06: totale `[0, 1, 0; -1, 0, 0; 0, 0, 1]` con pannello 0), quindi la nostra voce
(`sensor:modalias:acpi:MXC6655*:dmi:*:svnCHUWIInnovationAndTechnology*:pnHi10Max:*:rnCW132M:rvrV2:*`) dice
`0, 1, 0; -1, 0, 0; 0, 0, 1` (la matrice di systemd ruotata di 180 gradi) e dà totale `[0, -1, 0; 1, 0, 0; 0, 0, 1]`
con pannello 0. Vale solo con `rnCW132M:rvrV2`: un Hi10 Max con un'altra scheda o revisione resta alla voce di
systemd (provato in `prova/logica.sh` e con `systemd-hwdb` vero in `prova/confronta-hwdb.sh`). **Da fare dopo la conferma sul
tablet**: proporre la voce a systemd e, quando entra in una sua versione, toglierla da qui. Il file e' del progetto (non
e' dato di systemd, non e' LGPL); i commenti in testa spiegano provenienza e motivazione.

La tabella di systemd e' **dato di systemd (LGPL-2.1-or-later)**, copiata senza modifiche (systemd 257.13); licenza,
origine e come aggiornarla in `dati/LICENZA-hwdb.txt`, testo in `dati/LGPL-2.1.txt`. E' un file a parte letto a
tempo di esecuzione, non e' collegato al nostro codice. (`licenza SPDX-license-identifier-LGPL-2.1` nel modulo.)

## Riferimento degli assi (il punto delicato)

**Cosa vuole Android.** Il framework non compone mai la rotazione di installazione dello schermo con i dati dei
sensori: `WindowOrientationListener` riceve i valori dell'accelerometro cosi' come arrivano dall'HAL e ne ricava
la rotazione da proporre a `DisplayRotation`, che la confronta col display *logico*. Nessun uso di
`installOrientation` li' dentro (verificato nei sorgenti `frameworks/base/services/core/.../wm/`). Il display logico
e' quello che SurfaceFlinger presenta al framework **dopo** aver compensato `installOrientation` (la rotazione del
pannello, da `ro.surface_flinger.primary_display_orientation` o, se il kernel la dichiara, dal "panel orientation"
passato da drm_hwcomposer; vedi `hal/schermo/LEGGIMI.md`). Quindi gli assi dei sensori devono essere quelli del
**riferimento naturale del dispositivo = display logico a rotazione 0**: x verso destra, y verso l'alto dell'immagine
(verso il bordo alto quando l'immagine e' dritta), z fuori dallo schermo. Sul Chuwi, con il pannello verticale
ruotato di 90 per avere l'immagine in orizzontale, il naturale e' l'orizzontale (1280x800).

**Cosa da' systemd (riferimento).** Dal commento in testa a `60-sensor.hwdb`: per i dispositivi con il pannello montato non
dritto "ACCEL_MOUNT_MATRIX should be such that the x and y axis matches the x and y axis of the display, not
those of the casing". La matrice porta cioe' i valori nel riferimento del **pannello cosi' come lo vede il
kernel** (assi nativi del pannello, prima di `panel_orientation`); il desktop poi ruota l'uscita in base
all'orientamento calcolato su quegli assi.

**Convenzione di Linux, diversa da quella di Android.** La matrice di systemd (e la `mount_matrix` del kernel, e
l'identita' quando manca tutto) e' scritta per `iio-sensor-proxy` e systemd, che considerano "normale" il dispositivo
con `accel_y < 0` e "left-up" quello con `accel_x > 0`: e' la convenzione dei sensori di Windows. Android e' il
contrario: tablet dritto = `y = +g`, ruotato in senso orario = `x = -g`, appoggiato schermo in su = `z = +g`. I due
riferimenti differiscono quindi di una rotazione di 180 gradi nel piano dello schermo, con `z` uguale:
`C = diag(-1, -1, 1)` (`Matrice::daLinuxAdAndroid`). Vale per ogni origine della matrice di montaggio, perche'
iio-sensor-proxy la applica allo stesso modo ovunque.

**Cosa facciamo.** Totale = `R(installOrientation) * C * M`, dove `M` e' la matrice di montaggio (hwdb, kernel,
proprieta' `matrice`, identita': sensore -> pannello, convenzione Linux), `C` e' la conversione sopra e `R` porta un
vettore dal pannello al naturale. `C` si applica solo ad accelerometro e giroscopio IIO veri: non alla luce (e' un
numero solo) ne' all'accelerometro simulato di prova, i cui valori sono gia' scritti nel riferimento del pannello
in convenzione Android. `matrice_finale` sostituisce tutta la catena (compresa `C`); `correzione` resta l'ultima
rotazione, sopra a tutto. `R` si ricava da DRM
(`drm_connector.h`): `RIGHT_UP` = "il lato destro del pannello coincide col lato alto della scocca" = ROT_90 in
drm_hwcomposer = `installOrientation` 90, dunque `x_pannello = +y_naturale`, `y_pannello = -x_naturale`, cioe'
`x_nat = -y_pan`, `y_nat = x_pan` (`Matrice::daPannelloANaturale`; 270 e' l'inversa, 180 ribalta x e y).
La rotazione `installOrientation` la rilegge l'HAL come SurfaceFlinger: se `debug.sf.ignore_hwc_physical_display_orientation=1`
vale `ro.surface_flinger.primary_display_orientation`, altrimenti il "panel orientation" del connettore interno letto
da DRM (`src/DrmPannello.cpp`): cosi' segue sia il ripiego di `chuwi-schermo-scelta` sia la dichiarazione del kernel (binario 2-J), senza dipendere
da nessuna proprieta' di quel componente.

**Controprova sul Chuwi (stesso tablet, Debian).** Li' il kernel e' avviato con `panel_orientation=right_side_up`
e systemd da' `M = 0, 1, 0; -1, 0, 0; 0, 0, 1`. `R(90) * M` = identita': il chip e' montato allineato alla scocca in
orizzontale, quindi i valori grezzi del da217 sono nel riferimento naturale **ma in convenzione Linux**. Il fatto
che la matrice di systemd sia l'esatta inversa della rotazione `right_side_up` conferma il verso scelto per `R`.
Misura dei grezzi (scala 0,002395, tablet in orizzontale, fotocamera in alto = naturale): dritto `y` circa -4000
(cioe' -g); ruotato di 90 gradi in senso orario `x` circa +4000; poi `y` circa +3400; poi `x` circa -3500; appoggiato piatto,
schermo in su, `z` circa +3880. Android vuole il contrario su `x` e `y` (dritto `y = +g`, orario `x = -g`, piatto `z = +g`).
Una prima versione passava i grezzi cosi' come erano (totale = identita') e la rotazione automatica andava al
contrario: ruotando in senso anti-orario lo schermo girava in senso orario. Con `C` il totale sul Chuwi e'
`-1, 0, 0; 0, -1, 0; 0, 0, 1`: dritto -> `y = +g`, orario -> `x = -g` (ROTATION_270), piatto -> `z = +g`.

**Se il ragionamento fosse sbagliato** si corregge senza ricompilare (vedi sotto): le proprieta' si rileggono ogni 2 secondi mentre il sensore e' acceso.

## Proprieta' di correzione (senza ricompilare, senza riavviare)

Su build userdebug/eng, da `adb root` (la shell normale non puo' scrivere proprieta' vendor: neverallow di AOSP). Valgono entro 2 secondi, senza spegnere
nulla (il framework tiene il sensore acceso a lungo; la rotazione del pannello letta da DRM si rinnova ogni 10 secondi).

| Proprieta' | Valore | Effetto |
|---|---|---|
| `persist.vendor.chuwi.sensori.correzione` | `90`, `180`, `270` | rotazione in piu' applicata per ultima, sopra a tutto: il rimedio piu' semplice |
| `persist.vendor.chuwi.sensori.schermo` | `0`, `90`, `180`, `270`, `auto` | rotazione di installazione del pannello al posto di quella rilevata |
| `persist.vendor.chuwi.sensori.matrice` | `a, b, c; d, e, f; g, h, i` | al posto di hwdb e kernel (riferimento del pannello e convenzione Linux, come `ACCEL_MOUNT_MATRIX`; `C` si applica dopo) |
| `persist.vendor.chuwi.sensori.matrice_finale` | idem | sostituisce tutta la catena (sensore -> naturale, convenzione Android, compresa `C`) |
| `persist.vendor.chuwi.sensori.hwdb` | `0` | non usare le tabelle hwdb (di systemd e nostre) |

Per provare senza sensori (solo build debuggable): `debug.chuwi.sensori.prova_attiva=1` e poi riavviare il servizio;
`debug.chuwi.sensori.prova="x,y,z"` (m/s^2, riferimento del pannello, riletto a ogni campione).

## Come verificare il verso sul tablet vero

Da un computer collegato con adb (`adb root` prima):

1. `adb shell dumpsys sensorservice | head -30` deve elencare `IIO da217 Accelerometer`.
2. `adb shell /vendor/bin/hw/android.hardware.sensors-service.chuwi --diag 30` stampa i sensori trovati, la voce hwdb
   usata, la rotazione del pannello e, ogni secondo, i valori **grezzi** e quelli **per Android**.
   Tieni il tablet **dritto nel verso in cui Android mostra la schermata iniziale (immagine dritta)**:
   i valori per Android devono essere circa **(0, +9,8, 0)**. Poi:
   - appoggiato sul tavolo con lo schermo in su: z circa +9,8;
   - bordo destro dell'immagine verso il basso: x circa -9,8; bordo sinistro in basso: x circa +9,8;
   - capovolto: y circa -9,8.
3. Se con l'immagine dritta i valori sono **(+9,8, 0, 0)** imposta `correzione=90`; **(0, -9,8, 0)** `correzione=180`;
   **(-9,8, 0, 0)** `correzione=270`. Se invece lo schermo non e' dritto *di per se'* (non c'entra la rotazione
   automatica) e' un problema del binario 2-J (schermo), non dei sensori.
4. Accendi la rotazione automatica (Impostazioni, Display) e ruota il tablet: l'immagine deve restare dritta
   rispetto a te. Per verificare anche con `adb`: `adb shell dumpsys window displays | grep -i rotation`.
5. Se le correzioni non bastano, il registro dice da dove viene la matrice:
   `adb logcat -d -s chuwi-sensori` (righe "matrice totale [...] (montaggio: hwdb (...); rotazione schermo 90 ...)").
   Non e' un limite del HAL ma dei dati se la voce hwdb manca: si mette a mano con `matrice`.

## Funzioni hardware dichiarate

Le funzioni (`/vendor/etc/permissions/*.xml`) sono statiche, i sensori no. Di serie si dichiara solo
`android.hardware.sensor.accelerometer` (variabile `CHUWI_SENSORI_FUNZIONI`, elenco di `accelerometer`, `light`,
`gyroscope`); il resto lo mostra comunque `SensorManager` se il servizio lo elenca. Il Chuwi ha solo l'accelerometro.
Limite noto: su un PC senza accelerometro la funzione resta dichiarata (innocuo: la rotazione automatica non
si muove e il pannello Impostazioni la mostra gia' per `screen.portrait/landscape`).

## Contenuto

| File | Che cosa |
|---|---|
| `Android.bp` | servizio `android.hardware.sensors-service.chuwi`, libreria `libchuwisensorilogica`, dati `chuwi-sensori-hwdb` e `chuwi-sensori-hwdb-chuwiandroid`, licenza |
| `src/logica/` | logica pura (hwdb, matrici, rilevamento IIO, lettura sysfs): provata fuori da Android |
| `src/SensoriHal.*`, `src/main.cpp` | servizio AIDL e `--diag`; `src/DrmPannello.*`: orientamento del pannello da DRM |
| `chuwi-sensori.rc`, `chuwi-sensori.xml`, `frammento-prodotto.mk` | avvio, VINTF, pacchetti e funzioni |
| `sepolicy/` | dominio standard `hal_sensors_default`: etichetta del binario, lettura di sysfs, DRM, proprieta' |
| `dati/` | `60-sensor.hwdb` di systemd (senza modifiche), `61-sensor-chuwiandroid.hwdb` (voci nostre, vincono), licenza |
| `prova/logica.sh` (+ `logica_test.cpp`) | test della logica con finti `/sys`: Chuwi Hi10 X1, Hi10 Max (V2 e non V2), cartella di file hwdb, nessuna voce, `mount_matrix`, HID, 2-in-1, simulatore |
| `prova/confronta-hwdb.sh` | confronto con `systemd-hwdb query` (su una macchina con systemd): la tabella di systemd e, compilata in una radice temporanea, la cartella `dati/` |
| `prova-sensori.sh` | prova ripetibile: logica + QEMU con accelerometro simulato -> `SENSORI: SI/NO` |
