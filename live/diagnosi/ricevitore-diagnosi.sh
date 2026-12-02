#!/usr/bin/env bash
# Ricevitore dei registri del tablet (binario 2-C, fase 2.2). Da lanciare sul server come utente
# nicfio: resta in attesa (in background) che il tablet, avviato con chuwi.diagnosi=1, si colleghi
# e salva tutto in /media/CHUWI-ANDROID/log/tablet/<data-ora>/. Il lavoro vero lo fa ricevitore.py
# (stessa cartella di questo script).
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
DIR=$(dirname "$(readlink -f "$0")")
PORTA=${DIAGNOSI_PORTA:-8765}
PORTA_ADB=${DIAGNOSI_PORTA_ADB:-5586}
CARTELLA=${DIAGNOSI_CARTELLA:-$LOG/tablet}
NOME=ricevitore-diagnosi
PIDFILE=${DIAGNOSI_PIDFILE:-$LOG/$NOME.pid}
STATO=${PIDFILE%.pid}.stato

usage() {
    cat <<'EOF'
uso: ricevitore-diagnosi.sh [--porta N] [--porta-adb N] [--cartella DIR] [--primo-piano]
     ricevitore-diagnosi.sh --stato
     ricevitore-diagnosi.sh --ferma
     ricevitore-diagnosi.sh --help

Resta in ascolto (in background) sulla porta 8765 dei registri inviati dal tablet avviato con
chuwi.diagnosi=1 (tethering USB del telefono, o qualunque rete che arrivi a questo server) e li
salva in /media/CHUWI-ANDROID/log/tablet/<AAAA-MM-GG-HHMMSS>/ (una cartella per avvio del tablet):
  kmsg.log    log del kernel (/dev/kmsg: "livello,numero,microsecondi,-;messaggio")
  logcat.log  logcat di tutti i buffer, quando il sistema e' abbastanza avanti
  stato.log   istantanee ogni 15 s (proprieta' di avvio, servizi, montaggi, rete)
  diag.log    eventi del servizio di diagnosi sul tablet
  pstore.txt  registri dell'avvio precedente, se il kernel li aveva salvati
  info.txt    primo contatto e provenienza
Il ricevitore ricompone i blocchi per offset: si puo' fermare e rilanciare senza perdere nulla.
Ponte adb (facoltativo): quando il tablet ha adb in rete, dal server
  adb connect 127.0.0.1:5586
raggiunge il tablet attraverso il collegamento che il tablet stesso ha aperto.

  --porta N       porta TCP in ascolto (predefinita 8765; anche DIAGNOSI_PORTA); il tablet la prende
                  da chuwi.diagnosi.server=IP:PORTA (predefinito 192.168.0.2:8765)
  --porta-adb N   porta locale del ponte adb (predefinita 5586)
  --cartella DIR  dove salvare le sessioni (predefinita .../log/tablet)
  --primo-piano   non va in background (Ctrl-C per fermare)
  --stato         dice se e' attivo e quali sessioni ha ricevuto
  --ferma         spegne il ricevitore
  -h, --help      questo aiuto

Registro: /media/CHUWI-ANDROID/log/ricevitore-diagnosi-<AAAA-MM-GG-HHMMSS>.log
Stato (una riga, in .../log/ricevitore-diagnosi.stato): IN ASCOLTO <porta> | FERMO
Il collegamento e' in chiaro, solo in LAN, e il ricevitore non chiede credenziali: i registri
contengono solo cio' che il tablet scrive in dmesg/logcat. Niente segreti nell'immagine.
EOF
}

errore_uso() {
    echo "ricevitore-diagnosi.sh: $1" >&2
    echo "provare: ricevitore-diagnosi.sh --help" >&2
    exit 2
}

attivo() {
    [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null
}

mostra_stato() {
    if attivo; then
        echo "Stato: IN ASCOLTO (pid $(cat "$PIDFILE"), $(cat "$STATO" 2>/dev/null || echo '?'))"
    else
        echo "Stato: FERMO"
    fi
    if [ -d "$CARTELLA" ]; then
        echo "Sessioni ricevute in $CARTELLA:"
        local d
        for d in "$CARTELLA"/*/; do
            [ -d "$d" ] || continue
            echo "  $(basename "$d")  $(du -sk "$d" | cut -f1) KiB  $(ls "$d" | tr '\n' ' ')"
        done
    fi
}

primo_piano=0
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --ferma)
            if attivo; then
                kill "$(cat "$PIDFILE")"
                rm -f "$PIDFILE"
                echo FERMO >"$STATO"
                echo "ricevitore fermato"
            else
                echo "il ricevitore non era attivo"
            fi
            exit 0
            ;;
        --porta) [ $# -ge 2 ] || errore_uso "--porta richiede un valore"; PORTA=$2; shift ;;
        --porta-adb) [ $# -ge 2 ] || errore_uso "--porta-adb richiede un valore"; PORTA_ADB=$2; shift ;;
        --cartella) [ $# -ge 2 ] || errore_uso "--cartella richiede un valore"; CARTELLA=$2; shift ;;
        --primo-piano) primo_piano=1 ;;
        *) errore_uso "parametro sconosciuto: $1" ;;
    esac
    shift
done

attivo && { echo "il ricevitore e' gia' attivo (pid $(cat "$PIDFILE")): usare --ferma" >&2; exit 1; }
mkdir -p "$LOG" "$CARTELLA"
comando=(python3 -I "$DIR/ricevitore.py" --porta "$PORTA" --porta-adb "$PORTA_ADB" --cartella "$CARTELLA")
if [ $primo_piano = 1 ]; then
    exec "${comando[@]}"
fi
REG=$LOG/$NOME-$(date +%F-%H%M%S).log
nohup "${comando[@]}" >"$REG" 2>&1 &
echo $! >"$PIDFILE"
sleep 1
if attivo; then
    echo "IN ASCOLTO sulla porta $PORTA" >"$STATO"
    echo "ricevitore avviato (pid $(cat "$PIDFILE")), porta $PORTA, registri in $CARTELLA; registro: $REG"
else
    echo "FERMO" >"$STATO"
    echo "ricevitore non partito, vedere $REG" >&2
    tail -n 5 "$REG" >&2 || true
    exit 1
fi
