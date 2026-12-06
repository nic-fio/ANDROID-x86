# App di base (binario 4-C, fase 4.3): vedi LEGGIMI.md. Niente pacchetti in piu': un overlay di prodotto per
# Impostazioni (diventa Settings__<prodotto>__auto_generated_rro_product.apk, gia' ammesso) e un file sysconfig.
PRODUCT_PACKAGE_OVERLAYS += device/chuwiandroid/x86_64/app-base/overlay
PRODUCT_COPY_FILES += \
    device/chuwiandroid/x86_64/app-base/sysconfig/chuwi-app-base.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/sysconfig/chuwi-app-base.xml
