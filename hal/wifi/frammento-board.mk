# Frammento di board del Wi-Fi (binario 3-A, fase 3.1).
# Raccolto da solo dalla BoardConfig del device (device/chuwiandroid/x86_64 raccoglie
# vendor/chuwiandroid/*/frammento-board.mk).
#
# wpa_supplicant: con questa variabile Soong installa anche la regola init del servizio
# (external/wpa_supplicant_8/wpa_supplicant/aidl/android.hardware.wifi.supplicant-service.rc, servizio
# "wpa_supplicant" con "interface aidl ...ISupplicant/default", disabled: lo avvia il framework quando
# serve). Senza, in /vendor/etc/init c'e' solo quella di hostapd e il Wi-Fi non trova il supplicante.
# La variabile e' letta da external/wpa_supplicant_8/board_config_wpa_supplicant.mk, incluso da
# board_config.mk dopo le BoardConfig del device.
# Niente BOARD_WLAN_DEVICE: nessun HAL "del fornitore" (libwifi-hal-fallback), tutto su nl80211.
WIFI_HIDL_UNIFIED_SUPPLICANT_SERVICE_RC_ENTRY := true

# HAL Wi-Fi di AOSP: senza una libreria del fornitore funzionante (libwifi-hal-fallback, il ripiego,
# risponde "non supportato") l'HAL non parte ("Can not initialize the vendor function pointer table").
# Il valore "desktop" fa scegliere a libwifi-hal (soong_config board_wlan_device) la libreria
# "libwifi-hal-desktop", che in AOSP non esiste e che qui e' una libreria generica
# (libwifi_hal_generica.cpp): vale per qualunque driver nl80211.
# Altri usi della variabile in AOSP: wpa_supplicant e hostapd la leggono solo per Broadcom, Synaptics e
# Qualcomm (con "desktop" restano i valori di prima, quelli predefiniti).
BOARD_WLAN_DEVICE := desktop
