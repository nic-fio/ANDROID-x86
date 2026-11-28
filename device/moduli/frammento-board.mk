#
# CHUWI-ANDROID - componente "moduli" (binario 1-D, fasi 1.2 e 1.3): parte BOARD_*.
# Raccolto da solo da device/chuwiandroid/x86_64/chuwiandroid_x86_64/BoardConfig.mk.
#
# Sostituisce il kernel PROVVISORIO di AOSP (kernel-aosp-board.mk) col nostro kernel 7.3, compilato
# fuori da AOSP (kernel/compila-kernel.sh) e disposto per la build da kernel/prepara-per-aosp.sh.
# Il proprietario del device tree deve saltare kernel-aosp-board.mk quando questo componente c'è
# (vedi il riepilogo di consegna); anche se non lo salta, le assegnazioni qui sotto (con :=)
# vincono perché questo frammento è incluso per ultimo.
#
# Moduli (analisi/a-moduli.md): tutti i driver non vitali restano moduli, non compressi, in
# /vendor/lib/modules con gli indici di depmod (modules.dep/alias/softdep); non c'è alcun elenco
# di caricamento (BOARD_VENDOR_KERNEL_MODULES_LOAD := false): li carica ueventd per modalias
# (moduli/ueventd.rc). Ciò che serve a montare le partizioni è fisso nel kernel
# (kernel/android.config, sezioni 3 e 4), quindi niente moduli nel ramdisk di avvio. Niente
# vendor_dlkm né modulo di sistema (system_dlkm): ueventd guarda solo /vendor/lib/modules.
#

include device/chuwiandroid/x86_64/moduli/percorsi.mk

# Tutti i .ko del kernel, in un'unica cartella piatta (il Makefile di AOSP li copia per nome).
BOARD_VENDOR_KERNEL_MODULES := $(sort $(wildcard $(CHUWI_MODULI_PREBUILT)/moduli/*.ko))
ifeq ($(BOARD_VENDOR_KERNEL_MODULES),)
$(error Componente "moduli": nessun .ko in $(CHUWI_MODULI_PREBUILT)/moduli (lanciare kernel/prepara-per-aosp.sh))
endif
BOARD_VENDOR_KERNEL_MODULES_LOAD := false
BOARD_VENDOR_KERNEL_MODULES_BLOCKLIST_FILE := $(CHUWI_MODULI_PATH)/blocklist.txt

# Nessun modulo né nel ramdisk di avvio né in system_dlkm (svuota ciò che avesse assegnato il
# kernel provvisorio).
BOARD_SYSTEM_KERNEL_MODULES :=
BOARD_VENDOR_RAMDISK_KERNEL_MODULES :=
BOARD_VENDOR_RAMDISK_KERNEL_MODULES_LOAD :=
