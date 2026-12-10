#!/usr/bin/env bash
# Prova della tastiera a schermo sui tablet e dei tasti del volume (binari T e V, device/tastiera). Su una
# cartella di prodotti avvia CINQUE volte la nostra immagine nel banco QEMU (avvio-qemu.sh), sempre con la
# tastiera PS/2 di QEMU (i8042) e con SELinux Enforcing, ma con due diversi "chassis" dichiarati dal firmware
# (tabella SMBIOS tipo 3, passata con "-smbios file=": QEMU non ha un'opzione per il tipo di chassis):
#   - tablet (chassis_type 30): la tastiera i8042 c'e' ma e' "ridotta" ai soli tasti di sistema (nel suo
#     bitmap dei tasti ci sono i tasti del volume e non le lettere), la tastiera a schermo deve comparire
#     quando un campo di testo prende il fuoco, show_ime_with_hard_keyboard NON deve essere 1, e un tasto
#     volume inviato a QEMU sulla tastiera PS/2 (monitor: sendkey volumeup/volumedown) cambia davvero il
#     volume in Android (stream di dumpsys audio);
#   - tablet (chassis_type 30) con in piu' una tastiera USB di QEMU (qemu-xhci + usb-kbd): Android la conta
#     come fisica e la tastiera a schermo NON deve comparire (richiesta dell'utente del 2026-12-04); anche qui
#     il tasto volume della PS/2 deve funzionare;
#   - portatile (chassis_type 10) e convertibile (31, come gli Yoga: la tastiera interna e' la i8042): la
#     tastiera i8042 e' completa (nel bitmap c'e' il Q) e conta come fisica (Android vede "keyboard=2"), la
#     tastiera a schermo non compare, show_ime_with_hard_keyboard non e' 1;
#   - convertibile (chassis_type 31) con un touchscreen (virtio-multitouch-pci) e senza SW_TABLET_MODE (R-D6,
#     Hi10 Max col dock staccato): la i8042 parte "ridotta" in modo provvisorio (vendor.chuwi.tastiera.provvisoria=1),
#     la tastiera a schermo compare; un tasto di sistema (volume) dalla PS/2 NON la ripristina; il primo tasto
#     vero (monitor: sendkey a) la ripristina completa (bitmap con le lettere, provvisoria=0, Android vede
#     keyboard=2 e la tastiera a schermo sparisce).
# Il campo di testo e' dell'app ProvaTastiera (device/tastiera/prova), da compilare con "m ProvaTastiera"
# (--apk FILE, oppure la si cerca sotto aosp/<OUT_DIR>/soong). Da lanciare sul server come utente nicfio;
# si stacca in background. Usa la porta adb 5591 (--porta) e non tocca le VM sulle altre porte.
# Ultima riga del registro: "TASTIERA SCHERMO: SI" oppure "TASTIERA SCHERMO: NO (motivo)".
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=prova-tastiera-schermo
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
BANCO=$LAVORO/script/prove/avvio-qemu.sh
PORTA=${QEMU_PORTA_ADB:-5591}
APK=
PRODOTTI=
ATTESA=300
PACCHETTO=org.chuwiandroid.provatastiera

usage() {
    cat <<'EOF'
uso: prova-tastiera-schermo.sh <cartella dei prodotti> [--porta P] [--apk FILE] [--attesa S]
     prova-tastiera-schermo.sh --stato
     prova-tastiera-schermo.sh --help

Su <cartella dei prodotti> (<uscita>/target/product/<nome>) avvia cinque volte l'immagine in QEMU
(avvio-qemu.sh, porta adb <porta>, predefinita 5591; SELinux Enforcing, tastiera PS/2 di QEMU sempre
presente) cambiando solo il tipo di chassis nella tabella SMBIOS (-smbios file=, tipo 3):

  chassis 30 (tablet)
    1. /sys/class/dmi/id/chassis_type vale 30 (la VM dichiara davvero un tablet)
    2. vendor.chuwi.tastiera.tablet=1 e vendor.chuwi.tastiera.ridotte>=1
    3. "AT Translated Set 2 keyboard" c'e' (la porta resta collegata) ma il suo bitmap dei tasti ha i tasti
       del volume e NON le lettere (Q, A, Z), i numeri, Invio, spazio
    4. Settings.Secure show_ime_with_hard_keyboard non e' 1 (nessun servizio lo accende)
    5. l'app ProvaTastiera (un campo di testo col fuoco, tastiera richiesta) in primo piano:
       Android vede keyboard=1 (nessuna tastiera fisica alfabetica) e la tastiera a schermo e' mostrata
       (dumpsys input_method, stato di LatinIME: mIsInputViewShown=true; mInputShown di
       InputMethodManagerService non serve: e' vero anche con la tastiera fisica, perche' l'app
       chiede esplicitamente la tastiera)
    6. tasto volume: dal monitor di QEMU "sendkey volumedown" e "sendkey volumeup" sulla tastiera PS/2;
       due volumedown poi due volumeup a un secondo l'uno dall'altro (il primo tasto dopo una pausa mostra solo la finestra del volume): le righe "Current:" di dumpsys audio cambiano a ogni coppia
    7. nessun rifiuto SELinux (avc: denied) che nomini chuwi_tastiera_scelta o la sua proprieta'
  chassis 30 (tablet) con una tastiera USB (-device qemu-xhci -device usb-kbd)
    gli stessi controlli 1-4, 6 e 7 del tablet senza tastiera USB; al 5: Android vede keyboard=2 e la
    tastiera a schermo NON e' mostrata (mIsInputViewShown=false)
  chassis 10 (portatile)
    1. chassis_type vale 10
    2. vendor.chuwi.tastiera.tablet=0 e ridotte=0
    3. "AT Translated Set 2 keyboard" c'e' e ha le lettere (bitmap completo)
    4. show_ime_with_hard_keyboard non e' 1
    5. ProvaTastiera: keyboard=2 (tastiera fisica) e la tastiera a schermo NON e' mostrata
  chassis 31 (convertibile): gli stessi controlli del chassis 10 (la tastiera i8042 resta e conta come fisica)
  chassis 31 con un touchscreen (-device virtio-multitouch-pci), senza SW_TABLET_MODE (R-D6)
    1. chassis_type vale 31
    2. vendor.chuwi.tastiera.provvisoria=1 e ridotte>=1 (entro 30 s dall'avvio)
    3. i8042 ridotta (volume si', lettere no); ProvaTastiera: keyboard=1 e tastiera a schermo mostrata
    4. "sendkey volumeup" dalla PS/2: la i8042 resta ridotta, provvisoria=1 (un tasto di sistema non conta)
    5. "sendkey a": la i8042 torna completa (lettere=1), provvisoria=0, ridotte=0; ProvaTastiera:
       keyboard=2 e tastiera a schermo NON mostrata
    6. nessun rifiuto SELinux per chuwi_tastiera
Prima di ogni avvio si spegne eventuale QEMU rimasto sulla stessa porta (solo quella).

  --porta P    porta adb locale della VM (predefinita QEMU_PORTA_ADB oppure 5591)
  --apk FILE   APK di ProvaTastiera (predefinito: quello trovato sotto <uscita>/soong, compilato con
               "m ProvaTastiera"; senza APK la prova da NO). Dopo "m ProvaTastiera" togliere
               out/target/product/<nome>/system/app/ProvaTastiera (vedi device/tastiera/Android.bp)
  --attesa S   secondi massimi di attesa di ogni avvio (predefinito 300)
  --stato      stampa lo stato dell'ultima esecuzione e le ultime righe del registro
Registro: /media/CHUWI-ANDROID/log/prova-tastiera-schermo-<AAAA-MM-GG-HHMMSS>.log, con le tracce di ogni
caso nella cartella .../prova-tastiera-schermo-<data>/. Stato (una riga): IN CORSO | FINITO OK | FALLITO: <motivo>
Ultima riga del registro: "TASTIERA SCHERMO: SI" oppure "TASTIERA SCHERMO: NO (motivo)".
EOF
}

errore_uso() {
    echo "prova-tastiera-schermo.sh: $1" >&2
    echo "provare: prova-tastiera-schermo.sh --help" >&2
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
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [ -z "$PRODOTTI" ] || errore_uso "troppi parametri"; PRODOTTI=$1; shift ;;
    esac
done
[ -n "$PRODOTTI" ] || errore_uso "manca la cartella dei prodotti"
[[ "$PORTA" =~ ^[0-9]+$ ]] || errore_uso "--porta non valida"
[[ "$ATTESA" =~ ^[0-9]+$ ]] || errore_uso "--attesa non valido"
PRODOTTI=$(readlink -f "$PRODOTTI")
[ -f "$PRODOTTI/super.img" ] && [ -f "$PRODOTTI/kernel" ] || errore_uso "$PRODOTTI non sembra una cartella di prodotti (mancano super.img o kernel)"
USCITA=$(readlink -f "$PRODOTTI/../../..")
[ -z "$APK" ] || APK=$(readlink -f "$APK")

if [ "$INTERNO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso; then echo "prova-tastiera-schermo.sh: una prova e' gia' in corso (--stato)" >&2; exit 1; fi
    REGISTRO=$LOG/$NOME-$(date +%F-%H%M%S).log
    echo "IN CORSO" >"$STATO"
    setsid nohup bash "$SELF" --interno --registro "$REGISTRO" --porta "$PORTA" --attesa "$ATTESA" ${APK:+--apk "$APK"} "$PRODOTTI" >>"$REGISTRO" 2>&1 </dev/null &
    echo "Prova avviata in background (pid $!). Registro: $REGISTRO"
    echo "Controllo: $SELF --stato"
    exit 0
fi

# ------------------------------------------------------------------ lavoratore
exec 8>>"$LUCCHETTO"
flock -n 8 || { echo "un'altra prova e' in corso"; exit 1; }
unset QEMU_SELINUX QEMU_CMDLINE QEMU_VGA QEMU_DISCO_TIPO
D=${REGISTRO%.log}
mkdir -p "$D"
trap 'rc=$?; [ "$rc" -eq 0 ] || echo "FALLITO: interrotto (codice $rc)" >"$STATO"' EXIT
export QEMU_PORTA_ADB=$PORTA
SERIALE=127.0.0.1:$PORTA
ADB=$USCITA/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "TASTIERA SCHERMO: NO (adb non trovato)"; echo "FALLITO: adb non trovato" >"$STATO"; exit 1; }
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
if [ -z "$APK" ]; then
    APK=$(find "$USCITA/soong/.intermediates" -name ProvaTastiera.apk -path '*tastiera*' 2>/dev/null | head -n 1)
fi

PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
ferma() { "$BANCO" --ferma >/dev/null 2>&1 || true; sleep 3; }

# Tabella SMBIOS tipo 3 (chassis) con il tipo dato: intestazione (tipo 3, lunghezza 13, handle 0x0300),
# produttore 0, tipo, versione/seriale/asset 0, stati 3 (sicuro), poi il doppio zero senza stringhe.
crea_smbios() { # <tipo di chassis, decimale> <file>
    printf "\\x03\\x0d\\x00\\x03\\x00\\x$(printf %02x "$1")\\x00\\x00\\x00\\x03\\x03\\x03\\x03\\x00\\x00" >"$2"
}

in_primo_piano() { sh "dumpsys activity activities" | sed -n 's/.*topResumedActivity=ActivityRecord{[^ ]* [^ ]* \([^ ]*\) .*/\1/p' | head -n 1; }

# Dal blocco "AT Translated Set 2 keyboard" di /proc/bus/input/devices legge il bitmap dei tasti (B: KEY=,
# parole esadecimali a 64 bit, la piu' significativa per prima) e stampa "vol=<0|1> lettere=<0|1>": vol=1 se
# ci sono KEY_VOLUMEDOWN (114) e KEY_VOLUMEUP (115); lettere=1 se c'e' almeno uno fra ESC, 1, Q, A, Z, Invio,
# spazio (1, 2, 16, 30, 44, 28, 57).
bitmap_tastiera() { # <file input-devices>
    python3 -I - "$1" <<'PY'
import sys
blocchi = open(sys.argv[1], errors="replace").read().split("\n\n")
for b in blocchi:
    if "AT Translated Set 2 keyboard" not in b:
        continue
    parole = []
    for r in b.splitlines():
        if r.startswith("B: KEY="):
            parole = r[len("B: KEY="):].split()
    p = [int(x, 16) for x in reversed(parole)]
    def t(n):
        return n // 64 < len(p) and (p[n // 64] >> (n % 64)) & 1
    vol = int(t(114) and t(115))
    lettere = int(any(t(n) for n in (1, 2, 16, 30, 44, 28, 57)))
    print("vol=%d lettere=%d" % (vol, lettere))
    break
else:
    print("vol=? lettere=?")
PY
}

# Dialoga col monitor di QEMU di questa prova (socket creato da avvio-qemu.sh): monitor_qemu "<comando HMP>"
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

# Volumi di ogni stream da "dumpsys audio": le righe "Current:" (indice per dispositivo di uscita) di tutti
# gli stream. Non basta "streamVolume:": non segue il dispositivo di uscita attivo.
volumi() {
    sh "dumpsys audio" | grep -E '^   Current:'
}

# Avvia ProvaTastiera, legge keyboard=<n> e mIsInputViewShown e li lascia in $kb e $mostrata (variabili del
# chiamante); poi disinstalla l'app. <etichetta> <cartella>
prova_app() {
    local etichetta=$1 d=$2 p
    kb=; mostrata=
    if [ -z "$APK" ] || [ ! -f "$APK" ]; then
        problema "$etichetta: APK di ProvaTastiera non trovato"
        return
    fi
    if ! { A uninstall $PACCHETTO >/dev/null 2>&1; A install -r "$APK" >"$d/install-$etichetta.txt" 2>&1; }; then
        problema "$etichetta: installazione di ProvaTastiera non riuscita"
        return
    fi
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || true
    sleep 1
    sh "logcat -c" >/dev/null || true
    sh "am start -W -n $PACCHETTO/.ProvaTastieraActivity" >/dev/null || true
    sleep 5
    p=$(in_primo_piano)
    echo "in primo piano: ${p:-?}"
    case "$p" in *provatastiera*) ;; *) problema "$etichetta: ProvaTastiera non e' in primo piano (${p:-?})" ;; esac
    sh "logcat -d -s ProvaTastiera:I" >"$d/app-$etichetta.txt" 2>&1 || true
    sh "dumpsys input_method" >"$d/dumpsys-input_method-$etichetta.txt" 2>&1 || true
    mostrata=$(sed -n 's/.*mIsInputViewShown=\(true\|false\).*/\1/p' "$d/dumpsys-input_method-$etichetta.txt" | head -n 1)
    kb=$(sed -n 's/.*FUOCO keyboard=\([0-9]*\).*/\1/p' "$d/app-$etichetta.txt" | head -n 1)
    A uninstall $PACCHETTO >/dev/null 2>&1 || true
}

# caso <nome> <chassis> <1 = tablet, 0 = portatile> [usb = aggiunge una tastiera USB di QEMU]
caso() {
    local nome=$1 chassis=$2 tablet=$3 usb=${4:-} extra d p smbios riga v t s mostrata kb
    d=$D/$nome
    mkdir -p "$d"
    smbios=$d/chassis-$chassis.bin
    crea_smbios "$chassis" "$smbios"
    echo
    echo "=================== caso $nome (chassis $chassis) ($(date +%T)) ==================="
    ferma
    extra="-smbios file=$smbios"
    [ "$usb" != usb ] || extra="$extra -device qemu-xhci,id=xhcik -device usb-kbd,bus=xhcik.0"
    QEMU_EXTRA="$extra" timeout $((ATTESA + 120)) "$BANCO" "$PRODOTTI" "$ATTESA" >"$d/avvio.log" 2>&1
    riga=$(grep -v '^[[:space:]]*$' "$d/avvio.log" | tail -n 1)
    echo "avvio: $riga"
    if [ "$riga" != "AVVIO: SI" ]; then
        problema "$nome: l'avvio non e' riuscito ($riga)"
        ferma
        return
    fi
    # da root: legge DMI e /proc senza i limiti della shell in enforcing
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 2
    v=$(sh getenforce 2>/dev/null)
    echo "SELinux: ${v:-?}"
    [ "$v" = Enforcing ] || problema "$nome: SELinux non e' Enforcing (${v:-?})"

    echo "-- 1. chassis dichiarato"
    v=$(sh "cat /sys/class/dmi/id/chassis_type 2>&1")
    echo "chassis_type: $v"
    [ "$v" = "$chassis" ] || problema "$nome: chassis_type e' '$v', atteso $chassis (la VM non dichiara il chassis voluto)"

    echo "-- 2. proprieta' del servizio"
    t=$(sh "getprop vendor.chuwi.tastiera.tablet")
    s=$(sh "getprop vendor.chuwi.tastiera.ridotte")
    echo "vendor.chuwi.tastiera.tablet=$t ridotte=$s"
    sh "logcat -d -s chuwi-tastiera:I" >"$d/servizio.txt" 2>&1 || true
    cat "$d/servizio.txt"
    if [ "$tablet" = 1 ]; then
        [ "$t" = 1 ] || problema "$nome: vendor.chuwi.tastiera.tablet e' '$t', atteso 1"
        { [[ "$s" =~ ^[0-9]+$ ]] && [ "$s" -ge 1 ]; } || problema "$nome: vendor.chuwi.tastiera.ridotte e' '$s', atteso almeno 1"
    else
        [ "$t" = 0 ] || problema "$nome: vendor.chuwi.tastiera.tablet e' '$t', atteso 0"
        [ "$s" = 0 ] || problema "$nome: vendor.chuwi.tastiera.ridotte e' '$s', atteso 0"
    fi

    echo "-- 3. dispositivi di ingresso"
    sh "cat /proc/bus/input/devices" >"$d/input-devices.txt" 2>&1 || true
    grep '^N: ' "$d/input-devices.txt" || true
    if ! grep -q 'AT Translated Set 2 keyboard' "$d/input-devices.txt"; then
        problema "$nome: la tastiera i8042 non c'e' (la porta deve restare collegata, anche sui tablet)"
    else
        v=$(bitmap_tastiera "$d/input-devices.txt")
        echo "bitmap tasti della i8042: $v"
        if [ "$tablet" = 1 ]; then
            case "$v" in
                *vol=1*lettere=0*) ;;
                *) problema "$nome: la tastiera i8042 non e' ridotta ai tasti di sistema ($v; atteso vol=1 lettere=0)" ;;
            esac
        else
            case "$v" in
                *lettere=1*) ;;
                *) problema "$nome: la tastiera i8042 non e' completa ($v; atteso lettere=1)" ;;
            esac
        fi
    fi

    echo "-- 4. show_ime_with_hard_keyboard"
    # il servizio che lo accendeva non c'e' piu': deve restare al predefinito (non 1)
    sleep 5
    v=$(sh "settings get secure show_ime_with_hard_keyboard")
    echo "show_ime_with_hard_keyboard=$v"
    [ "$v" != 1 ] || problema "$nome: show_ime_with_hard_keyboard e' acceso (1), non deve esserlo"

    echo "-- 5. tastiera a schermo con un campo di testo"
    if [ -z "$APK" ] || [ ! -f "$APK" ]; then
        problema "$nome: APK di ProvaTastiera non trovato (compilarlo con: m ProvaTastiera, oppure --apk FILE)"
    elif ! { A uninstall $PACCHETTO >/dev/null 2>&1; A install -r "$APK" >"$d/install.txt" 2>&1; }; then
        problema "$nome: installazione di ProvaTastiera non riuscita ($(tail -n 1 "$d/install.txt"))"
    else
        sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || true
        sleep 1
        sh "logcat -c" >/dev/null || true
        sh "am start -W -n $PACCHETTO/.ProvaTastieraActivity" >/dev/null || true
        sleep 5
        p=$(in_primo_piano)
        echo "in primo piano: ${p:-?}"
        case "$p" in *provatastiera*) ;; *) problema "$nome: ProvaTastiera non e' in primo piano (${p:-?})" ;; esac
        sh "logcat -d -s ProvaTastiera:I" >"$d/app.txt" 2>&1 || true
        grep FUOCO "$d/app.txt" || true
        sh "dumpsys input_method" >"$d/dumpsys-input_method.txt" 2>&1 || true
        sh "dumpsys window windows" >"$d/dumpsys-window.txt" 2>&1 || true
        mostrata=$(sed -n 's/.*mIsInputViewShown=\(true\|false\).*/\1/p' "$d/dumpsys-input_method.txt" | head -n 1)
        kb=$(sed -n 's/.*FUOCO keyboard=\([0-9]*\).*/\1/p' "$d/app.txt" | head -n 1)
        echo "keyboard (Android) = ${kb:-?}; mIsInputViewShown = ${mostrata:-?}"
        if [ "$tablet" = 1 ] && [ "$usb" = usb ]; then
            [ "$kb" = 2 ] || problema "$nome: la tastiera USB non conta come fisica (keyboard=${kb:-?}, atteso 2)"
            [ "$mostrata" = false ] || problema "$nome: la tastiera a schermo e' mostrata con una tastiera USB (mIsInputViewShown=${mostrata:-?})"
        elif [ "$tablet" = 1 ]; then
            [ "$kb" = 1 ] || problema "$nome: Android vede ancora una tastiera fisica (keyboard=${kb:-?}, atteso 1)"
            [ "$mostrata" = true ] || problema "$nome: la tastiera a schermo non e' mostrata (mIsInputViewShown=${mostrata:-?})"
        else
            [ "$kb" = 2 ] || problema "$nome: la tastiera i8042 non conta come fisica (keyboard=${kb:-?}, atteso 2)"
            [ "$mostrata" = false ] || problema "$nome: la tastiera a schermo e' mostrata con una tastiera fisica (mIsInputViewShown=${mostrata:-?})"
        fi
        A uninstall $PACCHETTO >/dev/null 2>&1 || true
    fi

    echo "-- 6. tasto volume dalla tastiera PS/2"
    if [ "$tablet" = 1 ]; then
        # eventi grezzi dal dispositivo i8042 (solo diagnostica, non decide l'esito)
        local ev
        ev=$(sed -n '/AT Translated Set 2 keyboard/,/^$/p' "$d/input-devices.txt" | sed -n 's/.*Handlers=.*\(event[0-9]*\).*/\1/p' | head -n 1)
        if [ -n "$ev" ]; then
            ( timeout 25 "$ADB" -s "$SERIALE" shell "getevent -l /dev/input/$ev" >"$d/getevent-i8042.txt" 2>&1 & ) || true
            sleep 2
        fi
        sh "input keyevent KEYCODE_WAKEUP" >/dev/null || true
        # il primo tasto dopo una pausa mostra solo la finestra del volume (comportamento di Android), i
        # successivi, a distanza di un secondo, cambiano l'indice: due volumedown, poi due volumeup
        volumi >"$d/volumi-0.txt"
        monitor_qemu "sendkey volumedown" >/dev/null 2>&1 || problema "$nome: monitor di QEMU non raggiungibile (sendkey volumedown)"
        sleep 1
        monitor_qemu "sendkey volumedown" >/dev/null 2>&1 || true
        sleep 1
        volumi >"$d/volumi-1.txt"
        monitor_qemu "sendkey volumeup" >/dev/null 2>&1 || true
        sleep 1
        monitor_qemu "sendkey volumeup" >/dev/null 2>&1 || true
        sleep 1
        volumi >"$d/volumi-2.txt"
        sleep 1
        echo "volumi prima:      $(md5sum <"$d/volumi-0.txt" | cut -c1-8) ($(wc -l <"$d/volumi-0.txt") righe)"
        echo "dopo 2 volumedown: $(md5sum <"$d/volumi-1.txt" | cut -c1-8)"
        echo "dopo 2 volumeup:   $(md5sum <"$d/volumi-2.txt" | cut -c1-8)"
        grep -E 'KEY_VOLUME|MSC_SCAN' "$d/getevent-i8042.txt" 2>/dev/null | head -n 8 || true
        if [ ! -s "$d/volumi-0.txt" ]; then
            problema "$nome: dumpsys audio non da gli indici di volume"
        elif cmp -s "$d/volumi-0.txt" "$d/volumi-1.txt" || cmp -s "$d/volumi-1.txt" "$d/volumi-2.txt"; then
            problema "$nome: i tasti volume della tastiera PS/2 non hanno cambiato il volume in Android"
        else
            echo "il volume e' cambiato: i tasti volume della i8042 arrivano ad Android"
        fi
    else
        echo "(non previsto in questo caso)"
    fi

    echo "-- 7. rifiuti SELinux"
    sh "dmesg" >"$d/dmesg.txt" 2>&1 || true
    sh "logcat -d" >"$d/logcat.txt" 2>&1 || true
    if grep -hE 'avc: +denied.*chuwi_tastiera' "$d/dmesg.txt" "$d/logcat.txt" >"$d/avc.txt" 2>&1 && [ -s "$d/avc.txt" ]; then
        head -n 5 "$d/avc.txt"
        problema "$nome: rifiuti SELinux per chuwi_tastiera (vedi $d/avc.txt)"
    else
        echo "nessun rifiuto SELinux per chuwi_tastiera"
    fi
    ferma
}

# Caso R-D6: chassis 31 + touchscreen senza SW_TABLET_MODE. La i8042 parte ridotta in modo provvisorio e torna
# completa al primo tasto vero. Un tasto di sistema (volume) non la ripristina.
caso_d6() {
    local nome=convertibile-touch chassis=31 d smbios riga v t s p i mostrata kb
    d=$D/$nome
    mkdir -p "$d"
    smbios=$d/chassis-$chassis.bin
    crea_smbios "$chassis" "$smbios"
    echo
    echo "=================== caso $nome (chassis $chassis + touchscreen) ($(date +%T)) ==================="
    ferma
    # QEMU_SVEGLIO=0: il banco, in attesa dell'avvio, manda "sendkey shift" ogni 5 s sulla PS/2: sarebbe un tasto vero
    QEMU_SVEGLIO=0 QEMU_EXTRA="-smbios file=$smbios -device virtio-multitouch-pci" timeout $((ATTESA + 120)) "$BANCO" "$PRODOTTI" "$ATTESA" >"$d/avvio.log" 2>&1
    riga=$(grep -v '^[[:space:]]*$' "$d/avvio.log" | tail -n 1)
    echo "avvio: $riga"
    if [ "$riga" != "AVVIO: SI" ]; then
        problema "$nome: l'avvio non e' riuscito ($riga)"
        ferma
        return
    fi
    # Il guest si sospende circa 30 s dopo l'avvio (QEMU_SVEGLIO=0: nessun tasto dal monitor) e adb resta "offline":
    # se il rilevamento dell'avvio arriva tardi (22 s invece di 12 s, visto in integrazione-34) il riavvio di adbd
    # (root) trova il guest gia' dormiente. Qui lo si sveglia dal monitor con system_wakeup (non e' un tasto: nessun
    # evento di ingresso) e si accende "stayon" appena adb risponde; poi il resto procede come prima.
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
        case "$(monitor_qemu "info status" 2>/dev/null)" in *suspended*) monitor_qemu "system_wakeup" >/dev/null 2>&1 || true ;; esac
        timeout 10 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
        timeout 15 "$ADB" -s "$SERIALE" shell svc power stayon true >/dev/null 2>&1 && break
        sleep 3
    done
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 2
    v=$(sh getenforce 2>/dev/null)
    echo "SELinux: ${v:-?}"
    [ "$v" = Enforcing ] || problema "$nome: SELinux non e' Enforcing (${v:-?})"

    echo "-- 1. chassis e touchscreen"
    v=$(sh "cat /sys/class/dmi/id/chassis_type 2>&1")
    echo "chassis_type: $v"
    [ "$v" = "$chassis" ] || problema "$nome: chassis_type e' '$v', atteso $chassis"
    sh "cat /proc/bus/input/devices" >"$d/input-devices-0.txt" 2>&1 || true
    grep -E '^(N|B: PROP|B: ABS)' "$d/input-devices-0.txt" | head -n 30 || true
    if grep -q 'SW=' "$d/input-devices-0.txt"; then
        problema "$nome: nella VM c'e' un dispositivo con interruttori (SW=): il caso non e' valido"
    fi

    echo "-- 2. riduzione provvisoria (attesa fino a 30 s)"
    t=; s=
    for i in $(seq 1 15); do
        t=$(sh "getprop vendor.chuwi.tastiera.provvisoria")
        s=$(sh "getprop vendor.chuwi.tastiera.ridotte")
        [ "$t" = 1 ] && break
        sleep 2
    done
    echo "vendor.chuwi.tastiera.provvisoria=$t ridotte=$s"
    sh "logcat -d -s chuwi-tastiera:I" >"$d/servizio.txt" 2>&1 || true
    cat "$d/servizio.txt"
    [ "$t" = 1 ] || problema "$nome: vendor.chuwi.tastiera.provvisoria e' '$t', atteso 1 (il touchscreen e' riconosciuto? vedi $d/servizio.txt)"
    { [[ "$s" =~ ^[0-9]+$ ]] && [ "$s" -ge 1 ]; } || problema "$nome: vendor.chuwi.tastiera.ridotte e' '$s', atteso almeno 1"

    echo "-- 3. i8042 ridotta e tastiera a schermo"
    sh "cat /proc/bus/input/devices" >"$d/input-devices.txt" 2>&1 || true
    v=$(bitmap_tastiera "$d/input-devices.txt")
    echo "bitmap tasti della i8042: $v"
    case "$v" in *vol=1*lettere=0*) ;; *) problema "$nome: la i8042 non e' ridotta all'inizio ($v)" ;; esac
    prova_app "$nome-inizio" "$d"
    echo "keyboard (Android) = ${kb:-?}; mIsInputViewShown = ${mostrata:-?}"
    [ "$kb" = 1 ] || problema "$nome: all'inizio Android vede una tastiera fisica (keyboard=${kb:-?}, atteso 1)"
    [ "$mostrata" = true ] || problema "$nome: all'inizio la tastiera a schermo non e' mostrata (mIsInputViewShown=${mostrata:-?})"

    echo "-- 4. tasto di sistema (volume) dalla PS/2: non deve ripristinare"
    sh "input keyevent KEYCODE_HOME" >/dev/null || true
    monitor_qemu "sendkey volumeup" >/dev/null 2>&1 || problema "$nome: monitor di QEMU non raggiungibile (sendkey volumeup)"
    sleep 4
    sh "cat /proc/bus/input/devices" >"$d/input-devices-vol.txt" 2>&1 || true
    v=$(bitmap_tastiera "$d/input-devices-vol.txt")
    t=$(sh "getprop vendor.chuwi.tastiera.provvisoria")
    echo "dopo volumeup: bitmap $v, provvisoria=$t"
    case "$v" in *vol=1*lettere=0*) ;; *) problema "$nome: un tasto di sistema ha ripristinato la i8042 ($v)" ;; esac
    [ "$t" = 1 ] || problema "$nome: provvisoria e' '$t' dopo il volume, atteso 1"

    echo "-- 5. primo tasto vero (a): deve ripristinare"
    monitor_qemu "sendkey a" >/dev/null 2>&1 || problema "$nome: monitor di QEMU non raggiungibile (sendkey a)"
    v=; t=
    for i in $(seq 1 10); do
        sleep 2
        sh "cat /proc/bus/input/devices" >"$d/input-devices-a.txt" 2>&1 || true
        v=$(bitmap_tastiera "$d/input-devices-a.txt")
        case "$v" in *lettere=1*) break ;; esac
    done
    t=$(sh "getprop vendor.chuwi.tastiera.provvisoria")
    s=$(sh "getprop vendor.chuwi.tastiera.ridotte")
    echo "dopo 'a': bitmap $v, provvisoria=$t, ridotte=$s"
    case "$v" in *lettere=1*) ;; *) problema "$nome: dopo il primo tasto vero la i8042 non e' tornata completa ($v)" ;; esac
    [ "$t" = 0 ] || problema "$nome: provvisoria e' '$t' dopo il primo tasto, atteso 0"
    [ "$s" = 0 ] || problema "$nome: ridotte e' '$s' dopo il primo tasto, atteso 0"
    sh "logcat -d -s chuwi-tastiera:I" >"$d/servizio-dopo.txt" 2>&1 || true
    grep 'R-D6' "$d/servizio-dopo.txt" || true
    prova_app "$nome-dopo" "$d"
    echo "keyboard (Android) = ${kb:-?}; mIsInputViewShown = ${mostrata:-?}"
    [ "$kb" = 2 ] || problema "$nome: dopo il primo tasto Android non vede la tastiera fisica (keyboard=${kb:-?}, atteso 2)"
    [ "$mostrata" = false ] || problema "$nome: dopo il primo tasto la tastiera a schermo e' ancora mostrata (mIsInputViewShown=${mostrata:-?})"

    echo "-- 6. rifiuti SELinux"
    sh "dmesg" >"$d/dmesg.txt" 2>&1 || true
    sh "logcat -d" >"$d/logcat.txt" 2>&1 || true
    if grep -hE 'avc: +denied.*chuwi_tastiera' "$d/dmesg.txt" "$d/logcat.txt" >"$d/avc.txt" 2>&1 && [ -s "$d/avc.txt" ]; then
        head -n 5 "$d/avc.txt"
        problema "$nome: rifiuti SELinux per chuwi_tastiera (vedi $d/avc.txt)"
    else
        echo "nessun rifiuto SELinux per chuwi_tastiera"
    fi
    ferma
}

echo "=== prova-tastiera-schermo.sh: prodotti $PRODOTTI, porta $PORTA, inizio $(date '+%F %T') ==="
echo "Tracce in $D"
caso tablet 30 1
caso tablet-usb 30 1 usb
caso portatile 10 0
caso convertibile 31 0
caso_d6

echo "FINITO OK" >"$STATO"
if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "TASTIERA SCHERMO: SI"
    exit 0
fi
echo "TASTIERA SCHERMO: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri $((${#PROBLEMI[@]} - 1)) problemi})"
exit 1
