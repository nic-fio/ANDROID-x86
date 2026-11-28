#!/usr/bin/env bash
# Prova ripetibile (gate 1.0): N avvii di fila dell'emulatore con avvia-emulatore.sh.
# uso: avvii-di-fila.sh <bersaglio> [N=20] [secondi di attesa per avvio=120]
# Registro: /media/CHUWI-ANDROID/log/avvii-di-fila-<data>.log
# Ultima riga: "AVVII DI FILA: SI (N/N)" oppure "AVVII DI FILA: NO (riusciti/N)".
set -uo pipefail
case "${1:-}" in -h | --help | "") sed -n '2,5p' "$0"; exit 0 ;; esac
bersaglio=$1
n=${2:-20}
attesa=${3:-120}
S=/media/CHUWI-ANDROID/script/avvia-emulatore.sh
REG=/media/CHUWI-ANDROID/log/avvii-di-fila-$(date +%F-%H%M).log
ok=0
ADB=/media/CHUWI-ANDROID/aosp/out/host/linux-x86/bin/adb
for i in $(seq 1 "$n"); do
    # Condizione più severa: il server adb riparte da zero a ogni avvio (è quella in cui i blocchi comparivano).
    "$ADB" kill-server >/dev/null 2>&1
    esito=$("$S" "$bersaglio" "$attesa" 2>&1 | grep -E "^(CPU dell'emulatore|Avvio completato|AVVIO:)" | tr '\n' ' ')
    "$S" --ferma >/dev/null 2>&1
    echo "avvio $i: $esito($(date +%T))" | tee -a "$REG"
    case "$esito" in *"AVVIO: SI"*) ok=$((ok + 1)) ;; esac
    sleep 2
done
if [ "$ok" -eq "$n" ]; then fine="AVVII DI FILA: SI ($ok/$n)"; else fine="AVVII DI FILA: NO ($ok/$n)"; fi
echo "$fine" | tee -a "$REG"
[ "$ok" -eq "$n" ]
