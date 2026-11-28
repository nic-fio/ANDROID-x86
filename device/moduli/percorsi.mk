#
# CHUWI-ANDROID - componente "moduli" (binario 1-D): percorsi comuni, inclusi sia da
# frammento-board.mk sia da frammento-prodotto.mk (le due parti si leggono in momenti diversi
# della configurazione e non condividono le variabili: stesso schema di raccolta.mk).
#
# CHUWI_MODULI_PATH       cartella di questo componente (device/chuwiandroid/x86_64/moduli)
# CHUWI_MODULI_PREBUILT   prodotti già pronti, generati sul server da kernel/prepara-per-aosp.sh
#                         (non stanno in git): kernel, moduli/*.ko, firmware/, firmware.stamp.
#                         Stanno in device/chuwiandroid/x86_64/prebuilt/moduli e non dentro moduli/:
#                         script/sincronizza.sh cancella tutto ciò che non è nel progetto, ma
#                         conserva la cartella /prebuilt/ alla radice della destinazione.
#

CHUWI_MODULI_PATH := $(CHUWI_DEVICE_DIR)/moduli
CHUWI_MODULI_PREBUILT ?= $(CHUWI_DEVICE_DIR)/prebuilt/moduli

ifeq ($(wildcard $(CHUWI_MODULI_PREBUILT)/kernel),)
$(error Componente "moduli": manca $(CHUWI_MODULI_PREBUILT)/kernel. Lanciare sul server kernel/prepara-per-aosp.sh \
        (dopo compila-kernel.sh), oppure escludere il componente con CHUWI_COMPONENTI_ESCLUSI=moduli)
endif
