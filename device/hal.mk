#
# CHUWI-ANDROID - HAL predefiniti / di esempio di AOSP (FATTIBILITA.md voce b, analisi/b-hal.md).
# Qui solo quelli già pronti in AOSP e necessari perché il sistema parta; i componenti nostri
# (sensori, luminosità, audio vero, Wi-Fi/Bluetooth rifiniti, ...) arrivano con i propri frammenti.
# Nomi dei pacchetti: stessi di device/google/cuttlefish/shared/device.mk e di goldfish.
#
# Non dichiarati di proposito:
#  - boot HAL: la live non ha la doppia serie di partizioni (il sistema lo tollera);
#  - HAL Wi-Fi (IWifi): il framework lavora senza, con wpa_supplicant + hostapd + wificond
#    (wifi.interface in chuwiandroid_x86_64.mk, BOARD_WPA_SUPPLICANT_DRIVER in BoardConfig.mk).
#

# Compatibilità con i servizi HIDL: il sistema li cerca prima di ripiegare (es. boot).
PRODUCT_PACKAGES += \
    hwservicemanager \
    android.hidl.allocator@1.0-service

# Batteria: obbligatorio, senza di lui system_server muore. Su un PC senza batteria dichiara
# "alimentato" da solo. Il servizio e' il nostro (android.hardware.health-service.chuwi, derivato
# dall'esempio di AOSP, hal/alimentazione/): lo aggiunge il frammento di prodotto di quella cartella
# e prende il posto di android.hardware.health-service.example (overrides in Android.bp).

# Chiavi e sicurezza, versioni software (decisione dell'utente del 2026-11-27: nessun TEE).
PRODUCT_PACKAGES += \
    com.android.hardware.authsecret \
    com.android.hardware.gatekeeper.nonsecure \
    com.android.hardware.keymint.rust_nonsecure \
    com.android.hardware.security.authgraph \
    com.android.hardware.security.secretkeeper

# Alimentazione, temperatura, USB, memoria: esempi di AOSP.
PRODUCT_PACKAGES += \
    com.android.hardware.power \
    com.android.hardware.thermal \
    com.android.hardware.usb \
    com.android.hardware.memtrack

# Contenuti protetti di base (nessun Widevine: proprietario).
PRODUCT_PACKAGES += \
    android.hardware.drm-service-lazy.clearkey

# Bluetooth: HAL predefinito sopra l'interfaccia standard del kernel. L'audio Bluetooth software
# (IBluetoothAudioProviderFactory) arriva già dentro com.android.hardware.audio: aggiungere anche
# android.hardware.bluetooth.audio-impl lo dichiara due volte e il controllo VINTF fallisce.
PRODUCT_PACKAGES += \
    android.hardware.bluetooth-service.default

# Wi-Fi: solo i componenti standard.
PRODUCT_PACKAGES += \
    wpa_supplicant \
    hostapd
