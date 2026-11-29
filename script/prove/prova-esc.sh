#!/usr/bin/env bash
# Prova del tasto Esc su una VM gia' avviata (adb sulla porta 5575 del server): in una pagina delle
# Impostazioni Esc (KEYCODE_ESCAPE, 111) deve valere "indietro" quando l'app non lo gestisce, e
# Alt+Esc deve restare HOME. Controlla anche che le mappe dei tasti del dispositivo (generate da quelle
# di AOSP, device/tastiera) siano in /vendor/usr/keychars.
# Ultima riga: "ESC: SI" oppure "ESC: NO (motivo)". Codice d'uscita 0 / 1. Da lanciare sul server.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PORTA=${QEMU_PORTA_ADB:-5575}

usage() {
    cat <<'EOF'
uso: prova-esc.sh [--porta P]
     prova-esc.sh --help

Su una VM gia' avviata (adb 127.0.0.1:<porta>, predefinita 5575):
  1. /vendor/usr/keychars/Generic.kcm e Virtual.kcm esistono e contengono "base: fallback BACK"
     nel blocco "key ESCAPE";
  2. si apre una pagina interna delle Impostazioni (schermo), "input keyevent 111" (Esc) la chiude:
     l'attivita' in primo piano cambia;
  3. "input keycombination ALT_LEFT ESCAPE" (Alt+Esc) porta alla schermata iniziale (HOME).
Registri in /media/CHUWI-ANDROID/log/prova-esc-<data>/.
EOF
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    --porta) [ $# -ge 2 ] || { echo "prova-esc.sh: manca il valore di --porta" >&2; exit 2; }; PORTA=$2 ;;
    "") ;;
    *) echo "prova-esc.sh: argomento sconosciuto: $1" >&2; exit 2 ;;
esac

ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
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

in_primo_piano() { sh "dumpsys activity activities" | sed -n 's/.*topResumedActivity=ActivityRecord{[^ ]* [^ ]* \([^ ]*\) .*/\1/p' | head -n 1; }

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
sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || true
sleep 1
sh "am start -W -a android.settings.SETTINGS" >/dev/null || true
sleep 2
sh "am start -W -a android.settings.DISPLAY_SETTINGS" >/dev/null || true
sleep 2
PRIMA=$(in_primo_piano)
echo "in primo piano prima di Esc: ${PRIMA:-?}"
sh "input keyevent 111" >/dev/null || true
sleep 2
DOPO=$(in_primo_piano)
echo "in primo piano dopo Esc:      ${DOPO:-?}"
if [ -z "$PRIMA" ] || [ "$PRIMA" = "$DOPO" ]; then
    problema "Esc non ha cambiato l'attivita' in primo piano (prima: ${PRIMA:-?}, dopo: ${DOPO:-?})"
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

if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "ESC: SI"
    exit 0
fi
echo "ESC: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri ${#PROBLEMI[@]} problemi})"
exit 1
