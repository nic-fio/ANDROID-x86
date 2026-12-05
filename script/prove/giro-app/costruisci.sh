#!/usr/bin/env bash
# Costruisce l'immagine del binario 4-C dal worktree del binario e ne copia i prodotti. Si lancia DENTRO il
# lucchetto di build (un solo comando, cosi' nessun altro tocca l'albero AOSP nel frattempo):
#   script/coda-build.sh 4-C -- bash /media/CHUWI-ANDROID/lavoro/4-C/progetto/script/prove/giro-app/costruisci.sh
# in background con l'uscita su file:
#   nohup script/coda-build.sh 4-C -- bash <questo script> >/media/CHUWI-ANDROID/lavoro/4-C/costruisci.log 2>&1 &
# Passi: 1) sincronizza.sh del worktree dentro AOSP; 2) applica-patch.sh; 3) lunch + m (stessi comandi di
# compila.sh, che qui non si puo' chiamare perche' passa a sua volta dalla coda: si bloccherebbe); 4) copia dei
# prodotti in lavoro/4-C/prodotti/ (super.img compreso: serve ad avvio-qemu.sh) e controllo dei pacchetti sulla
# cartella della build, con l'esito salvato in prodotti/controllo-pacchetti.out (la cartella copiata non ha i
# file che il controllo vuole: installed-files*.txt e il database di conformita').
# Il worktree si ricava da questo script (…/progetto/script/prove/giro-app/costruisci.sh).
set -Eeuo pipefail
LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
SELF=$(readlink -f "$0")
PROGETTO=$(readlink -f "$(dirname "$SELF")/../../..")
DEST=${COSTRUISCI_DEST:-$(dirname "$PROGETTO")/prodotti}
BERSAGLIO=chuwiandroid_x86_64-aosp_current-userdebug
USCITA=${OUT_DIR:-out}
case $USCITA in /*) ;; *) USCITA=$AOSP/$USCITA ;; esac
OUTP=$USCITA/target/product/chuwiandroid_x86_64

echo "=== costruisci.sh: $PROGETTO -> $DEST, inizio $(date '+%F %T') ==="
echo "-- 1. sincronizza"
bash "$PROGETTO/script/sincronizza.sh" "$PROGETTO"
echo "-- 2. patch di AOSP"
bash "$AOSP/vendor/chuwiandroid/patch-aosp/applica-patch.sh"
echo "-- 3. compilazione ($BERSAGLIO, $(nproc) lavori)"
bash -c 'cd "$1" || exit 1; source build/envsetup.sh || exit 1; lunch "$2" || exit 1; m -j"$3"' _ "$AOSP" "$BERSAGLIO" "$(nproc)" </dev/null
echo "-- 4. copia dei prodotti"
mkdir -p "$DEST"
for f in kernel kernel_cmdline.txt product.img ramdisk.img super_empty.img super.img system_dlkm.img system_ext.img system.img \
         userdata.img vendor.img vendor_ramdisk.img; do
    [ -e "$OUTP/$f" ] || { echo "manca $OUTP/$f"; exit 1; }
    cp --sparse=always "$OUTP/$f" "$DEST/$f"
done
echo "-- 5. controllo dei pacchetti sulla cartella della build"
bash "$PROGETTO/script/prove/controllo-pacchetti.sh" --richiedi-approvato --registro "$DEST/controllo-pacchetti.log" "$OUTP" \
    >"$DEST/controllo-pacchetti.out" 2>&1 || true
tail -n 3 "$DEST/controllo-pacchetti.out"
(cd "$DEST" && sha256sum kernel kernel_cmdline.txt product.img system.img system_ext.img vendor.img >SHA256-prodotti.txt)
echo "=== costruisci.sh: finito $(date '+%F %T') ==="
