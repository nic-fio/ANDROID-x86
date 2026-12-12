#!/usr/bin/env bash
# Prova in QEMU della scatola nera (binario S, app/scatola-nera/). Da lanciare sul server come nicfio, senza root,
# in background: nohup script/prove/prova-scatola-nera.sh > /dev/null 2>&1 &  (circa 15 minuti).
# Ultima riga: "PROVA SCATOLA NERA: SI" oppure "PROVA SCATOLA NERA: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
# Opzioni: --stato, --help, --prodotti <cartella>, --solo A|B|C|D|E|F.
#
# Metodo (come prova-diagnosi.sh e prova-microfono.sh): la VM parte dai prodotti della build (SELinux enforcing),
# con la chiavetta virtuale (GPT: ESP + partizione "chuwi-log" in ext4, USB) e, per provare la potatura, tre avvii
# vecchi finti di 22 MiB; un disco "esca" (NON di avvio) con un'altra "chuwi-log" che non deve essere toccata. La
# scheda audio e' una HDA virtuale il cui ingresso e' un file con un tono di 882 Hz (libasound, solo per QEMU).
#   A  scatola nera accesa (predefinita nella build di sviluppo), tetto 60 MiB: si aspettano due fotografie periodiche,
#      si tocca il riquadro Segnalibro (cmd statusbar click-tile), si spegne, si legge la partizione:
#      kmsg, logcat, fotografie con data, potatura dell'avvio piu' vecchio, segnalibro-1 con i tre WAV (tono
#      riconosciuto in app-hal e diretto; app-comunicazione valido) e la fotografia completa, contatore di avvio, disco esca intatto, nessun nuovo rifiuto avc.
#   B  con chuwi.scatola_nera=0 sulla riga di comando: nulla parte, la partizione non cambia (rifiuti avc di
#      riferimento per il confronto con A).
#   C  (solo sul server, nessuna VM, pochi secondi) filtro delle ripetizioni (LIV-01): la funzione filtra_ripetizioni
#      si estrae dallo script (tra "# >>> filtro" e "# <<< filtro") e si prova con ogni awk trovato (awk, mawk, gawk
#      --posix, busybox awk, piu' quelli in PROVA_NERA_AWK="nome=percorso ..." come l'awk di AOSP compilato a mano)
#      e con bash e dash: raffica di righe uguali -> poche righe + riepilogo, righe diverse e segnalibro intatti,
#      finestre, kmsg, riga subito in uscita.
#   D  (come C) potatura (tra "# >>> potatura" e "# <<< potatura") su una cartella finta: l'avvio in corso e'
#      limitato a meta' tetto e gli avvii vecchi si salvano; si tolgono solo se il totale supera il tetto.
#      Poi limita_ram (tra "# >>> limita_ram" e "# <<< limita_ram"): senza partizione nera.txt si azzera a 4 MiB, i pezzi
#      di kmsg e logcat restano gli ultimi 32; con la partizione nera.txt non si tocca.
#   E  (SN-5, QEMU) Wi-Fi simulato (mac80211_hwsim, un punto d'accesso aperto con hostapd e dnsmasq, come prova-wifi.sh):
#      Android si collega; poi una disconnessione locale (Wi-Fi spento da Android) e una dall'AP (hostapd fermato): la cronaca Wi-Fi della scatola nera (wifi-NNN.txt sulla partizione, e "chuwi-nera: WIFI" in kmsg)
#      deve avere l'evento con il motivo, chi l'ha causata, BSSID e frequenza, e la riga di stato al risveglio.
#   F  (solo sul server, nessuna VM) funzioni Wi-Fi (tra "# >>> wifi" e "# <<< wifi") con un iw finto: eventi filtrati,
#      motivo, locale/ap, limite di 40 righe ogni 60 s, stato collegato/scollegato.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_NERA_LOG:-$LAVORO/log}
NOME=prova-scatola-nera
STATO=$LOG/$NOME.stato
PRODOTTI=${PRODOTTI:-$LAVORO/aosp/out/target/product/chuwiandroid_x86_64}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
HOSTBIN=$LAVORO/aosp/out/host/linux-x86/bin
ADB=$HOSTBIN/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
PORTA=${QEMU_PORTA_ADB:-5594}
SERIALE=127.0.0.1:$PORTA
ESP_UUID=3f2a7c1e-5b44-4c1d-9a6e-0d2f7b8c9e11
OFF_PART=9437184 # partizione 2 della chiavetta: settore 18432 (da 512 byte)
FREQ_TONO=882
TETTO=60
PACCHETTO=org.chuwiandroid.scatolanera
TILE=$PACCHETTO/$PACCHETTO.SegnalibroTile

usage() {
    cat <<'EOS'
uso: prova-scatola-nera.sh [--prodotti <cartella>] [--solo A|B|C|D|E|F]
     prova-scatola-nera.sh --stato
     prova-scatola-nera.sh --help

Prova in QEMU della scatola nera: A = accesa (fotografie periodiche, riquadro Segnalibro, due WAV con il tono
iniettato, potatura con tetto di 60 MiB, contatore di avvio, nessun nuovo rifiuto SELinux, disco esca intatto);
B = spenta con chuwi.scatola_nera=0 sulla riga di comando (nulla parte); C = filtro delle ripetizioni e D = potatura
(solo shell e awk sul server, senza VM, pochi secondi); E = Wi-Fi simulato con disconnessione provocata (SN-5);
F = funzioni Wi-Fi con un iw finto (senza VM). Vedere l'intestazione dello script.
  --prodotti DIR  prodotti della build (predefinito: aosp/out/target/product/chuwiandroid_x86_64), in sola lettura
  --solo A|B|C|D|E|F  una o piu' parti separate da virgola, es. B,C,D,E,F (C, D e F non servono ne' prodotti ne' adb)
Porta adb della VM: 5594 (QEMU_PORTA_ADB). Registro e dati letti dalla partizione:
/media/CHUWI-ANDROID/log/prova-scatola-nera-<data>/. Stato: log/prova-scatola-nera.stato.
Ultima riga: "PROVA SCATOLA NERA: SI" oppure "PROVA SCATOLA NERA: NO (<motivo>)".
EOS
}

SOLO=
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-scatola-nera.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --solo) [ $# -ge 2 ] || { echo "prova-scatola-nera.sh: --solo richiede A, B, C, D, E o F (anche piu' parti separate da virgola, es. B,C,D,E,F)" >&2; exit 2; }; SOLO=$2; shift 2 ;;
        *) echo "prova-scatola-nera.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
# --solo accetta una o piu' parti separate da virgola (es. B,C,D,E,F: tutte tranne A, che tocca il riquadro Segnalibro)
if [ -n "$SOLO" ]; then
    IFS=, read -r -a parti_solo <<<"$SOLO"
    for x in "${parti_solo[@]}"; do
        case "$x" in A | B | C | D | E | F) ;; *) echo "prova-scatola-nera.sh: --solo richiede A, B, C, D, E o F (anche piu' parti separate da virgola)" >&2; exit 2 ;; esac
    done
fi
voglio() { # $1 = parte: vera se --solo non c'e' o la include
    [ -z "$SOLO" ] || case ",$SOLO," in *",$1,"*) return 0 ;; *) return 1 ;; esac
}

mkdir -p "$LOG"
TS=$(date +%Y-%m-%d-%H%M%S)
D=$LOG/$NOME-$TS
mkdir -p "$D"
exec > >(tee -a "$D/registro.txt") 2>&1
echo "IN CORSO ($TS)" >"$STATO"
fine() { # $1 = SI | NO, $2 = motivo
    if [ "$1" = SI ]; then
        echo "FINITO OK" >"$STATO"
        echo "PROVA SCATOLA NERA: SI"
        exit 0
    fi
    echo "FALLITO: $2" >"$STATO"
    echo "PROVA SCATOLA NERA: NO ($2)"
    exit 1
}
USA_VM=0
if voglio A || voglio B || voglio E; then USA_VM=1; fi
if [ $USA_VM = 1 ]; then
    [ -n "$ADB" ] || fine NO "adb non trovato"
    [ -f "$PRODOTTI/super.img" ] || [ -f "$PRODOTTI/system.img" ] || fine NO "mancano i prodotti in $PRODOTTI"
fi

ferma_tutto() { QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >/dev/null 2>&1 || true; }
[ $USA_VM = 0 ] || trap ferma_tutto EXIT

A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
chiudi_parte() { # $1 = nome della parte
    if [ ${#PROBLEMI[@]} -gt 0 ]; then
        fine NO "$(IFS='; '; echo "${PROBLEMI[*]}")"
    fi
    echo "$1: ok"
}

# --- strumenti ----------------------------------------------------------------------------------------------
# Chiavetta virtuale: GPT con ESP (il suo PARTUUID e' boot_part_uuid) e chuwi-log. Dentro, tre avvii finti
# vecchi (avvio-0001..0003-*, 22 MiB di dati casuali l'uno) per provare il contatore e la potatura.
crea_chiavetta() { # $1 = file
    local pre
    pre=$(mktemp -d "$D/prefill.XXXXXX")
    for i in 1 2 3; do
        mkdir -p "$pre/avvio-000$i-2020010$i-120000"
        head -c 23068672 /dev/urandom >"$pre/avvio-000$i-2020010$i-120000/logcat-001.log"
        echo "finto" >"$pre/avvio-000$i-2020010$i-120000/nera-001.txt"
    done
    echo 3 >"$pre/contatore"
    rm -f "$1"
    truncate -s 320M "$1"
    sfdisk -q "$1" <<EOF
label: gpt
start=2048, size=16384, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, uuid=$ESP_UUID, name="esp"
start=18432, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="chuwi-log"
EOF
    mke2fs -q -t ext4 -L chuwi-log -O ^has_journal -d "$pre" -E offset=$OFF_PART "$1" 310000k
    rm -rf "${pre:?}"
}
crea_esca() { # $1 = file: un'altra "chuwi-log" su un disco che NON e' quello di avvio
    rm -f "$1"
    truncate -s 64M "$1"
    sfdisk -q "$1" <<'EOF'
label: gpt
start=2048, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="chuwi-log"
EOF
    mke2fs -q -t ext4 -L chuwi-log -O ^has_journal -E offset=1048576 "$1" 60000k
}
# Estrae tutta la partizione chuwi-log in una cartella (senza root).
leggi_partizione() { # $1 = immagine, $2 = cartella
    rm -rf "${2:?}"
    mkdir -p "$2"
    "$HOSTBIN/debugfs" -R "rdump / $2" "$1?offset=$OFF_PART" >"$2.debugfs.txt" 2>&1 || true
}
# Misura un WAV (canale 0): "ok" se non e' muto e ha il tono atteso.
misura_wav() { # $1 = file, $2 = file di misura
    python3 -I - "$1" "$2" "$FREQ_TONO" <<'PYEOF'
import array, struct, sys
percorso, uscita, atteso = sys.argv[1], sys.argv[2], float(sys.argv[3])
d = open(percorso, "rb").read()
if d[:4] != b"RIFF" or d[8:12] != b"WAVE":
    sys.exit("non e' un WAV")
pos, ch, rate, dati = 12, 0, 0, b""
while pos + 8 <= len(d):
    tag, n = d[pos:pos + 4], struct.unpack("<I", d[pos + 4:pos + 8])[0]
    corpo = d[pos + 8:pos + 8 + n]
    if tag == b"fmt ":
        fmt, ch, rate = struct.unpack("<HHI", corpo[:8])
        bits = struct.unpack("<H", corpo[14:16])[0]
        if fmt != 1 or bits != 16:
            sys.exit("formato non PCM 16 bit")
    elif tag == b"data":
        dati = corpo
        break
    pos += 8 + n + (n & 1)
if not ch or not dati:
    sys.exit("WAV senza fmt o senza dati")
c = array.array("h")
c.frombytes(dati[: len(dati) // 2 * 2])
if sys.byteorder != "little":
    c.byteswap()
c = c[0::ch]
finestra = rate // 10
n = len(c)
picco = max((abs(x) for x in c), default=0)
migliore = (0.0, 0)
for i in range(0, n - finestra + 1, finestra):
    f = c[i:i + finestra]
    rms = (sum(x * x for x in f) / len(f)) ** 0.5
    if rms > migliore[0]:
        migliore = (rms, i)
rms, inizio = migliore
f = c[inizio:inizio + finestra]
passaggi = sum(1 for a, b in zip(f, f[1:]) if a < 0 <= b)
fr = passaggi * rate / max(1, len(f))
con = sum(1 for i in range(0, n - finestra + 1, finestra)
          if (sum(x * x for x in c[i:i + finestra]) / finestra) ** 0.5 > 50)
totali = max(1, n // finestra)
righe = ["canali %d, %d Hz, %.1f s" % (ch, rate, n / rate), "picco %d / 32768" % picco,
         "RMS massimo %.0f" % rms, "finestre con segnale %d su %d" % (con, totali),
         "frequenza stimata %.0f Hz (iniettata %.0f Hz)" % (fr, atteso)]
open(uscita, "w").write("\n".join(righe) + "\n")
print("; ".join(righe))
if picco < 100 or rms < 50:
    sys.exit("silenzio")
if abs(fr - atteso) > 60:
    sys.exit("frequenza %.0f Hz lontana dai %.0f Hz iniettati" % (fr, atteso))
if con < totali * 0.5:
    sys.exit("segnale solo in %d finestre su %d" % (con, totali))
PYEOF
}
# Righe "avc: denied" normalizzate (senza numeri e orari) per il confronto fra A e B.
avc_norm() { # $1.. = file
    grep -h 'avc: *denied' "$@" 2>/dev/null | sed -E 's/^.*avc: +denied/avc: denied/; s/[0-9]+//g; s/ +/ /g' | sort -u || true
}

# Avvia la VM. $1 = nome, $2 = parametri del kernel in piu', $3 = 1 se con ingresso audio iniettato
avvia() {
    local nome=$1 extra=$2
    CART=$D/$nome
    mkdir -p "$CART"
    crea_chiavetta "$CART/chiavetta.img"
    crea_esca "$CART/esca.img"
    SHA_ESCA=$(sha256sum "$CART/esca.img" | cut -d' ' -f1)
    python3 -I - "$CART/ingresso.raw" "$FREQ_TONO" <<'PYEOF'
import array, math, sys
percorso, f = sys.argv[1], int(sys.argv[2])
r = 44100  # 882 Hz = 50 campioni per periodo: la ripetizione del file e' senza salti
a = array.array("h")
for i in range(r * 10):
    v = int(12000 * math.sin(2 * math.pi * f * i / r))
    a.append(v)
    a.append(v)
open(percorso, "wb").write(a.tobytes())
PYEOF
    cat >"$CART/asound.conf" <<EOS
# solo per il processo QEMU di questa prova: ingresso = file con il tono, uscita = nulla
pcm.chuwi_in {
    type file
    slave.pcm { type null }
    infile "$CART/ingresso.raw"
    file "/dev/null"
    format raw
}
pcm.chuwi_out { type null }
EOS
    echo "--- avvio $nome: $extra"
    local esito=0
    ALSA_CONFIG_PATH=$CART/asound.conf QEMU_PORTA_ADB=$PORTA QEMU_MEM=4096 \
        QEMU_EXTRA="-audiodev alsa,id=chuwimic,in.dev=chuwi_in,out.dev=chuwi_out -device intel-hda,id=chuwihda -device hda-duplex,bus=chuwihda.0,audiodev=chuwimic -device qemu-xhci,id=xhci -drive file=$CART/esca.img,if=none,id=esca,format=raw -device usb-storage,drive=esca,bus=xhci.0 -drive file=$CART/chiavetta.img,if=none,id=chiav,format=raw -device usb-storage,drive=chiav,bus=xhci.0" \
        QEMU_CMDLINE="chuwi.scatola_nera.boot_part_uuid=$ESP_UUID $extra" \
        "$AVVIO_QEMU" "$PRODOTTI" 600 >"$CART/avvio-qemu.txt" 2>&1 || esito=$?
    tail -n 2 "$CART/avvio-qemu.txt" | sed 's/^/    /'
    tail -n 1 "$CART/avvio-qemu.txt" | grep -q '^AVVIO: SI' || fine NO "$nome: la VM non si avvia: $(tail -n 1 "$CART/avvio-qemu.txt")"
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    [ "$(sh getprop sys.boot_completed)" = 1 ] || fine NO "$nome: la VM non risponde su adb $SERIALE"
    # da root: con SELinux enforcing la shell di adb non legge dmesg, /proc/asound, i dati dell'app
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 2
    echo "SELinux: $(sh getenforce)"
}
raccogli_avc() { # $1 = nome
    sh "dmesg" >"$CART/dmesg-finale.txt"
    sh "logcat -d -b all" >"$CART/logcat-finale.txt"
    avc_norm "$CART/dmesg-finale.txt" "$CART/logcat-finale.txt" >"$CART/avc-$1.txt"
    echo "rifiuti avc distinti ($1): $(wc -l <"$CART/avc-$1.txt")"
}

# --- B: spenta ------------------------------------------------------------------------------------------------
if voglio B; then
    echo "=== B: scatola nera spenta da riga di comando ==="
    PROBLEMI=()
    avvia B "chuwi.scatola_nera=0"
    sh getenforce | grep -q Enforcing || problema "B: SELinux non e' in enforcing"
    [ "$(sh getprop ro.vendor.chuwi.scatola_nera)" = 1 ] || problema "B: la proprieta' ro.vendor.chuwi.scatola_nera non e' 1 (immagine senza scatola nera?)"
    sleep 45
    elenco=$(sh "ls /dev/chuwi-nera 2>&1" | tr '\n' ' ')
    echo "/dev/chuwi-nera: $elenco"
    case "$elenco" in
        "log " | "") ;;
        *) problema "B: la scatola nera e' spenta ma /dev/chuwi-nera contiene: $elenco" ;;
    esac
    proc=$(sh 'ps -A -o ARGS | grep -c "[c]huwi-scatola-nera"')
    [ "${proc:-0}" = 0 ] || problema "B: il servizio della scatola nera e' attivo ($proc processi)"
    # il servizio parte (init) ed esce subito con codice 0: lo dice il logcat di init
    sh "logcat -d -b all" | grep -q "Service 'chuwi_nera' (pid [0-9]*) exited with status 0" || problema "B: init non dice che il servizio chuwi_nera e' uscito subito con codice 0"
    raccogli_avc B
    cp "$CART/avc-B.txt" "$D/avc-B.txt"
    sh "ps -A" >"$CART/ps.txt"
    ferma_tutto
    leggi_partizione "$CART/chiavetta.img" "$CART/partizione"
    ls "$CART/partizione" | tr '\n' ' ' >"$CART/elenco-partizione.txt"
    echo "partizione dopo B: $(cat "$CART/elenco-partizione.txt")"
    ls "$CART/partizione" | grep -q '^avvio-0004' && problema "B: la scatola nera spenta ha creato un avvio sulla partizione"
    [ -f "$CART/partizione/contatore" ] && [ "$(cat "$CART/partizione/contatore")" = 3 ] || problema "B: il contatore di avvio e' cambiato"
    [ "$(sha256sum "$CART/esca.img" | cut -d' ' -f1)" = "$SHA_ESCA" ] || problema "B: il disco esca e' stato modificato"
    chiudi_parte B
fi

# --- A: accesa ------------------------------------------------------------------------------------------------
if voglio A; then
    echo "=== A: scatola nera accesa, tetto ${TETTO} MiB ==="
    PROBLEMI=()
    avvia A "chuwi.scatola_nera.tetto=$TETTO"
    sh getenforce | grep -q Enforcing || problema "A: SELinux non e' in enforcing"
    [ "$(sh getprop ro.vendor.chuwi.scatola_nera)" = 1 ] || problema "A: ro.vendor.chuwi.scatola_nera non e' 1"
    sh "pidof tinycap tinymix; ls -l /system/bin/tinycap /system/bin/tinymix" | head -n 3
    sh 'ps -A -o ARGS | grep "[c]huwi-scatola-nera" | head -n 1' | grep -q chuwi || problema "A: il servizio della scatola nera non gira"
    echo "--- partenza: $(sh 'cat /dev/chuwi-nera/nera.txt' | head -n 6 | tr '\n' '|')"

    echo "--- riquadro nelle impostazioni rapide"
    sh "settings get secure sysui_qs_tiles" >"$CART/qs-tiles.txt"
    sh "dumpsys activity service com.android.systemui/.SystemUIService" >"$CART/dump-sysui.txt" || true
    grep -c "SegnalibroTile" "$CART/dump-sysui.txt" >"$CART/qs-tile-nel-dump.txt" || true
    echo "sysui_qs_tiles = '$(cat "$CART/qs-tiles.txt")'; SegnalibroTile nel dump di SystemUI: $(cat "$CART/qs-tile-nel-dump.txt")"
    sh "pm list packages $PACCHETTO" | grep -q "$PACCHETTO" || problema "A: l'app ScatolaNeraSegnalibro non e' installata"
    sh "pm dump $PACCHETTO | grep -E 'RECORD_AUDIO'" >"$CART/permesso.txt"
    grep -q 'RECORD_AUDIO.*granted=true' "$CART/permesso.txt" || problema "A: RECORD_AUDIO non e' concesso per predefinito ($(tr '\n' ' ' <"$CART/permesso.txt"))"

    # almeno due fotografie periodiche prima del segnalibro
    for _ in $(seq 1 40); do
        n=$(sh 'grep -c "=== FOTOGRAFIA" /dev/chuwi-nera/foto.txt' | head -n 1)
        [ "${n:-0}" -ge 2 ] 2>/dev/null && break
        sleep 5
    done
    echo "fotografie periodiche in RAM prima del segnalibro: ${n:-0}"
    [ "${n:-0}" -ge 2 ] 2>/dev/null || problema "A: meno di due fotografie periodiche (${n:-0})"

    echo "--- tocco del riquadro"
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
    sh "logcat -c -b main" >/dev/null || true
    # come l'utente: prima si apre il pannello delle impostazioni rapide (e' allora che SystemUI collega il servizio
    # del riquadro), poi si tocca il riquadro
    sh "cmd statusbar expand-settings" >/dev/null || true
    sleep 4
    attendi_inizio() { # $1 = secondi
        local k
        for k in $(seq 1 "$1"); do
            if sh "logcat -d -b main -s ChuwiSegnalibro:I" | grep -q 'SEGNALIBRO 1 INIZIO'; then return 0; fi
            sleep 1
        done
        return 1
    }
    metodo=
    sh "cmd statusbar click-tile $TILE" >"$CART/click-tile.txt" || true
    if attendi_inizio 6; then
        metodo="cmd statusbar click-tile"
    else
        # click-tile da comando non arriva fino al servizio (SystemUI scarta i tocchi senza gesto): si tocca il riquadro
        # nel pannello aperto, nella posizione che ha nella griglia della VM (1280x800: terza riga, quinto riquadro)
        echo "click-tile non ha avviato il segnalibro: provo con un tocco vero sul riquadro (input tap)"
        sh "input tap 462 364" >/dev/null || true
        if attendi_inizio 10; then metodo="input tap sul riquadro (pannello aperto)"; fi
    fi
    if [ -z "$metodo" ]; then
        problema "A: ne' click-tile ne' un tocco hanno avviato il segnalibro dal riquadro; ripiego: am start"
        sh "am start -n $PACCHETTO/.SegnalibroActivity" >/dev/null || true
    else
        echo "segnalibro avviato dal riquadro con: $metodo"
    fi
    # app MIC (10 s) + app comunicazione (10 s) + tinycap (10 s) + fotografia completa e copie
    for _ in $(seq 1 45); do
        if sh "cat /dev/chuwi-nera/nera.txt" | grep -q 'segnalibro 1: finito'; then break; fi
        sleep 3
    done
    sh "logcat -d -b main -s ChuwiSegnalibro:I" >"$CART/marcatori-logcat.txt"
    grep -v '^---' "$CART/marcatori-logcat.txt" | sed 's/^/    /' || true
    sh "cat /dev/chuwi-nera/nera.txt" >"$CART/nera-ram.txt"
    # una terza fotografia e il sync periodico (15 s) prima dello spegnimento; avc prima dello spegnimento
    sleep 45
    raccogli_avc A
    sh "ps -A" >"$CART/ps.txt"
    sh "ls -lR /dev/chuwi-nera | head -n 60" >"$CART/ram-elenco.txt"
    ferma_tutto

    echo "--- lettura della partizione"
    leggi_partizione "$CART/chiavetta.img" "$CART/partizione"
    P=$CART/partizione
    echo "partizione: $(ls "$P" | tr '\n' ' ')"
    [ "$(cat "$P/contatore" 2>/dev/null)" = 4 ] || problema "A: contatore di avvio '$(cat "$P/contatore" 2>/dev/null)' (atteso 4: ce n'erano 3)"
    AV=$(ls -d "$P"/avvio-0004-* 2>/dev/null | head -n 1)
    if [ -z "$AV" ]; then
        problema "A: nessuna cartella avvio-0004-* sulla partizione"
    else
        echo "avvio: ${AV##*/}: $(ls "$AV" | tr '\n' ' ')"
        for f in kmsg-001.log logcat-001.log foto-001.txt nera-001.txt; do
            [ -s "$AV/$f" ] || problema "A: manca o e' vuoto $f"
        done
        grep -q 'chuwi-nera: ORA ' "$AV"/kmsg-001.log 2>/dev/null || problema "A: kmsg senza le righe 'chuwi-nera: ORA'"
        grep -q 'chuwi-nera: SEGNALIBRO 1 INIZIO' "$AV"/kmsg-001.log 2>/dev/null || problema "A: kmsg senza il marcatore del segnalibro"
        grep -qE '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:.]+ +[+-][0-9]{4} ' "$AV"/logcat-001.log 2>/dev/null || problema "A: logcat senza anno, ora e fuso"
        grep -q 'ActivityManager' "$AV"/logcat-001.log 2>/dev/null || problema "A: logcat senza righe del sistema"
        grep -q 'SEGNALIBRO 1 INIZIO' "$AV"/logcat-*.log 2>/dev/null || problema "A: logcat senza il marcatore del segnalibro"
        nf=$(grep -hcE '^=== FOTOGRAFIA \(breve\) [0-9]{4}-[0-9]{2}-[0-9]{2} ' "$AV"/foto-*.txt | paste -sd+ | bc || true)
        echo "fotografie periodiche con data sulla partizione: $nf"
        [ "$nf" -ge 2 ] || problema "A: meno di due fotografie periodiche con data sulla partizione ($nf)"
        for s in 'wifi: iw dev' 'wifi: cmd wifi status' 'rete: indirizzi' 'audio: schede' 'audio: tinymix scheda 0' 'audio: dumpsys media.audio_flinger' 'ingressi: /proc/bus/input/devices' 'batteria' 'memoria e carico'; do
            grep -qF -- "--- $s" "$AV"/foto-*.txt || problema "A: le fotografie non hanno la sezione '$s'"
        done
        grep -qE 'hw_params|closed' "$AV"/foto-*.txt || problema "A: le fotografie non hanno lo stato dei flussi ALSA"
        # nessuna data di prova: la prima fotografia deve avere un anno plausibile (la VM ha l'ora dell'host)
        SG=$AV/segnalibro-1
        if [ ! -d "$SG" ]; then
            problema "A: manca la cartella segnalibro-1"
        else
            echo "segnalibro-1: $(ls "$SG" | tr '\n' ' ')"
            for f in marcatori.txt fotografia.txt dmesg-recente.txt logcat-audio-recente.txt; do
                [ -s "$SG/$f" ] || problema "A: segnalibro-1 senza $f"
            done
            grep -q 'FASE2' "$SG/marcatori.txt" 2>/dev/null || problema "A: marcatori.txt senza FASE2"
            grep -q ' STAT ' "$SG/marcatori.txt" 2>/dev/null && grep ' STAT ' "$SG/marcatori.txt" | sed 's/^/    /' || problema "A: marcatori.txt senza la riga STAT dell'app"
            grep -q '=== FOTOGRAFIA (completa)' "$SG/fotografia.txt" 2>/dev/null || problema "A: fotografia.txt non e' una fotografia completa"
            # app-comunicazione.wav (sorgente VOICE_COMMUNICATION): deve esserci ed essere un WAV valido; il tono invece e'
            # solo informativo, perche' un soppressore di rumore (se l'immagine lo ha) puo' trattare un tono puro come rumore.
            if [ ! -s "$SG/app-comunicazione.wav" ]; then
                problema "A: manca app-comunicazione.wav ($(cat "$SG/nota.txt" 2>/dev/null | tr '\n' ' '))"
            elif m=$(misura_wav "$SG/app-comunicazione.wav" "$SG/app-comunicazione.wav.misura.txt" 2>&1); then
                echo "app-comunicazione.wav: $m"
            elif echo "$m" | tail -n 1 | grep -qE "WAV|formato"; then
                problema "A: app-comunicazione.wav non valido: $(echo "$m" | tail -n 1)"
            else
                echo "app-comunicazione.wav: WAV valido, tono non riconosciuto (solo informativo): $(echo "$m" | tail -n 1)"
            fi
            grep -q ' STATCOM ' "$SG/marcatori.txt" 2>/dev/null && grep ' STATCOM ' "$SG/marcatori.txt" | sed 's/^/    /' || problema "A: marcatori.txt senza la riga STATCOM dell'app"
            for w in app-hal.wav diretto.wav; do
                if [ ! -s "$SG/$w" ]; then
                    problema "A: manca $w ($(cat "$SG/nota.txt" 2>/dev/null | tr '\n' ' '))"
                elif m=$(misura_wav "$SG/$w" "$SG/$w.misura.txt" 2>&1); then
                    echo "$w: $m"
                else
                    problema "A: $w non valido: $(echo "$m" | tail -n 1)"
                fi
            done
        fi
        grep -q 'partizione: montata' "$AV"/nera-001.txt 2>/dev/null || problema "A: nera-001.txt senza l'evento di montaggio"
    fi
    # potatura: tetto ${TETTO} MiB, tre avvii finti da 22 MiB: il piu' vecchio deve sparire, il piu' recente restare
    if [ -d "$P/avvio-0001-20200101-120000" ]; then problema "A: l'avvio piu' vecchio non e' stato potato (tetto ${TETTO} MiB)"; fi
    [ -d "$P/avvio-0003-20200103-120000" ] || problema "A: l'avvio 0003 e' stato tolto, ma non serviva"
    grep -q 'potatura: tolgo' "${AV:-/nonesiste}"/nera-001.txt 2>/dev/null || problema "A: nera-001.txt senza l'evento di potatura"
    # nessuna scrittura altrove: il disco esca (NON di avvio) con un'altra chuwi-log e' intatto
    [ "$(sha256sum "$CART/esca.img" | cut -d' ' -f1)" = "$SHA_ESCA" ] || problema "A: il disco esca (non di avvio) e' stato modificato"
    # SELinux: nessun rifiuto nuovo rispetto alla VM con la scatola nera spenta (B)
    if [ -f "$D/avc-B.txt" ]; then
        comm -13 "$D/avc-B.txt" "$CART/avc-A.txt" >"$CART/avc-nuovi.txt" || true
        if [ -s "$CART/avc-nuovi.txt" ]; then
            problema "A: $(wc -l <"$CART/avc-nuovi.txt") rifiuti avc nuovi rispetto a B (vedere avc-nuovi.txt)"
            head -n 8 "$CART/avc-nuovi.txt" | sed 's/^/    /'
        else
            echo "nessun rifiuto avc nuovo rispetto a B"
        fi
    else
        echo "(B non eseguita: nessun confronto dei rifiuti avc; rifiuti in A: $(wc -l <"$CART/avc-A.txt"))"
        grep -E 'chuwi|scatola|Segnalibro|chuwi_nera' "$CART/avc-A.txt" | head -n 5 | sed 's/^/    /' || true
    fi
    chiudi_parte A
fi

# --- C e D: parti estratte dallo script, senza VM ------------------------------------------------------------
QUI=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SCRIPT_NERA=${SCRIPT_NERA:-$QUI/../../app/scatola-nera/chuwi-scatola-nera.sh}
estrai() { # $1 = nome del blocco (filtro, potatura): stampa le righe tra "# >>> nome" e "# <<< nome"
    sed -n "/^# >>> $1\$/,/^# <<< $1\$/p" "$SCRIPT_NERA"
}
ora_str() { printf '%02d:%02d:%02d' $(($1 / 3600)) $((($1 % 3600) / 60)) $(($1 % 60)); }
riga_lc() { # $1 = secondo, $2 = indice, $3 = priorita', $4 = etichetta, $5 = testo
    printf '2026-12-07 %s.%03d +0100 %5d %5d %s %-8s: %s\n' "$(ora_str "$1")" $(($2 % 1000)) $((1000 + $2)) $((2000 + $2)) "$3" "$4" "$5"
}
conta() { grep -cF -- "$1" "$2" || true; } # righe di $2 che contengono la stringa fissa $1

if voglio C; then
    echo "=== C: filtro delle ripetizioni (nessuna VM) ==="
    PROBLEMI=()
    C=$D/C
    mkdir -p "$C/shim"
    estrai filtro >"$C/filtro.sh"
    [ -s "$C/filtro.sh" ] || problema "C: blocco 'filtro' non trovato in $SCRIPT_NERA"
    # awk da provare: nome=comando
    AWKS=()
    # (percorsi interi: la scorciatoia "awk" nella cartella shim non deve richiamare se stessa)
    # mawk legge lo standard input a blocchi: per provare la prontezza ("nessun ritardo") serve -W interactive (awk di
    # Android, gawk e busybox leggono quel che arriva)
    for a in awk mawk; do
        command -v $a >/dev/null 2>&1 || continue
        if [ "$(basename "$(readlink -f "$(command -v $a)")")" = mawk ]; then
            [ "$a" = mawk ] && AWKS+=("mawk=$(command -v mawk) -W interactive")
        else
            AWKS+=("$a=$(command -v $a)")
        fi
    done
    command -v gawk >/dev/null 2>&1 && AWKS+=("gawk-posix=$(command -v gawk) --posix")
    command -v busybox >/dev/null 2>&1 && busybox awk 'BEGIN{}' >/dev/null 2>&1 && AWKS+=("busybox=$(command -v busybox) awk")
    for extra in ${PROVA_NERA_AWK:-}; do AWKS+=("$extra"); done
    [ ${#AWKS[@]} -gt 0 ] || problema "C: nessun awk trovato"
    echo "awk provati: ${AWKS[*]}"
    # dati di prova (una volta sola)
    # 1) raffica: 1000 righe ashmem uguali in 30 s (priorita' alternata, pid/tid/ms diversi) con 5 righe diverse in mezzo
    : >"$C/raffica.in"
    : >"$C/diverse.attese"
    for ((i = 0; i < 1000; i++)); do
        pr=I
        [ $((i % 2)) = 0 ] || pr=W
        riga_lc $((36000 + i * 30 / 1000)) $i $pr ashmem "Pinning memory region /dev/ashmem/dalvik-main space (region space) failed: -22" >>"$C/raffica.in"
        if [ $((i % 200)) = 100 ]; then
            riga_lc $((36000 + i * 30 / 1000)) $i D MioTag "evento diverso numero $i" | tee -a "$C/raffica.in" >>"$C/diverse.attese"
        fi
    done
    # 2) segnalibro: 100 righe identiche, mai filtrate
    : >"$C/segnalibro.in"
    for ((i = 0; i < 100; i++)); do
        riga_lc 36100 $i I ChuwiSegnalibro "SEGNALIBRO 1 INIZIO" >>"$C/segnalibro.in"
    done
    # 3) finestre: 30 righe uguali a 10:00:00-10:00:10, intestazione, 30 uguali a 10:01:30 (altra finestra); stessa
    #    etichetta con testo uguale ma altra etichetta -> chiave diversa
    : >"$C/finestre.in"
    echo "--------- beginning of main" >>"$C/finestre.in"
    for ((i = 0; i < 30; i++)); do riga_lc $((36000 + i / 3)) $i I Uno "stesso testo" >>"$C/finestre.in"; done
    for ((i = 0; i < 30; i++)); do riga_lc $((36000 + 10 + i / 3)) $i I Due "stesso testo" >>"$C/finestre.in"; done
    for ((i = 0; i < 30; i++)); do riga_lc $((36090 + i / 3)) $i I Uno "stesso testo" >>"$C/finestre.in"; done
    # 4) tante chiavi diverse (supera il tetto di 20000 della tabella): passano tutte
    for ((i = 0; i < 25000; i++)); do riga_lc $((36200 + i / 1000)) $i I Tag "messaggio unico $i"; done >"$C/uniche.in"
    # 5) kmsg: raffica di 100 righe uguali, continuazioni, righe "chuwi-nera:" uguali
    : >"$C/kmsg.in"
    for ((i = 0; i < 100; i++)); do printf '6,%d,%d,-;hub 1-1:1.0: unable to enumerate USB device\n' $((100 + i)) $((5000000 + i * 1000)) >>"$C/kmsg.in"; done
    for ((i = 0; i < 40; i++)); do printf ' SUBSYSTEM=usb\n' >>"$C/kmsg.in"; done
    for ((i = 0; i < 40; i++)); do printf '6,%d,%d,-;chuwi-nera: ORA 2026-12-07 10:00:00 CET epoch=1\n' $((300 + i)) $((6000000 + i * 1000)) >>"$C/kmsg.in"; done
    printf '6,500,7000000,-;riga diversa del kernel\n' >>"$C/kmsg.in"

    filtra() { # $1 = shell, $2 = cartella shim (awk scelto), $3 = modo; stdin -> stdout
        env PATH="$2:$PATH" TAG=ChuwiSegnalibro FILTRO_SOGLIA=20 FILTRO_FINESTRA=60 "$1" -c '. "$1"; filtra_ripetizioni "$2"' x "$C/filtro.sh" "$3"
    }
    for voce in "${AWKS[@]}"; do
        nome=${voce%%=*}
        cmd=${voce#*=}
        shim=$C/shim/$nome
        mkdir -p "$shim"
        printf '#!/bin/sh\nexec %s "$@"\n' "$cmd" >"$shim/awk"
        chmod +x "$shim/awk"
        for sh_ in bash dash; do
            command -v $sh_ >/dev/null 2>&1 || continue
            T="C/$nome/$sh_"
            O=$C/out-$nome-$sh_
            mkdir -p "$O"
            echo "--- $T"
            # 1) raffica
            filtra $sh_ "$shim" logcat <"$C/raffica.in" >"$O/raffica.out" 2>"$O/raffica.err" || problema "$T: il filtro e' fallito sulla raffica ($(head -n 2 "$O/raffica.err" | tr '\n' ' '))"
            n=$(conta 'Pinning memory region' "$O/raffica.out")
            # 20 passate + 1 riepilogo (che contiene lo stesso testo)
            [ "$n" = 21 ] || problema "$T: raffica: attese 21 righe ashmem (20 + riepilogo), trovate $n"
            grep -q 'chuwi-nera: scartate 980 righe uguali a: ashmem *: Pinning memory region' "$O/raffica.out" || problema "$T: raffica: riepilogo 'scartate 980' mancante"
            [ "$(conta 'chuwi-nera: scartate' "$O/raffica.out")" = 1 ] || problema "$T: raffica: attesa una sola riga di riepilogo"
            grep -vF 'Pinning memory region' "$O/raffica.out" | cmp -s - "$C/diverse.attese" || problema "$T: raffica: le righe diverse non sono intatte"
            # 2) segnalibro
            filtra $sh_ "$shim" logcat <"$C/segnalibro.in" >"$O/segnalibro.out" 2>&1 || problema "$T: il filtro e' fallito sul segnalibro"
            cmp -s "$O/segnalibro.out" "$C/segnalibro.in" || problema "$T: le righe ChuwiSegnalibro non sono passate intatte"
            # 3) finestre
            filtra $sh_ "$shim" logcat <"$C/finestre.in" >"$O/finestre.out" 2>&1 || problema "$T: il filtro e' fallito sulle finestre"
            [ "$(head -n 1 "$O/finestre.out")" = "--------- beginning of main" ] || problema "$T: finestre: l'intestazione di logcat non e' passata intatta"
            # Uno e Due: 20 + 20 passate nella prima finestra, 20 di Uno nella seconda; riepiloghi: 10 + 10 + 10
            [ "$(grep -v scartate "$O/finestre.out" | grep -c ' Uno *: stesso testo' || true)" = 40 ] || problema "$T: finestre: attese 40 righe di Uno"
            [ "$(grep -v scartate "$O/finestre.out" | grep -c ' Due *: stesso testo' || true)" = 20 ] || problema "$T: finestre: attese 20 righe di Due (chiave diversa da Uno)"
            [ "$(grep -c 'scartate 10 righe uguali a: ' "$O/finestre.out" || true)" = 3 ] || problema "$T: finestre: attesi 3 riepiloghi da 10"
            # il riepilogo della prima finestra esce prima delle righe della seconda finestra (tabella svuotata a ogni finestra)
            ult=$(grep -n 'scartate' "$O/finestre.out" | head -n 1 | cut -d: -f1)
            prima2=$(grep -n '10:01:30' "$O/finestre.out" | head -n 1 | cut -d: -f1)
            [ "${ult:-0}" -lt "${prima2:-0}" ] 2>/dev/null || problema "$T: finestre: il riepilogo non precede la finestra successiva"
            # 4) tante chiavi
            filtra $sh_ "$shim" logcat <"$C/uniche.in" >"$O/uniche.out" 2>&1 || problema "$T: il filtro e' fallito su 25000 chiavi diverse"
            cmp -s "$O/uniche.out" "$C/uniche.in" || problema "$T: righe tutte diverse: l'uscita non e' uguale all'ingresso"
            # 5) kmsg
            filtra $sh_ "$shim" kmsg <"$C/kmsg.in" >"$O/kmsg.out" 2>&1 || problema "$T: il filtro e' fallito su kmsg"
            [ "$(conta 'unable to enumerate' "$O/kmsg.out")" = 21 ] || problema "$T: kmsg: attese 21 righe (20 + riepilogo)"
            grep -q '^6,0,[0-9]*,-;chuwi-nera: scartate 80 righe uguali a: hub 1-1:1.0: unable to enumerate USB device$' "$O/kmsg.out" || problema "$T: kmsg: riepilogo in formato kmsg mancante"
            [ "$(conta ' SUBSYSTEM=usb' "$O/kmsg.out")" = 40 ] || problema "$T: kmsg: le righe di continuazione non sono tutte passate"
            [ "$(conta 'chuwi-nera: ORA' "$O/kmsg.out")" = 40 ] || problema "$T: kmsg: le righe chuwi-nera: ORA non sono tutte passate"
            grep -q 'riga diversa del kernel' "$O/kmsg.out" || problema "$T: kmsg: manca la riga diversa"
            echo "    raffica $(wc -l <"$C/raffica.in") -> $(wc -l <"$O/raffica.out") righe; kmsg $(wc -l <"$C/kmsg.in") -> $(wc -l <"$O/kmsg.out")"
        done
        # nessun ritardo: la prima riga esce subito, senza aspettare altre righe o la fine del flusso
        if ! { riga_lc 36000 1 I Tag "prima"; sleep 4; } | filtra bash "$shim" logcat | { read -r -t 2 _riga; }; then
            problema "C/$nome: il filtro trattiene le righe (nessuna uscita entro 2 s)"
        fi
    done
    chiudi_parte C
fi

if voglio D; then
    echo "=== D: potatura (nessuna VM) ==="
    PROBLEMI=()
    DD=$D/D
    mkdir -p "$DD"
    estrai potatura >"$DD/potatura.sh"
    [ -s "$DD/potatura.sh" ] || problema "D: blocco 'potatura' non trovato in $SCRIPT_NERA"
    mb() { head -c $(($2 * 1048576)) /dev/zero >"$1"; } # file pieno (non sparso: du lo conta)
    prepara_potatura() { # $1 = cartella di lavoro; poi: vecchi (MiB l'uno), pezzi del corrente, tetto
        R=$1
        rm -rf "${R:?}"
        mkdir -p "$R/ram" "$R/mnt"
        echo "$R/mnt" >"$R/ram/monte"
    }
    esegui_potatura() { # $1 = shell, $2 = cartella di lavoro, $3 = tetto MiB, $4 = cartella dell'avvio in corso
        echo "$4" >"$2/ram/dest"
        env RAM="$2/ram" TETTO_MB="$3" "$1" -c '. "$1"; ev() { echo "$*" >>"$RAM/nera.txt"; }; dest() { cat "$RAM/dest"; }; potatura' x "$DD/potatura.sh"
    }
    for sh_ in bash dash; do
        command -v $sh_ >/dev/null 2>&1 || continue
        # 1) LIV-01: tetto 40 MiB, due avvii vecchi da 10 MiB, avvio in corso da 42 MiB (5 pezzi di logcat da 8 MiB,
        #    kmsg 1 MiB, segnalibro 1 MiB): il corrente scende a meta' tetto (20 MiB) e i vecchi restano
        R=$DD/1-$sh_
        prepara_potatura "$R"
        for i in 1 2; do mkdir "$R/mnt/avvio-000$i-20200101-120000"; mb "$R/mnt/avvio-000$i-20200101-120000/logcat-001.log" 10; done
        cur=$R/mnt/avvio-0003-20200103-120000
        mkdir -p "$cur/segnalibro-1"
        for i in 1 2 3 4 5; do mb "$cur/logcat-00$i.log" 8; done
        mb "$cur/kmsg-001.log" 1
        mb "$cur/segnalibro-1/diretto.wav" 1
        echo ok >"$cur/nera-001.txt"
        esegui_potatura $sh_ "$R" 40 "$cur" || problema "D/$sh_/1: potatura fallita"
        for i in 1 2; do [ -d "$R/mnt/avvio-000$i-20200101-120000" ] || problema "D/$sh_/1: l'avvio vecchio $i e' stato cancellato (LIV-01)"; done
        dim=$(du -sk "$cur" | cut -f1)
        echo "$sh_/1: corrente $dim KiB (meta' tetto 20480); vecchi presenti: $(ls "$R/mnt" | tr '\n' ' ')"
        [ "$dim" -le 20480 ] || problema "D/$sh_/1: l'avvio in corso e' ancora di $dim KiB (oltre meta' tetto)"
        [ -f "$cur/segnalibro-1/diretto.wav" ] || problema "D/$sh_/1: segnalibro toccato"
        [ -f "$cur/logcat-005.log" ] || problema "D/$sh_/1: il pezzo piu' recente e' stato tolto"
        [ ! -f "$cur/logcat-001.log" ] || problema "D/$sh_/1: il pezzo piu' vecchio non e' stato tolto"
        grep -q "supera meta' del tetto" "$R/ram/nera.txt" || problema "D/$sh_/1: nessun evento di potatura in nera.txt"
        # 2) tre vecchi da 15 MiB (45 > 40), corrente piccolo: si toglie solo il piu' vecchio
        R=$DD/2-$sh_
        prepara_potatura "$R"
        for i in 1 2 3; do mkdir "$R/mnt/avvio-000$i-20200101-120000"; mb "$R/mnt/avvio-000$i-20200101-120000/logcat-001.log" 15; done
        cur=$R/mnt/avvio-0004-20200104-120000
        mkdir -p "$cur"
        mb "$cur/logcat-001.log" 1
        esegui_potatura $sh_ "$R" 40 "$cur" || problema "D/$sh_/2: potatura fallita"
        [ ! -d "$R/mnt/avvio-0001-20200101-120000" ] || problema "D/$sh_/2: l'avvio piu' vecchio non e' stato tolto"
        for i in 2 3; do [ -d "$R/mnt/avvio-000$i-20200101-120000" ] || problema "D/$sh_/2: l'avvio $i e' stato tolto ma non serviva"; done
        [ -f "$cur/logcat-001.log" ] || problema "D/$sh_/2: l'avvio in corso e' stato toccato"
        echo "$sh_/2: restano $(ls "$R/mnt" | tr '\n' ' ')"
        # 3) tutto sotto il tetto: non si tocca nulla
        R=$DD/3-$sh_
        prepara_potatura "$R"
        mkdir "$R/mnt/avvio-0001-20200101-120000"; mb "$R/mnt/avvio-0001-20200101-120000/logcat-001.log" 5
        cur=$R/mnt/avvio-0002-20200102-120000
        mkdir -p "$cur"
        mb "$cur/logcat-001.log" 5
        mb "$cur/logcat-002.log" 5
        esegui_potatura $sh_ "$R" 40 "$cur" || problema "D/$sh_/3: potatura fallita"
        [ -d "$R/mnt/avvio-0001-20200101-120000" ] && [ -f "$cur/logcat-001.log" ] && [ -f "$cur/logcat-002.log" ] || problema "D/$sh_/3: tolto qualcosa sotto il tetto"
        [ ! -s "$R/ram/nera.txt" ] || problema "D/$sh_/3: eventi di potatura inattesi"
    done
    # --- limita_ram (RAM senza partizione, LIV-32): nera.txt oltre 4 MiB si azzera solo se non c'e' la partizione; pezzi: ultimi 32
    estrai limita_ram >"$DD/limita_ram.sh"
    [ -s "$DD/limita_ram.sh" ] || problema "D: blocco 'limita_ram' non trovato in $SCRIPT_NERA"
    for sh_ in bash dash; do
        for con in senza con; do
            R=$DD/ram-$con-$sh_
            rm -rf "${R:?}"
            mkdir -p "$R/kmsg" "$R/logcat"
            mb "$R/nera.txt" 5
            mb "$R/wifi.txt" 5
            echo 40 >"$R/kmsg.seq"; echo 40 >"$R/logcat.seq"
            for i in $(seq 1 40); do echo x >"$R/kmsg/$i"; echo x >"$R/logcat/$i"; done
            [ "$con" = senza ] || echo "$R/mnt" >"$R/dest"
            env RAM="$R" "$sh_" -c '. "$1"; dest() { cat "$RAM/dest" 2>/dev/null; }; limita_ram' x "$DD/limita_ram.sh" || problema "D/$sh_/limita_ram-$con: fallita"
            n=$(find "$R/kmsg" -type f | wc -l)
            [ "$n" -eq 32 ] || problema "D/$sh_/limita_ram-$con: restano $n pezzi di kmsg invece di 32"
            [ ! -f "$R/kmsg/8" ] || problema "D/$sh_/limita_ram-$con: il pezzo 8 di kmsg doveva sparire"
            [ -f "$R/kmsg/9" ] && [ -f "$R/kmsg/40" ] || problema "D/$sh_/limita_ram-$con: i pezzi 9..40 di kmsg dovevano restare"
            [ ! -s "$R/wifi.txt" ] || problema "D/$sh_/limita_ram-$con: wifi.txt oltre 4 MiB non azzerato"
            dim=$(stat -c %s "$R/nera.txt")
            if [ "$con" = senza ]; then
                [ "$dim" -eq 0 ] || problema "D/$sh_/limita_ram-senza: nera.txt ($dim byte) oltre 4 MiB non azzerato senza partizione"
            else
                [ "$dim" -eq 5242880 ] || problema "D/$sh_/limita_ram-con: nera.txt toccato con la partizione ($dim byte)"
            fi
        done
        echo "$sh_/limita_ram: nera.txt 4 MiB solo senza partizione, 32 pezzi per flusso"
    done
    chiudi_parte D
fi

# --- E: Wi-Fi simulato, disconnessione provocata (SN-5) ----------------------------------------------------------
if voglio E; then
    echo "=== E: Wi-Fi simulato (mac80211_hwsim), disconnessione provocata ==="
    PROBLEMI=()
    SSID_E=ChuwiNeraProva
    avvia E "chuwi.scatola_nera.tetto=$TETTO"
    sh getenforce | grep -q Enforcing || problema "E: SELinux non e' in enforcing"
    sh 'ps -A -o ARGS | grep "[c]huwi-scatola-nera" | head -n 1' | grep -q chuwi || problema "E: il servizio della scatola nera non gira"
    attendi_e() { # $1 = secondi, $2.. = comando guest (stringa); riesce quando il comando stampa qualcosa e ha codice 0
        local t=$1 k
        shift
        for k in $(seq 1 "$t"); do
            if [ -n "$(sh "$*" | head -n 1)" ]; then return 0; fi
            sleep 1
        done
        return 1
    }
    # sezione A della cronaca: cosa c'e' in RAM
    wifi_ram() { sh "cat /dev/chuwi-nera/wifi.txt"; }
    # 1) stato di avvio: wlan0 non c'e' ancora, ma la riga di avvio si': la cronaca esiste
    attendi_e 30 "grep STATO /dev/chuwi-nera/wifi.txt" || problema "E: nessuna riga STATO all'avvio in wifi.txt"
    # 2) radio simulate, punto d'accesso aperto, DHCP, rete di servizio fuori dalla vista di Android
    sh "modprobe -d /vendor/lib/modules mac80211_hwsim radios=2" >"$CART/modprobe.txt" 2>&1 || true
    attendi_e 20 "ip link show wlan0 && ip link show wlan1" || problema "E: mac80211_hwsim non crea wlan0 e wlan1 ($(cat "$CART/modprobe.txt" | tr '\n' ' '))"
    cat >"$CART/ap.conf" <<EOS
interface=wlan1
driver=nl80211
ssid=$SSID_E
hw_mode=g
channel=6
EOS
    cat >"$CART/isola.sh" <<'EOS'
ip link set eth0 down
ip link set eth0 name svc0
sleep 3
ip addr flush dev svc0
ip addr add 10.0.2.15/24 dev svc0
ip link set svc0 up
ip route replace 10.0.2.0/24 dev svc0
ip rule add from all lookup main pref 99
ip route replace default via 10.0.2.2 dev svc0
echo fatto > /data/local/tmp/isola.out
EOS
    A push "$CART/ap.conf" "$CART/isola.sh" /data/local/tmp/ >/dev/null 2>&1 || problema "E: invio dei file al guest fallito"
    sh "ip addr add 192.168.77.1/24 dev wlan1" >/dev/null
    sh "setsid /vendor/bin/hw/hostapd -dd /data/local/tmp/ap.conf >/dev/null 2>&1 </dev/null &" >/dev/null || true
    attendi_e 20 "iw dev wlan1 info | grep 'type AP'" || problema "E: il punto d'accesso simulato non parte"
    sh "setsid dnsmasq --conf-file=/dev/null -p 0 --no-hosts --no-resolv --bind-interfaces -i wlan1 -I lo --dhcp-range=192.168.77.10,192.168.77.50,12h --dhcp-leasefile=/data/local/tmp/leases1 --pid-file=/data/local/tmp/dns1.pid >/dev/null 2>&1 </dev/null &" >/dev/null || true
    # con un cavo Ethernet Android non chiede il Wi-Fi (WIF-08): l'interfaccia di servizio cambia nome (come prova-wifi.sh)
    sh "setsid sh /data/local/tmp/isola.sh >/dev/null 2>&1 </dev/null &" >/dev/null || true
    sleep 12
    for _ in $(seq 1 30); do
        timeout 10 "$ADB" disconnect "$SERIALE" >/dev/null 2>&1 || true
        timeout 15 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
        [ "$(sh 'cat /data/local/tmp/isola.out')" = fatto ] && break
        sleep 3
    done
    [ "$(sh 'cat /data/local/tmp/isola.out')" = fatto ] || problema "E: isolamento della rete di servizio non riuscito (adb non torna)"
    # 3) collegamento
    sh "cmd wifi set-wifi-enabled enabled" >/dev/null || true
    attendi_e 60 "cmd wifi status | grep 'Wifi is enabled'" || problema "E: il Wi-Fi non si accende"
    collegato() { sh "cmd wifi status" | grep -q "connected to \"$SSID_E\""; }
    for k in $(seq 1 30); do
        sh "cmd wifi start-scan" >/dev/null || true
        sleep 3
        sh "cmd wifi list-scan-results" | grep -q "$SSID_E" && break
    done
    sh "cmd wifi connect-network $SSID_E open" >/dev/null || true
    for k in $(seq 1 60); do collegato && break; sleep 2; done
    collegato || problema "E: Android non si collega a $SSID_E"
    sleep 6
    wifi_ram >"$CART/wifi-ram-1.txt"
    echo "--- cronaca Wi-Fi dopo il collegamento:"
    grep -E 'EVENTO|STATO' "$CART/wifi-ram-1.txt" | tail -n 8 | sed 's/^/    /'
    grep -q 'EVENTO wlan0 \(assoc\|connected\) .*bssid=[0-9a-f:]\{17\}' "$CART/wifi-ram-1.txt" || problema "E: nessun evento di collegamento (assoc con BSSID)"
    grep -q 'STATO [^ ]* wlan0 collegato bssid=[0-9a-f:]\{17\} freq=2437 ' "$CART/wifi-ram-1.txt" || problema "E: nessuna riga di stato 'collegato' con BSSID e freq=2437"
    MAC_AP=$(sh "cat /sys/class/net/wlan1/address" | head -n 1)
    MAC_STA=$(sh "cat /sys/class/net/wlan0/address" | head -n 1)
    echo "wlan1 (AP) $MAC_AP, wlan0 (Android) $MAC_STA"
    # 4) disconnessione locale: "iw dev wlan0 disconnect" non e' permesso (la connessione e' di wpa_supplicant), quindi si
    #    spegne il Wi-Fi da Android: il supplicante chiude il collegamento (deauth dal nostro indirizzo)
    sh "iw dev wlan0 link" >"$CART/link-prima-locale.txt" 2>&1 || true
    sh "cmd wifi set-wifi-enabled disabled" >/dev/null || true
    attendi_e 30 "grep -E 'EVENTO wlan0 (deauth|disassoc|disconnected) da=locale motivo=[0-9]' /dev/chuwi-nera/wifi.txt" || problema "E: la disconnessione locale (Wi-Fi spento da Android) non compare in wifi.txt con il motivo"
    # 5) Wi-Fi riacceso: Android si ricollega da solo; poi disconnessione dall'AP
    sh "cmd wifi set-wifi-enabled enabled" >/dev/null || true
    for k in $(seq 1 15); do sh "cmd wifi status" | grep -q 'Wifi is enabled' && break; sleep 2; done
    for k in $(seq 1 10); do
        sh "cmd wifi start-scan" >/dev/null || true
        sleep 3
        sh "cmd wifi list-scan-results" | grep -q "$SSID_E" && break
    done
    sh "cmd wifi connect-network $SSID_E open" >/dev/null || true
    for k in $(seq 1 60); do collegato && break; sleep 2; done
    if collegato; then
        sleep 6
        sh "iw dev wlan0 link" >"$CART/link-prima-ap.txt" 2>&1 || true
        sh "iw dev wlan1 station dump" >"$CART/stazioni-ap.txt" 2>&1 || true
        # Dall'AP: con mac80211_hwsim "iw station del" non scollega il client e hostapd fermato non manda il deauth; si porta giu'
        # l'interfaccia dell'AP (mac80211 deautentica le stazioni o il client perde i beacon). Esito INFORMATIVO: l'evento da=ap
        # e' provato con certezza dalla parte F; qui basta che compaia qualche evento di disconnessione dopo il guasto dell'AP.
        sh "ip link set wlan1 down" >"$CART/station-del.txt" 2>&1 || true
        if attendi_e 60 "grep -E 'EVENTO wlan0 (deauth|disassoc|disconnected) da=(ap|locale) motivo=[0-9]' /dev/chuwi-nera/wifi.txt | tail -n +2"; then
            echo "disconnessione dopo il guasto dell'AP vista: $(sh "grep -E 'EVENTO wlan0 (deauth|disassoc|disconnected) da=' /dev/chuwi-nera/wifi.txt | tail -n 1 | cut -c1-200")"
        else
            echo "(informativo) nessun evento di disconnessione entro 60 s dal guasto dell'AP (beacon persi non ancora rilevati)"
        fi
        sh "iw dev wlan0 link" >"$CART/link-dopo-ap.txt" 2>&1 || true
    else
        problema "E: dopo aver riacceso il Wi-Fi Android non si ricollega (non si puo' provare la disconnessione dall'AP)"
    fi
    # 6) riga di stato al risveglio: una riga "PM: suspend exit" iniettata in kmsg (la sospensione vera, se c'e', e' informativa)
    sleep 6
    n0=$(sh "grep -c 'STATO risveglio=' /dev/chuwi-nera/wifi.txt" | head -n 1)
    sh "echo 'PM: suspend exit' >/dev/kmsg" >/dev/null || true
    attendi_e 15 "grep -c 'STATO risveglio=' /dev/chuwi-nera/wifi.txt | grep -vx ${n0:-0}" || problema "E: nessuna riga di stato dopo un 'PM: suspend exit' in kmsg"
    echo "sospensioni vere nella VM: $(sh "dmesg | grep -c 'PM: suspend exit'" | head -n 1) (righe STATO risveglio= in RAM prima dell'iniezione: ${n0:-0})"
    sh "pidof iw; ps -A -o ARGS | grep -E '[i]w event|[d]mesg -W'" >"$CART/processi-wifi.txt" 2>&1 || true
    grep -q 'iw event' "$CART/processi-wifi.txt" || problema "E: 'iw event' non e' in esecuzione"
    sleep 20
    raccogli_avc E
    sh "dumpsys power" | grep -E 'Wake Locks|mWakefulness|SCREEN_ON' | head -n 5 >"$CART/wakelock.txt" || true
    ferma_tutto
    leggi_partizione "$CART/chiavetta.img" "$CART/partizione"
    P=$CART/partizione
    AV=$(ls -d "$P"/avvio-0004-* 2>/dev/null | head -n 1)
    if [ -z "$AV" ]; then
        problema "E: nessuna cartella avvio-0004-* sulla partizione"
    else
        echo "avvio: ${AV##*/}: $(ls "$AV" | tr '\n' ' ')"
        [ -s "$AV/wifi-001.txt" ] || problema "E: manca wifi-001.txt sulla partizione"
        echo "--- wifi-001.txt sulla partizione (EVENTO/STATO):"
        grep -E 'EVENTO|STATO' "$AV"/wifi-001.txt | cut -c1-230 | sed 's/^/    /' | head -n 20
        grep -qE 'EVENTO wlan0 (deauth|disassoc|disconnected) da=locale motivo=[0-9]+ \(' "$AV"/wifi-001.txt || problema "E: wifi-001.txt senza la disconnessione locale con motivo"
        grep -qE 'EVENTO wlan0 (deauth|disassoc|disconnected) da=locale motivo=[0-9]+ \(.*bssid=[0-9a-f:]{17} freq=2437' "$AV"/wifi-001.txt || problema "E: wifi-001.txt: la disconnessione locale non ha motivo, BSSID e frequenza"
        grep -q 'STATO risveglio=' "$AV"/wifi-001.txt || problema "E: wifi-001.txt senza la riga di stato al risveglio"
        grep -qE 'STATO risveglio=[0-9]+ .* irq=(-|[0-9]+)(\(.*\))? fonti=[^ ]+' "$AV"/wifi-001.txt || problema "E: la riga di stato al risveglio non ha i campi irq= e fonti="
        echo "--- motivo del risveglio (QEMU):"; grep 'STATO risveglio=' "$AV"/wifi-001.txt | sed 's/.* \(irq=.*\)$/    \1/' | head -n 5
        # le stesse righe sono anche in kmsg (passano dal filtro: sono "chuwi-nera:")
        grep -qE 'chuwi-nera: WIFI EVENTO wlan0 (deauth|disassoc|disconnected) da=' "$AV"/kmsg-*.log || problema "E: kmsg senza le righe 'chuwi-nera: WIFI EVENTO'"
        grep -q 'chuwi-nera: WIFI STATO ' "$AV"/kmsg-*.log || problema "E: kmsg senza le righe 'chuwi-nera: WIFI STATO'"
        n=$(wc -l <"$AV/wifi-001.txt")
        echo "righe in wifi-001.txt: $n"
        [ "$n" -lt 400 ] || problema "E: wifi-001.txt ha $n righe in pochi minuti (troppe)"
    fi
    [ "$(sha256sum "$CART/esca.img" | cut -d' ' -f1)" = "$SHA_ESCA" ] || problema "E: il disco esca (non di avvio) e' stato modificato"
    if [ -f "$D/avc-B.txt" ]; then
        comm -13 "$D/avc-B.txt" "$CART/avc-E.txt" >"$CART/avc-nuovi.txt" || true
        [ ! -s "$CART/avc-nuovi.txt" ] || { problema "E: $(wc -l <"$CART/avc-nuovi.txt") rifiuti avc nuovi rispetto a B"; head -n 8 "$CART/avc-nuovi.txt" | sed 's/^/    /'; }
    fi
    grep -E 'avc: +denied' "$CART/dmesg-finale.txt" "$CART/logcat-finale.txt" 2>/dev/null | grep -E 'chuwi_nera|iw|dmesg' | head -n 5 | sed 's/^/    avc: /' || true
    chiudi_parte E
fi

# --- F: funzioni Wi-Fi con un iw finto (nessuna VM) -----------------------------------------------------------------
if voglio F; then
    echo "=== F: cronaca Wi-Fi con un iw finto (nessuna VM) ==="
    PROBLEMI=()
    FF=$D/F
    mkdir -p "$FF/bin" "$FF/ram"
    estrai wifi >"$FF/wifi.sh"
    [ -s "$FF/wifi.sh" ] || problema "F: blocco 'wifi' non trovato in $SCRIPT_NERA"
    # iw finto: "event" stampa il file in $WIFI_EVENTI solo la prima volta (poi aspetta, come l'iw vero), "dev wlan0 link" stampa
    # FF/link.txt, "dev" elenca wlan0 e p2p-dev-wlan0
    cat >"$FF/bin/iw" <<EOS
#!/bin/sh
case "\$1" in
    event) if [ ! -e "\$RAM/gia" ]; then touch "\$RAM/gia"; cat "\$WIFI_EVENTI"; else sleep 8; fi ;;
    dev) if [ "\$2" = wlan0 ]; then cat "$FF/link.txt"; else printf 'phy#0\n\tInterface wlan0\n\t\tifindex 3\n\t\ttype managed\nphy#1\n\tInterface p2p-dev-wlan0\n'; fi ;;
esac
EOS
    chmod +x "$FF/bin/iw"
    printf 'Connected to e2:08:55:03:5f:c0 (on wlan0)\n\tSSID: X\n\tfreq: 5500.0\n\tsignal: -38 dBm\n' >"$FF/link.txt"
    cat >"$FF/eventi.txt" <<'EOS'
1796695556.100000: wlan0 (phy #0): scan started
1796695556.150000: wlan0 (phy #0): scan finished: 2412 2437, ""
1796695556.200000: wlan0 (phy #0): auth e2:08:55:03:5f:c0 -> 02:00:00:00:00:00 status: 0: Successful
1796695556.300000: wlan0 (phy #0): assoc e2:08:55:03:5f:c0 -> 02:00:00:00:00:00 status: 0: Successful
1796695600.000000: wlan0 (phy #0): deauth e2:08:55:03:5f:c0 -> 02:00:00:00:00:00 reason 4: Disassociated due to inactivity
1796695601.000000: wlan0 (phy #0): disconnected (local request) reason: 3: Deauthenticated because sending STA is leaving
1796695602.000000: wlan0 (phy #0): disconnected (by AP) reason: 2: Previous authentication no longer valid
1796695603.000000: wlan0 (phy #0): CQM event: Beacon loss detected
1796695604.000000: wlan0 (phy #0): connected to e2:08:55:03:5f:c0
1796695605.000000: phy #0: regulatory domain change: set to US
EOS
    # raffica: 100 deauth in 10 s, poi una nella finestra dopo (oltre 60 s)
    for ((i = 0; i < 100; i++)); do printf '1796696000.%06d: wlan0 (phy #0): deauth e2:08:55:03:5f:c0 -> 02:00:00:00:00:00 reason 7: Class 3 frame\n' $((i * 10000)) >>"$FF/eventi-raffica.txt"; done
    printf '1796696100.000000: wlan0 (phy #0): disconnected (by AP) reason: 1: Unspecified reason\n' >>"$FF/eventi-raffica.txt"
    prova_wifi() { # $1 = shell, $2 = file degli eventi, $3 = cartella di lavoro
        rm -rf "${3:?}"
        mkdir -p "$3"
        env PATH="$FF/bin:$PATH" RAM="$3" WIFI_EVENTI="$2" "$1" -c '
            ev() { echo "EV $*" >>"$RAM/nera.txt"; }
            esegui() { timeout 15 "$@" 2>&1; }
            . "$1"
            # wifi_eventi gira 5 s (il finto iw event da gli eventi una volta sola)
            motivo_risveglio >"$RAM/motivo.txt"
            motivo_risveglio >>"$RAM/motivo.txt"
            SW_EXTRA="irq=7 fonti=x" stato_wifi prova-extra
            stato_wifi prova
            ( wifi_eventi ) &
            sleep 5
            kill $! 2>/dev/null
            exit 0' x "$FF/wifi.sh" >/dev/null 2>"$3.err" || true
        pkill -f "$FF/bin" 2>/dev/null || true
    }
    for sh_ in bash dash; do
        command -v $sh_ >/dev/null 2>&1 || continue
        T="F/$sh_"
        W=$FF/ram-$sh_
        prova_wifi $sh_ "$FF/eventi.txt" "$W"
        F=$W/wifi.txt
        echo "--- $T"
        grep -E 'EVENTO|STATO' "$F" | cut -c1-200 | head -n 12 | sed 's/^/    /'
        grep -q 'STATO prova wlan0 collegato bssid=e2:08:55:03:5f:c0 freq=5500 segnale=-38' "$F" || problema "$T: riga di stato 'collegato' con BSSID, freq e segnale non trovata"
        grep -q 'EVENTO wlan0 deauth da=ap motivo=4 (Disassociated due to inactivity) bssid=e2:08:55:03:5f:c0 freq=5500' "$F" || problema "$T: evento deauth con motivo, bssid e freq non trovato"
        grep -q 'EVENTO wlan0 disconnected da=locale motivo=3 (' "$F" || problema "$T: disconnected (local request) non riconosciuto"
        grep -q 'EVENTO wlan0 disconnected da=ap motivo=2 (' "$F" || problema "$T: disconnected (by AP) non riconosciuto"
        grep -q 'EVENTO wlan0 CQM' "$F" || problema "$T: beacon loss non registrato"
        grep -q 'EVENTO wlan0 connected bssid=e2:08:55:03:5f:c0' "$F" || problema "$T: evento connected non registrato"
        grep -q 'EVENTO wlan0 assoc ' "$F" || problema "$T: evento assoc non registrato"
        ! grep -qE 'EVENTO wlan0 auth |scan|regulatory' "$F" || problema "$T: eventi inutili (auth riuscito, scansioni, regdom) registrati"
        # motivo del risveglio (SN-5, aggiunta): formato sempre valido, anche con i campi vuoti; sul server legge sysfs vero
        [ "$(grep -cE '^irq=(-|[0-9]+)(\(.*\))? fonti=[^ ]+$' "$W/motivo.txt")" = 2 ] || problema "$T: motivo_risveglio: formato inatteso ($(tr '\n' '|' <"$W/motivo.txt"))"
        grep -q 'STATO prova-extra wlan0 collegato .* ip=- irq=7 fonti=x$' "$F" || problema "$T: il motivo del risveglio non e' in coda alla riga STATO"
        echo "    motivo_risveglio qui: $(tail -n 1 "$W/motivo.txt")"
        # crescita delle sorgenti di /sys/class/wakeup e IRQ: sysfs finto (le variabili WAKEUP_* sono solo per la prova)
        X=$FF/sysfs-$sh_
        rm -rf "$X"
        mkdir -p "$X/w/wakeup0" "$X/w/wakeup1" "$X/w/wakeup2" "$X/w/wakeup3" "$X/w/wakeup4" "$X/w/wakeup5"
        for i in 0 1 2 3 4 5; do echo "fonte$i x" >"$X/w/wakeup$i/name"; echo 5 >"$X/w/wakeup$i/event_count"; done
        printf '           CPU0\n  9:   10  IR-IO-APIC 9-fasteoi   acpi\n 135:  4  IR-PCI-MSIX-0000:02:00.0 0-edge rtw89_pci\n' >"$X/interrupts"
        echo 135 >"$X/irq"
        env RAM="$X" WAKEUP_DIR="$X/w" WAKEUP_IRQ="$X/irq" WAKEUP_INTERRUPTS="$X/interrupts" PATH="$FF/bin:$PATH" "$sh_" -c '. "$1"; motivo_risveglio >"$RAM/m1.txt"; for i in 0 1 2 3 4; do echo 6 >"$RAM/w/wakeup$i/event_count"; done; motivo_risveglio >"$RAM/m2.txt"; echo 9 >"$RAM/w/wakeup1/event_count"; motivo_risveglio >"$RAM/m3.txt"' x "$FF/wifi.sh" 2>"$X/err.txt" || true
        [ "$(cat "$X/m1.txt")" = "irq=135(rtw89_pci) fonti=-" ] || problema "$T: motivo_risveglio: prima lettura inattesa ($(cat "$X/m1.txt"))"
        [ "$(cat "$X/m2.txt")" = "irq=135(rtw89_pci) fonti=fonte0_x,fonte1_x,fonte2_x,+2" ] || problema "$T: motivo_risveglio: crescita di 5 sorgenti inattesa ($(cat "$X/m2.txt"))"
        [ "$(cat "$X/m3.txt")" = "irq=135(rtw89_pci) fonti=fonte1_x" ] || problema "$T: motivo_risveglio: crescita di una sorgente inattesa ($(cat "$X/m3.txt"))"
        grep -q 'STATO dopo-connessione' "$F" || problema "$T: nessuna riga di stato dopo la connessione"
        # raffica: al massimo 40 righe in una finestra, il resto contato, poi la finestra dopo passa
        prova_wifi $sh_ "$FF/eventi-raffica.txt" "$W-raffica"
        FR=$W-raffica/wifi.txt
        ne=$(grep -c 'EVENTO wlan0 deauth' "$FR" || true)
        echo "    raffica: 100 eventi -> $ne righe deauth; $(grep -c 'scartati' "$FR" || true) riepilogo"
        [ "$ne" = 40 ] || problema "$T: raffica: attese 40 righe deauth, trovate $ne"
        grep -q 'EVENTO scartati 60 eventi' "$FR" || problema "$T: raffica: riepilogo 'scartati 60' mancante"
        grep -q 'EVENTO wlan0 disconnected da=ap motivo=1' "$FR" || problema "$T: raffica: l'evento della finestra dopo non e' passato"
    done
    chiudi_parte F
fi

fine SI
