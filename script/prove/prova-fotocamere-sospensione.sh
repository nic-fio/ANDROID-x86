#!/usr/bin/env bash
# Prova ripetibile "fotocamere dopo la sospensione" (binario 5-G), SUL TABLET (l'IPU6 non esiste in QEMU). Da lanciare sul server come
# nicfio, senza sudo; si stacca in background. Ultima riga del registro: "FOTOCAMERE SOSPENSIONE: SI" oppure
# "FOTOCAMERE SOSPENSIONE: NO (<motivo>)".
#
# Difetto (5-F): dopo ogni sospensione S3 le fotocamere non funzionano piu' fino al riavvio ("Failed to get runtime PM" nel risveglio di
# ipu6, poi "isys port open ready failed 0" / "Device close failure: -16" a ogni cattura). La correzione e' kernel/patch/fotocamere/0010.
#
# Metodo, via adb in rete (Wi-Fi: durante la S3 il collegamento cade e si riprende da solo):
#  0. adb connect, shell root (adb root se serve), controlli: cam presente, le due fotocamere elencate da "cam -l", /sys/power/mem_sleep
#     offre "deep" (S3: e' quella che rompe l'IPU6), /sys/class/rtc/rtc0/wakealarm presente se il risveglio e' "rtc";
#  1. scatto di base (prima di ogni sospensione): frontale 1280x960 e posteriore 3272x2448, FOTOGRAMMI fotogrammi ciascuna con
#     "cam -c ID -C<N> -s width=W,height=H -F<cartella>/f-#.ppm" (come in 5-F). Se fallisce, la prova non ha senso: NO;
#  2. N cicli (predefinito 5), ognuno:
#     a. segnaposto "5G-MARK" in /dev/kmsg, lettura di /sys/power/suspend_stats/success e delle righe "PM: suspend exit" del dmesg;
#     b. sospensione S3 forzata: "deep" in /sys/power/mem_sleep, poi, in un processo staccato (adb cade subito dopo), un secondo di attesa e
#        "echo mem > /sys/power/state". Risveglio: --risveglio rtc (predefinito) imposta prima /sys/class/rtc/rtc0/wakealarm a +SEC;
#        --risveglio tasto stampa nel registro "PREMERE IL TASTO DI ACCENSIONE" e aspetta l'utente (il tablet non si sveglia da adb);
#     c. attesa del ritorno di adb (adb connect a ripetizione, massimo --attesa-risveglio secondi);
#     d. controlli: la sospensione e' avvenuta davvero (suspend_stats/success cresciuto, fail no, una riga "PM: suspend exit" nuova);
#        nel dmesg dopo il segnaposto: nessun "Failed to get runtime PM", nessun "FW authentication failed", nessun "CSE boot_load" o
#        "CSE auth" fallito (le righe "Sending BOOT_LOAD/AUTHENTICATE_RUN to CSE" e "IPU6 in ... mode" si registrano come informazione:
#        se il CSE tiene il firmware autenticato non ci sono);
#     e. dopo --pausa secondi, nuovo scatto delle due fotocamere come al punto 1, e nel dmesg dopo lo scatto: nessun "isys port open ready
#        failed", nessun "Device close failure", nessun "Transfer FIFO overflow".
#     Uno scatto e' buono se: cam esce con 0, nel registro di cam non c'e' ERROR, ci sono almeno FOTOGRAMMI file, ognuno di dimensione
#     uguale agli altri e non inferiore a larghezza*altezza byte (i fotogrammi vuoti del difetto "FIFO overflow" sono di 0 byte).
#  3. Fine: copia sul server dei registri di cam e del dmesg (cartella del registro); ultima riga SI solo se base e tutti i cicli sono buoni.
# Non installa niente sul tablet (solo file temporanei in /data/local/tmp/5G, tolti alla fine) e non tocca le impostazioni.
# Casi negativi (la prova deve saper dire NO): --simula nessuna-sospensione (salta lo "echo mem": la prova deve dire NO perche' la S3 non c'e'
# stata), --simula errore-nel-dmesg (scrive "Failed to get runtime PM" in /dev/kmsg dopo il risveglio: deve dire NO).
# Prima di lanciarla: batteria carica o alimentatore; il tablet resta in S3 per --secondi-sospensione secondi a ciclo (predefinito 30).
# NON e' stata eseguita al momento della scrittura (il tablet era spento): provarla con N=1 prima di un giro lungo.
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_FOTOCAMERE_SOSP_LOG:-$LAVORO/log}
NOME=prova-fotocamere-sospensione
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
ADB=${PROVA_FOTOCAMERE_SOSP_ADB:-$LAVORO/aosp/out/host/linux-x86/bin/adb}
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
PORTA_TABLET=5555
INDIRIZZO=
SERIALE_DATO=
N=5
FOTOGRAMMI=5
RISVEGLIO=rtc
SEC_SOSP=30
PAUSA=5
ATTESA_RIS=180
FRONTALE='\_SB_.PC00.LNK1'
POSTERIORE='\_SB_.PC00.LNK0'
RIS_FRONTALE=1280x960
RIS_POSTERIORE=3272x2448
SIMULA=
D_GUEST=/data/local/tmp/5G

usage() {
    cat <<'EOS'
uso: prova-fotocamere-sospensione.sh --indirizzo IP[:PORTA] [N] [opzioni]
     prova-fotocamere-sospensione.sh --seriale SERIALE [N] [opzioni]
     prova-fotocamere-sospensione.sh --stato
     prova-fotocamere-sospensione.sh --help

Prova sul tablet vero: scatto di base con cam, poi N cicli (predefinito 5) di sospensione S3 forzata, risveglio e nuovo scatto delle due
fotocamere (frontale e posteriore). Vedere l'intestazione dello script per il metodo. Si stacca in background.
  N                        numero di cicli (1-50, predefinito 5)
  --indirizzo IP[:PORTA]   tablet in rete, con "adb connect" (porta predefinita 5555); cade e si riprende a ogni sospensione
  --seriale SERIALE        dispositivo gia' collegato per adb (se il collegamento torna dopo il risveglio con lo stesso nome)
  --risveglio rtc|tasto    rtc (predefinito): allarme dell'orologio hardware, il tablet si sveglia da solo; tasto: lo si sveglia a mano
                           col tasto di accensione (la prova aspetta, vedere --attesa-risveglio)
  --secondi-sospensione S  durata della S3 con l'allarme RTC (predefinito 30)
  --pausa S                secondi fra il risveglio (adb tornato) e lo scatto (predefinito 5)
  --attesa-risveglio S     secondi massimi di attesa del ritorno di adb (predefinito 180; con "tasto" alzarlo se serve)
  --fotogrammi K           fotogrammi per scatto (predefinito 5)
  --frontale ID            id libcamera della frontale (predefinito \_SB_.PC00.LNK1), --ris-frontale LxA (1280x960)
  --posteriore ID          id libcamera della posteriore (predefinito \_SB_.PC00.LNK0), --ris-posteriore LxA (3272x2448)
  --simula CASO            caso negativo, la prova deve dare NO: nessuna-sospensione | errore-nel-dmesg
  --stato                  stampa lo stato dell'ultima esecuzione e le ultime righe del registro
Registro: /media/CHUWI-ANDROID/log/prova-fotocamere-sospensione-<AAAA-MM-GG-HHMMSS>.log, tracce nella cartella omonima.
Stato (una riga): IN CORSO | FINITO OK | FALLITO: <motivo>
Ultima riga del registro: FOTOCAMERE SOSPENSIONE: SI | FOTOCAMERE SOSPENSIONE: NO (<motivo>)
Codice d'uscita del lavoratore (con --interno): 0 = SI, 1 = NO.
EOS
}

errore_uso() {
    echo "prova-fotocamere-sospensione.sh: $1" >&2
    echo "provare: prova-fotocamere-sospensione.sh --help" >&2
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
        --registro | --indirizzo | --seriale | --risveglio | --secondi-sospensione | --pausa | --attesa-risveglio | --fotogrammi | \
            --frontale | --posteriore | --ris-frontale | --ris-posteriore | --simula)
            [ $# -ge 2 ] || errore_uso "manca il valore di $1"
            case $1 in
                --registro) REGISTRO=$2 ;;
                --indirizzo) INDIRIZZO=$2; [[ $INDIRIZZO == *:* ]] || INDIRIZZO=$INDIRIZZO:$PORTA_TABLET ;;
                --seriale) SERIALE_DATO=$2 ;;
                --risveglio) RISVEGLIO=$2 ;;
                --secondi-sospensione) SEC_SOSP=$2 ;;
                --pausa) PAUSA=$2 ;;
                --attesa-risveglio) ATTESA_RIS=$2 ;;
                --fotogrammi) FOTOGRAMMI=$2 ;;
                --frontale) FRONTALE=$2 ;;
                --posteriore) POSTERIORE=$2 ;;
                --ris-frontale) RIS_FRONTALE=$2 ;;
                --ris-posteriore) RIS_POSTERIORE=$2 ;;
                --simula) SIMULA=$2 ;;
            esac
            shift 2 ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [[ "$1" =~ ^[0-9]+$ ]] || errore_uso "numero di cicli non valido: $1"; N=$1; shift ;;
    esac
done
[ "$N" -ge 1 ] && [ "$N" -le 50 ] || errore_uso "il numero di cicli va da 1 a 50"
for v in SEC_SOSP PAUSA ATTESA_RIS FOTOGRAMMI; do
    [[ "${!v}" =~ ^[0-9]+$ ]] || errore_uso "valore non numerico: $v=${!v}"
done
[ "$FOTOGRAMMI" -ge 1 ] || errore_uso "--fotogrammi: almeno 1"
[ "$SEC_SOSP" -ge 10 ] || errore_uso "--secondi-sospensione: almeno 10 (la S3 impiega qualche secondo a entrare)"
for v in RIS_FRONTALE RIS_POSTERIORE; do
    [[ "${!v}" =~ ^[0-9]+x[0-9]+$ ]] || errore_uso "risoluzione non valida ($v): atteso LxA, per esempio 1280x960"
done
case "$RISVEGLIO" in rtc | tasto) ;; *) errore_uso "--risveglio: atteso rtc o tasto" ;; esac
case "$SIMULA" in "" | nessuna-sospensione | errore-nel-dmesg) ;; *) errore_uso "--simula: caso sconosciuto: $SIMULA" ;; esac
[ -n "$INDIRIZZO$SERIALE_DATO" ] || errore_uso "serve --indirizzo oppure --seriale"
[ -z "$SERIALE_DATO" ] || [ -z "$INDIRIZZO" ] || errore_uso "--seriale e --indirizzo si escludono a vicenda"
[ -n "$ADB" ] || errore_uso "adb non trovato"
SERIALE=${INDIRIZZO:-$SERIALE_DATO}

if [ "$INTERNO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso; then echo "prova-fotocamere-sospensione.sh: una prova e' gia' in corso (--stato)" >&2; exit 1; fi
    REGISTRO=$LOG/$NOME-$(date +%F-%H%M%S).log
    echo "IN CORSO" >"$STATO"
    extra=()
    if [ -n "$INDIRIZZO" ]; then extra+=(--indirizzo "$INDIRIZZO"); else extra+=(--seriale "$SERIALE_DATO"); fi
    [ -z "$SIMULA" ] || extra+=(--simula "$SIMULA")
    setsid nohup bash "$SELF" --interno --registro "$REGISTRO" "$N" --risveglio "$RISVEGLIO" --secondi-sospensione "$SEC_SOSP" \
        --pausa "$PAUSA" --attesa-risveglio "$ATTESA_RIS" --fotogrammi "$FOTOGRAMMI" --frontale "$FRONTALE" --posteriore "$POSTERIORE" \
        --ris-frontale "$RIS_FRONTALE" --ris-posteriore "$RIS_POSTERIORE" "${extra[@]}" >>"$REGISTRO" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!). Registro: $REGISTRO"
    echo "Controllo: $SELF --stato"
    exit 0
fi

# ------------------------------------------------------------------ lavoratore
exec 8>>"$LUCCHETTO"
flock -n 8 || { echo "un'altra prova e' in corso"; exit 1; }
D=${REGISTRO%.log}
mkdir -p "$D"
PROBLEMI=()
NOTE=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
nota() { NOTE+=("$1"); echo "NOTA: $1"; }
adbc() { "$ADB" -s "$SERIALE" "$@"; }
# Comando nella shell del tablet (root); mai fa fallire lo script se il collegamento cade: il codice d'uscita va controllato da chi chiama.
sh() { timeout "${SH_TIMEOUT:-90}" "$ADB" -s "$SERIALE" shell "$@" 2>&1 | tr -d '\r'; return "${PIPESTATUS[0]}"; }

finale() { # $1 = SI | NO (motivo)
    local esito=$1
    echo "======================================================"
    if [ ${#NOTE[@]} -gt 0 ]; then printf 'NOTA: %s\n' "${NOTE[@]}"; fi
    if [ ${#PROBLEMI[@]} -gt 0 ]; then printf 'PROBLEMA: %s\n' "${PROBLEMI[@]}"; fi
    # pulizia: file temporanei sul tablet (se raggiungibile)
    sh "rm -rf $D_GUEST" >/dev/null 2>&1 || true
    if [ "$esito" = SI ]; then echo "FINITO OK" >"$STATO"; else echo "FALLITO: $esito" >"$STATO"; fi
    if [ "$esito" = SI ]; then echo "FOTOCAMERE SOSPENSIONE: SI"; exit 0; fi
    echo "FOTOCAMERE SOSPENSIONE: NO ($esito)"
    exit 1
}
# con set -E la trappola vale anche nei sottoprocessi $(...): li ignora, altrimenti il sottoprocesso chiuderebbe la prova mentre il principale va avanti
trap '[ "$BASHPID" != "$$" ] || { echo "interrotta"; finale "interrotta o errore dello script (riga $LINENO)"; }' ERR
trap 'finale "interrotta (segnale)"' INT TERM

collega() { # una volta: connessione e attesa che la shell risponda; 0 = ok
    case $SERIALE in *:*) "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true ;; esac
    [ "$(SH_TIMEOUT=8 sh 'echo ok' | tail -n 1)" = ok ]
}

attendi_adb() { # $1 = secondi massimi; 0 = tornato
    local t=0
    while [ "$t" -lt "$1" ]; do
        if collega; then echo "adb tornato dopo ${t}s"; return 0; fi
        sleep 3; t=$((t + 3))
    done
    return 1
}

# ---- 0. collegamento e controlli
echo "== 0. collegamento a $SERIALE ($(date '+%F %T'))"
attendi_adb 60 || finale "adb non raggiunge il tablet ($SERIALE)"
if [ "$(sh 'id -u' | tail -n 1)" != 0 ]; then
    echo "shell non root: provo adb root"
    "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    sleep 3
    attendi_adb 60 || finale "adb non torna dopo adb root"
    [ "$(sh 'id -u' | tail -n 1)" = 0 ] || finale "serve la shell root (adb root non riuscito)"
fi
{
    echo "data: $(date '+%F %T')"
    echo "kernel: $(sh 'uname -a')"
    echo "mem_sleep: $(sh 'cat /sys/power/mem_sleep')"
    echo "uptime: $(sh 'cat /proc/uptime')"
    echo "batteria: $(sh "dumpsys battery | grep -E 'powered|level|status' | tr -s ' ' | tr '\n' ';'")"
    echo "moduli ipu6: $(sh "lsmod | grep -E 'ipu6|gc5035|gc8034' | tr -s ' ' | tr '\n' ';'")"
} >"$D/tablet.txt" 2>&1
cat "$D/tablet.txt"
sh 'command -v cam' | tail -n 1 | grep -q cam || finale "manca lo strumento cam sul tablet"
sh 'cat /sys/power/mem_sleep' | grep -qw deep || finale "il tablet non offre la S3 (deep non e' in /sys/power/mem_sleep)"
sh 'ls /sys/power/suspend_stats/success' | grep -q success || finale "manca /sys/power/suspend_stats"
if [ "$RISVEGLIO" = rtc ]; then
    sh 'ls /sys/class/rtc/rtc0/wakealarm' | grep -q wakealarm || finale "manca /sys/class/rtc/rtc0/wakealarm (provare --risveglio tasto)"
fi
sh "rm -rf $D_GUEST; mkdir -p $D_GUEST" >/dev/null
sh 'cam -l 2>&1' >"$D/cam-lista.txt" || true
grep -qF "$FRONTALE" "$D/cam-lista.txt" || finale "cam -l non elenca la frontale $FRONTALE (vedere $D/cam-lista.txt)"
grep -qF "$POSTERIORE" "$D/cam-lista.txt" || finale "cam -l non elenca la posteriore $POSTERIORE (vedere $D/cam-lista.txt)"

# ---- scatto
# $1 = etichetta, $2 = id libcamera, $3 = LxA. Scrive $D/cam-<etichetta>.log e $D/dmesg-<etichetta>.txt; 0 = scatto buono.
scatta() {
    local tag=$1 id=$2 ris=$3 w h out rc nfile minimo max sz bad ok=0
    w=${ris%x*}; h=${ris#*x}
    out=$D_GUEST/out-$tag
    sh "echo '5G-MARK scatto $tag' > /dev/kmsg" >/dev/null 2>&1 || true
    sh "rm -rf $out; mkdir -p $out" >/dev/null
    SH_TIMEOUT=120 sh "timeout 60 env LIBCAMERA_LOG_LEVELS=*:INFO cam -c '$id' -C$FOTOGRAMMI -s width=$w,height=$h -F$out/f-#.ppm; echo CODICE=\$?" \
        >"$D/cam-$tag.log" 2>&1 || true
    rc=$(grep -o 'CODICE=[0-9]*' "$D/cam-$tag.log" | tail -n 1 | cut -d= -f2)
    sh "dmesg | sed -n '/5G-MARK scatto $tag/,\$p'" >"$D/dmesg-$tag.txt" 2>&1 || true
    # file e dimensioni, nel tablet: "<byte> <nome>" per ogni file
    sh "cd $out 2>/dev/null && for f in *; do [ -f \"\$f\" ] && echo \$(wc -c < \"\$f\") \$f; done" >"$D/file-$tag.txt" 2>&1 || true
    nfile=$(grep -cE '^[0-9]+ ' "$D/file-$tag.txt" || true)
    minimo=$((w * h))
    bad=""
    [ "${rc:-x}" = 0 ] || bad="cam uscito con codice ${rc:-?} (timeout o errore)"
    if [ -z "$bad" ] && grep -qE '(^|[^A-Za-z])ERROR([^A-Za-z]|$)' "$D/cam-$tag.log"; then bad="ERROR nel registro di cam"; fi
    if [ -z "$bad" ] && [ "${nfile:-0}" -lt "$FOTOGRAMMI" ]; then bad="solo ${nfile:-0} file su $FOTOGRAMMI"; fi
    if [ -z "$bad" ]; then
        max=$(awk '{ if ($1 > m) m = $1 } END { print m + 0 }' "$D/file-$tag.txt")
        while read -r sz _; do
            [[ "$sz" =~ ^[0-9]+$ ]] || continue
            if [ "$sz" -lt "$minimo" ] || [ "$sz" -ne "$max" ]; then bad="fotogramma di $sz byte (atteso $max, almeno $minimo)"; break; fi
        done <"$D/file-$tag.txt"
    fi
    if [ -z "$bad" ] && grep -qE 'isys port open ready failed|Device close failure|Transfer FIFO overflow' "$D/dmesg-$tag.txt"; then
        bad="errori ipu6 nel dmesg ($(grep -oE 'isys port open ready failed|Device close failure[^ ]*|Transfer FIFO overflow' "$D/dmesg-$tag.txt" | sort | uniq -c | tr -s ' ' | tr '\n' ';'))"
    fi
    if [ -z "$bad" ]; then
        echo "  scatto $tag: OK ($nfile file da $max byte)"
        ok=1
    else
        echo "  scatto $tag: KO ($bad)"
        tail -n 4 "$D/cam-$tag.log" | sed 's/^/    cam: /'
        ok=0
    fi
    [ "$ok" -eq 1 ]
}

scatta_entrambe() { # $1 = prefisso etichetta; 0 = entrambe buone
    local r=0
    scatta "$1-frontale" "$FRONTALE" "$RIS_FRONTALE" || r=1
    scatta "$1-posteriore" "$POSTERIORE" "$RIS_POSTERIORE" || r=1
    return $r
}

# ---- 1. scatto di base
echo "== 1. scatto di base ($(date '+%F %T'))"
scatta_entrambe base || finale "scatto di base fallito prima di ogni sospensione: la prova non ha senso (vedere $D)"

# ---- 2. cicli
fallimenti=0
for i in $(seq 1 "$N"); do
    echo "== 2.$i ciclo $i di $N ($(date '+%F %T'))"
    successo0=$(sh 'cat /sys/power/suspend_stats/success' | tail -n 1)
    fail0=$(sh 'cat /sys/power/suspend_stats/fail' | tail -n 1)
    [[ "$successo0" =~ ^[0-9]+$ ]] && [[ "$fail0" =~ ^[0-9]+$ ]] || { problema "ciclo $i: suspend_stats illeggibile ($successo0/$fail0)"; fallimenti=$((fallimenti + 1)); continue; }
    uscite0=$(sh 'dmesg | grep -c "PM: suspend exit" || true' | tail -n 1)
    sh "echo '5G-MARK ciclo $i prima della sospensione' > /dev/kmsg" >/dev/null 2>&1 || true
    sh 'echo deep > /sys/power/mem_sleep' >/dev/null 2>&1 || true
    if [ "$SIMULA" = nessuna-sospensione ]; then
        sh "echo 'simulato: nessuna sospensione' > /dev/kmsg" >/dev/null 2>&1 || true
        sleep 5
    else
        if [ "$RISVEGLIO" = rtc ]; then
            sh "echo 0 > /sys/class/rtc/rtc0/wakealarm; echo +$SEC_SOSP > /sys/class/rtc/rtc0/wakealarm; cat /sys/class/rtc/rtc0/wakealarm" \
                >"$D/rtc-$i.txt" 2>&1 || true
            grep -qE '^[0-9]+$' "$D/rtc-$i.txt" || { problema "ciclo $i: allarme RTC non impostato ($(tail -n 1 "$D/rtc-$i.txt"))"; fallimenti=$((fallimenti + 1)); continue; }
        else
            echo "PREMERE IL TASTO DI ACCENSIONE del tablet quando e' sospeso (massimo ${ATTESA_RIS}s)"
        fi
        # processo staccato nel tablet: adb cade durante la S3, la shell non deve restare ad aspettare
        sh "nohup sh -c 'sleep 2; echo mem > /sys/power/state' >/dev/null 2>&1 &" >/dev/null 2>&1 || true
        # il collegamento deve prima CADERE (altrimenti la sospensione non e' partita), poi tornare
        sleep 8
    fi
    if ! attendi_adb "$ATTESA_RIS"; then
        problema "ciclo $i: adb non e' tornato entro ${ATTESA_RIS}s dopo la sospensione"
        finale "adb non torna dopo la sospensione del ciclo $i"
    fi
    sleep "$PAUSA"
    ok_ciclo=1
    # d. la sospensione e' avvenuta davvero?
    successo1=$(sh 'cat /sys/power/suspend_stats/success' | tail -n 1)
    fail1=$(sh 'cat /sys/power/suspend_stats/fail' | tail -n 1)
    uscite1=$(sh 'dmesg | grep -c "PM: suspend exit" || true' | tail -n 1)
    echo "  suspend_stats: success $successo0 -> $successo1, fail $fail0 -> $fail1; suspend exit nel dmesg $uscite0 -> $uscite1"
    if ! [[ "$successo1" =~ ^[0-9]+$ ]] || [ "$successo1" -le "$successo0" ]; then
        problema "ciclo $i: la sospensione non e' avvenuta (suspend_stats/success non e' cresciuto)"; ok_ciclo=0
    fi
    if [[ "$fail1" =~ ^[0-9]+$ ]] && [ "$fail1" -gt "$fail0" ]; then problema "ciclo $i: suspend_stats/fail e' cresciuto"; ok_ciclo=0; fi
    if ! [[ "$uscite1" =~ ^[0-9]+$ ]] || [ "$uscite1" -le "$uscite0" ]; then
        problema "ciclo $i: nessuna riga \"PM: suspend exit\" nuova nel dmesg"; ok_ciclo=0
    fi
    if [ "$SIMULA" = errore-nel-dmesg ]; then sh "echo 'ipu6 simulato: Failed to get runtime PM' > /dev/kmsg" >/dev/null 2>&1 || true; fi
    sh "dmesg | sed -n '/5G-MARK ciclo $i prima della sospensione/,\$p'" >"$D/dmesg-ciclo-$i.txt" 2>&1 || true
    grep -E 'IPU6 in|Sending BOOT_LOAD|Sending AUTHENTICATE_RUN|FW authentication|CSE (boot_load|auth)|Failed to get runtime PM|Failed to set MMU|Change power status timeout' \
        "$D/dmesg-ciclo-$i.txt" | sed 's/^/    dmesg: /' | head -n 12
    if grep -qE 'Failed to get runtime PM|FW authentication failed|CSE boot_load (failed|timeout)|CSE auth(enticate)? (failed|timeout)|Failed to set MMU hardware|Change power status timeout' "$D/dmesg-ciclo-$i.txt"; then
        problema "ciclo $i: errore di ipu6 nel risveglio ($(grep -oE 'Failed to get runtime PM|FW authentication failed[^ ]*|CSE [a-z_]+ (failed|timeout)|Failed to set MMU hardware|Change power status timeout' "$D/dmesg-ciclo-$i.txt" | sort -u | tr '\n' ';'))"
        ok_ciclo=0
    fi
    # e. scatto dopo il risveglio
    scatta_entrambe "ciclo$i" || { problema "ciclo $i: scatto dopo la sospensione fallito (vedere $D/cam-ciclo$i-*.log)"; ok_ciclo=0; }
    if [ "$ok_ciclo" -eq 1 ]; then echo "  ciclo $i: OK"; else echo "  ciclo $i: KO"; fallimenti=$((fallimenti + 1)); fi
done

# ---- 3. raccolta e verdetto
sh 'dmesg' >"$D/dmesg-completo.txt" 2>&1 || true
echo "== 3. raccolta: $D ($(date '+%F %T'))"
if [ "$fallimenti" -gt 0 ]; then
    finale "$fallimenti cicli su $N falliti (le fotocamere o la sospensione non vanno: vedere il registro e $D)"
fi
finale SI
