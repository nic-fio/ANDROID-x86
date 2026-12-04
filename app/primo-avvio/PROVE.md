# Maschera di primo avvio (binario 4-D, fase 4.4): prove

Stato (2026-12-04): compilata dentro AOSP, nell'immagine con `CHUWI_PRIMO_AVVIO=1`, provata in QEMU (tocco, mouse e tastiera, "Salta", live). Tutto sul server; il tablet solo per testo e git.

## Compilare e mettere nell'immagine

- I sorgenti arrivano nell'albero AOSP con `script/invia-progetto.sh` (`app/primo-avvio` -> `aosp/vendor/chuwiandroid/primo-avvio`; moduli `PrimoAvvio` e `PrimoAvvioTests`).
- Interruttore del frammento di prodotto (`frammento-prodotto.mk`): `CHUWI_PRIMO_AVVIO` (predefinito 0). Con `CHUWI_PRIMO_AVVIO=1` PrimoAvvio entra in `PRODUCT_PACKAGES` e, con `overrides: [Provision]`, Provision non viene installato. Senza, l'immagine resta com'era (Provision, dispositivo gia' configurato). Quando il resto del progetto e' pronto ad avviarsi con la maschera si porta il predefinito a 1 (una riga).
- Immagine con la maschera, dalla coda: `CHUWI_PRIMO_AVVIO=1 script/coda-build.sh <etichetta> -- bash -c 'vendor/chuwiandroid/patch-aosp/applica-patch.sh && source build/envsetup.sh && lunch chuwiandroid_x86_64-aosp_current-userdebug && m -j20'`.
- Solo i due moduli (APK per le prove strumentate): `m PrimoAvvio PrimoAvvioTests` con lo stesso `lunch` (sempre dalla coda).

## Prove

1. Prove strumentate (nell'emulatore o in una VM con adb root; `ApplierTest` cambia lingua e fuso e poi li ripristina):
   `adb install -r -t PrimoAvvioTests.apk` e
   `adb shell am instrument -w -e class org.chuwiandroid.primoavvio.LogicTest org.chuwiandroid.primoavvio.tests/androidx.test.runner.AndroidJUnitRunner` (atteso `OK (12 tests)`), idem con `ApplierTest` (atteso `OK (2 tests)`).
2. Prova di sistema in QEMU: `app/primo-avvio/prova-primo-avvio.sh --prodotti <cartella dei prodotti con la maschera>` (`--help`; ultima riga `PRIMO AVVIO: SI/NO (motivo)`). Tre avvii da dati puliti: `tocco`, `mouse` (mouse e tastiera, senza tocco) e `salta`. Per ognuno: la maschera compare, si sceglie italiano, tastiera italiana e fuso di Roma sono proposti da soli, si conferma; si controllano `persist.sys.locale`, `system_locales`, `persist.sys.timezone`, ora, indicatori di configurazione, attivita' disattivata, launcher in primo piano, disposizione della tastiera fisica (`input-manager-state.xml`), Impostazioni in italiano, sottotipo della tastiera a schermo, un tasto fisico vero inviato dal monitor di QEMU (il tasto a destra della L deve scrivere "ò"), assenza della maschera dopo `stop`/`start` del framework, assenza di crash e di rifiuti SELinux dell'app. Schermate e registri in `log/prova-primo-avvio-<data>/`.
3. Live: `prova-primo-avvio.sh --live <live.img>` (immagine di `live/crea-immagine-live.sh`): modo tocco e poi un secondo avvio della stessa immagine.

## Comportamento nella live

Nella live `/data` sta in RAM (zram): lingua, fuso, `DEVICE_PROVISIONED`, `USER_SETUP_COMPLETE`, lo stato "attivita' disattivata" e la disposizione della tastiera forzata non sopravvivono allo spegnimento. A ogni avvio della live la maschera ricompare, e va rifatta la scelta. Provato: secondo avvio della stessa immagine live, maschera di nuovo in primo piano (`log/prova-primo-avvio-*/live-secondo-avvio.png`). Con la versione installabile (dati su disco) la maschera comparira' una volta sola.

## Note di progetto

- Fuso orario: l'immagine compila le app nuove contro l'API "stable" del core, dove `com.android.i18n.timezone` non e' visibile; si usa `android.timezone.TimeZoneFinder` del framework (nessun elenco dei paesi: si provano i codici ISO).
- La maschera si chiude da sola anche se all'avvio il dispositivo risulta gia' configurato (le impostazioni si scrivono subito, lo stato del pacchetto dopo qualche secondo).
- Ctrl+Invio conferma da qualunque punto con una tastiera vera; il fuoco parte dalla lingua (Tab e frecce per gli altri campi; Invio apre l'elenco). Con `adb shell input keycombination` Ctrl+Invio non funziona (l'evento iniettato non porta lo stato del modificatore), con la tastiera vera si'.
- La tastiera a schermo segue la lingua di sistema tramite i sottotipi impliciti dell'editor di testo (provato: solo il sottotipo italiano abilitato). Le etichette delle disposizioni fisiche ("Italian") sono quelle del sistema, non tradotte.
