#!/usr/bin/env bash
# Avvia l'emulatore incluso in AOSP (senza finestra, senza audio, con KVM) e verifica l'avvio.
# Da lanciare sul server come utente nicfio. Ultima riga: "AVVIO: SI" oppure "AVVIO: NO (<motivo>)".
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
NOME=avvia-emulatore
STATO=$LOG/$NOME.stato
PIDFILE=$LOG/emulatore.pid
PORTA=5554
SERIALE=emulator-$PORTA
ATTESA_PREDEFINITA=600

usage() {
    cat <<'EOF'
uso: avvia-emulatore.sh <bersaglio> [secondi di attesa]
     avvia-emulatore.sh --ferma
     avvia-emulatore.sh --help

Avvia l'emulatore incluso in AOSP (build già compilata col bersaglio indicato) senza
finestra, senza audio, con KVM; aspetta che "adb shell getprop sys.boot_completed" dia 1
e salva una schermata in /media/CHUWI-ANDROID/log/home-<AAAA-MM-GG-HHMM>.png.

  <bersaglio>  lo stesso passato a compila.sh (stringa per lunch)
  [secondi]    tempo massimo di attesa dell'avvio (predefinito: 600); allo scadere
               l'emulatore viene spento e lo script esce con errore
  --ferma      spegne l'emulatore avviato da questo script
  -h, --help   mostra questo aiuto

Ultima riga stampata: "AVVIO: SI" oppure "AVVIO: NO (<motivo>)".
Registro (anche l'output dell'emulatore): /media/CHUWI-ANDROID/log/avvia-emulatore-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/avvia-emulatore.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "avvia-emulatore.sh: $1" >&2
    echo "provare: avvia-emulatore.sh --help" >&2
    exit 2
}

# Vero se il pid nel file è vivo ed è un emulatore.
emulatore_vivo() {
    local pid
    pid=$(cat "$PIDFILE" 2>/dev/null) || return 1
    [[ "$pid" =~ ^[0-9]+$ ]] && [ -r "/proc/$pid/cmdline" ] &&
        tr '\0' ' ' <"/proc/$pid/cmdline" | grep -q 'emulator'
}

# Spegne il gruppo di processi dell'emulatore (TERM, poi KILL se serve).
spegni() {
    local pid
    emulatore_vivo || { rm -f "$PIDFILE"; return 0; }
    pid=$(cat "$PIDFILE")
    kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        kill -0 "$pid" 2>/dev/null || break
        sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then
        kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null || true
    fi
    rm -f "$PIDFILE"
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --ferma)
        if emulatore_vivo; then
            spegni
            echo "Emulatore spento."
        else
            rm -f "$PIDFILE"
            echo "Nessun emulatore in esecuzione (avviato da questo script)."
        fi
        exit 0
        ;;
    -*) errore_uso "opzione sconosciuta: $1" ;;
    "") errore_uso "manca il bersaglio" ;;
esac
[ $# -le 2 ] || errore_uso "troppi parametri"
bersaglio=$1
attesa=${2:-$ATTESA_PREDEFINITA}
[[ "$attesa" =~ ^[0-9]+$ ]] && [ "$attesa" -ge 1 ] || errore_uso "secondi di attesa non validi: $attesa"

[ -d "$LOG" ] || { echo "avvia-emulatore.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
data=$(date +%F-%H%M)
REG=$LOG/$NOME-$data.log
say() { # messaggio su stdout e nel registro
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

# Qualunque uscita dopo questo punto stampa come ultima riga l'esito.
motivo="errore imprevisto"
finale=0
lanciato=0 # vale 1 solo se l'emulatore è stato avviato da questa esecuzione
trap 'rc=$?
      if [ "$finale" -eq 0 ]; then
          [ "$lanciato" -eq 0 ] || spegni
          echo "FALLITO: $motivo" >"$STATO"
          say "AVVIO: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT

echo "IN CORSO" >"$STATO"
say "=== avvia-emulatore.sh: bersaglio $bersaglio, attesa massima ${attesa}s, $(date '+%F %T') ==="

motivo="sorgenti AOSP assenti in $AOSP (manca build/envsetup.sh)"
[ -f "$AOSP/build/envsetup.sh" ] || exit 1

motivo="emulatore già in esecuzione (usare --ferma)"
! emulatore_vivo || exit 1

motivo="/dev/kvm non accessibile all'utente $(id -un)"
[ -r /dev/kvm ] && [ -w /dev/kvm ] || exit 1

# Ambiente di AOSP (envsetup + lunch) in una shell a parte: envsetup.sh non regge "set -eu".
# Si importano solo le variabili che servono.
motivo="source build/envsetup.sh o lunch $bersaglio falliti (vedere il registro)"
envfile=$(mktemp "$LOG/ambiente.XXXXXX")
trap_extra() { rm -f "$envfile"; }
if ! (cd "$AOSP" && bash -c '
        source build/envsetup.sh >/dev/null 2>&1 || exit 1
        lunch "$1" >&2 || exit 1
        for v in PATH ANDROID_PRODUCT_OUT ANDROID_BUILD_TOP ANDROID_HOST_OUT ANDROID_SOONG_HOST_OUT \
                 ANDROID_EMULATOR_PREBUILTS ANDROID_PREBUILTS; do
            [ -z "${!v:-}" ] || printf "export %s=%q\n" "$v" "${!v}"
        done
    ' _ "$bersaglio" >"$envfile" 2>>"$REG" </dev/null); then
    trap_extra
    exit 1
fi
# shellcheck disable=SC1090
source "$envfile"
trap_extra

motivo="comando emulator o adb non trovati dopo lunch"
command -v emulator >/dev/null 2>&1 && command -v adb >/dev/null 2>&1 || exit 1

# --- Avvio emulatore, staccato dalla sessione; il pid va nel file (exec mantiene lo stesso pid) ---
motivo="avvio dell'emulatore non riuscito"
lanciato=1
setsid bash -c 'echo $$ >"$1"; shift; exec "$@"' _ "$PIDFILE" \
    emulator -port "$PORTA" -no-window -no-audio -no-snapshot -no-boot-anim -no-metrics \
    -accel on -gpu swiftshader_indirect -netdelay none -netspeed full \
    >>"$REG" 2>&1 </dev/null &
sleep 2
say "Emulatore avviato (pid $(cat "$PIDFILE" 2>/dev/null || echo '?')), attendo il completamento dell'avvio..."

# --- Attesa dell'avvio, con tempo limite ---
timeout 30 adb start-server >>"$REG" 2>&1 || true
avviato=0
while [ "$SECONDS" -lt "$attesa" ]; do
    if ! emulatore_vivo; then
        motivo="l'emulatore si è fermato prima di completare l'avvio (vedere il registro)"
        exit 1
    fi
    if [ "$(timeout 15 adb -s "$SERIALE" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r\n' || true)" = "1" ]; then
        avviato=1
        break
    fi
    sleep 5
done
motivo="tempo scaduto: avvio non completato entro ${attesa}s"
[ "$avviato" -eq 1 ] || exit 1

# --- Schermata ---
say "Avvio completato dopo ${SECONDS}s."
sleep 10 # lascia assestare la schermata iniziale
png=$LOG/home-$data.png
if timeout 30 adb -s "$SERIALE" exec-out screencap -p >"$png" 2>>"$REG" && [ -s "$png" ]; then
    say "Schermata salvata in $png"
else
    rm -f "$png"
    say "AVVISO: schermata non riuscita (l'avvio è comunque completato)"
fi

finale=1
echo "FINITO OK" >"$STATO"
say "AVVIO: SI"
