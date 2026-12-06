#!/usr/bin/env bash
# Prepara i sorgenti del kernel Linux al tag fissato, in una copia di lavoro pulita (senza .git).
# Li chiama compila-kernel.sh quando kernel/src manca, e il passo kernel-sorgenti di ricostruisci.sh.
# Gira in primo piano (un clone con --depth 1 dura qualche minuto); non passa da coda-build.sh.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
# Versione fissata: stessi valori di KERNEL_TAG/KERNEL_COMMIT/KERNEL_URL nel file "versioni" [script]
# (ricostruisci.sh --a-secco controlla che coincidano; se si cambia uno, si cambia l'altro).
KERNEL_TAG="v7.3"
KERNEL_COMMIT="c03c1a14507dfaf8b856c2608f9ac216021fc222"
KERNEL_URL="https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git"
VERSIONE_ATTESA="7.3" # VERSION.PATCHLEVEL del Makefile
SRC=$LAVORO/kernel/src

usage() {
    cat <<'EOF2'
uso: scarica-sorgenti.sh [cartella]
     scarica-sorgenti.sh --help

Crea la copia di lavoro dei sorgenti del kernel (predefinita: /media/CHUWI-ANDROID/kernel/src):
  1. se la cartella ha gia' un Makefile, controlla che sia il kernel 7.3 e la riusa senza toccarla
     (per ripartire da zero: toglierla a mano prima);
  2. altrimenti clona da git.kernel.org il tag fissato (v7.3, git clone --depth 1), controlla che il
     commit sia quello atteso (c03c1a14507d...), copia i sorgenti senza .git (rsync) e lancia
     make mrproper (una compilazione fuori albero non tollera prodotti in albero).
Non applica le patch: lo fa compila-kernel.sh (kernel/patch/<gruppo>/*.patch).
Il clone temporaneo sta in /media/CHUWI-ANDROID/lavoro/kernel-tag.XXXXXX e si cancella da solo.
Ultima riga: SORGENTI KERNEL: SI | NO (motivo)

  [cartella]   dove creare la copia di lavoro (predefinita: /media/CHUWI-ANDROID/kernel/src)
  -h, --help   mostra questo aiuto
EOF2
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    -*) echo "scarica-sorgenti.sh: opzione sconosciuta: $1 (provare: scarica-sorgenti.sh --help)" >&2; exit 2 ;;
esac
[ $# -le 1 ] || { echo "scarica-sorgenti.sh: troppi parametri" >&2; exit 2; }
[ $# -eq 0 ] || SRC=$1

passo="errore imprevisto"
tmp=""
finale=0
rc=0 # dichiarata qui perche' la legge il trap di uscita
trap 'rc=$?
      [ -z "$tmp" ] || rm -rf "$tmp"
      if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then echo "SORGENTI KERNEL: NO ($passo)"; fi' EXIT

for c in git rsync make; do
    passo="comando mancante: $c (lanciare dopo-riavvio.sh)"
    command -v "$c" >/dev/null 2>&1
done

if [ -f "$SRC/Makefile" ]; then
    passo="la cartella $SRC non e' il kernel $VERSIONE_ATTESA"
    v=$(sed -n 's/^\(VERSION\|PATCHLEVEL\) = //p' "$SRC/Makefile" | head -n 2 | paste -sd.)
    [ "$v" = "$VERSIONE_ATTESA" ]
    echo "$SRC gia' presente ($v): la riuso. Per ripartire da zero: toglierla a mano prima."
else
    passo="cartella $LAVORO/lavoro non trovata (lanciare dopo-riavvio.sh)"
    mkdir -p "$LAVORO/lavoro"
    tmp=$(mktemp -d "$LAVORO/lavoro/kernel-tag.XXXXXX")
    passo="clone del tag $KERNEL_TAG da $KERNEL_URL (rete?)"
    echo "Clono $KERNEL_TAG da $KERNEL_URL (--depth 1)"
    git clone -q --depth 1 -b "$KERNEL_TAG" "$KERNEL_URL" "$tmp/linux"
    passo="il tag $KERNEL_TAG non e' il commit atteso $KERNEL_COMMIT"
    [ "$(git -C "$tmp/linux" rev-parse HEAD)" = "$KERNEL_COMMIT" ]
    passo="copia dei sorgenti in $SRC"
    mkdir -p "$SRC"
    rsync -a --exclude=/.git "$tmp/linux/" "$SRC/"
    passo="make mrproper in $SRC"
    make -C "$SRC" mrproper
    echo "$SRC creato dal tag $KERNEL_TAG ($KERNEL_COMMIT)"
fi
finale=1
echo "SORGENTI KERNEL: SI"
