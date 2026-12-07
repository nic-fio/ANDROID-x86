#
# CHUWI-ANDROID - componente "diagnosi" (binario 2-C, fase 2.2): parte PRODUCT_*.
# Raccolto da solo da device/chuwiandroid/x86_64/chuwiandroid_x86_64.mk. Il componente sta in
# live/diagnosi/ e sincronizza.sh lo porta in vendor/chuwiandroid/diagnosi/ (da fare: vedi il
# rapporto del binario 2-C). Le regole SELinux (cartella sepolicy/) le aggancia da sola la raccolta.
#
# Porta nell'immagine il servizio di diagnosi: attivo solo con chuwi.diagnosi=1 sulla riga di comando.
#
CHUWI_DIAGNOSI_PATH := vendor/chuwiandroid/diagnosi

# Solo nelle build di sviluppo (userdebug/eng): il servizio gira nel dominio "su", che in una build "user" non e' usabile,
# e raccoglie kmsg e logcat per mandarli in rete: in "user" non deve esserci nemmeno lo script (come scatola nera e diagnostica).
ifneq ($(TARGET_BUILD_VARIANT),user)
PRODUCT_COPY_FILES += \
    $(CHUWI_DIAGNOSI_PATH)/chuwi-diagnosi.sh:$(TARGET_COPY_OUT_VENDOR)/bin/chuwi-diagnosi.sh \
    $(CHUWI_DIAGNOSI_PATH)/init.diagnosi.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/init.diagnosi.rc
endif
