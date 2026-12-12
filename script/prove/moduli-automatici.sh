#!/usr/bin/env bash
# Prova ripetibile del gate 1.3 (caricamento automatico dei moduli e dei firmware), costruita sopra
# avvio-qemu.sh. Da lanciare sul server come utente nicfio, su una cartella di prodotti
# (out/target/product/<nome>/ di AOSP, oppure quella di kernel/componi-prodotti-prova.sh).
# Ultima riga: "MODULI: SI" oppure "MODULI: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
AVVIO=${AVVIO_QEMU:-$DIR/avvio-qemu.sh}
PORTA=${QEMU_PORTA_ADB:-5591}
PIDFILE=${QEMU_PIDFILE:-$LOG/moduli-automatici-$PORTA.pid}
SERIALE_ADB=127.0.0.1:$PORTA
ATTESA_PREDEFINITA=300

# Due casi con periferiche virtuali DIVERSE, i cui driver sono moduli. Per ognuno: argomenti QEMU,
# moduli che devono risultare caricati, moduli che NON devono esserlo (appartengono all'altro caso:
# se comparissero, il sistema starebbe caricando un elenco fisso). Formato: "nome|extra|attesi|vietati".
CASI=(
    "A|-device e1000e -device intel-hda -device hda-duplex|e1000e snd_hda_intel|snd_intel8x0 pcnet32 e100 vkms"
    "B|-device AC97 -device pcnet -device i82559er|snd_intel8x0 pcnet32 e100|e1000e snd_hda_intel vkms"
)
# Il driver e100 chiede il microcodice e100/d101s_ucode.bin quando l'interfaccia viene accesa; con
# il debug dinamico di firmware_loader il kernel scrive nel registro quale file ha caricato.
FW_DRIVER=e100
FW_FILE=e100/d101s_ucode.bin

usage() {
    cat <<'EOF'
uso: moduli-automatici.sh <cartella dei prodotti> [secondi di attesa]
     moduli-automatici.sh --help

Per ognuno di due casi avvia l'immagine in QEMU (avvio-qemu.sh, porta 5591) con periferiche
virtuali diverse, i cui driver sono moduli del kernel:
  caso A: e1000e (scheda di rete), intel-hda + hda-duplex (scheda audio)
  caso B: AC97 (audio), pcnet e i82559er (reti)
e poi, via adb:
  1. /proc/modules contiene i moduli dei driver delle periferiche presenti (e le loro dipendenze) e
     NON quelli delle periferiche dell'altro caso: nessun intervento a mano, nessun elenco fisso;
  2. nel sistema non esiste un elenco fisso di moduli: /vendor/lib/modules/modules.load e' vuoto,
     /vendor/etc/ueventd.rc ha modalias_handling enabled, nessun modprobe/insmod/dlkm_loader nelle
     init di /vendor e /odm, il primo stadio di init non ha caricato nessun modulo;
  3. firmware (caso B): si accende l'interfaccia del driver e100 (adb root + ip link set up) e il
     registro del kernel deve mostrare che il driver ha caricato e100/d101s_ucode.bin da
     /vendor/firmware (firmware_class.path), senza "failed".
Se l'avvio non si completa la prova risponde NO e stampa le righe utili della console seriale.
Variabili: QEMU_PORTA_ADB (5591), QEMU_PIDFILE, AVVIO_QEMU (percorso di avvio-qemu.sh), ADB.
Ogni QEMU viene spento alla fine del caso. Registro dei casi: /media/CHUWI-ANDROID/log/moduli-automatici-<caso>.log
EOF
}

errore_uso() {
    echo "moduli-automatici.sh: $1" >&2
    echo "provare: moduli-automatici.sh --help" >&2
    exit 2
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    -*) errore_uso "opzione sconosciuta: $1" ;;
    "") errore_uso "manca la cartella dei prodotti" ;;
esac
[ $# -le 2 ] || errore_uso "troppi parametri"
CARTELLA=$1
ATTESA=${2:-$ATTESA_PREDEFINITA}
[[ "$ATTESA" =~ ^[0-9]+$ ]] && [ "$ATTESA" -ge 1 ] || errore_uso "secondi di attesa non validi: $ATTESA"
[ -d "$CARTELLA" ] || errore_uso "cartella dei prodotti non trovata: $CARTELLA"
[ -x "$AVVIO" ] || errore_uso "avvio-qemu.sh non trovato o non eseguibile: $AVVIO"

if [ -z "${ADB:-}" ]; then
    if [ -x "$LAVORO/aosp/out/host/linux-x86/bin/adb" ]; then ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb; else ADB=$(command -v adb || true); fi
fi
[ -n "${ADB:-}" ] || errore_uso "adb non trovato (si puo' indicare con ADB=...)"

motivo="errore imprevisto"
finale=0
export QEMU_PORTA_ADB=$PORTA QEMU_PIDFILE=$PIDFILE
spegni() { "$AVVIO" --ferma >/dev/null 2>&1 || true; }
trap 'rc=$?
      if [ "$finale" -eq 0 ]; then spegni; echo "MODULI: NO ($motivo)"; fi' EXIT

# Esegue un comando nel guest; un'uscita diversa da 0 del comando (es. grep senza risultati) non e' un errore.
adb_sh() { { timeout 30 "$ADB" -s "$SERIALE_ADB" shell "$@" 2>/dev/null || true; } | tr -d '\r'; }

# Ultimo file di console seriale creato da avvio-qemu.sh dopo il file di riferimento $1.
seriale_dopo() { # $1 = file creato prima dell'avvio
    # Senza pipe: con "break" in un "while" a valle di ls, ls prende SIGPIPE quando i registri sono molti e pipefail + set -e
    # fanno uscire lo script con "errore imprevisto" (codice 141): successo con circa 7000 registri in log/ (giro 6.1).
    local f
    while read -r f; do
        [ "$f" -nt "$1" ] && { echo "$f"; break; }
    done < <(ls -1t "$LOG"/avvio-qemu-*.seriale.log 2>/dev/null)
    return 0
}

problemi=()
manca() { problemi+=("$1"); echo "  NO: $1"; }

# prova_caso <nome> <extra> <attesi> <vietati>
prova_caso() {
    local nome=$1 extra=$2 attesi=$3 vietati=$4 rif seriale out reg m moduli ok_fw
    reg=$LOG/moduli-automatici-$nome.log
    rif=$(mktemp "$LOG/moduli-automatici-rif.XXXXXX")
    echo "=== caso $nome: periferiche virtuali \"$extra\" ==="
    sleep 1
    export QEMU_EXTRA=$extra
    export QEMU_CMDLINE="dyndbg=\"file drivers/base/firmware_loader/main.c +p\""
    out=$("$AVVIO" "$CARTELLA" "$ATTESA" 2>&1 | tee "$reg" | tail -n 1 || true)
    seriale=$(seriale_dopo "$rif")
    rm -f "$rif"
    if [ "$out" != "AVVIO: SI" ]; then
        manca "caso $nome: l'immagine non ha completato l'avvio ($out)"
        if [ -n "$seriale" ] && [ -s "$seriale" ]; then
            echo "  --- console seriale ($seriale): righe di moduli/driver/firmware ---"
            tr -d '\r' <"$seriale" | grep -E "ueventd|Loaded kernel|modprobe|e1000e|snd_hda|snd_intel8x0|pcnet32|e100|firmware|Kernel panic" | tail -n 15 | sed 's/^/  | /'
        fi
        spegni
        return 0
    fi

    # le letture di /vendor e di dmesg si fanno da root: con SELinux in enforcing la shell di adb non
    # puo' leggere i file di /vendor (neverallow di AOSP) e un controllo "il file non c'e'" sarebbe
    # un falso positivo
    timeout 40 "$ADB" -s "$SERIALE_ADB" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE_ADB" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE_ADB" wait-for-device >/dev/null 2>&1 || true

    enf=$(adb_sh getenforce | tr -d ' ')
    echo "  SELinux: ${enf:-?}"
    [ "$enf" = "Enforcing" ] || echo "  (attenzione: non e' Enforcing)"

    # 1. moduli caricati e non caricati
    moduli=$(adb_sh cat /proc/modules | cut -d' ' -f1)
    echo "  moduli caricati: $(echo "$moduli" | wc -l)"
    for m in $attesi; do
        if echo "$moduli" | grep -qx "$m"; then echo "  ok: $m caricato da solo"; else manca "caso $nome: il modulo $m non e' caricato"; fi
    done
    for m in $vietati; do
        if echo "$moduli" | grep -qx "$m"; then manca "caso $nome: il modulo $m e' caricato ma la sua periferica non c'e'"; else echo "  ok: $m non caricato (periferica assente)"; fi
    done

    # 2. nessun elenco fisso (una volta, nel primo caso)
    if [ "$nome" = "${CASI[0]%%|*}" ]; then
        local dim rc_fissi caricati
        dim=$(adb_sh "wc -c < /vendor/lib/modules/modules.load" | tr -d ' ')
        [ "$dim" = "0" ] && echo "  ok: modules.load vuoto" || manca "modules.load non e' vuoto o manca (dimensione: ${dim:-?})"
        adb_sh "grep -q '^modalias_handling enabled' /vendor/etc/ueventd.rc && echo si" | grep -q si &&
            echo "  ok: ueventd.rc ha modalias_handling enabled" || manca "/vendor/etc/ueventd.rc senza modalias_handling enabled"
        # le righe di commento non contano (init.moduli.rc spiega a parole il modprobe esplicito dell'ISH, R-A9 P4)
        rc_fissi=$(adb_sh "grep -rE '(^|[[:space:]])(modprobe|insmod|dlkm_loader)([[:space:]]|\$)' /vendor/etc/init /odm/etc/init 2>/dev/null" |
            { grep -vE '^[^:]*:[[:space:]]*#' || [ $? -eq 1 ]; } |
            cut -d: -f1 | sort -u | tr '\n' ' ')
        [ -z "${rc_fissi// /}" ] && echo "  ok: nessun modprobe/insmod/dlkm_loader nelle init di /vendor e /odm" || manca "init con caricamento a mano dei moduli: $rc_fissi"
        caricati=$(adb_sh "dmesg | grep -c 'init: Loaded kernel module'" | tr -d ' ')
        [ "${caricati:-1}" = "0" ] && echo "  ok: il primo stadio di init non ha caricato moduli" || manca "il primo stadio di init ha caricato ${caricati:-?} moduli"
    fi

    # 3. firmware (caso con il driver e100)
    if [[ " $attesi " == *" $FW_DRIVER "* ]]; then
        timeout 40 "$ADB" -s "$SERIALE_ADB" root >/dev/null 2>&1 || true
        timeout 40 "$ADB" connect "$SERIALE_ADB" >/dev/null 2>&1 || true
        timeout 40 "$ADB" -s "$SERIALE_ADB" wait-for-device >/dev/null 2>&1 || true
        local ifc
        ifc=$(adb_sh "for d in /sys/class/net/*; do [ \"\$(basename \$(readlink \$d/device/driver 2>/dev/null))\" = $FW_DRIVER ] && basename \$d; done" | head -n 1)
        if [ -z "$ifc" ]; then
            manca "firmware: nessuna interfaccia di rete del driver $FW_DRIVER"
        else
            adb_sh "ip link set $ifc up" >/dev/null || true
            ok_fw=$(adb_sh "dmesg | grep -F '$FW_FILE'" | tr '\n' ' ')
            if echo "$ok_fw" | grep -qiE "failed|error"; then
                manca "firmware $FW_FILE non trovato: $ok_fw"
            elif [ -n "$ok_fw" ]; then
                echo "  ok: firmware caricato dal driver $FW_DRIVER ($ifc): $(echo "$ok_fw" | cut -c1-160)"
            else
                manca "firmware: nessuna traccia del caricamento di $FW_FILE nel registro del kernel (interfaccia $ifc)"
            fi
        fi
    fi
    spegni
}

for caso in "${CASI[@]}"; do
    IFS='|' read -r nome extra attesi vietati <<<"$caso"
    prova_caso "$nome" "$extra" "$attesi" "$vietati"
done

finale=1
if [ ${#problemi[@]} -eq 0 ]; then
    echo "MODULI: SI"
    exit 0
fi
printf 'MODULI: NO (%s)\n' "$(IFS=';'; echo "${problemi[*]}")"
exit 1
