#!/usr/bin/env bash
# Prova della barra di ricerca (QSB) tolta dalla home (R-A6, passo A6-3, TOC-30; device/overlay-launcher).
# Avvia i prodotti in QEMU (avvio-qemu.sh, SELinux enforcing) due volte: (1) solo tocco (chassis tablet, niente
# mouse PS/2, usb-tablet: display a tutto schermo) e (2) tastiera e mouse USB (display a finestre, barra delle
# app); in ogni modo salva la foto della home e controlla tre fatti:
#   a) l'overlay org.chuwiandroid.overlay.launcher e' attivo ("cmd overlay list": riga "[x]");
#   b) il launcher dichiara hotseatQsbHeight 0 (dumpsys del TouchInteractionService, DeviceProfile.dump);
#   c) nel dump di uiautomator nessun nodo della barra (id search_container_hotseat o classe OseWidgetView)
#      ha un riquadro con area maggiore di zero.
# Il giudizio sul vuoto in basso si da' guardando le foto (sempre salvate).
# Da lanciare sul server come nicfio, si stacca in background (circa 5 minuti).
# uso: prova-qsb.sh <cartella dei prodotti> [--porta P] [--attesa S]
#      prova-qsb.sh --stato | --help
# Registro: /media/CHUWI-ANDROID/log/prova-qsb-<data>.log, foto e dump nella cartella .../prova-qsb-<data>/.
# Ultima riga del registro: "QSB: SI" oppure "QSB: NO (motivo)". Stato: IN CORSO | FINITO OK | FALLITO: <motivo>
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=prova-qsb
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
BANCO=$(dirname "$SELF")/avvio-qemu.sh
PORTA=${QEMU_PORTA_ADB:-5632}
ATTESA=300
PKG_OVERLAY=org.chuwiandroid.overlay.launcher
PRODOTTI=

usage() { sed -n 2,16p "$SELF" | sed 's/^# \{0,1\}//'; }
errore_uso() { echo "prova-qsb.sh: $1" >&2; echo "provare: prova-qsb.sh --help" >&2; exit 2; }
in_corso() { ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null; }
mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessuna prova registrata"; fi
    if in_corso; then echo "Processo: in esecuzione"; else echo "Processo: non in esecuzione"; fi
    local ultimo; ultimo=$(ls -1t "$LOG"/$NOME-*.log 2>/dev/null | head -n 1 || true)
    [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 12 "$ultimo"; }
}

INTERNO=0
REGISTRO=
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --interno) INTERNO=1; shift ;;
        --registro) [ $# -ge 2 ] || errore_uso "manca il valore di --registro"; REGISTRO=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || errore_uso "manca il valore di --porta"; PORTA=$2; shift 2 ;;
        --attesa) [ $# -ge 2 ] || errore_uso "manca il valore di --attesa"; ATTESA=$2; shift 2 ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [ -z "$PRODOTTI" ] || errore_uso "troppi parametri"; PRODOTTI=$1; shift ;;
    esac
done
[ -n "$PRODOTTI" ] || errore_uso "manca la cartella dei prodotti"
[[ "$PORTA" =~ ^[0-9]+$ ]] || errore_uso "--porta non valida"
[[ "$ATTESA" =~ ^[0-9]+$ ]] || errore_uso "--attesa non valido"
PRODOTTI=$(readlink -f "$PRODOTTI")
[ -f "$PRODOTTI/super.img" ] && [ -f "$PRODOTTI/kernel" ] || errore_uso "$PRODOTTI non sembra una cartella di prodotti (mancano super.img o kernel)"

if [ "$INTERNO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso; then echo "prova-qsb.sh: una prova e' gia' in corso (--stato)" >&2; exit 1; fi
    REGISTRO=$LOG/$NOME-$(date +%F-%H%M%S).log
    echo "IN CORSO" >"$STATO"
    setsid nohup bash "$SELF" --interno --registro "$REGISTRO" --porta "$PORTA" --attesa "$ATTESA" "$PRODOTTI" >>"$REGISTRO" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!). Registro: $REGISTRO"
    echo "Controllo: $SELF --stato"
    exit 0
fi

# ------------------------------------------------------------------ lavoratore
exec 8>>"$LUCCHETTO"
flock -n 8 || { echo "un'altra prova e' in corso"; exit 1; }
unset QEMU_SELINUX QEMU_CMDLINE QEMU_VGA QEMU_DISCO_TIPO QEMU_EXTRA
D=${REGISTRO%.log}
mkdir -p "$D"
trap 'rc=$?; [ "$rc" -eq 0 ] || echo "FALLITO: interrotto (codice $rc)" >"$STATO"' EXIT
export QEMU_PORTA_ADB=$PORTA
SERIALE=127.0.0.1:$PORTA
ADB=${ADB:-$LAVORO/aosp/out/host/linux-x86/bin/adb}
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "QSB: NO (adb non trovato)"; echo "FALLITO: adb non trovato" >"$STATO"; exit 1; }
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
ferma() { "$BANCO" --ferma >/dev/null 2>&1 || true; sleep 3; }

PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

# Tabella SMBIOS tipo 3 (chassis 30 = tablet), come prova-finestre.sh.
SMBIOS=$D/chassis-30.bin
printf "\\x03\\x0d\\x00\\x03\\x00\\x$(printf %02x 30)\\x00\\x00\\x00\\x03\\x03\\x03\\x03\\x00\\x00" >"$SMBIOS"

# Area massima dei nodi della barra nel dump di uiautomator: stampa "<numero di nodi> <area massima>"
area_qsb() {
    python3 -I -c '
import re, sys
import xml.etree.ElementTree as ET
n = mx = 0
for e in ET.parse(sys.argv[1]).iter("node"):
    if "search_container_hotseat" in e.get("resource-id", "") or e.get("class", "").endswith("OseWidgetView"):
        n += 1
        m = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", e.get("bounds", ""))
        if m:
            x0, y0, x1, y1 = map(int, m.groups())
            mx = max(mx, max(0, x1 - x0) * max(0, y1 - y0))
print(n, mx)
' "$1"
}

# prova_modo <nome> "<argomenti QEMU in piu'>"
prova_modo() {
    local nome=$1 extra=$2 riga ov alt n mx
    mkdir -p "$D/$nome"
    echo
    echo "=================== $nome: avvio ($(date +%T)) ==================="
    ferma
    QEMU_CMDLINE="i8042.noaux=1" \
        QEMU_EXTRA="-smbios file=$SMBIOS -device qemu-xhci,id=xhci0 -device usb-tablet,bus=xhci0.0 $extra" \
        timeout $((ATTESA + 120)) "$BANCO" "$PRODOTTI" "$ATTESA" >"$D/$nome/avvio.log" 2>&1
    riga=$(grep -v '^[[:space:]]*$' "$D/$nome/avvio.log" | tail -n 1)
    echo "avvio: $riga"
    if [ "$riga" != "AVVIO: SI" ]; then problema "$nome: l'avvio non e' riuscito ($riga)"; ferma; return 1; fi
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 5
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || true
    sleep 8

    A exec-out screencap -p >"$D/$nome/home.png" 2>/dev/null || true
    [ -s "$D/$nome/home.png" ] && echo "foto: $D/$nome/home.png" || problema "$nome: foto della home non riuscita"

    # a) overlay attivo
    sh "cmd overlay list" >"$D/$nome/overlay-list.txt" || true
    ov=$(grep -F "$PKG_OVERLAY" "$D/$nome/overlay-list.txt" | head -n 1)
    echo "overlay: ${ov:-<assente>}"
    case $ov in
        *"[x]"*) ;;
        *) problema "$nome: l'overlay $PKG_OVERLAY non e' attivo (cmd overlay list: ${ov:-assente})" ;;
    esac

    # b) altezza della barra dichiarata dal launcher
    sh "dumpsys activity service com.android.launcher3/com.android.quickstep.TouchInteractionService" >"$D/$nome/dumpsys-launcher.txt" || true
    alt=$(grep -m1 "hotseatQsbHeight" "$D/$nome/dumpsys-launcher.txt" | tr -d '\t' || true)
    echo "dumpsys: ${alt:-<riga hotseatQsbHeight non trovata>}"
    if [ -z "$alt" ]; then
        problema "$nome: il dumpsys del launcher non riporta hotseatQsbHeight"
    elif ! [[ "$alt" =~ hotseatQsbHeight:\ 0(\.0)?px ]]; then
        problema "$nome: altezza della barra diversa da 0 ($alt)"
    fi

    # c) nessun nodo visibile della barra nella vista
    sh "uiautomator dump /sdcard/qsb.xml >/dev/null 2>&1; cat /sdcard/qsb.xml" >"$D/$nome/uiautomator.xml" || true
    if [ -s "$D/$nome/uiautomator.xml" ] && read -r n mx < <(area_qsb "$D/$nome/uiautomator.xml" 2>/dev/null); then
        echo "uiautomator: $n nodi della barra, area massima $mx px2"
        [ "$mx" -eq 0 ] || problema "$nome: la barra e' nella vista (area $mx px2)"
    else
        problema "$nome: dump di uiautomator non utilizzabile"
    fi
    ferma
}

echo "prova-qsb.sh: prodotti $PRODOTTI, porta adb $PORTA ($(date '+%F %T'))"
prova_modo solo-tocco "" || true
prova_modo tastiera-mouse "-device usb-kbd,bus=xhci0.0 -device usb-mouse,bus=xhci0.0" || true

echo
echo "Foto da guardare (nessuna barra e nessun vuoto in basso): $D/solo-tocco/home.png e $D/tastiera-mouse/home.png"
if [ ${#PROBLEMI[@]} -eq 0 ]; then
    echo "FINITO OK" >"$STATO"
    echo "QSB: SI (overlay attivo, altezza 0, nessun nodo della barra, in entrambi i modi; foto in $D)"
    exit 0
fi
echo "FALLITO: ${PROBLEMI[0]}" >"$STATO"
echo "QSB: NO (${PROBLEMI[0]}$([ ${#PROBLEMI[@]} -gt 1 ] && echo "; altri $(( ${#PROBLEMI[@]} - 1 )) problemi"))"
exit 1
