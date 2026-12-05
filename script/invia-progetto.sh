#!/usr/bin/env bash
# Passo unico dalla copia git (tablet o altro clone) al server: `git push server main` verso il repository
# /media/CHUWI-ANDROID/progetto (receive.denyCurrentBranch=updateInstead: la copia di lavoro del server si
# aggiorna da sola), poi scrive progetto/.versione e lancia sul server sincronizza.sh, che porta la copia del
# progetto nelle posizioni da cui si lanciano script e build (aosp/..., script/, kernel/, dopo-riavvio.sh).
# Se gira sul server stesso (esiste /media/CHUWI-ANDROID/progetto/.git) non c'e' nulla da spingere: scrive
# .versione e lancia sincronizza.sh in locale. Ultima riga: COPIE: SI/NO.
set -Eeuo pipefail

SERVER=${CHUWI_SERVER:-nicfio@192.168.0.2}
REMOTO=${CHUWI_REMOTO:-server}   # nome del remote git che punta al server
DEST=/media/CHUWI-ANDROID/progetto
LAVORO=/media/CHUWI-ANDROID

usage() {
    cat <<'EOF'
uso: invia-progetto.sh [--prova] [--senza-sincronizza] [--forza]
     invia-progetto.sh --help

Dal clone git (remote "server" = ssh://192.168.0.2/media/CHUWI-ANDROID/progetto, variabile CHUWI_SERVER per
l'utente@indirizzo ssh, CHUWI_REMOTO per il nome del remote): `git push server main`, poi scrive
progetto/.versione sul server e lancia sincronizza.sh (copia nelle posizioni in uso: sorgenti AOSP, script/,
kernel/, dopo-riavvio.sh; NON src/, out/, esterni/ del kernel) e la sua verifica.
Si rifiuta se ci sono modifiche non committate nei file tracciati (il push porta solo i commit): prima si
committa, oppure --forza spinge lo stesso i commit esistenti.
  --prova              mostra i commit che verrebbero spinti (git log server/main..main); non spinge e non sincronizza
  --senza-sincronizza  spinge ma non lancia sincronizza.sh
  --forza              spinge anche con modifiche non committate (restano fuori dal push)
Sul server (sessione che gira in /media/CHUWI-ANDROID/progetto): non c'e' nulla da spingere, lo script scrive
.versione e lancia sincronizza.sh in locale (equivale a lanciare script/sincronizza.sh dalla cartella progetto).
Dopo l'invio check-capitolo-1.sh controlla (sincronizza.sh --verifica) che le copie in uso coincidano con
la copia del progetto; una prova va fatta solo con copie allineate.
EOF
}

PROVA=0
SINCRONIZZA=1
FORZA=0
for a in "$@"; do
    case $a in
        -h | --help) usage; exit 0 ;;
        --prova) PROVA=1 ;;
        --senza-sincronizza) SINCRONIZZA=0 ;;
        --forza) FORZA=1 ;;
        --tutto) ;; # compatibilita': non fa piu' nulla
        *) echo "invia-progetto.sh: argomento sconosciuto: $a (provare --help)" >&2; exit 2 ;;
    esac
done

RISULTATO="COPIE: NO"
trap 'rc=$?; echo "$RISULTATO"; [ "$rc" -ne 0 ] || [ "$RISULTATO" = "COPIE: SI" ] || exit 1' EXIT

# Sul server: la copia del progetto e' gia' qui.
if [ -d "$DEST/.git" ]; then
    echo "sul server: niente push, sincronizzo la copia locale"
    if [ "$PROVA" -eq 1 ]; then
        echo "(prova: non e' stato sincronizzato nulla)"
        RISULTATO="COPIE: SI"
        exit 0
    fi
    modificato=""
    if [ -n "$(git -C "$DEST" status --porcelain --untracked-files=no)" ]; then modificato=" (con modifiche non committate)"; fi
    echo "commit $(git -C "$DEST" rev-parse HEAD)$modificato, $(date '+%F %T')" >"$DEST/.versione"
    echo "versione: $(cat "$DEST/.versione")"
    if [ "$SINCRONIZZA" -eq 1 ]; then
        "$DEST/script/sincronizza.sh" | tail -n 3
        verifica=$("$LAVORO/script/sincronizza.sh" --verifica | tail -n 1)
        echo "$verifica"
        case $verifica in *"COPIE: SI"*) RISULTATO="COPIE: SI" ;; *) RISULTATO="COPIE: NO" ;; esac
    else
        RISULTATO="COPIE: SI"
    fi
    exit 0
fi

RADICE=$(git -C "$(dirname "$(readlink -f "$0")")" rev-parse --show-toplevel)
git -C "$RADICE" remote get-url "$REMOTO" >/dev/null 2>&1 || {
    echo "invia-progetto.sh: manca il remote git '$REMOTO' (git remote add $REMOTO ssh://192.168.0.2$DEST)" >&2
    exit 1
}

if [ "$PROVA" -eq 1 ]; then
    git -C "$RADICE" fetch --quiet "$REMOTO" || echo "AVVISO: fetch da $REMOTO fallito, l'elenco puo' essere vecchio" >&2
    echo "commit che verrebbero spinti ($REMOTO/main..main):"
    git -C "$RADICE" log --oneline "$REMOTO/main..main" | sed 's/^/   /'
    echo "(prova: non e' stato inviato nulla)"
    RISULTATO="COPIE: SI"
    exit 0
fi

modificato=""
if [ -n "$(git -C "$RADICE" status --porcelain --untracked-files=no)" ]; then
    if [ "$FORZA" -eq 0 ]; then
        echo "invia-progetto.sh: ci sono modifiche non committate nei file tracciati: committare, o usare --forza" >&2
        git -C "$RADICE" status --short --untracked-files=no >&2
        exit 1
    fi
    modificato=" (con modifiche non committate)"
fi

git -C "$RADICE" push "$REMOTO" main
VERSIONE="commit $(git -C "$RADICE" rev-parse HEAD)$modificato, $(date '+%F %T')"
ssh -o BatchMode=yes "$SERVER" "cat >'$DEST/.versione'" <<<"$VERSIONE"
echo "inviato: $VERSIONE"
if [ "$SINCRONIZZA" -eq 1 ]; then
    verifica=$(ssh -o BatchMode=yes "$SERVER" "$DEST/script/sincronizza.sh | tail -n 3 >&2; $LAVORO/script/sincronizza.sh --verifica | tail -n 1")
    echo "$verifica"
    case $verifica in *"COPIE: SI"*) RISULTATO="COPIE: SI" ;; *) RISULTATO="COPIE: NO" ;; esac
else
    RISULTATO="COPIE: SI"
fi
