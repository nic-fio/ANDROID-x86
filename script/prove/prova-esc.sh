#!/usr/bin/env bash
# Prova del tasto Esc su una VM gia' avviata (adb sulla porta 5575 del server): in una pagina delle
# Impostazioni Esc (KEYCODE_ESCAPE, 111) deve valere "indietro" quando l'app non lo gestisce, Alt+Esc
# deve restare HOME, un Esc che l'app gestisce da se' non deve diventare "indietro", e Esc deve ancora
# chiudere il pannello delle notifiche e quello delle impostazioni rapide. Controlla anche che le mappe
# dei tasti del dispositivo (generate da quelle di AOSP, device/tastiera) siano in /vendor/usr/keychars.
# Serve la patch patch-aosp/tastiera applicata prima della build (la prova ne vede l'effetto).
# Ultima riga: "ESC: SI" oppure "ESC: NO (motivo)". Codice d'uscita 0 / 1. Da lanciare sul server.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${QEMU_PORTA_ADB:-5575}
APK=
# Cartella di uscita della build dove cercare l'APK di ProvaEsc: OUT_DIR (come in AOSP, relativa a
# aosp/ o assoluta; predefinita out) oppure quella ricavata da --prodotti.
USCITA=${OUT_DIR:-out}
case $USCITA in /*) ;; *) USCITA=$LAVORO/aosp/$USCITA ;; esac

usage() {
    cat <<'EOF'
uso: prova-esc.sh [--porta P] [--apk FILE] [--prodotti DIR]
     prova-esc.sh --help

Su una VM gia' avviata (adb 127.0.0.1:<porta>, predefinita 5575):
  1. /vendor/usr/keychars/Generic.kcm e Virtual.kcm esistono e contengono "base: fallback BACK"
     nel blocco "key ESCAPE";
  2. si apre una pagina interna delle Impostazioni (schermo), "input keyevent 111" (Esc) la chiude
     (attesa fino a 10 s; se non cambia nulla si prova lo stesso scenario con "indietro" vero, keyevent 4):
     l'attivita' in primo piano cambia;
  3. "input keycombination ALT_LEFT ESCAPE" (Alt+Esc) porta alla schermata iniziale (HOME);
  4. si installa l'app di prova ProvaEsc (app/prova-esc: gestisce Esc da se', lo consuma, e scrive nel
     registro ESC_CONSUMATO / BACK_RICEVUTO): Esc deve arrivarle e NON diventare "indietro"; come
     controllo il tasto "indietro" vero (keyevent 4) deve invece arrivarle come BACK_RICEVUTO;
  5. Esc chiude il pannello delle notifiche e quello delle impostazioni rapide (la finestra con il
     fuoco torna al launcher), cioe' passa ancora da "indietro".
  --prodotti DIR  cartella dei prodotti della build in prova (<uscita>/target/product/<nome>): l'APK si
               cerca sotto <uscita>/soong (default: OUT_DIR, altrimenti aosp/out)
  --apk FILE   APK di ProvaEsc (predefinito: quello trovato sotto <uscita>/soong, compilato con
               "m ProvaEsc"; senza APK il punto 4 non si puo' fare e la prova da NO). Dopo
               "m ProvaEsc" togliere out/target/product/<nome>/system/app/ProvaEsc (vedi app/prova-esc)
Registri in /media/CHUWI-ANDROID/log/prova-esc-<data>/.
EOF
}

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --porta) [ $# -ge 2 ] || { echo "prova-esc.sh: manca il valore di --porta" >&2; exit 2; }; PORTA=$2; shift 2 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-esc.sh: manca il valore di --prodotti" >&2; exit 2; }; USCITA=$(readlink -f "$2/../../.."); shift 2 ;;
        --apk) [ $# -ge 2 ] || { echo "prova-esc.sh: manca il valore di --apk" >&2; exit 2; }; APK=$2; shift 2 ;;
        *) echo "prova-esc.sh: argomento sconosciuto: $1" >&2; exit 2 ;;
    esac
done

ADB=$USCITA/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "ESC: NO (adb non trovato)"; exit 1; }
SERIALE=127.0.0.1:$PORTA
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
D=$LOG/prova-esc-$(date +%F-%H%M%S)
mkdir -p "$D"
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

if [ "$(sh getprop sys.boot_completed 2>/dev/null || true)" != 1 ]; then
    echo "ESC: NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi

# da root: con SELinux in enforcing la shell di adb non puo' leggere i file di /vendor (neverallow di AOSP)
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
echo "SELinux: $(sh getenforce 2>/dev/null || echo ?)"

in_primo_piano() { sh "dumpsys activity activities" | sed -n 's/.*topResumedActivity=ActivityRecord{[^ ]* [^ ]* \([^ ]*\) .*/\1/p' | head -n 1; }
fuoco() { sh "dumpsys window" | sed -n 's/.*mCurrentFocus=Window{[^ ]* [^ ]* \([^ }]*\).*/\1/p' | head -n 1; }

echo "== 1. Mappe dei tasti del dispositivo"
for k in Generic Virtual; do
    sh "cat /vendor/usr/keychars/$k.kcm" >"$D/$k.kcm" 2>&1 || true
    if awk '/^key ESCAPE \{/{d=1} d&&/base:/&&/fallback BACK/{ok=1} /^\}/{d=0} END{exit !ok}' "$D/$k.kcm"; then
        echo "$k.kcm: key ESCAPE base: fallback BACK"
    else
        problema "/vendor/usr/keychars/$k.kcm manca o non ha 'base: fallback BACK' in key ESCAPE"
    fi
done

echo "== 2. Esc torna indietro"
# Dal binario 4-E la VM di prova (tastiera e mouse PS/2 di QEMU) parte con le finestre automatiche. In una
# scrivania freeform la pagina DisplaySettings e' radice di un task proprio e "indietro" sulla radice di un
# task della scrivania e' intercettato da WMShell (RootTaskDesksOrganizer.onBackOnTaskRoot,
# flag enable_back_navigation_desktop_app_no_minimize): per le app con indietro predittivo non fa nulla. Vale
# per Esc come per il tasto vero, non e' un difetto di Esc. Quindi le Impostazioni si aprono a tutto schermo
# (am start --windowingMode 1), dove "indietro" ha un effetto visibile in qualunque modo del display; stato
# pulito (force-stop), attesa fino a 10 s, e se non cambia nulla il controllo con il tasto "indietro" vero.
modo_display() {
    A shell "dumpsys activity service SystemUIService dump WMShell" 2>/dev/null | tr -d '\r' \
        | sed -n 's/.*Display#0 isDesktopFirst=\(true\|false\).*/\1/p' | head -n 1
}
# attendi_cambio <attivita'> <secondi>: 0 se l'attivita' in primo piano diventa un'altra
attendi_cambio() {
    local prima=$1 t=$2 i
    for ((i = 0; i < t; i++)); do
        [ "$(in_primo_piano)" != "$prima" ] && return 0
        sleep 1
    done
    return 1
}
apri_pagina_di_prova() {
    sh "input keyevent KEYCODE_HOME; am force-stop com.android.settings" >/dev/null || true
    sleep 1
    sh "am start -W --windowingMode 1 -a android.settings.SETTINGS" >/dev/null || true
    sleep 2
    sh "am start -W --windowingMode 1 -a android.settings.DISPLAY_SETTINGS" >/dev/null || true
    sleep 2
}
sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
echo "display in modo finestre (desktop-first): $(modo_display)"
apri_pagina_di_prova
PRIMA=$(in_primo_piano)
echo "in primo piano prima di Esc: ${PRIMA:-?}"
sh "dumpsys activity activities" >"$D/esc-prima-attivita.txt" 2>&1 || true
sh "dumpsys window" >"$D/esc-prima-finestre.txt" 2>&1 || true
sh "logcat -c" >/dev/null || true
sh "input keyevent 111" >/dev/null || true
attendi_cambio "$PRIMA" 10 || true
DOPO=$(in_primo_piano)
echo "in primo piano dopo Esc:      ${DOPO:-?}"
if [ -z "$PRIMA" ] || [ "$PRIMA" = "$DOPO" ]; then
    sh "dumpsys activity activities" >"$D/esc-dopo-attivita.txt" 2>&1 || true
    sh "dumpsys window" >"$D/esc-dopo-finestre.txt" 2>&1 || true
    sh "logcat -d" >"$D/esc-logcat.txt" 2>&1 || true
    A exec-out screencap -p >"$D/esc-dopo.png" 2>/dev/null || true
    # controllo: nello stesso scenario il tasto "indietro" vero cambia l'attivita'?
    apri_pagina_di_prova
    PRIMA_B=$(in_primo_piano)
    sh "input keyevent 4" >/dev/null || true
    attendi_cambio "$PRIMA_B" 10 || true
    DOPO_B=$(in_primo_piano)
    echo "controllo con il tasto indietro vero: prima ${PRIMA_B:-?}, dopo ${DOPO_B:-?}"
    if [ -n "$PRIMA_B" ] && [ "$PRIMA_B" != "$DOPO_B" ]; then
        problema "Esc non ha cambiato l'attivita' in primo piano mentre il tasto indietro vero si (prima: ${PRIMA:-?}, dopo: ${DOPO:-?})"
    else
        problema "Esc non ha cambiato l'attivita' in primo piano, ma nemmeno il tasto indietro vero: prova non valida in questo scenario (prima: ${PRIMA:-?}, dopo: ${DOPO:-?}; tracce in esc-*.txt)"
    fi
fi
case "$PRIMA" in *Settings* | *settings*) ;; *) problema "la pagina di prova non era delle Impostazioni (${PRIMA:-?})" ;; esac

echo "== 3. Alt+Esc resta HOME"
sh "am start -W -a android.settings.DISPLAY_SETTINGS" >/dev/null || true
sleep 2
sh "input keycombination ALT_LEFT ESCAPE" >/dev/null || true
sleep 2
HOME_ATT=$(in_primo_piano)
echo "in primo piano dopo Alt+Esc: ${HOME_ATT:-?}"
case "$HOME_ATT" in *launcher* | *Launcher*) ;; *) problema "Alt+Esc non ha portato alla schermata iniziale (${HOME_ATT:-?})" ;; esac

echo "== 4. Un'app che gestisce Esc: Esc non diventa indietro"
if [ -z "$APK" ]; then
    APK=$(find "$USCITA/soong/.intermediates" -name ProvaEsc.apk -path '*prova-esc*' 2>/dev/null | head -n 1)
fi
if [ -z "$APK" ] || [ ! -f "$APK" ]; then
    problema "APK di ProvaEsc non trovato (compilarlo con: m ProvaEsc, oppure --apk FILE)"
elif ! { A uninstall org.chuwiandroid.provaesc >/dev/null 2>&1; A install -r "$APK" >"$D/install.txt" 2>&1; }; then
    problema "installazione di ProvaEsc non riuscita ($(tail -n 1 "$D/install.txt"))"
else
    sh "input keyevent KEYCODE_HOME" >/dev/null || true
    sleep 1
    sh "logcat -c" >/dev/null || true
    sh "am start -W -n org.chuwiandroid.provaesc/.ProvaEscActivity" >/dev/null || true
    sleep 3
    APP=$(in_primo_piano)
    echo "in primo piano: ${APP:-?}"
    case "$APP" in *provaesc*) ;; *) problema "ProvaEsc non e' in primo piano (${APP:-?})" ;; esac
    sh "input keyevent 111" >/dev/null || true
    sleep 2
    sh "logcat -d -s ProvaEsc:I" >"$D/provaesc-esc.txt" 2>&1 || true
    APP2=$(in_primo_piano)
    if grep -q ESC_CONSUMATO "$D/provaesc-esc.txt"; then
        echo "l'app ha ricevuto Esc (ESC_CONSUMATO)"
    else
        problema "l'app di prova non ha ricevuto Esc"
    fi
    if grep -q BACK_RICEVUTO "$D/provaesc-esc.txt"; then
        problema "Esc gestito dall'app e' diventato anche 'indietro' (BACK_RICEVUTO dopo Esc)"
    else
        echo "nessun 'indietro' dopo Esc (BACK_RICEVUTO assente)"
    fi
    case "$APP2" in *provaesc*) ;; *) problema "dopo Esc l'app di prova non e' piu' in primo piano (${APP2:-?})" ;; esac
    # controllo: il canale di "indietro" funziona davvero con questa app (altrimenti la prova non dimostra nulla)
    sh "logcat -c" >/dev/null || true
    sh "input keyevent 4" >/dev/null || true
    sleep 2
    sh "logcat -d -s ProvaEsc:I" >"$D/provaesc-back.txt" 2>&1 || true
    if grep -q BACK_RICEVUTO "$D/provaesc-back.txt"; then
        echo "controllo: il tasto indietro vero arriva come BACK_RICEVUTO"
    else
        problema "controllo fallito: l'app non ha ricevuto nemmeno il tasto indietro vero (prova non valida)"
    fi
    A uninstall org.chuwiandroid.provaesc >/dev/null 2>&1 || true
fi

echo "== 5. Esc chiude ancora il pannello delle notifiche e le impostazioni rapide"
sh "input keyevent KEYCODE_HOME" >/dev/null || true
sleep 1
for pannello in expand-notifications expand-settings; do
    sh "cmd statusbar $pannello" >/dev/null || true
    sleep 3
    F1=$(fuoco)
    sh "input keyevent 111" >/dev/null || true
    sleep 2
    F2=$(fuoco)
    echo "$pannello: fuoco prima di Esc: ${F1:-?}; dopo: ${F2:-?}"
    case "$F1" in *NotificationShade*) ;; *) problema "$pannello: il pannello non si e' aperto (fuoco: ${F1:-?})" ;; esac
    case "$F2" in *NotificationShade*) problema "$pannello: Esc non ha chiuso il pannello" ;; esac
    sh "cmd statusbar collapse" >/dev/null || true
    sleep 1
done

if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "ESC: SI"
    exit 0
fi
echo "ESC: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri ${#PROBLEMI[@]} problemi})"
exit 1
