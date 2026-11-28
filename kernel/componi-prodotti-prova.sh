#!/usr/bin/env bash
# Prova di isolamento del binario 1-D (gate 1.3), PRIMA che il componente entri nell'albero AOSP:
# compone una cartella di "prodotti" come quella di out/target/product/<nome>/ ma col NOSTRO
# kernel e con una partizione vendor ricostruita a mano nel modo in cui lo fara' la build di AOSP
# (moduli senza simboli di debug in /vendor/lib/modules con gli indici di depmod e nessun elenco di
# caricamento, ueventd.rc, blocklist, firmware in /vendor/firmware). Poi la cartella si avvia con
# script/prove/moduli-automatici.sh o script/prove/avvio-qemu.sh.
# Parte da una copia delle immagini gia' compilate (sola lettura, copiate in <BASE>): non tocca mai
# l'albero AOSP. Da lanciare sul server come utente nicfio; non serve root.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
# Tutto gira dentro uno "user namespace" in cui l'utente corrente appare come root: cosi' i file
# della nuova vendor.img risultano di proprieta' di root (come in AOSP) senza usare sudo.
if [ -z "${CHUWI_NS:-}" ]; then
    exec env CHUWI_NS=1 unshare -Ur bash "$0" "$@"
fi

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
HOSTBIN=$AOSP/out/host/linux-x86/bin
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
PROGETTO=${PROGETTO:-$(dirname "$DIR")}
BASE=${BASE:-$LAVORO/lavoro/1-D/base}
PREBUILT=${CHUWI_MODULI_PREBUILT:-$LAVORO/lavoro/1-D/prebuilt/moduli}
USCITA=${USCITA:-$LAVORO/lavoro/1-D/prodotti-prova}
COMP=$PROGETTO/device/moduli

usage() {
    cat <<'EOF'
uso: componi-prodotti-prova.sh [--firmware completo|piccolo|nessuno]
     componi-prodotti-prova.sh --help

Compone in $USCITA (predefinita /media/CHUWI-ANDROID/lavoro/1-D/prodotti-prova) i file che
avvio-qemu.sh si aspetta: kernel, kernel_cmdline.txt, ramdisk.img, vendor_ramdisk.img, super.img,
userdata.img. Il kernel, i moduli, il firmware vengono da $CHUWI_MODULI_PREBUILT (predefinita
.../lavoro/1-D/prebuilt/moduli, prodotta da prepara-per-aosp.sh); ueventd.rc, blocklist e cmdline
dal componente device/moduli del progetto (PROGETTO, predefinito: la cartella sopra questo script).
Le immagini di partenza (system, system_ext, product, vendor, system_dlkm, ramdisk, vendor_ramdisk,
userdata) sono in $BASE (predefinita .../lavoro/1-D/base): copie di out/target/product/...

  --firmware   completo (predefinito): tutto il pacchetto; piccolo: solo e100/ (prova veloce);
               nessuno: niente /vendor/firmware
Stampa le dimensioni misurate (moduli, firmware, vendor, super). Ultima riga: "PRODOTTI: <cartella>".
EOF
}

errore_uso() {
    echo "componi-prodotti-prova.sh: $1" >&2
    exit 2
}

fw=completo
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --firmware)
        [ $# -eq 2 ] || errore_uso "--firmware richiede un valore"
        fw=$2
        case "$fw" in completo | piccolo | nessuno) ;; *) errore_uso "valore non valido: $fw" ;; esac
        ;;
    "") ;;
    *) errore_uso "parametro sconosciuto: $1 (provare --help)" ;;
esac

for f in system system_ext product system_dlkm ramdisk vendor_ramdisk userdata vendor; do
    [ -f "$BASE/$f.img" ] || { echo "manca $BASE/$f.img" >&2; exit 1; }
done
[ -f "$PREBUILT/kernel" ] || { echo "manca $PREBUILT/kernel (lanciare prepara-per-aosp.sh)" >&2; exit 1; }
for f in ueventd.rc blocklist.txt cmdline.txt; do [ -f "$COMP/$f" ] || { echo "manca $COMP/$f" >&2; exit 1; }; done
for t in debugfs mke2fs mkuserimg_mke2fs e2fsdroid lpmake depmod lz4; do [ -x "$HOSTBIN/$t" ] || { echo "manca $HOSTBIN/$t" >&2; exit 1; }; done

LAV=$(dirname "$USCITA")/composizione
STRIP=$(ls "$AOSP"/prebuilts/clang/host/linux-x86/clang-stable/bin/llvm-strip 2>/dev/null || true)
[ -n "$STRIP" ] || STRIP=$(command -v strip)
rm -rf "$LAV" "$USCITA"
mkdir -p "$LAV/albero" "$USCITA"

echo "=== 1. contenuto di vendor.img ==="
"$HOSTBIN/debugfs" -R "rdump / $LAV/albero" "$BASE/vendor.img" >/dev/null 2>&1 || true # i chown a gruppi non mappati falliscono: nessun danno
[ -d "$LAV/albero/etc" ] || { echo "rdump di vendor.img fallito" >&2; exit 1; }
chmod -R u+rwX "$LAV/albero"
rm -rf "$LAV/albero/lib/modules"
mkdir -p "$LAV/albero/lib/modules" "$LAV/albero/etc"

echo "=== 2. moduli (strip dei simboli di debug) e indici di depmod, come il Makefile di AOSP ==="
mkdir -p "$LAV/strip" "$LAV/depmod/lib/modules/0.0"
n=0
for ko in "$PREBUILT"/moduli/*.ko; do
    "$STRIP" -o "$LAV/strip/$(basename "$ko")" --strip-debug "$ko"
    n=$((n + 1))
done
echo "moduli: $n; non stripped $(du -sh "$PREBUILT/moduli" | cut -f1), stripped $(du -sh "$LAV/strip" | cut -f1)"
cp "$LAV"/strip/*.ko "$LAV/depmod/lib/modules/0.0/"
"$HOSTBIN/depmod" -b "$LAV/depmod" 0.0
sed -i -e 's|\([^: ]*lib/modules/[^: ]*\)|/\1|g' "$LAV/depmod/lib/modules/0.0/modules.dep"
cp "$LAV"/strip/*.ko "$LAV/albero/lib/modules/"
for f in modules.dep modules.alias modules.softdep; do
    cp "$LAV/depmod/lib/modules/0.0/$f" "$LAV/albero/lib/modules/$f"
done
: >"$LAV/albero/lib/modules/modules.load" # BOARD_VENDOR_KERNEL_MODULES_LOAD := false
awk <"$COMP/blocklist.txt" '/^#/ { print; next } NF == 0 { next } { $1 = $1; print }' >"$LAV/albero/lib/modules/modules.blocklist"
echo "indici: $(wc -l <"$LAV/albero/lib/modules/modules.dep") righe in modules.dep, $(grep -c '^alias ' "$LAV/albero/lib/modules/modules.alias") alias"

echo "=== 3. ueventd.rc e firmware ==="
cp "$COMP/ueventd.rc" "$LAV/albero/etc/ueventd.rc"
rm -rf "$LAV/albero/firmware"
case "$fw" in
    completo)
        [ -d "$PREBUILT/firmware" ] || { echo "manca $PREBUILT/firmware" >&2; exit 1; }
        cp -a "$PREBUILT/firmware" "$LAV/albero/firmware"
        [ ! -f "$PREBUILT/firmware.stamp" ] || cp "$PREBUILT/firmware.stamp" "$LAV/albero/firmware/.chuwi-linux-firmware"
        ;;
    piccolo)
        mkdir -p "$LAV/albero/firmware"
        cp -a "$PREBUILT/firmware/e100" "$LAV/albero/firmware/e100"
        ;;
    nessuno) ;;
esac
echo "firmware ($fw): $(du -sh "$LAV/albero/firmware" 2>/dev/null | cut -f1 || echo 0)"

echo "=== 4. nuova vendor.img (ext4, con le etichette SELinux di AOSP) ==="
FC=$AOSP/out/target/product/chuwiandroid_x86_64/obj/ETC/file_contexts.bin_intermediates/file_contexts.bin
[ -f "$FC" ] || { echo "manca $FC (file_contexts.bin della build)" >&2; exit 1; }
kb=$(du -sk "$LAV/albero" | cut -f1)
byte=$(( ((kb * 115 / 100) / 1024 + 64) * 1048576 ))
PATH=$HOSTBIN:$PATH "$HOSTBIN/mkuserimg_mke2fs" --journal_size 0 --label vendor --timestamp 1230768000 \
    --reserved_percent 0 "$LAV/albero" "$LAV/vendor.img" ext4 /vendor "$byte" "$FC" >/dev/null
echo "vendor.img: $(du -h "$LAV/vendor.img" | cut -f1) su disco (file da $((byte / 1048576)) MiB)"

echo "=== 5. super.img con lpmake ==="
parts=(system system_dlkm system_ext product vendor)
gruppo=0
args=()
for p in "${parts[@]}"; do
    img=$BASE/$p.img
    [ "$p" != vendor ] || img=$LAV/vendor.img
    sz=$(stat -c %s "$img")
    gruppo=$((gruppo + sz))
    args+=(--partition "$p:readonly:$sz:chuwiandroid_dynamic_partitions" --image "$p=$img")
done
gruppo=$(( (gruppo / 1048576 + 16) * 1048576 ))
"$HOSTBIN/lpmake" --metadata-size 65536 --super-name super --metadata-slots 2 \
    --device "super:$((gruppo + 8388608))" --group "chuwiandroid_dynamic_partitions:$gruppo" \
    "${args[@]}" --output "$LAV/super.img"
echo "super.img: $(du -h "$LAV/super.img" | cut -f1) su disco, $(stat -c %s "$LAV/super.img") byte (gruppo $gruppo)"

echo "=== 6. cartella dei prodotti ==="
cp "$PREBUILT/kernel" "$USCITA/kernel"
cp "$COMP/cmdline.txt" "$USCITA/kernel_cmdline.txt"
cp --sparse=always "$BASE/ramdisk.img" "$BASE/userdata.img" "$USCITA/"
# Ramdisk del fornitore (primo stadio) senza moduli: con il nostro kernel i driver dei dischi sono
# fissi, quindi la build di AOSP non ci mette alcun /lib/modules (frammento-board.mk).
mkdir -p "$LAV/vr"
"$HOSTBIN/lz4" -d -c "$BASE/vendor_ramdisk.img" | (cd "$LAV/vr" && cpio -idm --quiet)
rm -rf "$LAV/vr/lib"
(cd "$LAV/vr" && find . | cpio -o -H newc --owner=0:0 --quiet) | "$HOSTBIN/lz4" -l -9 -c >"$USCITA/vendor_ramdisk.img"
echo "vendor_ramdisk.img senza /lib/modules: $(du -h "$USCITA/vendor_ramdisk.img" | cut -f1)"
mv "$LAV/super.img" "$USCITA/super.img"
rm -rf "$LAV"
ls -la "$USCITA" | sed 's/^/  /'
echo "PRODOTTI: $USCITA"
