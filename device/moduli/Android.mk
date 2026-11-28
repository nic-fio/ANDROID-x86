#
# CHUWI-ANDROID - componente "moduli" (binario 1-D, fase 1.3): firmware Linux in /vendor/firmware.
#
# Il pacchetto linux-firmware (versione fissata in kernel/prepara-per-aosp.sh) sta, già
# installato e non compresso, in device/chuwiandroid/x86_64/prebuilt/moduli/firmware/ (generato sul
# server, non in git). Va copiato com'è, con i suoi collegamenti simbolici (circa 2900 alias):
# PRODUCT_COPY_FILES li seguirebbe e duplicherebbe i file (da 2,1 a 4,5 GB) e non accetta i nomi con
# spazi (8 file brcm di schede particolari). Perciò un solo modulo, il cui file è un marcatore
# (firmware.stamp: versione e impronta del pacchetto, che finisce in /vendor/firmware/ come
# .chuwi-linux-firmware) e il cui comando dopo l'installazione copia tutta la cartella.
# Il kernel li trova da solo (firmware_class.path=/vendor/firmware, moduli/cmdline.txt).
# Il modulo entra nell'immagine con PRODUCT_PACKAGES (frammento-prodotto.mk).
#

LOCAL_PATH := $(call my-dir)

CHUWI_FIRMWARE_PREBUILT := $(LOCAL_PATH)/../prebuilt/moduli

ifneq ($(wildcard $(CHUWI_FIRMWARE_PREBUILT)/firmware.stamp),)
include $(CLEAR_VARS)
LOCAL_MODULE := chuwi-linux-firmware
LOCAL_MODULE_CLASS := ETC
LOCAL_MODULE_TAGS := optional
LOCAL_VENDOR_MODULE := true
LOCAL_MODULE_PATH := $(TARGET_OUT_VENDOR)/firmware
LOCAL_MODULE_STEM := .chuwi-linux-firmware
LOCAL_SRC_FILES := ../prebuilt/moduli/firmware.stamp
LOCAL_POST_INSTALL_CMD := \
    find $(TARGET_OUT_VENDOR)/firmware -mindepth 1 ! -name .chuwi-linux-firmware -delete; \
    cp -a $(CHUWI_FIRMWARE_PREBUILT)/firmware/. $(TARGET_OUT_VENDOR)/firmware/
include $(BUILD_PREBUILT)
endif
