# Finestre automatiche (binario 4-E, fase 4.5). Vedi device/desktop/LEGGIMI.md e patch-aosp/desktop/.
# Overlay con l'idoneita' dello schermo interno al desktop windowing (Android.bp, overlay/).
PRODUCT_PACKAGES += chuwi_overlay_desktop

# Regola di init del parametro di avvio androidboot.chuwi.finestre=sempre (system_ext, dominio init).
PRODUCT_PACKAGES += chuwi-finestre.rc

# Feature freeform: senza, il Shell non puo' creare le scrivanie (root task freeform rifiutato:
# "Can't create root task for unsupported windowingMode=5", SystemUI va in crash in loop; provato).
# Nessun prodotto di AOSP installa questo file (analisi/f-desktop.md).
PRODUCT_COPY_FILES += \
    frameworks/native/data/etc/android.software.freeform_window_management.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.freeform_window_management.xml
