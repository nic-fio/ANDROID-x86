#
# CHUWI-ANDROID - elenco dei prodotti del dispositivo generico x86_64.
# Sui sorgenti AOSP questa cartella sta in device/chuwiandroid/x86_64/ (la copia script/sincronizza.sh).
#

PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/chuwiandroid_x86_64.mk

# Compare nel menu di "lunch" / "compila.sh --elenco".
COMMON_LUNCH_CHOICES := \
    chuwiandroid_x86_64-aosp_current-userdebug
