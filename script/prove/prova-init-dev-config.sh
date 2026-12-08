#!/usr/bin/env bash
# Prova in QEMU del punto d'ingresso init_dev_config (binario init-dev-config, hal/riconoscimento).
# Avvia l'immagine con avvio-qemu.sh in uno scenario, salva in <log>/<scenario>/ kmsg, proprieta',
# tempi di avvio e rifiuti SELinux, poi spegne QEMU. Da lanciare sul server come utente nicfio.
# uso: prova-init-dev-config.sh <cartella dei prodotti> <scenario>...   (scenari: hi10max generico
#      fallisci crash lento); ultima riga "PROVA INIT_DEV_CONFIG: SI/NO (motivo)".
set -Eeuo pipefail
LAVORO=/media/CHUWI-ANDROID
PROD=${1:?uso: prova-init-dev-config.sh <cartella dei prodotti> <scenario>...}; shift
[ $# -gt 0 ] || set -- hi10max generico fallisci crash lento
BASE=$LAVORO/log/prova-init-dev-config-$(date +%F-%H%M%S)
PORTA=${QEMU_PORTA_ADB:-5585}
export QEMU_PORTA_ADB=$PORTA
ADB=${ADB:-$(ls $LAVORO/aosp/out/host/linux-x86/bin/adb 2>/dev/null || command -v adb)}
# DMI di prova dell'Hi10 Max: i valori hanno spazi e QEMU_EXTRA si separa sugli spazi, quindi un
# finto qemu-system-x86_64 (primo nel PATH) aggiunge i due -smbios e lancia quello vero.
WRAP=$BASE/wrap; mkdir -p "$WRAP"
cat >"$WRAP/qemu-system-x86_64" <<'EOW'
#!/bin/bash
real=$(PATH=${PATH#*:} command -v qemu-system-x86_64)
if [ -n "${PROVA_SMBIOS_HI10:-}" ]; then
    exec "$real" "$@" -smbios "type=1,manufacturer=CHUWI Innovation And Technology,product=Hi10 Max" \
        -smbios "type=2,manufacturer=CHUWI Innovation And Technology,product=CW132M,version=V2"
fi
exec "$real" "$@"
EOW
chmod +x "$WRAP/qemu-system-x86_64"
export PATH="$WRAP:$PATH"
esito=SI; motivo=
mkdir -p "$BASE"
for sc in "$@"; do
    d=$BASE/$sc; mkdir -p "$d"
    extra=""; cmd=""
    case $sc in
        hi10max) extra=1 ;;
        generico) ;;
        fallisci|crash|lento) extra=1; cmd="androidboot.chuwi.initdev=$sc" ;;
        *) echo "scenario sconosciuto: $sc"; exit 2 ;;
    esac
    echo "== scenario $sc"
    export QEMU_CMDLINE="$cmd log_buf_len=8M"
    if [ -n "$extra" ]; then export PROVA_SMBIOS_HI10=1; else unset PROVA_SMBIOS_HI10; fi
    "$LAVORO/script/prove/avvio-qemu.sh" "$PROD" 300 >"$d/avvio.log" 2>&1 || true
    tail -1 "$d/avvio.log" | tee "$d/avvio.esito"
    S=127.0.0.1:$PORTA
    "$ADB" connect $S >/dev/null 2>&1 || true
    "$ADB" -s $S root >/dev/null 2>&1 || true; sleep 3; "$ADB" connect $S >/dev/null 2>&1 || true
    "$ADB" -s $S shell 'dmesg' >"$d/dmesg.txt" 2>&1 || true
    "$ADB" -s $S shell 'getprop' >"$d/getprop.txt" 2>&1 || true
    "$ADB" -s $S shell 'getprop ro.vendor.chuwi.initdev.sku; getprop ro.boot.product.vendor.sku; getprop ro.boot.vendor.apex.com.chuwi.prova; getprop ro.vendor.init_dev_config.path' >"$d/prop-prova.txt" 2>&1 || true
    "$ADB" -s $S shell 'logcat -b all -d | grep -E "avc:"' >"$d/avc.txt" 2>&1 || true
    "$ADB" -s $S shell 'logcat -b events -d | grep -E "boot_progress"' >"$d/boot_progress.txt" 2>&1 || true
    "$ADB" -s $S shell 'cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name /sys/class/dmi/id/board_name /sys/class/dmi/id/board_version' >"$d/dmi.txt" 2>&1 || true
    grep -q "AVVIO: SI" "$d/avvio.esito" || { esito=NO; motivo="$motivo $sc:avvio"; }
    "$LAVORO/script/prove/avvio-qemu.sh" --ferma >/dev/null 2>&1 || true
done
echo "log: $BASE"
echo "PROVA INIT_DEV_CONFIG: $esito${motivo:+ ($motivo)}"
