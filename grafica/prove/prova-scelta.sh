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
FINTO=$DIR/driver-finto.c
CC=${CC:-gcc}
AOSP=${AOSP:-/media/CHUWI-ANDROID/aosp} # solo per le intestazioni hwvulkan e Vulkan (sola lettura)
INC=("-I$AOSP/frameworks/native/vulkan/include" "-I$AOSP/hardware/libhardware/include"
    "-I$AOSP/system/core/libcutils/include" "-I$AOSP/system/core/libsystem/include"
    "-I$AOSP/external/vulkan-headers/include")

usage() {
    cat <<'EOF'
uso: prova-scelta.sh
     prova-scelta.sh --help

Compila gpu_scelta.c per il computer di compilazione (-DCHUWI_PROVA -Wall -Wextra -Werror; le
intestazioni hwvulkan e Vulkan si prendono da $AOSP, predefinito /media/CHUWI-ANDROID/aosp) e lo
esegue su finte cartelle sysfs, una per caso: nessuna scheda, Intel, AMD, Nvidia, virtio-gpu,
produttore sconosciuto, schermo di base (simpledrm), due schede con ogni regola di scelta,
uscita di sicurezza (androidboot.hardware.vulkan), scheda che compare in ritardo, nessuna
scheda per tutto il tempo di attesa. Per ogni caso confronta vendor.chuwi.gpu.vulkan e
vendor.chuwi.gpu.card con l'atteso (e cpuvulkan / fence_inaffidabile, coerenti col driver) e
controlla che pronto=1 sia l'ultima riga; la scelta si prova senza verifica del driver.
Poi la verifica del driver con un driver Vulkan FINTO (prove/driver-finto.c, compilato qui):
trova un dispositivo, nessuno, di un altro produttore, istanza che fallisce, apertura che fallisce,
crash (SIGSEGV), blocco (tempo scaduto), libreria assente, driver forzato senza dispositivo.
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
[ -f "$AOSP/frameworks/native/vulkan/include/hardware/hwvulkan.h" ] || { echo "prova-scelta.sh: mancano le intestazioni hwvulkan in $AOSP" >&2; exit 2; }
"$CC" -std=gnu11 -Wall -Wextra -Werror -DCHUWI_PROVA "${INC[@]}" -o "$BIN" "$SORGENTE" -ldl
echo "compilato: $BIN"
FINTODIR=$TMP/driver
mkdir -p "$FINTODIR"
"$CC" -std=gnu11 -Wall -Wextra -Werror -shared -fPIC "${INC[@]}" -o "$FINTODIR/finto.so" "$FINTO"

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
    local nome=$1 r=$2 vk=$3 card=$4 out ultimo v c cpu fence sfocatura
    shift 4
    TOTALE=$((TOTALE + 1))
    out=$(CHUWI_SYSFS_RADICE=$r CHUWI_PROVA_FORZA=${FORZA:-} "$BIN" --attesa-ms 0 --assestamento-ms 0 --senza-verifica "$@" 2>"$TMP/err") || true
    v=$(sed -n 's/^vendor.chuwi.gpu.vulkan=//p' <<<"$out")
    c=$(sed -n 's/^vendor.chuwi.gpu.card=//p' <<<"$out")
    ultimo=$(tail -n 1 <<<"$out")
    [ "$card" = "-" ] && card=""
    # valori coerenti col driver: software -> Vulkan 1.3 e fence inaffidabili; scheda -> neutri
    cpu=0; fence=false; sfocatura=1
    if [ "$vk" = pastel ]; then cpu=4206592; fence=true; sfocatura=0; fi
    # senza scheda la proprieta' card non deve esistere (init non deve copiare un valore vuoto)
    if [ -z "$card" ] && grep -q '^vendor.chuwi.gpu.card=' <<<"$out"; then c="PRESENTE"; fi
    if [ "$v" = "$vk" ] && [ "$c" = "$card" ] && [ "$ultimo" = "vendor.chuwi.gpu.pronto=1" ] &&
        grep -qx "vendor.chuwi.gpu.cpuvulkan=$cpu" <<<"$out" && grep -qx "vendor.chuwi.gpu.fence_inaffidabile=$fence" <<<"$out" &&
        grep -qx "vendor.chuwi.gpu.sfocatura=$sfocatura" <<<"$out"; then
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
out=$(CHUWI_SYSFS_RADICE=$r "$BIN" --attesa-ms 5000 --assestamento-ms 300 --senza-verifica 2>/dev/null)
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
out=$(CHUWI_SYSFS_RADICE=$r "$BIN" --attesa-ms 700 --assestamento-ms 300 --senza-verifica 2>/dev/null)
fine=$(( ($(date +%s%N) - inizio) / 1000000 ))
if grep -qx 'vendor.chuwi.gpu.vulkan=pastel' <<<"$out" && [ "$fine" -ge 700 ] && [ "$fine" -lt 3000 ]; then
    printf 'OK     %-58s vulkan=pastel dopo %d ms\n' "nessuna scheda per tutta l'attesa" "$fine"
else
    printf 'FALLITO attesa senza schede: %d ms\n%s\n' "$fine" "$out"
    FALLITI=$((FALLITI + 1))
fi

# 6. verifica del driver con un driver Vulkan finto
# verifica <nome> <radice> <vulkan atteso> <frammento del motivo> <nome driver finto> [modo [vendor]]
# Crea una cartella con vulkan.<driver>.so = driver finto (se il nome e' "-" la cartella e' vuota).
verifica() {
    local nome=$1 r=$2 vk=$3 frase=$4 driver=$5 modo=${6:-ok} vendor=${7:-8086} d out v m inizio fine
    TOTALE=$((TOTALE + 1))
    d=$(mktemp -d "$TMP/drv.XXXXXX")
    [ "$driver" = "-" ] || cp "$FINTODIR/finto.so" "$d/vulkan.$driver.so"
    inizio=$(date +%s%N)
    out=$(CHUWI_SYSFS_RADICE=$r CHUWI_PROVA_DIR_DRIVER=$d CHUWI_PROVA_FORZA=${FORZA:-} FINTO_MODO=$modo FINTO_VENDOR=$vendor \
        "$BIN" --attesa-ms 0 --assestamento-ms 0 --verifica-ms "${LIMITE:-3000}" 2>"$TMP/err") || true
    fine=$(( ($(date +%s%N) - inizio) / 1000000 ))
    v=$(sed -n 's/^vendor.chuwi.gpu.vulkan=//p' <<<"$out")
    m=$(sed -n 's/^vendor.chuwi.gpu.motivo=//p' <<<"$out")
    if [ "$v" = "$vk" ] && [[ "$m" == *"$frase"* ]] && [ "$(tail -n 1 <<<"$out")" = "vendor.chuwi.gpu.pronto=1" ]; then
        printf 'OK     %-58s vulkan=%s (%d ms) motivo="%s"\n' "$nome" "$v" "$fine" "$m"
    else
        printf 'FALLITO %-57s atteso vulkan=%s con "%s", ottenuto vulkan=%s motivo="%s"\n' "$nome" "$vk" "$frase" "$v" "$m"
        sed 's/^/        stderr: /' "$TMP/err"
        FALLITI=$((FALLITI + 1))
    fi
}
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected
verifica "Intel, il driver trova un dispositivo Intel: resta intel" "$r" intel "card0 Intel" intel ok 8086
verifica "Intel, il driver non trova dispositivi" "$r" pastel "nessun dispositivo trovato" intel nessuno
verifica "Intel, il dispositivo e' di un altro produttore" "$r" pastel "altro produttore" intel ok 1002
verifica "Intel, vkCreateInstance fallisce" "$r" pastel "istanza Vulkan non creata" intel istanza
verifica "Intel, open() dell'HAL fallisce" "$r" pastel "apertura fallita" intel apertura
verifica "Intel, il driver crasha (SIGSEGV): il servizio sopravvive" "$r" pastel "segnale 11" intel crash
LIMITE=800 verifica "Intel, il driver si pianta: tempo limite 0,8 s" "$r" pastel "tempo scaduto" intel blocco
verifica "Intel, libreria del driver assente" "$r" pastel "non caricabile" -
r=$(nuovo); scheda "$r" 0 $AMD $VGA 1 DP-1:connected
verifica "AMD, il driver radeon trova un dispositivo AMD" "$r" radeon "card0 AMD" radeon ok 1002
verifica "AMD, driver radeon che mostra un dispositivo Intel" "$r" pastel "altro produttore" radeon ok 8086
r=$(nuovo); scheda "$r" 0 $NVIDIA $VGA 1 DP-1:connected
verifica "Nvidia, il driver nouveau trova un dispositivo Nvidia" "$r" nouveau "card0 Nvidia" nouveau ok 10de
# prova richiesta: driver forzato intel su una macchina senza scheda Intel (qui AMD)
r=$(nuovo); scheda "$r" 0 $AMD $VGA 1 DP-1:connected
FORZA=intel verifica "forzato intel su una AMD: il driver Intel non trova nulla" "$r" pastel "vulkan.intel.so: nessun dispositivo trovato, ripiego software" intel nessuno
FORZA=intel verifica "forzato intel su una AMD, driver che trova un AMD: altro produttore" "$r" pastel "altro produttore" intel ok 1002
r=$(nuovo)
FORZA=intel verifica "forzato intel senza nessuna scheda: ripiego" "$r" pastel "nessun dispositivo trovato" intel nessuno
# con il driver software non si verifica nulla (e senza cartella dei driver non si ricade in errori)
r=$(nuovo); scheda "$r" 0 0x1af4 $VGA - Virtual-1:connected
verifica "virtio-gpu: software, nessuna verifica" "$r" pastel "ripiego software" -
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected
FORZA=pastel verifica "forzato pastel su Intel: nessuna verifica" "$r" pastel "forzato" -

# 7. argomenti non validi: errore d'uso (codice 2) e nessuna proprieta'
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
