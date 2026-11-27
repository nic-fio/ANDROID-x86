# Prove della maschera di primo avvio (binario 4-D)

Stato: il codice è scritto ma **mai compilato né avviato**. Questi sono i passi da eseguire dopo la compilazione 0.4 e l'avvio nell'emulatore 0.5. Tutti i comandi si lanciano dal tablet via `ssh` verso il server (`192.168.0.2`), salvo dove scritto diversamente. Bersaglio di riferimento: `sdk_phone64_x86_64-aosp_current-userdebug`.

Prima di cominciare (regole del progetto): la coda di build deve essere libera (`/media/CHUWI-ANDROID/script/compila.sh --stato`) e nessuna macchina virtuale di Remotix deve essere accesa; se lo è, avvisare l'utente invece di spegnerla.

## 0. Portare i sorgenti nell'albero AOSP

L'app sta nel progetto in `app/primo-avvio/`; per essere compilata deve stare dentro l'albero AOSP. Si copia in una cartella nostra, fuori da `packages/apps`:

```
ssh 192.168.0.2 'mkdir -p /media/CHUWI-ANDROID/aosp/vendor/chuwi/PrimoAvvio'
rsync -a --delete --exclude PROVE.md /home/nicfio/Documenti/CHUWI-ANDROID/app/primo-avvio/ \
    192.168.0.2:/media/CHUWI-ANDROID/aosp/vendor/chuwi/PrimoAvvio/
```

(Se `rsync` manca, `scp -r` della stessa cartella.) La cartella `tests/` contiene un secondo `Android.bp` (modulo `PrimoAvvioTests`): viene trovato da solo.

## 1. Compilare il solo modulo (in coda, in background)

```
ssh 192.168.0.2 'nohup /media/CHUWI-ANDROID/script/coda-build.sh primo-avvio -- bash -c "
  cd /media/CHUWI-ANDROID/aosp &&
  source build/envsetup.sh >/dev/null &&
  lunch sdk_phone64_x86_64-aosp_current-userdebug >/dev/null &&
  m -j4 PrimoAvvio PrimoAvvioTests" > /media/CHUWI-ANDROID/log/primo-avvio-build.log 2>&1 &'
```

Si legge il registro `/media/CHUWI-ANDROID/log/primo-avvio-build.log` (e `coda-build.stato`). Esito atteso: "build completed successfully". Poi si trovano i due APK:

```
ssh 192.168.0.2 'find /media/CHUWI-ANDROID/aosp/out/target/product -name "PrimoAvvio*.apk" | head'
```

Errori di compilazione probabili e dove cercarli: vedere "Dubbi" in fondo (percorsi `com.android.i18n.timezone`, `InputManagerGlobal`, costruttore di `KeyboardLayout`).

Nota: `m PrimoAvvio` produce gli APK ma **non** li mette nell'immagine (l'immagine contiene solo i moduli elencati in `PRODUCT_PACKAGES`, e Provision c'è ancora). Per questo le prove A e B qui sotto usano `adb install`; la prova C (immagine vera) è descritta in fondo.

## 2. Avviare l'emulatore di riferimento

```
ssh 192.168.0.2 '/media/CHUWI-ANDROID/script/avvia-emulatore.sh sdk_phone64_x86_64-aosp_current-userdebug'
```

Ultima riga attesa: `AVVIO: SI`. Da qui in poi `adb` va lanciato sul server, dopo `source build/envsetup.sh` e `lunch` (oppure con il percorso di `adb` dell'albero). Per brevità si usa la forma:

```
ssh 192.168.0.2 'cd /media/CHUWI-ANDROID/aosp && source build/envsetup.sh >/dev/null && lunch sdk_phone64_x86_64-aosp_current-userdebug >/dev/null && adb -s emulator-5554 <comando>'
```

Nei comandi sotto, `ADB` sta per quella forma; `APK`/`APKT` sono i percorsi trovati al passo 1.

## 3. Prova A: prove automatiche strumentate (le più rapide)

Installano `PrimoAvvioTests` (firmato con la chiave di piattaforma) e lo lanciano. `LogicTest` non tocca il sistema; `ApplierTest` **cambia davvero** lingua, fuso e indicatori di configurazione e poi li ripristina: solo su emulatore.

```
ADB root
ADB install -r -t APKT
ADB shell am instrument -w -e class org.chuwiandroid.primoavvio.LogicTest \
    org.chuwiandroid.primoavvio.tests/androidx.test.runner.AndroidJUnitRunner
ADB shell am instrument -w -e class org.chuwiandroid.primoavvio.ApplierTest \
    org.chuwiandroid.primoavvio.tests/androidx.test.runner.AndroidJUnitRunner
```

Esito atteso: `OK (12 tests)` per `LogicTest`, `OK (2 tests)` per `ApplierTest`. Se `ApplierTest` fallisce con `SecurityException`, il test non ha ricevuto un permesso: controllare con `ADB shell dumpsys package org.chuwiandroid.primoavvio.tests | grep -A12 "install permissions"`.

Dopo `ApplierTest` lo stato è quello di prima: `ADB shell getprop persist.sys.locale` e `getprop persist.sys.timezone` come prima della prova.

## 4. Prova B: la maschera vera, lanciata a mano, con verifica via adb

Si installa l'app, si simula il "primo avvio" azzerando gli indicatori e si lancia la maschera con un avvio esplicito (installata con `adb install` l'app non è privilegiata, quindi la sua priorità di HOME non vale: per questo l'avvio è esplicito).

```
ADB root
ADB install -r APK
ADB shell settings put global device_provisioned 0
ADB shell settings put secure user_setup_complete 0
ADB shell am start -n org.chuwiandroid.primoavvio/.PrimoAvvioActivity
ADB exec-out screencap -p > /tmp/maschera.png      # poi copiare sul tablet e guardare
```

Cosa guardare: una scheda con titolo, tre scelte (lingua, tastiera fisica, fuso) e due pulsanti "Salta" / "Continua"; lingua predefinita English (United States), fuso UTC.

### B1. Senza scelte: resta inglese e UTC

Il pulsante "Continua" ha già il focus: `ADB shell input keyevent KEYCODE_ENTER` (oppure toccarlo). Poi:

```
ADB shell settings get global device_provisioned      # atteso: 1
ADB shell settings get secure user_setup_complete     # atteso: 1
ADB shell getprop persist.sys.timezone                # atteso: UTC
ADB shell getprop persist.sys.locale                  # atteso: en-US
ADB shell pm dump org.chuwiandroid.primoavvio | grep -i -A3 "disabledComponents"   # atteso: PrimoAvvioActivity
ADB shell input keyevent KEYCODE_HOME
ADB shell dumpsys activity activities | grep -m1 -i "topResumedActivity"            # atteso: Launcher3, non PrimoAvvio
```

Per ripetere dal principio: `ADB shell pm enable org.chuwiandroid.primoavvio/.PrimoAvvioActivity`, rimettere a 0 i due indicatori e rilanciare.

### B2. Scelte: italiano, tastiera italiana, fuso di Roma

Con il tocco (coordinate lette dallo schermo, non fisse):

```
tocca_id() {   # tocca il centro dell'elemento con quel resource-id
  ADB shell uiautomator dump /sdcard/u.xml >/dev/null
  b=$(ADB shell cat /sdcard/u.xml | grep -o "resource-id=\"$1\"[^>]*bounds=\"\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]\"" | head -1 | grep -o '\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]')
  set -- $(echo "$b" | tr -c '0-9' ' ')
  ADB shell input tap $(( ($1+$3)/2 )) $(( ($2+$4)/2 ))
}
tocca_id org.chuwiandroid.primoavvio:id/spinner_language   # si apre l'elenco; scorrere con
ADB shell input swipe 400 1000 400 300                     # fino a "Italiano (Italia)", poi toccarla
```

Dopo aver scelto "Italiano (Italia)" attesi, **senza ancora confermare**: titolo e pulsanti diventano "Benvenuto", "Salta", "Continua"; la voce della tastiera diventa una disposizione italiana (non più "Automatica"); il fuso diventa "(GMT+01:00) Roma, Italia" (o "(GMT+02:00)" con l'ora legale). Si verifica con una schermata o con `ADB shell uiautomator dump /sdcard/u.xml` e cercando i testi. Poi toccare "Continua" e controllare:

```
ADB shell getprop persist.sys.locale                  # atteso: it-IT
ADB shell getprop persist.sys.timezone                # atteso: Europe/Rome
ADB shell date                                        # ora locale di Roma
ADB shell settings get global device_provisioned      # atteso: 1
ADB shell settings get secure user_setup_complete     # atteso: 1
ADB shell settings get global auto_time_zone          # atteso: 0
```

Tastiera fisica (l'emulatore ha una tastiera hardware virtuale; se `dumpsys input` non ne elenca nessuna non c'è nulla da forzare e il passo va saltato):

```
ADB shell dumpsys input | grep -i -B2 -A6 "keyboardtype.*alphabetic\|Keyboard"     # elenco tastiere presenti
ADB shell cat /data/system/input-manager-state.xml                                # richiede adb root
```

Atteso: nel file compare, per la tastiera presente, una voce con chiave `GLOBAL_OVERRIDE_KEY` e il descrittore della disposizione italiana. (Il nome esatto dei campi del file è quello di `PersistentDataStore.java`; da confermare guardando il file reale.)

Tastiera a schermo (segue la lingua di sistema tramite i sottotipi impliciti dell'editor di testo):

```
ADB shell ime list -s                                  # l'editor di testo di AOSP (LatinIME) è abilitato
ADB shell dumpsys input_method | grep -i -A4 "selectedSubtype\|mCurrentSubtype"   # atteso: lingua it
```

### B3. "Salta"

Ripetere B1 ma toccando "Salta" dopo aver scelto un'altra lingua: lingua e fuso tornano a inglese e UTC, indicatori a 1.

### B4. Solo mouse e tastiera (nessun tocco)

Sull'emulatore: `ADB shell input keyevent KEYCODE_TAB` ripetuto sposta il focus tra le scelte e i pulsanti; `KEYCODE_ENTER` su una scelta apre l'elenco, frecce e Invio scelgono; `KEYCODE_ENTER` sul pulsante "Continua" conferma. Controllo diretto sul server con un mouse virtuale non è previsto: la prova completa con mouse reale si fa nella sessione sul tablet. Controllare in orizzontale e in verticale: `ADB shell settings put system user_rotation 1` (con `accelerometer_rotation 0`) e poi `0`; la scheda deve restare interamente raggiungibile (scorre).

Schermi piccoli e grandi: `ADB shell wm size 800x1280` e `ADB shell wm size 1920x1200` (`ADB shell wm size reset` per tornare); verificare che nulla sia tagliato e che la scheda non superi circa 560 dp di larghezza.

## 5. La maschera non ricompare

Il caso reale (dati su disco, come l'emulatore):

```
ADB reboot
ADB wait-for-device        # poi attendere sys.boot_completed = 1
ADB shell dumpsys activity activities | grep -m1 -i "topResumedActivity"     # atteso: Launcher3
ADB shell settings get global device_provisioned                               # atteso: 1
```

Sulla live (dati in RAM) la maschera ricompare a ogni avvio: è voluto (specifica punto 8).

## 6. Prova C: immagine vera con Provision sostituito (dopo il capitolo 1)

Per provare che la maschera compare prima della home al primo avvio serve che sia nell'immagine: `PRODUCT_PACKAGES += PrimoAvvio` nella descrizione di dispositivo (capitolo 1). `overrides: ["Provision"]` toglie Provision dall'immagine anche se il prodotto di base lo elenca (`build/make/target/product/handheld_system_ext.mk:28`); se i due fossero presenti insieme, il sistema troverebbe due app SETUP_WIZARD e non ne accetterebbe nessuna (`PackageManagerService.java:3836`). Poi: compilare l'immagine, avviare con dati azzerati, e controllare con una schermata che la prima cosa visibile è la maschera, e con `ADB shell dumpsys package | grep -i "setup wizard"` che il pacchetto riconosciuto è `org.chuwiandroid.primoavvio`.

Variante per anticipare la prova sull'emulatore di riferimento senza ricompilare l'immagine (non provata, dipende da come l'emulatore monta `/system_ext`): `adb root`, `adb remount`, togliere `/system_ext/priv-app/Provision`, copiare l'APK in `/system_ext/priv-app/PrimoAvvio/` e `privapp_whitelist_org.chuwiandroid.primoavvio.xml` in `/system_ext/etc/permissions/`, `adb reboot`.

## Dubbi che solo la compilazione o l'avvio sciolgono

1. Le classi `com.android.i18n.timezone.*` (marcate `@libcore.api.CorePlatformApi`) sono visibili a un'app `platform_apis`? Impostazioni le usa con lo stesso tipo di modulo, quindi dovrebbe; se la compilazione le rifiuta, aggiungere il modulo `i18n.module.sdk` alle `libs` oppure ripiegare sugli identificatori ICU pubblici.
2. `InputManagerGlobal.getInstance()` e `setKeyboardLayoutOverrideForInputDevice`: nascosti ma presenti; il permesso `SET_KEYBOARD_LAYOUT` è `signature`, quindi concesso dalla firma.
3. Il costruttore pubblico di `KeyboardLayout` usato dalle prove (8 argomenti): se cambia, adattare `LogicTest.layout()`.
4. `ApplierTest` presuppone che il test (firmato con la chiave di piattaforma) riceva i permessi privilegiati dalla sola firma.
5. Lingua della tastiera a schermo: affidata ai sottotipi impliciti (nessuna API consente a un'altra app di abilitare sottotipi dell'editor di testo): da vedere sull'emulatore che LatinIME segua davvero la lingua scelta.
