#!/usr/bin/env bash
# Prova della logica dell'HAL sensori fuori da Android (hwdb, matrici, rilevamento IIO su finti /sys,
# rotazione dello schermo, simulatore). Da lanciare sul server come nicfio, senza root, senza AOSP:
# compila con g++ i sorgenti di src/logica/ e prova/logica_test.cpp ed esegue i casi.
# Ultima riga: "LOGICA SENSORI: SI" oppure "LOGICA SENSORI: NO (<motivo>)".
set -Eeuo pipefail
DIR=$(dirname "$(readlink -f "$0")")
HWDB=$DIR/../dati   # cartella: 60-sensor.hwdb di systemd + i nostri *.hwdb
LAVORO=${TMPDIR:-/tmp}/chuwi-sensori-logica-$$
mkdir -p "$LAVORO"
trap 'rm -rf "$LAVORO"' EXIT

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
    sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'
    exit 0
fi

if ! g++ -std=c++17 -O1 -Wall -Wextra -Werror -o "$LAVORO/logica_test" \
        "$DIR/logica_test.cpp" "$DIR"/../src/logica/Matrice.cpp "$DIR"/../src/logica/Hwdb.cpp \
        "$DIR"/../src/logica/Sensori.cpp "$DIR"/../src/logica/Lettore.cpp > "$LAVORO/compila.log" 2>&1; then
    cat "$LAVORO/compila.log"
    echo "LOGICA SENSORI: NO (compilazione)"
    exit 1
fi
if "$LAVORO/logica_test" "$HWDB"; then
    echo "LOGICA SENSORI: SI"
else
    echo "LOGICA SENSORI: NO (controlli falliti)"
    exit 1
fi
