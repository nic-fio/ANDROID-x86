#!/usr/bin/env bash
# Compila il kernel Linux 7.3 per Android sul server di compilazione (fuori albero).
# Da lanciare sul server come utente nicfio. Si stacca in background e ritorna subito.
# NON passa da coda-build.sh: il server ha la RAM e i processori da dividere con altre build,
# per questo i lavori sono pochi (predefinito 6) e a priorita' bassa (nice).
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin # depmod sta li', e non sempre e' nel PATH di un utente normale

LAVORO=/media/CHUWI-ANDROID
KERNEL=$LAVORO/kernel
SRC=$KERNEL/src
OUT=$KERNEL/out
MODULI=$OUT/moduli
ORIGINE=/media/CHUWI-KERNEL/linux-7.3 # di un altro progetto: solo lettura
LOG=$LAVORO/log
NOME=compila-kernel
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
LAVORI_PREDEFINITI=6
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
BASE=$DIR/base.config
FRAMMENTO=$DIR/android.config
CONTROLLO=$DIR/controlla-config.sh

usage() {
    cat <<'EOF'
uso: compila-kernel.sh [lavori]
     compila-kernel.sh --stato
     compila-kernel.sh --help

Compila il kernel in /media/CHUWI-ANDROID/kernel/out (fuori albero, sorgenti in .../kernel/src):
  1. unisce base.config e android.config con scripts/kconfig/merge_config.sh, poi olddefconfig;
  2. lancia controlla-config.sh sulla configurazione finale (se non e' OK si ferma);
  3. compila bzImage e i moduli (make -j<lavori>, a priorita' nice 10);
  4. installa i moduli, non compressi, in .../kernel/out/moduli (INSTALL_MOD_PATH);
  5. scrive tempo impiegato, dimensioni e versione (make kernelrelease).
Non passa da coda-build.sh. Si stacca in background e ritorna subito.

  [lavori]     numero di lavori paralleli (predefinito: 6)
  --stato      stampa lo stato attuale e le ultime righe del registro
  -h, --help   mostra questo aiuto

Prodotti: .../kernel/out/arch/x86/boot/bzImage, .../kernel/out/.config, .../kernel/out/moduli/
Registro: /media/CHUWI-ANDROID/log/compila-kernel-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/compila-kernel.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "compila-kernel.sh: $1" >&2
    echo "provare: compila-kernel.sh --help" >&2
    exit 2
}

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
    local ultimo
    ultimo=$(ls -1 "$LOG"/$NOME-*.log 2>/dev/null | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

# Copia di lavoro dei sorgenti, se manca (l'origine non si tocca; senza .git e senza i
# prodotti di una compilazione in albero, che impedirebbero la compilazione fuori albero).
prepara_sorgenti() {
    [ -f "$SRC/Makefile" ] && return 0
    [ -f "$ORIGINE/Makefile" ] || { echo "sorgenti assenti: ne' $SRC ne' $ORIGINE" >&2; return 1; }
    mkdir -p "$SRC"
    rsync -a --exclude=/.git "$ORIGINE/" "$SRC/"
    make -C "$SRC" mrproper
}

# --- Lavoratore (parte staccato in background) ---
lavoratore() {
    local lavori=$1 inizio=$SECONDS
    passo="errore imprevisto"
    riga_err=""
    finale=0
    trap 'riga_err=" (riga $LINENO)"' ERR
    rc=0 # dichiarata qui perche' la legge il trap di uscita
    trap 'rc=$?
          if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
              echo "FALLITO: ${passo}${riga_err}" >"$STATO"
              echo "[$(date +%T)] FALLITO: ${passo}${riga_err}"
          fi' EXIT

    echo "=== compila-kernel.sh: lavori $lavori, inizio $(date '+%F %T') ==="

    passo="preparazione dei sorgenti"
    prepara_sorgenti

    passo="unione delle configurazioni"
    mkdir -p "$OUT"
    "$SRC/scripts/kconfig/merge_config.sh" -m -O "$OUT" "$BASE" "$FRAMMENTO"
    passo="make olddefconfig"
    nice -n 10 make -C "$SRC" O="$OUT" olddefconfig

    passo="configurazione non conforme ai requisiti (vedere le righe MANCA nel registro)"
    echo "=== controlla-config.sh ==="
    "$CONTROLLO" "$OUT/.config"

    passo="compilazione di bzImage e dei moduli"
    echo "=== make -j$lavori bzImage modules ==="
    nice -n 10 make -C "$SRC" O="$OUT" -j"$lavori" bzImage modules
    local release
    release=$(make -s -C "$SRC" O="$OUT" kernelrelease)

    passo="installazione dei moduli"
    echo "=== installazione dei moduli in $MODULI ==="
    rm -rf "$MODULI"
    nice -n 10 make -C "$SRC" O="$OUT" -j"$lavori" INSTALL_MOD_PATH="$MODULI" modules_install

    passo="verifica dei prodotti"
    local compressi nmoduli
    compressi=$(find "$MODULI" -type f \( -name '*.ko.zst' -o -name '*.ko.xz' -o -name '*.ko.gz' \) | wc -l)
    nmoduli=$(find "$MODULI" -type f -name '*.ko' | wc -l)
    [ -f "$OUT/arch/x86/boot/bzImage" ]
    [ "$compressi" -eq 0 ]

    local durata=$((SECONDS - inizio))
    echo "=== FINE ==="
    printf 'Tempo impiegato: %dh %02dm %02ds\n' $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    echo "Versione (kernelrelease): $release"
    echo "bzImage: $(du -h "$OUT/arch/x86/boot/bzImage" | cut -f1) in $OUT/arch/x86/boot/bzImage"
    echo "Moduli: $nmoduli (compressi: $compressi), $(du -sh "$MODULI" | cut -f1) in $MODULI"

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
lavori=${1:-$LAVORI_PREDEFINITI}
[[ "$lavori" =~ ^[0-9]+$ ]] && [ "$lavori" -ge 1 ] || errore_uso "numero di lavori non valido: $lavori"

[ -d "$LOG" ] || { echo "compila-kernel.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
for f in "$BASE" "$FRAMMENTO" "$CONTROLLO" "$DIR/eccezioni.txt"; do
    [ -f "$f" ] || { echo "compila-kernel.sh: file mancante: $f" >&2; exit 1; }
done
for c in make gcc flex bison bc rsync depmod python3; do
    command -v "$c" >/dev/null 2>&1 || { echo "compila-kernel.sh: comando mancante: $c (lanciare dopo-riavvio.sh)" >&2; exit 1; }
done

# Il lucchetto resta aperto (fd 8) e viene ereditato dal lavoratore: vale finche' lui vive.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "compila-kernel.sh: una compilazione del kernel e' gia' in corso (vedere: compila-kernel.sh --stato)" >&2
    exit 1
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
setsid nohup bash "$SELF" --interno "$lavori" >>"$REG" 2>&1 </dev/null &
echo "Compilazione del kernel avviata in background (lavori $lavori, pid $!)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
