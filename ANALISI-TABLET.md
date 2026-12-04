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
| Audio | HDA Intel standard (scheda "HDA Intel PCH"), codec Realtek ALC269VC; pin letti da `/proc/asound/card0/codec#0` il 2026-12-04: altoparlanti 0x14 (fisso), cuffie 0x15 (jack), **microfono interno 0x12 digitale (DMIC, "Conn = Digital")**, microfono delle cuffie 0x18 analogico (jack, VREF 80%) | `snd_hda_intel`, `snd_hda_codec_realtek` | ok | nessun DSP; il DMIC non regge il Mic Boost (+10 dB a passo): a +20 dB solo crepitii. Debian usa Boost 0, Capture 92% |
| Accelerometro | ACPI `NSA2513`, chip da217 | `da280` (IIO) | ok | HAL sensori basato su IIO, serve per la rotazione |
| Hub sensori Intel (ISH) | presente (8086:54fc) | `intel_ish_ipc` | caricato | da capire se espone altri sensori |
| Fotocamere | Intel IPU6 (8086:462e) + sensori GC5035 e GC8034 | `intel-ipu6`, `ipu_bridge` | IPU6 attivo; ai due sensori non è agganciato nessun driver su questo kernel | libcamera con ISP software |
| Batteria | `BAT0` + alimentatore `ADP1` | ACPI | ok | da tarare |
| Sospensione | `s2idle` e `deep` (attivo: `deep`) | — | ok | da tarare |
| TPM | presente (`MSFT0101`) | `tpm_crb` | ok | non necessario |
| Touchscreen | USB interno, "NYM TCA9537-B32" (`1234:abcd`), sulla porta USB 4 del controller principale, fisso (non rimovibile) | `usbhid` + `hid-multitouch` | ok (verificato il 2026-11-27) | caso più favorevole: dispositivo multitocco standard, driver generici già nel kernel |

## Punti aperti

1. **Touchscreen: chiarito il 2026-11-27.** È un dispositivo USB interno multitocco standard (`1234:abcd`, "NYM TCA9537-B32"), gestito dai driver generici `usbhid` e `hid-multitouch`; funziona su Debian con il kernel 7.3 (l'utente scrive con la tastiera a schermo). Non compariva nella scansione del 25 novembre perché **con hub e monitor esterno collegati il dispositivo non è presente sul bus USB**: compare quando si scollegano. Resta da capire se a spegnerlo sia il collegamento della base o lo spegnimento dello schermo interno: non blocca nulla, ma va tenuto presente nelle prove (il tocco si prova a tablet scollegato). I due dispositivi ACPI `INT33D3` e `INT33D4` e i controller di tocco Intel (THC) descritti dal firmware non c'entrano.
2. **Sensori fotocamera senza driver sul kernel 7.3.** I sensori sono visti dal firmware (`GCTI5035`, `GCTI8034`) ma non agganciati. Il supporto arriva dal progetto INTEL-CAMERA (candidato al kernel 7.5); nel frattempo le patch si possono applicare al kernel che compiliamo noi.
3. **Hub sensori Intel (ISH).** Da capire se dietro ci sono altri sensori utili (giroscopio, luce ambiente).
4. **Dispositivo USB Realtek `0bda:1100`: chiarito.** Appartiene all'hub esterno (sparisce scollegandolo). Non è il touchscreen.

## Perché l'hardware è favorevole

Tutto ciò che funziona è hardware Intel comune, con driver già nel kernel mainline. Android usa lo stesso kernel Linux: i driver restano gli stessi, cambia solo lo strato sopra (gli HAL).
