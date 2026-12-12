#!/usr/bin/env bash
# Prova ripetibile del motore di installazione (app/installa/motore/chuwi-installa.c) SENZA root e senza AOSP:
# compila il motore per il server (gcc -static) e lo fa lavorare su una "radice di prova" (--radice-prova):
# /sys, /proc e /dev finti, con i dischi come file sparsi. Controlla:
#   - l'elenco: il disco sorgente (e un suo clone con lo stesso PARTUUID) mai elencati; ESCLUSO "troppo-piccolo:<byte>" per un disco
#     di un settore sotto lo spazio calcolato dalla sorgente (e DISCO per uno esattamente al limite, poi installato davvero),
#     aree boot/rpmb dell'eMMC, zram, loop, sola lettura, montato (disco e partizione), sotto device-mapper; tipi e modelli;
#   - i rifiuti di --installa (senza o con CANCELLA sbagliato, dischi esclusi, nomi strani): impronta della destinazione invariata;
#   - l'installazione su un disco da 20 GiB: GPT valida (sfdisk --verify, fdisk -l senza avvisi, tabella di riserva con CRC corretto),
#     partizioni e tipi come la sorgente (senza userdata/chuwi-log/chuwi-rapporti), GUID nuovi, contenuti identici (cmp),
#     userdata azzerata in testa, righe FASE/AVANZAMENTO ben formate e crescenti fino a 100, ultima riga ESITO: SI;
#   - la voce di avvio riscritta (--prova-voce): PARTUUID nuovo, niente chuwi.live/chuwi.installa/androidboot.chuwi_live, chuwi.installato=1 e androidboot.chuwi_installato=1.
# La voce si scrive dentro la FAT32 della ESP senza mount: qui si controlla con mtools e fsck.vfat -n; l'avvio vero dal disco
# installato e' nella prova QEMU (prova-installa-testo.sh). La destinazione sta in dev/block/ (come in Android), la sorgente in dev/.
# uso: prova-motore-installa.sh [--tieni]     (--tieni: non cancella la cartella di lavoro)
# Ultima riga: "PROVA MOTORE INSTALLA: SI" oppure "PROVA MOTORE INSTALLA: NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
DIR=$(dirname "$(readlink -f "$0")")
SRC=$DIR/../../app/installa/motore/chuwi-installa.c
[ "${1:-}" != "-h" ] && [ "${1:-}" != "--help" ] || { sed -n 2,15p "$0"; exit 0; }
TIENI=0; [ "${1:-}" = "--tieni" ] && TIENI=1
LAV=$(mktemp -d /media/CHUWI-ANDROID/lavoro/prova-motore.XXXXXX)
motivo="errore imprevisto"
trap 'rc=$?; if [ "$TIENI" -eq 0 ]; then rm -rf "$LAV"; fi; if [ "$rc" -ne 0 ]; then echo "PROVA MOTORE INSTALLA: NO ($motivo)"; fi' EXIT
fail() { motivo=$1; echo "ERRORE: $1" >&2; exit 1; }

gcc -static -O2 -Wall -Werror -Wno-format-truncation -o "$LAV/chuwi-installa" "$SRC" || fail "compilazione del motore"
M=$LAV/chuwi-installa
R=$LAV/radice
mkdir -p "$R/dev" "$R/proc/self" "$R/sys/class/block" "$R/sys/devices"
# numeri di dispositivo fissi e distinti (prima casuali: potevano coincidere con quelli "montati" 8:81/8:200 o fissi 8:48/8:128/8:144)
MINORE=219
: >"$R/proc/swaps"

# --- dischi finti ---
disco() { # nome GiB [ro] [modello] [tipo-mmc]
    local n=$1 g=$2 ro=${3:-0} mod=${4:-} ty=${5:-}
    truncate -s "${g}G" "$R/dev/$n"
    mkdir -p "$R/sys/class/block/$n/device"
    echo $((g * 2097152)) >"$R/sys/class/block/$n/size"
    echo "$ro" >"$R/sys/class/block/$n/ro"
    MINORE=$((MINORE + 1)); echo "8:$MINORE" >"$R/sys/class/block/$n/dev"
    [ -z "$mod" ] || echo "$mod" >"$R/sys/class/block/$n/device/model"
    [ -z "$ty" ] || echo "$ty" >"$R/sys/class/block/$n/device/type"
}
discosett() { # nome settori: disco dalla misura esatta
    local n=$1 st=$2
    truncate -s "$((st * 512))" "$R/dev/$n"
    mkdir -p "$R/sys/class/block/$n/device"
    echo "$st" >"$R/sys/class/block/$n/size"; echo 0 >"$R/sys/class/block/$n/ro"; MINORE=$((MINORE + 1)); echo "8:$MINORE" >"$R/sys/class/block/$n/dev"
}
piccolo() { # nome MiB
    truncate -s "${2}M" "$R/dev/$1"
    mkdir -p "$R/sys/class/block/$1"
    echo $(($2 * 2048)) >"$R/sys/class/block/$1/size"; echo 0 >"$R/sys/class/block/$1/ro"; MINORE=$((MINORE + 1)); echo "179:$MINORE" >"$R/sys/class/block/$1/dev"
}

# sorgente: GPT come quella della chiavetta (esp, super, 5 partizioni di sistema, userdata, metadata, chuwi-log, chuwi-rapporti)
UUID_ESP=11111111-2222-3333-4444-555555555555
disco sda 17
echo "SanDisk Ultra" >"$R/sys/class/block/sda/device/model"
mkdir -p "$R/sys/devices/pci0000:00/0000:00:14.0/usb1/1-1/block"
mv "$R/sys/class/block/sda" "$R/sys/devices/pci0000:00/0000:00:14.0/usb1/1-1/block/sda"
ln -s ../../devices/pci0000:00/0000:00:14.0/usb1/1-1/block/sda "$R/sys/class/block/sda"
PARTI=(esp:64 super:8 system:60 vendor:40 product:20 system_ext:20 system_dlkm:8 userdata:1 metadata:16 chuwi-log:32 chuwi-rapporti:40)
{
    echo "label: gpt"; echo "label-id: aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"; echo "unit: sectors"; echo "first-lba: 2048"
    inizio=2048
    for p in "${PARTI[@]}"; do
        n=${p%%:*}; m=${p##*:}
        tipo=0FC63DAF-8483-4772-8E79-3D69D8477DE4
        [ "$n" = esp ] && tipo=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
        [ "$n" = chuwi-rapporti ] && tipo=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
        u=""; [ "$n" = esp ] && u=", uuid=$UUID_ESP"
        echo "start=$inizio, size=$((m * 2048)), type=$tipo$u, name=\"$n\""
        inizio=$((inizio + m * 2048))
    done
} >"$LAV/sda.sfdisk"
sfdisk --no-reread --no-tell-kernel "$R/dev/sda" <"$LAV/sda.sfdisk" >/dev/null || fail "sfdisk della sorgente"
inizio=2048
for p in "${PARTI[@]}"; do
    n=${p%%:*}; m=${p##*:}
    if [ "$n" = esp ]; then
        mkfs.vfat -F 32 -n ESP -s 1 --offset 2048 "$R/dev/sda" $((m * 1024)) >/dev/null || fail "mkfs.vfat"
        printf 'title   AOSP Live\nsort-key 01\nlinux   /android/bzImage\ninitrd  /android/ramdisk.img\noptions chuwi.live=auto androidboot.boot_part_uuid=%s androidboot.verifiedbootstate=orange quiet loglevel=3 androidboot.chuwi_live=1 console=ttyS0\n' "$UUID_ESP" >"$LAV/android.conf"
        printf 'title   Installa AOSP Live\nsort-key 02\nlinux   /android/bzImage\ninitrd  /android/ramdisk.img\noptions chuwi.installa=1 androidboot.boot_part_uuid=%s\n' "$UUID_ESP" >"$LAV/installa.conf"
        printf 'default android.conf\ntimeout 5\neditor yes\n' >"$LAV/loader.conf"
        head -c 300000 /dev/urandom >"$LAV/bzImage"
        mt="$R/dev/sda@@1M"
        MTOOLS_SKIP_CHECK=1 mmd -i "$mt" ::/EFI ::/EFI/BOOT ::/loader ::/loader/entries ::/android
        MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$LAV/bzImage" ::/EFI/BOOT/BOOTX64.EFI
        MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$LAV/bzImage" ::/android/bzImage
        MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$LAV/loader.conf" ::/loader/loader.conf
        MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$LAV/android.conf" ::/loader/entries/android.conf
        MTOOLS_SKIP_CHECK=1 mcopy -i "$mt" "$LAV/installa.conf" ::/loader/entries/installa.conf
    else
        dd if=/dev/urandom of="$R/dev/sda" bs=1M seek=$((inizio / 2048)) count="$m" conv=notrunc status=none
    fi
    inizio=$((inizio + m * 2048))
done
# spazio necessario atteso, calcolato qui in modo indipendente: 1 MiB iniziale + partizioni copiate (MiB interi) + 2 GiB + 33 settori
copiato=0
for p in "${PARTI[@]}"; do
    case "${p%%:*}" in userdata|chuwi-log|chuwi-rapporti) ;; *) copiato=$((copiato + ${p##*:})) ;; esac
done
NEC_SETT=$(( (1 + copiato) * 2048 + 2 * 1024 * 2048 + 33 ))
NEC=$((NEC_SETT * 512))
echo "spazio necessario atteso: $NEC byte ($NEC_SETT settori)"
echo "androidboot.boot_part_uuid=$UUID_ESP quiet loglevel=3" >"$R/proc/cmdline"
cp --sparse=always "$R/dev/sda" "$R/dev/sdd" # clone con lo stesso PARTUUID della esp
mkdir -p "$R/sys/class/block/sdd/device"; cp "$R/sys/devices/pci0000:00/0000:00:14.0/usb1/1-1/block/sda/"{size,ro,dev} "$R/sys/class/block/sdd/"
echo 8:48 >"$R/sys/class/block/sdd/dev"; echo 0 >"$R/sys/class/block/sdd/ro"

disco nvme0n1 20 0 "QEMU NVMe Ctrl"
mkdir -p "$R/sys/class/block/nvme0n1/nvme0n1p1"; : >"$R/sys/class/block/nvme0n1/nvme0n1p1/partition"
mkdir -p "$R/sys/class/block/nvme0n1p1"; : >"$R/sys/class/block/nvme0n1p1/partition"
disco mmcblk0 8 0 "" MMC; echo "DF4064" >"$R/sys/class/block/mmcblk0/device/name"
piccolo mmcblk0boot0 4; piccolo mmcblk0boot1 4; piccolo mmcblk0rpmb 4
piccolo zram0 64; piccolo loop0 64
disco sdb 32 1 "Sola Lettura"
disco sdc 32 0 "Montato"; echo "1 0 8:200 / /mnt rw - ext4 /dev/sdc rw" >>"$R/proc/self/mountinfo"; echo 8:200 >"$R/sys/class/block/sdc/dev"
disco sde 32 0 "Sotto Dm"; mkdir -p "$R/sys/class/block/sde/holders/dm-0"
disco sdf 32 0 "Con Partizione Montata"; mkdir -p "$R/sys/class/block/sdf/sdf1" "$R/sys/class/block/sdf1"; : >"$R/sys/class/block/sdf/sdf1/partition"; : >"$R/sys/class/block/sdf1/partition"; echo 8:81 >"$R/sys/class/block/sdf1/dev"
echo "2 0 8:81 / /dati rw - vfat /dev/sdf1 rw" >>"$R/proc/self/mountinfo"
disco sdg 32 0 "Chiavetta Esterna"
mkdir -p "$R/sys/devices/pci0000:00/0000:00:14.0/usb1/1-2/block"
mv "$R/sys/class/block/sdg" "$R/sys/devices/pci0000:00/0000:00:14.0/usb1/1-2/block/sdg"
ln -s ../../devices/pci0000:00/0000:00:14.0/usb1/1-2/block/sdg "$R/sys/class/block/sdg"
discosett sdj $((NEC_SETT - 1)); echo "Appena Sotto" >"$R/sys/class/block/sdj/device/model"
discosett sdk "$NEC_SETT"; echo "Appena Sopra" >"$R/sys/class/block/sdk/device/model"
disco sdh 32 0 "Disco SATA"; mkdir -p "$R/sys/devices/pci0000:00/0000:00:17.0/ata1/host0/target0:0:0/0:0:0:0/block"
mv "$R/sys/class/block/sdh" "$R/sys/devices/pci0000:00/0000:00:17.0/ata1/host0/target0:0:0/0:0:0:0/block/sdh"
ln -s "../../devices/pci0000:00/0000:00:17.0/ata1/host0/target0:0:0/0:0:0:0/block/sdh" "$R/sys/class/block/sdh"

# la destinazione sta in dev/block/ (come in Android: il motore preferisce /dev/block/<nome>), la sorgente in dev/
mkdir -p "$R/dev/block"; mv "$R/dev/nvme0n1" "$R/dev/block/nvme0n1"
N=$R/dev/block/nvme0n1
head -c 4194304 /dev/urandom | dd of="$N" conv=notrunc status=none
head -c 4194304 /dev/urandom | dd of="$N" bs=1M seek=5120 conv=notrunc status=none
head -c 4194304 /dev/urandom | dd of="$N" bs=1M seek=$((20 * 1024 - 4)) conv=notrunc status=none
imp() { { head -c 67108864 "$1"; tail -c 67108864 "$1"; dd if="$1" bs=1M skip=5120 count=8 status=none; } | sha256sum | cut -d' ' -f1; }
imp_tutti() { for f in block/nvme0n1 sdb sdc sde sdf mmcblk0 sdj; do imp "$R/dev/$f"; done | sha256sum | cut -d' ' -f1; }
IMP0=$(imp_tutti); IMPSDA0=$(head -c 33554432 "$R/dev/sda" | sha256sum | cut -d' ' -f1)

# --- 1. elenco ---
"$M" --elenca --radice-prova "$R" >"$LAV/elenco.txt" 2>"$LAV/elenco.err" || fail "--elenca esce con errore: $(cat "$LAV/elenco.err")"
cat "$LAV/elenco.txt"
[ "$(tail -n 1 "$LAV/elenco.txt")" = 'ELENCO: SI' ] || fail "ultima riga dell'elenco non e' ELENCO: SI"
atteso() { grep -qxF -- "$1" "$LAV/elenco.txt" || fail "nell'elenco manca: $1"; }
atteso "DISCO nvme0n1 21474836480 nvme QEMU NVMe Ctrl"
atteso "DISCO sdg 34359738368 usb Chiavetta Esterna"
atteso "DISCO sdh 34359738368 sata Disco SATA"
atteso "ESCLUSO sda sorgente"
grep -q '^DISCO sda ' "$LAV/elenco.txt" && fail "la sorgente sda e' elencata come disco"
grep -q '^DISCO sdd ' "$LAV/elenco.txt" && fail "il clone sdd (stesso PARTUUID) e' elencato come disco"
atteso "ESCLUSO sdd sorgente"
atteso "DISCO mmcblk0 8589934592 emmc DF4064"
atteso "ESCLUSO sdj troppo-piccolo:$NEC"
atteso "DISCO sdk $NEC altro Appena Sopra"
grep -q '^DISCO sdj ' "$LAV/elenco.txt" && fail "il disco appena sotto il necessario e' elencato come adatto"
atteso "ESCLUSO mmcblk0boot0 area-speciale-mmc"
atteso "ESCLUSO mmcblk0boot1 area-speciale-mmc"
atteso "ESCLUSO mmcblk0rpmb area-speciale-mmc"
atteso "ESCLUSO zram0 virtuale"
atteso "ESCLUSO loop0 virtuale"
atteso "ESCLUSO sdb sola-lettura"
atteso "ESCLUSO sdc montato"
atteso "ESCLUSO sde in-uso"
atteso "ESCLUSO sdf montato"
grep -q 'nvme0n1p1' "$LAV/elenco.txt" && fail "una partizione compare nell'elenco"
echo "[ok] elenco"

# La regola "sorgente" scatta prima di "in uso" e della dimensione (la chiavetta e' piu' piccola del necessario: mai "troppo-piccolo").
# Per provarla senza la dimensione, un clone della sorgente da 32 GiB con lo stesso PARTUUID:
truncate -s 32G "$R/dev/sdi"; dd if="$R/dev/sda" of="$R/dev/sdi" bs=1M count=330 conv=notrunc status=none
mkdir -p "$R/sys/class/block/sdi"; echo $((32 * 2097152)) >"$R/sys/class/block/sdi/size"; echo 0 >"$R/sys/class/block/sdi/ro"; echo 8:128 >"$R/sys/class/block/sdi/dev"
"$M" --elenca --radice-prova "$R" >"$LAV/elenco2.txt" || fail "--elenca con il clone"
[ "$(grep -cxF 'ESCLUSO sdi sorgente' "$LAV/elenco2.txt" || true)" -eq 1 ] || fail "il clone da 32 GiB (stesso PARTUUID) non e' escluso come sorgente"
"$M" --installa sdi --conferma CANCELLA --radice-prova "$R" >"$LAV/sdi.txt" 2>/dev/null && fail "installazione sul clone della sorgente riuscita"
[ "$(tail -n 1 "$LAV/sdi.txt")" = 'ESITO: NO (disco-escluso-sorgente)' ] || fail "clone: esito inatteso: $(tail -n 1 "$LAV/sdi.txt")"
# clone della sorgente PIU' PICCOLO del necessario (1 GiB): "sorgente", mai "troppo-piccolo"
truncate -s 1G "$R/dev/sdl"; dd if="$R/dev/sda" of="$R/dev/sdl" bs=1M count=330 conv=notrunc status=none
mkdir -p "$R/sys/class/block/sdl"; echo $((1 * 2097152)) >"$R/sys/class/block/sdl/size"; echo 0 >"$R/sys/class/block/sdl/ro"; echo 8:144 >"$R/sys/class/block/sdl/dev"
"$M" --elenca --radice-prova "$R" >"$LAV/elenco3.txt" || fail "--elenca con il clone piccolo"
[ "$(grep -cxF 'ESCLUSO sdl sorgente' "$LAV/elenco3.txt" || true)" -eq 1 ] || fail "il clone piccolo non e' escluso come sorgente"
grep -q 'ESCLUSO sdl troppo-piccolo' "$LAV/elenco3.txt" && fail "il clone piccolo e' uscito come troppo-piccolo"
"$M" --installa sdl --conferma CANCELLA --radice-prova "$R" >"$LAV/sdl.txt" 2>/dev/null && fail "installazione sul clone piccolo riuscita"
[ "$(tail -n 1 "$LAV/sdl.txt")" = 'ESITO: NO (disco-escluso-sorgente)' ] || fail "clone piccolo: esito inatteso: $(tail -n 1 "$LAV/sdl.txt")"
echo "[ok] clone della sorgente rifiutato"

# --- 2. rifiuti ---
rifiuta() { # attesa-sottostringa -- argomenti...
    local att=$1; shift
    if "$M" "$@" --radice-prova "$R" >"$LAV/r.txt" 2>"$LAV/r.err"; then fail "doveva rifiutare: $*"; fi
    case "$(tail -n 1 "$LAV/r.txt")" in "ESITO: NO ("*"$att"*")") ;; *) fail "esito inatteso per $*: $(tail -n 1 "$LAV/r.txt")" ;; esac
    grep -q '^FASE\|^AVANZAMENTO' "$LAV/r.txt" && fail "un rifiuto ha iniziato il lavoro: $*"
    return 0
}
rifiuta conferma-mancante --installa nvme0n1
rifiuta conferma-mancante --installa nvme0n1 --conferma cancella
rifiuta conferma-mancante --installa nvme0n1 --conferma "CANCELLA "
rifiuta conferma-mancante --installa nvme0n1 --conferma ""
rifiuta sorgente --installa sda --conferma CANCELLA
rifiuta sorgente --installa sdd --conferma CANCELLA
rifiuta "troppo-piccolo:$NEC" --installa sdj --conferma CANCELLA
rifiuta area-speciale-mmc --installa mmcblk0boot0 --conferma CANCELLA
rifiuta area-speciale-mmc --installa mmcblk0rpmb --conferma CANCELLA
rifiuta virtuale --installa zram0 --conferma CANCELLA
rifiuta virtuale --installa loop0 --conferma CANCELLA
rifiuta sola-lettura --installa sdb --conferma CANCELLA
rifiuta montato --installa sdc --conferma CANCELLA
rifiuta in-uso --installa sde --conferma CANCELLA
rifiuta montato --installa sdf --conferma CANCELLA
rifiuta "partizione" --installa nvme0n1p1 --conferma CANCELLA
rifiuta "non-valido" --installa ../etc --conferma CANCELLA
rifiuta "non-valido" --installa "nvme0n1 x" --conferma CANCELLA
rifiuta "" --installa inesistente --conferma CANCELLA
[ "$(imp_tutti)" = "$IMP0" ] || fail "un rifiuto ha modificato un disco"
[ "$(head -c 33554432 "$R/dev/sda" | sha256sum | cut -d' ' -f1)" = "$IMPSDA0" ] || fail "la sorgente e' cambiata"
echo "[ok] rifiuti: impronte dei dischi invariate"

# --- 3. installazione ---
"$M" --installa nvme0n1 --conferma CANCELLA --radice-prova "$R" >"$LAV/inst.txt" 2>"$LAV/inst.err" || { tail -n 3 "$LAV/inst.txt"; cat "$LAV/inst.err" >&2; fail "installazione fallita"; }
[ "$(tail -n 1 "$LAV/inst.txt")" = 'ESITO: SI' ] || fail "ultima riga dell'installazione non e' ESITO: SI"
grep -qv '^\(FASE [a-z_]*\|AVANZAMENTO [0-9]*\|ESITO: SI\)$' "$LAV/inst.txt" && fail "righe fuori formato: $(grep -v '^\(FASE [a-z_]*\|AVANZAMENTO [0-9]*\|ESITO: SI\)$' "$LAV/inst.txt" | sed -n '1,3p')"
prec=-1; nav=0
while read -r _ v; do
    [ "$v" -ge "$prec" ] || fail "avanzamento che torna indietro ($prec -> $v)"
    [ $((v - prec)) -le 1 ] || fail "salto di avanzamento ($prec -> $v)"
    prec=$v; nav=$((nav + 1))
done < <(grep '^AVANZAMENTO' "$LAV/inst.txt")
[ "$prec" -eq 100 ] || fail "l'avanzamento non arriva a 100"
[ "$nav" -ge 100 ] || fail "meno di 100 righe di avanzamento ($nav)"
FASI=$(grep '^FASE' "$LAV/inst.txt" | cut -d' ' -f2 | tr '\n' ' ')
echo "fasi: $FASI"
echo "[ok] uscita ben formata ($nav righe di avanzamento)"

sfdisk --verify "$N" >"$LAV/verify.txt" 2>&1 || { cat "$LAV/verify.txt"; fail "sfdisk --verify non passa"; }
fdisk -l "$N" >"$LAV/fdisk.txt" 2>&1 || fail "fdisk -l fallisce"
grep -qi 'mismatch\|corrupt\|backup\|wrong' "$LAV/fdisk.txt" && { cat "$LAV/fdisk.txt"; fail "fdisk -l segnala problemi"; }
grep -q 'Disklabel type: gpt' "$LAV/fdisk.txt" || fail "fdisk non vede una GPT"
python3 -I - "$N" <<'PY' || fail "tabella di riserva non valida"
import sys, struct, zlib
f = open(sys.argv[1], 'rb')
f.seek(0, 2); tot = f.tell() // 512
def hdr(lba):
    f.seek(lba * 512); h = bytearray(f.read(512))[:92]
    crc = struct.unpack_from('<I', h, 16)[0]; struct.pack_into('<I', h, 16, 0)
    assert h[:8] == b'EFI PART' and zlib.crc32(bytes(h)) == crc, 'crc intestazione %d' % lba
    cur, alt, first, last = struct.unpack_from('<QQQQ', h, 24)
    el, n, es, ecrc = struct.unpack_from('<QIII', h, 72)
    f.seek(el * 512); e = f.read(n * es)
    assert zlib.crc32(e) == ecrc, 'crc tabella %d' % lba
    return cur, alt, first, last, e
p = hdr(1); b = hdr(tot - 1)
assert p[0] == 1 and p[1] == tot - 1 and b[0] == tot - 1 and b[1] == 1, 'lba'
assert p[2:4] == b[2:4] == (34, tot - 34), 'utilizzabili'
assert p[4] == b[4], 'tabelle diverse'
f.seek(0); m = f.read(512); assert m[510:512] == b'\x55\xaa' and m[450] == 0xEE, 'mbr'
PY
echo "[ok] GPT valida, primaria e di riserva"

# confronto con la sorgente
sfdisk -d "$R/dev/sda" >"$LAV/sda.dump"; sfdisk -d "$N" >"$LAV/dst.dump"
righe() { grep '^/' "$1" | sed 's/ //g'; }
nomi_dst=$(righe "$LAV/dst.dump" | sed -n 's/.*name="\([^"]*\)".*/\1/p' | tr '\n' ' ')
[ "$nomi_dst" = "esp super system vendor product system_ext system_dlkm metadata userdata " ] || fail "partizioni di destinazione inattese: $nomi_dst"
did_src=$(sed -n 's/^label-id: //p' "$LAV/sda.dump"); did_dst=$(sed -n 's/^label-id: //p' "$LAV/dst.dump")
[ "$did_src" != "$did_dst" ] || fail "GUID di disco uguale alla sorgente"
while IFS= read -r riga; do
    n=$(sed -n 's/.*name="\([^"]*\)".*/\1/p' <<<"$riga")
    d_start=$(sed -n 's/.*start=\s*\([0-9]*\),.*/\1/p' <<<"$riga"); d_size=$(sed -n 's/.*size=\s*\([0-9]*\),.*/\1/p' <<<"$riga")
    d_tipo=$(sed -n 's/.*type=\([0-9A-F-]*\).*/\1/p' <<<"$riga"); d_uuid=$(sed -n 's/.*uuid=\([0-9A-F-]*\).*/\1/p' <<<"$riga")
    [ $((d_start % 2048)) -eq 0 ] || fail "$n non allineata a 1 MiB"
    srigaa=$(grep "name=\"$n\"" "$LAV/sda.dump")
    s_start=$(sed -n 's/.*start=\s*\([0-9]*\),.*/\1/p' <<<"$srigaa"); s_size=$(sed -n 's/.*size=\s*\([0-9]*\),.*/\1/p' <<<"$srigaa")
    s_tipo=$(sed -n 's/.*type=\([0-9A-F-]*\).*/\1/p' <<<"$srigaa"); s_uuid=$(sed -n 's/.*uuid=\([0-9A-F-]*\).*/\1/p' <<<"$srigaa")
    [ "$d_tipo" = "$s_tipo" ] || fail "tipo di $n diverso ($d_tipo / $s_tipo)"
    [ "$d_uuid" != "$s_uuid" ] || fail "GUID di $n uguale alla sorgente"
    if [ "$n" = userdata ]; then
        cmp -s -n $((16 * 1048576)) -i $((d_start * 512)) "$N" /dev/zero || fail "userdata non azzerata in testa"
        [ $(((d_size + d_start) * 512)) -gt $((20 * 1073741824 - 2 * 1048576)) ] || fail "userdata non arriva a fine disco"
        [ "$d_size" -gt $((15 * 2097152)) ] || fail "userdata troppo piccola"
    elif [ "$n" = esp ]; then
        [ "$d_size" = "$s_size" ] || fail "dimensione di esp diversa" # il contenuto cambia di proposito (voce di avvio): sezione 4
    else
        [ "$d_size" = "$s_size" ] || fail "dimensione di $n diversa"
        cmp -s -n $((s_size * 512)) -i "$((s_start * 512)):$((d_start * 512))" "$R/dev/sda" "$N" || fail "contenuto di $n diverso dalla sorgente"
    fi
done < <(grep '^/' "$LAV/dst.dump")
grep -q 'chuwi-log\|chuwi-rapporti' "$LAV/dst.dump" && fail "chuwi-log o chuwi-rapporti copiate"
echo "[ok] partizioni, tipi e contenuti come la sorgente, GUID nuovi, userdata vuota"
[ "$(head -c 33554432 "$R/dev/sda" | sha256sum | cut -d' ' -f1)" = "$IMPSDA0" ] || fail "la sorgente e' cambiata dopo l'installazione"

# --- 3b. disco esattamente al limite: l'installazione riesce, userdata e' esattamente 2 GiB ---
"$M" --installa sdk --conferma CANCELLA --radice-prova "$R" >"$LAV/limite.txt" 2>"$LAV/limite.err" || { tail -n 3 "$LAV/limite.txt"; cat "$LAV/limite.err" >&2; fail "installazione sul disco appena sufficiente fallita"; }
[ "$(tail -n 1 "$LAV/limite.txt")" = 'ESITO: SI' ] || fail "disco appena sufficiente: ultima riga non e' ESITO: SI"
sfdisk --verify "$R/dev/sdk" >"$LAV/verify-limite.txt" 2>&1 || { cat "$LAV/verify-limite.txt"; fail "sfdisk --verify non passa sul disco appena sufficiente"; }
UD_SETT=$(sfdisk -d "$R/dev/sdk" | grep 'name="userdata"' | sed -n 's/.*size=\s*\([0-9]*\),.*/\1/p')
[ "$UD_SETT" = $((2 * 1024 * 2048)) ] || fail "disco appena sufficiente: userdata di $UD_SETT settori invece di 2 GiB"
echo "[ok] disco appena sopra il necessario ($NEC byte): installazione riuscita, userdata = 2 GiB; appena sotto: rifiutato"

# --- 4. voce di avvio, riscritta dal motore dentro la FAT32 della ESP (nessun mount) ---
NUOVO=$(sed -n 's/.*type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, uuid=\([0-9A-F-]*\).*/\1/p' "$LAV/dst.dump" | tr 'A-F' 'a-f')
[ -n "$NUOVO" ] || fail "PARTUUID nuovo della esp non letto"
"$M" --prova-voce "$LAV/android.conf" "$NUOVO" >"$LAV/voce.txt" || fail "--prova-voce"
ESP_START=$(grep 'name="esp"' "$LAV/dst.dump" | sed -n 's/.*start=\s*\([0-9]*\),.*/\1/p')
ESP_SIZE=$(grep 'name="esp"' "$LAV/dst.dump" | sed -n 's/.*size=\s*\([0-9]*\),.*/\1/p')
MT="$N@@$((ESP_START * 512))"
MTOOLS_SKIP_CHECK=1 mtype -i "$MT" ::/loader/entries/android.conf >"$LAV/voce-reale.txt" || fail "android.conf non leggibile con mtools"
cat "$LAV/voce-reale.txt"
cmp -s "$LAV/voce.txt" "$LAV/voce-reale.txt" || fail "la voce scritta nella ESP non e' quella attesa"
MTOOLS_SKIP_CHECK=1 mdir -b -i "$MT" ::/loader/entries >"$LAV/entries.txt"
[ "$(wc -l <"$LAV/entries.txt")" -eq 1 ] && grep -q 'android.conf' "$LAV/entries.txt" || fail "loader/entries non ha la sola android.conf: $(cat "$LAV/entries.txt")"
MTOOLS_SKIP_CHECK=1 mtype -i "$MT" ::/loader/loader.conf >"$LAV/loader-reale.txt"
printf 'default android.conf\ntimeout 0\neditor yes\n' | cmp -s - "$LAV/loader-reale.txt" || fail "loader.conf inatteso: $(cat "$LAV/loader-reale.txt")"
MTOOLS_SKIP_CHECK=1 mtype -i "$MT" ::/EFI/BOOT/BOOTX64.EFI | cmp -s - "$LAV/bzImage" || fail "BOOTX64.EFI alterato"
MTOOLS_SKIP_CHECK=1 mtype -i "$MT" ::/android/bzImage | cmp -s - "$LAV/bzImage" || fail "android/bzImage alterato"
grep -q "androidboot.boot_part_uuid=$NUOVO" "$LAV/voce-reale.txt" || fail "voce: manca il PARTUUID nuovo"
grep -q "$UUID_ESP" "$LAV/voce-reale.txt" && fail "voce: c'e' ancora il PARTUUID vecchio"
grep -q 'chuwi.live\|chuwi.installa=\|androidboot.chuwi_live' "$LAV/voce-reale.txt" && fail "voce: parametri della live ancora presenti"
grep -q 'chuwi.installato=1' "$LAV/voce-reale.txt" || fail "voce: manca chuwi.installato=1"
grep -q 'androidboot.chuwi_installato=1' "$LAV/voce-reale.txt" || fail "voce: manca androidboot.chuwi_installato=1 (F4: init nasconde l'app)"
grep -qx 'title   AOSP Live' "$LAV/voce-reale.txt" || fail "voce: titolo sbagliato"
grep -q 'console=ttyS0' "$LAV/voce-reale.txt" || fail "voce: gli altri parametri non sono stati conservati"
[ "$(grep -c '^options' "$LAV/voce-reale.txt")" -eq 1 ] || fail "voce: options non unica"
# la FAT32 resta valida per fsck (prima e dopo: la ESP della sorgente e' il termine di paragone)
dd if="$R/dev/sda" of="$LAV/esp-src.img" bs=1M skip=1 count=64 status=none
dd if="$N" of="$LAV/esp-dst.img" bs=512 skip="$ESP_START" count="$ESP_SIZE" status=none
fsck.vfat -n "$LAV/esp-src.img" >"$LAV/fsck-src.txt" 2>&1 && echo "fsck sorgente: ok" || { echo "fsck sorgente: $(tail -n 2 "$LAV/fsck-src.txt" | tr '\n' ' ')"; }
fsck.vfat -n "$LAV/esp-dst.img" >"$LAV/fsck-dst.txt" 2>&1 || { cat "$LAV/fsck-dst.txt"; fail "fsck.vfat -n segnala problemi sulla ESP installata"; }
echo "[ok] voce di avvio riscritta nella FAT32 (mtools e fsck.vfat -n)"

# --- 5. errori chiari: la voce nuova non entra nei cluster della vecchia ---
# android.conf della sorgente portato a 1 cluster pieno (512 byte): la voce nuova (piu' lunga) non ci sta
base=$(printf 'title   X\nlinux   /android/bzImage\ninitrd  /android/ramdisk.img\noptions androidboot.boot_part_uuid=%s ' "$UUID_ESP")
pad=$(( 504 - ${#base} ))
{ printf '%s' "$base"; head -c "$pad" /dev/zero | tr '\0' 'x'; echo; } >"$LAV/android-lunga.conf"
[ "$(wc -c <"$LAV/android-lunga.conf")" -eq 505 ] || fail "preparazione della voce lunga ($(wc -c <"$LAV/android-lunga.conf") byte)"
MTOOLS_SKIP_CHECK=1 mcopy -o -i "$R/dev/sda@@1M" "$LAV/android-lunga.conf" ::/loader/entries/android.conf
MTOOLS_SKIP_CHECK=1 mtype -i "$R/dev/sda@@1M" ::/loader/entries/android.conf >"$LAV/lunga-letta.txt" || fail "lettura della voce lunga"
[ "$(grep -c 'xxxxx' "$LAV/lunga-letta.txt" || true)" -eq 1 ] || fail "preparazione della sorgente con voce lunga"
"$M" --installa nvme0n1 --conferma CANCELLA --radice-prova "$R" >"$LAV/lunga.txt" 2>"$LAV/lunga.err" && fail "installazione con voce troppo lunga riuscita"
case "$(tail -n 1 "$LAV/lunga.txt")" in "ESITO: NO ("*"voce-troppo-grande"*")") ;; *) fail "esito inatteso con voce lunga: $(tail -n 1 "$LAV/lunga.txt")" ;; esac
cmp -s -n 1048576 "$N" /dev/zero || fail "dopo l'errore il primo MiB del disco non e' vuoto (doveva restare senza tabella)"
echo "[ok] voce troppo grande: errore chiaro, disco lasciato senza tabella"

echo "PROVA MOTORE INSTALLA: SI"
