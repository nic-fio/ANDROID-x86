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
# impronta SHA-256 del certificato con cui Mozilla firma Firefox (verificata il 2026-12-09 sulla 162.0), una
# sola riga, lo stesso file che usa scarica-firefox.sh
CERT_MOZILLA=$(tr -d '[:space:]' <"$AQUI/CERTIFICATO-FIREFOX")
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
     e firmato da Mozilla (impronta del certificato in CERTIFICATO-FIREFOX; senza java/apksigner si ferma); l'APK entra
     com'e', senza rifirmarlo; le sue librerie .so si estraggono in prebuilt/lib/x86_64/ (vedi sotto);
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
passo="Firefox: apksigner o java di AOSP non trovati, firma non verificabile"
[ -f "$APKSIGNER_JAR" ] && [ -x "$JAVA" ]
passo="Firefox: firma di Mozilla non valida o certificato diverso da CERTIFICATO-FIREFOX"
cert=$("$JAVA" -jar "$APKSIGNER_JAR" verify --print-certs "$FIREFOX_APK" | sed -nE 's/^Signer #1 certificate SHA-256 digest: //p' | head -n 1)
[ "$cert" = "$CERT_MOZILLA" ]
echo "Firefox: firma di Mozilla valida (certificato $cert)"

passo="nome di pacchetto e versione del WebView"
w_pkg=$(campo "$APKS/SystemWebView64.apk" name)
w_ver=$(campo "$APKS/SystemWebView64.apk" versionName)
w_cod=$(campo "$APKS/SystemWebView64.apk" versionCode)
echo "WebView: $w_pkg $w_ver (codice $w_cod)"
[ "$w_pkg" = "$PKG_WEBVIEW" ] || { echo "il WebView dovrebbe chiamarsi $PKG_WEBVIEW (system_webview_package_name in args.gn)" >&2; false; }
[ "$w_ver" = "$(cat "$(dirname "$ARGS_SORGENTE")/VERSIONE")" ] || echo "AVVISO: la versione del WebView non e' quella di app/browser/VERSIONE"
passo="SystemWebView64.apk non e' solo x86_64"
badging=$("$AAPT2" dump badging "$APKS/SystemWebView64.apk")
grep -q "^native-code: 'x86_64'$" <<<"$badging"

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
# librerie native di Firefox: l'APK le ha compresse e, come app di sistema, PackageManager non le estrae
# (PackageAbiHelperImpl: nativeLibraryDir = <cartella dell'app>/lib/x86_64, che deve esistere gia' nell'immagine).
# Si estraggono qui e il gruppo FirefoxLibs (prebuilt/Android.mk, scritto sotto) le installa in /product/app/Firefox/lib/x86_64/;
# l'APK resta intatto, quindi la firma di Mozilla resta valida.
rm -rf "$DEST/lib"
mkdir -p "$DEST/lib/x86_64"
unzip -q -j "$FIREFOX_APK" 'lib/x86_64/*.so' -d "$DEST/lib/x86_64"
passo="Firefox: nessuna libreria nativa estratta"
[ "$(ls "$DEST/lib/x86_64" | wc -l)" -gt 0 ]
echo "librerie native di Firefox estratte: $(ls "$DEST/lib/x86_64" | wc -l) in $DEST/lib/x86_64"
cp "$APKS/SystemWebView64.apk" "$DEST/SystemWebView64.apk"
{
    echo "Firefox $f_ver (Mozilla, $FIREFOX_APK) e WebView da Chromium $w_ver ($(date -Iseconds))"
    (cd "$DEST" && sha256sum Firefox.apk SystemWebView64.apk lib/x86_64/*.so)
} >"$DEST/VERSIONE.txt"
cat >"$DEST/Android.bp" <<EOT
// Generato da app/browser/prepara-browser.sh (Firefox $f_ver, WebView da Chromium $w_ver). Non modificare e non mettere in git: si rigenera.
// La licenza sta in ../Android.bp.

// Browser: Firefox ufficiale di Mozilla, binario non modificato e con la firma di Mozilla (presigned).
// App di sistema in /product, non privilegiata. "preprocessed: true" e' obbligatorio per un APK gia' firmato
// con targetSdkVersion >= 30 (la build non deve toccare lo zip: romperebbe la firma v2/v3); l'APK di Mozilla
// ha le librerie native compresse, che i controlli di preprocessed rifiuterebbero (vogliono .so non compresse):
// si saltano, perche' le librerie non si leggono dall'APK ma dalla cartella lib/ accanto: le installa FirefoxLibs
// (Android.mk qui accanto), come app di sistema PackageManager non estrae nulla. Precompilazione dex (filtro predefinito "quicken" = "verify" per ART,
// vedi frammento-prodotto.mk: R-A10 punto 3) con l'APK intatto: l'odex sta accanto, non dentro l'APK, quindi la firma
// non cambia; senza, ART verifica Firefox al primo avvio (~1 s di avvio, tutti gli avvii della live sono "primo avvio").
// Nessun "overrides": Firefox non sostituisce nulla di AOSP.
android_app_import {
    name: "Firefox",
    apk: "Firefox.apk",
    presigned: true,
    preprocessed: true,
    skip_preprocessed_apk_checks: true,
    product_specific: true,
    privileged: false,
    // Librerie facoltative dichiarate dal manifest di Firefox (uses-library required=false): il controllo di
    // dexpreopt (enforce_uses_libraries) altrimenti rifiuta l'APK.
    optional_uses_libs: [
        "android.car",
        "androidx.window.extensions",
        "androidx.window.sidecar",
    ],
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
    // Librerie facoltative dichiarate dal manifest del WebView (uses-library required=false): servono al controllo
    // di dexpreopt (enforce_uses_libraries), che altrimenti rifiuta l'APK.
    optional_uses_libs: [
        "android.test.base",
        "androidx.window.extensions",
        "android.ext.adservices",
    ],
    licenses: ["chuwiandroid_browser_license"],
}
EOT
# Librerie native di Firefox nella cartella lib/x86_64 dell'app: /product/app/Firefox/lib/x86_64/, dove
# PackageManager cerca le librerie di un'app di sistema. Soong non ha un modulo che installi file in una
# sottocartella di /product/app (prebuilt_root/prebuilt_etc non accettano il percorso), quindi un Android.mk
# (Make e' ancora accettato) con un modulo per libreria e il gruppo FirefoxLibs, che frammento-prodotto.mk installa.
cat >"$DEST/Android.mk" <<'EOT'
# Generato da app/browser/prepara-browser.sh. Non modificare e non mettere in git: si rigenera.
LOCAL_PATH := $(call my-dir)

chuwi_firefox_libs := $(notdir $(wildcard $(LOCAL_PATH)/lib/x86_64/*.so))

define chuwi-firefox-lib
include $(CLEAR_VARS)
LOCAL_MODULE := Firefox_lib_$(1)
LOCAL_MODULE_STEM := $(1)
LOCAL_SRC_FILES := lib/x86_64/$(1)
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_TAGS := optional
LOCAL_PRODUCT_MODULE := true
LOCAL_MODULE_PATH := $(TARGET_OUT_PRODUCT)/app/Firefox/lib/x86_64
LOCAL_LICENSE_KINDS := SPDX-license-identifier-MPL-2.0
LOCAL_LICENSE_CONDITIONS := reciprocal
include $(BUILD_PREBUILT)
endef
$(foreach l,$(chuwi_firefox_libs),$(eval $(call chuwi-firefox-lib,$(l))))

include $(CLEAR_VARS)
LOCAL_MODULE := FirefoxLibs
LOCAL_MODULE_TAGS := optional
LOCAL_REQUIRED_MODULES := $(addprefix Firefox_lib_,$(chuwi_firefox_libs))
LOCAL_LICENSE_KINDS := SPDX-license-identifier-MPL-2.0
LOCAL_LICENSE_CONDITIONS := reciprocal
include $(BUILD_PHONY_PACKAGE)
EOT
echo "FINITO OK" >"$STATO"
echo "scritti $DEST/{Firefox.apk,lib/x86_64/*.so,SystemWebView64.apk,Android.bp,Android.mk,VERSIONE.txt}"
echo "BROWSER PREPARATO: SI"
