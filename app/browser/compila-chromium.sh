#!/usr/bin/env bash
# Compila Chromium (browser + WebView di sistema, Android x86_64) sul server, passando dalla coda delle build.
# Da lanciare sul server come utente nicfio. Si stacca in background e ritorna subito.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
CR=$LAVORO/chromium
DT=$CR/depot_tools
SRC=$CR/src
OUT_REL=out/CHUWI            # cartella di compilazione, relativa a $SRC
OUT=$SRC/$OUT_REL
LOG=$LAVORO/log
NOME=chromium-compila        # nome scelto per non finire nei glob "compila-*.log" di compila.sh
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
LAVORI_PREDEFINITI=8
# Bersagli: browser a pacchetto singolo (senza Trichrome) e WebView di sistema autonomo,
# entrambi solo a 64 bit (l'immagine Android 17 non ha la ABI a 32 bit). Non si usa
# system_webview_apk perché, con is_official_build, include anche la parte a 32 bit.
BERSAGLI=(chrome_public_apk system_webview_64_apk)
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
ARGS_GN=$DIR/args.gn
VERSIONE_FILE=$DIR/VERSIONE
# Non lasciare che depot_tools si aggiorni da solo.
export DEPOT_TOOLS_UPDATE=0

usage() {
    cat <<'EOF2'
uso: compila-chromium.sh [lavori]
     compila-chromium.sh --stato
     compila-chromium.sh --help

Compila Chromium in /media/CHUWI-ANDROID/chromium/src: copia app/browser/args.gn in
out/CHUWI/args.gn, esegue "gn gen" e poi autoninja sui bersagli
chrome_public_apk (browser, pacchetto singolo senza Trichrome) e system_webview_64_apk
(WebView di sistema, solo 64 bit). Passa da coda-build.sh (una sola compilazione pesante alla volta
sul server: se ce n'è un'altra in corso aspetta in fila). Si stacca in background e
ritorna subito.

  [lavori]     numero di lavori paralleli (predefinito: 8, per non esaurire la memoria)
  --stato      stampa lo stato attuale e le ultime righe del registro
  -h, --help   mostra questo aiuto

Prerequisiti: sorgenti e hook già a posto (scarica-chromium.sh), versione dei sorgenti
uguale a quella in VERSIONE, pacchetti apt installati (pacchetti.txt).
Alla fine il registro riporta tempo totale (compresa l'attesa in coda), picco di memoria
del sistema intero (campionato ogni 10 secondi da /proc/meminfo), percorso e dimensione
dei pacchetti prodotti.
Registro: /media/CHUWI-ANDROID/log/chromium-compila-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/chromium-compila.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF2
}

errore_uso() {
    echo "compila-chromium.sh: $1" >&2
    echo "provare: compila-chromium.sh --help" >&2
    exit 2
}

# Vero se un lavoratore tiene il lucchetto (cioè la compilazione è davvero in corso).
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

# Versione scritta in chrome/VERSION dei sorgenti scaricati (stampa MAJOR.MINOR.BUILD.PATCH).
versione_sorgenti() {
    awk -F= '{v[$1]=$2} END{printf "%s.%s.%s.%s", v["MAJOR"], v["MINOR"], v["BUILD"], v["PATCH"]}' "$SRC/chrome/VERSION"
}

# Controlli iniziali, comuni all'avvio: ognuno esce con un messaggio chiaro.
controlla_prerequisiti() {
    [ -d "$LOG" ] || { echo "compila-chromium.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
    [ -f "$ARGS_GN" ] || { echo "compila-chromium.sh: $ARGS_GN non trovato" >&2; exit 1; }
    [ -f "$SRC/chrome/VERSION" ] || { echo "compila-chromium.sh: sorgenti Chromium assenti in $SRC: lanciare prima scarica-chromium.sh" >&2; exit 1; }
    [ -x "$DT/gn" ] && [ -x "$DT/autoninja" ] || { echo "compila-chromium.sh: depot_tools assente in $DT: lanciare prima scarica-chromium.sh" >&2; exit 1; }
    [ -x "$LAVORO/script/coda-build.sh" ] || { echo "compila-chromium.sh: coda-build.sh non trovato in $LAVORO/script" >&2; exit 1; }
    local attesa trovata
    [ -r "$VERSIONE_FILE" ] && attesa=$(tr -d '[:space:]' <"$VERSIONE_FILE") || attesa=""
    [ -n "$attesa" ] || { echo "compila-chromium.sh: $VERSIONE_FILE mancante o vuoto" >&2; exit 1; }
    trovata=$(versione_sorgenti)
    [ "$trovata" = "$attesa" ] || { echo "compila-chromium.sh: i sorgenti sono alla versione $trovata ma VERSIONE dice $attesa: rilanciare scarica-chromium.sh" >&2; exit 1; }
    [ -x "$SRC/third_party/llvm-build/Release+Asserts/bin/clang" ] || { echo "compila-chromium.sh: compilatore clang assente (hook non eseguiti?): rilanciare scarica-chromium.sh" >&2; exit 1; }
    [ -d "$SRC/third_party/android_toolchain" ] || [ -d "$SRC/third_party/android_sdk/public" ] || { echo "compila-chromium.sh: SDK/NDK Android assenti (hook non eseguiti?): rilanciare scarica-chromium.sh" >&2; exit 1; }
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
    local lavori=$1 inizio=$SECONDS
    campionatore=0 # globale, come passo: li legge anche il trap di uscita
    passo="errore imprevisto"
    riga_err=""
    finale=0
    memfile=$(mktemp "$LOG/chromium-compila-mem.XXXXXX")
    trap 'riga_err=" (riga $LINENO)"' ERR
    rc=0 # dichiarata qui perché la legge il trap di uscita
    trap 'rc=$?
          [ "$campionatore" -eq 0 ] || kill "$campionatore" 2>/dev/null || true
          rm -f "$memfile"
          if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
              echo "FALLITO: ${passo}${riga_err}" >"$STATO"
              echo "[$(date +%T)] FALLITO: ${passo}${riga_err}"
          fi' EXIT

    echo "=== compila-chromium.sh: versione $(tr -d '[:space:]' <"$VERSIONE_FILE"), bersagli ${BERSAGLI[*]}, lavori $lavori, inizio $(date '+%F %T') ==="
    campiona_memoria "$memfile" 8>&- & # senza il lucchetto: non deve tenerlo dopo la fine
    campionatore=$!

    passo="compilazione non riuscita"
    local esito=0
    "$LAVORO/script/coda-build.sh" "chromium-${BERSAGLI[0]}" -- bash -c '
        set -Eeuo pipefail
        export PATH="$1:$PATH" DEPOT_TOOLS_UPDATE=0
        cd "$2"
        mkdir -p "$3"
        cp "$4" "$3/args.gn"
        echo "--- gn gen $3 ---"
        gn gen "$3"
        echo "--- autoninja -j$5 ${*:6} ---"
        autoninja -C "$3" -j "$5" "${@:6}"
    ' _ "$DT" "$SRC" "$OUT_REL" "$ARGS_GN" "$lavori" "${BERSAGLI[@]}" 8>&- </dev/null 2>&1 || esito=$?

    kill "$campionatore" 2>/dev/null || true
    campionatore=0
    local durata=$((SECONDS - inizio)) picco="" ram swap
    echo "=== FINE ==="
    printf 'Tempo totale (compresa l'\''attesa in coda): %dh %02dm %02ds\n' \
        $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    if read -r ram swap <"$memfile" 2>/dev/null; then
        picco="RAM usata $((ram / 1024)) MiB, swap usata $((swap / 1024)) MiB (sistema intero)"
    else
        picco="non misurato (compilazione troppo breve)"
    fi
    echo "Picco di memoria: $picco"
    if [ -d "$OUT" ]; then
        echo "Spazio occupato da $OUT_REL: $(du -sh "$OUT" | cut -f1)"
    fi

    finale=1
    if [ "$esito" -eq 0 ]; then
        echo "Pacchetti prodotti:"
        local apk trovati=0
        while IFS= read -r apk; do
            echo "  $apk ($(du -h "$apk" | cut -f1))"
            trovati=1
        done < <(find "$OUT/apks" -maxdepth 1 -name '*.apk' 2>/dev/null | sort)
        if [ "$trovati" -eq 0 ]; then
            echo "FALLITO: compilazione finita ma nessun APK in $OUT/apks" >"$STATO"
            echo "[$(date +%T)] FALLITO: nessun APK in $OUT/apks"
            exit 1
        fi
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
    --interno) shift; lavoratore "$@"; exit 0 ;; # uso riservato: lo chiama lo script stesso
    -*) errore_uso "opzione sconosciuta: $1" ;;
esac
[ $# -le 1 ] || errore_uso "troppi parametri"
lavori=${1:-$LAVORI_PREDEFINITI}
[[ "$lavori" =~ ^[0-9]+$ ]] && [ "$lavori" -ge 1 ] || errore_uso "numero di lavori non valido: $lavori"

controlla_prerequisiti

# Il lucchetto resta aperto (fd 8) e viene ereditato dal lavoratore: vale finché lui vive.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "compila-chromium.sh: una compilazione è già in corso o in coda (vedere: compila-chromium.sh --stato)" >&2
    exit 1
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
setsid nohup bash "$SELF" --interno "$lavori" >>"$REG" 2>&1 </dev/null &
echo "Compilazione avviata in background (bersagli ${BERSAGLI[*]}, lavori $lavori, pid $!)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
