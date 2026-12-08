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

# Interruttore: dichiarare o no le funzioni di fotocamera (android.hardware.camera = posteriore, .front, e con loro .any). Sono due APEX
# vendor di soli permessi, SEMPRE attivi (com.chuwiandroid.camera.front: camera.front + any; com.chuwiandroid.camera.back: camera + any):
# decisione dell'utente del 2026-12-06 (camera + camera.front dichiarate di serie), confermata per SN-1 (D5: funzioni fisse per ora).
# Spegnerli all'avvio secondo l'hardware non e' possibile: apexd-bootstrap li monta in early-init, quando le camere USB non sono ancora
# enumerate (PROBLEMI.md FOT-44). Il servizio chuwi-camere-funzioni rileva le fotocamere presenti e scrive vendor.chuwi.camere.* (diagnosi).
# Per un prodotto senza fotocamere (solo webcam USB, funzione "external" di hal/webcam) si costruisce con
# CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI=false: nessun APEX, nessun servizio.
CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI ?= true

ifeq ($(CHUWI_FOTOCAMERE_INTEGRATE_FUNZIONI),true)
PRODUCT_PACKAGES += \
    com.chuwiandroid.camera.front \
    com.chuwiandroid.camera.back \
    chuwi-camere-funzioni
endif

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

endif
