# Pagina di prova delle fotocamere (binario 5-E, gate 5.5)

Una pagina web sola, senza librerie e senza rete esterna, per provare dal browser (Firefox, il browser dell'immagine) come si useranno
le fotocamere: è il modo in cui verranno usate davvero.

## Che cosa fa la pagina (`pagina.html`)
- Elenca le fotocamere e il microfono; per ognuna mostra l'anteprima con la **risoluzione ottenuta** e i **fotogrammi al secondo misurati**.
- Permette di scegliere la risoluzione, **scattare una foto**, **registrare 10 secondi di video con audio**; foto e video si
  vedono nella pagina, si scaricano e vengono inviati al server di prova. Un indicatore mostra il livello del microfono.
- **Videochiamata locale**: la pagina chiama se stessa (due collegamenti WebRTC nella stessa pagina) per N minuti e misura fps,
  fotogrammi persi, bitrate, jitter, pacchetti persi, ogni 10 secondi e in media.
- **Prova completa**: fa tutto da sola, fotocamera dopo fotocamera, e finisce con un riquadro verde (SI) o rosso (NO) con i motivi.
- Esito SI solo se, per ogni fotocamera, c'è un'anteprima con fotogrammi, una foto non nera e una registrazione leggibile
  arrivata al server, e la videochiamata ha retto (connessa, durata intera, nessuna pausa di 3 s o più, almeno l'80 % degli fps
  della fotocamera, meno del 5 % di pacchetti persi, audio arrivato). Il jitter alto è solo un avviso. La **qualità** (nitidezza,
  colori, fluidità, audio) la giudica l'utente guardando foto e video.

## Come si usa
- Sul tablet (da lanciare sul server): `script/prove/pagina-fotocamera/pagina-fotocamera.sh [--indirizzo IP | --seriale S]`
  Poi sul tablet: "Trova le fotocamere", consentire fotocamera e microfono, "Prova completa". Di serie la videochiamata dura 10 minuti
  (`--minuti`); `--ris-chiamata 1280x720` per provarla in HD. Ultima riga del registro: `PAGINA FOTOCAMERA: SI/NO (motivo)`;
  `--stato` per seguirla, `--help` per tutte le opzioni.
- In QEMU, con la webcam finta di `prova-webcam.sh`: `script/prove/prova-pagina-fotocamera-qemu.sh [--prodotti <cartella dei prodotti | live.img>]` (`PAGINA FOTOCAMERA QEMU: SI/NO`;
  videochiamata di 1 minuto). Con `pagina-fotocamera.sh --automatico --seriale ...` per una VM già accesa con una fotocamera.
- Su un browser desktop (Debian, serve una webcam o si vede il messaggio "nessuna fotocamera"): `pagina-fotocamera.sh --solo-server`
  e aprire l'indirizzo stampato (sempre `http://localhost`: la fotocamera funziona solo in contesto sicuro).
- Parametri della pagina (URL): vedere il commento in testa a `pagina.html` (`auto`, `sec`, `chiamata`, `ris`, `mic`, `fpsmin`...).

## Uso sul tablet vero (passi per l'utente)
1. Il tablet è acceso con la nostra immagine, sulla stessa rete del server (192.168.0.2), con il debug via adb in rete attivo.
2. Sul server (`ssh 192.168.0.2`, utente `nicfio`) si lancia: `script/prove/pagina-fotocamera/pagina-fotocamera.sh --indirizzo <IP del tablet>`
   (senza altro, la videochiamata dura 10 minuti). Lo script serve la pagina dal server, collega il tablet con `adb reverse`,
   dà i permessi di fotocamera e microfono e apre Firefox sul tablet all'indirizzo `http://localhost`: non serve scrivere nulla.
3. Sul tablet, nella pagina: "Trova le fotocamere", poi "Prova completa". Se Firefox chiede il permesso per fotocamera e microfono, consentire.
4. Guardare le anteprime e, a fine prova, foto e video nella pagina: la qualità (nitidezza, colori, fluidità, audio) la giudica l'utente.
   Parlare davanti al microfono durante la registrazione: l'indicatore del livello deve muoversi.
5. L'esito (`PAGINA FOTOCAMERA: SI/NO`) e i dati restano sul server in `/media/CHUWI-ANDROID/log/pagina-fotocamera-<data>/`.

## File
- `pagina.html` — la pagina. `server.py` — server locale (127.0.0.1) che serve la pagina e riceve foto, video, registro.
- `pagina-fotocamera.sh` — trova il dispositivo, avvia il server, `adb reverse`, apre Firefox, aspetta, raccoglie, riepiloga.
- `riepilogo.py` — legge `riepilogo.json` e controlla che i file siano arrivati e si leggano (ffprobe, se c'è).
- Dati di ogni prova: `/media/CHUWI-ANDROID/log/pagina-fotocamera-<data>/` (`pagina.log`, `riepilogo.json`, `riepilogo.txt`, foto, video, `logcat.txt`).

## Limiti
- Nella prova in QEMU il microfono è una scheda virtuale silenziosa (picco -120 dB, avviso atteso): il percorso audio c'è, ma la voce si prova solo sul tablet.
- In QEMU la webcam finta manda sempre lo stesso fotogramma: la prova dice che il percorso (camera HAL, cameraserver, Firefox,
  WebRTC) regge, non com'è la qualità vera. La qualità e la sospensione si provano sul tablet.
- La videochiamata è in loopback: non prova la rete, solo codifica, decodifica e stabilità sotto carico.
- Il permesso di Android si dà con `pm grant`; sul tablet Firefox può chiedere comunque il permesso per localhost.
- In QEMU (`--automatico`) la prova scrive `user.js` nel profilo di Firefox (`../firefox-comune.sh`): `media.navigator.permission.disabled`,
  `permissions.default.camera/microphone = 1` (senza, Firefox da' una fotocamera anonima con id vuoto e la scelta per `deviceId`
  fallisce con OverconstrainedError) e autoplay libero; alla fine il profilo si rimette com'era.
