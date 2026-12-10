#!/usr/bin/env bash
# Prova dell'orologio d'uscita di Web Audio nel browser (Firefox) (binario M10). Gira sul server (utente nicfio, niente sudo) e si stacca
# subito in background (setsid + nohup). Ultima riga del registro: "OROLOGIO USCITA: SI" oppure "OROLOGIO USCITA: NO (<motivo>)".
#
# Perche': con latencyHint predefinito ("interactive") l'AudioContext di Chromium avanzava a 0,469 del tempo vero: l'uscita dell'HAL
# "primary" dichiarava 85 ms (mixer di AudioFlinger a 4096 frame per giro) e la traccia di Chromium (AAudio legacy, burst 960) ne
# tiene 1920: underrun continui. La patch audio/0004 porta l'uscita a circa 20 ms (1024 frame per giro). Questa prova misura il
# difetto (prima) e la correzione (dopo), con le stesse misure della sessione sul tablet (log/m10-tablet-2026-12-05/).
#
# Metodo:
#  1. Senza --seriale/--indirizzo: avvia in QEMU i prodotti (predefinito la build in aosp/out) con una scheda HDA virtuale la cui uscita
#     QEMU registra su wav (come hal/audio/prova-audio.sh; il wav si cancella alla fine). Con --seriale o --indirizzo si usa invece un
#     dispositivo gia' acceso (il tablet vero, un'altra VM): nessuna VM, ma serve adb root (userdebug: se dopo "adb root" id -u non
#     e' 0 la prova si ferma subito con NO); nulla viene installato.
#  2. Scrive user.js nel profilo di Firefox (adb root; autoplay senza gesto; si toglie alla fine; la toglie anche dalle preferenze
#     eventualmente messe a mano dall'utente, vedere firefox-comune.sh) con media.cubeb.backend=opensl (audio dal mixer, vedere 3b),
#     avvia server.py (porta libera a ogni corsa, solo 127.0.0.1) e fa "adb reverse"; apre in Firefox orologio-uscita/pagina.html.
#  3. La pagina (sola uscita, niente microfono) misura quattro varianti: interactive (10 s), interactive a 44100 Hz, playback,
#     interactive con ScriptProcessor. Per ognuna: orologio di AudioContext contro orologio vero. Durante la prima lo script prende due
#     fotografie di "dumpsys media.audio_flinger" a distanza nota (1,5 s e sec-1,5 s dopo l'inizio della finestra).
#  3b. Firefox (R-A10) di serie suona con AAudio in modo MMAP esclusivo (thread AudioMmapOut_*, HAL a 480 frame): salta il mixer di
#     AudioFlinger, cioe' proprio il punto corretto dalla patch audio/0004 (4096 frame per giro contro i 1920 della traccia del
#     client), e la prova non scoprirebbe una regressione. aaudio.mmap_policy=1 non basta (provato: la policy di sistema resta 2,
#     AUTO, dall'HAL, e Firefox resta in MMAP). Per questo la prova chiede a Gecko il backend audio OpenSL ES
#     (media.cubeb.backend=opensl nel user.js; OROLOGIO_USCITA_CUBEB=aaudio per il percorso di serie): la traccia passa dal mixer
#     e si leggono underrun e frame per giro. analizza.py inoltre controlla che ogni thread del mixer giri a circa 1024 frame
#     (massimo 1536) e da' NO se il browser risulta ancora in MMAP. Limite: il percorso MMAP di serie di Firefox non e' provato.
#  4. analizza.py stampa la tabella (rapporto per variante, underrun della traccia del browser nella crescita fra le due fotografie,
#     frame per giro del mixer) e il verdetto: SI se tutti i rapporti stanno in 0,97-1,03 e gli underrun non crescono.
# Uscita del lavoratore: 0 = SI, 1 = NO. Il lancio ritorna 0 appena il lavoratore e' partito, 2 = uso errato.
set -Eeuo pipefail
export LC_ALL=C
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${OROLOGIO_USCITA_LOG:-$LAVORO/log}
NOME=orologio-uscita-qemu
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
PIDFILE=$LOG/$NOME.pid
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")
PAGINA_DIR=$AQUI/orologio-uscita
AVVIO_QEMU=${AVVIO_QEMU:-$AQUI/avvio-qemu.sh}
PRODOTTI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA_ADB_VM=${QEMU_PORTA_ADB:-5604}
# R-A10: il browser e' Firefox ufficiale (org.mozilla.firefox); l'autoplay senza gesto si da' con user.js nel profilo
PKG=${OROLOGIO_USCITA_PKG:-org.mozilla.firefox}
# shellcheck source=firefox-comune.sh
source "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/firefox-comune.sh"
SEC=10
ATTESA=600          # quanto aspettare il dispositivo gia' acceso (s)
SERIALE_DATO=""
INDIRIZZO=""
PORTA_TABLET=5555
PRIMO_PIANO=0

ADB=${ADB:-}
if [ -z "$ADB" ]; then
    if [ -x "$LAVORO/aosp/out/host/linux-x86/bin/adb" ]; then
        ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
    else
        ADB=$(command -v adb 2>/dev/null || true)
    fi
fi

usage() {
    cat <<'EOF'
uso: orologio-uscita-qemu.sh [opzioni]
     orologio-uscita-qemu.sh --stato
     orologio-uscita-qemu.sh --ferma
     orologio-uscita-qemu.sh --help

Misura se l'orologio di Web Audio in Firefox (AudioContext, latencyHint predefinito e altre tre varianti) va alla velocita'
del tempo vero, e che cosa fa AudioFlinger nel frattempo (frame per giro del mixer, underrun della traccia del browser).
Senza opzioni avvia i prodotti di aosp/out in QEMU (scheda HDA virtuale registrata su wav, come prova-audio.sh). Si stacca in
background e ritorna subito. Ultima riga del registro: OROLOGIO USCITA: SI/NO (motivo). SI = tutti i rapporti in 0,97-1,03 e
nessuna crescita degli underrun. Prima della patch audio/0004 la prova da' NO con rapporto ~0,47-0,5.

Opzioni:
  --prodotti DIR          cartella dei prodotti da avviare in QEMU (predefinito aosp/out/target/product/chuwiandroid_x86_64)
  --seriale SERIALE       usa un dispositivo gia' acceso (USB, 127.0.0.1:5591...): nessuna VM
  --indirizzo IP[:PORTA]  idem, con "adb connect" (porta predefinita 5555): il tablet vero
  --sec N                 secondi della finestra della prima variante (predefinito 10, minimo 6)
  --attesa DURATA         quanto aspettare il dispositivo gia' acceso (predefinito 10m; 90s, 20m, 1h)
  --browser PACCHETTO     pacchetto del browser (predefinito org.mozilla.firefox, il browser dell'immagine)
  --primo-piano           non si stacca: resta nel terminale
  --stato                 stato dell'ultima esecuzione
  --ferma                 ferma l'esecuzione in corso (spegne la VM e rimette a posto il dispositivo)
Variabili: ADB (binario adb), QEMU_PORTA_ADB (porta adb della VM, predefinita 5604), OROLOGIO_USCITA_PKG, OROLOGIO_USCITA_LOG.
La porta del server della pagina e' una porta libera scelta a ogni corsa (la 8765 del server e' di un altro servizio).
Sul dispositivo si scrive user.js nel profilo di Firefox (tolto alla fine, con le preferenze nostre anche dal prefs.js: valori messi a mano
dall'utente per quelle stesse preferenze andrebbero persi), si chiede a Gecko il backend audio OpenSL ES (per passare dal mixer) e si ferma/riapre il browser. Serve adb root (build userdebug), anche con --seriale/--indirizzo: se non e' possibile la prova da' NO subito.

Cartella dei dati: /media/CHUWI-ANDROID/log/orologio-uscita-qemu-<AAAA-MM-GG-HHMMSS>/
  pagina.log (risultati della pagina), foto-1.txt e foto-2.txt (dumpsys media.audio_flinger) con foto-N.ora, tabella.txt, logcat.txt
Registro principale: /media/CHUWI-ANDROID/log/orologio-uscita-qemu-<stessa data>.log
Stato (una riga): /media/CHUWI-ANDROID/log/orologio-uscita-qemu.stato  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() { echo "orologio-uscita-qemu.sh: $1 (vedere --help)" >&2; exit 2; }
fallisci() { echo "orologio-uscita-qemu.sh: $1" >&2; exit 1; }
in_corso() { ! ( exec 8>>"$1"; flock -n 8 ) 2>/dev/null; }
durata_s() { # 20 | 90s | 20m | 1h -> secondi (minuti se senza suffisso)
    local v=${1:-}
    [[ $v =~ ^([0-9]+)([smh]?)$ ]] || return 1
    local n=$((10#${BASH_REMATCH[1]}))
    case ${BASH_REMATCH[2]} in s) echo "$n" ;; h) echo $((n * 3600)) ;; *) echo $((n * 60)) ;; esac
}

leggi_opzioni() {
    local s
    while [ $# -gt 0 ]; do
        case $1 in
            --primo-piano) PRIMO_PIANO=1; shift ;;
            --prodotti | --seriale | --indirizzo | --sec | --attesa | --browser)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                case $1 in
                    --prodotti) PRODOTTI=$2 ;;
                    --seriale) SERIALE_DATO=$2 ;;
                    --indirizzo) INDIRIZZO=$2; [[ $INDIRIZZO == *:* ]] || INDIRIZZO=$INDIRIZZO:$PORTA_TABLET ;;
                    --sec) [[ $2 =~ ^[0-9]+$ ]] && [ "$2" -ge 6 ] || errore_uso "--sec vuole un intero da 6 in su"; SEC=$2 ;;
                    --attesa) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA=$s ;;
                    --browser) PKG=$2 ;;
                esac
                shift 2 ;;
            *) errore_uso "argomento sconosciuto: $1" ;;
        esac
    done
    [ -z "$SERIALE_DATO" ] || [ -z "$INDIRIZZO" ] || errore_uso "--seriale e --indirizzo si escludono a vicenda"
}

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: mai eseguita"; fi
    if [ -d "$LOG" ] && in_corso "$LUCCHETTO"; then echo "Processo: in esecuzione (pid $(cat "$PIDFILE" 2>/dev/null || echo ?))"; else echo "Processo: non in esecuzione"; fi
    local ultimo
    ultimo=$(find "$LOG" -maxdepth 1 -name "$NOME-*.log" 2>/dev/null | sort | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        [ -d "${ultimo%.log}" ] && echo "Cartella dei dati: ${ultimo%.log}"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

ferma() {
    if ! in_corso "$LUCCHETTO"; then echo "Niente in corso."; exit 0; fi
    local pid i
    pid=$(cat "$PIDFILE" 2>/dev/null || true)
    if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then fallisci "in corso ma pid non trovato ($PIDFILE)"; fi
    kill -TERM "$pid"
    echo "Fermata richiesta (pid $pid): attendo la pulizia..."
    for i in $(seq 1 90); do
        in_corso "$LUCCHETTO" || { echo "Fermata."; exit 0; }
        sleep 1
    done
    fallisci "non si e' fermata entro 90 s (pid $pid)"
}

# ---------------------------------------------------------------- lavoratore
STAMP=${OROLOGIO_USCITA_STAMP:-$(date +%F-%H%M%S)}
CART=$LOG/$NOME-$STAMP
SERIALE=""
USA_VM=0
VM_ACCESA=0
SERVER_PID=""
PORTA_WEB=""
CMD_TOCCATA=0
CMD_PRECEDENTE=""
CMD_C_ERA=0
motivo="errore imprevisto"
finale=0

say() { echo "[$(date +%T)] $*"; }
dormi() { sleep "$1" & wait $!; }
adb() { timeout "$1" "$ADB" "${@:2}" 8>&-; }          # adb con tempo massimo, senza ereditare il lucchetto
adb_t() { adb "$1" -s "$SERIALE" "${@:2}"; }
disp() { adb_t 30 shell "$@" </dev/null 2>&1 | tr -d '\r' || true; }

# tocca_testo <espressione>: se sullo schermo c'e' un elemento con quel testo (uiautomator dump) lo tocca (solo --automatico)
tocca_testo() {
    disp "uiautomator dump /sdcard/ui-prova.xml" >/dev/null 2>&1 || return 1
    local xy
    xy=$(disp "cat /sdcard/ui-prova.xml" | python3 -I -c '
import re, sys
rx = re.compile(sys.argv[1], re.I)
for m in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    n = m.group(0)
    t = re.search(r" text=\"([^\"]*)\"", n)
    b = re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", n)
    if t and b and rx.fullmatch(t.group(1).replace("&apos;", "\u0027")):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break' "$1") || return 1
    [ -n "$xy" ] || return 1
    say "tocco '$1' in $xy"
    disp "input tap $xy" >/dev/null 2>&1
}

pulizia() { # sempre, anche con segnali o errori
    set +e
    [ -z "$SERVER_PID" ] || kill "$SERVER_PID" 2>/dev/null
    if [ -n "$SERIALE" ]; then
        [ -z "$PORTA_WEB" ] || adb_t 15 reverse --remove "tcp:$PORTA_WEB" >/dev/null 2>&1
        if [ "$CMD_TOCCATA" = 1 ]; then
            firefox_prefs_togli disp "$PKG"
        fi
    fi
    if [ "$VM_ACCESA" = 1 ]; then
        QEMU_PORTA_ADB=$PORTA_ADB_VM "$AVVIO_QEMU" --ferma >>"$CART/spegnimento.txt" 2>&1
    fi
    rm -f "$CART/uscita.wav"
}

chiusura() {
    local rc=$1
    pulizia
    if [ "$finale" = 1 ]; then
        echo "OROLOGIO USCITA: SI"
        echo "FINITO OK" >"$STATO"
    else
        [ "$rc" -ne 143 ] || motivo="fermata dall'utente"
        echo "OROLOGIO USCITA: NO ($motivo)"
        echo "FALLITO: $motivo" >"$STATO"
    fi
    rm -f "$PIDFILE"
}

attendi_dispositivo() { # imposta SERIALE
    local fine=$(($(date +%s) + ATTESA)) cand
    cand=${SERIALE_DATO:-$INDIRIZZO}
    say "Attendo il dispositivo $cand (fino a $ATTESA s)"
    while [ "$(date +%s)" -lt "$fine" ]; do
        [ -z "$INDIRIZZO" ] || adb 15 connect "$INDIRIZZO" >/dev/null 2>&1 || true
        if [ "$(adb 12 -s "$cand" shell echo ok 2>/dev/null </dev/null | tr -d '\r')" = ok ]; then
            SERIALE=$cand
            return 0
        fi
        dormi 10
    done
    return 1
}

attendi_avvio() { # sys.boot_completed = 1, fino a 5 minuti
    local i
    for i in $(seq 1 60); do
        [ "$(disp getprop sys.boot_completed)" = 1 ] && return 0
        dormi 5
    done
    return 1
}

foto() { # foto <n>: dumpsys media.audio_flinger e orario del server (media fra inizio e fine del comando)
    local a b
    a=$(date +%s.%N)
    adb_t 40 shell dumpsys media.audio_flinger </dev/null 2>&1 | tr -d '\r' >"$CART/foto-$1.txt" || true
    b=$(date +%s.%N)
    awk -v a="$a" -v b="$b" 'BEGIN { printf "%.3f\n", (a + b) / 2 }' >"$CART/foto-$1.ora"
    say "fotografia $1 presa ($(wc -l <"$CART/foto-$1.txt") righe)"
}

# aspetta che l'orario del server arrivi a $1 (secondi con decimali)
attendi_orario() {
    local resto
    resto=$(awk -v t="$1" -v n="$(date +%s.%N)" 'BEGIN { d = t - n; if (d < 0) d = 0; printf "%.2f", d }')
    sleep "$resto"
}

lavoratore() {
    exec 8>>"$LUCCHETTO"
    flock -n 8 || { echo "una prova e' gia' in corso (vedere --stato)"; exit 1; }
    echo $$ >"$PIDFILE"
    trap 'exit 143' TERM INT
    trap 'chiusura $?' EXIT
    echo "IN CORSO" >"$STATO"
    mkdir -p "$CART"
    say "=== orologio-uscita-qemu.sh: inizio $(date '+%F %T'); dati in $CART ==="
    [ -n "$SERIALE_DATO$INDIRIZZO" ] || USA_VM=1
    say "Opzioni: $([ "$USA_VM" = 1 ] && echo "QEMU con $PRODOTTI, porta adb $PORTA_ADB_VM" || echo "dispositivo ${SERIALE_DATO:-$INDIRIZZO}"), finestra $SEC s, browser $PKG"
    motivo="adb non trovato (ne' in AOSP ne' nel PATH; si puo' indicare con ADB=...)"
    [ -n "$ADB" ] && [ -x "$ADB" ] || exit 1
    motivo="manca python3 sul server"
    command -v python3 >/dev/null || exit 1
    motivo="mancano i file della pagina in $PAGINA_DIR"
    [ -f "$PAGINA_DIR/pagina.html" ] && [ -f "$PAGINA_DIR/server.py" ] && [ -f "$PAGINA_DIR/analizza.py" ] || exit 1
    motivo="server adb non partito"
    adb 20 start-server >/dev/null 2>&1 || exit 1

    if [ "$USA_VM" = 1 ]; then
        motivo="cartella dei prodotti non trovata: $PRODOTTI"
        [ -d "$PRODOTTI" ] || exit 1
        # server condiviso: una VM alla volta, niente da toccare di Remotix
        local i
        for i in $(seq 1 180); do
            pgrep -af qemu-system >/dev/null || break
            say "c'e' un'altra VM accesa (pgrep -af qemu-system): aspetto"
            dormi 10
        done
        motivo="un'altra VM e' rimasta accesa per 30 minuti"
        ! pgrep -af qemu-system >/dev/null || exit 1
        motivo="c'e' qualcosa di Remotix acceso: non lo spengo, avvisare l'utente"
        ! pgrep -af -i remotix | grep -v -e pgrep -e "$NOME" >/dev/null || exit 1
        say "== VM (prodotti: $PRODOTTI)"
        VM_ACCESA=1
        QEMU_PORTA_ADB=$PORTA_ADB_VM \
            QEMU_EXTRA="-audiodev wav,id=chuwiwav,path=$CART/uscita.wav -device intel-hda,id=chuwihda -device hda-output,bus=chuwihda.0,audiodev=chuwiwav" \
            "$AVVIO_QEMU" "$PRODOTTI" 600 >"$CART/avvio-qemu.txt" 2>&1 || true
        motivo="la VM non si avvia: $(tail -n 1 "$CART/avvio-qemu.txt")"
        tail -n 1 "$CART/avvio-qemu.txt" | grep -q '^AVVIO: SI' || exit 1
        SERIALE_DATO=127.0.0.1:$PORTA_ADB_VM
        INDIRIZZO=""
        adb 40 connect "$SERIALE_DATO" >/dev/null 2>&1 || true
    fi
    motivo="il dispositivo non risponde su adb entro $ATTESA s"
    attendi_dispositivo || exit 1
    motivo="il dispositivo non ha finito l'avvio (sys.boot_completed) entro 5 minuti"
    attendi_avvio || exit 1
    say "modello: $(disp getprop ro.product.model); build: $(disp getprop ro.build.fingerprint)"
    motivo="il browser $PKG non e' installato sul dispositivo"
    disp "pm list packages $PKG" | grep -q "$PKG" || exit 1
    say "browser: $PKG $(disp "dumpsys package $PKG" | sed -n 's/.*versionName=//p' | head -n 1)"

    # adb root (userdebug) e user.js nel profilo di Firefox: autoplay e Web Audio senza gesto (come le altre prove);
    # alla fine firefox_prefs_togli rimette il profilo com'era
    adb_t 40 root </dev/null >/dev/null 2>&1 || true
    sleep 2
    if [[ $SERIALE == *:* ]]; then adb 40 connect "$SERIALE" >/dev/null 2>&1 || true; fi
    adb_t 40 wait-for-device </dev/null >/dev/null 2>&1 || true
    sleep 2
    motivo="il dispositivo non e' root dopo adb root (serve una build userdebug: servono le preferenze nel profilo di Firefox)"
    [ "$(disp id -u | tr -d ' ')" = 0 ] || exit 1
    CMD_TOCCATA=1
    motivo="non riesco a scrivere le preferenze nel profilo di Firefox"
    export FIREFOX_CUBEB_BACKEND=${OROLOGIO_USCITA_CUBEB:-opensl}
    firefox_prefs_scrivi disp "$PKG" >"$CART/prefs-firefox.txt" 2>&1 || { cat "$CART/prefs-firefox.txt"; motivo="$(tail -n 1 "$CART/prefs-firefox.txt")"; exit 1; }
    cat "$CART/prefs-firefox.txt"
    disp "am force-stop $PKG" >/dev/null
    disp "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null

    # server della pagina e adb reverse (porta libera a ogni corsa)
    PORTA_WEB=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
    python3 -I "$PAGINA_DIR/server.py" "$CART" "$PORTA_WEB" >"$CART/server.log" 2>&1 8>&- &
    SERVER_PID=$!
    sleep 1
    motivo="server.py non e' partito (vedere $CART/server.log)"
    kill -0 "$SERVER_PID" 2>/dev/null || exit 1
    motivo="adb reverse non riuscito"
    adb_t 20 reverse "tcp:$PORTA_WEB" "tcp:$PORTA_WEB" </dev/null >"$CART/reverse.txt" 2>&1 || { cat "$CART/reverse.txt"; exit 1; }
    say "server della pagina sulla porta $PORTA_WEB, adb reverse fatto"

    local url marca
    url="http://localhost:$PORTA_WEB/pagina.html?sec=$SEC"
    marca=$(disp "date '+%m-%d %H:%M:%S.000'")
    say "Apro la pagina: $url"
    disp "am start -W -a android.intent.action.VIEW -d '$url' -p $PKG" >"$CART/am-start.txt"
    grep -qi 'error\|exception' "$CART/am-start.txt" && say "PROBLEMA: am start: $(tr '\n' ' ' <"$CART/am-start.txt" | cut -c1-200)"

    # attesa dell'inizio della prima finestra (Firefox: finestre del primo avvio da chiudere, poi si riapre la pagina)
    local t_inizio="" i
    motivo="la pagina non ha avviato la misura entro 3 minuti (il browser non l'ha aperta o l'audio non parte)"
    for i in $(seq 1 90); do
        dormi 2
        kill -0 "$SERVER_PID" 2>/dev/null || { motivo="server.py si e' fermato (vedere $CART/server.log)"; exit 1; }
        if t_inizio=$(awk '$2 == "INIZIO" && $3 == "1-interactive" { print $1; exit }' "$CART/pagina.log" 2>/dev/null) && [ -n "$t_inizio" ]; then break; fi
        t_inizio=""
        if [ "$i" -le 40 ] && [ ! -s "$CART/pagina.log" ]; then tocca_testo "$FIREFOX_RE_PULSANTI" || true; fi
        adb_t 15 reverse --list </dev/null 2>/dev/null | grep -q "tcp:$PORTA_WEB" \
            || adb_t 15 reverse "tcp:$PORTA_WEB" "tcp:$PORTA_WEB" </dev/null >/dev/null 2>&1 || true
    done
    [ -n "$t_inizio" ] || exit 1
    say "inizio della finestra 1-interactive (orario del server $t_inizio)"
    PID_BROWSER=$(disp "ps -A -o PID,NAME | grep -E ' $PKG(:|\$)'" | awk '{print $1}' | paste -sd, -)
    say "pid di $PKG: ${PID_BROWSER:-?}"
    attendi_orario "$(awk -v t="$t_inizio" 'BEGIN { printf "%.3f", t + 1.5 }')"
    foto 1
    attendi_orario "$(awk -v t="$t_inizio" -v s="$SEC" 'BEGIN { printf "%.3f", t + s - 1.5 }')"
    foto 2

    # fine della serie
    motivo="la pagina non e' arrivata in fondo entro 3 minuti dalla prima finestra"
    local fine=$(($(date +%s) + 180 + SEC))
    while [ "$(date +%s)" -lt "$fine" ]; do
        grep -q ' FINE$\| ERRORE' "$CART/pagina.log" 2>/dev/null && break
        dormi 2
    done
    disp "logcat -d -b all -t '$marca'" >"$CART/logcat.txt" 2>&1 || true
    sed 's/^[0-9.]* /   | /' "$CART/pagina.log" | grep -v '^   | ua ' | head -n 20 || true

    say "== analisi"
    set +e
    python3 -I "$PAGINA_DIR/analizza.py" "$CART" "${PID_BROWSER:-0}" >"$CART/tabella.txt" 2>&1
    set -e
    cat "$CART/tabella.txt"
    motivo=$(grep '^VERDETTO: NO' "$CART/tabella.txt" | sed 's/^VERDETTO: NO (\(.*\))$/\1/' | tail -n 1 || true)
    [ -n "$motivo" ] || motivo="errore imprevisto"
    grep -q '^VERDETTO: SI' "$CART/tabella.txt" || exit 1
    finale=1
    exit 0
}

# --- punto d'ingresso ---
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --stato) mostra_stato; exit 0 ;;
    --ferma) ferma; exit 0 ;;
    --interno) # uso riservato: lo lancia lo script stesso
        shift
        leggi_opzioni "$@"
        lavoratore ;;
esac

leggi_opzioni "$@"
[ -n "$ADB" ] && [ -x "$ADB" ] || fallisci "adb non trovato (ne' in $LAVORO/aosp/out/host/linux-x86/bin ne' nel PATH; si puo' indicare con ADB=...)"
command -v python3 >/dev/null || fallisci "python3 non trovato sul server"
[ -d "$LOG" ] || fallisci "cartella $LOG non trovata (lanciare dopo-riavvio.sh)"
! in_corso "$LUCCHETTO" || fallisci "una prova e' gia' in corso (vedere: orologio-uscita-qemu.sh --stato; per fermarla: --ferma)"

REG=$LOG/$NOME-$STAMP.log
echo "IN CORSO" >"$STATO"
if [ "$PRIMO_PIANO" = 1 ]; then
    OROLOGIO_USCITA_STAMP=$STAMP bash "$SELF" --interno "$@" 2>&1 | tee -a "$REG"
    exit "${PIPESTATUS[0]}"
fi
OROLOGIO_USCITA_STAMP=$STAMP setsid nohup bash "$SELF" --interno "$@" >>"$REG" 2>&1 </dev/null 8>&- &
echo "Prova avviata in background (pid $!)."
echo "Registro: $REG"
echo "Cartella dei dati: $CART"
echo "Controllo: $SELF --stato    Arresto: $SELF --ferma"
