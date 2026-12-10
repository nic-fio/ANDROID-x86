#!/usr/bin/env bash
# Prova in QEMU della barra di cattura dello schermo (R-A6 / A6-4, device/overlay-cattura): su una cartella di prodotti
# avvia la nostra immagine nel banco QEMU (avvio-qemu.sh), verifica che l'overlay chuwi_overlay_cattura sia attivo,
# apre le impostazioni rapide, tocca il riquadro "Registra schermo" (input tap a pannello aperto: STR-25), controlla che
# compaia la barra di cattura (uiautomator dump) con screenshot e porzione, scatta uno screenshot intero e cerca il file
# in /sdcard/Pictures/Screenshots. Da lanciare sul server come nicfio; si stacca in background (porta adb 5596).
# Ultima riga del registro: "CATTURA: SI" oppure "CATTURA: NO (motivo)".
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=prova-cattura
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
QUI=$(dirname "$SELF")
BANCO=$QUI/avvio-qemu.sh
PORTA=${QEMU_PORTA_ADB:-5596}
PRODOTTI=
ATTESA=300
CARTELLA_SHOT=/sdcard/Pictures/Screenshots

usage() {
    cat <<'EOS'
uso: prova-cattura.sh <cartella dei prodotti> [--porta P] [--attesa S]
     prova-cattura.sh --stato
     prova-cattura.sh --help

Avvia l'immagine di <cartella dei prodotti> (con super.img e kernel) in QEMU (avvio-qemu.sh, porta adb <porta>,
predefinita 5596) e controlla, in ordine:
  1  "cmd overlay list --user 0" mostra org.chuwiandroid.overlay.cattura attivo ([x]) per com.android.systemui
  2  pannello delle impostazioni rapide aperto (cmd statusbar expand-settings), tocco vero con "input tap" sul
     riquadro "Registra schermo" (cercato con uiautomator dump; non si usa cmd statusbar click-tile, vedi STR-25)
  3  compare la barra di cattura: un nodo con testo/descrizione "Screenshot" e uno per la porzione ("Partial"/
     "Porzione"/"Region"; il testo esatto e' salvato nella cartella di tracce)
  4  screenshot a schermo intero: dopo il tocco sul pulsante di cattura compare un file in
     /sdcard/Pictures/Screenshots (Android 17 salva li')
  5  (se la barra lo permette) porzione: scelta la voce, un trascinamento di rettangolo e un nuovo file
Una voce che non si trova nel dump e' un NO (il dump resta in tracce per correggere i testi). Schermate e dump in
log/prova-cattura-<data>/. Stato: IN CORSO | FINITO OK | FALLITO: <motivo>.
Attenzione: la barra non compare a schermo bloccato o durante la configurazione iniziale; la prova sblocca con
"wm dismiss-keyguard" e si aspetta un dispositivo gia' configurato.
Ultima riga del registro: "CATTURA: SI" oppure "CATTURA: NO (motivo)".
EOS
}

errore_uso() {
    echo "prova-cattura.sh: $1" >&2
    echo "provare: prova-cattura.sh --help" >&2
    exit 2
}

in_corso() { ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null; }

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessuna prova registrata"; fi
    if in_corso; then echo "Processo: in esecuzione"; else echo "Processo: non in esecuzione"; fi
    local ultimo
    ultimo=$(ls -1t "$LOG"/$NOME-*.log 2>/dev/null | head -n 1 || true)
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
    if in_corso; then echo "prova-cattura.sh: una prova e' gia' in corso (--stato)" >&2; exit 1; fi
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
ADB=${ADB:-}
[ -n "$ADB" ] || ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "CATTURA: NO (adb non trovato)"; echo "FALLITO: adb non trovato" >"$STATO"; exit 1; }
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
ferma() { "$BANCO" --ferma >/dev/null 2>&1 || true; sleep 3; }

PROBLEMI=()
problema() { PROBLEMI[${#PROBLEMI[@]}]="$1"; echo "PROBLEMA: $1"; }
fine() { # esce con il verdetto
    ferma
    echo "FINITO OK" >"$STATO"
    if [ "${#PROBLEMI[@]}" -eq 0 ]; then
        echo "CATTURA: SI"
        exit 0
    fi
    echo "CATTURA: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri $((${#PROBLEMI[@]} - 1)) problemi})"
    exit 1
}

schermata() { # <nome senza estensione>
    A exec-out screencap -p >"$D/$1.png" 2>/dev/null || true
    [ -s "$D/$1.png" ] && echo "schermata: $D/$1.png" || echo "schermata $1: non riuscita"
}

# dump uiautomator in $D/<nome>.xml
dump() {
    sh "uiautomator dump /sdcard/dump.xml" >/dev/null 2>&1 || true
    A exec-out cat /sdcard/dump.xml >"$D/$1.xml" 2>/dev/null || true
}

# centro del primo nodo il cui text o content-desc corrisponde (regex, senza maiuscole) a <espressione>:
# stampa "x y" oppure niente
centro_nodo() { # <nome dump> <espressione>
    python3 -I -c '
import re, sys
xml = open(sys.argv[1], errors="replace").read()
pat = re.compile(sys.argv[2], re.I)
for n in re.findall(r"<node [^>]*>", xml):
    t = re.search(r"\btext=\"([^\"]*)\"", n)
    c = re.search(r"content-desc=\"([^\"]*)\"", n)
    if pat.search((t.group(1) if t else "")) or pat.search((c.group(1) if c else "")):
        b = re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", n)
        if b:
            x1, y1, x2, y2 = map(int, b.groups())
            print((x1 + x2) // 2, (y1 + y2) // 2)
            sys.exit(0)
' "$D/$1.xml" "$2" 2>/dev/null || true
}

n_file_shot() { sh "ls $CARTELLA_SHOT 2>/dev/null | wc -l" | tr -d ' '; }

echo "=== prova-cattura.sh: prodotti $PRODOTTI, porta $PORTA, inizio $(date '+%F %T') ==="
echo "Tracce e schermate in $D"
ferma
timeout $((ATTESA + 120)) "$BANCO" "$PRODOTTI" "$ATTESA" >"$D/avvio.log" 2>&1
riga=$(grep -v '^[[:space:]]*$' "$D/avvio.log" | tail -n 1)
echo "avvio: $riga"
if [ "$riga" != "AVVIO: SI" ]; then
    problema "l'avvio non e' riuscito ($riga)"
    fine
fi
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 5
sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || true
sleep 3

# 1 - overlay attivo
sh "cmd overlay list --user 0" >"$D/overlay-list.txt" 2>&1 || true
# (niente grep -q in pipeline con pipefail: STR-35)
overlay_attivi=$(awk '/^com.android.systemui/{s=1;next} /^[^ \[]/{s=0} s' "$D/overlay-list.txt" | grep -c '^\[x\] org.chuwiandroid.overlay.cattura' || true)
if [ "${overlay_attivi:-0}" -gt 0 ]; then
    echo "overlay chuwi_overlay_cattura: attivo"
else
    echo "elenco degli overlay (SystemUI):"; grep -A8 '^com.android.systemui' "$D/overlay-list.txt" | sed 's/^/   /' || true
    problema "overlay org.chuwiandroid.overlay.cattura non attivo per com.android.systemui (vedi $D/overlay-list.txt)"
fi

# 2 - pannello e tocco sul riquadro Registra schermo
sh "logcat -c" >/dev/null || true
sh "cmd statusbar expand-settings" >/dev/null || true
sleep 4
dump pannello
schermata pannello
RIQ=$(centro_nodo pannello 'screen record|registra schermo|registrazione')
if [ -z "$RIQ" ]; then
    # il riquadro puo' stare fuori dalla prima pagina: si prova con uno scorrimento verso sinistra
    sh "input swipe 900 400 200 400 300" >/dev/null || true
    sleep 2
    dump pannello2
    RIQ=$(centro_nodo pannello2 'screen record|registra schermo|registrazione')
fi
if [ -z "$RIQ" ]; then
    problema "riquadro Registra schermo non trovato nel pannello (vedi $D/pannello.xml)"
    fine
fi
echo "riquadro Registra schermo in $RIQ: tocco con input tap"
sh "input tap $RIQ" >/dev/null || true
sleep 4

# 3 - barra di cattura
dump barra
schermata barra
sh "logcat -d" >"$D/logcat-barra.txt" 2>&1 || true
SHOT=$(centro_nodo barra 'screenshot|schermata|cattura')
PORZ=$(centro_nodo barra 'partial|porzione|region|regione|portion|area selezionata|selected area')
echo "voce Screenshot: ${SHOT:-assente}; voce porzione: ${PORZ:-assente}"
[ -n "$SHOT" ] || problema "nella barra di cattura manca la voce Screenshot (vedi $D/barra.xml)"
[ -n "$PORZ" ] || problema "nella barra di cattura manca la voce di una porzione (vedi $D/barra.xml)"
if [ -z "$SHOT" ] && [ -z "$PORZ" ]; then
    fine
fi

# 4 - screenshot intero
PRIMA=$(n_file_shot)
[ -n "$SHOT" ] && sh "input tap $SHOT" >/dev/null || true
sleep 2
dump barra-shot
schermata barra-shot
# il pulsante di cattura dell'interfaccia unificata (testo "Capture"/"Take screenshot"/"Screenshot")
GO=$(centro_nodo barra-shot 'take screenshot|capture|scatta|cattura')
[ -n "$GO" ] && sh "input tap $GO" >/dev/null || sh "input keyevent KEYCODE_ENTER" >/dev/null || true
for _ in $(seq 1 15); do
    [ "$(n_file_shot)" -gt "$PRIMA" ] 2>/dev/null && break
    sleep 1
done
DOPO=$(n_file_shot)
sh "ls -l $CARTELLA_SHOT 2>&1" >"$D/screenshots.txt" || true
echo "file in $CARTELLA_SHOT: prima ${PRIMA:-0}, dopo ${DOPO:-0}"
[ "${DOPO:-0}" -gt "${PRIMA:-0}" ] 2>/dev/null || problema "nessun file nuovo in $CARTELLA_SHOT dopo lo screenshot intero (vedi $D/screenshots.txt)"
schermata dopo-shot

# 5 - porzione (facoltativa: se la barra non si riapre resta un avviso, non un NO)
sh "cmd statusbar expand-settings" >/dev/null || true
sleep 3
if [ -n "$RIQ" ]; then sh "input tap $RIQ" >/dev/null || true; sleep 4; fi
dump barra2
PORZ2=$(centro_nodo barra2 'partial|porzione|region|regione|portion|area selezionata|selected area')
if [ -n "$PORZ2" ]; then
    PRIMA=$(n_file_shot)
    sh "input tap $PORZ2" >/dev/null || true
    sleep 2
    sh "input swipe 300 250 800 600 600" >/dev/null || true
    sleep 2
    dump barra-porz
    GO=$(centro_nodo barra-porz 'take screenshot|capture|scatta|cattura')
    [ -n "$GO" ] && sh "input tap $GO" >/dev/null || sh "input keyevent KEYCODE_ENTER" >/dev/null || true
    for _ in $(seq 1 15); do
        [ "$(n_file_shot)" -gt "$PRIMA" ] 2>/dev/null && break
        sleep 1
    done
    DOPO=$(n_file_shot)
    echo "porzione: file prima ${PRIMA:-0}, dopo ${DOPO:-0}"
    [ "${DOPO:-0}" -gt "${PRIMA:-0}" ] 2>/dev/null || problema "nessun file nuovo dopo lo screenshot di una porzione"
    schermata dopo-porzione
else
    echo "AVVISO: la barra non si e' riaperta per la porzione (vedi $D/barra2.xml), passo non verificato"
fi

# nessun crash di SystemUI
sh "logcat -d -b crash" >"$D/crash.txt" 2>&1 || true
crash_ui=$(grep -c 'Process: com.android.systemui' "$D/crash.txt" || true)
if [ "${crash_ui:-0}" -gt 0 ]; then
    problema "SystemUI in crash (vedi $D/crash.txt)"
fi
fine
