#
# CHUWI-ANDROID - componente "moduli" (binario 1-D, fasi 1.2 e 1.3): parte PRODUCT_*.
# Raccolto da solo da device/chuwiandroid/x86_64/chuwiandroid_x86_64.mk (e dal suo test
# chuwi-ha-frammento, che lo usa per spegnere kernel-aosp-prodotto.mk).
#
# Porta nell'immagine:
#   kernel                 il nostro bzImage 7.3 (nome cercato da avvio-qemu.sh e dal bootloader)
#   kernel_cmdline.txt     riga di comando del kernel: la base di device/cmdline.txt più
#                          firmware_class.path (moduli/cmdline.txt)
#   /vendor/etc/ueventd.rc modalias_handling enabled: caricamento dei moduli per hardware trovato
#   /vendor/firmware       pacchetto completo linux-firmware, non compresso (Android.mk di questa
#                          cartella, modulo chuwi-linux-firmware)
# I moduli del kernel li installa il Makefile di AOSP da BOARD_VENDOR_KERNEL_MODULES
# (frammento-board.mk); niente dlkm_loader, che caricherebbe un elenco fisso.
#
# Le righe del fstab e il flag VINTF sono quelle di kernel-aosp-prodotto.mk: ci sono anche qui
# perché, quando quel file viene saltato, devono restare; le coppie identiche in
# PRODUCT_COPY_FILES si fondono da sole (build/make/core/Makefile:133-136).
#

include device/chuwiandroid/x86_64/moduli/percorsi.mk

PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false

PRODUCT_COPY_FILES += \
    $(CHUWI_MODULI_PREBUILT)/kernel:kernel \
    $(CHUWI_MODULI_PATH)/cmdline.txt:kernel_cmdline.txt \
    $(CHUWI_MODULI_PATH)/ueventd.rc:$(TARGET_COPY_OUT_VENDOR)/etc/ueventd.rc \
    $(CHUWI_DEVICE_DIR)/fstab.chuwiandroid:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/first_stage_ramdisk/fstab.chuwiandroid \
    $(CHUWI_DEVICE_DIR)/fstab.chuwiandroid:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.chuwiandroid

PRODUCT_PACKAGES += chuwi-linux-firmware
