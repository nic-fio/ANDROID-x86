# Prova del disco intatto sul Chuwi (gate 2.6) — bozza delle istruzioni

Scopo: verificare che avviare la live dalla chiavetta non cambia nulla sul disco interno del tablet
(dove c'è Debian). Lo si dimostra in due tempi: durante la sessione live e, dopo lo spegnimento, in
Debian. Gli stessi controlli in macchina virtuale li fa `script/prove/disco-intatto.sh` (gate 2.1).

## Prima di cominciare (in Debian, prima di avviare la live)
1. Annota la data e l'ora: servirà per leggere i registri del giornale.
2. Controllo di partenza, in sola lettura (non modifica nulla). Da root:
   - `lsblk -f` e salva l'elenco (nomi, file system, UUID delle partizioni del disco interno).
   - `fsck -n /dev/<partizione>` su ogni partizione del disco interno **non montata**; per quelle
     montate (di solito `/` e la ESP) il controllo a sistema acceso non è affidabile: salta, oppure
     usa `fsck.fat -n` sulla ESP e `dumpe2fs -h /dev/<partizione>` per annotare "Filesystem state:
     clean" e "Mount count".
   - `sudo dumpe2fs -h /dev/<partizione-root> | grep -E 'state|Last (mount|write) time|Mount count'`
     e salva l'output (confronto dopo).
   - (Facoltativo, prova forte) dal sistema di soccorso o dalla live Debian, `sha256sum` dell'intera
     partizione ESP e di quella di root da smontata: richiede tempo, serve solo se vuoi l'impronta
     completa come in QEMU.
3. Collega il telefono per il tethering (canale di diagnosi, fase 2.2) e inserisci la chiavetta.

## Durante la sessione live (sul tablet)
4. Avvia dalla chiavetta e aspetta la home di Android.
5. Il controllo dei montaggi si lancia **dal server** (o da un altro computer con adb):
   `script/prove/disco-intatto.sh --tablet <indirizzo:porta del tablet>`
   Ultima riga attesa: `CONTROLLO TABLET: SI`. Il controllo gira in Android, come root se la
   build lo permette (userdebug), e verifica che nessuna partizione di un disco non rimovibile e non
   collegato via USB, diverso dalla chiavetta di avvio, sia montata o usata come swap. `NO` o
   "nessun disco interno riconosciuto" = la prova non è superata (la seconda risposta significa che
   il tablet non ha mostrato il disco interno: controllo non significativo, va capito il perché).
   Se il server non è raggiungibile: dal telefono/terminale su Android `adb shell` e lancia
   `sh /data/local/tmp/controllo-guest.sh` (il file si copia con `adb push`); l'ultima riga è
   `GUEST: NESSUN MONTAGGIO` se va bene.
6. Usa il tablet per qualche minuto come farebbe un utente (browser, impostazioni, qualche app) e
   ripeti il controllo del punto 5. Scrivi nel registro: ora, esito delle due volte.
7. Spegni dal sistema (menu di spegnimento di Android), **non** togliendo l'alimentazione. Aspetta
   che lo schermo si spenga del tutto, poi togli la chiavetta.

## Dopo lo spegnimento (in Debian)
8. Avvia Debian come al solito. Deve partire senza richiedere controlli del disco né schermate di
   riparazione (esito atteso: avvio normale, stessa durata di sempre).
9. Controlli in sola lettura, da root:
   - `journalctl -b -p warning --no-pager | grep -iE 'ext4|fat|nvme|i/o error|fsck|corrupt|journal'`
     deve restare vuoto. In più `journalctl -b --no-pager | grep -i 'fsck'` può mostrare solo
     controlli andati a buon fine.
   - `dmesg --level=err,warn | grep -iE 'ext4|fat|nvme|i/o error'` vuoto.
   - `lsblk -f`: elenco identico a quello salvato al punto 2 (stessi UUID e file system).
   - `sudo dumpe2fs -h /dev/<partizione-root> | grep -E 'state|Last (mount|write) time|Mount count'`:
     "Filesystem state: clean"; "Last mount time" e "Mount count" cambiano solo per l'avvio di
     Debian appena fatto (nessun montaggio nell'intervallo della live: l'ora dell'ultimo
     montaggio prima della live è quella annotata al punto 2).
   - Con il sistema installato in uso, per un controllo completo: al prossimo avvio forzare
     `sudo touch /forcefsck` (o `tune2fs -c 1`), riavviare e leggere con `journalctl -b -u
     systemd-fsck@*` che il controllo non segnali errori, poi rimettere le impostazioni.
   - ESP: `sudo fsck.fat -n /dev/<partizione-esp>` (sola lettura) senza segnalazioni.
10. Esito: gate 2.6 superato solo se i punti 5-6 hanno dato SI e i punti 8-9 non mostrano
    alcuna anomalia. Annota tutto (ora, comandi, uscite) nel registro del gate.

## Se qualcosa non va
- Montaggio trovato o disco interno non riconosciuto: non proseguire con altre prove sul tablet;
  salva l'uscita del controllo e porta il caso alla sessione di lavoro.
- Debian non parte o segnala errori di file system: non riparare di tua iniziativa con `fsck`
  senza `-n`; salva i messaggi (foto dello schermo) e porta il caso alla sessione di lavoro.
