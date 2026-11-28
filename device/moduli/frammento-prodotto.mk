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
#   /vendor/firmware       pacchetto linux-firmware, non compresso: una coppia di PRODUCT_COPY_FILES
#                          per file e per alias (firmware.list, generato da prepara-per-aosp.sh;
#                          cp segue gli alias e ext4_share_dup_blocks fa pagare i duplicati una
#                          volta sola). L'immagine di AOSP contiene solo i file installati da un
#                          modulo o da una copia: un Android.mk che copia la cartella dopo
#                          l'installazione NON basta (provato). Fuori restano i file con spazi nel
#                          nome (firmware.esclusi, circa 10 brcm di schede particolari).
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
    $(CHUWI_MODULI_PATH)/init.moduli.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.moduli.rc \
    $(CHUWI_DEVICE_DIR)/fstab.chuwiandroid:$(TARGET_COPY_OUT_VENDOR_RAMDISK)/first_stage_ramdisk/fstab.chuwiandroid \
    $(CHUWI_DEVICE_DIR)/fstab.chuwiandroid:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.chuwiandroid

CHUWI_FIRMWARE_ELENCO := $(shell cat $(CHUWI_MODULI_PREBUILT)/firmware.list)
ifeq ($(CHUWI_FIRMWARE_ELENCO),)
$(error Componente "moduli": $(CHUWI_MODULI_PREBUILT)/firmware.list vuoto o assente (lanciare kernel/prepara-per-aosp.sh, senza --senza-firmware))
endif
# I file che AOSP installa gia' coi suoi moduli di external/linux-firmware (sottoinsieme per le
# macchine comuni: i915, iwlwifi, mt79xx, rtl, ...) non sono in firmware.list: si prendono quei moduli.
PRODUCT_PACKAGES += $(shell cat $(CHUWI_MODULI_PREBUILT)/firmware.moduli-aosp)
PRODUCT_COPY_FILES += \
    $(CHUWI_MODULI_PREBUILT)/firmware.stamp:$(TARGET_COPY_OUT_VENDOR)/firmware/.chuwi-linux-firmware \
    $(foreach f,$(CHUWI_FIRMWARE_ELENCO),$(CHUWI_MODULI_PREBUILT)/firmware/$(f):$(TARGET_COPY_OUT_VENDOR)/firmware/$(f))
