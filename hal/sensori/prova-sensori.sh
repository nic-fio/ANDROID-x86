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
#    - i sensori IIO finti (sezione E) portano le STESSE etichette SELinux che hanno sul tablet vero
#      (sysfs_chuwi_iio, sysfs_chuwi_modalias, sysfs_chuwi_dmi; device/sepolicy): con l'etichetta generica sysfs
#      l'HAL, ormai senza lettura di tutto sysfs (6.1 A4), non vede nulla;
#    - nessun rifiuto SELinux del dominio hal_sensors_default, contati in logcat, dmesg E nella console seriale
#      di QEMU (avvio-qemu-*.seriale.log): i rifiuti avc nella VM compaiono solo li'.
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
motivo="i prodotti non contengono le nostre voci hwdb (61-sensor-chuwiandroid.hwdb)"
grep -q "chuwi-sensori/61-sensor-chuwiandroid.hwdb" "$prodotti/installed-files-vendor.txt" 2>/dev/null || exit 1

motivo="avvio di QEMU fallito (vedere $REG.avvio)"
qemu_avviata=1
SERIALE_MARCA=$(mktemp "${TMPDIR:-/tmp}/prova-sensori-marca.XXXXXX")   # la console seriale di QEMU e' piu' recente di questo file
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
ss=$(sh_g 'dumpsys sensorservice')
grep -q 'devInitCheck : 0' <<<"$ss" || errori+=("sensorservice non e' collegato all'HAL (devInitCheck diverso da 0)")
if grep -q 'Could not find android.hardware.sensors.ISensors/default' "$REG.logcat-avvio"; then
    errori+=("il framework non trova ISensors nel manifest VINTF")
fi
sh_g 'dumpsys sensorservice' >"$REG.sensorservice-0" || true
grep -qi 'accelerometer' "$REG.sensorservice-0" && nota "(sensorservice elenca gia' un accelerometro senza simulazione)"
nota "   servizio $(sh_g "pidof $SERVIZIO") ok; HAL: $(grep -c . "$REG.sensorservice-0") righe di sensorservice"

# --- B. accelerometro simulato ---
# Riavvia l'HAL e il framework e aspetta che dumpsys sensorservice elenchi un sensore col nome dato
# ($1, espressione per grep -i).
riavvia_hal_e_attendi() {
    local nome=$1 trovato=0 vecchio nuovo ss
    # sensorservice (dentro system_server) legge l'elenco dei sensori una volta sola, quando si collega
    # all'HAL: dopo un riavvio dell'HAL serve riavviare il framework (zygote). Qui adb resta in piedi.
    vecchio=$(sh_g 'pidof system_server')
    sh_g "stop $RC_SERVIZIO; start $RC_SERVIZIO; sleep 1; setprop ctl.restart zygote" >/dev/null
    for _ in $(seq 1 60); do   # aspetta il nuovo system_server
        sleep 3
        nuovo=$(sh_g 'pidof system_server')
        [ -n "$nuovo" ] && [ "$nuovo" != "$vecchio" ] && break
    done
    for _ in $(seq 1 60); do
        ss=$(sh_g 'dumpsys sensorservice')
        grep -q 'devInitCheck' <<<"$ss" && break
        sleep 3
    done
    for _ in $(seq 1 15); do
        ss=$(sh_g 'dumpsys sensorservice')
        if grep -qi "$nome" <<<"$ss"; then trovato=1; break; fi
        sleep 2
    done
    [ "$trovato" -eq 1 ]
}

nota "B. accelerometro simulato"
sh_g "setprop debug.chuwi.sensori.prova_attiva 1; setprop debug.chuwi.sensori.prova 0,9.81,0; setprop persist.vendor.chuwi.sensori.schermo 0; setprop persist.vendor.chuwi.sensori.correzione 0" >/dev/null
if riavvia_hal_e_attendi 'IIO chuwi-prova Accelerometer'; then
    sh_g 'dumpsys sensorservice' >"$REG.sensorservice-1" || true
    nota "   dumpsys sensorservice elenca: $(grep -i 'IIO chuwi-prova Accelerometer' "$REG.sensorservice-1" | head -n 1 | sed 's/^ *//')"
else
    sh_g 'dumpsys sensorservice' >"$REG.sensorservice-1" || true
    errori+=("dumpsys sensorservice non elenca l'accelerometro simulato")
fi

# --- C. rotazione del display ---
# Rotazione corrente del display (0..3 = ROTATION_0/90/180/270) e rotazione proposta dai sensori
# (WindowOrientationListener, AccelSensorJudge): escono dallo stesso dumpsys.
rotazione() {
    sh_g 'dumpsys window displays' | sed -n 's/^ *mRotation=\([0-9]\).*/\1/p' | head -n 1
}
proposta() {
    sh_g 'dumpsys window displays' | sed -n 's/^ *mProposedRotation=\(-\{0,1\}[0-9]\).*/\1/p' | head -n 1
}
# L'HAL rilegge proprieta' e pannello all'accensione del sensore e poi ogni 2 s (il framework tiene il
# sensore acceso a lungo): basta aspettare qualche secondo.
riaccendi() { sh_g 'settings put system accelerometer_rotation 0' >/dev/null; sleep 2; sh_g 'settings put system accelerometer_rotation 1' >/dev/null; sleep 4; }
nota "C. rotazione automatica"
sh_g 'settings put system accelerometer_rotation 1; settings put system user_rotation 0' >/dev/null
sh_g 'wm set-ignore-orientation-request false' >/dev/null || true
sh_g 'am start -a android.settings.SETTINGS' >/dev/null || true
sleep 6
# $1 = nome, $2 = valore simulato (x,y,z in m/s^2), $3 = rotazione attesa (0..3)
prova_rotazione() {
    local nome=$1 valore=$2 atteso=$3
    sh_g "setprop debug.chuwi.sensori.prova $valore" >/dev/null
    local r=""
    for _ in $(seq 1 12); do
        sleep 1
        r=$(rotazione)
        [ "$r" = "$atteso" ] && break
    done
    nota "   $nome ($valore): rotazione display = $r, proposta dai sensori = $(proposta) (attesa $atteso)"
    [ "$r" = "$atteso" ] || errori+=("$nome: rotazione $r, attesa $atteso")
}
prova_rotazione "dritto" "0,9.81,0" 0
prova_rotazione "inclinato a sinistra (x positivo)" "9.81,0,0" 1
prova_rotazione "dritto di nuovo" "0,9.81,0" 0
prova_rotazione "inclinato a destra (x negativo)" "-9.81,0,0" 3
prova_rotazione "capovolto" "0,-9.81,0" 2

# --- D. catena delle matrici: stesso valore simulato, pannello ruotato ---
nota "D. catena delle matrici (rotazione del pannello forzata)"
sh_g "setprop debug.chuwi.sensori.prova 9.81,0,0" >/dev/null
# schermo 90: naturale = R90 * (g,0,0) = (0,g,0) -> dritto (0); schermo 270 -> (0,-g,0) -> capovolto (2); schermo 0 -> (g,0,0) -> rotazione 1
for caso in "90:0" "270:2" "0:1"; do
    sch=${caso%%:*}; att=${caso##*:}
    sh_g "setprop persist.vendor.chuwi.sensori.schermo $sch" >/dev/null
    riaccendi
    r=""
    for _ in $(seq 1 10); do sleep 1; r=$(rotazione); [ "$r" = "$att" ] && break; done
    nota "   pannello $sch con (9.81,0,0): rotazione display = $r (attesa $att); $(sh_g 'logcat -d -s chuwi-sensori' | grep 'matrice totale' | tail -n 1 | sed 's/.*matrice totale/matrice totale/')"
    [ "$r" = "$att" ] || errori+=("pannello $sch: rotazione $r, attesa $att")
done
sh_g "setprop persist.vendor.chuwi.sensori.schermo auto" >/dev/null

# --- E. sensore IIO finto (dati del Chuwi Hi10 X1) nel sysfs del guest ---
# Prova il percorso VERO: rilevamento in /sys/bus/iio/devices, matrice dalla tabella hwdb di systemd con la
# stringa DMI del Chuwi, scala, lettura dei file. Un tmpfs con l'etichetta vera (sysfs_chuwi_iio) copre
# /sys/bus/iio/devices (QEMU non ha sensori IIO e iio_dummy non da' valori per asse) e un file e'
# montato sopra /sys/class/dmi/id/modalias. Le etichette sono quelle del tablet vero, non la generica sysfs: i due
# file modalias (chuwi-i2c e DMI) sono bind-montati da tmpfs a parte con sysfs_chuwi_modalias e sysfs_chuwi_dmi
# (un tmpfs montato con context= ha una sola etichetta e non si rietichetta).
# Tutto sparisce allo spegnimento della macchina virtuale.
nota "E. sensore IIO finto con i dati del Chuwi (hwdb, scala, lettura sysfs)"
DMI_CHUWI='dmi:bvnAmericanMegatrendsInternational,LLC.:bvrSA10C.N1195.24071902.014:bd09/20/2024:br5.25:efr1.2:svnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:pnHi10X1:pvrDefaultstring:rvnDefaultstring:rnDefaultstring:rvrDefaultstring:cvnDefaultstring:ct30:cvrDefaultstring:skuDefaultstring:pfaDefaultstring:'
IIO=/sys/bus/iio/devices
# Il nucleo IIO e' un modulo (industrialio.ko): caricandolo compare /sys/bus/iio/devices, che poi si copre.
# Un tmpfs con l'etichetta del tipo vero (mount -o context=) fa da sysfs finto: su sysfs vero non si puo' creare nulla.
sh_g "insmod /vendor/lib/modules/industrialio.ko" >/dev/null || true
[ "$(sh_g 'ls -d /sys/bus/iio/devices 2>/dev/null')" = /sys/bus/iio/devices ] || errori+=("/sys/bus/iio/devices non esiste (industrialio.ko non si carica)")
sh_g "mkdir -p /data/local/tmp/fd && mount -t tmpfs -o context=u:object_r:sysfs_chuwi_dmi:s0 tmpfs /data/local/tmp/fd && echo '$DMI_CHUWI' > /data/local/tmp/fd/modalias && mount --bind /data/local/tmp/fd/modalias /sys/class/dmi/id/modalias" >/dev/null || true
sh_g "mount -t tmpfs -o context=u:object_r:sysfs_chuwi_iio:s0 tmpfs $IIO && mkdir -p $IIO/chuwi-i2c/iio:device0 && mkdir -p /data/local/tmp/fm && mount -t tmpfs -o context=u:object_r:sysfs_chuwi_modalias:s0 tmpfs /data/local/tmp/fm && echo acpi:NSA2513:NSA2513: > /data/local/tmp/fm/modalias && touch $IIO/chuwi-i2c/modalias && mount --bind /data/local/tmp/fm/modalias $IIO/chuwi-i2c/modalias && ln -s /sys/bus/i2c $IIO/chuwi-i2c/subsystem && ln -s chuwi-i2c/iio:device0 $IIO/iio:device0 && echo da217 > $IIO/chuwi-i2c/iio:device0/name && echo 0.002395019 > $IIO/chuwi-i2c/iio:device0/in_accel_scale" >/dev/null
iio_raw() { sh_g "cd $IIO/chuwi-i2c/iio:device0 && echo $1 > in_accel_x_raw && echo $2 > in_accel_y_raw && echo $3 > in_accel_z_raw" >/dev/null; }
iio_raw 229 -305 3857   # i valori letti sul tablet appoggiato
[ "$(sh_g "cat /sys/class/dmi/id/modalias")" = "$DMI_CHUWI" ] || errori+=("il file DMI di prova non e' visibile")
sh_g "setprop debug.chuwi.sensori.prova_attiva 0; setprop persist.vendor.chuwi.sensori.schermo 90" >/dev/null
if riavvia_hal_e_attendi 'IIO da217 Accelerometer'; then
    nota "   dumpsys sensorservice elenca: $(sh_g 'dumpsys sensorservice' | grep -i 'IIO da217 Accelerometer' | head -n 1 | sed 's/^ *//')"
    # Accende il sensore (rotazione automatica) e controlla la matrice totale: con il pannello a 90 R(90) * M e'
    # l'identita' e resta la conversione Linux -> Android, diag(-1, -1, 1).
    riaccendi
    sh_g 'logcat -d -s chuwi-sensori' >"$REG.hal-iio" || true
    grep -q 'montaggio: hwdb (sensor:modalias:acpi:NSA2513:NSA2513::dmi:.*pnHi10X1' "$REG.hal-iio" || errori+=("la voce hwdb del Hi10 X1 non e' stata usata (vedere $REG.hal-iio)")
    ml=$(grep 'matrice totale' "$REG.hal-iio" | tail -n 1 || true)
    nota "   ${ml#*: }"
    echo "$ml" | grep -q 'matrice totale \[-1, 0, 0; 0, -1, 0; 0, 0, 1\]' || errori+=("con pannello 90 la matrice totale del Chuwi doveva essere diag(-1, -1, 1)")
    # Inclinazione (pannello 90: naturale = -x, -y, z del grezzo): valori grezzi -> rotazione attesa del display.
    # Sono le misure fatte sul Chuwi vero (Debian, scala 0,002395): dritto y = -g; girato in senso orario x = +g
    # (Android: ROTATION_270 = 3); poi y = +g (capovolto); poi x = -g (girato in senso antiorario, ROTATION_90 = 1).
    for caso in "0 -4000 0:0:dritto (misura Chuwi)" "4000 0 0:3:girato in senso orario (misura Chuwi)" "0 -4000 0:0:dritto di nuovo" "0 3400 0:2:capovolto (misura Chuwi)" "-3500 0 0:1:girato in senso antiorario (misura Chuwi)"; do
        v=${caso%%:*}; resto=${caso#*:}; att=${resto%%:*}; nome=${resto#*:}
        iio_raw $v
        r=""
        for _ in $(seq 1 12); do sleep 1; r=$(rotazione); [ "$r" = "$att" ] && break; done
        nota "   sensore finto, raw ($v), pannello 90: rotazione display = $r (attesa $att, $nome)"
        [ "$r" = "$att" ] || errori+=("IIO finto, $nome: rotazione $r, attesa $att")
    done
    # Senza forzare il pannello (QEMU: DRM dichiara 0): totale = diag(-1,-1,1) * matrice di systemd; raw (4096,0,0) -> naturale (0,g,0).
    sh_g "setprop persist.vendor.chuwi.sensori.schermo auto" >/dev/null
    riaccendi
    iio_raw 4096 0 0
    r=""
    for _ in $(seq 1 12); do sleep 1; r=$(rotazione); [ "$r" = 0 ] && break; done
    nota "   pannello 'auto' (DRM: normale), raw (4096 0 0): rotazione display = $r (attesa 0); $(sh_g 'logcat -d -s chuwi-sensori' | grep 'matrice totale' | tail -n 1 | sed 's/.*matrice totale/matrice totale/')"
    [ "$r" = 0 ] || errori+=("IIO finto, pannello auto: rotazione $r, attesa 0")
    # Giroscopio e luce (HID sensor hub): provati dalla logica (prova/logica.sh), non qui.
else
    errori+=("dumpsys sensorservice non elenca il sensore IIO finto")
fi
sh_g "umount -l /sys/class/dmi/id/modalias; umount -l $IIO/chuwi-i2c/modalias; umount -l $IIO; umount -l /data/local/tmp/fm; umount -l /data/local/tmp/fd" >/dev/null || true

# --- F. SELinux ---
nota "F. SELinux"
sh_g 'logcat -d' >"$REG.logcat" || true
sh_g 'dmesg' >"$REG.dmesg" || true
# I rifiuti avc della VM compaiono nella console seriale (avvio-qemu.sh la scrive in $LAVORO/log/avvio-qemu-<data>.seriale.log),
# non sempre in logcat o dmesg: si prende la piu' recente creata dopo l'avvio di questa prova e la si cerca anche li'.
SERIALE_QEMU=$(find "$LAVORO/log" -maxdepth 1 -name 'avvio-qemu-*.seriale.log' -newer "$SERIALE_MARCA" 2>/dev/null | sort | tail -n 1 || true)
rm -f "$SERIALE_MARCA"
[ -n "$SERIALE_QEMU" ] || nota "   console seriale di QEMU non trovata: rifiuti contati solo in logcat e dmesg"
negati=$(cat "$REG.logcat" "$REG.dmesg" ${SERIALE_QEMU:+"$SERIALE_QEMU"} | grep -c 'avc: *denied.*hal_sensors_default' || true)
nota "   rifiuti del dominio hal_sensors_default: $negati"
if [ "$negati" -gt 0 ]; then
    grep -h 'avc: *denied.*hal_sensors_default' "$REG.logcat" "$REG.dmesg" ${SERIALE_QEMU:+"$SERIALE_QEMU"} | sort -u | head -n 8 | while IFS= read -r r; do nota "     $r"; done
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
