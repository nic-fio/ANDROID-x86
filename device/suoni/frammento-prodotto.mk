# Suoni standard di AOSP (binario 4-H5): suonerie, notifiche, sveglie e suoni dell'interfaccia in
# /product/media/audio, come i prodotti di riferimento (build/make/target/product/aosp_product.mk,
# device/generic/goldfish/product/base_handheld.mk). Senza questi file il sistema scrive
# ENOENT per Effect_Tick.ogg, ChargingStarted.ogg e simili.
$(call inherit-product, frameworks/base/data/sounds/AllAudio.mk)

# Suoni predefiniti: stessi valori di aosp_product.mk (suoneria, notifica) e handheld_system.mk (sveglia).
# Sono nomi di file in /product/media/audio/{ringtones,notifications,alarms}; l'utente li cambia da Impostazioni > Suono.
PRODUCT_PRODUCT_PROPERTIES += \
    ro.config.ringtone?=Ring_Synth_04.ogg \
    ro.config.notification_sound?=pixiedust.ogg \
    ro.config.alarm_alert?=Alarm_Classic.ogg
