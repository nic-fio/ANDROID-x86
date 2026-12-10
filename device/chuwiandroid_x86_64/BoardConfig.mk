#
# CHUWI-ANDROID - configurazione della scheda (BOARD_*) del dispositivo generico x86_64.
#
# Questo file sta in una sottocartella col nome di TARGET_DEVICE perché
# build/make/core/board_config.mk cerca device/*/<TARGET_DEVICE>/BoardConfig.mk (profondità
# massima 4) e il nome "x86_64" sarebbe ambiguo con device/generic/x86_64.
#
# Frammenti: alla fine vengono incluse da sole, in ordine alfabetico, le copie di
#     device/chuwiandroid/x86_64/*/frammento-board.mk
#     vendor/chuwiandroid/*/frammento-board.mk
# (variabili BOARD_*; stesso schema di frammento-prodotto.mk, vedi chuwiandroid_x86_64.mk;
# CHUWI_COMPONENTI_ESCLUSI vale anche qui, vedi raccolta.mk).
#

include device/chuwiandroid/x86_64/raccolta.mk

# --- Processore: x86-64 di base, senza istruzioni opzionali (generico per costruzione) ----
TARGET_CPU_ABI := x86_64
TARGET_ARCH := x86_64
TARGET_ARCH_VARIANT := x86_64
TARGET_2ND_ARCH_VARIANT := x86_64

# Base comune dei prodotti "generici" di AOSP (stessa di goldfish): sistema ext4, partizione
# metadata, nessun kernel compilato da AOSP (arriva da kernel-aosp-*.mk, poi dalla fase 1.2).
include build/make/target/board/BoardConfigGsiCommon.mk

TARGET_BOOTLOADER_BOARD_NAME := chuwiandroid
NUM_FRAMEBUFFER_SURFACE_BUFFERS := 3

# --- Niente verified boot (analisi/g-kernel.md: "niente AVB al primo giro") ----------------
BOARD_AVB_ENABLE := false
BOARD_AVB_ROLLBACK_INDEX :=
BOARD_AVB_BOOT_KEY_PATH :=
BOARD_AVB_BOOT_ALGORITHM :=
BOARD_AVB_BOOT_ROLLBACK_INDEX :=
BOARD_AVB_BOOT_ROLLBACK_INDEX_LOCATION :=
BOARD_AVB_SYSTEM_KEY_PATH :=
BOARD_AVB_SYSTEM_ALGORITHM :=
BOARD_AVB_SYSTEM_ROLLBACK_INDEX :=
BOARD_AVB_SYSTEM_ROLLBACK_INDEX_LOCATION :=
BOARD_AVB_SYSTEM_ADD_HASHTREE_FOOTER_ARGS :=

# --- Immagini ----------------------------------------------------------------------------
# Le immagini non sono "sparse": QEMU e gli strumenti di scrittura le leggono come sono.
TARGET_USERIMAGES_SPARSE_EXT_DISABLED := true
TARGET_USERIMAGES_SPARSE_F2FS_DISABLED := true

# Nessun doppio slot (A/B): la live non ha la doppia serie di partizioni; il boot HAL
# "da telefono" non si dichiara (FATTIBILITA.md voce b).
AB_OTA_UPDATER := none
AB_OTA_PARTITIONS :=
BOARD_USES_SYSTEM_OTHER_ODEX :=

# Partizioni dinamiche dentro "super". La capienza è una soglia per l'immagine intera di AOSP
# (il riferimento ne richiede 2,5 GiB), non legata a una macchina; si può alzare dalla riga di
# comando con CHUWIANDROID_DYNAMIC_PARTITIONS_SIZE (in byte) e va scesa dalla fase 1.6.
# 2026-12-04: da 3 a 3,5 GiB. Con Chromium (app/browser, circa +125 MB compressi in erofs) il margine
# sui 3 GiB sarebbe stato di una quindicina di MB.
CHUWIANDROID_DYNAMIC_PARTITIONS_SIZE ?= 3758096384
BOARD_BUILD_SUPER_IMAGE_BY_DEFAULT := true
# "super" = gruppo + 8 MiB di metadati (stesso schema di goldfish).
BOARD_SUPER_PARTITION_SIZE := $(shell expr $(CHUWIANDROID_DYNAMIC_PARTITIONS_SIZE) + 8388608)
BOARD_SUPER_PARTITION_GROUPS := chuwiandroid_dynamic_partitions
BOARD_CHUWIANDROID_DYNAMIC_PARTITIONS_SIZE := $(CHUWIANDROID_DYNAMIC_PARTITIONS_SIZE)
BOARD_CHUWIANDROID_DYNAMIC_PARTITIONS_PARTITION_LIST := \
    system \
    system_dlkm \
    system_ext \
    product \
    vendor

# File system delle partizioni di sola lettura: erofs (compresso). Misurato il 2026-11-28 con
# kernel 7.3, moduli e firmware Linux: con ext4 le partizioni occupano circa 3,6 GiB (non entrano
# nei 3 GiB di super), con erofs circa 2,9 GiB, e l'avvio regge. Per tornare a ext4 basta questa
# variabile, insieme a una CHUWIANDROID_DYNAMIC_PARTITIONS_SIZE più grande.
BOARD_EROFS_PCLUSTER_SIZE ?= 16384
CHUWIANDROID_RO_PARTITION_FS ?= erofs
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := $(CHUWIANDROID_RO_PARTITION_FS)
BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE := $(CHUWIANDROID_RO_PARTITION_FS)
TARGET_COPY_OUT_PRODUCT := product
BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE := $(CHUWIANDROID_RO_PARTITION_FS)
TARGET_COPY_OUT_SYSTEM_EXT := system_ext
BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE := $(CHUWIANDROID_RO_PARTITION_FS)
BOARD_USES_SYSTEM_DLKMIMAGE := true
BOARD_SYSTEM_DLKMIMAGE_FILE_SYSTEM_TYPE := erofs
TARGET_COPY_OUT_SYSTEM_DLKM := system_dlkm

# Immagine dei dati preparata (primo avvio dei provini); il file system vero lo crea/controlla
# l'avvio (fstab: formattable).
BOARD_USERDATAIMAGE_PARTITION_SIZE := 1073741824
BOARD_FLASH_BLOCK_SIZE := 512

# vendor_boot (intestazione versione 4): ramdisk del fornitore con fstab e moduli di avvio.
# BOARD_INCLUDE_DTB_IN_BOOTIMG NON va definita, nemmeno a "false": build/make/core/Makefile:1038-1040
# usa "ifdef" e, se definita, pretende out/.../dtb.img (su x86 non c'è device tree) come
# dipendenza di vendor_boot.img (Makefile:1740). Non definita, il dtb non entra mai nel grafo.
BOARD_BOOT_HEADER_VERSION := 4
BOARD_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOT_HEADER_VERSION)
BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE := 0x06000000
BOARD_RAMDISK_USE_LZ4 := true

# --- Wi-Fi: solo i componenti standard (wpa_supplicant, hostapd, wificond) su nl80211, ------
# nessun HAL Wi-Fi del fornitore (FATTIBILITA.md voce b). Niente BOARD_WLAN_DEVICE.
BOARD_WPA_SUPPLICANT_DRIVER := NL80211
BOARD_HOSTAPD_DRIVER := NL80211
WPA_SUPPLICANT_VERSION := VER_0_8_X

# --- Kernel: per ora quello già pronto di AOSP (sostituito dalla fase 1.2) -----------------
ifeq ($(call chuwi-ha-frammento,moduli),)
include $(CHUWI_DEVICE_DIR)/kernel-aosp-board.mk
endif

# --- Manifest VINTF, regole SELinux, frammenti --------------------------------------------
DEVICE_MANIFEST_FILE += $(CHUWI_DEVICE_DIR)/manifest.xml
DEVICE_MANIFEST_FILE += $(call chuwi-raccogli,manifest/*.xml)

BOARD_VENDOR_SEPOLICY_DIRS += $(CHUWI_DEVICE_DIR)/sepolicy
BOARD_VENDOR_SEPOLICY_DIRS += $(call chuwi-raccogli,sepolicy)
# Etichette della grafica software di partenza: stessa condizione di grafica-software.mk.
ifeq ($(call chuwi-ha-frammento,grafica),)
BOARD_VENDOR_SEPOLICY_DIRS += $(CHUWI_DEVICE_DIR)/sepolicy-grafica-software
endif

# Regole sui tipi PRIVATI della piattaforma (es. system_suspend), che il vendor non puo' nominare:
# come goldfish e cuttlefish, vanno nelle regole private di system_ext.
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += $(CHUWI_DEVICE_DIR)/sepolicy-system-ext/private
# Regole private di system_ext dei componenti (oggi: la proprieta' di richiesta della Diagnostica): spariscono col componente.
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += $(call chuwi-raccogli,sepolicy-system-ext/private)

include $(call chuwi-raccogli,frammento-board.mk)
