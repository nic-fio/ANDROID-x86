#!/usr/bin/env bash
# Confronto del nostro lettore hwdb con quello di systemd (`systemd-hwdb query`): per ogni schema di
# 60-sensor.hwdb si costruisce una chiave concreta (i '*' diventano "ZZ") e si confrontano le proprieta'
# ACCEL_MOUNT_MATRIX e ACCEL_LOCATION. Si lancia su una macchina con systemd dove lo STESSO file e' gia'
# compilato in hwdb.bin (per esempio Debian: /usr/lib/udev/hwdb.d/60-sensor.hwdb); non serve root.
# Il file da usare e' il primo argomento (predefinito: quello installato in /usr/lib/udev/hwdb.d/).
# Ultima riga: "CONFRONTO HWDB: SI" oppure "CONFRONTO HWDB: NO".
set -Eeuo pipefail
DIR=$(dirname "$(readlink -f "$0")")
HWDB=${1:-/usr/lib/udev/hwdb.d/60-sensor.hwdb}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
g++ -std=c++17 -O1 -Wall -Wextra -Werror -o "$T/q" "$DIR/hwdb_query.cpp" "$DIR/../src/logica/Hwdb.cpp"
grep '^sensor:' "$HWDB" | awk '{print $1}' | sed 's/\*/ZZ/g; s/?/Z/g' | sort -u > "$T/chiavi"
"$T/q" "$HWDB" < "$T/chiavi" > "$T/nostro"
n=0
diversi=0
while IFS= read -r chiave; do
    n=$((n + 1))
    atteso=$(systemd-hwdb query "$chiave" 2>/dev/null | grep -E '^(ACCEL_MOUNT_MATRIX|ACCEL_LOCATION)=' | sort || true)
    ottenuto=$(awk -v RS= -v n="$n" 'NR==n' "$T/nostro" | grep -E '^(ACCEL_MOUNT_MATRIX|ACCEL_LOCATION)=' | sort || true)
    if [ "$atteso" != "$ottenuto" ]; then
        diversi=$((diversi + 1))
        echo "DIVERSO: $chiave"
        echo "  systemd: $(echo "$atteso" | tr '\n' ' ')"
        echo "  nostro:  $(echo "$ottenuto" | tr '\n' ' ')"
    fi
done < "$T/chiavi"
echo "chiavi confrontate: $n, differenze: $diversi"
if [ "$diversi" -eq 0 ] && [ "$n" -gt 100 ]; then
    echo "CONFRONTO HWDB: SI"
else
    echo "CONFRONTO HWDB: NO"
    exit 1
fi
