#!/usr/bin/env bash
# Prova in QEMU di R-D5b/SN-1 (funzioni di fotocamera fisse, servizio di rilevamento chuwi-camere-funzioni e due APEX di soli permessi
# com.chuwiandroid.camera.front / .back sempre attivi). Da lanciare sul server come nicfio, senza root. Parte in background
# (--primo-piano per restare in primo piano). Ultima riga: "CAMERE FUNZIONI: SI" oppure "CAMERE FUNZIONI: NO (<motivo>)".
#
# In QEMU non ci sono sensori ACPI ne' camere USB interne: la scelta automatica da' "nessuna" (provata da prova-webcam.sh) e
# "entrambe" e' provata da prova-fotocamera-hal.sh. Qui si provano con il ripiego androidboot.chuwi.camere=<valore> (riga di comando
# del kernel -> ro.boot.chuwi.camere) i casi rimasti, un avvio per caso. In OGNI caso (SN-1, FOT-44) l'avvio deve riuscire, entrambi gli
# APEX devono essere attivi, camera + camera.front + camera.any dichiarate, nessun "disabled via sysprop" e nessun reboot apexd-failed;
# cambia solo l'esito del rilevamento in vendor.chuwi.camere.frontale/posteriore:
#   frontale     -> front=1 back=0
#   posteriore   -> front=0 back=1
#   nessuna      -> front=0 back=0; camera.external sempre presente
# Controlla anche che il servizio abbia finito (esito scritto) e che nessuna proprieta' ro.boot.vendor.apex.* sia impostata.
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
    for _ in $(seq 20); do [ -n "$(sh getprop vendor.chuwi.camere.fonte)" ] && break; sleep 2; done  # il servizio parte in on boot
    sh "pm list features" >"$d/funzioni.txt"
    sh "ls -d /apex/com.chuwiandroid.camera.* 2>&1; getprop ro.boot.chuwi.camere; getprop vendor.chuwi.camere.fonte; getprop vendor.chuwi.camere.frontale; getprop vendor.chuwi.camere.posteriore; getprop ro.boot.vendor.apex.com.chuwiandroid.camera.front; getprop ro.boot.vendor.apex.com.chuwiandroid.camera.back" >"$d/apex.txt"
    sh "dmesg | grep -i 'chuwi_camere_funzioni\\|chuwiandroid.camera'" >"$d/dmesg-servizio.txt" || true
    sh "logcat -d -b all | grep -i 'chuwi-camere\\|chuwiandroid.camera\\|apexd.*camera'" >"$d/logcat-servizio.txt" || true
    echo "funzioni: $(grep -i 'camera' "$d/funzioni.txt" | tr '\n' ' ')"
    echo "apex.txt: $(tr '\n' ' ' <"$d/apex.txt")"
    tiene() { grep -qE "^feature:$1( |\$)" "$d/funzioni.txt"; }
    tiene android.hardware.camera.external || problema "caso $v: manca camera.external"
    for x in android.hardware.camera.front android.hardware.camera android.hardware.camera.any; do
        tiene "$x" || problema "caso $v: manca la funzione $x (funzioni fisse, devono esserci sempre)"
    done
    for n in front back; do
        grep -qx "/apex/com.chuwiandroid.camera.$n" "$d/apex.txt" || problema "caso $v: APEX $n non attivo (devono esserlo sempre)"
    done
    ! grep -q 'disabled via sysprop' "$d/logcat-servizio.txt" "$d/dmesg-servizio.txt" 2>/dev/null || problema "caso $v: apexd ha saltato un APEX 'disabled via sysprop'"
    sh "getprop | grep 'ro.boot.vendor.apex'" >"$d/prop-apex.txt" || true
    [ ! -s "$d/prop-apex.txt" ] || problema "caso $v: impostata una proprieta' ro.boot.vendor.apex.* ($(tr '\n' ' ' <"$d/prop-apex.txt"))"
    sh "dmesg" | grep -qE 'apexd-failed|apexd.*SIGABRT|apexd.*abort' && problema "caso $v: apexd e' andato in crash (reboot,apexd-failed)"
    local fr; fr=$(sed -n '/^[01]$/p' "$d/apex.txt" | head -n 2 | tr '\n' ' ')
    [ "$fr" = "$f $b " ] || problema "caso $v: esito del rilevamento vendor.chuwi.camere.frontale/posteriore '$fr' invece di '$f $b'"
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
