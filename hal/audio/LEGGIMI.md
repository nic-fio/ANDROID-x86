# hal/audio/ - binario 3-C: altoparlanti (3.3-a) e microfono incorporato (binario M)

Primo passo dell'audio: far nascere la scheda audio del tablet e fare in modo che il suono dell'uscita analogica
(scheda 0, dispositivo 0) si senta. Poi il microfono incorporato (sezione "Microfono" in fondo). Cuffie (uscita),
scelta automatica della scheda: resto della 3.3.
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
e rilegge il valore. Non tocca IEC958 ne' i mixaggi del microfono verso le uscite ("Mic Playback ...": sarebbe un
rientro). I comandi d'ingresso (registrazione) sono nella sezione "Microfono". Se un controllo non esiste lo salta:
nessun nome di modello. I livelli (`LIVELLO_*` in cima al sorgente) si possono
ritoccare dopo la prova sul tablet. `--una-volta` applica alle schede presenti ed esce (stampa anche su stdout).

Esito: i messaggi vanno a logcat, ma nei primi secondi di avvio logd perde i messaggi dei servizi (provato: il
servizio gira a 3,6 s e logcat non ne ha traccia). L'esito vero sta quindi nella proprieta' di sola lettura per la
shell `vendor.chuwi.audio.volumi`: `<scheda>:<scritti>/<confermati>` per ogni scheda, separate da spazio (per esempio
`0:2/2`: due comandi scritti e due confermati dalla rilettura). La prova legge quella; i comandi d'ingresso
hanno la loro proprieta' `vendor.chuwi.audio.ingresso`, stesso formato. (Si era provato `stdio_to_kmsg`:
le build debuggable scrivono su `/dev/kmsg_debug`, di cui il vendor non puo' nemmeno citare l'etichetta, tipo non
pubblico: scartato.)

SELinux (`sepolicy/`): dominio `chuwi_audio_volumi`, solo `audio_device` (dir: lettura e watch; nodi: rw + ioctl),
`device:dir` (lettura e watch, per aspettare la nascita di `/dev/snd`) e la scrittura della propria proprieta'
(`vendor_chuwi_audio_prop`, `vendor_public_prop`). Niente permissive, niente domini larghi.

## Scheda 0 = uscita analogica: `snd-pcsp` in blocklist

Sulle macchine con il cicalino del PC il modulo `snd-pcsp` registra una scheda "PC-Speaker" e, caricato prima della
scheda HDA, prendeva il numero 0 (provato in QEMU: pcsp scheda 0, HDA scheda 1, e l'HAL suonava sul cicalino). Android
non lo usa: `device/moduli/blocklist.txt` ora lo esclude (come `snd-aloop` e `pcspkr`), cosi' la prima scheda reale e'
la 0. La selezione automatica della scheda (non piu' 0/0 fisso) e' ora dell'HAL (patch 0005, vedi "Configurazione audio").

## Configurazione audio

`frammento-prodotto.mk` eredita `device/audio-stub.mk` (HAL AIDL di AOSP con modulo `primary` su ALSA,
policy, audio Bluetooth): resta definita in un solo posto. L'esistenza del frammento spegne l'inclusione diretta di
quel file nel prodotto principale (test `chuwi-ha-frammento audio`), quindi non ci sono copie doppie.
Scheda e dispositivo ALSA non sono piu' fissi a 0/0: li sceglie l'HAL all'avvio (patch `patch-aosp/audio/0005`, lavoro
R-D4, AUD-02). La policy resta unica e fissa (sovrainsieme: Speaker + Built-In Mic, XML invariato); l'HAL legge
`/proc/asound`, sceglie la scheda interna analogica (HDA/SOF con un PCM di riproduzione che non e' HDMI/DP; mai USB,
Loopback, cicalino, Dummy), per la cattura il primo PCM di cattura della stessa scheda, e se la scheda non ha cattura
toglie dal modulo `primary` il microfono interno. Nessun candidato: 0/0 come prima, policy intatta, avviso nel registro
(`logcat -s AHAL_AlsaSelection`). Esito nella proprieta' `vendor.chuwi.audio.scheda` = `<scheda>:<dev riproduzione>:<dev
cattura>[:ripiego]` (`-1` = nessuna cattura; la legge anche la Diagnostica). L'indirizzo `CARD_x_DEV_y` resta prioritario.

## Prova

`prova-audio.sh` (sul server): QEMU con `intel-hda` + `hda-output` registrato su wav (`-audiodev wav`), app
`ProvaAudio` (AudioTrack, 440 Hz, 4 s) che passa da audioserver e HAL, misura del wav (non silenzio, 440 Hz),
nessun `Cannot probe codecs`, tutti i driver dei codec caricati, servizio dei volumi, 0 rifiuti SELinux.
`prova-audio.sh --compila` costruisce l'app (non e' nell'immagine). Ultima riga `AUDIO: SI/NO (motivo)`.
`prova-scelta-scheda.sh` ripete `prova-audio.sh` con schede virtuali diverse (base, senza cattura, analogica come scheda 1
con `snd_hda_intel.index=1`, scheda USB davanti, due HDA) e controlla la scelta pubblicata, il microfono nella policy e
il tono sulla scheda scelta; ultima riga `SCELTA SCHEDA: SI/NO (scenari falliti)`. Le varianti di `prova-audio.sh` si
danno con `PROVA_AUDIO_DISPOSITIVI`, `PROVA_AUDIO_SCHEDA`, `PROVA_AUDIO_ATTESO`, `PROVA_AUDIO_MIC`.

## Microfono (binario M)

Sul Chuwi il microfono incorporato e' analogico, sul codec Realtek (pin fisso "Internal Mic", scheda 0 dispositivo 0
in ingresso); il microfono delle cuffie e' un secondo pin (jack con rilevamento). Non registrava per due cause,
trovate in QEMU con una scheda HDA virtuale (intel-hda + hda-duplex, stessa famiglia di controller):

1. **Profilo d'ingresso della policy** (la causa per cui `AudioRecord` si bloccava): l'HAL AIDL apre la scheda ALSA
   con esattamente il formato del flusso (tinyalsa, nessuna conversione) e l'ingresso dei codec HDA e' solo
   stereo (`channels 2..2`, e a 8000-32000 Hz non sempre c'e' un modo hardware). La policy di cuttlefish dichiara
   per `primary input` anche mono e 8000-32000 Hz: l'app che chiede mono apriva un flusso mono, `proxy_open()`
   falliva (`cannot set hw params: Invalid argument`, `openProxyForAttachedDevice: failed to open device`), il flusso
   restava in ERROR e ogni `read()` dell'app si bloccava per sempre (`AudioFlinger: read failed: framesRead=-38` a
   raffica). Correzione: `device/primary_audio_policy_configuration.xml` (copia di quello di cuttlefish, installata
   da `audio-stub.mk` al suo posto) con gli ingressi (`primary input`, `mmap_no_irq_in`) solo stereo e 44100/48000 Hz:
   la policy apre l'ingresso in stereo e AudioFlinger converte canali e frequenza per l'app. E' generico: stereo a
   44100/48000 Hz lo fa ogni codec HDA (e `snd_hda_codec_generic` e' il driver di tutti). Il resto del file
   (uscite, telefonia, ...) non cambia.
2. **Comandi di registrazione muti**: l'HDA parte con `Capture Switch` spento e `Capture Volume` al minimo
   (nel dump del codec `Amp-In vals: [0x80 0x80]`, bit 7 = muto), e i potenziamenti del microfono a zero. Anche con
   il flusso aperto il suono sarebbe silenzio. Il servizio `chuwi-audio-volumi` ora imposta, per nome e tipo:
   `[<x>] Capture Switch` -> acceso; `[<x>] Capture Volume` -> 75% (`LIVELLO_REGISTRAZIONE`);
   `<x Mic> Boost Volume` ("Internal Mic Boost", "Mic Boost", ...) -> 0% (`LIVELLO_MIC_BOOST`: sul Chuwi,
   microfono digitale del Realtek, +20 dB saturavano e davano solo crepitii; prova del 2026-12-04); un selettore `Input Source` / `Capture Source`, se c'e', sulla voce
   "Internal Mic" (altrimenti la prima che contiene "Mic"). Non tocca `Mic Playback ...`. Esito per scheda nella
   proprieta' `vendor.chuwi.audio.ingresso` (`<scheda>:<scritti>/<confermati>`). Nessuna regola SELinux nuova
   (stessi nodi `/dev/snd/controlC*` e stessa proprieta').

Microfono delle cuffie: il passaggio dal microfono incorporato a quello del jack lo fa il kernel (modo
"auto-mic" del driver HDA generico: quando il pin esterno rileva l'inserimento commuta il selettore da solo, per
questo sul Chuwi non c'e' nessun "Input Source" fra i comandi); il servizio non segue il jack. **Non fatto**,
dichiarato: la policy audio di AOSP non ha dispositivi `Headset`/`Wired headset mic` (ne' le cuffie in uscita:
manca anche il passaggio dell'uscita agli auricolari, parte del resto della 3.3), quindi Android continua a
presentare "Built-In Mic" come ingresso anche a cuffie inserite, e il suono che arriva e' quello del pin che
il kernel ha scelto. I livelli (75% / 66%) si ritoccano dopo la prova sul tablet.

Prova: `script/prove/prova-microfono.sh` (sul server; `--compila` costruisce l'app `ProvaMicrofono`, `--stato`,
`--help`). QEMU con `intel-hda` + `hda-duplex`; l'ingresso lo da' il backend `alsa` di QEMU puntato, con
`ALSA_CONFIG_PATH` solo per quel processo, a un PCM `file` di libasound il cui `infile` e' un raw con un tono di
882 Hz (sull'host non c'e' nessuna scheda; il backend `wav` di QEMU e' solo in uscita). L'app registra 5 s con
`AudioRecord` (sorgente MIC, mono, 48000 Hz: passa da audioserver, audio policy, HAL e ALSA come ogni app) e scrive i campioni;
la prova controlla scheda e `Capture Switch` nel dump del codec, esito del servizio, microfono incorporato nella
policy, dispositivo scelto, assenza di rifiuti SELinux e che il file contenga il tono (non silenzio, frequenza
corretta, segnale su almeno il 60% delle finestre). Ultima riga `MICROFONO: SI/NO (motivo)`.

Prova con voce vera (binario M4): `script/prove/prova-microfono-voce.sh` (`--help`, `--stato`; ultima riga
`MICROFONO VOCE: SI/NO (motivo)`). Una frase parlata (sintetizzata con il filtro `flite` di ffmpeg, piu' rumore di fondo) viene
suonata in tempo reale da ffmpeg sulla scheda ALSA virtuale `Loopback` del server (modulo `snd-aloop`, lo script lo carica con
sudo se manca) e QEMU la registra da li': il tempo reale e' indispensabile, con un file letto a tutta velocita'
(`prova-microfono.sh`) il mixer di QEMU scarta pezzi e la voce esce a brandelli anche con `tinycap`, quindi per un tono va
bene e per il parlato no. Dentro Android `ProvaMicrofono` registra 10 s con sorgente MIC e con sorgente VOICE_COMMUNICATION in
`MODE_IN_COMMUNICATION` (parametri dell'`am start` descritti nella sua intestazione), piu' un controllo diretto con `tinycap`.
`script/prove/misura-voce.py` confronta l'inviluppo di ogni registrazione con l'originale (correlazione, finestre di parlato
perse, cali) e la prova stampa anche gli effetti agganciati alla sessione (dump di audio_policy). Gli effetti software di AOSP
(cancellazione d'eco, soppressione del rumore) sono tolti dall'immagine da `device/audio_effects_config.xml`.

## Cuffie USB-C e jack (R-A11)

- **USB**: `device/audio_policy_configuration.xml` include anche `usb_audio_policy_configuration.xml` di AOSP (copiato da
  `audio-stub.mk`): l'HAL AIDL (`main.cpp`) istanzia un modulo per ogni `<module>` letto da `AudioPolicyConfigXmlConverter`, quindi
  nasce `IModule/usb` (`ModuleUsb`); il VINTF dell'APEX lo lascia commentato, lo dichiara `manifest/usb.xml`. Il flag aconfig
  `wait_for_alsa_scan_results_if_has_audio_interface` (`device/release`) fa aspettare a UsbAlsaManager la scheda ALSA, che nasce dopo il
  dispositivo USB (snd-usb-audio si carica a richiesta). I profili li legge dalla scheda al collegamento (formati a
  24 bit e frequenze diverse da 48 kHz inclusi); `UsbAlsaManager` di system_server notifica il dispositivo ad AudioService, che lo
  collega alla policy. La scelta della scheda interna (AUD-02) esclude le schede USB. Tasti del telecomando: HID consumer control,
  `usbhid`/`hid-generic` sono nel kernel e `Generic.kl` li mappa. Prova: `prova-usb.sh` (`AUDIO USB: SI/NO`).
- **Jack**: la policy `primary` ha `Wired Headset`, `Wired Headphones` e `Wired Headset Mic` (esterni); l'overlay di sistema
  imposta `config_useDevInputEventForAudioJack=true`, cosi' `WiredAccessoryManager` segue gli eventi input `SW_HEADPHONE_INSERT` /
  `SW_MICROPHONE_INSERT` del driver HDA generico e collega/scollega i dispositivi (patch `0006`: ModulePrimary accetta i dispositivi esterni analogici); il passaggio fisico dell'uscita e del microfono
  resta del kernel (auto-mute, auto-mic), sulla stessa scheda scelta dall'HAL. Prova simulata: `prova-jack.sh` (uinput,
  `JACK SIMULATO: SI/NO`); il rilevamento vero e' da provare sul tablet.

## File

| File | Che cosa |
|---|---|
| `audio_volumi.c`, `Android.bp`, `chuwi-audio-volumi.rc` | servizio dei volumi e sua regola init |
| `sepolicy/` | dominio, etichetta del binario e proprieta' `vendor.chuwi.audio.*` |
| `frammento-prodotto.mk` | eredita l'audio di partenza, aggiunge il servizio |
| `prova-audio.sh`, `prova/app/` | prova in QEMU e app che suona il tono |
| `prova/microfono/`, `../../script/prove/prova-microfono.sh` | app che registra 5 s e prova in QEMU del microfono |
| `../../script/prove/prova-microfono-voce.sh`, `../../script/prove/misura-voce.py` | prova in QEMU del microfono con voce vera e misura dell'inviluppo |
| `../../device/audio_effects_config.xml` | effetti audio di AOSP senza cancellazione d'eco ne' soppressione del rumore |
| `prova-usb.sh`, `prova-jack.sh`, `prova/jack/switch_uinput.c` | prove in QEMU: scheda USB a caldo; jack simulato con uinput |
| `../../device/primary_audio_policy_configuration.xml` | modulo `primary` della policy con ingressi solo stereo |
