#
# CHUWI-ANDROID - componente "installa" (R-I4): parte PRODUCT_*.
# Raccolto da solo da device/chuwiandroid/x86_64/chuwiandroid_x86_64.mk (vedi device/raccolta.mk) da
# vendor/chuwiandroid/installa/ (app/installa/ nel progetto). Le regole SELinux di system_ext le aggancia da sola la
# raccolta (sepolicy-system-ext/private/). Vedi LEGGIMI.md.
#
# Interruttore: CHUWI_INSTALLA (ambiente o riga di comando), predefinito 1.
#   CHUWI_INSTALLA=0 script/compila.sh ...   -> nessun componente nell'immagine
# Entrano (tutto in system_ext, nessun file vendor): l'app InstallaLive (nella live; nel sistema installato init la nasconde, F4), il ponte
# chuwi-installa-ponte, il motore chuwi-installa (motore/, C statico, /system_ext/bin/chuwi-installa) la regola init e la cartella vuota che init monta sopra l'app nel sistema installato.
CHUWI_INSTALLA ?= 1

CHUWI_INSTALLA_PATH := vendor/chuwiandroid/installa

ifeq ($(CHUWI_INSTALLA),1)
PRODUCT_COPY_FILES += \
    $(CHUWI_INSTALLA_PATH)/init.installa.rc:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/init/init.installa.rc \
    $(CHUWI_INSTALLA_PATH)/vuota/LEGGIMI.txt:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/chuwi-installa-vuota/LEGGIMI.txt

PRODUCT_PACKAGES += \
    InstallaLive \
    chuwi-installa-ponte \
    chuwi-installa
endif
