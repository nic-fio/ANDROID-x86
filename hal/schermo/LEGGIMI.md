# hal/schermo/ - binario 2-E (fase 2.5): schermo e tocco

Densita', orientamento di base e tocco scelti all'avvio dai dati che l'hardware dichiara, senza valori
scritti a mano. La cartella viene copiata sul server in `aosp/vendor/chuwiandroid/schermo/`
(`script/sincronizza.sh`); il device principale raccoglie da solo `frammento-prodotto.mk` e `sepolicy/`.

## Che cosa c'e' di nuovo e che cosa c'era gia' in AOSP

| Questione | Meccanismo | Chi lo fa |
|---|---|---|
| dimensioni fisiche del pannello | `mm_width`/`mm_height` del connettore DRM (da EDID o dal pannello) | kernel; drm_hwcomposer le passa come dpi (solo larghezza) |
| densita' di uno schermo **interno** | `ro.sf.lcd_density` (obbligatoria: senza, SurfaceFlinger usa 160 e scrive un errore) | **`chuwi-schermo-scelta`** + `.rc` |
| densita' di uno schermo **esterno** | `DisplayDensityConfiguration.calculateBaseDensity` dai dpi di HWC | framework (gia' a posto) |
| orientamento di un pannello verticale | proprieta' DRM `panel orientation` -> `getDisplayPhysicalOrientation` di drm_hwcomposer -> `installOrientation` di SurfaceFlinger | kernel + drm_hwcomposer (gia' a posto **se il kernel la dichiara**) |
| idem, se il kernel non la dichiara **o la dichiara "Normal"** (i915 la espone sempre, con valore Normal, se non conosce il pannello) | `ro.surface_flinger.primary_display_orientation` + `debug.sf.ignore_hwc_physical_display_orientation` | **`chuwi-schermo-scelta`** (ripiego) |
| il Chuwi nella tabella dei pannelli ruotati del kernel | `drm_panel_orientation_quirks.c` (match DMI, 800x1280, RIGHT_UP) | `kernel/patch/schermo/` |
| rotazione **logica** dello schermo (Gestione finestre) sul tocco | `touch.orientationAware` (1 di default per i touchscreen) in InputReader | framework (gia' a posto) |
| rotazione di **installazione** dello schermo sul tocco | `DisplayViewport.installOrientation` (nuovo) sommata a `touch.orientation` in `TouchInputMapper` per i touchscreen diretti | **patch al framework**: `patch-aosp/tocco/` (generica, nessun IDC) |
| tocco associato al pannello giusto | un touchscreen diretto va al display **interno** se c'e', all'esterno solo altrimenti (prima: un touchscreen USB era "esterno" e con un monitor collegato il tocco finiva sul monitor) | idem |

Una patch a due repository di AOSP (`frameworks/native`, `frameworks/base`) per il tocco, un servizio con le sue
regole per densita' e orientamento, una voce nel kernel per il Chuwi. Nessun file IDC.

## Il tocco (binario 2-J: generico, senza IDC per modello)

Trovato dalla prova in QEMU (2-E): con lo schermo ruotato all'installazione (SurfaceFlinger `installOrientation`,
da drm_hwcomposer o da `ro.surface_flinger.primary_display_orientation`) il tocco **non** ruotava con l'immagine:
un tocco in alto a sinistra finiva in `(1-y, x)`. Causa: `DisplayDeviceInfo.width/height` (e quindi dimensioni del
viewport, trasformazioni delle finestre e display logico) sono nell'orientamento "installato", cioe' dritto, mentre un
touchscreen riferisce nelle coordinate del suo pannello (verticale); InputReader sapeva compensare solo la rotazione
logica (Gestione finestre) e `touch.orientation` dell'IDC, uno per modello (un servizio vendor non puo' scriverne
in `/data/system/devices/idc/`: data isolation di Treble).

**Soluzione scelta**: patch al framework, piccola (5 file), in `patch-aosp/tocco/`:
- `0001` (frameworks/native): `DisplayViewport` (struct C++) ha il campo `installOrientation`; `TouchInputMapper`
  lo somma a `touch.orientation` per i touchscreen in modalita' DIRECT (trasformazione raw -> display e orientamento
  del dispositivo per i frame video). `touch.orientation` dell'IDC resta come correzione ulteriore (0 se manca).
  Inoltre un touchscreen su bus esterno per Android (USB, Bluetooth) viene associato al display **interno** se
  esiste, all'esterno solo altrimenti.
- `0002` (frameworks/base): `DisplayViewport.java` (campo), `DisplayDevice.populateViewportLocked` (lo riempie da
  `DisplayDeviceInfo.installOrientation`, che arriva da SurfaceFlinger) e il JNI che lo passa a inputflinger.
Alternativa scartata: un servizio di sistema che scrive un IDC per ogni dispositivo (richiede policy `system_ext`, un
file per ogni touchscreen, ordine rispetto a system_server, e non fa nulla per i dispositivi a caldo).

**Quali touchscreen sono "interni"**: ogni touchscreen **diretto** (`INPUT_PROP_DIRECT`, quindi anche USB HID,
I2C-HID, Goodix, Silead, ISH) riceve la rotazione di installazione del display a cui e' associato. L'associazione:
(1) per porta di input o `touch.displayId` nell'IDC, se configurata; altrimenti (2) display interno se esiste,
(3) esterno se non c'e' un interno. Motivo: un touchscreen USB e' quasi sempre il sensore del pannello interno di
tablet e 2-in-1 (Chuwi: porta fissa 1-4), e un PC fisso senza pannello interno ricade sul caso (3), quello di
prima. Limite: un monitor touch USB collegato a una macchina con pannello proprio va assegnato con `touch.displayId`
(o l'associazione di porta). Gli schermi esterni hanno `installOrientation` 0 (il ripiego del servizio non li
ruota), quindi per loro nulla cambia.

## Contenuto

| File | Che cosa |
|---|---|
| `schermo_scelta.c`, `Android.bp` | servizio `chuwi-schermo-scelta` (C, solo libc e liblog); `--logica` (solo con `-DCHUWI_PROVA`) esegue la tabella dei casi sulle funzioni di decisione |
| `chuwi-schermo-scelta.rc` | lo lancia in `on init` con `exec_start` e copia l'esito in `ro.sf.lcd_density`, `ro.surface_flinger.primary_display_orientation`, `debug.sf.ignore_hwc_physical_display_orientation`; poi, solo nelle build debuggable con `androidboot.chuwi.mostra_tocchi=1`, dopo `boot_completed` accende `show_touches` e `pointer_location` (servizio `chuwi_mostra_tocchi`, dominio `shell`) |
| `sepolicy/` | dominio `chuwi_schermo_scelta` (legge `/dev/dri/*`, imposta `vendor.chuwi.schermo.*`), etichetta del binario e delle proprieta' |
| `frammento-prodotto.mk` | il pacchetto (nessun IDC: il tocco e' generico, vedi sopra) |
| `prova-schermo.sh` | prova in QEMU e sulla logica -> `SCHERMO: SI/NO` |
| `istruzioni-utente.md` | bozza delle prove da fare sul Chuwi |

## Regole di scelta (dettaglio nei commenti di `schermo_scelta.c`)

- **Schermo primario**: primo connettore collegato interno (LVDS, eDP, DSI, DPI, SPI, Virtual: lo stesso
  elenco di drm_hwcomposer), altrimenti il primo collegato.
- **Densita'**: dpi = pixel in larghezza / larghezza in pollici (`mm_width`); se plausibili (70-800, e assi
  non divergenti oltre il 35%) si prende il valore standard di Android piu' vicino ai dpi aumentati del 6%
  (120, 160, 213, 240, 280, 320, 360, 400, 420, 440, 480, 560, 640), minimo 160. Senza misure o con misure
  implausibili (virtio-gpu senza EDID, schermi di base): dalla risoluzione, con ipotesi di lato corto di 800 dp
  (valore standard fra 160 e 320). Nessuno schermo: 160. Esempi: 10,1" 1200x1920 -> 240; 24" 1080p -> 160;
  telefono da 409 dpi -> 440.
- **Orientamento**: pannello interno verticale (altezza > larghezza): se il kernel dichiara un `panel orientation`
  diverso da Normal non si tocca nulla (lo passa drm_hwcomposer: RIGHT_UP -> 90, LEFT_UP -> 270, BOTTOM_UP -> 180);
  se non dichiara nulla **o dichiara Normal** (i915 non sa nulla del pannello) ripiego a 90 gradi, lo stesso verso di
  RIGHT_UP (verificato in QEMU: `tab10-destra` e `tab10-normale` danno la stessa disposizione). Un pannello esterno verticale (monitor in pivot) non si
  ruota. `androidboot.chuwi.rotazione=0|90|180|270` sulla riga di comando del kernel forza il valore (anche
  su pannelli orizzontali); per il verso del pannello il modo standard resta
  `video=<connettore>:panel_orientation=right_side_up|left_side_up|upside_down`.
  **Il verso (90 o 270) dipende da come e' montato il pannello e non si ricava dai dati dichiarati**: il valore
  predefinito 90 e' un'ipotesi da verificare sul Chuwi (se l'immagine e' capovolta: `androidboot.chuwi.rotazione=270`).
- **Tempi**: il servizio gira in `init`, prima di zygote (DisplayMetrics legge `ro.sf.lcd_density` nel preload) e
  attende al piu' 6 s un connettore collegato; poi rilegge (ogni 0,3 s, al piu' 2 s) finche' due letture di fila di
  tutti i connettori collegati di tutte le schede sono uguali: il compositore parte con i connettori stabili.
  (La causa vera delle voci "auto" e "in RAM" del 2026-12-03 senza schermo non era un connettore ancora instabile ma la
  proprieta' `vendor.hwc.drm.device`: vedi `grafica/scelta/chuwi-gpu-scelta.rc`.)

## Limiti noti

- Gli schermi collegati dopo l'avvio (hotplug) usano il valore scelto per il primario solo se interni; gli esterni
  li calcola il framework.
- Con `vkms` (nessuna scheda reale, caricato da `chuwi-gpu-scelta` dopo `init`) il servizio non vede nulla: 160 e
  orientamento 0.
- Il tocco: vedere la sezione "Il tocco" sopra. Un touchscreen non montato come il suo pannello (raro) ha ancora bisogno di
  `touch.orientation` nel suo IDC, che si somma alla rotazione di installazione.
- Le regole SELinux (`sepolicy/`) e `Android.bp` non sono provati da `prova-schermo.sh`
  finche' i prodotti non contengono il servizio compilato (modo "vero" dello script): serve una compilazione AOSP
  (`selinux_policy` e `chuwi-schermo-scelta` nel prodotto).
