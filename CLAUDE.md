# CHUWI-ANDROID

Scopo: distribuzione Android ultraminimale per x86_64, costruita da AOSP puro, senza servizi Google. Generica come le distro Linux live (avvio da chiavetta, hardware riconosciuto all'avvio); il Chuwi Hi10 X1 è il dispositivo di riferimento su cui si prova e si rifinisce. Versione installabile in un secondo tempo. Uso tramite browser più app sviluppate ad hoc.

## Documenti
- `ANALISI-TABLET.md` — hardware del tablet e punti aperti
- `FATTIBILITA.md` — scelte prese, limiti, fasi, questioni aperte
- `SERVER.md` — server di compilazione (192.168.0.2)
- `PIANO.md` — piano della fase in corso (quando c'è)

## Convenzioni
- La sessione di Claude Code gira sul server, nella copia git `/media/CHUWI-ANDROID/progetto` (dentro tmux, sessione `claude`; raggiungibile anche con Remote Control da claude.ai): lì stanno sorgenti AOSP e ricerche al loro interno, compilazioni, QEMU, prove, registri. Il tablet è il dispositivo in prova e la sessione lo gestisce direttamente via adb in rete; il tablet con Debian resta un terminale/client con un clone (remote `server`) e non regge carichi di sviluppo. Vale per la sessione principale e per ogni agente. Claude Code sta sul disco in `/media/CHUWI-ANDROID/claude-code` e `dopo-riavvio.sh` ne rimette i collegamenti. La radice del server è in RAM: dopo ogni riavvio si lancia `sudo bash /media/CHUWI-ANDROID/dopo-riavvio.sh` (sorgente in `script/dopo-riavvio.sh`), che reinstalla il necessario; sul server sudo chiede la password di `nicfio` (dal 2026-12-05 la password vuota non è più accettata; si passa da stdin: `echo <password> | sudo -S …`), e la sessione di lavoro lo lancia da sé. Sorgenti e prodotti stanno sull'NVMe, in `/media/CHUWI-ANDROID`.
- Server condiviso con il progetto Remotix: si lavora a un progetto alla volta. Prima di una build o di una VM con la RX 6800, controllare che non sia rimasto acceso nulla di Remotix e avvisare l'utente invece di spegnere.
- Si prova prima in QEMU sul server, poi sul tablet.
- Generica per costruzione: nessun valore fisso legato a un modello dove esiste l'alternativa generica.
- Niente dipendenze da Android-x86 o BlissOS: si possono leggere come documentazione, non includere.
- Niente servizi Google, niente componenti proprietari senza decisione esplicita dell'utente.
- Sviluppo tutto delegato ad agenti Sonnet con impegno alto, anche il codice delicato; la sessione principale coordina, controlla e fa da revisore: nessun agente `revisore` separato (decisioni del 2026-11-27, prevalgono sulle regole generali). Metodo e stato di avanzamento in `PIANO.md`.

- Metodo a capitoli, fasi e gate (`PIANO.md`): una fase è chiusa solo quando il suo gate è stato eseguito e superato, la casella *validato* è spuntata nel tabellone e la traccia è scritta nel registro dei gate. Nessuna fase si dà per fatta senza questo passaggio; a fine capitolo c'è il check finale in quattro parti.

## Comandi (tutti sul server, `ssh 192.168.0.2`, come utente `nicfio`)
Gli script stanno in `script/` (copia sul server in `/media/CHUWI-ANDROID/script/`); partono in background, scrivono in `/media/CHUWI-ANDROID/log/` e hanno `--stato` e `--help`.
- Dopo un riavvio del server (dettagli in `SERVER.md`): si entra via ssh con utente e password di `nicfio` e si rimette la chiave ssh; poi `sudo mount UUID=53daf650-6732-4c2a-b7b6-ad0b868bf361 /media` e `sudo bash /media/CHUWI-ANDROID/dopo-riavvio.sh` → ultima riga `SERVER PRONTO`. A sudo la password si passa da stdin (`echo <password> | sudo -S …`).
- Sorgenti AOSP (ramo `android17-release`, in `/media/CHUWI-ANDROID/aosp`): `script/scarica.sh`.
- Compilazione: `script/compila.sh <bersaglio> [lavori]`; riferimento: `BOARD_EMULATOR_DYNAMIC_PARTITIONS_SIZE=2684354560 script/compila.sh sdk_phone64_x86_64-aosp_current-userdebug` (la variabile serve: senza, l'immagine finale non entra nello spazio previsto dal bersaglio). Una compilazione alla volta: i comandi di build passano da `script/coda-build.sh <etichetta> -- <comando>`.
- Prova d'avvio del riferimento: `script/avvia-emulatore.sh <bersaglio>` → ultima riga `AVVIO: SI` / `AVVIO: NO (motivo)`; `--ferma` per spegnere.
- Prove ripetibili (in `script/prove/`): `avvii-di-fila.sh <bersaglio> [N]` (N avvii dell'emulatore, adb riavviato ogni volta → `AVVII DI FILA: SI/NO`); `avvio-qemu.sh <cartella dei prodotti>` oppure `--disco <immagine> --uefi` (banco di prova in QEMU normale → `AVVIO: SI/NO`); `controllo-pacchetti.sh <cartella dei prodotti>` → `PACCHETTI: SI/NO`; `prova-microfono-voce.sh` (frase parlata via scheda Loopback, sorgenti MIC e VOICE_COMMUNICATION a confronto → `MICROFONO VOCE: SI/NO`).
- Orologio d'uscita di Web Audio (`script/prove/orologio-uscita-qemu.sh`, in background, `--stato`/`--help`): apre in Chromium una pagina di sola uscita (interactive, 44100, playback, ScriptProcessor), misura il rapporto fra l'orologio di AudioContext e quello vero e legge due `dumpsys media.audio_flinger` (frame per giro del mixer, underrun) → `OROLOGIO USCITA: SI/NO (motivo)`; QEMU di default, oppure `--seriale`/`--indirizzo` per un dispositivo già acceso (il tablet).
- Scatola nera delle chiavette di sviluppo (`app/scatola-nera/`, vedi il suo `LEGGIMI.md`): registra di continuo kmsg, logcat e fotografie periodiche sulla partizione `chuwi-log`, con riquadro Segnalibro; la si legge da Debian con `script/leggi-scatola-nera.sh` (→ `SCATOLA NERA: SI/NO`); prova in QEMU: `script/prove/prova-scatola-nera.sh` (→ `PROVA SCATOLA NERA: SI/NO`). Spenta con `CHUWI_SCATOLA_NERA=0` in build o `chuwi.scatola_nera=0` sulla riga di comando.
- Immagine disco UEFI con systemd-boot: `avvio/crea-immagine.sh` (`--help`).
- Dal clone al server: `script/invia-progetto.sh` (`git push server main` nella copia `/media/CHUWI-ANDROID/progetto`, poi `sincronizza.sh` e verifica → `COPIE: SI/NO`; sul server salta il push e sincronizza in locale). Si modifica in git, si committa, si invia, poi si compila e si prova.
- La nostra immagine: `vendor/chuwiandroid/patch-aosp/applica-patch.sh && script/compila.sh chuwiandroid_x86_64-aosp_current-userdebug $(nproc)` (dalla coda; tutti i core, decisione dell'utente del 2026-12-03); `OUT_DIR=out-zero` davanti per una build da zero in cartella separata; se il kernel cambia, prima `kernel/compila-kernel.sh` e `kernel/prepara-per-aosp.sh`; i driver grafici con `grafica/compila-mesa.sh`. Prodotti in `aosp/<OUT_DIR>/target/product/chuwiandroid_x86_64`. SELinux è enforcing come predefinito.
- Dopo una build riuscita della nostra immagine, sul server: `script/prepara-tablet.sh <nome>` (es. `tablet-10`; in background) copia i prodotti in `lavoro/<nome>`, crea `live.img` e `live-seriale.img` e lancia in sequenza live, live-schermo, softdep, bluetooth → `PREPARA TABLET: SI/NO (prove fallite)`; `--stato` per seguirla.
- Tutte le prove del capitolo 1 in sequenza: `script/prove/check-capitolo-1.sh <cartella dei prodotti>` → `CHECK CAPITOLO 1: SI/NO` (circa 40 minuti). Con la RX 6800 (sudo dalla sessione principale, poi una NUOVA sessione ssh): `scheda-vera-prepara.sh <BDF>`, `scheda-vera-avvia.sh <BDF> [--prodotti DIR]`, `grafica/prove/prova-scheda-vera.sh` → `SCHEDA VERA: SI/NO`, alla fine `scheda-vera-prepara.sh <BDF> --ripristina`.

