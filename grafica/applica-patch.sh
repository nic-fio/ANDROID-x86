#!/usr/bin/env bash
# Applica (o toglie) all'albero AOSP le patch di grafica/patch/*.patch, in modo idempotente.
# Da lanciare sul server come utente nicfio. Lavora in primo piano: sono poche righe di testo.
# Le patch toccano solo i file che dichiarano (--elenco li stampa), in sola aggiunta di righe.
set -Eeuo pipefail

AOSP=/media/CHUWI-ANDROID/aosp
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
PATCH=$DIR/patch

usage() {
    cat <<'EOF'
uso: applica-patch.sh [--aosp DIR]            applica le patch non ancora applicate
     applica-patch.sh [--aosp DIR] --stato    dice per ogni patch se e' applicata
     applica-patch.sh [--aosp DIR] --verifica esce con 0 solo se TUTTE sono applicate (non tocca nulla)
     applica-patch.sh [--aosp DIR] --elenco   elenca i file dell'albero AOSP che le patch toccano
     applica-patch.sh [--aosp DIR] --togli    toglie le patch applicate (in ordine inverso)
     applica-patch.sh --help

Le patch sono in <questa cartella>/patch/NNNN-nome.patch (formato diff -u con percorsi a/... e
b/... relativi alla radice dell'albero, intestazione descrittiva in testa a ogni file) e si
applicano in ordine di nome con patch -p1 -F0 (nessuna tolleranza sulle righe di contesto).
E' ripetibile: una patch gia' applicata si riconosce (si applicherebbe al contrario senza
errori) e viene saltata. Se una patch non si applica ne' si toglie (sorgenti cambiati) lo
script si ferma con errore senza toccare le successive.

  --aosp DIR   albero AOSP (predefinito /media/CHUWI-ANDROID/aosp)
Uso consigliato nei comandi di build (le patch servono a ogni immagine con la grafica nostra):
  vendor/chuwiandroid/grafica/applica-patch.sh && ... lunch ... && m ...
lo script e' idempotente e si ferma con errore (1) se una patch non si applica (sorgenti
cambiati da un repo sync): la build non parte con patch a meta'. --verifica serve ai controlli.
Codice d'uscita: 0 = fatto; 1 = una patch non si applica / non tutte applicate; 2 = uso errato.
Per tornare all'originale: --togli, oppure git checkout -- <file dell'elenco> nel repository
interessato (--elenco stampa i file toccati da ogni patch).
EOF
}

errore_uso() {
    echo "applica-patch.sh: $1" >&2
    echo "provare: applica-patch.sh --help" >&2
    exit 2
}

elenco_patch() {
    [ -d "$PATCH" ] || return 0
    find "$PATCH" -maxdepth 1 -type f -name '[0-9][0-9][0-9][0-9]-*.patch' | LC_ALL=C sort
}

# Stampa: applicata | non-applicata | conflitto
stato_patch() {
    local p=$1
    if patch -p1 -R -F0 --dry-run -s -d "$AOSP" <"$p" >/dev/null 2>&1; then
        echo applicata
    elif patch -p1 -F0 --dry-run -s -d "$AOSP" <"$p" >/dev/null 2>&1; then
        echo non-applicata
    else
        echo conflitto
    fi
}

AZIONE=applica
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --aosp) [ $# -ge 2 ] || errore_uso "manca il valore di --aosp"; AOSP=$2; shift 2 ;;
        --stato) AZIONE=stato; shift ;;
        --verifica) AZIONE=verifica; shift ;;
        --elenco) AZIONE=elenco; shift ;;
        --togli) AZIONE=togli; shift ;;
        *) errore_uso "argomento sconosciuto: $1" ;;
    esac
done

[ -d "$AOSP/external" ] || { echo "applica-patch.sh: $AOSP non sembra un albero AOSP" >&2; exit 1; }
command -v patch >/dev/null 2>&1 || { echo "applica-patch.sh: comando mancante: patch" >&2; exit 1; }
mapfile -t PATCHES < <(elenco_patch)
[ "${#PATCHES[@]}" -gt 0 ] || { echo "applica-patch.sh: nessuna patch in $PATCH" >&2; exit 1; }

case $AZIONE in
    elenco)
        for p in "${PATCHES[@]}"; do
            sed -n 's#^+++ b/##p' "$p" | sed "s#^#$(basename "$p"): #"
        done
        ;;
    stato)
        for p in "${PATCHES[@]}"; do
            echo "$(stato_patch "$p")  $(basename "$p")"
        done
        ;;
    verifica)
        mancano=0
        for p in "${PATCHES[@]}"; do
            s=$(stato_patch "$p")
            if [ "$s" != applicata ]; then
                echo "$s  $(basename "$p")" >&2
                mancano=$((mancano + 1))
            fi
        done
        [ "$mancano" -eq 0 ] || { echo "applica-patch.sh: $mancano patch non applicate" >&2; exit 1; }
        echo "tutte le ${#PATCHES[@]} patch sono applicate"
        ;;
    applica)
        for p in "${PATCHES[@]}"; do
            s=$(stato_patch "$p")
            case $s in
                applicata) echo "gia' applicata: $(basename "$p")" ;;
                non-applicata)
                    patch -p1 -F0 --no-backup-if-mismatch -s -d "$AOSP" <"$p"
                    echo "applicata: $(basename "$p")"
                    ;;
                *)
                    echo "applica-patch.sh: la patch $(basename "$p") non si applica a $AOSP (sorgenti cambiati?)" >&2
                    exit 1
                    ;;
            esac
        done
        ;;
    togli)
        for ((i = ${#PATCHES[@]} - 1; i >= 0; i--)); do
            p=${PATCHES[$i]}
            s=$(stato_patch "$p")
            case $s in
                applicata)
                    patch -p1 -R -F0 --no-backup-if-mismatch -s -d "$AOSP" <"$p"
                    echo "tolta: $(basename "$p")"
                    ;;
                non-applicata) echo "non era applicata: $(basename "$p")" ;;
                *)
                    echo "applica-patch.sh: la patch $(basename "$p") non si toglie da $AOSP" >&2
                    exit 1
                    ;;
            esac
        done
        ;;
esac
