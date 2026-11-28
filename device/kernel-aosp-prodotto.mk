#
# CHUWI-ANDROID - kernel PROVVISORIO di AOSP: parte PRODUCT_* (la parte BOARD_* è in
# kernel-aosp-board.mk). Si toglie alla fase 1.2.
#

# Il dispositivo non dichiara i requisiti VINTF del kernel (vale anche per il kernel 7.3 della
# fase 1.2, che è fuori dalle combinazioni provate da Google; analisi/g-kernel.md).
PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false

TARGET_KERNEL_USE ?= 6.12
CHUWI_KERNEL_ARTIFACTS_PATH := prebuilts/qemu-kernel/x86_64/$(TARGET_KERNEL_USE)

# Prodotti di compilazione che servono al banco di prova (binario 1-B), nella cartella
# out/target/product/chuwiandroid_x86_64/:
#   kernel               il kernel (bzImage) pronto di AOSP (nome cercato da avvio-qemu.sh)
#   kernel_cmdline.txt   righe base della riga di comando del kernel (vedi cmdline.txt)
# Ramdisk e dischi: li producono già la build standard (ramdisk.img, vendor_ramdisk.img,
# super.img, userdata.img); le immagini *-qemu.img sono di goldfish e qui non si fanno.
# Il fstab sta sia nel ramdisk del fornitore (primo stadio dell'avvio) sia in /vendor/etc.
PRODUCT_COPY_FILES += \
    $(CHUWI_KERNEL_ARTIFACTS_PATH)/kernel-$(TARGET_KERNEL_USE):kernel \
    $(CHUWI_DEVICE_DIR)/cmdline.txt:kernel_cmdline.txt \
    $(CHUWI_DEVICE_DIR)/fstab.chuwiandroid:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/first_stage_ramdisk/fstab.chuwiandroid \
    $(CHUWI_DEVICE_DIR)/fstab.chuwiandroid:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.chuwiandroid

# Carica i moduli del kernel elencati in BOARD_VENDOR_KERNEL_MODULES (con il kernel pronto
# servono per virtio-gpu, virtio-net, virtio-input, ...). Passa al caricamento automatico
# per hardware trovato con la fase 1.3.
PRODUCT_PACKAGES += dlkm_loader
PRODUCT_COPY_FILES += \
    $(CHUWI_DEVICE_DIR)/kernel-aosp.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/kernel-aosp.rc
