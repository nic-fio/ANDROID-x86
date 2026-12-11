#!/usr/bin/env bash
# Prova in QEMU dell'audio USB (R-A11, AUD-22): scheda audio USB collegata A CALDO dal monitor di QEMU
# (device_add usb-audio) con la VM gia' avviata e la scheda HDA interna presente. Da lanciare sul server come
# nicfio, senza root. Ultima riga "AUDIO USB: SI" oppure "AUDIO USB: NO (<motivo>)". Porta adb: 5589 (QEMU_PORTA_ADB).
#
# Controlli:
#   1. prima del collegamento: il servizio audio IModule/usb esiste (l'HAL ha istanziato il modulo "usb" dalla
#      policy) e il suono dell'app va sulla scheda HDA (wav interno non vuoto);
#   2. dopo device_add: la scheda compare in /proc/asound/cards come USB-Audio, UsbAlsaManager la notifica
#      (dumpsys usb / dumpsys audio: dispositivo USB collegato) e la policy lo usa come uscita;
#   3. il tono (ProvaAudio, 440 Hz) esce sulla scheda USB (wav usb.wav non silenzio, 440 Hz);
#   4. dopo device_del: si torna all'altoparlante (tono sul wav HDA);
#   5. nessun rifiuto SELinux per audio/USB.
# Limiti di QEMU: usb-audio e' UAC1 solo in uscita a 16 bit (nessun microfono, nessun profilo a 24 bit): ingresso
# USB e formati a 24 bit restano da provare sul tablet.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=prova-usb
STATO=$LOG/$NOME.stato
PRODOTTI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
STRUMENTI=$LAVORO/lavoro/3-C/strumenti
PORTA=${QEMU_PORTA_ADB:-5589}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
MON=$LOG/avvio-qemu-$PORTA.run/monitor.sock

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) sed -n 2,17p "$0"; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) PRODOTTI=$2; shift 2 ;;
        --strumenti) STRUMENTI=$2; shift 2 ;;
        *) echo "prova-usb.sh: argomento sconosciuto: $1" >&2; exit 2 ;;
    esac
done

finale() { echo "AUDIO USB: $1"; case $1 in SI) echo "FINITO OK" >"$STATO" ;; *) echo "FALLITO: ${1#NO }" >"$STATO" ;; esac; }
[ -n "$ADB" ] || { finale "NO (adb non trovato)"; exit 1; }
[ -f "$STRUMENTI/ProvaAudio.apk" ] || { finale "NO (manca $STRUMENTI/ProvaAudio.apk)"; exit 1; }
mkdir -p "$LOG"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
echo "IN CORSO" >"$STATO"
ACCESA=0
pulizia() { set +e; [ "$ACCESA" = 1 ] && QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1; }
trap pulizia EXIT

SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
hmp() { # comando HMP al monitor di QEMU
    timeout 20 python3 -I -c '
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.settimeout(2); s.connect(sys.argv[1])
try: s.recv(65536)
except Exception: pass
s.sendall((sys.argv[2] + "\n").encode()); time.sleep(1)
try: print(s.recv(65536).decode(errors="replace"))
except Exception: pass' "$MON" "$1"
}
segmenti() { # segmenti <wav> -> "<n segmenti attivi> <rms ultimo> <freq ultimo>" (finestre di 100 ms con rms >= 50, unite se distano meno di 1 s)
    python3 -I - "$1" <<'PYEOF'
import array, struct, sys
d = open(sys.argv[1], "rb").read()
ch, fr, corpo = 2, 44100, d
if d[:4] == b"RIFF":
    p = 12
    while p + 8 <= len(d):
        t, n = d[p:p + 4], struct.unpack("<I", d[p + 4:p + 8])[0]
        if t == b"fmt ": _, ch, fr, _, _, _ = struct.unpack("<HHIIHH", d[p + 8:p + 24])
        if t == b"data": corpo = d[p + 8:]; break
        p += 8 + n + (n & 1)
c = array.array("h"); c.frombytes(corpo[: len(corpo) // 2 * 2])
s = c[0::ch]; w = max(1, fr // 10)
att = []
for i in range(0, len(s) - w + 1, w):
    f = s[i:i + w]
    att.append((sum(x * x for x in f) / len(f)) ** 0.5 >= 50)
seg = []  # (inizio, fine) in finestre
for i, a in enumerate(att):
    if not a: continue
    if seg and i - seg[-1][1] <= 10: seg[-1][1] = i
    else: seg.append([i, i])
if not seg:
    print("0 0 0"); sys.exit()
a, b = seg[-1]
best = (0.0, a)
for i in range(a, b + 1):
    f = s[i * w:(i + 1) * w]
    r = (sum(x * x for x in f) / len(f)) ** 0.5
    if r > best[0]: best = (r, i)
f = s[best[1] * w:(best[1] + 1) * w]
rms = best[0]
zc = sum(1 for x, y in zip(f, f[1:]) if x < 0 <= y) * fr / max(1, len(f))
print("%d %d %d" % (len(seg), rms, zc))
PYEOF
}
misura() { # misura <wav> -> "<rms> <freq>" (canale sinistro, finestra piu' forte di 100 ms)
    python3 -I - "$1" <<'PYEOF'
import array, struct, sys
d = open(sys.argv[1], "rb").read()
ch, fr, corpo = 2, 44100, d
if d[:4] == b"RIFF":
    p = 12
    while p + 8 <= len(d):
        t, n = d[p:p + 4], struct.unpack("<I", d[p + 4:p + 8])[0]
        if t == b"fmt ": _, ch, fr, _, _, _ = struct.unpack("<HHIIHH", d[p + 8:p + 24])
        if t == b"data": corpo = d[p + 8:]; break
        p += 8 + n + (n & 1)
c = array.array("h"); c.frombytes(corpo[: len(corpo) // 2 * 2])
s = c[0::ch]; w = max(1, fr // 10); best = (0.0, 0)
for i in range(0, len(s) - w + 1, w):
    f = s[i:i + w]; r = (sum(x * x for x in f) / len(f)) ** 0.5
    if r > best[0]: best = (r, i)
f = s[best[1]:best[1] + w]
print("%d %d" % (best[0], sum(1 for a, b in zip(f, f[1:]) if a < 0 <= b) * fr / max(1, len(f))))
PYEOF
}
suona() { # suona <etichetta>: ProvaAudio per ~12 s
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null
    sh "cmd media_session volume --stream 3 --set 12" >/dev/null
    sh "logcat -c" >/dev/null
    sh "am force-stop org.chuwiandroid.provaaudio" >/dev/null
    sh "am start -W -n org.chuwiandroid.provaaudio/.ProvaAudioActivity" >/dev/null
    sleep 12
    sh "logcat -d -s ProvaAudio:I" >"$D/suono-$1.txt"
    sh "dumpsys media.audio_flinger" >"$D/flinger-$1.txt"
    sh "dumpsys media.audio_policy" >"$D/policy-$1.txt"
}

echo "== 0. VM con HDA interna (wav) e controller xhci (la scheda USB si aggiunge dopo)"
ACCESA=1
QEMU_PORTA_ADB=$PORTA QEMU_EXTRA="-audiodev wav,id=chuwiwav,path=$D/hda.wav -audiodev wav,id=chuwiusbwav,path=$D/usb.wav -device intel-hda,id=chuwihda -device hda-duplex,bus=chuwihda.0,audiodev=chuwiwav -device qemu-xhci,id=xhci" \
    "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
ULTIMA=$(tail -n 1 "$D/avvio-qemu.txt")   # su file/variabile, poi si cerca: niente "| grep -q" sotto pipefail (SIGPIPE, STR-35)
grep -q '^AVVIO: SI' <<<"$ULTIMA" || { finale "NO (la VM non si avvia: $(tail -n 1 "$D/avvio-qemu.txt"))"; exit 1; }
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
[ "$(sh getprop sys.boot_completed)" = 1 ] || { finale "NO (la VM non ha finito l'avvio)"; exit 1; }
A install -r "$STRUMENTI/ProvaAudio.apk" >"$D/install.txt" 2>&1 || problema "installazione di ProvaAudio non riuscita"

echo "== 1. Prima del collegamento"
sh "service list" | grep -i "IModule" >"$D/moduli-hal.txt" || true
cat "$D/moduli-hal.txt"
grep -q 'IModule/usb' "$D/moduli-hal.txt" || problema "il servizio android.hardware.audio.core.IModule/usb non esiste (modulo usb non istanziato)"
suona prima
grep -q 'TRACCIA: stato=1' "$D/suono-prima.txt" || problema "AudioTrack non inizializzata prima del collegamento"

echo "== 2. device_add usb-audio a caldo"
hmp "device_add usb-audio,bus=xhci.0,id=chuwiusb,audiodev=chuwiusbwav,buffer=${USB_BUFFER:-38400}" | tee "$D/device_add.txt"
sleep 8
sh "cat /proc/asound/cards" >"$D/asound-cards.txt"; cat "$D/asound-cards.txt"
grep -qi 'USB-Audio' "$D/asound-cards.txt" || problema "la scheda USB non compare in /proc/asound/cards"
sh "dumpsys usb" >"$D/dumpsys-usb.txt"
sh "dumpsys audio" >"$D/dumpsys-audio.txt"
grep -q 'setWiredDeviceConnectionState.*from UsbAlsaDevice' "$D/dumpsys-audio.txt" || problema "UsbAlsaManager non ha notificato la scheda USB ad AudioService (nessuna riga 'from UsbAlsaDevice' in dumpsys audio)"
sh "dumpsys media.audio_policy" >"$D/policy-collegata.txt"
awk 'tolower($0) ~ /usb/ {print; if (++n == 8) exit}' "$D/dumpsys-audio.txt"   # prime 8 righe con 'usb', da file (niente pipe con head sotto pipefail)
awk 'index($0,"Available output devices"){f=1;next} f&&/^ [A-Za-z]/{f=0} f&&/Port ID/{print}' "$D/policy-collegata.txt" >"$D/disp-usb-out.txt"
cat "$D/disp-usb-out.txt"
grep -q 'AUDIO_DEVICE_OUT_USB' "$D/disp-usb-out.txt" || problema "la policy non ha collegato l'uscita USB (Available output devices)"
suona usb
grep -q 'TRACCIA: stato=1' "$D/suono-usb.txt" || problema "AudioTrack non inizializzata con la scheda USB"
sh "dumpsys media.audio_policy" >"$D/policy-usb.txt"
awk 'tolower($0) ~ /usb/ {print; if (++n == 8) exit}' "$D/policy-usb.txt"
sh "logcat -d -b all" >"$D/logcat-usb.txt"; grep -E "AHAL|AudioDeviceInventory|UsbAlsa|AudioPolicy" "$D/logcat-usb.txt" | tail -n 150 >"$D/hal-usb.txt" || true

echo "== 3. device_del"
hmp "device_del chuwiusb" >"$D/device_del.txt"
sleep 8
suona dopo
sh "cat /proc/asound/cards" >"$D/asound-cards-dopo.txt"
if grep -qi 'USB-Audio' "$D/asound-cards-dopo.txt"; then problema "la scheda USB risulta ancora presente dopo device_del"; fi
awk 'index($0,"Available output devices"){f=1;next} f&&/^ [A-Za-z]/{f=0} f&&/Port ID/{print}' "$D/policy-dopo.txt" >"$D/disp-dopo-out.txt"
echo "-- dopo device_del (uscite disponibili)"; cat "$D/disp-dopo-out.txt"
if grep -q 'AUDIO_DEVICE_OUT_USB' "$D/disp-dopo-out.txt"; then problema "dopo device_del la policy ha ancora l'uscita USB tra gli available output"; fi
grep -q 'AUDIO_DEVICE_OUT_SPEAKER' "$D/disp-dopo-out.txt" || problema "dopo device_del l'altoparlante non e' tra gli available output"
grep -q 'Output devices: 0x2 (AUDIO_DEVICE_OUT_SPEAKER)' "$D/flinger-dopo.txt" || problema "dopo device_del l'uscita primaria di AudioFlinger non e' sull'altoparlante"
if grep -q 'Output devices: 0x4000' "$D/flinger-dopo.txt"; then problema "dopo device_del AudioFlinger ha ancora un'uscita USB"; fi
grep -q 'TRACCIA: stato=1' "$D/suono-dopo.txt" || problema "AudioTrack non inizializzata dopo lo scollegamento"

echo "== 4. SELinux"
sh "dmesg" >"$D/dmesg.txt"; sh "logcat -d -b all" >"$D/logcat.txt"
grep 'avc:' "$D/dmesg.txt" "$D/logcat.txt" | grep -E "scontext=u:r:(hal_audio_default|audioserver|system_server):" | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc.txt" || true
[ ! -s "$D/avc.txt" ] || { problema "rifiuti SELinux ($(wc -l <"$D/avc.txt")): vedere avc.txt"; head -n 5 "$D/avc.txt"; }

echo "== 5. Wav"
ACCESA=0
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1 || true
for w in hda usb; do
    if [ -s "$D/$w.wav" ]; then echo "$w.wav: $(misura "$D/$w.wav")"; else echo "$w.wav: assente"; fi
done
read -r RMS_USB FR_USB < <(misura "$D/usb.wav" 2>/dev/null || echo "0 0")
[ "${RMS_USB:-0}" -ge 50 ] && [ "${FR_USB:-0}" -ge 400 ] && [ "${FR_USB:-0}" -le 480 ] || problema "sul wav della scheda USB non c'e' il tono di 440 Hz (rms=${RMS_USB:-0} freq=${FR_USB:-0})"
read -r N_HDA RMS_HDA FR_HDA < <(segmenti "$D/hda.wav" 2>/dev/null || echo "0 0 0")
echo "HDA: $N_HDA tratti di suono (almeno 2: prima del collegamento e dopo lo scollegamento); ultimo tratto rms=$RMS_HDA freq=$FR_HDA"
[ "${N_HDA:-0}" -ge 2 ] || problema "sul wav della scheda HDA non ci sono due tratti di suono distinti (prima del collegamento e dopo lo scollegamento): ne risultano ${N_HDA:-0}"
[ "${RMS_HDA:-0}" -ge 50 ] && [ "${FR_HDA:-0}" -ge 400 ] && [ "${FR_HDA:-0}" -le 480 ] || problema "l'ultimo tratto del wav HDA (dopo lo scollegamento) non e' il tono di 440 Hz (rms=${RMS_HDA:-0} freq=${FR_HDA:-0})"

if [ ${#PROBLEMI[@]} -eq 0 ]; then finale SI; exit 0; fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
