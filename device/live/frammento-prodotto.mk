#
# CHUWI-ANDROID - frammento "live" (binario 2-A): regola che collega userdata (zram, creata dallo
# stadio zero) a /dev/block/by-name/userdata, solo con androidboot.chuwi_live=1. Lo stadio zero e
# l'immagine live non entrano nella build di AOSP: stanno in live/.
#
PRODUCT_COPY_FILES += \
    device/chuwiandroid/x86_64/live/live.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/live.rc
