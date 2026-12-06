#!/usr/bin/env bash
# Controlla una configurazione del kernel (.config) contro i requisiti di AOSP e contro le
# decisioni del progetto (Binder, SELinux, moduli non compressi, CPUSETS_V1, ...).
# Da lanciare sul server (serve python3 per leggere il file XML dei requisiti condizionali).
# Ultima riga: "CONFIG: OK" oppure "CONFIG: MANCANO n opzioni". Uscita 0 se ok, 1 se mancano, 2 se uso errato.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
# Requisiti di AOSP: la lista per android-6.18 e' vuota, si usa la piu' recente non vuota (6.12).
AOSP_CONFIGS=${AOSP_CONFIGS:-$LAVORO/aosp/kernel/configs/b/android-6.12}
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
ECCEZIONI=${ECCEZIONI:-$DIR/eccezioni.txt}

usage() {
    cat <<'EOF'
uso: controlla-config.sh <file .config>
     controlla-config.sh --help

Confronta la configurazione con:
  1. la lista obbligatoria di AOSP (android-base.config, e i gruppi di android-base-conditional.xml
     che valgono per questa configurazione), della cartella $AOSP_CONFIGS
     (predefinita: /media/CHUWI-ANDROID/aosp/kernel/configs/b/android-6.12);
  2. le decisioni del progetto che si leggono dal .config: opzioni fisse nel kernel, Binder,
     SELinux come LSM principale, moduli non compressi e senza firma obbligatoria, CPUSETS_V1,
     schermo di base (DRM e simpledrm fissi), disco dietro Intel VMD, numero di versione a tre numeri, fotocamere (sensori GC5035/GC8034 e catena IPU6) come moduli.
Le opzioni elencate in eccezioni.txt (stessa cartella dello script) vengono ignorate e stampate a parte.
Ultima riga: "CONFIG: OK" oppure "CONFIG: MANCANO n opzioni". Uscita 0 se ok, 1 se mancano.
EOF
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    -*) echo "controlla-config.sh: opzione sconosciuta: $1 (provare --help)" >&2; exit 2 ;;
    "") echo "controlla-config.sh: manca il file .config (provare --help)" >&2; exit 2 ;;
esac
[ $# -eq 1 ] || { echo "controlla-config.sh: troppi parametri" >&2; exit 2; }
CONF=$1
[ -f "$CONF" ] || { echo "controlla-config.sh: file non trovato: $CONF" >&2; exit 2; }
BASE=$AOSP_CONFIGS/android-base.config
XML=$AOSP_CONFIGS/android-base-conditional.xml
[ -f "$BASE" ] || { echo "controlla-config.sh: lista AOSP non trovata: $BASE" >&2; exit 2; }
[ -f "$ECCEZIONI" ] || { echo "controlla-config.sh: eccezioni.txt non trovato: $ECCEZIONI" >&2; exit 2; }

# Valori del .config: CONFIG_X -> valore ("y", "m", numero o stringa con le virgolette).
# Un'opzione assente o "is not set" non ha voce nella tabella.
declare -A VAL=()
while IFS= read -r riga; do
    case "$riga" in
        CONFIG_*=*) VAL[${riga%%=*}]=${riga#*=} ;;
    esac
done <"$CONF"

# Eccezioni: prima parola di ogni riga che inizia per CONFIG_ (il resto e' il motivo).
declare -A ECC=()
while IFS= read -r riga; do
    case "$riga" in
        CONFIG_*) riga=${riga%%[: ]*}; ECC[$riga]=1 ;;
    esac
done <"$ECCEZIONI"

mancano=0
ignorate=()

segnala() { # descrizione
    echo "MANCA: $1"
    mancano=$((mancano + 1))
}

# verifica <opzione> <valore atteso: y, m, n (spenta), numero o "stringa">  [origine]
verifica() {
    local k=$1 atteso=$2 trovato
    if [ -n "${ECC[$k]:-}" ]; then
        ignorate+=("$k")
        return 0
    fi
    trovato=${VAL[$k]:-n}
    if [ "$trovato" != "$atteso" ]; then
        segnala "$k: richiesto $atteso, trovato $trovato${3:+ ($3)}"
    fi
}

# --- 1. Lista obbligatoria di AOSP ---
while IFS= read -r riga; do
    case "$riga" in
        "# CONFIG_"*" is not set")
            k=${riga#\# }
            verifica "${k% is not set}" n AOSP
            ;;
        CONFIG_*=*) verifica "${riga%%=*}" "${riga#*=}" AOSP ;;
    esac
done <"$BASE"

# --- 1b. Gruppi condizionali di AOSP (x86, x86_64, ACPI/OF, EXT4, F2FS, VMAP_STACK, ...) ---
if [ -f "$XML" ]; then
    condizionali=$(python3 -I - "$CONF" "$XML" <<'PYEOF'
import re
import sys
import xml.etree.ElementTree as ET

valori = {}
with open(sys.argv[1], encoding="utf-8", errors="replace") as f:
    for riga in f:
        m = re.match(r"(CONFIG_\w+)=(.*)$", riga.rstrip("\n"))
        if m:
            valori[m.group(1)] = m.group(2)

def attuale(chiave):
    return valori.get(chiave, "n")

def testo(cfg):
    v = cfg.find("value")
    t = (v.text or "").strip()
    if v.get("type") == "string":
        t = '"' + t + '"'
    return cfg.find("key").text.strip(), t

# Il file ha piu' elementi alla radice (<kernel/> e i <group>): si avvolge in un elemento unico.
with open(sys.argv[2], encoding="utf-8") as f:
    radice = ET.fromstring("<radice>" + f.read() + "</radice>")

for gruppo in radice.iter("group"):
    cond = gruppo.find("conditions")
    if cond is not None and not all(attuale(k) == v for k, v in map(testo, cond.findall("config"))):
        continue
    for cfg in gruppo.findall("config"):
        k, v = testo(cfg)
        print(k, v)
PYEOF
    ) || { echo "controlla-config.sh: lettura di $XML fallita" >&2; exit 2; }
    while read -r k v; do
        [ -n "$k" ] || continue
        verifica "$k" "$v" "AOSP, gruppo condizionale"
    done <<<"$condizionali"
fi

# --- 2. Decisioni del progetto ---
# Fissi nel kernel (=y): avvio, partizioni, dischi, virtio.
for k in EXT4_FS EROFS_FS F2FS_FS VFAT_FS OVERLAY_FS SQUASHFS BLK_DEV_LOOP BLK_DEV_INITRD \
    BLK_DEV_DM DM_VERITY DM_SNAPSHOT ZRAM SWAP \
    BLK_DEV_NVME SATA_AHCI BLK_DEV_SD MMC_BLOCK MMC_SDHCI MMC_SDHCI_PCI \
    USB_STORAGE USB_UAS USB_XHCI_HCD USB_EHCI_HCD \
    VIRTIO_PCI VIRTIO_BLK SCSI_VIRTIO VIRTIO_NET VIRTIO_CONSOLE \
    MEMFD_CREATE USERFAULTFD PSI CGROUPS CPUSETS CPUSETS_V1 MEMCG BPF_SYSCALL BPF_JIT \
    SECURITY_SELINUX CONFIGFS_FS FUSE_FS \
    VMD USB_XHCI_PCI MMC_SDHCI_ACPI FW_LOADER DRM DRM_SIMPLEDRM SYSFB_SIMPLEFB HW_RANDOM_VIRTIO \
    HW_RANDOM_TPM TCG_TIS TCG_CRB CRYPTO_DEV_CCP_DD DEBUG_INFO_BTF; do
    verifica "CONFIG_$k" y "decisione 3"
done
# Binder: driver C, binderfs, tre nodi.
verifica CONFIG_ANDROID_BINDER_IPC y "decisione 3"
verifica CONFIG_ANDROID_BINDERFS y "decisione 3"
verifica CONFIG_ANDROID_BINDER_IPC_RUST n "decisione 3: Binder deve essere il driver C"
verifica CONFIG_ANDROID_BINDER_DEVICES '"binder,hwbinder,vndbinder"' "decisione 3"
# SELinux: primo in CONFIG_LSM, predefinito; AppArmor non predefinito.
lsm=${VAL[CONFIG_LSM]:-}
lsm=${lsm//\"/}
if [ "${lsm%%,*}" != selinux ]; then
    segnala "CONFIG_LSM: selinux deve essere il primo, trovato \"$lsm\" (decisione 4)"
fi
verifica CONFIG_DEFAULT_SECURITY_SELINUX y "decisione 4"
verifica CONFIG_DEFAULT_SECURITY_APPARMOR n "decisione 4"
# Il resto dell'hardware resta modulo (decisione 5): se acceso, non deve essere fisso.
# (DRM_SIMPLEDRM no: dalla fase 1.3 e' fisso, schermo di base; lo controlla l'elenco sopra.)
for k in DRM_I915 DRM_XE DRM_AMDGPU DRM_NOUVEAU DRM_VIRTIO_GPU DRM_BOCHS SND_HDA_INTEL \
    CFG80211 BT IIO; do
    if [ "${VAL[CONFIG_$k]:-m}" = y ]; then
        segnala "CONFIG_$k: deve restare modulo, trovato y (decisione 5)"
    fi
done
# Fotocamere (patch/fotocamere): sensori e catena IPU6 devono essere moduli, mai fissi.
for k in VIDEO_GC5035 VIDEO_GC8034 VIDEO_INTEL_IPU6 IPU_BRIDGE INTEL_SKL_INT3472 PINCTRL_ALDERLAKE; do
    verifica "CONFIG_$k" m "fotocamere: modulo"
done
# Fotocamera virtuale vimc (android.config, sezione 23): modulo, serve alla prova di libcamera in QEMU.
verifica CONFIG_VIDEO_VIMC m "libcamera: fotocamera virtuale vimc, modulo"
verifica CONFIG_VIDEO_DW9714 m "fotocamere: motore di messa a fuoco DW9714 della posteriore, modulo"
# Banchi di prova di sensori e tocco (android.config, sezione 20): moduli.
for k in IIO_SW_DEVICE IIO_SIMPLE_DUMMY TOUCHSCREEN_WACOM_I2C; do
    verifica "CONFIG_$k" m "sensori e tocco: modulo"
done
# Wi-Fi Intel: modo operativo iwlmld per le schede Wi-Fi 7 (android.config, sezione 21): modulo.
verifica CONFIG_IWLMLD m "Wi-Fi Intel: modo operativo iwlmld, modulo"
# Moduli non compressi e senza obbligo di firma (decisione 6).
verifica CONFIG_MODULES y "decisione 6"
verifica CONFIG_MODULE_COMPRESS n "decisione 6: moduli non compressi"
verifica CONFIG_MODULE_SIG n "decisione 6"
verifica CONFIG_MODULE_SIG_FORCE n "decisione 6"
# Versione a tre numeri (decisione 7): nell'intestazione del .config e nel suffisso.
if ! grep -qE '^# Linux/[^ ]+ [0-9]+\.[0-9]+\.[0-9]+ Kernel Configuration' "$CONF"; then
    segnala "versione: l'intestazione del .config non ha tre numeri (X.Y.Z) (decisione 7)"
fi
case "${VAL[CONFIG_LOCALVERSION]:-}" in
    '"-'?*'"') ;;
    *) segnala "CONFIG_LOCALVERSION: manca il suffisso (deve iniziare con \"-\"), trovato ${VAL[CONFIG_LOCALVERSION]:-vuoto} (decisione 7)" ;;
esac
verifica CONFIG_LOCALVERSION_AUTO n "decisione 7"

# --- Eccezioni ---
if [ "${#ignorate[@]}" -gt 0 ]; then
    echo "Eccezioni ignorate (da eccezioni.txt), ${#ignorate[@]}:"
    printf '  %s\n' "${ignorate[@]}" | sort -u
fi

if [ "$mancano" -eq 0 ]; then
    echo "CONFIG: OK"
    exit 0
fi
echo "CONFIG: MANCANO $mancano opzioni"
exit 1
