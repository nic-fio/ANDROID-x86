#!/usr/bin/env bash
# Scarica i sorgenti di Chromium (depot_tools, gclient sync senza storia, hook) sul server di compilazione.
# Da lanciare sul server come utente nicfio. Si stacca in background e ritorna subito.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
CR=$LAVORO/chromium
DT=$CR/depot_tools
SRC=$CR/src
LOG=$LAVORO/log
NOME=chromium-scarica   # nome scelto per non finire nei glob "scarica-*.log" di scarica.sh
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
VERSIONE_FILE=$DIR/VERSIONE
DEPOT_TOOLS_URL=https://chromium.googlesource.com/chromium/tools/depot_tools.git
CHROMIUM_URL=https://chromium.googlesource.com/chromium/src.git
LAVORI=${SCARICA_LAVORI:-8}
# Non lasciare che depot_tools si aggiorni da solo: la versione resta quella clonata.
export DEPOT_TOOLS_UPDATE=0

usage() {
    cat <<'EOF2'
uso: scarica-chromium.sh
     scarica-chromium.sh --stato
     scarica-chromium.sh --help

Prepara i sorgenti di Chromium in /media/CHUWI-ANDROID/chromium/src alla versione scritta
in app/browser/VERSIONE (un tag esatto, mai main):
  1. installa depot_tools in /media/CHUWI-ANDROID/chromium/depot_tools se manca;
  2. scrive il file .gclient se manca (solo Android, profili PGO inclusi);
  3. gclient sync --no-history --nohooks al tag (riprendibile: rilanciare lo stesso comando;
     se src è già alla versione giusta riusa il commit locale e non riscarica nulla);
  4. gclient runhooks (SDK e NDK Android, compilatore, sysroot, ecc.).
Non installa pacchetti di sistema (vedere pacchetti.txt e build/install-build-deps.sh).
Si stacca in background (sopravvive alla chiusura di ssh) e ritorna subito.
Rifiuta di partire se un altro scaricamento è in corso.
Numero di lavori di rete: 8 (modificabile con la variabile SCARICA_LAVORI).
Registro: /media/CHUWI-ANDROID/log/chromium-scarica-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/chromium-scarica.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF2
}

errore_uso() {
    echo "scarica-chromium.sh: $1" >&2
    echo "provare: scarica-chromium.sh --help" >&2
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

leggi_versione() {
    local v
    [ -r "$VERSIONE_FILE" ] || return 1
    v=$(tr -d '[:space:]' <"$VERSIONE_FILE")
    [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    echo "$v"
}

# Versione scritta in chrome/VERSION dei sorgenti scaricati (stampa MAJOR.MINOR.BUILD.PATCH).
versione_sorgenti() {
    awk -F= '{v[$1]=$2} END{printf "%s.%s.%s.%s", v["MAJOR"], v["MINOR"], v["BUILD"], v["PATCH"]}' "$SRC/chrome/VERSION"
}

# --- Lavoratore (parte staccato in background) ---
lavoratore() {
    local versione=$1 inizio=$SECONDS
    passo="errore imprevisto" # globali: li legge anche il trap di uscita
    riga_err=""
    finale=0
    trap 'riga_err=" (riga $LINENO)"' ERR
    rc=0 # dichiarata qui perché la legge il trap di uscita
    trap 'rc=$?; if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
            echo "FALLITO: ${passo}${riga_err}" >"$STATO"
            echo "[$(date +%T)] FALLITO: ${passo}${riga_err}"
          fi' EXIT

    echo "=== scarica-chromium.sh: versione $versione, inizio $(date '+%F %T') ==="
    mkdir -p "$CR"

    passo="installazione di depot_tools fallita"
    if [ ! -x "$DT/gclient" ]; then
        echo "--- git clone depot_tools ---"
        rm -rf "$DT"
        git clone --depth=1 "$DEPOT_TOOLS_URL" "$DT" 8>&- </dev/null 2>&1 | tr '\r' '\n'
    else
        echo "--- depot_tools già presente ---"
    fi
    export PATH="$DT:$PATH"

    # gn, ninja e gli altri strumenti di depot_tools hanno bisogno del suo Python: va preparato una volta.
    passo="preparazione dell'ambiente di depot_tools (ensure_bootstrap) fallita"
    echo "--- ensure_bootstrap ---"
    "$DT/ensure_bootstrap" 8>&- </dev/null 2>&1 | tail -n 3 || true # scrive un errore innocuo su luci-auth
    [ -f "$DT/python3_bin_reldir.txt" ]

    passo="scrittura di .gclient fallita"
    if [ ! -f "$CR/.gclient" ]; then
        echo "--- scrivo $CR/.gclient ---"
        cat >"$CR/.gclient" <<GCLIENT
solutions = [
  {
    "name": "src",
    "url": "$CHROMIUM_URL",
    "managed": False,
    "custom_deps": {},
    "custom_vars": {
      # profili PGO: servono alla build ufficiale (is_official_build=true)
      "checkout_pgo_profiles": True,
    },
  },
]
target_os = ["android"]
GCLIENT
    fi

    # Ripresa: se src è già alla versione giusta si passa a gclient il commit locale invece del tag.
    # Con il tag gclient rifarebbe "git fetch origin" di tutti i rami su un clone senza storia,
    # cioè scaricherebbe l'intera storia di Chromium (decine di GB, ore).
    local revisione=$versione
    if [ -f "$SRC/chrome/VERSION" ] && [ "$(versione_sorgenti)" = "$versione" ]; then
        revisione=$(git -C "$SRC" rev-parse HEAD)
        echo "--- src già alla versione $versione: riuso il commit locale $revisione ---"
    fi

    passo="gclient sync fallito (rilanciare scarica-chromium.sh per riprendere)"
    echo "--- gclient sync a $revisione (versione $versione, senza storia, lavori: $LAVORI) ---"
    cd "$CR"
    gclient sync --nohooks --no-history --revision "src@$revisione" -j "$LAVORI" \
        8>&- </dev/null 2>&1 | tr '\r' '\n'

    passo="la versione scaricata non coincide con $versione"
    local trovata
    trovata=$(versione_sorgenti)
    echo "Versione trovata in chrome/VERSION: $trovata"
    [ "$trovata" = "$versione" ]

    passo="gclient runhooks fallito (rilanciare scarica-chromium.sh per riprendere)"
    echo "--- gclient runhooks ---"
    gclient runhooks 8>&- </dev/null 2>&1 | tr '\r' '\n'

    passo="calcolo dello spazio occupato fallito"
    local durata=$((SECONDS - inizio))
    echo "=== FINE ==="
    printf 'Tempo impiegato: %dh %02dm %02ds\n' $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    echo "Spazio occupato da chromium/: $(du -sh "$CR" | cut -f1)"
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
[ $# -eq 0 ] || errore_uso "troppi parametri"
[[ "$LAVORI" =~ ^[0-9]+$ ]] && [ "$LAVORI" -ge 1 ] || errore_uso "SCARICA_LAVORI non valido: $LAVORI"
versione=$(leggi_versione) || { echo "scarica-chromium.sh: $VERSIONE_FILE mancante o non valido (atteso: 4 numeri separati da punti)" >&2; exit 1; }

[ -d "$LAVORO" ] && [ -d "$LOG" ] || { echo "scarica-chromium.sh: $LAVORO o $LOG non trovate (lanciare dopo-riavvio.sh)" >&2; exit 1; }
for c in git python3 flock; do
    command -v "$c" >/dev/null 2>&1 || { echo "scarica-chromium.sh: comando $c non trovato" >&2; exit 1; }
done

# Il lucchetto resta aperto (fd 8) e viene ereditato dal lavoratore: vale finché lui vive.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "scarica-chromium.sh: uno scaricamento è già in corso (vedere: scarica-chromium.sh --stato)" >&2
    exit 1
fi
if [ "$(cat "$STATO" 2>/dev/null || true)" = "IN CORSO" ]; then
    echo "scarica-chromium.sh: l'esecuzione precedente era stata interrotta: riprendo da dove era arrivata"
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
setsid nohup bash "$SELF" --interno "$versione" >>"$REG" 2>&1 </dev/null &
echo "Scaricamento avviato in background (versione $versione, pid $!)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
