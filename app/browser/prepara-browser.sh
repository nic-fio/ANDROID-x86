#!/usr/bin/env bash
# Prepara i due APK di Chromium (browser e WebView di sistema) per la build dell'immagine: li copia
# dalla compilazione di Chromium (compila-chromium.sh) in vendor/chuwiandroid/browser/prebuilt/ dentro
# l'albero AOSP, con l'Android.bp dei due moduli. Come app/vlc/scarica-vlc.sh: i file pesanti non
# stanno in git. Da lanciare sul server come utente nicfio. Lavora in primo piano (qualche secondo).
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
APKS=${CHROMIUM_APKS:-$LAVORO/chromium/src/out/CHUWI/apks}
DEST=$LAVORO/aosp/vendor/chuwiandroid/browser/prebuilt
AAPT2=$LAVORO/aosp/out/host/linux-x86/bin/aapt2
LOG=$LAVORO/log
STATO=$LOG/browser-prepara.stato
ARGS_SORGENTE=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/args.gn
ARGS_OUT=${APKS%/apks}/args.gn

PKG_BROWSER=org.chromium.chrome.stable
PKG_WEBVIEW=com.android.webview

usage() {
    cat <<'EOT'
uso: prepara-browser.sh
     prepara-browser.sh --stato
     prepara-browser.sh --help

Prepara in /media/CHUWI-ANDROID/aosp/vendor/chuwiandroid/browser/prebuilt/ (non in git, non toccata
da sincronizza.sh) quanto serve ai moduli di app/browser/:
  1. controlla che ChromePublic.apk e SystemWebView64.apk esistano in
     /media/CHUWI-ANDROID/chromium/src/out/CHUWI/apks/ (cartella diversa con CHROMIUM_APKS) e che
     abbiano i nomi di pacchetto attesi (org.chromium.chrome.stable e com.android.webview), la stessa
     versione e codice di versione consecutivi, x86_64;
  2. controlla che args.gn della compilazione sia uguale a app/browser/args.gn (codec accesi:
     proprietary_codecs = true) e che le librerie contengano il decodificatore H.264;
  3. copia i due APK in prebuilt/ e scrive prebuilt/Android.bp (moduli Chromium e ChuwiWebView, il
     secondo sostituisce il modulo "webview" di AOSP) e prebuilt/VERSIONE.txt (sha256).
Senza prebuilt/ il frammento di prodotto non aggiunge nulla (avviso) e l'immagine resta con il WebView
di AOSP. Per aggiornare Chromium: ricompilare (compila-chromium.sh), rilanciare questo script,
ricompilare l'immagine.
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

passo="ChromePublic.apk e SystemWebView64.apk in $APKS"
[ -f "$APKS/ChromePublic.apk" ] && [ -f "$APKS/SystemWebView64.apk" ]
passo="aapt2 non trovato ($AAPT2)"
[ -x "$AAPT2" ]

# campo <apk> <chiave>: valore di package: name=/versionCode=/versionName= di "aapt2 dump badging"
campo() {
    "$AAPT2" dump badging "$1" 2>/dev/null | sed -nE "s/^package: (.* )?$2='([^']*)'.*/\2/p" | head -n 1
}

passo="nomi di pacchetto e versioni"
b_pkg=$(campo "$APKS/ChromePublic.apk" name)
w_pkg=$(campo "$APKS/SystemWebView64.apk" name)
b_ver=$(campo "$APKS/ChromePublic.apk" versionName)
w_ver=$(campo "$APKS/SystemWebView64.apk" versionName)
b_cod=$(campo "$APKS/ChromePublic.apk" versionCode)
w_cod=$(campo "$APKS/SystemWebView64.apk" versionCode)
echo "browser: $b_pkg $b_ver (codice $b_cod); WebView: $w_pkg $w_ver (codice $w_cod)"
[ "$b_pkg" = "$PKG_BROWSER" ] || { echo "il browser dovrebbe chiamarsi $PKG_BROWSER" >&2; false; }
[ "$w_pkg" = "$PKG_WEBVIEW" ] || { echo "il WebView dovrebbe chiamarsi $PKG_WEBVIEW (system_webview_package_name in args.gn)" >&2; false; }
[ "$b_ver" = "$w_ver" ] || { echo "versioni diverse" >&2; false; }
[ "$b_ver" = "$(cat "$(dirname "$ARGS_SORGENTE")/VERSIONE")" ] || echo "AVVISO: la versione non e' quella di app/browser/VERSIONE"
for apk in ChromePublic SystemWebView64; do
    "$AAPT2" dump badging "$APKS/$apk.apk" | grep -q "^native-code: 'x86_64'$" || { echo "$apk.apk non e' solo x86_64" >&2; false; }
done

passo="args.gn diverso da app/browser/args.gn"
if [ -f "$ARGS_OUT" ] && [ -f "$ARGS_SORGENTE" ]; then
    diff -q "$ARGS_OUT" "$ARGS_SORGENTE" >/dev/null || { echo "$ARGS_OUT e $ARGS_SORGENTE differiscono" >&2; false; }
else
    echo "AVVISO: args.gn non confrontabile ($ARGS_OUT, $ARGS_SORGENTE)"
fi
passo="codec: proprietary_codecs = true assente da args.gn"
grep -q '^proprietary_codecs = true$' "$ARGS_OUT"
passo="codec: decodificatore H.264 non trovato nella libreria del browser"
[ "$(unzip -p "$APKS/ChromePublic.apk" lib/x86_64/libchrome.so | strings -n 6 | grep -c -E 'h264_dp_nnz|AVC1 Coding')" -gt 0 ] # senza grep -q: con pipefail darebbe SIGPIPE
passo="codec: decodificatore H.264 non trovato nella libreria del WebView"
[ "$(unzip -p "$APKS/SystemWebView64.apk" lib/x86_64/libwebviewchromium.so | strings -n 6 | grep -c -E 'h264_dp_nnz|AVC1 Coding')" -gt 0 ] # senza grep -q: con pipefail darebbe SIGPIPE
echo "codec: proprietary_codecs = true e H.264 presente nelle due librerie"

passo="scrittura di $DEST"
mkdir -p "$DEST"
cp "$APKS/ChromePublic.apk" "$DEST/ChromePublic.apk"
cp "$APKS/SystemWebView64.apk" "$DEST/SystemWebView64.apk"
{
    echo "Chromium $b_ver ($(date -Iseconds))"
    (cd "$DEST" && sha256sum ChromePublic.apk SystemWebView64.apk)
} >"$DEST/VERSIONE.txt"
cat >"$DEST/Android.bp" <<EOT
// Generato da app/browser/prepara-browser.sh (Chromium $b_ver). Non modificare e non mettere in git: si rigenera.
// La licenza sta in ../Android.bp.

// Browser: app di sistema in /product, firmato di nuovo con la chiave di sviluppo della build (decisione
// 2026-11-27: chiavi di prova di AOSP). Niente precompilazione dex: il dex e' di circa 13 MB e ART
// compila da solo in seguito; accorcia la build e non cambia il comportamento.
android_app_import {
    name: "Chromium",
    apk: "ChromePublic.apk",
    default_dev_cert: true,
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
echo "scritti $DEST/{ChromePublic.apk,SystemWebView64.apk,Android.bp,VERSIONE.txt}"
echo "BROWSER PREPARATO: SI"
