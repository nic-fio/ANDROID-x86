#!/usr/bin/env bash
# Prova ripetibile della sospensione (binario 3-F, fase 3.6): N cicli sospensione/risveglio di fila in QEMU
# (predefinito 20), poi riavvio e spegnimento dal menu di accensione. Da lanciare sul server come utente
# nicfio; si stacca in background. Ultima riga del registro: "CICLI SOSPENSIONE: SI" oppure
# "CICLI SOSPENSIONE: NO (<motivo>)".
#
# Metodo. La VM parte da una live (--disco, UEFI come il tablet) con SELinux enforcing, scheda audio HDA
# virtuale (uscita registrata in un wav) e tutto il resto dell'immagine. Il guest NON e' tenuto sveglio
# (QEMU_SVEGLIO=0): ogni ciclo e'
#   1. schermo spento col tasto di sospensione (input keyevent KEYCODE_SLEEP), "stay on" tolto; poi si
#      aspetta che PowerManager e system_suspend sospendano da soli: il monitor di QEMU deve dire
#      "paused (suspended)" (la VM e' ferma davvero, non c'e' solo lo schermo spento);
#   2. risveglio dal monitor di QEMU, a rotazione: "tastiera" (sendkey: la tastiera PS/2 sveglia il sistema, e
#      lo schermo si riaccende da solo) e "monitor" (system_wakeup, l'evento ACPI generico, seguito da un tasto);
#   3. controlli dopo il risveglio (ognuno e' un problema se fallisce):
#      - sospensione avvenuta DAVVERO: /sys/power/suspend_stats/success cresce, fail no, e nel dmesg ci sono
#        "PM: suspend entry" e "PM: suspend exit" nuovi (con il modo, deep o s2idle), senza errori di
#        risveglio ne' avvisi del kernel (BUG, WARNING, Oops, blocchi, "PM: ... failed");
#      - adb risponde (tempo misurato), sys.boot_completed=1;
#      - nessun servizio e' stato ricreato: pid di system_server, surfaceflinger, audioserver, system_suspend,
#        logd, zygote, servicemanager (e dell'HAL Bluetooth se c'e') uguali al riferimento; nessun nuovo crash
#        (logcat -b crash) ne' ANR;
#      - schermo: Android e' sveglio (mWakefulness=Awake), lo screencap di SurfaceFlinger non e' nero, il
#        contatore dei fotogrammi di SurfaceFlinger (timestats) avanza dopo un tasto HOME, e lo schermo
#        vero della VM (screendump del monitor) non e' nero;
#      - tasti: due tasti del volume mandati dal monitor cambiano il volume (percorso tastiera -> EventHub ->
#        WindowManager -> AudioService vivo dopo il risveglio);
#      - rete: ping al gateway di QEMU e indirizzo di eth0;
#      - audio: la scheda e' ancora li' (/proc/asound/cards), i comandi del mixer (tinymix) sono uguali a prima,
#        l'app ProvaAudio suona un tono di 4 s e il wav registrato da QEMU cresce;
#      - servizi di sistema che rispondono: dumpsys wifi e bluetooth_manager (non appesi).
#      Dopo i cicli: stato delle sorgenti di risveglio (vendor.chuwi.sospensione.*, power/wakeup abilitato su tasto di
#      accensione, coperchio e tastiere) e rifiuti SELinux (avc) dei servizi di sospensione, inclusi quelli di
#      system_suspend sulle statistiche di risveglio.
#   4. Riavvio dal menu di accensione ("Restart") e nuovo avvio completo; spegnimento dal menu ("Power off").
#      Si verifica dall'uscita di QEMU (entro il tempo massimo, senza essere ucciso) e dalla console seriale:
#      "reboot: Restarting system" / "reboot: Power down", nessun errore di smontaggio o di file system.
# NON si possono provare in QEMU (annotati nel registro): risveglio dal tasto di accensione ACPI e dal
# coperchio (QEMU non li inoltra a una VM sospesa), Wi-Fi, Bluetooth e tocco (la VM non ha adattatori ne'
# touchscreen), consumo e confronto fra s2idle e deep (con --modo s2idle QEMU prova anche s2idle, ma non misura i consumi). Con la scheda video virtio-gpu lo
# schermo dopo una S3 vera resta fermo per un difetto del driver del kernel (solo VM): la prova usa la scheda
# video "std" (bochs), dove il controllo dello schermo e' valido; QEMU_VGA la cambia.
# Casi negativi (la prova deve saper dire NO): --simula suspend-bloccata (un wakelock del kernel impedisce la
# sospensione: lo schermo si spegne ma la macchina no) e --simula servizio-morto (audioserver ucciso
# durante la sospensione: cambia il pid).
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=cicli-sospensione
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
BANCO=${AVVIO_QEMU:-$DIR/avvio-qemu.sh}
PORTA=${QEMU_PORTA_ADB:-5591}
N=20
DISCO=
GIA_AVVIATA=0
PAUSA=3
ATTESA_AVVIO=300
ATTESA_SOSP=60
ATTESA_RIS=90
SPEGNIMENTO=1
SIMULA=
MODO=deep
STRUMENTI=$LAVORO/lavoro/3-C/strumenti

usage() {
    cat <<'EOF'
uso: cicli-sospensione.sh [N] [--disco <live.img>] [opzioni]
     cicli-sospensione.sh --stato
     cicli-sospensione.sh --help

Fa N cicli (predefinito 20) sospensione/risveglio di fila in QEMU, poi il riavvio e lo spegnimento dal menu di
accensione, e controlla dopo ogni risveglio adb, avvio completato, pid dei servizi, schermo, fotogrammi,
tasti, rete, audio (vedere l'intestazione dello script per l'elenco e il metodo). Si stacca in background.
Il risveglio alterna la tastiera PS/2 (sendkey) e system_wakeup del monitor di QEMU.

  N                       numero di cicli (1-200, predefinito 20)
  --disco FILE            immagine live da avviare, con console seriale (predefinito: l'ultima lavoro/*/live-seriale.img)
  --porta P               porta adb locale della VM (predefinita QEMU_PORTA_ADB oppure 5591)
  --gia-avviata           non avvia la VM: usa quella gia' accesa sulla porta (deve essere partita con
                          QEMU_SVEGLIO=0; senza audio registrato ne' prova di riavvio e spegnimento)
  --pausa S               secondi da tenere la VM sospesa prima del risveglio (predefinito 3)
  --attesa-sospensione S  secondi massimi per vedere la VM sospesa (predefinito 60)
  --senza-spegnimento     salta la fase di riavvio e spegnimento dal menu
  --strumenti DIR         dove sta ProvaAudio.apk (predefinito lavoro/3-C/strumenti)
  --modo s2idle           per un'immagine avviata con chuwi.sospensione=s2idle sulla riga di comando (crea-immagine-live.sh
                          --cmdline chuwi.sospensione=s2idle): in s2idle la VM non si ferma per QEMU, la sospensione si vede
                          dalla console seriale ("PM: suspend entry (s2idle)"), il risveglio e' solo da tastiera (l'interrupt
                          della tastiera sveglia solo se power/wakeup e' abilitato: prova il servizio) e il modo nel dmesg
                          e in vendor.chuwi.sospensione.modo deve essere s2idle (predefinito: deep, sospensione S3 di QEMU)
  --attesa-risveglio S    secondi massimi di attesa di adb dopo il risveglio (predefinito 90)
  --simula CASO           caso negativo, la prova deve dare NO: suspend-bloccata | servizio-morto |
                          risveglio-disabilitato (con --modo s2idle: power/wakeup della tastiera spento a mano, la tastiera
                          non deve piu' svegliare la VM)
  --stato                 stampa lo stato dell'ultima esecuzione e le ultime righe del registro
Variabili: QEMU_VGA (std), QEMU_MEM, QEMU_SMP (passate al banco avvio-qemu.sh).
Registro: /media/CHUWI-ANDROID/log/cicli-sospensione-<AAAA-MM-GG-HHMMSS>.log, tracce nella cartella omonima.
Stato (una riga): IN CORSO | FINITO OK | FALLITO: <motivo>
Ultima riga del registro: CICLI SOSPENSIONE: SI | CICLI SOSPENSIONE: NO (<motivo>)
Codice d'uscita del lavoratore (con --interno): 0 = SI, 1 = NO.
EOF
}

errore_uso() {
    echo "cicli-sospensione.sh: $1" >&2
    echo "provare: cicli-sospensione.sh --help" >&2
    exit 2
}

in_corso() { ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null; }

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessuna prova registrata"; fi
    if in_corso; then echo "Processo: in esecuzione"; else echo "Processo: non in esecuzione"; fi
    local ultimo
    ultimo=$(ls -1t "$LOG"/$NOME-*.log 2>/dev/null | head -n 1 || true)
    [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 12 "$ultimo"; }
}

INTERNO=0
REGISTRO=
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --interno) INTERNO=1; shift ;;
        --registro) [ $# -ge 2 ] || errore_uso "manca il valore di --registro"; REGISTRO=$2; shift 2 ;;
        --disco) [ $# -ge 2 ] || errore_uso "manca il valore di --disco"; DISCO=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || errore_uso "manca il valore di --porta"; PORTA=$2; shift 2 ;;
        --gia-avviata) GIA_AVVIATA=1; shift ;;
        --pausa) [ $# -ge 2 ] || errore_uso "manca il valore di --pausa"; PAUSA=$2; shift 2 ;;
        --attesa-sospensione) [ $# -ge 2 ] || errore_uso "manca il valore di --attesa-sospensione"; ATTESA_SOSP=$2; shift 2 ;;
        --senza-spegnimento) SPEGNIMENTO=0; shift ;;
        --attesa-risveglio) [ $# -ge 2 ] || errore_uso "manca il valore di --attesa-risveglio"; ATTESA_RIS=$2; shift 2 ;;
        --modo) [ $# -ge 2 ] || errore_uso "manca il valore di --modo"; MODO=$2; shift 2 ;;
        --strumenti) [ $# -ge 2 ] || errore_uso "manca il valore di --strumenti"; STRUMENTI=$2; shift 2 ;;
        --simula) [ $# -ge 2 ] || errore_uso "manca il valore di --simula"; SIMULA=$2; shift 2 ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [[ "$1" =~ ^[0-9]+$ ]] || errore_uso "numero di cicli non valido: $1"; N=$1; shift ;;
    esac
done
[ "$N" -ge 1 ] && [ "$N" -le 200 ] || errore_uso "il numero di cicli va da 1 a 200"
[[ "$PORTA" =~ ^[0-9]+$ ]] || errore_uso "--porta non valida"
[[ "$PAUSA" =~ ^[0-9]+$ ]] || errore_uso "--pausa non valida"
[[ "$ATTESA_SOSP" =~ ^[0-9]+$ ]] || errore_uso "--attesa-sospensione non valida"
[[ "$ATTESA_RIS" =~ ^[0-9]+$ ]] || errore_uso "--attesa-risveglio non valida"
[ "$SIMULA" != risveglio-disabilitato ] || [ "$MODO" = s2idle ] || errore_uso "--simula risveglio-disabilitato ha senso solo con --modo s2idle (in S3 QEMU sveglia comunque)"
case "$MODO" in deep | s2idle) ;; *) errore_uso "--modo: atteso deep o s2idle" ;; esac
[ "$MODO" = deep ] || [ "$GIA_AVVIATA" -eq 0 ] || errore_uso "--modo s2idle richiede di avviare la VM da qui (serve la console seriale)"
case "$SIMULA" in "" | suspend-bloccata | servizio-morto | risveglio-disabilitato) ;; *) errore_uso "--simula: caso sconosciuto: $SIMULA" ;; esac
if [ "$GIA_AVVIATA" -eq 0 ]; then
    if [ -z "$DISCO" ]; then
        DISCO=$(ls -1t "$LAVORO"/lavoro/*/live-seriale.img 2>/dev/null | head -n 1 || true)
    fi
    [ -n "$DISCO" ] && [ -f "$DISCO" ] || errore_uso "manca l'immagine live (--disco <live-seriale.img>)"
    DISCO=$(readlink -f "$DISCO")
fi
STRUMENTI=$(readlink -f "$STRUMENTI" 2>/dev/null || echo "$STRUMENTI")

if [ "$INTERNO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso; then echo "cicli-sospensione.sh: una prova e' gia' in corso (--stato)" >&2; exit 1; fi
    REGISTRO=$LOG/$NOME-$(date +%F-%H%M%S).log
    echo "IN CORSO" >"$STATO"
    extra=()
    [ -z "$DISCO" ] || extra+=(--disco "$DISCO")
    [ "$GIA_AVVIATA" -eq 0 ] || extra+=(--gia-avviata)
    [ "$SPEGNIMENTO" -eq 1 ] || extra+=(--senza-spegnimento)
    [ -z "$SIMULA" ] || extra+=(--simula "$SIMULA")
    setsid nohup bash "$SELF" --interno --registro "$REGISTRO" "$N" --porta "$PORTA" --pausa "$PAUSA" \
        --attesa-sospensione "$ATTESA_SOSP" --strumenti "$STRUMENTI" --modo "$MODO" --attesa-risveglio "$ATTESA_RIS" "${extra[@]}" >>"$REGISTRO" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!). Registro: $REGISTRO"
    echo "Controllo: $SELF --stato"
    exit 0
fi

# ------------------------------------------------------------------ lavoratore
exec 8>>"$LUCCHETTO"
flock -n 8 || { echo "un'altra prova e' in corso"; exit 1; }
D=${REGISTRO%.log}
mkdir -p "$D"
export QEMU_PORTA_ADB=$PORTA
export QEMU_PIDFILE=$LOG/$NOME-$PORTA.pid
export QEMU_SVEGLIO=0 QEMU_TIENI=1
unset QEMU_SELINUX QEMU_CMDLINE QEMU_DISCO_TIPO
SERIALE_ADB=127.0.0.1:$PORTA
MON=$LOG/avvio-qemu-$PORTA.run/monitor.sock
WAV=$D/uscita-audio.wav
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
SERIALE_LOG=""
PROBLEMI=()
NOTE=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
nota() { NOTE+=("$1"); echo "NOTA: $1"; }

finale() { # $1 = SI | NO (motivo)
    echo "CICLI SOSPENSIONE: $1"
    case $1 in SI) echo "FINITO OK" >"$STATO" ;; *) echo "FALLITO: ${1#NO }" >"$STATO" ;; esac
}
pulizia() {
    local rc=$?
    set +e
    if [ "$GIA_AVVIATA" -eq 0 ]; then "$BANCO" --ferma >>"$D/spegnimento-finale.txt" 2>&1; fi
    if [ "$rc" -ne 0 ] && ! grep -q '^CICLI SOSPENSIONE: ' "$REGISTRO" 2>/dev/null; then
        echo "CICLI SOSPENSIONE: NO (interrotta, codice $rc)"
        echo "FALLITO: interrotta, codice $rc" >"$STATO"
    fi
}
trap pulizia EXIT

[ -n "$ADB" ] || { finale "NO (adb non trovato)"; exit 1; }
command -v python3 >/dev/null || { finale "NO (manca python3)"; exit 1; }
[ "$GIA_AVVIATA" -eq 1 ] || [ -x "$BANCO" ] || { finale "NO (manca $BANCO)"; exit 1; }

A() { timeout 60 "$ADB" -s "$SERIALE_ADB" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r'; }
# sh_breve <secondi> <comando>: per i controlli dopo il risveglio, dove adb puo' non rispondere ancora
sh_breve() { local t=$1; shift; timeout "$t" "$ADB" -s "$SERIALE_ADB" shell "$@" 2>&1 | tr -d '\r'; }

mon() { # <comando HMP>: dialogo col monitor di QEMU
    [ -S "$MON" ] || return 1
    timeout 20 python3 -I -c '
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(3)
s.connect(sys.argv[1])
def leggi():
    out = b""
    try:
        while True:
            d = s.recv(65536)
            if not d:
                break
            out += d
            if b"(qemu)" in out[-32:]:
                break
    except socket.timeout:
        pass
    return out
leggi()
s.sendall(sys.argv[2].encode() + b"\n")
sys.stdout.write(leggi().decode("utf-8", "replace"))
' "$MON" "$1" | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | tr -d '\r'
}
stato_vm() { mon "info status" | sed -n 's/^VM status: *//p' | head -n 1; }
voci_s2idle() { strings "$SERIALE_LOG" 2>/dev/null | grep -c 'PM: suspend entry (s2idle)'; }
qemu_vivo() {
    local pid
    pid=$(cat "$QEMU_PIDFILE" 2>/dev/null) || return 1
    [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

# Attende che adb risponda a un comando; stampa i secondi impiegati; codice 1 se scade.
attendi_adb() { # <secondi massimi>
    # La connessione TCP di adb, rimasta senza risposta durante la sospensione, ritrasmette sempre piu' di rado:
    # si riparte da una connessione nuova (solo di questa porta; il server adb e' condiviso e non si ferma).
    local t0=$SECONDS max=$1
    while [ $((SECONDS - t0)) -lt "$max" ]; do
        timeout 5 "$ADB" disconnect "$SERIALE_ADB" >/dev/null 2>&1 || true
        timeout 5 "$ADB" connect "$SERIALE_ADB" >/dev/null 2>&1 || true
        if timeout 4 "$ADB" -s "$SERIALE_ADB" shell 'echo OK' 2>/dev/null | grep -q OK; then
            echo $((SECONDS - t0))
            return 0
        fi
        sleep 1
    done
    return 1
}

avvia_vm() { # <nome del giro>: avvia la VM dal disco e aspetta l'avvio completato
    local ris extra
    "$BANCO" --ferma >/dev/null 2>&1 || true
    sleep 2
    extra="-audiodev wav,id=chuwiwav,path=$WAV -device intel-hda,id=chuwihda -device hda-output,bus=chuwihda.0,audiodev=chuwiwav"
    QEMU_EXTRA="$extra" timeout $((ATTESA_AVVIO + 120)) "$BANCO" --disco "$DISCO" --uefi "$ATTESA_AVVIO" >"$D/avvio-$1.log" 2>&1
    ris=$(grep -v '^[[:space:]]*$' "$D/avvio-$1.log" | tail -n 1)
    echo "avvio ($1): $ris"
    # il file della console di QUESTA VM, dalla riga di comando di QEMU (altri agenti avviano altre VM con lo stesso banco)
    SERIALE_LOG=$(tr '\0' ' ' <"/proc/$(cat "$QEMU_PIDFILE" 2>/dev/null)/cmdline" 2>/dev/null | sed -n 's/.*-serial file:\([^ ]*\).*/\1/p')
    [ "$ris" = "AVVIO: SI" ]
}

# Elenco "nome=pid" dei processi che non devono essere ricreati.
SERVIZI="system_server surfaceflinger audioserver android.system.suspend-service logd servicemanager zygote64 zygote android.hardware.bluetooth-service.chuwi"
pid_servizi() {
    sh_breve 20 "ps -A -o PID,NAME" | awk -v elenco="$SERVIZI" 'BEGIN{n=split(elenco,a," "); for(i=1;i<=n;i++) v[a[i]]=1} ($2 in v){print $2"="$1}' | sort | tr '\n' ' '
}

pid_cambiati() { # <elenco prima> <elenco dopo>: i nomi con pid diverso o assenti, "nome prima->dopo"
    local x n p q
    for x in $1; do
        n=${x%%=*}; p=${x#*=}
        q=$(tr ' ' '\n' <<<"$2" | sed -n "s/^$n=//p")
        [ "$p" = "$q" ] || printf '%s %s->%s ' "$n" "$p" "${q:-assente}"
    done
}

# Analisi di un'immagine: "<larghezza>x<altezza> non_neri=<%> colori=<n>" da uno screencap grezzo o da un file PPM
analizza_schermo() { # grezzo | ppm  (legge da stdin)
    python3 -I -c '
import sys, struct
modo = sys.argv[1]
dati = sys.stdin.buffer.read()
try:
    if modo == "grezzo":  # screencap senza -p: intestazione di 3 o 4 interi a 32 bit (larghezza, altezza, formato[, spazio colori]), poi RGBA
        w, h, fmt = struct.unpack("<III", dati[:12])
        off = 16 if (len(dati) - 16) == w * h * 4 else 12
        px = dati[off:]
        paso = 4
    else:  # PPM P6
        parti = dati.split(b"\n", 3)
        w, h = [int(x) for x in parti[1].split()]
        px = parti[3]
        paso = 3
    n = len(px) // paso
    campione = max(1, n // 20000)
    non_neri = 0
    colori = set()
    tot = 0
    for i in range(0, n, campione):
        p = px[i * paso:i * paso + 3]
        tot += 1
        if p != b"\x00\x00\x00":
            non_neri += 1
        colori.add(p)
    print("%dx%d non_neri=%d%% colori=%d" % (w, h, 100 * non_neri // max(tot, 1), len(colori)))
except Exception as e:
    print("illeggibile: %s" % e)
' "$1"
}
schermo_ok() { # "non_neri=N% colori=C" -> vero se almeno 1% non nero e 4 colori
    local n c
    n=$(sed -n 's/.*non_neri=\([0-9]*\)%.*/\1/p' <<<"$1")
    c=$(sed -n 's/.*colori=\([0-9]*\).*/\1/p' <<<"$1")
    [ -n "$n" ] && [ -n "$c" ] && [ "$n" -ge 1 ] && [ "$c" -ge 4 ]
}

frame_totali() { # totalFrames globale di SurfaceFlinger (timestats)
    sh_breve 20 "dumpsys SurfaceFlinger --timestats -dump" | sed -n 's/^ *totalFrames = *\([0-9]*\).*/\1/p' | head -n 1
}
volume_musica() { sh_breve 20 "cmd media_session volume --stream 3 --get" | sed -n 's/.*volume is \([0-9]*\) in range.*/\1/p' | tail -n 1; }
stato_mixer() { sh_breve 30 "tinymix 2>&1" | md5sum | cut -c1-12; }

# ------------------------------------------------------------------ 0. avvio
echo "=== cicli-sospensione.sh: $N cicli, porta $PORTA, simula='${SIMULA:-niente}', inizio $(date '+%F %T') ==="
echo "IN CORSO" >"$STATO"
if [ "$GIA_AVVIATA" -eq 0 ]; then
    [ -f "$STRUMENTI/ProvaAudio.apk" ] || { finale "NO (manca $STRUMENTI/ProvaAudio.apk)"; exit 1; }
    echo "== 0. avvio della VM da $DISCO"
    avvia_vm giro1 || { finale "NO (l'avvio non e' riuscito: vedere $D/avvio-giro1.log)"; exit 1; }
else
    nota "VM gia' avviata: audio registrato, riavvio e spegnimento non provati"
    [ -S "$MON" ] || { finale "NO (nessun monitor di QEMU in $MON: la VM non e' partita da avvio-qemu.sh sulla porta $PORTA)"; exit 1; }
fi
case "$(stato_vm)" in *suspended*) echo "la VM era sospesa: la sveglio"; mon "system_wakeup" >/dev/null; sleep 0.5; mon "sendkey a" >/dev/null ;; esac
attendi_adb 90 >/dev/null || { finale "NO (adb non risponde dopo l'avvio)"; exit 1; }
timeout 40 "$ADB" -s "$SERIALE_ADB" root >/dev/null 2>&1 || true
attendi_adb 60 >/dev/null || { finale "NO (adb non risponde dopo adb root)"; exit 1; }

# ------------------------------------------------------------------ 1. riferimento
echo "== 1. riferimento prima dei cicli"
v=$(sh "getenforce")
echo "SELinux: $v"
[ "$v" = Enforcing ] || problema "SELinux non e' Enforcing ($v)"
echo "mem_sleep: $(sh 'cat /sys/power/mem_sleep')"
echo "modo scelto da chuwi-sospensione: $(sh 'getprop vendor.chuwi.sospensione.modo') (motivo: $(sh 'getprop vendor.chuwi.sospensione.motivo'), sorgenti di risveglio: $(sh 'getprop vendor.chuwi.sospensione.risvegli'))"
[ "$MODO" = deep ] || [ "$(sh 'getprop vendor.chuwi.sospensione.modo')" = s2idle ] || problema "--modo s2idle, ma vendor.chuwi.sospensione.modo non e' s2idle (l'immagine e' stata creata con chuwi.sospensione=s2idle?)"
[ -n "$(sh 'getprop vendor.chuwi.sospensione.modo')" ] || nota "il servizio chuwi-sospensione non ha scritto vendor.chuwi.sospensione.modo (immagine senza il componente hal/sospensione?)"
sh "settings put system screen_off_timeout 60000; settings put global stay_on_while_plugged_in 0; settings put secure lockscreen.disabled 1" >/dev/null
sh "svc power stayon true; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null
sh "dumpsys SurfaceFlinger --timestats -enable" >/dev/null
sh "cmd media_session volume --stream 3 --set 8" >/dev/null
if [ "$GIA_AVVIATA" -eq 0 ]; then
    A install -r "$STRUMENTI/ProvaAudio.apk" >"$D/install-audio.txt" 2>&1 || problema "installazione di ProvaAudio non riuscita ($(tail -n 1 "$D/install-audio.txt"))"
fi
sleep 3
RIF_PID=$(pid_servizi)
echo "pid di riferimento: $RIF_PID"
for s in system_server surfaceflinger audioserver android.system.suspend-service; do
    case "$RIF_PID" in *"$s="*) ;; *) problema "servizio $s non trovato al riferimento" ;; esac
done
RIF_MIXER=$(stato_mixer)
SCHEDE=$(sh "cat /proc/asound/cards")
echo "schede audio: $(tr '\n' ' ' <<<"$SCHEDE" | cut -c1-120)"
case "$SCHEDE" in *"no soundcards"* | "") nota "nessuna scheda audio nel guest: audio non verificabile" ; AUDIO_PRESENTE=0 ;; *) AUDIO_PRESENTE=1 ;; esac
RIF_CRASH=$(sh "logcat -b crash -d" | grep -c . || true)
RIF_ANR=$(sh "logcat -b all -d" | grep -c "ANR in" || true)
RIF_SUCCESS=$(sh "cat /sys/power/suspend_stats/success")
echo "suspend_stats iniziale: success=$RIF_SUCCESS fail=$(sh 'cat /sys/power/suspend_stats/fail')"
[[ "$RIF_SUCCESS" =~ ^[0-9]+$ ]] || { finale "NO (suspend_stats illeggibile: '$RIF_SUCCESS')"; exit 1; }
sh "logcat -c" >/dev/null 2>&1 || true

# ------------------------------------------------------------------ 2. cicli
echo "== 2. $N cicli di sospensione e risveglio"
SOMMA_SOSP=0
SOMMA_ADB=0
CICLI_OK=0
# Il dmesg del guest e' un buffer circolare: le righe nuove si riconoscono dal tempo del kernel, non dal conteggio.
dmesg_nuovo() { # <tempo precedente> <file dmesg intero> <file delle righe nuove>: stampa il nuovo tempo piu' alto
    python3 -I - "$1" "$2" "$3" <<'PY'
import re, sys
t0 = float(sys.argv[1] or 0)
massimo = t0
with open(sys.argv[2], errors="replace") as f, open(sys.argv[3], "w") as out:
    for r in f:
        m = re.match(r"\[\s*([0-9]+\.[0-9]+)\]", r)
        if m and float(m.group(1)) > t0:
            out.write(r)
            massimo = max(massimo, float(m.group(1)))
print(massimo)
PY
}
sh "dmesg" >"$D/dmesg-iniziale.txt"
DMESG_T0=$(dmesg_nuovo 0 "$D/dmesg-iniziale.txt" /dev/null)
if [ "$SIMULA" = risveglio-disabilitato ]; then
    sh 'for d in /sys/class/input/input*; do p=$(readlink -f $d); while [ "$p" != /sys/devices ] && [ -n "$p" ]; do [ -f $p/power/wakeup ] && echo disabled > $p/power/wakeup; p=$(dirname $p); done; done' >/dev/null
    echo "SIMULAZIONE: power/wakeup spento lungo la catena di ogni dispositivo di input; tastiera PS/2: $(sh 'cat /sys/devices/platform/i8042/serio0/power/wakeup')"
fi
if [ "$SIMULA" = suspend-bloccata ]; then
    sh "echo chuwi-prova-negativa > /sys/power/wake_lock" >/dev/null
    echo "SIMULAZIONE: wakelock del kernel 'chuwi-prova-negativa' preso: la macchina non deve sospendersi"
fi

for i in $(seq 1 "$N"); do
    c=$D/ciclo-$(printf %02d "$i")
    mkdir -p "$c"
    p_prima=$(( ${#PROBLEMI[@]} ))
    if [ $((i % 2)) -eq 1 ] || [ "$MODO" = s2idle ]; then via=tastiera; else via=monitor; fi
    echo "--- ciclo $i/$N ($(date +%T)), risveglio: $via"
    # 1. spegnimento dello schermo e attesa della sospensione vera
    vol_prima=$(volume_musica)
    [ "$MODO" != s2idle ] || VOCI0=$(voci_s2idle)
    sh_breve 20 "svc power stayon false; input keyevent KEYCODE_SLEEP" >/dev/null
    t0=$SECONDS
    sospesa=0
    while [ $((SECONDS - t0)) -lt "$ATTESA_SOSP" ]; do
        st=$(stato_vm)
        if [ "$MODO" = s2idle ]; then
            # s2idle: QEMU resta "running" (la CPU del guest e' in HLT): la sospensione si legge dalla console del guest
            [ "$(voci_s2idle)" -gt "$VOCI0" ] && { sospesa=1; st="running (s2idle)"; break; }
        else
            case "$st" in *suspended*) sospesa=1; break ;; esac
        fi
        sleep 1
    done
    if [ "$sospesa" -ne 1 ]; then
        problema "ciclo $i: la VM non si e' sospesa in ${ATTESA_SOSP} s (stato QEMU: '${st:-?}')"
        {
            echo "--- dumpsys power"; sh_breve 30 "dumpsys power | grep -E 'mWakefulness=|mHolding|Wake Locks|WAKE_LOCK|SCREEN'"
            echo "--- wakelock attivi (system_suspend)"; sh_breve 30 "dumpsys suspend_control_internal | grep -E '\\| *Active *\\|'" | cut -c1-110
            echo "--- /sys/power/wake_lock"; sh_breve 10 "cat /sys/power/wake_lock"
            echo "--- suspend_stats"; sh_breve 10 "for f in /sys/power/suspend_stats/*; do echo \$f \$(cat \$f); done"
        } >"$c/non-sospesa.txt" 2>&1
        sed -n '1,25p' "$c/non-sospesa.txt"
        break
    fi
    SOMMA_SOSP=$((SOMMA_SOSP + SECONDS - t0))
    echo "VM sospesa dopo $((SECONDS - t0)) s (QEMU: $st)"
    sleep "$PAUSA"
    [ "$MODO" = s2idle ] || [ "$(stato_vm)" = "paused (suspended)" ] || problema "ciclo $i: la VM si e' risvegliata da sola durante la pausa di $PAUSA s ($(stato_vm))"
    if [ "$SIMULA" = servizio-morto ] && [ "$i" -eq 2 ]; then SIM_KILL=1; else SIM_KILL=0; fi
    # 2. risveglio
    if [ "$via" = tastiera ]; then
        mon "sendkey a" >/dev/null
    else
        mon "system_wakeup" >/dev/null
        sleep 0.5
        mon "sendkey a" >/dev/null
    fi
    [ "$(stato_vm)" = running ] || problema "ciclo $i: dopo il risveglio ($via) QEMU non e' 'running' ($(stato_vm))"
    # 3. controlli
    ta=$(attendi_adb "$ATTESA_RIS") || { problema "ciclo $i: adb non risponde entro ${ATTESA_RIS} s dal risveglio"; break; }
    SOMMA_ADB=$((SOMMA_ADB + ta))
    sh_breve 20 "svc power stayon true; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null
    echo "adb di nuovo vivo dopo $ta s"
    if [ "$SIM_KILL" -eq 1 ]; then
        echo "SIMULAZIONE: ucciso audioserver"
        sh_breve 20 "kill -9 \$(pidof audioserver)" >/dev/null
        sleep 3
    fi
    # sospensione vera
    ok_s=$(sh_breve 20 "cat /sys/power/suspend_stats/success" | tail -n 1)
    ko_s=$(sh_breve 20 "cat /sys/power/suspend_stats/fail" | tail -n 1)
    echo "suspend_stats: success=$ok_s (prima dei cicli $RIF_SUCCESS) fail=$ko_s"
    [ "$ok_s" -ge $((RIF_SUCCESS + i)) ] 2>/dev/null || problema "ciclo $i: suspend_stats/success e' $ok_s, atteso almeno $((RIF_SUCCESS + i)): la sospensione non e' avvenuta davvero"
    [ "$ko_s" = 0 ] 2>/dev/null || problema "ciclo $i: suspend_stats/fail = $ko_s (sospensioni fallite)"
    sh_breve 40 "dmesg" >"$c/dmesg-intero.txt"
    DMESG_T0=$(dmesg_nuovo "$DMESG_T0" "$c/dmesg-intero.txt" "$c/dmesg-nuovo.txt")
    rm -f "$c/dmesg-intero.txt"
    grep -q 'PM: suspend entry' "$c/dmesg-nuovo.txt" || problema "ciclo $i: nel dmesg manca 'PM: suspend entry'"
    grep -q 'PM: suspend exit' "$c/dmesg-nuovo.txt" || problema "ciclo $i: nel dmesg manca 'PM: suspend exit'"
    modo=$(sed -n 's/.*PM: suspend entry (\(.*\)).*/\1/p' "$c/dmesg-nuovo.txt" | tail -n 1)
    echo "modo di sospensione: ${modo:-?}"
    [ "$MODO" = deep ] || [ "$modo" = s2idle ] || problema "ciclo $i: modo di sospensione '${modo:-?}', atteso s2idle"
    cattivi=$(grep -E 'BUG:|WARNING:|Oops|soft lockup|hung task|blocked for more than|PM: .*failed|failed to resume|Call Trace|Unable to handle' "$c/dmesg-nuovo.txt" | head -n 5)
    [ -z "$cattivi" ] || { problema "ciclo $i: avvisi del kernel dopo il risveglio: $(head -n 1 <<<"$cattivi")"; echo "$cattivi"; }
    # avvio completato e servizi
    bc=$(sh_breve 20 "getprop sys.boot_completed" | tail -n 1)
    [ "$bc" = 1 ] || problema "ciclo $i: sys.boot_completed='$bc'"
    pidi=$(pid_servizi)
    [ "$pidi" = "$RIF_PID" ] || problema "ciclo $i: servizi ricreati o scomparsi: $(pid_cambiati "$RIF_PID" "$pidi")"
    crash=$(sh_breve 20 "logcat -b crash -d" | grep -c . || true)
    anr=$(sh_breve 30 "logcat -b all -d" | grep -c "ANR in" || true)
    [ "$crash" = "$RIF_CRASH" ] || problema "ciclo $i: nuovi crash nel registro crash ($RIF_CRASH -> $crash)"
    [ "$anr" = "$RIF_ANR" ] || problema "ciclo $i: nuovo ANR ($RIF_ANR -> $anr)"
    # schermo
    sv=$(sh_breve 20 "dumpsys power" | sed -n 's/^ *mWakefulness=\([A-Za-z]*\).*/\1/p' | head -n 1)
    [ "$sv" = "Awake" ] || problema "ciclo $i: Android non e' sveglio (mWakefulness=${sv:-?})"
    f1=$(frame_totali)
    sh_breve 20 "input keyevent KEYCODE_HOME" >/dev/null
    sleep 2
    f2=$(frame_totali)
    echo "fotogrammi di SurfaceFlinger: $f1 -> $f2"
    { [[ "$f1" =~ ^[0-9]+$ ]] && [[ "$f2" =~ ^[0-9]+$ ]] && [ "$f2" -gt "$f1" ]; } || problema "ciclo $i: i fotogrammi di SurfaceFlinger non avanzano ($f1 -> $f2)"
    timeout 30 "$ADB" -s "$SERIALE_ADB" exec-out screencap 2>/dev/null | analizza_schermo grezzo >"$c/screencap.txt"
    echo "screencap: $(cat "$c/screencap.txt")"
    schermo_ok "$(cat "$c/screencap.txt")" || problema "ciclo $i: lo screencap e' nero o illeggibile ($(cat "$c/screencap.txt"))"
    rm -f "$c/schermo.ppm"
    mon "screendump $c/schermo.ppm" >/dev/null 2>&1
    if [ -s "$c/schermo.ppm" ]; then
        analizza_schermo ppm <"$c/schermo.ppm" >"$c/scanout.txt"
        echo "schermo della VM: $(cat "$c/scanout.txt")"
        schermo_ok "$(cat "$c/scanout.txt")" || problema "ciclo $i: lo schermo vero della VM e' nero dopo il risveglio ($(cat "$c/scanout.txt"))"
        rm -f "$c/schermo.ppm"
    else
        nota "ciclo $i: screendump del monitor non riuscito"
    fi
    # tasti del volume dal monitor
    vol_prima=$(volume_musica)
    if [ $((i % 2)) -eq 1 ]; then tasto=volumedown; else tasto=volumeup; fi
    mon "sendkey $tasto" >/dev/null; sleep 1; mon "sendkey $tasto" >/dev/null; sleep 1
    vol_dopo=$(volume_musica)
    echo "volume musica: $vol_prima -> $vol_dopo ($tasto x2)"
    { [[ "$vol_prima" =~ ^[0-9]+$ ]] && [[ "$vol_dopo" =~ ^[0-9]+$ ]] && [ "$vol_prima" != "$vol_dopo" ]; } || problema "ciclo $i: i tasti del volume non cambiano il volume ($vol_prima -> $vol_dopo)"
    # rete
    pg=$(sh_breve 20 "ping -c1 -W2 10.0.2.2" | sed -n 's/.*\(1 received\).*/\1/p')
    ip=$(sh_breve 20 "ip -4 addr show eth0" | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -n 1)
    echo "rete: eth0=${ip:-?} ping gateway: ${pg:-nessuna risposta}"
    [ -n "$pg" ] || problema "ciclo $i: nessuna risposta dal gateway di QEMU (10.0.2.2)"
    [ -n "$ip" ] || problema "ciclo $i: eth0 senza indirizzo IPv4"
    # servizi di sistema che devono rispondere
    for sv in wifi bluetooth_manager; do
        sh_breve 25 "dumpsys $sv" >"$c/dumpsys-$sv.txt" 2>&1
        [ -s "$c/dumpsys-$sv.txt" ] || problema "ciclo $i: dumpsys $sv non risponde"
    done
    # audio
    if [ "$AUDIO_PRESENTE" -eq 1 ] && [ "$GIA_AVVIATA" -eq 0 ]; then
        sch=$(sh_breve 20 "cat /proc/asound/cards")
        case "$sch" in "$SCHEDE") ;; *) problema "ciclo $i: l'elenco delle schede audio e' cambiato ($(tr '\n' ' ' <<<"$sch" | cut -c1-80))" ;; esac
        mx=$(stato_mixer)
        [ "$mx" = "$RIF_MIXER" ] || problema "ciclo $i: i comandi del mixer sono diversi da prima della sospensione"
        wav0=0; [ -f "$WAV" ] && wav0=$(stat -c %s "$WAV")
        sh_breve 20 "logcat -c; am force-stop org.chuwiandroid.provaaudio; am start -W -n org.chuwiandroid.provaaudio/.ProvaAudioActivity" >/dev/null
        sleep 8
        sh_breve 20 "logcat -d -s ProvaAudio:I" >"$c/audio.txt"
        grep -q 'TRACCIA: stato=1' "$c/audio.txt" || problema "ciclo $i: AudioTrack non inizializzata dopo il risveglio"
        grep -q 'FINE: ok' "$c/audio.txt" || problema "ciclo $i: l'app audio non e' arrivata alla fine"
        sleep 1
        wav1=$(stat -c %s "$WAV" 2>/dev/null || echo 0)
        echo "audio: tono suonato, wav registrato da QEMU $wav0 -> $wav1 byte"
        [ "$wav1" -gt $((wav0 + 100000)) ] || problema "ciclo $i: il wav registrato da QEMU non cresce ($wav0 -> $wav1): l'audio non esce"
        sh_breve 20 "am force-stop org.chuwiandroid.provaaudio" >/dev/null
    fi
    sh_breve 20 "input keyevent KEYCODE_HOME" >/dev/null
    if [ "${#PROBLEMI[@]}" -eq "$p_prima" ]; then CICLI_OK=$((CICLI_OK + 1)); echo "ciclo $i: OK"; else echo "ciclo $i: CON PROBLEMI"; fi
    # un problema grave (VM non sospesa, adb perso) ferma la serie sopra; gli altri non fermano
done
if [ "$SIMULA" = suspend-bloccata ]; then sh_breve 20 "echo chuwi-prova-negativa > /sys/power/wake_unlock" >/dev/null 2>&1; fi
echo "cicli riusciti: $CICLI_OK/$N"
[ "$CICLI_OK" -gt 0 ] && echo "medie: sospensione dopo $((SOMMA_SOSP / CICLI_OK)) s, adb di nuovo vivo dopo $((SOMMA_ADB / CICLI_OK)) s dal risveglio"

# ------------------------------------------------------------------ 3. sorgenti di risveglio, SELinux
if qemu_vivo || [ "$GIA_AVVIATA" -eq 1 ]; then
    attendi_adb 30 >/dev/null && {
        echo "== 3. sorgenti di risveglio e SELinux"
        sh_breve 20 "svc power stayon true" >/dev/null
        echo "risvegli riconosciuti: $(sh_breve 20 'getprop vendor.chuwi.sospensione.risvegli'); modo: $(sh_breve 20 'getprop vendor.chuwi.sospensione.modo')"
        sh_breve 30 'for d in /sys/class/input/input*; do n=$(cat $d/name); p=$(readlink -f $d); w=""; while [ "$p" != /sys/devices ] && [ -n "$p" ]; do [ -f $p/power/wakeup ] && w="$w $(cat $p/power/wakeup | cut -c1-1)"; p=$(dirname $p); done; echo "$n:$w"; done' >"$D/wakeup-input.txt"
        cat "$D/wakeup-input.txt"
        sh_breve 40 "dmesg" >"$D/dmesg-finale.txt"
        sh_breve 60 "logcat -d -b all" >"$D/logcat.txt"
        grep 'avc:' "$D/dmesg-finale.txt" "$D/logcat.txt" | grep -E 'scontext=u:r:(system_suspend|chuwi_sospensione):s0|tcontext=u:object_r:(sysfs_wakeup|sysfs_chuwi_sospensione):s0' | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-sospensione.txt" || true
        if [ -s "$D/avc-sospensione.txt" ]; then
            problema "rifiuti SELinux dei servizi di sospensione ($(wc -l <"$D/avc-sospensione.txt")): vedere avc-sospensione.txt"
            head -n 5 "$D/avc-sospensione.txt"
        else
            echo "nessun rifiuto SELinux per sospensione e statistiche di risveglio"
        fi
        grep -q -i 'Error opening kernel wakelock stats' "$D/logcat.txt" && problema "system_suspend non riesce a leggere le statistiche di risveglio ('Error opening kernel wakelock stats')"
    }
fi

# ------------------------------------------------------------------ 4. riavvio e spegnimento dal menu
voce_menu() { # <cartella> <nome voce in inglese> <nome in italiano>: apre il menu di accensione e tocca la voce
    local d=$1 b x1 y1
    sh_breve 20 "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME; svc power stayon true" >/dev/null
    sleep 1
    sh_breve 20 "input keyevent --longpress KEYCODE_POWER" >/dev/null
    sleep 3
    sh_breve 30 "uiautomator dump /sdcard/menu.xml >/dev/null 2>&1; cat /sdcard/menu.xml" >"$d/menu.xml"
    # il centro del riquadro della voce di menu, dal dump di uiautomator
    b=$(python3 -I - "$d/menu.xml" "$2" "$3" <<'PY'
import re, sys
import xml.etree.ElementTree as ET
try:
    radice = ET.parse(sys.argv[1]).getroot()
except Exception:
    sys.exit(0)
for n in radice.iter("node"):
    if n.get("text") in (sys.argv[2], sys.argv[3]):
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", n.get("bounds", ""))
        if m:
            x1, y1, x2, y2 = [int(v) for v in m.groups()]
            print((x1 + x2) // 2, (y1 + y2) // 2)
            break
PY
)
    [ -n "$b" ] || return 1
    read -r x1 y1 <<<"$b"
    echo "voce '$2' del menu a ($x1,$y1)"
    sh_breve 20 "input tap $x1 $y1" >/dev/null
}
attendi_uscita_qemu() { # <secondi>: vero se QEMU esce da solo
    local t0=$SECONDS
    while [ $((SECONDS - t0)) -lt "$1" ]; do
        qemu_vivo || { echo $((SECONDS - t0)); return 0; }
        sleep 1
    done
    return 1
}
controlla_console() { # <nome> <riga attesa> <da riga>: errori di smontaggio e di file system nella parte di console dopo <da riga>
    local nome=$1 attesa=$2 da=$3 f=$D/console-$1.txt
    strings "$SERIALE_LOG" 2>/dev/null | tail -n +"$da" >"$f"
    grep -q "$attesa" "$f" || problema "$nome: nella console manca '$attesa'"
    # Le righe "libprocessgroup: Unable to remove cgroup ...: Device or resource busy" sono rumore noto dell'arresto
    # (cgroup di processi ancora in uscita, questione e2 del piano): si contano, non sono errori di smontaggio.
    grep -c 'libprocessgroup: Unable to remove cgroup' "$f" | sed "s/^/righe libprocessgroup nella console ($nome): /"
    # init: "Cannot umount <bind mount>: Invalid argument" e' rumore (il bind non e' un punto di montaggio); ogni altro
    # "Cannot umount" (Permission denied, busy) vuol dire un file system lasciato montato allo spegnimento.
    cattivi=$(grep -v -e 'libprocessgroup:' -e 'Umounted' -e 'Cannot umount.*Invalid argument' "$f" | grep -E 'Cannot umount|EXT4-fs error|EXT4-fs \(.*\): .*(error|abort)|I/O error|Buffer I/O|Unable to handle|BUG:|Oops|Kernel panic|Failed to (un)?mount|unmount failed|reboot: .*(timed out|failed)' | sed 's/^\[[ 0-9.]*\] //' | sort -u | head -n 4)
    [ -z "$cattivi" ] || { problema "$nome: errori nella console durante lo spegnimento: $(head -n 1 <<<"$cattivi")"; echo "$cattivi"; }
}

if [ "$SPEGNIMENTO" -eq 1 ] && [ "$GIA_AVVIATA" -eq 0 ] && [ -z "$SIMULA" ]; then
    echo "== 4a. riavvio dal menu di accensione"
    if qemu_vivo && attendi_adb 60 >/dev/null; then
        mkdir -p "$D/riavvio"
        righe=$(strings "$SERIALE_LOG" 2>/dev/null | wc -l)
        if voce_menu "$D/riavvio" "Restart" "Riavvia"; then
            if u=$(attendi_uscita_qemu 120); then
                echo "QEMU uscito $u s dopo il tocco (con -no-reboot l'uscita e' il riavvio del guest)"
                controlla_console riavvio "reboot: Restarting system" "$((righe + 1))"
                avvia_vm giro2 && echo "dopo il riavvio il sistema e' ripartito" || problema "riavvio: il nuovo avvio non e' riuscito (vedere avvio-giro2.log)"
            else
                problema "riavvio: QEMU non e' uscito entro 120 s dal tocco su Restart"
            fi
        else
            problema "riavvio: voce 'Restart' non trovata nel menu di accensione (vedere riavvio/menu.xml)"
        fi
    else
        problema "riavvio: la VM non risponde, fase saltata"
    fi
    echo "== 4b. spegnimento dal menu di accensione"
    if qemu_vivo && attendi_adb 90 >/dev/null; then
        mkdir -p "$D/spegnimento"
        righe=$(strings "$SERIALE_LOG" 2>/dev/null | wc -l)
        if voce_menu "$D/spegnimento" "Power off" "Spegni"; then
            if u=$(attendi_uscita_qemu 120); then
                echo "QEMU uscito $u s dopo il tocco"
                controlla_console spegnimento "reboot: Power down" "$((righe + 1))"
            else
                problema "spegnimento: QEMU non e' uscito entro 120 s dal tocco su Power off"
            fi
        else
            problema "spegnimento: voce 'Power off' non trovata nel menu di accensione (vedere spegnimento/menu.xml)"
        fi
    else
        problema "spegnimento: la VM non risponde dopo il riavvio, fase saltata"
    fi
elif [ "$SPEGNIMENTO" -eq 1 ]; then
    nota "riavvio e spegnimento dal menu non provati (--gia-avviata o --simula)"
fi

# ------------------------------------------------------------------ riepilogo
nota "non provabili in QEMU: risveglio dal tasto di accensione ACPI e dal coperchio, Wi-Fi, Bluetooth e tocco al risveglio, consumo e confronto di consumi fra s2idle e deep (QEMU prova entrambi i modi, ma non misura nulla)"
echo "== riepilogo"
for n in "${NOTE[@]}"; do echo "NOTA: $n"; done
if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale SI
    exit 0
fi
m=${PROBLEMI[0]}
[ ${#PROBLEMI[@]} -le 1 ] || m="$m (e altri $((${#PROBLEMI[@]} - 1)) problemi)"
finale "NO ($m)"
exit 1
