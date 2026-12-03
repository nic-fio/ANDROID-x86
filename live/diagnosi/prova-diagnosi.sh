#!/usr/bin/env bash
# Prova di isolamento del binario 2-C (gate 2.2): il canale di diagnosi in QEMU, sul server.
# Simula il telefono in tethering con una scheda di rete USB di QEMU (usb-net su xhci, rete utente
# 10.1.2.0/24 col server a 10.1.2.2) e la chiavetta con una seconda unita' USB (usb-storage) che porta
# la partizione di riserva GPT "chuwi-log". Tre avvii, ognuno con un proprio ricevitore:
#   A  chuwi.diagnosi=1 + avvio fatto fallire apposta (init si blocca prima dello zygote, la home non
#      arriva): i registri devono comparire sul server E sulla riserva (nessuna regola SELinux negata).
#   B  chuwi.diagnosi=1 con avvio sano: il sistema parte comunque, il ponte adb funziona.
#   C  senza il parametro: nulla parte e non arriva nulla al server.
#   D  avvio sano con la scheda di rete USB che arriva TARDI (collegata a caldo dal monitor di QEMU dopo
#      TARDI_D secondi, come un telefono a cui si accende il tethering a sistema gia' avviato), piu' un
#      altro dispositivo USB (tavoletta) sempre presente: diag.log deve dire che aspetta e cosa vede,
#      poi la scheda, l'indirizzo e il primo blocco accettato; e il wake lock deve essere preso.
# Da lanciare sul server come utente nicfio, in background (usa circa 10 minuti); non serve root.
# Ultima riga: "DIAGNOSI: SI" oppure "DIAGNOSI: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
AOSP=$LAVORO/aosp
HOSTBIN=$AOSP/out/host/linux-x86/bin
DIR=$(dirname "$(readlink -f "$0")")
PROVE=${PROVE:-$LAVORO/script/prove}
PRODOTTI=${PRODOTTI:-$LAVORO/lavoro/2-C/prodotti-prova}
AREA=$LAVORO/lavoro/2-C/prova
PORTA_ADB_QEMU=${PORTA_ADB_QEMU:-5583}
PORTA_RIC=${PORTA_RIC:-18765}
PORTA_PONTE=${PORTA_PONTE:-15586}
ATTESA_A=${ATTESA_A:-150}
TARDI_D=${TARDI_D:-45}
TS=$(date +%Y-%m-%d-%H%M%S)
REG=$LOG/prova-diagnosi-$TS.log
STATO=$LOG/prova-diagnosi.stato
ADB=$HOSTBIN/adb
ESP_UUID=3f2a7c1e-5b44-4c1d-9a6e-0d2f7b8c9e10
OFF_RISERVA=9437184 # partizione 2 della chiavetta: settore 18432 (da 512 byte)

usage() {
    cat <<'EOF'
uso: prova-diagnosi.sh [--ricomponi] [--solo A|B|C|D]
     prova-diagnosi.sh --stato
     prova-diagnosi.sh --help

Prova del canale di diagnosi in QEMU (binario 2-C, gate 2.2). Se i prodotti di prova non ci sono (o
con --ricomponi) li compone prova/componi-prodotti.sh. Poi quattro avvii (A: avvio guasto con
diagnosi; B: avvio sano con diagnosi e ponte adb; C: senza il parametro, nulla parte; D: scheda di
rete USB collegata in ritardo), ciascuno con
un ricevitore proprio (porta 18765) e una chiavetta virtuale con la partizione "chuwi-log".
Registro: /media/CHUWI-ANDROID/log/prova-diagnosi-<AAAA-MM-GG-HHMMSS>.log; i registri ricevuti stanno
in /media/CHUWI-ANDROID/lavoro/2-C/prova/<avvio>/. Usa la porta adb di QEMU 5583 (PORTA_ADB_QEMU) e nessun'altra.
Ultima riga: "DIAGNOSI: SI" oppure "DIAGNOSI: NO (<motivo>)".
  --stato   stampa lo stato dell'ultima esecuzione
EOF
}

solo=
ricomponi=0
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "nessuna prova registrata"; exit 0 ;;
        --ricomponi) ricomponi=1 ;;
        --solo) solo=${2:?--solo richiede A, B, C o D}; shift ;;
        *) echo "prova-diagnosi.sh: parametro sconosciuto: $1" >&2; exit 2 ;;
    esac
    shift
done

mkdir -p "$LOG" "$AREA"
exec > >(tee -a "$REG") 2>&1
echo "IN CORSO ($TS)" >"$STATO"
fine() { # $1 = SI | NO, $2 = motivo
    if [ "$1" = SI ]; then
        echo "FINITO OK" >"$STATO"
        echo "DIAGNOSI: SI"
        exit 0
    fi
    echo "FALLITO: $2" >"$STATO"
    echo "DIAGNOSI: NO ($2)"
    exit 1
}
fallisci() { fine NO "$1"; }

[ -x "$PROVE/avvio-qemu.sh" ] || fallisci "manca $PROVE/avvio-qemu.sh"
if [ $ricomponi = 1 ] || [ ! -f "$PRODOTTI/super.img" ]; then
    echo "=== composizione dei prodotti di prova ==="
    bash "$DIR/prova/componi-prodotti.sh" || fallisci "composizione dei prodotti fallita"
fi

ric_pid=
ferma_tutto() {
    [ -z "$ric_pid" ] || kill "$ric_pid" 2>/dev/null || true
    ric_pid=
    QEMU_PORTA_ADB=$PORTA_ADB_QEMU "$PROVE/avvio-qemu.sh" --ferma >/dev/null 2>&1 || true
}
trap ferma_tutto EXIT

# Chiavetta virtuale: disco GPT di 128 MiB con una partizione "chuwi-log" in ext4 (come la fara' lo
# script di scrittura della chiavetta).
crea_chiavetta() { # $1 = file
    rm -f "$1"
    truncate -s 128M "$1"
    # Come la chiavetta vera: una ESP (il suo PARTUUID e' androidboot.boot_part_uuid) e "chuwi-log".
    sfdisk -q "$1" <<EOF
label: gpt
start=2048, size=16384, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, uuid=$ESP_UUID, name="esp"
start=18432, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="chuwi-log"
EOF
    mke2fs -q -t ext4 -L chuwi-log -O ^has_journal -E offset=$OFF_RISERVA "$1" 110000k
}
# Disco che NON e' quello di avvio, con una partizione GPT "chuwi-log" in ext4: la diagnosi non deve
# ne' montarlo ne' modificarlo (si confronta l'impronta sha256 prima e dopo).
crea_esca() { # $1 = file
    rm -f "$1"
    truncate -s 64M "$1"
    sfdisk -q "$1" <<'EOF'
label: gpt
start=2048, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="chuwi-log"
EOF
    mke2fs -q -t ext4 -L chuwi-log -O ^has_journal -E offset=1048576 "$1" 60000k
}
# Estrae un file dalla partizione di riserva: stampa il contenuto di <dir>/<nome>.
leggi_riserva() { # $1 = immagine, $2 = nome
    local sess
    sess=$("$HOSTBIN/debugfs" -R "ls -p /" "$1?offset=$OFF_RISERVA" 2>/dev/null | awk -F/ '$6 ~ /^[0-9]+-[0-9]+-/ { print $6; exit }')
    [ -n "$sess" ] || return 1
    "$HOSTBIN/debugfs" -R "cat /$sess/$2" "$1?offset=$OFF_RISERVA" 2>/dev/null
}

# Comando HMP al monitor di QEMU di questa prova (stesso socket di avvio-qemu.sh).
monitor_qemu() { # $1 = comando
    python3 -I -c '
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(3)
s.connect(sys.argv[1])
def leggi():
    out = b""
    try:
        while True:
            d = s.recv(65536)
            if not d:
                break
            out += d
            if b"(qemu)" in out[-32:]:
                break
    except socket.timeout:
        pass
    return out
leggi()
s.sendall(sys.argv[2].encode() + b"\n")
sys.stdout.write(leggi().decode("utf-8", "replace"))
' "$LOG/avvio-qemu-$PORTA_ADB_QEMU.run/monitor.sock" "$1"
}

# $4 (facoltativo) = secondi dopo i quali collegare a caldo la scheda di rete USB: in quel caso all'avvio
# la scheda non c'e' (resta la rete utente di QEMU, senza dispositivo) e c'e' una tavoletta USB al suo posto.
avvia() { # $1 = nome dell'avvio, $2 = parametri del kernel in piu', $3 = secondi di attesa
    local nome=$1 extra=$2 attesa=$3 tardi=${4:-} usbnet="-device usb-net,netdev=tel,bus=xhci.0" altro=
    if [ -n "$tardi" ]; then
        usbnet=
        altro="-device usb-tablet,bus=xhci.0"
    fi
    CART=$AREA/$nome
    rm -rf "$CART"
    mkdir -p "$CART/tablet"
    crea_chiavetta "$CART/chiavetta.img"
    crea_esca "$CART/esca.img"
    SHA_ESCA=$(sha256sum "$CART/esca.img" | cut -d" " -f1)
    DIAGNOSI_PIDFILE=$CART/ric.pid bash "$DIR/ricevitore-diagnosi.sh" --porta "$PORTA_RIC" --porta-adb "$PORTA_PONTE" \
        --cartella "$CART/tablet" >"$CART/ric.avvio" 2>&1 || fallisci "ricevitore non partito ($nome)"
    ric_pid=$(cat "$CART/ric.pid")
    echo "--- avvio $nome: $extra"
    local esito=0
    if [ -n "$tardi" ]; then
        (
            for _ in $(seq 1 120); do [ -S "$LOG/avvio-qemu-$PORTA_ADB_QEMU.run/monitor.sock" ] && break; sleep 1; done
            sleep "$tardi"
            monitor_qemu "device_add usb-net,netdev=tel,bus=xhci.0,id=telefono" >"$CART/tardi.out" 2>&1
            echo "scheda collegata a caldo alle $(date +%T)" >>"$CART/tardi.out"
        ) &
        tardi_pid=$!
    fi
    QEMU_PORTA_ADB=$PORTA_ADB_QEMU QEMU_MEM=4096 \
        QEMU_EXTRA="-device qemu-xhci,id=xhci -netdev user,id=tel,net=10.1.2.0/24,host=10.1.2.2,dhcpstart=10.1.2.15 $usbnet $altro -drive file=$CART/esca.img,if=none,id=esca,format=raw -device usb-storage,drive=esca,bus=xhci.0 -drive file=$CART/chiavetta.img,if=none,id=chiav,format=raw -device usb-storage,drive=chiav,bus=xhci.0" \
        QEMU_CMDLINE="chuwi.diagnosi.boot_part_uuid=$ESP_UUID $extra" \
        "$PROVE/avvio-qemu.sh" "$PRODOTTI" "$attesa" >"$CART/avvio-qemu.out" 2>&1 || esito=$?
    tail -n 3 "$CART/avvio-qemu.out" | sed 's/^/    /'
    ESITO_AVVIO=$(tail -n 1 "$CART/avvio-qemu.out")
    [ -z "$tardi" ] || wait "$tardi_pid" 2>/dev/null || true
    return 0
}
sessioni() { ls -1d "$CART"/tablet/*/ 2>/dev/null | wc -l; }
contiene() { # $1 = file, $2 = testo (fisso)
    grep -qF -- "$2" "$1" 2>/dev/null
}
denied() { # righe "avc: denied" con chuwi_diag in kmsg.log di una sessione
    grep -h "avc:  *denied.*scontext=u:r:chuwi_diag:s0" "$1" 2>/dev/null || true
}

ok_A=; ok_B=; ok_C=; ok_D=

if [ -z "$solo" ] || [ "$solo" = A ]; then
    echo "=== A: avvio guasto con diagnosi ==="
    avvia A "androidboot.guasto=1 chuwi.diagnosi=1 chuwi.diagnosi.server=10.1.2.2:$PORTA_RIC" "$ATTESA_A"
    case "$ESITO_AVVIO" in "AVVIO: NO"*) ;; *) fallisci "A: l'avvio guasto doveva fallire, invece: $ESITO_AVVIO" ;; esac
    [ "$(sessioni)" = 1 ] || fallisci "A: sessioni sul server: $(sessioni) (attesa 1)"
    S=$(ls -1d "$CART"/tablet/*/ | head -n 1)
    echo "sessione: $S ($(ls "$S" | tr '\n' ' '))"
    for f in kmsg.log logcat.log diag.log stato.log; do
        [ -s "$S/$f" ] || fallisci "A: manca o e' vuoto $f sul server"
    done
    contiene "$S/kmsg.log" "PROVA-GUASTO" || fallisci "A: kmsg.log senza il marcatore del guasto"
    contiene "$S/kmsg.log" "chuwi_diag" || fallisci "A: kmsg.log senza la partenza del servizio chuwi_diag"
    contiene "$S/logcat.log" "PROVA-GUASTO" || fallisci "A: logcat.log senza il marcatore del guasto"
    contiene "$S/diag.log" "scheda USB" || fallisci "A: diag.log: la scheda scelta non e' USB"
    contiene "$S/diag.log" "dhcp bound" || fallisci "A: diag.log senza l'indirizzo DHCP"
    contiene "$S/diag.log" "wake lock chuwi-diag preso" || fallisci "A: diag.log: wake lock non preso"
    contiene "$S/diag.log" "all'avvio: usb " || fallisci "A: diag.log senza i dispositivi USB visti all'avvio"
    contiene "$S/diag.log" "il server ha accettato il primo blocco" || fallisci "A: diag.log senza la conferma del primo blocco"
    contiene "$S/diag.log" "riserva: montata" || fallisci "A: diag.log: riserva non montata"
    d=$(denied "$S/kmsg.log")
    if [ -n "$d" ]; then
        echo "rifiuti SELinux del servizio:"
        echo "$d" | sed 's/^/    /'
        fallisci "A: rifiuti SELinux (vedi registro)"
    fi
    # Riserva: gli stessi registri sulla chiavetta (tolgo l'ultima riga, che puo' essere tagliata).
    for f in kmsg.log diag.log; do
        leggi_riserva "$CART/chiavetta.img" "$f" >"$CART/riserva-$f" || fallisci "A: nessuna cartella di sessione sulla riserva"
        [ -s "$CART/riserva-$f" ] || fallisci "A: $f vuoto sulla riserva"
    done
    contiene "$CART/riserva-kmsg.log" "PROVA-GUASTO" || fallisci "A: la riserva non ha il marcatore del guasto"
    contiene "$CART/riserva-diag.log" "riserva: montata" || fallisci "A: diag.log della riserva incompleto"
    contiene "$S/diag.log" "sul disco di avvio" || fallisci "A: diag.log non dice che la riserva e' sul disco di avvio"
    ferma_tutto
    # Il disco esca (NON di avvio) ha anch'esso una partizione "chuwi-log": deve essere intatto.
    [ "$(sha256sum "$CART/esca.img" | cut -d' ' -f1)" = "$SHA_ESCA" ] || fallisci "A: il disco esca (non di avvio) e' stato modificato"
    echo "A: ok (server: $(du -sk "$S" | cut -f1) KiB; riserva: kmsg $(wc -c <"$CART/riserva-kmsg.log") byte; disco esca intatto)"
    ok_A=1
fi

if [ -z "$solo" ] || [ "$solo" = B ]; then
    echo "=== B: avvio sano con diagnosi e ponte adb ==="
    avvia B "chuwi.diagnosi=1 chuwi.diagnosi.server=10.1.2.2:$PORTA_RIC" 300
    [ "$ESITO_AVVIO" = "AVVIO: SI" ] || fallisci "B: l'avvio con la diagnosi accesa non e' riuscito: $ESITO_AVVIO"
    [ "$(sessioni)" = 1 ] || fallisci "B: sessioni sul server: $(sessioni) (attesa 1)"
    S=$(ls -1d "$CART"/tablet/*/ | head -n 1)
    sleep 10
    contiene "$S/diag.log" "dhcp bound" || fallisci "B: diag.log senza l'indirizzo DHCP"
    contiene "$S/logcat.log" "ActivityManager" || fallisci "B: logcat.log senza righe del sistema"
    d=$(denied "$S/kmsg.log")
    if [ -n "$d" ]; then
        echo "rifiuti SELinux del servizio:"
        echo "$d" | sed 's/^/    /'
        fallisci "B: rifiuti SELinux (vedi registro)"
    fi
    # Ponte adb: il tablet si e' collegato al ricevitore; dal server "adb connect" lo raggiunge.
    "$ADB" connect 127.0.0.1:$PORTA_PONTE >/dev/null 2>&1 || true
    sleep 3
    bc=$("$ADB" -s 127.0.0.1:$PORTA_PONTE shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
    "$ADB" disconnect 127.0.0.1:$PORTA_PONTE >/dev/null 2>&1 || true
    [ "$bc" = 1 ] || fallisci "B: ponte adb: getprop sys.boot_completed via 127.0.0.1:$PORTA_PONTE = '$bc' (atteso 1)"
    echo "B: ok (ponte adb risponde, sessione $S)"
    ferma_tutto
    ok_B=1
fi

if [ -z "$solo" ] || [ "$solo" = D ]; then
    echo "=== D: scheda di rete USB collegata in ritardo (dopo ${TARDI_D} s) ==="
    avvia D "chuwi.diagnosi=1 chuwi.diagnosi.server=10.1.2.2:$PORTA_RIC" 300 "$TARDI_D"
    echo "    $(sed 's/\x1b\[[0-9;]*[A-Za-z]//g' "$CART/tardi.out" | tr -d '\r' | tail -n 1)"
    [ "$ESITO_AVVIO" = "AVVIO: SI" ] || fallisci "D: l'avvio con la scheda in ritardo non e' riuscito: $ESITO_AVVIO"
    # Con la scheda arrivata dopo i 60 s, la diagnosi ha gia' ripiegato sull'ethernet virtuale di QEMU (che il
    # server della prova non raggiunge) e deve accorgersi della scheda USB: si aspetta fino a 2 minuti.
    for _ in $(seq 1 24); do
        [ "$(sessioni)" = 0 ] || { sleep 10; break; }
        sleep 5
    done
    [ "$(sessioni)" = 1 ] || fallisci "D: sessioni sul server: $(sessioni) (attesa 1)"
    S=$(ls -1d "$CART"/tablet/*/ | head -n 1)
    D=$S/diag.log
    contiene "$D" "wake lock chuwi-diag preso" || fallisci "D: diag.log: wake lock non preso"
    contiene "$D" "all'avvio: usb " || fallisci "D: diag.log senza i dispositivi USB visti all'avvio"
    contiene "$D" "QEMU USB Tablet" || fallisci "D: diag.log non elenca il dispositivo USB che c'era dall'inizio"
    contiene "$D" "rete: nessuna scheda di rete USB, vedo:" || fallisci "D: diag.log non dice che sta aspettando la scheda"
    contiene "$D" "rete: scheda USB" || fallisci "D: diag.log senza la scheda scelta (arrivata in ritardo)"
    contiene "$D" "dhcp bound" || fallisci "D: diag.log senza l'indirizzo DHCP"
    contiene "$D" "il server ha accettato il primo blocco" || fallisci "D: diag.log senza la conferma del primo blocco"
    riga_attesa=$(grep -nF "rete: nessuna scheda di rete USB, vedo:" "$D" | head -n 1 | cut -d: -f1)
    riga_scheda=$(grep -nF "rete: scheda USB" "$D" | head -n 1 | cut -d: -f1)
    [ "$riga_attesa" -lt "$riga_scheda" ] || fallisci "D: l'attesa ($riga_attesa) non precede la scheda ($riga_scheda)"
    contiene "$S/logcat.log" "ActivityManager" || fallisci "D: logcat.log senza righe del sistema"
    wl=$("$ADB" -s 127.0.0.1:$PORTA_ADB_QEMU shell su 0 cat /sys/power/wake_lock 2>&1 | tr -d '\r' || true)
    case "$wl" in *chuwi-diag*) ;; *) fallisci "D: /sys/power/wake_lock = '$wl' (manca chuwi-diag)" ;; esac
    # La sospensione di Android (system_suspend) comincia leggendo /sys/power/wakeup_count, e quella lettura
    # resta ferma finche' c'e' un wake lock del kernel: con il nostro la lettura non torna (timeout); tolto il
    # wake lock (controllo) torna subito. Alla fine il wake lock si rimette. (Scrivere "mem" in
    # /sys/power/state a mano non serve: ignora i wake lock.)
    con=$("$ADB" -s 127.0.0.1:$PORTA_ADB_QEMU shell "su 0 sh -c 'timeout 5 cat /sys/power/wakeup_count; echo rc=\$?'" 2>&1 | tr -d '\r' | tr '\n' ' ' || true)
    "$ADB" -s 127.0.0.1:$PORTA_ADB_QEMU shell "su 0 sh -c 'echo chuwi-diag >/sys/power/wake_unlock'" >/dev/null 2>&1 || true
    senza=$("$ADB" -s 127.0.0.1:$PORTA_ADB_QEMU shell "su 0 sh -c 'timeout 5 cat /sys/power/wakeup_count; echo rc=\$?'" 2>&1 | tr -d '\r' | tr '\n' ' ' || true)
    "$ADB" -s 127.0.0.1:$PORTA_ADB_QEMU shell "su 0 sh -c 'echo chuwi-diag >/sys/power/wake_lock'" >/dev/null 2>&1 || true
    case "$con" in *"rc=124"*) ;; *) fallisci "D: con il wake lock la lettura di wakeup_count doveva restare ferma: '$con'" ;; esac
    case "$senza" in *"rc=0"*) ;; *) fallisci "D: senza il wake lock la lettura di wakeup_count doveva tornare: '$senza'" ;; esac
    echo "D: wakeup_count con il wake lock: '$con'; senza: '$senza'"
    echo "D: ok (attesa alla riga $riga_attesa, scheda alla riga $riga_scheda di diag.log; wake lock: $wl)"
    echo "---- diag.log della sessione D:"
    sed 's/^/    /' "$D" | head -n 80
    ferma_tutto
    ok_D=1
fi

if [ -z "$solo" ] || [ "$solo" = C ]; then
    echo "=== C: senza chuwi.diagnosi=1 nulla parte ==="
    avvia C "" 300
    [ "$ESITO_AVVIO" = "AVVIO: SI" ] || fallisci "C: avvio senza diagnosi non riuscito: $ESITO_AVVIO"
    sleep 15
    [ "$(sessioni)" = 0 ] || fallisci "C: il server ha ricevuto qualcosa senza il parametro"
    elenco=$("$ADB" -s 127.0.0.1:$PORTA_ADB_QEMU shell su 0 ls /dev/chuwi-diag 2>&1 | tr -d '\r' | tr '\n' ' ')
    [ "$elenco" = "riserva " ] || fallisci "C: /dev/chuwi-diag contiene: $elenco"
    proc=$("$ADB" -s 127.0.0.1:$PORTA_ADB_QEMU shell 'ps -A | grep -c "[c]huwi-diagnosi"' 2>&1 | tr -d '\r' || true)
    [ "${proc:-0}" = 0 ] || fallisci "C: il servizio di diagnosi e' ancora attivo ($proc processi)"
    echo "C: ok"
    ferma_tutto
    ok_C=1
fi

fine SI
