# hal/audio/ - binario 3-C, passo 3.3-a: altoparlanti

Primo passo dell'audio: far nascere la scheda audio del tablet e fare in modo che il suono dell'uscita analogica
(scheda 0, dispositivo 0) si senta. Cuffie, microfono, scelta automatica della scheda: resto della 3.3.
La cartella viene copiata sul server in `aosp/vendor/chuwiandroid/audio/` (`script/sincronizza.sh`); il device
principale raccoglie da solo `frammento-prodotto.mk` e `sepolicy/`.

## Causa del "Cannot probe codecs"

Il kernel (7.3) ha tutto l'audio HDA come moduli. Durante il coldboot ueventd carica `snd-hda-intel` per l'alias PCI
del controller (`0000:00:1f.3`, visto nel registro come `bound 0000:00:02.0 (ops intel_audio_component_bind_ops)`);
il probe parte subito, trova il codec sul bus e cerca il driver (`sound/hda/common/bind.c`: `request_module`
`snd-hda-codec-id:...`, poi il generico), ma Android non sa chiamare modprobe da solo
(`CONFIG_STATIC_USERMODEHELPER_PATH` vuoto) e i driver dei codec non sono ancora caricati: `snd_hda_intel:
Cannot probe codecs, giving up` a 8,7 s, e la scheda non nasce. Ueventd carica poi `snd-hda-codec-alc269` ecc. a
21 s (quando arriva l'uevent del codec, che nel frattempo e' rimasto senza driver): troppo tardi. Stesso meccanismo gia'
risolto per il Wi-Fi.

## Soluzione scelta: softdep, non driver dentro il kernel

`kernel/prepara-per-aosp.sh` scrive nel `.modinfo` di `snd_hda_intel` (e di `snd_soc_hdac_hda`, la stessa cosa per
i driver ASoC) una riga `softdep ... pre:` con TUTTI i moduli `snd_hda_codec_*` presenti (elenco ricavato dai moduli,
non dal modello: Realtek, Conexant, IDT, Cirrus, VIA, HDMI, generico, ...). Ueventd/libmodprobe li carica prima del
controller, quindi al probe tutti i driver dei codec sono registrati.
- Perche' non built-in: richiederebbe di cambiare configurazione e ricompilare il kernel, e di rendere fissi decine
  di driver (e le loro dipendenze: `snd_hda_codec`, `snd_hda_core`, i915 audio component...) solo per far vincere una
  gara; con il softdep il kernel resta quello, la correzione e' generica e si applica a ogni macchina con
  controller HDA. Il costo e' qualche decina di moduli piccoli in memoria (anche quelli di codec assenti).
- `prova_depmod` (stesso script) controlla che le righe siano accettate da libmodprobe, che non ci siano cicli
  e che i codec stiano tutti nel softdep di `snd_hda_intel`.

## Volumi: `chuwi-audio-volumi`

Servizio C (`audio_volumi.c`, solo libc e liblog), classe `hal` ma `disabled` e avviato da `on property:logd.ready=true`
(prima i messaggi di registro dei servizi si perdono), utente `system`, gruppo `audio`. Parla con
`/dev/snd/controlC<n>` via ioctl `SNDRV_CTL_IOCTL_ELEM_*`. Per ogni scheda presente (e per ogni nuova scheda, via
inotify su `/dev/snd`: probe HDA differito, USB a caldo) imposta, per nome e tipo:
- `<radice> Playback Switch` -> acceso;
- `<radice> Playback Volume` -> 100% per Master, Master Mono, PCM; 90% per Speaker, Headphone, Front, Line Out,
  Bass Speaker (percentuale della scala del controllo, uguale su tutti i canali);
e rilegge il valore. Non tocca registrazione (Mic, Capture, Line...) ne' IEC958 ne' i mixaggi del microfono. Se un
controllo non esiste lo salta: nessun nome di modello. I livelli (`LIVELLO_*` in cima al sorgente) si possono
ritoccare dopo la prova sul tablet. `--una-volta` applica alle schede presenti ed esce (stampa anche su stdout).

Esito: i messaggi vanno a logcat, ma nei primi secondi di avvio logd perde i messaggi dei servizi (provato: il
servizio gira a 3,6 s e logcat non ne ha traccia). L'esito vero sta quindi nella proprieta' di sola lettura per la
shell `vendor.chuwi.audio.volumi`: `<scheda>:<scritti>/<confermati>` per ogni scheda, separate da spazio (per esempio
`0:2/2`: due comandi scritti e due confermati dalla rilettura). La prova legge quella. (Si era provato `stdio_to_kmsg`:
le build debuggable scrivono su `/dev/kmsg_debug`, di cui il vendor non puo' nemmeno citare l'etichetta, tipo non
pubblico: scartato.)

SELinux (`sepolicy/`): dominio `chuwi_audio_volumi`, solo `audio_device` (dir: lettura e watch; nodi: rw + ioctl),
`device:dir` (lettura e watch, per aspettare la nascita di `/dev/snd`) e la scrittura della propria proprieta'
(`vendor_chuwi_audio_prop`, `vendor_public_prop`). Niente permissive, niente domini larghi.

## Scheda 0 = uscita analogica: `snd-pcsp` in blocklist

Sulle macchine con il cicalino del PC il modulo `snd-pcsp` registra una scheda "PC-Speaker" e, caricato prima della
scheda HDA, prendeva il numero 0 (provato in QEMU: pcsp scheda 0, HDA scheda 1, e l'HAL suonava sul cicalino). Android
non lo usa: `device/moduli/blocklist.txt` ora lo esclude (come `snd-aloop` e `pcspkr`), cosi' la prima scheda reale e'
la 0. Resta il limite dichiarato: scheda 0 dispositivo 0 per scelta (la selezione automatica e' del resto della 3.3).

## Configurazione audio

`frammento-prodotto.mk` eredita `device/audio-stub.mk` (HAL AIDL di AOSP con modulo `primary` su ALSA,
policy, audio Bluetooth): resta definita in un solo posto. L'esistenza del frammento spegne l'inclusione diretta di
quel file nel prodotto principale (test `chuwi-ha-frammento audio`), quindi non ci sono copie doppie.
Uscita: scheda 0 dispositivo 0 (indirizzo del dispositivo diverso da `CARD_x_DEV_y`); limite dichiarato, la scelta
automatica e' del resto della 3.3.

## Prova

`prova-audio.sh` (sul server): QEMU con `intel-hda` + `hda-output` registrato su wav (`-audiodev wav`), app
`ProvaAudio` (AudioTrack, 440 Hz, 4 s) che passa da audioserver e HAL, misura del wav (non silenzio, 440 Hz),
nessun `Cannot probe codecs`, tutti i driver dei codec caricati, servizio dei volumi, 0 rifiuti SELinux.
`prova-audio.sh --compila` costruisce l'app (non e' nell'immagine). Ultima riga `AUDIO: SI/NO (motivo)`.

## File

| File | Che cosa |
|---|---|
| `audio_volumi.c`, `Android.bp`, `chuwi-audio-volumi.rc` | servizio dei volumi e sua regola init |
| `sepolicy/` | dominio, etichetta del binario e proprieta' `vendor.chuwi.audio.*` |
| `frammento-prodotto.mk` | eredita l'audio di partenza, aggiunge il servizio |
| `prova-audio.sh`, `prova/app/` | prova in QEMU e app che suona il tono |
