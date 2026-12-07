# Frammento di prodotto di libcamera (binario 5-B, fase 5.2). Vedi LEGGIMI.md.
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# libcamera e i suoi moduli Soong esistono solo dopo prepara-libcamera.sh, che scrive prebuilt/ (non in git): senza
# quella cartella il frammento non aggiunge nulla e la build non cambia. Le etichette e le regole SELinux (sepolicy/)
# e le regole dei nodi (hal/webcam/ueventd.rc) sono sempre presenti.
#
# PACCHETTI NUOVI: nessuno e' un apk, un apex o un servizio in bin/hw, quindi il controllo dei pacchetti
# (script/prove/controllo-pacchetti.sh) non ha voci da aggiungere all'elenco approvato; sono librerie e dati sotto /vendor,
# la cui provenienza il controllo verifica da solo (codice nostro, sorgenti presenti). Proposta in device/pacchetti.

LIBCAMERA_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

ifneq ($(wildcard $(LIBCAMERA_PATH)/prebuilt/Android.bp),)
# Librerie, moduli IPA (caricati con dlopen, quindi non arrivano da soli come dipendenza) e loro dati.
PRODUCT_PACKAGES += \
    libcamera \
    libcamera-base \
    ipa_softisp \
    ipa_vimc \
    chuwi-libcamera-dati-softisp \
    chuwi-libcamera-dati-vimc

# Strumento da riga di comando (cam) e servizio di prova: solo build di sviluppo (userdebug/eng).
PRODUCT_PACKAGES_DEBUG += \
    libcamera-cam
endif
