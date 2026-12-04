# Tastiera (device/tastiera)

Due cose, entrambe generiche (nessun nome di modello):

1. **Esc come "indietro"**: mappe `Generic.kcm` e `Virtual.kcm` generate da quelle di AOSP (`Android.bp`, `gen-kcm.sh`).
2. **Tastiera a schermo sui tablet** (binario T): `tastiera_scelta.c` (servizio `chuwi-tastiera-scelta`), `chuwi-tastiera-scelta.rc`, `sepolicy/`.

## Tastiera a schermo
Il kernel crea sempre la porta i8042 della tastiera (`AT Translated Set 2 keyboard`), anche su un tablet senza tastiera; Android la conta come tastiera fisica alfabetica e nasconde LatinIME. Nessun IDC puo' toglierle la qualita' di "alfabetica" senza toglierle i caratteri, quindi la porta si stacca dal driver.

- All'avvio il servizio legge `/sys/class/dmi/id/chassis_type`. 30 (tablet) e 32 (staccabile) = macchina "tablet"; tutto il resto (portatili 9/10, desktop, convertibili 31 come gli Yoga con la tastiera interna su i8042, nessun DMI) = nulla cambia.
- Su tablet: `vendor.chuwi.tastiera.tablet=1`, e la porta `i8042 KBD port` va in `bind_mode=manual` + `drvctl=none` (come `i8042.nokbd`, ma deciso dal firmware). Tastiere USB e Bluetooth non sono toccate.
- Su tablet, dopo `boot_completed`, `Settings.Secure show_ime_with_hard_keyboard` viene acceso una sola volta per archivio dei dati (segnaposto `chuwi_tastiera_ime_fisica`), cosi' con una tastiera Bluetooth la tastiera a schermo resta disponibile; se l'utente la spegne, non si riaccende.
- Ripiego: riga di comando del kernel `androidboot.chuwi.tastiera=fisica` (si comporta da portatile) o `=schermo` (da tablet), precedenza sul firmware. `=schermo` serve per un convertibile (31) senza tastiera vera, `=fisica` per un tablet/staccabile con tastiera vera sulla porta PS/2.
- Esito: `vendor.chuwi.tastiera.tablet` (0/1) e `vendor.chuwi.tastiera.staccate` (porte staccate), registro `chuwi-tastiera`.
- Prova: `script/prove/prova-tastiera-schermo.sh` (QEMU con chassis 30 e con chassis 10; app `ProvaTastiera`, `m ProvaTastiera`).
