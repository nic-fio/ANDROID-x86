#!/usr/bin/env bash
# Confronto del nostro lettore hwdb con quello di systemd (`systemd-hwdb query`). Due fasi:
# 1. per ogni schema di 60-sensor.hwdb si costruisce una chiave concreta (i '*' diventano "ZZ") e si
#    confrontano le proprieta' ACCEL_MOUNT_MATRIX e ACCEL_LOCATION. Si lancia su una macchina con systemd
#    dove lo STESSO file e' gia' compilato in hwdb.bin (per esempio Debian: /usr/lib/udev/hwdb.d/60-sensor.hwdb);
#    il file e' il primo argomento (predefinito: quello installato in /usr/lib/udev/hwdb.d/).
# 2. lo stesso confronto sull'insieme dei nostri file (cartella dati/: 60-sensor.hwdb e 6x-*.hwdb, letti
#    in ordine di nome come fa l'HAL), compilati da systemd-hwdb in una radice temporanea
#    (`systemd-hwdb update --root`): verifica anche che le nostre voci vincano sulla tabella di systemd.
# Non serve root.
# Ultima riga: "CONFRONTO HWDB: SI" oppure "CONFRONTO HWDB: NO".
set -Eeuo pipefail
DIR=$(dirname "$(readlink -f "$0")")
HWDB=${1:-/usr/lib/udev/hwdb.d/60-sensor.hwdb}
DATI=$DIR/../dati
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
g++ -std=c++17 -O1 -Wall -Wextra -Werror -o "$T/q" "$DIR/hwdb_query.cpp" "$DIR/../src/logica/Hwdb.cpp"

# confronta <file o cartella per il nostro lettore> <file con gli schemi...> -- <argomenti di systemd-hwdb query>
confronta() {
    local nostro=$1 schemi=$2
    shift 2
    local n=0 diversi=0
    grep -h '^sensor:' $schemi | awk '{print $1}' | sed 's/\*/ZZ/g; s/?/Z/g' | sort -u > "$T/chiavi"
    "$T/q" "$nostro" < "$T/chiavi" > "$T/nostro"
    while IFS= read -r chiave; do
        n=$((n + 1))
        atteso=$(systemd-hwdb query "$@" "$chiave" 2>/dev/null | grep -E '^(ACCEL_MOUNT_MATRIX|ACCEL_LOCATION)=' | sort || true)
        ottenuto=$(awk -v RS= -v n="$n" 'NR==n' "$T/nostro" | grep -E '^(ACCEL_MOUNT_MATRIX|ACCEL_LOCATION)=' | sort || true)
        if [ "$atteso" != "$ottenuto" ]; then
            diversi=$((diversi + 1))
            echo "DIVERSO: $chiave"
            echo "  systemd: $(echo "$atteso" | tr '\n' ' ')"
            echo "  nostro:  $(echo "$ottenuto" | tr '\n' ' ')"
        fi
    done < "$T/chiavi"
    echo "chiavi confrontate: $n, differenze: $diversi"
    [ "$diversi" -eq 0 ] && [ "$n" -gt 100 ]
}

ok=1
echo "== 1. $HWDB =="
confronta "$HWDB" "$HWDB" || ok=0
echo "== 2. cartella dei nostri file ($DATI) =="
mkdir -p "$T/radice/etc/udev/hwdb.d"
cp "$DATI"/*.hwdb "$T/radice/etc/udev/hwdb.d/"
systemd-hwdb update --root="$T/radice" >/dev/null 2>&1
confronta "$DATI" "$DATI/*.hwdb" --root="$T/radice" || ok=0
if [ "$ok" -eq 1 ]; then
    echo "CONFRONTO HWDB: SI"
else
    echo "CONFRONTO HWDB: NO"
    exit 1
fi
