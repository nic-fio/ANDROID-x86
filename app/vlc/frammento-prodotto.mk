# Frammento di prodotto di app/vlc: VLC per Android in ogni variante (dal 2026-12-09, R-A9: prima solo
# nelle build di sviluppo) e, solo nelle build di sviluppo (userdebug/eng, non nell'immagine amici), lo spezzone di prova
# (Big Buck Bunny) con il suo .rc. Raccolto da solo dal prodotto principale (vedi device/raccolta.mk)
# da vendor/chuwiandroid/vlc/. Vedi LEGGIMI.md.
#
# I file scaricati stanno in prebuilt/ (non in git, preparati da scarica-vlc.sh). Se mancano, la build
# prosegue senza VLC e senza spezzone (avviso): non e' un errore per chi non lavora su questo.

VLC_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

ifneq ($(wildcard $(VLC_PATH)/prebuilt/Android.bp),)
PRODUCT_PACKAGES += VLC
# Dexpreopt (R-A10 punto 3): nessuna variabile (PRODUCT_DEX_PREOPT_MODULE_CONFIGS non arriva a dex2oat per un
# android_app_import). Vale il filtro predefinito di Soong ("quicken", per ART alias di "verify": nell'odex di VLC
# "compiler-filter = verify"): ART non verifica piu' VLC a ogni avvio (~1,2 s).
# Lo spezzone di prova e il suo .rc restano fuori dalle build "user" e dall'immagine da dare ad altri
# (CHUWI_IMMAGINE_AMICI=true, che e' userdebug: vedi device/chuwiandroid_x86_64.mk).
ifneq ($(TARGET_BUILD_VARIANT),user)
ifneq ($(CHUWI_IMMAGINE_AMICI),true)
PRODUCT_PACKAGES_DEBUG += chuwi-prova-video.rc
PRODUCT_COPY_FILES += \
    $(VLC_PATH)/prebuilt/Big_Buck_Bunny_prova_1080p.mp4:$(TARGET_COPY_OUT_PRODUCT)/media/prova/Big_Buck_Bunny_prova_1080p.mp4
endif
endif
else
$(warning app/vlc: manca prebuilt/ ($(VLC_PATH)): lanciare scarica-vlc.sh sul server; VLC e il file di prova non entrano nell'immagine)
endif
