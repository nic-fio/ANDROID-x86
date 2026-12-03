# Frammento di prodotto di schermo e tocco (binari 2-E e 2-J, fasi 2.3 e 2.5).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
# Densita' e orientamento li sceglie all'avvio il servizio chuwi-schermo-scelta (nessun valore
# scritto a mano: ro.sf.lcd_density e le altre li imposta init, vedi chuwi-schermo-scelta.rc).
# Il tocco non ha piu' file di configurazione per modello: segue da solo la rotazione di
# installazione del pannello (patch-aosp/tocco al framework).

SCHERMO_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

PRODUCT_PACKAGES += chuwi-schermo-scelta
