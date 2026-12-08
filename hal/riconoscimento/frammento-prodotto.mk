# Frammento di prodotto del riconoscimento hardware (binario init-dev-config, PROTOTIPO di prova).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# init esegue il binario indicato da ro.vendor.init_dev_config.path in early-init, prima di
# apexd-bootstrap (system/core/rootdir/init.rc: exec_start init_dev_config).
PRODUCT_PACKAGES += chuwi_init_dev_config

PRODUCT_VENDOR_PROPERTIES += \
    ro.vendor.init_dev_config.path=/vendor/bin/chuwi_init_dev_config
