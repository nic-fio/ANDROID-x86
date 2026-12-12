# Nome neutro "AOSP Live" (R-I1, 2026-12-11)

Decisione dell'utente: nome visibile **AOSP Live**; si cambia solo ciò che l'utente vede, i nomi interni restano.
Elenco ricavato con grep nel codice (maiuscole e minuscole); conferma con avvio QEMU in fondo.

| Cosa | Dove | Cambiato | Perché |
|---|---|---|---|
| Titolo voce del menu di avvio (`CHUWI-ANDROID`) | `avvio/crea-immagine.sh`, `avvio/menu/genera-menu.sh` (titolo base) | sì, `AOSP Live` | visibile al menu |
| Righe del primo stadio `chuwi-live:` (console e kmsg) | `live/stadio-zero/chuwi-live-init.c` (solo il prefisso) | sì, `aosp-live:` | visibile a schermo |
| Prove e script che cercano `chuwi-live:` | `live/prove/*`, `live/diagnosi/prova/prova-live-tablet.sh`, `script/prove/prova-diagnostica.sh`, `live/istruzioni-utente.md`, `prove/sessione-tablet-1/2.md` | sì | devono trovare il nuovo prefisso (scatola nera e `leggi-scatola-nera.sh` non lo cercano) |
| Marca, modello, produttore (Impostazioni → Informazioni, impronta) | `device/chuwiandroid_x86_64.mk` | sì: `AOSP` / `AOSP Live` / `AOSP`; `PRODUCT_NAME`/`PRODUCT_DEVICE` invariati | visibile; `check-capitolo-1.sh` (1.1) controlla ora l'impronta `AOSP/chuwiandroid_x86_64` (prima cercava `ChuwiAndroid/...`) |
| File consegnato `chuwiandroid-1.0-live.img` | `script/prepara-tablet.sh`, `USO.md`, `CLAUDE.md` | sì, `aosp-live-1.0.img` | visibile a chi riceve il file |
| Testi di `USO.md` (titolo, presentazione, menu), `avvio/menu/istruzioni-utente.md` | | sì | letti dall'utente finale; i riferimenti al Chuwi Hi10 come dispositivo restano (è il nome dell'hardware) |
| Descrizione di `crea-immagine.sh --help` | | sì | |
| Proprietà `ro.vendor.chuwi.*`, parametri `chuwi.live=`, `chuwi.diagnosi=`, nomi GPT `chuwi-log`/`chuwi-rapporti`, cartelle, pacchetti `org.chuwiandroid*`, `PRODUCT_NAME/DEVICE` | | no | interni, non visibili (cambiarli rompe prove e registri) |
| Etichetta volume FAT `RAPPORTI` | | no | non contiene chuwi |
| Voci di `avvio/menu/voci.conf` | | sì | titoli `AOSP Live` e `Installa AOSP Live` (R-I, I3): il titolo base e' `AOSP Live`, `@TITOLO@` nel titolo di ogni voce |
| Tag di logcat/kmsg dei servizi nostri (`chuwi-health` ecc.) | `.rc`, servizi | no | non arrivano a schermo con `quiet loglevel=3` (verifica QEMU sotto) |
| Nomi dei servizi init, hostname Bluetooth/Wi-Fi Direct | | no | non derivano da brand/model nel nostro codice (verifica `getprop` sotto) |

## Verifica in QEMU
Build e prove del 2026-12-11 (job `I1-nome-b`, `lavoro/I1-nome-b`, log `log/I1-nome-3.log`): prodotti con `ro.product.system.brand=AOSP`, `ro.product.system.model=AOSP Live`, impronta `AOSP/chuwiandroid_x86_64/chuwiandroid_x86_64:17/...`; console seriale con righe `aosp-live:` e nessuna `chuwi-live:`; menu con titolo `AOSP Live` (dopo R-I, I3: due voci, `AOSP Live` e `Installa AOSP Live`).

Residui visibili che NON si sono toccati (decisione da prendere):
- la prima riga del primo stadio ora dice `aosp-live: stadio zero avviato (<modalita'>)`, senza il nome del parametro (R-I, integrazione);
- la stringa del kernel: cambiata in `7.3.0-aosp-live` (`CONFIG_LOCALVERSION`, ricompilato il kernel; vedi sotto);
- a console con `loglevel=7` (solo prove) compaiono i nomi dei file `.rc`/servizi `chuwi-*`; con la riga dei tablet (`quiet loglevel=3`) non arrivano a schermo.
