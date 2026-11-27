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
| Strumenti | mancano git, python, java, repo, docker, podman | ambiente da allestire |

## Cose da sapere

- **La radice del server è in RAM** (`rootfs` da 32 GB): ciò che si installa nel sistema si perde al riavvio. È un vantaggio: dopo ogni riavvio si lancia `sudo bash /media/CHUWI-ANDROID/dopo-riavvio.sh` e il server torna pronto e pulito in pochi minuti (rete a 10 Gbit). Niente contenitore.
- **La swap** (`/media/swapfile`, 32 GB) non è in `/etc/fstab`, ma dopo il riavvio del 2026-11-25 sera risulta attiva.
- **KVM**: l'utente `nicfio` non è nel gruppo `kvm` e, dopo il riavvio del 2026-11-25 sera, non ha accesso a `/dev/kvm` (verificato). Il permesso va ridato come amministratore dopo ogni riavvio.
- **`sudo` funziona con la password vuota** (comunicato dall'utente e verificato il 2026-11-27: `echo | sudo -S comando`). I comandi da amministratore li può lanciare la sessione di lavoro, compreso `dopo-riavvio.sh`.
- I contenitori senza privilegi (user namespace) funzionano (verificato con `unshare`).

- Dal 2026-11-27 (modifica dell'utente) dopo un riavvio il server torna raggiungibile via ssh da solo (prima la rete andava attivata a mano). La sessione di lavoro può riavviarlo solo quando è concordato con l'utente e mai con una compilazione in corso.
- Dopo un riavvio i dischi non si montano da soli (non c'è `fstab`): li monta la sessione di lavoro, prima di `dopo-riavvio.sh`. Stato rilevato il 2026-11-27, da ripristinare uguale:
  - `/media` ← NVMe, partizione 2, ext4, UUID `53daf650-6732-4c2a-b7b6-ad0b868bf361` (il nostro lavoro): `mount UUID=53daf650-6732-4c2a-b7b6-ad0b868bf361 /media`
  - `/srv` ← disco da 7,3 TB, ext4, UUID `c9c5bdf5-74d4-450d-844f-c4ba815af8c1` (non del progetto): `mount UUID=c9c5bdf5-74d4-450d-844f-c4ba815af8c1 /srv`
  - `/mnt` ← NVMe, partizione 1, vfat, UUID `F160-1333` (partizione di avvio del server): `mount UUID=F160-1333 /mnt`
  - La swap (`/media/swapfile`) la attiva `dopo-riavvio.sh`.

## Misure reali

| Operazione | Data | Tempo | Spazio |
|---|---|---|---|
| Scaricamento di AOSP, ramo `android17-release`, forma ridotta | 2026-11-27 | 16 min 33 s | 139 GB |
| Scaricamento di Chromium 159 per Android (senza storia) | 2026-11-27 | 13 min 24 s | 46 GB |
| Compilazione completa di AOSP di riferimento (`sdk_phone64_x86_64-aosp_current-userdebug`, 8 lavori, con il kernel in parallelo per mezz'ora) | 2026-11-27 | 3 h 19 min (3 h 09 + 10 min per rifare l'ultimo passo) | `out/` 103 GB; picco RAM 31,7 GB + swap 20 GB |
| Avvio del riferimento nell'emulatore (KVM, senza finestra) | 2026-11-27 | 20 s | — |
| Compilazione del kernel 7.3 per Android (6 lavori, bassa priorità, durante la build di AOSP) | 2026-11-27 | 33 min 32 s | bzImage 14 MB, 3511 moduli 358 MB |
