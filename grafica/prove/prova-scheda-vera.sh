#!/usr/bin/env bash
# Controlli sulla grafica di una VM gia' avviata (adb sulla porta 5575 del server): driver scelto,
# driver DRM, renderer di SurfaceFlinger, crash/ANR, schermata non nera e una misura ripetibile
# dei fotogrammi durante scorrimenti inviati con "input swipe". Pensata per la scheda vera
# (script/prove/scheda-vera-avvia.sh), ma gira su qualunque VM: con --atteso pastel e' lo stesso
# controllo per il ripiego software, da confrontare con quello della scheda.
# Ultima riga: "SCHEDA VERA: SI" oppure "SCHEDA VERA: NO (motivo)". Da lanciare sul server.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${QEMU_PORTA_ADB:-5575}
ATTESO=radeon
SWIPE=40
PACCHETTO=""
SOGLIA_MS=16.7

usage() {
    cat <<'EOF'
uso: prova-scheda-vera.sh [--atteso NOME] [--swipe N] [--pacchetto PKG] [--porta P]
     prova-scheda-vera.sh --help

Controlla, su una VM gia' avviata e raggiungibile con adb 127.0.0.1:<porta> (predefinita 5575):
  1. vendor.chuwi.gpu.{vulkan,card,motivo}, ro.hardware.vulkan: vulkan deve essere NOME;
  2. i driver DRM in uso (/sys/class/drm: driver, produttore, connettori e modi);
  3. il renderer dichiarato da SurfaceFlinger (riga GLES: di dumpsys SurfaceFlinger, es. ANGLE su
     Vulkan con il nome del dispositivo): se NOME non e' pastel non deve nominare SwiftShader/llvmpipe;
  4. crash, ANR, watchdog, segnali fatali nel registro; rifiuti SELinux (avc-dettaglio.txt, una riga
     per dominio/tipo/percorso; la modalita' si legge con getenforce). In enforcing ("BLOCCA" =
     permissive=0) un rifiuto su tipi della grafica (gpu_device, sysfs_gpu, sysfs_backlight,
     vendor_chuwi_*, chuwi_gpu_scelta, hal_graphics*) e' un problema;
  5. una schermata (adb exec-out screencap, salvata in PNG) che non sia nera;
  6. la misura dei fotogrammi: avvia le Impostazioni (o, se mancano, il launcher), azzera
     dumpsys gfxinfo, invia N scorrimenti con input swipe, poi legge gfxinfo framestats e calcola
     numero di fotogrammi, percentuale oltre 16,7 ms (FrameCompleted - IntendedVsync) e
     percentili. Riga riassuntiva "MISURA: ..." da confrontare fra scheda e ripiego software.
  7. i codec (script/prove/prova-codec.sh): elenco con H.264 e Opus, e un MP4 H.264 da screenrecord;
  --atteso NOME     driver atteso in vendor.chuwi.gpu.vulkan (predefinito radeon; pastel per il
                    confronto, avviando la VM con scheda-vera-avvia.sh --vulkan pastel)
  --swipe N         numero di scorrimenti (predefinito 40)
  --pacchetto PKG   applicazione da far scorrere (predefinito: com.android.settings, se c'e')
  --porta P         porta adb della VM (predefinita 5575)
Registri e schermata in /media/CHUWI-ANDROID/log/prova-scheda-vera-<data>/.
EOF
}

errore_uso() {
    echo "prova-scheda-vera.sh: $1" >&2
    echo "provare: prova-scheda-vera.sh --help" >&2
    exit 2
}

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --atteso) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; ATTESO=$2; shift 2 ;;
        --swipe) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; SWIPE=$2; shift 2 ;;
        --pacchetto) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; PACCHETTO=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; PORTA=$2; shift 2 ;;
        *) errore_uso "argomento sconosciuto: $1" ;;
    esac
done
[[ "$SWIPE" =~ ^[0-9]+$ ]] && [ "$SWIPE" -ge 1 ] || errore_uso "--swipe non valido"

ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "SCHEDA VERA: NO (adb non trovato)"; exit 1; }
SERIALE=127.0.0.1:$PORTA
A() { timeout 120 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
D=$LOG/prova-scheda-vera-$(date +%F-%H%M%S)
mkdir -p "$D"
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

if [ "$(sh getprop sys.boot_completed 2>/dev/null || true)" != 1 ]; then
    echo "SCHEDA VERA: NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi

echo "== 1. Scelta del driver"
SELINUX=$(sh getenforce 2>/dev/null || echo "?")
echo "SELinux: $SELINUX"
for p in vendor.chuwi.gpu.vulkan vendor.chuwi.gpu.card vendor.chuwi.gpu.motivo vendor.chuwi.gpu.etichette \
    vendor.chuwi.gpu.senza_drm ro.hardware.vulkan vendor.hwc.drm.device ro.cpuvulkan.version; do
    printf '%s=%s\n' "$p" "$(sh getprop "$p")"
done | tee "$D/proprieta.txt"
VK=$(sed -n 's/^vendor.chuwi.gpu.vulkan=//p' "$D/proprieta.txt")
[ "$VK" = "$ATTESO" ] || problema "vendor.chuwi.gpu.vulkan='$VK', atteso '$ATTESO' (motivo: $(sed -n 's/^vendor.chuwi.gpu.motivo=//p' "$D/proprieta.txt"))"

echo "== 2. Driver DRM"
sh 'for c in /sys/class/drm/card[0-9]*; do
    case $c in *-*) continue ;; esac
    d=$(readlink $c/device/driver); echo "$(basename $c): driver ${d##*/}, produttore $(cat $c/device/vendor 2>/dev/null), dispositivo $(cat $c/device/device 2>/dev/null)"
    for k in $c-*; do [ -e $k/status ] && echo "   $(basename $k): $(cat $k/status), $(cat $k/enabled 2>/dev/null), modo $(head -n 1 $k/modes 2>/dev/null)"; done
done; ls -l /dev/dri' | tee "$D/drm.txt"
[ -s "$D/drm.txt" ] || problema "nessuna scheda DRM nel guest"

echo "== 3. Renderer"
A logcat -b all -d >"$D/logcat.txt" 2>&1 || true
{
    grep -E "SurfaceFlinger: (renderer|version)|ANGLE +: Version| chuwi-gpu +:" "$D/logcat.txt" | cut -c1-260 | sort -u -k5 | head -12 || true
    sh "dumpsys SurfaceFlinger | grep -E '^GLES:|vulkan_renderengine|RE (GLES|Vulkan)' | cut -c1-300 | head -6"
} | tee "$D/renderer.txt"
if [ "$ATTESO" != pastel ] && grep -q -i -E "SwiftShader|llvmpipe" "$D/renderer.txt"; then
    problema "il renderer nomina SwiftShader/llvmpipe (software) invece della scheda"
fi
grep -q -E "^GLES:" "$D/renderer.txt" || problema "dumpsys SurfaceFlinger non dichiara il renderer (riga GLES:)"

echo "== 4. Crash, ANR, watchdog"
# si scartano le righe di adbd, che riportano per intero i comandi lanciati (anche i grep di altre prove)
EVENTI='[F]ATAL EXCEPTION|[A]NR in|[W]ATCHDOG KILLING|[F]atal signal'
CRASH=$(grep -v " adbd " "$D/logcat.txt" | grep -c -E "$EVENTI" || true)
echo "eventi: $CRASH"
grep -v " adbd " "$D/logcat.txt" | grep -E "$EVENTI" | cut -c1-200 | head -8 || true
[ "$CRASH" -eq 0 ] || problema "$CRASH crash/ANR/watchdog nel registro"
echo "avc denied distinti (ultimi in $D/avc.txt): $(grep -c 'avc: *denied' "$D/logcat.txt" || true) righe"
python3 -I "$(dirname "$(readlink -f "$0")")/avc-unici.py" "$D/logcat.txt" >"$D/avc-dettaglio.txt" 2>/dev/null || true
echo "SELinux $SELINUX: rifiuti che bloccano (permissive=0): $(grep -c '^BLOCCA' "$D/avc-dettaglio.txt" || true) voci (dettaglio in $D/avc-dettaglio.txt)"
# la shell di adb che mappa le aree delle proprieta' (getprop) e' rumore di AOSP, non un problema
GRAF=$( (grep '^BLOCCA' "$D/avc-dettaglio.txt" | grep -v '^BLOCCA  *shell ' | grep -E 'gpu_device|sysfs_gpu|sysfs_backlight|vendor_chuwi|chuwi_gpu_scelta|hal_graphics|same_process_hal_file') || true)
if [ -n "$GRAF" ]; then
    echo "$GRAF" | cut -c1-200 | head -8
    problema "rifiuti SELinux (enforcing) su tipi della grafica"
fi
grep 'avc: *denied' "$D/logcat.txt" | sed -E 's/.*avc: +denied +\{ ([a-z_ ]+) \}.*scontext=u:r:([a-z_0-9]+):s0 tcontext=u:object_r:([a-z_0-9]+):s0 tclass=([a-z_]+).*/\2 {\1} -> \3:\4/' | sort | uniq -c | sort -rn >"$D/avc.txt" || true

echo "== 5. Schermata"
A exec-out screencap >"$D/screencap.raw" 2>/dev/null || true
python3 -I - "$D/screencap.raw" "$D/screencap.png" <<'PYEOF' | tee "$D/schermata.txt"
import struct, sys, zlib
dati = open(sys.argv[1], "rb").read()
if len(dati) < 16:
    print("schermata: vuota")
    sys.exit(0)
w, h = struct.unpack("<II", dati[:8])
intest = len(dati) - w * h * 4
if intest < 12 or intest > 64:
    print("schermata: formato non riconosciuto (%d byte, %dx%d)" % (len(dati), w, h))
    sys.exit(0)
px = dati[intest:]
passo = 4 * 61
n = len(range(0, len(px) - 3, passo))
non_neri = sum(1 for i in range(0, len(px) - 3, passo) if px[i] or px[i + 1] or px[i + 2])
colori = len({px[i:i + 3] for i in range(0, len(px) - 3, passo)})
righe = b"".join(b"\x00" + b"".join(px[(y * w + x) * 4:(y * w + x) * 4 + 3] for x in range(w)) for y in range(h)) if w * h <= 4000000 else None
if righe is not None:
    def ch(t, c):
        return struct.pack(">I", len(c)) + t + c + struct.pack(">I", zlib.crc32(t + c))
    png = b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(righe, 6)) + ch(b"IEND", b"")
    open(sys.argv[2], "wb").write(png)
print("schermata: %dx%d non_neri=%.3f colori=%d" % (w, h, non_neri / n, colori))
PYEOF
NN=$(sed -n 's/.*non_neri=\([0-9.]*\).*/\1/p' "$D/schermata.txt")
if [ -z "$NN" ] || ! awk -v n="$NN" 'BEGIN{exit !(n > 0.05)}'; then
    problema "schermata nera o non ottenuta ($(cat "$D/schermata.txt"))"
fi

echo "== 6. Misura dei fotogrammi ($SWIPE scorrimenti)"
if [ -z "$PACCHETTO" ]; then
    if sh "pm path com.android.settings" | grep -q package; then PACCHETTO=com.android.settings; else PACCHETTO=com.android.launcher3; fi
fi
DIM=$(sh "wm size" | sed -n 's/.*: \([0-9]*x[0-9]*\).*/\1/p' | tail -n 1)
LARG=${DIM%x*}
ALT=${DIM#*x}
[[ "$LARG" =~ ^[0-9]+$ ]] || { LARG=1280; ALT=800; }
sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || true
if [ "$PACCHETTO" = com.android.settings ]; then
    sh "am start -W -a android.settings.SETTINGS" >/dev/null || true
else
    sh "input swipe $((LARG / 2)) $((ALT * 8 / 10)) $((LARG / 2)) $((ALT / 5)) 300" >/dev/null || true # apre il cassetto delle app
fi
sleep 3
sh "dumpsys gfxinfo $PACCHETTO reset" >/dev/null || true
X=$((LARG / 2))
Y1=$((ALT * 75 / 100))
Y2=$((ALT * 25 / 100))
sh "i=0; while [ \$i -lt $SWIPE ]; do if [ \$((i % 2)) -eq 0 ]; then input swipe $X $Y1 $X $Y2 250; else input swipe $X $Y2 $X $Y1 250; fi; i=\$((i + 1)); done"
sleep 1
sh "dumpsys gfxinfo $PACCHETTO framestats" >"$D/framestats.txt" || true
sh "dumpsys gfxinfo $PACCHETTO" | grep -E "Total frames rendered|Janky frames|50th|90th|95th|99th" | tee "$D/gfxinfo.txt" || true
python3 -I - "$D/framestats.txt" "$SOGLIA_MS" "$VK" "$PACCHETTO" <<'PYEOF' | tee "$D/misura.txt"
import sys
soglia = float(sys.argv[2]) * 1e6
righe = open(sys.argv[1], errors="replace").read().splitlines()
colonne = None
durate = []
dentro = False
for r in righe:
    if r.startswith("---PROFILEDATA---"):
        dentro = not dentro
        continue
    if not dentro or not r.strip():
        continue
    campi = r.rstrip(",").split(",")
    if campi[0] == "Flags":
        colonne = {nome: i for i, nome in enumerate(campi)}
        continue
    if colonne is None:
        continue
    try:
        if int(campi[colonne["Flags"]]) != 0:
            continue
        durate.append(int(campi[colonne["FrameCompleted"]]) - int(campi[colonne["IntendedVsync"]]))
    except (KeyError, ValueError, IndexError):
        continue
if not durate:
    print("MISURA: nessun fotogramma letto (driver=%s, %s)" % (sys.argv[3], sys.argv[4]))
    sys.exit(0)
durate.sort()
def pct(p):
    return durate[min(len(durate) - 1, int(len(durate) * p / 100))] / 1e6
oltre = sum(1 for d in durate if d > soglia)
print("MISURA: driver=%s pacchetto=%s fotogrammi=%d oltre_%sms=%.1f%% p50=%.1fms p90=%.1fms p95=%.1fms p99=%.1fms" % (
    sys.argv[3], sys.argv[4], len(durate), sys.argv[2], 100.0 * oltre / len(durate), pct(50), pct(90), pct(95), pct(99)))
PYEOF
grep -q "fotogrammi=" "$D/misura.txt" || problema "nessun fotogramma misurato (gfxinfo vuoto per $PACCHETTO)"

echo "== 7. Codec (elenco e codificatore H.264)"
"$LAVORO/script/prove/prova-codec.sh" --porta "$PORTA" --fps-min "$([ "$ATTESO" = pastel ] && echo 15 || echo 30)" | tee "$D/codec-esito.txt" | tail -n 8
tail -n 1 "$D/codec-esito.txt" | grep -q '^CODEC: SI' || problema "codec: $(tail -n 1 "$D/codec-esito.txt")"

echo "Registri e schermata in $D"
if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "SCHEDA VERA: SI"
else
    motivo=""
    for p in "${PROBLEMI[@]}"; do motivo="${motivo:+$motivo; }$p"; done
    echo "SCHEDA VERA: NO ($motivo)"
    exit 1
fi
