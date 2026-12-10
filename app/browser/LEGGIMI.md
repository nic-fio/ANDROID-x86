# app/browser: Firefox (browser) e WebView di sistema da Chromium

Dal 2026-12-09 (R-A8, richiesta dell'utente) il browser dell'immagine e' **Firefox ufficiale di Mozilla**
(`org.mozilla.firefox`, APK x86_64, versione in `VERSIONE-FIREFOX`), browser predefinito. Il WebView di sistema resta
quello compilato da noi da Chromium (versione in `VERSIONE`, configurazione in `args.gn`, codec H.264/AAC accesi):
`SystemWebView64.apk`, `com.android.webview`, il nome che AOSP si aspetta in `config_webview_packages.xml`. Il
browser Chromium (`org.chromium.chrome.stable`) non e' piu' nell'immagine.

| Cosa | Dove |
|---|---|
| scaricare Firefox (un minuto) | `scarica-firefox.sh [versione]` o `--ultima` (scrive `VERSIONE-FIREFOX` nel progetto, non nella copia sotto aosp/vendor): APK in `/media/CHUWI-ANDROID/firefox/<v>/` (fuori da git) dopo i controlli (MD5 dell'ETag, pacchetto, x86_64, firma e certificato di Mozilla da `CERTIFICATO-FIREFOX`); sha256 in `<v>/SHA256.txt`. Mozilla non pubblica checksum per gli APK di Android |
| compilare il WebView (server, ore) | `scarica-chromium.sh`, `compila-chromium.sh` (APK in `/media/CHUWI-ANDROID/chromium/src/out/CHUWI/apks/`; `ChromePublic.apk` non serve piu') |
| portare gli APK nell'albero AOSP (non in git) | `prepara-browser.sh` -> `vendor/chuwiandroid/browser/prebuilt/` (`Firefox.apk`, `lib/x86_64/*.so`, `SystemWebView64.apk`, `Android.bp`, `VERSIONE.txt` con gli sha256); `sincronizza.sh` non tocca `prebuilt/` |
| entrare nell'immagine | `frammento-prodotto.mk`: moduli `Firefox` (app di sistema, `/product/app`), `FirefoxLibs` (le sue librerie in `/product/app/Firefox/lib/x86_64/`) e `ChuwiWebView` (`overrides: ["webview"]`: toglie il WebView di AOSP). Senza `prebuilt/` avviso e niente browser |
| browser predefinito | `config_defaultBrowser = org.mozilla.firefox` in `device/overlay-sistema/res/values/config.xml` |
| prova in QEMU | `prova-browser.sh` (`--help`; `--browser` per Chromium o altri), app di prova in `prova/` (`m ProvaWebView`, non nell'immagine) |

Firma: Firefox e' l'APK di Mozilla non modificato, con la firma di Mozilla (`presigned` + `preprocessed`: la build non
tocca lo zip; `scarica-firefox.sh` e `prepara-browser.sh` controllano che il certificato sia quello di
`CERTIFICATO-FIREFOX` e si fermano senza java/apksigner). Le librerie native dell'APK sono compresse e, per un'app di
sistema, PackageManager non le estrae: `prepara-browser.sh` le estrae in `prebuilt/lib/x86_64/` e il gruppo
`FirefoxLibs` (`prebuilt/Android.mk` generato: Soong non installa in una sottocartella di `/product/app`) le installa in `/product/app/Firefox/lib/x86_64/` (`skip_preprocessed_apk_checks` serve perche' i
controlli di `preprocessed` vogliono le librerie non compresse nell'APK). Il WebView e' firmato di nuovo dalla build con la chiave di sviluppo (decisione del 2026-11-27: chiavi di prova di AOSP).
Aggiornamento di Firefox: `scarica-firefox.sh --ultima`, `prepara-browser.sh`, ricompilare l'immagine; Firefox non si
aggiorna da solo (nessuno store). Aggiornamento del WebView: ricompilare Chromium sulla versione stabile successiva
(aggiornare `VERSIONE`), rilanciare `prepara-browser.sh` e ricompilare l'immagine. Il WebView non ha firme obbligatorie
in `config_webview_packages.xml`.
