#!/usr/bin/env bash
# Pagina di prova delle fotocamere (binario 5-E, gate 5.5). Gira sul server (utente nicfio, niente sudo) e si stacca subito
# in background (setsid + nohup): trova il dispositivo (tablet in rete, oppure la VM QEMU con --seriale), avvia il server locale
# della pagina (pagina-fotocamera/server.py, solo 127.0.0.1) con "adb reverse", apre la pagina in Chromium sul dispositivo
# (http://localhost:<porta>/pagina.html: contesto sicuro, necessario a getUserMedia), aspetta che la pagina scriva
# "FINE PAGINA", raccoglie foto, video e statistiche e scrive un riepilogo.
# Ultima riga del registro: "PAGINA FOTOCAMERA: SI" oppure "PAGINA FOTOCAMERA: NO (<motivo>)".
#
# Che cosa prova la pagina (vedere pagina.html): per ciascuna fotocamera anteprima con risoluzione e fotogrammi al secondo
# misurati, foto, registrazione di video+audio; poi una videochiamata locale (due RTCPeerConnection nella stessa pagina) di
# N minuti con fps, fotogrammi persi, bitrate e jitter. SI = la pagina ha detto SI e i file sono davvero arrivati e si leggono
# (riepilogo.py, con ffprobe se c'e'), nessun processo e' caduto (logcat -b crash) e cameraserver non e' ripartito.
# La QUALITA' (nitidezza, colori, fluidita', audio) la giudica l'utente guardando foto e video e la pagina stessa: il gate 5.5
# dice "l'utente giudica accettabile la qualita'"; qui si misurano soltanto i numeri.
#
# Due modi:
#  - a mano (tablet): lo script apre la pagina e aspetta; l'utente tocca "Trova le fotocamere", consente fotocamera e microfono,
#    e poi "Prova completa" (oppure usa i bottoni fotocamera per fotocamera) e alla fine "Concludi" (la "Prova completa" conclude da sola);
#  - --automatico (QEMU, senza persona): la pagina parte da sola; il permesso si concede da solo (userdebug: adb root e
#    chrome-command-line con --use-fake-ui-for-media-stream, tolto alla fine) e lo schermo resta acceso (svc power stayon).
# Il permesso Android (CAMERA e RECORD_AUDIO) si da' sempre con "pm grant"; al primo uso Chromium puo' chiedere comunque il
# permesso per il sito localhost: lo si consente toccando (la pagina lo dice).
# Uscita del lavoratore: 0 = SI, 1 = NO. Il lancio ritorna 0 appena il lavoratore e' partito, 2 = uso errato.
set -Eeuo pipefail
export LC_ALL=C
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PAGINA_FOTOCAMERA_LOG:-$LAVORO/log}
NOME=pagina-fotocamera
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
PIDFILE=$LOG/$NOME.pid
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")
PAGINA_DIR=$AQUI

ATTESA=10800        # quanto aspettare il tablet (s)
ATTESA_PROVA=""     # quanto aspettare la fine della pagina (s); vuoto = calcolato (a mano 2 ore, automatico: chiamata + 15 minuti)
MINUTI_S=600        # durata della videochiamata (s)
SEC=10              # secondi di registrazione per fotocamera
RIS=640x480,1280x720
RIS_CHIAMATA=""
CAM_CHIAMATA=0
MIC=auto
FPS_MIN=0
INDIRIZZO=""
SERIALE_DATO=""
PORTA_TABLET=5555
PKG=${PAGINA_FOTOCAMERA_PKG:-org.mozilla.firefox}
AUTOMATICO=0
PRIMO_PIANO=0
SOLO_SERVER=0
PORTA_SOLO=8765

ADB=${ADB:-}
if [ -z "$ADB" ]; then
    if [ -x "$LAVORO/aosp/out/host/linux-x86/bin/adb" ]; then
        ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
    else
        ADB=$(command -v adb 2>/dev/null || true)
    fi
fi

usage() {
    cat <<'EOS'
uso: pagina-fotocamera.sh [opzioni]
     pagina-fotocamera.sh --solo-server [--porta N]
     pagina-fotocamera.sh --stato
     pagina-fotocamera.sh --ferma
     pagina-fotocamera.sh --help

Da lanciare sul server (utente nicfio, niente sudo). Si stacca in background e ritorna subito. Trova il dispositivo, apre in
Chromium la pagina di prova delle fotocamere (http://localhost via adb reverse), aspetta che la pagina finisca, raccoglie foto,
video e statistiche della videochiamata e scrive un riepilogo. Ultima riga del registro: PAGINA FOTOCAMERA: SI/NO (motivo).

Opzioni (durate: 20 = minuti, oppure 90s, 20m, 1h):
  --indirizzo IP[:PORTA]  indirizzo adb del tablet (salta la scansione della rete; porta predefinita 5555)
  --seriale SERIALE       seriale adb gia' noto (USB, emulatore, 127.0.0.1:5593...): salta scansione e "adb connect"
  --attesa DURATA         quanto aspettare il dispositivo (predefinito 3h)
  --attesa-prova DURATA   quanto aspettare la fine della pagina (predefinito: a mano 2h; con --automatico la durata della
                          videochiamata + 15 minuti)
  --minuti DURATA         durata della videochiamata locale (predefinito 10 minuti: il gate 5.5; per QEMU 1)
  --sec N                 secondi di registrazione video+audio per fotocamera (predefinito 10)
  --ris LISTA             risoluzioni provate per ogni fotocamera (anteprima, fps, foto), predefinito 640x480,1280x720; "auto" = scelta
                          del browser. La registrazione si fa alla prima della lista
  --ris-chiamata WxH      risoluzione della videochiamata (predefinita: la prima di --ris)
  --camera-chiamata N     numero (0, 1...) della fotocamera usata per la videochiamata (predefinito 0)
  --mic auto|no|obbligatorio
                          auto (predefinito) = prova il microfono, se manca va avanti con un avviso; no = solo video;
                          obbligatorio = senza microfono l'esito e' NO
  --fps-min N             minimo assoluto di fotogrammi/s ricevuti nella videochiamata (predefinito: nessuno; di serie
                          la pagina chiede solo il 80 % degli fps della fotocamera, senza interruzioni)
  --browser PACCHETTO     pacchetto del browser (predefinito org.mozilla.firefox, Firefox ufficiale di Mozilla)
  --automatico            prova senza persona (QEMU): la pagina parte da sola, permesso concesso da solo (userdebug), schermo acceso
                          ATTENZIONE: i flag --use-fake-ui-for-media-stream e --autoplay-policy valgono solo per Chromium: con Firefox
                          (predefinito) il permesso si consente a mano; l'automatico vero richiede --browser org.chromium.chrome.stable
                          con Chromium installato a mano (adb install di ChromePublic.apk: non e' piu' nell'immagine, R-A8)
  --primo-piano           non si stacca: resta nel terminale (uso interno delle prove)
  --solo-server           niente dispositivo: avvia solo il server locale e stampa l'indirizzo, per aprire la pagina in un
                          browser desktop (Debian) e provarla li'; si ferma con Ctrl-C. --porta N (predefinita 8765)
  --stato                 stato dell'ultima esecuzione
  --ferma                 ferma l'esecuzione in corso
Variabili: ADB (binario adb), PAGINA_FOTOCAMERA_PKG (browser), PAGINA_FOTOCAMERA_LOG (cartella dei registri).

Che cosa fa l'utente sul tablet: tocca "Trova le fotocamere", consente fotocamera e microfono, tocca "Prova completa" e aspetta
il riquadro verde (SI) o rosso (NO); poi guarda foto e video (compaiono nella pagina) per giudicare la qualita'.

Cartella dei dati: /media/CHUWI-ANDROID/log/pagina-fotocamera-<AAAA-MM-GG-HHMMSS>/
  pagina.log (registro della pagina), riepilogo.json, *.jpg (foto), *.webm (video), riepilogo.txt (riepilogo.py),
  logcat.txt, schermata.png, server.log
Registro principale: /media/CHUWI-ANDROID/log/pagina-fotocamera-<stessa data>.log
Stato (una riga): /media/CHUWI-ANDROID/log/pagina-fotocamera.stato  IN CORSO | FINITO OK | FALLITO: <motivo>
EOS
}

errore_uso() { echo "pagina-fotocamera.sh: $1 (vedere --help)" >&2; exit 2; }
fallisci() { echo "pagina-fotocamera.sh: $1" >&2; exit 1; }
in_corso() { ! ( exec 8>>"$1"; flock -n 8 ) 2>/dev/null; }
durata_s() { # 20 | 90s | 20m | 1h -> secondi (minuti se senza suffisso)
    local v=${1:-}
    [[ $v =~ ^([0-9]+)([smh]?)$ ]] || return 1
    local n=$((10#${BASH_REMATCH[1]}))
    case ${BASH_REMATCH[2]} in s) echo "$n" ;; h) echo $((n * 3600)) ;; *) echo $((n * 60)) ;; esac
}

leggi_opzioni() {
    local s r
    while [ $# -gt 0 ]; do
        case $1 in
            --automatico) AUTOMATICO=1; shift ;;
            --primo-piano) PRIMO_PIANO=1; shift ;;
            --solo-server) SOLO_SERVER=1; shift ;;
            --indirizzo | --seriale | --attesa | --attesa-prova | --minuti | --sec | --ris | --ris-chiamata | --camera-chiamata | --mic | --fps-min | --browser | --porta)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                case $1 in
                    --indirizzo) INDIRIZZO=$2; [[ $INDIRIZZO == *:* ]] || INDIRIZZO=$INDIRIZZO:$PORTA_TABLET ;;
                    --seriale) SERIALE_DATO=$2 ;;
                    --attesa) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA=$s ;;
                    --attesa-prova) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA_PROVA=$s ;;
                    --minuti) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; [ "$s" -ge 10 ] || errore_uso "--minuti vuole almeno 10 secondi"; MINUTI_S=$s ;;
                    --sec) [[ $2 =~ ^[0-9]+$ ]] && [ "$2" -ge 3 ] || errore_uso "--sec vuole un intero da 3 in su"; SEC=$2 ;;
                    --ris) RIS=$2 ;;
                    --ris-chiamata) RIS_CHIAMATA=$2 ;;
                    --camera-chiamata) [[ $2 =~ ^[0-9]+$ ]] || errore_uso "--camera-chiamata vuole un numero intero"; CAM_CHIAMATA=$2 ;;
                    --mic) MIC=$2 ;;
                    --fps-min) [[ $2 =~ ^[0-9]+$ ]] || errore_uso "--fps-min vuole un numero intero"; FPS_MIN=$2 ;;
                    --browser) PKG=$2 ;;
                    --porta) [[ $2 =~ ^[0-9]+$ ]] && [ "$2" -ge 1024 ] && [ "$2" -le 65535 ] || errore_uso "--porta vuole un numero da 1024 a 65535"; PORTA_SOLO=$2 ;;
                esac
                shift 2 ;;
            *) errore_uso "argomento sconosciuto: $1" ;;
        esac
    done
    case $MIC in auto | no | obbligatorio) ;; *) errore_uso "--mic vuole auto, no oppure obbligatorio" ;; esac
    [ -n "$RIS" ] || errore_uso "--ris vuota"
    for r in ${RIS//,/ } ${RIS_CHIAMATA:+$RIS_CHIAMATA}; do
        [[ $r =~ ^([0-9]+x[0-9]+|auto)$ ]] || errore_uso "risoluzione non valida: $r (vuole LARGHEZZAxALTEZZA oppure auto)"
    done
    if [ -z "$ATTESA_PROVA" ]; then
        if [ "$AUTOMATICO" = 1 ]; then ATTESA_PROVA=$((MINUTI_S + 900)); else ATTESA_PROVA=7200; fi
    fi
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
    local pid
    pid=$(cat "$PIDFILE" 2>/dev/null || true)
    if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then fallisci "in corso ma pid non trovato ($PIDFILE)"; fi
    kill -TERM "$pid"
    echo "Fermata richiesta (pid $pid): attendo la pulizia..."
    for _ in $(seq 1 60); do
        in_corso "$LUCCHETTO" || { echo "Fermata."; exit 0; }
        sleep 1
    done
    fallisci "non si e' fermata entro 60 s (pid $pid)"
}

# ---------------------------------------------------------------- lavoratore
STAMP=${PAGINA_FOTOCAMERA_STAMP:-$(date +%F-%H%M%S)}
CART=$LOG/$NOME-$STAMP
SERIALE=""
RIFIUTATI=" "
SERVER_PID=""
PORTA_WEB=""
CMD_SCRITTA=0
STAYON_MESSO=0
PROBLEMI=()
motivo="errore imprevisto"
finale=0

say() { echo "[$(date +%T)] $*"; }
problema() { PROBLEMI+=("$1"); say "PROBLEMA: $1"; }
dormi() { sleep "$1" & wait $!; }
fmt_d() { if [ "$1" -ge 60 ] && [ $(($1 % 60)) -eq 0 ]; then echo "$(($1 / 60)) min"; else echo "$1 s"; fi; }
adb() { timeout "$1" "$ADB" "${@:2}" 8>&-; }          # adb con tempo massimo, senza ereditare il lucchetto
adb_t() { adb "$1" -s "$SERIALE" "${@:2}"; }
disp() { adb_t 30 shell "$@" </dev/null 2>&1 | tr -d '\r' || true; }

# --- scansione e riconoscimento del tablet (logica di raccogli-wifi.sh) ---
sottorete_server() {
    local dev cidr
    if [ -n "${RACCOGLI_SOTTORETE:-}" ]; then echo "$RACCOGLI_SOTTORETE"; return 0; fi
    dev=$(ip -4 route show default 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}')
    [ -n "$dev" ] || return 1
    cidr=$(ip -4 -o addr show dev "$dev" scope global 2>/dev/null | awk '{print $4; exit}')
    [ -n "$cidr" ] || return 1
    echo "$dev $cidr"
}

scansiona() { # $1 = indirizzo/prefisso del server; stampa gli IP della sottorete con la porta adb aperta
    python3 -I - "$1" "$PORTA_TABLET" <<'PY'
import ipaddress, socket, sys
from concurrent.futures import ThreadPoolExecutor
iface = ipaddress.ip_interface(sys.argv[1])
porta = int(sys.argv[2])
rete = iface.network
if rete.prefixlen < 24:  # reti grandi: solo la /24 che contiene il server
    rete = ipaddress.ip_network(f"{iface.ip}/24", strict=False)
def prova(ip):
    s = socket.socket()
    s.settimeout(1.0)
    try:
        return str(ip) if s.connect_ex((str(ip), porta)) == 0 else None
    except OSError:
        return None
    finally:
        s.close()
with ThreadPoolExecutor(max_workers=128) as ex:
    for r in ex.map(prova, [h for h in rete.hosts() if h != iface.ip]):
        if r:
            print(r)
PY
}

gia_in_lista() { adb 10 devices 2>/dev/null | awk -v s="$1" '$1 == s {f = 1} END {exit !f}'; }

controlla_tablet() { # $1 = IP:PORTA; 0 = e' un tablet nostro (imposta SERIALE)
    local ind=$1 dev nome tutto gia
    gia_in_lista "$ind" && gia=1 || gia=0
    adb 15 connect "$ind" >/dev/null 2>&1 || true
    dev=$(adb 15 -s "$ind" shell getprop ro.product.device 2>/dev/null </dev/null | tr -d '\r' || true)
    nome=$(adb 15 -s "$ind" shell getprop ro.product.name 2>/dev/null </dev/null | tr -d '\r' || true)
    if [ -z "$dev$nome" ]; then
        say "  $ind: adb non risponde ancora (spento, in avvio o non autorizzato): riprovo piu' tardi"
        [ "$gia" -eq 1 ] || adb 10 disconnect "$ind" >/dev/null 2>&1 || true
        return 1
    fi
    tutto=${dev,,}${nome,,}
    if [[ $tutto == *chuwiandroid* ]]; then
        SERIALE=$ind
        say "Trovato il tablet: $ind (ro.product.device=$dev, ro.product.name=$nome)"
        return 0
    fi
    say "  $ind: non e' un dispositivo nostro (ro.product.device=$dev, ro.product.name=$nome): lasciato stare"
    RIFIUTATI="$RIFIUTATI$ind "
    [ "$gia" -eq 1 ] || adb 10 disconnect "$ind" >/dev/null 2>&1 || true
    return 1
}

cerca_tablet_una_volta() {
    local info cidr ip
    if [ -n "$SERIALE_DATO" ]; then
        if [ "$(adb 12 -s "$SERIALE_DATO" shell echo ok 2>/dev/null </dev/null | tr -d '\r')" = ok ]; then
            SERIALE=$SERIALE_DATO
            say "Dispositivo indicato a mano: $SERIALE"
            return 0
        fi
        say "  $SERIALE_DATO: adb non risponde ancora: riprovo piu' tardi"
        return 1
    fi
    if [ -n "$INDIRIZZO" ]; then
        adb 15 connect "$INDIRIZZO" >/dev/null 2>&1 || true
        if [ "$(adb 12 -s "$INDIRIZZO" shell echo ok 2>/dev/null </dev/null | tr -d '\r')" = ok ]; then
            SERIALE=$INDIRIZZO
            say "Tablet all'indirizzo indicato: $SERIALE"
            return 0
        fi
        say "  $INDIRIZZO: adb non risponde ancora: riprovo piu' tardi"
        return 1
    fi
    info=$(sottorete_server) || { say "sottorete del server non ricavabile (nessuna rotta predefinita?)"; return 1; }
    cidr=${info#* }
    for ip in $(scansiona "$cidr"); do
        case $RIFIUTATI in *" $ip:$PORTA_TABLET "*) continue ;; esac
        controlla_tablet "$ip:$PORTA_TABLET" && return 0
    done
    return 1
}

attendi_tablet() {
    local fine=$(($(date +%s) + ATTESA)) prossimo=0 info=""
    if [ -n "$SERIALE_DATO$INDIRIZZO" ]; then
        say "Attendo il dispositivo ${SERIALE_DATO:-$INDIRIZZO} (fino a $(fmt_d "$ATTESA")), senza scansione"
    else
        info=$(sottorete_server) || true
        say "Attendo il tablet (fino a $(fmt_d "$ATTESA")): scansione di ${info:-<sottorete non ricavabile>} per la porta $PORTA_TABLET"
    fi
    while [ "$(date +%s)" -lt "$fine" ]; do
        if cerca_tablet_una_volta; then return 0; fi
        if [ "$(date +%s)" -ge "$prossimo" ]; then
            say "ancora in attesa (restano circa $(fmt_d $((fine - $(date +%s)))))"
            prossimo=$(($(date +%s) + 300))
        fi
        dormi 10
    done
    return 1
}

attendi_avvio() { # sys.boot_completed = 1, fino a 5 minuti (il tablet puo' essere ancora in avvio)
    for _ in $(seq 1 60); do
        [ "$(disp getprop sys.boot_completed)" = 1 ] && return 0
        dormi 5
    done
    return 1
}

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
        [ "$STAYON_MESSO" != 1 ] || adb_t 20 shell "svc power stayon false" </dev/null >/dev/null 2>&1
        if [ "$CMD_SCRITTA" = 1 ]; then
            adb_t 20 shell "rm -f /data/local/tmp/chrome-command-line; am force-stop $PKG" </dev/null >/dev/null 2>&1
        fi
    fi
}

chiusura() {
    local rc=$1
    pulizia
    if [ "$finale" = 1 ]; then
        echo "PAGINA FOTOCAMERA: SI"
        echo "FINITO OK" >"$STATO"
    else
        [ "$rc" -ne 143 ] || motivo="fermata dall'utente"
        echo "PAGINA FOTOCAMERA: NO ($motivo)"
        echo "FALLITO: $motivo" >"$STATO"
    fi
    rm -f "$PIDFILE"
}

lavoratore() {
    exec 8>>"$LUCCHETTO"
    flock -n 8 || { echo "una prova e' gia' in corso (vedere --stato)"; exit 1; }
    echo $$ >"$PIDFILE"
    trap 'exit 143' TERM INT
    trap 'chiusura $?' EXIT
    echo "IN CORSO" >"$STATO"
    mkdir -p "$CART"
    say "=== pagina-fotocamera.sh: inizio $(date '+%F %T'); dati in $CART ==="
    say "Opzioni: videochiamata $(fmt_d "$MINUTI_S"), registrazione $SEC s, risoluzioni $RIS${RIS_CHIAMATA:+ (chiamata $RIS_CHIAMATA)}, fotocamera della chiamata $CAM_CHIAMATA, microfono $MIC, fps minimi $FPS_MIN, browser $PKG, attesa dispositivo $(fmt_d "$ATTESA"), attesa pagina $(fmt_d "$ATTESA_PROVA")${INDIRIZZO:+, indirizzo $INDIRIZZO}${SERIALE_DATO:+, seriale $SERIALE_DATO}$([ "$AUTOMATICO" = 1 ] && echo ', automatico')"
    motivo="adb non trovato (ne' in AOSP ne' nel PATH; si puo' indicare con ADB=...)"
    [ -n "$ADB" ] && [ -x "$ADB" ] || exit 1
    motivo="manca python3 sul server"
    command -v python3 >/dev/null || exit 1
    motivo="mancano i file della pagina in $PAGINA_DIR"
    [ -f "$PAGINA_DIR/pagina.html" ] && [ -f "$PAGINA_DIR/server.py" ] && [ -f "$PAGINA_DIR/riepilogo.py" ] || exit 1
    motivo="server adb non partito"
    adb 20 start-server >/dev/null 2>&1 || exit 1

    motivo="dispositivo non comparso entro $(fmt_d "$ATTESA")"
    attendi_tablet || exit 1
    motivo="il dispositivo non ha finito l'avvio (sys.boot_completed) entro 5 minuti"
    attendi_avvio || exit 1
    say "modello: $(disp getprop ro.product.model); build: $(disp getprop ro.build.fingerprint)"

    if [ "$AUTOMATICO" = 1 ]; then
        # solo prove senza persona: adb root e chrome-command-line con --use-fake-ui-for-media-stream (userdebug)
        adb_t 40 root </dev/null >/dev/null 2>&1 || true
        sleep 2
        if [[ $SERIALE == *:* ]]; then adb 40 connect "$SERIALE" >/dev/null 2>&1 || true; fi
        adb_t 40 wait-for-device </dev/null >/dev/null 2>&1 || true
        sleep 2
    fi
    motivo="il browser $PKG non e' installato sul dispositivo"
    disp "pm list packages $PKG" | grep -q "$PKG" || exit 1
    say "browser: $PKG $(disp "dumpsys package $PKG" | sed -n 's/.*versionName=//p' | head -n 1)"
    disp "pm grant $PKG android.permission.CAMERA" >"$CART/grant.txt"
    disp "pm grant $PKG android.permission.RECORD_AUDIO" >>"$CART/grant.txt"
    disp "dumpsys package $PKG" | grep -E 'android.permission.(CAMERA|RECORD_AUDIO)' | head -n 4 | sed 's/^/  /'
    say "fotocamere viste da Android: $(disp "dumpsys media.camera" | grep -m1 -i 'Number of camera devices' || echo '?')"
    if [ "$AUTOMATICO" = 1 ]; then
        CMD_SCRITTA=1
        disp "printf '%s\n' '_ --disable-fre --no-first-run --no-default-browser-check --use-fake-ui-for-media-stream --autoplay-policy=no-user-gesture-required' >/data/local/tmp/chrome-command-line; chmod 644 /data/local/tmp/chrome-command-line; am force-stop $PKG" >/dev/null
        STAYON_MESSO=1
        disp "svc power stayon true" >/dev/null
    fi
    disp "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null
    local cam_prima
    cam_prima=$(disp "pidof cameraserver" | tr -d ' ')

    # server della pagina e adb reverse
    PORTA_WEB=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
    python3 -I "$PAGINA_DIR/server.py" "$CART" "$PORTA_WEB" >"$CART/server.log" 2>&1 8>&- &
    SERVER_PID=$!
    sleep 1
    motivo="server.py non e' partito (vedere $CART/server.log)"
    kill -0 "$SERVER_PID" 2>/dev/null || exit 1
    motivo="adb reverse non riuscito"
    adb_t 20 reverse "tcp:$PORTA_WEB" "tcp:$PORTA_WEB" </dev/null >"$CART/reverse.txt" 2>&1 || { cat "$CART/reverse.txt"; exit 1; }
    say "server della pagina sulla porta $PORTA_WEB, adb reverse fatto"

    local id url marca extra=""
    id=cam-$(date +%Y%m%d-%H%M%S)
    [ "$AUTOMATICO" = 1 ] && extra="&auto=1"
    url="http://localhost:$PORTA_WEB/pagina.html?guida=1&id=$id&chiamata=$MINUTI_S&sec=$SEC&ris=$RIS&camchiamata=$CAM_CHIAMATA&mic=$MIC&fpsmin=$FPS_MIN${RIS_CHIAMATA:+&rischiamata=$RIS_CHIAMATA}$extra"
    marca=$(disp "date '+%m-%d %H:%M:%S.000'")
    say "Apro la pagina: $url"
    disp "am start -W -a android.intent.action.VIEW -d '$url' -p $PKG" >"$CART/am-start.txt"
    grep -qi 'error\|exception' "$CART/am-start.txt" && problema "am start: $(tr '\n' ' ' <"$CART/am-start.txt" | cut -c1-200)"
    if [ "$AUTOMATICO" = 1 ]; then
        say "Modo automatico: la pagina parte da sola (videochiamata di $(fmt_d "$MINUTI_S"))."
    else
        say "ORA SUL TABLET: toccare 'Trova le fotocamere', consentire fotocamera e microfono, poi 'Prova completa' e aspettare il riquadro verde o rosso."
    fi

    # attesa della fine della pagina
    local fine=$(($(date +%s) + ATTESA_PROVA)) t0 trascorso ultimo_rev=0 ultimo_batt=0 finita=0 visto_inizio=0
    t0=$(date +%s)
    motivo="la pagina non ha finito entro $(fmt_d "$ATTESA_PROVA") (nessun 'FINE PAGINA' nel registro: la pagina e' stata aperta e la prova avviata?)"
    while [ "$(date +%s)" -lt "$fine" ]; do
        dormi 3
        kill -0 "$SERVER_PID" 2>/dev/null || { motivo="server.py si e' fermato (vedere $CART/server.log)"; exit 1; }
        trascorso=$(($(date +%s) - t0))
        if [ $((trascorso - ultimo_rev)) -ge 15 ]; then
            ultimo_rev=$trascorso
            if ! adb_t 15 reverse --list </dev/null 2>/dev/null | grep -q "tcp:$PORTA_WEB"; then
                say "adb reverse perso (collegamento caduto?): lo rifaccio"
                adb_t 15 reverse "tcp:$PORTA_WEB" "tcp:$PORTA_WEB" </dev/null >/dev/null 2>&1 || true
            fi
        fi
        if [ "$visto_inizio" = 0 ] && grep -q 'INIZIO PAGINA' "$CART/pagina.log" 2>/dev/null; then
            visto_inizio=1
            say "la pagina e' partita: $(grep -m1 'INIZIO PAGINA' "$CART/pagina.log" | cut -c14-200)"
        fi
        if [ "$AUTOMATICO" = 1 ] && [ "$trascorso" -le 90 ]; then
            tocca_testo "No thanks" || tocca_testo "Allow" || tocca_testo "Continue" || tocca_testo "While using the app" || true
        fi
        if [ $((trascorso - ultimo_batt)) -ge 60 ]; then
            ultimo_batt=$trascorso
            say "in attesa ($(fmt_d "$trascorso")): ultima riga della pagina: $(tail -n 1 "$CART/pagina.log" 2>/dev/null | cut -c1-200)"
        fi
        if grep -q 'FINE PAGINA' "$CART/pagina.log" 2>/dev/null; then
            finita=1
            break
        fi
    done
    disp "logcat -d -b all -t '$marca'" >"$CART/logcat.txt" 2>&1 || true
    [ -s "$CART/logcat.txt" ] || disp "logcat -d -b all" >"$CART/logcat.txt" 2>&1 || true
    disp "logcat -d -b crash -t '$marca'" >"$CART/crash.txt" 2>&1 || true
    adb_t 30 exec-out screencap -p </dev/null >"$CART/schermata.png" 2>/dev/null || true
    sed 's/^/   | /' "$CART/pagina.log" 2>/dev/null | grep -E 'INIZIO|PROBLEMA|ERRORE|AVVISO|foto |video |misura|VIDEOCHIAMATA|FINE PAGINA' | cut -c1-300 | head -n 60 || true
    [ "$finita" = 1 ] || exit 1

    # file arrivati e riepilogo
    say "== riepilogo (riepilogo.py)"
    python3 -I "$PAGINA_DIR/riepilogo.py" "$CART" >"$CART/riepilogo.txt" 2>&1 || true
    sed 's/^/   /' "$CART/riepilogo.txt"
    motivo="riepilogo.py non ha prodotto un verdetto (vedere $CART/riepilogo.txt)"
    grep -q '^VERDETTO:' "$CART/riepilogo.txt" || exit 1
    if ! grep -q '^VERDETTO: SI' "$CART/riepilogo.txt"; then
        motivo=$(grep '^VERDETTO:' "$CART/riepilogo.txt" | tail -n 1 | sed 's/^VERDETTO: NO (\(.*\))$/\1/')
        exit 1
    fi

    # processi caduti e cameraserver
    if grep -qv -e '^---------' -e '^$' "$CART/crash.txt" 2>/dev/null; then
        problema "processi caduti durante la prova (vedere $CART/crash.txt): $(grep -v -e '^---------' -e '^$' "$CART/crash.txt" | head -n 2 | tr '\n' ' ' | cut -c1-200)"
    fi
    local cam_dopo
    cam_dopo=$(disp "pidof cameraserver" | tr -d ' ')
    if [ -n "$cam_prima" ] && [ "$cam_prima" != "$cam_dopo" ]; then
        problema "cameraserver e' ripartito durante la prova (pid $cam_prima -> ${cam_dopo:-nessuno})"
    fi
    if [ ${#PROBLEMI[@]} -ne 0 ]; then
        motivo="$(IFS='; '; echo "${PROBLEMI[*]}")"
        exit 1
    fi
    say "Dati in $CART: foto e video si guardano dalla pagina o con un lettore; la qualita' la giudica l'utente."
    motivo="errore imprevisto"
    finale=1
    exit 0
}

# --solo-server: niente dispositivo, solo il server locale per provare la pagina in un browser desktop
solo_server() {
    local cart=$LOG/$NOME-desktop-$STAMP pid
    mkdir -p "$cart"
    command -v python3 >/dev/null || fallisci "python3 non trovato"
    python3 -I "$PAGINA_DIR/server.py" "$cart" "$PORTA_SOLO" >"$cart/server.log" 2>&1 &
    pid=$!
    trap 'kill $pid 2>/dev/null; exit 0' INT TERM
    sleep 1
    kill -0 "$pid" 2>/dev/null || fallisci "il server non e' partito (porta $PORTA_SOLO occupata? vedere $cart/server.log)"
    echo "Server pronto. Aprire in un browser desktop (la fotocamera funziona solo su localhost):"
    echo "  http://localhost:$PORTA_SOLO/pagina.html?chiamata=60&sec=5"
    echo "(altri parametri nell'intestazione di pagina.html: auto=1, ris=..., mic=no, ...)"
    echo "Dati in $cart (registro pagina.log, foto, video, riepilogo.json). Ctrl-C per fermare."
    wait "$pid" || true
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
if [ "$SOLO_SERVER" = 1 ]; then
    [ -d "$LOG" ] || fallisci "cartella $LOG non trovata (lanciare dopo-riavvio.sh)"
    solo_server
    exit 0
fi
[ -n "$ADB" ] && [ -x "$ADB" ] || fallisci "adb non trovato (ne' in $LAVORO/aosp/out/host/linux-x86/bin ne' nel PATH; si puo' indicare con ADB=...)"
command -v python3 >/dev/null || fallisci "python3 non trovato sul server"
[ -d "$LOG" ] || fallisci "cartella $LOG non trovata (lanciare dopo-riavvio.sh)"
! in_corso "$LUCCHETTO" || fallisci "una prova e' gia' in corso (vedere: pagina-fotocamera.sh --stato; per fermarla: --ferma)"

REG=$LOG/$NOME-$STAMP.log
echo "IN CORSO" >"$STATO"
if [ "$PRIMO_PIANO" = 1 ]; then
    PAGINA_FOTOCAMERA_STAMP=$STAMP bash "$SELF" --interno "$@" 2>&1 | tee -a "$REG"
    exit "${PIPESTATUS[0]}"
fi
PAGINA_FOTOCAMERA_STAMP=$STAMP setsid nohup bash "$SELF" --interno "$@" >>"$REG" 2>&1 </dev/null 8>&- &
echo "Prova avviata in background (pid $!)."
echo "Registro: $REG"
echo "Cartella dei dati: $CART"
echo "Controllo: $SELF --stato    Arresto: $SELF --ferma"
