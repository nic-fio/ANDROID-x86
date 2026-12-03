# Frammento di prodotto del Wi-Fi (binario 3-A, fase 3.1).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# Strada generica (nessun driver specifico): il kernel espone ogni scheda Wi-Fi come interfaccia
# nl80211 (cfg80211), qualunque sia il driver (iwlwifi, rtw*, mt76, ath*, brcm*). Android la usa con
#   - android.hardware.wifi-service: HAL Wi-Fi di AOSP (AIDL IWifi), versione "legacy" senza libreria del
#     fornitore (libwifi-hal-fallback): crea le interfacce wlan0/p2p0 e basta, niente funzioni di chip;
#   - wpa_supplicant e hostapd (gia' in hal.mk): STA/AP su nl80211, AIDL ISupplicant/IHostapd;
#   - wificond (system_ext, gia' nell'immagine): scansione e nl80211 per il framework.
# Il caricamento del modulo del driver non e' compito dell'HAL (nessun WIFI_DRIVER_MODULE_PATH): lo fa
# il nostro caricamento moduli per modalias (device/moduli).

WIFI_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

PRODUCT_PACKAGES += \
    android.hardware.wifi-service \
    chuwi-wifi.rc

# Funzioni dichiarate: Wi-Fi, Wi-Fi Direct, Passpoint (il supplicante di AOSP li supporta; l'HAL senza
# libreria del fornitore non li impedisce).
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.wifi.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.xml \
    frameworks/native/data/etc/android.hardware.wifi.direct.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.direct.xml \
    frameworks/native/data/etc/android.hardware.wifi.passpoint.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.wifi.passpoint.xml

# Modelli di configurazione del supplicante: senza /vendor/etc/wifi/wpa_supplicant.conf il supplicante
# non riesce a creare /data/vendor/wifi/wpa/wpa_supplicant.conf e addInterface fallisce.
PRODUCT_COPY_FILES += \
    $(WIFI_PATH)/etc/wpa_supplicant.conf:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/wpa_supplicant.conf \
    $(WIFI_PATH)/etc/wpa_supplicant_overlay.conf:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/wpa_supplicant_overlay.conf \
    $(WIFI_PATH)/etc/p2p_supplicant_overlay.conf:$(TARGET_COPY_OUT_VENDOR)/etc/wifi/p2p_supplicant_overlay.conf

# Banca dati dei canali ammessi per paese (wireless-regdb di AOSP, firmata): il kernel la cerca in
# /vendor/firmware (firmware_class.path) e, senza, resta nel dominio "mondo" (canali 5 GHz solo in
# ascolto passivo, 12-14 spenti). Il paese lo imposta il framework tramite il supplicante.
PRODUCT_COPY_FILES += \
    external/wireless-regdb/regulatory.db:$(TARGET_COPY_OUT_VENDOR)/firmware/regulatory.db \
    external/wireless-regdb/regulatory.db.p7s:$(TARGET_COPY_OUT_VENDOR)/firmware/regulatory.db.p7s

# wlan.driver.status: l'HAL (libwifi-hal) considera il driver "caricato" solo se questa proprieta' e' "ok";
# il driver e' un modulo del kernel gia' caricato, quindi si dichiara subito (come cuttlefish).
# wifi.interface (wlan0) e' gia' in chuwiandroid_x86_64.mk: il kernel chiama sempre "wlanN" le
# interfacce nl80211 e la prima e' wlan0, qualunque sia il driver.
# wifi.direct.interface: i driver nl80211 moderni dichiarano il dispositivo P2P (P2P_DEVICE) e il kernel
# lo chiama "p2p-dev-<interfaccia>"; e' il nome che il supplicante usa e che l'HAL deve conoscere.
PRODUCT_VENDOR_PROPERTIES += \
    wlan.driver.status=ok \
    wifi.direct.interface=p2p-dev-wlan0
