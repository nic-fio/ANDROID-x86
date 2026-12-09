#!/usr/bin/env bash
# Pagina di prova del microfono SUL TABLET (binario M6, punto A). Gira sul server (utente nicfio, niente sudo) e si stacca
# subito in background (setsid + nohup): si lancia PRIMA della sessione, poi si avvia Android sul tablet e lo script
# fa tutto da solo. Ultima riga del registro: "PAGINA MICROFONO TABLET: SI" oppure "PAGINA MICROFONO TABLET: NO (<motivo>)".
#
# Perche': le registrazioni del Segnalibro (AudioRecord diretto) sono pulite, ma Online Voice Recorder in Chromium da' voce
# a pezzi e un vuoto iniziale (sessione 14). Questa prova registra in Chromium, sul tablet vero, la STESSA voce dell'utente
# senza trattamento WebRTC, con ciascuno dei tre (eco, rumore, guadagno) da solo, con tutto acceso (audio:true, come
# WhatsApp Web) e nella variante "ovr" (come Online Voice Recorder: MediaRecorder + campioni grezzi), e dice in quale
# variante nascono cali e interruzioni (confronta.py --senza-originale).
# Binario M7: varianti con un'uscita audio aperta durante la registrazione (-sil, -bas, -vis), come Online Voice Recorder; il registro
# dice anche quante righe "Large audio delay" e quanti flussi AAudio d'uscita ci sono nel logcat.
# Binario M8: varianti che prelevano come i siti (-sp = ScriptProcessorNode da 4096, -ctx = AudioWorklet, entrambe con AudioContext;
# -sp-carico e -ctx-carico = con un carico artificiale sul filo principale): il registro (misure.txt e SINTESI) dice la velocita'
# dell'orologio di AudioContext contro quello vero, i campioni ricevuti contro attesi, le copie a +4096 campioni (firma dell'mp3 di
# Online Voice Recorder), gli zeri iniziali e i buchi, e una lettura dedotta sui due sospetti (orologi diversi / filo principale in ritardo).
#
# Metodo:
#  1. Attesa del tablet: scansiona la sottorete del server (logica di raccogli-wifi.sh: porta adb 5555 aperta, "adb
#     connect", si accetta SOLO ro.product.device/name con "chuwiandroid"; gli altri dispositivi si lasciano stare).
#     Con --indirizzo IP[:PORTA] o --seriale S la scansione si salta.
#  2. Aspetta sys.boot_completed, da' il permesso RECORD_AUDIO a Chromium (pm grant), sveglia lo schermo.
#  3. Avvia microfono-browser/server.py (porta libera, solo 127.0.0.1) e fa "adb reverse" della sua porta: Chromium apre
#     http://localhost:<porta>/pagina.html (contesto sicuro, necessario per getUserMedia; nessun permesso di rete locale)
#     e i file registrati tornano al server con POST.
#  4. Apre la pagina in Chromium con un intent (guida=1: istruzioni in italiano, conto alla rovescia, riquadro FINITO
#     verde/rosso). L'utente tocca "Registra", consente il microfono (una volta) e parla (~66 s di fila in seq, leggendo il testo e ricominciando). Con --automatico la pagina
#     parte da sola e il microfono si concede da solo (solo per le prove senza persona, vedere sotto).
#  5. Aspetta che la pagina scriva "FINE SERIE" senza problemi e che i file siano arrivati; salva logcat e schermata.
#  6. confronta.py --senza-originale sui file -> misure.txt e SINTESI (dove nascono i cali) nel registro.
# SI = la procedura e' arrivata in fondo (pagina aperta, file arrivati, confronto fatto): non giudica la qualita'
# dell'audio, che si legge nelle righe SINTESI e in misure.txt.
#
# Limiti dichiarati: (1) al primo uso Chromium puo' chiedere il permesso del microfono per il sito localhost anche con il
# permesso di Android gia' dato: lo concede l'utente toccando "Consenti" (la pagina lo scrive); (2) il modo predefinito e' seq,
# ~66 s di voce di fila (6 varianti): con "par" le varianti con trattamento diverso non si aprono insieme su un solo
# microfono (verificato in QEMU: tracce vuote, la pagina lo segnala in rosso); i "cali propri" (confronto allineato con
# 'nulla') si calcolano quindi solo in par, in seq confronta.py confronta i conteggi assoluti con quelli di 'nulla';
# (3) --automatico scrive /data/local/tmp/chrome-command-line (adb root, solo userdebug) con
# --use-fake-ui-for-media-stream e lo toglie alla fine; sul tablet vero non serve e non si usa.
# --solo-attesa (uso di sequenza-rete-tablet.sh): trova il tablet, aspetta sys.boot_completed, scrive "TABLET PRONTO: <seriale>" ed esce
# (SI) senza toccare altro; cosi' chi orchestra piu' prove riusa la scansione di questo script.
# Uscita del lavoratore: 0 = SI, 1 = NO. Il lancio ritorna 0 appena il lavoratore e' partito, 2 = uso errato.
set -Eeuo pipefail
export LC_ALL=C
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PAGINA_TABLET_LOG:-$LAVORO/log}
NOME=pagina-microfono-tablet
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
PIDFILE=$LOG/$NOME.pid
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")
PAGINA_DIR=$AQUI/microfono-browser

ATTESA=10800        # quanto aspettare il tablet (s)
ATTESA_PROVA=1800   # quanto aspettare la fine della registrazione dopo aver aperto la pagina (s)
SEC=10
MODO=seq
VARIANTI=nulla,tutto,aec,ns,agc,ovr
INDIRIZZO=""
SERIALE_DATO=""
PORTA_TABLET=5555
PKG=${PAGINA_TABLET_PKG:-org.mozilla.firefox}
AUTOMATICO=0
PRIMO_PIANO=0
SOLO_ATTESA=0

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
uso: pagina-microfono-tablet.sh [opzioni]
     pagina-microfono-tablet.sh --stato
     pagina-microfono-tablet.sh --ferma
     pagina-microfono-tablet.sh --help

Da lanciare sul server (utente nicfio, niente sudo) prima di avviare Android sul tablet. Si stacca in background e
ritorna subito. Trova il tablet in rete, apre in Chromium la pagina di prova del microfono (http://localhost via adb
reverse), aspetta che l'utente registri (istruzioni in italiano sulla pagina), raccoglie i file, li confronta e dice
in quale variante (nessun trattamento, eco, rumore, guadagno, tutto acceso, come Online Voice Recorder) nascono cali e
interruzioni. Ultima riga del registro: PAGINA MICROFONO TABLET: SI/NO (motivo).

Opzioni (durate: 20 = minuti, oppure 90s, 20m, 1h):
  --indirizzo IP[:PORTA]  indirizzo adb del tablet (salta la scansione della rete; porta predefinita 5555)
  --seriale SERIALE       seriale adb gia' noto (USB, emulatore, 127.0.0.1:5591...): salta scansione e "adb connect"
  --attesa DURATA         quanto aspettare il tablet (predefinito 3h)
  --attesa-prova DURATA   quanto aspettare la registrazione dopo aver aperto la pagina (predefinito 30m)
  --sec N                 secondi di voce per variante (predefinito 10)
  --modo par|seq          seq = una variante dopo l'altra (predefinito: 6 varianti x (N+1) s di voce di fila);
                          par = tutte insieme: NON regge su un solo microfono (le varianti con trattamento diverso
                          nascono vuote, provato in QEMU); resta per varianti uguali (es. --varianti tutto,ovr)
  --varianti LISTA        fra nulla, tutto, aec, ns, agc, ovr (predefinito: nulla,tutto,aec,ns,agc,ovr); ognuna anche con
                          un'uscita audio aperta durante la registrazione (come Online Voice Recorder), in silenzio (-sil)
                          o con suono basso (-bas), o con il microfono dentro un AudioContext (-vis): tutto-sil, nulla-bas, ovr-vis, ...
                          Binario M8, prelievo come i siti: <base>-sp (ScriptProcessorNode), <base>-ctx (AudioWorklet), <base>-sp-carico,
                          <base>-ctx-carico (con carico sul filo principale), base = nulla o tutto (anche le altre): es.
                          nulla,tutto-sp,nulla-sp,tutto-ctx,nulla-ctx,tutto-sp-carico,nulla-sp-carico,tutto-ctx-carico,nulla-ctx-carico
                          (con "nulla" fra le varianti, perche' il confronto ha bisogno della sua riga di riferimento)
  --browser PACCHETTO     pacchetto del browser (predefinito org.mozilla.firefox, Firefox ufficiale di Mozilla)
  --automatico            prova senza persona (QEMU): la pagina parte da sola e il permesso del microfono si concede da
                          solo (userdebug: chrome-command-line con --use-fake-ui-for-media-stream, tolto alla fine)
                          ATTENZIONE: i flag --use-fake-ui-for-media-stream e --autoplay-policy valgono solo per Chromium: con Firefox
                          (predefinito) il permesso si consente a mano; l'automatico vero richiede --browser org.chromium.chrome.stable
                          con Chromium installato a mano (adb install di ChromePublic.apk: non e' piu' nell'immagine, R-A8)
  --primo-piano           non si stacca: resta nel terminale (uso interno delle prove)
  --solo-attesa           trova il tablet e aspetta l'avvio, scrive "TABLET PRONTO: <seriale>" ed esce (SI), senza aprire la pagina
  --stato                 stato dell'ultima esecuzione
  --ferma                 ferma l'esecuzione in corso
Variabili: ADB (binario adb), PAGINA_TABLET_PKG (browser), PAGINA_TABLET_LOG (cartella dei registri).

Che cosa fa l'utente sul tablet: tocca "Registra" nella pagina, consente il microfono (una sola volta), parla di
continuo per ~66 s (il testo si rilegge da capo) guardando il conto alla rovescia, aspetta il riquadro verde "FINITO" e solo allora spegne.
Per il riuso: la pagina stessa si apre anche a mano, vedere microfono-browser/pagina.html.

Cartella dei dati: /media/CHUWI-ANDROID/log/pagina-microfono-tablet-<AAAA-MM-GG-HHMMSS>/
  pagina.log (registro della pagina), *.wav/*.json/*-rec.* (registrazioni), misure.txt (confronta.py), logcat.txt,
  schermata.png, server.log
Registro principale: /media/CHUWI-ANDROID/log/pagina-microfono-tablet-<stessa data>.log
Stato (una riga): /media/CHUWI-ANDROID/log/pagina-microfono-tablet.stato  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() { echo "pagina-microfono-tablet.sh: $1 (vedere --help)" >&2; exit 2; }
fallisci() { echo "pagina-microfono-tablet.sh: $1" >&2; exit 1; }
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
            --automatico) AUTOMATICO=1; shift ;;
            --primo-piano) PRIMO_PIANO=1; shift ;;
            --solo-attesa) SOLO_ATTESA=1; shift ;;
            --indirizzo | --seriale | --attesa | --attesa-prova | --sec | --modo | --varianti | --browser)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                case $1 in
                    --indirizzo) INDIRIZZO=$2; [[ $INDIRIZZO == *:* ]] || INDIRIZZO=$INDIRIZZO:$PORTA_TABLET ;;
                    --seriale) SERIALE_DATO=$2 ;;
                    --attesa) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA=$s ;;
                    --attesa-prova) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA_PROVA=$s ;;
                    --sec) [[ $2 =~ ^[0-9]+$ ]] && [ "$2" -ge 3 ] || errore_uso "--sec vuole un intero da 3 in su"; SEC=$2 ;;
                    --modo) MODO=$2 ;;
                    --varianti) VARIANTI=$2 ;;
                    --browser) PKG=$2 ;;
                esac
                shift 2 ;;
            *) errore_uso "argomento sconosciuto: $1" ;;
        esac
    done
    case $MODO in par | seq) ;; *) errore_uso "--modo vuole par o seq" ;; esac
    local v b
    for v in ${VARIANTI//,/ }; do
        b=${v%-sil}; b=${b%-bas}; b=${b%-vis}   # variante base, senza il suffisso dell'uscita audio aperta
        b=${b%-carico}; b=${b%-sp}; b=${b%-ctx}   # ... e senza quello del prelievo come i siti (binario M8)
        [[ $v != *-carico || $v == *-sp-carico || $v == *-ctx-carico ]] || errore_uso "variante sconosciuta: $v (-carico vuole -sp o -ctx)"
        case $b in nulla | tutto | aec | ns | agc | ovr) ;; *) errore_uso "variante sconosciuta: $v" ;; esac
    done
    [ -n "$VARIANTI" ] || errore_uso "--varianti vuota"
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
    for i in $(seq 1 60); do
        in_corso "$LUCCHETTO" || { echo "Fermata."; exit 0; }
        sleep 1
    done
    fallisci "non si e' fermata entro 60 s (pid $pid)"
}

# ---------------------------------------------------------------- lavoratore
STAMP=${PAGINA_TABLET_STAMP:-$(date +%F-%H%M%S)}
CART=$LOG/$NOME-$STAMP
SERIALE=""
IP_TABLET=""
RIFIUTATI=" "
SERVER_PID=""
PORTA_WEB=""
CMD_SCRITTA=0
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
        IP_TABLET=${ind%:*}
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
            IP_TABLET=${INDIRIZZO%:*}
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
    local i
    for i in $(seq 1 60); do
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
        if [ "$CMD_SCRITTA" = 1 ]; then
            adb_t 20 shell "rm -f /data/local/tmp/chrome-command-line; am force-stop $PKG" </dev/null >/dev/null 2>&1
        fi
    fi
}

chiusura() {
    local rc=$1
    pulizia
    if [ "$finale" = 1 ]; then
        echo "PAGINA MICROFONO TABLET: SI"
        echo "FINITO OK" >"$STATO"
    else
        [ "$rc" -ne 143 ] || motivo="fermata dall'utente"
        echo "PAGINA MICROFONO TABLET: NO ($motivo)"
        echo "FALLITO: $motivo" >"$STATO"
    fi
    rm -f "$PIDFILE"
}

# file attesi per una serie: elenca quelli che mancano
file_mancanti() { # $1 = id
    local v pre="" mancano=() f
    [ "$MODO" = par ] && pre=par-
    for v in ${VARIANTI//,/ }; do
        for f in "$1-$pre$v.wav" "$1-$pre$v.json"; do
            [ "$(stat -c %s "$CART/$f" 2>/dev/null || echo 0)" -gt 100 ] || mancano+=("$f")
        done
        if [ "${v%%-*}" = ovr ]; then
            compgen -G "$CART/$1-$pre$v-rec.*" >/dev/null || mancano+=("$1-$pre$v-rec.*")
        fi
    done
    echo "${mancano[*]:-}"
}

lavoratore() {
    exec 8>>"$LUCCHETTO"
    flock -n 8 || { echo "una prova e' gia' in corso (vedere --stato)"; exit 1; }
    echo $$ >"$PIDFILE"
    trap 'exit 143' TERM INT
    trap 'chiusura $?' EXIT
    echo "IN CORSO" >"$STATO"
    mkdir -p "$CART"
    say "=== pagina-microfono-tablet.sh: inizio $(date '+%F %T'); dati in $CART ==="
    say "Opzioni: modo $MODO, $SEC s per variante, varianti $VARIANTI, browser $PKG, attesa tablet $(fmt_d "$ATTESA"), attesa registrazione $(fmt_d "$ATTESA_PROVA")${INDIRIZZO:+, indirizzo $INDIRIZZO}${SERIALE_DATO:+, seriale $SERIALE_DATO}$([ "$AUTOMATICO" = 1 ] && echo ', automatico')"
    motivo="adb non trovato (ne' in AOSP ne' nel PATH; si puo' indicare con ADB=...)"
    [ -n "$ADB" ] && [ -x "$ADB" ] || exit 1
    motivo="manca python3 o curl sul server"
    command -v python3 >/dev/null && command -v curl >/dev/null || exit 1
    motivo="mancano i file della pagina in $PAGINA_DIR"
    [ -f "$PAGINA_DIR/pagina.html" ] && [ -f "$PAGINA_DIR/server.py" ] && [ -f "$PAGINA_DIR/confronta.py" ] || exit 1
    motivo="server adb non partito"
    adb 20 start-server >/dev/null 2>&1 || exit 1

    motivo="tablet non comparso entro $(fmt_d "$ATTESA")"
    attendi_tablet || exit 1
    motivo="il dispositivo non ha finito l'avvio (sys.boot_completed) entro 5 minuti"
    attendi_avvio || exit 1
    say "modello: $(disp getprop ro.product.model); build: $(disp getprop ro.build.fingerprint)"
    if [ "$SOLO_ATTESA" = 1 ]; then
        say "TABLET PRONTO: $SERIALE"
        motivo="errore imprevisto"
        finale=1
        exit 0
    fi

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
    disp "pm grant $PKG android.permission.RECORD_AUDIO" >"$CART/grant.txt"
    disp "dumpsys package $PKG" | grep -E 'RECORD_AUDIO' | head -n 2 | sed 's/^/  /'
    if [ "$AUTOMATICO" = 1 ]; then
        CMD_SCRITTA=1
        disp "printf '%s\n' '_ --disable-fre --no-first-run --no-default-browser-check --use-fake-ui-for-media-stream --autoplay-policy=no-user-gesture-required' >/data/local/tmp/chrome-command-line; chmod 644 /data/local/tmp/chrome-command-line; am force-stop $PKG" >/dev/null
    fi
    disp "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null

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

    local id=tab-$(date +%Y%m%d-%H%M%S) prefisso_conf url marca extra="" nv durata_voce
    [ "$AUTOMATICO" = 1 ] && extra="&auto=1"
    url="http://localhost:$PORTA_WEB/pagina.html?guida=1&id=$id&sec=$SEC&modo=$MODO&var=$VARIANTI$extra"
    prefisso_conf=$id
    [ "$MODO" = par ] && prefisso_conf=$id-par
    marca=$(disp "date '+%m-%d %H:%M:%S.000'")
    say "Apro la pagina: $url"
    disp "am start -W -a android.intent.action.VIEW -d '$url' -p $PKG" >"$CART/am-start.txt"
    grep -qi 'error\|exception' "$CART/am-start.txt" && problema "am start: $(tr '\n' ' ' <"$CART/am-start.txt" | cut -c1-200)"
    if [ "$AUTOMATICO" = 1 ]; then
        say "Modo automatico: la pagina parte da sola."
    else
        nv=$(tr ',' '\n' <<<"$VARIANTI" | wc -l)
        [ "$MODO" = par ] && durata_voce=$SEC || durata_voce=$((nv * (SEC + 1)))
        say "ORA SUL TABLET: toccare Registra, consentire il microfono, parlare ~$durata_voce s fino al riquadro verde FINITO."
    fi

    # attesa della fine della serie
    local fine=$(($(date +%s) + ATTESA_PROVA)) t0 trascorso ultimo_rev=0 finita=0 problema_pagina=""
    t0=$(date +%s)
    motivo="la pagina non ha finito la serie entro $(fmt_d "$ATTESA_PROVA") (nessuna registrazione arrivata: la pagina e' stata aperta e Registra toccato?)"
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
        if [ "$AUTOMATICO" = 1 ] && [ "$trascorso" -le 60 ] && [ ! -s "$CART/pagina.log" ]; then
            tocca_testo "No thanks" || tocca_testo "Allow" || tocca_testo "Continue" || tocca_testo "While using the app" || true
        fi
        if grep -q 'FINE SERIE' "$CART/pagina.log" 2>/dev/null; then
            if grep 'FINE SERIE' "$CART/pagina.log" | tail -n 1 | grep -q 'PROBLEMI'; then
                if [ -z "$problema_pagina" ]; then
                    problema_pagina=$(grep 'FINE SERIE' "$CART/pagina.log" | tail -n 1 | sed 's/.*(PROBLEMI: \(.*\))/\1/')
                    say "La pagina ha segnalato problemi: $problema_pagina (aspetto un nuovo tentativo)"
                fi
                continue
            fi
            finita=1
            break
        fi
    done
    disp "logcat -d -b all -t '$marca'" >"$CART/logcat.txt" 2>&1 || true
    [ -s "$CART/logcat.txt" ] || disp "logcat -d -b all" >"$CART/logcat.txt" 2>&1 || true
    adb_t 30 exec-out screencap -p </dev/null >"$CART/schermata.png" 2>/dev/null || true
    # binario M7: avvisi del registro che dicono se l'orario di cattura e' valido e quante uscite audio ha aperto Chromium
    say "logcat: 'Large audio delay' $(grep -c 'Large audio delay' "$CART/logcat.txt" 2>/dev/null || true) righe" \
        "(oltre 10 s: $(grep 'Large audio delay' "$CART/logcat.txt" 2>/dev/null | sed -n 's/.*capture delay: \([0-9.]*\)ms.*/\1/p' | awk '$1 > 10000' | wc -l));" \
        "flussi AAudio in uscita aperti: $(grep -c 'dir = OUTPUT' "$CART/logcat.txt" 2>/dev/null || true)"
    grep 'Large audio delay' "$CART/logcat.txt" 2>/dev/null | head -n 5 | sed 's/^/   | /' || true
    sed 's/^/   | /' "$CART/pagina.log" 2>/dev/null | grep -E 'ERRORE|RIMANDO|impostazioni effettive|FINE ' | head -n 30 || true
    if [ "$finita" != 1 ]; then
        [ -z "$problema_pagina" ] || motivo="la pagina ha segnalato problemi e non e' riuscita a finire: $problema_pagina"
        exit 1
    fi
    local mancano
    mancano=$(file_mancanti "$id")
    motivo="file non arrivati al server: $mancano"
    [ -z "$mancano" ] || exit 1
    say "Serie finita, tutti i file sono arrivati ($(ls "$CART" | grep -c "^$id") file)."

    # confronto
    say "== confronto (confronta.py --senza-originale)"
    python3 -I "$PAGINA_DIR/confronta.py" --senza-originale "$CART" "$prefisso_conf" --modo "$MODO" >"$CART/misure.txt" 2>&1 || true
    sed 's/^/   /' "$CART/misure.txt"
    motivo="confronta.py non ha prodotto un verdetto (vedere $CART/misure.txt)"
    grep -q '^VERDETTO: SI' "$CART/misure.txt" || { grep '^VERDETTO:' "$CART/misure.txt" | tail -n 1; exit 1; }
    say "== SINTESI: dove nascono i cali"
    grep '^SINTESI:' "$CART/misure.txt" | sed 's/^SINTESI: /  /' || true
    [ ${#PROBLEMI[@]} -eq 0 ] || { motivo="$(IFS='; '; echo "${PROBLEMI[*]}")"; exit 1; }
    motivo="errore imprevisto"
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
! in_corso "$LUCCHETTO" || fallisci "una prova e' gia' in corso (vedere: pagina-microfono-tablet.sh --stato; per fermarla: --ferma)"

REG=$LOG/$NOME-$STAMP.log
echo "IN CORSO" >"$STATO"
if [ "$PRIMO_PIANO" = 1 ]; then
    PAGINA_TABLET_STAMP=$STAMP bash "$SELF" --interno "$@" 2>&1 | tee -a "$REG"
    exit "${PIPESTATUS[0]}"
fi
PAGINA_TABLET_STAMP=$STAMP setsid nohup bash "$SELF" --interno "$@" >>"$REG" 2>&1 </dev/null 8>&- &
echo "Prova avviata in background (pid $!)."
echo "Registro: $REG"
echo "Cartella dei dati: $CART"
echo "Controllo: $SELF --stato    Arresto: $SELF --ferma"
