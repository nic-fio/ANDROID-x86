#
# CHUWI-ANDROID - componente "installa" (R-I4): parte PRODUCT_*.
# Raccolto da solo da device/chuwiandroid/x86_64/chuwiandroid_x86_64.mk (vedi device/raccolta.mk) da
# vendor/chuwiandroid/installa/ (app/installa/ nel progetto). Le regole SELinux di system_ext le aggancia da sola la
# raccolta (sepolicy-system-ext/private/). Vedi LEGGIMI.md.
#
# Interruttore: CHUWI_INSTALLA (ambiente o riga di comando), predefinito 1.
#   CHUWI_INSTALLA=0 script/compila.sh ...   -> nessun componente nell'immagine
# Entrano (tutto in system_ext, nessun file vendor): l'app InstallaLive (icona solo in live), il ponte
# chuwi-installa-ponte, il motore (per ora lo STUB chuwi-installa-stub, installato come /system_ext/bin/chuwi-installa:
# al merge col motore vero si toglie dall'elenco qui sotto) e la regola init.
CHUWI_INSTALLA ?= 1

CHUWI_INSTALLA_PATH := vendor/chuwiandroid/installa

ifeq ($(CHUWI_INSTALLA),1)
PRODUCT_COPY_FILES += \
    $(CHUWI_INSTALLA_PATH)/init.installa.rc:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/init/init.installa.rc

PRODUCT_PACKAGES += \
    InstallaLive \
    chuwi-installa-ponte \
    chuwi-installa-stub
endif
