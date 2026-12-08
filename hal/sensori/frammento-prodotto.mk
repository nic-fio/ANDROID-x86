# Frammento di prodotto dei sensori (binario 3-D, fase 3.4).
# Raccolto da solo dal prodotto principale (device/chuwiandroid/x86_64) da vendor/chuwiandroid/*/.
#
# HAL AIDL android.hardware.sensors.ISensors/default sui sensori IIO (accelerometro, giroscopio,
# luce) dei driver i2c e degli HID sensor hub; orientamento dalla tabella hwdb di systemd (dato
# installato: /vendor/etc/chuwi-sensori/60-sensor.hwdb) e dalle nostre voci (61-sensor-chuwiandroid.hwdb,
# letto dopo e quindi vincente). Il servizio parte sempre e, senza sensori,
# restituisce una lista vuota: la dichiarazione VINTF e' quindi fissa.

SENSORI_PATH := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

PRODUCT_PACKAGES += \
    android.hardware.sensors-service.chuwi \
    chuwi-sensori-hwdb \
    chuwi-sensori-hwdb-chuwiandroid

# Funzioni hardware dichiarate. Le funzioni sono statiche (si leggono all'avvio da /vendor/etc/permissions),
# i sensori no: il servizio elenca solo quelli che trova. Per questo di serie si dichiara solo
# l'accelerometro (serve a mostrare la rotazione automatica e a molte app); giroscopio e luce si
# aggiungono per un dispositivo che li ha con CHUWI_SENSORI_FUNZIONI="accelerometer light gyroscope".
# Il framework mostra comunque la rotazione automatica (dichiariamo gia' screen.portrait/landscape).
CHUWI_SENSORI_FUNZIONI ?= accelerometer
$(foreach f,$(CHUWI_SENSORI_FUNZIONI), \
  $(eval PRODUCT_COPY_FILES += frameworks/native/data/etc/android.hardware.sensor.$(f).xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.hardware.sensor.$(f).xml))

# Registro delle proposte di rotazione di Android (WindowOrientationListener, strumento di AOSP, nessun codice nostro):
# con debug.orientation.log=true scrive nel logcat (buffer system) una terna di righe V per ogni campione
# dell'accelerometro (circa 5 al secondo con lo schermo acceso e la rotazione automatica attiva). SPENTO di serie, come in
# AOSP: acceso nell'immagine amici-4 aveva prodotto 753.729 righe (prima etichetta del logcat, SN-3) e fatto potare le
# prime ore della scatola nera. Per una campagna di diagnosi della rotazione: CHUWI_ROTAZIONE_LOG=1 in build (solo
# varianti non "user"). E' una proprieta' di SISTEMA (build.prop di system, tipo debug_prop) letta in un campo statico:
# serve prima di system_server, non basta un setprop a caldo.
CHUWI_ROTAZIONE_LOG ?= 0
ifneq ($(TARGET_BUILD_VARIANT),user)
ifeq ($(CHUWI_ROTAZIONE_LOG),1)
PRODUCT_SYSTEM_PROPERTIES += debug.orientation.log=true
endif
endif
