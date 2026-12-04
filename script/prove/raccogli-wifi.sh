#!/usr/bin/env bash
# Raccolta di dati sul Wi-Fi del tablet (indagine "Wi-Fi lento e Chromium offline"). Gira DA SOLA sul server
# (come utente nicfio, niente sudo, nessuna installazione): quando l'utente avvia Android dalla chiavetta la
# sessione di lavoro sul tablet (Debian) si interrompe, e questo script resta li' ad aspettare il tablet.
# Si stacca subito in background (setsid + nohup: sopravvive alla chiusura di ssh e al fatto che il tablet
# sparisca dalla rete mentre si riavvia).
#
# Metodo:
#  1. Attesa del tablet: scansiona la sottorete del server (ricavata dall'interfaccia della rotta predefinita)
#     cercando la porta adb 5555 aperta, prova "adb connect" e accetta SOLO un dispositivo nostro
#     (ro.product.device o ro.product.name con "chuwiandroid"); gli altri vengono lasciati stare
#     (adb disconnect). Con --indirizzo IP:PORTA la scansione si salta.
#  2. "adb root" (userdebug), dati statici una volta sola (dumpsys wifi, getprop, iw phy, moduli iwlwifi, ...).
#  3. Fase A (paese lasciato com'e'): ogni ~5 s un'istantanea (stato Wi-Fi, collegamento, stazione, paese,
#     connettivita' ridotta con validazione e "a consumo", indirizzi, rotte, ping a router e a 1.1.1.1,
#     Bluetooth, orologio), in parallelo logcat filtrato e dmesg -w; una misura di velocita' all'inizio e una
#     alla fine, scaricando un file da un piccolo server HTTP python del server stesso e, se possibile, da internet.
#  4. Fase B: "cmd wifi force-country-code enabled <paese>", verifica, poi le stesse raccolte.
#     Alla fine si toglie la forzatura (disabled): nessuna modifica resta (la live riparte comunque da capo).
#  5. Se il collegamento adb cade lo script riprova a ricollegarsi (e, se l'indirizzo cambia, a cercare il
#     tablet) e annota le interruzioni con l'ora in interruzioni.txt: possono coincidere con le cadute del Wi-Fi.
#  6. RIEPILOGO.txt in testa alla cartella dei dati.
# Strumenti sul tablet (verificati in QEMU con la nostra immagine): iw, ping, nc, timeout, awk, cmd, dumpsys.
# Non ci sono ne' curl ne' wget: la velocita' si misura con una richiesta HTTP/1.0 scritta a mano e inviata con
# "nc" (toybox), contando i byte con "wc -c" e il tempo con "date +%s%N". Solo http (niente https).
# Ultima riga del registro principale: "RACCOLTA WIFI: SI" oppure "RACCOLTA WIFI: NO (<motivo>)".
# Uscita del lavoratore: 0 = SI, 1 = NO. Il lancio ritorna 0 appena il lavoratore e' partito, 2 = uso errato.
set -Eeuo pipefail
export LC_ALL=C

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=raccogli-wifi
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
PIDFILE=$LOG/$NOME.pid
SELF=$(readlink -f "$0")

# Valori predefiniti (secondi); durate in ingresso: 20 = minuti, 90s, 20m, 1h
ATTESA=3600
FASE_A=1200
FASE_B=1200
PERDITA_MAX=600
INTERVALLO=5
PAESE=IT
INDIRIZZO=""
IP_SERVER=""
PORTA_TABLET=5555
MB=${RACCOGLI_MB:-20}
URL_INTERNET=${RACCOGLI_URL_INTERNET:-http://cachefly.cachefly.net/10mb.test}
# Tag di logcat tenuti (prefisso del nome del tag, espressione regolare per awk)
FILTRO_LOGCAT='[VDIWEF] (Wifi|ClientModeImpl|wpa_supplicant|wificond|NetworkMonitor|ConnectivityService|NetworkAgent|DnsResolver|IpClient|chromium|cr_)'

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
uso: raccogli-wifi.sh [opzioni]
     raccogli-wifi.sh --stato
     raccogli-wifi.sh --ferma
     raccogli-wifi.sh --help

Da lanciare sul server (utente nicfio, niente sudo) PRIMA di avviare Android sul tablet. Si stacca in background
e ritorna subito; aspetta il tablet (immagine nostra con adbd in rete, porta 5555), poi raccoglie dati sul Wi-Fi
per la fase A (paese lasciato com'e'), poi per la fase B (paese forzato), e scrive RIEPILOGO.txt.

Opzioni (durate: 20 = minuti, oppure 90s, 20m, 1h):
  --attesa DURATA     quanto aspettare il tablet (predefinito 60m)
  --fase-a DURATA     durata della fase A (predefinito 20m; 0 = salta)
  --fase-b DURATA     durata della fase B (predefinito 20m; 0 = salta)
  --paese XX          paese forzato nella fase B (predefinito IT)
  --intervallo SEC    secondi fra due istantanee (predefinito 5)
  --perdita-max DUR   dopo quanto tempo senza collegamento adb si rinuncia (predefinito 10m)
  --indirizzo IP:PORTA  indirizzo adb del tablet: salta la scansione (serve per la prova in QEMU:
                      127.0.0.1:5591); la verifica "chuwiandroid" resta
  --ip-server IP      indirizzo del server come lo vede il tablet, per la misura di velocita'
                      (predefinito: l'indirizzo del server sulla rotta verso il tablet; in QEMU 10.0.2.2).
                      Con questa opzione il server HTTP ascolta su tutte le interfacce
  --porta-adb N       porta adb da cercare nella scansione (predefinito 5555)
  --url-internet URL  file http (non https) per la misura da internet (predefinito
                      http://cachefly.cachefly.net/10mb.test; "nessuno" = salta)
  --stato             mostra lo stato dell'ultima raccolta
  --ferma             ferma la raccolta in corso (toglie la forzatura del paese e scrive il riepilogo)
Variabili: ADB (binario adb), RACCOGLI_MB (dimensione del file di prova del server, predefinito 20 MB),
RACCOGLI_URL_INTERNET.

Cartella dei dati: /media/CHUWI-ANDROID/log/wifi-tablet-<AAAA-MM-GG-HHMMSS>/
  RIEPILOGO.txt  istantanee-A/B, serie.csv, velocita.csv, interruzioni.txt, statico/, fase-A/ e fase-B/
  (istantanee.txt, logcat.txt, dmesg.txt), dispositivo/ (gli script mandati al tablet)
Registro principale: /media/CHUWI-ANDROID/log/raccogli-wifi-<stessa data>.log
Stato (una riga): /media/CHUWI-ANDROID/log/raccogli-wifi.stato  IN CORSO | FINITO OK | FALLITO: <motivo>
Ultima riga del registro: "RACCOLTA WIFI: SI" oppure "RACCOLTA WIFI: NO (<motivo>)".
EOF
}

errore_uso() {
    echo "raccogli-wifi.sh: $1" >&2
    echo "provare: raccogli-wifi.sh --help" >&2
    exit 2
}

fallisci() {
    echo "raccogli-wifi.sh: $1" >&2
    exit 1
}

in_corso() { # $1 = file lucchetto
    ! ( exec 8>>"$1"; flock -n 8 ) 2>/dev/null
}

durata_s() { # $1 = 20 | 90s | 20m | 1h -> secondi (minuti se senza suffisso)
    local v=${1:-}
    [[ $v =~ ^([0-9]+)([smh]?)$ ]] || return 1
    local n=$((10#${BASH_REMATCH[1]}))
    case ${BASH_REMATCH[2]} in
        s) echo "$n" ;;
        h) echo $((n * 3600)) ;;
        *) echo $((n * 60)) ;;
    esac
}

leggi_opzioni() {
    while [ $# -gt 0 ]; do
        case $1 in
            --attesa | --fase-a | --fase-b | --perdita-max)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                local s
                s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2 (esempi: 20, 90s, 20m, 1h)"
                case $1 in
                    --attesa) ATTESA=$s ;;
                    --fase-a) FASE_A=$s ;;
                    --fase-b) FASE_B=$s ;;
                    --perdita-max) PERDITA_MAX=$s ;;
                esac
                shift 2 ;;
            --paese)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                [[ $2 =~ ^[A-Za-z]{2}$ ]] || errore_uso "paese non valido: $2 (due lettere, es. IT)"
                PAESE=${2^^}
                shift 2 ;;
            --intervallo)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                if ! [[ $2 =~ ^[0-9]+$ ]] || [ "$2" -lt 1 ]; then errore_uso "intervallo non valido: $2"; fi
                INTERVALLO=$2
                shift 2 ;;
            --indirizzo)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                [[ $2 =~ ^[0-9.]+:[0-9]+$ ]] || errore_uso "indirizzo non valido: $2 (forma IP:PORTA)"
                INDIRIZZO=$2
                shift 2 ;;
            --ip-server)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                [[ $2 =~ ^[0-9.]+$ ]] || errore_uso "indirizzo non valido: $2"
                IP_SERVER=$2
                shift 2 ;;
            --porta-adb)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                [[ $2 =~ ^[0-9]+$ ]] || errore_uso "porta non valida: $2"
                PORTA_TABLET=$2
                shift 2 ;;
            --url-internet)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                URL_INTERNET=$2
                shift 2 ;;
            *) errore_uso "opzione sconosciuta: $1" ;;
        esac
    done
}

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessuna raccolta registrata"; fi
    if [ -d "$LOG" ] && in_corso "$LUCCHETTO"; then echo "Processo: in esecuzione (pid $(cat "$PIDFILE" 2>/dev/null || echo ?))"; else echo "Processo: non in esecuzione"; fi
    local ultimo cartella
    ultimo=$(find "$LOG" -maxdepth 1 -name "$NOME-*.log" 2>/dev/null | sort | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        cartella=$LOG/wifi-tablet-$(basename "$ultimo" .log | sed "s/^$NOME-//")
        [ -d "$cartella" ] && echo "Cartella dei dati: $cartella"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

ferma() {
    if ! in_corso "$LUCCHETTO"; then echo "Nessuna raccolta in corso."; exit 0; fi
    local pid
    pid=$(cat "$PIDFILE" 2>/dev/null || true)
    if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then fallisci "raccolta in corso ma pid non trovato ($PIDFILE)"; fi
    kill -TERM "$pid"
    echo "Fermata richiesta (pid $pid): attendo la fine (toglie la forzatura del paese e scrive il riepilogo)..."
    local i
    for i in $(seq 1 90); do
        in_corso "$LUCCHETTO" || { echo "Raccolta fermata."; exit 0; }
        sleep 1
    done
    fallisci "la raccolta non si e' fermata entro 90 s (pid $pid)"
}

# ---------------------------------------------------------------------------------------------------------
# Lavoratore (parte staccato in background)
# ---------------------------------------------------------------------------------------------------------
STAMP=${RACCOGLI_STAMP:-$(date +%F-%H%M%S)}
CART=$LOG/wifi-tablet-$STAMP
SERIALE=""        # indirizzo adb del tablet (IP:PORTA)
IP_TABLET=""
RIFIUTATI=" "     # indirizzi controllati e risultati non nostri
GIA_COLLEGATO=0   # 1 = il tablet era gia' nella lista di adb prima di noi (non lo scolleghiamo)
PID_COLLETTORI=()
PID_HTTP=""
FORZATO=0
PERSO_DAL=""
NOTE=()
motivo="errore imprevisto"
finale=0
fermato=0
FASE_ATTUALE="-"

say() { echo "[$(date +%T)] $*"; }
nota() { NOTE+=("$*"); say "NOTA: $*"; }
dormi() { sleep "$1" & wait $!; } # interrompibile dal segnale di arresto
ora() { date '+%F %T'; }
fmt_d() { if [ "$1" -ge 60 ] && [ $(($1 % 60)) -eq 0 ]; then echo "$(($1 / 60)) min"; else echo "$1 s"; fi; }

# adb con lucchetto e server: il lucchetto (fd 8) non deve restare aperto in un eventuale server adb
adb() { timeout "$1" "$ADB" "${@:2}" 8>&-; }
adb_t() { adb "$1" -s "$SERIALE" "${@:2}"; } # verso il tablet, con tempo massimo $1
disp() { adb_t 30 shell "$@" </dev/null; }

annota_interruzione() { echo "$(ora) fase=$FASE_ATTUALE $*" >>"$CART/interruzioni.txt"; say "INTERRUZIONE: $*"; }

# --- scansione e riconoscimento del tablet ---
sottorete_server() { # stampa "<interfaccia> <indirizzo/prefisso>" della rotta predefinita
    local dev cidr
    # solo per le prove: RACCOGLI_SOTTORETE="lo 127.0.0.1/24" scansiona un'altra rete (es. il loopback)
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

gia_in_lista() { # $1 = IP:PORTA gia' elencato da adb devices?
    adb 10 devices 2>/dev/null | awk -v s="$1" '$1 == s {f = 1} END {exit !f}'
}

controlla_tablet() { # $1 = IP:PORTA; 0 = e' un tablet nostro (e SERIALE/IP_TABLET sono impostati)
    local ind=$1 dev nome tutto
    gia_in_lista "$ind" && GIA_COLLEGATO=1 || GIA_COLLEGATO=0
    adb 15 connect "$ind" >/dev/null 2>&1 || true
    dev=$(adb 15 -s "$ind" shell getprop ro.product.device 2>/dev/null </dev/null | tr -d '\r' || true)
    nome=$(adb 15 -s "$ind" shell getprop ro.product.name 2>/dev/null </dev/null | tr -d '\r' || true)
    if [ -z "$dev$nome" ]; then
        say "  $ind: adb non risponde ancora (spento, in avvio o non autorizzato): riprovo piu' tardi"
        [ "$GIA_COLLEGATO" -eq 1 ] || adb 10 disconnect "$ind" >/dev/null 2>&1 || true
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
    [ "$GIA_COLLEGATO" -eq 1 ] || adb 10 disconnect "$ind" >/dev/null 2>&1 || true
    return 1
}

cerca_tablet_una_volta() { # una scansione (o l'indirizzo dato); 0 = trovato
    local info cidr ip
    if [ -n "$INDIRIZZO" ]; then
        controlla_tablet "$INDIRIZZO"
        return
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
    if [ -n "$INDIRIZZO" ]; then
        say "Attendo il tablet a $INDIRIZZO (fino a $(fmt_d "$ATTESA")), senza scansione"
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

# --- collegamento adb ---
vivo() { [ "$(adb 12 -s "$SERIALE" shell echo ok 2>/dev/null </dev/null | tr -d '\r')" = ok ]; }

assicura_root() { # adb root (userdebug); poi ricollega. Annota se non riesce.
    local uid i
    uid=$(adb_t 15 shell id -u </dev/null 2>/dev/null | tr -d '\r' || true)
    [ "$uid" = 0 ] && return 0
    adb_t 20 root >"$CART/adb-root.txt" 2>&1 || true
    for i in $(seq 1 20); do
        dormi 2
        adb 10 connect "$SERIALE" >/dev/null 2>&1 || true
        uid=$(adb_t 15 shell id -u </dev/null 2>/dev/null | tr -d '\r' || true)
        [ "$uid" = 0 ] && return 0
        [ -n "$uid" ] && [ "$i" -ge 5 ] && break # risponde ma non e' root: inutile insistere
    done
    return 1
}

invia_script() { # porta sul tablet gli script di raccolta
    adb_t 30 push "$CART/dispositivo/raccogli-wifi-istantanea.sh" "$CART/dispositivo/raccogli-wifi-statico.sh" "$CART/dispositivo/raccogli-wifi-velocita.sh" \
        /data/local/tmp/ >/dev/null 2>&1 || return 1
}

ricollega() { # perso il collegamento: riprova; 0 = tornato, 1 = rinuncia
    local t0 t1 trascorsi ultima_scansione
    t0=$(date +%s)
    if [ -z "$PERSO_DAL" ]; then
        PERSO_DAL=$t0
        annota_interruzione "PERSO il collegamento adb con $SERIALE"
    fi
    ultima_scansione=$t0
    while true; do
        adb 10 disconnect "$SERIALE" >/dev/null 2>&1 || true
        adb 15 connect "$SERIALE" >/dev/null 2>&1 || true
        if vivo; then
            t1=$(date +%s)
            annota_interruzione "RIPRESO il collegamento adb con $SERIALE dopo $((t1 - PERSO_DAL)) s"
            PERSO_DAL=""
            assicura_root || nota "dopo la ripresa adbd non e' root: dmesg e altre letture possono mancare"
            invia_script || nota "dopo la ripresa gli script non sono stati rimandati al tablet"
            return 0
        fi
        trascorsi=$(($(date +%s) - PERSO_DAL))
        if [ "$trascorsi" -ge "$PERDITA_MAX" ]; then
            annota_interruzione "RINUNCIA: nessun collegamento da $trascorsi s"
            return 1
        fi
        # dopo un minuto, se l'indirizzo puo' essere cambiato (DHCP), si cerca di nuovo il tablet
        if [ -z "$INDIRIZZO" ] && [ "$(($(date +%s) - ultima_scansione))" -ge 60 ]; then
            ultima_scansione=$(date +%s)
            RIFIUTATI=" "
            if cerca_tablet_una_volta && vivo; then continue; fi
        fi
        dormi 3
    done
}

# --- server HTTP del server, per la misura di velocita' ---
avvia_http() {
    local bind verifica porta
    HTTP_OK=0
    if [ -n "$IP_SERVER" ]; then
        bind=0.0.0.0; verifica=127.0.0.1
    else
        IP_SERVER=$(ip -4 route get "$IP_TABLET" 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i + 1); exit}}')
        case $IP_SERVER in
            "" | 127.*) nota "indirizzo del server non ricavabile o non raggiungibile dal tablet (usare --ip-server): misura dal server saltata"; IP_SERVER=""; return 0 ;;
        esac
        bind=$IP_SERVER; verifica=$IP_SERVER
    fi
    mkdir -p "$CART/http"
    head -c $((MB * 1048576)) /dev/urandom >"$CART/http/prova.bin"
    porta=$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("", 0)); print(s.getsockname()[1])')
    python3 -I -m http.server "$porta" --bind "$bind" --directory "$CART/http" >>"$CART/http-server.log" 2>&1 8>&- &
    PID_HTTP=$!
    PORTA_HTTP=$porta
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do
        if curl -s -I -m 2 "http://$verifica:$porta/prova.bin" 2>/dev/null | head -n 1 | grep -q 200; then
            HTTP_OK=1
            say "Server HTTP acceso: $bind:$porta (file di $MB MB; il tablet lo raggiunge a $IP_SERVER:$porta)"
            return 0
        fi
        sleep 1
    done
    nota "server HTTP non partito: misura dal server saltata"
}

# --- misura di velocita' dal tablet ---
misura() { # $1 fase, $2 momento (inizio|fine), $3 sorgente (server|internet), $4 host, $5 porta, $6 percorso
    local fase=$1 momento=$2 sorgente=$3 host=$4 porta=$5 perc=$6 out byte s e
    say "Misura di velocita' ($sorgente, fase $fase, $momento): http://$host:$porta$perc"
    out=$(adb_t 100 shell sh /data/local/tmp/raccogli-wifi-velocita.sh "$host" "$porta" "$perc" 60 2>&1 </dev/null | tr -d '\r' | grep '^MISURA' || true)
    if [ -z "$out" ]; then
        echo "$fase,$momento,$sorgente,0,0,0,nessuna risposta dal tablet" >>"$CART/velocita.csv"
        nota "misura $sorgente (fase $fase, $momento) senza risultato"
        return 0
    fi
    byte=$(sed -n 's/.*byte=\([0-9]*\).*/\1/p' <<<"$out")
    s=$(sed -n 's/.*inizio_ns=\([0-9]*\).*/\1/p' <<<"$out")
    e=$(sed -n 's/.*fine_ns=\([0-9]*\).*/\1/p' <<<"$out")
    awk -v f="$fase" -v m="$momento" -v so="$sorgente" -v b="${byte:-0}" -v s="${s:-0}" -v e="${e:-0}" -v att="$((MB * 1048576))" '
        BEGIN {
            t = (e - s) / 1e9
            mb = (t > 0) ? b * 8 / t / 1e6 : 0
            nt = ""
            if (b < 1024) nt = "download fallito"
            else if (so == "server" && b < att * 0.9) nt = "incompleto"
            printf "%s,%s,%s,%d,%.2f,%.2f,%s\n", f, m, so, b, t, mb, nt
        }' >>"$CART/velocita.csv"
    say "  -> $(tail -n 1 "$CART/velocita.csv")"
}

misura_fase() { # $1 fase, $2 momento
    if [ "${HTTP_OK:-0}" -eq 1 ]; then
        misura "$1" "$2" server "$IP_SERVER" "$PORTA_HTTP" /prova.bin
    fi
    if [ "$URL_INTERNET" != nessuno ]; then
        if [[ $URL_INTERNET =~ ^http://([^/:]+)(:([0-9]+))?(/.*)?$ ]]; then
            misura "$1" "$2" internet "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]:-80}" "${BASH_REMATCH[4]:-/}"
        elif [ "$2" = inizio ] && [ "$1" = A ]; then
            nota "URL internet non utilizzabile (solo http://...): misura da internet saltata"
        fi
    fi
}

# --- raccolte ---
spezza_sezioni() { # $1 = file con righe "@@nome" che aprono le sezioni, $2 = cartella di destinazione
    awk -v dir="$2" '/^@@/ { if (f) close(f); f = dir "/" substr($0, 3) ".txt"; next } f { print > f }' "$1"
}

raccogli_statico() {
    local out=$CART/statico
    mkdir -p "$out"
    say "Raccolta dei dati statici (dumpsys wifi, getprop, iw phy, moduli, impostazioni, reti salvate)..."
    if ! adb_t 120 shell sh /data/local/tmp/raccogli-wifi-statico.sh </dev/null >"$CART/statico-grezzo.txt" 2>&1; then
        nota "raccolta statica incompleta (collegamento o tempo scaduti)"
    fi
    tr -d '\r' <"$CART/statico-grezzo.txt" >"$CART/statico-grezzo.tmp" && mv "$CART/statico-grezzo.tmp" "$CART/statico-grezzo.txt"
    spezza_sezioni "$CART/statico-grezzo.txt" "$out"
    rm -f "$CART/statico-grezzo.txt"
    if [ ! -s "$out/iw-phy.txt" ] || grep -qiE 'not found|No such device|command failed' "$out/iw-phy.txt"; then
        nota "nessuna scheda Wi-Fi vista da iw (iw phy: ${out}/iw-phy.txt vuoto o con errore): i dati di collegamento mancheranno"
    fi
}

analizza_blocco() { # $1 = file del blocco, $2 = fase, $3 = ora del server; stampa una riga CSV
    awk -v fase="$2" -v ora="$3" '
        /^@@/ { sez = substr($0, 3); next }
        sez == "iw-link" {
            if ($0 ~ /Connected to/) col = 1
            else if ($0 ~ /Not connected/ && col == "") col = 0
            if ($1 == "freq:") fr = $2 + 0
            if ($1 == "signal:") sg = $2
            if ($1 == "tx" && $2 == "bitrate:") tx = $3
            if ($1 == "rx" && $2 == "bitrate:") rx = $3
        }
        sez == "paese" && /Country Code/ { pc = $NF }
        sez == "iw-reg" && /^country/ && pr == "" { pr = $2; sub(":", "", pr) }
        sez == "connettivita" && /^Active default network:/ { def = $NF }
        sez == "connettivita" && /NetworkAgentInfo\{/ { nai[++n] = $0 }
        sez == "ping" && /^## router/ { k = "g" }
        sez == "ping" && /^## internet/ { k = "i" }
        sez == "ping" && /packets transmitted/ { ptx[k] = $1; prx[k] = $4 }
        sez == "ping" && (/^rtt/ || /^round-trip/) { split($0, a, "="); split(a[2], b, "/"); pms[k] = b[2] + 0 }
        sez == "bluetooth" && /^bluetooth_on=/ { bt = substr($0, 14) }
        sez == "bluetooth" && /ConnectionState:/ && btc == "" { btc = $2 }
        sez == "orologio" && /systemClockConfidence\(\)=/ { split($0, c, "="); clk = c[2] }
        function v(x) { return (x == "" ? "-" : x) }
        END {
            pick = ""
            for (i = 1; i <= n; i++) if (def != "" && index(nai[i], "network{" def "}")) pick = nai[i]
            rete = "-"; val = "-"; nm = "-"
            if (pick != "") {
                if (match(pick, /ni\{[A-Za-z]+/)) rete = substr(pick, RSTART + 3, RLENGTH - 3)
                val = (pick ~ /IS_VALIDATED/ || pick ~ /[ &:\[]VALIDATED/) ? 1 : 0
                nm = (pick ~ /IS_UNMETERED/ || pick ~ /NOT_METERED/) ? 1 : 0
            }
            printf "%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n", ora, fase, v(col), v(fr), v(sg), v(tx), v(rx), \
                v(pc), v(pr), rete, val, nm, v(ptx["g"]), v(prx["g"]), v(pms["g"]), v(ptx["i"]), v(prx["i"]), v(pms["i"]), v(bt), v(btc), v(clk)
        }' "$1"
}

istantanea() { # $1 = cartella della fase; 0 = fatta o saltata, 1 = collegamento perso per sempre
    local f=$1 blocco ora_s rc=0
    blocco=$f/.blocco
    ora_s=$(ora)
    adb_t 60 shell sh /data/local/tmp/raccogli-wifi-istantanea.sh </dev/null >"$blocco.grezzo" 2>&1 || rc=$?
    tr -d '\r' <"$blocco.grezzo" >"$blocco"
    if [ "$rc" -ne 0 ] || ! grep -q '^@@fine' "$blocco"; then
        # prima si prova a rimandare gli script (tablet riavviato: /data/local/tmp svuotata) e a ripetere
        if [ "$rc" -eq 0 ] && grep -qi 'No such file' "$blocco"; then
            invia_script || true
            return 0
        fi
        echo "=== $ora_s: ISTANTANEA FALLITA (codice $rc) ===" >>"$f/istantanee.txt"
        head -n 5 "$blocco" >>"$f/istantanee.txt"
        ricollega || return 1
        return 0
    fi
    { echo "=== $ora_s ==="; cat "$blocco"; } >>"$f/istantanee.txt"
    analizza_blocco "$blocco" "$FASE_ATTUALE" "$(date +%s)" >>"$CART/serie.csv"
    return 0
}

# Raccoglitori continui (processi staccati: setsid, si fermano con kill sul gruppo)
collettore() { # $1 = logcat | dmesg, $2 = file; gira finche' non lo si ferma
    local tipo=$1 file=$2 seriale da ts bootid_nuovo bootid_vecchio
    ts=$file.ultimo
    : >>"$file"
    while true; do
        seriale=$(cat "$CART/seriale.txt" 2>/dev/null || echo "$SERIALE")
        if [ "$(timeout 10 "$ADB" -s "$seriale" get-state 2>/dev/null </dev/null 8>&-)" != device ]; then
            sleep 3
            continue
        fi
        echo "#### raccogli-wifi $(ora): avvio $tipo" >>"$file"
        case $tipo in
            logcat)
                if [ -s "$ts" ]; then da=$(cat "$ts"); else da="1"; fi
                if [ "$da" = 1 ]; then
                    # prima volta: tutto il buffer (comprende l'avvio); poi si prosegue
                    set -- -v threadtime
                else
                    set -- -v threadtime -T "$da"
                fi
                timeout 86400 "$ADB" -s "$seriale" logcat "$@" </dev/null 8>&- 2>>"$file" |
                    awk -v ts="$ts" -v re="$FILTRO_LOGCAT" '
                        { t = substr($0, 1, 18); if (t ~ /^[0-9][0-9]-[0-9][0-9] [0-9:.]+$/ && t != p) { p = t; print t > ts; close(ts) } }
                        $0 ~ re { print; fflush() }' >>"$file" || true ;;
            dmesg)
                bootid_nuovo=$(timeout 10 "$ADB" -s "$seriale" shell cat /proc/sys/kernel/random/boot_id 2>/dev/null </dev/null 8>&- | tr -d '\r' || true)
                bootid_vecchio=$(cat "$file.bootid" 2>/dev/null || true)
                da=-1
                if [ -n "$bootid_nuovo" ] && [ "$bootid_nuovo" = "$bootid_vecchio" ]; then
                    da=$(grep -E '^\[ *[0-9]+\.[0-9]+\]' "$file" | tail -n 1 | sed -E 's/^\[ *([0-9.]+)\].*/\1/' || true)
                    [ -n "$da" ] || da=-1
                fi
                [ -n "$bootid_nuovo" ] && echo "$bootid_nuovo" >"$file.bootid"
                timeout 86400 "$ADB" -s "$seriale" shell dmesg -w </dev/null 8>&- 2>>"$file" |
                    tr -d '\r' |
                    awk -v da="$da" '
                        { if (match($0, /^\[ *[0-9]+\.[0-9]+\]/)) { x = substr($0, 2, RLENGTH - 2) + 0; if (x <= da + 0) next } print; fflush() }' >>"$file" || true ;;
        esac
        echo "#### raccogli-wifi $(ora): $tipo terminato (collegamento perso o tablet spento): riprovo" >>"$file"
        sleep 3
    done
}

avvia_collettori() { # $1 = cartella della fase
    local f=$1 t
    echo "$SERIALE" >"$CART/seriale.txt"
    PID_COLLETTORI=()
    for t in logcat dmesg; do
        if [ "$t" = dmesg ] && [ "${ROOT:-0}" -ne 1 ]; then
            echo "#### dmesg non raccolto: adbd non e' root" >"$f/dmesg.txt"
            continue
        fi
        RACCOGLI_CART=$CART RACCOGLI_STAMP=$STAMP ADB=$ADB setsid bash "$SELF" --collettore "$t" "$f/$t.txt" \
            >>"$CART/collettori.log" 2>&1 </dev/null 8>&- &
        PID_COLLETTORI+=("$!")
    done
}

ferma_collettori() {
    local p
    for p in "${PID_COLLETTORI[@]:-}"; do
        [ -n "$p" ] || continue
        kill -TERM -- "-$p" 2>/dev/null || kill -TERM "$p" 2>/dev/null || true
    done
    sleep 1
    for p in "${PID_COLLETTORI[@]:-}"; do
        [ -n "$p" ] || continue
        kill -KILL -- "-$p" 2>/dev/null || true
    done
    PID_COLLETTORI=()
}

applica_paese() { # fase B: forza il paese e verifica
    local prima dopo
    prima=$(disp 'cmd wifi get-country-code' 2>&1 | tr -d '\r' | tail -n 1 || true)
    disp "cmd wifi force-country-code enabled $PAESE" >"$CART/fase-B/paese-forzato.txt" 2>&1 || true
    FORZATO=1
    dormi 3
    dopo=$(disp 'cmd wifi get-country-code' 2>&1 | tr -d '\r' | tail -n 1 || true)
    { echo "prima: $prima"; echo "dopo force-country-code enabled $PAESE: $dopo"; } >>"$CART/fase-B/paese-forzato.txt"
    say "Paese forzato: prima \"$prima\", dopo \"$dopo\""
    case $dopo in
        *"= $PAESE"*) echo "ok" >"$CART/fase-B/paese-verifica.txt" ;;
        *) echo "NO" >"$CART/fase-B/paese-verifica.txt"; nota "paese $PAESE forzato ma la verifica dice: $dopo" ;;
    esac
    # se il Wi-Fi si e' scollegato per questo, e' un dato: l'istantanea seguente lo mostra
}

fase() { # $1 = A|B, $2 = durata in secondi
    local nome=$1 durata=$2 f fine t0 resto
    [ "$durata" -gt 0 ] || { say "Fase $nome saltata (durata 0)"; return 0; }
    FASE_ATTUALE=$nome
    f=$CART/fase-$nome
    mkdir -p "$f"
    say "=== Fase $nome: $(fmt_d "$durata") ==="
    avvia_collettori "$f"
    [ "$nome" = B ] && applica_paese
    misura_fase "$nome" inizio
    fine=$(($(date +%s) + durata))
    while [ "$(date +%s)" -lt "$fine" ]; do
        t0=$(date +%s)
        istantanea "$f" || { ferma_collettori; return 1; }
        resto=$((INTERVALLO - ($(date +%s) - t0)))
        [ "$resto" -ge 1 ] || resto=1
        if [ "$(($(date +%s) + resto))" -lt "$fine" ]; then dormi "$resto"; else break; fi
    done
    istantanea "$f" || { ferma_collettori; return 1; }
    misura_fase "$nome" fine
    ferma_collettori
    rm -f "$f/.blocco" "$f/.blocco.grezzo"
    say "=== Fase $nome finita ($(wc -l <"$f/istantanee.txt") righe di istantanee, $(wc -l <"$f/logcat.txt") di logcat) ==="
}

# --- riepilogo ---
riepilogo_fase() { # $1 = A|B
    local fase=$1 f=$CART/fase-$1 nd nv dis
    [ -d "$f" ] || { echo "Fase $fase: non eseguita"; echo; return 0; }
    echo "FASE $fase$([ "$fase" = B ] && echo " (paese forzato: $PAESE)")"
    awk -F, -v f="$fase" '
        function st(x, k) { if (x == "-" || x == "") return; n[k]++; s[k] += x; if (!(k in mn) || x + 0 < mn[k]) mn[k] = x + 0; if (!(k in mx) || x + 0 > mx[k]) mx[k] = x + 0 }
        function canale(fr) {
            if (fr >= 2412 && fr <= 2472) return (fr - 2407) / 5
            if (fr == 2484) return 14
            if (fr >= 5000 && fr < 5925) return (fr - 5000) / 5
            if (fr >= 5955) return (fr - 5950) / 5
            return "?"
        }
        function banda(fr) { return (fr < 3000) ? "2,4 GHz" : (fr < 5925 ? "5 GHz" : "6 GHz") }
        function media(k) { return (n[k] > 0) ? sprintf("medio %.1f, min %.1f, max %.1f", s[k] / n[k], mn[k], mx[k]) : "non disponibile" }
        $2 != f { next }
        {
            tot++
            if ($3 != "-") { conk++; if ($3 == 1) con++; if (prevcol == 1 && $3 == 0) cad++; prevcol = $3 }
            if ($4 != "-") { fr[$4]++; ultfr = $4 }
            st($5, "sg"); st($6, "tx"); st($7, "rx")
            if (pc0 == "") pc0 = $8; pc1 = $8
            if (pr0 == "") pr0 = $9; pr1 = $9
            tipi[$10]++
            if ($11 != "-") { vk++; if ($11 == 0) nonval++; if (prevval == 1 && $11 == 0) perse++; prevval = $11 }
            if ($12 != "-") { mk++; if ($12 == 0) metered++ }
            if ($13 != "-") { gtx += $13; grx += $14 }
            if ($15 != "-") { gms += $15; gn++ }
            if ($16 != "-") { itx += $16; irx += $17 }
            if ($18 != "-") { ims += $18; in_++ }
            if ($19 == 1) bton++
            if ($20 != "-") btc[$20]++
        }
        END {
            if (!tot) { print "  nessuna istantanea registrata"; exit }
            printf "  istantanee: %d; Wi-Fi collegato (iw) in %d su %d%s\n", tot, con, conk, (conk == 0 ? " (iw non ha dato risultati)" : "")
            printf "  paese (cmd wifi get-country-code): inizio \"%s\", fine \"%s\"; dominio di regolamentazione (iw reg get, globale): inizio %s, fine %s\n", pc0, pc1, pr0, pr1
            if (ultfr != "") {
                l = ""
                for (k in fr) l = l (l == "" ? "" : ", ") k " MHz x" fr[k]
                printf "  frequenza/canale/banda: ultimo %s MHz, canale %s, banda %s (viste: %s)\n", ultfr, canale(ultfr), banda(ultfr), l
            } else print "  frequenza/canale/banda: non disponibili (nessun collegamento visto da iw)"
            printf "  velocita di collegamento tx (Mbit/s): %s\n", media("tx")
            printf "  velocita di collegamento rx (Mbit/s): %s\n", media("rx")
            printf "  segnale (dBm): %s\n", media("sg")
            printf "  cadute del Wi-Fi viste nelle istantanee (collegato -> non collegato): %d\n", cad
            if (vk) printf "  rete predefinita NON validata: %d istantanee su %d; passaggi validata -> non validata: %d\n", nonval, vk, perse
            else print "  validazione della rete predefinita: non disponibile"
            l = ""
            for (k in tipi) l = l (l == "" ? "" : ", ") k " x" tipi[k]
            printf "  tipo di rete predefinita: %s\n", l
            if (mk) printf "  a consumo (metered): si in %d istantanee su %d (non a consumo in %d)\n", metered, mk, mk - metered
            else print "  a consumo (metered): non disponibile"
            if (gtx) printf "  ping verso il router: persi %d su %d (%.1f%%), tempo medio %.1f ms\n", gtx - grx, gtx, (gtx - grx) * 100 / gtx, (gn ? gms / gn : 0)
            else print "  ping verso il router: nessun risultato (router non trovato o nessuna rete)"
            if (itx) printf "  ping verso 1.1.1.1: persi %d su %d (%.1f%%), tempo medio %.1f ms\n", itx - irx, itx, (itx - irx) * 100 / itx, (in_ ? ims / in_ : 0)
            else print "  ping verso 1.1.1.1: nessun risultato"
            l = ""
            for (k in btc) l = l (l == "" ? "" : ", ") k " x" btc[k]
            printf "  Bluetooth: acceso in %d istantanee su %d; stato adattatore: %s\n", bton, tot, (l == "" ? "non disponibile" : l)
        }' "$CART/serie.csv"
    echo "  velocita misurate (byte, secondi, Mbit/s):"
    if [ -f "$CART/velocita.csv" ] && grep -q "^$fase," "$CART/velocita.csv"; then
        awk -F, -v f="$fase" '$1 == f { printf "    %-7s %-8s %10d byte in %6.2f s = %7.2f Mbit/s%s\n", $3, $2, $4, $5, $6, ($7 != "" ? "  [" $7 "]" : "") }' "$CART/velocita.csv"
    else
        echo "    nessuna misura"
    fi
    nd=$(grep -c 'CTRL-EVENT-DISCONNECTED' "$f/logcat.txt" 2>/dev/null || true)
    nv=$(grep -cE 'NetworkMonitor.*(FAIL|INVALID|PARTIAL|failed|timed out|timeout)' "$f/logcat.txt" 2>/dev/null || true)
    echo "  logcat: CTRL-EVENT-DISCONNECTED ${nd:-0}; righe NetworkMonitor con fallimento/non valida/timeout ${nv:-0}"
    echo "  logcat, errori di rete di Chromium: ERR_INTERNET_DISCONNECTED $(grep -c ERR_INTERNET_DISCONNECTED "$f/logcat.txt" 2>/dev/null || true); ERR_NETWORK_CHANGED $(grep -c ERR_NETWORK_CHANGED "$f/logcat.txt" 2>/dev/null || true); ERR_NAME_NOT_RESOLVED $(grep -c ERR_NAME_NOT_RESOLVED "$f/logcat.txt" 2>/dev/null || true); ERR_TIMED_OUT $(grep -c ERR_TIMED_OUT "$f/logcat.txt" 2>/dev/null || true)"
    dis=$(grep -c "fase=$fase PERSO" "$CART/interruzioni.txt" 2>/dev/null || true)
    echo "  interruzioni del collegamento adb in questa fase: ${dis:-0}"
    echo
}

genera_riepilogo() {
    local r=$CART/RIEPILOGO.txt s=$CART/statico n
    [ -d "$CART" ] || return 0
    {
        echo "RIEPILOGO raccolta Wi-Fi del tablet, $(ora)"
        echo "Esito: $1"
        echo "Dati: $CART (registro principale: $LOG/$NOME-$STAMP.log)"
        echo
        echo "TABLET"
        echo "  indirizzo adb: ${SERIALE:-non trovato}"
        if [ -s "$s/getprop.txt" ]; then
            echo "  modello: $(sed -n 's/^\[ro.product.model\]: \[\(.*\)\]/\1/p' "$s/getprop.txt") ; build: $(sed -n 's/^\[ro.build.fingerprint\]: \[\(.*\)\]/\1/p' "$s/getprop.txt")"
        fi
        echo "  adbd root: $([ "${ROOT:-0}" -eq 1 ] && echo si || echo no)"
        echo "  interfaccia Wi-Fi: $(head -n 1 "$s/interfaccia.txt" 2>/dev/null || echo non rilevata)"
        echo
        echo "POWER SAVE DELLA SCHEDA (iw dev <if> get power_save)"
        echo "  $(head -n 1 "$s/power-save.txt" 2>/dev/null || true)"
        echo "  alla fine: $(head -n 1 "$CART/power-save-fine.txt" 2>/dev/null || echo non letto)"
        echo "PARAMETRI DEI MODULI (power/coex/uapsd/swcrypto/disable)"
        grep -iE 'power|coex|uapsd|swcrypto|disable' "$s/moduli.txt" 2>/dev/null | sed 's/^/  /' || echo "  non disponibili"
        echo "RETI SALVATE (a consumo)"
        { grep -oiE 'Metered hint: [a-z]+|meteredOverride[=: ]*[A-Za-z_]+|num_(override_)?(un)?metered: [0-9]+' "$s/wifi-config.txt" 2>/dev/null | sort | uniq -c || true; } | sed 's/^/  /'
        echo "  (dettagli in statico/wifi-config.txt e statico/dumpsys-wifi.txt)"
        echo
        riepilogo_fase A
        riepilogo_fase B
        if [ -f "$CART/fase-B/paese-forzato.txt" ]; then
            echo "FORZATURA DEL PAESE (fase B)"
            sed 's/^/  /' "$CART/fase-B/paese-forzato.txt"
            echo "  verifica: $(cat "$CART/fase-B/paese-verifica.txt" 2>/dev/null || echo non fatta); forzatura tolta alla fine: $([ "$FORZATO" -eq 0 ] && echo si || echo NO)"
            echo
        fi
        echo "INTERRUZIONI DEL COLLEGAMENTO ADB (possono coincidere con le cadute del Wi-Fi)"
        if [ -s "$CART/interruzioni.txt" ]; then sed 's/^/  /' "$CART/interruzioni.txt"; else echo "  nessuna"; fi
        echo
        echo "NOTE (cose mancate o non disponibili)"
        if [ "${#NOTE[@]}" -gt 0 ]; then
            for n in "${NOTE[@]}"; do echo "  - $n"; done
        else
            echo "  nessuna"
        fi
    } >"$r"
}

# --- chiusura (sempre eseguita, anche per --ferma / errore) ---
chiusura() {
    local rc=$1 esito ifn
    trap - EXIT
    # Il segnale di arresto puo' arrivare mentre un comando ha stdout rediretto (es. istantanea): bash esegue il
    # trap con quella redirezione ancora attiva e le righe finali finirebbero nel file sbagliato. Si riapre il registro.
    exec >>"$LOG/$NOME-$STAMP.log" 2>&1
    if [ "$fermato" -eq 1 ] && [ "$finale" -eq 0 ]; then motivo="fermata con --ferma o segnale di arresto"; fi
    ferma_collettori
    [ -z "$PID_HTTP" ] || kill "$PID_HTTP" 2>/dev/null || true
    if [ "$FORZATO" -eq 1 ] && [ -n "$SERIALE" ]; then
        if disp 'cmd wifi force-country-code disabled' >/dev/null 2>&1; then
            FORZATO=0
            say "Forzatura del paese tolta (force-country-code disabled)"
        else
            nota "NON sono riuscito a togliere la forzatura del paese (la live riparte comunque da capo)"
        fi
    fi
    if [ -n "$SERIALE" ]; then
        ifn=$(head -n 1 "$CART/statico/interfaccia.txt" 2>/dev/null || true)
        disp "iw dev ${ifn:-wlan0} get power_save 2>&1; rm -f /data/local/tmp/raccogli-wifi-*.sh" \
            >"$CART/power-save-fine.txt" 2>/dev/null || true
        [ "$GIA_COLLEGATO" -eq 1 ] || adb 10 disconnect "$SERIALE" >/dev/null 2>&1 || true
    fi
    if [ "$finale" -eq 1 ] && [ "$rc" -eq 0 ]; then esito="SI"; else esito="NO ($motivo)"; fi
    genera_riepilogo "RACCOLTA WIFI: $esito" || true
    say "Riepilogo: $CART/RIEPILOGO.txt"
    if [ "$finale" -eq 1 ] && [ "$rc" -eq 0 ]; then
        echo "FINITO OK" >"$STATO"
    else
        echo "FALLITO: $motivo" >"$STATO"
    fi
    rm -f "$PIDFILE"
    echo "RACCOLTA WIFI: $esito"
    [ "$finale" -eq 1 ] && [ "$rc" -eq 0 ] && exit 0
    exit 1
}

scrivi_script_dispositivo() {
    local d=$CART/dispositivo
    mkdir -p "$d"
    cat >"$d/raccogli-wifi-istantanea.sh" <<'EOF'
# raccogli-wifi: istantanea (gira sul tablet con sh di Android)
IF=
for d in /sys/class/net/*; do
    if [ -d "$d/wireless" ]; then IF=${d##*/}; break; fi
done
[ -n "$IF" ] || IF=wlan0
echo "@@ora-dispositivo"; date '+%F %T %Z'; date +%s
echo "@@cmd-wifi-status"; timeout 8 cmd wifi status 2>&1
echo "@@iw-link"; timeout 5 iw dev "$IF" link 2>&1
echo "@@iw-station"; timeout 5 iw dev "$IF" station dump 2>&1
echo "@@iw-reg"; timeout 5 iw reg get 2>&1
echo "@@paese"; timeout 5 cmd wifi get-country-code 2>&1
echo "@@connettivita"
timeout 15 dumpsys connectivity 2>&1 | grep -E '^Active default network|NetworkAgentInfo\{' | cut -c1-3000
echo "@@indirizzi"; ip -o addr show 2>&1 | grep -v ' lo '; ip -s link show "$IF" 2>&1
echo "@@rotte"; ip -4 route show table all 2>&1 | grep -v -E '^(local|broadcast|multicast)'
GW=$(ip -4 route show table all 2>/dev/null | grep '^default' | grep " dev $IF" | head -n 1 | awk '{print $3}')
[ -n "$GW" ] || GW=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "via") {print $(i + 1); exit}}')
P=/data/local/tmp/raccogli-wifi-ping.$$
rm -f "$P.r" "$P.i"
if [ -n "$GW" ]; then
    ( ping -c 5 -i 0.4 -W 2 "$GW" 2>&1 | grep -E 'packets transmitted|^rtt|round-trip' > "$P.r" ) &
fi
( ping -c 5 -i 0.4 -W 2 1.1.1.1 2>&1 | grep -E 'packets transmitted|^rtt|round-trip' > "$P.i" ) &
wait
echo "@@ping"
echo "## router ${GW:-nessuno}"; cat "$P.r" 2>/dev/null
echo "## internet 1.1.1.1"; cat "$P.i" 2>/dev/null
rm -f "$P.r" "$P.i"
echo "@@bluetooth"
echo "bluetooth_on=$(settings get global bluetooth_on 2>&1)"
timeout 8 dumpsys bluetooth_manager 2>&1 | grep -iE 'State:|ConnectionState|Discovering|Bonded|connected' | head -n 20
echo "@@orologio"
echo "auto_time=$(settings get global auto_time 2>&1)"
echo "timezone=$(getprop persist.sys.timezone)"
timeout 8 dumpsys time_detector 2>&1 | grep -E -A1 'systemClockConfidence|elapsedRealtimeMillis\(\)|systemClockMillis\(\)|Network suggestion history' | cut -c1-300
echo "@@fine"
exit 0
EOF
    cat >"$d/raccogli-wifi-statico.sh" <<'EOF'
# raccogli-wifi: dati statici, una volta sola (gira sul tablet)
IF=
for d in /sys/class/net/*; do
    if [ -d "$d/wireless" ]; then IF=${d##*/}; break; fi
done
[ -n "$IF" ] || IF=wlan0
echo "@@interfaccia"; echo "$IF"
echo "@@getprop"; getprop
echo "@@sistema"; uname -a; cat /proc/cmdline; grep -E 'iwl|mac80211|cfg80211|bluetooth|btusb|btintel' /proc/modules
echo "@@dumpsys-wifi"; timeout 60 dumpsys wifi 2>&1
echo "@@dumpsys-connectivity"; timeout 60 dumpsys connectivity 2>&1
echo "@@iw-phy"; timeout 10 iw phy 2>&1
echo "@@iw-dev"; timeout 10 iw dev 2>&1; timeout 10 iw dev "$IF" info 2>&1
echo "@@iw-reg"; timeout 10 iw reg get 2>&1
echo "@@power-save"; timeout 10 iw dev "$IF" get power_save 2>&1
echo "@@driver"; ls -l "/sys/class/net/$IF/device/driver" 2>&1; cat "/sys/class/net/$IF/device/uevent" 2>&1
echo "@@moduli"
for d in /sys/module/iwlwifi /sys/module/iwlmvm /sys/module/iwlmld /sys/module/iwldvm /sys/module/mac80211 /sys/module/cfg80211 /sys/module/btusb /sys/module/btintel; do
    if [ ! -d "$d/parameters" ]; then echo "${d#/sys/module/}: assente"; continue; fi
    for f in "$d"/parameters/*; do echo "${f#/sys/module/}=$(cat "$f" 2>&1)"; done
done
echo "@@settings-global"; settings list global 2>&1
echo "@@paese"; timeout 10 cmd wifi get-country-code 2>&1
echo "@@wifi-config"
timeout 10 cmd wifi status 2>&1
echo "--- reti salvate (cmd wifi list-networks) ---"; timeout 10 cmd wifi list-networks 2>&1
echo "--- righe di dumpsys wifi su metered ---"; timeout 60 dumpsys wifi 2>&1 | grep -iE 'metered' | cut -c1-400
echo "--- risultati della scansione ---"; timeout 15 cmd wifi list-scan-results 2>&1 | head -n 60
echo "@@bluetooth"; echo "bluetooth_on=$(settings get global bluetooth_on 2>&1)"; timeout 15 dumpsys bluetooth_manager 2>&1 | head -n 200
echo "@@orologio"; echo "auto_time=$(settings get global auto_time 2>&1)"; timeout 10 dumpsys time_detector 2>&1 | cut -c1-400 | head -n 60
echo "@@fine"
exit 0
EOF
    cat >"$d/raccogli-wifi-velocita.sh" <<'EOF'
# raccogli-wifi: misura di velocita' con nc (non ci sono curl ne' wget). uso: raccogli-wifi-velocita.sh HOST PORTA PERCORSO SECONDI
# La richiesta HTTP/1.0 e' scritta a mano. Lo standard input di nc resta aperto (sleep) finche' la risposta non e'
# arrivata: con la chiusura immediata della scrittura alcuni server (CDN) rispondono 400 o niente. Il tempo si
# prende appena nc ha finito (il sleep viene poi fermato).
H=$1; P=$2; U=$3; T=$4
R=/data/local/tmp/raccogli-wifi-vel.$$
s=$(date +%s%N)
( printf 'GET %s HTTP/1.0\r\nHost: %s\r\nUser-Agent: raccogli-wifi\r\nConnection: close\r\n\r\n' "$U" "$H"; sleep "$T" & echo $! > "$R.pid"; wait ) | {
    n=$(timeout "$T" nc "$H" "$P" 2>/dev/null | wc -c)
    e=$(date +%s%N)
    echo "MISURA byte=$(echo $n) inizio_ns=$s fine_ns=$e"
    kill $(cat "$R.pid" 2>/dev/null) 2>/dev/null
}
rm -f "$R.pid"
exit 0
EOF
}

lavoratore() {
    exec 8>>"$LUCCHETTO"
    flock -n 8 || { echo "una raccolta e' gia' in corso (vedere --stato)"; exit 1; }
    echo $$ >"$PIDFILE"
    trap 'fermato=1; exit 143' TERM INT
    trap 'chiusura $?' EXIT
    export PATH=$PATH:/usr/sbin:/sbin
    echo "IN CORSO" >"$STATO"
    mkdir -p "$CART"
    : >"$CART/interruzioni.txt"
    echo "ora,fase,collegato,freq,segnale,tx,rx,paese_cmd,paese_reg,rete,validata,nonmetered,router_tx,router_rx,router_ms,inet_tx,inet_rx,inet_ms,bt_on,bt_conn,orologio_conf" >"$CART/serie.csv"
    echo "fase,momento,sorgente,byte,secondi,mbit_s,nota" >"$CART/velocita.csv"
    say "=== raccogli-wifi.sh: inizio $(ora); dati in $CART ==="
    say "Opzioni: attesa $(fmt_d "$ATTESA"), fase A $(fmt_d "$FASE_A"), fase B $(fmt_d "$FASE_B"), paese $PAESE, intervallo $INTERVALLO s${INDIRIZZO:+, indirizzo $INDIRIZZO}"
    motivo="adb non trovato (ne' in AOSP ne' nel PATH; si puo' indicare con ADB=...)"
    [ -n "$ADB" ] && [ -x "$ADB" ] || exit 1
    motivo="manca python3 o curl sul server"
    command -v python3 >/dev/null && command -v curl >/dev/null || exit 1
    scrivi_script_dispositivo
    motivo="server adb non partito"
    adb 20 start-server >/dev/null 2>&1 || exit 1

    motivo="tablet non comparso entro $(fmt_d "$ATTESA")"
    attendi_tablet || exit 1
    FASE_ATTUALE=preparazione

    ROOT=0
    if assicura_root; then ROOT=1; say "adbd e' root"; else nota "adbd non e' root (adb root non riuscito: build non userdebug?): dmesg non raccolto"; fi
    motivo="collegamento con il tablet perso durante la preparazione"
    vivo || ricollega || exit 1
    invia_script || { motivo="impossibile mandare gli script al tablet (/data/local/tmp)"; exit 1; }
    raccogli_statico
    if ! grep -q . "$CART/statico/getprop.txt" 2>/dev/null; then nota "getprop vuoto: la raccolta statica non ha prodotto dati"; fi
    avvia_http
    motivo="collegamento perso e non tornato entro $(fmt_d "$PERDITA_MAX")"
    fase A "$FASE_A"
    fase B "$FASE_B"
    motivo="errore imprevisto"
    finale=1
    exit 0
}

# --- punto d'ingresso ---
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --stato) mostra_stato; exit 0 ;;
    --ferma) ferma ;;
    --collettore) # uso riservato: processo staccato che raccoglie logcat o dmesg
        CART=${RACCOGLI_CART:?}
        collettore "$2" "$3" ;;
    --interno) # uso riservato: lo lancia lo script stesso, in background
        shift
        leggi_opzioni "$@"
        lavoratore ;; # non ritorna: finisce sempre con exit
esac

leggi_opzioni "$@"
if [ -z "$ADB" ] || [ ! -x "$ADB" ]; then fallisci "adb non trovato (ne' in $LAVORO/aosp/out/host/linux-x86/bin ne' nel PATH; si puo' indicare con ADB=...)"; fi
command -v python3 >/dev/null || fallisci "python3 non trovato sul server"
command -v curl >/dev/null || fallisci "curl non trovato sul server"
[ -d "$LOG" ] || fallisci "cartella $LOG non trovata (lanciare dopo-riavvio.sh)"
! in_corso "$LUCCHETTO" || fallisci "una raccolta e' gia' in corso (vedere: raccogli-wifi.sh --stato; per fermarla: --ferma)"

REG=$LOG/$NOME-$STAMP.log
echo "IN CORSO" >"$STATO"
RACCOGLI_STAMP=$STAMP setsid nohup bash "$SELF" --interno "$@" >>"$REG" 2>&1 </dev/null 8>&- &
echo "Raccolta avviata in background (pid $!)."
echo "Registro: $REG"
echo "Cartella dei dati: $CART"
echo "Controllo: $SELF --stato    Arresto: $SELF --ferma"
