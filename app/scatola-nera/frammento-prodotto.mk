#
# CHUWI-ANDROID - componente "scatola-nera" (binario S): parte PRODUCT_*.
# Raccolto da solo da device/chuwiandroid/x86_64/chuwiandroid_x86_64.mk (vedi device/raccolta.mk) da
# vendor/chuwiandroid/scatola-nera/ (app/scatola-nera/ nel progetto). Le regole SELinux (sepolicy/) le aggancia da sola
# la raccolta. Vedi LEGGIMI.md.
#
# Interruttore: CHUWI_SCATOLA_NERA (ambiente o riga di comando), predefinito 1 nelle build di sviluppo.
#   CHUWI_SCATOLA_NERA=0 script/compila.sh ...   -> nessun componente nell'immagine, ro.vendor.chuwi.scatola_nera=0
# Nelle build "user" non entra mai nulla (il servizio gira nel dominio su, che li' non esiste).
# Con la scatola nera accesa entrano: il servizio (script + regola init), l'app del segnalibro (riquadro nelle
# impostazioni rapide), l'overlay che mette il riquadro fra quelli visibili, il permesso del microfono concesso
# all'app, e tinycap/tinymix/tinypcminfo di AOSP (registrazione diretta dal dispositivo, lettura del mixer).
CHUWI_SCATOLA_NERA ?= 1

CHUWI_SCATOLA_NERA_PATH := vendor/chuwiandroid/scatola-nera

ifneq ($(TARGET_BUILD_VARIANT),user)
ifeq ($(CHUWI_SCATOLA_NERA),1)
PRODUCT_VENDOR_PROPERTIES += ro.vendor.chuwi.scatola_nera=1

PRODUCT_COPY_FILES += \
    $(CHUWI_SCATOLA_NERA_PATH)/chuwi-scatola-nera.sh:$(TARGET_COPY_OUT_VENDOR)/bin/chuwi-scatola-nera.sh \
    $(CHUWI_SCATOLA_NERA_PATH)/init.scatola-nera.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.scatola-nera.rc

# Nelle immagini AMICI (CHUWI_IMMAGINE_AMICI=true, F5 di R-F) la scatola nera resta ma invisibile: niente app e riquadro
# Segnalibro, niente overlay, niente permesso del microfono (l'app non c'e'). Servizio, script, regola init e regole
# SELinux restano; tinycap/tinymix/tinypcminfo restano (tinymix e' nella fotografia periodica; sono strumenti di AOSP, senza icona).
ifneq ($(CHUWI_IMMAGINE_AMICI),true)
PRODUCT_PACKAGES += \
    ScatolaNeraSegnalibro \
    chuwi_overlay_scatola_nera_qs \
    default_permissions_org.chuwiandroid.scatolanera
endif

PRODUCT_PACKAGES += \
    tinycap \
    tinymix \
    tinypcminfo
else
PRODUCT_VENDOR_PROPERTIES += ro.vendor.chuwi.scatola_nera=0
endif
endif
