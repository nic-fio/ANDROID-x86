# Manuali di AOSP Live: istruzioni per chi scrive i capitoli

Due manuali in **inglese**, nello stile comune dei progetti di nic-fio (canone preso da REMOTIX il 2026-12-17):
- **User Manual — AOSP Live** (`user/chNN_*.py`): per chi scarica l'immagine 1.0, scrive la chiavetta, avvia, installa e usa il sistema. Nessuna compilazione.
- **Technical Manual — AOSP Live** (`technical/chNN_*.py`): per chi vuole capire, ricostruire, modificare o portare il sistema su un altro dispositivo.

## Come è fatto un capitolo

Ogni file `chNN_nome.py` espone `CHAPTER = (titolo, [(titolo_sezione, html), ...])` e importa gli aiuti da `build.py`:
`p, h4, ul, ol, steps, note, warn, tip, table, dl, code, term, tree, c, sysf, ui, key, pill, rif, fig, box, zone, arrow, path, text, diamond, flow, seq` (e, solo per il capitolo della mappa, `file_map`, `numeri`, `conta`).
Modello da imitare (struttura, tono, densità, figure): i capitoli di REMOTIX in
`/media/NIC-OS/materiale/REMOTIX/debian13/manuals/sources/user/` e `.../technical-debian13/`
(il manuale finito: `/media/NIC-OS/materiale/REMOTIX/debian13/manuals/*.html`). Leggine almeno due prima di scrivere.

Regole del canone:
- `style.css` e `manual.js` non si toccano. `build.py` non si tocca (se serve qualcosa, scrivilo nelle note).
- Docstring in testa al file: che cosa copre il capitolo e **da quali fonti** del repository (come in REMOTIX).
- Una sezione apre con `p(..., lead=True)`. Tabelle con didascalia `"«TAB» — ..."`, figure SVG con `"«FIG» — ..."`: almeno una figura per capitolo dove aiuta (flussi, architettura, partizioni).
- `c("percorso")` solo per file e cartelle **di questo repository** (il controllo verifica che esistano; una cartella si scrive con `/` finale). Per file del sistema in esecuzione, di AOSP o del server usa `sysf(...)`. Comandi con `term(...)` (prompt `$ ` / `# `) o `code(...)`.
- `ui("Etichetta")` per le etichette esatte dell'interfaccia (in inglese, come le vede l'utente con il sistema in inglese).
- `rif("Titolo")` crea un collegamento: verso una **tua** sezione, oppure verso un **titolo di capitolo** dello schema sotto (anche di altri autori). Non verso sezioni di altri autori, che non conosci.
- I titoli di sezione devono essere unici in tutto il manuale: falli specifici (non "Overview", "Notes", "Limits" nudi).
- Tutto in inglese, anche le etichette delle figure. I nomi veri di file, script, variabili e opzioni restano come sono (spesso in italiano), dentro `c()`/`sysf()`/`code()`. Il controllo segnala le frasi che sembrano italiane.
- Nessuna parola su Claude, agenti, sessioni di lavoro o sul server personale (192.168.0.2, percorsi `/media/CHUWI-ANDROID/...`): nel manuale tecnico il server si descrive come "the build machine" con i suoi requisiti, e i percorsi si danno relativi alla copia di lavoro.
- Niente dati personali (email, nomi di amici, SSID, numeri di serie).

## Fonti e verità

Ordine di affidabilità: **codice e script del repository** > `PROBLEMI.md` (stato dei problemi) > `PIANO.md` e `analisi/storia-piano.md` > `FATTIBILITA.md`, `ANALISI-TABLET.md`, `SERVER.md`, `versioni`, i `LEGGIMI.md` delle app > `USO.md` (guida d'uso in italiano, **in parte superata**: per esempio scritta prima della 1.0, parla di Chromium come browser e dell'app d'installazione "in lavorazione").
`CLAUDE.md` riassume i comandi, ma descrive anche l'organizzazione interna del lavoro, che non va nei manuali.

Il prodotto descritto è la **versione 1.0** pubblicata il 2026-12-12: `AOSP-17-V1.0.img` (prodotta come `aosp-live-1.0.img` da `script/prepara-tablet.sh --consegna`, build con `CHUWI_CONSEGNA=true`). Nell'immagine di consegna **non ci sono** Diagnostica, scatola nera, canale di diagnosi, Segnalibro, partizioni `chuwi-log` e `RAPPORTI`, e adb è chiuso; ci sono Firefox, VLC e AOSP INSTALLER. Il manuale utente descrive solo questa. Il manuale tecnico descrive anche le varianti (sviluppo, amici, consegna) e gli strumenti di sviluppo.
Repository pubblico: https://github.com/nic-fio/ANDROID-x86 . Hardware di riferimento: Chuwi Hi10 X1 (provato anche Hi10 Max).

Non inventare. Ciò che non è verificato si dice "not verified" nel testo; ciò che non riesci a stabilire va nelle note. I numeri (tempi, dimensioni, versioni) si prendono da file del repository, con la fonte nella docstring.
I sorgenti AOSP e il server non sono raggiungibili da qui: si lavora con ciò che sta nel repository (`patch-aosp/`, `device/`, `hal/`, ecc.).

## Come si controlla

Da `manuals/sources/`: `python3 build.py tecnico` (o `utente`) genera; `python3 build.py --check tecnico` controlla.
Il manuale lo scrivono tre autori in parallelo: errori su capitoli di altri, o un `rif()` verso un capitolo non ancora scritto, non sono tuoi. I tuoi capitoli devono importarsi senza errori e passare il controllo per la parte loro.
Non fare commit, non toccare file fuori dai tuoi capitoli e dal tuo file di note.

## Note per il coordinatore

Alla fine scrivi `manuals/sources/note/<sigla>.md` in italiano: capitoli e sezioni scritti, affermazioni non verificate o dubbie, contraddizioni trovate fra le fonti, cose che avrebbero bisogno di una prova o di una decisione.

## Schema dei capitoli (titoli fissi: servono a rif())

### User Manual (`user/`)
| File | Titolo | Autore |
|---|---|---|
| `ch01_overview.py` | What AOSP Live is | U1 |
| `ch02_stick.py` | Writing the USB stick | U1 |
| `ch03_starting.py` | Starting AOSP Live | U2 |
| `ch04_installing.py` | Installing on a disk | U2 |
| `ch05_using.py` | Everyday use | U3 |
| `ch06_problems.py` | When something does not work | U3 |
| `ch07_glossary.py` | Glossary | U3 |

### Technical Manual (`technical/`)
| File | Titolo | Autore |
|---|---|---|
| `ch01_introduction.py` | Introduction and concepts | T1 |
| `ch02_architecture.py` | Overall architecture | T1 |
| `ch03_boot.py` | Boot chain and the live system | T1 |
| `ch04_kernel.py` | The kernel | T1 |
| `ch05_graphics.py` | Graphics | T1 |
| `ch06_hardware.py` | Hardware support | T2 |
| `ch07_aosp_changes.py` | Changes to AOSP | T2 |
| `ch08_apps.py` | System apps | T2 |
| `ch09_security.py` | Security and SELinux | T2 |
| `ch10_build.py` | Building the image | T3 |
| `ch11_rebuild.py` | Rebuilding from scratch | T3 |
| `ch12_testing.py` | Testing | T3 |
| `ch13_porting.py` | Porting to other devices | T3 |
| `ch14_problems.py` | The problem catalogue | T3 |
| `ch15_map.py` | File map | T3 |
| `ch16_glossary.py` | Glossary of terms | T3 |
