#!/usr/bin/env bash
# Compila lo stadio zero (live/stadio-zero/chuwi-live-init.c, statico) e ne fa un archivio cpio
# (lz4 legacy, come le ramdisk di Android: dopo segmenti lz4 il kernel non decodifica un segmento gzip) da accodare alle ramdisk: contiene /init (lo stadio zero) e /init.android (l'init di primo
# stadio di Android, preso dalla ramdisk dei prodotti). Da lanciare sul server.
# uso: costruisci-stadio-zero.sh <cartella dei prodotti> <archivio di uscita .cpio.lz4>
set -Eeuo pipefail
DIR=$(dirname "$(readlink -f "$0")")
LAVORO=/media/CHUWI-ANDROID
LZ4=${LZ4:-$LAVORO/aosp/out/host/linux-x86/bin/lz4}
[ $# -eq 2 ] || { echo "uso: $0 <cartella dei prodotti> <archivio di uscita .cpio.lz4>" >&2; exit 2; }
prodotti=$1
uscita=$2
[ -f "$prodotti/ramdisk.img" ] || { echo "manca $prodotti/ramdisk.img" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/rd" "$tmp/nuovo"
# ramdisk.img e' lz4 (o gzip) di un cpio newc con l'init di Android
if "$LZ4" -dc "$prodotti/ramdisk.img" >"$tmp/rd.cpio" 2>/dev/null && [ -s "$tmp/rd.cpio" ]; then :; else zcat "$prodotti/ramdisk.img" >"$tmp/rd.cpio"; fi
(cd "$tmp/rd" && cpio -idm --quiet init <"$tmp/rd.cpio")
[ -x "$tmp/rd/init" ] || { echo "la ramdisk dei prodotti non contiene /init" >&2; exit 1; }
cp "$tmp/rd/init" "$tmp/nuovo/init.android"
gcc -static -O2 -Wall -Werror -o "$tmp/nuovo/init" "$DIR/stadio-zero/chuwi-live-init.c"
strip "$tmp/nuovo/init"
# -Wno-format-truncation: i nomi troppo lunghi per i buffer sono scartati apposta (il motore controlla ogni nome)
gcc -static -O2 -Wall -Werror -Wno-format-truncation -o "$tmp/nuovo/chuwi-installa" "$DIR/../app/installa/motore/chuwi-installa.c"
strip "$tmp/nuovo/chuwi-installa"
mkdir -p "$tmp/nuovo/proc" "$tmp/nuovo/sys" "$tmp/nuovo/dev"
(cd "$tmp/nuovo" && find . | cpio -o -H newc --quiet --owner=0:0 | "$LZ4" -l -9 -c) >"$uscita"
echo "STADIO ZERO: OK $uscita ($(stat -c %s "$uscita") byte)"
