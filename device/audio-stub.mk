#
# CHUWI-ANDROID - audio di partenza: HAL audio AIDL di AOSP col modulo "stub" (nessuna scheda
# vera) più r_submix. Serve solo perché audioserver trovi un HAL e una configurazione.
# Configurazione fornita da AOSP: frameworks/av/services/audiopolicy/config/
# audio_policy_configuration_stub.xml (include gli altri file, che vanno nella stessa cartella).
#
# Questo file entra solo se NON esiste vendor/chuwiandroid/audio/frammento-prodotto.mk:
# quando arriva il componente audio (binario 3-C, scheda e dispositivo letti da proprietà,
# policy con altoparlante/cuffie/microfono) è lui a definire HAL e policy; i file di policy
# hanno lo stesso percorso di destinazione e non possono essere copiati due volte.
#

PRODUCT_PACKAGES += com.android.hardware.audio

$(call inherit-product, hardware/interfaces/audio/aidl/default/audio_effects.mk)

AUDIO_POLICY_CONFIG_SRC := frameworks/av/services/audiopolicy/config
PRODUCT_COPY_FILES += \
    $(AUDIO_POLICY_CONFIG_SRC)/audio_policy_configuration_stub.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_policy_configuration.xml \
    $(AUDIO_POLICY_CONFIG_SRC)/stub_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/stub_audio_policy_configuration.xml \
    $(AUDIO_POLICY_CONFIG_SRC)/r_submix_audio_policy_configuration.xml:$(TARGET_COPY_OUT_VENDOR)/etc/r_submix_audio_policy_configuration.xml \
    $(AUDIO_POLICY_CONFIG_SRC)/audio_policy_volumes.xml:$(TARGET_COPY_OUT_VENDOR)/etc/audio_policy_volumes.xml \
    $(AUDIO_POLICY_CONFIG_SRC)/default_volume_tables.xml:$(TARGET_COPY_OUT_VENDOR)/etc/default_volume_tables.xml \
    $(AUDIO_POLICY_CONFIG_SRC)/surround_sound_configuration_5_0.xml:$(TARGET_COPY_OUT_VENDOR)/etc/surround_sound_configuration_5_0.xml
