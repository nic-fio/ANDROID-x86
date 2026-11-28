# Frammento di board della grafica (binario 1-F).
# Raccolto da solo dal file di board principale (device/chuwiandroid/x86_64).
# Le regole SELinux sono in sepolicy/ (le raccoglie il device).

# minigbm: variante "x86" (backend Intel i915 e xe nativi; per AMD, nouveau, virtio e schermo di
# base valgono i backend lineari). Il valore "x86" lo aggiunge la patch
# patch/0001-minigbm-piattaforma-x86.patch a external/minigbm/Android.bp.
$(call soong_config_set,minigbm,platform,x86)
