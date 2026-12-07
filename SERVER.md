# Il server di compilazione

Scansione fatta il 2026-11-25 via SSH, in sola lettura.

| Risorsa | Cosa c'è | Giudizio per AOSP |
|---|---|---|
| Indirizzo | 192.168.0.2 (nome host `NIC-OS`), Debian Trixie, kernel 7.3 | — |
| CPU | Intel i5-13500T, 14 core / 20 thread | buona |
| RAM | 31 GB + 31 GB di swap (aggiunta il 2026-11-25) | sufficiente; Google consiglia 64 GB, la swap copre i picchi |
| Disco veloce | NVMe Samsung 990 PRO 2 TB, 1,5 TB liberi su `/media` | qui va l'ambiente di build (servono 300-400 GB) |
| Disco capiente | SSD Samsung 870 QVO 8 TB, 4,4 TB liberi su `/srv` | archivio delle immagini prodotte |
| Virtualizzazione | `/dev/kvm` presente, QEMU installato | prove in macchina virtuale |
| Grafica | Intel UHD 770 integrata (`i915`) + AMD Radeon RX 6800 (1002:73bf) riservata al passthrough verso le macchine virtuali (`vfio-pci`, IOMMU attivo) | due banchi di prova reali: Intel direttamente, AMD dentro una VM. La RX 6800 è condivisa con il progetto Remotix: una VM alla volta |
| Strumenti | alla scansione del 2026-11-25 mancavano git, python, java, repo, docker, podman; ora li installa `dopo-riavvio.sh` (versioni in `versioni`) | ambiente allestito a ogni riavvio |

## Cose da sapere

- **Banco Intel (grafica integrata in VM, dal 2026-12-03).** La UHD 770 (`0000:00:02.0`, gruppo IOMMU 0 da sola) si passa a una VM per provare la grafica Intel prima di scrivere la chiavetta. Il server non usa lo schermo, quindi la si stacca da i915 a caldo: `sudo bash script/prove/scheda-vera-prepara.sh 0000:00:02.0 --consenti-vga-avvio` (stacca anche la console framebuffer; `--ripristina` rimette tutto), poi una NUOVA sessione ssh per il limite memlock. Prova: `grafica/prove/prova-banco-intel.sh --immagine <live.img> [--modo difetto|corretto]` → `BANCO INTEL: SI/NO`. Lo script di avvio riconosce la grafica integrata e aggiunge `x-igd-opregion=on,x-igd-legacy-mode=off` (q35 + OVMF). L'OVMF di Debian non usa l'OpRegion: il guest non ha la VBT, ma vede il monitor 4K vero collegato all'HDMI del server. Serve il kernel senza PXP (nella VM il MEI non c'è). Con adb muto i registri si estraggono dalla partizione chuwi-log dell'overlay (lo fa lo script). La RX 6800 (gruppo 15) non si tocca.
- **La radice del server è in RAM** (`rootfs` da 32 GB): ciò che si installa nel sistema si perde al riavvio. È un vantaggio: dopo ogni riavvio si lancia `sudo bash /media/CHUWI-ANDROID/dopo-riavvio.sh` e il server torna pronto e pulito in pochi minuti (rete a 10 Gbit). Niente contenitore.
- **La swap** (`/media/swapfile`, 32 GB) non è in `/etc/fstab`, ma dopo il riavvio del 2026-11-25 sera risulta attiva.
- **KVM**: l'utente `nicfio` non è nel gruppo `kvm` e, dopo il riavvio del 2026-11-25 sera, non ha accesso a `/dev/kvm` (verificato). Il permesso va ridato come amministratore dopo ogni riavvio.
- **Permessi dei dispositivi**: `dopo-riavvio.sh` scrive `/etc/udev/rules.d/70-chuwi-proprietario.rules` (ricreata a ogni avvio, la radice è in RAM): a ogni (ri)creazione di `/dev/kvm`, `/dev/vhost-net` e dei nodi `/dev/snd/*` udev rimette l'ACL `rw` per `nicfio` (causa: `/dev/kvm` ricreato il 2026-12-07 alle 07:28 aveva perso l'ACL).
- **`sudo` chiede la password dell'utente `nicfio`** (dal riavvio del 2026-11-27; prima era vuota). La password è stata comunicata dall'utente alla sessione di lavoro e non è scritta nei documenti; si passa da stdin: `echo <password> | sudo -S comando`. I comandi da amministratore li può lanciare la sessione di lavoro, compreso `dopo-riavvio.sh`.
- I contenitori senza privilegi (user namespace) funzionano (verificato con `unshare`).

- Dal 2026-11-27 (modifica dell'utente) dopo un riavvio il server torna raggiungibile via ssh da solo (prima la rete andava attivata a mano). La sessione di lavoro può riavviarlo solo quando è concordato con l'utente e mai con una compilazione in corso.
- Dopo un riavvio i dischi non si montano da soli (non c'è `fstab`): la sessione di lavoro monta solo la partizione del progetto, prima di `dopo-riavvio.sh`: `mount UUID=53daf650-6732-4c2a-b7b6-ad0b868bf361 /media` (NVMe, partizione 2, ext4). Le altre (`/srv`, disco da 7,3 TB; `/mnt`, partizione di avvio) non servono al lavoro e non si toccano (decisione dell'utente del 2026-11-27). La swap (`/media/swapfile`) la attiva `dopo-riavvio.sh`.
- Sequenza dopo un riavvio, provata il 2026-11-27 (dal riavvio a `SERVER PRONTO` circa 3 minuti): il server torna in rete in un minuto; cambia la sua chiave di host (sul tablet: `ssh-keygen -R 192.168.0.2`); primo accesso con utente e password (sul tablet non c'è `sshpass`: si usa `SSH_ASKPASS` con `SSH_ASKPASS_REQUIRE=force`); si rimette la chiave pubblica in `~/.ssh/authorized_keys`; si monta `/media`; si lancia `dopo-riavvio.sh`. Dopo il riavvio il nome del server risulta `lubuntu` invece di `NIC-OS`.
- **Emulatore di AOSP: avvio non sempre affidabile.** Il 2026-11-27, su 8 avvii del riferimento, 6 riusciti in 18-20 secondi e 2 bloccati (uno subito dopo il riavvio del server, uno più tardi). Nel caso esaminato Android restava fermo con un processore virtuale bloccato (`rcu_preempt detected stalls` sul processore 3, QEMU al 100% su un core). Rilanciando parte. Indagato nella fase 1.0 (voce seguente).
- **Blocco saltuario dell'emulatore: causa e rimedio (fase 1.0, 2026-11-28).** Rapporto completo in `analisi/1.0-blocco-emulatore.md`; registri in `/media/CHUWI-ANDROID/log/indagine-1.0/`. Misure, serie da 40 avvii (24 la prima):

  | Server adb | CPU concesse all'emulatore | Riusciti |
  |---|---|---|
  | già attivo | tutte (`serie-base`, `serie-nokill-ctrl`) | 24/24 e 40/40 |
  | riavviato a ogni avvio | tutte (`serie-killadb`) | 36/40 |
  | riavviato a ogni avvio | tutte, 2 processori virtuali (`serie-kill-cores2`) | 32/40 |
  | riavviato a ogni avvio | misto, 0-3 e 12-15 (`serie-kill-mix`) | 35/40 |
  | riavviato a ogni avvio | solo core veloci, 0-11 (`serie-kill-P`) | 40/40 |
  | riavviato a ogni avvio | solo core a basso consumo, 12-19 (`serie-kill-E`) | 40/40 |

  - *Causa* (dimostrata): un difetto di tempi nella funzione `GLAsyncSwap` dell'emulatore di Android, quella che usa il driver `goldfish_sync` del kernel fornito con l'emulatore (6.12). Nei due blocchi con i registri di Android leggibili (`serie-killadb/avvio-30.diag/logcat.txt`, righe 13669 e 13881; `serie-kill-mix/avvio-04.diag/logcat.txt`, righe 11992-12353) un processore virtuale gira a vuoto in attesa di un lucchetto dentro quel driver. Prova: con la funzione spenta (`-feature -GLAsyncSwap`), nella condizione peggiore (adb riavviato a ogni avvio, tutte le CPU), 60/60 (`serie-kill-noasync`) contro 17 blocchi su 120 con la funzione accesa nelle stesse condizioni. È un difetto dell'emulatore, non del nostro codice: quel driver non esiste fuori dall'emulatore.
  - *Che cosa cambiava solo la frequenza*: adb già attivo prima dell'avvio (0 blocchi su 64) e l'emulatore vincolato a un solo tipo di core del processore ibrido (0 su 80 nelle prime serie). Con entrambi gli accorgimenti ma la funzione accesa il blocco è ricomparso: 1 su 20, 0 su 40, 2 su 100 (`avvii-di-fila-2026-11-28-0922.log`, `-0936.log`, `-1000.log`; diagnosi dei due ultimi in `avvia-emulatore-2026-11-28-1011.diag/` e `-1037.diag/`, stesso quadro). Non erano quindi la causa.
  - *Rimedio* (in `script/avvia-emulatore.sh`): l'emulatore parte con `-feature -GLAsyncSwap`; restano, per prudenza, adb acceso prima dell'emulatore e il vincolo ai core veloci letti da `/sys/devices/cpu_core/cpus` (nessun elenco fisso; `EMULATORE_CPU=libero` lo toglie). Ogni avvio fallito salva da sé le diagnosi in `avvia-emulatore-<data>.diag/`.
  - *Verifica finale* (prova ripetibile `script/prove/avvii-di-fila.sh`, che riavvia adb a ogni avvio), con il server sotto carico per altre compilazioni: 40/40 a core liberi (`avvii-di-fila-2026-11-28-1121.log`) e 20/20 con lo script così com'è (`avvii-di-fila-2026-11-28-1147.log`).
  - *Per le prove in QEMU normale* (capitolo 1 in poi): quel driver non c'è; per prudenza anche il banco di prova (`script/prove/avvio-qemu.sh`) accende adb prima e vincola QEMU a un solo tipo di core.

## Ricostruzione da zero: cosa sapere

Comandi e ordine in `CLAUDE.md` (sezione "Ricostruzione da zero"); versioni e provenienza dei componenti in `versioni` (Debian 13, QEMU 10.0.13, ecc.). Controllo senza compilare: `script/ricostruisci.sh --a-secco`.

- **Kernel.** Non dipende più da `/media/CHUWI-KERNEL` (clone di un altro progetto). `kernel/compila-kernel.sh`, se `kernel/src` manca, chiama `kernel/scarica-sorgenti.sh`: clone `--depth 1` del tag `v7.3` da git.kernel.org, controllo del commit, copia senza `.git`, `make mrproper`. Le 6 righe di log ridotto di i915 che stavano solo in quel clone sono ora `kernel/patch/diagnostica/0001-...patch` (decisione dell'utente del 2026-12-06). Un `kernel/src` creato prima di questa modifica ha già quelle righe dentro: va tolto a mano prima della prossima compilazione, altrimenti la patch non si applica.
- **`dopo-riavvio.sh` non fissa i pacchetti**: installa la versione corrente di Debian trixie e non ha `--help`. Le versioni di oggi sono in `script/ricostruisci/pacchetti-host.txt`; rischio noto: un aggiornamento di Debian può cambiare l'esito. `ffmpeg` e `python3-numpy` sono nel gruppo dei facoltativi (un fallimento è solo segnalato nel riepilogo).
- **Stato accumulato che una ricostruzione "da zero" non azzera.** Per una ricostruzione davvero pulita vanno tolti a mano: `lavoro/1-F` (cache di Mesa: meson/pip, .deb, mesa-src, sysroot; la ricostruzione non la usa più, vedi sotto), `libcamera/` (sorgenti, meson e generati di libcamera: il passo `libcamera` di `ricostruisci.sh` non la usa, lavora da zero in `lavoro/libcamera-da-zero`), `kernel/src` e `kernel/out`, `kernel/esterni/linux-firmware`, `scaricati/`, `chromium/`, `aosp/vendor/chuwiandroid/*/prebuilt`, `aosp/device/chuwiandroid/x86_64/prebuilt`. Mesa invece riparte da zero da sé: il passo `mesa` di `ricostruisci.sh` lancia `compila-mesa.sh --da-zero`, che lavora in `lavoro/mesa-da-zero` (cancellata e ricreata a ogni lancio; la cancella solo se vuota o creata da `--da-zero`, mai `lavoro/1-F`), toglie anche i vecchi `grafica/prebuilt` e non usa la cache di pip, quindi riscarica pip/meson/mako/pyyaml/packaging (versioni fissate nello script e in `versioni`), i pacchetti Debian e rifà sysroot, sorgenti (copia di `external/mesa3d`), strumenti nativi e driver. Il controllo `--a-secco` verifica che il comando del passo contenga `--da-zero` e che il suo `--help` lo nomini. Per l'uso di tutti i giorni `compila-mesa.sh` senza opzioni resta con la cache in `lavoro/1-F`. Mai provato con una compilazione vera.
- **Componenti non fissati** (rischio noto): depot_tools (clone del ramo principale), strumento `repo` (sempre l'ultimo), `get-pip.py` (solo il programma di avvio; pip, meson, mako, pyyaml, packaging e markupsafe sono invece fissati), pacchetti Debian di LLVM 19 per Mesa (`apt-get download` senza versione; i .deb di oggi sono in `lavoro/1-F/dl/debs`; con `--da-zero` si riscaricano la versione corrente di Debian, rischio noto). AOSP è fissato solo dal passo `aosp-fissa` (manifest in `script/ricostruisci/manifest-aosp.xml`).
- **Tempo.** Non misurato: dalla tabella "Misure reali" si stima 6-8 ore (AOSP ~3 h, Chromium ~2 h, kernel e Mesa meno), più le prove (~2 h). Da sostituire con la misura vera dopo la prima `--esegui`.

## Misure reali

| Operazione | Data | Tempo | Spazio |
|---|---|---|---|
| Scaricamento di AOSP, ramo `android17-release`, forma ridotta | 2026-11-27 | 16 min 33 s | 139 GB |
| Scaricamento di Chromium 159 per Android (senza storia) | 2026-11-27 | 13 min 24 s | 46 GB |
| Compilazione completa di AOSP di riferimento (`sdk_phone64_x86_64-aosp_current-userdebug`, 8 lavori, con il kernel in parallelo per mezz'ora) | 2026-11-27 | 3 h 19 min (3 h 09 + 10 min per rifare l'ultimo passo) | `out/` 103 GB; picco RAM 31,7 GB + swap 20 GB |
| Avvio del riferimento nell'emulatore (KVM, senza finestra) | 2026-11-27 | 20 s | — |
| Compilazione di Chromium 159 (browser + WebView, 64 bit, con codec; primi 51 min a 8 lavori fino al 44%, poi 65 min a 16 lavori) | 2026-11-27 | circa 1 h 56 min in tutto; a 16 lavori stimata 1 h 30 – 1 h 45 | `out/CHUWI` 12 GB; ChromePublic.apk 336 MB, SystemWebView64.apk 211 MB; picco RAM 19 GB + swap 5 GB a 16 lavori (12 GB a 8 lavori) |
| Compilazione del kernel 7.3 per Android (6 lavori, bassa priorità, durante la build di AOSP) | 2026-11-27 | 33 min 32 s | bzImage 14 MB, 3511 moduli 358 MB |
| Immagine CHUWI-ANDROID, gate 1.6 (`script/prove/misure-gate.sh`, QEMU con KVM, 4 processori, 4096 MB, SELinux enforcing, mediana di 3 avvii) | 2026-11-29 | avvio fino alla home 5,4 s (dal kernel allo schermo acceso; senza firmware UEFI e bootloader) | file installati + kernel + ramdisk 5269 MiB, di cui firmware Linux 3115 MiB; partizioni compresse 2873 MiB; `super.img` 3080 MiB; memoria occupata a riposo 1037 MiB |
