#!/bin/bash
# installa-kernel-binder.sh — sul TABLET, con sudo: mette il kernel 7.3.0-binder in
# /mnt/vmlinuz-new-binder, /mnt/initrd-new-binder e i moduli in /lib/modules/7.3.0-binder.
# Non tocca vmlinuz, initrd.img ne' startup.nsh, ne' /lib/modules/7.3.
# Adattato da INTEL-CAMERA/scripts/installa-kernel-prova.sh (controllo della versione cambiato).
# Prima si copiano i prodotti (compilati sul server) in una cartella del tablet, per esempio:
#   mkdir -p ~/kernel-prova/binder && scp 192.168.0.2:/media/CHUWI-ANDROID/lavoro/kernel-debian/out/{bzImage,modules.tar.zst,versione,SHA256SUMS} ~/kernel-prova/binder/
# Poi la ESP: sudo mount /dev/sda1 /mnt
#
# Uso:  sudo bash banco/kernel-debian/installa-kernel-binder.sh ~/kernel-prova/binder

set -eu

SRC="${1:?cartella con bzImage, modules.tar.zst, versione}"
SUFF=-binder
ESP=/mnt
VERSIONE=7.3.0-binder

[ "$(id -u)" -eq 0 ] || { echo "serve root: sudo $0 $*"; exit 1; }
[ "$(findmnt -no SOURCE,FSTYPE $ESP)" = "/dev/sda1 vfat" ] ||
    { echo "$ESP non e' la ESP (/dev/sda1 vfat) montata: sudo mount /dev/sda1 /mnt"; exit 1; }
for f in bzImage modules.tar.zst versione; do
    [ -r "$SRC/$f" ] || { echo "manca $SRC/$f"; exit 1; }
done
[ -r "$SRC/SHA256SUMS" ] && { (cd "$SRC" && sha256sum -c SHA256SUMS) || { echo "somme di controllo errate"; exit 1; }; }
REL=$(head -1 "$SRC/versione")
[ "$REL" = "$VERSIONE" ] || { echo "versione strana: $REL (attesa $VERSIONE)"; exit 1; }
# il kernel in uso e' 7.3: la cartella dei suoi moduli non deve mai essere toccata
[ "$REL" != "$(uname -r)" ] || { echo "$REL e' il kernel in esecuzione: non sovrascrivo i suoi moduli"; exit 1; }

# 1. moduli. /lib e' un link a usr/lib (merged-usr): scompattare su / con tar rischia di
#    sostituire il link con una cartella vera. Si scompatta a parte e si copia solo la cartella
#    della versione.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
tar -C "$TMP" -I zstd -xf "$SRC/modules.tar.zst"
[ -d "$TMP/lib/modules/$REL" ] || { echo "archivio senza lib/modules/$REL"; exit 1; }
rm -rf "/lib/modules/$REL"
cp -a "$TMP/lib/modules/$REL" /lib/modules/
depmod -a "$REL"
echo "moduli: /lib/modules/$REL ($(du -sh "/lib/modules/$REL" | cut -f1))"

# 2. initrd, prima in /tmp per misurarlo: la ESP ha spazio limitato
mkinitramfs -o "$TMP/initrd" "$REL"
need=$(( $(stat -c %s "$TMP/initrd") + $(stat -c %s "$SRC/bzImage") ))
old=0
for f in "$ESP/vmlinuz-new$SUFF" "$ESP/initrd-new$SUFF"; do
    [ -e "$f" ] && old=$((old + $(stat -c %s "$f")))
done
free=$(( $(df -B1 --output=avail $ESP | tail -1) + old ))
[ "$need" -lt $((free - 50*1024*1024)) ] ||
    { echo "ESP: servono $((need>>20)) MB, liberi $((free>>20)) MB: non copio"; exit 1; }

# 3. copia sulla ESP, con nomi nuovi
cp "$SRC/bzImage" "$ESP/vmlinuz-new$SUFF"
cp "$TMP/initrd"  "$ESP/initrd-new$SUFF"
sync
cmp "$SRC/bzImage" "$ESP/vmlinuz-new$SUFF"
cmp "$TMP/initrd"  "$ESP/initrd-new$SUFF"
ls -l "$ESP/vmlinuz-new$SUFF" "$ESP/initrd-new$SUFF"
df -h $ESP | tail -1

cat <<EOT

Installato $REL. Per avviarlo: riavviare, alla UEFI Shell premere ESC entro il conto alla
rovescia, e al prompt (fs0: o fs1:, quello dove c'e' vmlinuz: provare con "ls"):

  vmlinuz-new$SUFF initrd=initrd-new$SUFF root=UUID=bbf08cd1-b31b-4a2f-8f42-9659c613ae4a rw quiet hostname=CHUWI console=/dev/null net.ifnames=0 video=DSI-1:panel_orientation=right_side_up

(e' la riga attuale di startup.nsh con i nomi nuovi). Per tornare al kernel di prima basta
riavviare e lasciar scorrere startup.nsh. Dopo l'avvio: uname -r -> $REL e
grep binder /proc/filesystems -> binder.
EOT
