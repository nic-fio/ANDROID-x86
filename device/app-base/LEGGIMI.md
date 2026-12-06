# App di base e Impostazioni (binario 4-C, fase 4.3)

Gate 4.3: ogni app si apre e svolge il suo compito; un APK di prova si installa dal file manager e si avvia; le voci
delle Impostazioni che portano a funzioni tolte non provocano errori; l'elenco delle app coincide ancora con quello
della 1.6. Questa cartella contiene le correzioni ai vicoli ciechi trovati dal giro delle app e il confronto sul
terminale. La tastiera a schermo e' del binario T (`device/tastiera/`), qui non si tocca.

## Contenuto
- `frammento-prodotto.mk`: aggancia al prodotto l'overlay e il file sysconfig. **Nessun pacchetto in piu' o in meno.**
- `overlay/packages/apps/Settings/res/values/config.xml`: overlay di prodotto per Impostazioni (la build lo
  trasforma in `Settings__<prodotto>__auto_generated_rro_product.apk`, gia' ammesso dall'elenco approvato con
  `apk:*__auto_generated_*`). Nasconde: "Safety & emergency" e il gesto SOS (manca `com.android.emergency`),
  "Wallpaper" (manca il selettore di sfondi). "System updates" (nessun client di aggiornamento) si toglie con una
  copia modificata di `res/xml/system_dashboard_fragment.xml` e `..._desktop.xml` nello stesso overlay: il flag
  `config_show_system_update_settings` non basta, perche' il controller della voce non si lascia istanziare in questa
  versione di AOSP. Se AOSP cambia quei due file la copia va rifatta.
- `sysconfig/chuwi-app-base.xml` (installato in `/product/etc/sysconfig/`): `<component-override>` che spegne
  attivita' di Impostazioni: la voce "Backup" (pagina vuota) e gli intent di funzioni assenti (rete mobile, APN,
  pagamenti NFC, stampa, apparecchi acustici), che facevano andare in crash Impostazioni. Se si riabilita la telefonia
  (questione aperta del capitolo 4) le voci di rete mobile e APN vanno tolte da qui.
- `voci-accettate.txt`: voci del giro giudicate non rilevanti, ognuna col suo motivo (il giro le elenca ma non le
  conta come errori).
- `TERMINALE.md`: confronto delle opzioni per il terminale. **Non e' una scelta**: decide l'utente.
- `DA-INTEGRARE.md`: modifiche che servono fuori dai file di questo binario (elenco pacchetti, `CLAUDE.md`).

## Il giro delle app: `script/prove/giro-app.sh`
`giro-app.sh <cartella dei prodotti | immagine>` (in background, `--stato`, `--help`; ultima riga del registro
`GIRO APP: SI` / `GIRO APP: NO (motivo)`). Avvia l'immagine in QEMU (porta adb 5594, `--porta`) e:
1. controlla che adb sia attivo in partenza (`init.svc.adbd`);
2. controlla i pacchetti con `controllo-pacchetti.sh` (o legge l'esito registrato da `costruisci.sh`);
3. apre una per una le app con icona nel launcher (primo piano, nessun crash/ANR, schermata salvata);
4. costruisce un APK minimo (`giro-app/crea-apk.sh`, con gli strumenti gia' presenti in AOSP: nessuna build),
   lo mette in `Download`, lo apre dal file manager (DocumentsUI), conferma gli avvisi, lo installa con
   PackageInstaller e lo avvia;
5. percorre il menu reale di Impostazioni con uiautomator (livelli 1 e 2; si toccano le voci di navigazione, mai gli
   interruttori) e per ogni tocco classifica: OK, NON-APRE (nessun cambiamento), VICOLO-CIECO (errore a schermo o torna
   alla schermata iniziale), VUOTA (pagina senza testo), CRASH/ANR;
6. avvia tutte le attivita' esportate di `com.android.settings` (elenco dal manifest con aapt2) e tutte le azioni
   `android.settings.*` (`giro-app/azioni-standard.txt`, generato da `Settings.java`): OK, CHIUSA, PERMESSO,
   INESISTENTE, CRASH. Le azioni non risolvibili sono "vicolo cieco" solo se una voce di menu le usa (si guarda in
   `packages/apps/Settings/res/xml/`);
7. scrive `RIEPILOGO.txt` con la tabella voce -> esito e l'elenco dei vicoli ciechi e dei crash.
`--autoverifica` prova la prova: aggiunge una app, una voce di menu e un'azione inesistenti e verifica che il giro
dica NO per ognuna. Registro in `/media/CHUWI-ANDROID/log/giro-app-<data>.log`, risultati (TSV, schermate,
`RIEPILOGO.txt`, log dei crash) in `.../giro-app-<data>/`.

Limiti dichiarati: il tocco e' classificato guardando la gerarchia di uiautomator, non il significato della pagina (una
pagina vuota "legittima" va in `voci-accettate.txt`); i crash delle attivita' avviate "nude" (senza i dati che il
chiamante deve passare) sono quasi tutti difetti di AOSP non raggiungibili dal menu e stanno in `voci-accettate.txt`;
non si toccano gli interruttori, quindi non si prova che accendano davvero la funzione; non si percorre il terzo livello.
La prova gira in QEMU: mancano batteria, modem, NFC, stampanti.

## Provare una modifica di questo binario
`script/coda-build.sh 4-C -- bash <worktree>/script/prove/giro-app/costruisci.sh` (sincronizza, patch, `lunch` + `m`,
copia i prodotti in `<worktree>/../prodotti/` e registra il controllo dei pacchetti); poi
`script/prove/giro-app.sh <worktree>/../prodotti`. Con `COSTRUISCI_DEST=<cartella>` i prodotti vanno altrove.
`compila.sh` non si puo' usare dentro `coda-build.sh` (passa a sua volta dalla coda e si bloccherebbe).
