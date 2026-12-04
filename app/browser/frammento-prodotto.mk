# Frammento di prodotto di app/browser: il nostro Chromium (browser, app di sistema) e il nostro
# WebView di sistema (com.android.webview, al posto di quello di AOSP). Raccolto da solo dal prodotto
# principale (vedi device/raccolta.mk) da vendor/chuwiandroid/browser/. Vedi LEGGIMI.md.
#
# Gli APK stanno in prebuilt/ (non in git, preparati da prepara-browser.sh dopo la compilazione di
# Chromium). Se mancano, la build prosegue con il WebView di AOSP e senza browser (avviso).

BROWSER_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

ifneq ($(wildcard $(BROWSER_PATH)/prebuilt/Android.bp),)
# ChuwiWebView dichiara overrides: ["webview"]: il "webview" di media_product.mk non viene installato.
PRODUCT_PACKAGES += \
    Chromium \
    ChuwiWebView
else
$(warning app/browser: manca prebuilt/ ($(BROWSER_PATH)): lanciare prepara-browser.sh sul server; niente Chromium, WebView di AOSP)
endif
