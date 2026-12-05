#!/usr/bin/env bash
# Prova in QEMU della scatola nera (binario S, app/scatola-nera/). Da lanciare sul server come nicfio, senza root,
# in background: nohup script/prove/prova-scatola-nera.sh > /dev/null 2>&1 &  (circa 15 minuti).
# Ultima riga: "PROVA SCATOLA NERA: SI" oppure "PROVA SCATOLA NERA: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
# Opzioni: --stato, --help, --prodotti <cartella>, --solo A|B.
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
uso: prova-scatola-nera.sh [--prodotti <cartella>] [--solo A|B]
     prova-scatola-nera.sh --stato
     prova-scatola-nera.sh --help

Prova in QEMU della scatola nera: A = accesa (fotografie periodiche, riquadro Segnalibro, due WAV con il tono
iniettato, potatura con tetto di 60 MiB, contatore di avvio, nessun nuovo rifiuto SELinux, disco esca intatto);
B = spenta con chuwi.scatola_nera=0 sulla riga di comando (nulla parte). Vedere l'intestazione dello script.
  --prodotti DIR  prodotti della build (predefinito: aosp/out/target/product/chuwiandroid_x86_64), in sola lettura
  --solo A|B      una sola delle due parti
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
        --solo) [ $# -ge 2 ] || { echo "prova-scatola-nera.sh: --solo richiede A o B" >&2; exit 2; }; SOLO=$2; shift 2 ;;
        *) echo "prova-scatola-nera.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
case "$SOLO" in '' | A | B) ;; *) echo "prova-scatola-nera.sh: --solo richiede A o B" >&2; exit 2 ;; esac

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
[ -n "$ADB" ] || fine NO "adb non trovato"
[ -f "$PRODOTTI/super.img" ] || fine NO "mancano i prodotti in $PRODOTTI"

ferma_tutto() { QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >/dev/null 2>&1 || true; }
trap ferma_tutto EXIT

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
if [ -z "$SOLO" ] || [ "$SOLO" = B ]; then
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
if [ -z "$SOLO" ] || [ "$SOLO" = A ]; then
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

fine SI
