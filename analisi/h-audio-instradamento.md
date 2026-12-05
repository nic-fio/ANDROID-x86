# H — Instradamento audio: cuffie e microfono Bluetooth, e gestione avanzata di ingressi e uscite

Studio di fattibilità del 2026-12-05 (nessun codice toccato, nessuna build). Richiesta: quando cuffie e microfono Bluetooth sono collegati si usano loro (ascolto e microfono), e vedere se si può fare una gestione dell'audio molto più sofisticata di quella standard di Android.

Legenda dell'affidabilità:
- **VERIFICATO** = letto nei sorgenti AOSP (`android17-release`, sul server in `/media/CHUWI-ANDROID/aosp`) o misurato sul tablet; file e righe in fondo.
- **IPOTESI** = ragionamento o conoscenza generale, non confermato dai sorgenti di questo albero.

---

## 1. Risposte in breve (per chi non legge codice)

1. **Il microfono delle cuffie Bluetooth senza telefonia si può accendere.** Il profilo che lo porta si chiama HFP (viva voce). In AOSP è spento da una proprietà di prodotto e non richiede un telefono vero: il sistema stesso, all'avvio, prepara la gestione delle chiamate anche sui dispositivi che hanno solo il microfono, proprio per questo (commento nel codice di `system_server`). VERIFICATO.
2. **Ma accenderlo non basta.** Mancano tre pezzi nostri, oggi assenti: (a) due proprietà di prodotto, (b) le "porte SCO" nel HAL audio e nella policy audio (oggi ci sono solo A2DP e LE Audio), (c) qualcuno che apra il collegamento voce. Senza (b) l'audio di sistema non sa nemmeno che esiste un microfono Bluetooth: è la scoperta più importante di questo studio. VERIFICATO.
3. **Android da solo NON passa al microfono delle cuffie** quando si registra normalmente (browser, registratore): usa il microfono del tablet. Passa al microfono Bluetooth solo se un'app chiede esplicitamente la modalità "comunicazione" (come fanno le app di videochiamata). VERIFICATO nel codice della policy audio.
4. **Limite fisico da non dimenticare (IPOTESI, conoscenza generale):** con il Bluetooth classico, ascolto in alta qualità (A2DP) e microfono (HFP) non si hanno insieme. Quando si apre il microfono le cuffie passano a un canale voce mono di qualità telefonica (8 o 16 kHz) anche per l'ascolto. È una proprietà del Bluetooth, non di Android: vale anche su un Pixel.
5. **LE Audio (che permetterebbe ascolto di qualità e microfono insieme) è impossibile con il controller del Chuwi: misurato.** L'Intel AX201 non dichiara nessuna funzione "isocrona" (quelle che servono a LE Audio). Lo stack Bluetooth di Android in questo caso rinuncia a avviare LE Audio. Servirebbe un adattatore USB Bluetooth più recente (IPOTESI: uno con Bluetooth 5.2 completo e supporto LE Audio dichiarato).
6. **Una gestione audio molto più sofisticata di quella di Android è possibile**, a livelli di costo crescente. Le API ci sono tutte, ma molte (instradamento per categoria, per app, mixer a regole) sono riservate ad app di sistema con un permesso privilegiato. Poiché il sistema è nostro, possiamo dare quel permesso a una nostra app: tecnicamente è un'app firmata come il sistema, non una modifica ad AOSP. VERIFICATO.
7. **Raccomandazione:** per il gate 3.2 fare il minimo che rende il microfono Bluetooth funzionante in modalità "comunicazione" e documentare il limite del punto 4. Come fase successiva proporre un piccolo servizio di sistema nostro (livello b), non il motore audio configurabile e non ancora l'app completa.

---

## 2. Microfono Bluetooth senza telefonia (HFP)

### 2.1 Cosa serve esattamente

| # | Elemento | Stato oggi | Cosa fare | Fonte |
|---|---|---|---|---|
| 1 | `bluetooth.profile.hfp.ag.enabled=true` | assente (default falso) | aggiungere in `hal/bluetooth/frammento-prodotto.mk` | VERIFICATO |
| 2 | `bluetooth.hfp.software_datapath.enabled=true` | assente | aggiungere: il controller AX201 è USB e non ha l'instradamento PCM verso un codec; senza questa proprietà lo stack usa il percorso "offload" (controller) | VERIFICATO (percorso) / IPOTESI (che l'offload non funzioni qui) |
| 3 | `bluetooth.sco.managed_by_audio=true` | assente | aggiungere: è il percorso moderno, con cui è `AudioService` a gestire il collegamento voce. Richiede anche la flag di rilascio `sco_managed_by_audio`, risultata ENABLED nei file di rilascio `cp2a` e `trunk_staging`; quale rilascio usa davvero `aosp_current` va confermato a runtime | VERIFICATO (proprietà e flag) / DA CONFERMARE (rilascio) |
| 4 | Porte SCO (uscita "BT SCO Headset", ingresso "BT SCO Headset Mic") nel **HAL audio**, modulo "bluetooth" | assenti | patch AOSP al HAL: il modulo Bluetooth del HAL AIDL restituisce l'interfaccia HFP solo se nella sua configurazione c'è una porta SCO; la configurazione interna ha solo A2DP, apparecchi acustici e LE | VERIFICATO |
| 5 | Le stesse porte SCO nella **policy audio** (`device/audio_policy_configuration.xml` e file collegati) | assenti: il file incluso, `bluetooth_with_le_audio_policy_configuration_7_0.xml`, non ha nessuna porta SCO. Le porte SCO di AOSP stanno solo nei file della policy "generica" con HAL primario | aggiungere porte, mix port e rotte SCO al modulo "bluetooth" | VERIFICATO |
| 6 | Telecom | già presente (`TelecomShim`) e avviato perché c'è il microfono | niente | VERIFICATO |
| 7 | `config_voice_capable` | non letto da nessuno nel codice HFP del Bluetooth (ricerca vuota nel modulo) | niente da fare | VERIFICATO (assenza di uso) |
| 8 | `HeadsetPhoneState` e telefonia | il costruttore pretende solo che `TelephonyManager` e `SubscriptionManager` esistano come oggetti; il framework li registra sempre, anche senza telefono | niente, ma è il punto da provare per primo (rischio 3.1) | VERIFICATO (oggetti) / IPOTESI (nessun errore a runtime) |
| 9 | Passaggio SCO nel HAL dell'HCI | il nostro HAL Bluetooth inoltra già i dati SCO e ISO nei due versi | niente | VERIFICATO |

Il percorso dei dati voce con il percorso "software": il Bluetooth stack apre il collegamento SCO e scambia il suono con il HAL Bluetooth audio, che lo offre ad `audioserver` come una sessione "HFP software" (mono, 8/16/32 kHz, pacchetti da 7,5 ms). VERIFICATO.

### 2.2 Telecom e `config_voice_capable`

- `system_server` avvia `TelecomLoaderService` se il dispositivo ha **microfono, telecom o telefonia**, e il commento nel codice dice che è per la logica HFP. Il nostro prodotto dichiara il microfono: quindi Telecom parte anche senza telefono. VERIFICATO.
- `BluetoothInCallService` (la parte del Bluetooth che parla con Telecom) è nel manifest con `enabled=false`; la accende `HeadsetService` quando parte il profilo HFP. Se non è ancora collegato, il codice HFP controlla il valore nullo e registra un errore invece di cadere. VERIFICATO.
- L'audio "virtuale" (SCO senza chiamata vera) è un caso previsto: `startScoUsingVirtualVoiceCall` è la chiamata che le app di comunicazione provocano con `setCommunicationDevice`. VERIFICATO.

### 2.3 Rischi

1. **Profilo HFP avviato senza telefonia.** Non ci sono errori attesi dal codice letto, ma solo una prova a runtime lo conferma (si prova in QEMU: il servizio Bluetooth parte e `dumpsys` mostra HFP; poi sul tablet con le cuffie vere). IPOTESI finché non provato.
2. **Patch al HAL e alla policy audio.** Sbagliare una porta o una rotta nella policy può bloccare `audioserver` all'avvio (già successo in passato, come ricorda il commento di `audio_policy_configuration.xml`): la prova `AUDIO: SI` deve restare verde.
3. **La qualità dell'ascolto crolla quando si apre il microfono** (punto 1.4). Non è un difetto da correggere ma va scelta una politica: quando aprire il canale voce. Vedi sezione 4.
4. **Pulsanti delle cuffie** (rispondi/riaggancia) e il toggle "Audio telefono" nelle Impostazioni compariranno anche senza telefono: effetto estetico, da guardare.
5. **L'adattatore AX201 ha già mostrato un blocco dopo il riavvio** (`error -71`, vedi `PIANO.md`): ogni test Bluetooth sul tablet va fatto da avvio freddo.
6. Il percorso "managed by audio" è nuovo in questa versione di Android (flag recenti, commenti `TODO(b/437953494)`): meno battuto del percorso vecchio. IPOTESI di maturità, non verificabile dai sorgenti.

### 2.4 Alternativa: LE Audio

- Nel codice LE Audio parte solo se il controller dichiara le funzioni isocrone (CIS centrale o periferica): altrimenti il client LE Audio si ferma con l'errore "Controller reports no ISO support". VERIFICATO nei sorgenti.
- **Misura sul Chuwi** (Debian, kernel 7.3.0, comando HCI "LE Read Local Supported Features" sull'AX201, HCI 5.2 revisione 0x30ca): risposta `FF 59 00 08 00 00 00 00`. I bit 28-31 (CIS centrale, CIS periferica, trasmettitore isocrono, ricevitore sincronizzato) sono tutti **zero**. Quindi con questo controller e questo firmware **LE Audio non è possibile**. MISURATO.
- Cosa servirebbe per LE Audio: un controller con quei bit (adattatore USB di nuova generazione, IPOTESI) e, lato software, le proprietà `bluetooth.profile.bap.unicast.client.enabled` e collegate (CSIP, VCP, ecc.): la policy audio ha già le porte "BLE Headset In/Out". Nella policy di default l'ingresso LE (`AUDIO_DEVICE_IN_BLUETOOTH_BLE`) precede il microfono incorporato, quindi con LE Audio il microfono delle cuffie verrebbe scelto da solo anche in uso normale. VERIFICATO (priorità) / IPOTESI (il resto).
- Dettaglio utile: il controller dichiara comunque "voce a banda larga" (mSBC) nelle impostazioni del kernel, quindi la voce HFP può essere a 16 kHz e non a 8 kHz. MISURATO (`btmgmt info`: `wide-band-speech`).

---

## 3. Come Android sceglie oggi ingresso e uscita

### 3.1 Il motore della policy

- La policy audio ha un "motore" che sceglie i dispositivi. Quello predefinito (`enginedefault`) è sempre presente; quello configurabile (`engineconfigurable`, basato sul Parameter Framework) va aggiunto a parte nel makefile di prodotto. Nel nostro prodotto non c'è: non ereditiamo `generic_system.mk`, che è dove AOSP lo aggiunge. Quindi **si usa il motore predefinito**. VERIFICATO (assenza nel nostro `.mk`); da confermare nel registro di `audioserver` a runtime.
- Il motore predefinito è codice C++ con regole scritte in fila, non dati: per cambiarle senza patch si usano solo le **preferenze** che Android espone (sotto).

### 3.2 Uscita (ascolto)

- Per la musica e i media vince **l'ultimo dispositivo rimovibile collegato** tra cuffie cablate e Bluetooth A2DP; se il collegamento voce SCO è attivo vince quello; altrimenti l'altoparlante. Quindi "cuffie Bluetooth collegate, si ascolta da loro" per l'uscita è **già garantito**. VERIFICATO.
- Esiste anche la regola "dispositivo preferito per la strategia" (sotto), che ha la precedenza se impostata.

### 3.3 Ingresso (microfono)

- Per registrazioni normali (sorgente "microfono"): prima l'ingresso A2DP (che qui non esiste), poi il microfono SCO **solo se la strategia di comunicazione è già instradata su SCO**, poi cuffie cablate, USB, LE, e come ultimo il microfono incorporato. Cioè: senza che qualcuno abbia già aperto il canale voce, il microfono Bluetooth **non** viene scelto. VERIFICATO.
- Per la sorgente "voce di comunicazione" (videochiamate, WebRTC) vale lo stesso schema: se la comunicazione è su SCO, si usa il microfono SCO. VERIFICATO.
- Durante una chiamata vera il motore forza quasi tutte le sorgenti su quella di comunicazione, per non spostare la voce. Qui non applicabile (niente telefonia). VERIFICATO.

### 3.4 Gli strumenti di controllo che Android già dà

| Strumento | Cosa fa | Chi può usarlo | Fonte |
|---|---|---|---|
| `AudioTrack.setPreferredDevice` / `AudioRecord.setPreferredDevice` | suggerisce il dispositivo per un singolo flusso della propria app | qualsiasi app (API pubblica; è un suggerimento) | VERIFICATO |
| `AudioManager.setCommunicationDevice` / `clearCommunicationDevice` / `getAvailableCommunicationDevices` | sceglie il dispositivo per la "comunicazione" (altoparlante, cuffie, SCO). **Con SCO apre il canale voce** | qualsiasi app (nel codice letto non c'è un controllo di permesso; Android registra l'uso come "API sconsigliata" nelle metriche) | VERIFICATO |
| `startBluetoothSco` / `startBluetoothScoVirtualCall` | modo vecchio per aprire il canale voce | app con `MODIFY_AUDIO_SETTINGS` (permesso normale) | VERIFICATO |
| `setPreferredDeviceForStrategy` / `setPreferredDevicesForStrategy` / `setDeviceAsNonDefaultForStrategy` | dispositivo preferito (o **più dispositivi insieme**) per una categoria (media, sveglia, comunicazione...) | solo app di sistema con `MODIFY_AUDIO_ROUTING` | VERIFICATO |
| `setPreferredDeviceForCapturePreset` / `clearPreferredDevicesForCapturePreset` | dispositivo di ingresso preferito per tipo di registrazione (microfono, voce, non elaborato...) | solo `MODIFY_AUDIO_ROUTING` | VERIFICATO |
| `AudioPolicy` + `AudioMix` + `AudioMixingRule` | miscelatori dinamici: regole per app (uid), per uso, per sessione; rotta verso un dispositivo o ripresa interna ("loopback") | solo `MODIFY_AUDIO_ROUTING` (classi `@SystemApi`) | VERIFICATO |
| `registerAudioDeviceCallback` | avvisa quando un dispositivo compare o sparisce | qualsiasi app | VERIFICATO (API pubblica nota; non ricercata riga per riga) |

I permessi: `MODIFY_AUDIO_ROUTING` è `signature|privileged|role` (cioè solo app firmate come il sistema, app privilegiate nell'elenco consentito, o app con un ruolo); `MODIFY_AUDIO_SETTINGS_PRIVILEGED` è `signature|privileged`; `MODIFY_AUDIO_SETTINGS` è un permesso normale. VERIFICATO.

Nota importante: le preferenze per categoria o per tipo di registrazione scelgono il dispositivo **tra quelli disponibili**, ma non aprono il canale SCO. Per il microfono Bluetooth serve comunque che qualcuno chiami `setCommunicationDevice` su SCO (o il vecchio `startBluetoothSco`). IPOTESI ragionata sul codice di `AudioDeviceBroker` e del motore: la prova a runtime è parte del lavoro.

---

## 4. Cosa si può fare di più, a costi crescenti

Premessa sui limiti fisici: il microfono Bluetooth classico esiste solo con il canale voce aperto, e il canale voce degrada l'ascolto (punto 1.4). Quindi ogni politica "cuffie collegate, si usano per tutto" è in realtà una scelta fra queste modalità, da dichiarare all'utente:

- **A. Ascolto Bluetooth di qualità, microfono del tablet** (è quello che fa Android oggi, senza lavoro).
- **B. Ascolto e microfono Bluetooth in modalità comunicazione** (canale voce mono 16 kHz): giusto per videochiamate e dettatura, scadente per la musica.
- **C. Cambio automatico** tra le due: A di default, B solo mentre c'è una registrazione o una comunicazione in corso, ritorno ad A quando finisce. È la modalità che dà l'effetto "si usano loro" senza rovinare la musica.

### Livello (a) — Configurazione della policy e motore configurabile
- **Cosa**: porte SCO nella policy (indispensabile per il punto 2) e, volendo, il motore configurabile al posto di quello predefinito.
- **Pro**: le porte SCO sono necessarie comunque. Il motore configurabile permette di scrivere le regole come dati.
- **Contro**: il motore configurabile richiede di portare nel prodotto il Parameter Framework e una grossa configurazione di criteri e regole (esistono solo esempi per auto ed emulatore), non è pensato per le regole "se arrivano cuffie con microfono...". Il costo è alto e il guadagno basso: le stesse regole si ottengono dal livello (b) con le API.
- **Difficoltà**: porte SCO bassa-media (parte del lavoro del gate); motore configurabile alta, **sconsigliato**.

### Livello (b) — Servizio di sistema nostro (consigliato come prossimo passo)
- **Cosa**: un'app di sistema invisibile, firmata con la chiave della piattaforma e nell'elenco dei permessi privilegiati, che gira sempre. Ascolta il collegamento e lo scollegamento dei dispositivi audio e l'inizio e la fine delle registrazioni; applica le regole con `setCommunicationDevice` (apre/chiude il canale voce), `setPreferredDevicesForStrategy` e `setPreferredDeviceForCapturePreset`.
- **Esempio di regole**: cuffie BT collegate → media su A2DP (già così); quando un'app comincia a registrare e c'è un'uscita Bluetooth attiva → apri SCO e usa il microfono delle cuffie, e al termine richiudi; cuffie cablate collegate → hanno la precedenza se più recenti; preferenza salvata per ogni app.
- **Pro**: nessuna patch ad AOSP oltre alle porte SCO; tutte API verificate; si può provare in QEMU con dispositivi audio virtuali (cuffie cablate simulate) e sul tablet con le cuffie vere.
- **Contro**: vive di API di sistema che cambiano tra versioni; la scelta "quando aprire SCO" deve essere sensata (altrimenti la musica si degrada a caso); in QEMU il Bluetooth vero non si prova.
- **Difficoltà**: media. Poche centinaia di righe di Java/Kotlin, più le prove. Rischi: ritardi nel passaggio A2DP→SCO (qualche secondo sulle cuffie vere), conflitto con app che chiamano da sole `setCommunicationDevice` (le gestisce una pila di richieste: l'ultima vince, VERIFICATO in `AudioDeviceBroker`).

### Livello (c) — App "Gestione audio" con interfaccia
- **Cosa**: sopra il servizio del livello (b), una schermata dove l'utente sceglie uscita e ingresso globali, quelli per ogni app, i livelli di volume per categoria e per app, un mixer.
- **Pro**: controllo completo, utile come "banco" per diagnosi (che dispositivo sta usando chi).
- **Contro**: la scelta per app **non** è un dato che Android conservi e applichi da solo: per instradare un'app diversa da un'altra servono i miscelatori dinamici (`AudioMix` con regola sull'uid), che aggiungono latenza, hanno regole di sicurezza (contenuti protetti, registrazioni) e vanno mantenuti. I livelli per app possono usare il volume del giocatore (`AudioMix` o controllo di volume per sessione, API di sistema).
- **Difficoltà**: alta (interfaccia più i miscelatori e i loro casi limite). Fase a sé.

### Livello (d) — Uscite multiple e funzioni avanzate
- **Uscite simultanee** (altoparlante e cuffie insieme, ad esempio): `setPreferredDevicesForStrategy` accetta un elenco, e la documentazione dice che i dispositivi dell'elenco sono usati **simultaneamente per lo stesso segnale**. VERIFICATO. Come il motore realizzi l'uscita su due moduli diversi (altoparlante e Bluetooth) non è stato verificato riga per riga: IPOTESI che usi un'uscita duplicata. IPOTESI di resa: tra altoparlante e A2DP c'è un ritardo di 100-250 ms (conoscenza generale), quindi sfasamento udibile; va bene per sorveglianza o ascolto di cortesia, non per musica in sincronia.
- **Ingressi multipli o mixer di ingresso**: Android consegna a un'app un solo dispositivo di ingresso per registrazione; mescolare due microfoni richiede un'app che apra due registrazioni e le sommi, o un modulo audio nostro. Alta difficoltà, con poco ritorno.
- **Altro che si può appoggiare sul livello (b)/(c)**: profili per luogo o per momento, regola "cuffie scollegate → pausa" (`ACTION_AUDIO_BECOMING_NOISY` esiste già per le app), memorizzare per ogni cuffia la modalità A/B/C.
- **Difficoltà**: da media (uscite simultanee con un interruttore) ad alta (tutto il resto).

### Riepilogo dei livelli

| Livello | Cosa si ottiene | Permessi di sistema | Difficoltà | Stato |
|---|---|---|---|---|
| minimo (gate 3.2) | HFP acceso con porte SCO; app di comunicazione usano il microfono delle cuffie | nessuno per le app, nessuna app nostra | bassa-media | da fare |
| (a) motore configurabile | regole come dati | — | alta | sconsigliato |
| (b) servizio di sistema | politica C: cambio automatico, preferenze per categoria e per preset | `MODIFY_AUDIO_ROUTING` (e l'elenco privilegi) | media | proposta |
| (c) app Gestione audio | scelta per app, mixer, livelli | `MODIFY_AUDIO_ROUTING` più quelli delle app | alta | fase a sé |
| (d) uscite multiple e simili | duplicazione su più uscite | `MODIFY_AUDIO_ROUTING` | media-alta | opzionale |

---

## 5. Raccomandazione

**Per il gate 3.2 (minimo indispensabile)**
1. Dichiarare all'utente il limite fisico (punto 1.4): con il Bluetooth classico, microfono delle cuffie significa canale voce mono, non musica ad alta qualità; LE Audio è escluso dall'AX201 (misurato).
2. Un solo binario di lavoro, sul modello di M3: (i) tre proprietà (`hfp.ag.enabled`, `hfp.software_datapath.enabled`, `sco.managed_by_audio`), (ii) patch al HAL audio con le porte SCO nel modulo Bluetooth, (iii) porte e rotte SCO nella policy, (iv) verifica a runtime che il servizio Bluetooth con HFP parta senza telefonia (aggiungere un controllo a `prova-bluetooth.sh`, come già il controllo 8) e che `audioserver` resti sano (`AUDIO: SI`).
3. Gate dell'utente con le cuffie vere: (i) la musica esce dalle cuffie, (ii) in una pagina web di videochiamata o dettatura il microfono usato è quello delle cuffie, (iii) alla fine della chiamata la musica torna in qualità normale. Se (iii) non avviene da solo, serve già un pezzetto del livello (b).
4. Prima di lavorare sul codice, confermare a runtime (con il registro già disponibile) quale rilascio di flag usa `aosp_current` e se il motore audio caricato è quello predefinito.

**Come fase successiva**: il servizio di sistema del livello (b), con la politica C. Solo dopo, se serve davvero, l'app completa del livello (c). Il motore configurabile (a) e la mescolanza di ingressi (d) non conviene farli.

---

## Appendice tecnica — riferimenti ai sorgenti

Percorsi relativi a `/media/CHUWI-ANDROID/aosp` (server), numeri di riga letti il 2026-12-05.

**Proprietà del Bluetooth**
- `system/libsysprop/srcs/android/sysprop/BluetoothProperties.sysprop`: `bluetooth.profile.hfp.ag.enabled` righe 414-422; `bluetooth.hfp.software_datapath.enabled` righe 436-442; `bluetooth.sco.managed_by_audio` righe 723-730; sysprop `bap.unicast.client` riga 351.
- `packages/modules/Bluetooth/android/app/src/com/android/bluetooth/hfp/HeadsetService.java`: `isEnabled()` 289-291; `setComponentAvailable(HFP_AG_IN_CALL_SERVICE, true)` 211; `setIsScoManagedByAudio` 232.
- `packages/modules/Bluetooth/android/app/src/com/android/bluetooth/btservice/Config.java:132`: HFP entra tra i profili solo se `HeadsetService.isEnabled()`.
- `.../hfp/HeadsetPhoneState.java:83-89` (`requireNonNull` su `TelephonyManager` e `SubscriptionManager`), 276 (`getSimState`).
- `.../hfp/HeadsetSystemInterface.java:135-139` (controllo del valore nullo di `BluetoothInCallService`), 388-398 (`isScoManagedByAudioEnabled`, flag `amscoAvailableApi`).
- `packages/modules/Bluetooth/android/app/AndroidManifest.xml:152-163`: `BluetoothInCallService` con `enabled="false"`.
- `frameworks/base/telephony/java/android/telephony/TelephonyFrameworkInitializer.java:110-120`: `TelephonyManager` e `SubscriptionManager` registrati senza controllo di funzione.
- `frameworks/base/services/java/com/android/server/SystemServer.java:1630-1637` (Telecom se microfono, telecom o telefonia), 1641-1644 (`TelephonyRegistry`).

**Percorso SCO e HAL**
- `frameworks/base/services/core/java/com/android/server/audio/AudioDeviceBroker.java:205-227` (`mScoManagedByAudio` = flag E proprietà), 2425-2450 (dispositivo di comunicazione preferito).
- `build/release/aconfig/cp2a/android.media.audio/sco_managed_by_audio_flag_values.textproto` e `.../trunk_staging/...`: ENABLED.
- `packages/modules/Bluetooth/system/bta/ag/bta_ag_sco.cc:1795-1796` (lettura della proprietà), 1498-1523 (percorso software o offload), 1704-1708.
- `hardware/interfaces/bluetooth/audio/aidl/android/hardware/bluetooth/audio/SessionType.aidl:73-86` (sessioni HFP); `.../default/BluetoothAudioProviderFactory.cpp:88-95`; `.../default/HfpSoftwareAudioProvider.cpp:65-80` (mono, 8/16/32 kHz, 7500 µs).
- `hardware/interfaces/bluetooth/aidl/android/hardware/bluetooth/IBluetoothHci.aidl:75` (`sendScoData`); il nostro `hal/bluetooth/hal/BluetoothHci.cpp:109,164-169` inoltra SCO e ISO.
- `hardware/interfaces/audio/aidl/default/bluetooth/ModuleBluetoothBase.cpp:93-112` (HFP solo se la configurazione ha una porta SCO); `hardware/interfaces/audio/aidl/default/Configuration.cpp:638-735` (configurazione Bluetooth interna: A2DP, apparecchi acustici, BLE; nessuna SCO); `.../bluetooth/DevicePortProxy.cpp:227-238` (SCO → sessioni HFP software); `.../bluetooth/StreamBluetooth.cpp:301-314`.

**Policy**
- `frameworks/av/services/audiopolicy/config/bluetooth_with_le_audio_policy_configuration_7_0.xml:28-52` (nessuna porta SCO; porte BLE in 48-50); le porte SCO stanno in `.../config/audio_policy_configuration_7_0.xml:115-147` (HAL primario di AOSP). Il nostro `device/primary_audio_policy_configuration.xml` non ne ha.
- `frameworks/av/services/audiopolicy/enginedefault/src/Engine.cpp`: ingresso 560-690 (sorgente microfono 608-622; comunicazione 624-668; SCO solo se strategia di comunicazione su SCO: 613, 637-641, 675-678); uscita media 396-462 (ultimo rimovibile, SCO attivo prima); strategia telefono 299-315; preferenza per strategia rispettata 815-830.
- `frameworks/av/services/audiopolicy/engine/common/src/EngineBase.cpp:925-942` (preferenze per preset di cattura).
- `frameworks/av/services/audiopolicy/managerdefault/EngineLibrary.cpp:61-65` (libreria del motore caricata per suffisso), `.../managerdefault/Android.bp:36-40` (motore configurabile solo se richiesto), `build/make/target/product/generic_system.mk:94` (lì viene aggiunto); il nostro `device/chuwiandroid_x86_64.mk:39` non lo eredita.

**API e permessi**
- `frameworks/base/media/java/android/media/AudioManager.java`: `setPreferredDeviceForStrategy` 2318, `setPreferredDevicesForStrategy` 2378 (elenco = dispositivi simultanei, commento 2367-2372), `setPreferredDeviceForCapturePreset` 2772, `clearPreferredDevicesForCapturePreset` 2786, `setCommunicationDevice` 9877, `registerAudioPolicy` 6054, `startBluetoothSco` 3425, `startBluetoothScoVirtualCall` 3455.
- `frameworks/base/media/java/android/media/AudioTrack.java:4020`, `AudioRecord.java:2201` (`setPreferredDevice`).
- `frameworks/base/media/java/android/media/audiopolicy/AudioMix.java:49,135-157`, `AudioMixingRule.java:73-99`.
- `frameworks/base/services/core/java/com/android/server/audio/AudioService.java:8046-8100` (`setCommunicationDevice`, nessun controllo di permesso).
- `frameworks/base/core/res/AndroidManifest.xml:3059` (`MODIFY_AUDIO_SETTINGS` normale), 7541 (`MODIFY_AUDIO_ROUTING`), 7550 (`MODIFY_AUDIO_SETTINGS_PRIVILEGED`).

**LE Audio**
- `packages/modules/Bluetooth/system/bta/le_audio/client.cc:7394-7397`; `.../btif/src/btif_core.cc:346-357`; `.../android/app/src/com/android/bluetooth/btservice/AdapterProperties.java:776`.
- Misura sul tablet (2026-12-05): `hcitool -i hci0 cmd 0x08 0x0003` → `FF 59 00 08 00 00 00 00`; `hciconfig hci0 version` → HCI 5.2, revisione 0x30ca; `btmgmt info` → `wide-band-speech` tra le impostazioni correnti. Comandi di sola lettura, eseguiti sul Debian del tablet.

**Non verificato in questo studio**
- Il comportamento di Chromium (se usa `setCommunicationDevice` o `startBluetoothSco` per la voce): Chromium non è nell'albero AOSP.
- Il rilascio di flag effettivo di `aosp_current`.
- Il comportamento a runtime di `HeadsetPhoneState` senza telefonia, e la qualità reale di HFP via USB sull'AX201.
- Che l'albero di build attuale includa nell'APEX Bluetooth audio i provider HFP software (il commento della nostra policy dice che l'HAL del Bluetooth audio sta nell'APEX; i sorgenti dei provider sono in `hardware/interfaces/bluetooth/audio/aidl/default`).
