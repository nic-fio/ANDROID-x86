#!/usr/bin/env bash
# Scarica i sorgenti AOSP (repo init + repo sync) sul server di compilazione.
# Da lanciare sul server come utente nicfio. Si stacca in background e ritorna subito.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
NOME=scarica
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
MANIFEST_URL=https://android.googlesource.com/platform/manifest
RAMO_PREDEFINITO=android17-release
LAVORI=${SCARICA_LAVORI:-8}
SELF=$(readlink -f "$0")

usage() {
    cat <<'EOF'
uso: scarica.sh [ramo]
     scarica.sh --stato
     scarica.sh --help

Scarica AOSP in /media/CHUWI-ANDROID/aosp: repo init (profondità 1, solo il ramo
corrente, senza tag) e repo sync. Si stacca in background (sopravvive alla chiusura
di ssh) e ritorna subito stampando il percorso del registro.

  [ramo]      ramo del manifest (predefinito: android17-release,
              manifest https://android.googlesource.com/platform/manifest)
  --stato     stampa lo stato attuale e le ultime righe del registro
  -h, --help  mostra questo aiuto

Riprendibile: se interrotto, rilanciare lo stesso comando e continua.
Rifiuta di partire se un altro scaricamento è già in corso.
Numero di lavori di rete: 8 (modificabile con la variabile SCARICA_LAVORI).
Registro: /media/CHUWI-ANDROID/log/scarica-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/scarica.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "scarica.sh: $1" >&2
    echo "provare: scarica.sh --help" >&2
    exit 2
}

# Vero se un lavoratore tiene il lucchetto (cioè lo scaricamento è davvero in corso).
in_corso() {
    ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null
}

mostra_stato() {
    if [ -f "$STATO" ]; then
        echo "Stato: $(cat "$STATO")"
    else
        echo "Stato: nessuno scaricamento registrato"
    fi
    if [ -d "$LOG" ] && in_corso; then
        echo "Processo: in esecuzione"
    else
        echo "Processo: non in esecuzione"
    fi
    local ultimo
    ultimo=$(ls -1 "$LOG"/$NOME-*.log 2>/dev/null | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

# --- Lavoratore (parte staccato in background) ---
lavoratore() {
    local ramo=$1 inizio=$SECONDS
    passo="errore imprevisto" # globali: li legge anche il trap di uscita
    riga_err=""
    finale=0
    trap 'riga_err=" (riga $LINENO)"' ERR
    rc=0 # dichiarata qui perché la legge il trap di uscita
    trap 'rc=$?; if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
            echo "FALLITO: ${passo}${riga_err}" >"$STATO"
            echo "[$(date +%T)] FALLITO: ${passo}${riga_err}"
          fi' EXIT

    echo "=== scarica.sh: ramo $ramo, inizio $(date '+%F %T') ==="
    cd "$AOSP"

    passo="repo init fallito"
    echo "--- repo init ---"
    # 8>&-: repo e i suoi demoni (es. gpg-agent) non devono ereditare il lucchetto
    repo init -u "$MANIFEST_URL" -b "$ramo" --depth=1 -c --no-tags --no-clone-bundle \
        8>&- </dev/null 2>&1 | tr '\r' '\n'

    passo="repo sync fallito (rilanciare scarica.sh per riprendere)"
    echo "--- repo sync (lavori: $LAVORI) ---"
    repo sync -c --no-tags --no-clone-bundle --optimized-fetch --force-sync --retry-fetches=5 -j"$LAVORI" \
        8>&- </dev/null 2>&1 | tr '\r' '\n'

    passo="calcolo dello spazio occupato fallito"
    local durata=$((SECONDS - inizio))
    echo "=== FINE ==="
    printf 'Tempo impiegato: %dh %02dm %02ds\n' $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    echo "Spazio occupato da aosp/: $(du -sh "$AOSP" | cut -f1)"
    finale=1
    echo "FINITO OK" >"$STATO"
    echo "[$(date +%T)] FINITO OK"
}

# --- Avvio ---
case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --stato) mostra_stato; exit 0 ;;
    --interno) shift; lavoratore "$@"; exit 0 ;; # uso riservato: lo chiama lo script stesso
    -*) errore_uso "opzione sconosciuta: $1" ;;
esac
[ $# -le 1 ] || errore_uso "troppi parametri"
ramo=${1:-$RAMO_PREDEFINITO}
[[ "$ramo" =~ ^[A-Za-z0-9._/-]+$ ]] || errore_uso "nome del ramo non valido: $ramo"
[[ "$LAVORI" =~ ^[0-9]+$ ]] && [ "$LAVORI" -ge 1 ] || errore_uso "SCARICA_LAVORI non valido: $LAVORI"

[ -d "$AOSP" ] && [ -d "$LOG" ] || { echo "scarica.sh: $AOSP o $LOG non trovate (lanciare dopo-riavvio.sh)" >&2; exit 1; }
command -v repo >/dev/null 2>&1 || { echo "scarica.sh: strumento repo non trovato (lanciare dopo-riavvio.sh)" >&2; exit 1; }

# Il lucchetto resta aperto (fd 8) e viene ereditato dal lavoratore: vale finché lui vive.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "scarica.sh: uno scaricamento è già in corso (vedere: scarica.sh --stato)" >&2
    exit 1
fi
if [ "$(cat "$STATO" 2>/dev/null || true)" = "IN CORSO" ]; then
    echo "scarica.sh: l'esecuzione precedente era stata interrotta: riprendo da dove era arrivata"
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
setsid nohup bash "$SELF" --interno "$ramo" >>"$REG" 2>&1 </dev/null &
echo "Scaricamento avviato in background (ramo $ramo, pid $!)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
