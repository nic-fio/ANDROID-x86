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
uso: sincronizza.sh [--prova | --verifica] [cartella-progetto]
     sincronizza.sh --stato
     sincronizza.sh --help

Copia con rsync dal progetto ai sorgenti AOSP (cartella-progetto predefinita:
/media/CHUWI-ANDROID/progetto, cioè la copia del progetto sul server):

  device/               ->  aosp/device/chuwiandroid/x86_64/
  grafica/  avvio/  patch-aosp/  ->  aosp/vendor/chuwiandroid/grafica/, .../avvio/ e .../patch-aosp/
  hal/<nome>/           ->  aosp/vendor/chuwiandroid/<nome>/
  live/diagnosi/        ->  aosp/vendor/chuwiandroid/diagnosi/
  app/<nome>/           ->  aosp/vendor/chuwiandroid/<nome>/
  script/               ->  /media/CHUWI-ANDROID/script/   (da cui si lanciano gli script di build e prova)
  script/dopo-riavvio.sh ->  /media/CHUWI-ANDROID/dopo-riavvio.sh
  kernel/ (file di primo livello: config, script, eccezioni)  ->  /media/CHUWI-ANDROID/kernel/
  kernel/<cartella>/    ->  /media/CHUWI-ANDROID/kernel/<cartella>/  (patch/, prova/: specchio)
                            NON si toccano src/, out/, esterni/ (sorgenti, prodotti e cache del kernel)

Le cartelle di aosp/vendor/chuwiandroid/ che il progetto non ha (rimaste da un altro ramo, per esempio
riconoscimento/) vengono tolte: la copia è esatta per le cartelle gestite dal progetto, e --prova le elenca
("ORFANA") senza toccarle. Di una cartella orfana si lascia sempre prebuilt/ (generato sul server, non in git).

Ogni destinazione è uno specchio della sua sorgente (rsync --delete limitato a quella
cartella): ciò che manca nel progetto sparisce da lì, ma nessun'altra cartella di
aosp/vendor/chuwiandroid/ o dell'albero AOSP viene toccata (a parte le orfane qui sopra). Le cartelle assenti nel progetto
vengono saltate (e la loro destinazione resta com'è). Un <nome> deve essere unico tra hal/ e app/
e diverso da "grafica", "avvio" e "patch-aosp". Il resto del progetto (analisi/, prove/, i documenti) non si copia.
Le copie in uso sul server (sopra) devono sempre coincidere con la copia del progetto: --verifica lo controlla.

  --prova     mostra che cosa cambierebbe senza copiare nulla (rsync -n)
  --verifica  come --prova ma confronta i CONTENUTI (rsync -c, non le date) e finisce con "COPIE: SI" oppure
              "COPIE: NO (n file differenti)" (codice d'uscita 1); lo usa check-capitolo-1.sh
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
    local sorgente=$1 destinazione=$2 etichetta=$3 modo=${4:-specchio}
    if [ -n "${viste[$destinazione]:-}" ]; then
        echo "sincronizza.sh: la destinazione $destinazione è richiesta due volte ($etichetta e ${viste[$destinazione]})" >&2
        exit 1
    fi
    viste[$destinazione]=$etichetta
    coppie+=("$sorgente|$destinazione|$modo")
}

# Cartelle di aosp/vendor/chuwiandroid/ che il progetto non ha (rimaste da un altro ramo, es. riconoscimento/):
# se restano, Soong e la sepolicy le compilano lo stesso. Stampa una riga per cartella; con prova=0 le toglie.
# Non si toglie mai prebuilt/ (generato sul server, non in git): di una cartella orfana col suo prebuilt/ si
# toglie tutto il resto e si avvisa. Usa le variabili globali coppie. Imposta ORFANE (quante cartelle).
rimuovi_orfane() {
    local prova=$1 coppia destinazione cartella nome gestite=" "
    ORFANE=0
    for coppia in "${coppie[@]}"; do
        destinazione=${coppia#*|}
        destinazione=${destinazione%%|*}
        case $destinazione in "$DEST_VENDOR"/*) gestite+="${destinazione#"$DEST_VENDOR"/} " ;; esac
    done
    for cartella in "$DEST_VENDOR"/*/; do
        [ -d "$cartella" ] || continue
        cartella=${cartella%/}
        nome=${cartella##*/}
        case $gestite in *" $nome "*) continue ;; esac
        ORFANE=$((ORFANE + 1))
        if [ -d "$cartella/prebuilt" ]; then
            echo "   ORFANA (assente nel progetto), tolgo tutto tranne prebuilt/: $nome/"
            [ "$prova" -eq 1 ] || find "$cartella" -mindepth 1 -maxdepth 1 ! -name prebuilt -exec rm -rf {} +
        else
            echo "   ORFANA (assente nel progetto), tolgo: $nome/"
            [ "$prova" -eq 1 ] || rm -rf "$cartella"
        fi
    done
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
    # Componente di diagnosi della live (binario 2-C): live/diagnosi/ -> vendor/chuwiandroid/diagnosi/.
    if [ -d "$progetto/live/diagnosi" ]; then
        aggiungi "$progetto/live/diagnosi" "$DEST_VENDOR/diagnosi" "live/diagnosi/"
    fi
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
    # Copie di lavoro da cui si lanciano gli script: script/ (specchio), dopo-riavvio.sh (un file),
    # kernel/ (solo i file nostri: i file di primo livello senza cancellare nulla e le cartelle del progetto
    # in specchio; src/, out/, esterni/ e le copie *.prima sono del server e non si toccano).
    if [ -d "$progetto/script" ]; then
        aggiungi "$progetto/script" "$LAVORO/script" "script/"
    fi
    if [ -f "$progetto/script/dopo-riavvio.sh" ]; then
        aggiungi "$progetto/script/dopo-riavvio.sh" "$LAVORO/dopo-riavvio.sh" "script/dopo-riavvio.sh" file1
    fi
    if [ -d "$progetto/kernel" ]; then
        aggiungi "$progetto/kernel" "$LAVORO/kernel" "kernel/ (file di primo livello)" file
        for cartella in "$progetto"/kernel/*/; do
            [ -d "$cartella" ] || continue
            cartella=${cartella%/}
            nome=${cartella##*/}
            case $nome in src | out | esterni | *.prima) continue ;; esac
            aggiungi "$cartella" "$LAVORO/kernel/$nome" "kernel/$nome/"
        done
    fi
}

copia() {
    local progetto=$1 prova=$2 verifica=$3 coppia sorgente destinazione modo opzioni uscita cambiati totale=0
    # /prebuilt/: binari generati sul server dentro la destinazione (es. i driver di Mesa in
    # vendor/chuwiandroid/grafica/prebuilt/), non in git: la sincronizzazione non li cancella.
    for coppia in "${coppie[@]}"; do
        IFS='|' read -r sorgente destinazione modo <<<"$coppia"
        case $modo in
            specchio) opzioni=(-a --delete --exclude=.git --exclude='*.swp' --exclude='*~' --exclude=/prebuilt/ '--out-format=%i %n') ;;
            file) opzioni=(-a --exclude='/*/' --exclude='*.swp' --exclude='*~' '--out-format=%i %n') ;; # solo i file di primo livello
            file1) opzioni=(-a '--out-format=%i %n') ;;
        esac
        [ "$prova" -eq 0 ] || opzioni+=(-n)
        # Si confrontano i CONTENUTI (-c) e un file copiato prende la data di ADESSO (--no-times): con le date del
        # progetto (rsync -a) un file cambiato poteva arrivare con una data piu' vecchia dell'ultima build fatta con
        # la versione di un'altra copia di lavoro, e ninja non lo ricompilava (successo ai binari 3-F e 5-D, 2026-12-06).
        opzioni+=(-c --no-times)
        echo "== ${sorgente#"$progetto"/} -> ${destinazione#"$LAVORO"/}"
        passo="rsync di ${sorgente#"$progetto"/}"
        if [ "$prova" -eq 0 ] && [ "$modo" != file1 ]; then
            mkdir -p "$destinazione"
        fi
        if [ "$modo" = file1 ]; then
            uscita=$(rsync "${opzioni[@]}" "$sorgente" "$destinazione")
        else
            uscita=$(rsync "${opzioni[@]}" "$sorgente"/ "$destinazione"/)
        fi
        # Righe che iniziano con < > c * = file o cartelle cambiati (il punto = solo data).
        cambiati=$(printf '%s\n' "$uscita" | grep -Ec '^[<>c*]' || true)
        printf '%s\n' "$uscita" | grep -E '^[<>c*]' | sed 's/^/   /' || true
        echo "   cambiati: $cambiati"
        totale=$((totale + cambiati))
    done
    echo "== cartelle orfane in aosp/vendor/chuwiandroid/"
    passo="cartelle orfane di vendor/chuwiandroid"
    rimuovi_orfane "$prova"
    echo "   orfane: $ORFANE"
    totale=$((totale + ORFANE))
    echo "== Totale cambiati: $totale"
    TOTALE=$totale
}

# --- Avvio ---
prova=0
verifica=0
TOTALE=0
progetto=""
for argomento in "$@"; do
    case "$argomento" in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --prova) prova=1 ;;
        --verifica) prova=1; verifica=1 ;;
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
    echo "sincronizza.sh: niente da copiare in $progetto (mancano device/, grafica/, avvio/, patch-aosp/, script/, kernel/, hal/<nome>/, app/<nome>/)" >&2
    exit 1
fi

if [ "$prova" -eq 1 ]; then
    echo "=== sincronizza.sh --$([ "$verifica" -eq 1 ] && echo verifica || echo prova): progetto $progetto ==="
    copia "$progetto" 1 "$verifica"
    finale=1
    if [ "$verifica" -eq 1 ]; then
        if [ "$TOTALE" -eq 0 ]; then
            echo "COPIE: SI"
        else
            echo "COPIE: NO ($TOTALE file differenti dal progetto: lanciare sincronizza.sh)"
            exit 1
        fi
    fi
    exit 0
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
echo "=== sincronizza.sh: progetto $progetto, inizio $(date '+%F %T') ===" >"$REG"
copia "$progetto" 0 0 >>"$REG" 2>&1
echo "=== FINE ($(date +%T)) ===" >>"$REG"
finale=1
echo "FINITO OK" >"$STATO"
cat "$REG"
