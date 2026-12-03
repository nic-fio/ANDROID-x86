#!/usr/bin/env bash
# Prepara una cartella di "prodotti" (come out/target/product/<nome>/) di una build PRECEDENTE senza
# l'HAL sensori, aggiungendo alla sua vendor (erofs) il servizio sensori compilato, il suo .rc, il
# frammento VINTF e la tabella hwdb. Serve solo a provare il funzionamento in QEMU prima che l'immagine
# intera sia disponibile (SELinux permissive: i tipi del nostro dominio non sono nella policy di quella
# build). La prova che conta (SELinux enforcing) si fa con l'immagine intera. Gli originali non si toccano.
# Come hal/schermo/prova/prepara-prodotti.sh: vendor.img estratto con fsck.erofs e ricostruito con
# mkfs.erofs, poi un nuovo super.img con lpmake, tutto in uno "user namespace" (nessun sudo).
# uso: prepara-prodotti.sh <prodotti di base> <cartella di lavoro> <binario compilato> <cartella hal/sensori>
# Ultima riga: "PRODOTTI: <cartella>".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
if [ -z "${CHUWI_NS:-}" ]; then
    exec env CHUWI_NS=1 unshare -Ur bash "$0" "$@"
fi
[ $# -eq 4 ] || { echo "uso: prepara-prodotti.sh <prodotti di base> <cartella di lavoro> <binario compilato> <cartella hal/sensori>" >&2; exit 2; }
PRODOTTI=$1
LAV=$2
BINARIO=$3
SORGENTI=$4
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
rm -rf "$ALB/firmware"   # 3 GB di firmware inutili in QEMU
mkdir -p "$ALB/bin/hw" "$ALB/etc/init" "$ALB/etc/vintf/manifest" "$ALB/etc/chuwi-sensori"
cp "$BINARIO" "$ALB/bin/hw/android.hardware.sensors-service.chuwi"
chmod 755 "$ALB/bin/hw/android.hardware.sensors-service.chuwi"
# Librerie della vendor che il servizio richiede e la vendor di base non ha (le porta la build dei moduli
# di AOSP, nella vendor installata accanto al binario): android.hardware.sensors-V3-ndk, libfmq, ...
# $BINARIO deve stare in <prodotti compilati>/vendor/bin/hw/.
VENDOR_COMPILATA=$(dirname "$(dirname "$(dirname "$BINARIO")")")
da_fare=$(LC_ALL=C readelf -d "$BINARIO" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p')
fatte=" "
while [ -n "$da_fare" ]; do
    lib=${da_fare%%$'\n'*}
    if [ "$lib" = "$da_fare" ]; then da_fare=""; else da_fare=${da_fare#*$'\n'}; fi
    case "$fatte" in *" $lib "*) continue ;; esac
    fatte="$fatte$lib "
    if [ ! -e "$ALB/lib64/$lib" ] && [ -e "$VENDOR_COMPILATA/lib64/$lib" ]; then
        cp "$VENDOR_COMPILATA/lib64/$lib" "$ALB/lib64/$lib"
        echo "libreria aggiunta: $lib"
        # ...e le sue dipendenze
        da_fare="$da_fare"$'\n'"$(LC_ALL=C readelf -d "$ALB/lib64/$lib" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p')"
    fi
done
cp "$SORGENTI/dati/60-sensor.hwdb" "$ALB/etc/chuwi-sensori/60-sensor.hwdb"
cp "$SORGENTI/chuwi-sensori.xml" "$ALB/etc/vintf/manifest/chuwi-sensori.xml"
# Unica differenza dal .rc di produzione: il dominio hal_sensors_default non e' agganciato al binario in
# questa vendor (nessuna etichetta file_contexts nostra) e init rifiuta un servizio senza transizione di
# dominio, quindi il servizio parte nel dominio "su" della build userdebug.
sed 's|^service vendor.sensors-chuwi .*|&\n    seclabel u:r:su:s0|' "$SORGENTI/chuwi-sensori.rc" >"$ALB/etc/init/chuwi-sensori.rc"

echo "=== 2. nuova vendor.img (erofs) ==="
FC=$(ls /media/CHUWI-ANDROID/aosp/out/target/product/chuwiandroid_x86_64/obj/ETC/file_contexts.bin_intermediates/file_contexts.bin 2>/dev/null || true)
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
