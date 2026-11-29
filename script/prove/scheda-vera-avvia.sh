#!/usr/bin/env bash
# Avvia l'immagine UEFI in QEMU con una scheda reale in passthrough (VFIO), senza scheda emulata,
# usando il banco avvio-qemu.sh. Da lanciare sul server come utente normale (la scheda va
# preparata prima con scheda-vera-prepara.sh, che e' la sola parte da root).
# Ultima riga: quella del banco ("AVVIO: SI" / "AVVIO: NO (motivo)"), o "SCHEDA VERA: NO (motivo)".
#
# Perche' un'immagine di prova a parte: senza monitor fisico la scheda non vede nessuno schermo.
# I parametri del kernel di un'immagine UEFI stanno nella voce di systemd-boot, dentro la
# partizione EFI: il banco non puo' cambiarli a immagine fatta. Questo script costruisce (e
# tiene in cache) un'immagine DI PROVA, a partire dai prodotti, con in piu' i parametri:
#   video=<connettore>:<modo>e      forza il connettore come collegato (e = enabled) con quel modo
#   [androidboot.hardware.vulkan=<nome>]   con --vulkan, per il confronto col software
#   [androidboot.selinux=<modo>]           con --selinux (sostituisce quello dei prodotti)
# Un EDID non serve con amdgpu: per un connettore forzato senza sink il driver crea un sink finto
# (create_fake_sink in amdgpu_dm_connector.c) e il modo dato da video= entra fra i modi del
# connettore (drm_helper_probe_add_cmdline_mode). ATTENZIONE ai connettori DisplayPort: senza EDID
# il kernel segna come preferito il modo 640x480 (drm_probe_helper.c, drm_set_preferred_mode) e
# drm_hwcomposer sceglie il modo preferito: usare un connettore HDMI (predefinito HDMI-A-1), per
# cui il modo piu' grande (quello di video=) e' il primo. Le immagini di build e il device tree non
# si toccano.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
DIR=$(dirname "$(readlink -f "$0")")
BANCO=$DIR/avvio-qemu.sh
AREA=$LAVORO/lavoro/scheda-vera
# Prodotti: --prodotti DIR, altrimenti <uscita>/target/product/chuwiandroid_x86_64 con <uscita> = OUT_DIR
# (come in AOSP, relativa a aosp/ o assoluta; predefinita out).
USCITA=${OUT_DIR:-out}
case $USCITA in /*) ;; *) USCITA=$LAVORO/aosp/$USCITA ;; esac
PRODOTTI=${PRODOTTI:-$USCITA/target/product/chuwiandroid_x86_64}

usage() {
    cat <<'EOF'
uso: scheda-vera-avvia.sh <BDF> [opzioni] [secondi di attesa]
     scheda-vera-avvia.sh --senza-scheda [opzioni] [secondi di attesa]
     scheda-vera-avvia.sh --help

Avvia in QEMU (KVM, q35, UEFI/OVMF) l'immagine di prova costruita dai prodotti, con tutte le
funzioni del dispositivo <BDF> in passthrough (vfio-pci su una porta root, funzioni con lo stesso
numero dell'host) e QEMU_VGA=none: in Android c'e' una sola scheda, quella vera. Poi lascia la
VM accesa (spegnere con avvio-qemu.sh --ferma); adb sulla porta 5575 del server.

  --connettore NOME  connettore da forzare (ripetibile; predefinito HDMI-A-1: i nomi si leggono
                     dopo un avvio con `ls /sys/class/drm` nel guest; evitare DisplayPort senza
                     EDID: il kernel preferisce 640x480)
  --modo LxA[@R]     risoluzione e frequenza dell'uscita forzata (predefinito 1920x1080@60)
  --senza-forzatura  non forzare nessuna uscita (se c'e' un monitor vero)
  --vulkan NOME      aggiunge androidboot.hardware.vulkan=NOME (es. pastel per il confronto)
  --selinux MODO     enforcing | permissive: sostituisce androidboot.selinux del kernel_cmdline.txt dei
                     prodotti (predefinito: enforcing) solo in questa immagine di prova; i prodotti non
                     cambiano. Per la diagnosi: --selinux permissive. Senza l'opzione si avvia come i prodotti.
  --cmdline TESTO    altri parametri del kernel (ripetibile)
  --qemu TESTO       argomenti QEMU in piu' (es. "-device virtio-gpu-pci" per avere accanto alla scheda
                     in passthrough una seconda scheda grafica emulata: prova della scelta fra due schede)
  --mem MB           RAM del guest (predefinito 4096); il limite memlock dell'utente deve essere
                     almeno RAM + 1 GiB (lo fissa scheda-vera-prepara.sh)
  --smp N            processori virtuali (predefinito 4)
  --hole64 GB        finestra PCI a 64 bit per i BAR grandi (predefinito 32)
  --prodotti DIR     cartella dei prodotti (predefinita: aosp/<OUT_DIR>/target/product/chuwiandroid_x86_64, con
                     OUT_DIR predefinita out; anche la variabile PRODOTTI)
  --ricrea           ricostruisce l'immagine di prova anche se in cache
  --senza-scheda     nessun passthrough (prova del solo passaggio dei parametri: QEMU_VGA
                     dall'ambiente, predefinito virtio)
  [secondi]          attesa massima dell'avvio (predefinito 400)

Prima di avviare controlla: funzioni legate a vfio-pci, accesso a /dev/vfio/<gruppo>, limite
memlock sufficiente. Le immagini di prova stanno in /media/CHUWI-ANDROID/lavoro/scheda-vera/.
EOF
}

errore_uso() {
    echo "scheda-vera-avvia.sh: $1" >&2
    echo "provare: scheda-vera-avvia.sh --help" >&2
    exit 2
}
rifiuto() {
    echo "SCHEDA VERA: NO ($1)"
    exit 1
}

BDF=""
CONNETTORI=()
MODO=1920x1080@60
FORZA=1
VULKAN=""
SELINUX=""
QEMU_AGGIUNTA=""
EXTRA=()
MEM=4096
SMP=4
HOLE=32
RICREA=0
SENZA_SCHEDA=0
ATTESA=400
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --connettore) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; CONNETTORI+=("$2"); shift 2 ;;
        --modo) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; MODO=$2; shift 2 ;;
        --senza-forzatura) FORZA=0; shift ;;
        --vulkan) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; VULKAN=$2; shift 2 ;;
        --selinux)
            [ $# -ge 2 ] || errore_uso "manca il valore di $1"
            case $2 in enforcing | permissive) SELINUX=$2 ;; *) errore_uso "--selinux vuole enforcing o permissive" ;; esac
            shift 2
            ;;
        --qemu) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; QEMU_AGGIUNTA=$2; shift 2 ;;
        --cmdline) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; EXTRA+=("$2"); shift 2 ;;
        --mem) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; MEM=$2; shift 2 ;;
        --smp) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; SMP=$2; shift 2 ;;
        --hole64) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; HOLE=$2; shift 2 ;;
        --prodotti) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; PRODOTTI=$2; shift 2 ;;
        --ricrea) RICREA=1; shift ;;
        --senza-scheda) SENZA_SCHEDA=1; shift ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *)
            if [[ "$1" =~ ^[0-9]+$ ]]; then
                ATTESA=$1
            else
                [ -z "$BDF" ] || errore_uso "troppi parametri"
                BDF=$1
            fi
            shift
            ;;
    esac
done
[ "$SENZA_SCHEDA" -eq 1 ] || [ -n "$BDF" ] || errore_uso "manca il BDF (o --senza-scheda)"
[ "${#CONNETTORI[@]}" -gt 0 ] || CONNETTORI=(HDMI-A-1)
[[ "$MODO" =~ ^([0-9]+)x([0-9]+)(@([0-9]+))?$ ]] || errore_uso "modo non valido: $MODO (atteso LxA o LxA@R)"
LARG=${BASH_REMATCH[1]}
ALT=${BASH_REMATCH[2]}
FREQ=${BASH_REMATCH[4]:-60}
[[ "$MEM" =~ ^[0-9]+$ ]] || errore_uso "--mem non valido"
[[ "$HOLE" =~ ^[0-9]+$ ]] || errore_uso "--hole64 non valido"

[ -x "$BANCO" ] || rifiuto "manca $BANCO"
for f in kernel vendor_ramdisk.img ramdisk.img super.img; do
    [ -f "$PRODOTTI/$f" ] || rifiuto "manca $PRODOTTI/$f (build non fatta?)"
done

trova_avvio() {
    local c
    for c in "$AVVIO" "$LAVORO/progetto/avvio" "$LAVORO/aosp/vendor/chuwiandroid/avvio" "$DIR/../../avvio"; do
        [ -n "$c" ] && [ -x "$c/immagine-da-prodotti.sh" ] && { echo "$c"; return 0; }
    done
    return 1
}
AVVIO=${AVVIO:-}
AVVIO=$(trova_avvio) || rifiuto "immagine-da-prodotti.sh non trovato (variabile AVVIO)"

# --- Controlli sul passthrough ---
QEMU_EXTRA_ARGS=""
if [ "$SENZA_SCHEDA" -eq 0 ]; then
    [[ "$BDF" =~ ^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$ ]] || BDF=0000:$BDF
    BDF=${BDF,,}
    BASE=${BDF%.*}
    FUNZIONI=()
    for d in /sys/bus/pci/devices/"$BASE".*; do
        [ -e "$d" ] && FUNZIONI+=("$(basename "$d")")
    done
    [ "${#FUNZIONI[@]}" -gt 0 ] || rifiuto "dispositivo $BDF inesistente"
    GRUPPI=()
    for f in "${FUNZIONI[@]}"; do
        drv=$(basename "$(readlink "/sys/bus/pci/devices/$f/driver" 2>/dev/null || echo -)")
        [ "$drv" = vfio-pci ] || rifiuto "la funzione $f non e' legata a vfio-pci (driver: $drv): lanciare prima scheda-vera-prepara.sh"
        g=$(basename "$(readlink "/sys/bus/pci/devices/$f/iommu_group")")
        GRUPPI+=("$g")
        [ -r "/dev/vfio/$g" ] && [ -w "/dev/vfio/$g" ] || rifiuto "nessun accesso a /dev/vfio/$g per l'utente $(id -un)"
    done
    LIM=$(ulimit -l)
    if [ "$LIM" != unlimited ] && [ "$LIM" -lt $(((MEM + 1024) * 1024)) ]; then
        rifiuto "limite memlock di questa sessione ${LIM} KiB < RAM del guest + 1 GiB: riaprire la sessione ssh dopo scheda-vera-prepara.sh"
    fi
    # una porta root PCIe, le funzioni con lo stesso numero dell'host
    QEMU_EXTRA_ARGS="-global q35-pcihost.pci-hole64-size=${HOLE}G -device pcie-root-port,id=rpvfio,chassis=9,slot=9"
    for f in "${FUNZIONI[@]}"; do
        n=${f##*.}
        if [ "$n" = 0 ]; then
            QEMU_EXTRA_ARGS="$QEMU_EXTRA_ARGS -device vfio-pci,host=$f,bus=rpvfio,addr=0.0,multifunction=on"
        else
            QEMU_EXTRA_ARGS="$QEMU_EXTRA_ARGS -device vfio-pci,host=$f,bus=rpvfio,addr=0.$n"
        fi
    done
fi

# --- Parametri del kernel, EDID, immagine di prova ---
CMD=()
if [ "$FORZA" -eq 1 ]; then
    for c in "${CONNETTORI[@]}"; do
        CMD+=("video=$c:${LARG}x${ALT}@${FREQ}e")
    done
fi
[ -z "$VULKAN" ] || CMD+=("androidboot.hardware.vulkan=$VULKAN")
[ -z "$SELINUX" ] || CMD+=("androidboot.selinux=$SELINUX")
CMD+=("${EXTRA[@]}")

mkdir -p "$AREA"
CHIAVE=$( (printf '%s\n' "${CMD[@]}" "$LARG" "$ALT" "$FREQ"; for f in kernel vendor_ramdisk.img ramdisk.img super.img; do stat -c '%n %s %Y' "$PRODOTTI/$f"; done) | md5sum | cut -c1-12)
IMMAGINE=$AREA/immagine-$CHIAVE.img
if [ "$RICREA" -eq 1 ] || [ ! -f "$IMMAGINE" ]; then
    echo "Costruisco l'immagine di prova $IMMAGINE (parametri del kernel: ${CMD[*]:-nessuno})"
    ST=$AREA/prodotti-$CHIAVE
    rm -rf "$ST"
    mkdir -p "$ST"
    for f in kernel vendor_ramdisk.img ramdisk.img super.img userdata.img kernel_cmdline.txt; do
        # collegamento fisso (stesso disco, niente copia di 3 GiB); i collegamenti simbolici non vanno:
        # crea-immagine.sh ricava la dimensione delle partizioni con stat, che misurerebbe il collegamento
        if [ -e "$PRODOTTI/$f" ]; then ln "$PRODOTTI/$f" "$ST/$f" 2>/dev/null || cp "$PRODOTTI/$f" "$ST/$f"; fi
    done
    CMDOPZ=()
    for p in "${CMD[@]}"; do CMDOPZ+=(--cmdline "$p"); done
    "$AVVIO/immagine-da-prodotti.sh" "$ST" "$IMMAGINE" --console-seriale "${CMDOPZ[@]}" >"$AREA/immagine-$CHIAVE.log" 2>&1 ||
        { tail -5 "$AREA/immagine-$CHIAVE.log"; rifiuto "costruzione dell'immagine fallita (vedere $AREA/immagine-$CHIAVE.log)"; }
    tail -n 1 "$AREA/immagine-$CHIAVE.log"
    # tiene solo l'immagine corrente (ognuna pesa piu' di 4 GiB)
    for v in "$AREA"/immagine-*.img; do
        [ "$v" = "$IMMAGINE" ] || rm -f "$v"
    done
    rm -rf "$AREA"/prodotti-*
else
    echo "Immagine di prova in cache: $IMMAGINE"
fi

# --- Avvio ---
export QEMU_MEM=$MEM QEMU_SMP=$SMP
if [ "$SENZA_SCHEDA" -eq 1 ]; then
    export QEMU_VGA=${QEMU_VGA:-virtio}
else
    export QEMU_VGA=none
    export QEMU_EXTRA="$QEMU_EXTRA_ARGS${QEMU_AGGIUNTA:+ $QEMU_AGGIUNTA}"
fi
echo "Avvio: scheda ${BDF:-nessuna}, VGA emulata: $QEMU_VGA, kernel: ${CMD[*]:-(predefinito)}"
exec "$BANCO" --disco "$IMMAGINE" --uefi "$ATTESA"
