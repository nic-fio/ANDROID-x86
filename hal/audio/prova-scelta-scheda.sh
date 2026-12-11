#!/usr/bin/env bash
# Prova della scelta della scheda ALSA nell'HAL audio (patch audio 0005, lavoro R-D4). Da lanciare sul server come
# nicfio, senza root. Ultima riga: "SCELTA SCHEDA: SI" oppure "SCELTA SCHEDA: NO (<scenari falliti>)".
#
# Lancia prova-audio.sh una volta per scenario (ogni volta una VM nuova, con porta adb 5588, in sequenza), con
# schede audio virtuali diverse; per ogni scenario controlla la scelta pubblicata dall'HAL (vendor.chuwi.audio.scheda),
# la presenza o no del microfono interno nella policy, il tono sul file wav della scheda scelta, nessun rifiuto SELinux.
# Scenari (<nome>: dispositivi QEMU, parametri del kernel -> scelta attesa):
#   base       intel-hda + hda-duplex                                  -> 0:0:0  con microfono (il Chuwi: nessun cambiamento)
#   senza-mic  intel-hda + hda-output (solo riproduzione)              -> 0:0:-1 senza microfono interno
#   indice1    intel-hda + hda-duplex, snd_hda_intel.index=1           -> 1:0:0  (analogica come scheda 1, scheda 0 assente)
#   usb-prima  intel-hda + hda-duplex index=1, qemu-xhci + usb-audio   -> la scheda USB prende lo 0 (se si' e' esclusa)
#   due-hda    intel-hda + hda-output (0), ich9-intel-hda + hda-duplex -> 0:0:-1 (regola: numero piu' basso fra le HDA)
# Uso: prova-scelta-scheda.sh [--prodotti <cartella>] [--solo <scenario>]... ; --stato ; --help
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
DIR=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
LOG=${PROVA_AUDIO_LOG:-$LAVORO/log}
STATO=$LOG/prova-scelta-scheda.stato
PROVA=${PROVA_AUDIO:-$DIR/prova-audio.sh}
[ -x "$PROVA" ] || PROVA=$LAVORO/vendor_non_trovato
PRODOTTI_ARG=()
SOLO=()

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) PRODOTTI_ARG=(--prodotti "$2"); shift 2 ;;
        --solo) SOLO+=("$2"); shift 2 ;;
        *) echo "prova-scelta-scheda.sh: argomento sconosciuto: $1" >&2; exit 2 ;;
    esac
done
[ -x "$PROVA" ] || { echo "SCELTA SCHEDA: NO (prova-audio.sh non trovata)"; exit 1; }
mkdir -p "$LOG"
echo "IN CORSO" >"$STATO"

HDA_DUPLEX='-device intel-hda,id=h0 -device hda-duplex,bus=h0.0,audiodev=chuwiwav'
declare -A DISP CMD ATTESO SCHEDA MIC TONO
DISP[base]=$HDA_DUPLEX;                                   CMD[base]="";                       ATTESO[base]=0:0:0;  SCHEDA[base]=0; MIC[base]=si
DISP[senza-mic]='-device intel-hda,id=h0 -device hda-output,bus=h0.0,audiodev=chuwiwav'
                                                          CMD[senza-mic]="";                  ATTESO[senza-mic]=0:0:-1; SCHEDA[senza-mic]=0; MIC[senza-mic]=no
DISP[indice1]=$HDA_DUPLEX;                                CMD[indice1]="snd_hda_intel.index=1"; ATTESO[indice1]=1:0:0; SCHEDA[indice1]=1; MIC[indice1]=si
DISP[usb-prima]="$HDA_DUPLEX -audiodev wav,id=chuwiusb,path=@WAVUSB@ -device qemu-xhci,id=xhci -device usb-audio,bus=xhci.0,audiodev=chuwiusb"
                                                          CMD[usb-prima]="snd_hda_intel.index=1"; ATTESO[usb-prima]=1:0:0; SCHEDA[usb-prima]=1; MIC[usb-prima]=si
DISP[due-hda]='-device intel-hda,id=h0 -device hda-output,bus=h0.0,audiodev=chuwiwav -device ich9-intel-hda,id=h1 -device hda-duplex,bus=h1.0,audiodev=chuwiwav'
                                                          CMD[due-hda]="";                    ATTESO[due-hda]=0:0:-1; SCHEDA[due-hda]=0; MIC[due-hda]=no
TONO[usb-prima]=usb   # la scheda USB collegata all'avvio prende l'uscita (R-A11): si controlla la scelta interna (1:0:0) E che il tono esca sul wav di usb-audio
SCENARI=(base senza-mic indice1 usb-prima due-hda)
[ ${#SOLO[@]} -eq 0 ] || SCENARI=("${SOLO[@]}")

FALLITI=()
for s in "${SCENARI[@]}"; do
    [ -n "${DISP[$s]:-}" ] || { echo "scenario sconosciuto: $s"; exit 2; }
    echo "######## scenario $s: ${DISP[$s]} ${CMD[$s]:+[kernel: ${CMD[$s]}]} -> ${ATTESO[$s]}"
    set +e
    PROVA_AUDIO_DISPOSITIVI="${DISP[$s]}" QEMU_CMDLINE="${CMD[$s]}" PROVA_AUDIO_ATTESO="${ATTESO[$s]}" \
        PROVA_AUDIO_SCHEDA="${SCHEDA[$s]}" PROVA_AUDIO_MIC="${MIC[$s]}" PROVA_AUDIO_TONO="${TONO[$s]:-hda}" \
        "$PROVA" "${PRODOTTI_ARG[@]}" >"$LOG/prova-scelta-scheda-$s.txt" 2>&1
    esito=$?
    set -e
    tail -n 25 "$LOG/prova-scelta-scheda-$s.txt"
    if [ $esito -eq 0 ]; then echo "SCENARIO $s: SI"; else echo "SCENARIO $s: NO"; FALLITI+=("$s"); fi
done
if [ ${#FALLITI[@]} -eq 0 ]; then
    echo "FINITO OK" >"$STATO"; echo "SCELTA SCHEDA: SI"; exit 0
fi
echo "FALLITO: ${FALLITI[*]}" >"$STATO"
echo "SCELTA SCHEDA: NO (${FALLITI[*]})"
exit 1
