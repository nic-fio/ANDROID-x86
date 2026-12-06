# hal/webcam/ - modifiche fuori dai file propri (da integrare dalla sessione principale)

Tutto cio' che segue e' stato provato nel worktree 5-D (commit "INTEGRAZIONE: ..." per il punto 2); i punti 1, 3 e 4
non hanno codice, sono richieste o avvertenze.

## 1. device/pacchetti/elenco-approvato.txt
Il controllo dei pacchetti (`script/prove/controllo-pacchetti.sh`) conosce le voci `hal:` (eseguibili in `*/bin/hw/`).
Aggiungere una riga:

    hal:android.hardware.camera.provider-V1-external-service     # webcam USB, provider "external camera" di AOSP (hal/webcam, binario 5-D)

Lo strumento di prova `chuwi-webcam-prova` sta in `/system/bin` e solo nelle build userdebug/eng
(`PRODUCT_PACKAGES_DEBUG`): non e' ne' apk, ne' apex, ne' `hal:`.

## 2. grafica/sepolicy/hal_graphics.te  (gia' applicato nel worktree 5-D: commit "INTEGRAZIONE: grafica/sepolicy/hal_graphics.te ...")
`cameraserver` e `hal_camera_default` caricano il mapper gralloc (minigbm) dentro al loro processo, come fanno gia'
SurfaceFlinger e mediaswcodec, e quindi leggono le proprieta' `vendor.chuwi.gpu.*` (patch 0004) e `vendor.minigbm.*`.
Senza permesso compaiono rifiuti `avc: denied { read } ... vendor_chuwi_gpu_prop / vendor_chuwi_gfxdbg_prop` per
`cameraserver`. La modifica aggiunge i due domini alle due liste di `get_prop({...})`. Il file e' del componente
grafica (binario 1-F / chi lo possiede): la riga va riportata li'. Senza questa modifica il componente webcam funziona
(i rifiuti non fermano nulla: il valore di default viene usato) ma la prova segnala i rifiuti e li considera un difetto.

## 3. /odm/etc/ueventd.rc appartiene a hal/webcam
Il `ueventd.rc` di sistema importa `/vendor/etc/ueventd.rc` (componente "moduli") e `/odm/etc/ueventd.rc`. Per non
toccare il file dei moduli, la regola `/dev/video*  0660  system  camera` e' installata come
`$(TARGET_COPY_OUT_ODM)/etc/ueventd.rc`. Chi aggiungera' regole per le fotocamere integrate (binario 5-C,
`libcamera`) dovra' o aggiungerle in quel file (cambiando il percorso di installazione) o usare
`/vendor/etc/ueventd.rc` se il componente "moduli" lo permette: due `PRODUCT_COPY_FILES` verso lo stesso percorso
non si possono avere. Da decidere in fase di integrazione.

## 4. script/sincronizza.sh e cartella out/ condivisa
Avvertenze emerse costruendo in parallelo con altre sessioni (nessuna richiesta di modifica ai file altrui):
- `script/sincronizza.sh <progetto>` specchia anche `script/` e `kernel/` verso il server e puo' sovrascrivere le versioni
  piu' nuove di altre sessioni: io lo lancio su una cartella di collegamenti simbolici che contiene solo le parti che
  vanno in `aosp/` (vedi `/media/CHUWI-ANDROID/lavoro/5-D/costruisci.sh`).
- Anche dopo una sincronizzazione corretta, se un'altra build ha compilato con una versione piu' vecchia dello stesso
  file dopo la sua data di modifica, ninja considera aggiornato l'output (rsync conserva le date): mi e' successo con
  `hal_graphics.te` (la politica compilata non conteneva la modifica). Rimedio usato: `touch` dei file propri dopo la
  sincronizzazione. Per `sincronizza.sh` conviene fare lo stesso (o rsync senza `-t` per i file cambiati).
