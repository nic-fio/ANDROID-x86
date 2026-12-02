#
# CHUWI-ANDROID - frammento "live" (binario 2-A): fstab della live e regola che lo monta al posto
# di quello del disco (solo con androidboot.chuwi_live=1). Lo stadio zero e l'immagine live non entrano
# nella build di AOSP: stanno in live/.
#
PRODUCT_COPY_FILES += \
    device/chuwiandroid/x86_64/live/live.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/live.rc \
    device/chuwiandroid/x86_64/live/fstab.live:$(TARGET_COPY_OUT_VENDOR)/etc/fstab.live
