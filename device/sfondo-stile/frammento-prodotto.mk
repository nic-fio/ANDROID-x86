# Sfondo e stile (binari 4-H2 e 4-H3): ThemePicker di AOSP (include WallpaperPicker2, di cui prende il posto:
# "overrides" in packages/apps/ThemePicker/Android.bp; come in build/make/target/product/aosp_product.mk), il suo
# file dei permessi privilegiati (android.software.theme_picker.xml, "required" di ThemePicker) e i due pezzi
# nostri di device/sfondo-stile/Android.bp: sfondi preinstallati (Electric Blue) e colori predefiniti.
# Electric Blue e' selezionabile ma NON predefinito: nessuna proprieta' o overlay lo applica.
PRODUCT_PACKAGES += \
    ThemePicker \
    ChuwiSfondi \
    ChuwiTemiStub
