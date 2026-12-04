#!/usr/bin/env bash
# Passo unico dalla copia git (tablet) al server: invia i file tracciati di device/, grafica/, avvio/,
# patch-aosp/, script/, kernel/, app/prova-esc, app/vlc, app/browser, app/primo-avvio e app/scatola-nera alla copia del progetto sul server
# (/media/CHUWI-ANDROID/progetto, con rsync --delete sul server per ogni cartella: i file tolti da git spariscono)
# e poi lancia sul server sincronizza.sh, che porta la copia del progetto nelle posizioni da cui si
# lanciano script e build (aosp/..., script/, kernel/, dopo-riavvio.sh). Da lanciare sul tablet (o dove
# sta il repository), dalla radice o da qualsiasi cartella del repository. Solo testo, pochi file.
set -Eeuo pipefail

SERVER=${CHUWI_SERVER:-nicfio@192.168.0.2}
DEST=/media/CHUWI-ANDROID/progetto
# Cartelle inviate. NON si inviano (non servono al server): analisi/, prove/ (schermate) e i documenti.
# app/browser si invia dal 2026-12-04 (i suoi APK stanno in prebuilt/, fuori da git); app/primo-avvio dal
# 2026-12-04 (compilato e provato; entra nell'immagine solo con CHUWI_PRIMO_AVVIO=1, vedi il suo frammento);
# app/scatola-nera dal 2026-12-04 (scatola nera delle chiavette di sviluppo, vedi il suo LEGGIMI.md).
CARTELLE=(device grafica avvio patch-aosp script kernel live hal)
APP=(prova-esc vlc browser primo-avvio scatola-nera)

usage() {
    cat <<'EOF'
uso: invia-progetto.sh [--prova] [--senza-sincronizza] [--tutto]
     invia-progetto.sh --help

Invia al server (nicfio@192.168.0.2, variabile CHUWI_SERVER per cambiarlo) i file TRACCIATI da git delle
cartelle device/ grafica/ avvio/ patch-aosp/ script/ kernel/, app/prova-esc, app/vlc, app/browser, app/primo-avvio e app/scatola-nera, nella copia del progetto
/media/CHUWI-ANDROID/progetto (rsync --delete per cartella), scrive progetto/.versione (commit e se c'erano
modifiche non committate) e lancia sincronizza.sh sul server: copia nelle posizioni in uso (sorgenti AOSP,
script/, kernel/, dopo-riavvio.sh; NON src/, out/, esterni/ del kernel).
  --prova              rsync -n sul server: mostra che cosa cambierebbe nella copia del progetto, non invia ne' sincronizza
  --senza-sincronizza  invia ma non lancia sincronizza.sh
  --tutto              (resta per compatibilita': ora tutte le app sopra sono gia' inviate)
Dopo l'invio check-capitolo-1.sh controlla (sincronizza.sh --verifica) che le copie in uso coincidano con
la copia del progetto; una prova va fatta solo con copie allineate.
EOF
}

PROVA=0
SINCRONIZZA=1
for a in "$@"; do
    case $a in
        -h | --help) usage; exit 0 ;;
        --prova) PROVA=1 ;;
        --senza-sincronizza) SINCRONIZZA=0 ;;
        --tutto) ;;
        *) echo "invia-progetto.sh: argomento sconosciuto: $a (provare --help)" >&2; exit 2 ;;
    esac
done

RADICE=$(git -C "$(dirname "$(readlink -f "$0")")" rev-parse --show-toplevel)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Elenco dei file tracciati delle cartelle scelte
ELENCO=()
for c in "${CARTELLE[@]}"; do ELENCO+=("$c"); done
for a in "${APP[@]}"; do ELENCO+=("app/$a"); done
modificato=""
if [ -n "$(git -C "$RADICE" status --porcelain -- "${ELENCO[@]}")" ]; then modificato=" (con modifiche non committate)"; fi
echo "commit $(git -C "$RADICE" rev-parse HEAD)$modificato, $(date '+%F %T')" >"$TMP/.versione"
git -C "$RADICE" ls-files -z -- "${ELENCO[@]}" >"$TMP/elenco.z"

# Un solo flusso tar verso il server (il tablet non ha rsync), estratto in una cartella temporanea del server;
# poi, sul server, rsync --delete cartella per cartella verso la copia del progetto.
ATTESA=/media/CHUWI-ANDROID/lavoro/invio-progetto
RSYNC_OPZ="-a --delete --itemize-changes --exclude=*.swp --exclude=*~"
[ "$PROVA" -eq 0 ] || RSYNC_OPZ="$RSYNC_OPZ -n"
{ tar -C "$RADICE" --null -T "$TMP/elenco.z" --ignore-failed-read -cf - 2>/dev/null; } >"$TMP/invio.tar"
# il file .versione va nello stesso flusso
tar -C "$TMP" -rf "$TMP/invio.tar" .versione
ssh -o BatchMode=yes "$SERVER" "rm -rf '$ATTESA' && mkdir -p '$ATTESA' && tar -C '$ATTESA' -xf -" <"$TMP/invio.tar"
for c in "${ELENCO[@]}"; do
    echo "== $c"
    ssh -o BatchMode=yes "$SERVER" "if [ -d '$ATTESA/$c' ]; then mkdir -p '$DEST/$c' && rsync $RSYNC_OPZ '$ATTESA/$c'/ '$DEST/$c'/ | grep -E '^[<>c*]' | sed 's/^/   /' || true; else echo '   (nessun file tracciato)'; fi"
done
if [ "$PROVA" -eq 0 ]; then
    ssh -o BatchMode=yes "$SERVER" "cp '$ATTESA/.versione' '$DEST/.versione'; rm -rf '$ATTESA'"
    echo "inviato: $(cat "$TMP/.versione")"
    if [ "$SINCRONIZZA" -eq 1 ]; then
        ssh -o BatchMode=yes "$SERVER" "$DEST/script/sincronizza.sh | tail -n 3; /media/CHUWI-ANDROID/script/sincronizza.sh --verifica | tail -n 1"
    fi
else
    ssh -o BatchMode=yes "$SERVER" "rm -rf '$ATTESA'"
    echo "(prova: non e' stato inviato nulla)"
fi
