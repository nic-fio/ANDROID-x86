# app/browser: Chromium e WebView di sistema

Un'unica compilazione di Chromium (versione in `VERSIONE`, configurazione in `args.gn`, codec H.264/AAC accesi)
produce due APK: il browser (`ChromePublic.apk`, `org.chromium.chrome.stable`) e il WebView di sistema
(`SystemWebView64.apk`, `com.android.webview`, il nome che AOSP si aspetta in `config_webview_packages.xml`).

| Cosa | Dove |
|---|---|
| scaricare i sorgenti / compilare (server, ore) | `scarica-chromium.sh`, `compila-chromium.sh` (APK in `/media/CHUWI-ANDROID/chromium/src/out/CHUWI/apks/`) |
| portare gli APK nell'albero AOSP (non in git) | `prepara-browser.sh` -> `vendor/chuwiandroid/browser/prebuilt/` (APK, `Android.bp`, `VERSIONE.txt` con gli sha256) |
| entrare nell'immagine | `frammento-prodotto.mk`: moduli `Chromium` (app di sistema, `/product/app`) e `ChuwiWebView` (`overrides: ["webview"]`: toglie il WebView di AOSP). Senza `prebuilt/` avviso e niente browser |
| prova in QEMU | `prova-browser.sh` (`--help`), app di prova in `prova/` (`m ProvaWebView`, non nell'immagine) |

Firma: i due APK sono firmati di nuovo dalla build con la chiave di sviluppo (decisione del 2026-11-27: chiavi di prova di AOSP).
Aggiornamento di Chromium: ricompilare sulla versione stabile successiva (aggiornare `VERSIONE`), rilanciare `prepara-browser.sh`
e ricompilare l'immagine. Il WebView non ha firme obbligatorie in `config_webview_packages.xml`.
