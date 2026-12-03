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
#
# gralloc.minigbm e' il modulo gralloc0 di minigbm (nome "CrOS Gralloc"), scelto da libhardware
# con ro.hardware.gralloc=minigbm (lo scrive chuwi-gpu-scelta.rc). Serve ai driver Vulkan di
# Mesa: u_gralloc_cros_api.c lo interroga (perform, GRALLOC_DRM_GET_BUFFER_INFO) per avere
# modifier, offset e stride veri dei buffer. Senza, Mesa cade nel ripiego "fallback" che
# riporta modifier sconosciuto, e ANV rifiuta ogni buffer (VK_ERROR_INVALID_EXTERNAL_HANDLE,
# anv_android.c): schermo nero sulle Intel (binario 2-H). Usa le stesse librerie del mapper,
# quindi lo stesso stato dei buffer.
PRODUCT_PACKAGES += \
    android.hardware.graphics.allocator-service.minigbm \
    mapper.minigbm \
    gralloc.minigbm \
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
# Il buffer di composizione resta RGBA_8888 (Skia/ANGLE non importano altri formati): sui piani
# senza ABGR8888 (virtio-gpu, bochs, simpledrm) ci pensa la patch 0003 di drm_hwcomposer.
PRODUCT_VENDOR_PROPERTIES += \
    ro.surface_flinger.has_HDR_display=false \
    ro.surface_flinger.has_wide_color_display=false \
    ro.surface_flinger.use_color_management=false \
    ro.surface_flinger.protected_contents=false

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
