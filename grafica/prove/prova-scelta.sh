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
# /dev finto e vuoto per tutti i casi che non ne preparano uno: l'ioctl DRM fallisce (ENOENT) e si prova
# il ripiego su sysfs, senza mai toccare la /dev/dri vera del computer
DEVVUOTO=$TMP/dev-vuoto
mkdir -p "$DEVVUOTO"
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
    out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$DEVVUOTO CHUWI_PROVA_FORZA=${FORZA:-} "$BIN" --attesa-ms 0 --assestamento-ms 0 --senza-verifica --attesa-nodi-ms 0 "$@" 2>"$TMP/err") || true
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
out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$DEVVUOTO "$BIN" --attesa-ms 5000 --assestamento-ms 300 --senza-verifica --attesa-nodi-ms 0 2>/dev/null)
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
out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$DEVVUOTO "$BIN" --attesa-ms 700 --assestamento-ms 300 --senza-verifica --attesa-nodi-ms 0 2>/dev/null)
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
    # nodi DRM presenti (card0 e renderD128, anche in sysfs): qui si prova solo il driver
    dev=$(mktemp -d "$TMP/dev.XXXXXX"); mkdir -p "$dev/dri"
    [ ! -d "$r/class/drm/card0" ] || mkdir -p "$r/class/drm/card0/device/drm/renderD128"
    : >"$dev/dri/card0"; : >"$dev/dri/renderD128"
    inizio=$(date +%s%N)
    out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$dev CHUWI_PROVA_DIR_DRIVER=$d CHUWI_PROVA_FORZA=${FORZA:-} FINTO_MODO=$modo FINTO_VENDOR=$vendor \
        "$BIN" --attesa-ms 0 --assestamento-ms 0 --attesa-nodi-ms 0 --riprova-ms 20 --verifica-ms "${LIMITE:-3000}" 2>"$TMP/err") || true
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

# 6b. nodi di /dev/dri: la scheda c'e' in sysfs ma ueventd non ha ancora creato i nodi (difetto del
# Chuwi, terza sessione). Driver finto con FINTO_NODO: senza il nodo render non trova nessun dispositivo,
# come ANV senza /dev/dri/renderD128.
# nodi <nome> <vulkan atteso> <frase del motivo> <ritardo nodi in s o "mai"> <attesa-nodi-ms> <tentativi> <riprova-ms> [proprieta attese: chiave=valore ...]
nodi() {
    local nome=$1 vk=$2 frase=$3 ritardo=$4 attesa=$5 tent=$6 riprova=$7 r dev d out v m ok=1 kv inizio fine err
    shift 7
    TOTALE=$((TOTALE + 1))
    r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected
    mkdir -p "$r/class/drm/card0/device/drm/renderD128"
    dev=$(mktemp -d "$TMP/dev.XXXXXX"); mkdir -p "$dev/dri"
    d=$(mktemp -d "$TMP/drv.XXXXXX"); cp "$FINTODIR/finto.so" "$d/vulkan.intel.so"
    : >"$dev/dri/card0"
    if [ "$ritardo" = "0" ]; then : >"$dev/dri/renderD128"
    elif [ "$ritardo" != "mai" ]; then
        ( sleep "$ritardo"; : >"$dev/dri/renderD128" ) &
    fi
    inizio=$(date +%s%N)
    out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$dev CHUWI_PROVA_DIR_DRIVER=$d CHUWI_PROVA_FORZA=${FORZA:-} FINTO_MODO=ok \
        FINTO_NODO=$dev/dri/renderD128 "$BIN" --attesa-ms 0 --assestamento-ms 0 --attesa-nodi-ms "$attesa" \
        --tentativi "$tent" --riprova-ms "$riprova" --verifica-ms 3000 2>"$TMP/err") || true
    fine=$(( ($(date +%s%N) - inizio) / 1000000 ))
    wait
    v=$(sed -n 's/^vendor.chuwi.gpu.vulkan=//p' <<<"$out")
    m=$(sed -n 's/^vendor.chuwi.gpu.motivo=//p' <<<"$out")
    for kv in "$@"; do grep -qx "vendor.chuwi.gpu.$kv" <<<"$out" || ok=0; done
    [[ "$m" == *"$frase"* ]] || ok=0
    [ "$v" = "$vk" ] || ok=0
    [ "$(tail -n 1 <<<"$out")" = "vendor.chuwi.gpu.pronto=1" ] || ok=0
    if [ "$ok" -eq 1 ]; then
        printf 'OK     %-58s vulkan=%s (%d ms) motivo="%s"\n' "$nome" "$v" "$fine" "$m"
    else
        printf 'FALLITO %-57s atteso vulkan=%s con "%s" e %s, ottenuto vulkan=%s motivo="%s" (%d ms)\n' "$nome" "$vk" "$frase" "$*" "$v" "$m" "$fine"
        sed 's/^/        stderr: /' "$TMP/err"; sed 's/^/        uscita: /' <<<"$out"
        FALLITI=$((FALLITI + 1))
    fi
    NODI_ERR=$(cat "$TMP/err")
}
nodi "nodo render subito presente: intel al primo tentativo" intel "card0 Intel" 0 0 3 50 nodi=ok tentativi=1 degradata=0
nodi "nodo render dopo 0,8 s: l'attesa lo aspetta" intel "card0 Intel" 0.8 5000 3 50 nodi=ok tentativi=1 degradata=0
nodi "nodo render dopo 0,8 s, nessuna attesa: la terza prova lo trova" intel "card0 Intel" 0.8 0 3 500 nodi=ok tentativi=3 degradata=0
nodi "nodo render dopo 0,8 s, una sola prova e senza attesa: software" pastel "nodi DRM assenti (renderD128)" 0.8 0 1 50 "nodi=mancano renderD128" tentativi=1 degradata=1
nodi "nodo render mai creato: software con motivo, avviso, nodi" pastel "nodi DRM assenti (renderD128)" mai 600 3 100 "nodi=mancano renderD128" tentativi=3 degradata=1
TOTALE=$((TOTALE + 1))
if grep -q 'ATTENZIONE: GRAFICA SOFTWARE su una scheda Intel (card0)' <<<"$NODI_ERR" && grep -q 'diagnosi: .*dri/card0 modo' <<<"$NODI_ERR" &&
    grep -q 'diagnosi: sysfs della card0 dichiara: renderD128' <<<"$NODI_ERR" && grep -q 'tentativo 1/3 fallito' <<<"$NODI_ERR"; then
    printf 'OK     %-58s avviso, diagnosi di /dev/dri e riprove nel registro\n' "nodo mai creato: registro chiaro"
else
    printf 'FALLITO nodo mai creato: registro incompleto\n'; sed 's/^/        stderr: /' <<<"$NODI_ERR"
    FALLITI=$((FALLITI + 1))
fi
# il software chiesto (forzato) o una scheda senza driver nostro non e' un degrado
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected
TOTALE=$((TOTALE + 1))
out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$DEVVUOTO CHUWI_PROVA_FORZA=pastel "$BIN" --attesa-ms 0 --assestamento-ms 0 --attesa-nodi-ms 0 2>/dev/null) || true
if grep -qx 'vendor.chuwi.gpu.degradata=0' <<<"$out"; then printf 'OK     %-58s degradata=0\n' "software forzato (pastel): nessun degrado"
else printf 'FALLITO software forzato: degradata\n%s\n' "$out"; FALLITI=$((FALLITI + 1)); fi
r=$(nuovo); scheda "$r" 0 0x1af4 $VGA - Virtual-1:connected
TOTALE=$((TOTALE + 1))
out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$DEVVUOTO "$BIN" --attesa-ms 0 --assestamento-ms 0 --attesa-nodi-ms 0 2>/dev/null) || true
if grep -qx 'vendor.chuwi.gpu.degradata=0' <<<"$out"; then printf 'OK     %-58s degradata=0\n' "virtio-gpu (nessun driver nostro): nessun degrado"
else printf 'FALLITO virtio: degradata\n%s\n' "$out"; FALLITI=$((FALLITI + 1)); fi
# il nodo card di un ripiego software (virtio) che compare in ritardo: l'attesa lo aspetta
r=$(nuovo); scheda "$r" 0 0x1af4 $VGA - Virtual-1:connected
dev=$(mktemp -d "$TMP/dev.XXXXXX"); mkdir -p "$dev/dri"
( sleep 0.6; : >"$dev/dri/card0" ) &
inizio=$(date +%s%N)
TOTALE=$((TOTALE + 1))
out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$dev "$BIN" --attesa-ms 0 --assestamento-ms 0 --attesa-nodi-ms 4000 2>/dev/null) || true
fine=$(( ($(date +%s%N) - inizio) / 1000000 ))
wait
if grep -qx 'vendor.chuwi.gpu.nodi=ok' <<<"$out" && [ "$fine" -ge 600 ] && [ "$fine" -lt 3000 ]; then
    printf 'OK     %-58s nodi=ok dopo %d ms\n' "virtio: nodo card in ritardo, atteso" "$fine"
else printf 'FALLITO virtio: nodo card in ritardo (%d ms)\n%s\n' "$fine" "$out"; FALLITI=$((FALLITI + 1)); fi


# 6b. ripiego sysfs: senza ioctl riuscita (nodo assente, o file normale: ENOTTY) la scheda collegata si ricava da
# sysfs "status" e nel registro compare l'avviso del ripiego; nessuna riga "via ioctl"
for modo in assente file; do
    r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected
    dev=$(mktemp -d "$TMP/dev.XXXXXX"); mkdir -p "$dev/dri"
    [ "$modo" = file ] && : >"$dev/dri/card0"
    TOTALE=$((TOTALE + 1))
    out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$dev "$BIN" --attesa-ms 0 --assestamento-ms 0 --senza-verifica --attesa-nodi-ms 0 2>"$TMP/err") || true
    if grep -q 'ioctl DRM non riuscita.*ripiego su sysfs status' "$TMP/err" && ! grep -q 'connettori via ioctl' "$TMP/err" &&
        grep -q 'schermo collegato' "$TMP/err" && grep -q 'collegata' "$TMP/err"; then
        printf 'OK     %-58s avviso e scheda collegata via sysfs\n' "ripiego sysfs (nodo $modo)"
    else
        printf 'FALLITO ripiego sysfs (nodo %s)\n' "$modo"; sed 's/^/        stderr: /' "$TMP/err"; FALLITI=$((FALLITI + 1))
    fi
done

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

# 8. etichette SELinux di sysfs. Dalla 6.1 non le mette piu' il servizio: le applica ueventd con file_contexts
# (grafica/sepolicy/file_contexts). Qui si controlla che quelle espressioni regolari diano, sulle stesse finte cartelle di
# prima, le etichette attese (grafica/prove/etichette-prova.py simula la risoluzione di libselinux), e che il servizio non
# etichetti piu' nulla.
# Struttura come nel kernel: class/drm/cardN e class/backlight/<nome> sono collegamenti ai
# dispositivi sotto devices/, card/device e' un collegamento al dispositivo PCI (o virtio).
# etichette_prova <nome> <radice> <attesi: "<contesto> <percorso relativo>", uno per riga> <vietati>
FC=$DIR/../sepolicy/file_contexts
FC_DEV=$DIR/../../device/sepolicy/file_contexts # voci di sistema (rete, SEL-38)
FCS=$FC # file_contexts caricati da etichette_prova (separati da spazio)
etichette_prova() {
    local nome=$1 r=$2 atteso=$3 vietato=$4 out riga mancanti="" presenti=""
    TOTALE=$((TOTALE + 1))
    out=$(python3 "$DIR/etichette-prova.py" $FCS "$r")
    while IFS= read -r riga; do
        [ -z "$riga" ] || grep -qxF "$riga" <<<"$out" || mancanti="$mancanti [$riga]"
    done <<<"$atteso"
    while IFS= read -r riga; do
        [ -z "$riga" ] || ! grep -qxF "$riga" <<<"$out" || presenti="$presenti [$riga]"
    done <<<"$vietato"
    if [ -z "$mancanti" ] && [ -z "$presenti" ]; then
        printf 'OK     %-58s %s elementi etichettati\n' "$nome" "$(grep -c . <<<"$out")"
    else
        printf 'FALLITO %-57s mancano:%s non attese:%s\n' "$nome" "${mancanti:- nessuna}" "${presenti:- nessuna}"
        sed 's/^/        etichette: /' <<<"$out"
        FALLITI=$((FALLITI + 1))
    fi
}
GPU=u:object_r:sysfs_gpu:s0
RETRO=u:object_r:sysfs_backlight:s0
# a) dGPU PCI dietro una porta, con connettore e retroilluminazione
r=$(nuovo); r=$(cd "$r" && pwd -P)
D=devices/pci0000:00/0000:00:01.1/0000:01:00.0
mkdir -p "$r/bus/pci" "$r/$D/drm/card0" "$r/$D/drm/card0-eDP-1" "$r/$D/backlight/amdgpu_bl0" "$r/class/drm" "$r/class/backlight"
for f in uevent vendor device class boot_vga subsystem_vendor subsystem_device revision resource; do echo x >"$r/$D/$f"; done
ln -s ../../../../bus/pci "$r/$D/subsystem"
ln -s ../../../0000:01:00.0 "$r/$D/drm/card0/device"
ln -s "../../$D/drm/card0" "$r/class/drm/card0"
ln -s "../../$D/drm/card0-eDP-1" "$r/class/drm/card0-eDP-1"
for f in status modes enabled edid; do echo x >"$r/$D/drm/card0-eDP-1/$f"; done
ln -s "../../$D/backlight/amdgpu_bl0" "$r/class/backlight/amdgpu_bl0"
for f in brightness max_brightness actual_brightness type scale bl_power power; do echo 1 >"$r/$D/backlight/amdgpu_bl0/$f"; done
etichette_prova "PCI: attributi, connettore e retroilluminazione" "$r" \
"$GPU $D/uevent
$GPU $D/vendor
$GPU $D/device
$GPU $D/class
$GPU $D/boot_vga
$GPU $D/subsystem_vendor
$GPU $D/subsystem_device
$GPU $D/revision
$GPU $D/drm/card0-eDP-1/status
$GPU $D/drm/card0-eDP-1/modes
$GPU $D/drm/card0-eDP-1/enabled
$RETRO $D/backlight/amdgpu_bl0/brightness
$RETRO $D/backlight/amdgpu_bl0/max_brightness
$RETRO $D/backlight/amdgpu_bl0/actual_brightness" \
"$GPU $D/resource
$GPU $D/drm/card0-eDP-1/edid
$RETRO $D/backlight/amdgpu_bl0/power"
# b) virtio-gpu: la scheda e' un dispositivo virtio, il genitore e' il dispositivo PCI
r=$(nuovo); r=$(cd "$r" && pwd -P)
P=devices/pci0000:00/0000:00:02.0
mkdir -p "$r/bus/pci" "$r/bus/virtio" "$r/$P/virtio0/drm/card0" "$r/class/drm"
for f in uevent vendor device class; do echo x >"$r/$P/$f"; done
echo x >"$r/$P/virtio0/uevent"
echo x >"$r/$P/virtio0/vendor"
ln -s ../../../bus/pci "$r/$P/subsystem"
ln -s ../../../../bus/virtio "$r/$P/virtio0/subsystem"
ln -s ../../../virtio0 "$r/$P/virtio0/drm/card0/device"
ln -s "../../$P/virtio0/drm/card0" "$r/class/drm/card0"
etichette_prova "virtio-gpu: uevent del virtio e attributi del PCI genitore" "$r" \
"$GPU $P/virtio0/uevent
$GPU $P/uevent
$GPU $P/vendor
$GPU $P/device" \
"$GPU $P/virtio0/vendor"
# c) schermo di base (dispositivo di piattaforma): solo uevent
r=$(nuovo); r=$(cd "$r" && pwd -P)
F=devices/platform/simple-framebuffer.0
mkdir -p "$r/bus/platform" "$r/$F/drm/card0" "$r/class/drm"
echo x >"$r/$F/uevent"
echo x >"$r/$F/vendor"
ln -s ../../../bus/platform "$r/$F/subsystem"
ln -s ../../../simple-framebuffer.0 "$r/$F/drm/card0/device"
ln -s "../../$F/drm/card0" "$r/class/drm/card0"
etichette_prova "schermo di base: solo uevent" "$r" "$GPU $F/uevent" "$GPU $F/vendor"
# d) VMD (dominio PCI "pci10000:00", numeri a cinque cifre) e un dispositivo PCI qualunque: stesse etichette (ogni
# dispositivo PCI e' etichettato, decisione del 2026-12-07); file di altri tipi no
r=$(nuovo); r=$(cd "$r" && pwd -P)
V=devices/pci0000:00/0000:00:0e.0/pci10000:00/10000:e0:06.0/10000:e1:00.0
mkdir -p "$r/$V/drm/card0/card0-DP-1"
for f in uevent vendor device class boot_vga subsystem_vendor subsystem_device revision resource config; do echo x >"$r/$V/$f"; done
for f in status modes enabled edid; do echo x >"$r/$V/drm/card0/card0-DP-1/$f"; done
etichette_prova "PCI dietro VMD: attributi e connettore" "$r" \
"$GPU $V/vendor
$GPU $V/boot_vga
$GPU $V/drm/card0/card0-DP-1/status" \
"$GPU $V/config
$GPU $V/resource
$GPU $V/drm/card0/card0-DP-1/edid"
# e) vkms (dispositivo di piattaforma "vkms")
r=$(nuovo); r=$(cd "$r" && pwd -P)
mkdir -p "$r/devices/platform/vkms/drm/card0"
for f in uevent vendor; do echo x >"$r/devices/platform/vkms/$f"; done
etichette_prova "vkms: solo uevent" "$r" "$GPU devices/platform/vkms/uevent" "$GPU devices/platform/vkms/vendor"
# e2) i915 (Hi10 X1 e Hi10 Max): la retroilluminazione e' figlia del connettore, sotto drm/cardN/cardN-eDP-1/intel_backlight,
# senza cartella "backlight" nel percorso (SEL-38). Due schede (card0 e card1) come sui tablet; i file del connettore che non
# sono di retroilluminazione NON devono prendere l'etichetta sysfs_backlight (la voce e' larga sul nome della cartella,
# ma la limitano i nomi dei file).
r=$(nuovo); r=$(cd "$r" && pwd -P)
I=devices/pci0000:00/0000:00:02.0
mkdir -p "$r/$I/drm/card0/card0-DP-1" "$r/$I/drm/card1/card1-eDP-1/intel_backlight" "$r/$I/drm/card1/card1-eDP-1/ddc"
for f in status modes enabled edid dpms; do echo x >"$r/$I/drm/card1/card1-eDP-1/$f"; echo x >"$r/$I/drm/card0/card0-DP-1/$f"; done
for f in brightness actual_brightness max_brightness scale bl_power type power uevent; do echo 1 >"$r/$I/drm/card1/card1-eDP-1/intel_backlight/$f"; done
mkdir -p "$r/$I/drm/card0/card0-DP-1/intel_backlight"
for f in brightness bl_power; do echo 1 >"$r/$I/drm/card0/card0-DP-1/intel_backlight/$f"; done
echo x >"$r/$I/drm/card1/card1-eDP-1/ddc/uevent"
etichette_prova "i915: retroilluminazione sotto il connettore" "$r" \
"$RETRO $I/drm/card1/card1-eDP-1/intel_backlight/bl_power
$RETRO $I/drm/card1/card1-eDP-1/intel_backlight/brightness
$RETRO $I/drm/card1/card1-eDP-1/intel_backlight/actual_brightness
$RETRO $I/drm/card1/card1-eDP-1/intel_backlight/max_brightness
$RETRO $I/drm/card1/card1-eDP-1/intel_backlight/scale
$RETRO $I/drm/card1/card1-eDP-1/intel_backlight/type
$RETRO $I/drm/card0/card0-DP-1/intel_backlight/bl_power
$RETRO $I/drm/card0/card0-DP-1/intel_backlight/brightness
$GPU $I/drm/card1/card1-eDP-1/status
$GPU $I/drm/card1/card1-eDP-1/enabled
$GPU $I/drm/card0/card0-DP-1/status" \
"$RETRO $I/drm/card1/card1-eDP-1/status
$RETRO $I/drm/card1/card1-eDP-1/enabled
$RETRO $I/drm/card1/card1-eDP-1/modes
$RETRO $I/drm/card1/card1-eDP-1/edid
$RETRO $I/drm/card1/card1-eDP-1/dpms
$RETRO $I/drm/card0/card0-DP-1/status
$RETRO $I/drm/card1/card1-eDP-1/intel_backlight/power
$RETRO $I/drm/card1/card1-eDP-1/intel_backlight/uevent
$RETRO $I/drm/card1/card1-eDP-1/ddc/uevent"
# e3) la cartella drm del dispositivo (SEL-39): sysfs_gpu, per poterla elencare; le cartelle delle schede (drm/card1) no
r=$(nuovo); r=$(cd "$r" && pwd -P)
mkdir -p "$r/$I/drm/card0" "$r/$I/drm/card1"
etichette_prova "cartella drm del dispositivo PCI (SEL-39)" "$r" \
"$GPU $I/drm" \
"$GPU $I/drm/card0
$GPU $I/drm/card1"
# e4) MTU delle interfacce di rete (SEL-38, voce in device/sepolicy/file_contexts): solo il file mtu diventa sysfs_net
FCS="$FC $FC_DEV"
NET=u:object_r:sysfs_net:s0
r=$(nuovo); r=$(cd "$r" && pwd -P)
W=devices/pci0000:00/0000:00:14.3/net/wlan0
mkdir -p "$r/$W"
for f in mtu address operstate; do echo x >"$r/$W/$f"; done
etichette_prova "rete: mtu dell'interfaccia Wi-Fi (SEL-38)" "$r" \
"$NET $W/mtu" \
"$NET $W/address
$NET $W/operstate
$NET $W"
FCS=$FC
# f) il servizio non etichetta piu' nulla: nessuna riga ETICHETTA e nessuna proprieta' etichette
r=$(nuovo); r=$(cd "$r" && pwd -P)
mkdir -p "$r/devices/platform/simple-framebuffer.0/drm/card0" "$r/class/drm"
echo x >"$r/devices/platform/simple-framebuffer.0/uevent"
ln -s ../../devices/platform/simple-framebuffer.0/drm/card0 "$r/class/drm/card0"
TOTALE=$((TOTALE + 1))
out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$DEVVUOTO CHUWI_PROVA_FORZA= "$BIN" --attesa-ms 0 --assestamento-ms 0 --senza-verifica --attesa-nodi-ms 0 2>/dev/null) || true
if ! grep -q '^ETICHETTA\|gpu.etichette' <<<"$out" && [ "$(tail -n 1 <<<"$out")" = "vendor.chuwi.gpu.pronto=1" ]; then
    printf 'OK     %-58s nessuna etichetta dal servizio\n' "il servizio non etichetta piu' sysfs"
else
    printf 'FALLITO il servizio non etichetta piu'"'"' sysfs\n'
    FALLITI=$((FALLITI + 1))
fi

# 9. nessun dispositivo DRM: senza_drm=1 (e il .rc carica vkms); con una scheda senza_drm=0;
# nel ripasso (--ripasso) la proprieta' non si rimette e pronto=1 resta l'ultima riga.
senza_drm_prova() {
    local nome=$1 r=$2 atteso=$3 out v ultimo pronto_ok=0
    shift 3
    TOTALE=$((TOTALE + 1))
    out=$(CHUWI_SYSFS_RADICE=$r CHUWI_DEV_RADICE=$DEVVUOTO CHUWI_PROVA_FORZA= "$BIN" --attesa-ms 0 --assestamento-ms 0 --senza-verifica --attesa-nodi-ms 0 "$@" 2>/dev/null) || true
    v=$(sed -n 's/^vendor.chuwi.gpu.senza_drm=//p' <<<"$out")
    ultimo=$(tail -n 1 <<<"$out")
    # nel ripasso "pronto" NON si rimette (la regola .rc ripartirebbe all'infinito); altrimenti e' l'ultima riga
    case " $* " in
        *" --ripasso "*) grep -q '^vendor.chuwi.gpu.pronto=' <<<"$out" || pronto_ok=1 ;;
        *) [ "$ultimo" = "vendor.chuwi.gpu.pronto=1" ] && pronto_ok=1 ;;
    esac
    if [ "$v" = "$atteso" ] && [ "$pronto_ok" -eq 1 ]; then
        printf 'OK     %-58s senza_drm=%s\n' "$nome" "${v:-assente}"
    else
        printf 'FALLITO %-57s atteso senza_drm=%s, ottenuto "%s", ultima riga=%s\n' "$nome" "${atteso:-assente}" "$v" "$ultimo"
        FALLITI=$((FALLITI + 1))
    fi
}
r=$(nuovo); senza_drm_prova "nessuna scheda: senza_drm=1" "$r" 1
r=$(nuovo); scheda "$r" 0 $INTEL $VGA 1 eDP-1:connected; senza_drm_prova "una scheda: senza_drm=0" "$r" 0
r=$(nuovo); scheda "$r" 0 - - - Virtual-1:connected; senza_drm_prova "schermo di base (simpledrm): senza_drm=0" "$r" 0
r=$(nuovo); senza_drm_prova "ripasso senza scheda: la proprieta' non si rimette" "$r" "" --ripasso
r=$(nuovo); scheda "$r" 0 - - - Virtual-1:connected; senza_drm_prova "ripasso con la scheda vkms: nessuna proprieta'" "$r" "" --ripasso

echo "casi: $TOTALE, falliti: $FALLITI"
if [ "$FALLITI" -eq 0 ]; then
    echo "PROVA SCELTA: SI"
else
    echo "PROVA SCELTA: NO ($FALLITI casi falliti)"
    exit 1
fi
