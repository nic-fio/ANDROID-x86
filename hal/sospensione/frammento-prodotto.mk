# Frammento di prodotto della sospensione (binario 3-F, passo 3.6).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# La sospensione vera la fanno gia' android.system.suspend e il servizio di alimentazione di AOSP
# (device/hal.mk: com.android.hardware.power). Qui solo chuwi-sospensione, che sceglie il modo
# (s2idle/deep), abilita le sorgenti di risveglio e spegne il Bluetooth quando non c'e' nessun adattatore.

SOSPENSIONE_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

PRODUCT_PACKAGES += chuwi-sospensione
