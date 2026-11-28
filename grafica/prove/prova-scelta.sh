#!/usr/bin/env bash
# Prova del servizio di scelta della grafica (scelta/gpu_scelta.c) fuori da Android, con una
# finta cartella sysfs. Compila il sorgente con -DCHUWI_PROVA (che sostituisce /sys con la
# cartella indicata da CHUWI_SYSFS_RADICE e stampa le proprieta' su stdout invece di
# impostarle) e controlla l'esito di ogni caso. Da lanciare sul server (serve gcc).
# Ultima riga: PROVA SCELTA: SI | PROVA SCELTA: NO (n casi falliti). Codice d'uscita 0 / 1.
set -Eeuo pipefail

SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
SORGENTE=$DIR/../scelta/gpu_scelta.c
CC=${CC:-gcc}

usage() {
    cat <<'EOF'
uso: prova-scelta.sh
     prova-scelta.sh --help

Compila gpu_scelta.c per il computer di compilazione (-DCHUWI_PROVA -Wall -Wextra -Werror) e lo
esegue su finte cartelle sysfs, una per caso: nessuna scheda, Intel, AMD, Nvidia, virtio-gpu,
produttore sconosciuto, schermo di base (simpledrm), due schede con ogni regola di scelta,
uscita di sicurezza (androidboot.hardware.vulkan), scheda che compare in ritardo, nessuna
scheda per tutto il tempo di attesa. Per ogni caso confronta vendor.chuwi.gpu.vulkan e
vendor.chuwi.gpu.card con l'atteso e controlla che pronto=1 sia l'ultima riga.
Il binario di prova non e' quello di Android: il ramo CHUWI_PROVA non e' compilato in Android.
EOF
}

case "${1:-}" in
    -h | --help) usage; exit 0 ;;
    "") ;;
    *) echo "prova-scelta.sh: argomento sconosciuto: $1" >&2; exit 2 ;;
esac

[ -f "$SORGENTE" ] || { echo "prova-scelta.sh: manca $SORGENTE" >&2; exit 2; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
BIN=$TMP/chuwi-gpu-scelta
"$CC" -std=gnu11 -Wall -Wextra -Werror -DCHUWI_PROVA -o "$BIN" "$SORGENTE"
echo "compilato: $BIN"

FALLITI=0
TOTALE=0

# Finta sysfs. scheda <radice> <N> <vendor|-> <classe|-> <boot_vga|-> [connettore:stato ...]
# "-" = file assente (come per un dispositivo di piattaforma senza PCI).
scheda() {
    local r=$1 n=$2 vendor=$3 classe=$4 boot=$5 c
    shift 5
    mkdir -p "$r/class/drm/card$n/device"
    [ "$vendor" = "-" ] || echo "$vendor" >"$r/class/drm/card$n/device/vendor"
    [ "$classe" = "-" ] || echo "$classe" >"$r/class/drm/card$n/device/class"
    [ "$boot" = "-" ] || echo "$boot" >"$r/class/drm/card$n/device/boot_vga"
    for c in "$@"; do
        mkdir -p "$r/class/drm/card$n-${c%%:*}"
        echo "${c#*:}" >"$r/class/drm/card$n-${c%%:*}/status"
    done
}

# prova <nome> <radice> <vulkan atteso> <card atteso o -> [argomenti del programma]
# Variabile d'ambiente FORZA (facoltativa) = valore di androidboot.hardware.vulkan.
prova() {
    local nome=$1 r=$2 vk=$3 card=$4 out ultimo v c
    shift 4
    TOTALE=$((TOTALE + 1))
    out=$(CHUWI_SYSFS_RADICE=$r CHUWI_PROVA_FORZA=${FORZA:-} "$BIN" --attesa-ms 0 --assestamento-ms 0 "$@" 2>"$TMP/err") || true
    v=$(sed -n 's/^vendor.chuwi.gpu.vulkan=//p' <<<"$out")
    c=$(sed -n 's/^vendor.chuwi.gpu.card=//p' <<<"$out")
    ultimo=$(tail -n 1 <<<"$out")
    [ "$card" = "-" ] && card=""
    if [ "$v" = "$vk" ] && [ "$c" = "$card" ] && [ "$ultimo" = "vendor.chuwi.gpu.pronto=1" ]; then
        printf 'OK     %-58s vulkan=%s card=%s\n' "$nome" "$v" "${c:--}"
    else
        printf 'FALLITO %-57s atteso vulkan=%s card=%s, ottenuto vulkan=%s card=%s ultima riga=%s\n' \
            "$nome" "$vk" "${card:--}" "$v" "${c:--}" "$ultimo"
        sed 's/^/        stderr: /' "$TMP/err"
        FALLITI=$((FALLITI + 1))
    fi
}

nuovo() { # nuova finta sysfs vuota, stampa il percorso
    local r
    r=$(mktemp -d "$TMP/sysfs.XXXXXX")
    echo "$r"
}

VGA=0x030000
SCHEDA3D=0x030200
INTEL=0x8086
AMD=0x1002
NVIDIA=0x10de

# 1. nessuna scheda: cartella class/drm assente, e cartella presente ma vuota
r=$(nuovo); prova "nessuna scheda (sysfs senza class/drm)" "$r" pastel -
r=$(nuovo); mkdir -p "$r/class/drm"; prova "nessuna scheda (class/drm vuota)" "$r" pastel -
# solo connettori senza scheda e voci che non sono schede
r=$(nuovo); mkdir -p "$r/class/drm/card0-HDMI-A-1" "$r/class/drm/renderD128" "$r/class/drm/version"
prova "nessuna scheda (solo connettori e nodi render)" "$r" pastel -

# 2. una scheda per produttore
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected; prova "Intel" "$r" intel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 $AMD $VGA 1 DP-1:connected; prova "AMD" "$r" radeon /dev/dri/card0
r=$(nuovo); scheda "$r" 0 $NVIDIA $VGA 1 DP-1:connected; prova "Nvidia" "$r" nouveau /dev/dri/card0
r=$(nuovo); scheda "$r" 0 $NVIDIA $SCHEDA3D - ; prova "Nvidia classe 3D, senza connettori" "$r" nouveau /dev/dri/card0
r=$(nuovo); scheda "$r" 0 0x1af4 $VGA - Virtual-1:connected; prova "virtio-gpu: ripiego software sulla stessa scheda" "$r" pastel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 0x1234 $VGA - Virtual-1:connected; prova "produttore sconosciuto (0x1234, QEMU -vga std)" "$r" pastel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 $INTEL 0x048000 - ; prova "produttore Intel ma classe PCI non display" "$r" pastel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 - - - Virtual-1:connected; prova "schermo di base (simpledrm: nessun PCI)" "$r" pastel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 $AMD $VGA 1 DP-1:disconnected; prova "AMD con connettore scollegato (comunque scelta)" "$r" radeon /dev/dri/card0

# 3. due schede: ogni passo della regola
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected; scheda "$r" 1 $AMD $VGA 0
prova "iGPU+dGPU, schermo sulla Intel" "$r" intel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1; scheda "$r" 1 $AMD $VGA 0 DP-1:connected
prova "iGPU+dGPU, schermo sulla AMD (regola 1: connettore)" "$r" radeon /dev/dri/card1
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected; scheda "$r" 1 $AMD $VGA 0 DP-1:connected
prova "due collegate, boot_vga sulla Intel (regola 3)" "$r" intel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 0 eDP-1:connected; scheda "$r" 1 $AMD $VGA 1 DP-1:connected
prova "due collegate, boot_vga sulla AMD (regola 3)" "$r" radeon /dev/dri/card1
r=$(nuovo); scheda "$r" 0 $INTEL $VGA - eDP-1:connected; scheda "$r" 1 $AMD $VGA - DP-1:connected
prova "due collegate, nessun boot_vga: numero piu' basso (regola 4)" "$r" intel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 $AMD $VGA - ; scheda "$r" 1 $NVIDIA $VGA -
prova "due senza connettori ne' boot_vga: numero piu' basso" "$r" radeon /dev/dri/card0
r=$(nuovo); scheda "$r" 0 - - - Virtual-1:connected; scheda "$r" 1 $AMD $VGA 0 DP-1:connected
prova "schermo di base + AMD, entrambe collegate: vince chi ha il driver (regola 2)" "$r" radeon /dev/dri/card1
r=$(nuovo); scheda "$r" 0 - - - Virtual-1:connected; scheda "$r" 1 $AMD $VGA 0
prova "schermo di base collegato + AMD senza schermo: ripiego su card0 (regola 1)" "$r" pastel /dev/dri/card0
r=$(nuovo); scheda "$r" 0 0x1af4 $VGA - Virtual-1:connected; scheda "$r" 1 $INTEL $VGA - eDP-1:connected
prova "virtio-gpu + Intel, entrambe collegate: vince Intel (regola 2)" "$r" intel /dev/dri/card1
# numerazione a due cifre: i connettori di card1 non sono quelli di card10
r=$(nuovo); scheda "$r" 1 $AMD $VGA 0 DP-1:disconnected; scheda "$r" 10 $INTEL $VGA 0 eDP-1:connected
prova "card1 e card10: i connettori vanno alla scheda giusta" "$r" intel /dev/dri/card10

# 4. uscita di sicurezza dalla riga di comando del kernel
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected
FORZA=pastel prova "forzato pastel su una Intel" "$r" pastel /dev/dri/card0
FORZA=radeon prova "forzato radeon (la scheda per lo schermo resta la stessa)" "$r" radeon /dev/dri/card0
FORZA=pippo prova "valore forzato non valido: ignorato" "$r" intel /dev/dri/card0
r=$(nuovo); FORZA=intel prova "forzato intel senza schede" "$r" intel -

# 5. attesa: scheda che compare in ritardo, e nessuna scheda per tutto il tempo
r=$(nuovo)
( sleep 0.6; scheda "$r" 0 $AMD $VGA 1 DP-1:connected ) &
inizio=$(date +%s%N)
TOTALE=$((TOTALE + 1))
out=$(CHUWI_SYSFS_RADICE=$r "$BIN" --attesa-ms 5000 --assestamento-ms 300 2>/dev/null)
fine=$(( ($(date +%s%N) - inizio) / 1000000 ))
wait
if grep -qx 'vendor.chuwi.gpu.vulkan=radeon' <<<"$out" && [ "$fine" -ge 600 ] && [ "$fine" -lt 4000 ]; then
    printf 'OK     %-58s vulkan=radeon dopo %d ms\n' "scheda che compare dopo 0,6 s" "$fine"
else
    printf 'FALLITO scheda che compare in ritardo: %d ms\n%s\n' "$fine" "$out"
    FALLITI=$((FALLITI + 1))
fi
r=$(nuovo)
inizio=$(date +%s%N)
TOTALE=$((TOTALE + 1))
out=$(CHUWI_SYSFS_RADICE=$r "$BIN" --attesa-ms 700 --assestamento-ms 300 2>/dev/null)
fine=$(( ($(date +%s%N) - inizio) / 1000000 ))
if grep -qx 'vendor.chuwi.gpu.vulkan=pastel' <<<"$out" && [ "$fine" -ge 700 ] && [ "$fine" -lt 3000 ]; then
    printf 'OK     %-58s vulkan=pastel dopo %d ms\n' "nessuna scheda per tutta l'attesa" "$fine"
else
    printf 'FALLITO attesa senza schede: %d ms\n%s\n' "$fine" "$out"
    FALLITI=$((FALLITI + 1))
fi

# 6. argomenti non validi: errore d'uso (codice 2) e nessuna proprieta'
TOTALE=$((TOTALE + 1))
rc=0
out=$("$BIN" --attesa-ms abc 2>/dev/null) || rc=$?
if [ "$rc" -eq 2 ] && [ -z "$out" ]; then
    printf 'OK     %-58s codice 2\n' "argomento non valido"
else
    printf 'FALLITO argomento non valido: codice %d, uscita "%s"\n' "$rc" "$out"
    FALLITI=$((FALLITI + 1))
fi

echo "casi: $TOTALE, falliti: $FALLITI"
if [ "$FALLITI" -eq 0 ]; then
    echo "PROVA SCELTA: SI"
else
    echo "PROVA SCELTA: NO ($FALLITI casi falliti)"
    exit 1
fi
