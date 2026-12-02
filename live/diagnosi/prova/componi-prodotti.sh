#!/usr/bin/env bash
# Prova di isolamento del binario 2-C (gate 2.2), PRIMA che il componente entri nella build di AOSP:
# compone una cartella di "prodotti" come out/target/product/chuwiandroid_x86_64/ con in piu' il
# servizio di diagnosi (script, regola init, regole SELinux, etichette). Non tocca l'albero AOSP e non
# usa la coda di build: parte dai prodotti gia' compilati (sola lettura) e dalla cartella di
# staging vendor/, rifa' solo la partizione vendor (erofs) e il super.img.
# Le regole SELinux si compilano con gli stessi strumenti e gli stessi comandi della build
# (m4 + checkpolicy + version_policy + secilc, ripresi da out/soong/build.*.ninja) con in piu' i
# nostri .te: se una regola e' sbagliata o viola un neverallow, qui la compilazione fallisce. Il
# precompiled_sepolicy di vendor viene tolto, cosi' init compila la politica all'avvio.
# In piu' (solo per la prova) aggiunge init.prova-guasto.rc: con androidboot.guasto=1 l'avvio si
# blocca prima dello zygote, per provare i registri di un avvio che non arriva alla home.
# Da lanciare sul server come utente nicfio; non serve root.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
# Tutto gira dentro uno "user namespace" in cui l'utente corrente appare come root (file della nuova
# vendor.img di proprieta' di root, come in AOSP) senza usare sudo.
if [ -z "${CHUWI_NS:-}" ]; then
    exec env CHUWI_NS=1 unshare -Ur bash "$0" "$@"
fi

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
OUTP=$AOSP/out/target/product/chuwiandroid_x86_64
HOSTBIN=$AOSP/out/host/linux-x86/bin
DIR=$(dirname "$(readlink -f "$0")")
COMP=$(dirname "$DIR") # live/diagnosi
USCITA=${USCITA:-$LAVORO/lavoro/2-C/prodotti-prova}
LAV=$(dirname "$USCITA")/composizione

usage() {
    cat <<'EOF'
uso: componi-prodotti.sh
     componi-prodotti.sh --help

Compone in $USCITA (predefinita /media/CHUWI-ANDROID/lavoro/2-C/prodotti-prova) i prodotti che
avvio-qemu.sh si aspetta (kernel, kernel_cmdline.txt, ramdisk.img, vendor_ramdisk.img, super.img,
userdata.img): quelli di out/target/product/chuwiandroid_x86_64 con la partizione vendor rifatta
(servizio di diagnosi, regole SELinux, init.prova-guasto.rc). Ultima riga: "PRODOTTI: <cartella>".
EOF
}
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    "") ;;
    *) echo "componi-prodotti.sh: parametro sconosciuto: $1" >&2; exit 2 ;;
esac

for t in mkfs.erofs lpmake sefcontext_compile checkpolicy secilc version_policy build_sepolicy lz4; do
    [ -x "$HOSTBIN/$t" ] || { echo "manca $HOSTBIN/$t" >&2; exit 1; }
done
[ -d "$OUTP/vendor/etc/selinux" ] || { echo "manca la cartella di staging $OUTP/vendor" >&2; exit 1; }
for f in chuwi-diagnosi.sh init.diagnosi.rc sepolicy/chuwi_diag.te sepolicy/file_contexts prova/init.prova-guasto.rc; do
    [ -f "$COMP/$f" ] || { echo "manca $COMP/$f" >&2; exit 1; }
done

rm -rf "$LAV" "$USCITA"
mkdir -p "$LAV" "$USCITA"
cd "$AOSP"

echo "=== 1. politica SELinux di vendor con i nostri .te (stessi comandi della build) ==="
NL=$LAV/newline
echo >"$NL"
NINJA=$(grep -l "^rule m.vendor_sepolicy.conf_android_common.conf" out/soong/build.chuwiandroid_x86_64.*.ninja | head -n 1)
[ -n "$NINJA" ] || { echo "regola vendor_sepolicy.conf non trovata in out/soong" >&2; exit 1; }
comando_ninja() { # $1 = prefisso della regola in out/soong (nome del modulo e, se serve, della regola)
    awk -v m="rule m.$1" 'index($0, m) == 1 { p = 1; next } /^rule / { p = 0 } p && /command =/ { sub(/^ *command = /, ""); print; exit }' "$NINJA"
}
I=out/soong/.intermediates/system/sepolicy
C1=$(comando_ninja vendor_sepolicy.conf_android_common.conf)
C2=$(comando_ninja vendor_sepolicy.unversioned.cil_android_common.)
C3=$(comando_ninja vendor_sepolicy.cil_android_common.mapping)
[ -n "$C1" ] && [ -n "$C2" ] && [ -n "$C3" ] || { echo "comandi di build della politica non trovati" >&2; exit 1; }
# nostri .te, in ordine; i percorsi dei risultati vanno nella cartella di lavoro
cp "$COMP/sepolicy/chuwi_diag.te" "$LAV/chuwi_diag.te"
# Se la build integrata include gia' il nostro .te (componente in vendor/chuwiandroid/diagnosi) lo si
# sostituisce con questa copia; altrimenti lo si inserisce prima delle dichiarazioni dei ruoli.
GIA=vendor/chuwiandroid/diagnosi/sepolicy/chuwi_diag.te
if [[ "$C1" == *"$GIA"* ]]; then
    C1=${C1//"$GIA"/"$LAV/chuwi_diag.te"}
else
    C1=${C1//"$I/vendor_sepolicy.conf/android_common/newline system/sepolicy/reqd_mask/roles_decl"/"$I/vendor_sepolicy.conf/android_common/newline $LAV/chuwi_diag.te $I/vendor_sepolicy.conf/android_common/newline system/sepolicy/reqd_mask/roles_decl"}
    [[ "$C1" == *"$LAV/chuwi_diag.te"* ]] || { echo "punto d'innesto dei .te non trovato nel comando" >&2; exit 1; }
fi
sub() { # sostituisce i percorsi dei risultati intermedi con quelli della cartella di lavoro
    local s=$1
    s=${s//"$I/vendor_sepolicy.conf/android_common/newline"/"$NL"}
    s=${s//"$I/vendor_sepolicy.conf/android_common/chuwiandroid_x86_64/vendor_sepolicy.conf"/"$LAV/vendor_sepolicy.conf"}
    s=${s//"$I/vendor_sepolicy.unversioned.cil/android_common/chuwiandroid_x86_64/vendor_sepolicy.unversioned.cil"/"$LAV/vendor_sepolicy.unversioned.cil"}
    s=${s//"$I/vendor_sepolicy.cil/android_common/chuwiandroid_x86_64/vendor_sepolicy.cil"/"$LAV/vendor_sepolicy.cil"}
    printf '%s' "$s"
}
for c in "$C1" "$C2" "$C3"; do
    eval "$(sub "$c")"
done
[ -s "$LAV/vendor_sepolicy.cil" ] || { echo "vendor_sepolicy.cil non prodotto" >&2; exit 1; }
grep -c "chuwi_diag" "$LAV/vendor_sepolicy.cil" | sed 's/^/righe di vendor_sepolicy.cil con chuwi_diag: /'

echo "=== 2. albero di vendor (collegamenti fissi ai file di staging, sola lettura) ==="
cp -al "$OUTP/vendor" "$LAV/albero"
metti() { # $1 = file di origine, $2 = destinazione relativa a albero, $3 = modo
    rm -f "$LAV/albero/$2"
    mkdir -p "$(dirname "$LAV/albero/$2")"
    cp "$1" "$LAV/albero/$2"
    chmod "$3" "$LAV/albero/$2"
}
aggiungi() { # $1 = file da accodare, $2 = destinazione relativa a albero
    cat "$LAV/albero/$2" "$1" >"$LAV/tmp.agg"
    rm -f "$LAV/albero/$2"
    mv "$LAV/tmp.agg" "$LAV/albero/$2"
}
metti "$COMP/chuwi-diagnosi.sh" bin/chuwi-diagnosi.sh 0755
metti "$COMP/init.diagnosi.rc" etc/init/init.diagnosi.rc 0644
metti "$COMP/prova/init.prova-guasto.rc" etc/init/init.prova-guasto.rc 0644
aggiungi "$COMP/sepolicy/file_contexts" etc/selinux/vendor_file_contexts
metti "$LAV/vendor_sepolicy.cil" etc/selinux/vendor_sepolicy.cil 0644
rm -f "$LAV"/albero/etc/selinux/precompiled_sepolicy*

echo "=== 3. etichette e partizione vendor (erofs) ==="
cat "$OUTP/system/etc/selinux/plat_file_contexts" "$LAV/albero/etc/selinux/vendor_file_contexts" >"$LAV/fc.txt"
for p in system_ext product; do
    f=$OUTP/$p/etc/selinux/${p}_file_contexts
    [ -f "$f" ] && cat "$f" >>"$LAV/fc.txt"
done
"$HOSTBIN/sefcontext_compile" -o "$LAV/fc.bin" "$LAV/fc.txt"
"$HOSTBIN/mkfs.erofs" -zlz4 --mount-point=/vendor --file-contexts="$LAV/fc.bin" -T 1230768000 "$LAV/vendor.img" "$LAV/albero" >/dev/null
echo "vendor.img: $(du -h "$LAV/vendor.img" | cut -f1)"

echo "=== 4. super.img con lpmake ==="
parts=(system system_dlkm system_ext product vendor)
gruppo=0
args=()
for p in "${parts[@]}"; do
    img=$OUTP/$p.img
    [ "$p" != vendor ] || img=$LAV/vendor.img
    sz=$(stat -c %s "$img")
    gruppo=$((gruppo + sz))
    args+=(--partition "$p:readonly:$sz:chuwiandroid_dynamic_partitions" --image "$p=$img")
done
gruppo=$(((gruppo / 1048576 + 16) * 1048576))
"$HOSTBIN/lpmake" --metadata-size 65536 --super-name super --metadata-slots 2 \
    --device "super:$((gruppo + 8388608))" --group "chuwiandroid_dynamic_partitions:$gruppo" \
    "${args[@]}" --output "$LAV/super.img"

echo "=== 5. cartella dei prodotti ==="
cp "$OUTP/kernel" "$OUTP/kernel_cmdline.txt" "$USCITA/"
cp --sparse=always "$OUTP/ramdisk.img" "$OUTP/vendor_ramdisk.img" "$OUTP/userdata.img" "$USCITA/"
mv "$LAV/super.img" "$USCITA/super.img"
rm -rf "$LAV"
ls -la "$USCITA" | sed 's/^/  /'
echo "PRODOTTI: $USCITA"
