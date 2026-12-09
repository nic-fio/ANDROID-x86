#!/usr/bin/env bash
# Prova "come sul tablet" della diagnosi (binario 2-C): l'immagine live vera (copiata, mai toccata) avviata
# in QEMU con OVMF/UEFI come chiavetta usb-storage su xhci, 8 GB, scheda usb-net per il tethering
# (rete utente 10.1.2.0/24: la rotta verso 192.168.0.2:8765 esce dal NAT di QEMU verso il server
# stesso), ricevitore vero sulla porta 8765 con cartella di prova. Verifica: (1) sessione con kmsg
# (righe chuwi-live:), logcat, stato.log con mount senza dischi interni e proprieta' vendor/boot;
# (2) registri sulla partizione chuwi-log della chiavetta (letti dall'overlay dopo lo spegnimento);
# (3) sys.boot_completed=1. Da lanciare sul server come utente nicfio, in background. Niente sudo.
# Uso: prova-live-tablet.sh [immagine]  (predefinita lavoro/tablet-1/live.img). Ultima riga: "LIVE DIAGNOSI: SI/NO (motivo)".
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin
LAVORO=/media/CHUWI-ANDROID
case ${1:-} in -h | --help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; -*) echo "opzione sconosciuta: $1" >&2; exit 2 ;; esac
IMG=${1:-$LAVORO/lavoro/tablet-1/live.img}
[ -f "$IMG" ] || { echo "LIVE DIAGNOSI: NO (immagine non trovata: $IMG)"; exit 1; }
RIC_NOSTRO=0
AREA=$LAVORO/lavoro/2-C/prova-live
PORTA=5583
PROVE=$LAVORO/script/prove
HOSTBIN=$LAVORO/aosp/out/host/linux-x86/bin
DIR=$(dirname "$(readlink -f "$0")")
RIC=$(dirname "$DIR")/ricevitore-diagnosi.sh
ADB=$HOSTBIN/adb
no() { echo "LIVE DIAGNOSI: NO ($1)"; exit 1; }
fermati() {
    QEMU_TIENI=1 QEMU_PORTA_ADB=$PORTA "$PROVE/avvio-qemu.sh" --ferma >/dev/null 2>&1 || true
    # si spegne solo il ricevitore avviato da questa prova, mai quello vero gia' attivo
    [ "$RIC_NOSTRO" = 1 ] && DIAGNOSI_PIDFILE=$LAVORO/log/ricevitore-diagnosi.pid bash "$RIC" --ferma >/dev/null 2>&1 || true
}
trap fermati EXIT

rm -rf "$AREA"
mkdir -p "$AREA/tablet"
cp --sparse=always "$IMG" "$AREA/live.img"
sha_prima=$(sha256sum "$IMG" | cut -d' ' -f1)
# Dal 2026-12-09 (R-A9) la voce "con diagnosi" non e' piu' nel menu: la diagnosi si accende aggiungendo
# chuwi.diagnosi=1 alle options della voce android, sulla copia dell'immagine (la ESP parte a 1 MiB).
MTOOLS_SKIP_CHECK=1 mtype -i "$AREA/live.img@@1M" ::/loader/entries/android.conf \
    | sed 's|^\(options .*\)$|\1 chuwi.diagnosi=1|' >"$AREA/android.conf" || no "lettura di android.conf dall'immagine"
grep -q 'chuwi.diagnosi=1$' "$AREA/android.conf" || no "android.conf senza options"
MTOOLS_SKIP_CHECK=1 mcopy -o -i "$AREA/live.img@@1M" "$AREA/android.conf" ::/loader/entries/android.conf || no "scrittura di android.conf nell'immagine"
off=$(( $(sfdisk -d "$AREA/live.img" | grep chuwi-log | sed -E 's/.*start= *([0-9]+),.*/\1/') * 512 ))
[ -n "$off" ] || no "partizione chuwi-log non trovata nell'immagine"
echo "offset chuwi-log: $off"

ss -ltn | grep -q ':8765 ' && no "la porta 8765 e' occupata (un ricevitore vero e' gia' attivo)"
bash "$RIC" --cartella "$AREA/tablet" >/dev/null || no "ricevitore non partito"
RIC_NOSTRO=1

esito=0
QEMU_PORTA_ADB=$PORTA QEMU_MEM=8192 QEMU_DISCO_TIPO=usb QEMU_TIENI=1 \
    QEMU_EXTRA="-netdev user,id=tel,net=10.1.2.0/24,host=10.1.2.2,dhcpstart=10.1.2.15 -device usb-net,netdev=tel,bus=xhci.0" \
    "$PROVE/avvio-qemu.sh" --disco "$AREA/live.img" --uefi 420 >"$AREA/avvio.out" 2>&1 || esito=$?
tail -n 2 "$AREA/avvio.out"
[ "$(tail -n 1 "$AREA/avvio.out")" = "AVVIO: SI" ] || no "(3) l'avvio non e' arrivato alla home: $(tail -n 1 "$AREA/avvio.out")"
bc=$("$ADB" -s 127.0.0.1:$PORTA shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
[ "$bc" = 1 ] || no "(3) sys.boot_completed='$bc'"
sleep 25 # il tempo di far arrivare l'ultimo blocco e di far copiare la riserva (ogni 3 s)

S=$(ls -1d "$AREA"/tablet/*/ 2>/dev/null | head -n 1 || true)
[ -n "$S" ] || no "(1) nessuna sessione ricevuta"
echo "sessione: $S ($(ls "$S" | tr '\n' ' '))"
for f in kmsg.log logcat.log stato.log diag.log; do [ -s "$S/$f" ] || no "(1) $f mancante o vuoto"; done
grep -aq "chuwi-live:" "$S/kmsg.log" || no "(1) kmsg.log senza righe chuwi-live:"
grep -aq "ActivityManager" "$S/logcat.log" || no "(1) logcat.log senza righe del sistema"
grep -aq "dhcp bound" "$S/diag.log" || no "(1) diag.log senza DHCP"
grep -aq "vendor.chuwi" "$S/stato.log" || echo "nota: stato.log senza proprieta' vendor.chuwi.* (grafica non avviata?)"
grep -aq "sys.boot_completed" "$S/stato.log" || no "(1) stato.log senza le proprieta' di avvio"
# dischi interni: nessun nvme/mmc montato (il disco interno di questa prova non c'e', ma si controlla comunque)
if grep -a "^/dev/block" "$S/stato.log" | grep -aE "nvme|mmcblk" | grep -av "chuwi-diag" >/dev/null; then no "(1) stato.log: montato un disco interno"; fi
echo "mount dalla sessione (ultima istantanea):"
awk '/^=== /{buf=""} {buf=buf $0 "\n"} END{printf "%s", buf}' "$S/stato.log" | grep -a "^/dev\|^[a-z]* /dev" | grep -a " /dev/block\| /vendor\| /data\|riserva" | head -8 | cut -c1-120

fermati
trap - EXIT
[ "$sha_prima" = "$(sha256sum "$IMG" | cut -d' ' -f1)" ] || no "l'immagine originale e' cambiata"
OV=$(ls -1 "$LAVORO"/log/avvio-qemu-$PORTA.run/*.qcow2 2>/dev/null | head -n 1 || true)
[ -n "$OV" ] || no "(2) overlay non trovato (QEMU_TIENI)"
qemu-img convert -O raw "$OV" "$AREA/dopo.img" || no "(2) conversione dell'overlay fallita"
rm -rf "$LAVORO/log/avvio-qemu-$PORTA.run"
sess=$("$HOSTBIN/debugfs" -R "ls -p /" "$AREA/dopo.img?offset=$off" 2>/dev/null | awk -F/ '$6 ~ /^[0-9]+-[0-9]+-/ { print $6; exit }')
[ -n "$sess" ] || no "(2) nessuna cartella di sessione sulla riserva"
for f in kmsg.log logcat.log stato.log diag.log; do
    "$HOSTBIN/debugfs" -R "cat /$sess/$f" "$AREA/dopo.img?offset=$off" >"$AREA/riserva-$f" 2>/dev/null
    [ -s "$AREA/riserva-$f" ] || no "(2) $f vuoto sulla riserva"
done
grep -aq "chuwi-live:" "$AREA/riserva-kmsg.log" || no "(2) kmsg della riserva senza chuwi-live:"
echo "riserva: /$sess kmsg $(wc -c <"$AREA/riserva-kmsg.log") byte, logcat $(wc -c <"$AREA/riserva-logcat.log") byte"
echo "LIVE DIAGNOSI: SI"
