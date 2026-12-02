#!/usr/bin/env bash
# Prova in isolamento di script/scrivi-chiavetta.sh (binario 2-D). Sul server, come utente nicfio,
# senza root e senza toccare dischi veri: usa file come destinazione e un sysfs finto.
#   1. scrittura su un file e rilettura -> SI, e il file e' identico all'immagine;
#   2. un byte alterato dopo la scrittura (aggancio di prova) -> la verifica dice NO;
#   3. controlli di sicurezza su un sysfs finto: rifiutati nvme0n1, una partizione, il disco di /,
#      un disco SATA non rimovibile, uno con /home montata; accettati un USB rimovibile e uno USB
#      con il flag removable=0 (partizione automontata in /media da smontare); percorso completo
#      con conferma (giusta/sbagliata) e immagine piu' grande del disco;
#   4. --dal-server provato con un ssh finto (esegue in locale) e, se possibile, con ssh localhost.
# Opzioni: --immagine FILE (per i punti 1, 2, 4; predefinita: un file casuale da 24 MiB).
# Ultima riga: "PROVA SCRIVI CHIAVETTA: SI" oppure "PROVA SCRIVI CHIAVETTA: NO (<motivi>)".
set -u
PATH=$PATH:/usr/sbin:/sbin
DIR=$(dirname "$(readlink -f "$0")")
SCRIPT=$DIR/../scrivi-chiavetta.sh
IMMAGINE=""
while [[ $# -gt 0 ]]; do
    case $1 in
        -h|--help) sed -n '2,12p' "$0"; exit 0;;
        --immagine) IMMAGINE=$2; shift 2;;
        *) echo "uso: prova-scrivi-chiavetta.sh [--immagine FILE]" >&2; exit 2;;
    esac
done

BASE=/media/CHUWI-ANDROID/lavoro/2-D
[[ -d $BASE ]] || BASE=$(mktemp -d)
T=$BASE/prova-$$
mkdir -p "$T"
LOGD=/media/CHUWI-ANDROID/log; [[ -w $LOGD ]] || LOGD=$T
REGPROVA=$LOGD/prova-scrivi-chiavetta-$(date +%Y%m%d-%H%M%S).log
export CHUWI_LOG=$T/log
FALLITI=()
esito() { # esito <nome> <0|1 ok>
    if [[ $2 -eq 0 ]]; then echo "  OK    $1" | tee -a "$REGPROVA"; else echo "  FAIL  $1" | tee -a "$REGPROVA"; FALLITI+=("$1"); fi
}
trap 'rm -rf "$T"' EXIT

if [[ -z $IMMAGINE ]]; then
    IMMAGINE=$T/immagine.bin
    head -c $((24*1024*1024+777)) /dev/urandom >"$IMMAGINE"   # non multiplo di 4 MiB, apposta
fi
DIM=$(stat -c %s "$IMMAGINE")
RIF=$(sha256sum <"$IMMAGINE" | cut -d' ' -f1)
echo "immagine: $IMMAGINE ($DIM byte)" | tee "$REGPROVA"

ultima() { tail -n 1; }

# ---- 1. scrittura e rilettura su file ----
echo "[1] scrittura su file" | tee -a "$REGPROVA"
DST=$T/dst1.bin; head -c $((DIM + 5000)) /dev/zero >"$DST"   # destinazione piu' grande: la coda resta intatta
out=$("$SCRIPT" --prova-su-file "$DST" "$IMMAGINE" 2>&1); rc=$?
echo "$out" | tail -n 5 >>"$REGPROVA"
[[ $rc -eq 0 && $(echo "$out" | ultima) == "CHIAVETTA: SI" ]]; esito "scrittura e rilettura danno SI" $?
[[ $(head -c "$DIM" "$DST" | sha256sum | cut -d' ' -f1) == "$RIF" ]]; esito "il file scritto ha l'impronta dell'immagine" $?
[[ $(stat -c %s "$DST") -eq $((DIM + 5000)) ]]; esito "la destinazione non e' stata troncata" $?
[[ $("$SCRIPT" --stato) == "FINITO OK" ]]; esito "--stato dice FINITO OK" $?

# ---- 2. byte alterato dopo la scrittura ----
echo "[2] aggancio: byte alterato" | tee -a "$REGPROVA"
for off in 0 $((DIM / 2)) $((DIM - 1)); do
    DST=$T/dst2.bin; : >"$DST"
    out=$("$SCRIPT" --prova-su-file "$DST" --altera-dopo-scrittura "$off" "$IMMAGINE" 2>&1); rc=$?
    echo "$out" | tail -n 3 >>"$REGPROVA"
    [[ $rc -eq 1 && $(echo "$out" | ultima) == CHIAVETTA:\ NO* ]]; esito "byte $off alterato: verifica dice NO" $?
done
[[ $("$SCRIPT" --stato) == FALLITO:* ]]; esito "--stato dice FALLITO" $?

# ---- 3. sicurezza su sysfs finto ----
echo "[3] controlli di sicurezza (sysfs finto)" | tee -a "$REGPROVA"
S=$T/sys; DEVF=$T/dev; mkdir -p "$S/block" "$S/class/block" "$DEVF"
disco() { # disco <nome> <percorso-in-devices> <removable> <settori> [partizioni...]
    local n=$1 p=$2 r=$3 sz=$4; shift 4
    local dir=$S/devices/$p/block/$n; mkdir -p "$dir/device"
    echo "$r" >"$dir/removable"; echo "$sz" >"$dir/size"
    echo "FINTO" >"$dir/device/vendor"; echo "Disco-$n" >"$dir/device/model"
    ln -s "../devices/$p/block/$n" "$S/block/$n"
    local i
    for i in "$@"; do
        mkdir -p "$dir/$i"; echo 1 >"$dir/$i/partition"
        ln -s "../../devices/$p/block/$n/$i" "$S/class/block/$i"
    done
}
GRANDE=$(( (DIM / 512 + 100) * 2 ))
disco nvme0n1 pci0/nvme/nvme0 0 976773168 nvme0n1p1 nvme0n1p2
disco sda     pci0/ata1/host0  0 976773168 sda1
disco sdb     pci0/usb1/1-1    1 "$GRANDE" sdb1 sdb2
disco sdc     pci0/usb1/1-2    0 "$GRANDE" sdc1
disco sde     pci0/usb1/1-3    1 "$GRANDE" sde1
disco sdf     pci0/usb1/1-4    1 "$GRANDE" sdf1
disco sdg     pci0/usb1/1-5    1 "$GRANDE" sdg1
disco sdh     pci0/usb1/1-6    1 100 sdh1
disco sdd     pci0/ata2/host1  0 "$GRANDE" sdd1
disco mmcblk0 pci0/mmc/mmc0    0 100000 mmcblk0p1
M1=$T/mounts1; M2=$T/mounts2
cat >"$M1" <<EOF
proc /proc proc rw 0 0
/dev/nvme0n1p2 / ext4 rw 0 0
/dev/nvme0n1p1 /boot/efi vfat rw 0 0
/dev/sdf1 /home ext4 rw 0 0
/dev/sdg1 /media/nicfio/CHIAVETTA vfat rw 0 0
EOF
cat >"$M2" <<EOF
/dev/sde1 / ext4 rw 0 0
EOF
: >"$T/swaps"
chk() { CHUWI_SYSFS=$S CHUWI_MOUNTS=${2:-$M1} CHUWI_SWAPS=$T/swaps "$SCRIPT" --solo-controllo "$1" 2>&1; }
r() { [[ $(chk "$1" "${2:-}") == RIFIUTATO:* ]]; }
a() { [[ $(chk "$1" "${2:-}") == ACCETTATO:* ]]; }
r nvme0n1;              esito "nvme0n1 rifiutato" $?
r nvme0n1p2;            esito "partizione nvme0n1p2 rifiutata" $?
r /dev/nvme0n1p1;       esito "partizione /dev/nvme0n1p1 rifiutata" $?
chk sdb1 | grep -q "partizione"; esito "sdb1 (partizione di una chiavetta) rifiutata come partizione" $?
r sda;                  esito "sda (SATA interno) rifiutato" $?
r sdd;                  esito "sdd (SATA non rimovibile) rifiutato" $?
r mmcblk0;              esito "mmcblk0 rifiutato" $?
r loop0;                esito "loop0 rifiutato" $?
r sde "$M2";            esito "disco di / (anche se rimovibile) rifiutato" $?
chk sde "$M2" | grep -q "ospita /"; esito "il motivo e' 'ospita /'" $?
r sdf;                  esito "disco con /home montata rifiutato" $?
a sdh;                  esito "sdh (piccolo) passa il controllo del disco: la capacita' lo ferma dopo" $?
a sdb;                  esito "USB rimovibile sdb accettato" $?
a /dev/sdb;             esito "/dev/sdb accettato" $?
a sdc;                  esito "USB con removable=0 accettato" $?
a sdg;                  esito "USB con partizione automontata in /media accettato" $?
chk sdg | grep -q ACCETTATO; esito "(sdg) idem" $?
echo "/dev/sdb2 none swap sw 0 0" >"$T/swaps.txt"; { echo Filename; cat "$T/swaps.txt"; } >"$T/swaps2"
[[ $(CHUWI_SYSFS=$S CHUWI_MOUNTS=$M1 CHUWI_SWAPS=$T/swaps2 "$SCRIPT" --solo-controllo sdb 2>&1) == RIFIUTATO:* ]]; esito "disco con swap attivo rifiutato" $?
# senza / fra i montaggi non si accetta nulla
echo "proc /proc proc rw 0 0" >"$T/mounts3"
r sdb "$T/mounts3"; esito "senza / fra i montaggi nessun disco accettato" $?
# elenco
out=$(CHUWI_SYSFS=$S CHUWI_MOUNTS=$M1 CHUWI_SWAPS=$T/swaps "$SCRIPT" --elenca 2>&1)
{ echo "$out" | grep -q '/dev/sdb ' && ! echo "$out" | grep -q 'nvme0n1 ' && ! echo "$out" | grep -q '/dev/sda '; }; esito "--elenca mostra sdb e non nvme0n1/sda" $?
echo "$out" >>"$REGPROVA"

# percorso completo (con sudo disattivato e /dev finto): conferma, capacita'
echo "[3b] percorso completo con dev finto" | tee -a "$REGPROVA"
touch "$DEVF/sdb" "$DEVF/sdh"
run() { # run <dispositivo> <stdin> [opzioni]
    local dev=$1 in=$2; shift 2
    printf '%s\n' "$in" | CHUWI_SENZA_SUDO=1 CHUWI_SYSFS=$S CHUWI_DEV=$DEVF CHUWI_MOUNTS=$M1 CHUWI_SWAPS=$T/swaps \
        "$SCRIPT" "$IMMAGINE" "$dev" --non-correggi-gpt "$@" 2>&1
}
out=$(run sdb sdb); echo "$out" | tail -n 4 >>"$REGPROVA"
[[ $(echo "$out" | ultima) == "CHIAVETTA: SI" ]]; esito "conferma giusta: SI" $?
[[ $(head -c "$DIM" "$DEVF/sdb" | sha256sum | cut -d' ' -f1) == "$RIF" ]]; esito "il dispositivo finto ha i byte dell'immagine" $?
echo "$out" | grep -q "modello\|Disco-sdb"; esito "mostra il modello del disco" $?
rm -f "$DEVF/sdb"; touch "$DEVF/sdb"
out=$(run sdb pippo); [[ $(echo "$out" | ultima) == CHIAVETTA:\ NO* && ! -s $DEVF/sdb ]]; esito "conferma sbagliata: NO e nulla scritto" $?
out=$(run sdb "" --si-sono-sicuro); [[ $(echo "$out" | ultima) == "CHIAVETTA: SI" ]]; esito "--si-sono-sicuro salta la conferma" $?
out=$(run sdh sdh --si-sono-sicuro); echo "$out" | ultima | grep -q "piu' grande del disco"; esito "immagine piu' grande del disco: NO" $?
out=$(run nvme0n1 nvme0n1 --si-sono-sicuro); [[ $(echo "$out" | ultima) == CHIAVETTA:\ NO* ]]; esito "percorso completo: nvme0n1 rifiutato" $?
out=$(run sdb sdb --si-sono-sicuro </dev/null); [[ $(echo "$out" | ultima) == "CHIAVETTA: SI" ]]; esito "senza tty ma con --si-sono-sicuro funziona" $?
out=$(printf '' | CHUWI_SENZA_SUDO=1 CHUWI_SYSFS=$S CHUWI_DEV=$DEVF CHUWI_MOUNTS=$M1 CHUWI_SWAPS=$T/swaps "$SCRIPT" "$IMMAGINE" sdb 2>&1)
[[ $(echo "$out" | ultima) == CHIAVETTA:\ NO* ]]; esito "senza conferma e senza --si-sono-sicuro: NO" $?

# GPT di riserva: immagine GPT vera su un disco finto piu' grande, con la correzione (dopo la verifica)
echo "[3c] GPT di riserva" | tee -a "$REGPROVA"
if command -v sgdisk >/dev/null 2>&1; then
    GI=$T/gpt.img; head -c $((8*1024*1024)) /dev/zero >"$GI"; sgdisk -n 1:2048:+4M -c 1:prova "$GI" >/dev/null
    GRIF=$(sha256sum <"$GI" | cut -d' ' -f1)
    : >"$DEVF/sdb"
    out=$(printf 'sdb\n' | CHUWI_SENZA_SUDO=1 CHUWI_SYSFS=$S CHUWI_DEV=$DEVF CHUWI_MOUNTS=$M1 CHUWI_SWAPS=$T/swaps "$SCRIPT" "$GI" sdb 2>&1)
    echo "$out" | tail -n 4 >>"$REGPROVA"
    [[ $(echo "$out" | ultima) == "CHIAVETTA: SI" ]]; esito "immagine GPT su disco piu' grande: SI" $?
    echo "$out" | grep -q "sgdisk -e"; esito "la GPT di riserva e' stata spostata (dopo la verifica)" $?
    # la verifica e' avvenuta prima della correzione: ora i byte di LBA 1 sono cambiati, il resto no
    [[ $(head -c "$DIM" "$DEVF/sdb" | sha256sum | cut -d' ' -f1) != "$RIF" ]]; esito "(informativo) dopo sgdisk -e l'impronta dell'immagine non coincide piu', come documentato" 0
    sgdisk -v "$DEVF/sdb" 2>&1 | grep -qi "problems\|Caution" && ! sgdisk -v "$DEVF/sdb" 2>&1 | grep -q "No problems"; [[ $? -ne 0 ]]; esito "GPT valida dopo la correzione (sgdisk -v)" $?
else
    echo "  (sgdisk non disponibile: saltato)" | tee -a "$REGPROVA"
fi

# ---- 4. --dal-server ----
echo "[4] --dal-server" | tee -a "$REGPROVA"
cat >"$T/ssh-finto" <<'EOF'
#!/bin/bash
# ssh finto per le prove: ignora le opzioni e il server, esegue in locale l'ultimo argomento
for a; do ultimo=$a; done
exec bash -c "$ultimo"
EOF
chmod +x "$T/ssh-finto"
DST=$T/dst4.bin; : >"$DST"
out=$(CHUWI_SSH=$T/ssh-finto "$SCRIPT" --dal-server "$IMMAGINE" --prova-su-file "$DST" 2>&1); rc=$?
echo "$out" | tail -n 4 >>"$REGPROVA"
[[ $rc -eq 0 && $(echo "$out" | ultima) == "CHIAVETTA: SI" ]]; esito "--dal-server (ssh finto): SI" $?
[[ $(head -c "$DIM" "$DST" | sha256sum | cut -d' ' -f1) == "$RIF" ]]; esito "--dal-server: contenuto identico" $?
[[ ! -e "$T/immagine-copia" ]]; esito "nessuna copia locale dell'immagine" $?
DST=$T/dst4b.bin; : >"$DST"
out=$(CHUWI_SSH=$T/ssh-finto "$SCRIPT" --dal-server "$IMMAGINE" --prova-su-file "$DST" --altera-dopo-scrittura 100 2>&1)
[[ $(echo "$out" | ultima) == CHIAVETTA:\ NO* ]]; esito "--dal-server con byte alterato: NO" $?
out=$(CHUWI_SSH=$T/ssh-finto "$SCRIPT" --dal-server "$T/non-esiste" --prova-su-file "$DST" 2>&1)
[[ $(echo "$out" | ultima) == CHIAVETTA:\ NO* ]]; esito "--dal-server con file inesistente: NO" $?
# ssh vero verso localhost, se la chiave lo permette
if ssh -o BatchMode=yes -o ConnectTimeout=5 localhost true 2>/dev/null; then
    DST=$T/dst4c.bin; : >"$DST"
    out=$("$SCRIPT" --dal-server "$IMMAGINE" --server localhost --prova-su-file "$DST" 2>&1)
    echo "$out" | tail -n 4 >>"$REGPROVA"
    [[ $(echo "$out" | ultima) == "CHIAVETTA: SI" ]]; esito "--dal-server con ssh localhost vero: SI" $?
else
    echo "  (ssh localhost non disponibile senza password: provato solo con ssh finto)" | tee -a "$REGPROVA"
fi

echo "registro: $REGPROVA"
if [[ ${#FALLITI[@]} -eq 0 ]]; then echo "PROVA SCRIVI CHIAVETTA: SI"; exit 0; fi
echo "PROVA SCRIVI CHIAVETTA: NO (${#FALLITI[@]} controlli falliti: $(IFS=';'; echo "${FALLITI[*]}"))"
exit 1
