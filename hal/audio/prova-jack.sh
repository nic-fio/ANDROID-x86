#!/usr/bin/env bash
# Prova in QEMU della commutazione del jack (R-A11, AUD-01), SIMULATA: un dispositivo uinput con SW_HEADPHONE_INSERT e
# SW_MICROPHONE_INSERT (prova/jack/switch_uinput.c, compilato statico sul server e lanciato come root dal guest) fa lo
# stesso effetto del driver HDA generico. Controlla che WiredAccessoryManager (config_useDevInputEventForAudioJack) colleghi
# e scolleghi "Wired Headphones"/"Wired Headset"/"Wired Headset Mic" nella policy, e che il dispositivo di STREAM_MUSIC (dumpsys audio) passi alle cuffie e poi torni all'altoparlante.
# NON prova il rilevamento vero del Chuwi (serve il tablet). Ultima riga "JACK SIMULATO: SI/NO (motivo)". Porta adb 5590.
set -Eeuo pipefail
LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
PRODOTTI=${1:-$LAVORO/aosp/out/target/product/chuwiandroid_x86_64}
PORTA=${QEMU_PORTA_ADB:-5590}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
QUI=$(cd "$(dirname "$0")" && pwd)
D=$LOG/prova-jack-$(date +%F-%H%M%S); mkdir -p "$D"
SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
ACCESA=0
trap 'set +e; [ "$ACCESA" = 1 ] && QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >/dev/null 2>&1' EXIT
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
fine() { echo "JACK SIMULATO: $1"; }
gcc -static -O2 -o "$D/switch_uinput" "$QUI/prova/jack/switch_uinput.c" || { fine "NO (gcc)"; exit 1; }
ACCESA=1
QEMU_PORTA_ADB=$PORTA QEMU_EXTRA="-audiodev none,id=chuwiwav -device intel-hda,id=chuwihda -device hda-duplex,bus=chuwihda.0,audiodev=chuwiwav" \
    "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
ULTIMA=$(tail -n 1 "$D/avvio-qemu.txt")   # su variabile, poi si cerca: niente "| grep -q" sotto pipefail (SIGPIPE, STR-35)
grep -q '^AVVIO: SI' <<<"$ULTIMA" || { fine "NO (VM non avviata)"; exit 1; }
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 3
A push "$D/switch_uinput" /data/local/tmp/switch_uinput >/dev/null
sh "chmod 755 /data/local/tmp/switch_uinput"
sh "cat /proc/asound/cards" >"$D/cards.txt"
# su file, poi si legge (niente "| grep | head" sotto pipefail: con piu' di 12 righe usciva con 141)
stato_policy() { sh "dumpsys media.audio_policy" >"$D/stato-policy.txt"; awk 'tolower($0) ~ /wired|headset|headphone/ {print; if (++n == 12) exit}' "$D/stato-policy.txt"; }
echo "== prima"; stato_policy >"$D/prima.txt"; cat "$D/prima.txt"
# sequenza: cuffie senza mic (6 s) -> cuffie con mic (6 s) -> fuori (6 s)
( sh "/data/local/tmp/switch_uinput 4 cuffie cuffie-mic fuori" >"$D/uinput.txt" ) &
sleep 9;  echo "== cuffie";     sh "dumpsys audio" >"$D/audio-cuffie.txt";   sh "dumpsys media.audio_policy" >"$D/policy-cuffie.txt"
sleep 6;  echo "== cuffie+mic";  sh "dumpsys audio" >"$D/audio-cuffie-mic.txt"; sh "dumpsys media.audio_policy" >"$D/policy-cuffie-mic.txt"
sleep 6;  echo "== fuori";       sh "dumpsys audio" >"$D/audio-fuori.txt";    sh "dumpsys media.audio_policy" >"$D/policy-fuori.txt"
wait || true
cat "$D/uinput.txt"
sh "logcat -d -b all" >"$D/logcat.txt"
grep -E "WiredAccessory|AudioDeviceInventory|AudioDeviceBroker|AudioPolicy|AHAL|ModulePrimary|connectExternal|setWiredDeviceConnectionState|AudioService" "$D/logcat.txt" | tail -n 120 >"$D/log-wired.txt" || true
disp() { # disp <file> <output|input>: nomi dei dispositivi nella sezione "Available <x> devices" del dump della policy
    awk -v k="Available $2 devices" 'index($0,k){f=1;next} f&&/^ [A-Za-z]/{f=0} f&&/Port ID/{print}' "$1"
}
disp "$D/policy-cuffie.txt" output >"$D/disp-cuffie-out.txt"; disp "$D/policy-cuffie.txt" input >"$D/disp-cuffie-in.txt"
disp "$D/policy-cuffie-mic.txt" output >"$D/disp-cuffie-mic-out.txt"; disp "$D/policy-cuffie-mic.txt" input >"$D/disp-cuffie-mic-in.txt"
disp "$D/policy-fuori.txt" output >"$D/disp-fuori-out.txt"; disp "$D/policy-fuori.txt" input >"$D/disp-fuori-in.txt"
echo "-- cuffie (uscite)"; cat "$D/disp-cuffie-out.txt"; echo "-- cuffie+mic (uscite/ingressi)"; cat "$D/disp-cuffie-mic-out.txt" "$D/disp-cuffie-mic-in.txt"; echo "-- fuori (uscite)"; cat "$D/disp-fuori-out.txt"
grep -q 'WIRED_HEADPHONE' "$D/disp-cuffie-out.txt" || problema "con SW_HEADPHONE_INSERT la policy non ha collegato Wired Headphones"
grep -q 'WIRED_HEADSET' "$D/disp-cuffie-mic-out.txt" || problema "con SW_MICROPHONE_INSERT la policy non ha collegato Wired Headset (uscita)"
grep -q 'IN_WIRED_HEADSET' "$D/disp-cuffie-mic-in.txt" || problema "con SW_MICROPHONE_INSERT la policy non ha collegato Wired Headset Mic (ingresso)"
musica() { # musica <file di dumpsys audio>: riga "Devices:" di STREAM_MUSIC
    awk '/^- STREAM_MUSIC:/{f=1;next} f&&/^- STREAM_/{f=0} f&&/Devices:/{print;exit}' "$1"
}
musica "$D/audio-cuffie.txt" >"$D/musica-cuffie.txt"; musica "$D/audio-cuffie-mic.txt" >"$D/musica-cuffie-mic.txt"; musica "$D/audio-fuori.txt" >"$D/musica-fuori.txt"
echo "-- STREAM_MUSIC: cuffie: $(cat "$D/musica-cuffie.txt") | cuffie+mic: $(cat "$D/musica-cuffie-mic.txt") | fuori: $(cat "$D/musica-fuori.txt")"
grep -q 'headphone' "$D/musica-cuffie.txt" || problema "con SW_HEADPHONE_INSERT il dispositivo di STREAM_MUSIC non e' headphone (WIRED_HEADPHONE)"
grep -q 'headset' "$D/musica-cuffie-mic.txt" || problema "con SW_MICROPHONE_INSERT il dispositivo di STREAM_MUSIC non e' headset (WIRED_HEADSET)"
grep -q 'speaker' "$D/musica-fuori.txt" && ! grep -qE 'headphone|headset' "$D/musica-fuori.txt" || problema "dopo lo scollegamento il dispositivo di STREAM_MUSIC non e' tornato l'altoparlante"
! grep -q 'WIRED' "$D/disp-fuori-out.txt" || problema "dopo lo scollegamento le cuffie risultano ancora collegate (uscita)"
! grep -q 'IN_WIRED' "$D/disp-fuori-in.txt" || problema "dopo lo scollegamento il microfono delle cuffie risulta ancora collegato"
sh "dmesg" | grep 'avc:' | grep -E 'uinput|hal_audio|audioserver|system_server' | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc.txt" || true
[ ! -s "$D/avc.txt" ] || problema "rifiuti SELinux ($(wc -l <"$D/avc.txt")): vedere $D/avc.txt"
if [ ${#PROBLEMI[@]} -eq 0 ]; then fine SI; exit 0; fi
fine "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"; exit 1
