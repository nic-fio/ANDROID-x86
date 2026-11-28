#
# CHUWI-ANDROID - grafica di partenza: SOFTWARE (SwiftShader) sullo schermo di base.
# Ricetta del modo "guest_swiftshader" di cuttlefish (analisi/e-grafica.md, punti 3 e 7):
# ANGLE come OpenGL ES di sistema sopra Vulkan, driver Vulkan SwiftShader (vulkan.pastel),
# gralloc minigbm, composizione con drm_hwcomposer.
#
# Questo file entra solo se NON esiste vendor/chuwiandroid/grafica/frammento-prodotto.mk:
# quando arriva il componente grafica (binario 1-F) è lui a definire tutto, compreso il ripiego
# software (le proprietà ro.hardware.* si possono scrivere una volta sola).
# Da provare in QEMU (fase 1.1): con schermo virtio-gpu/di base minigbm potrebbe richiedere le
# modifiche piccole previste dalla voce e di FATTIBILITA.md (lavoro di 1-F).
#

# OpenGL ES di sistema = ANGLE (le librerie sono già in base_system.mk).
$(call inherit-product, $(SRC_TARGET_DIR)/product/angle_default.mk)

PRODUCT_PACKAGES += \
    vulkan.pastel \
    android.hardware.graphics.allocator-service.minigbm \
    mapper.minigbm \
    com.android.hardware.graphics.composer.drm_hwcomposer

# SwiftShader genera codice macchina al volo: serve memoria eseguibile anonima.
PRODUCT_REQUIRES_INSECURE_EXECMEM_FOR_SWIFTSHADER := true

# ro.cpuvulkan.version = Vulkan 1.3 (codifica VK_MAKE_API_VERSION(0,1,3,0));
# ro.opengles.version = OpenGL ES 3.2 (0x00030002): quanto offre ANGLE sopra SwiftShader.
# Senza fence di presentazione affidabili (software): come cuttlefish.
PRODUCT_VENDOR_PROPERTIES += \
    ro.hardware.vulkan=pastel \
    ro.hardware.gralloc=minigbm \
    ro.cpuvulkan.version=4206592 \
    ro.opengles.version=196610 \
    ro.vendor.hwc.drm.present_fence_not_reliable=true

PRODUCT_SYSTEM_EXT_PROPERTIES += \
    service.sf.prime_shader_cache=0

PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.hardware.vulkan.level-1.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.level.xml \
    frameworks/native/data/etc/android.hardware.vulkan.compute-0.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.compute.xml \
    frameworks/native/data/etc/android.hardware.vulkan.version-1_3.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.vulkan.version.xml
