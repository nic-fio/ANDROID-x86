# Frammento di prodotto di CHUWI-ANDROID (binario 1-G, fase 1.6): l'elenco dei pacchetti.
#
# Rende "ultraminimale" una cosa verificabile: le app e i servizi dell'immagine sono quelli di
# device/pacchetti/elenco-approvato.txt (spiegati in ELENCO.md) e lo controlla
# script/prove/controllo-pacchetti.sh.
#
# COME SI TOLGONO I PACCHETTI. In questo AOSP (ramo android17-release) NON esiste una variabile
# del tipo PRODUCT_PACKAGES_REMOVE: PRODUCT_PACKAGES si può solo aumentare. Verificato:
#   - build/make/core/product.mk:46-61 elenca le variabili di lista del prodotto: nessuna di
#     rimozione; nessuna occorrenza di *PACKAGES_REMOVE* o *PACKAGES_EXCLUDE* in build/make e
#     build/soong;
#   - build/make/core/product.mk:532-546 (inherit-product) non copia i valori del genitore ma ne
#     segna il posto con un'etichetta (@inherit:, node_fns.mk:99), sostituita solo dopo
#     (node_fns.mk:138-162): un PRODUCT_PACKAGES := $(filter-out ...) scritto dopo
#     l'ereditarietà non toglie nulla di ciò che arriva dai genitori;
#   - build/make/core/main.mk:1011-1015 filtra solo i moduli sostituiti da un altro ("overrides"
#     di Soong), che richiederebbe un modulo finto per ogni app da togliere.
# L'unica strada pulita è quindi una base più piccola: non si eredita nessuno dei prodotti
# monolitici di AOSP (handheld_system.mk, handheld_product.mk, handheld_system_ext.mk,
# generic_system.mk, aosp_product.mk, telephony_*.mk, né i prodotti goldfish phone/tablet) e
# l'elenco si costruisce in positivo: si parte dai quattro strati media_*.mk, gli stessi di
# build/make/target/product/core_minimal.mk (il cuore di AOSP: base_system.mk, base_system_ext.mk,
# base_product.mk, base_vendor.mk, senza app visibili), e si aggiunge solo ciò che serve.
#
# PRESUPPOSTO per chi integra (binario 1-A): il prodotto base NON deve ereditare nessuno dei file
# sopra citati, altrimenti le loro app tornano nell'immagine e il controllo le segnala come
# "estranei". Questo frammento non tocca i file del device tree.
#
# Non compilato: la prima compilazione è nell'integrazione della fase 1.6.

# ---------------------------------------------------------------- strati di base (cuore di AOSP)
$(call inherit-product, $(SRC_TARGET_DIR)/product/media_system.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/media_system_ext.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/media_vendor.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/media_product.mk)

# Dati che handheld_system.mk / generic_system.mk portavano con sé e che non sono app:
# lingue (l'immagine parte in inglese e la maschera di primo avvio sceglie), font, sillabazione,
# disposizioni di tastiera, APEX di prova richiesto dai dispositivi con APEX aggiornabili.
$(call inherit-product, $(SRC_TARGET_DIR)/product/languages_default.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/updatable_apex.mk)
$(call inherit-product-if-exists, frameworks/base/data/fonts/fonts.mk)
$(call inherit-product-if-exists, external/google-fonts/dancing-script/fonts.mk)
$(call inherit-product-if-exists, external/google-fonts/carrois-gothic-sc/fonts.mk)
$(call inherit-product-if-exists, external/google-fonts/coming-soon/fonts.mk)
$(call inherit-product-if-exists, external/google-fonts/cutive-mono/fonts.mk)
$(call inherit-product-if-exists, external/google-fonts/source-sans-pro/fonts.mk)
$(call inherit-product-if-exists, external/noto-fonts/fonts.mk)
$(call inherit-product-if-exists, external/roboto-fonts/fonts.mk)
$(call inherit-product-if-exists, external/roboto-flex-fonts/fonts.mk)
$(call inherit-product-if-exists, external/roboto-mono/fonts.mk)
$(call inherit-product-if-exists, external/hyphenation-patterns/patterns.mk)
$(call inherit-product-if-exists, frameworks/base/data/keyboards/keyboards.mk)

# ---------------------------------------------------------------- app di base concordate
# Browser: il nostro Chromium e la maschera di primo avvio non sono ancora nella build (si
# compilano a parte: app/browser/, app/primo-avvio/). Il posto è questa variabile: quando i
# moduli esistono nell'albero si imposta CHUWI_PACCHETTI_EXTRA := Chromium PrimoAvvio (nomi da
# confermare) e nell'elenco si tolgono i @opz. Il WebView di sistema (webview) arriva già da
# media_product.mk.
CHUWI_PACCHETTI_EXTRA ?=
PRODUCT_PACKAGES += $(CHUWI_PACCHETTI_EXTRA)

PRODUCT_PACKAGES += \
    DocumentsUI \
    ExternalStorageProvider \
    LatinIME \
    Launcher3QuickStep \
    Settings \
    SettingsIntelligence \
    SystemUI

# ---------------------------------------------------------------- servizi di sistema indispensabili
# Presi dalle liste di handheld_system.mk, handheld_system_ext.mk e generic_system.mk, senza le app.
PRODUCT_PACKAGES += \
    CaptivePortalLogin \
    CertInstaller \
    CredentialManager \
    FusedLocation \
    InputDevices \
    KeyChain \
    MtpService \
    PacProcessor \
    ProxyHandler \
    SoundPicker \
    StorageManager \
    UserDictionaryProvider \
    VpnDialogs

# Overlay: solo la scelta della navigazione (richiesta dalle Impostazioni); niente cutout,
# font alternativi o ruolo Note di frameworks-base-overlays.
PRODUCT_PACKAGES += \
    NavigationBarMode3ButtonOverlay \
    NavigationBarModeGesturalOverlay

# Servizi e librerie non-APK che generic_system.mk / handheld_system.mk elencavano e che il
# sistema usa senza telefono (la camera: cameraserver resta, serve al capitolo 5).
PRODUCT_PACKAGES += \
    android.software.credentials.prebuilt.xml \
    android.software.window_magnification.prebuilt.xml \
    cameraserver \
    charger_res_images \
    framework-audio_effects.xml \
    libaudio-resampler \
    libaudiohal \
    libdrm \
    libfwdlockengine \
    libhidltransport \
    libhwbinder \
    liblogwrap \
    liblz4 \
    libminui \
    libnl \
    libprotobuf-cpp-full \
    librs_jni \
    netutils-wrapper-1.0 \
    screenrecord

# App di sistema caricate insieme a system_server (come in handheld_system.mk).
PRODUCT_SYSTEM_SERVER_APPS += \
    FusedLocation \
    InputDevices \
    KeyChain

# Telecom serve anche senza telefono: system_server avvia TelecomLoaderService se il dispositivo
# ha microfono (frameworks/base/services/java/com/android/server/SystemServer.java:1632-1637).
ifeq ($(RELEASE_TELECOM_MAINLINE_MODULE),true)
  PRODUCT_PACKAGES += TelecomShim
  PRODUCT_SYSTEM_SERVER_APPS += TelecomShim
else
  PRODUCT_PACKAGES += Telecom TelecomUi TelecomServiceResources
  PRODUCT_SYSTEM_SERVER_APPS += Telecom TelecomUi TelecomServiceResources
endif

# ---------------------------------------------------------------- telefonia: seconda ondata
# Il dispositivo non ha modem. Tolte subito (non sono qui): Dialer, Contacts, messaging,
# MmsService, Stk, ONS, CarrierDefaultApp, SimAppDialog, CellBroadcastLegacyApp, CallLogBackup,
# BlockedNumberProvider, ImsServiceEntitlement, EmergencyInfo (system_server avvia MMS solo con
# FEATURE_TELEPHONY: SystemServer.java:3082, 3608). Queste tre restano finché non c'è una prova
# d'avvio che dimostri che il sistema parte senza: con CHUWI_SECONDA_ONDATA=true si provano a
# togliere. Il device tree (1-A) deve in ogni caso non dichiarare android.hardware.telephony*.
ifneq ($(CHUWI_SECONDA_ONDATA),true)
PRODUCT_PACKAGES += \
    CarrierConfig \
    TeleService \
    TelephonyProvider
endif
