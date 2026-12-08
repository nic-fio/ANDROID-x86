#!/usr/bin/env bash
# Prova in isolamento del binario 3-B (Bluetooth). Da lanciare sul server come nicfio, senza root.
# Ultima riga: "BLUETOOTH: SI" oppure "BLUETOOTH: NO (<motivo>)". Porta adb dell'host: 5582 (QEMU_PORTA_ADB).
#
# Metodo (il QEMU del server non ha un adattatore Bluetooth, e il PC non ne passa uno vero):
#   - fuori dal guest gira root-canal, il controller Bluetooth simulato di AOSP (tools/rootcanal), con
#     due beacon BLE di prova;
#   - nel guest il modulo hci_vhci crea un adattatore hci0 virtuale e chuwi-bt-ponte-vhci
#     (hal/bluetooth/prova/ponte_vhci.c) lo collega a root-canal via TCP (10.0.2.2:6402).
#   Il kernel vede cosi' un adattatore come uno vero: lo sistema con la sua sequenza (come btusb/btintel) e
#   lo concede al canale utente HCI che usa l'HAL di AOSP. Android, HAL e SELinux sono quelli dei prodotti.
#
# Controlli (il primo che fallisce non ferma gli altri; tutti i problemi finiscono nel motivo):
#   1. il sistema dichiara android.hardware.bluetooth(_le) e il servizio bluetooth_manager esiste;
#   2. SENZA adattatore: "cmd bluetooth_manager enable" non fa cadere ne' l'HAL ne' l'app Bluetooth
#      (stato BLE_TURNING_ON, nessun crash in 25 s); poi si uccide il processo Bluetooth mentre aspetta;
#   3. /dev/rfkill ha permessi e etichetta dell'HAL (se i prodotti hanno il componente);
#   4. adattatore collegato a caldo: stato ON (dumpsys bluetooth_manager) entro 60 s, con indirizzo;
#   5. ricerca (classica + BLE, app ProvaBluetooth): parte senza errori, e vede almeno un dispositivo simulato;
#   6. adattatore scollegato e ricollegato a stack acceso: torna a ON; poi spegnimento e riaccensione;
#   6b. il controller sparisce e ricompare piu' volte (anche in fretta, come un chip ri-registrato dal
#      kernel a ogni risveglio): l'HAL non abortisce (nessun "fatal error reading from UART", nessun
#      crash nativo dell'HAL), chiude in ordine ("controller disappeared") e il Bluetooth torna a ON;
#   7. nessun rifiuto SELinux (avc) che riguardi i domini hal_bluetooth_default, bluetooth, vendor_modprobe
#      o l'etichetta di /dev/rfkill;
#   8. a stack acceso (ON) i profili GATT, HID host, A2DP source, AVRCP target e BATTERY sono avviati
#      (voce "Profile: <servizio>" nel dumpsys, che c'e' solo per i servizi davvero partiti).
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_BLUETOOTH_LOG:-$LAVORO/log}
NOME=prova-bluetooth
STATO=$LOG/$NOME.stato
DIR=$(dirname "$(readlink -f "$0")")
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
STRUMENTI=$LAVORO/lavoro/3-B/strumenti
PORTA=${QEMU_PORTA_ADB:-5582}
PORTA_HCI=${PROVA_BLUETOOTH_PORTA_HCI:-6402}
PORTA_TEST=${PROVA_BLUETOOTH_PORTA_TEST:-6401}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)

usage() {
    cat <<'EOF'
uso: prova-bluetooth.sh [--prodotti <cartella>] [--gia-avviata] [--porta P] [--strumenti <cartella>]
     prova-bluetooth.sh --compila
     prova-bluetooth.sh --stato
     prova-bluetooth.sh --help

Prova del binario 3-B (Bluetooth) in QEMU con un adattatore virtuale (vedere l'intestazione dello script
per il metodo e i controlli).
  --prodotti DIR     prodotti della build, in sola lettura, da avviare in QEMU
                     (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
  --gia-avviata      non avvia ne' spegne la VM: usa quella gia' accesa con adb sulla porta indicata
  --porta P          porta adb locale della VM (predefinita 5582, o QEMU_PORTA_ADB)
  --strumenti DIR    dove stanno root-canal, chuwi-bt-ponte-vhci e ProvaBluetooth.apk
                     (predefinito: /media/CHUWI-ANDROID/lavoro/3-B/strumenti)
  --compila          costruisce i tre strumenti (root-canal, ponte, app) passando dalla coda delle build
                     e li copia in <strumenti>; toglie le copie lasciate in out/target/product/*/
                     (altrimenti finirebbero nelle immagini). Poi si lancia la prova.
Le porte 6401-6404 del server servono a root-canal (6402 = HCI, 6401 = canale di prova); se una e' gia'
occupata la prova da NO senza toccare nulla.
Registro: /media/CHUWI-ANDROID/log/prova-bluetooth-<data>/. Stato: log/prova-bluetooth.stato.
EOF
}

stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { # $1 = SI | NO (motivo)
    echo "BLUETOOTH: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
}

PRODOTTI=$PRODOTTI_PREDEFINITI
GIA_AVVIATA=0
COMPILA=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-bluetooth.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --gia-avviata) GIA_AVVIATA=1; shift ;;
        --porta) [ $# -ge 2 ] || { echo "prova-bluetooth.sh: manca il valore di --porta" >&2; exit 2; }; PORTA=$2; shift 2 ;;
        --strumenti) [ $# -ge 2 ] || { echo "prova-bluetooth.sh: manca il valore di --strumenti" >&2; exit 2; }; STRUMENTI=$2; shift 2 ;;
        --compila) COMPILA=1; shift ;;
        *) echo "prova-bluetooth.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

if [ "$COMPILA" = 1 ]; then
    mkdir -p "$STRUMENTI"
    PRODOTTO_OUT=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
    "$LAVORO/script/coda-build.sh" 3B-strumenti -- bash -c "
        set -e
        cd $LAVORO/aosp && source build/envsetup.sh >/dev/null && lunch chuwiandroid_x86_64-aosp_current-userdebug >/dev/null
        m -j8 root-canal chuwi-bt-ponte-vhci ProvaBluetooth
        cp out/host/linux-x86/bin/root-canal $STRUMENTI/
        cp $PRODOTTO_OUT/vendor/bin/chuwi-bt-ponte-vhci $STRUMENTI/
        cp \$(find out/soong/.intermediates -name ProvaBluetooth.apk -path '*bluetooth*' | head -n 1) $STRUMENTI/ProvaBluetooth.apk
        rm -rf $PRODOTTO_OUT/vendor/bin/chuwi-bt-ponte-vhci $PRODOTTO_OUT/system/app/ProvaBluetooth
        ls -l $STRUMENTI
    "
    exit $?
fi

[ -n "$ADB" ] || { echo "BLUETOOTH: NO (adb non trovato)"; exit 1; }
for f in root-canal chuwi-bt-ponte-vhci ProvaBluetooth.apk; do
    [ -f "$STRUMENTI/$f" ] || { echo "BLUETOOTH: NO (manca $STRUMENTI/$f: lanciare prova-bluetooth.sh --compila)"; exit 1; }
done
mkdir -p "$LOG"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
stato "IN CORSO"

for p in "$PORTA_TEST" "$PORTA_HCI" 6403 6404; do
    if ss -ltn 2>/dev/null | awk '{print $4}' | grep -q ":$p\$"; then
        finale "NO (la porta $p del server e' gia' occupata: un altro root-canal?)"
        exit 1
    fi
done

PID_RC=
AVVIATA_DA_NOI=0
pulizia() {
    set +e
    [ -n "$PID_RC" ] && kill "$PID_RC" 2>/dev/null
    if [ "$AVVIATA_DA_NOI" = 1 ]; then
        QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1
    fi
}
trap pulizia EXIT

SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
# sempre riuscita: il codice d'uscita del comando remoto non interessa (set -e / pipefail)
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

echo "== 0. Controller simulato (root-canal) e VM"
# root-canal e' un programma dell'host: le sue librerie (libbase, ...) stanno in out/host di AOSP
LD_LIBRARY_PATH=$LAVORO/aosp/out/host/linux-x86/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH} \
    "$STRUMENTI/root-canal" >"$D/root-canal.log" 2>&1 &
PID_RC=$!
sleep 2
kill -0 "$PID_RC" 2>/dev/null || { finale "NO (root-canal non parte, vedere $D/root-canal.log)"; exit 1; }

if [ "$GIA_AVVIATA" = 0 ]; then
    AVVIATA_DA_NOI=1
    QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
    if ! tail -n 1 "$D/avvio-qemu.txt" | grep -q '^AVVIO: SI'; then
        finale "NO (la VM non si avvia: $(tail -n 1 "$D/avvio-qemu.txt"))"
        exit 1
    fi
fi
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
if [ "$(sh getprop sys.boot_completed)" != 1 ]; then
    finale "NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi
# da root: con SELinux in enforcing la shell di adb non puo' leggere /vendor ne' caricare moduli
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
echo "SELinux: $(sh getenforce)"
sh getenforce | grep -q Enforcing || problema "SELinux non e' in enforcing"

stato_bt() { sh "dumpsys bluetooth_manager" | sed -n 's/^ *State: *//p' | head -n 1; }
attendi_stato() { # $1 = stato atteso, $2 = secondi
    local i
    for ((i = 0; i < $2; i += 2)); do
        [ "$(stato_bt)" = "$1" ] && return 0
        sleep 2
    done
    return 1
}
pid_di() { sh "pidof $1" | awk '{print $1}'; }

echo "== 1. Funzioni dichiarate e servizio"
sh "pm list features" >"$D/features.txt"
grep -q 'android.hardware.bluetooth$' "$D/features.txt" || problema "manca la funzione android.hardware.bluetooth"
grep -q 'android.hardware.bluetooth_le' "$D/features.txt" || problema "manca la funzione android.hardware.bluetooth_le"
# su file e non in pipe: con pipefail "grep -q" chiude prima e la pipe risulterebbe fallita
# ("dumpsys -l" e non "service list": quest'ultimo interroga ogni servizio e subito dopo l'avvio si ferma a meta')
sh "dumpsys -l" >"$D/servizi.txt"
grep -q 'bluetooth_manager' "$D/servizi.txt" || problema "il servizio bluetooth_manager non esiste"
sh "pidof android.hardware.bluetooth-service.chuwi" | grep -q '[0-9]' || problema "il processo dell'HAL Bluetooth non gira"
sh "lsmod" >"$D/lsmod-iniziale.txt"
grep -q '^bluetooth ' "$D/lsmod-iniziale.txt" || problema "il modulo bluetooth non e' caricato all'avvio (senza, l'HAL fallisce e lo stack si riavvia di continuo)"

echo "== 2. Senza adattatore"
sh "cmd bluetooth_manager disable" >/dev/null || true
sleep 3
HAL0=$(pid_di android.hardware.bluetooth-service.chuwi)
sh "logcat -c" >/dev/null || true
sh "cmd bluetooth_manager enable" >/dev/null || true
sleep 25
HAL1=$(pid_di android.hardware.bluetooth-service.chuwi)
echo "HAL: pid $HAL0 -> $HAL1; stato: $(stato_bt)"
[ -n "$HAL1" ] && [ "$HAL0" = "$HAL1" ] || problema "senza adattatore l'HAL si e' fermato o riavviato (pid $HAL0 -> $HAL1)"
sh "logcat -d -b crash" >"$D/crash-senza-adattatore.txt" || true
grep -q -i 'bluetooth' "$D/crash-senza-adattatore.txt" && problema "senza adattatore e' caduto un processo Bluetooth (vedere crash-senza-adattatore.txt)"
case "$(stato_bt)" in BLE_TURNING_ON | TURNING_ON | ON | BLE_ON) ;; *) problema "senza adattatore lo stato e' '$(stato_bt)' (atteso: in accensione)" ;; esac
# il processo Bluetooth muore mentre aspetta (come dopo un riavvio dello stack): l'adattatore che
# arriva dopo non deve trovare l'HAL in uno stato bloccato (punto 4)
sh "kill -9 \$(pidof com.android.bluetooth)" >/dev/null || true
sleep 8

echo "== 3. /dev/rfkill"
RFK=$(sh "ls -lZ /dev/rfkill")
echo "$RFK"
if [ "$(sh 'ls /vendor/etc/init/chuwi-bluetooth.rc')" = /vendor/etc/init/chuwi-bluetooth.rc ]; then
    echo "$RFK" | grep -q 'bluetooth *bluetooth' || problema "/dev/rfkill non e' dell'utente bluetooth: $RFK"
    echo "$RFK" | grep -q 'chuwi_rfkill_device' || problema "/dev/rfkill non ha l'etichetta chuwi_rfkill_device: $RFK"
else
    echo "(i prodotti non hanno il file init del componente: controllo saltato)"
fi

echo "== 4. Adattatore collegato a caldo"
A push "$STRUMENTI/chuwi-bt-ponte-vhci" /data/local/tmp/ponte >"$D/push.txt" 2>&1 || problema "invio del ponte al guest non riuscito"
sh "chmod 755 /data/local/tmp/ponte; modprobe -d /vendor/lib/modules hci_vhci 2>&1 | grep -v softdep; for i in 1 2 3 4 5 6 7 8 9 10; do [ -e /dev/vhci ] && break; sleep 1; done; [ -e /dev/vhci ] && echo VHCI-PRESENTE" >"$D/vhci.txt"
grep -q 'VHCI-PRESENTE' "$D/vhci.txt" || problema "/dev/vhci non c'e' (modulo hci_vhci non caricato: $(tail -n 2 "$D/vhci.txt" | tr '\n' ' '))"
sh "(nohup /data/local/tmp/ponte 10.0.2.2 $PORTA_HCI >/data/local/tmp/ponte.log 2>&1 &); sleep 4; cat /data/local/tmp/ponte.log; ls /sys/class/bluetooth" >"$D/ponte.txt"
grep -q 'ponte pronto' "$D/ponte.txt" || problema "il ponte non e' partito: $(cat "$D/ponte.txt" | tr '\n' ' ')"
grep -q 'hci0' "$D/ponte.txt" || problema "il kernel non ha creato hci0"
if attendi_stato ON 60; then
    echo "stato: ON"
else
    problema "il Bluetooth non va a ON entro 60 s (stato: $(stato_bt))"
fi
sh "dumpsys bluetooth_manager" >"$D/dumpsys-on.txt"
ADDR=$(sed -n 's/^ *Address: *//p' "$D/dumpsys-on.txt" | head -n 1)
echo "indirizzo: $ADDR"
# dumpsys nasconde i primi quattro byte dell'indirizzo (XX:XX:XX:XX:..): basta che ci sia un indirizzo
echo "$ADDR" | grep -q -E '^([0-9A-FX]{2}:){5}[0-9A-FX]{2}$' || problema "indirizzo dell'adattatore assente o non valido: '$ADDR'"
sh "ls /sys/class/bluetooth; dmesg | grep -i -E 'Bluetooth: hci0|hci0:' | tail -n 8" >"$D/kernel-hci.txt"

echo "== 5. Ricerca"
if A install -r "$STRUMENTI/ProvaBluetooth.apk" >"$D/install.txt" 2>&1; then
    sh "pm grant org.chuwiandroid.provabluetooth android.permission.BLUETOOTH_SCAN; pm grant org.chuwiandroid.provabluetooth android.permission.BLUETOOTH_CONNECT" >/dev/null || true
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
    sh "logcat -c" >/dev/null || true
    sh "am start -W -n org.chuwiandroid.provabluetooth/.ProvaBluetoothActivity" >/dev/null || true
    sleep 20
    sh "logcat -d -s ProvaBluetooth:I" >"$D/ricerca.txt"
    cat "$D/ricerca.txt" | grep -v '^---' || true
    grep -q 'RICERCA_AVVIATA: true' "$D/ricerca.txt" || problema "la ricerca classica non e' partita"
    grep -q 'BLE_AVVIATA: si' "$D/ricerca.txt" || problema "la ricerca BLE non e' partita"
    TROVATI=$(grep -c 'TROVATO:' "$D/ricerca.txt" || true)
    [ "$TROVATI" -ge 1 ] || problema "la ricerca non ha visto nessun dispositivo simulato (attesi i beacon di root-canal)"
    echo "dispositivi visti: $TROVATI"
else
    problema "installazione di ProvaBluetooth non riuscita ($(tail -n 1 "$D/install.txt"))"
fi

echo "== 6a. Adattatore scollegato e ricollegato (stack acceso)"
sh "pkill ponte" >/dev/null || true
sleep 15
echo "stato dopo lo scollegamento: $(stato_bt)"
sh "(nohup /data/local/tmp/ponte 10.0.2.2 $PORTA_HCI >/data/local/tmp/ponte.log 2>&1 &); sleep 4; ls /sys/class/bluetooth" >"$D/ponte2.txt"
grep -q 'hci0' "$D/ponte2.txt" || problema "dopo il ricollegamento il kernel non ha creato hci0"
attendi_stato ON 120 || problema "dopo lo scollegamento e il ricollegamento il Bluetooth non torna a ON (stato: $(stato_bt))"
echo "stato: $(stato_bt)"

echo "== 6b. Controller che sparisce e ricompare (piu' volte, anche in fretta)"
sh "logcat -c" >/dev/null || true
sh "logcat -b crash -c" >/dev/null || true
for giro in 1 2 3 4; do
    HALA=$(pid_di android.hardware.bluetooth-service.chuwi)
    sh "pkill ponte" >/dev/null || true
    # giri 1-3: ricompare dopo qualche secondo; giro 4: quasi subito (stack ancora in chiusura)
    if [ "$giro" = 4 ]; then sleep 1; else sleep 10; fi
    sh "(nohup /data/local/tmp/ponte 10.0.2.2 $PORTA_HCI >/data/local/tmp/ponte.log 2>&1 &); sleep 4; ls /sys/class/bluetooth" >"$D/ponte-giro$giro.txt"
    grep -q 'hci' "$D/ponte-giro$giro.txt" || problema "giro $giro: dopo il ritorno il kernel non ha creato un hci"
    attendi_stato ON 120 || problema "giro $giro: il Bluetooth non torna a ON (stato: $(stato_bt))"
    HALB=$(pid_di android.hardware.bluetooth-service.chuwi)
    echo "giro $giro: $(tr '\n' ' ' <"$D/ponte-giro$giro.txt") stato: $(stato_bt); HAL pid $HALA -> $HALB"
    [ -n "$HALB" ] || problema "giro $giro: l'HAL non gira dopo il ritorno del controller"
done
sh "logcat -d -b all" >"$D/logcat-sparizioni.txt" || true
sh "logcat -d -b crash" >"$D/crash-sparizioni.txt" || true
if grep -q 'fatal error reading from UART' "$D/logcat-sparizioni.txt"; then
    problema "l'HAL ha abortito alla sparizione del controller (fatal error reading from UART)"
fi
if grep -E 'DEBUG|libc|Fatal signal|F/' "$D/crash-sparizioni.txt" | grep -q 'bluetooth-service'; then
    problema "crash nativo dell'HAL alla sparizione del controller (vedere crash-sparizioni.txt)"
fi
CHIUSURE=$(grep -c 'HCI controller disappeared' "$D/logcat-sparizioni.txt" || true)
echo "chiusure ordinate dell'HAL: $CHIUSURE"
[ "$CHIUSURE" -ge 1 ] || problema "l'HAL non ha registrato la sparizione del controller (nessun 'HCI controller disappeared')"

echo "== 6. Spegnimento e riaccensione"
sh "cmd bluetooth_manager disable" >/dev/null || true
attendi_stato OFF 30 || problema "il Bluetooth non va a OFF (stato: $(stato_bt))"
sh "cmd bluetooth_manager enable" >/dev/null || true
attendi_stato ON 60 || problema "dopo la riaccensione il Bluetooth non torna a ON (stato: $(stato_bt))"
echo "stato: $(stato_bt)"

echo "== 7. SELinux e processi"
sh "dmesg" >"$D/dmesg.txt"
sh "logcat -d -b all" >"$D/logcat.txt" || true
grep 'avc:' "$D/dmesg.txt" "$D/logcat.txt" | grep -E 'scontext=u:r:(hal_bluetooth_default|bluetooth|vendor_modprobe):|tcontext=u:object_r:(chuwi_rfkill_device|hal_bluetooth[a-z_]*):' \
    | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-bluetooth.txt" || true
if [ -s "$D/avc-bluetooth.txt" ]; then
    problema "rifiuti SELinux che riguardano il Bluetooth ($(wc -l <"$D/avc-bluetooth.txt")): vedere avc-bluetooth.txt"
    head -n 5 "$D/avc-bluetooth.txt"
fi
# (solo una nota: non e' del Bluetooth ma di SystemUI, che gira come platform_app invece che systemui_app)
grep -q 'bluetooth_lea_prop' "$D/dmesg.txt" && echo "nota: SystemUI (platform_app) non puo' leggere persist.bluetooth.leaudio_dynamic_switcher.mode (bluetooth_lea_prop): da risolvere dove si decide il dominio di SystemUI, non nel Bluetooth"
sh "logcat -d -b crash" >"$D/crash.txt" || true
# (solo una nota: scollegare l'adattatore a stack acceso fa ripartire lo stack, e' previsto)
grep -q -i -E 'bluetooth' "$D/crash.txt" && echo "nota: durante la prova e' ripartito un processo Bluetooth (vedere crash.txt)"
sh "dumpsys bluetooth_manager" >"$D/dumpsys-finale.txt"

echo "== 8. Profili avviati"
# ProfileService.dump() scrive "Profile: <nome della classe>" per ogni profilo avviato (registrato in
# AdapterService): e' lo stato reale, non la sola proprieta' bluetooth.profile.*.enabled.
if [ "$(stato_bt)" != ON ]; then
    problema "profili non verificabili: il Bluetooth non e' ON (stato: $(stato_bt))"
else
    for coppia in GattService:GATT HidHostService:HID_HOST A2dpService:A2DP AvrcpTargetService:AVRCP BatteryService:BATTERY; do
        if grep -q "^ *Profile: ${coppia%%:*}\$" "$D/dumpsys-finale.txt"; then
            echo "profilo avviato: ${coppia#*:}"
        else
            problema "il profilo ${coppia#*:} (${coppia%%:*}) non risulta avviato: manca la proprieta' bluetooth.profile.*.enabled o il servizio non e' partito"
        fi
    done
fi

if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale "SI"
    exit 0
fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
