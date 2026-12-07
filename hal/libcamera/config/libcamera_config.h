/*
 * config.h di libcamera v0.8.0 per Android (CHUWI-ANDROID, binario 5-B).
 * Sostituisce quello che meson scrive nella build "da host": li' i valori sono quelli di Linux/glibc, qui servono quelli
 * di Android/bionic e i percorsi della partizione vendor. Lo include ogni sorgente con "-include libcamera_config.h"
 * (modello.bp). Valori di partenza: config.h di meson per Android (Raspberry Vanilla, android_external_libcamera).
 *
 * Macro lasciate NON definite di proposito:
 *  - HAVE_GNUTLS, HAVE_CRYPTO, HAVE_IPA_PUBKEY: nessuna firma dei moduli IPA (la patch 0001 li fa girare nel processo);
 *  - HAVE_SECURE_GETENV, HAVE_ISSETUGID: bionic non li ha, utils::secure_getenv() ripiega su getenv();
 *  - HAVE_DW, HAVE_UNWIND, HAVE_TIFF, HAVE_DEBAYER_EGL, HAVE_LIBUDEV, HAVE_TRACING: componenti spenti.
 */
#pragma once

#define HAVE_BACKTRACE 1
#define HAVE_CLOSE_RANGE 1
#define HAVE_FILE_SEALS 1
#define HAVE_LOCALE_T 1
#define HAVE_MEMFD_CREATE 1

/* Percorsi (tutti in /vendor, sola lettura): moduli IPA, loro dati, file di configurazione. */
#define IPA_CONFIG_DIR "/vendor/etc/libcamera/ipa"
#define IPA_MODULE_DIR "/vendor/lib64/libcamera/ipa"
#define IPA_PROXY_DIR "/vendor/libexec/libcamera"
#define LIBCAMERA_DATA_DIR "/vendor/etc/libcamera"
#define LIBCAMERA_SYSCONF_DIR "/vendor/etc/libcamera"
