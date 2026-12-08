#!/usr/bin/env bash
# Prova in QEMU di R-D5b (funzioni di fotocamera coerenti con l'hardware: servizio chuwi-camere-funzioni e due APEX di soli permessi
# com.chuwiandroid.camera.front / .back). Da lanciare sul server come nicfio, senza root. Parte in background (--primo-piano per
# restare in primo piano). Ultima riga: "CAMERE FUNZIONI: SI" oppure "CAMERE FUNZIONI: NO (<motivo>)".
#
# In QEMU non ci sono sensori ACPI ne' camere USB interne: la scelta automatica da' "nessuna" (provata da prova-webcam.sh) e
# "entrambe" e' provata da prova-fotocamera-hal.sh. Qui si provano con il ripiego androidboot.chuwi.camere=<valore> (riga di comando
# del kernel -> ro.boot.chuwi.camere) i casi rimasti, un avvio per caso:
#   frontale     -> camera.front + camera.any, NON camera; APEX front attivo, APEX back spento
#   posteriore   -> camera + camera.any, NON camera.front; APEX back attivo, APEX front spento
#   nessuna      -> nessuna delle tre; nessun APEX; camera.external sempre presente
# Controlla anche l'ordine: gli APEX spenti non compaiono in /apex (apexd li ha saltati per ro.boot.vendor.apex.*=none), l'esito sta
# in vendor.chuwi.camere.*, il servizio ha finito e, dal dmesg di init, il tempo che ha fatto aspettare init (< 3,5 s; con il
# ripiego non aspetta l'USB).
# La logica di scelta automatica (USB interne, MIPI) e' provata sull'host da prova-verso-usb.sh.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_CAMERE_FUNZIONI_LOG:-$LAVORO/log}
NOME=prova-camere-funzioni
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5598}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
SELF=$(readlink -f "$0")

usage() {
    cat <<'EOS'
uso: prova-camere-funzioni.sh [--prodotti <cartella>] [--primo-piano]
     prova-camere-funzioni.sh --stato | --help
Tre avvii in QEMU (frontale, posteriore, nessuna) con androidboot.chuwi.camere=<caso>. Porta adb 5598 (QEMU_PORTA_ADB).
Registri: /media/CHUWI-ANDROID/log/prova-camere-funzioni-<data>/. Ultima riga: CAMERE FUNZIONI: SI | NO (<motivo>).
EOS
}
stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { echo "CAMERE FUNZIONI: $1"; case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac; }

PRODOTTI=$PRODOTTI_PREDEFINITI
PRIMO_PIANO=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --primo-piano) PRIMO_PIANO=1; shift ;;
        --interno) PRIMO_PIANO=1; shift ;;
        *) echo "argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
mkdir -p "$LOG"
if [ "$PRIMO_PIANO" = 0 ]; then
    REG=$LOG/$NOME-$(date +%F-%H%M%S).log
    stato "IN CORSO"
    setsid nohup bash "$SELF" --interno --prodotti "$PRODOTTI" >"$REG" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!). Registro: $REG"
    exit 0
fi
[ -n "$ADB" ] || { finale "NO (adb non trovato)"; exit 1; }
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
stato "IN CORSO"
echo "Cartella della prova: $D"

SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
ACCESA=0
spegni() { [ "$ACCESA" = 0 ] || QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true; ACCESA=0; }
trap 'set +e; spegni' EXIT

caso() { # <valore> <front 0|1> <back 0|1>
    local v=$1 f=$2 b=$3 d=$D/$1
    mkdir -p "$d"
    echo "== caso $v (androidboot.chuwi.camere=$v)"
    ACCESA=1
    QEMU_CMDLINE="androidboot.chuwi.camere=$v ${QEMU_CMDLINE:-}" QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" "$PRODOTTI" 600 >"$d/avvio-qemu.txt" 2>&1 || true
    if ! tail -n 1 "$d/avvio-qemu.txt" | grep -q '^AVVIO: SI'; then
        problema "caso $v: la VM non si avvia ($(tail -n 1 "$d/avvio-qemu.txt"))"
        spegni
        return
    fi
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    [ "$(sh getprop sys.boot_completed)" = 1 ] || { problema "caso $v: avvio non completato"; spegni; return; }
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 3
    sh "pm list features" >"$d/funzioni.txt"
    sh "ls -d /apex/com.chuwiandroid.camera.* 2>&1; getprop ro.boot.chuwi.camere; getprop vendor.chuwi.camere.fonte; getprop vendor.chuwi.camere.frontale; getprop vendor.chuwi.camere.posteriore; getprop ro.boot.vendor.apex.com.chuwiandroid.camera.front; getprop ro.boot.vendor.apex.com.chuwiandroid.camera.back" >"$d/apex.txt"
    sh "dmesg | grep -i 'chuwi_camere_funzioni\\|chuwiandroid.camera'" >"$d/dmesg-servizio.txt" || true
    sh "logcat -d -b all | grep -i 'chuwi-camere\\|chuwiandroid.camera\\|apexd.*camera'" >"$d/logcat-servizio.txt" || true
    echo "funzioni: $(grep -i 'camera' "$d/funzioni.txt" | tr '\n' ' ')"
    echo "apex.txt: $(tr '\n' ' ' <"$d/apex.txt")"
    tiene() { grep -qE "^feature:$1( |\$)" "$d/funzioni.txt"; }
    tiene android.hardware.camera.external || problema "caso $v: manca camera.external"
    local atteso_any=$(( f | b ))
    if [ "$f" = 1 ]; then tiene android.hardware.camera.front || problema "caso $v: manca camera.front"; else ! tiene android.hardware.camera.front || problema "caso $v: camera.front dichiarata"; fi
    if [ "$b" = 1 ]; then tiene android.hardware.camera || problema "caso $v: manca camera (posteriore)"; else ! tiene android.hardware.camera || problema "caso $v: camera (posteriore) dichiarata"; fi
    if [ "$atteso_any" = 1 ]; then tiene android.hardware.camera.any || problema "caso $v: manca camera.any"; else ! tiene android.hardware.camera.any || problema "caso $v: camera.any dichiarata"; fi
    for n in front back; do
        local voluto=$f; [ "$n" = back ] && voluto=$b
        if [ "$voluto" = 1 ]; then grep -qx "/apex/com.chuwiandroid.camera.$n" "$d/apex.txt" || problema "caso $v: APEX $n non attivo"
        else ! grep -qx "/apex/com.chuwiandroid.camera.$n" "$d/apex.txt" || problema "caso $v: APEX $n attivo ma doveva essere spento"; fi
    done
    local fr; fr=$(sed -n '/^[01]$/p' "$d/apex.txt" | head -n 2 | tr '\n' ' ')
    [ "$fr" = "$f $b " ] || problema "caso $v: proprieta' vendor.chuwi.camere.frontale/posteriore '$fr' invece di '$f $b'"
    # tempo che il servizio ha fatto aspettare init (dmesg di init: "... took X seconds")
    local t; t=$(grep -o "chuwi_camere_funzioni.*took [0-9.]* seconds\|exited with status.*waiting took [0-9.]* seconds" "$d/dmesg-servizio.txt" | grep -o '[0-9.]* seconds' | head -n 1 || true)
    echo "tempo nel dmesg: '${t:-non trovato}'"
    # nessun crash, nessun rifiuto SELinux del servizio
    sh "logcat -d -b crash" >"$d/crash.txt" || true
    [ ! -s "$d/crash.txt" ] || problema "caso $v: crash durante l'avvio (crash.txt)"
    sh "logcat -d -b all; dmesg" | grep -h 'avc:.*denied' | grep -E 'chuwi_camere_funzioni|apexd_select' | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$d/avc.txt" || true
    [ ! -s "$d/avc.txt" ] || { problema "caso $v: rifiuti SELinux del servizio ($(wc -l <"$d/avc.txt")): $d/avc.txt"; head -n 5 "$d/avc.txt"; }
    spegni
}
caso frontale 1 0
caso posteriore 0 1
caso nessuna 0 0

if [ ${#PROBLEMI[@]} -eq 0 ]; then finale SI; exit 0; fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
