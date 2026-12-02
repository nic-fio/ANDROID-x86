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
| idem, se il kernel non la dichiara | `ro.surface_flinger.primary_display_orientation` + `debug.sf.ignore_hwc_physical_display_orientation` | **`chuwi-schermo-scelta`** (ripiego) |
| rotazione **logica** dello schermo (Gestione finestre) sul tocco | `touch.orientationAware` (1 di default per i touchscreen) in InputReader | framework (gia' a posto) |
| rotazione di **installazione** dello schermo sul tocco | **nessuna**: InputReader assume il tocco orientato come lo schermo non ruotato; serve `touch.orientation` nell'IDC del dispositivo | `idc/Vendor_1234_Product_abcd.idc` (**specifico del Chuwi**) |
| tocco associato al pannello giusto | un touchscreen su bus USB e' "esterno" per Android: va allo schermo esterno, se c'e', altrimenti all'interno (`device.internal`) | idem |

Nessuna patch ad AOSP: solo un servizio, le sue regole e un file IDC.

## Il tocco (limite noto, da decidere)

Trovato dalla prova in QEMU: ruotando l'immagine con `ro.surface_flinger.primary_display_orientation` (o con
l'orientamento che drm_hwcomposer legge dal kernel) **il tocco NON ruota con essa**: un tocco nell'angolo in alto a
sinistra dell'immagine finisce nel punto `(1-y, x)` (provato: senza IDC solo il centro e' giusto). Con
`touch.orientation` uguale all'orientamento dello schermo nel file IDC del dispositivo il tocco si allinea
(provato in QEMU: quattro angoli, centro, due dita, errore sotto lo 0,2%, con `ORIENTATION_90` e `ORIENTATION_270`).
Gli IDC si cercano per identita' del dispositivo (`Vendor_xxxx_Product_yyyy.idc` o nome): non esiste un IDC "per
classe", e un servizio vendor non puo' scriverne di nuovi in `/data/system/devices/idc/` (data isolation di
Treble: `neverallow` sui dati del sistema). Quindi, ora:
- per il **Chuwi** l'IDC e' statico, dichiarato e isolato (`ORIENTATION_90`, uguale al ripiego del servizio): vale
  finche' lo schermo e' ruotato di 90; se sul tablet vero il verso giusto e' 270, o se il kernel dichiara un altro
  orientamento, o se si forza `androidboot.chuwi.rotazione`, **va cambiato anche l'IDC** (si ricompila);
- per un **altro** tablet con pannello verticale lo schermo si raddrizza ma il tocco no, finche' non ha il suo IDC.
Soluzione generica (non fatta, richiede una decisione): un servizio **di sistema** (`system_ext`, dominio che puo'
scrivere in `/data/system/devices/idc/`), lanciato in `post-fs-data` prima di system_server, che legge
`vendor.chuwi.schermo.orientamento` e scrive un IDC con `touch.orientation` e `device.internal` per ogni
dispositivo con `INPUT_PROP_DIRECT`. Richiede di cablare in `device/` una cartella di policy `system_ext` per i
componenti; in alternativa una patch al framework (`DisplayViewport` con l'orientamento di installazione).

## Contenuto

| File | Che cosa |
|---|---|
| `schermo_scelta.c`, `Android.bp` | servizio `chuwi-schermo-scelta` (C, solo libc e liblog); `--logica` (solo con `-DCHUWI_PROVA`) esegue la tabella dei casi sulle funzioni di decisione |
| `chuwi-schermo-scelta.rc` | lo lancia in `on init` con `exec_start` e copia l'esito in `ro.sf.lcd_density`, `ro.surface_flinger.primary_display_orientation`, `debug.sf.ignore_hwc_physical_display_orientation` |
| `sepolicy/` | dominio `chuwi_schermo_scelta` (legge `/dev/dri/*`, imposta `vendor.chuwi.schermo.*`), etichetta del binario e delle proprieta' |
| `idc/Vendor_1234_Product_abcd.idc` | **unico elemento legato a un modello**: il touchscreen del Chuwi e' interno. Dichiarato nel file e nel frammento di prodotto |
| `frammento-prodotto.mk` | pacchetto e copia dell'IDC in `/vendor/usr/idc/` |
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
- **Orientamento**: pannello interno verticale (altezza > larghezza): se il kernel dichiara `panel orientation`
  non si tocca nulla; altrimenti ripiego a 90 gradi. Un pannello esterno verticale (monitor in pivot) non si
  ruota. `androidboot.chuwi.rotazione=0|90|180|270` sulla riga di comando del kernel forza il valore (anche
  su pannelli orizzontali); per il verso del pannello il modo standard resta
  `video=<connettore>:panel_orientation=right_side_up|left_side_up|upside_down`.
  **Il verso (90 o 270) dipende da come e' montato il pannello e non si ricava dai dati dichiarati**: il valore
  predefinito 90 e' un'ipotesi da verificare sul Chuwi (se l'immagine e' capovolta: `androidboot.chuwi.rotazione=270`).
- **Tempi**: il servizio gira in `init`, prima di zygote (DisplayMetrics legge `ro.sf.lcd_density` nel preload) e
  attende al piu' 6 s un connettore collegato.

## Limiti noti

- Gli schermi collegati dopo l'avvio (hotplug) usano il valore scelto per il primario solo se interni; gli esterni
  li calcola il framework.
- Con `vkms` (nessuna scheda reale, caricato da `chuwi-gpu-scelta` dopo `init`) il servizio non vede nulla: 160 e
  orientamento 0.
- Il tocco: vedere la sezione "Il tocco" sopra (IDC statico del solo Chuwi; una soluzione generica non c'e' ancora).
- Le regole SELinux (`sepolicy/`), `Android.bp` e il file IDC sul dispositivo non sono provati da `prova-schermo.sh`
  finche' i prodotti non contengono il servizio compilato (modo "vero" dello script): serve una compilazione AOSP
  (`selinux_policy` e `chuwi-schermo-scelta` nel prodotto).
