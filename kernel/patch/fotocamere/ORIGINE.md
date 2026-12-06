# Patch delle fotocamere (binario 5-A): origine

Sensori GalaxyCore GC5035 (frontale, 2 lane) e GC8034 (posteriore, 4 lane) del Chuwi Hi10 X1 (Intel IPU6),
più le due voci in `ipu-bridge`. Le applica `kernel/compila-kernel.sh` alla copia di lavoro `kernel/src`.

## Serie scelta
`upstream/driver-v2-invio7/` del repository dell'utente (https://github.com/nic-fio/chuwi-hi10x1-cameras,
copia sul server in `/media/CHUWI-ANDROID/kernel/esterni/chuwi-hi10x1-cameras`, commit `03d4646` del 2026-11-15):
la serie "driver v2", 7 patch (la lettera di copertina non è inclusa), inviata a linux-media il 2026-10-12,
con base media `next` d7e7bca71.

Motivo: è l'ultima serie spedita secondo `docs/11-osservazioni-review.md` (riga 6 della tabella degli invii) e
`docs/14-v2-crop-binning.md`; sostituisce `driver-v1-20261009` (9/10, driver a risoluzione fissa, rifatta su richiesta
di Laurent Pinchart con crop e binning) e `driver-v2-invio` (stessa v2 senza le patch 6/7). `patches/wip/` contiene solo
bozze e serie vecchie (con i binding YAML, poi tolti). Il README dice che le due patch di `ipu-bridge` (3/7 e 6/7)
sono state accettate il 2026-11-12 ed entrate in media.git/next il 2026-11-14 (attese in 7.5): nel 7.3 non ci sono,
quindi restano nella serie. Le altre cinque sono ancora in revisione: sono codice in evoluzione.

## Ordine di applicazione
1. `0001` driver GC5035 (nuovo `gc5035.c`, Kconfig `VIDEO_GC5035`, Makefile, MAINTAINERS)
2. `0002` driver GC8034 (nuovo `gc8034.c`, Kconfig `VIDEO_GC8034`, Makefile, MAINTAINERS)
3. `0003` ipu-bridge: voci `GCTI5035` (422,4 MHz) e `GCTI8034` (268,8 MHz)
4. `0004` GC5035: crop
5. `0005` GC8034: crop
6. `0006` ipu-bridge: frequenza di collegamento 175,2 MHz del GC5035 in binning
7. `0007` GC5035: binning 2x2
8. `0008` adattamento LOCALE (non della serie inviata): toglie l'argomento `ci` dalle pad ops dei due driver, vedi sotto

## File del kernel toccati
- `MAINTAINERS`
- `drivers/media/i2c/Kconfig`, `drivers/media/i2c/Makefile`
- `drivers/media/i2c/gc5035.c`, `drivers/media/i2c/gc8034.c` (nuovi)
- `drivers/media/pci/intel/ipu-bridge.c`

## Scostamenti dalla serie inviata (da controllare)
Le patch 0001, 0002, 0004, 0005 e 0007 sono identiche a quelle spedite e si applicano pulite al 7.3,
ma i due driver **non compilano** sul 7.3 senza la 0008 (punto 2 qui sotto).

### 1. Contesto di 0003 e 0006
**0003 e 0006 non si applicavano**: toccano solo il contesto, non le righe aggiunte. Nel 7.3 `ipu-bridge.c` non ha più
l'array `ipu6_ov5693_ncont_clk[]` che le due patch usano come contesto (il commento prima della tabella finisce
con "Please keep the list sorted by ACPI HID."). Le righe aggiunte e il testo del commit sono invariati;
ho cambiato solo l'intestazione dell'hunk e le righe di contesto, e tolto la riga `index` (gli hash dei blob sono
quelli del kernel di partenza, non di questo). Le versioni originali sono in `originali/` e
non vengono applicate (lo script guarda solo `patch/<gruppo>/*.patch`, non le sottocartelle).
Passando a un kernel che include già le due voci di ipu-bridge (7.5 in poi) vanno tolte 0003 e 0006, altrimenti non si applicano più.

### 2. 0008: API dei pad ops
La serie è scritta contro media `next`, dove `get_selection`, `set_selection` e `set_fmt` hanno un argomento in più,
`const struct v4l2_subdev_client_info *ci` (dopo `sd`). Nel 7.3 quella struttura non esiste e le tre callback sono
`(sd, state, arg)`: gcc dà "incompatible pointer type" su `.set_fmt`, `.get_selection` e `.set_selection` di entrambi i
driver. Nei corpi delle funzioni `ci` non è mai usato, perciò la 0008 toglie solo le tre righe di dichiarazione per driver (6 righe).
È una patch a parte, per non toccare le originali: senza di essa i driver compilano solo su un kernel che ha `client_info`.
Dopo il passaggio a un kernel con `client_info` (7.5 o successivo) la 0008 va tolta.

## 0009: limite di latenza della CPU durante lo streaming (binario 5-F)
Patch LOCALE, non della serie inviata: `ipu6-isys.c`, `ISYS_PM_QOS_VALUE` da 300 a 100 us. Con 300 us la CPU (Intel N100,
C6 = 195 us, C8 = 260 us, C10 = 660 us) entra in C6/C8 e il ricevitore CSI-2 va in "Transfer FIFO overflow": fotogrammi
persi, su entrambe le camere (misure sul tablet con una richiesta utente su /dev/cpu_dma_latency: nessuna richiesta 0/15
fotogrammi buoni, 100 e 150 us 15/15). Non tocca nessuna patch della serie inviata (ipu6 isys non e' nostro). Da proporre a
linux-media dopo la prova con il modulo ricompilato (finora provato solo l'equivalente da user space).


## 0010: riautenticazione del firmware al risveglio senza runtime PM dei figli (binario 5-G)
Patch LOCALE, non della serie inviata: `ipu6.c`, `ipu6_resume()`. Dopo ogni S3 le fotocamere erano morte ("Failed to get runtime PM", poi
"isys port open ready failed 0" / "Device close failure -16"): `ipu6_resume()` chiamava `pm_runtime_resume_and_get()` sul figlio psys e, se
falliva, tornava senza autenticare il firmware (secure mode). Causa DEDOTTA dal codice 7.3 (non provata con un tracciamento: il log non ha il
codice d'errore): psys non ha driver ne' callback di sleep di sistema, quindi il PM core lo tratta in "direct complete" (`no_pm_callbacks`);
`device_suspend()` ne disabilita il runtime PM (`drivers/base/power/main.c`, riga ~1985) e solo il suo `device_resume()` lo riabilita (riga
~1140), dopo il `resume` del padre PCI (isys, suo genitore di dispositivo, ha callback e ci fa da sincronizzatore: `dpm_wait_for_superior`)
=> -EACCES. In piu' il percorso originale non inizializza la MMU di psys, che il CSE usa per leggere la pkg dir (la probe lo fa).
Correzione: `ipu6_resume_authenticate()` alimenta isys e psys con `ipu6_buttress_power()`, fa `ipu6_mmu_hw_init(psys->mmu)`, `ipu6_buttress_authenticate()`,
cleanup e spegne i domini che il runtime PM dava per sospesi; non fa nulla se in non-secure mode o se il CSE ha tenuto il firmware (`auth_done`).
Upstream: nessuna correzione trovata (ricerca 2026-12-06; stesso codice in ipu7; intel/ipu6-drivers#381; ramo Surface turbineBMW 0035 per
l'ibernazione, stessa idea). Prova sul tablet: `script/prove/prova-fotocamere-sospensione.sh`. Compilata fuori albero contro `kernel/out`
(`intel-ipu6.ko`, `intel-ipu6-isys.ko`): nessun avviso. Da fare dopo la prova: riga `Fixes:` e invio a linux-media.

## 0011: sensori spenti e riaccesi attorno alla sospensione di sistema (binario 5-G, seconda parte)
Patch LOCALE, da portare nella serie dei driver dell'utente (chuwi-hi10x1-cameras, `patches/wip/driver-v2/`: stesso blocco `dev_pm_ops`).
Scoperta con tablet-26 (2026-12-06): con la 0010 il firmware si riautentica e la frontale funziona dopo la S3, la posteriore no
("gc8034 ... Error writing reg 0x00f2: -121", "stream on Intel IPU6 CSI2 1 failed with -121") fino al riavvio. Causa: il provider HAL
libcamera tiene aperto il subdev del dw9714; il device link di ipu-bridge (VCM consumer -> sensore supplier) tiene il gc8034 runtime
active; i driver avevano solo RUNTIME_PM_OPS, quindi attraverso la S3 il sensore perde l'alimentazione senza che il driver lo sappia.
Correzione: `SYSTEM_SLEEP_PM_OPS(pm_runtime_force_suspend, pm_runtime_force_resume)` in gc5035 e gc8034. Revisore: APPROVATO (caso limite
noto: sospensione annullata da isys con stream aperto -> lo stream va riavviato dall'app). Consegna per la sessione dei driver:
`/media/CHUWI-ANDROID/CONSEGNA-driver-sospensione.md`.
