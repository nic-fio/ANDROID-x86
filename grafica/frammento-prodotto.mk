# Frammento di prodotto della grafica (binario 1-F): catena
#   driver Vulkan di Mesa (intel / radeon / nouveau) o SwiftShader (pastel)
#   -> ANGLE (OpenGL ES) -> HWUI e RenderEngine (skiagl) -> minigbm -> drm_hwcomposer.
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
# Le proprieta' che dipendono dalla scheda non stanno qui: le imposta all'avvio il servizio
# chuwi-gpu-scelta (scelta/chuwi-gpu-scelta.rc).

GRAFICA_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

# ANGLE come fornitore di OpenGL ES di sistema (persist.graphics.egl=angle). Le tre librerie
# libEGL_angle / libGLESv1_CM_angle / libGLESv2_angle sono gia' in base_system.mk.
$(call inherit-product, $(SRC_TARGET_DIR)/product/angle_default.mk)

# Driver Vulkan software (SwiftShader), ripiego quando non c'e' una scheda supportata.
# Driver Vulkan di Mesa compilati a parte (compila-mesa.sh): l'elenco di quelli davvero
# prodotti lo scrive lo script in prebuilt/pacchetti.mk (generato, non in git).
PRODUCT_PACKAGES += vulkan.pastel
-include $(GRAFICA_PATH)/prebuilt/pacchetti.mk

# Memoria grafica (gralloc AIDL + mapper stable-c) e schermo (drm_hwcomposer HWC3).
PRODUCT_PACKAGES += \
    android.hardware.graphics.allocator-service.minigbm \
    mapper.minigbm \
    android.hardware.composer.hwc3-service.drm

# Scelta della scheda all'avvio.
PRODUCT_PACKAGES += chuwi-gpu-scelta

# Livello di OpenGL ES dichiarato: 3.1 (ANGLE sopra SwiftShader, il caso piu' limitato).
PRODUCT_VENDOR_PROPERTIES += ro.opengles.version=196609
