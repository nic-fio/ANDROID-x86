#!/usr/bin/env bash
# Prova del browser (Firefox ufficiale; con --browser anche Chromium o altri) e del WebView di sistema (app/browser) in QEMU. Da lanciare sul server come utente
# nicfio, su una VM gia' avviata (adb sulla porta indicata) oppure con --avvia che la accende (e la
# spegne alla fine, salvo --tieni). Controlla: pacchetti nell'immagine, WebView attivo per il sistema,
# browser aperto su una pagina servita dal server, app di prova con WebView, nessun crash, 0 avc denied
# del browser e del WebView. Ultima riga: "BROWSER: SI" oppure "BROWSER: NO (motivo)". Uscita 0 / 1 / 2.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
PORTA=${QEMU_PORTA_ADB:-5575}
PKG_BROWSER=org.mozilla.firefox
PKG_WEBVIEW=com.android.webview
PKG_PROVA=org.chuwiandroid.provawebview
APK=
PRODOTTI=
AVVIA=0
TIENI=0
ESTERNA=${PROVA_PAGINA_ESTERNA:-https://example.org/}
USCITA=${OUT_DIR:-out}
case $USCITA in /*) ;; *) USCITA=$LAVORO/aosp/$USCITA ;; esac

usage() {
    cat <<'EOT'
uso: prova-browser.sh [--avvia <cartella dei prodotti>] [--porta P] [--apk FILE] [--tieni]
                      [--pagina-esterna URL | --senza-esterna] [--browser PACCHETTO]
     prova-browser.sh --help

Su una VM Android nostra gia' avviata (adb 127.0.0.1:<porta>; predefinita QEMU_PORTA_ADB o 5575) oppure,
con --avvia, accesa da questo script con script/prove/avvio-qemu.sh (porta predefinita 5595 in quel
caso, per non toccare le VM altrui; spenta alla fine, salvo --tieni):
  1. pacchetti: org.mozilla.firefox (o il --browser dato) e com.android.webview installati; il WebView e' quello nostro
     (percorso ChuwiWebView, non il "webview" di AOSP) e le versioni sono quella di app/browser/VERSIONE;
     il browser sta in /product/app e ha la versione di app/browser/VERSIONE-FIREFOX (Chromium: VERSIONE);
  2. "dumpsys webviewupdate": il pacchetto attivo e' com.android.webview, della nostra versione, e
     nessun errore di validita';
  3. browser: si apre (am start VIEW) su una pagina servita dal server (python http.server su un
     porta libera, la VM la raggiunge come 10.0.2.2); Firefox: la pagina risulta aperta quando il server
     riceve la richiesta e il browser e' in primo piano (Firefox non ha DevTools su socket come Chromium;
     JavaScript e H.264+AAC si provano con ProvaWebView, punto 5; le maschere del primo avvio si chiudono toccando i
     pulsanti noti in inglese e italiano, ACCESS_LOCAL_NETWORK deve essere gia' concesso di serie
     (default-permissions-firefox.xml) e il ruolo BROWSER deve essere di Firefox); Chromium (--browser
     org.chromium.chrome.stable, da installare a mano): si legge la scheda via DevTools
     (chrome_devtools_remote), titolo e H.264+AAC; schermata salvata.
     Se la rete della VM non arriva al server: con Firefox la prova da' NO (pagina non verificabile), con Chromium
     ripiega su un indirizzo data: (e lo scrive);
  4. pagina esterna (rete della VM, predefinita https://example.org/, --pagina-esterna URL): solo
     informativa, non cambia l'esito; --senza-esterna la salta;
  5. app di prova ProvaWebView (app/browser/prova, "m ProvaWebView"): mostra una pagina interna e quella
     del server in un WebView; il registro (tag ProvaWebView) dice pacchetto, titolo, JavaScript, H.264;
  6. nessun crash (FATAL EXCEPTION, Fatal signal, ANR) di browser e WebView e 0 "avc: denied" che li
     riguardano (logcat e dmesg).
  --avvia DIR   accende la VM da DIR (out/target/product/<nome>, meglio una copia: lavoro/4-A/prodotti)
  --porta P     porta adb locale della VM
  --apk FILE    APK di ProvaWebView (predefinito: cercato sotto <uscita>/soong, OUT_DIR o aosp/out)
  --tieni       con --avvia, lascia la VM accesa alla fine
  --browser P   pacchetto del browser da provare (predefinito org.mozilla.firefox)
Prima della prova si copia l'APK di prova. Solo con Chromium si usa /data/local/tmp/chrome-command-line (build
debug: --disable-fre --no-first-run) per saltare la maschera di primo avvio; si toglie alla fine. Con Firefox le
maschere del primo avvio (benvenuto, notifiche, rete locale) si chiudono toccando i pulsanti (uiautomator).
Gli avc denied noti e innocui di Firefox (untrusted_app: sysfs_chuwi_dmi "id", proc_version, netlink_route) non
fanno fallire la prova: restano in avc-browser-noti.txt.
Registri e schermate in /media/CHUWI-ANDROID/log/prova-browser-<data>/.
EOT
}

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --avvia) [ $# -ge 2 ] || { echo "prova-browser.sh: manca il valore di --avvia" >&2; exit 2; }; AVVIA=1; PRODOTTI=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || { echo "prova-browser.sh: manca il valore di --porta" >&2; exit 2; }; PORTA=$2; shift 2 ;;
        --apk) [ $# -ge 2 ] || { echo "prova-browser.sh: manca il valore di --apk" >&2; exit 2; }; APK=$2; shift 2 ;;
        --tieni) TIENI=1; shift ;;
        --browser) [ $# -ge 2 ] || { echo "prova-browser.sh: manca il valore di --browser" >&2; exit 2; }; PKG_BROWSER=$2; shift 2 ;;
        --pagina-esterna) [ $# -ge 2 ] || { echo "prova-browser.sh: manca il valore di --pagina-esterna" >&2; exit 2; }; ESTERNA=$2; shift 2 ;;
        --senza-esterna) ESTERNA=; shift ;;
        *) echo "prova-browser.sh: argomento sconosciuto: $1 (provare --help)" >&2; exit 2 ;;
    esac
done

D=$LOG/prova-browser-$(date +%F-%H%M%S)
mkdir -p "$D"
exec > >(tee -a "$D/prova.log") 2>&1
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }

if [ "$AVVIA" = 1 ]; then
    [ -d "$PRODOTTI" ] || { echo "BROWSER: NO (cartella dei prodotti non trovata: $PRODOTTI)"; exit 1; }
    case $PORTA in 5575) [ -n "${QEMU_PORTA_ADB:-}" ] || PORTA=5595 ;; esac
    if ss -ltn 2>/dev/null | awk '{print $4}' | grep -q ":$PORTA\$"; then
        echo "BROWSER: NO (la porta $PORTA e' gia' occupata: un'altra VM? usare --porta)"
        exit 1
    fi
    USCITA=$(readlink -f "$PRODOTTI/../../..")
fi

ADB=$USCITA/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "BROWSER: NO (adb non trovato)"; exit 1; }
SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }

SERVER_PID=
fine() {
    local rc=$?
    set +e
    [ -z "$SERVER_PID" ] || kill "$SERVER_PID" 2>/dev/null
    if [ -n "${SERIALE:-}" ] && [ "${VM_VIVA:-0}" = 1 ]; then
        sh "rm -f /data/local/tmp/chrome-command-line /data/local/tmp/webview-command-line; am force-stop $PKG_BROWSER; am force-stop $PKG_PROVA" >/dev/null 2>&1
        A uninstall "$PKG_PROVA" >/dev/null 2>&1
        [ -z "${PORTA_DEVTOOLS:-}" ] || A forward --remove "tcp:$PORTA_DEVTOOLS" >/dev/null 2>&1
    fi
    if [ "$AVVIA" = 1 ] && [ "$TIENI" = 0 ] && [ "${VM_AVVIATA:-0}" = 1 ]; then
        QEMU_PORTA_ADB=$PORTA "$AQUI/../../script/prove/avvio-qemu.sh" --ferma >/dev/null 2>&1
    fi
    if [ "$rc" -ne 0 ] && [ -z "${ESITO_DATO:-}" ]; then echo "BROWSER: NO (errore imprevisto, riga $RIGA)"; fi
}
RIGA=0
trap 'RIGA=$LINENO' ERR
trap fine EXIT

AVVIO=$AQUI/../../script/prove/avvio-qemu.sh
[ -x "$AVVIO" ] || AVVIO=$LAVORO/script/prove/avvio-qemu.sh
if [ "$AVVIA" = 1 ]; then
    echo "== 0. Avvio della VM in QEMU (porta adb $PORTA)"
    VM_AVVIATA=1
    if ! QEMU_PORTA_ADB=$PORTA "$AVVIO" "$PRODOTTI" 400 >"$D/avvio.txt" 2>&1; then
        tail -n 5 "$D/avvio.txt"
        ESITO_DATO=1
        echo "BROWSER: NO (la VM non e' partita: $(tail -n 1 "$D/avvio.txt"))"
        exit 1
    fi
    echo "$(tail -n 1 "$D/avvio.txt")"
fi
VM_VIVA=1
if [ "$(sh getprop sys.boot_completed 2>/dev/null || true)" != 1 ]; then
    ESITO_DATO=1
    echo "BROWSER: NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
echo "SELinux: $(sh getenforce 2>/dev/null || echo ?)"
VERSIONE_ATTESA=$(cat "$AQUI/VERSIONE" 2>/dev/null || echo "")
case $PKG_BROWSER in
    org.chromium.*) CHROMIUM=1; VERSIONE_BROWSER=$VERSIONE_ATTESA ;;
    *) CHROMIUM=0; VERSIONE_BROWSER=$(cat "$AQUI/VERSIONE-FIREFOX" 2>/dev/null || echo "") ;;
esac

# tocca_testo <espressione>: se sullo schermo c'e' un elemento con quel testo (uiautomator dump) lo tocca
tocca_testo() {
    sh "uiautomator dump /sdcard/ui-prova.xml" >/dev/null 2>&1 || return 1
    local xy
    xy=$(sh "cat /sdcard/ui-prova.xml" | python3 -I -c '
import re, sys
rx = re.compile(sys.argv[1], re.I)
for m in re.finditer(r"<node [^>]*>", sys.stdin.read()):
    n = m.group(0)
    t = re.search(r" text=\"([^\"]*)\"", n)
    b = re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", n)
    if t and b and rx.fullmatch(t.group(1).replace("&apos;", "\u0027")):
        x1, y1, x2, y2 = map(int, b.groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break' "$1") || return 1
    [ -n "$xy" ] || return 1
    echo "tocco '$1' in $xy"
    sh "input tap $xy" >/dev/null 2>&1
}

schermata() { A exec-out screencap -p >"$D/$1.png" 2>/dev/null || true; echo "schermata: $D/$1.png"; }
in_primo_piano() { sh "dumpsys activity activities" | sed -n 's/.*topResumedActivity=ActivityRecord{[^ ]* [^ ]* \([^ ]*\) .*/\1/p' | head -n 1; }

sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME" >/dev/null || true
sh "logcat -b all -c; dmesg -C" >/dev/null 2>&1 || true

echo "== 1. Pacchetti"
sh "pm list packages -f" >"$D/pacchetti.txt" 2>&1 || true
for p in "$PKG_BROWSER" "$PKG_WEBVIEW"; do
    riga=$(grep -E "package:.*=$p\$" "$D/pacchetti.txt" || true)
    echo "${riga:-$p: ASSENTE}"
    [ -n "$riga" ] || problema "pacchetto $p non installato"
done
grep -E "=$PKG_BROWSER\$" "$D/pacchetti.txt" | grep -q "^package:/product/app/" || problema "il browser non e' in /product/app (app di sistema)"
grep -E "=$PKG_WEBVIEW\$" "$D/pacchetti.txt" | grep -q "ChuwiWebView" || problema "il WebView installato non e' il nostro (ChuwiWebView): c'e' ancora quello di AOSP?"
for p in "$PKG_BROWSER" "$PKG_WEBVIEW"; do
    ver=$(sh "dumpsys package $p" | sed -n 's/.*versionName=//p' | head -n 1)
    echo "$p versionName=$ver"
    attesa=$VERSIONE_ATTESA
    [ "$p" != "$PKG_BROWSER" ] || attesa=$VERSIONE_BROWSER
    [ -z "$attesa" ] || [ "$ver" = "$attesa" ] || problema "$p ha versione '$ver', attesa '$attesa'"
done
sh "pm list packages" | grep -E "webview|chromium|mozilla" | sed 's/^/pacchetto: /' || true

echo "== 2. WebView attivo per il sistema (dumpsys webviewupdate)"
sh "dumpsys webviewupdate" >"$D/webviewupdate.txt" 2>&1 || true
sed 's/^/   | /' "$D/webviewupdate.txt" | head -n 25
if grep -q "Current WebView package (name, version): ($PKG_WEBVIEW, $VERSIONE_ATTESA)" "$D/webviewupdate.txt"; then
    echo "WebView attivo: $PKG_WEBVIEW $VERSIONE_ATTESA"
else
    problema "dumpsys webviewupdate non indica $PKG_WEBVIEW $VERSIONE_ATTESA come WebView attivo"
fi
grep -q "Valid" "$D/webviewupdate.txt" && grep -E "Valid|Invalid|VALIDITY" "$D/webviewupdate.txt" | grep -qi -E "invalid|incorrect|no_library|not_installed" && problema "il WebView risulta non valido in dumpsys webviewupdate"

echo "== 2b. Ruolo di browser predefinito (android.app.role.BROWSER)"
sh "cmd role get-role-holders android.app.role.BROWSER" >"$D/ruolo-browser.txt" 2>&1 || true
TITOLARE=$(tr -d '[:space:]' <"$D/ruolo-browser.txt")
echo "titolare del ruolo BROWSER: ${TITOLARE:-<nessuno>}"
case $TITOLARE in *"$PKG_BROWSER"*) ;; *) problema "il ruolo android.app.role.BROWSER non e' di $PKG_BROWSER (titolare: ${TITOLARE:-nessuno})" ;; esac

echo "== 3. Il browser su una pagina servita dal server"
PORTA_WEB=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
mkdir -p "$D/web"
cp "$AQUI/prova/pagina.html" "$D/web/pagina.html"
cp "$AQUI/prova/pagina.html" "$D/web/sonda.html" # per la sonda con nc: la richiesta del browser va a /pagina.html, la sonda no
( cd "$D/web" && exec python3 -I -m http.server "$PORTA_WEB" --bind 127.0.0.1 >"$D/web.log" 2>&1 ) &
SERVER_PID=$!
sleep 1
URL=http://10.0.2.2:$PORTA_WEB/pagina.html
RETE=no
# raggiungibilita' vera: si chiede la pagina con nc, che e' in /system/bin (toybox)
if sh "(echo 'GET /sonda.html HTTP/1.0'; echo) | nc -w 5 10.0.2.2 $PORTA_WEB" | grep -q "Prova browser"; then RETE=si; fi
echo "la VM raggiunge il server come 10.0.2.2:$PORTA_WEB: $RETE"
if [ "$RETE" != si ] && [ "$CHROMIUM" = 0 ]; then
    problema "pagina non verificabile: la VM non raggiunge il server (10.0.2.2:$PORTA_WEB)"
elif [ "$RETE" != si ]; then
    URL='data:text/html;charset=utf-8,<html><head><title>PROVA-BROWSER-OK</title></head><body><h1>Prova browser (data:)</h1></body></html>'
    echo "AVVISO: rete della VM non utilizzabile verso il server: si usa un indirizzo data:"
fi
if [ "$CHROMIUM" = 0 ]; then
    # permesso di rete locale (Android 17, gruppo "dispositivi vicini", serve per 10.0.2.2 e per ogni indirizzo
    # privato): deve essere gia' concesso di serie, prima di aprire la pagina (default-permissions-firefox.xml)
    PERM_RETE=$(sh "dumpsys package $PKG_BROWSER" | grep 'android.permission.ACCESS_LOCAL_NETWORK: ' | head -n 1 | sed 's/^ *//')
    echo "permesso: ${PERM_RETE:-<assente>}"
    case $PERM_RETE in *granted=true*) ;; *) problema "ACCESS_LOCAL_NETWORK non e' concesso di serie a $PKG_BROWSER (${PERM_RETE:-assente})" ;; esac
fi
if [ "$CHROMIUM" = 1 ]; then
    sh "printf '%s\n' '_ --disable-fre --no-first-run --no-default-browser-check' >/data/local/tmp/chrome-command-line; chmod 644 /data/local/tmp/chrome-command-line; am force-stop $PKG_BROWSER" >/dev/null || true
else
    sh "am force-stop $PKG_BROWSER" >/dev/null || true
fi
sh "logcat -b all -c" >/dev/null 2>&1 || true
sh "am start -W -a android.intent.action.VIEW -d '$URL' -p $PKG_BROWSER" >"$D/am-start.txt" 2>&1 || true
head -n 8 "$D/am-start.txt" | sed 's/^/   | /'
sleep 8
# finestre del primo avvio: avviso sulle notifiche (si rifiuta) e permesso "dispositivi vicini"
# (rete locale, ACCESS_LOCAL_NETWORK di Android 17: serve per aprire 10.0.2.2, che e' un indirizzo privato; si concede).
# Firefox in piu' ha la schermata di benvenuto ("Start browsing" / "Not now", il testo esatto cambia da una
# versione all'altra: se non si chiude da sola la prova lo dice e la schermata resta in $D)
# Pulsanti noti, in inglese e in italiano (la lingua predefinita dell'immagine sara' en_US): benvenuto
# ("Continue" / "Continua", "Get started" / "Inizia"), onboarding ("Not now" / "Non ora", "Skip" / "Salta",
# "Maybe later"), notifiche ("No thanks" / "No, grazie"), rete locale ("Allow" / "Consenti").
# Firefox: al massimo 6 passi, ci si ferma quando non c'e' piu' un pulsante noto; poi si riapre l'URL.
if [ "$CHROMIUM" = 1 ]; then
    for _ in 1 2 3 4 5; do
        tocca_testo "No thanks" || tocca_testo "Allow" || tocca_testo "Continue" || break
        sleep 3
    done
else
    RE_ONBOARDING='Continue|Continua|Get started|Inizia|Start browsing|Inizia a navigare|Not now|Non ora|Skip|Salta|Maybe later|Forse dopo|No thanks|No,? grazie|Done|Fine|Ok|OK'
    PASSI_ONBOARDING=0
    for _ in 1 2 3 4 5 6; do
        tocca_testo "$RE_ONBOARDING" || break
        PASSI_ONBOARDING=$((PASSI_ONBOARDING + 1))
        sleep 4
    done
    echo "pulsanti dell'onboarding toccati: $PASSI_ONBOARDING"
    schermata browser-dopo-onboarding
fi
# con il permesso concesso si riapre la pagina da capo (la prima richiesta e' fallita con
# ERR_LOCAL_NETWORK_PERMISSION_MISSING; riaprirla sopra le finestre dava una schermata nera)
sh "am force-stop $PKG_BROWSER; am start -a android.intent.action.VIEW -d '$URL' -p $PKG_BROWSER" >/dev/null 2>&1 || true
sleep 12
if [ "$CHROMIUM" = 0 ]; then
    # Firefox: aprendo l'URL (rete locale, 10.0.2.2) compare la richiesta di permesso di Android ("Consentire a
    # Firefox di trovare i dispositivi vicini..."): si concede; se la pagina non e' ancora arrivata si riapre l'URL
    for _ in 1 2 3; do
        tocca_testo "Allow|Consenti|While using the app|Mentre l.app e. in uso" || break
        sleep 5
    done
    # Firefox in QEMU e' lento a partire con la rete: si aspetta fino a ~100 s la richiesta al server, concedendo
    # i permessi che compaiono; dopo ~50 s senza richiesta si riapre l'URL da capo (una pagina fallita per il
    # permesso mancante non si ricarica con un nuovo VIEW)
    for i in $(seq 1 20); do
        grep -q 'GET /pagina.html' "$D/web.log" 2>/dev/null && break
        tocca_testo "Allow|Consenti|While using the app|Mentre l.app e. in uso" || true
        [ "$i" -ne 10 ] || sh "am force-stop $PKG_BROWSER; am start -a android.intent.action.VIEW -d '$URL' -p $PKG_BROWSER" >/dev/null 2>&1 || true
        sleep 5
    done
    sleep 3
fi
IN_PRIMO=$(in_primo_piano)
echo "in primo piano: ${IN_PRIMO:-?}"
case "$IN_PRIMO" in *"$PKG_BROWSER"*) ;; *chromium* | *chrome*) [ "$CHROMIUM" = 1 ] || problema "in primo piano c'e' Chromium e non $PKG_BROWSER (${IN_PRIMO:-?})" ;; *) problema "il browser non e' in primo piano (${IN_PRIMO:-?})" ;; esac
if [ "$CHROMIUM" = 1 ]; then
    PORTA_DEVTOOLS=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
    A forward "tcp:$PORTA_DEVTOOLS" localabstract:chrome_devtools_remote >/dev/null 2>&1 || true
    TITOLO=
    for _ in 1 2 3 4 5 6; do
        curl -s --max-time 5 "http://127.0.0.1:$PORTA_DEVTOOLS/json" >"$D/devtools.json" 2>/dev/null || true
        TITOLO=$(python3 -I -c '
import json,sys
try:
    for t in json.load(open(sys.argv[1])):
        if t.get("type") == "page" and ("PROVA-BROWSER" in t.get("title","") or "10.0.2.2" in t.get("url","")):
            print(t.get("title","")); break
except Exception:
    pass' "$D/devtools.json")
        [ -z "$TITOLO" ] || break
        sleep 5
    done
    echo "titolo della scheda (DevTools): ${TITOLO:-<non letto>}"
    if [ -z "$TITOLO" ]; then
        problema "la pagina non risulta aperta nel browser (DevTools: nessuna scheda con la pagina di prova; vedere $D/devtools.json e la schermata)"
    else
        case "$TITOLO" in PROVA-BROWSER-OK*) echo "pagina caricata e JavaScript eseguito" ;; *) problema "titolo inatteso: $TITOLO" ;; esac
        case "$TITOLO" in *probably* | *maybe*) echo "H.264+AAC riproducibili nel browser: ${TITOLO#PROVA-BROWSER-OK }" ;; *) [ "$RETE" != si ] || problema "il browser non dichiara H.264+AAC riproducibili (titolo: $TITOLO)" ;; esac
    fi
    A forward --remove "tcp:$PORTA_DEVTOOLS" >/dev/null 2>&1 || true
elif [ "$RETE" = si ]; then
    # niente DevTools: la pagina e' arrivata se il server ha ricevuto la richiesta di quel browser
    if grep -q 'GET /pagina.html' "$D/web.log" 2>/dev/null; then
        echo "pagina richiesta dal browser al server (web.log): caricata"
    else
        problema "il server non ha ricevuto la richiesta della pagina da $PKG_BROWSER (vedere web.log e la schermata)"
    fi
else
    echo "AVVISO: rete della VM non utilizzabile verso il server: apertura della pagina data: non verificabile senza DevTools"
fi
schermata browser-pagina

if [ -n "$ESTERNA" ]; then
    echo "== 4. Pagina esterna (informativa): $ESTERNA"
    if sh "ping -c 1 -W 3 1.1.1.1" >/dev/null 2>&1; then
        sh "am start -W -a android.intent.action.VIEW -d '$ESTERNA' -p $PKG_BROWSER" >/dev/null 2>&1 || true
        sleep 15
        schermata browser-esterna
        if [ "$CHROMIUM" = 1 ]; then
            PORTA_DEVTOOLS=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
            A forward "tcp:$PORTA_DEVTOOLS" localabstract:chrome_devtools_remote >/dev/null 2>&1 || true
            curl -s --max-time 5 "http://127.0.0.1:$PORTA_DEVTOOLS/json" >"$D/devtools-esterna.json" 2>/dev/null || true
            A forward --remove "tcp:$PORTA_DEVTOOLS" >/dev/null 2>&1 || true
            grep -o '"title": *"[^"]*"' "$D/devtools-esterna.json" | head -n 3 | sed 's/^/   | /' || true
        fi
        echo "pagina esterna: tentata (vedere la schermata)"
    else
        echo "pagina esterna: la rete della VM non raggiunge internet (ping 1.1.1.1 senza risposta): non provata"
    fi
fi

echo "== 5. App di prova con WebView (ProvaWebView)"
if [ -z "$APK" ]; then
    APK=$(find "$USCITA/soong/.intermediates" -name ProvaWebView.apk -path '*browser/prova*' 2>/dev/null | head -n 1)
fi
if [ -z "$APK" ] || [ ! -f "$APK" ]; then
    problema "APK di ProvaWebView non trovato (compilarlo con: m ProvaWebView, oppure --apk FILE)"
elif ! { A uninstall "$PKG_PROVA" >/dev/null 2>&1; A install -r "$APK" >"$D/install.txt" 2>&1; }; then
    problema "installazione di ProvaWebView non riuscita ($(tail -n 1 "$D/install.txt"))"
else
    for caso in interna esterna; do
        sh "input keyevent KEYCODE_HOME" >/dev/null || true
        sh "logcat -b all -c" >/dev/null 2>&1 || true
        if [ "$caso" = interna ]; then
            sh "am start -W -n $PKG_PROVA/.ProvaWebViewActivity" >/dev/null 2>&1 || true
        else
            sh "am start -W -n $PKG_PROVA/.ProvaWebViewActivity -d '$URL'" >/dev/null 2>&1 || true
        fi
        sleep 10
        sh "logcat -d -s ProvaWebView:I" >"$D/provawebview-$caso.txt" 2>&1 || true
        schermata "provawebview-$caso"
        sed 's/^/   | /' "$D/provawebview-$caso.txt" | grep -v "^   | -----" || true
        APP=$(in_primo_piano)
        case "$APP" in *provawebview*) ;; *) problema "ProvaWebView ($caso) non e' in primo piano (${APP:-?})" ;; esac
        grep -q "PACCHETTO=$PKG_WEBVIEW VERSIONE=${VERSIONE_ATTESA}" "$D/provawebview-$caso.txt" || problema "ProvaWebView ($caso): WebView in uso diverso da $PKG_WEBVIEW $VERSIONE_ATTESA"
        grep -q "PAGINA_FINITA" "$D/provawebview-$caso.txt" || problema "ProvaWebView ($caso): la pagina non e' stata caricata"
        if [ "$caso" = interna ] || [ "$RETE" = si ]; then
            grep -q "TITOLO=" "$D/provawebview-$caso.txt" || problema "ProvaWebView ($caso): nessun titolo"
        fi
        grep -q 'JS="' "$D/provawebview-$caso.txt" || problema "ProvaWebView ($caso): JavaScript non eseguito"
        grep -q 'VIDEO_H264="\(probably\|maybe\)"' "$D/provawebview-$caso.txt" || problema "ProvaWebView ($caso): il WebView non dichiara H.264+AAC riproducibili"
    done
fi

echo "== 6. Crash e avc denied"
sh "logcat -b all -d" >"$D/logcat-completo.txt" 2>&1 || true
sh "dmesg" >"$D/dmesg.txt" 2>&1 || true
RE_BW='chromium|chrome|webview|sandboxed_process|privileged_process|isolated_app|provawebview|org\.chromium|mozilla|firefox|GeckoMain'
# rifiuti noti e innocui di Firefox come app utente (untrusted_app), gia' visti sull'Hi10 Max con amici-8
RE_NOTI='sysfs_chuwi_dmi|tcontext=u:object_r:proc_version:|tclass=netlink_route_socket'
grep -E "FATAL EXCEPTION|Fatal signal|ANR in|has died|Force finishing" "$D/logcat-completo.txt" | grep -i -E "$RE_BW" >"$D/crash.txt" || true
echo "crash di browser/WebView: $(wc -l <"$D/crash.txt")"
[ ! -s "$D/crash.txt" ] || { head -n 5 "$D/crash.txt" | sed 's/^/   | /'; problema "ci sono crash o chiusure di browser/WebView (vedere $D/crash.txt)"; }
{ grep "avc: *denied" "$D/logcat-completo.txt"; grep "avc: *denied" "$D/dmesg.txt"; } 2>/dev/null | sort -u >"$D/avc-tutti.txt" || true
grep -i -E "$RE_BW" "$D/avc-tutti.txt" >"$D/avc-browser-tutti.txt" || true
grep -E "$RE_NOTI" "$D/avc-browser-tutti.txt" | grep -i -E 'mozilla|firefox|GeckoMain' >"$D/avc-browser-noti.txt" || true
grep -v -x -F -f "$D/avc-browser-noti.txt" "$D/avc-browser-tutti.txt" >"$D/avc-browser.txt" || true
[ ! -s "$D/avc-browser-noti.txt" ] || echo "avc denied noti di Firefox (innocui): $(wc -l <"$D/avc-browser-noti.txt")"
echo "avc denied in tutto il sistema durante la prova: $(wc -l <"$D/avc-tutti.txt"); di browser/WebView: $(wc -l <"$D/avc-browser.txt")"
[ ! -s "$D/avc-browser.txt" ] || { head -n 8 "$D/avc-browser.txt" | sed 's/^/   | /'; problema "avc denied di browser/WebView ($(wc -l <"$D/avc-browser.txt")), vedere $D/avc-browser.txt"; }

ESITO_DATO=1
echo "Registri e schermate: $D"
if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "Titolare del ruolo BROWSER: ${TITOLARE:-nessuno}"
    echo "BROWSER: SI"
    exit 0
fi
echo "Titolare del ruolo BROWSER: ${TITOLARE:-nessuno}"
echo "BROWSER: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri $((${#PROBLEMI[@]} - 1)) problemi})"
exit 1
