# Analisi del tablet

Scansione fatta il 2026-11-25 direttamente sul tablet, in sola lettura, con Debian Trixie e kernel 7.3.
Durante la scansione il tablet era collegato a un monitor esterno, a un hub USB e a tastiera e mouse Bluetooth.

## Identità

| Voce | Valore |
|---|---|
| Modello | Chuwi Hi10 X1 |
| BIOS | SA10C.N1195.24071902.014 |
| Avvio | UEFI 64 bit, Secure Boot spento |

## Componenti

| Componente | Cosa c'è | Driver Linux | Stato su Debian | Prospettiva Android |
|---|---|---|---|---|
| CPU | Intel N100, 4 core, x86_64, virtualizzazione presente | — | ok | ideale |
| RAM | 8 GB | — | ok | sufficiente per l'uso, non per compilare AOSP |
| Disco | SSD SATA 256 GB (RS256GSSD310) | `ahci` | ok | sufficiente |
| Grafica | Intel UHD Alder Lake-N (8086:46d1) | `i915` | ok | caso più favorevole: Mesa + drm_hwcomposer |
| Schermo | pannello DSI 800x1280 (verticale di natura), retroilluminazione `intel_backlight` | `i915` | ok | va impostata la rotazione di base |
| Uscite video | 3 DisplayPort (via USB-C) + 1 HDMI | `i915` | ok | monitor esterno: non prioritario |
| Wi-Fi | Intel CNVi (8086:54f0) | `iwlwifi` | ok | ben supportato, serve il firmware |
| Bluetooth | Intel AX201 (8087:0026) | `btusb` | ok | ben supportato, serve il firmware |
| Audio | HDA Intel standard (scheda "HDA Intel PCH") | `snd_hda_intel` | ok | semplice, nessun DSP particolare |
| Accelerometro | ACPI `NSA2513`, chip da217 | `da280` (IIO) | ok | HAL sensori basato su IIO, serve per la rotazione |
| Hub sensori Intel (ISH) | presente (8086:54fc) | `intel_ish_ipc` | caricato | da capire se espone altri sensori |
| Fotocamere | Intel IPU6 (8086:462e) + sensori GC5035 e GC8034 | `intel-ipu6`, `ipu_bridge` | IPU6 attivo; ai due sensori non è agganciato nessun driver su questo kernel | libcamera con ISP software |
| Batteria | `BAT0` + alimentatore `ADP1` | ACPI | ok | da tarare |
| Sospensione | `s2idle` e `deep` (attivo: `deep`) | — | ok | da tarare |
| TPM | presente (`MSFT0101`) | `tpm_crb` | ok | non necessario |
| Touchscreen | **non trovato** | — | vedi sotto | **da chiarire** |

## Punti aperti

1. **Touchscreen non trovato.** Fra i dispositivi di input compaiono solo tastiera e mouse Bluetooth, i tasti fisici e un dispositivo HID Realtek via USB (`0bda:1100`) non identificato. Il modulo `hid_multitouch` è caricato, ma non risulta nessun dispositivo touch né su I2C né su USB. Due dispositivi ACPI presenti sono senza driver: `INT33D3` e `INT33D4`. Va verificato se il tocco funziona su Debian: per un tablet Android è il componente da cui dipende tutto.
2. **Sensori fotocamera senza driver sul kernel 7.3.** I sensori sono visti dal firmware (`GCTI5035`, `GCTI8034`) ma non agganciati. Il supporto arriva dal progetto INTEL-CAMERA (candidato al kernel 7.5); nel frattempo le patch si possono applicare al kernel che compiliamo noi.
3. **Hub sensori Intel (ISH).** Da capire se dietro ci sono altri sensori utili (giroscopio, luce ambiente).
4. **Dispositivo USB Realtek `0bda:1100`.** Probabilmente appartiene all'hub o alla base collegata: da confermare scollegando tutto.

## Perché l'hardware è favorevole

Tutto ciò che funziona è hardware Intel comune, con driver già nel kernel mainline. Android usa lo stesso kernel Linux: i driver restano gli stessi, cambia solo lo strato sopra (gli HAL).
