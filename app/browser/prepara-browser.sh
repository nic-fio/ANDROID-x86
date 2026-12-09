#!/usr/bin/env bash
# Prepara i due APK del browser per la build dell'immagine: Firefox ufficiale di Mozilla (scaricato da
# scarica-firefox.sh) e il WebView di sistema da Chromium (compila-chromium.sh), in
# vendor/chuwiandroid/browser/prebuilt/ dentro l'albero AOSP, con l'Android.bp dei due moduli. Come app/vlc/scarica-vlc.sh: i file pesanti non
# stanno in git. Da lanciare sul server come utente nicfio. Lavora in primo piano (qualche secondo).
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
APKS=${CHROMIUM_APKS:-$LAVORO/chromium/src/out/CHUWI/apks}
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
VERSIONE_FIREFOX=$(tr -d '[:space:]' <"$AQUI/VERSIONE-FIREFOX")
FIREFOX_APK=${FIREFOX_APK:-$LAVORO/firefox/$VERSIONE_FIREFOX/fenix-$VERSIONE_FIREFOX.multi.android-x86_64.apk}
# impronta SHA-256 del certificato con cui Mozilla firma Firefox (verificata il 2026-12-09 sulla 162.0)
CERT_MOZILLA=a78b62a5165b4494b2fead9e76a280d22d937fee6251aece599446b2ea319b04
APKSIGNER_JAR=$LAVORO/aosp/prebuilts/sdk/tools/linux/lib/apksigner.jar
JAVA=$LAVORO/aosp/prebuilts/jdk/jdk21/linux-x86/bin/java
DEST=$LAVORO/aosp/vendor/chuwiandroid/browser/prebuilt
AAPT2=$LAVORO/aosp/out/host/linux-x86/bin/aapt2
LOG=$LAVORO/log
STATO=$LOG/browser-prepara.stato
ARGS_SORGENTE=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/args.gn
ARGS_OUT=${APKS%/apks}/args.gn

PKG_BROWSER=org.mozilla.firefox
PKG_WEBVIEW=com.android.webview

usage() {
    cat <<'EOT'
uso: prepara-browser.sh
     prepara-browser.sh --stato
     prepara-browser.sh --help

Prepara in /media/CHUWI-ANDROID/aosp/vendor/chuwiandroid/browser/prebuilt/ (non in git, non toccata
da sincronizza.sh) quanto serve ai moduli di app/browser/:
  1. Firefox: controlla che l'APK scaricato da scarica-firefox.sh (/media/CHUWI-ANDROID/firefox/<v>/, v da
     VERSIONE-FIREFOX; altro file con FIREFOX_APK) sia org.mozilla.firefox, della versione attesa, solo x86_64
     e firmato da Mozilla (impronta del certificato, se c'e' java); l'APK entra com'e', senza rifirmarlo;
  2. WebView: controlla che SystemWebView64.apk esista in /media/CHUWI-ANDROID/chromium/src/out/CHUWI/apks/
     (cartella diversa con CHROMIUM_APKS), si chiami com.android.webview, abbia la versione di
     app/browser/VERSIONE, sia x86_64; che args.gn della compilazione sia uguale a app/browser/args.gn
     (codec accesi: proprietary_codecs = true) e che la libreria contenga il decodificatore H.264;
  3. copia i due APK in prebuilt/ e scrive prebuilt/Android.bp (moduli Firefox e ChuwiWebView, il
     secondo sostituisce il modulo "webview" di AOSP) e prebuilt/VERSIONE.txt (sha256). Il browser Chromium
     (ChromePublic.apk) non entra piu': un ChromePublic.apk rimasto in prebuilt/ da una preparazione
     vecchia viene tolto.
Senza prebuilt/ il frammento di prodotto non aggiunge nulla (avviso): niente Firefox e WebView di AOSP.
Per aggiornare Firefox: scarica-firefox.sh --ultima, rilanciare questo script, ricompilare l'immagine.
Per aggiornare il WebView: ricompilare Chromium (compila-chromium.sh), rilanciare questo script.
Registro: /media/CHUWI-ANDROID/log/browser-prepara-<AAAA-MM-GG-HHMM>.log; stato: browser-prepara.stato.
Ultima riga: BROWSER PREPARATO: SI oppure BROWSER PREPARATO: NO (<motivo>).
EOT
}

case ${1:-} in
    -h | --help) usage; exit 0 ;;
    --stato)
        [ -f "$STATO" ] && echo "Stato: $(cat "$STATO")" || echo "Stato: nessuna esecuzione registrata"
        ultimo=$(ls -1 "$LOG"/browser-prepara-*.log 2>/dev/null | tail -n 1 || true)
        [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 15 "$ultimo"; }
        exit 0 ;;
    "") ;;
    *) echo "prepara-browser.sh: argomento sconosciuto: $1 (provare --help)" >&2; exit 2 ;;
esac

mkdir -p "$LOG"
REG=$LOG/browser-prepara-$(date +%F-%H%M).log
exec > >(tee -a "$REG") 2>&1
echo "IN CORSO" >"$STATO"
passo="avvio"
trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "FALLITO: $passo" >"$STATO"; echo "BROWSER PREPARATO: NO ($passo)"; fi' EXIT

passo="Firefox: APK non trovato ($FIREFOX_APK): lanciare scarica-firefox.sh"
[ -f "$FIREFOX_APK" ]
passo="SystemWebView64.apk in $APKS"
[ -f "$APKS/SystemWebView64.apk" ]
passo="aapt2 non trovato ($AAPT2)"
[ -x "$AAPT2" ]

# campo <apk> <chiave>: valore di package: name=/versionCode=/versionName= di "aapt2 dump badging"
campo() {
    "$AAPT2" dump badging "$1" 2>/dev/null | sed -nE "s/^package: (.* )?$2='([^']*)'.*/\2/p" | head -n 1
}

passo="Firefox: nome di pacchetto e versione"
f_pkg=$(campo "$FIREFOX_APK" name)
f_ver=$(campo "$FIREFOX_APK" versionName)
f_cod=$(campo "$FIREFOX_APK" versionCode)
echo "browser: $f_pkg $f_ver (codice $f_cod)"
[ "$f_pkg" = "$PKG_BROWSER" ] || { echo "il browser dovrebbe chiamarsi $PKG_BROWSER" >&2; false; }
[ "$f_ver" = "$VERSIONE_FIREFOX" ] || { echo "versione $f_ver diversa da VERSIONE-FIREFOX ($VERSIONE_FIREFOX)" >&2; false; }
passo="Firefox: non e' solo x86_64"
[ "$("$AAPT2" dump badging "$FIREFOX_APK" | grep '^native-code:')" = "native-code: 'x86_64'" ]
passo="Firefox: firma di Mozilla non valida o certificato diverso da quello atteso"
if [ -f "$APKSIGNER_JAR" ] && [ -x "$JAVA" ]; then
    cert=$("$JAVA" -jar "$APKSIGNER_JAR" verify --print-certs "$FIREFOX_APK" | sed -nE 's/^Signer #1 certificate SHA-256 digest: //p' | head -n 1)
    [ "$cert" = "$CERT_MOZILLA" ]
    echo "Firefox: firma di Mozilla valida (certificato $cert)"
else
    echo "AVVISO: apksigner o java non trovati: firma di Firefox non verificata"
fi

passo="nome di pacchetto e versione del WebView"
w_pkg=$(campo "$APKS/SystemWebView64.apk" name)
w_ver=$(campo "$APKS/SystemWebView64.apk" versionName)
w_cod=$(campo "$APKS/SystemWebView64.apk" versionCode)
echo "WebView: $w_pkg $w_ver (codice $w_cod)"
[ "$w_pkg" = "$PKG_WEBVIEW" ] || { echo "il WebView dovrebbe chiamarsi $PKG_WEBVIEW (system_webview_package_name in args.gn)" >&2; false; }
[ "$w_ver" = "$(cat "$(dirname "$ARGS_SORGENTE")/VERSIONE")" ] || echo "AVVISO: la versione del WebView non e' quella di app/browser/VERSIONE"
passo="SystemWebView64.apk non e' solo x86_64"
"$AAPT2" dump badging "$APKS/SystemWebView64.apk" | grep -q "^native-code: 'x86_64'$"

passo="args.gn diverso da app/browser/args.gn"
if [ -f "$ARGS_OUT" ] && [ -f "$ARGS_SORGENTE" ]; then
    diff -q "$ARGS_OUT" "$ARGS_SORGENTE" >/dev/null || { echo "$ARGS_OUT e $ARGS_SORGENTE differiscono" >&2; false; }
else
    echo "AVVISO: args.gn non confrontabile ($ARGS_OUT, $ARGS_SORGENTE)"
fi
passo="codec: proprietary_codecs = true assente da args.gn"
grep -q '^proprietary_codecs = true$' "$ARGS_OUT"
passo="codec: decodificatore H.264 non trovato nella libreria del WebView"
[ "$(unzip -p "$APKS/SystemWebView64.apk" lib/x86_64/libwebviewchromium.so | strings -n 6 | grep -c -E 'h264_dp_nnz|AVC1 Coding')" -gt 0 ] # senza grep -q: con pipefail darebbe SIGPIPE
echo "codec: proprietary_codecs = true e H.264 presente nella libreria del WebView"

passo="scrittura di $DEST"
mkdir -p "$DEST"
rm -f "$DEST/ChromePublic.apk" # il browser Chromium non entra piu' nell'immagine (Firefox)
cp "$FIREFOX_APK" "$DEST/Firefox.apk"
cp "$APKS/SystemWebView64.apk" "$DEST/SystemWebView64.apk"
{
    echo "Firefox $f_ver (Mozilla, $FIREFOX_APK) e WebView da Chromium $w_ver ($(date -Iseconds))"
    (cd "$DEST" && sha256sum Firefox.apk SystemWebView64.apk)
} >"$DEST/VERSIONE.txt"
cat >"$DEST/Android.bp" <<EOT
// Generato da app/browser/prepara-browser.sh (Firefox $f_ver, WebView da Chromium $w_ver). Non modificare e non mettere in git: si rigenera.
// La licenza sta in ../Android.bp.

// Browser: Firefox ufficiale di Mozilla, binario non modificato e con la firma di Mozilla (presigned).
// App di sistema in /product, non privilegiata. "preprocessed: true" e' obbligatorio per un APK gia' firmato
// con targetSdkVersion >= 30 (la build non deve toccare lo zip: romperebbe la firma v2/v3); l'APK di Mozilla
// ha le librerie native compresse (extractNativeLibs=true), che i controlli di preprocessed rifiuterebbero:
// si saltano e Android le estrae al primo avvio, come per un'app installata. Niente precompilazione dex
// (non si puo' rifirmare) e nessun "overrides": Firefox non sostituisce nulla di AOSP.
android_app_import {
    name: "Firefox",
    apk: "Firefox.apk",
    presigned: true,
    preprocessed: true,
    skip_preprocessed_apk_checks: true,
    product_specific: true,
    privileged: false,
    dex_preopt: {
        enabled: false,
    },
    licenses: ["chuwiandroid_browser_license"],
}

// WebView di sistema: stesso nome di pacchetto di quello di AOSP (com.android.webview, quello di
// frameworks/base/core/res/res/xml/config_webview_packages.xml), quindi prende il suo posto: "overrides"
// toglie il modulo "webview" di AOSP (external/chromium-webview) dall'immagine. Le due librerie di
// raccordo con il framework (libwebviewchromium_loader e _plat_support) restano quelle di AOSP.
// Firmato di nuovo con la chiave di sviluppo della build (decisione 2026-11-27: chiavi di prova di AOSP).
android_app_import {
    name: "ChuwiWebView",
    apk: "SystemWebView64.apk",
    overrides: ["webview"],
    default_dev_cert: true,
    product_specific: true,
    required: [
        "libwebviewchromium_loader",
        "libwebviewchromium_plat_support",
    ],
    dex_preopt: {
        enabled: false,
    },
    licenses: ["chuwiandroid_browser_license"],
}
EOT
echo "FINITO OK" >"$STATO"
echo "scritti $DEST/{Firefox.apk,SystemWebView64.apk,Android.bp,VERSIONE.txt}"
echo "BROWSER PREPARATO: SI"
