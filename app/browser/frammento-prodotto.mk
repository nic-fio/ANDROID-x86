# Frammento di prodotto di app/browser: Firefox ufficiale di Mozilla (browser, app di sistema, firma di
# Mozilla) e il nostro WebView di sistema da Chromium (com.android.webview, al posto di quello di AOSP).
# Il browser Chromium (modulo Chromium, org.chromium.chrome.stable) non e' piu' nell'immagine: il modulo non
# si genera piu' in prebuilt/Android.bp, quindi non c'e' nulla da togliere dai PRODUCT_PACKAGES. Raccolto da solo dal prodotto
# principale (vedi device/raccolta.mk) da vendor/chuwiandroid/browser/. Vedi LEGGIMI.md.
#
# Gli APK stanno in prebuilt/ (non in git, preparati da prepara-browser.sh dopo scarica-firefox.sh e la
# compilazione di Chromium per il WebView). Se mancano, la build prosegue con il WebView di AOSP e senza
# browser (avviso).

BROWSER_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

# prebuilt/ parziale (per esempio solo Android.bp di una vecchia preparazione): errore, non salto silenzioso.
ifneq ($(wildcard $(BROWSER_PATH)/prebuilt/Android.bp),)
ifeq ($(and $(wildcard $(BROWSER_PATH)/prebuilt/Android.mk),$(wildcard $(BROWSER_PATH)/prebuilt/Firefox.apk)),)
$(error app/browser: prebuilt/ ($(BROWSER_PATH)) e' incompleto (Android.mk o Firefox.apk mancanti): esegui app/browser/prepara-browser.sh)
endif
endif

ifneq ($(and $(wildcard $(BROWSER_PATH)/prebuilt/Android.bp),$(wildcard $(BROWSER_PATH)/prebuilt/Android.mk),$(wildcard $(BROWSER_PATH)/prebuilt/Firefox.apk)),)
# ChuwiWebView dichiara overrides: ["webview"]: il "webview" di media_product.mk non viene installato.
PRODUCT_PACKAGES += \
    Firefox \
    FirefoxLibs \
    ChuwiWebView
# Dexpreopt: nessuna variabile da impostare. PRODUCT_DEX_PREOPT_MODULE_CONFIGS non arriva a dex2oat per un
# android_app_import (product_config.mk la scrive, nessuno la legge; Soong ha PreoptFlags nil per il modulo, java/dexpreopt.go)
# e un android_app_import non ha proprieta' per un filtro suo (dex_preopt ha solo enabled, app_image, profile*): vale il
# filtro predefinito di Soong ("quicken", dexpreopt/dexpreopt.go), che ART tratta come "verify" (alias obsoleto): negli odex
# di Firefox e ChuwiWebView compare "compiler-filter = verify". ART non verifica piu' i due pacchetti a ogni avvio (primo
# avvio = ogni avvio della live). L'APK non cambia (presigned + preprocessed): la firma di Mozilla resta intatta.
# Permesso di rete locale concesso di serie a Firefox (revocabile): vedi il file.
PRODUCT_COPY_FILES += \
    $(BROWSER_PATH)/default-permissions-firefox.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/default-permissions/default-permissions-firefox.xml
else
$(warning app/browser: manca prebuilt/ ($(BROWSER_PATH)): lanciare scarica-firefox.sh e prepara-browser.sh sul server; niente Firefox, WebView di AOSP)
endif
