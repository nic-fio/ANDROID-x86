#!/usr/bin/env bash
# Copia (rsync) i componenti del progetto dentro i sorgenti AOSP sul server di compilazione.
# Da lanciare sul server come utente nicfio. Lavora in primo piano (sono pochi file, secondi).
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
NOME=sincronizza
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
PROGETTO_PREDEFINITO=$LAVORO/progetto
DEST_DEVICE=$AOSP/device/chuwiandroid/x86_64
DEST_VENDOR=$AOSP/vendor/chuwiandroid

usage() {
    cat <<'EOF'
uso: sincronizza.sh [--prova] [cartella-progetto]
     sincronizza.sh --stato
     sincronizza.sh --help

Copia con rsync dal progetto ai sorgenti AOSP (cartella-progetto predefinita:
/media/CHUWI-ANDROID/progetto, cioè la copia del progetto sul server):

  device/               ->  aosp/device/chuwiandroid/x86_64/
  grafica/  avvio/  patch-aosp/  ->  aosp/vendor/chuwiandroid/grafica/, .../avvio/ e .../patch-aosp/
  hal/<nome>/           ->  aosp/vendor/chuwiandroid/<nome>/
  app/<nome>/           ->  aosp/vendor/chuwiandroid/<nome>/

Ogni destinazione è uno specchio della sua sorgente (rsync --delete limitato a quella
cartella): ciò che manca nel progetto sparisce da lì, ma nessun'altra cartella di
aosp/vendor/chuwiandroid/ o dell'albero AOSP viene toccata. Le cartelle assenti nel progetto
vengono saltate (e la loro destinazione resta com'è). Un <nome> deve essere unico tra hal/ e app/
e diverso da "grafica", "avvio" e "patch-aosp". Il resto del progetto (kernel/, script/, ...) non si copia.

  --prova     mostra che cosa cambierebbe senza copiare nulla (rsync -n)
  --stato     stampa l'esito dell'ultima sincronizzazione e le ultime righe del registro
  -h, --help  mostra questo aiuto

Registro: /media/CHUWI-ANDROID/log/sincronizza-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/sincronizza.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
Codice d'uscita: 0 se tutto copiato, 1 in caso di errore, 2 per uso errato.
EOF
}

errore_uso() {
    echo "sincronizza.sh: $1" >&2
    echo "provare: sincronizza.sh --help" >&2
    exit 2
}

mostra_stato() {
    if [ -f "$STATO" ]; then
        echo "Stato: $(cat "$STATO")"
    else
        echo "Stato: nessuna sincronizzazione registrata"
    fi
    local ultimo
    ultimo=$(ls -1 "$LOG"/$NOME-*.log 2>/dev/null | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

# Aggiunge una coppia sorgente|destinazione all'elenco; controlla nome e unicità della destinazione.
# Usa le variabili globali coppie (array) e viste (array associativo).
aggiungi() {
    local sorgente=$1 destinazione=$2 etichetta=$3
    if [ -n "${viste[$destinazione]:-}" ]; then
        echo "sincronizza.sh: la destinazione $destinazione è richiesta due volte ($etichetta e ${viste[$destinazione]})" >&2
        exit 1
    fi
    viste[$destinazione]=$etichetta
    coppie+=("$sorgente|$destinazione")
}

# Costruisce l'elenco delle coppie secondo le regole di usage.
elenca() {
    local progetto=$1 cartella nome
    coppie=()
    if [ -d "$progetto/device" ]; then
        aggiungi "$progetto/device" "$DEST_DEVICE" "device/"
    fi
    for nome in grafica avvio patch-aosp; do
        if [ -d "$progetto/$nome" ]; then
            aggiungi "$progetto/$nome" "$DEST_VENDOR/$nome" "$nome/"
        fi
    done
    for cartella in "$progetto"/hal/*/ "$progetto"/app/*/; do
        [ -d "$cartella" ] || continue
        cartella=${cartella%/}
        nome=${cartella##*/}
        if ! [[ "$nome" =~ ^[a-z0-9][a-z0-9_-]*$ ]]; then
            echo "sincronizza.sh: nome di componente non valido: ${cartella#"$progetto"/} (ammessi: minuscole, cifre, - e _)" >&2
            exit 1
        fi
        aggiungi "$cartella" "$DEST_VENDOR/$nome" "${cartella#"$progetto"/}/"
    done
}

copia() {
    local progetto=$1 prova=$2 coppia sorgente destinazione opzioni uscita cambiati totale=0
    # /prebuilt/: binari generati sul server dentro la destinazione (es. i driver di Mesa in
    # vendor/chuwiandroid/grafica/prebuilt/), non in git: la sincronizzazione non li cancella.
    opzioni=(-a --delete --exclude=.git --exclude='*.swp' --exclude='*~' --exclude=/prebuilt/ '--out-format=%i %n')
    if [ "$prova" -eq 1 ]; then
        opzioni+=(-n)
    fi
    for coppia in "${coppie[@]}"; do
        sorgente=${coppia%%|*}
        destinazione=${coppia##*|}
        echo "== ${sorgente#"$progetto"/} -> ${destinazione#"$AOSP"/}"
        passo="rsync di ${sorgente#"$progetto"/}"
        if [ "$prova" -eq 0 ]; then
            mkdir -p "$destinazione"
        fi
        uscita=$(rsync "${opzioni[@]}" "$sorgente"/ "$destinazione"/)
        # Righe che iniziano con < > c * = file o cartelle cambiati (il punto = solo data).
        cambiati=$(printf '%s\n' "$uscita" | grep -Ec '^[<>c*]' || true)
        printf '%s\n' "$uscita" | grep -E '^[<>c*]' | sed 's/^/   /' || true
        echo "   cambiati: $cambiati"
        totale=$((totale + cambiati))
    done
    echo "== Totale cambiati: $totale"
}

# --- Avvio ---
prova=0
progetto=""
for argomento in "$@"; do
    case "$argomento" in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --prova) prova=1 ;;
        -*) errore_uso "opzione sconosciuta: $argomento" ;;
        *)
            [ -z "$progetto" ] || errore_uso "troppi parametri"
            progetto=$argomento
            ;;
    esac
done
progetto=${progetto:-$PROGETTO_PREDEFINITO}
progetto=${progetto%/}

[ -d "$progetto" ] || { echo "sincronizza.sh: cartella del progetto non trovata: $progetto" >&2; exit 1; }
[ -d "$AOSP" ] || { echo "sincronizza.sh: sorgenti AOSP assenti in $AOSP (lanciare dopo-riavvio.sh e scarica.sh)" >&2; exit 1; }
[ -d "$LOG" ] || { echo "sincronizza.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
command -v rsync >/dev/null || { echo "sincronizza.sh: rsync non installato (lanciare dopo-riavvio.sh)" >&2; exit 1; }

# Una sincronizzazione alla volta.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "sincronizza.sh: un'altra sincronizzazione è in corso" >&2
    exit 1
fi

passo="lettura del progetto"
finale=0
coppie=()
declare -A viste=()
REG=""
rc=0 # dichiarata qui perché la legge il trap di uscita
trap 'rc=$?
      if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
          echo "sincronizza.sh: FALLITO: ${passo}" >&2
          [ -z "$REG" ] || tail -n 15 "$REG" >&2
          [ "$prova" -eq 1 ] || echo "FALLITO: ${passo}" >"$STATO"
      fi' EXIT

elenca "$progetto"
if [ "${#coppie[@]}" -eq 0 ]; then
    echo "sincronizza.sh: niente da copiare in $progetto (mancano device/, grafica/, avvio/, patch-aosp/, hal/<nome>/, app/<nome>/)" >&2
    exit 1
fi

if [ "$prova" -eq 1 ]; then
    echo "=== sincronizza.sh --prova: progetto $progetto ==="
    copia "$progetto" 1
    finale=1
    exit 0
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
echo "=== sincronizza.sh: progetto $progetto, inizio $(date '+%F %T') ===" >"$REG"
copia "$progetto" 0 >>"$REG" 2>&1
echo "=== FINE ($(date +%T)) ===" >>"$REG"
finale=1
echo "FINITO OK" >"$STATO"
cat "$REG"
