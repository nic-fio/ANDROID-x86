#!/usr/bin/env bash
# Prova d'avvio della live per le immagini con adb CHIUSO (amici e consegna, ro.adb.secure=1): in QEMU parte da una chiavetta
# virtuale (usb-storage su xhci, 8 GB di RAM, disco NVMe "interno" che non deve cambiare) e si legge solo la console seriale
# (l'immagine va creata con --console-seriale: console=ttyS0 loglevel=7). Controlla:
#   - la riga di init "processing action (sys.boot_completed=1)" entro il tempo limite (LIVE_ATTESA, predefinito 120 s di attesa);
#   - nessuna riga "aosp-live: ERRORE" dello stadio zero;
#   - nessun rifiuto avc che nomini un dominio o tipo chuwi (gli altri, kdevtmpfs compreso, si mostrano come avviso);
#   - con --consegna: nessun riferimento a chuwi-log, ne' al servizio chuwi_nera, chuwi_diag o chuwi_diag_raccogli;
#   - con --amici: nessun riferimento a Diagnostica (chuwi_diag_raccogli), a chuwi-rapporti o a Segnalibro (la scatola nera e chuwi-log restano);
#   - il disco NVMe interno e' identico prima e dopo (impronta).
# uso: prova-live-seriale.sh <live-seriale.img> [--consegna | --amici]
# Porta fittizia per i file di lavoro: LIVE_PORTA_ADB (predefinita 5581, solo per il nome della cartella). Nessun adb.
# Ultima riga: "LIVE SERIALE: SI (boot_completed a N s)" oppure "LIVE SERIALE: NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${LIVE_PORTA_ADB:-5581}
RUN=$LOG/prova-live-seriale-$PORTA.run
ATTESA=${LIVE_ATTESA:-120}
CONSEGNA=0
AMICI=0
IMG=""
for a in "$@"; do
    case $a in
        --consegna) CONSEGNA=1 ;;
        --amici) AMICI=1 ;;
        -h | --help) sed -n 2,14p "$0"; exit 0 ;;
        *) IMG=$a ;;
    esac
done
[ -f "$IMG" ] || { echo "uso: $0 <live-seriale.img> [--consegna | --amici]" >&2; exit 2; }
IMG=$(realpath "$IMG")
motivo="errore imprevisto"
ferma() {
    if [ -f "$RUN/qemu.pid" ]; then
        local p; p=$(cat "$RUN/qemu.pid"); kill "$p" 2>/dev/null || true
        for _ in $(seq 20); do kill -0 "$p" 2>/dev/null || break; sleep 0.5; done
        kill -9 "$p" 2>/dev/null || true; rm -f "$RUN/qemu.pid"
    fi
}
trap 'rc=$?; ferma; if [ "$rc" -ne 0 ]; then echo "LIVE SERIALE: NO ($motivo)"; fi' EXIT
ferma; rm -rf "$RUN"; mkdir -p "$RUN"
SERIALE=$RUN/seriale.log
INTERNO=$LAVORO/lavoro/2-A/interno.raw
[ -f "$INTERNO" ] || head -c 268435456 /dev/urandom >"$INTERNO"
prima=$(sha256sum "$INTERNO" | cut -d' ' -f1)
qemu-img create -q -f qcow2 -b "$IMG" -F raw "$RUN/chiave.qcow2"
cp /usr/share/OVMF/OVMF_VARS_4M.fd "$RUN/vars.fd"
cpu=()
v=$(tr -d '[:space:]' </sys/devices/cpu_core/cpus 2>/dev/null || true)
a=$(tr -d '[:space:]' </sys/devices/cpu_atom/cpus 2>/dev/null || true)
[ -n "$v" ] && [ -n "$a" ] && cpu=(taskset -c "$v")
"${cpu[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 8192 \
    -display none -vga std -no-reboot -rtc base=utc \
    -serial "file:$SERIALE" -monitor "unix:$RUN/monitor.sock,server,nowait" -pidfile "$RUN/qemu.pid" \
    -device virtio-rng-pci -netdev "user,id=rete0" -device virtio-net-pci,netdev=rete0 \
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd" -drive "if=pflash,format=raw,unit=1,file=$RUN/vars.fd" \
    -device qemu-xhci,id=xhci \
    -drive "file=$RUN/chiave.qcow2,if=none,id=chiave,format=qcow2,cache=unsafe" \
    -device usb-storage,drive=chiave,bus=xhci.0,id=chiavetta,bootindex=0 \
    -drive "file=$INTERNO,if=none,id=interno,format=raw,cache=unsafe" \
    -device nvme,drive=interno,serial=interno,id=nvme-interno \
    -daemonize || { motivo="QEMU non e' partito"; exit 1; }
echo "QEMU avviato (8192 MB, console: $SERIALE)"
t=0; fatto=0
while [ "$t" -lt "$ATTESA" ]; do
    if grep -q 'init: processing action (sys.boot_completed=1)' "$SERIALE" 2>/dev/null; then fatto=1; break; fi
    if grep -q 'aosp-live: ERRORE' "$SERIALE" 2>/dev/null; then motivo="errore dello stadio zero: $(grep -m1 'aosp-live: ERRORE' "$SERIALE" || true)"; exit 1; fi
    sleep 2; t=$((t + 2))
done
[ "$fatto" -eq 1 ] || { motivo="sys.boot_completed non comparso in $ATTESA s (console: $SERIALE)"; exit 1; }
sleep 3 # qualche secondo dopo il boot_completed per i rifiuti tardivi
ts=$(grep -m1 'init: processing action (sys.boot_completed=1)' "$SERIALE" | sed -E 's/^\[ *([0-9.]+)\].*/\1/')
echo "sys.boot_completed=1 a ${ts} s dall'avvio del kernel"
# rifiuti SELinux: quelli di kdevtmpfs (primo stadio) sono noti; i rifiuti che nominano un dominio o un tipo nostro (chuwi)
# fanno fallire la prova; gli altri si mostrano come avviso (es. ueventd su loop0 non ancora etichettato, all'avvio)
avc=$(grep -E 'avc: +denied' "$SERIALE" | grep -v 'comm="kdevtmpfs"' || true)
nostri=$(echo "$avc" | grep -i chuwi || true)
if [ -n "$nostri" ]; then echo "$nostri" | sed -n 1,10p; motivo="rifiuti avc che nominano chuwi ($(echo "$nostri" | wc -l))"; exit 1; fi
if [ -n "$avc" ]; then
    echo "ATTENZIONE: $(echo "$avc" | wc -l) rifiuto/i avc diverso da kdevtmpfs, non nostro:"
    echo "$avc" | sed -n 1,5p | cut -c1-240
fi
echo "avc: nessun rifiuto che nomini chuwi"
if [ "$CONSEGNA" -eq 1 ]; then
    r=$(grep -nE "chuwi-log|chuwi_nera|chuwi-nera|chuwi_diag|chuwi-diag|chuwi-rapporti|Segnalibro" "$SERIALE" | sed -n 1,5p || true)
    [ -z "$r" ] || { echo "$r"; motivo="riferimenti a scatola nera, chuwi-log o Diagnostica nella console"; exit 1; }
    echo "consegna: nessun riferimento a chuwi-log, scatola nera o Diagnostica"
fi
if [ "$AMICI" -eq 1 ]; then
    r=$(grep -nE "chuwi_diag_raccogli|chuwi_diag_chiavetta|chuwi-rapporti|Segnalibro|chuwi\.diagnostica" "$SERIALE" | sed -n 1,5p || true)
    [ -z "$r" ] || { echo "$r"; motivo="riferimenti a Diagnostica, chuwi-rapporti o Segnalibro nella console (amici)"; exit 1; }
    echo "amici: nessun riferimento a Diagnostica, chuwi-rapporti o Segnalibro"
fi
ferma
dopo=$(sha256sum "$INTERNO" | cut -d' ' -f1)
[ "$prima" = "$dopo" ] || { motivo="il disco interno e' cambiato"; exit 1; }
echo "disco interno: impronta uguale prima e dopo"
trap - EXIT
echo "LIVE SERIALE: SI (boot_completed a ${ts} s)"
