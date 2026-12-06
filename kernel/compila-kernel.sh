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
SCARICA=$DIR/scarica-sorgenti.sh  # clona il tag fissato da git.kernel.org se kernel/src manca
PATCH=$DIR/patch                  # kernel/patch/<gruppo>/*.patch, applicate in ordine alfabetico
STATO_PATCH=$SRC/.chuwi-patch     # copie delle patch applicate a $SRC, nell'ordine (serve a rifare/disfare)

usage() {
    cat <<'EOF'
uso: compila-kernel.sh [lavori]
     compila-kernel.sh --stato
     compila-kernel.sh --help

Compila il kernel in /media/CHUWI-ANDROID/kernel/out (fuori albero, sorgenti in .../kernel/src):
  0. se .../kernel/src manca, lo crea con scarica-sorgenti.sh (accanto allo script): clone del tag
     fissato (v7.3) da git.kernel.org, senza dipendere da altre cartelle del server;
     poi applica a .../kernel/src, in ordine, tutte le patch di patch/*/*.patch (accanto allo script).
     E' ripetibile: se l'insieme delle patch non e' cambiato non fa nulla; se e' cambiato disfa
     quelle gia' applicate e rifa tutto. Se una patch non si applica si ferma con l'errore;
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

# Copia di lavoro dei sorgenti, se manca: la crea scarica-sorgenti.sh dal tag fissato di git.kernel.org
# (senza .git e senza i prodotti di una compilazione in albero, che impedirebbero quella fuori albero).
prepara_sorgenti() {
    [ -f "$SRC/Makefile" ] && return 0
    bash "$SCARICA" "$SRC"
}

# Elenco delle patch da applicare: patch/<gruppo>/<file>.patch, in ordine di gruppo e di nome.
# (Le sottocartelle piu' profonde, come patch/fotocamere/originali/, non contano.)
elenco_patch() {
    [ -d "$PATCH" ] || return 0
    find "$PATCH" -mindepth 2 -maxdepth 2 -type f -name '*.patch' | LC_ALL=C sort
}

nome_stato() { # numero, percorso della patch
    printf '%03d-%s-%s' "$1" "$(basename "$(dirname "$2")")" "$(basename "$2")"
}

# Applica a $SRC tutte le patch di $PATCH, in ordine, in modo ripetibile. Le copie delle patch
# applicate stanno in $STATO_PATCH: se l'insieme e' identico non si fa nulla, altrimenti si
# disfano (in ordine inverso, git apply -R) e si applicano le nuove. Se non si riesce a
# disfarle si rifa la copia di lavoro da zero. Ogni patch e' tutto-o-niente (git apply).
applica_patch() {
    export GIT_CEILING_DIRECTORIES=$KERNEL # git apply non deve cercare un repository sopra src
    local nuove=() vecchie=() p i uguali=1
    mapfile -t nuove < <(elenco_patch)
    if [ -d "$STATO_PATCH" ]; then
        mapfile -t vecchie < <(ls -1 "$STATO_PATCH" | LC_ALL=C sort)
    fi
    if [ "${#nuove[@]}" -ne "${#vecchie[@]}" ]; then
        uguali=0
    else
        for i in "${!nuove[@]}"; do
            if [ "${vecchie[$i]}" != "$(nome_stato $((i + 1)) "${nuove[$i]}")" ] ||
                ! cmp -s "${nuove[$i]}" "$STATO_PATCH/${vecchie[$i]}"; then
                uguali=0
                break
            fi
        done
    fi
    if [ "$uguali" -eq 1 ]; then
        echo "Patch: ${#nuove[@]} gia' applicate a $SRC, niente da fare"
        return 0
    fi

    if [ "${#vecchie[@]}" -gt 0 ]; then
        echo "Patch: l'insieme e' cambiato, disfo le ${#vecchie[@]} gia' applicate"
        for ((i = ${#vecchie[@]} - 1; i >= 0; i--)); do
            if git -C "$SRC" apply -R "$STATO_PATCH/${vecchie[$i]}"; then
                rm -f "$STATO_PATCH/${vecchie[$i]}"
            else
                echo "Patch: impossibile disfare ${vecchie[$i]}: rifaccio la copia di lavoro da zero" >&2
                [ -n "$SRC" ] && rm -rf "$SRC"
                prepara_sorgenti
                break
            fi
        done
        rm -rf "$STATO_PATCH"
    fi

    mkdir -p "$STATO_PATCH"
    for i in "${!nuove[@]}"; do
        p=${nuove[$i]}
        echo "Patch: applico ${p#"$DIR"/}"
        passo="la patch ${p#"$DIR"/} non si applica ai sorgenti in $SRC (vedere l'errore sopra nel registro; se kernel/src viene da una copia vecchia con modifiche gia' dentro, toglierlo a mano e rilanciare)"
        git -C "$SRC" apply --whitespace=nowarn "$p"
        cp "$p" "$STATO_PATCH/$(nome_stato $((i + 1)) "$p")"
    done
    echo "Patch: ${#nuove[@]} applicate"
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

    passo="applicazione delle patch"
    applica_patch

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
    nice -n 10 make -C "$SRC" O="$OUT" -j"$lavori" INSTALL_MOD_PATH="$MODULI" INSTALL_MOD_STRIP=1 modules_install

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
for c in make gcc flex bison bc rsync depmod python3 git; do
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
