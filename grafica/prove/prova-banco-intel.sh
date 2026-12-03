#!/usr/bin/env bash
# Banco Intel: avvia un'immagine UEFI (di norma l'immagine live del tablet) in QEMU con la grafica
# integrata Intel del server passata alla VM (script/prove/scheda-vera-avvia.sh) e giudica cosa succede
# nel guest. Serve a vedere in VM i difetti della grafica Intel vera (Xe-LP Gen12) prima di riscrivere
# la chiavetta: il difetto dei buffer di minigbm (vkCreateImage ... native buffer failed) e, dopo la
# correzione, la home raggiunta con il driver Intel in uso.
# Prerequisito (una volta, da root, dalla sessione principale): la scheda preparata con
# script/prove/scheda-vera-prepara.sh <BDF> --consenti-vga-avvio e una NUOVA sessione ssh (memlock).
# Da lanciare sul server come utente nicfio. Spegne sempre la VM alla fine.
# Ultima riga: "BANCO INTEL: SI (motivo)" oppure "BANCO INTEL: NO (motivo)". Uscita 0 = SI, 1 = NO, 2 = uso errato.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
DIR=$(dirname "$(readlink -f "$0")")
AVVIA=${AVVIA:-$LAVORO/script/prove/scheda-vera-avvia.sh}
[ -x "$AVVIA" ] || AVVIA=$DIR/../../script/prove/scheda-vera-avvia.sh
BDF=0000:00:02.0
IMMAGINE=$LAVORO/lavoro/tablet-2/live.img
PORTA=5581
MEM=6144
ATTESA=240
MODO=corretto
ATTESO=intel

usage() {
    cat <<'EOF'
uso: prova-banco-intel.sh [opzioni]
     prova-banco-intel.sh --stato
     prova-banco-intel.sh --help

Avvia l'immagine in QEMU (scheda-vera-avvia.sh --disco: l'immagine non viene modificata, ogni
scrittura va in un overlay che si cancella) con la grafica Intel in passthrough, aspetta l'avvio,
raccoglie i registri (logcat via adb se risponde; altrimenti, o in piu', la partizione chuwi-log
dell'immagine live, dove la diagnosi scrive kmsg e logcat anche se adb tace) e li giudica.
Due modi:
  --modo corretto   (predefinito) verifica la correzione: SI se avvio completato, home in primo piano,
                    vendor.chuwi.gpu.vulkan = driver atteso, nessun "vkCreateImage w/ native buffer
                    failed", nessun crash di RenderThread ("drawRenderNode called on a context with
                    no surface"), nessun FATAL EXCEPTION di launcher/systemui e SurfaceFlinger mai
                    bloccato in PXP.
  --modo difetto    verifica che il banco RIPRODUCA il difetto di minigbm: SI se il driver scelto e'
                    quello atteso, SurfaceFlinger non e' bloccato in PXP e nei registri compaiono
                    "vkCreateImage w/ native buffer failed" (codice 3294895293) e i crash di RenderThread.
  --immagine F      immagine UEFI da provare (predefinita lavoro/tablet-2/live.img)
  --bdf BDF         funzione 0 della grafica (predefinita 0000:00:02.0, la Intel integrata del server)
  --atteso NOME     driver Vulkan atteso (predefinito intel)
  --porta P         porta adb del server (predefinita 5581)
  --mem MB          RAM del guest (predefinita 6144)
  --attesa S        secondi di attesa dell'avvio (predefinito 240)
Registri in /media/CHUWI-ANDROID/log/prova-banco-intel-<data>/ (avvia.out, logcat.txt, kmsg.txt,
chuwi-log.txt, riassunto.txt). --stato: ultima riga dell'ultima esecuzione.
EOF
}
errore_uso() { echo "prova-banco-intel.sh: $1" >&2; echo "provare: prova-banco-intel.sh --help" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato)
            u=$(ls -dt "$LOG"/prova-banco-intel-*/ 2>/dev/null | head -n 1 || true)
            if [ -n "$u" ] && [ -f "$u/riassunto.txt" ]; then tail -n 1 "$u/riassunto.txt"; else echo "nessuna esecuzione"; fi
            exit 0 ;;
        --modo) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; MODO=$2; shift 2 ;;
        --immagine) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; IMMAGINE=$2; shift 2 ;;
        --bdf) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; BDF=$2; shift 2 ;;
        --atteso) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; ATTESO=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; PORTA=$2; shift 2 ;;
        --mem) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; MEM=$2; shift 2 ;;
        --attesa) [ $# -ge 2 ] || errore_uso "manca il valore di $1"; ATTESA=$2; shift 2 ;;
        *) errore_uso "argomento sconosciuto: $1" ;;
    esac
done
case $MODO in corretto | difetto) ;; *) errore_uso "--modo vuole corretto o difetto" ;; esac
[[ "$PORTA" =~ ^[0-9]+$ && "$MEM" =~ ^[0-9]+$ && "$ATTESA" =~ ^[0-9]+$ ]] || errore_uso "porta, memoria e attesa vogliono numeri"

D=$LOG/prova-banco-intel-$(date +%F-%H%M%S)
mkdir -p "$D"
R=$D/riassunto.txt
: >"$R"
dice() { echo "$*" | tee -a "$R"; }
fine() { # SI|NO motivo
    dice "BANCO INTEL: $1 ($2)"
    [ "$1" = SI ]
    exit $?
}

[ -f "$IMMAGINE" ] || fine NO "immagine $IMMAGINE inesistente"
[ -x "$AVVIA" ] || fine NO "manca $AVVIA"
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
RUN=$LOG/avvio-qemu-$PORTA.run

spegni() {
    QEMU_PORTA_ADB=$PORTA "$AVVIA" --ferma --porta "$PORTA" >/dev/null 2>&1 || true
    rm -rf "$RUN"
}
trap spegni EXIT

dice "== Avvio di $IMMAGINE con la grafica $BDF (porta $PORTA, $MEM MB, attesa $ATTESA s)"
# QEMU_TIENI=1: l'overlay resta fino alla fine, da li' si legge la partizione chuwi-log
QEMU_TIENI=1 "$AVVIA" "$BDF" --disco "$IMMAGINE" --mem "$MEM" --porta "$PORTA" "$ATTESA" >"$D/avvia.out" 2>&1 || true
AVVIO=$(tail -n 1 "$D/avvia.out")
dice "$AVVIO"
grep -E "^In primo piano" "$D/avvia.out" | tee -a "$R" || true
case $AVVIO in
    "SCHEDA VERA: NO"*) fine NO "scheda non pronta: ${AVVIO#SCHEDA VERA: NO }" ;;
esac

# --- Registri ---
S=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$S" "$@" 2>/dev/null | tr -d '\r'; }
: >"$D/logcat.txt"
: >"$D/kmsg.txt"
if [ "$AVVIO" = "AVVIO: SI" ] && [ -n "$ADB" ]; then
    A logcat -b all -d >"$D/logcat.txt" || true
    A shell dmesg >"$D/kmsg.txt" || true
    A shell getprop >"$D/proprieta.txt" || true
    A shell "dumpsys activity activities | grep -m1 -E 'topResumedActivity|ResumedActivity'" >"$D/primo-piano.txt" || true
fi
[ -f "$D/primo-piano.txt" ] || : >"$D/primo-piano.txt"
# partizione chuwi-log dall'overlay (la diagnosi vi scrive kmsg e logcat anche con adb muto)
if [ -f "$RUN/disco0.qcow2" ]; then
    riga=$(sfdisk -d "$IMMAGINE" 2>/dev/null | grep 'name="chuwi-log"' | head -n 1 || true)
    inizio=$(echo "$riga" | sed -n 's/.*start= *\([0-9]*\),.*/\1/p')
    dimens=$(echo "$riga" | sed -n 's/.*size= *\([0-9]*\),.*/\1/p')
    if [ -n "$inizio" ] && [ -n "$dimens" ]; then
        qemu-img convert -f qcow2 -O raw "$RUN/disco0.qcow2" "$D/disco.raw" 2>/dev/null &&
            dd if="$D/disco.raw" of="$D/chuwi-log.raw" bs=512 skip="$inizio" count="$dimens" status=none || true
        rm -f "$D/disco.raw"
        [ ! -f "$D/chuwi-log.raw" ] || { strings -n 8 "$D/chuwi-log.raw" >"$D/chuwi-log.txt"; rm -f "$D/chuwi-log.raw"; }
    fi
fi
[ -f "$D/chuwi-log.txt" ] || : >"$D/chuwi-log.txt"
# la console seriale del banco (kernel) e' un'altra fonte; si cerca la piu' recente di questa esecuzione
cat "$D/logcat.txt" "$D/kmsg.txt" "$D/chuwi-log.txt" >"$D/tutto.txt"
spegni

# --- Giudizio ---
conta() { grep -a -c -E "$1" "$D/tutto.txt" || true; }
VK=$(sed -n 's/^\[vendor.chuwi.gpu.vulkan\]: \[\(.*\)\]/\1/p' "$D/proprieta.txt" 2>/dev/null | head -n 1 || true)
[ -n "$VK" ] || VK=$(grep -a -o -m1 'scelta: vulkan=[a-z0-9_-]*' "$D/tutto.txt" | head -n 1 | sed 's/.*vulkan=//' || true)
MOTIVO_GPU=$(sed -n 's/^\[vendor.chuwi.gpu.motivo\]: \[\(.*\)\]/\1/p' "$D/proprieta.txt" 2>/dev/null | head -n 1 || true)
[ -n "$MOTIVO_GPU" ] || MOTIVO_GPU=$(grep -a -m1 'scelta: vulkan=' "$D/tutto.txt" | sed 's/.*(\(.*\))$/\1/' || true)
N_VK=$(conta 'vkCreateImage w/ native buffer failed')
N_RT=$(conta 'drawRenderNode called on a context with no surface')
N_FATAL=$(conta 'FATAL EXCEPTION')
N_PXP=$(conta 'intel_pxp_(start|get_readiness_status)')
dice "== Esito dei controlli"
dice "driver scelto: ${VK:-?} (${MOTIVO_GPU:-?}); atteso: $ATTESO"
dice "vkCreateImage w/ native buffer failed: $N_VK righe ($(grep -a -m1 -o 'native buffer failed: [0-9-]*' "$D/tutto.txt" || echo -))"
dice "RenderThread 'no surface': $N_RT righe; FATAL EXCEPTION: $N_FATAL righe"
dice "in primo piano: $(head -n 1 "$D/primo-piano.txt" | cut -c1-160)"
dice "SurfaceFlinger bloccato in PXP (intel_pxp_*): $N_PXP righe"
dice "registri: $D"

[ "$VK" = "$ATTESO" ] || fine NO "driver scelto '${VK:-?}', atteso '$ATTESO'"
[ "$N_PXP" -eq 0 ] || fine NO "SurfaceFlinger bloccato in PXP (il kernel ha ancora PXP o manca il MEI): $N_PXP righe intel_pxp_*"

if [ "$MODO" = difetto ]; then
    [ "$N_VK" -gt 0 ] || fine NO "il difetto non si riproduce: nessun 'vkCreateImage w/ native buffer failed' (avvio: $AVVIO)"
    [ "$N_RT" -gt 0 ] || fine NO "vkCreateImage fallisce ma non ci sono crash di RenderThread"
    fine SI "difetto riprodotto: $N_VK errori vkCreateImage, $N_RT crash RenderThread, driver $VK"
fi

[ "$AVVIO" = "AVVIO: SI" ] || fine NO "avvio non completato (${AVVIO#AVVIO: NO })"
grep -q -i "launcher" "$D/primo-piano.txt" || grep -q -E "^In primo piano.*[Ll]auncher" "$D/avvia.out" || fine NO "la home non e' in primo piano ($(head -n 1 "$D/primo-piano.txt" | cut -c1-120))"
[ "$N_VK" -eq 0 ] || fine NO "$N_VK errori vkCreateImage w/ native buffer failed"
[ "$N_RT" -eq 0 ] || fine NO "$N_RT crash di RenderThread (no surface)"
[ "$N_FATAL" -eq 0 ] || fine NO "$N_FATAL FATAL EXCEPTION nel registro"
fine SI "home raggiunta con il driver $VK, nessun errore vkCreateImage, nessun crash RenderThread"
