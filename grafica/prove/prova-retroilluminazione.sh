#!/usr/bin/env bash
# Prova della retroilluminazione (terza sessione sul Chuwi, 2026-12-03): un errore di scrittura di
# /sys/class/backlight/<nome>/brightness non deve fermare lo schermo, e i permessi devono essere
# quelli giusti per qualunque retroilluminazione. Da lanciare sul server come nicfio, senza root.
# Ultima riga: "RETROILLUMINAZIONE: SI (...)" oppure "RETROILLUMINAZIONE: NO (<motivo>)".
#
# Una VM non ha una retroilluminazione, quindi il difetto non si vedeva nelle altre prove. Qui si avvia
# l'immagine in QEMU (avvio-qemu.sh, porta adb 5591), si carica a caldo un modulo che registra una
# retroilluminazione finta di classe "backlight" (kernel/prova/backlight-finto/, compilato contro una
# copia minima del kernel: nessun file di kernel/out viene toccato), si porta l'etichetta SELinux dei
# suoi file a sysfs_backlight (come fa chuwi-gpu-scelta all'avvio sulle macchine vere), si riavvia il
# compositore perche' la scopra e si cambia la luminosita' mentre l'immagine si aggiorna.
#   Fase 0, "permessi dell'immagine": cosi' come li lascia ueventd (regola di device/moduli/ueventd.rc);
#   Fase 1, "scrittura rifiutata": sul file di brightness si sovrappone un file di root a sola lettura:
#   ogni scrittura fallisce con EACCES (come sul Chuwi senza la regola di ueventd).
# Modi:
#   --atteso riparato (predefinito) immagine con la correzione: fase 0 senza errori e con il valore scritto
#                     (file system:system 664); fase 1 con "Failed to set brightness" ma senza nessun
#                     "presentOrValidate failed" (patch-aosp/grafica/0005: lo schermo non si ferma);
#   --atteso difetto  immagine senza correzione (la prima build del 2026-12-03): riproduce il difetto,
#                     cioe' (file root 0644, quello del kernel) scritture rifiutate E "presentOrValidate failed ... BAD_PARAMETER".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
DIR=$(dirname "$(readlink -f "$0")")
AVVIO=${AVVIO:-$LAVORO/script/prove/avvio-qemu.sh}
[ -x "$AVVIO" ] || AVVIO=$DIR/../../script/prove/avvio-qemu.sh
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
PRODOTTI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=5591
ATTESO=riparato
MODULO=
ATTESA=420
NOME_BL=finta_backlight
BL=/sys/class/backlight/$NOME_BL

usage() {
    cat <<'EOF'
uso: prova-retroilluminazione.sh [--prodotti DIR] [--atteso riparato|difetto] [--modulo FILE] [--porta P] [--attesa S]
     prova-retroilluminazione.sh --help

Prova in QEMU con una retroilluminazione finta (vedere l'intestazione dello script).
  --prodotti DIR   prodotti dell'immagine (predefinito aosp/out/target/product/chuwiandroid_x86_64)
  --atteso M       riparato (predefinito) o difetto: che cosa deve risultare
  --modulo FILE    modulo gia' compilato (altrimenti si compila contro una copia minima di kernel/out)
  --porta P        porta adb dell'host (predefinita 5591)
  --attesa S       attesa massima dell'avvio (predefinita 420 s)
Registri in /media/CHUWI-ANDROID/log/prova-retroilluminazione-<data>/ (avvio.out, logcat-fase0.txt,
logcat-fase1.txt, riassunto.txt). Spegne la propria VM alla fine.
EOF
}
errore_uso() { echo "prova-retroilluminazione.sh: $1" >&2; echo "provare: prova-retroilluminazione.sh --help" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"; PRODOTTI=$2; shift 2 ;;
        --atteso) [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"; ATTESO=$2; shift 2 ;;
        --modulo) [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"; MODULO=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"; PORTA=$2; shift 2 ;;
        --attesa) [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"; ATTESA=$2; shift 2 ;;
        *) errore_uso "parametro sconosciuto: $1" ;;
    esac
done
case $ATTESO in riparato | difetto) ;; *) errore_uso "--atteso vale riparato o difetto" ;; esac
[ -x "$ADB" ] || { echo "RETROILLUMINAZIONE: NO (adb non trovato)"; exit 1; }
[ -d "$PRODOTTI" ] || { echo "RETROILLUMINAZIONE: NO (prodotti non trovati: $PRODOTTI)"; exit 1; }

REG=$LOG/prova-retroilluminazione-$(date +%F-%H%M%S)-$$
mkdir -p "$REG"
S=127.0.0.1:$PORTA
adbs() { "$ADB" -s "$S" "$@"; }
sh_guest() { adbs shell "$1"; }
fine() { # fine <SI|NO> <testo>
    trap - ERR
    QEMU_PORTA_ADB=$PORTA bash "$AVVIO" --ferma >>"$REG/avvio.out" 2>&1 || true
    echo "$1 $2" >"$REG/riassunto.txt"
    echo "RETROILLUMINAZIONE: $1 ($2)"
    if [ "$1" = SI ]; then exit 0; else exit 1; fi
}
trap 'fine NO "errore imprevisto (riga $LINENO), vedere $REG"' ERR

# --- 1. il modulo finto -----------------------------------------------------------------------------
if [ -z "$MODULO" ]; then
    KOUT=$LAVORO/kernel/out
    SRC=$LAVORO/kernel/src
    COPIA=$REG/kout
    mkdir -p "$COPIA" "$REG/modulo"
    # copia MINIMA del kernel compilato (qualche MB): kernel/out non viene mai toccato
    (cd "$KOUT" && rsync -a --relative include arch/x86/include scripts tools/objtool .config Makefile Module.symvers "$COPIA/")
    ln -sfn "$SRC" "$COPIA/source"
    cp "$DIR/../../kernel/prova/backlight-finto/"{backlight_finto.c,Makefile} "$REG/modulo/" 2>/dev/null ||
        cp "$LAVORO/progetto/kernel/prova/backlight-finto/"{backlight_finto.c,Makefile} "$REG/modulo/"
    make -C "$SRC" O="$COPIA" M="$REG/modulo" modules >"$REG/modulo.out" 2>&1 || fine NO "il modulo finto non si compila (vedere $REG/modulo.out)"
    MODULO=$REG/modulo/backlight_finto.ko
fi
[ -f "$MODULO" ] || fine NO "modulo non trovato: $MODULO"

# --- 2. avvio ---------------------------------------------------------------------------------------
QEMU_PORTA_ADB=$PORTA bash "$AVVIO" "$PRODOTTI" "$ATTESA" >"$REG/avvio.out" 2>&1 || true
grep -q '^AVVIO: SI' "$REG/avvio.out" || fine NO "l'immagine non si avvia (vedere $REG/avvio.out)"
adbs root >/dev/null 2>&1 || true
sleep 3
"$ADB" connect "$S" >/dev/null 2>&1 || true
adbs wait-for-device
[ "$(sh_guest 'id -u' | tr -d '\r')" = 0 ] || fine NO "adb root non disponibile (immagine non debuggable?)"

# --- 3. retroilluminazione finta, etichetta, riavvio del compositore ---------------------------------------
adbs push "$MODULO" /data/local/tmp/backlight_finto.ko >/dev/null
sh_guest "insmod /data/local/tmp/backlight_finto.ko" || fine NO "insmod fallito (versione del kernel diversa dal modulo?)"
sleep 2 # ueventd applica le sue regole all'evento di comparsa
fase0_perm=$(sh_guest "stat -c '%a %U %G' $BL/brightness" | tr -d '\r')
sh_guest "cd $BL && chcon u:object_r:sysfs_backlight:s0 brightness bl_power max_brightness scale actual_brightness type"
sh_guest "setprop ctl.restart vendor.hwcomposer-3"
sleep 10
for i in $(seq 1 60); do
    [ "$(sh_guest 'getprop sys.boot_completed' | tr -d '\r')" = 1 ] && sh_guest "logcat -d | grep -q 'Associated backlight $NOME_BL'" && break
    sleep 2
done
sh_guest "logcat -d | grep -q 'Associated backlight $NOME_BL'" || fine NO "il compositore non ha trovato la retroilluminazione finta"
sleep 3

# cambia la luminosita' (e muove lo schermo) varie volte: stampa "<scritture fallite> <presentOrValidate falliti>"
prova_luminosita() { # prova_luminosita <file del registro>
    sh_guest "logcat -c; settings put system screen_brightness_mode 0
        for n in 30 200 60 220 100 30 180 70; do settings put system screen_brightness \$n; input swipe 600 900 600 300 150; sleep 0.4; done
        sleep 2" >/dev/null
    adbs logcat -d | grep -E "drmhwc|SurfaceFlinger|HWC|hwcomposer" >"$1" || true
    echo "$(grep -c 'Failed to set brightness' "$1" || true) $(grep -c 'presentOrValidate failed' "$1" || true)"
}

# --- fase 0: permessi cosi' come li lascia l'immagine ---------------------------------------------------------
sh_guest "echo 480 > $BL/brightness" >/dev/null 2>&1 || true
read -r f0_fail f0_pov < <(prova_luminosita "$REG/logcat-fase0.txt")
f0_valore=$(sh_guest "cat $BL/brightness" | tr -d '\r')
# --- fase 1: scrittura rifiutata, come sul Chuwi senza la regola di ueventd -----------------------------------------
# (chown/chmod non servono: a ogni scrittura il kernel manda un evento "change" e ueventd rimette i permessi
# della sua regola; si sovrappone invece alla sysfs un file di root a sola lettura, 0444, che ueventd non vede)
sh_guest "echo 480 > /data/local/tmp/brightness-ro; chmod 444 /data/local/tmp/brightness-ro; chown root:root /data/local/tmp/brightness-ro;
    mount --bind /data/local/tmp/brightness-ro $BL/brightness"
f1_perm=$(sh_guest "stat -c '%a %U %G' $BL/brightness" | tr -d '\r')
read -r f1_fail f1_pov < <(prova_luminosita "$REG/logcat-fase1.txt")

cat >"$REG/misure.txt" <<EOF
fase 0: file $fase0_perm (modo proprietario gruppo), scritture fallite $f0_fail, presentOrValidate falliti $f0_pov, valore finale $f0_valore
fase 1: file $f1_perm, scritture fallite $f1_fail, presentOrValidate falliti $f1_pov
EOF
cat "$REG/misure.txt"

if [ "$ATTESO" = riparato ]; then
    [ "$fase0_perm" = "664 system system" ] || fine NO "fase 0: permessi $fase0_perm invece di 664 system system (regola di ueventd non applicata)"
    [ "$f0_fail" -eq 0 ] || fine NO "fase 0: $f0_fail scritture della luminosita' fallite"
    [ "$f0_pov" -eq 0 ] || fine NO "fase 0: $f0_pov presentOrValidate falliti"
    [ "$f0_valore" != 480 ] || fine NO "fase 0: la luminosita' non e' cambiata"
    [ "$f1_fail" -gt 0 ] || fine NO "fase 1: nessuna scrittura rifiutata, la prova non riproduce il difetto dei permessi"
    [ "$f1_pov" -eq 0 ] || fine NO "fase 1: $f1_pov presentOrValidate falliti nonostante la correzione"
    fine SI "permessi 664 system; con scrittura rifiutata ($f1_fail volte) nessun presentOrValidate fallito"
else
    [ "$fase0_perm" = "644 root root" ] || fine NO "fase 0: permessi $fase0_perm (l'immagine ha gia' la correzione dei permessi?)"
    [ "$f0_fail" -gt 0 ] || fine NO "difetto non riprodotto: nessuna scrittura rifiutata"
    [ "$f0_pov" -gt 0 ] || fine NO "difetto non riprodotto: scritture rifiutate ($f0_fail) ma nessun presentOrValidate fallito"
    fine SI "difetto riprodotto: $f0_fail scritture rifiutate (EACCES), $f0_pov presentOrValidate BAD_PARAMETER"
fi
