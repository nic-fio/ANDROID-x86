# Frammento di prodotto di app/vlc: VLC per Android e spezzone di prova (Big Buck Bunny) solo nelle
# build di sviluppo (userdebug/eng). Raccolto da solo dal prodotto principale (vedi device/raccolta.mk)
# da vendor/chuwiandroid/vlc/. Vedi LEGGIMI.md.
#
# I file scaricati stanno in prebuilt/ (non in git, preparati da scarica-vlc.sh). Se mancano, la build
# prosegue senza VLC e senza spezzone (avviso): non e' un errore per chi non lavora su questo.
# Nelle build "user" non entra nulla.

VLC_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

ifneq ($(TARGET_BUILD_VARIANT),user)
ifneq ($(wildcard $(VLC_PATH)/prebuilt/Android.bp),)
PRODUCT_PACKAGES_DEBUG += \
    VLC \
    chuwi-prova-video.rc
PRODUCT_COPY_FILES += \
    $(VLC_PATH)/prebuilt/Big_Buck_Bunny_prova_1080p.mp4:$(TARGET_COPY_OUT_PRODUCT)/media/prova/Big_Buck_Bunny_prova_1080p.mp4
else
$(warning app/vlc: manca prebuilt/ ($(VLC_PATH)): lanciare scarica-vlc.sh sul server; VLC e il file di prova non entrano nell'immagine)
endif
endif
