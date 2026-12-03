#!/usr/bin/env bash
# Prova (binario 2-J): rifa la corsa che il 2026-12-03 lasciava il Chuwi senza schermo con le voci "auto" e
# "in RAM", in modo deterministico. Prende i prodotti di una build e ne scrive una copia con la partizione
# vendor ritoccata in modo che il compositore parta PRIMA che la proprieta' vendor.hwc.drm.device sia impostata:
#   --vecchio  (predefinito) toglie la regola "on init" che imposta vendor.hwc.drm.device subito dopo la scelta
#              della scheda, e sposta la vecchia regola "on property:vendor.chuwi.gpu.card=*" (che init
#              esegue tardi, in coda) a "on property:sys.boot_completed=1": il caso peggiore dell'ordine di init
#   --nuovo    sposta allo stesso modo la sola regola "on property:", ma lascia la regola "on init" della
#              correzione: la corsa non deve avere effetto
# Senza la proprieta' il compositore usa /dev/dri/card% e si ferma al primo numero mancante: se la scheda
# firmware (simpledrm, card0) sparisce quando il driver vero (qui bochs) prende il controllo, non trova nulla.
# Si usa poi crea-immagine-live.sh sulla cartella scritta e prova-live-schermo.sh --voci auto.
# uso: forza-corsa-hwc.sh [--vecchio|--nuovo] <prodotti> <cartella di uscita>   (ultima riga: "PRODOTTI: <cartella>")
# Tutto in uno "user namespace" (nessun sudo), come hal/schermo/prova/prepara-prodotti.sh; i prodotti originali non si toccano.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
MODO=vecchio
if [ "${1:-}" = --vecchio ] || [ "${1:-}" = --nuovo ]; then MODO=${1#--}; shift; fi
if [ -z "${CHUWI_NS:-}" ]; then
    exec env CHUWI_NS=1 unshare -Ur bash "$0" "--$MODO" "$@"
fi
[ $# -eq 2 ] || { sed -n '2,15p' "$0"; exit 2; }
PRODOTTI=$1
USCITA=$2
HOSTBIN=/media/CHUWI-ANDROID/aosp/out/host/linux-x86/bin
ALB=$USCITA/albero-vendor
for t in fsck.erofs mkfs.erofs; do [ -x "$HOSTBIN/$t" ] || { echo "manca $HOSTBIN/$t" >&2; exit 1; }; done
rm -rf "$ALB" "$USCITA/prodotti"
mkdir -p "$ALB" "$USCITA/prodotti"
"$HOSTBIN/fsck.erofs" --extract="$ALB" --preserve-perms --no-preserve-owner "$PRODOTTI/vendor.img" >"$USCITA/estrazione.log" 2>&1 || true
[ -d "$ALB/etc/init" ] || { echo "estrazione di vendor.img fallita (vedere $USCITA/estrazione.log)" >&2; exit 1; }
chmod -R u+rwX "$ALB"
RC=$ALB/etc/init/chuwi-gpu-scelta.rc
grep -q '^on property:vendor.chuwi.gpu.card=\*' "$RC" || { echo "manca la regola on property:vendor.chuwi.gpu.card in $RC" >&2; exit 1; }
# la regola "on property:" parte solo dopo boot_completed (compositore gia' partito da tempo)
sed -i 's/^on property:vendor.chuwi.gpu.card=\*$/on property:sys.boot_completed=1 \&\& property:vendor.chuwi.gpu.card=*/' "$RC"
if [ "$MODO" = vecchio ]; then
    # via la correzione: la regola "on init" che imposta vendor.hwc.drm.device subito
    python3 -I - "$RC" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
n = len(re.findall(r'^on init\n    setprop vendor\.hwc\.drm\.device .*\n', s, flags=re.M))
if n != 1:
    sys.exit("la regola on init di vendor.hwc.drm.device non c'e' in %s (trovate %d)" % (p, n))
open(p, "w").write(re.sub(r'^on init\n    setprop vendor\.hwc\.drm\.device .*\n', '', s, flags=re.M))
PY
fi
echo "=== regole di vendor.hwc.drm.device nei prodotti di prova ($MODO) ==="
grep -n -B1 'vendor.hwc.drm.device' "$RC" | grep -v '^--$' | grep -v '^[0-9]*-#' || true
FC=/media/CHUWI-ANDROID/aosp/out/target/product/chuwiandroid_x86_64/obj/ETC/file_contexts.bin_intermediates/file_contexts.bin
if [ -f "$FC" ] && cp "$FC" "$USCITA/file_contexts.bin" && "$HOSTBIN/mkfs.erofs" -zlz4hc -T 1230768000 --mount-point /vendor \
    --file-contexts "$USCITA/file_contexts.bin" "$USCITA/prodotti/vendor.img" "$ALB" >"$USCITA/mkfs.log" 2>&1; then
    echo "vendor.img con le etichette SELinux di AOSP"
else
    echo "mkfs.erofs con le etichette fallito (vedere $USCITA/mkfs.log)" >&2
    exit 1
fi
for f in "$PRODOTTI"/*; do
    n=$(basename "$f")
    [ "$n" = vendor.img ] || ln "$f" "$USCITA/prodotti/$n" 2>/dev/null || cp -p "$f" "$USCITA/prodotti/$n"  # collegamenti fisici: crea-immagine-live.sh misura i file con stat, i link simbolici no
done
rm -rf "$ALB"
echo "PRODOTTI: $USCITA/prodotti"
