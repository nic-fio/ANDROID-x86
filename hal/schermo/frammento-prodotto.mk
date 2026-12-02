# Frammento di prodotto di schermo e tocco (binario 2-E, fase 2.5).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
# Densita' e orientamento li sceglie all'avvio il servizio chuwi-schermo-scelta (nessun valore
# scritto a mano: ro.sf.lcd_density e le altre li imposta init, vedi chuwi-schermo-scelta.rc).

SCHERMO_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

PRODUCT_PACKAGES += chuwi-schermo-scelta

# SPECIFICO DEL CHUWI Hi10 X1: unico file di configurazione di input legato a un modello (vedi il
# commento nel file). Nessun effetto su altri dispositivi.
PRODUCT_COPY_FILES += \
    $(SCHERMO_PATH)/idc/Vendor_1234_Product_abcd.idc:$(TARGET_COPY_OUT_VENDOR)/usr/idc/Vendor_1234_Product_abcd.idc
