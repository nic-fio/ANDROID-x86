#!/usr/bin/env bash
# Prova della schermata principale senza icone di serie (R-F, F1; device/overlay-launcher, default_workspace_*.xml).
# Avvia i prodotti in QEMU (avvio-qemu.sh, SELinux enforcing, chassis tablet, solo tocco) e controlla quattro fatti:
#   a) l'overlay org.chuwiandroid.overlay.launcher e' attivo ("cmd overlay list": riga "[x]");
#   b) il database del launcher (content query su content://com.android.launcher3.settings/favorites, da root)
#      non ha nessun elemento con container hotseat (-101) o desktop (-100): disposizione iniziale vuota;
#   c) nel dump di uiautomator della home nessun nodo e' un'icona di app (classe BubbleTextView);
#   d) Firefox (org.mozilla.firefox) e' fra le attivita' LAUNCHER e resta il browser predefinito
#      (cmd package resolve-activity su un intent http).
# La foto della home e' sempre salvata.
# Da lanciare sul server come nicfio, si stacca in background (circa 3 minuti).
# uso: prova-schermata-vuota.sh <cartella dei prodotti> [--porta P] [--attesa S]
#      prova-schermata-vuota.sh --stato | --help
# Registro: /media/CHUWI-ANDROID/log/prova-schermata-vuota-<data>.log, foto e dump nella cartella .../prova-schermata-vuota-<data>/.
# Ultima riga del registro: "PROVA SCHERMATA VUOTA: SI" oppure "PROVA SCHERMATA VUOTA: NO (motivo)".
# Stato: IN CORSO | FINITO OK | FALLITO: <motivo>
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=prova-schermata-vuota
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
BANCO=$(dirname "$SELF")/avvio-qemu.sh
PORTA=${QEMU_PORTA_ADB:-5632}
ATTESA=300
PKG_OVERLAY=org.chuwiandroid.overlay.launcher
PKG_FIREFOX=org.mozilla.firefox
PRODOTTI=

usage() { sed -n 2,18p "$SELF" | sed 's/^# \{0,1\}//'; }
errore_uso() { echo "prova-schermata-vuota.sh: $1" >&2; echo "provare: prova-schermata-vuota.sh --help" >&2; exit 2; }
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
    if in_corso; then echo "prova-schermata-vuota.sh: una prova e' gia' in corso (--stato)" >&2; exit 1; fi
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
# adb della stessa build dei prodotti (<out>/target/product/<nome> -> <out>/host/linux-x86/bin/adb: vale anche con OUT_DIR
# diverso da out, come in grafica/prove/prova-grafica-qemu.sh, CMP-25); poi quello di aosp/out e infine quello del PATH.
ADB=${ADB:-$(readlink -f "$PRODOTTI/../../..")/host/linux-x86/bin/adb}
[ -x "$ADB" ] || ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "PROVA SCHERMATA VUOTA: NO (adb non trovato)"; echo "FALLITO: adb non trovato" >"$STATO"; exit 1; }
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
ferma() { "$BANCO" --ferma >/dev/null 2>&1; sleep 3; }

PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

# Numero di nodi BubbleTextView (icone di app) nel dump di uiautomator
conta_icone() {
    python3 -I -c '
import sys
import xml.etree.ElementTree as ET
print(sum(1 for e in ET.parse(sys.argv[1]).iter("node") if e.get("class", "").endswith("BubbleTextView")))
' "$1"
}

# Tabella SMBIOS tipo 3 (chassis 30 = tablet), come prova-qsb.sh.
SMBIOS=$D/chassis-30.bin
printf "\\x03\\x0d\\x00\\x03\\x00\\x$(printf %02x 30)\\x00\\x00\\x00\\x03\\x03\\x03\\x03\\x00\\x00" >"$SMBIOS"

echo "prova-schermata-vuota.sh: prodotti $PRODOTTI, porta adb $PORTA ($(date '+%F %T'))"
ferma
QEMU_CMDLINE="i8042.noaux=1" \
    QEMU_EXTRA="-smbios file=$SMBIOS -device qemu-xhci,id=xhci0 -device usb-tablet,bus=xhci0.0" \
    timeout $((ATTESA + 120)) "$BANCO" "$PRODOTTI" "$ATTESA" >"$D/avvio.log" 2>&1
riga=$(grep -v '^[[:space:]]*$' "$D/avvio.log" | tail -n 1)
echo "avvio: $riga"
if [ "$riga" != "AVVIO: SI" ]; then
    problema "l'avvio non e' riuscito ($riga)"
else
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || echo "avviso: adb root non riuscito"
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || echo "avviso: adb connect non riuscito"
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || problema "dispositivo non raggiungibile con adb"
    sleep 5
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || echo "avviso: comandi di sblocco non riusciti"
    sleep 10

    A exec-out screencap -p >"$D/home.png" 2>/dev/null
    [ -s "$D/home.png" ] && echo "foto: $D/home.png" || problema "foto della home non riuscita"

    # a) overlay attivo
    sh "cmd overlay list" >"$D/overlay-list.txt" || echo "avviso: cmd overlay list non riuscito"
    ov=$(grep -m1 -F "$PKG_OVERLAY" "$D/overlay-list.txt")
    echo "overlay: ${ov:-<assente>}"
    case $ov in
        *"[x]"*) ;;
        *) problema "l'overlay $PKG_OVERLAY non e' attivo (cmd overlay list: ${ov:-assente})" ;;
    esac

    # b) elementi del database del launcher nei contenitori hotseat (-101) e desktop (-100)
    sh "content query --uri content://com.android.launcher3.settings/favorites" >"$D/favorites.txt" || echo "avviso: content query non riuscita"
    sh "ls /data/data/com.android.launcher3/databases/" >"$D/database-elenco.txt" || echo "avviso: ls dei database non riuscito"
    if grep -qi -E "exception|error|denied|permission" "$D/favorites.txt"; then
        problema "content query con errore: $(head -c 160 "$D/favorites.txt")"
    elif ! grep -q "^launcher.*\.db$" "$D/database-elenco.txt"; then
        problema "database del launcher non trovato in /data/data/com.android.launcher3/databases (il launcher non ha creato la disposizione)"
    elif grep -q "^Row:" "$D/favorites.txt"; then
        nfav=$(grep -c "^Row:" "$D/favorites.txt")
        nposti=$(grep "^Row:" "$D/favorites.txt" | grep -c -E "container=-10[01]([^0-9]|$)")
        echo "database del launcher: $nfav elementi, di cui $nposti in hotseat o sul desktop"
        [ "$nposti" -eq 0 ] || problema "$nposti elementi fissati nel database del launcher (hotseat o desktop)"
    else
        echo "database del launcher: presente, nessun elemento"
    fi

    # c) nessuna icona di app nella vista
    sh "uiautomator dump /sdcard/home.xml >/dev/null 2>&1; cat /sdcard/home.xml" >"$D/uiautomator.xml" || echo "avviso: uiautomator non riuscito"
    if [ -s "$D/uiautomator.xml" ] && nic=$(conta_icone "$D/uiautomator.xml" 2>/dev/null); then
        echo "uiautomator: $nic icone di app nella home"
        [ "$nic" -eq 0 ] || problema "la home mostra $nic icone di app"
    else
        problema "dump di uiautomator non utilizzabile"
    fi

    # d) Firefox fra le attivita' LAUNCHER e browser predefinito
    sh "cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER" >"$D/launcher.txt" || echo "avviso: query-activities non riuscita"
    if grep -qF "$PKG_FIREFOX" "$D/launcher.txt"; then
        echo "Firefox fra le attivita' LAUNCHER: si"
    else
        problema "Firefox ($PKG_FIREFOX) non e' fra le attivita' LAUNCHER"
    fi
    sh "cmd package resolve-activity --brief -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d http://example.com" >"$D/browser-predefinito.txt" || echo "avviso: resolve-activity non riuscita"
    if grep -qF "$PKG_FIREFOX" "$D/browser-predefinito.txt"; then
        echo "browser predefinito: Firefox"
    else
        problema "il browser predefinito non e' Firefox ($(tail -n 1 "$D/browser-predefinito.txt"))"
    fi
fi
ferma

echo
echo "Foto da guardare (nessuna icona sulla home, nessuna in basso): $D/home.png"
if [ ${#PROBLEMI[@]} -eq 0 ]; then
    echo "FINITO OK" >"$STATO"
    echo "PROVA SCHERMATA VUOTA: SI (overlay attivo, nessun elemento fissato nel database, nessuna icona nella home, Firefox fra le attivita' LAUNCHER e predefinito; foto in $D)"
    exit 0
fi
echo "FALLITO: ${PROBLEMI[0]}" >"$STATO"
echo "PROVA SCHERMATA VUOTA: NO (${PROBLEMI[0]}$([ ${#PROBLEMI[@]} -gt 1 ] && echo "; altri $(( ${#PROBLEMI[@]} - 1 )) problemi"))"
exit 1
