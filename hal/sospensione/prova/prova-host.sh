#!/usr/bin/env bash
# Prova sul server (senza Android) di chuwi-sospensione: compila sospensione.c con -DCHUWI_PROVA e lo fa
# girare su un finto sysfs (radice in una cartella temporanea). Non serve QEMU ne' root.
# Controlla: scelta del modo (auto con S0ix, auto con S3, modo unico, forzato da riga di comando, forzato ma
# non disponibile, valore non valido); risvegli abilitati su tasto di accensione, coperchio, tastiera USB
# (con tutta la catena di antenati) e NON su mouse e touch; dispositivo comparso dopo; guardia del Bluetooth
# (nessun adattatore -> spegni, adattatore che arriva dopo -> accendi, adattatore gia' presente -> niente,
# chuwi.sospensione.bt=0 -> niente); power/wakeup del dispositivo USB dei controller Bluetooth btusb (presente,
# assente, comparso dopo, spento con chuwi.bt_risveglio=0, driver diverso da btusb, senza power/wakeup; solo Realtek:
# idVendor 0bda, manufacturer Realtek, Intel 8087 non toccato; avviso non ripetuto a ogni giro).
# Ultima riga: PROVA HOST SOSPENSIONE: SI oppure PROVA HOST SOSPENSIONE: NO (<motivo>).
set -Eeuo pipefail

DIR=$(dirname "$(readlink -f "$0")")
SORGENTE=${SOSPENSIONE_SORGENTE:-$DIR/../sospensione.c} # SOSPENSIONE_SORGENTE: solo per provare che la prova sa dire NO

usage() {
    cat <<'EOF'
uso: prova-host.sh
     prova-host.sh --help
Compila hal/sospensione/sospensione.c con gcc (-DCHUWI_PROVA) e lo prova su un finto sysfs.
Ultima riga: PROVA HOST SOSPENSIONE: SI | PROVA HOST SOSPENSIONE: NO (<motivo>).
EOF
}
case "${1:-}" in -h | --help) usage; exit 0 ;; "") ;; *) echo "argomento sconosciuto: $1" >&2; exit 2 ;; esac

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
finale() {
    if [ ${#PROBLEMI[@]} -eq 0 ]; then
        echo "PROVA HOST SOSPENSIONE: SI"
    else
        echo "PROVA HOST SOSPENSIONE: NO (${PROBLEMI[0]}$([ ${#PROBLEMI[@]} -gt 1 ] && echo " e altri $((${#PROBLEMI[@]} - 1))"))"
        exit 1
    fi
}

command -v gcc >/dev/null || { echo "PROVA HOST SOSPENSIONE: NO (manca gcc)"; exit 1; }
gcc -Wall -Wextra -Werror -DCHUWI_PROVA -o "$T/chuwi-sospensione" "$SORGENTE" || { echo "PROVA HOST SOSPENSIONE: NO (compilazione)"; exit 1; }

# bitmap "capabilities/key" o "sw" di sysfs a partire dai numeri dei bit (parole da 64 bit, la piu' significativa per prima)
mappa() {
    python3 -I -c '
import sys
bits = [int(b) for b in sys.argv[1:]]
n = (max(bits) // 64 + 1) if bits else 1
w = [0] * n
for b in bits:
    w[b // 64] |= 1 << (b % 64)
print(" ".join("%x" % x for x in reversed(w)))' "$@"
}

# nuovo_input <radice> <percorso del dispositivo sotto /sys/devices> <inputN> <nome> <bit tasti...> [-- <bit sw...>]
nuovo_input() {
    local r=$1 dev=$2 n=$3 nome=$4
    shift 4
    local tasti=() sw=() in_sw=0 b
    for b in "$@"; do
        if [ "$b" = -- ]; then in_sw=1; continue; fi
        if [ $in_sw = 1 ]; then sw+=("$b"); else tasti+=("$b"); fi
    done
    mkdir -p "$r/sys/devices/$dev/$n/capabilities" "$r/sys/class/input"
    echo "$nome" >"$r/sys/devices/$dev/$n/name"
    if [ ${#tasti[@]} -gt 0 ]; then mappa "${tasti[@]}" >"$r/sys/devices/$dev/$n/capabilities/key"; else echo 0 >"$r/sys/devices/$dev/$n/capabilities/key"; fi
    if [ ${#sw[@]} -gt 0 ]; then mappa "${sw[@]}" >"$r/sys/devices/$dev/$n/capabilities/sw"; else echo 0 >"$r/sys/devices/$dev/$n/capabilities/sw"; fi
    # power/wakeup di ogni antenato (da dev fino alla radice di /sys/devices), tutti "disabled"
    local p=$dev
    while [ -n "$p" ] && [ "$p" != . ]; do
        mkdir -p "$r/sys/devices/$p/power"
        [ -e "$r/sys/devices/$p/power/wakeup" ] || echo disabled >"$r/sys/devices/$p/power/wakeup"
        p=$(dirname "$p")
    done
    ln -sfn "../../devices/$dev/$n" "$r/sys/class/input/$n"
}

wake() { cat "$1/sys/devices/$2/power/wakeup"; }
nuova_radice() { # <nome> <mem_sleep>
    local r=$T/$1
    mkdir -p "$r/sys/power" "$r/sys/class/bluetooth" "$r/sys/class/input" "$r/proc"
    echo "$2" >"$r/sys/power/mem_sleep"
    : >"$r/proc/cmdline"
    echo "$r"
}
esegui() { # <radice> [--una-volta]: stampa l'uscita
    CHUWI_SYSFS=$1 "$T/chuwi-sospensione" "${@:2}"
}
prop() { sed -n "s/^PROP $2=//p" "$1" | tail -n 1; }

# ---- A. scelta del modo ------------------------------------------------------------------------
echo "== A. scelta del modo =="
R=$(nuova_radice a1 "s2idle [deep]")
esegui "$R" --una-volta >"$T/a1.out"
[ "$(prop "$T/a1.out" vendor.chuwi.sospensione.modo)" = deep ] || problema "A1 auto con S3: modo diverso da deep"
[ "$(prop "$T/a1.out" vendor.chuwi.sospensione.motivo)" = auto-s3 ] || problema "A1 motivo diverso da auto-s3"
[ "$(cat "$R/sys/power/mem_sleep")" = "s2idle [deep]" ] || problema "A1 auto ha scritto in mem_sleep"

R=$(nuova_radice a2 "[s2idle] deep")
mkdir -p "$R/sys/devices/system/cpu/cpuidle"; echo 0 >"$R/sys/devices/system/cpu/cpuidle/low_power_idle_system_residency_us"
esegui "$R" --una-volta >"$T/a2.out"
[ "$(prop "$T/a2.out" vendor.chuwi.sospensione.modo)" = s2idle ] || problema "A2 auto con S0ix: modo diverso da s2idle"
[ "$(prop "$T/a2.out" vendor.chuwi.sospensione.motivo)" = auto-s0ix ] || problema "A2 motivo diverso da auto-s0ix"

R=$(nuova_radice a3 "[s2idle]")
esegui "$R" --una-volta >"$T/a3.out"
[ "$(prop "$T/a3.out" vendor.chuwi.sospensione.motivo)" = auto-unico ] || problema "A3 modo unico: motivo diverso da auto-unico"

R=$(nuova_radice a4 "[s2idle] deep")
echo "quiet chuwi.sospensione=deep androidboot.x=1" >"$R/proc/cmdline"
esegui "$R" --una-volta >"$T/a4.out"
[ "$(prop "$T/a4.out" vendor.chuwi.sospensione.motivo)" = cmdline ] || problema "A4 forzato deep: motivo diverso da cmdline"
[ "$(cat "$R/sys/power/mem_sleep")" = deep ] || problema "A4 forzato deep: mem_sleep non contiene deep ($(cat "$R/sys/power/mem_sleep"))"
[ "$(prop "$T/a4.out" vendor.chuwi.sospensione.modo)" = deep ] || problema "A4 modo diverso da deep"

R=$(nuova_radice a5 "[s2idle]")
echo "chuwi.sospensione=deep" >"$R/proc/cmdline"
esegui "$R" --una-volta >"$T/a5.out"
[ "$(prop "$T/a5.out" vendor.chuwi.sospensione.motivo)" = cmdline-non-disponibile ] || problema "A5 deep non offerto: motivo sbagliato"
[ "$(cat "$R/sys/power/mem_sleep")" = "[s2idle]" ] || problema "A5 deep non offerto: mem_sleep e' stato toccato"
[ "$(prop "$T/a5.out" vendor.chuwi.sospensione.modo)" = s2idle ] || problema "A5 modo diverso da s2idle"

R=$(nuova_radice a6 "s2idle [deep]")
echo "chuwi.sospensione=hibernate chuwi.sospensione.bt=0" >"$R/proc/cmdline"
esegui "$R" --una-volta >"$T/a6.out"
grep -q "non valido" "$T/a6.out" || problema "A6 valore non valido: nessun avviso"
[ "$(prop "$T/a6.out" vendor.chuwi.sospensione.motivo)" = auto-s3 ] || problema "A6 valore non valido: non e' tornato ad auto"

R=$(nuova_radice a7 "s2idle [deep]")
echo "chuwi.sospensione=s2idle" >"$R/proc/cmdline"
echo "chuwi.sospensione=s2idle chuwi.sospensione=deep" >"$R/proc/cmdline"  # l'ultimo vince
esegui "$R" --una-volta >"$T/a7.out"
[ "$(prop "$T/a7.out" vendor.chuwi.sospensione.modo)" = deep ] || problema "A7 doppio parametro: non vince l'ultimo"

R=$(nuova_radice a8 "x") ; rm "$R/sys/power/mem_sleep"
esegui "$R" --una-volta >"$T/a8.out"
[ "$(prop "$T/a8.out" vendor.chuwi.sospensione.motivo)" = mem_sleep-assente ] || problema "A8 senza mem_sleep: motivo sbagliato"

# ---- B. risvegli ---------------------------------------------------------------------------------
echo "== B. risvegli =="
R=$(nuova_radice b "s2idle [deep]")
K_LETTERE=(1 16 17 18 28 30 31 32 57)  # Esc, Q, W, E, Invio, A, S, D, spazio
nuovo_input "$R" "LNXSYSTM:00/LNXPWRBN:00/input" input0 "Power Button" 116
nuovo_input "$R" "LNXSYSTM:00/LNXPNP0C0D:00/input" input1 "Lid Switch" -- 0
nuovo_input "$R" "platform/i8042/serio0/input" input2 "AT Translated Set 2 keyboard" "${K_LETTERE[@]}"
nuovo_input "$R" "pci0000:00/0000:00:14.0/usb1/1-1/1-1:1.0/0003:046D:C31C.0001/input" input3 "USB keyboard" "${K_LETTERE[@]}"
nuovo_input "$R" "pci0000:00/0000:00:14.0/usb1/1-2/1-2:1.0/0003:046D:C077.0002/input" input4 "USB mouse" 272 273
nuovo_input "$R" "pci0000:00/0000:00:15.0/i2c_designware.0/i2c-1/i2c-GXTP7380:00/input" input5 "Touchscreen" 330
nuovo_input "$R" "platform/INT33D5:00/input" input6 "Intel HID events" 114 115 142 143
nuovo_input "$R" "platform/soc_button_array/input" input7 "Volume buttons" 114 115
esegui "$R" --una-volta >"$T/b.out"
[ "$(wake "$R" "LNXSYSTM:00/LNXPWRBN:00")" = enabled ] || problema "B tasto di accensione ACPI: risveglio non abilitato"
[ "$(wake "$R" "LNXSYSTM:00/LNXPNP0C0D:00")" = enabled ] || problema "B coperchio: risveglio non abilitato"
[ "$(wake "$R" "platform/i8042/serio0")" = enabled ] || problema "B tastiera PS/2: risveglio non abilitato"
[ "$(wake "$R" "platform/i8042")" = enabled ] || problema "B tastiera PS/2: antenato i8042 non abilitato"
for a in "pci0000:00/0000:00:14.0/usb1/1-1/1-1:1.0" "pci0000:00/0000:00:14.0/usb1/1-1" "pci0000:00/0000:00:14.0/usb1" "pci0000:00/0000:00:14.0"; do
    [ "$(wake "$R" "$a")" = enabled ] || problema "B tastiera USB: antenato $a non abilitato"
done
[ "$(wake "$R" "platform/INT33D5:00")" = enabled ] || problema "B Intel HID (tasto KEY_WAKEUP): non abilitato"
[ "$(wake "$R" "pci0000:00/0000:00:14.0/usb1/1-2")" = disabled ] || problema "B mouse USB: il suo ramo e' stato abilitato"
[ "$(wake "$R" "pci0000:00/0000:00:15.0/i2c_designware.0/i2c-1/i2c-GXTP7380:00")" = disabled ] || problema "B touchscreen: abilitato"
[ "$(wake "$R" "platform/soc_button_array")" = disabled ] || problema "B tasti del solo volume: abilitati"
[ "$(prop "$T/b.out" vendor.chuwi.sospensione.risvegli)" = 5 ] || problema "B sorgenti riconosciute: $(prop "$T/b.out" vendor.chuwi.sospensione.risvegli) invece di 5"

# ---- C. dispositivo comparso dopo (in esecuzione) ------------------------------------------------
echo "== C. dispositivo comparso dopo =="
R=$(nuova_radice c "s2idle [deep]")
echo "chuwi.sospensione.bt=0" >"$R/proc/cmdline"
( CHUWI_SYSFS=$R CHUWI_INTERVALLO_MS=100 exec "$T/chuwi-sospensione" ) >"$T/c.out" &
PID=$!
sleep 0.5
nuovo_input "$R" "pci0000:00/0000:00:14.0/usb1/1-3/1-3:1.0/0003:1234:5678.0003/input" input9 "USB keyboard 2" "${K_LETTERE[@]}"
sleep 0.8
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
[ "$(wake "$R" "pci0000:00/0000:00:14.0/usb1/1-3/1-3:1.0")" = enabled ] || problema "C tastiera USB collegata dopo: risveglio non abilitato"
[ "$(prop "$T/c.out" vendor.chuwi.sospensione.risvegli)" = 1 ] || problema "C conteggio finale delle sorgenti non 1"

# ---- D. guardia del Bluetooth ----------------------------------------------------------------------
echo "== D. guardia del Bluetooth =="
bt_prova() { # <radice> [secondi di attesa dopo l'avvio]: lancia il servizio e lo ferma dopo 1,5 s
    ( CHUWI_SYSFS=$1 CHUWI_INTERVALLO_MS=100 CHUWI_ATTESA_BT_MS=400 exec "$T/chuwi-sospensione" ) >"$T/$(basename "$1").out" &
    local pid=$!
    sleep "${2:-1.5}"
    echo "$pid"
}
R=$(nuova_radice d1 "s2idle [deep]")
PID=$(bt_prova "$R" 1.2)
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
[ "$(prop "$T/d1.out" vendor.chuwi.sospensione.bt)" = spegni ] || problema "D1 senza adattatore: il Bluetooth non e' stato spento"
R=$(nuova_radice d2 "s2idle [deep]")
( CHUWI_SYSFS=$R CHUWI_INTERVALLO_MS=100 CHUWI_ATTESA_BT_MS=400 exec "$T/chuwi-sospensione" ) >"$T/d2.out" &
PID=$!
sleep 1.0
mkdir -p "$R/sys/class/bluetooth/hci0" "$R/sys/class/bluetooth/hci0:1"
sleep 0.6
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
grep -n "^PROP vendor.chuwi.sospensione.bt=" "$T/d2.out" | sed 's/^[0-9]*:PROP [^=]*=//' | tr '\n' ' ' | grep -q '^spegni accendi $' ||
    problema "D2 adattatore comparso dopo: attesa la sequenza spegni, accendi (visto: $(grep 'sospensione.bt=' "$T/d2.out" | tr '\n' ' '))"
R=$(nuova_radice d3 "s2idle [deep]")
mkdir -p "$R/sys/class/bluetooth/hci0"
PID=$(bt_prova "$R" 1.2)
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
[ -z "$(prop "$T/d3.out" vendor.chuwi.sospensione.bt)" ] || problema "D3 adattatore presente: toccato il Bluetooth"
R=$(nuova_radice d4 "s2idle [deep]")
echo "chuwi.sospensione.bt=0" >"$R/proc/cmdline"
PID=$(bt_prova "$R" 1.2)
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
[ -z "$(prop "$T/d4.out" vendor.chuwi.sospensione.bt)" ] || problema "D4 chuwi.sospensione.bt=0: toccato il Bluetooth"
R=$(nuova_radice d5 "s2idle [deep]")
mkdir -p "$R/sys/class/bluetooth/hci0:1" # solo una connessione, nessun adattatore
PID=$(bt_prova "$R" 1.2)
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
[ "$(prop "$T/d5.out" vendor.chuwi.sospensione.bt)" = spegni ] || problema "D5 voce hci0:1 scambiata per un adattatore"

# ---- E. risveglio del dispositivo USB del controller Bluetooth (btusb) --------------------------------
echo "== E. risveglio del controller Bluetooth USB =="
# nuovo_hci <radice> <hciN> <usbdev> <driver> [senza-wakeup]: controller hciN sotto l'interfaccia <usbdev>:1.0 (con il suo
# collegamento "driver"), dispositivo USB con power/wakeup disabled
nuovo_hci() {
    local r=$1 hci=$2 u=pci0000:00/0000:00:14.0/usb3/$3 drv=$4
    mkdir -p "$r/sys/devices/$u/$3:1.0/bluetooth/$hci" "$r/sys/devices/$u/$3:1.0/power" "$r/sys/bus/usb/drivers/$drv"
    ln -sfn "../../../../../../../bus/usb/drivers/$drv" "$r/sys/devices/$u/$3:1.0/driver"
    if [ "${5:-}" != senza-wakeup ]; then mkdir -p "$r/sys/devices/$u/power"; echo disabled >"$r/sys/devices/$u/power/wakeup"; fi
    echo disabled >"$r/sys/devices/$u/$3:1.0/power/wakeup"
    # produttore: di partenza Realtek per idVendor; la variabile VENDOR_BT/MANUF_BT lo cambia per i casi E7-E9
    echo "${VENDOR_BT:-0bda}" >"$r/sys/devices/$u/idVendor"
    if [ -n "${MANUF_BT:-}" ]; then echo "$MANUF_BT" >"$r/sys/devices/$u/manufacturer"; fi
    ln -sfn "../../devices/$u/$3:1.0/bluetooth/$hci" "$r/sys/class/bluetooth/$hci"
}
UBT=pci0000:00/0000:00:14.0/usb3
R=$(nuova_radice e1 "s2idle [deep]")
nuovo_hci "$R" hci0 3-10 btusb
mkdir -p "$R/sys/class/bluetooth/hci0:1" # connessione: ignorata
esegui "$R" --una-volta >"$T/e1.out"
[ "$(wake "$R" "$UBT/3-10")" = enabled ] || problema "E1 controller btusb: power/wakeup del dispositivo USB non abilitato"
[ "$(wake "$R" "$UBT/3-10/3-10:1.0")" = disabled ] || problema "E1 abilitata anche l'interfaccia (solo il dispositivo)"
[ "$(prop "$T/e1.out" vendor.chuwi.sospensione.btrisveglio)" = 1 ] || problema "E1 proprieta' btrisveglio diversa da 1 ($(prop "$T/e1.out" vendor.chuwi.sospensione.btrisveglio))"
esegui "$R" --una-volta >"$T/e1b.out"  # gia' abilitato: resta 1, nessuna scrittura
[ "$(prop "$T/e1b.out" vendor.chuwi.sospensione.btrisveglio)" = 1 ] || problema "E1 secondo giro: btrisveglio diversa da 1"
grep -q "risveglio del dispositivo Bluetooth USB abilitato" "$T/e1b.out" && problema "E1 secondo giro: riscritto un file gia' abilitato"

R=$(nuova_radice e2 "s2idle [deep]")
esegui "$R" --una-volta >"$T/e2.out"
[ "$(prop "$T/e2.out" vendor.chuwi.sospensione.btrisveglio)" = nessuno ] || problema "E2 nessun controller: btrisveglio diversa da nessuno"

R=$(nuova_radice e3 "s2idle [deep]")
nuovo_hci "$R" hci0 3-10 btusb
echo "quiet chuwi.bt_risveglio=0" >"$R/proc/cmdline"
esegui "$R" --una-volta >"$T/e3.out"
[ "$(wake "$R" "$UBT/3-10")" = disabled ] || problema "E3 chuwi.bt_risveglio=0: il dispositivo e' stato abilitato"
[ "$(prop "$T/e3.out" vendor.chuwi.sospensione.btrisveglio)" = spento ] || problema "E3 btrisveglio diversa da spento"

R=$(nuova_radice e4 "s2idle [deep]")
echo "chuwi.sospensione.bt=0" >"$R/proc/cmdline"
( CHUWI_SYSFS=$R CHUWI_INTERVALLO_MS=100 exec "$T/chuwi-sospensione" ) >"$T/e4.out" &
PID=$!
sleep 0.5
nuovo_hci "$R" hci0 3-10 btusb
sleep 0.8
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
[ "$(wake "$R" "$UBT/3-10")" = enabled ] || problema "E4 controller comparso dopo: power/wakeup non abilitato"
[ "$(prop "$T/e4.out" vendor.chuwi.sospensione.btrisveglio)" = 1 ] || problema "E4 btrisveglio finale diversa da 1"

R=$(nuova_radice e5 "s2idle [deep]")
nuovo_hci "$R" hci0 3-11 hci_uart
esegui "$R" --una-volta >"$T/e5.out"
[ "$(wake "$R" "$UBT/3-11")" = disabled ] || problema "E5 controller non btusb: abilitato"
[ "$(prop "$T/e5.out" vendor.chuwi.sospensione.btrisveglio)" = nessuno ] || problema "E5 btrisveglio diversa da nessuno"

R=$(nuova_radice e6 "s2idle [deep]")
nuovo_hci "$R" hci0 3-10 btusb senza-wakeup
esegui "$R" --una-volta >"$T/e6.out"
[ "$(prop "$T/e6.out" vendor.chuwi.sospensione.btrisveglio)" = non-supportato ] || problema "E6 senza power/wakeup: btrisveglio diversa da non-supportato"

# E7 Realtek riconosciuto dal solo manufacturer (idVendor diverso)
R=$(nuova_radice e7 "s2idle [deep]")
VENDOR_BT=1234 MANUF_BT="REALTEK Semiconductor Corp." nuovo_hci "$R" hci0 3-10 btusb
esegui "$R" --una-volta >"$T/e7.out"
[ "$(wake "$R" "$UBT/3-10")" = enabled ] || problema "E7 manufacturer Realtek: power/wakeup non abilitato"
[ "$(prop "$T/e7.out" vendor.chuwi.sospensione.btrisveglio)" = 1 ] || problema "E7 btrisveglio diversa da 1"

# E8 Intel (8087): non toccato, esito non-realtek
R=$(nuova_radice e8 "s2idle [deep]")
VENDOR_BT=8087 MANUF_BT="Intel Corp." nuovo_hci "$R" hci0 3-10 btusb
esegui "$R" --una-volta >"$T/e8.out"
[ "$(wake "$R" "$UBT/3-10")" = disabled ] || problema "E8 controller Intel: power/wakeup toccato"
[ "$(prop "$T/e8.out" vendor.chuwi.sospensione.btrisveglio)" = non-realtek ] || problema "E8 btrisveglio diversa da non-realtek ($(prop "$T/e8.out" vendor.chuwi.sospensione.btrisveglio))"

# E9 gli avvisi non si ripetono a ogni giro: Realtek senza power/wakeup + Intel, giri da 100 ms per 1 s
R=$(nuova_radice e9 "s2idle [deep]")
VENDOR_BT=0bda nuovo_hci "$R" hci0 3-10 btusb senza-wakeup
VENDOR_BT=8087 nuovo_hci "$R" hci1 3-11 btusb
( CHUWI_SYSFS=$R CHUWI_INTERVALLO_MS=100 exec "$T/chuwi-sospensione" ) >"$T/e9.out" &
PID=$!
sleep 1
kill -TERM "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
n=$(grep -c "non ha power/wakeup" "$T/e9.out" || true)
[ "$n" = 1 ] || problema "E9 avviso 'non ha power/wakeup' scritto $n volte (atteso 1)"
n=$(grep -c "non Realtek" "$T/e9.out" || true)
[ "$n" = 1 ] || problema "E9 messaggio 'non Realtek' scritto $n volte (atteso 1)"

finale
