# Frammento di prodotto dell'audio (binario 3-C, passo 3.3-a).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# L'esistenza di questo frammento spegne audio-stub.mk nel prodotto principale (test chuwi-ha-frammento
# audio): qui lo si eredita per intero, cosi' HAL audio (APEX com.android.hardware.audio, modulo primary su
# ALSA, scheda e dispositivo scelti all'avvio dall'HAL: patch audio 0005; 0/0 solo come ripiego), policy audio e audio Bluetooth restano
# quelli di prima, definiti in un solo posto. Resta fuori il solo test di presenza.
#
# In piu': chuwi-audio-volumi, il servizio che accende e regola i comandi del mixer di ogni scheda. Il
# caricamento dei driver dei codec HDA (softdep di snd_hda_intel) sta nel kernel (kernel/prepara-per-aosp.sh).

AUDIO_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

$(call inherit-product, $(CHUWI_DEVICE_DIR)/audio-stub.mk)

PRODUCT_PACKAGES += chuwi-audio-volumi
