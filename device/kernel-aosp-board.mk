#
# CHUWI-ANDROID - kernel PROVVISORIO: quello già pronto fornito da AOSP (prebuilts/qemu-kernel),
# lo stesso che usa goldfish. Parte BOARD_* (la parte PRODUCT_* è in kernel-aosp-prodotto.mk).
# Si toglie alla fase 1.2, quando arriva il nostro kernel 7.3 col suo frammento-board.mk.
#
# Il kernel pronto è fatto per macchine virtuali: ha i driver virtio come moduli. Qui si
# elencano i moduli come fa goldfish (board/kernel/x86_64.mk), senza quelli specifici
# dell'emulatore Android (goldfish_*), che qui non servono.
#

TARGET_KERNEL_USE ?= 6.12
CHUWI_KERNEL_ARTIFACTS_PATH := prebuilts/qemu-kernel/x86_64/$(TARGET_KERNEL_USE)
CHUWI_KERNEL_GKI_MODULES_PATH := $(CHUWI_KERNEL_ARTIFACTS_PATH)/gki_modules
CHUWI_KERNEL_VIRTUAL_MODULES_PATH := $(CHUWI_KERNEL_ARTIFACTS_PATH)/goldfish_modules

# Moduli necessari già nel ramdisk di avvio (disco virtio, numeri casuali).
CHUWI_RAMDISK_VIRTUAL_MODULES := \
    virtio_dma_buf.ko \
    virtio-rng.ko
CHUWI_RAMDISK_GKI_MODULES := \
    virtio_blk.ko \
    virtio_console.ko \
    virtio_pci.ko \
    virtio_pci_legacy_dev.ko \
    virtio_pci_modern_dev.ko \
    vmw_vsock_virtio_transport.ko

BOARD_SYSTEM_KERNEL_MODULES := $(wildcard $(CHUWI_KERNEL_GKI_MODULES_PATH)/*.ko)
BOARD_VENDOR_RAMDISK_KERNEL_MODULES := \
    $(wildcard $(patsubst %,$(CHUWI_KERNEL_VIRTUAL_MODULES_PATH)/%,$(CHUWI_RAMDISK_VIRTUAL_MODULES))) \
    $(wildcard $(patsubst %,$(CHUWI_KERNEL_GKI_MODULES_PATH)/%,$(CHUWI_RAMDISK_GKI_MODULES)))
BOARD_VENDOR_KERNEL_MODULES := \
    $(filter-out $(BOARD_VENDOR_RAMDISK_KERNEL_MODULES) $(wildcard $(CHUWI_KERNEL_VIRTUAL_MODULES_PATH)/goldfish_*.ko),\
                 $(wildcard $(CHUWI_KERNEL_VIRTUAL_MODULES_PATH)/*.ko))

# Moduli che non vanno caricati da soli (vkms occuperebbe /dev/dri/card0).
BOARD_VENDOR_KERNEL_MODULES_BLOCKLIST_FILE := $(CHUWI_DEVICE_DIR)/kernel-aosp-blocklist.txt

# Regole SELinux di dlkm_loader (servizio provvisorio che carica i moduli).
BOARD_VENDOR_SEPOLICY_DIRS += $(CHUWI_DEVICE_DIR)/sepolicy-kernel-aosp
