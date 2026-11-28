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

# Memoria grafica (gralloc AIDL + mapper stable-c) e schermo (drm_hwcomposer HWC3, nell'APEX
# com.android.hardware.graphics.composer.drm_hwcomposer come in Cuttlefish: porta con se' rc,
# manifest VINTF e file_contexts; provata nella fase 1.1).
PRODUCT_PACKAGES += \
    android.hardware.graphics.allocator-service.minigbm \
    mapper.minigbm \
    com.android.hardware.graphics.composer.drm_hwcomposer

# Scelta della scheda all'avvio.
PRODUCT_PACKAGES += chuwi-gpu-scelta

# SwiftShader genera codice macchina al volo: serve memoria eseguibile anonima (system_server
# compreso; lo abilita questa variabile nella policy di AOSP).
PRODUCT_REQUIRES_INSECURE_EXECMEM_FOR_SWIFTSHADER := true

# Schermo senza colore esteso, HDR, gestione del colore ne' contenuti protetti (come goldfish):
# valgono per ogni scheda, sono la configurazione piu' semplice e portabile. Senza queste
# proprieta' drm_hwcomposer dichiara il colore esteso e HWUI scrive "Device claims wide gamut
# support, cannot find matching config" (prova 1.1). La sfocatura dello sfondo dipende dal
# driver (su CPU e' costosa e blocca SurfaceFlinger): la imposta init (scelta/chuwi-gpu-scelta.rc).
# Formato del buffer di composizione: 5 = BGRA_8888 (DRM ARGB8888), il formato che ogni piano KMS
# accetta (virtio-gpu, bochs e simpledrm non hanno ABGR8888, che sarebbe il RGBA_8888 predefinito:
# ADDFB2 fallisce e lo schermo resta nero). Vale per ogni scheda; il resto lo fa la patch 0003
# (ARGB8888 -> XRGB8888 sui piani senza alfa). Provato: SurfaceFlinger aborta se e' il HWC a
# cambiare il formato a meta' avvio (ClientTargetProperty); questa proprieta' vale da subito.
PRODUCT_VENDOR_PROPERTIES += \
    ro.surface_flinger.has_HDR_display=false \
    ro.surface_flinger.has_wide_color_display=false \
    ro.surface_flinger.use_color_management=false \
    ro.surface_flinger.protected_contents=false \
    ro.surface_flinger.default_composition_pixel_format=5

# Livello di OpenGL ES dichiarato: 3.1 (ANGLE sopra SwiftShader, il caso piu' limitato).
PRODUCT_VENDOR_PROPERTIES += ro.opengles.version=196609

PRODUCT_SYSTEM_EXT_PROPERTIES += service.sf.prime_shader_cache=0

# Vulkan dichiarato come il minimo comune dei quattro driver (decisione della sessione
# principale): livello 1, versione 1.3, compute 0. ro.cpuvulkan.version e
# ro.vendor.hwc.drm.present_fence_not_reliable dipendono dal driver scelto: le imposta init
# all'avvio (scelta/chuwi-gpu-scelta.rc).
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.vulkan.level-1.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.level.xml \
    frameworks/native/data/etc/android.hardware.vulkan.compute-0.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.compute.xml \
    frameworks/native/data/etc/android.hardware.vulkan.version-1_3.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.version.xml
