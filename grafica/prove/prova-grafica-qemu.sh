#!/usr/bin/env bash
# Prova d'avvio della grafica nostra in QEMU (fase 1.5, senza scheda vera). Da lanciare sul server.
# Usa il banco script/prove/avvio-qemu.sh, poi controlla che il driver scelto sia quello atteso,
# che il launcher resti in primo piano e system_server e launcher non cambino pid per il tempo di
# stabilita', che non ci siano crash/ANR/watchdog e che lo schermo (screendump dal monitor di
# QEMU) non sia nero. Registra gli avc: denied. Spegne QEMU alla fine (avvio-qemu.sh --ferma).
# Ultima riga: "PROVA GRAFICA <caso>: SI" oppure "PROVA GRAFICA <caso>: NO (<motivo>)".
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
BANCO=$LAVORO/script/prove/avvio-qemu.sh
# Prodotti: variabile PRODOTTI, altrimenti <uscita>/target/product/chuwiandroid_x86_64 con <uscita> = OUT_DIR
# (come in AOSP, relativa a aosp/ o assoluta; predefinita out).
USCITA=${OUT_DIR:-out}
case $USCITA in /*) ;; *) USCITA=$LAVORO/aosp/$USCITA ;; esac
PRODOTTI=${PRODOTTI:-$USCITA/target/product/chuwiandroid_x86_64}
PORTA=${QEMU_PORTA_ADB:-5575}
SERIALE=127.0.0.1:$PORTA
MON=$LOG/avvio-qemu-$PORTA.run/monitor.sock

usage() {
    cat <<'EOF'
uso: prova-grafica-qemu.sh <caso> [secondi di stabilita'] [secondi di attesa dell'avvio]
     prova-grafica-qemu.sh --help

Casi (ognuno con il driver Vulkan atteso e il frammento atteso in vendor.chuwi.gpu.motivo):
  virtio    QEMU_VGA=virtio            atteso pastel, motivo "virtio-gpu"
  std       scheda predefinita (bochs) atteso pastel, motivo "produttore non riconosciuto"
  forza     bochs + androidboot.hardware.vulkan=intel
                                       atteso pastel, motivo "vulkan.intel.so: ... ripiego software"
  vmware    QEMU_VGA=vmware            atteso pastel, motivo "produttore non riconosciuto"; prova del
                                       ripiego "dumb-generic" di minigbm con vmwgfx (che finora ciclava)
  nessuna   QEMU_VGA=none              nessun dispositivo DRM: il servizio carica il modulo vkms (schermo
                                       virtuale). Atteso pastel, motivo "schermo di base" (card0 e' vkms),
                                       vendor.chuwi.gpu.senza_drm=1, modulo vkms caricato (lsmod) e card0
                                       presente in /sys/class/drm: se vkms non si carica la prova da NO.
                                       Solo l'avvio (adb), niente schermo
  simpledrm UEFI con schermo di base   atteso pastel, motivo "schermo di base": avvia da un'immagine disco
                                       UEFI (variabile DISCO, da avvio/immagine-da-prodotti.sh) con
                                       QEMU_VGA=none e uno schermo ramfb (nessun dispositivo PCI: il kernel
                                       usa simpledrm sul framebuffer lasciato da UEFI); come gli altri casi
                                       controlla launcher, stabilita', crash e schermata
  nodi-tardi QEMU_VGA=virtio           corsa fra sysfs e /dev (terza sessione sul Chuwi): dopo l'avvio, con adb root,
                                       si esegue il VERO servizio /vendor/bin/chuwi-gpu-scelta in uno spazio di mount
                                       privato in cui /dev/dri e' nascosto da un tmpfs: (a) i nodi ricompaiono dopo 3 s: il
                                       servizio deve aspettarli (registro "nodi DRM della card0 presenti ... dopo ~3000 ms",
                                       vendor.chuwi.gpu.nodi=ok); (b) non ricompaiono: dopo l'attesa (1,5 s) avviso a livello E,
                                       righe "diagnosi:", nodi="mancano ...". All'avvio normale: nodi=ok, degradata=0.
                                       Solo avvio e proprieta' (niente schermo ne' stabilita')
Controlli (tranne "nessuna" e "nodi-tardi"): AVVIO: SI, launcher in primo piano, stesso pid di system_server e
launcher dopo il tempo di stabilita' (predefinito 300 s), 0 crash/ANR/watchdog, schermata non nera,
codec (script/prove/prova-codec.sh: elenco con avc/opus e MP4 H.264 da screenrecord).
Registri in /media/CHUWI-ANDROID/log/prova-grafica-<caso>-<data>/ (proprieta', avc, logcat, schermata).
Variabili: PRODOTTI (cartella dei prodotti; predefinita aosp/<OUT_DIR>/target/product/chuwiandroid_x86_64
con OUT_DIR predefinita out), DISCO (immagine UEFI, solo per simpledrm), QEMU_PORTA_ADB, e quelle del banco (QEMU_*); in
particolare QEMU_SELINUX=permissive avvia in permissive (diagnosi) senza cambiare i prodotti, che sono
in enforcing.
EOF
}

caso=${1:-}
case $caso in
    -h | --help) usage; exit 0 ;;
    virtio) export QEMU_VGA=virtio; ATTESO_MOTIVO="virtio-gpu" ;;
    std) ATTESO_MOTIVO="produttore non riconosciuto" ;;
    forza) export QEMU_CMDLINE="${QEMU_CMDLINE:-} androidboot.hardware.vulkan=intel"; ATTESO_MOTIVO="vulkan.intel.so" ;;
    vmware) export QEMU_VGA=vmware; ATTESO_MOTIVO="produttore non riconosciuto" ;;
    nessuna) export QEMU_VGA=none; ATTESO_MOTIVO="schermo di base" ;;
    nodi-tardi) export QEMU_VGA=virtio; ATTESO_MOTIVO="virtio-gpu" ;;
    simpledrm)
        [ -n "${DISCO:-}" ] && [ -f "${DISCO:-}" ] || { echo "prova-grafica-qemu.sh: il caso simpledrm vuole DISCO=<immagine UEFI> (avvio/immagine-da-prodotti.sh)" >&2; exit 2; }
        export QEMU_VGA=none QEMU_EXTRA="${QEMU_EXTRA:-} -device ramfb"
        ATTESO_MOTIVO="schermo di base" ;;
    *) echo "prova-grafica-qemu.sh: caso sconosciuto '$caso' (virtio std forza vmware nessuna nodi-tardi simpledrm)" >&2; exit 2 ;;
esac
STAB=${2:-300}
ATTESA=${3:-300}
D=$LOG/prova-grafica-$caso-$(date +%F-%H%M%S)
mkdir -p "$D"
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(readlink -f "$PRODOTTI/../../..")/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb)
A() { timeout 60 "$ADB" -s "$SERIALE" "$@"; }
esito() { # esito <SI|NO> [motivo]
    "$BANCO" --ferma >/dev/null 2>&1 || true
    if [ "$1" = SI ]; then echo "PROVA GRAFICA $caso: SI"; exit 0; fi
    echo "PROVA GRAFICA $caso: NO ($2)"; exit 1
}

monitor() {
    [ -S "$MON" ] || return 1
    timeout 20 python3 -I -c '
import socket, sys
s = socket.socket(socket.AF_UNIX); s.settimeout(3); s.connect(sys.argv[1])
def leggi():
    out = b""
    try:
        while True:
            d = s.recv(65536)
            if not d: break
            out += d
            if b"(qemu)" in out[-32:]: break
    except socket.timeout: pass
    return out
leggi(); s.sendall(sys.argv[2].encode() + b"\n"); sys.stdout.write(leggi().decode("utf-8", "replace"))
' "$MON" "$1"
}

# Frazione di pixel non neri e numero di colori distinti di un file PPM (P6).
analizza_ppm() {
    python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
parti = d.split(None, 4)
w, h = int(parti[1]), int(parti[2])
px = d[len(d) - w * h * 3:]
n = w * h
non_neri = sum(1 for i in range(0, len(px), 3 * 97) if px[i] or px[i + 1] or px[i + 2])
campioni = len(range(0, len(px), 3 * 97))
colori = len({px[i:i + 3] for i in range(0, len(px), 3 * 97)})
print("%dx%d non_neri=%.3f colori=%d" % (w, h, non_neri / campioni, colori))
' "$1"
}

if [ "$caso" = simpledrm ]; then
    echo "== caso $caso: avvio UEFI ($DISCO)"
    comando_avvio=("$BANCO" --disco "$DISCO" --uefi "$ATTESA")
else
    echo "== caso $caso: avvio ($PRODOTTI)"
    comando_avvio=("$BANCO" "$PRODOTTI" "$ATTESA")
fi
if ! "${comando_avvio[@]}" >"$D/avvio.txt" 2>&1; then
    tail -5 "$D/avvio.txt"
    esito NO "il banco ha risposto AVVIO: NO ($(tail -n 1 "$D/avvio.txt"))"
fi
tail -n 3 "$D/avvio.txt"

A shell getprop >"$D/proprieta.txt" 2>&1 || true
for p in vendor.chuwi.gpu.vulkan vendor.chuwi.gpu.card vendor.chuwi.gpu.motivo vendor.chuwi.gpu.cpuvulkan \
    vendor.chuwi.gpu.nodi vendor.chuwi.gpu.tentativi vendor.chuwi.gpu.degradata \
    vendor.chuwi.gpu.pronto ro.hardware.vulkan vendor.hwc.drm.device ro.surface_flinger.supports_background_blur; do
    printf '%s=%s\n' "$p" "$(A shell getprop "$p" | tr -d '\r')"
done | tee "$D/grafica.txt"
vk=$(sed -n 's/^vendor.chuwi.gpu.vulkan=//p' "$D/grafica.txt")
motivo=$(sed -n 's/^vendor.chuwi.gpu.motivo=//p' "$D/grafica.txt")
[ "$vk" = pastel ] || esito NO "vendor.chuwi.gpu.vulkan='$vk', atteso pastel"
[[ "$motivo" == *"$ATTESO_MOTIVO"* ]] || esito NO "motivo '$motivo' senza '$ATTESO_MOTIVO'"

pid_di() { A shell pidof "$1" 2>/dev/null | tr -d '\r' | awk '{print $1}'; }
primo_piano() {
    A shell dumpsys activity activities 2>/dev/null | tr -d '\r' | sed -n 's/.*topResumedActivity=ActivityRecord{[^ ]* [^ ]* \([^ /]*\)\/.*/\1/p' | head -n 1
}
controlli() { # etichetta
    local ss lau pk
    ss=$(pid_di system_server)
    pk=$(primo_piano)
    lau=$([ -n "$pk" ] && pid_di "$pk" || true)
    echo "[$1] system_server=$ss primo_piano=${pk:-?} pid=${lau:-?}" | tee -a "$D/stabilita.txt"
    PID_SS=$ss PID_LAU=$lau PK=$pk
}

if [ "$caso" = nodi-tardi ]; then
    A shell getprop sys.boot_completed | grep -q 1 || esito NO "boot non completato"
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 2
    # all'avvio normale i nodi c'erano gia': nodi=ok, nessun degrado, nessuna verifica (virtio non ha driver nostro)
    [ "$(sed -n 's/^vendor.chuwi.gpu.nodi=//p' "$D/grafica.txt")" = ok ] || esito NO "all'avvio vendor.chuwi.gpu.nodi non e' ok"
    [ "$(sed -n 's/^vendor.chuwi.gpu.degradata=//p' "$D/grafica.txt")" = 0 ] || esito NO "all'avvio vendor.chuwi.gpu.degradata non e' 0"
    # (a) nodi nascosti per 3 s da un tmpfs nello spazio di mount del solo processo di prova
    A logcat -c
    A shell "unshare -m sh -c 'mount -t tmpfs tmpfs /dev/dri; (sleep 3; umount /dev/dri) & /vendor/bin/chuwi-gpu-scelta --attesa-ms 0 --assestamento-ms 0 --attesa-nodi-ms 8000; wait'" >"$D/nodi-a.txt" 2>&1 || true
    A logcat -b all -d | grep chuwi-gpu >"$D/nodi-a-log.txt" || true
    cat "$D/nodi-a-log.txt" | cut -c1-200
    ms=$(sed -n 's/.*nodi DRM della card0 presenti: .* (dopo \([0-9]*\) ms).*/\1/p' "$D/nodi-a-log.txt" | head -n 1)
    [ -n "$ms" ] || esito NO "(a) il servizio non ha registrato i nodi presenti dopo l'attesa"
    [ "$ms" -ge 2500 ] && [ "$ms" -le 5000 ] || esito NO "(a) attesa di $ms ms, attesi circa 3000"
    [ "$(A shell getprop vendor.chuwi.gpu.nodi | tr -d '\r')" = ok ] || esito NO "(a) vendor.chuwi.gpu.nodi non e' ok dopo l'attesa"
    # (b) i nodi non tornano: dopo 1,5 s il servizio va avanti con un avviso e con la diagnosi di /dev/dri
    A logcat -c
    A shell "unshare -m sh -c 'mount -t tmpfs tmpfs /dev/dri; /vendor/bin/chuwi-gpu-scelta --attesa-ms 0 --assestamento-ms 0 --attesa-nodi-ms 1500'" >"$D/nodi-b.txt" 2>&1 || true
    A logcat -b all -d | grep chuwi-gpu >"$D/nodi-b-log.txt" || true
    cat "$D/nodi-b-log.txt" | cut -c1-200
    grep -q ' E chuwi-gpu: nodi DRM della card0: mancano card0 dopo' "$D/nodi-b-log.txt" || esito NO "(b) manca l'avviso (livello E) sui nodi mancanti"
    grep -q 'chuwi-gpu: diagnosi: /dev/dri' "$D/nodi-b-log.txt" || esito NO "(b) manca la diagnosi di /dev/dri"
    grep -q 'chuwi-gpu: diagnosi: sysfs della card0 dichiara:' "$D/nodi-b-log.txt" || esito NO "(b) manca l'elenco di sysfs"
    [ "$(A shell getprop vendor.chuwi.gpu.nodi | tr -d '\r')" = "mancano card0" ] || esito NO "(b) vendor.chuwi.gpu.nodi non dice quali nodi mancano"
    echo "nodi-tardi: (a) attesa $ms ms, (b) avviso e diagnosi presenti" | tee "$D/nodi-esito.txt"
    esito SI
fi

if [ "$caso" = nessuna ]; then
    A shell getprop sys.boot_completed | grep -q 1 || esito NO "boot non completato"
    sleep 20
    # senza scheda deve esserci vkms: senza_drm=1, modulo caricato (serve root: in enforcing la shell di adb non
    # legge /proc/modules), card0 presente. Prima di questa prova l'attesa era "nessuna scheda" (anteriore a vkms).
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 2
    senza=$(A shell getprop vendor.chuwi.gpu.senza_drm | tr -d '\r')
    mods=$(A shell "grep -c '^vkms ' /proc/modules" 2>/dev/null | tr -d '\r' || true)
    drm=$(A shell "ls /sys/class/drm" 2>/dev/null | tr -d '\r' | tr '\n' ' ')
    echo "senza_drm=$senza modulo vkms caricato=${mods:-0} /sys/class/drm: $drm" | tee "$D/vkms.txt"
    [ "$senza" = 1 ] || esito NO "senza_drm='$senza', atteso 1 (nessun dispositivo DRM)"
    [ "${mods:-0}" = 1 ] || esito NO "il modulo vkms non risulta caricato (/proc/modules)"
    case " $drm" in *" card0 "*) ;; *) esito NO "card0 assente in /sys/class/drm ($drm)" ;; esac
    A shell dumpsys activity activities 2>/dev/null | grep -c "ActivityRecord" >/dev/null || true
    A logcat -b all -d >"$D/logcat.txt" 2>&1 || true
    crash=$(grep -c -E "FATAL EXCEPTION|ANR in|WATCHDOG KILLING|Process .* has died" "$D/logcat.txt" || true)
    echo "avvio senza scheda: crash/ANR/watchdog nel registro = $crash"
    esito SI
fi

controlli inizio
ss0=$PID_SS lau0=$PID_LAU pk0=$PK
case ${pk0:-} in *launcher*) ;; *) esito NO "primo piano '${pk0:-?}' non e' il launcher" ;; esac
mon_png=$D/schermata.ppm
monitor "screendump $mon_png" >/dev/null 2>&1 || true
if [ -s "$mon_png" ]; then
    r=$(analizza_ppm "$mon_png"); echo "schermata iniziale: $r"
    echo "$r" >"$D/schermata.txt"
fi
echo "== stabilita': $STAB s"
sleep "$STAB"
controlli fine
A logcat -b all -d >"$D/logcat.txt" 2>&1 || true
A shell dmesg 2>/dev/null | grep -i "avc" >"$D/avc-dmesg.txt" || true
grep "avc:  *denied" "$D/logcat.txt" "$D/avc-dmesg.txt" 2>/dev/null | sed 's/^[^:]*://' | sort | uniq -c | sort -rn >"$D/avc.txt" || true
echo "avc: denied distinti: $(wc -l <"$D/avc.txt") (vedi $D/avc.txt)"
crash=$(grep -c -E "FATAL EXCEPTION|ANR in|WATCHDOG KILLING" "$D/logcat.txt" || true)
echo "crash/ANR/watchdog: $crash"
monitor "screendump $D/schermata-fine.ppm" >/dev/null 2>&1 || true
[ -s "$D/schermata-fine.ppm" ] && { r=$(analizza_ppm "$D/schermata-fine.ppm"); echo "schermata finale: $r"; echo "$r" >"$D/schermata.txt"; }
[ "$PID_SS" = "$ss0" ] || esito NO "system_server ha cambiato pid ($ss0 -> $PID_SS)"
[ "$PID_LAU" = "$lau0" ] || esito NO "il launcher ha cambiato pid ($lau0 -> $PID_LAU)"
[ "$crash" -eq 0 ] || esito NO "$crash crash/ANR/watchdog nel registro"
# codec software (lista e codificatore H.264 con screenrecord): serve a scrcpy, registrazione, browser
echo "== codec"
"$LAVORO/script/prove/prova-codec.sh" --porta "$PORTA" --fps-min 15 | tee "$D/codec-esito.txt" | tail -n 6
tail -n 1 "$D/codec-esito.txt" | grep -q '^CODEC: SI' || esito NO "codec: $(tail -n 1 "$D/codec-esito.txt")"
[ -s "$D/schermata.txt" ] || esito NO "schermata non ottenuta dal monitor"
nn=$(sed -n 's/.*non_neri=\([0-9.]*\).*/\1/p' "$D/schermata.txt")
awk -v n="$nn" 'BEGIN{exit !(n > 0.05)}' || esito NO "schermo nero (non_neri=$nn)"
esito SI
