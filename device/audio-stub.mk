#
# CHUWI-ANDROID - audio di partenza: HAL audio AIDL di AOSP (APEX com.android.hardware.audio, che
# contiene anche l'HAL Bluetooth audio) con modulo "primary" (altoparlante + microfono incorporato,
# senza indirizzo di scheda) più r_submix e bluetooth. Serve perché audioserver trovi un HAL
# (android.hardware.audio.core.IModule/default) e una configurazione.
# La policy è audio_policy_configuration.xml (nostra); il modulo primary (primary_audio_policy_configuration.xml)
# è la copia di quello di cuttlefish con gli ingressi solo stereo (vedi il suo commento); gli altri file
# (volumi, r_submix, Bluetooth) sono quelli di AOSP, copiati dalle loro cartelle.
# Prova 1.1: il modulo "stub" di AOSP (audio_policy_configuration_stub.xml) NON va bene: si
# registra come IModule/stub e audioserver resta ad aspettare IModule/default.
#
# Questo file entra dal prodotto principale solo se NON esiste il componente audio
# (frammento-prodotto.mk in vendor/chuwiandroid/audio o device/.../audio). Col componente (hal/audio,
# binario 3-C) è il suo frammento a ereditarlo: HAL e policy restano definiti qui, in un solo posto
# (i file di policy hanno lo stesso percorso di destinazione e non possono essere copiati due volte).
#

PRODUCT_PACKAGES += com.android.hardware.audio

# Effetti audio: NON si eredita audio_effects.mk di AOSP (che installerebbe audio_effects_config.xml cosi' com'e', con la
# cancellazione d'eco e la soppressione del rumore software agganciate alla sorgente VOICE_COMMUNICATION): si installa la
# nostra copia senza quei due effetti (binario M4, vedi l'intestazione di audio_effects_config.xml). Il modulo AOSP
# audio_effects_config.xml resta disabilitato (la variabile soong use_default_audio_effects_config non e' impostata).

CHUWI_AUDIO_AOSP := frameworks/av/services/audiopolicy/config
PRODUCT_COPY_FILES += \
    $(CHUWI_DEVICE_DIR)/audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_policy_configuration.xml \
    $(CHUWI_DEVICE_DIR)/primary_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/primary_audio_policy_configuration.xml \
    $(CHUWI_DEVICE_DIR)/audio_effects_config.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_effects_config.xml \
    $(CHUWI_AUDIO_AOSP)/r_submix_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/r_submix_audio_policy_configuration.xml \
    $(CHUWI_AUDIO_AOSP)/usb_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/usb_audio_policy_configuration.xml \
    $(CHUWI_AUDIO_AOSP)/audio_policy_volumes.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_policy_volumes.xml \
    $(CHUWI_AUDIO_AOSP)/bluetooth_with_le_audio_policy_configuration_7_0.xml:$(TARGET_COPY_OUT_VENDOR)/etc/bluetooth_with_le_audio_policy_configuration_7_0.xml \
    $(CHUWI_AUDIO_AOSP)/default_volume_tables.xml:$(TARGET_COPY_OUT_VENDOR)/etc/default_volume_tables.xml
