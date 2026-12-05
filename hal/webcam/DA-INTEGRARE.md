# hal/webcam/ - modifiche fuori dai file propri (da integrare dalla sessione principale)

Stato: bozza, completata a fine lavoro (vedere piu' sotto).

## 1. device/pacchetti/elenco-approvato.txt
Il controllo dei pacchetti (`script/prove/controllo-pacchetti.sh`) conosce le voci `hal:` (eseguibili in `*/bin/hw/`).
Aggiungere una riga:

    hal:android.hardware.camera.provider-V1-external-service     # webcam USB, provider "external camera" di AOSP (hal/webcam, binario 5-D)

Gli strumenti di prova `chuwi-webcam-finta` e `chuwi-webcam-prova` stanno in `/system/bin` e solo nelle build
userdebug/eng (`PRODUCT_PACKAGES_DEBUG`): non sono ne' apk, ne' apex, ne' `hal:`.
