#!/usr/bin/env bash
# Prepara per prova-schermo.sh una cartella di "prodotti" (come out/target/product/<nome>/) con una
# partizione vendor ritoccata, SENZA toccare i prodotti originali (sola lettura) ne' l'albero AOSP:
#  - i file EDID di prova in /vendor/firmware/edid/ (drm.edid_firmware=<connettore>:edid/<file> li legge da li',
#    firmware_class.path=/vendor/firmware e' gia' sulla riga di comando del kernel);
#  - modo "prova" (prodotti senza il servizio compilato): il servizio chuwi-schermo-scelta come script che
#    lancia il binario statico per l'host (-DCHUWI_PROVA, che stampa) e ne copia l'esito nelle proprieta',
#    e il suo .rc (identico a quello di produzione) in /vendor/etc/init/;
#  - il resto del firmware (3 GB, inutile in QEMU) viene tolto per rendere piccola e veloce l'immagine.
# Parte da vendor.img (erofs) estratto con fsck.erofs e ricostruito con mkfs.erofs; poi un nuovo
# super.img con lpmake (stessi passaggi di kernel/componi-prodotti-prova.sh). Tutto in uno "user namespace"
# in cui l'utente appare come root (nessun sudo): i file della nuova vendor.img risultano di root.
#  - opzionale: un file IDC di prova per il touchscreen virtuale di QEMU ("QEMU Virtio MultiTouch"), in
#    /vendor/usr/idc/: serve a provare il valore di touch.orientation (vedere LEGGIMI.md, "Il tocco").
# uso: prepara-prodotti.sh <prodotti> <cartella di lavoro> <prova|vero> <cartella EDID> <binario statico|-> <rc> [<idc di prova>]
# Ultima riga: "PRODOTTI: <cartella>".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
if [ -z "${CHUWI_NS:-}" ]; then
    exec env CHUWI_NS=1 unshare -Ur bash "$0" "$@"
fi
[ $# -eq 6 ] || [ $# -eq 7 ] || { echo "uso: prepara-prodotti.sh <prodotti> <cartella di lavoro> <prova|vero> <cartella EDID> <binario statico|-> <rc> [<idc di prova>]" >&2; exit 2; }
IDC=${7:-}
PRODOTTI=$1
LAV=$2
MODO=$3
EDID=$4
STATICO=$5
RC=$6
HOSTBIN=/media/CHUWI-ANDROID/aosp/out/host/linux-x86/bin
USCITA=$LAV/prodotti
ALB=$LAV/albero-vendor

for t in fsck.erofs mkfs.erofs lpmake; do
    [ -x "$HOSTBIN/$t" ] || { echo "manca $HOSTBIN/$t" >&2; exit 1; }
done
rm -rf "$ALB" "$USCITA"
mkdir -p "$ALB" "$USCITA"

echo "=== 1. contenuto di vendor.img ==="
"$HOSTBIN/fsck.erofs" --extract="$ALB" --preserve-perms --no-preserve-owner "$PRODOTTI/vendor.img" >"$LAV/estrazione.log" 2>&1 || true
[ -d "$ALB/etc" ] || { echo "estrazione di vendor.img fallita (vedere $LAV/estrazione.log)" >&2; exit 1; }
chmod -R u+rwX "$ALB"
rm -rf "$ALB/firmware"
mkdir -p "$ALB/firmware/edid"
cp "$EDID"/*.bin "$ALB/firmware/edid/"
if [ -n "$IDC" ]; then
    mkdir -p "$ALB/usr/idc"
    cp "$IDC" "$ALB/usr/idc/QEMU_Virtio_MultiTouch.idc"
fi
if [ "$MODO" = prova ]; then
    mkdir -p "$ALB/etc/init"
    cp "$STATICO" "$ALB/bin/schermo-statico"
    cat >"$ALB/bin/chuwi-schermo-scelta" <<'EOF'
#!/system/bin/sh
# Prova: esegue il servizio compilato per l'host (-DCHUWI_PROVA, che stampa) e ne copia l'esito nelle proprieta'.
# (in produzione il binario legge da solo ro.boot.chuwi.rotazione; la versione per l'host la riceve come opzione)
R=$(getprop ro.boot.chuwi.rotazione)
/vendor/bin/schermo-statico --attesa-ms 6000 --stampa ${R:+--rotazione "$R"} 2>/dev/null | while IFS== read -r k v; do
    case "$k" in vendor.chuwi.schermo.*) setprop "$k" "$v" ;; esac
done
exit 0
EOF
    chmod 755 "$ALB/bin/chuwi-schermo-scelta" "$ALB/bin/schermo-statico"
    # Unica differenza dal .rc di produzione: il dominio chuwi_schermo_scelta non esiste nella policy di questi
    # prodotti (e init rifiuta di avviare un servizio senza transizione di dominio, anche in permissive), quindi
    # il servizio parte nel dominio "su" della build userdebug.
    sed 's|^service chuwi_schermo_scelta .*|&\n    seclabel u:r:su:s0|' "$RC" >"$ALB/etc/init/chuwi-schermo-scelta.rc"
fi

echo "=== 2. nuova vendor.img (erofs) ==="
# etichette SELinux: file_contexts.bin accanto ai prodotti (se la copia dei prodotti lo contiene: e' quello della
# loro stessa build), altrimenti quello dell'albero AOSP (solo se la build e' ferma e coincide con i prodotti)
FC=""
[ -f "$PRODOTTI/file_contexts.bin" ] && FC=$PRODOTTI/file_contexts.bin
[ -n "$FC" ] || FC=$(ls /media/CHUWI-ANDROID/aosp/out/target/product/chuwiandroid_x86_64/obj/ETC/file_contexts.bin_intermediates/file_contexts.bin 2>/dev/null || true)
if [ -n "$FC" ] && cp "$FC" "$LAV/file_contexts.bin" && "$HOSTBIN/mkfs.erofs" -zlz4hc -T 1230768000 --mount-point /vendor \
    --file-contexts "$LAV/file_contexts.bin" "$LAV/vendor.img" "$ALB" >"$LAV/mkfs.log" 2>&1; then
    echo "con le etichette SELinux di AOSP"
else
    echo "senza etichette SELinux (file_contexts.bin non utilizzabile; ammesso solo con SELinux permissive)"
    "$HOSTBIN/mkfs.erofs" -zlz4hc -T 1230768000 "$LAV/vendor.img" "$ALB" >"$LAV/mkfs.log" 2>&1 || { echo "mkfs.erofs fallito (vedere $LAV/mkfs.log)" >&2; exit 1; }
fi
echo "vendor.img: $(du -h "$LAV/vendor.img" | cut -f1)"

echo "=== 3. super.img con lpmake ==="
parts=(system system_dlkm system_ext product vendor)
gruppo=0
args=()
for p in "${parts[@]}"; do
    img=$PRODOTTI/$p.img
    [ "$p" != vendor ] || img=$LAV/vendor.img
    sz=$(stat -c %s "$img")
    gruppo=$((gruppo + sz))
    args+=(--partition "$p:readonly:$sz:chuwiandroid_dynamic_partitions" --image "$p=$img")
done
gruppo=$(((gruppo / 1048576 + 16) * 1048576))
"$HOSTBIN/lpmake" --metadata-size 65536 --super-name super --metadata-slots 2 \
    --device "super:$((gruppo + 8388608))" --group "chuwiandroid_dynamic_partitions:$gruppo" \
    "${args[@]}" --output "$USCITA/super.img"

echo "=== 4. cartella dei prodotti ==="
for f in "$PRODOTTI"/*; do
    n=$(basename "$f")
    case "$n" in super.img | vendor.img | system.img | system_ext.img | product.img | system_dlkm.img) continue ;; esac
    ln -s "$f" "$USCITA/$n"
done
rm -rf "$ALB"
echo "PRODOTTI: $USCITA"
