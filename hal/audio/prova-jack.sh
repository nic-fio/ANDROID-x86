#!/usr/bin/env bash
# Prova in QEMU della commutazione del jack (R-A11, AUD-01), SIMULATA: un dispositivo uinput con SW_HEADPHONE_INSERT e
# SW_MICROPHONE_INSERT (prova/jack/switch_uinput.c, compilato statico sul server e lanciato come root dal guest) fa lo
# stesso effetto del driver HDA generico. Controlla che WiredAccessoryManager (config_useDevInputEventForAudioJack) colleghi
# e scolleghi "Wired Headphones"/"Wired Headset"/"Wired Headset Mic" nella policy, e che l'uscita passi alle cuffie.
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
tail -n 1 "$D/avvio-qemu.txt" | grep -q '^AVVIO: SI' || { fine "NO (VM non avviata)"; exit 1; }
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 3
A push "$D/switch_uinput" /data/local/tmp/switch_uinput >/dev/null
sh "chmod 755 /data/local/tmp/switch_uinput"
sh "cat /proc/asound/cards" >"$D/cards.txt"
stato_policy() { sh "dumpsys media.audio_policy" | grep -iE 'wired|headset|headphone' | head -n 12; }
echo "== prima"; stato_policy >"$D/prima.txt"; cat "$D/prima.txt"
# sequenza: cuffie senza mic (6 s) -> cuffie con mic (6 s) -> fuori (6 s)
( sh "/data/local/tmp/switch_uinput 4 cuffie cuffie-mic fuori" >"$D/uinput.txt" ) &
sleep 9;  echo "== cuffie";     sh "dumpsys audio" >"$D/audio-cuffie.txt";   sh "dumpsys media.audio_policy" >"$D/policy-cuffie.txt"
sleep 6;  echo "== cuffie+mic";  sh "dumpsys audio" >"$D/audio-cuffie-mic.txt"; sh "dumpsys media.audio_policy" >"$D/policy-cuffie-mic.txt"
sleep 6;  echo "== fuori";       sh "dumpsys audio" >"$D/audio-fuori.txt";    sh "dumpsys media.audio_policy" >"$D/policy-fuori.txt"
wait || true
cat "$D/uinput.txt"
sh "logcat -d -s WiredAccessoryManager:V AudioService:V" | tail -n 40 >"$D/log-wired.txt"
grep -qi 'wired_headphone\|Wired Headphones\|headphone' "$D/audio-cuffie.txt" "$D/policy-cuffie.txt" || problema "con SW_HEADPHONE_INSERT la policy non vede le cuffie"
grep -qi 'wired_headset\|Wired Headset' "$D/audio-cuffie-mic.txt" "$D/policy-cuffie-mic.txt" || problema "con SW_MICROPHONE_INSERT la policy non vede il Wired Headset"
grep -qi 'Wired Headset Mic\|wired_headset' "$D/policy-cuffie-mic.txt" || problema "microfono delle cuffie non presente in policy"
if grep -qi 'AUDIO_DEVICE_OUT_WIRED\|Wired Headphones\|Wired Headset' "$D/policy-fuori.txt" && grep -qiE 'Available output devices:.*(WIRED|Wired)' "$D/policy-fuori.txt"; then problema "dopo lo scollegamento le cuffie risultano ancora collegate"; fi
sh "dmesg" | grep 'avc:' | grep -E 'uinput|hal_audio|audioserver|system_server' | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc.txt" || true
[ ! -s "$D/avc.txt" ] || problema "rifiuti SELinux ($(wc -l <"$D/avc.txt")): vedere $D/avc.txt"
if [ ${#PROBLEMI[@]} -eq 0 ]; then fine SI; exit 0; fi
fine "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"; exit 1
