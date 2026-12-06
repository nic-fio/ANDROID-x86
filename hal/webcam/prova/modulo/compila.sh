#!/usr/bin/env bash
# Compila il modulo chuwi_webcam_finta.ko FUORI ALBERO contro il kernel nostro, senza toccare
# /media/CHUWI-ANDROID/kernel (sola lettura): usa una copia piccola (circa 30 MB) dei soli file di
# configurazione e degli strumenti di compilazione (si crea da sola al primo uso).
# Uso: compila.sh <file .ko di uscita> [cartella kbuild]
#   cartella kbuild predefinita: /media/CHUWI-ANDROID/lavoro/5-D/kbuild/out
set -Eeuo pipefail
QUI=$(cd "$(dirname "$0")" && pwd)
K=/media/CHUWI-ANDROID/kernel
USCITA=${1:?uso: compila.sh <file .ko di uscita> [cartella kbuild]}
KB=${2:-/media/CHUWI-ANDROID/lavoro/5-D/kbuild/out}
if [ ! -f "$KB/.config" ]; then
    mkdir -p "$KB/arch/x86" "$KB/tools"
    for x in scripts include .config Module.symvers modules.builtin modules.builtin.modinfo; do cp -a "$K/out/$x" "$KB/"; done
    cp -a "$K/out/arch/x86/include" "$KB/arch/x86/"
    cp -a "$K/out/tools/." "$KB/tools/"
    printf 'export KBUILD_OUTPUT = %s\ninclude %s/src/Makefile\n' "$KB" "$K" >"$KB/Makefile"
    ln -sfn "$K/src" "$KB/source"
fi
B=$(mktemp -d -p "$(dirname "$KB")")
trap 'rm -rf "$B"' EXIT
cp "$QUI/chuwi_webcam_finta.c" "$QUI/Kbuild" "$B/"
make -C "$KB" M="$B" modules 1>&2
cp "$B/chuwi_webcam_finta.ko" "$USCITA"
echo "$USCITA"
