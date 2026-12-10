#!/usr/bin/env bash
# Sequenza SENZA PERSONA al comando del tablet (binario M9): verifica se il traffico Wi-Fi durante la registrazione rovina il microfono
# nei siti veri. Gira sul server (utente nicfio, niente sudo) e si stacca subito in background (setsid + nohup): si lancia PRIMA di
# avviare Android dalla chiavetta, poi fa tutto da sola. Ultima riga del registro: "SEQUENZA RETE: SI" oppure "SEQUENZA RETE: NO (<motivo>)".
# Il verdetto riguarda l'ESECUZIONE (tre prove eseguite e analizzate), non la qualita' del microfono: questa si legge nelle righe SINTESI.
#
# Metodo:
#  1. Attesa del tablet (fino a 180 min): pagina-microfono-tablet.sh --solo-attesa (stessa scansione della rete, nessuna logica copiata).
#  2. Appena pronto: schermo sempre acceso (svc power stayon true + screen_off_timeout di 24 ore; i valori originali si salvano in
#     schermo-originale.txt e si ripristinano alla fine, anche con errori o --ferma). Ogni ~60 s si controlla che lo schermo sia sveglio
#     (se no lo si sveglia e si scrive standby.log).
#  3. Copiatore in background per tutta la sequenza: ogni ~20 s copia sul server i file nuovi o cambiati di /sdcard/Download, Music,
#     Recordings, Movies, Documents, Podcasts (nella live stanno in RAM e spariscono al riavvio) in <cartella>/copiato/; niente file nascosti, niente file oltre 300 MB.
#  4. Prova A (riferimento): pagina-microfono-tablet.sh --varianti nulla,tutto,tutto-sp --sec 20; l'utente tocca Registra.
#  5. Prova B: come A, ma con il Wi-Fi del tablet tenuto occupato per tutta la durata: il server (carico-rete.py) manda zeri all'indirizzo
#     LAN, il tablet li scarica in ciclo con "nc" (toybox, in 3 flussi); il traffico NON passa da adb. Throughput misurato dal server (byte
#     spediti al secondo) e dal tablet (contatore di /proc/net/dev dell'interfaccia). B e' NON VALIDA se il carico non parte, se l'interfaccia
#     verso il server non e' wlan*, o se la media nella finestra della registrazione e' sotto la soglia (--carico-min).
#  6. Prova C: sul tablet si apre una pagina con le istruzioni (e una notifica); l'utente apre a mano Online Voice Recorder, registra ~1 minuto e
#     scarica il file. Si aspetta fino a 30 min un file audio nuovo e stabile nei download; lo si copia e lo si analizza con
#     microfono-browser/copie-ovr.py (copie a +4096 campioni, firma dell'mp3 del sito).
#  7. Alla fine: schermo ripristinato, copiatore e carico fermati, sintesi con le righe SINTESI di A e B (cali, copie a +4096), il throughput
#     di B e l'esito di C.
# Una prova che fallisce non ferma le altre (il tempo dell'utente e' prezioso): il verdetto finale elenca i motivi.
# Uscita del lavoratore: 0 = SI, 1 = NO. Il lancio ritorna 0 appena il lavoratore e' partito, 2 = uso errato.
set -Eeuo pipefail
export LC_ALL=C
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${SEQUENZA_RETE_LOG:-$LAVORO/log}
NOME=sequenza-rete-tablet
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
PIDFILE=$LOG/$NOME.pid
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")
PAGINA=$AQUI/pagina-microfono-tablet.sh
PAGINA_DIR=$AQUI/microfono-browser

ATTESA=10800          # quanto aspettare il tablet (s)
ATTESA_RIPRESA=600    # quanto aspettare il tablet fra una prova e l'altra (s)
ATTESA_PROVA=2400     # quanto aspettare la registrazione di A e di B dopo aver aperto la pagina (s)
ATTESA_C=1800         # quanto aspettare il file scaricato nella prova C (s)
SEC=20
VARIANTI=nulla,tutto,tutto-sp
INDIRIZZO=""
SERIALE_DATO=""
INDIRIZZO_SERVER=""
FLUSSI=3
CARICO_MIN=0.5        # MB/s: sotto questa media la prova B non e' valida
SENZA_CONTROLLO_WIFI=0
CARTELLE_COPIA="Download Music Recordings Movies Documents Podcasts"
PORTA_TABLET=5555
PKG=${SEQUENZA_RETE_PKG:-org.mozilla.firefox}
AUTOMATICO=0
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
uso: sequenza-rete-tablet.sh [opzioni]
     sequenza-rete-tablet.sh --stato
     sequenza-rete-tablet.sh --ferma
     sequenza-rete-tablet.sh --help

Da lanciare sul server (utente nicfio, niente sudo) PRIMA di avviare Android sul tablet. Si stacca in background e ritorna subito.
Aspetta il tablet, tiene lo schermo acceso, copia sul server i file dei download, poi esegue tre prove in fila:
  A  pagina di prova del microfono (varianti nulla,tutto,tutto-sp, 20 s ciascuna), Wi-Fi tranquillo
  B  la stessa con il Wi-Fi del tablet occupato da un flusso continuo dal server (throughput misurato)
  C  Online Voice Recorder a mano: l'utente registra ~1 minuto e scarica il file, che viene copiato e analizzato
All'utente restano solo: toccare Registra in A e in B (la pagina si apre da sola), e in C usare il sito.
Ultima riga del registro: SEQUENZA RETE: SI/NO (motivo). SI = tutte e tre eseguite e analizzate (non giudica il microfono).

Opzioni (durate: 20 = minuti, oppure 90s, 20m, 1h):
  --indirizzo IP[:PORTA]   indirizzo adb del tablet (salta la scansione della rete; porta predefinita 5555)
  --seriale SERIALE        seriale adb gia' noto (USB, emulatore, 127.0.0.1:5593...): salta scansione e "adb connect"
  --attesa DURATA          quanto aspettare il tablet (predefinito 180m)
  --attesa-ripresa DURATA  quanto aspettare il tablet fra una prova e l'altra (predefinito 10m)
  --attesa-prova DURATA    quanto aspettare la registrazione di A e di B dopo aver aperto la pagina (predefinito 40m)
  --attesa-c DURATA        quanto aspettare il file scaricato nella prova C (predefinito 30m)
  --sec N                  secondi di voce per variante in A e B (predefinito 20)
  --varianti LISTA         varianti di A e B (predefinito nulla,tutto,tutto-sp; con "nulla" dentro: serve al confronto)
  --browser PACCHETTO      pacchetto del browser (predefinito org.mozilla.firefox, Firefox ufficiale di Mozilla)
  --indirizzo-server IP    indirizzo del server come lo vede il tablet (predefinito: quello della rete del tablet; 10.0.2.2 se il tablet e' 127.x)
  --flussi N               flussi paralleli del carico di B (predefinito 3)
  --carico-min MBS         soglia di B in MB/s (media nella finestra della registrazione; predefinito 0.5)
  --senza-controllo-wifi   non esige che l'interfaccia verso il server sia wlan* (solo prove in QEMU)
  --cartelle-copia LISTA   cartelle di /sdcard da copiare (separate da spazi o virgole; predefinito Download Music Recordings Movies Documents Podcasts)
  --automatico             senza persona (QEMU): A e B partono da sole (vedere pagina-microfono-tablet.sh)
  --primo-piano            non si stacca: resta nel terminale (uso interno delle prove)
  --stato                  stato dell'ultima esecuzione
  --ferma                  ferma l'esecuzione in corso (ripristina lo schermo e ferma carico e copiatore)
Variabili: ADB (binario adb), SEQUENZA_RETE_PKG (browser), SEQUENZA_RETE_LOG (cartella dei registri).

Cartella dei dati: /media/CHUWI-ANDROID/log/sequenza-rete-tablet-<AAAA-MM-GG-HHMMSS>/
  pagina/pagina-microfono-tablet-A|B/ (dati e misure.txt delle due prove), A.out, B.out, B-carico/conteggi.txt (byte al secondo),
  C/ (file scaricato, analisi .copie.txt), copiato/ (copia dei download), copiatore.log, standby.log, schermo-originale.txt
Registro principale: /media/CHUWI-ANDROID/log/sequenza-rete-tablet-<stessa data>.log
Stato (una riga): /media/CHUWI-ANDROID/log/sequenza-rete-tablet.stato  IN CORSO (fase) | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() { echo "sequenza-rete-tablet.sh: $1 (vedere --help)" >&2; exit 2; }
fallisci() { echo "sequenza-rete-tablet.sh: $1" >&2; exit 1; }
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
            --senza-controllo-wifi) SENZA_CONTROLLO_WIFI=1; shift ;;
            --indirizzo | --seriale | --attesa | --attesa-ripresa | --attesa-prova | --attesa-c | --sec | --varianti | --browser | \
                --indirizzo-server | --flussi | --carico-min | --cartelle-copia)
                [ $# -ge 2 ] || errore_uso "manca il valore di $1"
                case $1 in
                    --indirizzo) INDIRIZZO=$2; [[ $INDIRIZZO == *:* ]] || INDIRIZZO=$INDIRIZZO:$PORTA_TABLET ;;
                    --seriale) SERIALE_DATO=$2 ;;
                    --attesa) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA=$s ;;
                    --attesa-ripresa) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA_RIPRESA=$s ;;
                    --attesa-prova) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA_PROVA=$s ;;
                    --attesa-c) s=$(durata_s "$2") || errore_uso "durata non valida per $1: $2"; ATTESA_C=$s ;;
                    --sec) [[ $2 =~ ^[0-9]+$ ]] && [ "$2" -ge 3 ] || errore_uso "--sec vuole un intero da 3 in su"; SEC=$2 ;;
                    --varianti) VARIANTI=$2 ;;
                    --browser) PKG=$2 ;;
                    --indirizzo-server) INDIRIZZO_SERVER=$2 ;;
                    --flussi) [[ $2 =~ ^[0-9]+$ ]] && [ "$2" -ge 1 ] || errore_uso "--flussi vuole un intero da 1 in su"; FLUSSI=$2 ;;
                    --carico-min) [[ $2 =~ ^[0-9]+(\.[0-9]+)?$ ]] || errore_uso "--carico-min vuole un numero (MB/s)"; CARICO_MIN=$2 ;;
                    --cartelle-copia) CARTELLE_COPIA=${2//,/ } ;;
                esac
                shift 2 ;;
            *) errore_uso "argomento sconosciuto: $1" ;;
        esac
    done
    [ -n "$VARIANTI" ] || errore_uso "--varianti vuota"
    [[ ,$VARIANTI, == *,nulla,* ]] || errore_uso "--varianti deve contenere 'nulla' (il confronto ha bisogno della sua riga di riferimento)"
    [[ $CARTELLE_COPIA =~ ^[A-Za-z0-9_\ .-]+$ ]] || errore_uso "--cartelle-copia: nomi non validi"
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
    echo "Fermata richiesta (pid $pid): attendo la pulizia (schermo, carico, copiatore)..."
    for i in $(seq 1 120); do
        in_corso "$LUCCHETTO" || { echo "Fermata."; exit 0; }
        sleep 1
    done
    fallisci "non si e' fermata entro 120 s (pid $pid)"
}

# ---------------------------------------------------------------- lavoratore
STAMP=${SEQUENZA_RETE_STAMP:-$(date +%F-%H%M%S)}
CART=$LOG/$NOME-$STAMP
DISP_TMP=/data/local/tmp
SERIALE=""
IP_TABLET=""
OPT_TABLET=()
AUTO=()
motivo="errore imprevisto"
finale=0
FALLITE=()
ESITO_A=""; ESITO_B=""; ESITO_C=""
B_THROUGHPUT=""; B_RIGHE=""
C_FILES=()
ORIG_TIMEOUT=""; ORIG_STAYON=""; SCHERMO_TOCCATO=0
COPIATORE_PID=""
PAGINA_PID=""
CARICO_SERVER_PID=""
CARICO_TABLET=0
C_SERVER_PID=""; C_PORTA=""
SOLO_FASE=""

say() { echo "[$(date +%T)] $*"; }
dormi() { sleep "$1" & wait $!; }
fmt_d() { if [ "$1" -ge 60 ] && [ $(($1 % 60)) -eq 0 ]; then echo "$(($1 / 60)) min"; else echo "$1 s"; fi; }
adb() { timeout "$1" "$ADB" "${@:2}" 8>&-; }          # adb con tempo massimo, senza ereditare il lucchetto
adb_t() { adb "$1" -s "$SERIALE" "${@:2}"; }
disp() { adb_t 30 shell "$@" </dev/null 2>&1 | tr -d '\r' || true; }
fase() { SOLO_FASE=$1; echo "IN CORSO ($1)" >"$STATO"; say "=== $1 ==="; }
porta_libera() { python3 -I -c 'import socket; s=socket.socket(); s.bind(("0.0.0.0",0)); print(s.getsockname()[1])'; }

# esegue una riga come processo figlio e ne segue l'uscita nel registro (con prefisso); il figlio si puo' fermare con TERM (PAGINA_PID)
segui() { # $1 = prefisso, $2 = file di uscita; il pid del figlio e' in PAGINA_PID
    local t
    tail -n +1 -f "$2" --pid="$PAGINA_PID" 2>/dev/null | sed -u "s/^/   $1| /" &
    t=$!
    local rc=0
    wait "$PAGINA_PID" || rc=$?
    wait "$t" 2>/dev/null || true
    PAGINA_PID=""
    return "$rc"
}

# --- schermo sempre acceso ---
schermo_acceso() {
    ORIG_TIMEOUT=$(disp "settings get system screen_off_timeout")
    ORIG_STAYON=$(disp "settings get global stay_on_while_plugged_in")
    printf 'screen_off_timeout=%s\nstay_on_while_plugged_in=%s\n' "$ORIG_TIMEOUT" "$ORIG_STAYON" >"$CART/schermo-originale.txt"
    say "schermo: valori originali screen_off_timeout=$ORIG_TIMEOUT stay_on_while_plugged_in=$ORIG_STAYON (salvati in schermo-originale.txt)"
    SCHERMO_TOCCATO=1
    disp "svc power stayon true; settings put system screen_off_timeout 86400000; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null
    say "schermo: ora screen_off_timeout=$(disp "settings get system screen_off_timeout") stay_on_while_plugged_in=$(disp "settings get global stay_on_while_plugged_in")"
}

schermo_ripristina() {
    [ "$SCHERMO_TOCCATO" = 1 ] || return 0
    local cmd=""
    if [[ $ORIG_TIMEOUT =~ ^[0-9]+$ ]]; then cmd+="settings put system screen_off_timeout $ORIG_TIMEOUT; "; else cmd+="settings delete system screen_off_timeout; "; fi
    if [[ $ORIG_STAYON =~ ^[0-9]+$ ]]; then cmd+="settings put global stay_on_while_plugged_in $ORIG_STAYON; "; else cmd+="svc power stayon false; "; fi
    disp "$cmd" >/dev/null
    local t s
    t=$(disp "settings get system screen_off_timeout"); s=$(disp "settings get global stay_on_while_plugged_in")
    say "schermo ripristinato: screen_off_timeout=$t (era $ORIG_TIMEOUT), stay_on_while_plugged_in=$s (era $ORIG_STAYON)"
    if { [[ $ORIG_TIMEOUT =~ ^[0-9]+$ ]] && [ "$t" != "$ORIG_TIMEOUT" ]; } || { [[ $ORIG_STAYON =~ ^[0-9]+$ ]] && [ "$s" != "$ORIG_STAYON" ]; }; then
        say "ATTENZIONE: lo schermo non risulta ripristinato; valori originali in $CART/schermo-originale.txt"
    fi
    SCHERMO_TOCCATO=0
}

guardia_schermo() { # se lo schermo si e' spento lo sveglia e lo scrive in standby.log
    local w
    w=$(disp "dumpsys power | grep mWakefulness=" | head -n 1)
    case $w in
        *Awake*) ;;
        *) echo "[$(date +%T)] schermo non sveglio (${w:-nessuna risposta}): lo sveglio" >>"$CART/standby.log"
           disp "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null ;;
    esac
}

# --- elenco dei file e copiatore ---
elenco_remoto() { # righe "dimensione|mtime|percorso" dei file nelle cartelle di /sdcard che interessano
    local d cmd=""
    for d in $CARTELLE_COPIA; do
        cmd+="[ -d /sdcard/$d ] && find /sdcard/$d -type f -exec stat -c '%s|%Y|%n' {} + 2>/dev/null; "
    done
    disp "$cmd true" | grep -E '^[0-9]+\|[0-9]+\|/sdcard/' | grep -v '/\.' || true   # niente file nascosti (miniature, .nomedia)
}

declare -A COPIATI=()
copia_un_giro() { # copia i file nuovi o cambiati dall'ultimo giro
    local sz mt nome chiave dest
    while IFS='|' read -r sz mt nome; do
        [ -n "$nome" ] || continue
        chiave="$sz|$mt"
        [ "${COPIATI[$nome]:-}" = "$chiave" ] && continue
        if [ "$sz" -gt 314572800 ]; then   # oltre 300 MB: non si copia (peserebbe sul Wi-Fi sotto prova)
            COPIATI[$nome]=$chiave
            echo "[$(date +%T)] NON copiato (oltre 300 MB): $nome ($sz byte)"
            continue
        fi
        dest=$CART/copiato$nome
        mkdir -p "$(dirname "$dest")"
        if adb_t 180 pull "$nome" "$dest" </dev/null >/dev/null 2>&1; then
            COPIATI[$nome]=$chiave
            echo "[$(date +%T)] copiato: $nome ($sz byte)"
        else
            echo "[$(date +%T)] copia FALLITA (si riprova): $nome"
        fi
    done < <(elenco_remoto)
}

avvia_copiatore() {
    (
        set +e
        trap 'exit 0' TERM INT
        giro=0
        while :; do
            copia_un_giro
            giro=$((giro + 1))
            [ $((giro % 3)) -ne 0 ] || guardia_schermo
            dormi 20
        done
    ) >>"$CART/copiatore.log" 2>&1 8>&- &
    COPIATORE_PID=$!
    say "copiatore avviato (pid $COPIATORE_PID; cartelle: $CARTELLE_COPIA; giri da 20 s) -> $CART/copiato/"
}

ferma_copiatore() {
    [ -z "$COPIATORE_PID" ] || { kill -TERM "$COPIATORE_PID" 2>/dev/null; wait "$COPIATORE_PID" 2>/dev/null; COPIATORE_PID=""; }
    if [ -n "$SERIALE" ]; then
        copia_un_giro >>"$CART/copiatore.log" 2>&1 || true   # ultimo giro, a tutti i file
    fi
}

# --- carico di rete (prova B) ---
indirizzo_server() { # indirizzo del server come lo vede il tablet
    if [ -n "$INDIRIZZO_SERVER" ]; then echo "$INDIRIZZO_SERVER"; return 0; fi
    case $IP_TABLET in
        "") return 1 ;;
        127.*) echo 10.0.2.2 ;;
        *) ip -4 route get "$IP_TABLET" 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i + 1); exit}}' ;;
    esac
}

rx_tablet() { # byte ricevuti dall'interfaccia $1 (da /proc/net/dev)
    disp "cat /proc/net/dev" | sed 's/:/ /' | awk -v i="$1" '$1 == i {print $2; exit}'
}

carico_vivo() { # numero di flussi ancora vivi sul tablet
    disp "for p in \$(cat $DISP_TMP/carico-rete.pids 2>/dev/null); do [ -d /proc/\$p ] && echo vivo; done" | grep -c vivo || true
}

ferma_carico() {
    [ -z "$CARICO_SERVER_PID" ] || { kill "$CARICO_SERVER_PID" 2>/dev/null; wait "$CARICO_SERVER_PID" 2>/dev/null || true; CARICO_SERVER_PID=""; }
    if [ "$CARICO_TABLET" = 1 ] && [ -n "$SERIALE" ]; then
        disp "touch $DISP_TMP/carico-rete.stop; for p in \$(cat $DISP_TMP/carico-rete.pids 2>/dev/null); do kill \$p; done; pkill -x nc; rm -f $DISP_TMP/carico-rete.pids" >/dev/null
        CARICO_TABLET=0
        say "carico fermato sul tablet ($(disp "pgrep -x nc | wc -l") processi nc rimasti)"
    fi
}

# avvia il carico; 0 = avviato e traffico visto; altrimenti scrive il motivo in $motivo_carico
avvia_carico() {
    motivo_carico=""
    local ipsrv rotta dev src porta cont t
    ipsrv=$(indirizzo_server) || ipsrv=""
    if [ -z "$ipsrv" ]; then motivo_carico="indirizzo del server per il tablet non ricavabile (usare --indirizzo-server)"; return 1; fi
    rotta=$(disp "ip route get $ipsrv")
    dev=$(sed -n 's/.* dev \([^ ]*\).*/\1/p' <<<"$rotta" | head -n 1)
    src=$(sed -n 's/.* src \([^ ]*\).*/\1/p' <<<"$rotta" | head -n 1)
    say "carico: il tablet raggiunge il server $ipsrv dall'interfaccia ${dev:-?} (indirizzo ${src:-?}); rotta: $(head -n 1 <<<"$rotta")"
    IFACE=$dev
    if [ -z "$dev" ]; then motivo_carico="interfaccia del tablet verso il server non ricavata ($rotta)"; return 1; fi
    if [ "$SENZA_CONTROLLO_WIFI" != 1 ] && [[ $dev != wlan* ]]; then
        motivo_carico="l'interfaccia verso il server e' $dev, non wlan*: non sarebbe Wi-Fi"; return 1
    fi
    mkdir -p "$CART/B-carico"
    cont=$CART/B-carico/conteggi.txt
    porta=$(porta_libera)
    python3 -I "$PAGINA_DIR/carico-rete.py" "$porta" "$cont" >"$CART/B-carico/server.log" 2>&1 8>&- &
    CARICO_SERVER_PID=$!
    sleep 1
    if ! kill -0 "$CARICO_SERVER_PID" 2>/dev/null; then motivo_carico="carico-rete.py non e' partito (vedere $CART/B-carico/server.log)"; CARICO_SERVER_PID=""; return 1; fi
    cat >"$CART/carico-rete-flussi.sh" <<EOS
#!/system/bin/sh
# un flusso del carico: scarica da \$1:\$2 in ciclo (nc del toybox, solo rete) fino a \$3 secondi o fino al file .stop
fine=\$((\$(date +%s) + \$3))
while [ "\$(date +%s)" -lt "\$fine" ] && [ ! -e $DISP_TMP/carico-rete.stop ]; do
    t=\$(date +%s)
    timeout 120 nc "\$1" "\$2" </dev/null >/dev/null 2>&1
    [ "\$(date +%s)" != "\$t" ] || sleep 1
done
EOS
    adb_t 30 push "$CART/carico-rete-flussi.sh" "$DISP_TMP/carico-rete-flussi.sh" </dev/null >/dev/null 2>&1 \
        || { motivo_carico="adb push dello script del carico non riuscito"; return 1; }
    CARICO_TABLET=1
    disp "rm -f $DISP_TMP/carico-rete.stop $DISP_TMP/carico-rete.pids; for i in \$(seq 1 $FLUSSI); do nohup sh $DISP_TMP/carico-rete-flussi.sh $ipsrv $porta $((ATTESA_PROVA + 900)) >/dev/null 2>&1 </dev/null & echo \$! >>$DISP_TMP/carico-rete.pids; done" >/dev/null
    say "carico: $FLUSSI flussi lanciati sul tablet verso $ipsrv:$porta (traffico di rete, non adb)"
    for t in $(seq 1 30); do
        if [ -s "$cont" ] && [ "$(awk 'END {print $2 + 0}' "$cont")" -gt 100000 ]; then
            say "carico: il traffico e' partito ($(awk 'END {printf "%.1f", $2 / 1048576}' "$cont") MB gia' spediti dopo $t s, flussi vivi: $(carico_vivo))"
            return 0
        fi
        sleep 1
    done
    motivo_carico="il carico non e' partito: nessun traffico dal tablet verso $ipsrv:$porta in 30 s (flussi vivi sul tablet: $(carico_vivo))"
    return 1
}

# throughput dal file dei conteggi nella finestra [$2, $3] (epoche): stampa "MBS <media>" e righe di descrizione
misura_throughput() { # $1 = conteggi.txt
    python3 -I - "$1" "$2" "$3" <<'PY'
import sys
righe = [tuple(float(v) for v in r.split()) for r in open(sys.argv[1]) if len(r.split()) == 3]
t0, t1 = float(sys.argv[2]), float(sys.argv[3])
sel = [r for r in righe if t0 <= r[0] <= t1]
if len(sel) < 3:
    print("MBS 0"); print("nessun campione del server nella finestra (%d righe)" % len(sel)); sys.exit(0)
durata = sel[-1][0] - sel[0][0]
tot = sel[-1][1] - sel[0][1]
mbs = tot / durata / 1048576 if durata > 0 else 0
delta = sorted((b[1] - a[1]) / max(b[0] - a[0], 1e-3) / 1048576 for a, b in zip(sel, sel[1:]))
fermi = sum(1 for d in delta if d < 0.01)
p10 = delta[int(len(delta) * 0.1)]
print("MBS %.3f" % mbs)
print("server: %.1f MB in %.0f s = %.2f MB/s (%.1f Mbit/s); minimo al secondo %.2f, 10-esimo percentile %.2f MB/s; secondi senza traffico: %d su %d" % (
    tot / 1048576, durata, mbs, mbs * 8.388608, delta[0], p10, fermi, len(delta)))
PY
}

# --- prove A e B (pagina del microfono) ---
esegui_pagina() { # $1 = sigla; esito in ESITO_<sigla> ("SI" o "NO (motivo)"); 0 = SI
    local sigla=$1 out=$CART/$1.out rc=0 ultima
    PAGINA_TABLET_LOG=$CART/pagina PAGINA_TABLET_STAMP=$sigla "$PAGINA" --primo-piano "${OPT_TABLET[@]}" --attesa "${ATTESA_RIPRESA}s" \
        --attesa-prova "${ATTESA_PROVA}s" --sec "$SEC" --varianti "$VARIANTI" --browser "$PKG" "${AUTO[@]}" >"$out" 2>&1 8>&- &
    PAGINA_PID=$!
    segui "$sigla" "$out" || rc=$?
    ultima=$(grep '^PAGINA MICROFONO TABLET:' "$out" | tail -n 1 || true)
    if [ "$ultima" = "PAGINA MICROFONO TABLET: SI" ]; then
        printf -v "ESITO_$sigla" '%s' SI
        return 0
    fi
    printf -v "ESITO_$sigla" '%s' "NO (${ultima:-pagina-microfono-tablet.sh senza esito, uscita $rc})"
    return 1
}

prova_a() {
    fase "Prova A (riferimento, Wi-Fi tranquillo)"
    if esegui_pagina A; then say "Prova A: eseguita"; else say "Prova A: $ESITO_A"; FALLITE+=("A $ESITO_A"); fi
}

prova_b() {
    fase "Prova B (Wi-Fi occupato)"
    local ok_carico=1 t0 t1 rx0 rx1 pl ini fin res mbs
    IFACE=""
    avvia_carico || ok_carico=0
    if [ "$ok_carico" != 1 ]; then
        ESITO_B="NON VALIDA ($motivo_carico)"
        say "Prova B: $ESITO_B"
        FALLITE+=("B $ESITO_B")
        ferma_carico
        return 0
    fi
    rx0=$(rx_tablet "$IFACE" || true)
    t0=$(date +%s)
    esegui_pagina B || true
    t1=$(date +%s)
    rx1=$(rx_tablet "$IFACE" || true)
    local vivi
    vivi=$(carico_vivo)
    say "carico: flussi ancora vivi sul tablet alla fine: $vivi di $FLUSSI"
    # finestra della registrazione: da quando la pagina ha scritto il suo primo rigo a quando ha scritto l'ultimo (altrimenti tutta la prova)
    pl=$CART/pagina/pagina-microfono-tablet-B/pagina.log
    ini=0; fin=0
    if [ -f "$pl" ]; then ini=$(stat -c %W "$pl" 2>/dev/null || echo 0); fin=$(stat -c %Y "$pl" 2>/dev/null || echo 0); fi
    if [ "$ini" -le 0 ] || [ "$fin" -le $((ini + 5)) ]; then ini=$t0; fin=$t1; B_FINESTRA="tutta la prova (finestra della registrazione non ricavata)"
    else B_FINESTRA="finestra della registrazione ($((fin - ini)) s)"; fi
    res=$(misura_throughput "$CART/B-carico/conteggi.txt" "$ini" "$fin")
    mbs=$(sed -n 's/^MBS //p' <<<"$res" | head -n 1)
    B_THROUGHPUT="Throughput B, $B_FINESTRA: $(sed -n '2p' <<<"$res")"
    if [[ $rx0 =~ ^[0-9]+$ && $rx1 =~ ^[0-9]+$ && $t1 -gt $t0 ]]; then
        B_THROUGHPUT+="; lato tablet ($IFACE, tutta la prova di $((t1 - t0)) s): $(awk -v a="$rx0" -v b="$rx1" -v d=$((t1 - t0)) 'BEGIN {printf "%.1f MB ricevuti = %.2f MB/s (%.1f Mbit/s)", (b - a) / 1048576, (b - a) / d / 1048576, (b - a) / d / 131072}')"
    fi
    say "$B_THROUGHPUT"
    ferma_carico
    if ! awk -v m="$mbs" -v s="$CARICO_MIN" 'BEGIN {exit !(m + 0 >= s + 0)}'; then
        ESITO_B="NON VALIDA (carico troppo basso: ${mbs:-0} MB/s, soglia $CARICO_MIN MB/s; pagina: ${ESITO_B})"
        say "Prova B: $ESITO_B"; FALLITE+=("B $ESITO_B"); return 0
    fi
    if [ "$vivi" -lt 1 ]; then
        ESITO_B="NON VALIDA (i flussi sul tablet sono finiti prima della fine; pagina: ${ESITO_B})"
        say "Prova B: $ESITO_B"; FALLITE+=("B $ESITO_B"); return 0
    fi
    if [ "$ESITO_B" = SI ]; then say "Prova B: eseguita con carico valido (${mbs} MB/s)"; else say "Prova B: $ESITO_B"; FALLITE+=("B $ESITO_B"); fi
}

# --- prova C (Online Voice Recorder a mano) ---
RX_AUDIO='\.(mp3|wav|webm|weba|ogg|oga|opus|m4a|aac|flac|3gp|amr|mp4)$'

apri_istruzioni_c() {
    mkdir -p "$CART/C"
    C_PORTA=$(porta_libera)
    python3 -I "$PAGINA_DIR/server.py" "$CART/C" "$C_PORTA" >"$CART/C/server.log" 2>&1 8>&- &
    C_SERVER_PID=$!
    sleep 1
    kill -0 "$C_SERVER_PID" 2>/dev/null || { say "server delle istruzioni non partito (vedere $CART/C/server.log): la prova C prosegue senza pagina"; C_SERVER_PID=""; return 0; }
    adb_t 20 reverse "tcp:$C_PORTA" "tcp:$C_PORTA" </dev/null >"$CART/C/reverse.txt" 2>&1 || say "adb reverse delle istruzioni non riuscito: $(cat "$CART/C/reverse.txt")"
    disp "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null
    disp "am start -W -a android.intent.action.VIEW -d 'http://localhost:$C_PORTA/istruzioni-ovr.html' -p $PKG" >"$CART/C/am-start.txt"
    say "pagina delle istruzioni aperta sul tablet: http://localhost:$C_PORTA/istruzioni-ovr.html ($(tr '\n' ' ' <"$CART/C/am-start.txt" | cut -c1-120))"
    disp "cmd notification post -S bigtext -t 'Prova C' sequenza-rete 'Apri online-voice-recorder.com, registra circa 1 minuto e scarica il file.'" >"$CART/C/notifica.txt" || true
    say "notifica: $(tr '\n' ' ' <"$CART/C/notifica.txt" | cut -c1-120)"
}

chiudi_istruzioni_c() {
    [ -z "$C_SERVER_PID" ] || { kill "$C_SERVER_PID" 2>/dev/null; wait "$C_SERVER_PID" 2>/dev/null || true; C_SERVER_PID=""; }
    if [ -n "$C_PORTA" ] && [ -n "$SERIALE" ]; then adb_t 15 reverse --remove "tcp:$C_PORTA" </dev/null >/dev/null 2>&1 || true; C_PORTA=""; fi
}

prova_c() {
    fase "Prova C (Online Voice Recorder a mano)"
    local sz mt nome fine ora ultimo_cambio sicuri nstab f
    declare -A BASE=() ULT=() STAB=()
    mkdir -p "$CART/C"
    while IFS='|' read -r sz mt nome; do BASE[$nome]="$sz|$mt"; done < <(elenco_remoto)
    say "download gia' presenti prima di C: ${#BASE[@]} file (non contano)"
    apri_istruzioni_c
    say "ORA SUL TABLET: aprire online-voice-recorder.com, registrare circa 1 minuto, fermare e scaricare il file (attesa fino a $(fmt_d "$ATTESA_C"))."
    fine=$(($(date +%s) + ATTESA_C))
    ultimo_cambio=$(date +%s)
    while [ "$(date +%s)" -lt "$fine" ]; do
        dormi 5
        local cambiato=0
        while IFS='|' read -r sz mt nome; do
            [ -n "$nome" ] || continue
            [[ ${nome,,} =~ $RX_AUDIO ]] || continue
            [ "${BASE[$nome]:-}" != "$sz|$mt" ] || continue
            [ "$sz" -gt 20000 ] || continue
            if [ "${ULT[$nome]:-}" = "$sz|$mt" ]; then
                if [ -z "${STAB[$nome]:-}" ]; then say "file audio nuovo e stabile: $nome ($sz byte)"; fi
                STAB[$nome]="$sz|$mt"
            else
                cambiato=1
                STAB[$nome]=""
                ULT[$nome]="$sz|$mt"
            fi
        done < <(elenco_remoto)
        [ "$cambiato" = 0 ] || ultimo_cambio=$(date +%s)
        ora=$(date +%s)
        nstab=0
        for nome in "${!STAB[@]}"; do [ -z "${STAB[$nome]}" ] || nstab=$((nstab + 1)); done
        if [ "$nstab" -gt 0 ] && [ "$nstab" -eq "${#ULT[@]}" ] && [ $((ora - ultimo_cambio)) -ge 30 ]; then break; fi
    done
    nstab=0
    for nome in "${!STAB[@]}"; do [ -z "${STAB[$nome]}" ] || nstab=$((nstab + 1)); done
    if [ "$nstab" -eq 0 ]; then
        ESITO_C="NO (nessun file audio nuovo e stabile nei download entro $(fmt_d "$ATTESA_C"))"
        say "Prova C: $ESITO_C"; FALLITE+=("C $ESITO_C")
        chiudi_istruzioni_c
        return 0
    fi
    sicuri=0
    for nome in "${!STAB[@]}"; do
        [ -n "${STAB[$nome]}" ] || continue
        f=$CART/C/$(basename "$nome")
        if ! adb_t 180 pull "$nome" "$f" </dev/null >/dev/null 2>&1; then say "pull di $nome non riuscito"; continue; fi
        say "file della prova C copiato: $f ($(stat -c %s "$f") byte)"
        { echo "== ffprobe"; ffprobe -v error -show_entries format=duration,bit_rate,format_name:stream=codec_name,sample_rate,channels -of default=nw=1 "$f" 2>&1
          echo "== copie-ovr.py"; timeout 900 python3 -I "$PAGINA_DIR/copie-ovr.py" "$f" 2>&1; } >"$f.copie.txt" || true
        if grep -q '^SINTESI: copie a +4096' "$f.copie.txt"; then
            sicuri=$((sicuri + 1)); C_FILES+=("$f")
            say "analisi di $(basename "$f"): $(grep '^SINTESI: copie a +4096' "$f.copie.txt" | head -n 1 | sed 's/^SINTESI: //')"
        else
            say "analisi di $(basename "$f"): nessuna sintesi (vedere $f.copie.txt)"
        fi
    done
    echo "FINE SERIE C" >>"$CART/C/pagina.log"   # la pagina delle istruzioni diventa verde
    sleep 4
    chiudi_istruzioni_c
    if [ "$sicuri" -ge 1 ]; then
        ESITO_C=SI; say "Prova C: eseguita e analizzata ($sicuri file)"
    else
        ESITO_C="NO (file arrivato ma non analizzabile: vedere C/*.copie.txt)"; say "Prova C: $ESITO_C"; FALLITE+=("C $ESITO_C")
    fi
}

# --- sintesi finale ---
sintesi() {
    local s f n
    say "=== SINTESI SEQUENZA RETE ==="
    for s in A B; do
        local esito_var="ESITO_$s"
        say "Prova $s: ${!esito_var:-non eseguita}"
        if [ -f "$CART/pagina/pagina-microfono-tablet-$s/misure.txt" ]; then
            grep '^SINTESI:' "$CART/pagina/pagina-microfono-tablet-$s/misure.txt" | sed "s/^SINTESI: /   $s SINTESI: /" || true
        fi
        [ "$s" != B ] || [ -z "$B_THROUGHPUT" ] || say "   $B_THROUGHPUT"
    done
    say "Prova C: ${ESITO_C:-non eseguita}"
    for f in "${C_FILES[@]}"; do
        say "   C file: $(basename "$f")"
        grep -E '^(duration|bit_rate|codec_name|format_name)=' "$f.copie.txt" 2>/dev/null | tr '\n' ' ' | sed 's/^/      /; s/$/\n/' || true
        grep '^SINTESI:' "$f.copie.txt" | sed 's/^SINTESI: /   C SINTESI: /' || true
    done
    n=$(grep -c '^\[' "$CART/standby.log" 2>/dev/null || true)
    say "Schermo: ${n:-0} risvegli dopo spegnimento durante la sequenza"
    say "File copiati dal tablet: $(find "$CART/copiato" -type f 2>/dev/null | wc -l) (in $CART/copiato/)"
}

pulizia() { # sempre, anche con segnali o errori
    set +e
    if [ -n "$PAGINA_PID" ]; then
        kill -TERM "$PAGINA_PID" 2>/dev/null
        for _ in $(seq 1 30); do kill -0 "$PAGINA_PID" 2>/dev/null || break; sleep 1; done
        kill -KILL "$PAGINA_PID" 2>/dev/null
        PAGINA_PID=""
    fi
    ferma_carico
    chiudi_istruzioni_c
    ferma_copiatore
    schermo_ripristina
}

chiusura() {
    local rc=$1
    pulizia
    [ -d "$CART" ] && sintesi
    if [ "$finale" = 1 ]; then
        echo "SEQUENZA RETE: SI"
        echo "FINITO OK" >"$STATO"
    else
        [ "$rc" -ne 143 ] || motivo="fermata dall'utente"
        echo "SEQUENZA RETE: NO ($motivo)"
        echo "FALLITO: $motivo" >"$STATO"
    fi
    rm -f "$PIDFILE"
}

lavoratore() {
    exec 8>>"$LUCCHETTO"
    flock -n 8 || { echo "una sequenza e' gia' in corso (vedere --stato)"; exit 1; }
    echo $$ >"$PIDFILE"
    trap 'exit 143' TERM INT
    trap 'chiusura $?' EXIT
    echo "IN CORSO (avvio)" >"$STATO"
    mkdir -p "$CART/pagina"
    say "=== sequenza-rete-tablet.sh: inizio $(date '+%F %T'); dati in $CART ==="
    say "Opzioni: $SEC s per variante, varianti $VARIANTI, browser $PKG, attesa tablet $(fmt_d "$ATTESA"), attesa registrazione $(fmt_d "$ATTESA_PROVA"), attesa C $(fmt_d "$ATTESA_C"), carico $FLUSSI flussi (soglia $CARICO_MIN MB/s)${INDIRIZZO:+, indirizzo $INDIRIZZO}${SERIALE_DATO:+, seriale $SERIALE_DATO}$([ "$AUTOMATICO" = 1 ] && echo ', automatico')"
    motivo="adb non trovato (ne' in AOSP ne' nel PATH; si puo' indicare con ADB=...)"
    [ -n "$ADB" ] && [ -x "$ADB" ] || exit 1
    motivo="manca python3, ffmpeg o ffprobe sul server"
    command -v python3 >/dev/null && command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null || exit 1
    motivo="mancano i file in $PAGINA_DIR o lo script $PAGINA"
    [ -x "$PAGINA" ] && [ -f "$PAGINA_DIR/server.py" ] && [ -f "$PAGINA_DIR/carico-rete.py" ] && [ -f "$PAGINA_DIR/copie-ovr.py" ] && [ -f "$PAGINA_DIR/istruzioni-ovr.html" ] || exit 1
    motivo="server adb non partito"
    adb 20 start-server >/dev/null 2>&1 || exit 1
    [ "$AUTOMATICO" = 1 ] && AUTO=(--automatico)

    # 1. attesa del tablet: la scansione e' quella di pagina-microfono-tablet.sh
    fase "Attesa del tablet"
    local primo=() rc=0 riga
    [ -z "$INDIRIZZO" ] || primo+=(--indirizzo "$INDIRIZZO")
    [ -z "$SERIALE_DATO" ] || primo+=(--seriale "$SERIALE_DATO")
    PAGINA_TABLET_LOG=$CART/pagina PAGINA_TABLET_STAMP=attesa "$PAGINA" --primo-piano --solo-attesa "${primo[@]}" --attesa "${ATTESA}s" --browser "$PKG" \
        >"$CART/attesa.out" 2>&1 8>&- &
    PAGINA_PID=$!
    segui attesa "$CART/attesa.out" || rc=$?
    motivo="tablet non comparso entro $(fmt_d "$ATTESA") (o non pronto)"
    riga=$(grep -E 'TABLET PRONTO: ' "$CART/attesa.out" | tail -n 1 || true)
    [ -n "$riga" ] || exit 1
    SERIALE=${riga##*TABLET PRONTO: }
    if [[ $SERIALE =~ ^[0-9.]+:[0-9]+$ ]]; then IP_TABLET=${SERIALE%:*}; fi
    if [ -n "$SERIALE_DATO" ]; then OPT_TABLET=(--seriale "$SERIALE_DATO")
    elif [[ $SERIALE == *:* ]]; then OPT_TABLET=(--indirizzo "$SERIALE")
    else OPT_TABLET=(--seriale "$SERIALE"); fi
    say "Tablet pronto: $SERIALE (indirizzo ${IP_TABLET:-n/d}); modello: $(disp getprop ro.product.model)"

    # 2-3. schermo sempre acceso e copiatore
    motivo="errore imprevisto"
    schermo_acceso
    avvia_copiatore

    # 4-6. le tre prove
    prova_a
    prova_b
    prova_c

    # 7. fine: la pulizia (schermo, copiatore, carico) la fa chiusura
    motivo="errore imprevisto"
    if [ ${#FALLITE[@]} -eq 0 ]; then finale=1; exit 0; fi
    motivo="$(IFS='; '; echo "${FALLITE[*]}")"
    exit 1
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
! in_corso "$LUCCHETTO" || fallisci "una sequenza e' gia' in corso (vedere: sequenza-rete-tablet.sh --stato; per fermarla: --ferma)"

REG=$LOG/$NOME-$STAMP.log
echo "IN CORSO (avvio)" >"$STATO"
if [ "$PRIMO_PIANO" = 1 ]; then
    SEQUENZA_RETE_STAMP=$STAMP bash "$SELF" --interno "$@" 2>&1 | tee -a "$REG"
    exit "${PIPESTATUS[0]}"
fi
SEQUENZA_RETE_STAMP=$STAMP setsid nohup bash "$SELF" --interno "$@" >>"$REG" 2>&1 </dev/null 8>&- &
echo "Sequenza avviata in background (pid $!)."
echo "Registro: $REG"
echo "Cartella dei dati: $CART"
echo "Controllo: $SELF --stato    Arresto: $SELF --ferma"
