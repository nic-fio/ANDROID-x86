#!/usr/bin/env bash
# Compila AOSP sul server di compilazione, passando dalla coda delle build.
# Da lanciare sul server come utente nicfio. Si stacca in background e ritorna subito.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
NOME=compila
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
LAVORI_PREDEFINITI=8
# Cartella di uscita: la variabile OUT_DIR di AOSP (relativa a aosp/ o assoluta), predefinita out.
# Passa cosi' com'e' a envsetup/lunch/m (l'ambiente si eredita); qui serve solo per misurarne lo spazio.
USCITA=${OUT_DIR:-out}
case $USCITA in /*) ;; *) USCITA=$AOSP/$USCITA ;; esac
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")

usage() {
    cat <<'EOF'
uso: compila.sh <bersaglio> [lavori]
     compila.sh --elenco
     compila.sh --stato
     compila.sh --help

Si puo' lanciare da qualunque cartella: lavora sempre dentro i sorgenti (cd in /media/CHUWI-ANDROID/aosp).
Compila AOSP in /media/CHUWI-ANDROID/aosp con: source build/envsetup.sh, lunch <bersaglio>,
m -j<lavori>. Passa da coda-build.sh (una sola compilazione alla volta sul server: se
ce n'è un'altra in corso aspetta in fila). Si stacca in background e ritorna subito.

  <bersaglio>  stringa per lunch, passata così com'è; nelle versioni recenti di AOSP ha tre
               parti: prodotto-rilascio-variante. Nessun valore predefinito (vedere --elenco).
  [lavori]     numero di lavori paralleli (predefinito: 8, per non esaurire la memoria)
  --elenco     stampa i bersagli disponibili (dopo source build/envsetup.sh), senza compilare
  --stato      stampa lo stato attuale e le ultime righe del registro
  -h, --help   mostra questo aiuto

Alla fine il registro riporta tempo totale (compresa l'attesa in coda), spazio di out/ e
picco di memoria del sistema intero (campionato ogni 10 secondi da /proc/meminfo).
Variabile OUT_DIR (come in AOSP, relativa a aosp/ o assoluta; predefinita out): cartella di uscita
della build, per compilare in una cartella separata senza toccare out/ (es. OUT_DIR=out-zero
compila.sh <bersaglio> 8). I prodotti stanno allora in aosp/<OUT_DIR>/target/product/<nome>.
Registro: /media/CHUWI-ANDROID/log/compila-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/compila.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "compila.sh: $1" >&2
    echo "provare: compila.sh --help" >&2
    exit 2
}

sorgenti_presenti() {
    [ -f "$AOSP/build/envsetup.sh" ]
}

errore_sorgenti() {
    echo "compila.sh: sorgenti AOSP assenti in $AOSP (manca build/envsetup.sh): lanciare prima scarica.sh" >&2
    exit 1
}

in_corso() {
    ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null
}

mostra_stato() {
    if [ -f "$STATO" ]; then
        echo "Stato: $(cat "$STATO")"
    else
        echo "Stato: nessuna compilazione registrata"
    fi
    if [ -d "$LOG" ] && in_corso; then
        echo "Processo: in esecuzione"
    else
        echo "Processo: non in esecuzione"
    fi
    if [ -f "$LOG/build.lock.info" ]; then
        echo "Lucchetto di build tenuto da: $(cat "$LOG/build.lock.info")"
    fi
    local ultimo
    ultimo=$(ls -1 "$LOG"/$NOME-*.log 2>/dev/null | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

elenco() {
    sorgenti_presenti || errore_sorgenti
    cd "$AOSP"
    # Shell nuova e senza "set -eu": envsetup.sh non è scritto per lavorare con quelle opzioni.
    bash -c '
        source build/envsetup.sh >/dev/null 2>&1
        if declare -F print_lunch_menu >/dev/null; then
            print_lunch_menu
        else
            lunch
        fi
    ' </dev/null || true
    echo
    echo "Formato del bersaglio da passare a compila.sh: prodotto-rilascio-variante"
}

# Campiona ogni 10 s la memoria del sistema e tiene il picco in un file ("RAM_kB swap_kB").
campiona_memoria() {
    local file=$1 t a st sf usata swap picco_r=0 picco_s=0
    while :; do
        read -r t a st sf < <(awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} /^SwapTotal:/{s=$2} /^SwapFree:/{f=$2} END{print t, a, s, f}' /proc/meminfo)
        usata=$((t - a))
        swap=$((st - sf))
        [ "$usata" -le "$picco_r" ] || picco_r=$usata
        [ "$swap" -le "$picco_s" ] || picco_s=$swap
        echo "$picco_r $picco_s" >"$file"
        sleep 10
    done
}

# --- Lavoratore (parte staccato in background) ---
lavoratore() {
    local bersaglio=$1 lavori=$2 inizio=$SECONDS
    campionatore=0 # globale, come passo: li legge anche il trap di uscita
    passo="errore imprevisto"
    riga_err=""
    finale=0
    memfile=$(mktemp "$LOG/compila-mem.XXXXXX")
    trap 'riga_err=" (riga $LINENO)"' ERR
    rc=0 # dichiarata qui perché la legge il trap di uscita
    trap 'rc=$?
          [ "$campionatore" -eq 0 ] || kill "$campionatore" 2>/dev/null || true
          rm -f "$memfile"
          if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
              echo "FALLITO: ${passo}${riga_err}" >"$STATO"
              echo "[$(date +%T)] FALLITO: ${passo}${riga_err}"
          fi' EXIT

    echo "=== compila.sh: bersaglio $bersaglio, lavori $lavori, inizio $(date '+%F %T') ==="
    campiona_memoria "$memfile" 8>&- & # senza il lucchetto: non deve tenerlo dopo la fine
    campionatore=$!

    passo="compilazione non riuscita"
    local esito=0
    "$DIR/coda-build.sh" "compila-$bersaglio" -- bash -c '
        cd "$1" || exit 1
        source build/envsetup.sh || exit 1
        lunch "$2" || exit 1
        m -j"$3"
    ' _ "$AOSP" "$bersaglio" "$lavori" 8>&- </dev/null 2>&1 || esito=$?

    kill "$campionatore" 2>/dev/null || true
    campionatore=0
    local durata=$((SECONDS - inizio)) picco="" ram swap
    echo "=== FINE ==="
    printf 'Tempo totale (compresa l'\''attesa in coda): %dh %02dm %02ds\n' \
        $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    if [ -d "$USCITA" ]; then
        echo "Spazio occupato da ${USCITA#"$AOSP"/}/: $(du -sh "$USCITA" | cut -f1)"
    else
        echo "Spazio occupato da ${USCITA#"$AOSP"/}/: cartella non presente"
    fi
    if read -r ram swap <"$memfile" 2>/dev/null; then
        picco="RAM usata $((ram / 1024)) MiB, swap usata $((swap / 1024)) MiB (sistema intero)"
    else
        picco="non misurato (compilazione troppo breve)"
    fi
    echo "Picco di memoria: $picco"

    finale=1
    if [ "$esito" -eq 0 ]; then
        echo "FINITO OK" >"$STATO"
        echo "[$(date +%T)] FINITO OK"
    else
        echo "FALLITO: compilazione terminata con codice $esito" >"$STATO"
        echo "[$(date +%T)] FALLITO: compilazione terminata con codice $esito"
        exit "$esito"
    fi
}

# --- Avvio ---
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --stato) mostra_stato; exit 0 ;;
    --elenco) elenco; exit 0 ;;
    --interno) shift; lavoratore "$@"; exit 0 ;; # uso riservato: lo chiama lo script stesso
    -*) errore_uso "opzione sconosciuta: $1" ;;
    "") errore_uso "manca il bersaglio (vedere --elenco)" ;;
esac
[ $# -le 2 ] || errore_uso "troppi parametri"
bersaglio=$1
lavori=${2:-$LAVORI_PREDEFINITI}
[[ "$lavori" =~ ^[0-9]+$ ]] && [ "$lavori" -ge 1 ] || errore_uso "numero di lavori non valido: $lavori"

[ -d "$LOG" ] || { echo "compila.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
sorgenti_presenti || errore_sorgenti
cd "$AOSP" # sempre nella cartella dei sorgenti, da qualunque cartella sia stato lanciato
[ -f "$DIR/coda-build.sh" ] || { echo "compila.sh: coda-build.sh non trovato in $DIR" >&2; exit 1; }

# Il lucchetto resta aperto (fd 8) e viene ereditato dal lavoratore: vale finché lui vive.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "compila.sh: una compilazione è già in corso o in coda (vedere: compila.sh --stato)" >&2
    exit 1
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
setsid nohup bash "$SELF" --interno "$bersaglio" "$lavori" >>"$REG" 2>&1 </dev/null &
echo "Compilazione avviata in background (bersaglio $bersaglio, lavori $lavori, pid $!)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
