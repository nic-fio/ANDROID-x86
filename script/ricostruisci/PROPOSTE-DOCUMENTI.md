# Proposte per i documenti comuni (binario 6-B, fase 6.2)

Cosa manca o e' sbagliato in `CLAUDE.md` / `SERVER.md` perche' un estraneo ricostruisca l'immagine seguendo solo i
documenti. Scritte il 2026-12-06 dopo `script/ricostruisci.sh --a-secco` (esito in `esito-a-secco.txt`).
I documenti comuni non sono stati toccati: sono proposte per la sessione principale.

## Stato di applicazione (binario R1, 2026-12-06)
Tutte applicate, per decisione dell'utente del 2026-12-06 ("proposte da applicare"). Dove:
- CLAUDE.md 1-3, 5-7: nuova sezione "Ricostruzione da zero" (e `versioni` nell'elenco dei documenti) in `CLAUDE.md`.
- CLAUDE.md 4 (Mesa, `m ndk`): stessa sezione di `CLAUDE.md`.
- CLAUDE.md 8 (`ffmpeg`, `python3-numpy`): aggiunti a `script/dopo-riavvio.sh` (gruppo facoltativi); nota in `CLAUDE.md`.
  La copia che si lancia, `/media/CHUWI-ANDROID/dopo-riavvio.sh`, va aggiornata a mano da quella del progetto.
- SERVER.md 1 (kernel): la diff e' `kernel/patch/diagnostica/0001-...patch`; `kernel/compila-kernel.sh` scarica il tag con il
  nuovo `kernel/scarica-sorgenti.sh` (che sostituisce il passo inline di `ricostruisci.sh`); descritto in `SERVER.md`.
- SERVER.md 2, 3, 4, 5, 4b: sezione "Ricostruzione da zero: cosa sapere" e riga "Strumenti" di `SERVER.md`.
- PIANO.md (gate 6.2): non toccato (spetta alla sessione principale).
Non applicato: `scarica.sh --manifest FILE` (proposta di fondo del punto 7 di CLAUDE.md): il fissaggio resta nel passo `aosp-fissa`.

## CLAUDE.md
1. **Sezione "Ricostruzione da zero"** (nuova, breve): `script/ricostruisci.sh --a-secco` per controllare, poi
   `script/ricostruisci.sh --esegui` (ore di build, `--stato`, `--da <passo>`); rimandare a `versioni` per le versioni.
   Aggiungere `versioni` all'elenco dei documenti.
2. **Comandi di Chromium assenti.** `scarica-chromium.sh`, `compila-chromium.sh`, `prepara-browser.sh`,
   `prova-browser.sh` (in `app/browser/`, in uso sotto `aosp/vendor/chuwiandroid/browser/`) non sono in CLAUDE.md:
   si sa del loro ordine solo dall'aiuto degli script. Ordine: `scarica-chromium.sh` → `compila-chromium.sh [lavori]` →
   `prepara-browser.sh` (prima della compilazione dell'immagine).
3. **VLC assente.** `app/vlc/scarica-vlc.sh` (da lanciare prima della build userdebug se si vuole VLC) non e' citato.
4. **Mesa: prerequisito nascosto.** `grafica/compila-mesa.sh` richiede una cartella di uscita di AOSP con le stub NDK
   (`m ndk`); CLAUDE.md dice solo "i driver grafici con `grafica/compila-mesa.sh`". Su un albero senza `out/` il comando
   fallisce con "serve una build di AOSP (m ndk)". Va scritto il comando (oggi solo dentro `ricostruisci.sh`, passo `ndk`):
   `OUT_DIR=out-zero script/coda-build.sh ndk-zero -- bash -c 'source build/envsetup.sh && lunch chuwiandroid_x86_64-aosp_current-userdebug && m -j$(nproc) ndk'`.
   E ricordare che `compila-mesa.sh` va lanciato dalla copia in uso (`aosp/vendor/chuwiandroid/grafica/`), perche' scrive
   `prebuilt/` accanto a se', e che lavora nella cartella fissa `lavoro/1-F`.
5. **Ordine completo della ricostruzione** (oggi sparso): dopo-riavvio → scarica.sh → (fissaggio manifest) → sincronizza.sh →
   kernel (sorgenti, compila-kernel.sh, prepara-per-aosp.sh) → applica-patch.sh → m ndk → compila-mesa.sh → Chromium →
   scarica-vlc.sh → compila.sh (OUT_DIR=out-zero) → prepara-tablet.sh → check-capitolo-1.sh. CLAUDE.md elenca i comandi ma non
   l'ordine, ne' che `sincronizza.sh` deve precedere gli script che stanno in `aosp/vendor/chuwiandroid/`.
6. **`script/invia-progetto.sh` e `sincronizza.sh`**: sul server basta `script/sincronizza.sh` (con `--verifica`); dirlo,
   perche' per una ricostruzione non c'e' nessun clone da cui inviare.
7. **Fissaggio di AOSP.** `script/scarica.sh` segue il ramo `android17-release`: due ricostruzioni a giorni di distanza non
   danno gli stessi sorgenti. Scrivere che le revisioni esatte stanno in `script/ricostruisci/manifest-aosp.xml` e che il
   fissaggio lo fa il passo `aosp-fissa` (oggi dentro `ricostruisci.sh`). Proposta di fondo: `scarica.sh --manifest FILE`.
8. **Modifica a mano da non dimenticare:** `ffmpeg` e `python3-numpy` risultano installati con `apt-get` fuori da
   `dopo-riavvio.sh` (dal registro apt): dopo un riavvio non ci sono piu'. Aggiungerli a `dopo-riavvio.sh` (ffmpeg serve a
   `scarica-vlc.sh` quando lo spezzone non e' in cache; numpy alle prove del microfono) oppure scrivere in CLAUDE.md
   che sono facoltativi.

## SERVER.md
1. **Il kernel parte da una cartella fuori dal progetto.** `kernel/compila-kernel.sh` copia i sorgenti da
   `/media/CHUWI-KERNEL/linux-7.3` (clone di un altro progetto, HEAD al tag v7.3 = c03c1a14..., con **2 file modificati non
   committati** in `drivers/gpu/drm/i915/display/`: `intel_display_utils.h` e `intel_tc.c`, 6 righe di log ridotto, copia in
   `/media/CHUWI-KERNEL/reduced-logging-get-pin-assignment.diff`). Quelle righe sono nel kernel in uso ma non in
   `kernel/patch/`. Un estraneo non ha quella cartella. Proposte: (a) mettere la diff in `kernel/patch/diagnostica/0001-...patch`
   (o decidere di toglierla) e (b) far scaricare a `compila-kernel.sh` il tag da `git.kernel.org` quando
   `kernel/src` manca (oggi lo fa solo il passo `kernel-sorgenti` di `ricostruisci.sh`).
2. **Versioni dei componenti**: rimandare a `versioni` (Debian 13, QEMU 10.0.13, ecc.); nella tabella "Strumenti" ("mancano git, python, java, repo...")
   e' una fotografia del 2026-11-25, superata: ora sono installati da `dopo-riavvio.sh`.
3. **`dopo-riavvio.sh` non fissa i pacchetti** (versione corrente di Debian trixie) e non ha `--help`; l'elenco delle versioni
   di oggi e' in `script/ricostruisci/pacchetti-host.txt`. Dirlo, con il rischio ("un aggiornamento Debian puo' cambiare l'esito").
4. **Stato accumulato che una ricostruzione "da zero" non azzera**: `lavoro/1-F` (cache di Mesa: meson/pip, .deb, mesa-src,
   sysroot), `kernel/src` e `kernel/out`, `kernel/esterni/linux-firmware`, `scaricati/`, `chromium/` (se si vuole proprio da zero
   vanno tolti a mano), `aosp/vendor/chuwiandroid/*/prebuilt`, `aosp/device/chuwiandroid/x86_64/prebuilt`. Scrivere l'elenco
   delle cartelle da cancellare per una ricostruzione davvero pulita.
5. **Componenti non fissati** (da dire in SERVER.md o FATTIBILITA.md come rischio noto): depot_tools (clone del ramo principale),
   strumento `repo` (sempre l'ultimo), `get-pip.py`/pip/pyyaml/packaging, pacchetti Debian di LLVM 19 per Mesa (`apt-get download`
   senza versione; i .deb di oggi sono in `lavoro/1-F/dl/debs`).
4b. Il tempo di una ricostruzione intera non e' scritto: dalla tabella "Misure reali" si stima 6-8 ore (AOSP ~3 h, Chromium ~2 h,
   kernel e Mesa meno), piu' le prove (~2 h). Da sostituire con la misura vera dopo la prima esecuzione.

## PIANO.md (solo per la sessione principale)
Il gate 6.2 dice "con i soli comandi scritti in `CLAUDE.md`": oggi, per l'a secco, non e' vero per i punti 2-5 e 8 sopra. Il gate si
supera quando `ricostruisci.sh --a-secco` finisce con `RICOSTRUISCI A SECCO: SI` e una `--esegui` notturna finisce con `RICOSTRUISCI: SI`.
