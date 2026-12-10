#
# CHUWI-ANDROID - raccolta dei componenti (inclusa sia da chuwiandroid_x86_64.mk sia da
# chuwiandroid_x86_64/BoardConfig.mk, quindi stesso valore nelle due fasi di lettura).
#
# I componenti stanno in device/chuwiandroid/x86_64/<nome>/ e in vendor/chuwiandroid/<nome>/.
# CHUWI_COMPONENTI_ESCLUSI = elenco di nomi di componente (separati da spazio) da lasciar fuori da
# TUTTI i punti di raccolta (frammenti di prodotto e di board, sepolicy, manifest, test di
# presenza che spegne grafica-software.mk / audio-stub.mk): un componente escluso vale come
# assente, in entrambe le cartelle. Vuota in partenza; si passa dall'ambiente o dalla riga di
# comando, per esempio: CHUWI_COMPONENTI_ESCLUSI=grafica m ...
# Gli Android.bp di un componente escluso li legge comunque Soong.
#

CHUWI_DEVICE_DIR := device/chuwiandroid/x86_64
CHUWI_COMPONENTI_ESCLUSI ?=

# Variante di CONSEGNA (CHUWI_CONSEGNA=true, decisione dell'utente del 2026-12-10, R-A10): immagine per gli
# amici (CHUWI_IMMAGINE_AMICI=true: userdebug con adb chiuso, ro.adb.secure=1, niente spezzone video di prova)
# SENZA l'app Diagnostica e SENZA tutta la scatola nera. I due componenti si escludono interi: nessun frammento di
# prodotto, nessuna regola SELinux (tipi chuwi_nera_file e chuwi_rapporti_file), nessuna regola init, nessun
# overlay del riquadro Segnalibro. VLC e Firefox restano. La chiavetta senza chuwi-log e RAPPORTI la fa
# live/crea-immagine-live.sh --consegna.
ifeq ($(CHUWI_CONSEGNA),true)
CHUWI_IMMAGINE_AMICI := true
CHUWI_COMPONENTI_ESCLUSI += scatola-nera diagnostica
endif

# Nomi dei componenti non esclusi presenti nelle due cartelle.
chuwi-componenti-device = $(filter-out $(CHUWI_COMPONENTI_ESCLUSI),$(notdir $(patsubst %/,%,$(wildcard $(CHUWI_DEVICE_DIR)/*/))))
chuwi-componenti-vendor = $(filter-out $(CHUWI_COMPONENTI_ESCLUSI),$(notdir $(patsubst %/,%,$(wildcard vendor/chuwiandroid/*/))))

# $(call chuwi-raccogli,<percorso relativo al componente, anche con *>) -> file/cartelle esistenti
# dei componenti non esclusi, in ordine alfabetico.
chuwi-raccogli = $(sort \
    $(foreach c,$(chuwi-componenti-device),$(wildcard $(CHUWI_DEVICE_DIR)/$(c)/$(1))) \
    $(foreach c,$(chuwi-componenti-vendor),$(wildcard vendor/chuwiandroid/$(c)/$(1))))

# $(call chuwi-ha-frammento,<nome>) -> non vuoto se il componente <nome> (non escluso) ha un frammento di prodotto.
chuwi-ha-frammento = $(strip $(foreach c,$(chuwi-componenti-device),$(if $(filter $(1),$(c)),$(wildcard $(CHUWI_DEVICE_DIR)/$(c)/frammento-prodotto.mk))) \
    $(foreach c,$(chuwi-componenti-vendor),$(if $(filter $(1),$(c)),$(wildcard vendor/chuwiandroid/$(c)/frammento-prodotto.mk))))
