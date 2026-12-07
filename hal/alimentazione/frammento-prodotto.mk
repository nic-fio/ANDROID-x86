# Frammento di prodotto di batteria e alimentatore (passo 3.5, binario 3-E2).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# Servizio health nostro (hal/alimentazione/servizio), derivato dall'esempio di AOSP: al posto di
# android.hardware.health-service.example (tolto da device/hal.mk) con la correzione per i dispositivi
# senza alimentatore nel kernel. Vedi LEGGIMI.md.
PRODUCT_PACKAGES += android.hardware.health-service.chuwi
