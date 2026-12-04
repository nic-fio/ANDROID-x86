# Frammento di prodotto del Bluetooth (binario 3-B, fase 3.2).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# L'HAL parla con l'adattatore tramite il canale utente del socket HCI di Linux (come quello di AOSP,
# android.hardware.bluetooth-service.default, da cui deriva), quindi funziona con qualunque adattatore
# che il kernel gestisce (USB, UART/serdev) e i firmware li carica il kernel. Vedi LEGGIMI.md.
#
# Qui si dichiarano le funzioni hardware: senza android.hardware.bluetooth system_server non avvia
# il servizio Bluetooth ("Bluetooth Hardware Not Present") e Impostazioni non mostra l'interruttore.
# Si dichiarano sempre, come fanno i PC x86: l'adattatore puo' arrivare dopo (chiavetta USB).
# Il file init carica il modulo bluetooth all'avvio e dà i permessi a /dev/rfkill.

BLUETOOTH_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.bluetooth.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.bluetooth.xml \
    frameworks/native/data/etc/android.hardware.bluetooth_le.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.bluetooth_le.xml \
    $(BLUETOOTH_PATH)/chuwi-bluetooth.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/chuwi-bluetooth.rc

# HAL: la nostra versione (hal/), che prende il posto di android.hardware.bluetooth-service.default
# di device/hal.mk (overrides in Android.bp) con lo stesso file installato.
PRODUCT_PACKAGES += android.hardware.bluetooth-service.chuwi

# Profili Bluetooth: senza queste proprieta' (BluetoothProperties.sysprop) il servizio le legge come
# false e spegne tutto tranne GATT e audio per apparecchi acustici; un mouse si abbina ma non
# funziona. HID host = mouse e tastiere (anche LE/HOGP), A2DP source e AVRCP target = cuffie,
# BAS client = batteria dei dispositivi. HFP AG resta spento: HeadsetPhoneState richiede
# TelephonyManager, che qui non c'e'.
PRODUCT_VENDOR_PROPERTIES += \
    bluetooth.profile.hid.host.enabled=true \
    bluetooth.profile.a2dp.source.enabled=true \
    bluetooth.profile.avrcp.target.enabled=true \
    bluetooth.profile.bas.client.enabled=true \
    bluetooth.profile.gatt.enabled=true
