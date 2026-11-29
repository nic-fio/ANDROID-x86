#!/usr/bin/env bash
# Prova dello specchio dello schermo con scrcpy vero (il visualizzatore che si usa da remoto), su una
# VM gia' avviata (adb sulla porta 5575 del server), senza finestra vera: SDL con il driver "dummy" e
# il disegno software, cosi' il client decodifica e conta i fotogrammi come con una finestra
# (--print-fps). Misura i fotogrammi al secondo durante uno scorrimento continuo, a 1280 di lato
# maggiore (-m1280) e alla dimensione dello schermo (senza -m).
# FACOLTATIVA: se scrcpy non c'e' stampa "SCRCPY: SALTATO" e esce con 0.
# Ultima riga: "SCRCPY: SI" | "SCRCPY: NO (motivo)" | "SCRCPY: SALTATO (motivo)".
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${QEMU_PORTA_ADB:-5575}
SECONDI=8
SOGLIA=30
SOLO_1280=0

usage() {
    cat <<'EOF'
uso: prova-scrcpy.sh [--porta P] [--secondi N] [--soglia FPS] [--solo-1280]
     prova-scrcpy.sh --help

Avvia scrcpy (senza finestra: SDL_VIDEODRIVER=dummy, SDL_RENDER_DRIVER=software) contro la VM
127.0.0.1:<porta> mentre scorre lo schermo con "input swipe", e legge le righe "NN fps" di
--print-fps. La media dei secondi interi dello scorrimento (dal secondo al penultimo) deve
raggiungere la soglia (predefinita 30). Due prove: "-m1280" e senza -m (dimensione dello schermo).
scrcpy si cerca in $SCRCPY (cartella o eseguibile), poi in /media/CHUWI-ANDROID/lavoro/scrcpy/
scrcpy-linux-x86_64-*/ (pacchetto ufficiale scaricato li', senza installare nulla), poi nel PATH.
Il pacchetto: https://github.com/Genymobile/scrcpy/releases (scrcpy-linux-x86_64-v<versione>.tar.gz).
Registri in /media/CHUWI-ANDROID/log/prova-scrcpy-<data>/.
  --porta P     porta adb della VM
  --secondi N   durata dello scorrimento di ogni prova (predefinita 8, almeno 4)
  --soglia FPS  soglia di fotogrammi al secondo (predefinita 30)
  --solo-1280   solo la prova con -m1280
EOF
}

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --porta) [ $# -ge 2 ] || { echo "prova-scrcpy.sh: manca il valore di $1" >&2; exit 2; }; PORTA=$2; shift 2 ;;
        --secondi) [ $# -ge 2 ] || { echo "prova-scrcpy.sh: manca il valore di $1" >&2; exit 2; }; SECONDI=$2; shift 2 ;;
        --soglia) [ $# -ge 2 ] || { echo "prova-scrcpy.sh: manca il valore di $1" >&2; exit 2; }; SOGLIA=$2; shift 2 ;;
        --solo-1280) SOLO_1280=1; shift ;;
        *) echo "prova-scrcpy.sh: argomento sconosciuto: $1" >&2; exit 2 ;;
    esac
done
[[ "$SECONDI" =~ ^[0-9]+$ ]] && [ "$SECONDI" -ge 4 ] || { echo "prova-scrcpy.sh: --secondi non valido (almeno 4)" >&2; exit 2; }

# --- scrcpy ---
BIN=""
if [ -n "${SCRCPY:-}" ]; then
    if [ -d "$SCRCPY" ]; then BIN=$SCRCPY/scrcpy; else BIN=$SCRCPY; fi
else
    for d in "$LAVORO"/lavoro/scrcpy/scrcpy-linux-x86_64-*/; do
        [ -x "${d}scrcpy" ] && BIN=${d}scrcpy
    done
    [ -n "$BIN" ] || BIN=$(command -v scrcpy || true)
fi
if [ -z "$BIN" ] || [ ! -x "$BIN" ]; then
    echo "SCRCPY: SALTATO (scrcpy non trovato: vedere --help)"
    exit 0
fi

ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "SCRCPY: NO (adb non trovato)"; exit 1; }
export ADB
SERIALE=127.0.0.1:$PORTA
D=$LOG/prova-scrcpy-$(date +%F-%H%M%S)
mkdir -p "$D"

if [ "$(timeout 30 "$ADB" -s "$SERIALE" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)" != 1 ]; then
    echo "SCRCPY: NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi

# dimensioni dello schermo per gli scorrimenti
LD=$(timeout 30 "$ADB" -s "$SERIALE" shell "wm size" | tr -d '\r' | sed -n 's/.*: \([0-9]*\)x\([0-9]*\).*/\1 \2/p' | tail -n 1)
LARG=${LD% *}
ALT=${LD#* }
[[ "$LARG" =~ ^[0-9]+$ ]] || { LARG=1920; ALT=1080; }
timeout 30 "$ADB" -s "$SERIALE" shell "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null 2>&1 || true

PROBLEMI=()
prova() { # prova <nome> [opzioni di scrcpy]
    local nome=$1 log fine media n
    shift
    log=$D/scrcpy-$nome.log
    # scorrimento continuo per SECONDI secondi, mentre scrcpy parte e legge
    (
        fine=$((SECONDS + SECONDI))
        while [ "$SECONDS" -lt "$fine" ]; do
            timeout 10 "$ADB" -s "$SERIALE" shell input swipe $((LARG / 2)) $((ALT * 75 / 100)) $((LARG / 2)) $((ALT * 25 / 100)) 250 >/dev/null 2>&1 || true
        done
    ) &
    local pid_scorrimento=$!
    # timeout manda SIGINT a scrcpy (che esce pulito e scrive il registro): niente sottoshell, un
    # processo lanciato in sottoshell in background ignora SIGINT e perde l'uscita bufferizzata
    SDL_VIDEODRIVER=dummy SDL_RENDER_DRIVER=software timeout -s INT -k 10 "$((SECONDI + 1))" \
        "$BIN" -s "$SERIALE" --no-audio --print-fps -V debug "$@" >"$log" 2>&1 &
    local pid_scrcpy=$!
    wait "$pid_scrcpy" 2>/dev/null || true
    wait "$pid_scorrimento" 2>/dev/null || true
    # righe "NN fps": dal secondo al penultimo secondo di scorrimento
    n=$(grep -c -E '^INFO: [0-9]+ fps' "$log" || true)
    media=$( (grep -E '^INFO: [0-9]+ fps' "$log" || true) | sed -n "2,$((SECONDI - 1))p" | awk '{s += $2; k++} END {if (k) printf "%.1f", s / k; else print "0"}')
    echo "scrcpy $nome ($*): $( (grep -E '^INFO: Texture' "$log" || true) | head -n 1 | sed 's/INFO: //'), righe fps $n; fps per secondo: $( (grep -E '^INFO: [0-9]+ fps' "$log" || true) | awk '{printf "%s ", $2}')"
    echo "   media durante lo scorrimento: $media fps (soglia $SOGLIA)"
    if ! grep -q -E '^INFO: Texture' "$log"; then
        PROBLEMI+=("scrcpy $nome: nessun fotogramma decodificato (vedere $log)")
    elif awk -v m="$media" -v s="$SOGLIA" 'BEGIN{exit !(m < s)}'; then
        PROBLEMI+=("scrcpy $nome: $media fps, soglia $SOGLIA")
    fi
}

prova 1280 -m1280
[ "$SOLO_1280" -eq 1 ] || prova intero

if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "SCRCPY: SI"
    exit 0
fi
echo "SCRCPY: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri ${#PROBLEMI[@]} problemi})"
exit 1
