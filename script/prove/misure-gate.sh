#!/usr/bin/env bash
# Le tre misure del gate 1.6, ripetibili: dimensione dell'immagine, memoria occupata a riposo, tempo
# di avvio. Da lanciare sul server come utente nicfio; avvia la VM con il banco (avvio-qemu.sh) e la
# spegne alla fine. Non scrive in SERVER.md ne' in PIANO.md: i numeri si riportano a mano.
# Ultima riga: "MISURE: immagine=<MiB> MiB ram_riposo=<MiB> MiB avvio=<s> s (...)".
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
# Prodotti: --prodotti, altrimenti <uscita>/target/product/chuwiandroid_x86_64 con <uscita> = OUT_DIR
# (come in AOSP, relativa a aosp/ o assoluta; predefinita out).
USCITA=${OUT_DIR:-out}
case $USCITA in /*) ;; *) USCITA=$LAVORO/aosp/$USCITA ;; esac
PRODOTTI=$USCITA/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5575}
RIPETIZIONI=3
RIPOSO=60
ETICHETTA=""

usage() {
    cat <<'EOF'
uso: misure-gate.sh [--prodotti DIR] [--ripetizioni N] [--riposo S] [--etichetta TESTO]
     misure-gate.sh --help

Misura, sull'immagine in DIR (predefinita: aosp/<OUT_DIR>/target/product/chuwiandroid_x86_64, con
OUT_DIR predefinita out):
  1. dimensione dell'immagine: byte dei file installati nelle partizioni (system, system_ext, product,
     vendor, odm, system_dlkm; "du -sb"), piu' il kernel e le due ramdisk (si legge il file kernel e le
     *.img trovati), in MiB; accanto si stampa anche la dimensione del file super.img (comprende lo
     spazio libero delle partizioni dinamiche) e quella di userdata.img;
  2. memoria occupata a riposo: dopo l'avvio completo e S secondi di riposo (predefinito 60) con la
     schermata iniziale, MemTotal - MemAvailable di /proc/meminfo (MiB; la VM ha 4096 MB), insieme al
     totale PSS di "dumpsys meminfo" e alla zram usata;
  3. tempo di avvio: l'evento boot_progress_enable_screen del registro degli eventi (millisecondi
     dall'accensione del kernel fino allo schermo acceso con la home), in secondi.
La VM viene avviata N volte (predefinito 3) con il banco, come "avvio-qemu.sh <prodotti>"; per la
memoria e l'avvio si riporta la mediana. Nessuna variabile QEMU_* viene impostata: vale il predefinito
(SELinux compreso: la riga "SELinux:" del registro deve dire Enforcing).
  --etichetta TESTO   scritta nell'ultima riga (es. "predefinita" o "senza telefonia")
Registri in /media/CHUWI-ANDROID/log/misure-gate-<data>/.
EOF
}

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --prodotti) PRODOTTI=$2; shift 2 ;;
        --ripetizioni) RIPETIZIONI=$2; shift 2 ;;
        --riposo) RIPOSO=$2; shift 2 ;;
        --etichetta) ETICHETTA=$2; shift 2 ;;
        *) echo "misure-gate.sh: argomento sconosciuto: $1" >&2; exit 2 ;;
    esac
done
[[ "$RIPETIZIONI" =~ ^[0-9]+$ ]] && [ "$RIPETIZIONI" -ge 1 ] || { echo "misure-gate.sh: --ripetizioni non valido" >&2; exit 2; }
[ -d "$PRODOTTI/system" ] || { echo "misure-gate.sh: prodotti non trovati in $PRODOTTI" >&2; exit 2; }

ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(readlink -f "$PRODOTTI/../../..")/host/linux-x86/bin/adb
BANCO=$LAVORO/script/prove/avvio-qemu.sh
SERIALE=127.0.0.1:$PORTA
D=$LOG/misure-gate-$(date +%F-%H%M%S)
mkdir -p "$D"
unset QEMU_SELINUX QEMU_CMDLINE QEMU_VGA QEMU_EXTRA

mediana() { sort -n | awk '{v[NR]=$1} END{if (NR) print v[int((NR+1)/2)]; else print 0}'; }

echo "== 1. Dimensione dell'immagine ($PRODOTTI)"
byte=0
for p in system system_ext product vendor odm system_dlkm; do
    if [ -d "$PRODOTTI/$p" ]; then
        b=$(du -sb "$PRODOTTI/$p" | cut -f1)
        printf '  %-12s %8.1f MiB\n' "$p" "$(awk -v b="$b" 'BEGIN{print b/1048576}')"
        byte=$((byte + b))
    fi
done
for f in kernel vendor_ramdisk.img ramdisk.img; do
    if [ -f "$PRODOTTI/$f" ]; then
        b=$(stat -c %s "$PRODOTTI/$f")
        printf '  %-12s %8.1f MiB\n' "$f" "$(awk -v b="$b" 'BEGIN{print b/1048576}')"
        byte=$((byte + b))
    fi
done
IMMAGINE=$(awk -v b="$byte" 'BEGIN{printf "%.0f", b/1048576}')
SUPER=$(stat -c %s "$PRODOTTI/super.img" 2>/dev/null || echo 0)
USERDATA=$(stat -c %s "$PRODOTTI/userdata.img" 2>/dev/null || echo 0)
echo "  totale installato + kernel + ramdisk: $IMMAGINE MiB"
PART=0
for p in system system_ext product vendor odm system_dlkm; do
    [ -f "$PRODOTTI/$p.img" ] && PART=$((PART + $(stat -c %s "$PRODOTTI/$p.img")))
done
PARTIZIONI=$(awk -v b="$PART" 'BEGIN{printf "%.0f", b/1048576}')
echo "  immagini delle partizioni (come scritte, compresse): $PARTIZIONI MiB"
printf '  (super.img: %.0f MiB con lo spazio libero delle partizioni dinamiche; userdata.img: %.0f MiB)\n' \
    "$(awk -v b="$SUPER" 'BEGIN{print b/1048576}')" "$(awk -v b="$USERDATA" 'BEGIN{print b/1048576}')"

RAM=()
AVVIO=()
PSS=()
for i in $(seq 1 "$RIPETIZIONI"); do
    echo "== Avvio $i di $RIPETIZIONI"
    "$BANCO" --ferma >/dev/null 2>&1 || true
    sleep 3
    if ! timeout 400 "$BANCO" "$PRODOTTI" 300 >"$D/avvio-$i.log" 2>&1; then
        tail -n 3 "$D/avvio-$i.log"
        echo "MISURE: NO (avvio $i non riuscito, vedere $D/avvio-$i.log)"
        "$BANCO" --ferma >/dev/null 2>&1 || true
        exit 1
    fi
    grep -E "^AVVIO|SELinux:" "$D/avvio-$i.log" | tail -n 2 | sed 's/^/  /'
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    sleep 4
    "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    ms=$(timeout 40 "$ADB" -s "$SERIALE" shell "logcat -b events -d | grep -m1 boot_progress_enable_screen" 2>/dev/null | tr -d '\r' | sed -n 's/.*boot_progress_enable_screen: *\([0-9]*\).*/\1/p' | head -n 1)
    sleep "$RIPOSO"
    timeout 40 "$ADB" -s "$SERIALE" shell "cat /proc/meminfo; echo ---; dumpsys meminfo | grep -E 'Total PSS|Total RAM|ZRAM|Free RAM|Used RAM'" >"$D/memoria-$i.txt" 2>&1 || true
    totale=$(sed -n 's/^MemTotal: *\([0-9]*\) kB/\1/p' "$D/memoria-$i.txt" | head -n 1)
    disp=$(sed -n 's/^MemAvailable: *\([0-9]*\) kB/\1/p' "$D/memoria-$i.txt" | head -n 1)
    swap=$(awk '/^SwapTotal:/{t=$2} /^SwapFree:/{f=$2} END{printf "%.0f", (t-f)/1024}' "$D/memoria-$i.txt")
    if [ -z "${ms:-}" ] || [ -z "${totale:-}" ] || [ -z "${disp:-}" ]; then
        echo "MISURE: NO (misura $i incompleta: avvio='${ms:-}' memoria='${totale:-}/${disp:-}', vedere $D/memoria-$i.txt)"
        "$BANCO" --ferma >/dev/null 2>&1 || true
        exit 1
    fi
    usata=$(( (totale - disp) / 1024 ))
    pss=$(sed -n 's/.*Total PSS by process: *//p; s/^ *Total PSS: *\([0-9,.]*\)K.*/\1/p' "$D/memoria-$i.txt" | head -n 1)
    echo "  avvio fino alla home: $(awk -v m="$ms" 'BEGIN{printf "%.1f", m/1000}') s; memoria occupata a riposo: $usata MiB (zram usata: $swap MiB)"
    RAM+=("$usata")
    AVVIO+=("$(awk -v m="$ms" 'BEGIN{printf "%.1f", m/1000}')")
    PSS+=("${pss:-?}")
done
"$BANCO" --ferma >/dev/null 2>&1 || true

RAM_M=$(printf '%s\n' "${RAM[@]}" | mediana)
AVVIO_M=$(printf '%s\n' "${AVVIO[@]}" | mediana)
echo "memoria a riposo per avvio (MiB): ${RAM[*]}; tempi di avvio (s): ${AVVIO[*]}"
echo "MISURE: immagine=$IMMAGINE MiB ram_riposo=$RAM_M MiB avvio=$AVVIO_M s (${ETICHETTA:-predefinita}, partizioni compresse $PARTIZIONI MiB, mediana di $RIPETIZIONI avvii; super.img $(awk -v b="$SUPER" 'BEGIN{printf "%.0f", b/1048576}') MiB)"
