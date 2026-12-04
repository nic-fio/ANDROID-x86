#!/usr/bin/env bash
# Prova della tastiera a schermo sui tablet (binario T, device/tastiera). Su una cartella di prodotti
# avvia QUATTRO volte la nostra immagine nel banco QEMU (avvio-qemu.sh), sempre con la tastiera PS/2 di QEMU
# (i8042) e con SELinux Enforcing, ma con due diversi "chassis" dichiarati dal firmware (tabella SMBIOS
# tipo 3, passata con "-smbios file=": QEMU non ha un'opzione per il tipo di chassis):
#   - tablet (chassis_type 30): la tastiera i8042 non deve esserci, la tastiera a schermo deve comparire
#     quando un campo di testo prende il fuoco, e show_ime_with_hard_keyboard NON deve essere 1;
#   - tablet (chassis_type 30) con in piu' una tastiera USB di QEMU (qemu-xhci + usb-kbd): Android la conta
#     come fisica e la tastiera a schermo NON deve comparire (richiesta dell'utente del 2026-12-04);
#   - portatile (chassis_type 10) e convertibile (31, come gli Yoga: la tastiera interna e' la i8042): la
#     tastiera i8042 c'e' e conta come fisica (Android vede "keyboard=2"), la tastiera a schermo non
#     compare, show_ime_with_hard_keyboard non e' 1.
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

Su <cartella dei prodotti> (<uscita>/target/product/<nome>) avvia quattro volte l'immagine in QEMU
(avvio-qemu.sh, porta adb <porta>, predefinita 5591; SELinux Enforcing, tastiera PS/2 di QEMU sempre
presente) cambiando solo il tipo di chassis nella tabella SMBIOS (-smbios file=, tipo 3):

  chassis 30 (tablet)
    1. /sys/class/dmi/id/chassis_type vale 30 (la VM dichiara davvero un tablet)
    2. vendor.chuwi.tastiera.tablet=1 e vendor.chuwi.tastiera.staccate>=1
    3. fra i dispositivi di ingresso (/proc/bus/input/devices) non c'e' "AT Translated Set 2 keyboard"
    4. Settings.Secure show_ime_with_hard_keyboard non e' 1 (nessun servizio lo accende)
    5. l'app ProvaTastiera (un campo di testo col fuoco, tastiera richiesta) in primo piano:
       Android vede keyboard=1 (nessuna tastiera fisica) e la tastiera a schermo e' mostrata
       (dumpsys input_method, stato di LatinIME: mIsInputViewShown=true; mInputShown di
       InputMethodManagerService non serve: e' vero anche con la tastiera fisica, perche' l'app
       chiede esplicitamente la tastiera)
    6. nessun rifiuto SELinux (avc: denied) che nomini chuwi_tastiera_scelta o la sua proprieta'
  chassis 30 (tablet) con una tastiera USB (-device qemu-xhci -device usb-kbd)
    gli stessi controlli 1-4 e 6 del tablet senza tastiera USB; al 5: Android vede keyboard=2 e la
    tastiera a schermo NON e' mostrata (mIsInputViewShown=false)
  chassis 10 (portatile)
    1. chassis_type vale 10
    2. vendor.chuwi.tastiera.tablet=0 e staccate=0
    3. "AT Translated Set 2 keyboard" c'e'
    4. show_ime_with_hard_keyboard non e' 1
    5. ProvaTastiera: keyboard=2 (tastiera fisica) e la tastiera a schermo NON e' mostrata
  chassis 31 (convertibile): gli stessi controlli del chassis 10 (la tastiera i8042 resta e conta come fisica)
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
    s=$(sh "getprop vendor.chuwi.tastiera.staccate")
    echo "vendor.chuwi.tastiera.tablet=$t staccate=$s"
    sh "logcat -d -s chuwi-tastiera:I" >"$d/servizio.txt" 2>&1 || true
    cat "$d/servizio.txt"
    if [ "$tablet" = 1 ]; then
        [ "$t" = 1 ] || problema "$nome: vendor.chuwi.tastiera.tablet e' '$t', atteso 1"
        { [[ "$s" =~ ^[0-9]+$ ]] && [ "$s" -ge 1 ]; } || problema "$nome: vendor.chuwi.tastiera.staccate e' '$s', atteso almeno 1"
    else
        [ "$t" = 0 ] || problema "$nome: vendor.chuwi.tastiera.tablet e' '$t', atteso 0"
        [ "$s" = 0 ] || problema "$nome: vendor.chuwi.tastiera.staccate e' '$s', atteso 0"
    fi

    echo "-- 3. dispositivi di ingresso"
    sh "cat /proc/bus/input/devices" >"$d/input-devices.txt" 2>&1 || true
    grep '^N: ' "$d/input-devices.txt" || true
    if grep -q 'AT Translated Set 2 keyboard' "$d/input-devices.txt"; then
        [ "$tablet" = 0 ] || problema "$nome: la tastiera i8042 e' ancora fra i dispositivi di ingresso"
    else
        [ "$tablet" = 1 ] || problema "$nome: la tastiera i8042 non c'e' (su un portatile deve esserci)"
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

echo "FINITO OK" >"$STATO"
if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "TASTIERA SCHERMO: SI"
    exit 0
fi
echo "TASTIERA SCHERMO: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri $((${#PROBLEMI[@]} - 1)) problemi})"
exit 1
