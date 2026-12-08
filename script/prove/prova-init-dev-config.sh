#!/usr/bin/env bash
# Prova in QEMU di init_dev_config (hal/riconoscimento): identita', SKU, rotazione automatica decisa dalla fonte
# (hwdb), scenari di guasto. Per ogni scenario avvia l'immagine con avvio-qemu.sh, controlla proprieta', init e
# SELinux, spegne QEMU. Da lanciare sul server come utente nicfio, SOTTO coda-build.sh (usa i prodotti).
# uso: prova-init-dev-config.sh <cartella dei prodotti> [scenario...]
# scenari (predefiniti: tutti): hi10max-acpi hi10max generico generico-acpi fallisci crash lento blocca
#   hi10max-acpi  DMI dell'Hi10 Max V2 (-smbios) + ID ACPI finto MXC6655 (androidboot.chuwi.initdev.acpi, solo
#                 build di sviluppo; in QEMU non c'e' l'accelerometro): rotazione auto = 1, fonte hwdb
#   hi10max       DMI Hi10 Max V2 senza accelerometro ACPI: rotazione spenta
#   generico      DMI di QEMU: SKU generico, rotazione spenta
#   generico-acpi DMI di QEMU + MXC6655 finto: nessuna voce hwdb per quel DMI, rotazione spenta
#   fallisci, crash: il binario esce con 1 / abort; lento (3 s di sleep) e blocca (ciclo senza fine): il timer
#                 del binario lo termina entro ~0,7 s. In tutti l'avvio deve completarsi.
# Ultima riga: "PROVA INIT_DEV_CONFIG: SI" oppure "PROVA INIT_DEV_CONFIG: NO (<scenari/controlli>)".
set -Eeuo pipefail
LAVORO=/media/CHUWI-ANDROID
PROD=${1:?uso: prova-init-dev-config.sh <cartella dei prodotti> [scenario...]}; shift
[ $# -gt 0 ] || set -- hi10max-acpi hi10max generico generico-acpi fallisci crash lento blocca
BASE=$LAVORO/log/prova-init-dev-config-$(date +%F-%H%M%S)
PORTA=${QEMU_PORTA_ADB:-5585}
export QEMU_PORTA_ADB=$PORTA
ADB=${ADB:-$(ls $LAVORO/aosp/out/host/linux-x86/bin/adb 2>/dev/null || command -v adb)}
mkdir -p "$BASE"
# DMI dell'Hi10 Max: i valori hanno spazi e QEMU_EXTRA si separa sugli spazi, quindi un finto
# qemu-system-x86_64 (primo nel PATH) aggiunge i due -smbios e lancia quello vero.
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
falliti=""
for sc in "$@"; do
    d=$BASE/$sc; mkdir -p "$d"; cmd=""; hi=""; atteso_auto=0; atteso_sku=generico; prop_ok=1
    case $sc in
        hi10max-acpi) hi=1; cmd="androidboot.chuwi.initdev.acpi=MXC6655"; atteso_auto=1; atteso_sku=hi10max-v2 ;;
        hi10max) hi=1; atteso_sku=hi10max-v2 ;;
        generico) ;;
        generico-acpi) cmd="androidboot.chuwi.initdev.acpi=MXC6655" ;;
        fallisci|crash|lento|blocca) hi=1; cmd="androidboot.chuwi.initdev=$sc"; prop_ok=0 ;;
        *) echo "scenario sconosciuto: $sc"; exit 2 ;;
    esac
    echo "== scenario $sc"
    export QEMU_CMDLINE="$cmd log_buf_len=8M"
    if [ -n "$hi" ]; then export PROVA_SMBIOS_HI10=1; else unset PROVA_SMBIOS_HI10; fi
    "$LAVORO/script/prove/avvio-qemu.sh" "$PROD" 300 >"$d/avvio.log" 2>&1 || true
    tail -1 "$d/avvio.log" | tee "$d/avvio.esito"
    S=127.0.0.1:$PORTA
    "$ADB" connect $S >/dev/null 2>&1 || true
    "$ADB" -s $S root >/dev/null 2>&1 || true; sleep 3; "$ADB" connect $S >/dev/null 2>&1 || true
    "$ADB" -s $S shell 'dmesg' >"$d/dmesg.txt" 2>&1 || true
    "$ADB" -s $S shell 'getprop' >"$d/getprop.txt" 2>&1 || true
    "$ADB" -s $S shell 'logcat -b all -d | grep -E "avc:"' >"$d/avc.txt" 2>&1 || true
    "$ADB" -s $S shell 'logcat -b events -d | grep boot_progress_enable_screen' >"$d/boot_progress.txt" 2>&1 || true
    "$ADB" -s $S shell 'settings get system accelerometer_rotation' >"$d/rotazione-impostazione.txt" 2>&1 || true
    prop() { grep -F "[$1]:" "$d/getprop.txt" | sed -E 's/.*\]: \[(.*)\]$/\1/' | head -1; }
    ko=""
    grep -q "AVVIO: SI" "$d/avvio.esito" || ko="$ko avvio"
    grep -E "init: .*init_dev_config" "$d/dmesg.txt" >"$d/init.txt" || true
    grep -q "denied.*init_dev_config\|init_dev_config.*denied" "$d/dmesg.txt" "$d/avc.txt" && ko="$ko avc"
    if [ $prop_ok = 1 ]; then
        [ "$(prop ro.vendor.chuwi.hw.stato)" = ok ] || ko="$ko stato"
        [ "$(prop ro.vendor.chuwi.hw.rotazione.auto)" = "$atteso_auto" ] || ko="$ko rotazione.auto"
        [ "$(prop ro.vendor.chuwi.hw.sku)" = "$atteso_sku" ] || ko="$ko sku"
        [ "$(prop ro.boot.product.vendor.sku)" = "$atteso_sku" ] || ko="$ko ponte-sku"
        [ "$(tr -d '\r\n ' <"$d/rotazione-impostazione.txt")" = "$atteso_auto" ] || ko="$ko impostazione-rotazione"
        [ "$atteso_auto" = 1 ] && { [ "$(prop ro.vendor.chuwi.hw.rotazione.fonte)" = hwdb ] || ko="$ko fonte"; }
    else
        [ -z "$(prop ro.vendor.chuwi.hw.stato)" ] || ko="$ko stato-inatteso"
        [ "$(tr -d '\r\n ' <"$d/rotazione-impostazione.txt")" = 0 ] || ko="$ko impostazione-rotazione"
    fi
    echo "   init: $(grep -E 'Service .init_dev_config' "$d/init.txt" | sed 's/.*init: //' | head -1)"
    echo "   stato=$(prop ro.vendor.chuwi.hw.stato) auto=$(prop ro.vendor.chuwi.hw.rotazione.auto) sku=$(prop ro.boot.product.vendor.sku) impostazione=$(tr -d '\r\n' <"$d/rotazione-impostazione.txt") ms=$(prop ro.vendor.chuwi.hw.ms)"
    [ -z "$ko" ] || { echo "   NO:$ko"; falliti="$falliti $sc:$ko"; }
    "$LAVORO/script/prove/avvio-qemu.sh" --ferma >/dev/null 2>&1 || true
done
echo "log: $BASE"
if [ -z "$falliti" ]; then echo "PROVA INIT_DEV_CONFIG: SI"; else echo "PROVA INIT_DEV_CONFIG: NO ($falliti)"; exit 1; fi
