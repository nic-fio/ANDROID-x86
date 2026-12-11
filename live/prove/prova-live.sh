#!/usr/bin/env bash
# Prova in isolamento del binario 2-A (live): in QEMU il sistema parte da una chiavetta virtuale
# (usb-storage su xhci) con 8 GB e con 4 GB di RAM, con un disco NVMe "interno" che non deve essere
# montato ne' modificato; con 8 GB (modalita' RAM) la chiavetta viene staccata (device_del dal
# monitor) e il sistema deve continuare a funzionare. Da lanciare sul server come utente nicfio.
# uso: prova-live.sh <immagine live> [--rifai-dopo-distacco]   (immagine: live/crea-immagine-live.sh)
# Porta adb di QEMU: 5581. Ultima riga: "LIVE: SI" oppure "LIVE: NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${LIVE_PORTA_ADB:-5581}
SER=127.0.0.1:$PORTA
RUN=$LOG/prova-live-$PORTA.run
ATTESA=${LIVE_ATTESA:-420}
[ $# -ge 1 ] || { echo "uso: $0 <immagine live>" >&2; exit 2; }
IMG=$(realpath "$1")
REG=$LOG/prova-live-$(date +%F-%H%M%S).log
ADB=$(command -v adb || echo $LAVORO/aosp/out/host/linux-x86/bin/adb)
say() { echo "$1"; echo "[$(date +%T)] $1" >>"$REG"; }
motivo="errore imprevisto"
trap 'rc=$?; ferma; if [ "$rc" -ne 0 ]; then say "LIVE: NO ($motivo)"; fi' EXIT
mon() { python3 -I - "$RUN/monitor.sock" "$1" <<'PY'
import socket,sys,time
s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.settimeout(2)
time.sleep(0.2)
try: s.recv(4096)
except Exception: pass
s.send((sys.argv[2]+"\n").encode()); time.sleep(0.5)
try: print(s.recv(4096).decode(errors="replace"))
except Exception: pass
PY
}
ferma() {
    if [ -f "$RUN/qemu.pid" ]; then
        local p; p=$(cat "$RUN/qemu.pid"); kill "$p" 2>/dev/null || true
        for _ in $(seq 20); do kill -0 "$p" 2>/dev/null || break; sleep 0.5; done
        kill -9 "$p" 2>/dev/null || true; rm -f "$RUN/qemu.pid"
    fi
}
adbq() { timeout 20 "$ADB" -s "$SER" "$@"; }

# avvia <MB di RAM> <nome della prova>
avvia() {
    local mem=$1 nome=$2
    ferma; rm -rf "$RUN"; mkdir -p "$RUN"
    SERIALE=$RUN/seriale.log
    qemu-img create -q -f qcow2 -b "$IMG" -F raw "$RUN/chiave.qcow2"
    [ -f "$LAVORO/lavoro/2-A/interno.raw" ] || { head -c 268435456 /dev/urandom >"$LAVORO/lavoro/2-A/interno.raw"; }
    sha256sum "$LAVORO/lavoro/2-A/interno.raw" | cut -d' ' -f1 >"$RUN/interno.sha-prima"
    local cod=/usr/share/OVMF/OVMF_CODE_4M.fd vars=/usr/share/OVMF/OVMF_VARS_4M.fd cpu=()
    cp "$vars" "$RUN/vars.fd"
    local v; v=$(tr -d '[:space:]' </sys/devices/cpu_core/cpus 2>/dev/null || true)
    local a; a=$(tr -d '[:space:]' </sys/devices/cpu_atom/cpus 2>/dev/null || true)
    [ -n "$v" ] && [ -n "$a" ] && cpu=(taskset -c "$v")
    "$ADB" start-server >/dev/null 2>&1 || true
    "${cpu[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m "$mem" \
        -display none -vga std -no-reboot -rtc base=utc \
        -serial "file:$SERIALE" -monitor "unix:$RUN/monitor.sock,server,nowait" -pidfile "$RUN/qemu.pid" \
        -device virtio-rng-pci \
        -netdev "user,id=rete0,hostfwd=tcp:127.0.0.1:$PORTA-:5555" -device virtio-net-pci,netdev=rete0 \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$cod" -drive "if=pflash,format=raw,unit=1,file=$RUN/vars.fd" \
        -device qemu-xhci,id=xhci \
        -drive "file=$RUN/chiave.qcow2,if=none,id=chiave,format=qcow2,cache=unsafe" \
        -device usb-storage,drive=chiave,bus=xhci.0,id=chiavetta,bootindex=0 \
        -drive "file=$LAVORO/lavoro/2-A/interno.raw,if=none,id=interno,format=raw,cache=unsafe" \
        -device nvme,drive=interno,serial=interno,id=nvme-interno \
        -daemonize >>"$REG" 2>&1 || { motivo="QEMU non e' partito ($nome)"; return 1; }
    say "[$nome] QEMU avviato: $mem MB, chiavetta USB virtuale, disco NVMe interno"
    local t=0
    while [ $t -lt "$ATTESA" ]; do
        mon "system_wakeup" >/dev/null 2>&1 || true
        # niente tasti nei primi 40 s: con il menu visibile (timeout 5 s, R-I) il primo tasto ne fermerebbe il conto
        [ "$t" -lt 40 ] || mon "sendkey shift" >/dev/null 2>&1 || true
        "$ADB" connect "$SER" >/dev/null 2>&1 || true
        if [ "$(adbq shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then
            say "[$nome] sys.boot_completed=1 dopo circa $t s"
            # senza schermo il guest va in sospensione e adb tace: lo si tiene sveglio (come avvio-qemu.sh)
            adbq shell "svc power stayon true; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null 2>&1 || true
            return 0
        fi
        grep -q 'chuwi-live: ERRORE' "$SERIALE" 2>/dev/null && { motivo="[$nome] errore dello stadio zero: $(grep 'chuwi-live: ERRORE' "$SERIALE" | head -1)"; return 1; }
        sleep 5; t=$((t + 6))
    done
    motivo="[$nome] avvio non completato in $ATTESA s (console: $SERIALE)"; return 1
}
# kmsg_modo: la modalita' scelta, dalla console seriale (le righe dello stadio zero)
modo_scelto() { sed -n 's/.*modalita. scelta = \([a-z]*\).*/\1/p' "$RUN/seriale.log" | head -1; }
verifica_comune() { # <nome>
    local nome=$1
    adbq shell "cat /proc/mounts" >"$RUN/mounts.txt" 2>&1 || true
    # Unica eccezione: la partizione chuwi-log della chiavetta USB (sd*) montata dalla scatola nera o dalla
    # diagnosi nei loro punti fissi, e chuwi-rapporti (FAT) montata dal raccoglitore della Diagnostica solo mentre scrive; il disco interno (nvme) e ogni altro montaggio restano vietati.
    grep -E ' /dev/chuwi-(nera/log|diag/riserva|rapporti) ' "$RUN/mounts.txt" | sed 's/^/   ammesso (chuwi-log della chiavetta): /' >>"$REG" || true
    if grep -v -E '^/dev/block/sd[a-z]+[0-9]+ /dev/chuwi-(nera/log|diag/riserva|rapporti) ' "$RUN/mounts.txt" | grep -q -E 'nvme|/dev/block/(sd|vd)'; then
        grep -v -E '^/dev/block/sd[a-z]+[0-9]+ /dev/chuwi-(nera/log|diag/riserva|rapporti) ' "$RUN/mounts.txt" | grep -E 'nvme|/dev/block/(sd|vd)' | sed 's/^/   /' >>"$REG"
        motivo="[$nome] un disco e' montato (vedere /proc/mounts in $RUN/mounts.txt)"; return 1
    fi
    grep -q ' /data ' "$RUN/mounts.txt" || { motivo="[$nome] /data non montata"; return 1; }
    grep -E ' /data | /system | /metadata ' "$RUN/mounts.txt" | sed 's/^/   /' >>"$REG"
    grep -q 'zram1' <(grep ' /data ' "$RUN/mounts.txt") || { motivo="[$nome] /data non e' su zram1"; return 1; }
    say "[$nome] nessun disco montato; /data su zram1"
}

# --- Prova 1: 8 GB, auto -> RAM, distacco ---
avvia 8192 "8GB" || exit 1
m=$(modo_scelto); say "[8GB] modalita' scelta: ${m:-?}"
[ "$m" = ram ] || { motivo="[8GB] con 8 GB auto doveva scegliere ram, ha scelto '${m:-?}'"; exit 1; }
verifica_comune 8GB || exit 1
say "[8GB] stacco la chiavetta virtuale (device_del chiavetta)"
mon "device_del chiavetta" >>"$REG" 2>&1
sleep 8
mon "info usb" >"$RUN/info-usb.txt" 2>&1 || true
if grep -q -i 'storage' "$RUN/info-usb.txt"; then motivo="[8GB] la chiavetta risulta ancora collegata"; exit 1; fi
mon "system_wakeup" >/dev/null 2>&1 || true
n1=$(adbq shell "cmd package list packages | wc -l" | tr -d '\r' || true)
[ -n "$n1" ] || { motivo="[8GB] dopo il distacco adb non risponde (pacchetti)"; exit 1; }
adbq shell "ls /system/bin | wc -l; ls /vendor/firmware | wc -l; getprop sys.boot_completed" >"$RUN/dopo-distacco.txt" 2>&1 \
    || { motivo="[8GB] dopo il distacco adb non risponde"; exit 1; }
adbq shell "am start -a android.settings.SETTINGS >/dev/null; sleep 5; dumpsys activity activities | grep -m1 -i 'topResumedActivity'" >>"$RUN/dopo-distacco.txt" 2>&1 || true
sleep 20
n2=$(adbq shell "cmd package list packages | wc -l" | tr -d '\r' || true)
[ -n "$n2" ] || { motivo="[8GB] dopo 20 s adb non risponde"; exit 1; }
say "[8GB] dopo il distacco: pacchetti $n1/$n2; $(tr '\n\r' '  ' <"$RUN/dopo-distacco.txt")"
[ "$n1" = "$n2" ] && [ "$n1" -gt 10 ] || { motivo="[8GB] dopo il distacco il sistema risponde in modo anomalo"; exit 1; }
adbq shell "dmesg | grep -i -E 'I/O error|Buffer I/O|blk_update'" >"$RUN/errori-io.txt" 2>&1 || true
ferma
dopo=$(sha256sum "$LAVORO/lavoro/2-A/interno.raw" | cut -d' ' -f1)
[ "$dopo" = "$(cat "$RUN/interno.sha-prima")" ] || { motivo="[8GB] il disco interno e' cambiato"; exit 1; }
say "[8GB] disco interno intatto (impronta uguale)"
cp "$RUN/seriale.log" "$LOG/prova-live-8GB.seriale.log"

# --- Prova 2: 4 GB, auto -> chiavetta ---
avvia 4096 "4GB" || exit 1
m=$(modo_scelto); say "[4GB] modalita' scelta: ${m:-?}"
[ "$m" = chiavetta ] || { motivo="[4GB] con 4 GB auto doveva scegliere chiavetta, ha scelto '${m:-?}'"; exit 1; }
verifica_comune 4GB || exit 1
ferma
dopo=$(sha256sum "$LAVORO/lavoro/2-A/interno.raw" | cut -d' ' -f1)
[ "$dopo" = "$(cat "$RUN/interno.sha-prima")" ] || { motivo="[4GB] il disco interno e' cambiato"; exit 1; }
say "[4GB] disco interno intatto"
cp "$RUN/seriale.log" "$LOG/prova-live-4GB.seriale.log"
trap - EXIT
say "LIVE: SI"
