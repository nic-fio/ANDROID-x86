#!/usr/bin/env bash
# Prova in isolamento del binario 2-E (schermo e tocco). Da lanciare sul server come nicfio, senza root.
# Ultima riga: "SCHERMO: SI" oppure "SCHERMO: NO (<motivo>)". Porta adb dell'host: 5585 (QEMU_PORTA_ADB).
#
# 1. Logica: compila schermo_scelta.c con -DCHUWI_PROVA e ne esegue la tabella dei casi (--logica):
#    densita' (dai dpi dichiarati e il ripiego) e orientamento, per tablet, monitor, telefono, misure assenti.
# 2. QEMU: per ogni scenario avvia l'immagine dei prodotti con uno schermo virtio-gpu diverso (risoluzione
#    ed EDID con le misure fisiche scelte dalla prova: drm.edid_firmware) e un touchscreen virtio-multitouch,
#    e controlla via adb che densita' e orientamento siano scelti da soli e sensati (proprieta', wm size,
#    wm density, installOrientation), che l'immagine sia dritta (schermata logica contro schermata fisica)
#    e che un tocco iniettato in un punto noto (QMP, coordinate del pannello) arrivi nel punto giusto
#    dell'immagine, con una e con due dita (prova/tocco.py).
#
# Due modi, scelti da soli guardando i prodotti:
#  - "vero": i prodotti contengono /vendor/bin/chuwi-schermo-scelta (build con il componente
#    hal/schermo): si prova il servizio compilato, con la sua policy, SELinux come nei prodotti (enforcing).
#  - "prova": i prodotti non lo contengono (build precedente): il servizio e il suo .rc vengono aggiunti in
#    una copia della partizione vendor (prova/prepara-prodotti.sh), con il binario compilato per l'host in
#    modo statico (-DCHUWI_PROVA) dietro un piccolo script che ne copia l'esito nelle proprieta'. Stesso .rc,
#    stessa logica; NON provati: Android.bp, le regole SELinux (SELinux permissive per forza, i domini
#    non esistono nella policy dei prodotti). Il modo e' scritto nel registro.
# In entrambi i modi si prova una COPIA dei prodotti (vendor ritoccata: EDID di prova, firmware tolto; nuovo
# super.img); gli originali e l'albero AOSP non vengono toccati.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_SCHERMO_LOG:-$LAVORO/log}
NOME=prova-schermo
STATO=$LOG/$NOME.stato
DIR=$(dirname "$(readlink -f "$0")")
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
CARTELLA_PREDEFINITA=$LAVORO/lavoro/2-E
PORTA=${QEMU_PORTA_ADB:-5585}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)

# Scenari: nome | larghezza px | altezza px | larghezza mm | altezza mm | parametri extra del kernel |
#          densita' attesa | orientamento atteso | ignora_hwc atteso | dimensione logica attesa | disposizione attesa
# (nessun file IDC: il tocco segue da solo la rotazione di installazione, patch-aosp/tocco; i connettori
#  di virtio-gpu non dichiarano nulla: "video=Virtual-1:panel_orientation=..." li fa dichiarare dal kernel,
#  come farebbe i915 per un pannello noto o con una voce nella tabella dei modelli)
SCENARI=(
    "tab10|1200|1920|135|217||240|ORIENTATION_90|1|1920x1200|cw"
    "hi10|800|1280|135|216||160|ORIENTATION_90|1|1280x800|cw"
    "tab10-normale|1200|1920|135|217|video=Virtual-1:panel_orientation=normal|240|ORIENTATION_90|1|1920x1200|cw"
    "tab10-destra|1200|1920|135|217|video=Virtual-1:panel_orientation=right_side_up|240|ORIENTATION_0|0|1920x1200|cw"
    "tab10-sinistra|1200|1920|135|217|video=Virtual-1:panel_orientation=left_side_up|240|ORIENTATION_0|0|1920x1200|ccw"
    "mon24|1920|1080|531|299||160|ORIENTATION_0|0|1920x1080|id"
    "tab10-270|1200|1920|135|217|androidboot.chuwi.rotazione=270|240|ORIENTATION_270|1|1920x1200|ccw"
    "senza-misure|1200|1920|0|0||240|ORIENTATION_90|1|1920x1200|cw"
    "tab10-mostra|1200|1920|135|217|androidboot.chuwi.mostra_tocchi=1|240|ORIENTATION_90|1|1920x1200|cw"
)

usage() {
    cat <<'EOF'
uso: prova-schermo.sh [--prodotti <cartella>] [--cartella <cartella di lavoro>] [--scenari a,b,...] [--senza-qemu]
     prova-schermo.sh --stato
     prova-schermo.sh --help

Prova del binario 2-E (schermo e tocco): logica di scelta (densita', orientamento) e prova in QEMU con
schermi virtuali diversi e tocco virtuale. Vedere l'intestazione dello script per il metodo.
  --prodotti DIR   prodotti della build, in sola lettura
                   (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
  --cartella DIR   cartella di lavoro (predefinito: /media/CHUWI-ANDROID/lavoro/2-E); i risultati e le
                   schermate stanno in <cartella>/risultati/<scenario>/
  --scenari LISTA  scenari da eseguire (predefiniti: tutti)
                     tab10          tablet da 10" 1200x1920 (EDID 135x217 mm), il kernel non dichiara nulla: densita' 240,
                                    ripiego a 90, immagine ruotata, 1920x1200, tocco allineato (senza IDC)
                     hi10           pannello 800x1280 135x216 mm (come il Chuwi Hi10 X1): densita' 160, ripiego a 90
                     tab10-normale  come tab10 con il kernel che dichiara "Normal" (come i915 senza voce del modello): ripiego a 90
                     tab10-destra   il kernel dichiara right_side_up: lo passa drm_hwcomposer (90), il servizio non tocca nulla
                     tab10-sinistra il kernel dichiara left_side_up: drm_hwcomposer da 270, verso opposto
                     mon24          monitor da 24" 1920x1080 (EDID 531x299 mm): densita' 160, nessuna rotazione
                     tab10-270      come tab10 con androidboot.chuwi.rotazione=270 (verso opposto)
                     senza-misure   1200x1920 con EDID senza dimensioni fisiche: ripiego dalla risoluzione, 240
                     tab10-mostra   come tab10 con androidboot.chuwi.mostra_tocchi=1: show_touches e pointer_location
                                    accesi da soli dopo l'avvio (build debuggable)
  il tocco di ogni scenario si prova con il touchscreen virtuale di QEMU montato come il pannello, senza file IDC
  --senza-qemu     solo la logica (nessuna macchina virtuale)
Registro: /media/CHUWI-ANDROID/log/prova-schermo-<data>.log; stato: log/prova-schermo.stato
Porta adb dell'host: 5585 (QEMU_PORTA_ADB). Attesa massima dell'avvio per scenario: 420 s (PROVA_SCHERMO_ATTESA, da alzare se il server e' carico).
Mai spegne QEMU altrui: ferma solo quella della propria porta.
EOF
}

errore_uso() {
    echo "prova-schermo.sh: $1" >&2
    echo "provare: prova-schermo.sh --help" >&2
    exit 2
}

prodotti=$PRODOTTI_PREDEFINITI
cartella=$CARTELLA_PREDEFINITA
elenco=""
con_qemu=1
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato)
            if [ -r "$STATO" ]; then cat "$STATO"; else echo "nessuna esecuzione registrata"; fi
            exit 0
            ;;
        --senza-qemu) con_qemu=0; shift ;;
        --prodotti | --cartella | --scenari)
            [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"
            case "$1" in
                --prodotti) prodotti=$2 ;;
                --cartella) cartella=$2 ;;
                --scenari) elenco=$2 ;;
            esac
            shift 2
            ;;
        *) errore_uso "parametro sconosciuto: $1" ;;
    esac
done
[ -d "$LOG" ] || { echo "prova-schermo.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
data=$(date +%F-%H%M%S)
REG=$LOG/$NOME-$data.log
say() {
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

motivo="errore imprevisto"
finale=0
spegni() { # ferma solo la QEMU della propria porta
    QEMU_PORTA_ADB=$PORTA bash "$AVVIO_QEMU" --ferma >>"$REG" 2>&1 || true
    if [ -n "$ADB" ]; then timeout 10 "$ADB" disconnect "127.0.0.1:$PORTA" >/dev/null 2>&1 || true; fi
}
trap 'rc=$?
      if [ "$con_qemu" -eq 1 ]; then spegni; fi
      if [ "$finale" -eq 0 ]; then
          echo "FALLITO: $motivo" >"$STATO"
          say "SCHERMO: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT

echo "IN CORSO" >"$STATO"
say "=== prova-schermo.sh: $(date '+%F %T') ==="
motivo="gcc non installato"
command -v gcc >/dev/null 2>&1 || exit 1
motivo="cartella di lavoro non trovata: $cartella"
mkdir -p "$cartella" 2>/dev/null || true # il collaudo generale la indica nuova (@LAV@/...)
[ -d "$cartella" ] || exit 1
mkdir -p "$cartella/risultati" "$cartella/prova"

# ---------- 1. logica ----------
motivo="compilazione di schermo_scelta.c fallita"
gcc -O1 -Wall -Wextra -Werror -DCHUWI_PROVA -o "$cartella/prova/schermo-logica" "$DIR/schermo_scelta.c" >>"$REG" 2>&1 || exit 1
motivo="la logica di scelta ha dato errore (vedere $REG)"
"$cartella/prova/schermo-logica" --logica >"$cartella/risultati/logica.txt" 2>&1 || { tail -n 5 "$cartella/risultati/logica.txt" | while IFS= read -r r; do say "  $r"; done; exit 1; }
say "$(tail -n 1 "$cartella/risultati/logica.txt") ($(grep -c '^  ok ' "$cartella/risultati/logica.txt") casi, elenco in $cartella/risultati/logica.txt)"

if [ "$con_qemu" -eq 0 ]; then
    finale=1
    echo "FINITO OK (solo logica)" >"$STATO"
    say "SCHERMO: SI (solo logica)"
    exit 0
fi

# ---------- 2. QEMU ----------
motivo="cartella dei prodotti non trovata: $prodotti"
[ -d "$prodotti" ] || exit 1
motivo="adb non trovato"
[ -n "$ADB" ] || exit 1
motivo="avvio-qemu.sh non trovato: $AVVIO_QEMU"
[ -f "$AVVIO_QEMU" ] || exit 1
motivo="python3 non installato"
command -v python3 >/dev/null 2>&1 || exit 1
motivo="unshare non installato (serve a comporre le immagini senza root)"
command -v unshare >/dev/null 2>&1 || exit 1
motivo="la porta $PORTA e' gia' in uso: un'altra QEMU? (non la spengo)"
if (exec 3<>"/dev/tcp/127.0.0.1/$PORTA") 2>/dev/null; then exit 1; fi

modo=prova
if grep -q 'chuwi-schermo-scelta' "$prodotti/installed-files-vendor.txt" 2>/dev/null; then modo=vero; fi
say "Modo: $modo ($([ "$modo" = vero ] && echo "servizio compilato nei prodotti, SELinux come nei prodotti" || echo "servizio aggiunto a una copia della vendor, SELinux permissive"))"

scenari=()
if [ -n "$elenco" ]; then
    IFS=',' read -r -a richiesti <<<"$elenco"
    for r in "${richiesti[@]}"; do
        trovato=0
        for s in "${SCENARI[@]}"; do
            [ "${s%%|*}" = "$r" ] && { scenari+=("$s"); trovato=1; }
        done
        motivo="scenario sconosciuto: $r"
        [ "$trovato" -eq 1 ] || exit 1
    done
else
    scenari=("${SCENARI[@]}")
fi

# Prodotti di prova: copia dei prodotti con una vendor ritoccata (EDID di prova in /vendor/firmware/edid e,
# in modo "prova", il servizio) e un nuovo super.img: vedere prova/prepara-prodotti.sh. Gli originali non si toccano.
EDIDDIR=$cartella/prova/edid
rm -rf "$EDIDDIR"
mkdir -p "$EDIDDIR"
for s in "${SCENARI[@]}"; do
    IFS='|' read -r n w h mw mh _ <<<"$s"
    python3 -I "$DIR/prova/edid.py" "$w" "$h" "$mw" "$mh" "Prova$n" "$EDIDDIR/$n.bin"
done
statico=-
if [ "$modo" = prova ]; then
    statico=$cartella/prova/schermo-statico
    motivo="compilazione statica del servizio fallita"
    gcc -O1 -static -Wall -Wextra -Werror -DCHUWI_PROVA -o "$statico" "$DIR/schermo_scelta.c" >>"$REG" 2>&1 || exit 1
fi

fallite=0
for s in "${scenari[@]}"; do
    IFS='|' read -r nome w h mw mh extra dens_att or_att ign_att log_att rot_att <<<"$s"
    say "--- scenario $nome: schermo ${w}x${h} (EDID ${mw}x${mh} mm) $extra ---"
    ris=$cartella/risultati/$nome
    rm -rf "$ris"
    mkdir -p "$ris"
    motivo="preparazione dei prodotti di prova fallita (vedere $REG)"
    LAV=$cartella/prova/lav-$nome
    mkdir -p "$LAV"
    bash "$DIR/prova/prepara-prodotti.sh" "$prodotti" "$LAV" "$modo" "$EDIDDIR" "$statico" "$DIR/chuwi-schermo-scelta.rc" >>"$REG" 2>&1 || exit 1
    PRODOTTI_PROVA=$LAV/prodotti
    RUN=$LOG/avvio-qemu-$PORTA.run
    cmd="drm.edid_firmware=Virtual-1:edid/$nome.bin $extra"
    amb=(QEMU_PORTA_ADB=$PORTA QEMU_VGA=none "QEMU_CMDLINE=$cmd"
        "QEMU_EXTRA=-device virtio-gpu-pci,xres=$w,yres=$h -device virtio-multitouch-pci -qmp unix:$cartella/prova/qmp.sock,server,nowait")
    [ "$modo" = vero ] || amb+=(QEMU_SELINUX=permissive)
    motivo="avvio di QEMU fallito nello scenario $nome (vedere $ris/avvio.log)"
    env "${amb[@]}" bash "$AVVIO_QEMU" "$PRODOTTI_PROVA" "${PROVA_SCHERMO_ATTESA:-420}" >"$ris/avvio.log" 2>&1 || { tail -n 5 "$ris/avvio.log" | while IFS= read -r r; do say "  $r"; done; exit 1; }
    seriale=127.0.0.1:$PORTA
    timeout 20 "$ADB" connect "$seriale" >/dev/null 2>&1 || true
    timeout 20 "$ADB" -s "$seriale" root >/dev/null 2>&1 || true
    sleep 3
    timeout 20 "$ADB" connect "$seriale" >/dev/null 2>&1 || true
    sh_g() { timeout 60 "$ADB" -s "$seriale" shell "$1" 2>/dev/null | tr -d '\r'; }
    prop() { sh_g "getprop $1"; }

    sh_g 'logcat -d' >"$ris/logcat.txt" || true
    sh_g 'dmesg' >"$ris/dmesg.txt" || true
    sh_g 'getprop | grep -E "chuwi|lcd_density|surface_flinger|ignore_hwc|ro.boot.chuwi"' >"$ris/proprieta.txt" || true
    sh_g 'dumpsys display' >"$ris/dumpsys-display.txt" || true
    sh_g 'dumpsys input' >"$ris/dumpsys-input.txt" || true
    sh_g 'dumpsys SurfaceFlinger --displays' >"$ris/sf-displays.txt" 2>/dev/null || true
    errori=()
    [ "$(prop vendor.chuwi.schermo.pronto)" = 1 ] || errori+=("il servizio non ha impostato le proprieta'")
    d=$(prop ro.sf.lcd_density)
    o=$(prop ro.surface_flinger.primary_display_orientation)
    i=$(prop debug.sf.ignore_hwc_physical_display_orientation)
    say "  proprieta': ro.sf.lcd_density=$d  orientamento=$o  ignora_hwc=$i  ($(prop vendor.chuwi.schermo.densita_origine); $(prop vendor.chuwi.schermo.connettore) $(prop vendor.chuwi.schermo.modo) mm $(prop vendor.chuwi.schermo.mm))"
    [ "$d" = "$dens_att" ] || errori+=("densita' $d, attesa $dens_att")
    [ "$o" = "$or_att" ] || errori+=("orientamento $o, atteso $or_att")
    [ "$i" = "$ign_att" ] || errori+=("ignora_hwc $i, atteso $ign_att")
    wm_size=$(sh_g 'wm size' | sed -n 's/.*Physical size: //p' | head -n 1)
    wm_dens=$(sh_g 'wm density' | sed -n 's/.*Physical density: //p' | head -n 1)
    inst=$(grep -o 'installOrientation=[0-9]*' "$ris/dumpsys-display.txt" | head -n 1)
    # installOrientation che SurfaceFlinger riferisce al framework: dall'orientamento in cui l'immagine e'
    # disposta sul pannello (cw = 90, ccw = 270, id = 0), qualunque ne sia l'origine (servizio o kernel)
    case "$rot_att" in cw) inst_att=1 ;; ccw) inst_att=3 ;; *) inst_att=0 ;; esac
    [ "$inst" = "installOrientation=$inst_att" ] || errori+=("$inst, atteso installOrientation=$inst_att")
    say "  wm size: $wm_size (atteso $log_att); wm density: $wm_dens (atteso $dens_att); $inst"
    [ "$wm_size" = "$log_att" ] || errori+=("dimensione logica $wm_size, attesa $log_att")
    [ "$wm_dens" = "$dens_att" ] || errori+=("densita' di wm $wm_dens, attesa $dens_att")
    case "$extra" in
        *mostra_tocchi=1*)
            st=""; pl=""
            for _ in 1 2 3 4 5 6 7 8 9 10; do
                st=$(sh_g 'settings get system show_touches'); pl=$(sh_g 'settings get system pointer_location')
                [ "$st" = 1 ] && [ "$pl" = 1 ] && break
                sleep 3
            done
            say "  mostra tocchi: show_touches=$st pointer_location=$pl (attesi 1 e 1)"
            [ "$st" = 1 ] && [ "$pl" = 1 ] || errori+=("mostra_tocchi=1 non ha acceso show_touches/pointer_location")
            ;;
    esac
    grep -q 'QEMU Virtio MultiTouch' "$ris/dumpsys-input.txt" || errori+=("il touchscreen virtuale non compare in dumpsys input")
    if python3 -I "$DIR/prova/tocco.py" "$ADB" "$seriale" "$cartella/prova/qmp.sock" "$RUN/monitor.sock" "$ris" "$nome" \
        --rotazione-attesa "$rot_att" >"$ris/tocco.txt" 2>&1; then :; else errori+=("tocco: $(tail -n 1 "$ris/tocco.txt")"); fi
    while IFS= read -r r; do say "  $r"; done <"$ris/tocco.txt"
    spegni
    rm -rf "$LAV"
    sleep 3
    if [ "${#errori[@]}" -gt 0 ]; then
        say "  scenario $nome: NO (${errori[*]})"
        fallite=$((fallite + 1))
    else
        say "  scenario $nome: SI"
    fi
done

if [ "$fallite" -gt 0 ]; then
    motivo="$fallite scenari falliti (registro $REG, risultati in $cartella/risultati)"
    exit 1
fi
finale=1
echo "FINITO OK" >"$STATO"
say "SCHERMO: SI (modo $modo, ${#scenari[@]} scenari; risultati e schermate in $cartella/risultati)"
