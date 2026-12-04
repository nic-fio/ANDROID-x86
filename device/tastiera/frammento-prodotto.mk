# Tasto Esc come "indietro": mappe dei tasti generate da quelle di AOSP (vedi Android.bp).
PRODUCT_PACKAGES += chuwi_keychars_esc_indietro

# Tastiera a schermo sui tablet: servizio di scelta all'avvio (tastiera_scelta.c: riduce la i8042 ai tasti di sistema), regola rc e sepolicy/.
PRODUCT_PACKAGES += chuwi-tastiera-scelta
