#!/usr/bin/env bash
# DIAGNOSI (non e' una prova che deve dare SI): schermo spento e risveglio su una VM gia' avviata
# (adb sulla porta 5575 del server). Serve a capire di chi e' il difetto "il launcher non risponde a
# schermo spento / lo schermo non e' attivo dopo S3" (gate 1.1, sospetto (a)): del percorso di
# spegnimento dello schermo (HWC/SurfaceFlinger), o della sospensione del sistema (S3, virtio-gpu).
#   A) senza sospensione: wake lock tenuto, KEYCODE_SLEEP, poi KEYCODE_WAKEUP;
#   B) con sospensione: wake lock rilasciato, sospensione vera con "echo mem > /sys/power/state" (la
#      VM si sveglia con system_wakeup dal monitor di QEMU).
# Dopo ogni passo registra: stato di risveglio (dumpsys power), modo di alimentazione di SurfaceFlinger,
# righe di drm_hwcomposer e SurfaceFlinger nel registro, stato della CRTC (debugfs dri/0/state),
# pid di system_server e del launcher, e se una schermata non e' nera; poi un tocco sul launcher.
# Uscita: registri in /media/CHUWI-ANDROID/log/diagnosi-schermo-<data>/ e un riepilogo a video.
# Uso: diagnosi-schermo-spento.sh [A|B|AB]   (predefinito AB; richiede la VM avviata con QEMU_SVEGLIO=0 per B)
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${QEMU_PORTA_ADB:-5575}
MON=$LOG/avvio-qemu-$PORTA.run/monitor.sock
FASI=${1:-AB}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
SERIALE=127.0.0.1:$PORTA
D=$LOG/diagnosi-schermo-$(date +%F-%H%M%S)
mkdir -p "$D"
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
monitor() { python3 -I - "$MON" "$1" <<'PYEOF' 2>/dev/null || true
import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
time.sleep(0.3)
s.recv(4096)
s.send((sys.argv[2] + "\n").encode())
time.sleep(0.5)
print(s.recv(4096).decode(errors="replace")[-300:])
PYEOF
}

A root >/dev/null 2>&1 || true
sleep 4
A connect "$SERIALE" >/dev/null 2>&1 || true
A wait-for-device >/dev/null 2>&1 || true

pid_di() { sh "pidof $1" | awk '{print $1}'; }
launcher_pid() { pid_di com.android.launcher3; }

stato() { # stato <passo>
    local p=$1
    {
        echo "== $p"
        echo "wakefulness: $(sh 'dumpsys power | grep -m1 mWakefulness=' | tr -d ' ')"
        echo "display state: $(sh 'dumpsys display | grep -m1 -E "mScreenState|Display State"' | tr -s ' ')"
        echo "SF: $(sh 'dumpsys SurfaceFlinger | grep -m2 -iE "powerMode|power mode|isPoweredOn"' | tr -s ' ' | tr '\n' ' ')"
        echo "CRTC: $(sh 'grep -m3 -E "crtc\[|active=" /sys/kernel/debug/dri/0/state 2>/dev/null' | tr -s ' ' | tr '\n' ' ')"
        echo "pid system_server=$(pid_di system_server) launcher=$(launcher_pid) surfaceflinger=$(pid_di surfaceflinger)"
        echo "primo piano: $(sh 'dumpsys activity activities | grep -m1 topResumedActivity' | sed 's/.*ActivityRecord{[^ ]* [^ ]* //; s/ .*//')"
    } | tee -a "$D/stati.txt"
}

schermata() { # schermata <passo>: percentuale di pixel non neri
    A exec-out screencap >"$D/$1.raw" 2>/dev/null || true
    python3 -I - "$D/$1.raw" <<'PYEOF' | tee -a "$D/stati.txt"
import struct, sys
d = open(sys.argv[1], "rb").read()
if len(d) < 16:
    print("schermata: vuota"); sys.exit(0)
w, h = struct.unpack("<II", d[:8])
px = d[len(d) - w * h * 4:]
n = len(range(0, len(px) - 3, 4 * 61))
nn = sum(1 for i in range(0, len(px) - 3, 4 * 61) if px[i] or px[i + 1] or px[i + 2])
print("schermata: %dx%d non_neri=%.3f" % (w, h, nn / n))
PYEOF
    rm -f "$D/$1.raw"
}

tocco() { # un tocco sul launcher, per vedere se risponde: tempo e esito
    local t0 t1
    t0=$(date +%s.%N)
    sh "input tap 640 400" >/dev/null 2>&1 || true
    t1=$(date +%s.%N)
    echo "tocco: $(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.2f", b - a}') s" | tee -a "$D/stati.txt"
}

registro() { # registro <passo>: righe utili del registro dall'inizio del passo
    sh "logcat -b all -d -t 600 | grep -E 'drmhwc|Failed to set display|Composite failed|Faking VSYNC|ANR in|not responding|setPowerMode|PowerManagerService.*(Going to sleep|Waking up)|suspend|resume' | tail -25" >"$D/registro-$1.txt" 2>&1 || true
    echo "righe di registro ($1): $(wc -l <"$D/registro-$1.txt") (in $D/registro-$1.txt)" | tee -a "$D/stati.txt"
}

sh "svc power stayon false; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null
sleep 3
stato 0-iniziale
schermata 0-iniziale
LAU0=$(launcher_pid)

if [[ "$FASI" == *A* ]]; then
    echo "##### FASE A: schermo spento SENZA sospensione (wake lock tenuto)" | tee -a "$D/stati.txt"
    sh "echo chuwi-diagnosi > /sys/power/wake_lock" >/dev/null || true
    sh "input keyevent KEYCODE_SLEEP" >/dev/null || true
    sleep 5
    stato A1-spento
    schermata A1-spento
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
    sleep 5
    stato A2-riacceso
    schermata A2-riacceso
    tocco
    registro A
    [ "$(launcher_pid)" = "$LAU0" ] && echo "A: il launcher non e' stato terminato" | tee -a "$D/stati.txt" || echo "A: il launcher e' cambiato (terminato e ripartito)" | tee -a "$D/stati.txt"
fi

if [[ "$FASI" == *B* ]]; then
    echo "##### FASE B: sospensione vera (S3)" | tee -a "$D/stati.txt"
    LAU1=$(launcher_pid)
    sh "echo chuwi-diagnosi > /sys/power/wake_unlock" >/dev/null 2>&1 || true
    sh "svc power stayon false" >/dev/null || true
    # la sospensione blocca adb: si lancia dal guest in secondo piano e si risveglia dal monitor
    A shell "(sleep 2; echo mem > /sys/power/state) >/dev/null 2>&1 &" >/dev/null 2>&1 || true
    sleep 10
    echo "stato QEMU: $(monitor 'info status' | tr -d '\r' | tr '\n' ' ')" | tee -a "$D/stati.txt"
    monitor "system_wakeup" >/dev/null
    sleep 6
    A connect "$SERIALE" >/dev/null 2>&1 || true
    A wait-for-device >/dev/null 2>&1 || true
    sleep 3
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null 2>&1 || true
    sleep 5
    stato B1-dopo-S3
    schermata B1-dopo-S3
    tocco
    registro B
    sh "dmesg | grep -E 'PM: suspend|virtio|drm|Freezing|resume' | tail -15" >"$D/dmesg-B.txt" 2>&1 || true
    [ "$(launcher_pid)" = "$LAU1" ] && echo "B: il launcher non e' stato terminato" | tee -a "$D/stati.txt" || echo "B: il launcher e' cambiato (terminato e ripartito)" | tee -a "$D/stati.txt"
fi
echo "Registri in $D"
