#
# CHUWI-ANDROID - frammento "live" (binario 2-A): collegamento di userdata (zram, creata dallo
# stadio zero in live/stadio-zero/) a /dev/block/by-name/userdata. Il resto della live (stadio
# zero, immagine) non entra nella build di AOSP: sta in live/.
#
PRODUCT_COPY_FILES += \
    device/chuwiandroid/x86_64/live/live.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/live.rc
