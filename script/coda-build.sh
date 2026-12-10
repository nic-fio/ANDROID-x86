#!/usr/bin/env bash
# Esegue un comando tenendo il lucchetto di build del server: una sola compilazione alla volta.
# Se il lucchetto è occupato aspetta in fila (o esce subito con --subito).
# Da lanciare sul server come utente nicfio.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
NOME=coda-build
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/build.lock
INFO=$LOG/build.lock.info   # chi tiene il lucchetto: etichetta, da quando, pid

usage() {
    cat <<'EOF'
uso: coda-build.sh [--subito] <etichetta> -- <comando...>

Esegue il comando tenendo un lucchetto (flock) su /media/CHUWI-ANDROID/log/build.lock,
così sul server gira una sola compilazione alla volta.

  <etichetta>   nome breve di chi lancia il comando (compare in coda e nel registro)
  --subito      se il lucchetto è occupato esce subito con errore (codice 75)
                invece di aspettare in fila
  -h, --help    mostra questo aiuto

Se il lucchetto è occupato, dice chi lo tiene (file build.lock.info accanto al lucchetto).
Il comando parte sempre dentro la cartella dei sorgenti AOSP (/media/CHUWI-ANDROID/aosp), da
qualunque cartella si lanci coda-build.sh: i percorsi relativi vanno scritti a partire da li'
(es. vendor/chuwiandroid/patch-aosp/applica-patch.sh).
Il comando eredita l'ambiente, piu' CHUWI_CODA_BUILD=<pid della coda> (prepara-tablet.sh lo usa per non fermarsi sul lucchetto del job stesso). Il resto dell'ambiente (per esempio OUT_DIR=out-zero per una build in una cartella di uscita
separata, vedi compila.sh).
Il comando scrive dove scriveva (stdout/stderr); i messaggi di questo script vanno su
stderr e nel registro /media/CHUWI-ANDROID/log/coda-build-<AAAA-MM-GG-HHMM>.log.
Stato dell'ultimo comando eseguito: /media/CHUWI-ANDROID/log/coda-build.stato.
Codice d'uscita: quello del comando (2 = uso errato, 75 = lucchetto occupato con --subito).
EOF
}

errore_uso() {
    echo "coda-build.sh: $1" >&2
    echo "provare: coda-build.sh --help" >&2
    exit 2
}

subito=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --subito) subito=1; shift ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) break ;;
    esac
done
[ $# -ge 1 ] || errore_uso "manca l'etichetta"
etichetta=${1//$'\n'/ }
shift
[ "${1:-}" = "--" ] || errore_uso "dopo l'etichetta serve '--' seguito dal comando"
shift
[ $# -gt 0 ] || errore_uso "manca il comando dopo '--'"

[ -d "$LOG" ] || { echo "coda-build.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }

[ -d "$AOSP" ] || { echo "coda-build.sh: cartella dei sorgenti $AOSP non trovata" >&2; exit 1; }

REG=$LOG/$NOME-$(date +%F-%H%M).log
say() { # messaggio su stderr e nel registro
    local m
    m="[$(date +%T)] [$etichetta] $*"
    echo "$m" >&2
    echo "$m" >>"$REG"
}

# --- Lucchetto ---
exec 9>>"$LUCCHETTO"
if ! flock -n 9; then
    chi=$(cat "$INFO" 2>/dev/null || true)
    if [ -z "$chi" ]; then # il detentore potrebbe non aver ancora scritto il file
        sleep 1
        chi=$(cat "$INFO" 2>/dev/null || true)
    fi
    say "lucchetto di build occupato da: ${chi:-sconosciuto}"
    if [ "$subito" -eq 1 ]; then
        say "--subito: non aspetto, esco"
        exit 75
    fi
    say "aspetto in fila..."
    flock 9
fi

# Da qui il lucchetto è nostro.
passo="errore imprevisto"
finale=0
trap 'if [ "$finale" -eq 0 ]; then rm -f "$INFO"; echo "FALLITO: $passo" >"$STATO"; fi' EXIT
trap 'passo="interrotto da segnale"; exit 143' TERM
trap 'passo="interrotto da segnale"; exit 130' INT

echo "$etichetta dal $(date '+%F %T') (pid $$)" >"$INFO"
echo "IN CORSO" >"$STATO"
say "lucchetto ottenuto, eseguo: $*"

rc=0
cd "$AOSP"
export CHUWI_CODA_BUILD=$$ # pid della coda; i comandi del job (es. prepara-tablet.sh) sanno che il lucchetto di build e' il loro
"$@" 9>&- || rc=$? # il comando non eredita il lucchetto

finale=1
rm -f "$INFO"
if [ "$rc" -eq 0 ]; then
    echo "FINITO OK" >"$STATO"
    say "comando terminato con successo"
else
    echo "FALLITO: comando terminato con codice $rc" >"$STATO"
    say "comando terminato con codice $rc"
fi
exit "$rc"
