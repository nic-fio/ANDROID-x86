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
#  3. Tre fasi in sequenza (predefinito 15 minuti ciascuna, 0 = salta), sullo stesso collegamento:
#       A = com'e' (stato iniziale del Bluetooth e del power save);
#       B = Bluetooth spento ("cmd bluetooth_manager disable", poi si verifica "settings get global bluetooth_on");
#       C = Bluetooth di nuovo come all'inizio e power save della scheda spento
#           ("iw dev <if> set power_save off", poi si verifica con "get power_save").
#     In ogni fase ogni ~5 s un'istantanea (stato Wi-Fi, collegamento, stazione, paese, connettivita' ridotta con
#     validazione e "a consumo", indirizzi, rotte, ping a router e a 1.1.1.1, Bluetooth, power save, attivita' in
#     primo piano, orologio), in parallelo logcat filtrato e dmesg -w; una misura di velocita' all'inizio e una
#     alla fine, scaricando un file da un piccolo server HTTP python del server stesso e, se possibile, da internet.
#     La misura gira sul tablet in background e scrive il risultato in un file: lo script lo va a leggere, cosi' una
#     caduta del Wi-Fi (che porta via anche adb) non la fa perdere (prima l'output passava dalla sessione adb
#     stessa e con la caduta spariva: "nessuna risposta dal tablet").
#     La forzatura del paese (cmd wifi force-country-code) e' solo un'opzione (--paese XX, tutte le fasi): senza,
#     nessuna forzatura.
#     Alla fine (anche con --ferma, segnali, errori, perdita del tablet) si ripristinano Bluetooth, power save e
#     forzatura del paese allo stato iniziale; se il tablet non c'e' piu' lo si annota nel riepilogo.
#  4. Se il collegamento adb cade lo script riprova a ricollegarsi (e, se l'indirizzo cambia, a cercare il
#     tablet) e annota le interruzioni con l'ora in interruzioni.txt: possono coincidere con le cadute del Wi-Fi.
#     L'attesa del ritorno non allunga la fase: il riepilogo dice quanto tempo utile (con dati) ha avuto ognuna.
#  5. RIEPILOGO.txt in testa alla cartella dei dati: per ogni fase scansioni (richieste/riuscite/fallite),
#     raffiche di "missed beacons" del dmesg, cadute con durata del buco, ping, velocita', minuti con le
#     Impostazioni in primo piano; in fondo una tabella di confronto A/B/C. I tempi di dmesg (secondi dall'avvio),
#     logcat (ora locale del tablet) e istantanee (epoch del server) si convertono con i riferimenti presi dal
#     tablet all'inizio di ogni fase (analizza-fase.py, scritto nella cartella dei dati).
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
FASE_A=900
FASE_B=900
FASE_C=900
PERDITA_MAX=600
INTERVALLO=5
PAESE=""   # vuoto = nessuna forzatura del paese (--paese XX la applica a tutte le fasi)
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
in tre fasi in sequenza e scrive RIEPILOGO.txt (con la tabella di confronto A/B/C):
  A  com'e' (Bluetooth e power save della scheda come all'inizio)
  B  Bluetooth spento (cmd bluetooth_manager disable; stato verificato con settings get global bluetooth_on)
  C  Bluetooth di nuovo come all'inizio + power save della scheda spento (iw dev <if> set power_save off,
     verificato con get power_save)
Alla fine (anche con --ferma, segnali o perdita del tablet) Bluetooth, power save e l'eventuale forzatura del
paese tornano allo stato iniziale; se non ci riesce lo scrive nel riepilogo. Se in QEMU mancano Bluetooth o iw
(nessuna scheda Wi-Fi) la raccolta lo annota e prosegue.

Opzioni (durate: 20 = minuti, oppure 90s, 20m, 1h):
  --attesa DURATA     quanto aspettare il tablet (predefinito 60m)
  --fase-a DURATA     durata della fase A (predefinito 15m; 0 = salta)
  --fase-b DURATA     durata della fase B (predefinito 15m; 0 = salta)
  --fase-c DURATA     durata della fase C (predefinito 15m; 0 = salta)
  --paese XX          forza il paese (cmd wifi force-country-code enabled XX) in tutte le fasi; senza questa
                      opzione nessuna forzatura (il paese del tablet e' gia' a posto)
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
  --ferma             ferma la raccolta in corso (ripristina Bluetooth, power save e paese, scrive il riepilogo)
Variabili: ADB (binario adb), RACCOGLI_MB (dimensione del file di prova del server, predefinito 20 MB),
RACCOGLI_URL_INTERNET.

Cartella dei dati: /media/CHUWI-ANDROID/log/wifi-tablet-<AAAA-MM-GG-HHMMSS>/
  RIEPILOGO.txt  serie.csv, velocita.csv, interruzioni.txt, statico/, fase-A/ fase-B/ fase-C/
  (istantanee.txt, logcat.txt, dmesg.txt, meta.txt), dispositivo/ (gli script mandati al tablet),
  analizza-fase.py (l'analisi usata per il riepilogo; rilanciabile a mano: python3 -I analizza-fase.py fase <cartella> A)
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
            --attesa | --fase-a | --fase-b | --fase-c | --perdita-max)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                local s
                s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2 (esempi: 20, 90s, 20m, 1h)"
                case $1 in
                    --attesa) ATTESA=$s ;;
                    --fase-a) FASE_A=$s ;;
                    --fase-b) FASE_B=$s ;;
                    --fase-c) FASE_C=$s ;;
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
    echo "Fermata richiesta (pid $pid): attendo la fine (ripristina Bluetooth, power save e paese, scrive il riepilogo)..."
    local i
    for i in $(seq 1 240); do
        in_corso "$LUCCHETTO" || { echo "Raccolta fermata."; exit 0; }
        sleep 1
    done
    fallisci "la raccolta non si e' fermata entro 240 s (pid $pid)"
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
IF_WIFI=wlan0     # interfaccia Wi-Fi del tablet (da statico/interfaccia.txt)
BT_INIZIALE=""    # on | off | nd: stato del Bluetooth prima di toccare qualsiasi cosa ("" = non ancora letto)
PS_INIZIALE=""    # on | off | nd: power save della scheda all'inizio
STATO_RIPRISTINATO=0
FASE_IN_CORSO=""  # fase di cui si stanno raccogliendo i dati (per scrivere meta.txt anche se si interrompe)
F_INIZIO=0 F_FINE=0 F_PREVISTA=0 F_PERSO=0 # tempi della fase in corso (F_PERSO = secondi passati in ricollega)
REF_EPOCH="" REF_UPTIME="" REF_TZ="" REF_ANNO="" REF_SCARTO=""
NOTE=()
motivo="errore imprevisto"
finale=0
fermato=0
FASE_ATTUALE="-"

say() { echo "[$(date +%T)] $*"; }
nota() { NOTE+=("$*"); say "NOTA: $*"; }
nota_una() { local n; for n in "${NOTE[@]:-}"; do [ "$n" = "$*" ] && return 0; done; nota "$*"; }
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
            F_PERSO=$((F_PERSO + t1 - PERSO_DAL))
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
# La misura parte sul tablet in background (setsid nohup) e scrive il risultato in un file; qui si legge il file a
# intervalli. Se adb cade (il Wi-Fi che porta adb cade anche lui) si aspetta il ritorno con ricollega(), senza
# consumare il tempo massimo della misura, e poi si rilegge il file. 0 = fatta (anche senza risultato),
# 1 = collegamento perso per sempre.
misura() { # $1 fase, $2 momento (inizio|fine), $3 sorgente (server|internet), $4 host, $5 porta, $6 percorso
    local fase=$1 momento=$2 sorgente=$3 host=$4 porta=$5 perc=$6 out letto res byte s e nt="" ta tb limite
    local rem=/data/local/tmp/raccogli-wifi-vel-$1-$2-$3.txt persa=0 avviata=0 tentativi=0
    say "Misura di velocita' ($sorgente, fase $fase, $momento): http://$host:$porta$perc"
    while [ "$avviata" -eq 0 ]; do
        if disp "rm -f $rem; setsid nohup sh /data/local/tmp/raccogli-wifi-velocita.sh $host $porta $perc 60 $rem </dev/null >/dev/null 2>&1 &" >/dev/null 2>&1; then
            avviata=1
        else
            tentativi=$((tentativi + 1)); persa=1
            [ "$tentativi" -le 3 ] || break
            vivo || ricollega || return 1
        fi
    done
    res=""
    if [ "$avviata" -eq 1 ]; then
        limite=$(($(date +%s) + 60 + 30))
        while [ "$(date +%s)" -lt "$limite" ]; do
            dormi 3
            letto=$(adb_t 15 shell "cat $rem 2>/dev/null; echo FINE-LETTURA" </dev/null 2>/dev/null | tr -d '\r' || true)
            if grep -q '^FINE-LETTURA' <<<"$letto"; then
                res=$(grep '^MISURA' <<<"$letto" || true)
                [ -z "$res" ] || break
            else
                # adb non risponde: si aspetta il ritorno senza consumare il tempo della misura
                persa=1
                ta=$(date +%s)
                vivo || ricollega || return 1
                tb=$(date +%s)
                limite=$((limite + tb - ta))
            fi
        done
        disp "rm -f $rem $rem.tmp" >/dev/null 2>&1 || true
    fi
    if [ -z "$res" ]; then
        echo "$fase,$momento,$sorgente,0,0,0,nessuna risposta dal tablet$([ "$persa" -eq 1 ] && echo " (adb perso durante la misura)")" >>"$CART/velocita.csv"
        nota "misura $sorgente (fase $fase, $momento) senza risultato"
        return 0
    fi
    byte=$(sed -n 's/.*byte=\([0-9]*\).*/\1/p' <<<"$res")
    s=$(sed -n 's/.*inizio_ns=\([0-9]*\).*/\1/p' <<<"$res")
    e=$(sed -n 's/.*fine_ns=\([0-9]*\).*/\1/p' <<<"$res")
    [ "$persa" -eq 0 ] || nt="adb perso durante la misura"
    awk -v f="$fase" -v m="$momento" -v so="$sorgente" -v b="${byte:-0}" -v s="${s:-0}" -v e="${e:-0}" -v att="$((MB * 1048576))" -v nt0="$nt" '
        BEGIN {
            t = (e - s) / 1e9
            mb = (t > 0) ? b * 8 / t / 1e6 : 0
            nt = ""
            if (b < 1024) nt = "download fallito"
            else if (so == "server" && b < att * 0.9) nt = "incompleto"
            if (nt0 != "") nt = (nt == "" ? nt0 : nt "; " nt0)
            printf "%s,%s,%s,%d,%.2f,%.2f,%s\n", f, m, so, b, t, mb, nt
        }' >>"$CART/velocita.csv"
    say "  -> $(tail -n 1 "$CART/velocita.csv")"
}

misura_fase() { # $1 fase, $2 momento; 1 = collegamento perso per sempre
    if [ "${HTTP_OK:-0}" -eq 1 ]; then
        misura "$1" "$2" server "$IP_SERVER" "$PORTA_HTTP" /prova.bin || return 1
    fi
    if [ "$URL_INTERNET" != nessuno ]; then
        if [[ $URL_INTERNET =~ ^http://([^/:]+)(:([0-9]+))?(/.*)?$ ]]; then
            misura "$1" "$2" internet "${BASH_REMATCH[1]}" "${BASH_REMATCH[3]:-80}" "${BASH_REMATCH[4]:-/}" || return 1
        elif [ "$2" = inizio ] && [ "$1" = A ]; then
            nota "URL internet non utilizzabile (solo http://...): misura da internet saltata"
        fi
    fi
    return 0
}

# --- raccolte ---
spezza_sezioni() { # $1 = file con righe "@@nome" che aprono le sezioni, $2 = cartella di destinazione
    awk -v dir="$2" '/^@@/ { if (f) close(f); f = dir "/" substr($0, 3) ".txt"; next } f { print > f }' "$1"
}

raccogli_statico() {
    local out=$CART/statico
    mkdir -p "$out"
    say "Raccolta dei dati statici (dumpsys wifi, getprop, iw phy, moduli, impostazioni, reti salvate, sensori, batteria, input)..."
    if ! adb_t 240 shell sh /data/local/tmp/raccogli-wifi-statico.sh </dev/null >"$CART/statico-grezzo.txt" 2>&1; then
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
        sez == "power-save" && /Power save:/ { ps = $3 }
        sez == "primo-piano" && att == "" && /Resumed/ && match($0, /[A-Za-z0-9_.]+\/[A-Za-z0-9_.$]+/) { att = substr($0, RSTART, RLENGTH) }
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
            printf "%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n", ora, fase, v(col), v(fr), v(sg), v(tx), v(rx), \
                v(pc), v(pr), rete, val, nm, v(ptx["g"]), v(prx["g"]), v(pms["g"]), v(ptx["i"]), v(prx["i"]), v(pms["i"]), v(bt), v(btc), v(clk), \
                v(ps), v(att)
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

applica_paese() { # $1 = fase; forza il paese ($PAESE, solo con --paese) e verifica
    local fase=$1 prima dopo d=$CART/fase-$1
    prima=$(disp 'cmd wifi get-country-code' 2>&1 | tr -d '\r' | tail -n 1 || true)
    disp "cmd wifi force-country-code enabled $PAESE" >>"$d/paese-forzato.txt" 2>&1 || true
    FORZATO=1
    dormi 3
    dopo=$(disp 'cmd wifi get-country-code' 2>&1 | tr -d '\r' | tail -n 1 || true)
    { echo "prima: $prima"; echo "dopo force-country-code enabled $PAESE: $dopo"; } >>"$d/paese-forzato.txt"
    say "Paese forzato (fase $fase): prima \"$prima\", dopo \"$dopo\""
    case $dopo in
        *"= $PAESE"*) echo "ok" >"$d/paese-verifica.txt" ;;
        *) echo "NO" >"$d/paese-verifica.txt"; nota "paese $PAESE forzato (fase $fase) ma la verifica dice: $dopo" ;;
    esac
    # se il Wi-Fi si e' scollegato per questo, e' un dato: l'istantanea seguente lo mostra
}

# --- Bluetooth e power save: lettura, impostazione verificata, ripristino ---
leggi_bt() { # stampa on | off | nd (settings get global bluetooth_on)
    local v
    v=$(disp 'settings get global bluetooth_on' 2>/dev/null | tr -d '\r' | tail -n 1 || true)
    case $v in 1) echo on ;; 0) echo off ;; *) echo nd ;; esac
}

dettaglio_bt() { # stato dell'adattatore secondo dumpsys (solo per i messaggi)
    disp "dumpsys bluetooth_manager 2>&1 | grep -m1 -E '^ *State:'" 2>/dev/null | tr -d '\r' | sed 's/^ *//' | head -n 1 || true
}

imposta_bt() { # $1 = on | off; 0 = fatto e verificato (o niente da fare), 1 = non riuscito
    local voluto=$1 att i cmd
    case $voluto in on | off) ;; *) return 0 ;; esac
    att=$(leggi_bt)
    [ "$att" != "$voluto" ] || return 0
    if [ "$att" = nd ]; then
        nota_una "Bluetooth: stato non leggibile (settings get global bluetooth_on): non lo tocco"
        return 1
    fi
    [ "$voluto" = on ] && cmd=enable || cmd=disable
    disp "cmd bluetooth_manager $cmd 2>&1" >>"$CART/bluetooth-comandi.txt" 2>&1 || true
    for i in 1 2 3 4 5 6 7 8 9 10; do
        dormi 2
        att=$(leggi_bt)
        [ "$att" != "$voluto" ] || break
    done
    if [ "$att" = "$voluto" ]; then
        say "Bluetooth: $cmd eseguito, ora $att ($(dettaglio_bt))"
        return 0
    fi
    nota "Bluetooth: \"cmd bluetooth_manager $cmd\" non ha prodotto lo stato $voluto (bluetooth_on=$att; adattatore: $(dettaglio_bt))"
    return 1
}

leggi_ps() { # stampa on | off | nd (iw dev <if> get power_save)
    local v
    v=$(disp "iw dev $IF_WIFI get power_save 2>&1" 2>/dev/null | tr -d '\r' || true)
    case $v in
        *"Power save: on"*) echo on ;;
        *"Power save: off"*) echo off ;;
        *) echo nd ;;
    esac
}

imposta_ps() { # $1 = on | off; 0 = fatto e verificato (o niente da fare), 1 = non riuscito
    local voluto=$1 att i
    case $voluto in on | off) ;; *) return 0 ;; esac
    att=$(leggi_ps)
    [ "$att" != "$voluto" ] || return 0
    if [ "$att" = nd ]; then
        nota_una "power save: \"iw dev $IF_WIFI get power_save\" non risponde (nessuna scheda Wi-Fi o iw assente): non lo tocco"
        return 1
    fi
    disp "iw dev $IF_WIFI set power_save $voluto 2>&1" >>"$CART/power-save-comandi.txt" 2>&1 || true
    for i in 1 2 3; do
        dormi 1
        att=$(leggi_ps)
        [ "$att" != "$voluto" ] || break
    done
    if [ "$att" = "$voluto" ]; then
        say "Power save della scheda: ora $att"
        return 0
    fi
    nota "power save: \"iw dev $IF_WIFI set power_save $voluto\" non ha prodotto lo stato voluto (letto: $att)"
    return 1
}

leggi_stato_iniziale() { # dopo la raccolta statica: Bluetooth e power save come sono prima di toccare qualcosa
    IF_WIFI=$(head -n 1 "$CART/statico/interfaccia.txt" 2>/dev/null | tr -d '[:space:]' || true)
    [ -n "$IF_WIFI" ] || IF_WIFI=wlan0
    BT_INIZIALE=$(leggi_bt)
    PS_INIZIALE=$(leggi_ps)
    { echo "bluetooth=$BT_INIZIALE"; echo "power_save=$PS_INIZIALE"; echo "interfaccia=$IF_WIFI"; } >"$CART/stato-iniziale.txt"
    say "Stato iniziale: Bluetooth $BT_INIZIALE, power save ($IF_WIFI) $PS_INIZIALE"
    [ "$BT_INIZIALE" != nd ] || nota "Bluetooth: stato iniziale non leggibile: le fasi B e C non possono tornare allo stato di partenza"
    [ "$PS_INIZIALE" != nd ] || nota_una "power save: \"iw dev $IF_WIFI get power_save\" non risponde (nessuna scheda Wi-Fi o iw assente): non lo tocco"
}

prepara_stato_fase() { # $1 = A|B|C: porta Bluetooth e power save allo stato della fase (verificato)
    local fase=$1 bt ps esito_bt=0 esito_ps=0
    case $fase in
        A) bt=$BT_INIZIALE; ps=$PS_INIZIALE ;;
        B) bt=off;          ps=$PS_INIZIALE ;;
        C) bt=$BT_INIZIALE; ps=off ;;
    esac
    imposta_bt "$bt" || esito_bt=1
    imposta_ps "$ps" || esito_ps=1
    {
        echo "bluetooth_voluto=$bt bluetooth_effettivo=$(leggi_bt) ($(dettaglio_bt)) esito=$([ $esito_bt -eq 0 ] && echo ok || echo NO)"
        echo "power_save_voluto=$ps power_save_effettivo=$(leggi_ps) esito=$([ $esito_ps -eq 0 ] && echo ok || echo NO)"
    } >"$CART/fase-$fase/stato-applicato.txt"
    dormi 5 # l'assestamento: la scheda e il Bluetooth hanno bisogno di qualche secondo
}

ripristina_stato() { # riporta Bluetooth, power save e paese allo stato iniziale; se il tablet non c'e' lo annota
    local t ok=0 bt ps
    [ -n "$SERIALE" ] || return 0
    if [ -z "$BT_INIZIALE$PS_INIZIALE" ] && [ "$FORZATO" -eq 0 ]; then return 0; fi # non si e' toccato nulla
    for t in 1 2 3; do
        if ! vivo; then
            adb 10 disconnect "$SERIALE" >/dev/null 2>&1 || true
            adb 15 connect "$SERIALE" >/dev/null 2>&1 || true
            vivo || { dormi 3; continue; }
        fi
        assicura_root || true
        ok=1
        break
    done
    if [ "$ok" -eq 0 ]; then
        nota "tablet NON raggiungibile alla fine: stato iniziale NON ripristinato (Bluetooth iniziale $BT_INIZIALE, power save iniziale $PS_INIZIALE$([ "$FORZATO" -eq 1 ] && echo "; forzatura del paese forse ancora attiva")); un riavvio della live riporta tutto com'era"
        return 0
    fi
    if [ "$FORZATO" -eq 1 ]; then
        if disp 'cmd wifi force-country-code disabled' >/dev/null 2>&1; then
            FORZATO=0
            say "Forzatura del paese tolta (force-country-code disabled)"
        else
            nota "NON sono riuscito a togliere la forzatura del paese (la live riparte comunque da capo)"
        fi
    fi
    if [ -n "$BT_INIZIALE" ] && [ "$BT_INIZIALE" != nd ]; then
        imposta_bt "$BT_INIZIALE" || nota "Bluetooth NON ripristinato allo stato iniziale ($BT_INIZIALE)"
    fi
    if [ -n "$PS_INIZIALE" ] && [ "$PS_INIZIALE" != nd ]; then
        imposta_ps "$PS_INIZIALE" || nota "power save NON ripristinato allo stato iniziale ($PS_INIZIALE)"
    fi
    bt=$(leggi_bt); ps=$(leggi_ps)
    echo "bluetooth=$bt" >"$CART/stato-finale.txt"
    echo "power_save=$ps" >>"$CART/stato-finale.txt"
    STATO_RIPRISTINATO=1
    say "Stato alla fine: Bluetooth $bt (iniziale $BT_INIZIALE), power save $ps (iniziale $PS_INIZIALE)"
}

# --- riferimenti di tempo e meta della fase (servono al riepilogo per convertire gli orari) ---
riferimento_tempo() { # legge dal tablet epoch, uptime, fuso, anno e calcola lo scarto fra l'orologio del tablet e quello del server
    local t0 t1 r e u z y sg hh mm
    REF_EPOCH=""; REF_UPTIME=""; REF_TZ=""; REF_ANNO=""; REF_SCARTO=""
    t0=$(date +%s)
    r=$(disp 'echo $(date +%s) $(cut -d" " -f1 /proc/uptime) $(date +%z) $(date +%Y)' 2>/dev/null | tr -d '\r' | tail -n 1 || true)
    t1=$(date +%s)
    read -r e u z y <<<"$r" || true
    if [[ ${e:-} =~ ^[0-9]+$ && ${u:-} =~ ^[0-9]+(\.[0-9]+)?$ && ${z:-} =~ ^[+-][0-9]{4}$ && ${y:-} =~ ^[0-9]{4}$ ]]; then
        sg=1; [ "${z:0:1}" = "-" ] && sg=-1
        hh=$((10#${z:1:2})); mm=$((10#${z:3:2}))
        REF_EPOCH=$e; REF_UPTIME=${u%.*}; REF_TZ=$((sg * (hh * 3600 + mm * 60))); REF_ANNO=$y
        REF_SCARTO=$((e - (t0 + t1) / 2))
    else
        nota "fase $FASE_IN_CORSO: riferimenti di tempo del tablet non letti (\"$r\"): gli orari di dmesg e logcat non saranno convertiti"
    fi
}

scrivi_meta() { # meta.txt della fase in corso (riscritto all'inizio, alla fine e dalla chiusura)
    [ -n "$FASE_IN_CORSO" ] || return 0
    local perso=$F_PERSO fine=$F_FINE
    [ -z "$PERSO_DAL" ] || perso=$((perso + $(date +%s) - PERSO_DAL))
    [ "$fine" -gt 0 ] || fine=$(date +%s)
    {
        echo "fase=$FASE_IN_CORSO"
        echo "prevista=$F_PREVISTA"
        echo "inizio=$F_INIZIO"
        echo "fine=$fine"
        echo "perso=$perso"
        echo "intervallo=$INTERVALLO"
        echo "ref_epoch=$REF_EPOCH"
        echo "ref_uptime=$REF_UPTIME"
        echo "tz=$REF_TZ"
        echo "anno=$REF_ANNO"
        echo "scarto=$REF_SCARTO"
        echo "paese_forzato=${PAESE:-no}"
    } >"$CART/fase-$FASE_IN_CORSO/meta.txt"
}

fase() { # $1 = A|B|C, $2 = durata in secondi
    local nome=$1 durata=$2 f fine t0 resto perso
    [ "$durata" -gt 0 ] || { say "Fase $nome saltata (durata 0)"; return 0; }
    FASE_ATTUALE=$nome
    FASE_IN_CORSO=$nome
    F_INIZIO=$(date +%s); F_FINE=0; F_PREVISTA=$durata; F_PERSO=0
    f=$CART/fase-$nome
    mkdir -p "$f"
    say "=== Fase $nome: $(fmt_d "$durata") ==="
    avvia_collettori "$f"
    riferimento_tempo
    scrivi_meta
    prepara_stato_fase "$nome"
    [ -z "$PAESE" ] || applica_paese "$nome"
    misura_fase "$nome" inizio || { ferma_collettori; return 1; }
    F_INIZIO=$(date +%s)
    F_PERSO=0 # l'adb perso durante la misura iniziale non consuma la fase (la fase parte dopo la misura)
    scrivi_meta
    fine=$((F_INIZIO + durata))
    while [ "$(date +%s)" -lt "$fine" ]; do
        t0=$(date +%s)
        istantanea "$f" || { ferma_collettori; return 1; }
        resto=$((INTERVALLO - ($(date +%s) - t0)))
        [ "$resto" -ge 1 ] || resto=1
        if [ "$(($(date +%s) + resto))" -lt "$fine" ]; then dormi "$resto"; else break; fi
    done
    istantanea "$f" || { ferma_collettori; return 1; }
    F_FINE=$(date +%s)
    scrivi_meta
    perso=$F_PERSO
    FASE_IN_CORSO="" # meta.txt e' completo: la misura finale non fa parte della fase
    misura_fase "$nome" fine || { ferma_collettori; return 1; }
    ferma_collettori
    rm -f "$f/.blocco" "$f/.blocco.grezzo"
    say "=== Fase $nome finita ($(wc -l <"$f/istantanee.txt") righe di istantanee, $(wc -l <"$f/logcat.txt") di logcat; adb perso per $perso s) ==="
    if [ "$perso" -gt $((durata / 5)) ]; then
        nota "fase $nome: adb perso per $perso s su $(fmt_d "$durata") previsti: dati incompleti (vedere il tempo utile nel riepilogo)"
    fi
}

# --- riepilogo ---
riepilogo_fase() { # $1 = A|B|C
    local fase=$1 f=$CART/fase-$1 nd nv dis desc
    [ -d "$f" ] || { echo "FASE $fase: non eseguita"; echo; return 0; }
    case $fase in
        A) desc="com'e' (Bluetooth e power save come all'inizio)" ;;
        B) desc="Bluetooth spento" ;;
        C) desc="Bluetooth come all'inizio, power save della scheda spento" ;;
    esac
    echo "FASE $fase: $desc$([ -z "$PAESE" ] || echo "; paese forzato $PAESE")"
    python3 -I "$CART/analizza-fase.py" fase "$CART" "$fase" || echo "  (analisi dettagliata non riuscita: vedere $CART/analizza-fase.py)"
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
        echo "STATO INIZIALE E RIPRISTINO (Bluetooth, power save della scheda: iw dev <if> get power_save)"
        echo "  all'inizio: Bluetooth ${BT_INIZIALE:-non letto}, power save ${PS_INIZIALE:-non letto} ($(head -n 1 "$s/power-save.txt" 2>/dev/null || true))"
        if [ -s "$CART/stato-finale.txt" ]; then
            echo "  alla fine: $(tr '\n' ' ' <"$CART/stato-finale.txt") -> $([ "$STATO_RIPRISTINATO" -eq 1 ] && echo "ripristinato come all'inizio (verificare le NOTE in fondo se qualcosa non e' tornato)" || echo "NON ripristinato")"
        else
            echo "  alla fine: stato non letto (tablet non raggiunto o raccolta fermata prima delle fasi); vedere le NOTE"
        fi
        echo "PARAMETRI DEI MODULI (power/coex/uapsd/swcrypto/disable)"
        grep -iE 'power|coex|uapsd|swcrypto|disable' "$s/moduli.txt" 2>/dev/null | sed 's/^/  /' || echo "  non disponibili"
        echo "RETI SALVATE (a consumo)"
        { grep -oiE 'Metered hint: [a-z]+|meteredOverride[=: ]*[A-Za-z_]+|num_(override_)?(un)?metered: [0-9]+' "$s/wifi-config.txt" 2>/dev/null | sort | uniq -c || true; } | sed 's/^/  /'
        echo "  (dettagli in statico/wifi-config.txt e statico/dumpsys-wifi.txt)"
        echo
        riepilogo_fase A
        riepilogo_fase B
        riepilogo_fase C
        if [ -n "$PAESE" ]; then
            echo "FORZATURA DEL PAESE ($PAESE, opzione --paese)"
            for n in A B C; do
                [ -f "$CART/fase-$n/paese-forzato.txt" ] || continue
                echo "  fase $n:"
                sed 's/^/    /' "$CART/fase-$n/paese-forzato.txt"
                echo "    verifica: $(cat "$CART/fase-$n/paese-verifica.txt" 2>/dev/null || echo non fatta)"
            done
            echo "  forzatura tolta alla fine: $([ "$FORZATO" -eq 0 ] && echo si || echo NO)"
            echo
        fi
        echo "CONFRONTO FRA LE FASI"
        python3 -I "$CART/analizza-fase.py" tabella "$CART" A B C || echo "  (tabella non riuscita)"
        echo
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
    local rc=$1 esito
    trap - EXIT
    # Il segnale di arresto puo' arrivare mentre un comando ha stdout rediretto (es. istantanea): bash esegue il
    # trap con quella redirezione ancora attiva e le righe finali finirebbero nel file sbagliato. Si riapre il registro.
    exec >>"$LOG/$NOME-$STAMP.log" 2>&1
    if [ "$fermato" -eq 1 ] && [ "$finale" -eq 0 ]; then motivo="fermata con --ferma o segnale di arresto"; fi
    ferma_collettori
    [ -z "$PID_HTTP" ] || kill "$PID_HTTP" 2>/dev/null || true
    scrivi_meta || true # fase interrotta: meta.txt con la fine di adesso
    ripristina_stato || true
    if [ -n "$SERIALE" ]; then
        disp "iw dev $IF_WIFI get power_save 2>&1; rm -f /data/local/tmp/raccogli-wifi-*.sh /data/local/tmp/raccogli-wifi-vel-*" \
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
echo "@@power-save"; timeout 5 iw dev "$IF" get power_save 2>&1
echo "@@primo-piano"; timeout 10 dumpsys activity activities 2>&1 | grep -E 'topResumedActivity|ResumedActivity' | head -n 2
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
echo "@@sensori"; ls /sys/bus/iio/devices/ 2>&1; for f in /sys/bus/iio/devices/*/name; do echo "$f: $(cat "$f" 2>&1)"; done; timeout 30 dumpsys sensorservice 2>&1 | head -n 120
echo "@@batteria"; timeout 10 dumpsys battery 2>&1; for f in /sys/class/power_supply/*/capacity /sys/class/power_supply/*/status /sys/class/power_supply/*/online; do [ -e "$f" ] && echo "$f=$(cat "$f" 2>&1)"; done
echo "@@input"; timeout 30 dumpsys input 2>&1 | grep -E '^ *[0-9]+: |Classes:|KeyboardType' | head -n 80
echo "@@fine"
exit 0
EOF
    cat >"$d/raccogli-wifi-velocita.sh" <<'EOF'
# raccogli-wifi: misura di velocita' con nc (non ci sono curl ne' wget).
# uso: raccogli-wifi-velocita.sh HOST PORTA PERCORSO SECONDI FILE-RISULTATO
# Parte in background sul tablet (lo lancia raccogli-wifi.sh con setsid nohup) e scrive la riga "MISURA ..." in
# FILE-RISULTATO (prima in .tmp, poi mv: chi legge non vede mai un file a meta'), cosi' il risultato non dipende
# dalla sessione adb (che cade con il Wi-Fi). Se la connessione si interrompe nc finisce e i byte arrivati
# fino a li' sono comunque contati.
# La richiesta HTTP/1.0 e' scritta a mano. Lo standard input di nc resta aperto (sleep) finche' la risposta non e'
# arrivata: con la chiusura immediata della scrittura alcuni server (CDN) rispondono 400 o niente. Il tempo si
# prende appena nc ha finito (il sleep viene poi fermato).
H=$1; P=$2; U=$3; T=$4; OUT=$5
R=/data/local/tmp/raccogli-wifi-vel.$$
s=$(date +%s%N)
( printf 'GET %s HTTP/1.0\r\nHost: %s\r\nUser-Agent: raccogli-wifi\r\nConnection: close\r\n\r\n' "$U" "$H"; sleep "$T" & echo $! > "$R.pid"; wait ) | {
    n=$(timeout "$T" nc "$H" "$P" 2>/dev/null | wc -c)
    e=$(date +%s%N)
    echo "MISURA byte=$(echo $n) inizio_ns=$s fine_ns=$e" > "$OUT.tmp"
    mv "$OUT.tmp" "$OUT"
    kill $(cat "$R.pid" 2>/dev/null) 2>/dev/null
}
rm -f "$R.pid"
exit 0
EOF
}

scrivi_analisi() { # l'analisi delle fasi per il riepilogo (python3, sul server): analizza-fase.py nella cartella dei dati
    cat >"$CART/analizza-fase.py" <<'PYEOF'
# raccogli-wifi: analisi di una fase (scritta da raccogli-wifi.sh nella cartella dei dati).
# uso: python3 -I analizza-fase.py fase <cartella dei dati> <A|B|C>     -> righe di dettaglio per il riepilogo
#      python3 -I analizza-fase.py tabella <cartella dei dati> A B C    -> tabella di confronto, una riga per fase
# Orari: il dmesg ha secondi dall'avvio del tablet, il logcat l'ora locale del tablet (senza anno), le istantanee
# l'epoch del server. Tutto si porta sull'orologio del server con i riferimenti di meta.txt, presi dal tablet
# all'inizio della fase: epoch e uptime del tablet nello stesso istante, fuso e anno del tablet, scarto fra
# l'orologio del tablet e quello del server. dmesg: epoch = secondi + (ref_epoch - ref_uptime) - scarto;
# logcat: epoch = ora locale - fuso - scarto. (Il dmesg non conta il tempo passato in sospensione: se il tablet
# dorme durante la fase gli orari del dmesg possono essere in ritardo.)
import calendar
import collections
import csv
import os
import re
import sys
import time

RAFFICA_S = 5      # righe di "missed beacons" a meno di 5 s l'una dall'altra = una raffica
PRECEDE_S = 15     # una raffica "precede" una caduta se finisce fino a 15 s prima


def leggi_meta(d):
    m = {}
    try:
        with open(os.path.join(d, "meta.txt")) as f:
            for r in f:
                if "=" in r:
                    k, v = r.rstrip("\n").split("=", 1)
                    m[k] = v
    except OSError:
        pass
    return m


def num(m, k, default=None):
    try:
        return int(m.get(k, ""))
    except ValueError:
        return default


def hms(e):
    return time.strftime("%H:%M:%S", time.localtime(e))


def dur(s):
    s = int(round(s))
    if s >= 60:
        return "%d min %02d s" % (s // 60, s % 60)
    return "%d s" % s


def leggi_righe(path):
    try:
        with open(path, errors="replace") as f:
            return f.read().splitlines()
    except OSError:
        return []


def serie_fase(cart, f):
    righe = []
    try:
        with open(os.path.join(cart, "serie.csv"), newline="") as fh:
            for r in csv.DictReader(fh):
                if r.get("fase") == f:
                    righe.append(r)
    except OSError:
        pass
    return righe


def velocita_fase(cart, f):
    out = []
    try:
        with open(os.path.join(cart, "velocita.csv"), newline="") as fh:
            for r in csv.DictReader(fh):
                if r.get("fase") == f:
                    out.append(r)
    except OSError:
        pass
    return out


def analizza(cart, f):
    d = os.path.join(cart, "fase-" + f)
    if not os.path.isdir(d):
        return None
    meta = leggi_meta(d)
    r = {"f": f, "meta": meta}
    intervallo = num(meta, "intervallo", 5)
    soglia = max(30, 3 * intervallo + 30)
    r["prevista"] = num(meta, "prevista", 0)
    r["inizio"] = num(meta, "inizio")
    r["fine"] = num(meta, "fine")
    r["perso"] = num(meta, "perso", 0)

    # --- istantanee: tempo utile, power save, attivita' in primo piano ---
    righe = serie_fase(cart, f)
    ore = []
    for x in righe:
        try:
            ore.append(int(x["ora"]))
        except (ValueError, KeyError):
            ore.append(None)
    r["n_ist"] = len(righe)
    coperto = 0
    buchi = []
    fg_wifi = fg_imp = 0
    attivita = collections.Counter()
    ps = collections.Counter()
    bt = collections.Counter()
    for i, x in enumerate(righe):
        if ore[i] is None:
            continue
        gap = intervallo
        if i + 1 < len(righe) and ore[i + 1] is not None:
            gap = ore[i + 1] - ore[i]
        if gap <= soglia:
            coperto += gap
        else:
            buchi.append(gap)
            gap = intervallo
        att = x.get("attivita", "-") or "-"
        attivita[att] += 1
        ps[x.get("power_save", "-") or "-"] += 1
        bt[x.get("bt_on", "-") or "-"] += 1
        if att.startswith("com.android.settings/"):
            fg_imp += gap
            if re.search(r"wifi", att.split("/", 1)[1], re.I):
                fg_wifi += gap
    r.update(coperto=coperto, buchi=buchi, fg_wifi=fg_wifi, fg_imp=fg_imp, attivita=attivita, ps=ps, bt=bt)

    # --- ping e velocita' ---
    def ping(txk, rxk, msk):
        tx = rx = 0
        ms = []
        for x in righe:
            try:
                t = int(x[txk]); q = int(x[rxk])
            except (ValueError, KeyError):
                continue
            tx += t; rx += q
            try:
                ms.append(float(x[msk]))
            except (ValueError, KeyError):
                pass
        return (tx, rx, (sum(ms) / len(ms)) if ms else None)
    r["ping_router"] = ping("router_tx", "router_rx", "router_ms")
    r["ping_inet"] = ping("inet_tx", "inet_rx", "inet_ms")
    vel = velocita_fase(cart, f)
    r["vel"] = vel
    for so in ("server", "internet"):
        v = []
        for x in vel:
            try:
                if x["sorgente"] == so and not x.get("nota") and float(x["mbit_s"]) > 0:
                    v.append(float(x["mbit_s"]))
            except (ValueError, KeyError):
                pass
        r["vel_" + so] = (sum(v) / len(v)) if v else None

    # --- logcat: scansioni, cadute ---
    anno = num(meta, "anno")
    tz = num(meta, "tz")
    scarto = num(meta, "scarto")
    conv_ok = anno is not None and tz is not None and scarto is not None
    r["conv_ok"] = conv_ok
    scan_req = scan_ok = scan_ko = picker = 0
    errori = collections.Counter()
    cadute = []
    connesso = True
    ultimo_t = None
    n_disc = n_lost = 0
    for riga in leggi_righe(os.path.join(d, "logcat.txt")):
        m = re.match(r"^(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\.(\d+)", riga)
        if not m:
            continue
        t = None
        if conv_ok:
            mo, g, h, mi, s, ms = (int(m.group(i)) for i in range(1, 7))
            t = calendar.timegm((anno, mo, g, h, mi, s)) + ms / 1000.0 - tz - scarto
        else:
            # senza riferimenti si ordina comunque: secondi dall'inizio del giorno (solo per le durate)
            t = int(m.group(3)) * 3600 + int(m.group(4)) * 60 + int(m.group(5)) + int(m.group(6)) / 1000.0
        ultimo_t = t
        if "nl80211: scan request" in riga:
            scan_req += 1
        if "Scan requested (ret=0)" in riga:
            scan_ok += 1
        if "Scan trigger failed" in riga:
            scan_ko += 1
            mm = re.search(r"ret=(-?\d+)", riga)
            errori[mm.group(1) if mm else "?"] += 1
        if "WifiPickerTracker" in riga and "Issuing scan request" in riga:
            picker += 1
        e_disc = "CTRL-EVENT-DISCONNECTED" in riga
        e_lost = re.search(r"Connection to AP\b.*\blost", riga) is not None
        n_disc += e_disc
        n_lost += e_lost
        if (e_disc or e_lost) and connesso:
            mm = re.search(r"reason=(\d+)( locally_generated=(\d))?", riga)
            cadute.append({"t": t, "reason": mm.group(1) if mm else "?", "loc": mm.group(3) if mm and mm.group(3) else "?", "fine": None})
            connesso = False
        elif (e_disc or e_lost) and cadute and cadute[-1]["fine"] is None and not cadute[-1].get("reason_ok") and e_disc:
            mm = re.search(r"reason=(\d+)( locally_generated=(\d))?", riga)
            if mm and cadute[-1]["reason"] == "?":
                cadute[-1]["reason"] = mm.group(1)
                cadute[-1]["loc"] = mm.group(3) or "?"
        if "CTRL-EVENT-CONNECTED" in riga and not connesso:
            connesso = True
            if cadute and cadute[-1]["fine"] is None:
                cadute[-1]["fine"] = t
    r.update(scan_req=scan_req, scan_ok=scan_ok, scan_ko=scan_ko, scan_err=errori, picker=picker,
             cadute=cadute, n_disc=n_disc, n_lost=n_lost, ultimo_t=ultimo_t)

    # --- dmesg: raffiche di missed beacons ---
    ref_e = num(meta, "ref_epoch")
    ref_u = num(meta, "ref_uptime")
    dm_ok = ref_e is not None and ref_u is not None and scarto is not None
    r["dm_ok"] = dm_ok
    # Il collettore dmesg ricomincia dall'inizio del buffer ogni volta che manca il file di riferimento (fase nuova,
    # tablet riavviato): il file di una fase puo' quindi contenere righe di fasi precedenti. Gli eventi si attribuiscono
    # alla fase dal loro ORARIO: tra l'inizio della fase e la sua fine (meta.txt; se manca, l'ultimo dato raccolto,
    # istantanea o logcat: fase interrotta, ad es. tablet spento prima del segnaposto di fine). Senza orari convertiti
    # (riferimenti mancanti) non si puo' filtrare e si conta tutto, come prima.
    fine_fase = r["fine"] if r["fine"] else None
    if not fine_fase:
        ultimi = [o for o in ore if o is not None]
        if conv_ok and ultimo_t is not None:
            ultimi.append(ultimo_t)
        fine_fase = max(ultimi) if ultimi else None
    filtra = dm_ok and r["inizio"] is not None and fine_fase is not None
    tempi = []
    fuori = 0
    for riga in leggi_righe(os.path.join(d, "dmesg.txt")):
        m = re.match(r"^\[ *(\d+\.\d+)\]", riga)
        if not m or not re.search(r"missed[ _]beacons", riga, re.I):
            continue
        x = float(m.group(1))
        t = x + (ref_e - ref_u) - scarto if dm_ok else x
        if filtra and not (r["inizio"] <= t <= fine_fase + RAFFICA_S):
            fuori += 1
            continue
        tempi.append(t)
    r["beacon_fuori"] = fuori
    raffiche = []
    for t in sorted(tempi):
        if raffiche and t - raffiche[-1]["fine"] <= RAFFICA_S:
            raffiche[-1]["fine"] = t
            raffiche[-1]["righe"] += 1
        else:
            raffiche.append({"inizio": t, "fine": t, "righe": 1})
    r["raffiche"] = raffiche
    r["righe_beacon"] = len(tempi)
    for c in cadute:
        c["prima"] = None
        if conv_ok and dm_ok:
            for b in raffiche:
                if b["inizio"] <= c["t"] and 0 <= c["t"] - b["fine"] <= PRECEDE_S:
                    c["prima"] = c["t"] - b["fine"]
    return r


def perc(a, b):
    return "%.1f%%" % (a * 100.0 / b) if b else "-"


def sezione(r):
    f = r["f"]
    o = []
    p = o.append
    inizio, fine = r["inizio"], r["fine"]
    eff = (fine - inizio) if inizio and fine else 0
    utile = min(r["coperto"], eff) if eff else r["coperto"]
    p("  tempo: previsti %s; effettivi %s (dalle %s alle %s); tempo UTILE con dati %s%s" % (
        dur(r["prevista"]), dur(eff), hms(inizio) if inizio else "?", hms(fine) if fine else "?", dur(utile),
        (" = %s dei previsti" % perc(utile, r["prevista"])) if r["prevista"] else ""))
    p("    istantanee riuscite: %d; buchi di raccolta (oltre la soglia): %d%s; adb perso (attesa del ritorno): %s" % (
        r["n_ist"], len(r["buchi"]), (" (totale %s)" % dur(sum(r["buchi"]))) if r["buchi"] else "", dur(r["perso"])))
    if r["prevista"] and utile < 0.8 * r["prevista"]:
        p("    ATTENZIONE: tempo utile sotto l'80%% dei previsti: i numeri di questa fase valgono per %s, non per %s" % (dur(utile), dur(r["prevista"])))
    ps = ", ".join("%s x%d" % (k, v) for k, v in r["ps"].most_common())
    bt = ", ".join("%s x%d" % ({"1": "acceso", "0": "spento"}.get(k, k), v) for k, v in r["bt"].most_common())
    p("  nelle istantanee: power save della scheda: %s; Bluetooth: %s" % (ps or "-", bt or "-"))
    sa = leggi_righe(os.path.join(cart_g, "fase-" + f, "stato-applicato.txt"))
    for riga in sa:
        p("    applicato all'inizio della fase: " + riga)
    p("  scansioni (wpa_supplicant): richieste %d, riuscite %d (Scan requested ret=0), fallite %d (Scan trigger failed%s)" % (
        r["scan_req"], r["scan_ok"], r["scan_ko"],
        (": ret=" + ", ".join("%s x%d" % kv for kv in r["scan_err"].most_common())) if r["scan_err"] else ""))
    mins = max(eff, 1) / 60.0
    p("    scansioni richieste al minuto: %.1f; scansioni delle Impostazioni (WifiPickerTracker \"Issuing scan request\"): %d" % (r["scan_req"] / mins, r["picker"]))
    if r["dm_ok"] or not r["raffiche"]:
        p("  missed beacons (dmesg): %d raffiche (%d righe)%s" % (len(r["raffiche"]), r["righe_beacon"],
          "" if r["dm_ok"] else "; orari non convertiti (riferimenti mancanti)"))
    else:
        p("  missed beacons (dmesg): %d raffiche (%d righe); orari NON convertiti (riferimenti mancanti)" % (len(r["raffiche"]), r["righe_beacon"]))
    if r.get("beacon_fuori"):
        p("    (escluse %d righe di missed beacons con orario fuori dalla fase: sono di fasi precedenti o successive)" % r["beacon_fuori"])
    for b in r["raffiche"][:12]:
        if r["dm_ok"]:
            p("    %s  %d righe in %.1f s" % (hms(b["inizio"]), b["righe"], b["fine"] - b["inizio"]))
        else:
            p("    dmesg +%.1f s  %d righe" % (b["inizio"], b["righe"]))
    if len(r["raffiche"]) > 12:
        p("    ... e altre %d raffiche" % (len(r["raffiche"]) - 12))
    cad = r["cadute"]
    p("  cadute del Wi-Fi (logcat: CTRL-EVENT-DISCONNECTED / Connection to AP lost; righe viste %d / %d): %d" % (r["n_disc"], r["n_lost"], len(cad)))
    buchi = []
    for c in cad:
        if c["fine"] is not None:
            b = c["fine"] - c["t"]
            buchi.append(b)
            txt = "buco %s fino alla riconnessione" % dur(b)
        else:
            txt = "NON tornato entro la fine dei dati della fase"
        orario = hms(c["t"]) if r["conv_ok"] else "(orario non convertito)"
        pre = (" dopo una raffica di missed beacons %.0f s prima" % c["prima"]) if c.get("prima") is not None else (" senza raffica di missed beacons nei %d s precedenti" % PRECEDE_S if r["dm_ok"] and r["conv_ok"] else "")
        p("    %s reason=%s locally_generated=%s: %s;%s" % (orario, c["reason"], c["loc"], txt, pre))
    r["buchi_caduta"] = buchi
    if buchi:
        p("    buchi: medio %s, massimo %s, totale %s" % (dur(sum(buchi) / len(buchi)), dur(max(buchi)), dur(sum(buchi))))
    imp = r["fg_imp"] / 60.0
    wf = r["fg_wifi"] / 60.0
    top = ", ".join("%s x%d" % kv for kv in r["attivita"].most_common(4))
    p("  Impostazioni in primo piano: %.1f min (di cui pagina Wi-Fi nel nome dell'attivita': %.1f min); attivita' viste: %s" % (imp, wf, top or "-"))
    return "\n".join(o)


def tabella(cart, fasi):
    intest = ["fase", "BT/PS", "utile", "scan r/ok/ko", "raffiche", "cadute", "buco medio/max", "ping rtr persi/ms", "Mbit/s srv", "Mbit/s inet", "Impost. min"]
    righe = [intest]
    for f in fasi:
        r = analizza(cart, f)
        if r is None:
            righe.append([f, "non eseguita"] + [""] * (len(intest) - 2))
            continue
        sezione(r)  # riempie buchi_caduta
        def dom(c):
            return c.most_common(1)[0][0] if c else "-"
        bt = {"1": "BTon", "0": "BTspento"}.get(dom(r["bt"]), "BT?")
        psv = dom(r["ps"])
        bs = r["buchi_caduta"]
        tx, rx, ms = r["ping_router"]
        eff = r["prevista"]
        righe.append([
            f, "%s/PS%s" % (bt, psv),
            "%s (%s)" % (dur(min(r["coperto"], eff) if eff else r["coperto"]), perc(min(r["coperto"], eff) if eff else r["coperto"], eff)),
            "%d/%d/%d" % (r["scan_req"], r["scan_ok"], r["scan_ko"]),
            "%d" % len(r["raffiche"]),
            "%d" % len(r["cadute"]),
            ("%s/%s" % (dur(sum(bs) / len(bs)), dur(max(bs)))) if bs else "-",
            "%s/%s" % (perc(tx - rx, tx), ("%.0f" % ms) if ms is not None else "-"),
            ("%.1f" % r["vel_server"]) if r["vel_server"] is not None else "-",
            ("%.1f" % r["vel_internet"]) if r["vel_internet"] is not None else "-",
            "%.1f" % (r["fg_imp"] / 60.0),
        ])
    larg = [max(len(x[i]) for x in righe) for i in range(len(intest))]
    for x in righe:
        print("  " + "  ".join(c.ljust(larg[i]) for i, c in enumerate(x)).rstrip())
    print("  (utile = tempo con dati su quello previsto; scan = richieste/riuscite/fallite; BT/PS = valore piu' frequente nelle istantanee)")


cart_g = ""


def main():
    global cart_g
    if len(sys.argv) < 4:
        print("uso: analizza-fase.py fase <cartella> <A|B|C> | tabella <cartella> A B C", file=sys.stderr)
        return 2
    modo, cart_g = sys.argv[1], sys.argv[2]
    if modo == "fase":
        r = analizza(cart_g, sys.argv[3])
        if r is None:
            print("  nessun dato")
            return 0
        print(sezione(r))
        return 0
    if modo == "tabella":
        tabella(cart_g, sys.argv[3:])
        return 0
    return 2


sys.exit(main())
PYEOF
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
    echo "ora,fase,collegato,freq,segnale,tx,rx,paese_cmd,paese_reg,rete,validata,nonmetered,router_tx,router_rx,router_ms,inet_tx,inet_rx,inet_ms,bt_on,bt_conn,orologio_conf,power_save,attivita" >"$CART/serie.csv"
    echo "fase,momento,sorgente,byte,secondi,mbit_s,nota" >"$CART/velocita.csv"
    say "=== raccogli-wifi.sh: inizio $(ora); dati in $CART ==="
    say "Opzioni: attesa $(fmt_d "$ATTESA"), fase A $(fmt_d "$FASE_A"), fase B $(fmt_d "$FASE_B"), fase C $(fmt_d "$FASE_C"), paese ${PAESE:-non forzato}, intervallo $INTERVALLO s${INDIRIZZO:+, indirizzo $INDIRIZZO}"
    motivo="adb non trovato (ne' in AOSP ne' nel PATH; si puo' indicare con ADB=...)"
    [ -n "$ADB" ] && [ -x "$ADB" ] || exit 1
    motivo="manca python3 o curl sul server"
    command -v python3 >/dev/null && command -v curl >/dev/null || exit 1
    scrivi_script_dispositivo
    scrivi_analisi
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
    leggi_stato_iniziale
    if ! grep -q . "$CART/statico/getprop.txt" 2>/dev/null; then nota "getprop vuoto: la raccolta statica non ha prodotto dati"; fi
    avvia_http
    motivo="collegamento perso e non tornato entro $(fmt_d "$PERDITA_MAX")"
    fase A "$FASE_A"
    fase B "$FASE_B"
    fase C "$FASE_C"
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
