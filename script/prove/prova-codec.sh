#!/usr/bin/env bash
# Prova dei codec multimediali di una VM gia' avviata (adb sulla porta 5575 del server): c'e' la lista
# dei codec software (Codec2) e funziona davvero un codificatore H.264. Serve a screenrecord, scrcpy,
# registrazione e browser (WebRTC, video). Da lanciare sul server.
# Ultima riga: "CODEC: SI" oppure "CODEC: NO (motivo)". Codice d'uscita 0 / 1.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${QEMU_PORTA_ADB:-5575}
SECONDI=3
FPS_MIN=30
DIM=1280x720 # il codificatore H.264 software e' molto lento a 1920x1080 (vedi --help)

usage() {
    cat <<'EOF'
uso: prova-codec.sh [--porta P] [--secondi N] [--dimensione LxA]
     prova-codec.sh --help

Su una VM gia' avviata (adb 127.0.0.1:<porta>, predefinita 5575) controlla:
  1. "dumpsys media.player": devono esserci il decodificatore e il codificatore H.264
     (c2.android.avc.decoder / c2.android.avc.encoder) e il codificatore Opus (c2.android.opus.encoder);
     un elenco vuoto (solo AAC "inproc") vuol dire che manca /vendor/etc/media_codecs.xml;
  2. "screenrecord --time-limit N" (predefinito 3 s, con lo schermo che scorre: senza cambiamenti
     non codifica nulla) produce un file MP4 non vuoto con un flusso
     H.264: scatola ftyp, moov con avc1 + avcC, mdat con dati (letto con python3; se c'e' ffprobe
     si controlla anche con lui, e si confronta il codec). Si conta anche il numero di fotogrammi
     codificati (scatola stsz): fotogrammi / secondi di registrazione deve raggiungere la soglia
     --fps-min (predefinita 30) con lo schermo che scorre di continuo.
A 1920x1080 il codificatore software (c2.android.avc.encoder, un solo thread) produce
un fotogramma ogni molti secondi: la prova usa 1280x720; per scrcpy conviene "-m1280".
Il file e i registri restano in /media/CHUWI-ANDROID/log/prova-codec-<data>/.
  --porta P         porta adb della VM
  --secondi N       durata della registrazione (predefinita 3)
  --fps-min N       soglia di fotogrammi codificati al secondo (predefinita 30; 0 = non controllare)
  --dimensione LxA  passa --size a screenrecord (predefinita 1280x720; "" = quella dello schermo)
EOF
}

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --porta) [ $# -ge 2 ] || { echo "prova-codec.sh: manca il valore di $1" >&2; exit 2; }; PORTA=$2; shift 2 ;;
        --secondi) [ $# -ge 2 ] || { echo "prova-codec.sh: manca il valore di $1" >&2; exit 2; }; SECONDI=$2; shift 2 ;;
        --fps-min) [ $# -ge 2 ] || { echo "prova-codec.sh: manca il valore di $1" >&2; exit 2; }; FPS_MIN=$2; shift 2 ;;
        --dimensione) [ $# -ge 2 ] || { echo "prova-codec.sh: manca il valore di $1" >&2; exit 2; }; DIM=$2; shift 2 ;;
        *) echo "prova-codec.sh: argomento sconosciuto: $1" >&2; exit 2 ;;
    esac
done
[[ "$SECONDI" =~ ^[0-9]+$ ]] && [ "$SECONDI" -ge 1 ] || { echo "prova-codec.sh: --secondi non valido" >&2; exit 2; }

ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "CODEC: NO (adb non trovato)"; exit 1; }
SERIALE=127.0.0.1:$PORTA
A() { timeout 120 "$ADB" -s "$SERIALE" "$@"; }
D=$LOG/prova-codec-$(date +%F-%H%M%S)
mkdir -p "$D"
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

if [ "$(A shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)" != 1 ]; then
    echo "CODEC: NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi

echo "== 1. Elenco dei codec"
A shell "dumpsys media.player" 2>&1 | tr -d '\r' >"$D/codec.txt" || true
for c in 'Decoder "c2.android.avc.decoder"' 'Encoder "c2.android.avc.encoder"' 'Encoder "c2.android.opus.encoder"'; do
    if grep -q -F "$c" "$D/codec.txt"; then
        echo "presente: $c"
    else
        problema "manca $c nell'elenco dei codec"
    fi
done
echo "codec elencati: $(grep -c -E '^  (Decoder|Encoder) "' "$D/codec.txt" || true) (elenco in $D/codec.txt)"

echo "== 2. Registrazione dello schermo ($SECONDI s, H.264)"
OPZ=(--time-limit "$SECONDI")
[ -z "$DIM" ] || OPZ+=(--size "$DIM")
# l'MP4 si scrive sul guest e si legge con exec-out (niente conversione di fine riga)
A shell "rm -f /data/local/tmp/prova-codec.mp4" >/dev/null 2>&1 || true
# screenrecord codifica solo quando lo schermo cambia (con una schermata ferma il file resta vuoto):
# durante la registrazione si fa scorrere lo schermo con "input swipe"
LD=$(A shell "wm size" | tr -d '\r' | sed -n 's/.*: \([0-9]*\)x\([0-9]*\).*/\1 \2/p' | tail -n 1)
LARG=${LD% *}
ALT=${LD#* }
[[ "$LARG" =~ ^[0-9]+$ ]] || { LARG=1280; ALT=800; }
A shell "(i=0; while [ \$i -lt $((SECONDI * 3)) ]; do input swipe $((LARG / 2)) $((ALT * 3 / 4)) $((LARG / 2)) $((ALT / 4)) 250; i=\$((i + 1)); done) >/dev/null 2>&1 & screenrecord ${OPZ[*]} /data/local/tmp/prova-codec.mp4; wait" >"$D/screenrecord.txt" 2>&1 || true
sed 's/^/    screenrecord: /' "$D/screenrecord.txt" | head -5
A exec-out "cat /data/local/tmp/prova-codec.mp4" >"$D/prova.mp4" 2>/dev/null || true
A shell "rm -f /data/local/tmp/prova-codec.mp4" >/dev/null 2>&1 || true
DIMENSIONE=$(stat -c %s "$D/prova.mp4" 2>/dev/null || echo 0)
echo "file: $D/prova.mp4, $DIMENSIONE byte"
if [ "$DIMENSIONE" -lt 1000 ]; then
    problema "screenrecord non ha prodotto un MP4 (file di $DIMENSIONE byte)"
else
    MP4_OK=0
    python3 -I - "$D/prova.mp4" >"$D/mp4.txt" <<'PYEOF' || MP4_OK=1
import struct, sys
dati = open(sys.argv[1], "rb").read()
def scatole(buf, inizio, fine):
    p = inizio
    while p + 8 <= fine:
        n, t = struct.unpack(">I4s", buf[p:p + 8])
        testa = 8
        if n == 1 and p + 16 <= fine:
            n = struct.unpack(">Q", buf[p + 8:p + 16])[0]
            testa = 16
        elif n == 0:
            n = fine - p
        if n < testa or p + n > fine:
            return
        yield t, p + testa, p + n
        p += n
radice = {t: (a, b) for t, a, b in scatole(dati, 0, len(dati))}
esito = []
if b"ftyp" not in radice:
    esito.append("manca ftyp")
if b"moov" not in radice:
    esito.append("manca moov")
if b"mdat" not in radice or radice[b"mdat"][1] - radice[b"mdat"][0] < 500:
    esito.append("mdat vuoto")
if b"moov" in radice:
    corpo = dati[radice[b"moov"][0]:radice[b"moov"][1]]
    if b"avc1" not in corpo or b"avcC" not in corpo:
        esito.append("nessun flusso H.264 (avc1/avcC)")
if esito:
    print("MP4: NO (%s)" % ", ".join(esito))
    sys.exit(1)
corpo = dati[radice[b"moov"][0]:radice[b"moov"][1]]
i = corpo.find(b"stsz")
campioni = struct.unpack(">I", corpo[i + 12:i + 16])[0] if i >= 0 else 0
print("MP4: valido, ftyp+moov+mdat (%d byte di dati), flusso H.264 (avc1+avcC)" % (radice[b"mdat"][1] - radice[b"mdat"][0]))
print("FOTOGRAMMI: %d" % campioni)
PYEOF
    cat "$D/mp4.txt"
    [ "$MP4_OK" -eq 0 ] || problema "l'MP4 non e' valido: $(cat "$D/mp4.txt")"
    FOTOGRAMMI=$(sed -n 's/^FOTOGRAMMI: //p' "$D/mp4.txt")
    if [ -n "$FOTOGRAMMI" ] && [ "$FPS_MIN" != 0 ]; then
        FPS=$(awk -v n="$FOTOGRAMMI" -v t="$SECONDI" 'BEGIN{printf "%.1f", n / t}')
        echo "codifica: $FOTOGRAMMI fotogrammi in $SECONDI s = $FPS fps (soglia $FPS_MIN)"
        if awk -v f="$FPS" -v m="$FPS_MIN" 'BEGIN{exit !(f < m)}'; then
            problema "codifica lenta: $FPS fps, soglia $FPS_MIN (codificatore H.264 software o lettura dei buffer)"
        fi
    fi
    if command -v ffprobe >/dev/null 2>&1; then
        CODEC=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 "$D/prova.mp4" 2>/dev/null || true)
        echo "ffprobe: codec video ${CODEC:-(nessuno)}"
        [ "$CODEC" = h264 ] || problema "ffprobe non vede un flusso h264 (vede: ${CODEC:-nessuno})"
    fi
fi

if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "CODEC: SI"
    exit 0
fi
echo "CODEC: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri ${#PROBLEMI[@]} problemi})"
exit 1
