#
# CHUWI-ANDROID - prodotto chuwiandroid_x86_64 (bersaglio: chuwiandroid_x86_64-aosp_current-userdebug).
#
# Dispositivo generico x86_64, solo 64 bit, nessun valore legato a un modello di macchina.
# Punto di partenza: le descrizioni di dispositivo delle macchine virtuali di riferimento di AOSP
# (device/generic/goldfish, device/google/cuttlefish), da cui si prende solo il necessario.
#
# FRAMMENTI (come agganciare un componente senza toccare questo file)
# -------------------------------------------------------------------
# Alla fine di questo file vengono incluse da sole, in ordine alfabetico, tutte le copie di
#     device/chuwiandroid/x86_64/*/frammento-prodotto.mk
#     vendor/chuwiandroid/*/frammento-prodotto.mk
# Sono incluse con "include" alla fine. Un frammento può solo AGGIUNGERE (PRODUCT_PACKAGES += ...,
# inherit-product): in questo AOSP ciò che arriva da inherit-product è un'etichetta espansa dopo
# (build/make/core/product.mk:532-546), quindi un filter-out non toglie nulla di ereditato; per
# questo il prodotto base è minimo (vedi sotto).
# Componenti da lasciar fuori: CHUWI_COMPONENTI_ESCLUSI (vedi raccolta.mk).
# Un frammento contiene solo assegnazioni di variabili PRODUCT_* (e inherit-product se serve),
# niente regole. Lo stesso per le variabili BOARD_* nel file frammento-board.mk (vedi
# chuwiandroid_x86_64/BoardConfig.mk).
# Percorsi: tutti relativi alla radice di AOSP (device/..., vendor/...).
#
# Regole SELinux: la cartella "sepolicy/" di ogni componente (stessi percorsi dei frammenti,
# cioè device/chuwiandroid/x86_64/<nome>/sepolicy e vendor/chuwiandroid/<nome>/sepolicy) viene
# aggiunta da sola a BOARD_VENDOR_SEPOLICY_DIRS.
# Manifest VINTF: ogni file <nome>/manifest/*.xml viene aggiunto da solo a DEVICE_MANIFEST_FILE
# (radice <manifest version="1.0" type="device"> senza target-level); i servizi che portano un
# proprio vintf_fragments nel modulo non hanno bisogno di nulla.
#

include device/chuwiandroid/x86_64/raccolta.mk

PRODUCT_USE_DYNAMIC_PARTITIONS := true

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)

# --- Prodotto base di AOSP ---------------------------------------------------------------
# Solo ciò che definisce un prodotto x86_64 a 64 bit (core_64_bit_only.mk sopra). Di proposito
# NON si ereditano i prodotti monolitici di AOSP (generic_system.mk, handheld_*.mk,
# aosp_product.mk, telephony_*.mk, né quelli di goldfish): in questo AOSP un pacchetto
# ereditato non si può più togliere. L'elenco dei pacchetti (strati media_*.mk, app, servizi) lo
# costruisce in positivo device/pacchetti/frammento-prodotto.mk (binario 1-G, fase 1.6),
# incluso in fondo a questo file; qui stanno solo HAL, grafica/audio di partenza e proprietà.

# Le partizioni dinamiche prendono la dimensione dal contenuto (come generic_system.mk).
PRODUCT_USE_DYNAMIC_PARTITION_SIZE := true
# Ogni pacchetto con risorse deve avere il suo overlay a tempo di compilazione (come generic_system.mk).
PRODUCT_ENFORCE_RRO_TARGETS := *

# Provisioning: finché la maschera di primo avvio (app/primo-avvio) non è nella build, Provision
# di AOSP segna il dispositivo come configurato (DEVICE_PROVISIONED / USER_SETUP_COMPLETE).
# Il frammento di 1-G aggiunge a PRODUCT_PACKAGES il contenuto di CHUWI_PACCHETTI_EXTRA;
# quando arriva PrimoAvvio si sostituisce qui (o nel frammento di app/primo-avvio).
CHUWI_PACCHETTI_EXTRA ?= Provision

# Dimensioni dell'heap di ART per la classe di memoria dichiarata (minimo 4 GB di RAM).
$(call inherit-product-if-exists, frameworks/native/build/phone-xhdpi-4096-dalvik-heap.mk)

# Nome del prodotto: è l'identità della distribuzione, non di una macchina.
PRODUCT_NAME := chuwiandroid_x86_64
PRODUCT_DEVICE := chuwiandroid_x86_64
PRODUCT_BRAND := ChuwiAndroid
PRODUCT_MODEL := ChuwiAndroid x86_64
PRODUCT_MANUFACTURER := ChuwiAndroid
PRODUCT_CHARACTERISTICS := tablet

# Come cuttlefish per Android 17: livello di rilascio 37 (livello VINTF 202604).
PRODUCT_SHIPPING_API_LEVEL := 37
VENDOR_SECURITY_PATCH = $(PLATFORM_SECURITY_PATCH)

# Il prodotto installa file di sistema fuori dall'elenco chiuso di generic_system.mk
# (SystemUI, Launcher e simili stanno in system_ext/product): controllo in modalità "relaxed",
# come fanno i prodotti goldfish.
PRODUCT_ENFORCE_ARTIFACT_PATH_REQUIREMENTS := relaxed

TARGET_USES_MKE2FS := true
PRODUCT_COMPRESSED_APEX := false
# ART: garbage collector con userfaultfd (il kernel 7.3 lo ha; vedi analisi/g-kernel.md).
PRODUCT_ENABLE_UFFD_GC := true

# media.c2.hal.selection=aidl: i client Codec2 (MediaCodecList, screenrecord, browser) cercano i
# servizi dei codec in AIDL; senza questa proprieta' (predefinito "hidl", e qui non c'e'
# hwservicemanager) vedono solo "__ApexCodecs__" e nessun codec software dell'APEX media.swcodec,
# che pure e' registrato come android.hardware.media.c2.IComponentStore/software.
# debug.stagefright.c2inputsurface=-1: la superficie di ingresso dei codificatori (screenrecord,
# scrcpy, registrazione) usa il percorso GraphicBufferSource; con il predefinito (0) il client non
# riceve nessuna superficie e screenrecord cade in CCodec::createInputSurface (SIGSEGV).
# Entrambe come cuttlefish e goldfish.
PRODUCT_VENDOR_PROPERTIES += \
    ro.incremental.enable=false \
    persist.sys.zram_enabled=1 \
    wifi.interface=wlan0 \
    media.c2.hal.selection=aidl \
    debug.stagefright.c2inputsurface=-1

# Il kernel mainline (7.x) non ha più ashmem: libcutils usa memfd, e va detto prima dello zygote
# (analisi/g-kernel.md). Proprietà di SISTEMA (build.prop di system, letto da init prima di tutto):
# da una regola .rc del vendor (vendor_init) il setprop è vietato in enforcing.
PRODUCT_SYSTEM_PROPERTIES += sys.use_memfd=true

# Immagine da dare ad altri (CHUWI_IMMAGINE_AMICI=true nell'ambiente di compila.sh): stessa build userdebug, ma
# adb con autorizzazione obbligatoria e niente adb in rete. Il GSI mette ro.adb.secure=0 in system_ext
# (build/make/target/board/gsi_system_ext.prop); il build.prop di product si legge per ultimo e prevale
# (system/core/init/property_service.cpp, "Overriding previous property"). La regola di init.chuwiandroid.rc
# che apre adb sulla porta 5555 scatta solo con ro.adb.secure=0.
ifeq ($(CHUWI_IMMAGINE_AMICI),true)
PRODUCT_PRODUCT_PROPERTIES += ro.adb.secure=1
endif

# Fuso orario predefinito: Europe/Rome (distribuzione per l'Italia). persist.sys.timezone e' la proprieta' che il
# sistema legge all'avvio (SystemTimeZone.initializeTimeZoneSettingsIfRequired: se vuota o non valida imposta "GMT");
# scritta qui, nel build.prop di system, vale come valore di partenza. Non e' un blocco: quando l'utente cambia fuso
# da Impostazioni > Sistema > Data e ora (o lo fa il rilevamento automatico), il sistema riscrive la proprieta' e il
# valore resta in /data/property (persist.*), che all'avvio successivo prevale sul build.prop. Proprieta' di SISTEMA
# (tipo timezone_prop): sta quindi qui con sys.use_memfd, non fra quelle del vendor.
PRODUCT_SYSTEM_PROPERTIES += persist.sys.timezone=Europe/Rome

# Lingua predefinita: italiano (it_IT), con en_US subito dopo. ro.product.locale (build.prop di system) e' la prima
# voce di PRODUCT_LOCALES (build/soong/scripts/gen_build_prop.py): senza questa riga e' en_US, prima voce di
# languages_default.mk, e il sistema parte in inglese (AVV-02). L'elenco completo delle lingue resta quello di
# languages_default.mk (ereditato dopo, in coda): non si toglie nessuna lingua. La scelta dell'utente in
# Impostazioni > Sistema > Lingue e' persist.sys.locale e prevale su questo valore.
PRODUCT_LOCALES := it_IT en_US

# Funzioni software dichiarate; quelle hardware (tocco, sensori, Wi-Fi, ...) le dichiara ogni
# componente col proprio frammento, perché dipendono da ciò che il componente porta.
PRODUCT_COPY_FILES += \
    $(CHUWI_DEVICE_DIR)/chuwiandroid_core_hardware.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/chuwiandroid_core_hardware.xml

# Codec multimediali: senza /vendor/etc/media_codecs.xml la lista dei codec e' vuota anche con i
# codec software dell'APEX media.swcodec (vedi il commento nel file).
PRODUCT_COPY_FILES += \
    $(CHUWI_DEVICE_DIR)/media_codecs.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs.xml

# Avvio: file init del dispositivo (letto perché androidboot.hardware=chuwiandroid).
PRODUCT_COPY_FILES += \
    $(CHUWI_DEVICE_DIR)/init.chuwiandroid.rc:$(TARGET_COPY_OUT_VENDOR)/etc/init/hw/init.chuwiandroid.rc

# --- Pezzi del dispositivo ---------------------------------------------------------------
# Kernel provvisorio di AOSP: si spegne da solo quando c'è il componente "moduli" (kernel nostro, fasi 1.2-1.3).
ifeq ($(call chuwi-ha-frammento,moduli),)
$(call inherit-product, $(CHUWI_DEVICE_DIR)/kernel-aosp-prodotto.mk)
endif
$(call inherit-product, $(CHUWI_DEVICE_DIR)/hal.mk)

# Grafica e audio di partenza (software / stub): si spengono da soli quando esiste il frammento
# del componente vero (binario 1-F per la grafica, 3-C per l'audio), che allora se ne occupa
# per intero. Il nome della cartella del componente è quello di sincronizza.sh:
# grafica/ -> vendor/chuwiandroid/grafica, hal/audio/ -> vendor/chuwiandroid/audio.
ifeq ($(call chuwi-ha-frammento,grafica),)
$(call inherit-product, $(CHUWI_DEVICE_DIR)/grafica-software.mk)
endif
ifeq ($(call chuwi-ha-frammento,audio),)
$(call inherit-product, $(CHUWI_DEVICE_DIR)/audio-stub.mk)
endif

# --- Frammenti degli altri componenti (sempre per ultimi) --------------------------------
include $(call chuwi-raccogli,frammento-prodotto.mk)
