#
# CHUWI-ANDROID - componente "diagnostica" (binario 4-G): parte PRODUCT_*.
# Raccolto da solo da device/chuwiandroid/x86_64/chuwiandroid_x86_64.mk (vedi device/raccolta.mk) da
# vendor/chuwiandroid/diagnostica/ (app/diagnostica/ nel progetto). Le regole SELinux di questa cartella (sepolicy/) le
# aggancia da sola la raccolta; quelle sulle proprieta' di richiesta stanno in app/diagnostica/sepolicy-system-ext/private/.
#
# Interruttore: CHUWI_DIAGNOSTICA (ambiente o riga di comando), predefinito 1 nelle build di sviluppo.
#   CHUWI_DIAGNOSTICA=0 script/compila.sh ...   -> nessun componente nell'immagine
# Nelle build "user" non entra mai nulla (il raccoglitore gira nel dominio su, che li' non esiste: per una build "user"
# servira' un dominio proprio con permessi stretti, da fare con la 6.1).
# Entrano: l'app Diagnostica (icona nel launcher), il raccoglitore e la sua regola init.
CHUWI_DIAGNOSTICA ?= 1

CHUWI_DIAGNOSTICA_PATH := vendor/chuwiandroid/diagnostica

ifneq ($(TARGET_BUILD_VARIANT),user)
ifeq ($(CHUWI_DIAGNOSTICA),1)
PRODUCT_COPY_FILES += \
    $(CHUWI_DIAGNOSTICA_PATH)/chuwi-diagnostica.sh:$(TARGET_COPY_OUT_VENDOR)/bin/chuwi-diagnostica.sh \
    $(CHUWI_DIAGNOSTICA_PATH)/init.diagnostica.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.diagnostica.rc

PRODUCT_PACKAGES += Diagnostica
endif
endif
