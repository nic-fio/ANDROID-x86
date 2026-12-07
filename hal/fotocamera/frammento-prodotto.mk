# Frammento di prodotto della HAL fotocamera (binario 5-C, fase 5.3). Vedi LEGGIMI.md.
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# Collega libcamera (hal/libcamera, binario 5-B) al servizio fotocamera di Android: provider AIDL android.hardware.camera.provider
# V1, istanza libcamera/0. Le webcam USB sono dell'altro provider (external/0, hal/webcam, binario 5-D): i due convivono.
#
# I moduli esistono solo dopo hal/libcamera/prepara-libcamera.sh (versione 5-C), che scrive prebuilt/ con la HAL e il provider
# (non in git). Senza quella cartella il frammento non aggiunge nulla e la build non cambia. Etichette e regole SELinux
# (sepolicy/) sono sempre presenti e richiedono hal/libcamera/sepolicy (tipo libcamera_media_device): i due componenti vanno
# insieme.
#
# PACCHETTI NUOVI: un servizio hal: (android.hardware.camera.provider-V1-libcamera-service, in bin/hw), piu' librerie e dati
# sotto /vendor. APPROVATI dall'utente il 2026-12-06 (device/pacchetti/elenco-approvato.txt).

FOTOCAMERA_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

# Interruttore: dichiarare o no le funzioni android.hardware.camera (posteriore), .any e .front. Sono statiche: DICHIARATE di serie
# (decisione dell'utente, 2026-12-06: il dispositivo di riferimento, il Chuwi Hi10 X1, ha le due fotocamere e le app che dichiarano
# "uses-feature camera.front" devono potersi installare). Per un prodotto senza fotocamere integrate (solo webcam USB, funzione
# "external" di hal/webcam) si costruisce con CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI=false.
CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI ?= true

ifneq ($(wildcard $(FOTOCAMERA_PATH)/../libcamera/prebuilt/src/android/hal/provider/service.cpp),)
PRODUCT_PACKAGES += \
    camera.libcamera \
    camera.device-libcamera-impl \
    android.hardware.camera.provider-V1-libcamera-impl \
    android.hardware.camera.provider-V1-libcamera-service \
    chuwi-fotocamera-vintf \
    chuwi-fotocamera-config

# hw_get_module("camera") cerca camera.<ro.hardware.camera>.so in /vendor/lib64/hw (hardware.c): il nostro modulo e'
# camera.libcamera.so.
PRODUCT_VENDOR_PROPERTIES += ro.hardware.camera=libcamera

ifeq ($(CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI),true)
# Funzioni dichiarate: i file standard di AOSP (frameworks/native/data/etc), come fanno i prodotti di AOSP.
# android.hardware.camera.xml = camera (posteriore) + camera.any; .front = camera.any + camera.front. Niente autofocus ne' flash:
# l'ISP software di libcamera non li pilota.
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.camera.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.xml \
    frameworks/native/data/etc/android.hardware.camera.front.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.front.xml
endif
endif
