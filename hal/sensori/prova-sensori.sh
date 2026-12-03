#!/usr/bin/env bash
# Prova ripetibile del binario 3-D (sensori e rotazione automatica). Da lanciare sul server come
# nicfio, senza root. Ultima riga: "SENSORI: SI" oppure "SENSORI: NO (<motivo>)".
# Porta adb dell'host: 5583 (QEMU_PORTA_ADB). Mai spegne QEMU altrui: ferma solo quella della propria porta.
#
# 1. Logica (prova/logica.sh): hwdb, matrici, rilevamento IIO su finti /sys (Chuwi Hi10 X1, dispositivo
#    senza voce, mount_matrix del kernel, HID sensor hub, 2-in-1, IMU), rotazione dello schermo, simulatore.
# 2. QEMU con l'immagine intera (SELinux come nei prodotti, enforcing): QEMU non ha sensori IIO, quindi
#    - il servizio parte e restituisce una lista vuota, senza errori VINTF;
#    - con l'accelerometro SIMULATO (build debuggable: proprieta' debug.chuwi.sensori.*) `dumpsys sensorservice`
#      lo elenca e la rotazione del display segue l'inclinazione simulata (sinistra, destra, capovolto);
#    - la catena delle matrici e' provata davvero: con la rotazione del pannello forzata a 90 / 270 lo stesso
#      valore simulato da' rotazioni di display diverse, come previsto dal calcolo (LEGGIMI.md);
#    - nessun rifiuto SELinux del dominio hal_sensors_default.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_SENSORI_LOG:-$LAVORO/log}
NOME=prova-sensori
STATO=$LOG/$NOME.stato
DIR=$(dirname "$(readlink -f "$0")")
PRODOTTI_PREDEFINITI=$LAVORO/lavoro/3-D/prodotti
PORTA=${QEMU_PORTA_ADB:-5583}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
SERVIZIO=android.hardware.sensors-service.chuwi
RC_SERVIZIO=vendor.sensors-chuwi

usage() {
    cat <<'EOF'
uso: prova-sensori.sh [--prodotti <cartella>] [--senza-qemu]
     prova-sensori.sh --stato
     prova-sensori.sh --help

Prova ripetibile del binario 3-D: logica (hwdb, matrici, rilevamento IIO) e prova in QEMU con
accelerometro simulato (elenco in dumpsys sensorservice, rotazione del display che segue
l'inclinazione, catena delle matrici, SELinux). Vedere l'intestazione dello script.
  --prodotti DIR   prodotti della build, in sola lettura
                   (predefinito: /media/CHUWI-ANDROID/lavoro/3-D/prodotti)
  --senza-qemu     solo la logica
Registro: /media/CHUWI-ANDROID/log/prova-sensori-<data>.log; stato: log/prova-sensori.stato
Porta adb dell'host: 5583 (QEMU_PORTA_ADB).
EOF
}

errore_uso() {
    echo "prova-sensori.sh: $1" >&2
    echo "provare: prova-sensori.sh --help" >&2
    exit 2
}

prodotti=$PRODOTTI_PREDEFINITI
con_qemu=1
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato)
            if [ -r "$STATO" ]; then cat "$STATO"; else echo "nessuna esecuzione registrata"; fi
            exit 0
            ;;
        --senza-qemu) con_qemu=0; shift ;;
        --prodotti)
            [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"
            prodotti=$2
            shift 2
            ;;
        *) errore_uso "parametro sconosciuto: $1" ;;
    esac
done
[ -d "$LOG" ] || { echo "prova-sensori.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
REG=$LOG/$NOME-$(date +%F-%H%M%S).log
say() {
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

motivo="errore imprevisto"
finale=0
spegni() { # ferma solo la QEMU della propria porta
    QEMU_PORTA_ADB=$PORTA bash "$AVVIO_QEMU" --ferma >>"$REG" 2>&1 || true
    if [ -n "$ADB" ]; then timeout 10 "$ADB" disconnect "127.0.0.1:$PORTA" >/dev/null 2>&1 || true; fi
}
trap 'rc=$?
      if [ "$con_qemu" -eq 1 ] && [ -n "${qemu_avviata:-}" ]; then spegni; fi
      if [ "$finale" -eq 0 ]; then
          echo "FALLITO: $motivo" >"$STATO"
          say "SENSORI: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT

echo "IN CORSO" >"$STATO"
say "=== prova-sensori.sh: $(date '+%F %T') ==="

# ---------- 1. logica ----------
motivo="la logica non e' passata (vedere $REG)"
if ! bash "$DIR/prova/logica.sh" >"$REG.logica" 2>&1; then
    tail -n 12 "$REG.logica" | while IFS= read -r r; do say "  $r"; done
    exit 1
fi
say "$(tail -n 2 "$REG.logica" | head -n 1) -> $(tail -n 1 "$REG.logica")"

if [ "$con_qemu" -eq 0 ]; then
    finale=1
    echo "FINITO OK (solo logica)" >"$STATO"
    say "SENSORI: SI (solo logica)"
    exit 0
fi

# ---------- 2. QEMU ----------
motivo="cartella dei prodotti non trovata: $prodotti"
[ -d "$prodotti" ] || exit 1
motivo="adb non trovato"
[ -n "$ADB" ] || exit 1
motivo="avvio-qemu.sh non trovato: $AVVIO_QEMU"
[ -f "$AVVIO_QEMU" ] || exit 1
motivo="la porta $PORTA e' gia' in uso: un'altra QEMU? (non la spengo)"
if (exec 3<>"/dev/tcp/127.0.0.1/$PORTA") 2>/dev/null; then exit 1; fi
motivo="i prodotti non contengono $SERVIZIO (immagine compilata senza hal/sensori?)"
grep -q "bin/hw/$SERVIZIO" "$prodotti/installed-files-vendor.txt" 2>/dev/null || exit 1
motivo="i prodotti non contengono la tabella hwdb"
grep -q "chuwi-sensori/60-sensor.hwdb" "$prodotti/installed-files-vendor.txt" 2>/dev/null || exit 1

motivo="avvio di QEMU fallito (vedere $REG.avvio)"
qemu_avviata=1
QEMU_PORTA_ADB=$PORTA bash "$AVVIO_QEMU" "$prodotti" 420 >"$REG.avvio" 2>&1 || { tail -n 5 "$REG.avvio" | while IFS= read -r r; do say "  $r"; done; exit 1; }
seriale=127.0.0.1:$PORTA
timeout 20 "$ADB" connect "$seriale" >/dev/null 2>&1 || true
timeout 20 "$ADB" -s "$seriale" root >/dev/null 2>&1 || true
sleep 3
timeout 20 "$ADB" connect "$seriale" >/dev/null 2>&1 || true
sh_g() { timeout 60 "$ADB" -s "$seriale" shell "$1" 2>/dev/null | tr -d '\r'; }
errori=()
nota() { say "  $1"; }

sh_g 'logcat -d' >"$REG.logcat-avvio" || true
sh_g 'dmesg' >"$REG.dmesg-avvio" || true

# --- A. servizio senza sensori ---
nota "A. servizio senza sensori"
[ "$(sh_g 'getenforce')" = Enforcing ] || errori+=("SELinux non e' enforcing")
[ -n "$(sh_g "pidof $SERVIZIO")" ] || errori+=("il servizio $SERVIZIO non e' in esecuzione")
sh_g 'service list' | grep -q 'android.hardware.sensors.ISensors/default' || errori+=("ISensors/default non e' registrato")
if grep -q 'Could not find android.hardware.sensors.ISensors/default' "$REG.logcat-avvio"; then
    errori+=("il framework non trova ISensors nel manifest VINTF")
fi
grep -q 'sensori esposti: 0' "$REG.logcat-avvio" || nota "(nessuna riga 'sensori esposti: 0' nel logcat: QEMU ha forse un sensore vero?)"
sh_g 'dumpsys sensorservice' >"$REG.sensorservice-0" || true
grep -qi 'accelerometer' "$REG.sensorservice-0" && nota "(sensorservice elenca gia' un accelerometro senza simulazione)"
nota "   servizio $(sh_g "pidof $SERVIZIO") ok; HAL: $(grep -c . "$REG.sensorservice-0") righe di sensorservice"

# --- B. accelerometro simulato ---
nota "B. accelerometro simulato"
sh_g "setprop debug.chuwi.sensori.prova_attiva 1; setprop debug.chuwi.sensori.prova 0,9.81,0; setprop persist.vendor.chuwi.sensori.schermo 0; setprop persist.vendor.chuwi.sensori.correzione 0; stop $RC_SERVIZIO; start $RC_SERVIZIO" >/dev/null
elenca() { sh_g 'dumpsys sensorservice' | grep -qi 'IIO chuwi-prova Accelerometer'; }
trovato=0
for _ in $(seq 1 15); do
    if elenca; then trovato=1; break; fi
    sleep 2
done
if [ "$trovato" -eq 0 ]; then
    nota "sensorservice non ha riletto l'elenco dopo il riavvio dell'HAL: riavvio il framework"
    sh_g 'setprop ctl.restart zygote' >/dev/null
    sleep 25
    for _ in $(seq 1 60); do
        [ "$(sh_g 'getprop sys.boot_completed')" = 1 ] && break
        sleep 3
    done
    timeout 20 "$ADB" connect "$seriale" >/dev/null 2>&1 || true
    timeout 20 "$ADB" -s "$seriale" root >/dev/null 2>&1 || true
    sleep 3
    timeout 20 "$ADB" connect "$seriale" >/dev/null 2>&1 || true
    for _ in $(seq 1 15); do
        if elenca; then trovato=1; break; fi
        sleep 2
    done
fi
sh_g 'dumpsys sensorservice' >"$REG.sensorservice-1" || true
[ "$trovato" -eq 1 ] || errori+=("dumpsys sensorservice non elenca l'accelerometro simulato")
[ "$trovato" -eq 1 ] && nota "   dumpsys sensorservice elenca: $(grep -i 'IIO chuwi-prova Accelerometer' "$REG.sensorservice-1" | head -n 1 | sed 's/^ *//')"

# --- C. rotazione del display ---
rotazione() { # rotazione corrente del display 0 (0..3)
    sh_g 'dumpsys window displays' | grep -o 'mCurrentRotation=ROTATION_[0-9]*' | head -n 1 | sed 's/.*ROTATION_//'
}
proposta() { sh_g 'dumpsys window displays' | grep -o 'sensorRotation=[A-Za-z0-9_]*' | head -n 1; }
nota "C. rotazione automatica"
sh_g 'settings put system accelerometer_rotation 1; settings put system user_rotation 0' >/dev/null
sh_g 'wm set-ignore-orientation-request false' >/dev/null || true
sh_g 'am start -a android.settings.SETTINGS' >/dev/null || true
sleep 6
# $1 = nome, $2 = valore simulato, $3 = rotazione attesa (gradi di Surface.ROTATION: 0,90,180,270 -> "0..3")
prova_rotazione() {
    local nome=$1 valore=$2 atteso=$3
    sh_g "setprop debug.chuwi.sensori.prova $valore" >/dev/null
    local r=""
    for _ in $(seq 1 12); do
        sleep 1
        r=$(rotazione)
        [ "$r" = "$atteso" ] && break
    done
    nota "   $nome ($valore): rotazione display = $r (attesa $atteso)"
    [ "$r" = "$atteso" ] || errori+=("$nome: rotazione $r, attesa $atteso")
}
prova_rotazione "dritto" "0,9.81,0" 0
prova_rotazione "inclinato a sinistra (x positivo)" "9.81,0,0" 90
prova_rotazione "dritto di nuovo" "0,9.81,0" 0
prova_rotazione "inclinato a destra (x negativo)" "-9.81,0,0" 270
prova_rotazione "capovolto" "0,-9.81,0" 180

# --- D. catena delle matrici: stesso valore simulato, pannello ruotato ---
nota "D. catena delle matrici (rotazione del pannello forzata)"
sh_g "setprop debug.chuwi.sensori.prova 9.81,0,0" >/dev/null
# La rotazione si rilegge a ogni accensione del sensore: spegne e riaccende la rotazione automatica.
riaccendi() { sh_g 'settings put system accelerometer_rotation 0' >/dev/null; sleep 2; sh_g 'settings put system accelerometer_rotation 1' >/dev/null; sleep 3; }
# schermo 90: naturale = R90 * (g,0,0) = (0,g,0) -> dritto (0); schermo 270 -> (0,-g,0) -> capovolto (180); schermo 0 -> (g,0,0) -> 90
for caso in "90:0" "270:180" "0:90"; do
    sch=${caso%%:*}; att=${caso##*:}
    sh_g "setprop persist.vendor.chuwi.sensori.schermo $sch" >/dev/null
    riaccendi
    r=""
    for _ in $(seq 1 10); do sleep 1; r=$(rotazione); [ "$r" = "$att" ] && break; done
    nota "   pannello $sch con (9.81,0,0): rotazione display = $r (attesa $att); $(sh_g 'logcat -d -s chuwi-sensori' | grep 'matrice totale' | tail -n 1 | sed 's/.*matrice totale/matrice totale/')"
    [ "$r" = "$att" ] || errori+=("pannello $sch: rotazione $r, attesa $att")
done
sh_g "setprop persist.vendor.chuwi.sensori.schermo auto" >/dev/null

# --- E. SELinux ---
nota "E. SELinux"
sh_g 'logcat -d' >"$REG.logcat" || true
sh_g 'dmesg' >"$REG.dmesg" || true
negati=$(cat "$REG.logcat" "$REG.dmesg" | grep -c 'avc: *denied.*hal_sensors_default' || true)
nota "   rifiuti del dominio hal_sensors_default: $negati"
if [ "$negati" -gt 0 ]; then
    grep -h 'avc: *denied.*hal_sensors_default' "$REG.logcat" "$REG.dmesg" | sort -u | head -n 8 | while IFS= read -r r; do nota "     $r"; done
    errori+=("$negati rifiuti SELinux del dominio hal_sensors_default")
fi
[ -n "$(sh_g "pidof $SERVIZIO")" ] || errori+=("il servizio e' morto durante la prova")

spegni
qemu_avviata=
if [ "${#errori[@]}" -gt 0 ]; then
    motivo="${errori[*]}"
    exit 1
fi
finale=1
echo "FINITO OK" >"$STATO"
say "SENSORI: SI (logica e QEMU; registri in $REG.*)"
