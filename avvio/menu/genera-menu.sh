#!/usr/bin/env bash
# Genera la configurazione di systemd-boot con il menu di avvio: loader/loader.conf e una voce
# in loader/entries/ per ogni riga di voci.conf. Non scrive in nessun altro posto.
# Stampa su stdout i nomi dei file delle voci, uno per riga (per chi li deve copiare).
set -Eeuo pipefail
DIR=$(dirname "$(readlink -f "$0")")

usage() {
    cat <<'EOF'
uso: genera-menu.sh --out <cartella> --cmdline <testo> [--titolo T] [--timeout SEC] [--voci FILE]
     genera-menu.sh --help

Scrive <cartella>/loader/loader.conf e <cartella>/loader/entries/<id>.conf, una voce per ogni
riga di voci.conf (predefinito: quello accanto a questo script; formato: identificativo|titolo|parametri, dove
"@TITOLO@" nel titolo e' il titolo base). Ogni voce usa i file
/android/bzImage e /android/ramdisk.img della partizione EFI e la riga di comando
"<parametri della voce> <--cmdline>": i parametri di crea-immagine.sh arrivano quindi intatti
al kernel e, venendo dopo quelli della voce, un --cmdline (es. chuwi.live=ram) li scavalca: lo stadio
zero prende l'ULTIMA occorrenza di chuwi.live. Con timeout 0 il menu non si vede e parte la voce
predefinita; si apre tenendo premuto un tasto all'avvio (con timeout > 0 il conto si ferma al primo tasto).
  --titolo T     titolo base delle voci (predefinito: CHUWI-ANDROID); le voci sono "T" e "Installa T"
  --timeout SEC  attesa prima dell'avvio della voce predefinita (predefinito: 0 = menu nascosto)
EOF
}

out=""
cmdline=""
titolo="CHUWI-ANDROID"
timeout_menu=0
voci=$DIR/voci.conf
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --out | --cmdline | --titolo | --timeout | --voci)
            [ $# -ge 2 ] || { echo "genera-menu.sh: manca il valore dopo $1" >&2; exit 2; }
            case "$1" in
                --out) out=$2 ;;
                --cmdline) cmdline=$2 ;;
                --titolo) titolo=$2 ;;
                --timeout) timeout_menu=$2 ;;
                --voci) voci=$2 ;;
            esac
            shift 2
            ;;
        *) echo "genera-menu.sh: parametro sconosciuto: $1" >&2; exit 2 ;;
    esac
done
[ -n "$out" ] || { echo "genera-menu.sh: manca --out" >&2; exit 2; }
[[ "$timeout_menu" =~ ^[0-9]+$ ]] || { echo "genera-menu.sh: --timeout non valido: $timeout_menu" >&2; exit 2; }
[ -r "$voci" ] || { echo "genera-menu.sh: voci non trovate: $voci" >&2; exit 1; }

mkdir -p "$out/loader/entries"
n=0
primo=""
while IFS='|' read -r id titolo_voce parametri; do
    case "$id" in "" | \#*) continue ;; esac
    [[ "$id" =~ ^[a-z0-9-]+$ ]] || { echo "genera-menu.sh: identificativo non valido: $id" >&2; exit 1; }
    n=$((n + 1))
    [ -n "$primo" ] || primo=$id
    {
        echo "title   ${titolo_voce//@TITOLO@/$titolo}"
        echo "sort-key $(printf '%02d' "$n")"
        echo "linux   /android/bzImage"
        echo "initrd  /android/ramdisk.img"
        echo "options ${parametri:+$parametri }$cmdline"
    } >"$out/loader/entries/$id.conf"
    echo "$id.conf"
done <"$voci"
[ "$n" -gt 0 ] || { echo "genera-menu.sh: nessuna voce in $voci" >&2; exit 1; }
[ "$primo" = "android" ] || { echo "genera-menu.sh: la prima voce deve avere identificativo android" >&2; exit 1; }
{
    echo "default android.conf"
    echo "timeout $timeout_menu"
    echo "editor yes"
} >"$out/loader/loader.conf"
