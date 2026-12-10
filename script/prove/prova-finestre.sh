#!/usr/bin/env bash
# Prova delle finestre automatiche (binario 4-E, fase 4.5; device/desktop, patch-aosp/desktop, device/tastiera).
# Su una cartella di prodotti avvia la nostra immagine nel banco QEMU (avvio-qemu.sh), con SELinux Enforcing, e
# verifica i gate (a)-(g) del piano. Da lanciare sul server come utente nicfio; si stacca in background. Usa la
# porta adb 5592 (--porta) e non tocca le VM sulle altre porte. Ultima riga del registro:
# "FINESTRE: SI" oppure "FINESTRE: NO (motivo)".
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=prova-finestre
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
QUI=$(dirname "$SELF")
BANCO=$QUI/avvio-qemu.sh
STRUMENTO_C=$QUI/finestre/dispositivo-prova.c
PORTA=${QEMU_PORTA_ADB:-5592}
APK=
PRODOTTI=
ATTESA=300
CASI=a,b,c,d,e,f,g
PACCHETTO=org.chuwiandroid.provatastiera
BROWSER=${PROVA_FINESTRE_BROWSER:-org.mozilla.firefox}
GUEST_TMP=/data/local/tmp

usage() {
    cat <<'EOF'
uso: prova-finestre.sh <cartella dei prodotti> [--porta P] [--apk FILE] [--attesa S] [--casi a,b,...]
     prova-finestre.sh --stato
     prova-finestre.sh --help

Su <cartella dei prodotti> (con super.img e kernel; es. lavoro/4-E/prodotti) avvia l'immagine in QEMU
(avvio-qemu.sh, porta adb <porta>, predefinita 5592; SELinux Enforcing). In tutti i casi: chassis 30
(tablet, come nel banco della tastiera: la tastiera PS/2 i8042 di QEMU resta ma e' "ridotta" ai tasti di sistema e
non conta come tastiera fisica), senza porta PS/2 del mouse (i8042.noaux=1), controller USB xhci con un tablet USB
(usb-tablet: Android lo vede come "rotary", NON come mouse) e SMBIOS del tipo di chassis voluto. Le periferiche
si aggiungono e tolgono a caldo dal monitor di QEMU (device_add / device_del). Lo stato del display si legge dal
dump del controllo delle finestre (dumpsys activity service SystemUIService dump WMShell, riga "Display#0
isDesktopFirst=") e dal registro "ChuwiFinestre" della patch (una riga per ogni vero passaggio).

  a  SOLO TOCCO: parte a tutto schermo (Display#0 isDesktopFirst=false, una app aperta e' mode=fullscreen)
  b  tastiera USB + mouse USB aggiunti a caldo -> passa a finestre (una app aperta e' mode=freeform con le bounds
     della finestra); tolti a caldo -> torna a tutto schermo, UN solo passaggio
  c  avviato GIA' con tastiera e mouse: parte a finestre
  d  a finestre: una finestra si SPOSTA e si RIDIMENSIONA (bounds del task prima e dopo un trascinamento iniettato
     con "input touchscreen swipe" sulla barra del titolo e su un angolo) e il browser (Firefox) si apre in una finestra
  e  nessun rimbalzo: tre scollegamenti e ricollegamenti rapidi (0,3 s) di tastiera e mouse non provocano piu' di un
     passaggio per verso (con l'attesa della patch: nessuno); uno scollegamento lento ne provoca uno solo
  f  parametro di avvio androidboot.chuwi.finestre=sempre: parte a finestre anche senza tastiera e mouse
     (ro.boot.chuwi.finestre=sempre, persist.wm.debug.force_desktop_first...=true; senza il parametro e' false)
  g  convertibile simulato (chassis 31, tastiera PS/2 i8042 completa, mouse USB): parte a finestre; un dispositivo
     uinput con SW_TABLET_MODE (strumento finestre/dispositivo-prova.c, compilato statico e passato con adb push)
     acceso -> la tastiera interna sparisce, tutto schermo e tastiera a schermo (ProvaTastiera: keyboard=1,
     mIsInputViewShown=true), spento -> la tastiera torna, finestre e niente tastiera a schermo; piu' un
     controllo (g2) con una tastiera finta su bus I2C (interna, non i8042) in modo tablet: resta a tutto schermo
Ogni caso salva una schermata (<caso>-*.png) nella cartella di tracce. Nessun rifiuto SELinux (avc: denied) per
chuwi_tastiera_scelta, systemui o init sulle proprieta' toccate.

  --porta P    porta adb locale della VM (predefinita QEMU_PORTA_ADB oppure 5592)
  --apk FILE   APK di ProvaTastiera (predefinito: ProvaTastiera.apk nella cartella dei prodotti, poi quello trovato
               sotto aosp/out/soong; serve solo al caso g)
  --attesa S   secondi massimi di attesa di ogni avvio (predefinito 300)
  --casi LISTA casi da eseguire, separati da virgola (predefinito a,b,c,d,e,f,g). I casi a, b, d, e condividono
               un avvio; d ed e richiedono b
  --stato      stampa lo stato dell'ultima esecuzione e le ultime righe del registro
Prova NEGATIVA (la prova deve saper dire NO): lanciata su una cartella di prodotti SENZA le finestre automatiche
(l'immagine di partenza, senza overlay ne' patch) da' "FINESTRE: NO (...)", per esempio con --casi a,b.
Registro: /media/CHUWI-ANDROID/log/prova-finestre-<AAAA-MM-GG-HHMMSS>.log, con le tracce e le schermate nella
cartella .../prova-finestre-<data>/. Stato (una riga): IN CORSO | FINITO OK | FALLITO: <motivo>
Ultima riga del registro: "FINESTRE: SI" oppure "FINESTRE: NO (motivo)".
EOF
}

errore_uso() {
    echo "prova-finestre.sh: $1" >&2
    echo "provare: prova-finestre.sh --help" >&2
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
        --apk) [ $# -ge 2 ] || errore_uso "manca il valore di --apk"; APK=$2; shift 2 ;;
        --attesa) [ $# -ge 2 ] || errore_uso "manca il valore di --attesa"; ATTESA=$2; shift 2 ;;
        --casi) [ $# -ge 2 ] || errore_uso "manca il valore di --casi"; CASI=$2; shift 2 ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [ -z "$PRODOTTI" ] || errore_uso "troppi parametri"; PRODOTTI=$1; shift ;;
    esac
done
[ -n "$PRODOTTI" ] || errore_uso "manca la cartella dei prodotti"
[[ "$PORTA" =~ ^[0-9]+$ ]] || errore_uso "--porta non valida"
[[ "$ATTESA" =~ ^[0-9]+$ ]] || errore_uso "--attesa non valido"
[[ "$CASI" =~ ^[a-g](,[a-g])*$ ]] || errore_uso "--casi non valido: $CASI (lettere da a a g separate da virgola)"
PRODOTTI=$(readlink -f "$PRODOTTI")
[ -f "$PRODOTTI/super.img" ] && [ -f "$PRODOTTI/kernel" ] || errore_uso "$PRODOTTI non sembra una cartella di prodotti (mancano super.img o kernel)"
[ -z "$APK" ] || APK=$(readlink -f "$APK")

if [ "$INTERNO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso; then echo "prova-finestre.sh: una prova e' gia' in corso (--stato)" >&2; exit 1; fi
    REGISTRO=$LOG/$NOME-$(date +%F-%H%M%S).log
    echo "IN CORSO" >"$STATO"
    setsid nohup bash "$SELF" --interno --registro "$REGISTRO" --porta "$PORTA" --attesa "$ATTESA" --casi "$CASI" ${APK:+--apk "$APK"} "$PRODOTTI" >>"$REGISTRO" 2>&1 </dev/null &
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
[ -n "$ADB" ] || { echo "FINESTRE: NO (adb non trovato)"; echo "FALLITO: adb non trovato" >"$STATO"; exit 1; }
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
if [ -z "$APK" ]; then
    if [ -f "$PRODOTTI/ProvaTastiera.apk" ]; then
        APK=$PRODOTTI/ProvaTastiera.apk
    else
        APK=$(find "$LAVORO/aosp/out/soong/.intermediates" -name ProvaTastiera.apk -path '*tastiera*' 2>/dev/null | head -n 1)
    fi
fi

PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
ferma() { "$BANCO" --ferma >/dev/null 2>&1 || true; sleep 3; }
voglio() { [[ ",$CASI," == *",$1,"* ]]; }

# Tabella SMBIOS tipo 3 (chassis): vedi prova-tastiera-schermo.sh.
crea_smbios() { # <tipo di chassis, decimale> <file>
    printf "\\x03\\x0d\\x00\\x03\\x00\\x$(printf %02x "$1")\\x00\\x00\\x00\\x03\\x03\\x03\\x03\\x00\\x00" >"$2"
}

# Dialoga col monitor di QEMU: monitor_qemu "<comando HMP>" (stampa la risposta, l'eco della riga e' tolta)
monitor_qemu() {
    local sock=$LOG/avvio-qemu-$PORTA.run/monitor.sock
    [ -S "$sock" ] || return 1
    timeout 20 python3 -I -c '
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
' "$sock" "$1" | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | tr -d '\r'
}

# Periferiche USB a caldo (controller xhci0 creato all'avvio)
usb_aggiungi() { # kbd|mouse
    case $1 in
        kbd) monitor_qemu "device_add usb-kbd,id=kbp,bus=xhci0.0" >/dev/null 2>&1 ;;
        mouse) monitor_qemu "device_add usb-mouse,id=mop,bus=xhci0.0" >/dev/null 2>&1 ;;
    esac
}
usb_togli() { # kbd|mouse
    case $1 in
        kbd) monitor_qemu "device_del kbp" >/dev/null 2>&1 ;;
        mouse) monitor_qemu "device_del mop" >/dev/null 2>&1 ;;
    esac
}

# Stato del display dal dump del controllo delle finestre: stampa "finestre", "tutto-schermo" o "?"; il dump
# (sezione DesktopDisplayModeController) resta in $D/dump-ctrl.txt (mostra_dump lo stampa). Non usa variabili:
# si chiama quasi sempre dentro $( ).
stato_display() {
    A shell "dumpsys activity service SystemUIService dump WMShell" 2>/dev/null | tr -d '\r' | sed -n '/DesktopDisplayModeController/,/Display#0 isDesktopFirst/p' >"$D/dump-ctrl.txt"
    case $(sed -n 's/.*Display#0 isDesktopFirst=\(true\|false\).*/\1/p' "$D/dump-ctrl.txt" | head -n 1) in
        true) echo finestre ;;
        false) echo tutto-schermo ;;
        *) echo '?' ;;
    esac
}
mostra_dump() { sed 's/^ */   /' "$D/dump-ctrl.txt"; }

# attendi_stato <finestre|tutto-schermo> <secondi>: 0 se il display arriva a quello stato
attendi_stato() {
    local atteso=$1 t=$2 s i
    for ((i = 0; i < t; i++)); do
        s=$(stato_display)
        [ "$s" = "$atteso" ] && return 0
        sleep 1
    done
    return 1
}

# passaggi del display dal registro della patch (dopo l'ultimo "logcat -c"): "<n verso finestre> <n verso tutto schermo>"
passaggi() {
    local r
    r=$(A shell "logcat -d -s ChuwiFinestre:I" 2>/dev/null | tr -d '\r')
    printf '%s %s\n' "$(printf '%s\n' "$r" | grep -c 'display#0 -> finestre')" "$(printf '%s\n' "$r" | grep -c 'display#0 -> tutto-schermo')"
}
righe_ctrl() { A shell "logcat -d -s ChuwiFinestre:I" 2>/dev/null | tr -d '\r' | grep 'display#0 ->' || true; }

# Stato di un task (dumpsys activity activities): info_task <parte del nome del pacchetto> -> "mode=<m> bounds=<l,t,r,b|->"
# Le finestre freeform sono figlie del task "Desk" (riga piu' rientrata): si cerca la riga "* Task{" di qualunque
# livello con type=standard e il pacchetto; le bounds sono la prima "mBounds=Rect(" del suo blocco (per una finestra
# freeform sono le bounds della finestra; per un task a tutto schermo quelle dello schermo, conta "mode").
info_task() {
    A shell "dumpsys activity activities" 2>/dev/null | tr -d '\r' >"$D/ultimo-activities.txt"
    python3 -I -c '
import re, sys
pat = sys.argv[1]
righe = open(sys.argv[2], errors="replace").read().splitlines()
for i, r in enumerate(righe):
    if re.match(r"^\s*\* Task\{", r) and pat in r and "type=standard" in r:
        m = re.search(r"mode=([a-z-]+)", r)
        modo = m.group(1) if m else "?"
        b = "-"
        for s in righe[i + 1:i + 60]:
            if re.match(r"^\s*\* Task\{", s):
                break
            mb = re.search(r"mBounds=Rect\((\d+), (\d+) - (\d+), (\d+)\)", s)
            if mb:
                b = ",".join(mb.groups())
                break
        print("mode=%s bounds=%s" % (modo, b))
        sys.exit(0)
print("mode=assente bounds=-")
' "$1" "$D/ultimo-activities.txt"
}

# Dopo l'avvio: sblocca, torna alla home, azzera il registro. (QEMU_SVEGLIO tiene gia' sveglio il guest)
prepara_guest() {
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 2
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || true
    sleep 2
}

# Chiude tutte le app standard e torna alla home (le nuove aperture partono cosi' da una home senza app a tutto schermo)
pulisci_app() {
    sh "am force-stop com.android.settings; am force-stop $BROWSER; am force-stop $PACCHETTO; input keyevent KEYCODE_HOME" >/dev/null || true
    sleep 2
}

schermata() { # <nome senza estensione>
    A exec-out screencap -p >"$D/$1.png" 2>/dev/null || true
    [ -s "$D/$1.png" ] && echo "schermata: $D/$1.png" || echo "schermata $1: non riuscita"
}

# avvia <nome> <chassis> "<argomenti QEMU in piu'>" "<parametri kernel in piu'>"
# Sempre: i8042.noaux=1 (niente mouse PS/2), xhci0 con un usb-tablet (il "tocco" virtuale).
avvia() {
    local nome=$1 chassis=$2 extra=$3 cmd=${4:-} smbios riga v
    mkdir -p "$D/$nome"
    smbios=$D/$nome/chassis-$chassis.bin
    crea_smbios "$chassis" "$smbios"
    echo
    echo "=================== $nome: avvio (chassis $chassis) ($(date +%T)) ==================="
    ferma
    QEMU_CMDLINE="i8042.noaux=1 $cmd" \
        QEMU_EXTRA="-smbios file=$smbios -device qemu-xhci,id=xhci0 -device usb-tablet,bus=xhci0.0 $extra" \
        timeout $((ATTESA + 120)) "$BANCO" "$PRODOTTI" "$ATTESA" >"$D/$nome/avvio.log" 2>&1
    riga=$(grep -v '^[[:space:]]*$' "$D/$nome/avvio.log" | tail -n 1)
    echo "avvio: $riga"
    if [ "$riga" != "AVVIO: SI" ]; then
        problema "$nome: l'avvio non e' riuscito ($riga)"
        ferma
        return 1
    fi
    prepara_guest
    v=$(sh getenforce 2>/dev/null)
    echo "SELinux: ${v:-?}"
    [ "$v" = Enforcing ] || problema "$nome: SELinux non e' Enforcing (${v:-?})"
    v=$(sh "cat /sys/class/dmi/id/chassis_type 2>&1")
    echo "chassis_type: $v"
    [ "$v" = "$chassis" ] || problema "$nome: chassis_type e' '$v', atteso $chassis"
    # nessun mouse PS/2 e, sui tablet, la i8042 ridotta: l'elenco dei dispositivi di ingresso
    sh "cat /proc/bus/input/devices" >"$D/$nome/input-devices.txt" 2>&1 || true
    echo "dispositivi di ingresso all'avvio:"
    grep '^N: ' "$D/$nome/input-devices.txt" | sed 's/^/   /' || true
    return 0
}

controlla_avc() { # <nome>
    local nome=$1
    sh "dmesg" >"$D/$nome/dmesg.txt" 2>&1 || true
    sh "logcat -d" >"$D/$nome/logcat.txt" 2>&1 || true
    if grep -hE 'avc: +denied.*(chuwi_tastiera|persist_wm_debug|sysfs_chuwi_serio|chuwi_finestre|ro.boot.chuwi.finestre)' "$D/$nome/dmesg.txt" "$D/$nome/logcat.txt" >"$D/$nome/avc.txt" 2>&1 && [ -s "$D/$nome/avc.txt" ]; then
        head -n 5 "$D/$nome/avc.txt"
        problema "$nome: rifiuti SELinux (vedi $D/$nome/avc.txt)"
    else
        echo "nessun rifiuto SELinux sui componenti delle finestre"
    fi
    # Il Shell non deve essere andato in crash
    if sh "logcat -d -b crash" 2>/dev/null | grep -q 'FATAL EXCEPTION.*wmshell\|Process: com.android.systemui'; then
        sh "logcat -d -b crash" >"$D/$nome/crash.txt" 2>&1 || true
        problema "$nome: SystemUI/Shell in crash (vedi $D/$nome/crash.txt)"
    fi
}

# Apre l'impostazioni dalla home e dice che cosa e' diventata: stampa "mode=.. bounds=.."
apri_impostazioni() {
    pulisci_app
    sh "am start -a android.settings.SETTINGS" >/dev/null || true
    sleep 5
    info_task com.android.settings
}

# ----------------------------------------------------------------- caso A (a, b, d, e)
caso_a() {
    local n=caso-abde s t r i p0 p1 v mb ma b1 b2 w0 w1 ok
    avvia $n 30 "" || return
    stato_display >/dev/null
    echo "-- (a) solo tocco"
    s=$(stato_display)
    echo "stato del display: $s"
    mostra_dump
    [ "$s" = tutto-schermo ] || problema "a: con il solo tocco il display non e' a tutto schermo (stato $s)"
    r=$(apri_impostazioni)
    echo "Impostazioni: $r"
    case $r in *mode=fullscreen*) ;; *) problema "a: con il solo tocco una app non e' a tutto schermo ($r)" ;; esac
    schermata a-solo-tocco
    righe_ctrl

    voglio b || { ferma; return; }
    echo "-- (b) tastiera e mouse a caldo -> finestre"
    pulisci_app
    sh "logcat -c" >/dev/null || true
    usb_aggiungi kbd
    sleep 1
    usb_aggiungi mouse
    if attendi_stato finestre 20; then
        echo "il display e' passato a finestre"
    else
        problema "b: aggiungendo tastiera e mouse il display non e' passato a finestre (stato $(stato_display))"
    fi
    mostra_dump
    sh "cat /proc/bus/input/devices" >"$D/$n/input-devices-b.txt" 2>&1 || true
    grep '^N: ' "$D/$n/input-devices-b.txt" | sed 's/^/   /' || true
    righe_ctrl
    read -r p0 p1 <<<"$(passaggi)"
    echo "passaggi: verso finestre=$p0 verso tutto schermo=$p1"
    [ "$p0" -eq 1 ] || problema "b: i passaggi verso le finestre sono $p0 (atteso 1)"
    r=$(apri_impostazioni)
    echo "Impostazioni a finestre: $r"
    case $r in *mode=freeform*) ;; *) problema "b: a finestre una app non e' mode=freeform ($r)" ;; esac
    schermata b-finestre

    voglio d && {
        echo "-- (d) sposta, ridimensiona, Chromium in finestra"
        b1=$(sed -n 's/.*bounds=//p' <<<"$r")
        if [[ "$b1" =~ ^([0-9]+),([0-9]+),([0-9]+),([0-9]+)$ ]]; then
            local l=${BASH_REMATCH[1]} t=${BASH_REMATCH[2]} rr=${BASH_REMATCH[3]} bb=${BASH_REMATCH[4]}
            local cx=$(((l + rr) / 2)) cy=$((t + 24))
            sh "input touchscreen swipe $cx $cy $((cx + 120)) $((cy + 90)) 600" >/dev/null || true
            sleep 2
            r=$(info_task com.android.settings)
            echo "dopo lo spostamento: $r (prima: bounds=$b1)"
            b2=$(sed -n 's/.*bounds=//p' <<<"$r")
            if [[ "$b2" =~ ^([0-9]+),([0-9]+),([0-9]+),([0-9]+)$ ]]; then
                local dx=$((BASH_REMATCH[1] - l)) dy=$((BASH_REMATCH[2] - t))
                echo "spostamento misurato: dx=$dx dy=$dy (iniettato 120,90)"
                { [ "$dx" -ge 60 ] && [ "$dy" -ge 40 ]; } || problema "d: la finestra non si e' spostata (dx=$dx dy=$dy)"
                local l2=${BASH_REMATCH[1]} t2=${BASH_REMATCH[2]} r2=${BASH_REMATCH[3]} b2b=${BASH_REMATCH[4]}
                w0=$((r2 - l2))
                sh "input touchscreen swipe $((r2 - 1)) $((b2b - 1)) $((r2 - 81)) $((b2b - 61)) 600" >/dev/null || true
                sleep 2
                r=$(info_task com.android.settings)
                echo "dopo il ridimensionamento: $r"
                b2=$(sed -n 's/.*bounds=//p' <<<"$r")
                if [[ "$b2" =~ ^([0-9]+),([0-9]+),([0-9]+),([0-9]+)$ ]]; then
                    w1=$((BASH_REMATCH[3] - BASH_REMATCH[1]))
                    echo "larghezza: $w0 -> $w1"
                    [ $((w0 - w1)) -ge 40 ] || problema "d: la finestra non si e' ridimensionata (larghezza $w0 -> $w1)"
                else
                    problema "d: dopo il ridimensionamento non si leggono le bounds ($r)"
                fi
            else
                problema "d: dopo lo spostamento non si leggono le bounds ($r)"
            fi
        else
            problema "d: prima del trascinamento non si leggono le bounds della finestra ($b1)"
        fi
        schermata d-sposta-ridimensiona
        # il browser in una finestra
        pulisci_app
        sh "am start -a android.intent.action.VIEW -d about:blank -p $BROWSER" >/dev/null || true
        sleep 8
        r=$(info_task $BROWSER)
        echo "Browser ($BROWSER): $r"
        case $r in
            *mode=freeform*) ;;
            *) problema "d: il browser ($BROWSER) non si e' aperto in una finestra ($r)" ;;
        esac
        schermata d-browser
    }

    voglio e && {
        echo "-- (e) nessun rimbalzo"
        pulisci_app
        sh "logcat -c" >/dev/null || true
        for i in 1 2 3; do
            usb_togli kbd; usb_togli mouse
            sleep 0.3
            usb_aggiungi kbd; usb_aggiungi mouse
            sleep 1
        done
        sleep 4
        righe_ctrl
        read -r p0 p1 <<<"$(passaggi)"
        echo "dopo 3 scollegamenti e ricollegamenti rapidi: verso finestre=$p0 verso tutto schermo=$p1; stato $(stato_display)"
        { [ "$p0" -le 1 ] && [ "$p1" -le 1 ]; } || problema "e: rimbalzo: $p0 passaggi verso le finestre e $p1 verso tutto schermo (al piu' uno per verso)"
        [ "$(stato_display)" = finestre ] || problema "e: dopo i ricollegamenti il display non e' a finestre"
    }

    echo "-- (b) togliendoli torna a tutto schermo"
    pulisci_app
    sh "logcat -c" >/dev/null || true
    usb_togli kbd
    usb_togli mouse
    if attendi_stato tutto-schermo 20; then
        echo "il display e' tornato a tutto schermo"
    else
        problema "b: togliendo tastiera e mouse il display non e' tornato a tutto schermo (stato $(stato_display))"
    fi
    sleep 2
    righe_ctrl
    read -r p0 p1 <<<"$(passaggi)"
    echo "passaggi: verso finestre=$p0 verso tutto schermo=$p1"
    [ "$p1" -eq 1 ] || problema "b: i passaggi verso tutto schermo sono $p1 (atteso 1)"
    r=$(apri_impostazioni)
    echo "Impostazioni dopo la rimozione: $r"
    case $r in *mode=fullscreen*) ;; *) problema "b: dopo la rimozione una app non e' a tutto schermo ($r)" ;; esac
    schermata b-torna-tutto-schermo
    controlla_avc $n
    ferma
}

# ----------------------------------------------------------------- caso C
caso_c() {
    local n=caso-c r s
    avvia $n 30 "-device usb-kbd,bus=xhci0.0 -device usb-mouse,bus=xhci0.0" || return
    echo "-- (c) avviato con tastiera e mouse"
    s=$(stato_display)
    echo "stato del display: $s"
    mostra_dump
    grep '^N: ' "$D/$n/input-devices.txt" | grep -qi 'keyboard' || problema "c: la tastiera USB non c'e' nell'elenco dei dispositivi"
    [ "$s" = finestre ] || problema "c: avviato con tastiera e mouse il display non e' a finestre (stato $s)"
    righe_ctrl
    r=$(apri_impostazioni)
    echo "Impostazioni: $r"
    case $r in *mode=freeform*) ;; *) problema "c: una app non e' in una finestra ($r)" ;; esac
    schermata c-avvio-con-tastiera-e-mouse
    controlla_avc $n
    ferma
}

# ----------------------------------------------------------------- caso F
caso_f() {
    local n=caso-f r s v
    avvia $n 30 "" "androidboot.chuwi.finestre=sempre" || return
    echo "-- (f) parametro di avvio che forza le finestre"
    v=$(sh "getprop ro.boot.chuwi.finestre")
    echo "ro.boot.chuwi.finestre=$v"
    [ "$v" = sempre ] || problema "f: ro.boot.chuwi.finestre e' '$v' (atteso sempre)"
    v=$(sh "getprop persist.wm.debug.force_desktop_first_on_default_display_for_testing")
    echo "persist.wm.debug.force_desktop_first_on_default_display_for_testing=$v"
    [ "$v" = true ] || problema "f: la proprieta' di forzatura e' '$v' (atteso true)"
    s=$(stato_display)
    echo "stato del display (senza tastiera ne' mouse): $s"
    mostra_dump
    [ "$s" = finestre ] || problema "f: con il parametro il display non e' a finestre (stato $s)"
    righe_ctrl
    r=$(apri_impostazioni)
    echo "Impostazioni: $r"
    case $r in *mode=freeform*) ;; *) problema "f: una app non e' in una finestra ($r)" ;; esac
    schermata f-parametro-di-avvio
    controlla_avc $n
    ferma
}

# ----------------------------------------------------------------- caso G (g, g2)
caso_g() {
    local n=caso-g r s v kb mostrata p0 p1 i
    avvia $n 31 "-device usb-mouse,bus=xhci0.0" || return
    echo "-- (g) convertibile simulato (chassis 31)"
    if ! command -v gcc >/dev/null 2>&1 || [ ! -f "$STRUMENTO_C" ]; then
        problema "g: manca gcc o $STRUMENTO_C (strumento uinput)"
        ferma
        return
    fi
    if ! gcc -static -O2 -o "$D/dispositivo-prova" "$STRUMENTO_C" >"$D/gcc.log" 2>&1; then
        problema "g: lo strumento uinput non si compila (vedi $D/gcc.log)"
        ferma
        return
    fi
    if [ -z "$APK" ] || [ ! -f "$APK" ]; then
        problema "g: APK di ProvaTastiera non trovato (--apk FILE)"
        ferma
        return
    fi
    A uninstall $PACCHETTO >/dev/null 2>&1 || true
    A install -r "$APK" >"$D/$n/install.txt" 2>&1 || problema "g: installazione di ProvaTastiera non riuscita"
    A push "$D/dispositivo-prova" $GUEST_TMP/ >/dev/null 2>&1
    sh "chmod 755 $GUEST_TMP/dispositivo-prova; rm -f $GUEST_TMP/sw.fifo $GUEST_TMP/kb.fifo; mkfifo $GUEST_TMP/sw.fifo $GUEST_TMP/kb.fifo" >/dev/null || true

    # 0. stato di partenza: tastiera i8042 completa + mouse USB = finestre
    s=$(stato_display)
    echo "all'avvio: stato $s, vendor.chuwi.tastiera.tablet=$(sh getprop vendor.chuwi.tastiera.tablet) rivoltata=$(sh getprop vendor.chuwi.tastiera.rivoltata)"
    mostra_dump
    [ "$s" = finestre ] || problema "g: convertibile con tastiera interna e mouse: il display non parte a finestre (stato $s)"
    schermata g-0-portatile-avvio

    # 1. l'interruttore compare (il servizio lo trova da solo) e si accende
    sh "setsid nohup $GUEST_TMP/dispositivo-prova interruttore $GUEST_TMP/sw.fifo > $GUEST_TMP/sw.out 2>&1 < /dev/null &" >/dev/null || true
    sleep 4
    sh "logcat -d -s chuwi-tastiera:I" | grep -E 'interruttore|tastiera i8042' | sed 's/^/   /' || true
    sh "logcat -d -s chuwi-tastiera:I" | grep -q 'SW_TABLET_MODE trovato' || problema "g: il servizio non ha trovato il dispositivo con SW_TABLET_MODE"
    sh "logcat -c" >/dev/null || true
    sh "echo 1 > $GUEST_TMP/sw.fifo" >/dev/null || true
    echo "SW_TABLET_MODE acceso"
    attendi_stato tutto-schermo 25 || problema "g: con SW_TABLET_MODE acceso il display non e' a tutto schermo (stato $(stato_display))"
    sleep 3
    mostra_dump
    righe_ctrl
    sh "cat /proc/bus/input/devices" >"$D/$n/input-devices-tablet.txt" 2>&1 || true
    grep '^N: ' "$D/$n/input-devices-tablet.txt" | sed 's/^/   /' || true
    if grep -q 'AT Translated Set 2 keyboard' "$D/$n/input-devices-tablet.txt"; then
        problema "g: con SW_TABLET_MODE acceso la tastiera interna (i8042) c'e' ancora"
    fi
    v=$(sh getprop vendor.chuwi.tastiera.rivoltata)
    [ "$v" = 1 ] || problema "g: vendor.chuwi.tastiera.rivoltata e' '$v' (atteso 1)"
    read -r p0 p1 <<<"$(passaggi)"
    echo "passaggi: verso finestre=$p0 verso tutto schermo=$p1"
    [ "$p1" -eq 1 ] || problema "g: con l'interruttore acceso i passaggi verso tutto schermo sono $p1 (atteso 1)"
    # tastiera a schermo
    pulisci_app
    sh "logcat -c" >/dev/null || true
    sh "am start -W -n $PACCHETTO/.ProvaTastieraActivity" >/dev/null || true
    sleep 5
    sh "logcat -d -s ProvaTastiera:I" >"$D/$n/app-tablet.txt" 2>&1 || true
    sh "dumpsys input_method" >"$D/$n/dumpsys-input_method-tablet.txt" 2>&1 || true
    mostrata=$(sed -n 's/.*mIsInputViewShown=\(true\|false\).*/\1/p' "$D/$n/dumpsys-input_method-tablet.txt" | head -n 1)
    kb=$(sed -n 's/.*FUOCO keyboard=\([0-9]*\).*/\1/p' "$D/$n/app-tablet.txt" | head -n 1)
    echo "con la tastiera rivoltata: keyboard (Android) = ${kb:-?}; mIsInputViewShown = ${mostrata:-?}; app: $(info_task $PACCHETTO)"
    [ "$kb" = 1 ] || problema "g: con la tastiera rivoltata Android vede ancora una tastiera fisica (keyboard=${kb:-?}, atteso 1)"
    [ "$mostrata" = true ] || problema "g: con la tastiera rivoltata la tastiera a schermo non e' mostrata (mIsInputViewShown=${mostrata:-?})"
    schermata g-1-tablet-tastiera-a-schermo

    # 2. interruttore spento: la tastiera torna, finestre, niente tastiera a schermo
    pulisci_app
    sh "logcat -c" >/dev/null || true
    sh "echo 0 > $GUEST_TMP/sw.fifo" >/dev/null || true
    echo "SW_TABLET_MODE spento"
    attendi_stato finestre 30 || problema "g: con SW_TABLET_MODE spento il display non e' tornato a finestre (stato $(stato_display))"
    sleep 3
    righe_ctrl
    sh "cat /proc/bus/input/devices" >"$D/$n/input-devices-portatile.txt" 2>&1 || true
    grep '^N: ' "$D/$n/input-devices-portatile.txt" | sed 's/^/   /' || true
    grep -q 'AT Translated Set 2 keyboard' "$D/$n/input-devices-portatile.txt" || problema "g: con SW_TABLET_MODE spento la tastiera interna (i8042) non e' tornata"
    v=$(sh getprop vendor.chuwi.tastiera.rivoltata)
    [ "$v" = 0 ] || problema "g: vendor.chuwi.tastiera.rivoltata e' '$v' (atteso 0)"
    read -r p0 p1 <<<"$(passaggi)"
    echo "passaggi: verso finestre=$p0 verso tutto schermo=$p1"
    [ "$p0" -eq 1 ] || problema "g: con l'interruttore spento i passaggi verso le finestre sono $p0 (atteso 1)"
    sh "logcat -c" >/dev/null || true
    sh "am start -W -n $PACCHETTO/.ProvaTastieraActivity" >/dev/null || true
    sleep 5
    sh "logcat -d -s ProvaTastiera:I" >"$D/$n/app-portatile.txt" 2>&1 || true
    sh "dumpsys input_method" >"$D/$n/dumpsys-input_method-portatile.txt" 2>&1 || true
    mostrata=$(sed -n 's/.*mIsInputViewShown=\(true\|false\).*/\1/p' "$D/$n/dumpsys-input_method-portatile.txt" | head -n 1)
    kb=$(sed -n 's/.*FUOCO keyboard=\([0-9]*\).*/\1/p' "$D/$n/app-portatile.txt" | head -n 1)
    echo "con la tastiera davanti: keyboard (Android) = ${kb:-?}; mIsInputViewShown = ${mostrata:-?}; app: $(info_task $PACCHETTO)"
    [ "$kb" = 2 ] || problema "g: con la tastiera davanti Android non vede la tastiera fisica (keyboard=${kb:-?}, atteso 2)"
    [ "$mostrata" = false ] || problema "g: con la tastiera davanti la tastiera a schermo e' mostrata (mIsInputViewShown=${mostrata:-?})"
    schermata g-2-portatile-finestre

    # 3. di nuovo rivoltata, due volte di fila e rapidamente: nessun rimbalzo del display
    pulisci_app
    sh "logcat -c" >/dev/null || true
    for i in 1 2; do
        sh "echo 1 > $GUEST_TMP/sw.fifo" >/dev/null || true
        sleep 0.4
        sh "echo 0 > $GUEST_TMP/sw.fifo" >/dev/null || true
        sleep 0.4
    done
    sleep 8
    read -r p0 p1 <<<"$(passaggi)"
    echo "due colpi rapidi dell'interruttore: verso finestre=$p0 verso tutto schermo=$p1; stato $(stato_display); tastiera i8042: $(sh 'grep -c "AT Translated Set 2 keyboard" /proc/bus/input/devices')"
    { [ "$p0" -le 1 ] && [ "$p1" -le 1 ]; } || problema "g: l'interruttore a scatti rapidi fa rimbalzare il display ($p0 verso finestre, $p1 verso tutto schermo)"
    [ "$(stato_display)" = finestre ] || problema "g: dopo i colpi rapidi (finisce spento) il display non e' a finestre"

    # 4. (g2) tastiera finta INTERNA (bus I2C, non i8042) con la tastiera rivoltata: resta a tutto schermo
    echo "-- (g2) tastiera interna non i8042 in modo tablet"
    sh "echo 1 > $GUEST_TMP/sw.fifo" >/dev/null || true
    attendi_stato tutto-schermo 25 || problema "g2: con SW_TABLET_MODE acceso il display non e' a tutto schermo (stato $(stato_display))"
    sleep 3
    sh "logcat -c" >/dev/null || true
    sh "setsid nohup $GUEST_TMP/dispositivo-prova tastiera $GUEST_TMP/kb.fifo > $GUEST_TMP/kb.out 2>&1 < /dev/null &" >/dev/null || true
    sleep 6
    sh "dumpsys input" >"$D/$n/dumpsys-input-g2.txt" 2>/dev/null || true
    # la tastiera finta deve esistere per Android, alfabetica e INTERNA (senza EXTERNAL): altrimenti il controllo non prova nulla
    v=$(grep -A3 -m1 '^ *[0-9]*: Prova tastiera interna' "$D/$n/dumpsys-input-g2.txt" | grep -m1 'Classes:' || true)
    echo "tastiera finta per Android: ${v:-assente}"
    case $v in
        *ALPHAKEY*) case $v in *EXTERNAL*) problema "g2: la tastiera finta e' EXTERNAL per Android (il controllo non prova nulla)" ;; esac ;;
        *) problema "g2: la tastiera finta non e' una tastiera alfabetica per Android (${v:-assente})" ;;
    esac
    s=$(stato_display)
    mostra_dump
    echo "con la tastiera finta interna e il modo tablet acceso: stato $s"
    [ "$s" = tutto-schermo ] || problema "g2: una tastiera interna (I2C) in modo tablet fa passare a finestre (stato $s)"
    schermata g2-tastiera-interna-ignorata
    # controllo opposto: spento il modo tablet, la stessa tastiera conta (e c'e' il mouse): finestre
    sh "echo 0 > $GUEST_TMP/sw.fifo" >/dev/null || true
    attendi_stato finestre 30 || problema "g2: a modo tablet spento la tastiera finta e il mouse non portano a finestre (stato $(stato_display))"
    sh "echo fine > $GUEST_TMP/kb.fifo; echo fine > $GUEST_TMP/sw.fifo" >/dev/null || true
    sleep 3
    controlla_avc $n
    ferma
}

echo "=== prova-finestre.sh: prodotti $PRODOTTI, porta $PORTA, casi $CASI, inizio $(date '+%F %T') ==="
echo "Tracce e schermate in $D"
if voglio a || voglio b || voglio d || voglio e; then
    # d ed e hanno bisogno di b (le finestre)
    if { voglio d || voglio e; } && ! voglio b; then
        CASI="$CASI,b"
    fi
    voglio a || CASI="$CASI,a"
    caso_a
fi
voglio c && caso_c
voglio f && caso_f
voglio g && caso_g
ferma

echo "FINITO OK" >"$STATO"
if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "FINESTRE: SI"
    exit 0
fi
echo "FINESTRE: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri $((${#PROBLEMI[@]} - 1)) problemi})"
exit 1
