# Scatola nera (binario S)

Registrazione continua di cosa succede quando Android gira sul tablet, nelle sole chiavette di sviluppo, da leggere
dopo la sessione da Debian (che gira sullo stesso tablet). Serve per i difetti che vanno e vengono (Wi-Fi instabile,
microfono che registra solo rumore).

## Cosa registra
Sulla partizione GPT `chuwi-log` della chiavetta (la stessa del canale di diagnosi 2-C, ext4), in una cartella per
avvio, `avvio-<contatore>-<data>-<ora>/` (il contatore di avvio, file `contatore` nella radice della partizione,
serve se l'orologio e' sbagliato; l'ordine di cancellazione segue il contatore):

| File | Contenuto |
|---|---|
| `kmsg-NNN.log` | `/dev/kmsg` di continuo. Ogni 30 s la scatola nera vi scrive `chuwi-nera: ORA <data ora> epoch=...`, che lega il tempo del kernel all'ora vera |
| `logcat-NNN.log` | logcat di tutti i buffer, con anno e fuso |
| `foto-NNN.txt` | una fotografia ogni 60 s con data e ora: Wi-Fi (`iw dev`, `link`, `station dump`, canale in uso, `cmd wifi status`, `dumpsys wifi` ridotto), rete (indirizzi, rotte, regole), audio (mixer `tinymix` di ogni scheda, `/proc/asound/card*/pcm*/sub*/status` e `hw_params`, `dumpsys media.audio_flinger` ridotto con i contatori di underrun/overrun, `media.audio_policy` breve), ingressi, batteria e temperature, memoria, carico, `top` |
| `wifi-NNN.txt` | cronaca del Wi-Fi (SN-5), una riga per evento o stato, con data, ora e uptime; le stesse righe stanno anche in `kmsg-NNN.log` come `chuwi-nera: WIFI ...` (vedi sotto) |
| `nera-NNN.txt` | gli eventi dello script (partenza, montaggio, potatura, segnalibri) |
| `segnalibro-N/` | vedi sotto |

I file crescono a pezzi di 8 MiB (`kmsg-001.log`, `kmsg-002.log`, ...). Le scritture sono per aggiunta, con `sync` ogni
15 s: se si spegne di colpo si perdono al piu' gli ultimi secondi. Se tra una fotografia e la successiva passa molto
piu' di 60 s (sospensione o sistema bloccato) la fotografia lo segnala con `ATTENZIONE`.

Ripetizioni (LIV-01): prima di tagliare in pezzi, kmsg e logcat passano da un filtro (`filtra_ripetizioni`, awk). Due
righe sono "uguali" se coincidono etichetta e testo (kmsg: il testo); data, ora, pid, tid e priorita' non contano.
Per ogni chiave passano le prime 20 righe di ogni finestra di 60 s (misurata sull'ora delle righe); le altre si
scartano e, alla fine della finestra, resta una riga `chuwi-nera: scartate N righe uguali a: <etichetta>: <testo>`
(testo troncato a 200 caratteri; in kmsg e' una riga in formato kmsg). Il riepilogo esce quando arriva la prima riga
della finestra dopo (o a fine flusso). La tabella delle chiavi si svuota a ogni finestra. Non si filtrano mai le righe
`ChuwiSegnalibro`, quelle senza il formato atteso e le righe `chuwi-nera:` del kmsg. Le righe passano subito (un
`fflush` per riga).

Cronaca del Wi-Fi (SN-5): due lettori fermi, senza wakelock e senza risvegli periodici in piu', scrivono in `wifi-NNN.txt` (e,
per quanto il kernel lo permette, in kmsg come `chuwi-nera: WIFI ...`, righe che il filtro di LIV-01 non tocca mai):
- `EVENTO <interfaccia> <tipo> [da=ap|locale] [motivo=<codice> (<testo>)] [bssid=...] freq=... | <riga di iw> | iw=<ora>`:
  da `iw event -t`, cioe' i messaggi nl80211 del kernel (connected, disconnected con "by AP" o "local request" e reason, deauth
  e disassoc con reason, assoc, roamed, failed to connect, beacon loss; non le scansioni ne' le autenticazioni riuscite). Fonte
  scelta perche' non dipende da `wpa_supplicant` ne' dal framework (si vede anche se il supplicante muore o riparte) e non
  apre canali di controllo del supplicante; `iw` c'e' gia' nell'immagine e il dominio `su` apre il socket nl80211. Al massimo
  40 righe ogni 60 s (il resto si conta in una riga `EVENTO scartati N ...`). `da=locale` se il mittente del deauth e'
  il nostro indirizzo, `da=ap` altrimenti. Il BSSID e la frequenza vengono dall'ultimo `STATO collegato`. L'ora di `iw event` e'
  quella della lettura: un evento accaduto durante la sospensione porta l'ora del risveglio. Le righe `CTRL-EVENT-DISCONNECTED
  reason=...` di `wpa_supplicant` restano anche nel logcat finche' il supplicante vive.
- `STATO <etichetta> <interfaccia> collegato bssid=... freq=... segnale=... ip=...` oppure `... scollegato ip=...`: a ogni riga
  `PM: suspend exit` di kmsg (lettore `dmesg -W`; al massimo una riga ogni 5 s; l'etichetta e' `risveglio=N`), una volta
  all'accensione della scatola nera (`avvio`) e 2 s dopo ogni connessione (`dopo-connessione`).
  Nelle righe `risveglio=N` in coda ci sono due campi sul motivo del risveglio, da fonti generiche del kernel (il nostro kernel non
  ha `/sys/kernel/wakeup_reasons`, che e' solo di Android), lette solo in quel momento, senza wakelock: `irq=<n>(<nome>)` da
  `/sys/power/pm_wakeup_irq` (l'IRQ dell'ultimo risveglio) col nome preso da `/proc/interrupts`, e `fonti=<a,b,c>` con le
  sorgenti di `/sys/class/wakeup/*` (campo `name`) il cui `event_count` e' cresciuto dal risveglio precedente (al massimo 3, poi
  `+N`; la prima lettura fa da riferimento). `-` dove non c'e' nulla (IRQ non noto, nessuna sorgente cresciuta). Il dominio `su`
  e' permissive, quindi nessuna regola SELinux in piu'.
Esempio: `EVENTO wlan0 deauth da=ap motivo=4 (Disassociated due to inactivity) bssid=e2:08:55:03:5f:c0 freq=5500 | deauth ... | iw=...`.

Tetto di spazio: 400 MiB per gli avvii (`chuwi.scatola_nera.tetto=<MiB>` sulla riga di comando per cambiarlo). La
potatura (ogni 60 s) ha due passi: 1) l'avvio in corso non puo' usare piu' di meta' tetto (200 MiB): oltre, si
tolgono i suoi pezzi piu' vecchi (mai i segnalibri); 2) poi, se gli avvii in totale superano il tetto (o con meno di
40 MiB liberi), si cancella l'avvio vecchio piu' vecchio. Cosi' un avvio che scrive troppo non cancella da solo tutti
i precedenti: agli avvii vecchi resta sempre almeno meta' tetto.

Sicurezza: la scatola nera scrive solo in RAM (`/dev/chuwi-nera`) e sulla partizione `chuwi-log` del **disco di
avvio** (quello con la ESP, `androidboot.boot_part_uuid`). Non cerca e non monta nient'altro, mai il disco interno.
Senza la partizione (chiavetta senza `chuwi-log`) resta in RAM, con una quantita' limitata di dati: al massimo circa 104 MiB (ultimi 32 pezzi da 1 MiB per ciascuno dei due flussi kmsg e logcat = 64 MiB, `foto.txt` fino a 32 MiB, `wifi.txt` e `nera.txt` fino a 4 MiB ciascuno; `limita_ram`, ogni 5 s). Non scrive mai su `/data`.

**Immagini amici** (`CHUWI_IMMAGINE_AMICI=true`, F5 di R-F): la scatola nera resta, invisibile (servizio, script, regola init, regole SELinux, partizione `chuwi-log`), ma senza riquadro Segnalibro: il frammento non porta `ScatolaNeraSegnalibro`, l'overlay del riquadro e il permesso del microfono (nessun WAV dell'app; lo script cerca le righe `ChuwiSegnalibro` nel logcat e senza l'app non ne arrivano, quindi nessuna cartella `segnalibro-N`). Nella **consegna** il componente non c'e' affatto.

## Accensione
- Variabile di prodotto `CHUWI_SCATOLA_NERA` (frammento-prodotto.mk): **predefinita 1** nelle build di sviluppo
  (userdebug/eng). Con 1 la proprieta' di build `ro.vendor.chuwi.scatola_nera=1` e nell'immagine entrano servizio,
  app del segnalibro, overlay, permesso del microfono, `tinycap`/`tinymix`/`tinypcminfo`. Con `CHUWI_SCATOLA_NERA=0`
  (`CHUWI_SCATOLA_NERA=0 script/compila.sh ...`) la proprieta' e' 0 e non entra nulla. Nelle build `user` non entra mai
  nulla (il servizio gira nel dominio `su`, che li' non c'e').
- Riga di comando del kernel: `chuwi.scatola_nera=0` la spegne anche in un'immagine che la ha (il servizio parte ed
  esce subito; con `script/scrivi-chiavetta.sh`/`live/crea-immagine-live.sh` si passa con `--cmdline`).
- Il servizio e' `chuwi_nera` (`init.scatola-nera.rc`), parte in `on init` come la diagnosi, cosi' il kernel e il logcat
  si registrano dall'inizio. Dominio `su` (permissive, solo userdebug/eng): come la diagnosi non ha regole SELinux sue,
  salvo l'etichetta dei file (`sepolicy/`).
- Con `chuwi.diagnosi=1` insieme: la partizione la monta la diagnosi e la scatola nera usa lo stesso punto di montaggio
  (un secondo montaggio con un altro contesto SELinux fallirebbe). Le cartelle `avvio-*` sono della scatola nera,
  quelle `AAAAMMGG-HHMMSS-<id>` della diagnosi.

## Segnalibro
Un riquadro "Segnalibro" nelle impostazioni rapide (app `ScatolaNeraSegnalibro`, `SegnalibroTile`): e' fra quelli visibili
per predefinito (overlay `overlay-qs/`, che aggiunge `custom(...)` alle due liste di riquadri di SystemUI; vale finche'
l'utente non ha scelto i propri riquadri, quindi sempre sulla live) e comunque fra quelli aggiungibili dalla matita.
L'app compare anche fra le app come "Segnalibro" (ripiego). Al tocco si apre `SegnalibroActivity` (visibile:
un servizio in secondo piano riceverebbe dal microfono solo silenzio):
1. scrive nel logcat `SEGNALIBRO <N> INIZIO` (etichetta `ChuwiSegnalibro`; N progressivo): la scatola nera lo vede, scrive
   un marcatore anche in `kmsg` e crea `segnalibro-N/`;
2. avviso "Segnalibro N: parla ora (1/3)" e 10 s con `AudioRecord` (sorgente MIC, 48 kHz, stereo se l'HAL lo accetta,
   altrimenti mono: si registra quello che si e' aperto) in un WAV; l'app scrive `SEGNALIBRO N STAT ...` con picco, RMS,
   campioni saturati, salti bruschi (crepitii), blocchi vuoti;
3. avviso "parla ora (2/3)" e altri 10 s come fanno i browser nelle chiamate: `AudioManager` in `MODE_IN_COMMUNICATION`
   (ripristinato dopo) e sorgente `VOICE_COMMUNICATION`, che fa agganciare da Android gli effetti di elaborazione della
   voce che l'immagine eventualmente ha; secondo WAV, righe `MODOCOM`, `APPCOM`, `STATCOM` (stessi contenuti di `STAT`, piu'
   la sorgente). Serve a distinguere un guasto dell'HAL da uno dell'elaborazione della voce: se `app-hal.wav` e' pulito e
   `app-comunicazione.wav` no, il difetto e' nella catena degli effetti;
4. `SEGNALIBRO N FASE2 file=<WAV> comunicazione=<WAV>`: avviso "parla ora (3/3)"; il servizio registra 10 s direttamente dal
   dispositivo con `tinycap` (primo dispositivo di ingresso ALSA, di solito scheda 0 dispositivo 0; 48000 Hz, 2 canali, 16 bit,
   come la prova fatta da Debian), copia i WAV dell'app e fa una fotografia completa.
In `segnalibro-N/`: `app-hal.wav` (via HAL, sorgente MIC), `app-comunicazione.wav` (via HAL, sorgente comunicazione vocale),
`diretto.wav` (diretto, `tinycap`), `fotografia.txt` (come la periodica ma
completa: `dumpsys wifi`, `audio_flinger`, `audio_policy` interi, scansioni Wi-Fi in memoria), `dmesg-recente.txt`,
`logcat-audio-recente.txt`, `durante-app.txt` (stato dei flussi ALSA a 5 s e a 16 s dall'inizio, cioe' durante le due
registrazioni dell'app: formato e frequenza aperti dall'HAL),
`marcatori.txt` (le righe dell'app), `nota.txt` e `tinycap.txt` (tentativi e errori: se il dispositivo e' occupato si riprova
fino a 4 volte e si annota, senza bloccarsi).

Il passaggio app -> servizio e' un semplice marcatore nel logcat letto dal servizio (nessuna regola SELinux in piu'). Il
permesso del microfono lo da' `default-permissions-org.chuwiandroid.scatolanera.xml`.

## Lettura da Debian
Con la chiavetta collegata, sotto Debian sul tablet: `script/leggi-scatola-nera.sh` (`--help`). Trova `chuwi-log` per nome GPT
solo su dischi rimovibili o USB, la monta in sola lettura, copia in `log/scatola-nera-<data>/` del progetto e, se il server
risponde, in `/media/CHUWI-ANDROID/log/scatola-nera-<data>/`, smonta e stampa un sommario; per ogni avvio crea
`kmsg-datato.log` (righe del kernel con data e ora). Ultima riga `SCATOLA NERA: SI/NO`.

## Prova
`script/prove/prova-scatola-nera.sh` (server, in background, circa 10 minuti, ultima riga `PROVA SCATOLA NERA: SI/NO`): QEMU con la chiavetta virtuale e il tono iniettato; A = accesa (fotografie, riquadro, tre WAV: il tono nei due `app-hal` e `diretto`, `app-comunicazione` presente e valido, potatura, nessun nuovo rifiuto SELinux rispetto a B), B = spenta da riga di comando. E = Wi-Fi simulato (`mac80211_hwsim`, punto d'accesso aperto): si provocano una disconnessione locale e una dall'AP e si cerca nella partizione la riga `EVENTO` con il motivo e la riga `STATO` al risveglio (`--solo E`, circa 8 minuti). Le parti C (filtro delle ripetizioni, con ogni awk disponibile), D (potatura a meta' tetto) e F (cronaca Wi-Fi con un `iw` finto) non usano la VM: `--solo C`, `--solo D`, `--solo F`, pochi secondi. Il riquadro si tocca con `input tap` a pannello aperto: `cmd statusbar click-tile` non arriva al servizio (SystemUI scarta i tocchi senza gesto). In QEMU `tinycap` registra piu' di 10 s di audio perche' l'ingresso virtuale scorre piu' in fretta del tempo reale: sul tablet sono 10 s.

## Limiti
- Solo build di sviluppo (dominio `su`).
- Il WAV dell'app passa dalla cartella dei dati dell'app (letta dal servizio come root): se l'app e' disinstallata il WAV manca.
- L'orologio di Android puo' saltare (NTP): le righe `chuwi-nera: ORA` in `kmsg` e l'anno nel logcat lo rendono visibile.
- Il riquadro e' visibile per predefinito solo finche' `sysui_qs_tiles` non e' stato scritto (nuova installazione / live).
