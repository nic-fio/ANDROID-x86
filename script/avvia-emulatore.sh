#!/usr/bin/env bash
# Avvia l'emulatore incluso in AOSP (senza finestra, senza audio, con KVM) e verifica l'avvio.
# Da lanciare sul server come utente nicfio. Ultima riga: "AVVIO: SI" oppure "AVVIO: NO (<motivo>)".
# Su host ibridi (core veloci + core efficienti) l'emulatore libero di girare su tutti i core si
# blocca ogni tanto all'avvio: per questo parte vincolato (taskset) ai soli core veloci, ricavati
# da /sys/devices/cpu_core/cpus (motivo e misure in SERVER.md). Su host non ibridi nessun vincolo.
# Variabile EMULATORE_CPU: "libero" = nessun vincolo; un elenco per taskset -c (es. 12-19) = quello.
# Opzione --stato: stampa la riga di stato dell'ultima esecuzione.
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
# Cartella di sysfs con cpu_core/ e cpu_atom/; si cambia solo nelle prove (host ibrido simulato).
SYSFS_CPU=${EMULATORE_SYSFS_PROVA:-/sys/devices}

usage() {
    cat <<'EOF'
uso: avvia-emulatore.sh <bersaglio> [secondi di attesa]
     avvia-emulatore.sh --ferma
     avvia-emulatore.sh --stato
     avvia-emulatore.sh --help

Avvia l'emulatore incluso in AOSP (build già compilata col bersaglio indicato) senza
finestra, senza audio, con KVM; aspetta che "adb shell getprop sys.boot_completed" dia 1
e salva una schermata in /media/CHUWI-ANDROID/log/home-<AAAA-MM-GG-HHMM>.png.

  <bersaglio>  lo stesso passato a compila.sh (stringa per lunch)
  [secondi]    tempo massimo di attesa dell'avvio (predefinito: 600); allo scadere
               l'emulatore viene spento e lo script esce con errore
  --ferma      spegne l'emulatore avviato da questo script
  --stato      stampa la riga di stato dell'ultima esecuzione
  -h, --help   mostra questo aiuto

CPU dell'emulatore: su host ibrido (esistono /sys/devices/cpu_core/cpus e cpu_atom/cpus, non
vuoti) l'emulatore parte con "taskset -c" sui soli core veloci (cpu_core), perché lasciato
libero fra core di tipo diverso l'avvio si blocca ogni tanto (vedere SERVER.md); su host non
ibrido nessun vincolo.
Variabile d'ambiente EMULATORE_CPU per forzare la scelta:
  (vuota)      scelta automatica
  libero       nessun vincolo, anche su host ibrido
  <elenco>     elenco accettato da "taskset -c" (es. 12-19, 0-3,12-15)
La scelta fatta è scritta nel registro ("CPU dell'emulatore: ...").

Se l'avvio non si completa (tempo scaduto o emulatore morto), prima di spegnere si salvano le
tracce per la diagnosi in /media/CHUWI-ANDROID/log/avvia-emulatore-<AAAA-MM-GG-HHMM>.diag/.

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

# Raccoglie le tracce per capire un avvio fallito in $LOG/$NOME-$data.diag/; da chiamare PRIMA di
# spegni. Ogni comando ha il suo timeout e nessuno può far fallire lo script (tempo massimo ~90 s).
# Se l'emulatore è già morto si salva solo lo stato di adb.
diagnosi() {
    local d=$LOG/$NOME-$data.diag pid qemu="" p
    mkdir -p "$d" 2>/dev/null || return 0
    # salva <file> <secondi> <comando...>: uscita e errori nel file, mai un errore verso lo script
    salva() { local f=$1 t=$2; shift 2; timeout "$t" "$@" >"$d/$f" 2>&1 || true; }
    say "Raccolta della diagnosi in $d ..."
    salva adb.txt 10 adb devices -l
    timeout 10 adb -s "$SERIALE" get-state >>"$d/adb.txt" 2>&1 || true
    if emulatore_vivo; then
        pid=$(cat "$PIDFILE" 2>/dev/null || true)
        qemu=$(timeout 10 pgrep -g "$pid" -f 'qemu-system' 2>/dev/null | paste -sd, - || true)
        {
            echo "emulator pid=$pid qemu pid=${qemu:-nessuno}"
            if [ -n "$qemu" ]; then
                timeout 10 ps -L -o tid,psr,pcpu,stat,comm -p "$qemu" || true
                echo
                for p in ${qemu//,/ }; do
                    tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null || true
                    echo
                    timeout 10 taskset -cp "$p" || true
                done
            else
                timeout 10 taskset -cp "$pid" || true
            fi
        } >"$d/host-threads.txt" 2>&1 || true
        salva props.txt 10 adb -s "$SERIALE" shell "getprop | grep -E 'boot|init.svc'"
        salva dmesg.txt 15 adb -s "$SERIALE" shell dmesg
        salva logcat.txt 25 adb -s "$SERIALE" logcat -d
        salva guest-top.txt 10 adb -s "$SERIALE" shell "cat /proc/loadavg; top -b -n 1 | head -25"
        sleep 2
        [ -z "$qemu" ] || salva host-threads-2.txt 10 ps -L -o tid,psr,pcpu,stat,comm -p "$qemu"
    else
        echo "emulatore non più in esecuzione al momento della diagnosi" >"$d/host-threads.txt"
    fi
    say "Diagnosi salvata in $d"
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
    --stato)
        if [ -r "$STATO" ]; then
            cat "$STATO"
        else
            echo "nessuna esecuzione registrata"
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

# Sceglie le CPU dell'emulatore: imposta cpu_vincolo (vuoto = nessun vincolo) e cpu_descr
# (testo per il registro). Valore non valido di EMULATORE_CPU: imposta motivo e ritorna 1.
cpu_vincolo=""
cpu_descr=""
scegli_cpu() {
    local richiesta=${EMULATORE_CPU:-} veloci efficienti
    cpu_vincolo=""
    if [ "$richiesta" = "libero" ]; then
        cpu_descr="tutte (EMULATORE_CPU=libero)"
    elif [ -n "$richiesta" ]; then
        if ! [[ "$richiesta" =~ ^[0-9]+(-[0-9]+)?(,[0-9]+(-[0-9]+)?)*$ ]]; then
            motivo="EMULATORE_CPU non valida: \"$richiesta\" (atteso \"libero\" o un elenco come 12-19 o 0-3,12-15)"
            return 1
        fi
        cpu_vincolo=$richiesta
        cpu_descr="$richiesta (EMULATORE_CPU)"
    else
        veloci=$(tr -d '[:space:]' 2>/dev/null <"$SYSFS_CPU/cpu_core/cpus" || true)
        efficienti=$(tr -d '[:space:]' 2>/dev/null <"$SYSFS_CPU/cpu_atom/cpus" || true)
        if [ -n "$veloci" ] && [ -n "$efficienti" ]; then
            cpu_vincolo=$veloci
            cpu_descr="$veloci (host ibrido, solo core veloci)"
        else
            cpu_descr="tutte (host non ibrido)"
        fi
    fi
}

# Qualunque uscita dopo questo punto stampa come ultima riga l'esito.
motivo="errore imprevisto"
finale=0
lanciato=0 # vale 1 solo se l'emulatore è stato avviato da questa esecuzione
trap 'rc=$?
      if [ "$finale" -eq 0 ]; then
          if [ "$lanciato" -ne 0 ]; then
              [ "$motivo" = "interrotto da segnale" ] || diagnosi || true
              spegni
          fi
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

# Scelta delle CPU (vedere scegli_cpu); se serve il vincolo, taskset deve esserci e accettare l'elenco.
motivo="scelta delle CPU dell'emulatore fallita"
scegli_cpu || exit 1
if [ -n "$cpu_vincolo" ]; then
    motivo="taskset non installato (serve per vincolare l'emulatore alle CPU $cpu_vincolo)"
    command -v taskset >/dev/null 2>&1 || exit 1
    motivo="taskset rifiuta l'elenco di CPU \"$cpu_vincolo\" (EMULATORE_CPU o sysfs)"
    taskset -c "$cpu_vincolo" true >/dev/null 2>&1 || exit 1
fi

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
# taskset fa exec dell'emulatore, quindi il pid nel file resta quello di emulator; il vincolo
# di CPU è ereditato dai processi figli (qemu-system).
# -feature -GLAsyncSwap: spegne la funzione dell'emulatore che usa il driver goldfish_sync, dove
# l'avvio si incastrava ogni tanto (causa del blocco saltuario, fase 1.0: misure in SERVER.md).
motivo="avvio dell'emulatore non riuscito"
say "CPU dell'emulatore: $cpu_descr"
# Il server adb deve essere già attivo prima dell'emulatore: i blocchi misurati (SERVER.md) sono
# comparsi solo quando il server adb partiva da zero durante l'avvio.
timeout 30 adb start-server >>"$REG" 2>&1 || true
vincolo=()
[ -z "$cpu_vincolo" ] || vincolo=(taskset -c "$cpu_vincolo")
lanciato=1
setsid bash -c 'echo $$ >"$1"; shift; exec "$@"' _ "$PIDFILE" \
    "${vincolo[@]}" emulator -port "$PORTA" -no-window -no-audio -no-snapshot -no-boot-anim -no-metrics \
    -accel on -gpu swiftshader_indirect -netdelay none -netspeed full \
    -feature -GLAsyncSwap \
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
