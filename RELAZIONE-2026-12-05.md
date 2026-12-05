# Relazione della sessione sul server, 2026-12-05 sera

Scritta dalla sessione di Claude Code sul server (192.168.0.2, copia git `/media/CHUWI-ANDROID/progetto`) per l'utente e per la sessione sul tablet con Debian. Lo stato vale alle 22:30 del 2026-12-05, commit `5ccbce8` e successivo. I dettagli completi sono in `PIANO.md`, binario M10 (cercare "Correzione M10 in QEMU").

## In breve

Il "mezzo orologio" di Web Audio (binario M10) è corretto: la patch `patch-aosp/audio/0004` è nella build, provata in QEMU e sul Chuwi con la chiavetta `tablet-21`. L'utente riferisce: risolto.

## Cosa era il difetto e cosa lo corregge

- Il contesto Web Audio di Chromium avanzava a circa metà del tempo vero (rapporto 0,46-0,49), in QEMU e sul tablet.
- Causa: l'uscita dell'HAL audio "primary" dichiarava 85 ms, quindi il mixer prelevava 4096 frame per giro, mentre la traccia di Chromium ne tiene 1920. A ogni giro metà dei dati era silenzio.
- Correzione: uscita dell'HAL a circa 20 ms, cioè mixer a 1024 frame per giro. Tubo e buffer ALSA d'uscita restano a 85 ms. Commit `381b7ea` e `8f39cae`.

## Prove fatte

| Prova | Esito | Dove |
|---|---|---|
| Build con la patch 0004 | riuscita, 21:49 | `log/compila-2026-12-05-2139.log` |
| `orologio-uscita-qemu.sh` | `OROLOGIO USCITA: SI` | `log/orologio-uscita-qemu-2026-12-05-215041/` |
| `prova-audio.sh` | `AUDIO: SI` | `log/m10-regressioni.txt` |
| `prova-microfono.sh` | `MICROFONO: SI` | `log/m10-regressioni.txt` |
| `prova-microfono-voce.sh` | `MICROFONO VOCE: SI` | `log/m10-regressioni.txt` |
| `prova-pagina-microfono-qemu.sh` | `PAGINA MICROFONO QEMU: SI` (secondo lancio) | `log/m10-regr-prova-pagina-microfono-qemu-2.txt` |
| `prova-microfono-browser.sh` | NO solo per `reale-colpo`, già atteso; le altre quattro voci SI | `log/m10-regr-prova-microfono-browser.txt` |
| `prepara-tablet.sh tablet-21` | `PREPARA TABLET: SI` | `log/prepara-tablet-2026-12-05-2205.log` |
| Scrittura della chiavetta | `CHIAVETTA: SI` | `log/scrivi-chiavetta-tablet-21.txt` |

Numeri dell'orologio in QEMU dopo la correzione: `interactive` 1,000; `interactive` a 44100 1,005; `playback` 1,005; ScriptProcessor 0,994 con callback ogni circa 85 ms. Mixer a 1024 frame per giro, underrun 0.

Tutti i percorsi `log/` sono sul server, in `/media/CHUWI-ANDROID/log/`.

## Sul tablet

- Chiavetta `tablet-21`: sha256 di `live.img` `377aa77452471715cf93f86b5193d00ca9cf980f5ee7317428268056f7739645`.
- Avviato alle 22:19 circa, raggiunto via adb su `192.168.0.22:5555`.
- `dumpsys media.audio_flinger`: mixer d'uscita a 1024 frame per giro (prima 4096), come in QEMU.
- Esito a orecchio dell'utente: risolto.
- Non eseguita: la misura numerica dell'orologio sul tablet (`orologio-uscita-qemu.sh --indirizzo 192.168.0.22:5555`). Si lancia solo al via dell'utente.
- La scatola nera della chiavetta precedente (`tablet-20`, 8 avvii) è stata salvata prima di sovrascriverla, in `log/scatola-nera-20261205-2209/`. Quella della sessione con `tablet-21` è ancora sulla chiavetta e non è stata letta.

## Cose cambiate fuori dal binario M10

- **`script/scrivi-chiavetta.sh`**: ora accetta la radice in RAM del server (rootfs, tmpfs, ramfs), che prima faceva rifiutare ogni scrittura dal server. Gli altri controlli sono invariati; `PROVA SCRIVI CHIAVETTA: SI`. Modifica di 4 righe fatta dalla sessione principale, non da un agente. Dal server lo script va lanciato intero sotto sudo, con `--si-sono-sicuro`.
- **`script/prove/orologio-uscita-qemu.sh`**: corretto il caso in cui, a verdetto SI, l'ultima riga diceva `NO ()` (commit `ae99fa0`).
- **Sudo sul server**: la password vuota non è più accettata; serve la password di `nicfio`. `CLAUDE.md` è aggiornato (senza la password). `leggi-scatola-nera.sh` la prende da `CHUWI_SUDO_PASS`.

## Avvertenze per chi riprende

- La sera del 5 dicembre sul server hanno girato per alcuni minuti due sessioni di Claude Code insieme: quella delle 21:11 era rimasta viva dopo la caduta della connessione ssh. È stata chiusa su richiesta dell'utente; il lavoro è proseguito in una sola sessione. Prima di lavorare sul server conviene controllare che non ce ne sia già una (`pgrep -a claude`).
- tmux sul server non era attivo. Avviare Claude Code dentro `tmux new -s claude` evita di perdere la finestra se cade la connessione.
- `prova-pagina-microfono-qemu.sh` lanciata subito dopo `prova-microfono-voce.sh` può trovare la scheda Loopback ancora occupata e fermarsi con "un altro ffmpeg suona già su hw:Loopback"; il suo file di stato resta su `IN CORSO`. Basta rilanciarla. Difetto dello script di prova non ancora corretto.
- La data di build mostrata dal tablet (`ro.build.date`) è rimasta quella delle 07:59 anche con la build delle 21:49: una build incrementale non la rigenera. Per riconoscere `tablet-21` guardare il mixer a 1024 frame.

## Punti aperti

1. Misura numerica dell'orologio sul tablet, se l'utente la vuole a registro.
2. Lettura della scatola nera della sessione con `tablet-21`.
3. Attesa fra le prove che usano la scheda Loopback (vedi avvertenze).
4. Voce `reale-colpo` di `MICROFONO BROWSER`: NO atteso e già noto, invariato.
5. Binario H (cuffie Bluetooth con microfono): in sospeso per decisione dell'utente, finché non arrivano le cuffie.
