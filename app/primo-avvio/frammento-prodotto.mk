# Frammento di prodotto di app/primo-avvio: la maschera di primo avvio nell'immagine.
# Raccolto da solo dal prodotto principale (vedi device/raccolta.mk) da vendor/chuwiandroid/primo-avvio/.
#
# Interruttore: CHUWI_PRIMO_AVVIO (ambiente o riga di comando). Predefinito 0: la maschera NON entra
# nell'immagine finche' il resto del progetto (prove automatiche che partono da dati puliti, come
# prova-esc.sh: barra di stato e pannelli restano spenti finche' DEVICE_PROVISIONED vale 0) non e'
# pronto ad avviarsi con la maschera; allora si cambia il predefinito a 1 (questa sola riga).
#   CHUWI_PRIMO_AVVIO=1 script/compila.sh ...   -> immagine con la maschera
# Con la maschera, PrimoAvvio dichiara "overrides: [Provision]" (Android.bp): Provision di AOSP, che il
# prodotto elenca ancora tramite CHUWI_PACCHETTI_EXTRA, non viene installato (una sola app con la
# categoria SETUP_WIZARD). Il permesso privilegiato e' in org.chuwiandroid.primoavvio.xml (modulo
# privapp_whitelist_org.chuwiandroid.primoavvio, richiesto dall'app).
CHUWI_PRIMO_AVVIO ?= 0

ifeq ($(CHUWI_PRIMO_AVVIO),1)
PRODUCT_PACKAGES += PrimoAvvio
endif
