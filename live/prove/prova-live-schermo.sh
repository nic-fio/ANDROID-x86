#!/usr/bin/env bash
# Prova (binario 2-J) delle modalita' della live: "auto", "ram" e "chiavetta" devono arrivare alla
# home CON LO SCHERMO, cioe' drm_hwcomposer deve agganciare un connettore ("Attaching connector ...") e non
# partire senza schermo ("No pipelines available. Creating null-display for headless mode", il difetto visto sul
# Chuwi il 2026-12-03 con le voci auto e RAM). Da lanciare sul server come utente nicfio, senza root.
# uso: prova-live-schermo.sh <immagine live> [--voci auto,ram,chiavetta] [--attesa SEC]
# L'immagine va creata con --console-seriale (crea-immagine-live.sh --help).
# Per ogni voce: QEMU/UEFI con chiavetta USB virtuale e schermo bochs (-vga std, come prova-live.sh). Dal
# 2026-12-11 (R-I) il menu e' visibile (5 s, nessun tasto: parte la voce "auto"): per "ram" e "chiavetta" si prova una copia
# dell'immagine con chuwi.live=<voce> aggiunto in coda alla riga di comando (come --cmdline); poi si controlla via adb:
#   - sys.boot_completed;
#   - nel logcat nessun "No pipelines available" di drm_hwcomposer (compositore partito senza schermo) e SurfaceFlinger
#     con il display vero ("QEMU Monitor" dall'EDID: un display nullo di drm_hwcomposer non ha EDID);
#   - proprieta' vendor.hwc.drm.device impostata (la scheda scelta da chuwi-gpu-scelta; si legge da root);
#   - a titolo informativo, gli orari di init: azioni "on init" e "on property:vendor.chuwi.gpu.card" di
#     chuwi-gpu-scelta.rc rispetto alla partenza di vendor.hwcomposer-3 (la correzione e' che la proprieta' sia
#     impostata in "on init", prima del compositore; la regola "on property:" arriva dopo, in coda);
#   - la schermata fisica (screendump del monitor) non e' nera.
# Memoria: 8 GB per "auto" e "ram" (con 8 GB auto sceglie ram), 4 GB per "chiavetta".
# Porta adb: 5584 (LIVE_SCHERMO_PORTA). Ultima riga: "LIVE SCHERMO: SI" oppure "LIVE SCHERMO: NO (<motivo>)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${LIVE_SCHERMO_PORTA:-5584}
SER=127.0.0.1:$PORTA
RUN=$LOG/prova-live-schermo-$PORTA.run
CART=${LIVE_SCHERMO_CARTELLA:-$LAVORO/lavoro/2-J}
ADB=$(command -v adb || echo $LAVORO/aosp/out/host/linux-x86/bin/adb)
voci=auto,ram,chiavetta
attesa=420
IMG=""
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) sed -n '2,20p' "$0"; exit 0 ;;
        --voci) voci=$2; shift 2 ;;
        --attesa) attesa=$2; shift 2 ;;
        -*) echo "opzione sconosciuta: $1" >&2; exit 2 ;;
        *) IMG=$(realpath "$1"); shift ;;
    esac
done
[ -n "$IMG" ] && [ -f "$IMG" ] || { echo "uso: $0 <immagine live> [--voci ...] (provare --help)" >&2; exit 2; }
REG=$LOG/prova-live-schermo-$(date +%F-%H%M%S).log
mkdir -p "$CART/live-schermo"
say() { echo "$1"; echo "[$(date +%T)] $1" >>"$REG"; }
motivo="errore imprevisto"
trap 'rc=$?; ferma; if [ "$rc" -ne 0 ]; then say "LIVE SCHERMO: NO ($motivo)"; fi' EXIT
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
adbq() { timeout 30 "$ADB" -s "$SER" "$@"; }

# immagine_con_voce <voce>: l'immagine da usare; per ram/chiavetta una copia con chuwi.live=<voce> in coda
# alle "options" della voce android (il menu non ha piu' voci per le modalita').
immagine_con_voce() {
    local voce=$1 copia=$RUN/chiave-$1.img
    [ "$voce" != auto ] || { echo "$IMG"; return 0; }
    cp --sparse=always "$IMG" "$copia" || return 1
    MTOOLS_SKIP_CHECK=1 mtype -i "$copia@@1M" ::/loader/entries/android.conf \
        | sed "s|^\(options .*\)\$|\1 chuwi.live=$voce|" >"$copia.voce" || return 1
    grep -q "chuwi.live=$voce\$" "$copia.voce" || return 1
    MTOOLS_SKIP_CHECK=1 mcopy -o -i "$copia@@1M" "$copia.voce" ::/loader/entries/android.conf || return 1
    echo "$copia"
}

# prova <voce> <MB>
prova() {
    local voce=$1 mem=$2 es=$CART/live-schermo/$1
    ferma; rm -rf "$RUN" "$es"; mkdir -p "$RUN" "$es"
    local seriale=$RUN/seriale.log base
    motivo="[$voce] preparazione dell'immagine con chuwi.live=$voce non riuscita"
    base=$(immagine_con_voce "$voce") || return 1
    qemu-img create -q -f qcow2 -b "$base" -F raw "$RUN/chiave.qcow2"
    cp /usr/share/OVMF/OVMF_VARS_4M.fd "$RUN/vars.fd"
    local cpu=() v a
    v=$(tr -d '[:space:]' </sys/devices/cpu_core/cpus 2>/dev/null || true)
    a=$(tr -d '[:space:]' </sys/devices/cpu_atom/cpus 2>/dev/null || true)
    [ -n "$v" ] && [ -n "$a" ] && cpu=(taskset -c "$v")
    "$ADB" start-server >/dev/null 2>&1 || true
    motivo="[$voce] QEMU non e' partito"
    "${cpu[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m "$mem" \
        -display none -vga std -no-reboot -rtc base=utc \
        -serial "file:$seriale" -monitor "unix:$RUN/monitor.sock,server,nowait" -pidfile "$RUN/qemu.pid" \
        -device virtio-rng-pci \
        -netdev "user,id=rete0,hostfwd=tcp:127.0.0.1:$PORTA-:5555" -device virtio-net-pci,netdev=rete0 \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd" -drive "if=pflash,format=raw,unit=1,file=$RUN/vars.fd" \
        -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 \
        -drive "file=$RUN/chiave.qcow2,if=none,id=chiave,format=qcow2,cache=unsafe" \
        -device usb-storage,drive=chiave,bus=xhci.0,id=chiavetta,bootindex=0 \
        -daemonize >>"$REG" 2>&1 || return 1
    say "[$voce] QEMU avviato ($mem MB), nessun tasto (parte da sola la voce predefinita dopo 5 s)"
    motivo="[$voce] avvio non completato in ${attesa}s (console: $seriale)"
    local t=0
    while [ $t -lt "$attesa" ]; do
        mon "system_wakeup" >/dev/null 2>&1 || true
        "$ADB" connect "$SER" >/dev/null 2>&1 || true
        if [ "$(adbq shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then break; fi
        grep -q 'aosp-live: ERRORE' "$seriale" 2>/dev/null && { motivo="[$voce] errore dello stadio zero: $(grep 'aosp-live: ERRORE' "$seriale" | head -1)"; return 1; }
        sleep 5; t=$((t + 6))
    done
    [ "$(adbq shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] || return 1
    say "[$voce] sys.boot_completed=1 dopo circa $t s; modalita' della live: $(sed -n 's/.*modalita. scelta = \([a-z]*\).*/\1/p' "$seriale" | head -1)"
    adbq shell "svc power stayon true; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null 2>&1 || true
    adbq root >/dev/null 2>&1 || true; sleep 4; "$ADB" connect "$SER" >/dev/null 2>&1 || true
    sleep 12
    adbq shell logcat -d >"$es/logcat.txt" 2>&1 || true
    adbq shell "getprop | grep -E 'chuwi|hwc|lcd_density'; echo hwc.drm.device=\$(getprop vendor.hwc.drm.device)" >"$es/proprieta.txt" 2>&1 || true
    adbq shell "ls -l /dev/dri; dumpsys SurfaceFlinger --displays | head -20; dumpsys activity activities | grep -m3 -i 'topResumedActivity\|ResumedActivity'" >"$es/schermo.txt" 2>&1 || true
    mon "screendump $es/fisica.ppm" >/dev/null; sleep 2
    local errori=()
    grep -a "drmhwc.*\(Attaching connector\|No pipelines\)" "$es/logcat.txt" | sed 's/^/   /' | tee -a "$REG" || true
    if grep -aq 'drmhwc.*No pipelines available' "$es/logcat.txt"; then errori+=("drm_hwcomposer e' partito senza schermo (No pipelines available)"); fi
    grep -aq 'deviceProductInfo={name="QEMU Monitor"' "$es/schermo.txt" || errori+=("SurfaceFlinger non ha il display vero (QEMU Monitor)")
    local ti tp th
    ti=$(grep -a "processing action (init) from (/vendor/etc/init/chuwi-gpu-scelta.rc" "$es/logcat.txt" | tail -1 | cut -c7-18)
    tp=$(grep -a "processing action (vendor.chuwi.gpu.card=\*)" "$es/logcat.txt" | head -1 | cut -c7-18)
    th=$(grep -a "starting service 'vendor.hwcomposer-3'" "$es/logcat.txt" | head -1 | cut -c7-18)
    say "[$voce] orari init: ultima azione on init di chuwi-gpu-scelta.rc ${ti:-?}, regola on property ${tp:-?}, partenza del compositore ${th:-?}; $(grep -a 'hwc.drm.device=' "$es/proprieta.txt" | tr -d '\r'); $(grep -a -m1 'ResumedActivity' "$es/schermo.txt" | tr -s ' ' | tr -d '\r')"
    grep -aq 'hwc.drm.device=/dev/dri/card' "$es/proprieta.txt" || errori+=("vendor.hwc.drm.device non impostata")
    # schermata fisica non nera: almeno il 2% dei byte dell'immagine PPM non e' zero
    local non_nero
    non_nero=$(python3 -I - "$es/fisica.ppm" <<'PY' 2>/dev/null || echo 0
import sys
d = open(sys.argv[1], "rb").read()
d = d.split(b"\n", 3)[3]
print(100 * sum(1 for b in d[::997] if b) // max(1, len(d[::997])))
PY
)
    say "[$voce] schermata fisica: $non_nero% di valori non nulli"
    [ "${non_nero:-0}" -ge 2 ] || errori+=("la schermata fisica e' nera")
    ferma
    if [ "${#errori[@]}" -gt 0 ]; then motivo="[$voce] ${errori[*]}"; return 1; fi
    say "[$voce] SI"
}

IFS=',' read -r -a lista <<<"$voci"
for v in "${lista[@]}"; do
    case "$v" in
        auto) prova auto 8192 || exit 1 ;;
        ram) prova ram 8192 || exit 1 ;;
        chiavetta) prova chiavetta 4096 || exit 1 ;;
        *) motivo="voce sconosciuta: $v"; exit 1 ;;
    esac
done
trap - EXIT
say "LIVE SCHERMO: SI (voci: $voci; risultati in $CART/live-schermo)"
