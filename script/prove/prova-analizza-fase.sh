#!/usr/bin/env bash
# Prova automatica di analizza-fase.py (l'analisi di raccogli-wifi.sh, scritta li' dentro): gli eventi "missed beacons"
# del dmesg vanno attribuiti alla fase dal loro orario, anche quando il file dmesg della fase contiene righe di fasi
# precedenti (il collettore riparte dall'inizio del buffer) e la fase e' interrotta (meta.txt senza "fine").
# Dati sintetici in una cartella temporanea, nessun tablet. Ultima riga: "PROVA ANALIZZA-FASE: SI" / "NO (motivo)".
set -Eeuo pipefail
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
sed -n "/^    cat >\"\$CART\/analizza-fase.py\" <<'PYEOF'/,/^PYEOF/p" "$AQUI/raccogli-wifi.sh" | sed '1d;$d' >"$T/analizza-fase.py"
[ -s "$T/analizza-fase.py" ] || { echo "PROVA ANALIZZA-FASE: NO (analizza-fase.py non trovato dentro raccogli-wifi.sh)"; exit 1; }

# orologio del tablet: epoch = uptime + 1796399000 (scarto 0, fuso 0). Fase A: 1796400100-1796401000 (completa, uptime 1100-2000).
# Fase C: parte a 1796402000 (uptime 3000), interrotta (meta senza "fine", ultima istantanea a 1796402015).
beacon() { LC_ALL=C printf '[%9.6f] wlan0: missed beacons exceeded\n' "$1"; } # uptime
mkdir -p "$T/fase-A" "$T/fase-C"
printf 'fase=A\nprevista=900\ninizio=1796400100\nfine=1796401000\nperso=0\nintervallo=5\nref_epoch=1796399000\nref_uptime=0\ntz=0\nanno=2026\nscarto=0\n' >"$T/fase-A/meta.txt"
printf 'fase=C\nprevista=900\ninizio=1796402000\nperso=0\nintervallo=5\nref_epoch=1796402000\nref_uptime=3000\ntz=0\nanno=2026\nscarto=0\n' >"$T/fase-C/meta.txt"
{
    echo "ora,fase,attivita"
    for i in 0 1 2 3; do echo "$((1796400100 + i * 5)),A,x/y"; done
    for i in 0 1 2 3; do echo "$((1796402000 + i * 5)),C,x/y"; done
} >"$T/serie.csv"
: >"$T/fase-A/logcat.txt"; : >"$T/fase-C/logcat.txt"
{ beacon 50; beacon 51; beacon 1200; beacon 1201; } >"$T/fase-A/dmesg.txt" # 50-51: buffer prima della fase; 1200-1201: dentro
# C: il dmesg ricomincia dall'inizio del buffer: ripete la raffica di A (uptime 1200-1202, dentro A) e ne ha una propria
# dentro C (uptime 3010-3011 = epoch 1796402010-11)
{ beacon 50; beacon 1200; beacon 1201; beacon 1202; beacon 3010; beacon 3011; } >"$T/fase-C/dmesg.txt"

A=$(python3 -I "$T/analizza-fase.py" fase "$T" A)
C=$(python3 -I "$T/analizza-fase.py" fase "$T" C)
motivi=()
grep -q 'missed beacons (dmesg): 1 raffiche (2 righe)' <<<"$A" || motivi+=("fase A completa: attese 1 raffica di 2 righe")
grep -q 'missed beacons (dmesg): 1 raffiche (2 righe)' <<<"$C" || motivi+=("fase C interrotta: attesa 1 raffica di 2 righe (solo la propria)")
grep -q 'escluse 4 righe' <<<"$C" || motivi+=("fase C: attese 4 righe escluse")
if [ ${#motivi[@]} -eq 0 ]; then echo "PROVA ANALIZZA-FASE: SI"; exit 0; fi
printf '%s\n' "--- fase A" "$A" "--- fase C" "$C"
echo "PROVA ANALIZZA-FASE: NO ($(IFS='; '; echo "${motivi[*]}"))"
exit 1
