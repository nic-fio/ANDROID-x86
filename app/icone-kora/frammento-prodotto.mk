# Frammento di prodotto di app/icone-kora: il pacchetto con le icone del tema Kora (solo risorse), che il
# launcher usa tramite patch-aosp/launcher. Raccolto da solo dal prodotto principale (vedi device/raccolta.mk)
# da vendor/chuwiandroid/icone-kora/. Vedi LEGGIMI.md.
#
# Il pacchetto lo prepara scarica-kora.sh in prebuilt/ (non in git). Se manca, la build prosegue senza
# icone Kora (avviso): il launcher mostra le icone originali delle app.

ICONE_KORA_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

ifneq ($(wildcard $(ICONE_KORA_PATH)/prebuilt/Android.bp),)
PRODUCT_PACKAGES += ChuwiIconeKora
else
$(warning app/icone-kora: manca prebuilt/ ($(ICONE_KORA_PATH)): lanciare scarica-kora.sh sul server; l'immagine esce senza icone Kora)
endif
