#!/bin/bash
# compila-kernel-debian.sh — gira SUL SERVER (192.168.0.2), dalla coda di build:
#   script/coda-build.sh kernel-debian -- bash <cartella>/compila-kernel-debian.sh
# Compila Linux 7.3 vanilla (tag v7.3) con la configurazione del kernel Debian del tablet
# (ricostruita: config-base-debian-6.12.117.config + make olddefconfig) piu' le aggiunte per
# Android in container (aggiunte-android.config), versione 7.3.0-binder.
# Lavora in /media/CHUWI-ANDROID/lavoro/kernel-debian/: sorgenti in linux/ (clone condiviso del
# git di /media/CHUWI-KERNEL/linux-7.3, che resta intatto), prodotti in out/.
# Con SOLO_CONFIG=1 si ferma dopo la configurazione e le verifiche (prova rapida, senza compilare).
# Fine = ultima riga "FATTO" oppure un messaggio d'errore.
# Prodotti: out/{bzImage,modules.tar.zst,config,versione,confronto-moduli.txt}.

set -Eeuo pipefail

QUI=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DIR=/media/CHUWI-ANDROID/lavoro/kernel-debian
SRC=$DIR/linux
OUT=$DIR/out
ORIGINE=/media/CHUWI-KERNEL/linux-7.3
VERSIONE_ATTESA=7.3.0-binder
BASE=$QUI/config-base-debian-6.12.117.config
AGGIUNTE=$QUI/aggiunte-android.config
IN_USO=$DIR/moduli-7.3-in-uso.txt     # elenco dei moduli di /lib/modules/7.3 del tablet (facoltativo)

[ -r "$BASE" ] && [ -r "$AGGIUNTE" ] || { echo "mancano $BASE o $AGGIUNTE"; exit 1; }
mkdir -p "$DIR" "$OUT"

# 1. sorgenti: clone condiviso (leggero), tag v7.3 pulito
[ -d "$SRC/.git" ] || git clone -q -s -n "$ORIGINE" "$SRC"
cd "$SRC"
git checkout -q v7.3
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "albero sporco: mi fermo"; exit 1; }

# 2. configurazione: base + olddefconfig, poi le aggiunte, poi ritocchi di costruzione
cp "$BASE" .config
make olddefconfig >/dev/null 2>&1
cp .config "$OUT/config-dopo-base"
scripts/kconfig/merge_config.sh -m -O . .config "$AGGIUNTE" >/dev/null 2>&1
# ritocchi che non cambiano le funzioni (stessi della build -pinonce, provata sul tablet):
# nome versione, niente chiavi/firma dei moduli di Debian (che qui non esistono)
scripts/config --set-str LOCALVERSION "-binder" \
               --disable LOCALVERSION_AUTO \
               --set-str SYSTEM_TRUSTED_KEYS "" \
               --set-str SYSTEM_REVOCATION_KEYS "" \
               --disable MODULE_SIG_ALL \
               --set-str MODULE_SIG_KEY "certs/signing_key.pem"
make olddefconfig >/dev/null 2>&1
make syncconfig >/dev/null 2>&1

# 3. verifica: ogni riga delle aggiunte deve essere nella .config finale; poi i punti di sicurezza
KO=0
while IFS= read -r riga; do
    case "$riga" in CONFIG_*=*) ;; *) continue ;; esac
    grep -qxF "$riga" .config || { echo "[KO] non applicata: $riga (nel .config: $(grep -E "^(# )?${riga%%=*}[= ]" .config || echo assente))"; KO=1; }
done < "$AGGIUNTE"
for s in 'CONFIG_DRM_I915=m' 'CONFIG_DEBUG_INFO_BTF=y' 'CONFIG_FW_LOADER_COMPRESS_ZSTD=y' \
         'CONFIG_USER_NS=y' 'CONFIG_PSI=y' 'CONFIG_MEMFD_CREATE=y' \
         'CONFIG_DMABUF_HEAPS=y' 'CONFIG_USERFAULTFD=y' 'CONFIG_IPV6=y' 'CONFIG_OVERLAY_FS=m' \
         'CONFIG_TUN=m' 'CONFIG_VETH=m' 'CONFIG_BRIDGE=m' 'CONFIG_NF_TABLES=m'; do
    grep -qxF "$s" .config || { echo "[KO] atteso $s"; KO=1; }
done
[ "$KO" -eq 0 ] || { echo "configurazione incompleta: non compilo"; exit 1; }
REL=$(make -s kernelrelease)
[ "$REL" = "$VERSIONE_ATTESA" ] || { echo "versione inattesa: $REL"; exit 1; }
echo "configurazione ok, versione $REL"
cp .config "$OUT/config"
[ -z "${SOLO_CONFIG:-}" ] || { echo "SOLO_CONFIG: mi fermo prima di compilare"; exit 0; }

# 4. compilazione con tutti i core
make -j"$(nproc)"

# 5. prodotti
cp arch/x86/boot/bzImage "$OUT/bzImage"
rm -rf "$OUT/mod"
make modules_install INSTALL_MOD_PATH="$OUT/mod" INSTALL_MOD_STRIP=1
tar -C "$OUT/mod" -I zstd -cf "$OUT/modules.tar.zst" lib
# elenco dei moduli prodotti, confrontato con quello del kernel in uso (se c'e' l'elenco)
( cd "$OUT/mod/lib/modules/$REL" && sed 's#^kernel/##; s#\.ko$##; s#\.ko\.[a-z]*$##' modules.order | sort ) > "$OUT/moduli-prodotti.txt"
{
    echo "moduli prodotti: $(wc -l < "$OUT/moduli-prodotti.txt")"
    if [ -r "$IN_USO" ]; then
        echo "moduli del 7.3 in uso: $(wc -l < "$IN_USO")"
        echo "-- solo nel 7.3 in uso (mancano nel nuovo):"; comm -23 "$IN_USO" "$OUT/moduli-prodotti.txt"
        echo "-- solo nel nuovo (in piu'):";                comm -13 "$IN_USO" "$OUT/moduli-prodotti.txt"
    fi
} > "$OUT/confronto-moduli.txt"
rm -rf "$OUT/mod"
{ echo "$REL"; git log --oneline -1; } > "$OUT/versione"
( cd "$OUT" && sha256sum bzImage modules.tar.zst > SHA256SUMS )
ls -l "$OUT/bzImage" "$OUT/modules.tar.zst"
echo "FATTO"
