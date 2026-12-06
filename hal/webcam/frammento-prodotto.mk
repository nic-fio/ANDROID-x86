# Frammento di prodotto delle webcam USB (binario 5-D, fase 5.4).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# HAL "external camera" di AOSP (provider AIDL android.hardware.camera.provider.ICameraProvider/external/0):
# osserva /dev/video* e fa comparire/sparire le webcam UVC (solo MJPEG) a ogni collegamento. Il servizio
# parte sempre, anche senza webcam: in quel caso non annuncia nessuna fotocamera e Android ne dichiara zero.
# L'istanza internal/0 e le istanze libcamera/* restano libere per il binario 5-C (fotocamere integrate).

WEBCAM_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

PRODUCT_PACKAGES += \
    android.hardware.camera.provider-V1-external-service \
    chuwi-webcam-vintf \
    chuwi-webcam-config

# Permessi dei nodi /dev/video* (gruppo camera, che il servizio ha): ueventd della live legge /odm/etc/ueventd.rc
# (system/core/rootdir/ueventd.rc:2); /vendor/etc/ueventd.rc e' del componente "moduli".
PRODUCT_COPY_FILES += \
    $(WEBCAM_PATH)/ueventd.rc:$(TARGET_COPY_OUT_ODM)/etc/ueventd.rc

# Funzione hardware dichiarata: "si possono collegare fotocamere esterne". NON si dichiara
# android.hardware.camera.any ne' .front/.back: il dispositivo di serie non ha nessuna fotocamera e
# Android deve dichiararne zero finche' non si collega una webcam (le funzioni sono statiche, le
# fotocamere no: le annuncia il servizio a caldo). Per questo non si usa il file di AOSP, che dichiara
# anche camera.any: ne abbiamo uno nostro con la sola funzione "external".
PRODUCT_COPY_FILES += \
    $(WEBCAM_PATH)/android.hardware.camera.external.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.camera.external.xml

# Strumento di prova (hal/webcam/prova/), solo nelle build di sviluppo (userdebug/eng): client camera2 (NDK)
# che elenca le fotocamere e salva un fotogramma dell'anteprima. La webcam finta e' un modulo del kernel
# compilato fuori albero dalla prova (prova/modulo/), non fa parte dell'immagine.
PRODUCT_PACKAGES_DEBUG += \
    chuwi-webcam-prova
