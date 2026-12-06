# terzi/raspberry-vanilla

Provider AIDL (`provider/`) e dispositivo AIDL (`device/`) della HAL fotocamera, copiati da Raspberry Vanilla
(`android_external_libcamera`, ramo android-17.0, commit 793e81e7733a), che a sua volta li ha ricavati dal provider HIDL 2.4
"legacy" di AOSP (`hardware/interfaces/camera/provider/2.4/default`). Licenza: Apache-2.0 (`LICENSE-Apache-2.0.txt`).
Origine e commit anche in `versioni` (RASPBERRY_VANILLA_*) e `hal/libcamera/prepara-libcamera.sh`. Niente si scarica: i file stanno qui.

## Modifiche nostre (marcate `CHUWI-ANDROID` nel codice)
1. `device/LibcameraDeviceSession.cpp`, `ResultBatcher::freeReleaseFences`: il ciclo sui buffer di uscita liberava due volte l'handle del
   buffer di ingresso (Scudo "invalid chunk state when deallocating") e chiudeva descrittori che sono dell'AIDL; ora libera solo la
   struttura di ogni handle.
2. `device/LibcameraDeviceSession.cpp`, costruzione dei `releaseFence` dei risultati: `makeToAidl` al posto di `dupToAidl` (la HAL libcamera
   cede la proprieta' dell'fd), cosi' l'fd originale non resta aperto.
3. `provider/LibcameraProvider.cpp`, `notifyDeviceStateChange`: se `mModule` e' nullo (HAL non caricata) si ignora la notifica invece di cadere.
