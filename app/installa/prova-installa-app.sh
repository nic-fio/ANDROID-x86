#!/usr/bin/env bash
# Prova in QEMU dell'app "AOSP INSTALLER" (R-I4, R-F2/F3/F4, app/installa/). Da lanciare sul server come nicfio, senza root, in
# background (dopo la build, dentro coda-build.sh): nohup app/installa/prova-installa-app.sh > /dev/null 2>&1 &  (circa 10 minuti).
# Ultima riga: "PROVA INSTALLA APP: SI" oppure "PROVA INSTALLA APP: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
# Opzioni: --stato, --help, --prodotti <cartella>, --immagine <live.img>, --porta <n>, --motore-vero.
#
# Metodo: l'immagine live (crea-immagine-live.sh sui prodotti, SELinux enforcing) parte in QEMU con UEFI da una chiavetta USB
# virtuale, piu' un disco NVMe "interno" vuoto da 20 GiB. Si controlla:
#   1. l'icona dell'app e' subito fra le attivita' del launcher (sempre accesa, senza ricevitori: APP-39); in live (lingua di
#      sistema en_US) l'app e' in inglese e si chiama "AOSP INSTALLER" (F2, uguale in ogni lingua);
#   2. l'app (aperta con am start, tocchi con input tap sui nodi trovati da uiautomator dump) mostra l'elenco dei dischi:
#      con lo STUB quelli finti (nvme0n1, mmcblk0, sda, sdc), con --motore-vero SOLO il disco NVMe da 20 GiB e MAI la chiavetta;
#   3. (solo stub) la strada dell'errore: disco "guasto", avviso rosso, dialogo con "Cancella e installa" spento finche' non si
#      spunta "Ho capito", motivo dell'errore a schermo, ritorno all'elenco;
#   4. la strada buona: avviso, doppia conferma, barra di avanzamento, "Installation complete", il processo del motore gira nel
#      dominio u:r:chuwi_installa:s0, il pulsante Riavvia spegne la VM (-no-reboot: PowerManager.reboot con il permesso REBOOT);
#      F3, lingua di SISTEMA: con l'app aperta si cambia la lingua del dispositivo a it-IT con
#      `cmd locale set-device-locale it-IT` (Android 17: LocaleManagerShellCommand, passa da LocalePicker.updateLocale, cioe'
#      la stessa strada della schermata Lingua di Impostazioni; `settings put system system_locales` da solo NON ridisegna
#      nulla: nessun osservatore lo legge) e i testi diventano italiani subito, senza riaprire e senza perdere lo stato (sia
#      sull'elenco dei dischi sia sulla schermata di fine installazione); dopo force-stop la lingua di sistema resta italiana;
#   5. nessun "avc: denied" legato al dominio nuovo (chuwi_installa) dall'inizio alla fine; con lo stub il disco NVMe resta vuoto;
#   6. nel manifesto dell'APK (aapt2) l'attivita' e' accesa (niente android:enabled="false") e non c'e' nessun ricevitore di
#      BOOT_COMPLETED. L'avvio vero senza androidboot.chuwi_live=1 (opzione --avvio-senza-live) non
#      riesce con l'immagine live (senza la zram di device/live/live.rc userdata e' il segnaposto minuscolo e Android non finisce
#      l'avvio): lo si prova nell'avvio dal disco installato (R-I2), dove /data e' un disco vero.
#   7. (motore vero, predefinito) dopo "Installation complete" il disco NVMe ha una GPT e la VM riparte dal SOLO NVMe (nessuna
#      chiavetta): sys.boot_completed, riga di comando senza parametri di live e con androidboot.chuwi_installato=1, /data ext4 su
#      userdata, e F4: l'app e' ASSENTE (pm list packages senza org.chuwiandroid.installa, nessuna attivita' LAUNCHER, am start
#      fallisce; init ha montato una cartella vuota sopra /system_ext/app/InstallaLive) e nessun avc (di chuwi_installa, di
#      mounton o legato a InstallaLive). Senza il motore vero (--stub, per uno stub fuori dall'albero) i passi 2-5 usano
#      i dischi finti.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_INSTALLA_LOG:-$LAVORO/log}
NOME=prova-installa-app
STATO=$LOG/$NOME.stato
PRODOTTI=${PRODOTTI:-$LAVORO/aosp/out/target/product/chuwiandroid_x86_64}
QUI=$(dirname "$(readlink -f "$0")")
RADICE=$(dirname "$(dirname "$QUI")")
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
PORTA=${INSTALLA_PORTA_ADB:-5598}
PACCHETTO=org.chuwiandroid.installa
ATTIVITA=$PACCHETTO/.InstallaActivity
ATTESA_AVVIO=${INSTALLA_ATTESA:-420}
MOTORE_VERO=1
SENZA_LIVE=0
SER_NVME=SERIALENVME-INSTALLA

usage() {
    cat <<'EOT'
uso: prova-installa-app.sh [--prodotti <cartella>] [--immagine <live.img>] [--porta <n>] [--motore-vero] [--avvio-senza-live]
     prova-installa-app.sh --stato
     prova-installa-app.sh --help

Prova in QEMU dell'app "AOSP INSTALLER": icona in live (assente nell'installato), cambio lingua, elenco dei dischi, doppia conferma, avanzamento, esito,
riavvio, nessun rifiuto SELinux del dominio chuwi_installa, avviso "si fa dalla live" senza chuwi.live.
  --prodotti DIR    prodotti della build (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
  --immagine IMG    usa un'immagine live gia' pronta (non si modifica: la prova lavora su una copia)
  --porta N         porta adb locale della VM (predefinita 5598, INSTALLA_PORTA_ADB)
  --avvio-senza-live  (sperimentale) secondo avvio senza androidboot.chuwi_live=1: senza zram per /data Android non finisce
                      l'avvio dalla chiavetta (userdata segnaposto), quindi di norma non si usa; l'icona del sistema installato
                      si controlla nella prova di avvio dal disco installato (I2)
  --motore-vero     (predefinito) con il motore vero (I2) al posto dello stub: l'elenco deve avere solo il NVMe da 20 GiB e mai la chiavetta
Registro e dati: /media/CHUWI-ANDROID/log/prova-installa-app-<data>/ (registro.txt, dump uiautomator, schermate, avc).
Stato: log/prova-installa-app.stato. Ultima riga: "PROVA INSTALLA APP: SI" oppure "PROVA INSTALLA APP: NO (<motivo>)".
EOT
}

IMMAGINE=
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-installa-app.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        --immagine) [ $# -ge 2 ] || { echo "prova-installa-app.sh: manca il valore di --immagine" >&2; exit 2; }; IMMAGINE=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || { echo "prova-installa-app.sh: manca il valore di --porta" >&2; exit 2; }; PORTA=$2; shift 2 ;;
        --motore-vero) MOTORE_VERO=1; shift ;;
        --stub) MOTORE_VERO=0; shift ;; # solo con uno stub del motore (non piu' nell'albero: vedi la storia di binario-I4-app)
        --avvio-senza-live) SENZA_LIVE=1; shift ;;
        *) echo "prova-installa-app.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done
SERIALE=127.0.0.1:$PORTA

mkdir -p "$LOG"
TS=$(date +%Y-%m-%d-%H%M%S)
D=$LOG/$NOME-$TS
mkdir -p "$D"
exec > >(tee -a "$D/registro.txt") 2>&1
echo "IN CORSO ($TS)" >"$STATO"
raccogli_guasto() { # tracce della VM ancora accesa, per capire un NO
    [ -f "$RUN/qemu.pid" ] || return 0
    timeout 60 "$ADB" -s "$SERIALE" shell "logcat -d -b all; echo ---DMESG---; dmesg; echo ---PS---; ps -AZ; echo ---FILE---; ls -lZ /data/chuwi-installa /system_ext/bin; getprop | grep -E 'chuwi|init.svc.chuwi'" >"$D/guasto-vm.txt" 2>&1 || true
}
fine() { # $1 = SI | NO, $2 = motivo
    [ "$1" = SI ] || raccogli_guasto
    rm -f "$D/live.img" "$D/senza-live.img" # 4 GB l'una: non si tengono
    if [ "$1" = SI ]; then
        echo "FINITO OK" >"$STATO"
        echo "PROVA INSTALLA APP: SI"
        exit 0
    fi
    echo "FALLITO: $2" >"$STATO"
    echo "PROVA INSTALLA APP: NO ($2)"
    exit 1
}
[ -n "$ADB" ] || fine NO "adb non trovato"
command -v qemu-system-x86_64 >/dev/null || fine NO "qemu-system-x86_64 non trovato"
for c in sfdisk mcopy qemu-img python3; do command -v "$c" >/dev/null || fine NO "manca il comando $c"; done
if [ -z "$IMMAGINE" ]; then
    [ -f "$PRODOTTI/super.img" ] || fine NO "mancano i prodotti in $PRODOTTI"
fi

RUN=$LOG/$NOME-$PORTA.run
ferma() {
    if [ -f "$RUN/qemu.pid" ]; then
        local p
        p=$(cat "$RUN/qemu.pid")
        kill "$p" 2>/dev/null || true
        for _ in $(seq 20); do kill -0 "$p" 2>/dev/null || break; sleep 0.5; done
        kill -9 "$p" 2>/dev/null || true
        rm -f "$RUN/qemu.pid"
    fi
}
trap ferma EXIT
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
ok() { echo "ok: $1"; }
chiudi_se_problemi() { if [ ${#PROBLEMI[@]} -gt 0 ]; then fine NO "$(IFS='; '; echo "${PROBLEMI[*]}")"; fi; }

contiene() { [[ $1 == *$2* ]]; }
# --- uiautomator -----------------------------------------------------------------------------------------------------------
N_DUMP=0
dump() { # -> $D/ui-<n>.xml, nome in $DUMP
    N_DUMP=$((N_DUMP + 1))
    DUMP=$D/ui-$N_DUMP.xml
    sh "uiautomator dump /sdcard/dump.xml" >/dev/null 2>&1 || true
    A exec-out cat /sdcard/dump.xml >"$DUMP" 2>/dev/null || true
}
# nodo del dump: <file> <regex> <centro|attivo|esiste>; regex sul text o sul content-desc, senza maiuscole
nodo() {
    python3 -I -c '
import re, sys
xml = open(sys.argv[1], errors="replace").read()
pat = re.compile(sys.argv[2], re.I | re.S)
for n in re.findall(r"<node [^>]*>", xml):
    t = re.search(r"\btext=\"([^\"]*)\"", n)
    c = re.search(r"content-desc=\"([^\"]*)\"", n)
    if pat.search(t.group(1) if t else "") or pat.search(c.group(1) if c else ""):
        if sys.argv[3] == "esiste":
            print("si"); sys.exit(0)
        if sys.argv[3] == "attivo":
            e = re.search(r"\benabled=\"(\w+)\"", n)
            print(e.group(1) if e else ""); sys.exit(0)
        b = re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", n)
        if b:
            x1, y1, x2, y2 = map(int, b.groups())
            print((x1 + x2) // 2, (y1 + y2) // 2); sys.exit(0)
' "$1" "$2" "$3" 2>/dev/null || true
}
ha_nodo() { [ "$(nodo "$1" "$2" esiste)" = si ]; }
# attende (fino a <secondi>) un nodo che corrisponde a <regex>; lascia il dump in $DUMP
attendi() { # <regex> <secondi>
    local fine_t=$((SECONDS + $2))
    while :; do
        dump
        [ "$(nodo "$DUMP" "$1" esiste)" = si ] && return 0
        [ $SECONDS -ge $fine_t ] && return 1
        sleep 2
    done
}
tocca() { # <regex>: tocca il centro del nodo nel dump corrente
    local c
    c=$(nodo "$DUMP" "$1" centro)
    [ -n "$c" ] || return 1
    sh "input tap $c" >/dev/null
    sleep 1.5
}
schermata() { A exec-out screencap -p >"$D/$1.png" 2>/dev/null || true; }

mon() { python3 -I - "$RUN/monitor.sock" "$1" <<'PY'
import socket,sys,time
s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.settimeout(2)
time.sleep(0.2)
try: s.recv(4096)
except Exception: pass
s.send((sys.argv[2]+"\n").encode()); time.sleep(0.5)
try: print(s.recv(4096).decode(errors="replace"))
except Exception: pass
PY
}

# avvia_vm <immagine> : QEMU con chiavetta USB (bootindex 0) e NVMe vuoto; aspetta boot_completed e sblocca lo schermo
avvia_vm() {
    local img=$1 chiave=() nvme_boot=
    if [ "$img" = SOLO-NVME ]; then # avvio dal solo disco interno (sistema installato): nessuna chiavetta
        nvme_boot=,bootindex=0
    else
        chiave=(-drive "file=$img,if=none,id=chiave,format=raw,cache=unsafe" -device "usb-storage,drive=chiave,bus=xhci.0,id=chiavetta,bootindex=0")
    fi
    ferma
    mkdir -p "$RUN"
    COD=/usr/share/OVMF/OVMF_CODE_4M.fd
    VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
    [ -f "$COD" ] && [ -f "$VARS" ] || fine NO "firmware UEFI (ovmf) non trovato"
    cp "$VARS" "$RUN/vars.fd"
    local cpu=() v a
    v=$(tr -d '[:space:]' </sys/devices/cpu_core/cpus 2>/dev/null || true)
    a=$(tr -d '[:space:]' </sys/devices/cpu_atom/cpus 2>/dev/null || true)
    [ -n "$v" ] && [ -n "$a" ] && cpu=(taskset -c "$v")
    "$ADB" start-server >/dev/null 2>&1 || true
    rm -f "$RUN/seriale.log" "$RUN/qemu.pid"
    "${cpu[@]}" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 4096 \
        -display none -vga std -no-reboot -rtc base=utc \
        -serial "file:$RUN/seriale.log" -monitor "unix:$RUN/monitor.sock,server,nowait" -pidfile "$RUN/qemu.pid" \
        -device virtio-rng-pci \
        -netdev "user,id=rete0,hostfwd=tcp:127.0.0.1:$PORTA-:5555" -device virtio-net-pci,netdev=rete0 \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$COD" -drive "if=pflash,format=raw,unit=1,file=$RUN/vars.fd" \
        -device qemu-xhci,id=xhci \
        "${chiave[@]}" \
        -drive "file=$RUN/interno.raw,if=none,id=interno,format=raw,cache=unsafe" \
        -device "nvme,drive=interno,serial=$SER_NVME,id=nvme-interno$nvme_boot" \
        -device usb-kbd,bus=xhci.0 \
        -daemonize >>"$D/qemu.txt" 2>&1 || fine NO "QEMU non e' partito"
    local t=0 avviata=0
    while [ $t -lt "$ATTESA_AVVIO" ]; do
        mon "system_wakeup" >/dev/null 2>&1 || true
        # niente tasti nei primi 40 s: col menu visibile (timeout 5 s, R-I) il primo tasto ne fermerebbe il conto (LIV-29)
        [ "$t" -lt 40 ] || mon "sendkey shift" >/dev/null 2>&1 || true
        "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
        if [ "$(sh getprop sys.boot_completed)" = 1 ]; then avviata=1; break; fi
        if grep -q 'aosp-live: ERRORE' "$RUN/seriale.log" 2>/dev/null; then
            fine NO "errore dello stadio zero: $(grep -m 1 'aosp-live: ERRORE' "$RUN/seriale.log")"
        fi
        sleep 5
        t=$((t + 6))
    done
    [ $avviata = 1 ] || fine NO "avvio non completato in $ATTESA_AVVIO s (console: $RUN/seriale.log)"
    echo "avviata dopo circa $t s"
    sh "svc power stayon true; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true
    timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
    timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
    timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
    sleep 3
    echo "SELinux: $(sh getenforce)"
    contiene "$(sh getenforce)" Enforcing || problema "SELinux non e' in enforcing"
}
avc_norm() {
    grep -h 'avc: *denied' "$@" 2>/dev/null | sed -E 's/^.*avc: +denied/avc: denied/; s/[0-9]+//g; s/ +/ /g' | sort -u || true
}
raccogli_avc() { # <nome>
    sh "dmesg" >"$D/dmesg-$1.txt"
    sh "logcat -d -b all" >"$D/logcat-$1.txt"
    avc_norm "$D/dmesg-$1.txt" "$D/logcat-$1.txt" >"$D/avc-$1.txt"
    echo "rifiuti avc distinti ($1): $(wc -l <"$D/avc-$1.txt")"
}
vm_spenta() { # <secondi>: attende che QEMU esca da solo
    local i
    for i in $(seq 1 "$1"); do
        [ -f "$RUN/qemu.pid" ] && kill -0 "$(cat "$RUN/qemu.pid")" 2>/dev/null || return 0
        sleep 1
    done
    return 1
}

# --- 1. immagine e dischi ------------------------------------------------------------------------------------------------------
if [ -z "$IMMAGINE" ]; then
    echo "=== immagine live da $PRODOTTI ==="
    bash "$RADICE/live/crea-immagine-live.sh" "$PRODOTTI" "$D/live.img" --console-seriale >"$D/crea-immagine.txt" 2>&1 ||
        fine NO "immagine live non creata ($(tail -n 1 "$D/crea-immagine.txt"))"
else
    echo "=== copia dell'immagine $IMMAGINE ==="
    cp --reflink=auto "$IMMAGINE" "$D/live.img"
fi
COPIA=$D/live.img
rm -rf "$RUN"
mkdir -p "$RUN"
truncate -s 20G "$RUN/interno.raw"

if [ $SENZA_LIVE = 1 ]; then
    # copia con le voci di avvio senza chuwi.live (per il secondo avvio): si prepara ora, prima che la VM tocchi l'immagine
    cp --reflink=auto "$COPIA" "$D/senza-live.img"
    OFF_ESP=$(sfdisk -d "$COPIA" 2>/dev/null | sed -n '/name="esp"/s/.*start= *\([0-9]*\),.*/\1/p')
    [ -n "$OFF_ESP" ] || fine NO "l'immagine non ha la partizione esp"
    export MTOOLS_SKIP_CHECK=1
    VOCI=$(mdir -b -i "$D/senza-live.img@@$((OFF_ESP * 512))" ::/loader/entries 2>/dev/null || true)
    [ -n "$VOCI" ] || fine NO "nessuna voce di avvio nella ESP"
    for v in $VOCI; do
        mcopy -n -i "$D/senza-live.img@@$((OFF_ESP * 512))" "$v" "$D/voce.conf" 2>/dev/null || fine NO "lettura di $v non riuscita"
        sed -E 's/ ?androidboot\.chuwi_live=1//g' "$D/voce.conf" >"$D/voce-nuova.conf"
        mcopy -o -i "$D/senza-live.img@@$((OFF_ESP * 512))" "$D/voce-nuova.conf" "$v" >/dev/null 2>&1 || fine NO "scrittura di $v non riuscita"
    done
    mcopy -n -i "$D/senza-live.img@@$((OFF_ESP * 512))" ::/loader/entries/android.conf "$D/voce-controllo.conf" 2>/dev/null || true
    if grep -q 'androidboot.chuwi_live' "$D/voce-controllo.conf" 2>/dev/null; then fine NO "la voce di avvio senza live contiene ancora androidboot.chuwi_live"; fi
    ok "copia senza chuwi.live preparata"
fi

# --- 2. avvio in live ----------------------------------------------------------------------------------------------------------
echo "=== avvio in live (porta adb $PORTA) ==="
avvia_vm "$COPIA"
sleep 20
raccogli_avc prima
echo "ro.boot.chuwi_live=$(sh getprop ro.boot.chuwi_live)"
[ "$(sh getprop ro.boot.chuwi_live)" = 1 ] || problema "ro.boot.chuwi_live non e' 1 in live"

echo "=== icona in live ==="
contiene "$(sh "pm list packages $PACCHETTO")" "$PACCHETTO" || fine NO "l'app $PACCHETTO non e' installata"
icona=0
# nessuna attesa dell'accensione: l'attivita' e' sempre accesa (il ciclo copre solo la fine dell'avvio del package manager)
for _ in 1 2 3; do
    if contiene "$(sh "cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER")" "$PACCHETTO"; then icona=1; break; fi
    sleep 2
done
[ $icona = 1 ] && ok "l'icona e' fra le attivita' del launcher" || problema "in live l'icona non compare fra le attivita' del launcher"
sh "ls -lZ /system_ext/bin/chuwi-installa /system_ext/bin/chuwi-installa-ponte /system_ext/etc/init/init.installa.rc; ls -dZ /data/chuwi-installa" >"$D/file-installa.txt"
grep -q chuwi_installa_exec "$D/file-installa.txt" || problema "il ponte/motore non ha l'etichetta chuwi_installa_exec ($(head -n 2 "$D/file-installa.txt" | tr '\n' ' '))"
grep -q chuwi_installa_data_file "$D/file-installa.txt" || problema "/data/chuwi-installa senza l'etichetta chuwi_installa_data_file"
chiudi_se_problemi

# --- 3. app: elenco dei dischi ---------------------------------------------------------------------------------------------------
echo "=== app: elenco dei dischi ==="
sh "logcat -c -b all" >/dev/null || true
sh "am start -n $ATTIVITA" | tail -n 2
attendi 'Choose the disk' 90 || { schermata errore-elenco; fine NO "l'elenco dei dischi non compare entro 90 s (vedere $DUMP e il logcat)"; }
schermata elenco
sh "logcat -d -s ChuwiInstalla:I" | sed 's/^/    /'
if [ $MOTORE_VERO = 1 ]; then
    ha_nodo "$DUMP" 'NVMe' || problema "con il motore vero manca il disco NVMe da 20 GiB nell'elenco"
    ha_nodo "$DUMP" 'QEMU USB|HARDDRIVE' && problema "la chiavetta della live compare nell'elenco dei dischi"
    # la chiavetta (sda) non deve comparire nemmeno come riga rossa "troppo piccolo", che mostra solo il nome del disco
    ha_nodo "$DUMP" '^sda:|sda.*(troppo piccolo|too small)' && problema "la chiavetta della live compare come disco troppo piccolo"
    DISCO_PROVA='NVMe'
else
    for m in 'QEMU NVMe Ctrl' 'Memoria eMMC di prova' 'Disco SATA di prova' 'Disco guasto di prova'; do
        ha_nodo "$DUMP" "$m" || problema "nell'elenco manca '$m'"
    done
    ha_nodo "$DUMP" 'disco della live|boot0' && problema "un disco ESCLUSO compare nell'elenco"
    DISCO_PROVA='QEMU NVMe Ctrl'
fi
chiudi_se_problemi
ok "elenco dei dischi mostrato"
ha_nodo "$DUMP" '^AOSP INSTALLER$' && ok "il nome dell'app a schermo e' AOSP INSTALLER" || problema "il nome a schermo non e' AOSP INSTALLER (vedere $DUMP)"
CLUOGO=$(sh "cmd locale get-device-locale")
echo "lingua di sistema in live: $CLUOGO"
case "$CLUOGO" in en*) ok "lingua di sistema inglese: l'app e' in inglese" ;; *) problema "la lingua di sistema in live non e' inglese ($CLUOGO)" ;; esac
# F3: cambio della lingua di sistema con l'app aperta sull'elenco: i testi si ridisegnano, l'elenco resta
cambia_lingua() { # <tag-preferito> <tag-alternativo>: lingua di SISTEMA via cmd locale; verifica con get-device-locale
    local t out
    for t in "$1" "$2"; do
        out=$(sh "cmd locale set-device-locale $t")
        if [ -z "$out" ] || ! contiene "$out" "Error"; then
            sleep 2
            contiene "$(sh "cmd locale get-device-locale")" "${t%%-*}" && return 0
        fi
        echo "set-device-locale $t: $out"
    done
    return 1
}
cambia_lingua it-IT it || fine NO "non riesco a cambiare la lingua di sistema in italiano (cmd locale set-device-locale)"
attendi 'Scegli il disco su cui installare' 60 || { schermata lingua-elenco; fine NO "cambiata la lingua di sistema con l'app aperta, l'elenco non diventa italiano"; }
ha_nodo "$DUMP" '^AOSP INSTALLER$' || problema "in italiano il nome a schermo non e' AOSP INSTALLER"
ha_nodo "$DUMP" "$DISCO_PROVA" || problema "dopo il cambio di lingua l'elenco ha perso il disco $DISCO_PROVA"
schermata lingua-elenco
ok "cambio lingua con l'app aperta: l'elenco e' passato all'italiano senza perdere lo stato"
cambia_lingua en-US en || fine NO "non riesco a rimettere la lingua di sistema in inglese"
attendi 'Choose the disk' 60 || fine NO "rimessa la lingua inglese l'elenco non torna inglese"
dump

# --- 4. strada dell'errore (solo stub) ------------------------------------------------------------------------------------------
if [ $MOTORE_VERO = 0 ]; then
    echo "=== strada dell'errore (disco guasto di prova) ==="
    tocca 'Disco guasto di prova' || fine NO "non riesco a toccare il disco guasto"
    attendi 'will be erased' 20 || fine NO "nessun avviso 'will be erased' dopo la scelta del disco"
    ha_nodo "$DUMP" 'Disco guasto di prova will be erased' || problema "l'avviso non nomina il disco scelto"
    schermata avviso
    tocca '^Continue$' || fine NO "non riesco a toccare Continue"
    attendi 'Erase and install' 20 || fine NO "il dialogo di seconda conferma non compare"
    schermata conferma
    [ "$(nodo "$DUMP" '^Erase and install$' attivo)" = false ] && ok "Erase and install e' spento prima di 'I understand'" || problema "Erase and install e' attivo prima di aver spuntato 'I understand'"
    tocca '^I understand$' || fine NO "non riesco a toccare I understand"
    dump
    [ "$(nodo "$DUMP" '^Erase and install$' attivo)" = true ] && ok "Erase and install si accende dopo 'I understand'" || problema "Erase and install resta spento dopo 'I understand'"
    tocca '^Erase and install$' || fine NO "non riesco a toccare Erase and install"
    attendi 'Installation failed' 90 || { schermata errore-atteso; fine NO "l'installazione guasta non mostra 'Installation failed'"; }
    schermata errore
    ha_nodo "$DUMP" 'errore di scrittura sul disco di prova' && ok "il motivo dell'errore e' a schermo" || problema "il motivo dell'errore non e' a schermo"
    tocca 'Back to the disk list' || fine NO "non riesco a tornare all'elenco"
    attendi 'Choose the disk' 90 || fine NO "dopo l'errore l'elenco dei dischi non ricompare"
    chiudi_se_problemi
fi

# --- 5. strada buona -------------------------------------------------------------------------------------------------------------
echo "=== installazione sul disco di prova ($DISCO_PROVA) ==="
tocca "$DISCO_PROVA" || fine NO "non riesco a toccare il disco $DISCO_PROVA"
attendi 'will be erased' 20 || fine NO "nessun avviso 'will be erased'"
tocca '^Continue$' || fine NO "non riesco a toccare Continue"
attendi 'Erase and install' 20 || fine NO "il dialogo di seconda conferma non compare"
tocca '^I understand$' || fine NO "non riesco a toccare I understand"
dump
tocca '^Erase and install$' || fine NO "non riesco a toccare Erase and install"
# durante il lavoro: schermata di avanzamento e dominio del motore
vista_avanzamento=0
dominio=
for _ in $(seq 1 12); do # il dominio si vede subito, prima che l'installazione finisca
    ps_out=$(sh "ps -AZ")
    dominio=$(awk '/chuwi-installa/ && !fatto { print $1; fatto = 1 }' <<<"$ps_out")
    [ -n "$dominio" ] && break
    sleep 0.5
done
t0=$SECONDS
while [ $((SECONDS - t0)) -lt $((MOTORE_VERO == 1 ? 1500 : 120)) ]; do
    dump
    if [ "$(nodo "$DUMP" 'Installation complete' esiste)" = si ]; then break; fi
    if [ "$(nodo "$DUMP" 'Installation failed' esiste)" = si ]; then
        schermata errore-inatteso
        fine NO "l'installazione e' fallita: $(grep -o -m 1 'text="Nothing more[^"]*"' "$DUMP")"
    fi
    if [ "$(nodo "$DUMP" 'Installing' esiste)" = si ]; then
        [ $vista_avanzamento = 0 ] && schermata avanzamento
        vista_avanzamento=1
        ha_nodo "$DUMP" '^[0-9]+ %$' || problema "schermata di avanzamento senza la percentuale"
        if [ -z "$dominio" ]; then
            ps_out=$(sh "ps -AZ")
            dominio=$(awk '/chuwi-installa/ && !fatto { print $1; fatto = 1 }' <<<"$ps_out")
        fi
    fi
done
[ "$(nodo "$DUMP" 'Installation complete' esiste)" = si ] || fine NO "installazione non completata nel tempo previsto"
schermata completata
sh "logcat -d -s ChuwiInstalla:I" >"$D/logcat-app.txt"
# i dump di uiautomator in QEMU sono lenti (alcuni secondi): l'avanzamento si prova anche dalle righe dell'app (la barra mostra quei valori)
if [ $vista_avanzamento = 1 ] || grep -qE 'AVANZAMENTO [a-z-]+ ([1-9]|[1-9][0-9])$' "$D/logcat-app.txt"; then
    ok "avanzamento intermedio visto dall'app (schermata: $vista_avanzamento)"
else
    problema "nessun avanzamento intermedio visto dall'app"
fi
echo "dominio del motore durante il lavoro: ${dominio:-<non visto>}"
[ "$dominio" = "u:r:chuwi_installa:s0" ] && ok "il motore gira nel dominio u:r:chuwi_installa:s0" || problema "il motore non gira nel dominio chuwi_installa (visto: ${dominio:-niente})"
ha_nodo "$DUMP" 'Installation complete: remove the USB stick and restart' || problema "il testo di fine non e' 'Installation complete: remove the USB stick and restart'"
ha_nodo "$DUMP" '^Restart$' || problema "manca il pulsante Restart"
sh "logcat -d -s ChuwiInstalla:I" >"$D/logcat-app.txt"
grep -q 'ESITO SI' "$D/logcat-app.txt" || problema "nessuna riga 'ESITO SI' dell'app nel logcat"
sh "head -n 3 /data/chuwi-installa/installa.txt; tail -n 3 /data/chuwi-installa/installa.txt" | sed 's/^/    /'
chiudi_se_problemi

# --- 6. lingua con l'app a fine installazione (stato conservato), riapertura e Riavvia ---------------------------------------------
echo "=== lingua di sistema a installazione finita, riapertura e riavvio ==="
cambia_lingua it-IT it || fine NO "non riesco a cambiare la lingua di sistema in italiano (cmd locale set-device-locale)"
if attendi 'Installazione completata: togli la chiavetta e riavvia' 60; then
    ok "cambio lingua con l'app aperta a fine installazione: testo italiano, esito conservato"
    schermata italiano
else
    problema "cambiata la lingua con l'app a fine installazione i testi non diventano italiani"
fi
sh "am force-stop $PACCHETTO" >/dev/null
sh "am start -n $ATTIVITA" >/dev/null
if attendi 'Installazione completata: togli la chiavetta e riavvia' 40; then
    ok "dopo force-stop l'app riprende l'esito e, con il sistema in italiano, parla italiano (values-it)"
    tocca '^Riavvia$' || fine NO "non riesco a toccare Riavvia"
else
    problema "riaperta l'app non mostra 'Installazione completata...' in italiano"
    dump
    tocca '^(Restart|Riavvia)$' || problema "non trovo il pulsante di riavvio"
fi
raccogli_avc dopo
if vm_spenta 90; then ok "il pulsante Riavvia ha riavviato (QEMU -no-reboot si e' fermato)"; else problema "dopo Riavvia la VM non si e' fermata"; ferma; fi

# --- 7. rifiuti SELinux e disco -------------------------------------------------------------------------------------------------
echo "=== SELinux e disco ==="
comm -13 "$D/avc-prima.txt" "$D/avc-dopo.txt" >"$D/avc-nuovi.txt" || true
grep -iE 'chuwi_installa|chuwi-installa|installa' "$D/avc-nuovi.txt" >"$D/avc-nuovi-installa.txt" || true
echo "rifiuti nuovi in totale: $(wc -l <"$D/avc-nuovi.txt"); legati all'installazione: $(wc -l <"$D/avc-nuovi-installa.txt")"
if [ -s "$D/avc-nuovi-installa.txt" ]; then
    problema "$(wc -l <"$D/avc-nuovi-installa.txt") rifiuti SELinux nuovi legati all'installazione (avc-nuovi-installa.txt)"
    head -n 8 "$D/avc-nuovi-installa.txt" | sed 's/^/    /'
fi
if [ -s "$D/avc-nuovi.txt" ]; then
    echo "(informativo) rifiuti nuovi non legati all'installazione:"
    head -n 6 "$D/avc-nuovi.txt" | sed 's/^/    /'
fi
if [ $MOTORE_VERO = 0 ]; then
    if [ "$(stat -c %b "$RUN/interno.raw")" = 0 ] && head -c 4194304 "$RUN/interno.raw" | cmp -s - <(head -c 4194304 /dev/zero); then
        ok "con lo stub il disco NVMe e' rimasto vuoto"
    else
        problema "con lo stub il disco NVMe e' stato scritto"
    fi
else
    sfdisk -d "$RUN/interno.raw" >"$D/gpt-interno.txt" 2>&1 || true
    grep -q 'label: gpt' "$D/gpt-interno.txt" && ok "il disco NVMe ha una tabella GPT" || problema "il disco NVMe non ha una tabella GPT dopo l'installazione"
fi
chiudi_se_problemi

# --- 8. manifesto: attivita' accesa e nessun ricevitore di boot --------------------------------------------------------------------
echo "=== manifesto: attivita' accesa, nessun ricevitore BOOT_COMPLETED ==="
AAPT2=$LAVORO/aosp/out/host/linux-x86/bin/aapt2
APK=$PRODOTTI/system_ext/app/InstallaLive/InstallaLive.apk
if [ -x "$AAPT2" ] && [ -f "$APK" ]; then
    "$AAPT2" dump xmltree --file AndroidManifest.xml "$APK" >"$D/manifesto.txt" 2>&1 || problema "aapt2 non legge il manifesto di $APK"
    grep -q 'name(0x01010003)=".InstallaActivity"' "$D/manifesto.txt" || problema "attivita' InstallaActivity assente dal manifesto"
    if grep -q 'enabled(0x0101000e)=false' "$D/manifesto.txt"; then
        problema "nel manifesto c'e' un componente android:enabled=false (l'icona deve essere sempre accesa)"
    else
        ok "InstallaActivity e' accesa nel manifesto (nessun android:enabled=false)"
    fi
    if grep -qE 'E: receiver|BOOT_COMPLETED' "$D/manifesto.txt"; then
        problema "il manifesto ha ancora un ricevitore o BOOT_COMPLETED"
    else
        ok "nessun ricevitore e nessun BOOT_COMPLETED nel manifesto"
    fi
else
    problema "impossibile controllare il manifesto (aapt2 o $APK mancanti)"
fi
# fuori dalla live l'icona c'e' e l'app apre solo l'avviso (nessun elenco di dischi, nessun pulsante per installare)
avviso_non_live() { # <contesto>
    contiene "$(sh "cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER")" "$PACCHETTO" \
        && ok "$1: l'icona dell'installer c'e'" || problema "$1: l'icona dell'installer non compare fra le attivita' del launcher"
    sh "am start -n $ATTIVITA" >/dev/null
    if attendi 'Installation is done from' 60; then
        ok "$1: l'app mostra l'avviso 'si fa dalla live'"
    else
        problema "$1: l'app non mostra l'avviso 'si fa dalla live' (vedere $DUMP)"
    fi
    ha_nodo "$DUMP" 'Choose the disk|Erase and install|Continue' && problema "$1: l'app fuori dalla live mostra comandi di installazione"
    return 0
}
if [ $SENZA_LIVE = 1 ]; then
    echo "=== avvio senza chuwi.live ==="
    truncate -s 20G "$RUN/interno.raw"
    avvia_vm "$D/senza-live.img"
    echo "ro.boot.chuwi_live='$(sh getprop ro.boot.chuwi_live)'"
    [ -z "$(sh getprop ro.boot.chuwi_live)" ] || problema "senza chuwi.live la proprieta' ro.boot.chuwi_live c'e' ancora"
    contiene "$(sh "pm list packages $PACCHETTO")" "$PACCHETTO" && ok "il pacchetto e' installato anche nel sistema senza live" || problema "senza live il pacchetto non e' installato"
    avviso_non_live "senza chuwi.live"
    # il ponte rifiuta di installare fuori dalla live (cintura e bretelle): proprieta' scritta a mano come l'app
    sh "setprop sys.chuwi.installa.disco nvme0n1; setprop sys.chuwi.installa.installa 1" >/dev/null
    sleep 5
    sh "cat /data/chuwi-installa/installa.txt 2>&1" >"$D/ponte-senza-live.txt"
    if grep -q 'ESITO: NO' "$D/ponte-senza-live.txt" || ! [ -s "$D/ponte-senza-live.txt" ] || grep -q 'No such file' "$D/ponte-senza-live.txt"; then
        ok "senza live il ponte non avvia l'installazione ($(head -c 120 "$D/ponte-senza-live.txt" | tr '\n' ' '))"
    else
        problema "senza live il ponte ha lasciato partire qualcosa: $(head -c 200 "$D/ponte-senza-live.txt" | tr '\n' ' ')"
    fi
    ferma
fi
# --- 9. (motore vero) avvio dal SOLO disco NVMe installato ----------------------------------------------------------------------
if [ $MOTORE_VERO = 1 ]; then
    echo "=== avvio dal solo NVMe installato ==="
    avvia_vm SOLO-NVME
    cmd=$(sh "cat /proc/cmdline")
    echo "cmdline: $cmd"
    case "$cmd" in *chuwi.live=* | *androidboot.chuwi_live* | *chuwi.installa=*) problema "la riga di comando dell'installato ha ancora parametri di live" ;; *) ok "riga di comando dell'installato senza parametri di live" ;; esac
    case "$cmd" in *androidboot.chuwi_installato=1*) ok "riga di comando dell'installato con androidboot.chuwi_installato=1" ;; *) problema "la riga di comando dell'installato non ha androidboot.chuwi_installato=1 (F4)" ;; esac
    [ "$(sh getprop ro.boot.chuwi_installato)" = 1 ] && ok "ro.boot.chuwi_installato=1" || problema "ro.boot.chuwi_installato non e' 1 nel sistema installato"
    [ -z "$(sh getprop ro.boot.chuwi_live)" ] && ok "ro.boot.chuwi_live assente nel sistema installato" || problema "ro.boot.chuwi_live presente nel sistema installato"
    sleep 30
    raccogli_avc installato
    # F4: l'installer non esiste per l'utente: init ha montato una cartella vuota sopra /system_ext/app/InstallaLive prima che
    # PackageManager scansionasse le app (niente eventi di Android)
    sh "pm list packages" >"$D/pacchetti-installato.txt"
    [ -s "$D/pacchetti-installato.txt" ] || problema "pm list packages non ha dato nulla nel sistema installato"
    if contiene "$(<"$D/pacchetti-installato.txt")" "$PACCHETTO"; then problema "nel sistema installato pm list packages mostra $PACCHETTO"; else ok "nel sistema installato $PACCHETTO e' assente da pm list packages"; fi
    if contiene "$(sh "cmd package query-activities --brief -a android.intent.action.MAIN -c android.intent.category.LAUNCHER")" "$PACCHETTO"; then
        problema "nel sistema installato c'e' ancora un'attivita' LAUNCHER di $PACCHETTO"
    else
        ok "nel sistema installato nessuna attivita' LAUNCHER dell'installer"
    fi
    if contiene "$(sh "am start -n $ATTIVITA")" "Error"; then ok "nel sistema installato am start dell'installer fallisce"; else problema "nel sistema installato am start dell'installer non e' fallito"; fi
    sh "grep InstallaLive /proc/mounts; ls -lZ /system_ext/app/InstallaLive" >"$D/mount-vuota.txt"
    cat "$D/mount-vuota.txt" | sed 's/^/    /'
    contiene "$(<"$D/mount-vuota.txt")" "InstallaLive.apk" && problema "sopra /system_ext/app/InstallaLive si vede ancora l'APK"
    contiene "$(<"$D/mount-vuota.txt")" "/system_ext/app/InstallaLive" || problema "init non ha montato la cartella vuota sopra /system_ext/app/InstallaLive"
    # il ponte rifiuta fuori dalla live: proprieta' scritta a mano come farebbe l'app; non deve nascere nulla
    sh "setprop sys.chuwi.installa.disco nvme0n1; setprop sys.chuwi.installa.installa 1" >/dev/null
    sleep 5
    sh "cat /data/chuwi-installa/installa.txt 2>&1" >"$D/ponte-installato.txt"
    if ! [ -s "$D/ponte-installato.txt" ] || grep -q 'ESITO: NO\|No such file' "$D/ponte-installato.txt"; then
        ok "sistema installato: una richiesta di installazione non produce nulla ($(head -c 100 "$D/ponte-installato.txt" | tr '\n' ' '))"
    else
        problema "sistema installato: la richiesta di installazione ha lasciato partire qualcosa: $(head -c 200 "$D/ponte-installato.txt" | tr '\n' ' ')"
    fi
    dati=$(sh "grep ' /data ' /proc/mounts")
    echo "/data: $dati"
    if contiene "$dati" " /data ext4 " && { contiene "$dati" "by-name/userdata" || contiene "$dati" "/dev/block/nvme0n1p" || contiene "$dati" "/dev/block/dm-"; }; then
        ok "/data e' ext4 sulla partizione userdata del disco"
    else
        problema "/data non sta sulla partizione userdata: $dati"
    fi
    sh "ls -l /dev/block/by-name/userdata" | sed 's/^/    /'
    sh "ps -AZ" >"$D/ps-installato.txt"
    grep -qE 'chuwi-installa' "$D/ps-installato.txt" && problema "nel sistema installato gira un processo dell'installer"
    avc_norm "$D/dmesg-installato.txt" "$D/logcat-installato.txt" >"$D/avc-installato-norm.txt"
    if grep -qiE 'chuwi_installa|chuwi-installa|installa|mounton|chuwi-installa-vuota' "$D/avc-installato-norm.txt"; then
        problema "rifiuti avc legati all'installer o ai mount nel sistema installato (avc-installato-norm.txt)"
        grep -iE 'chuwi_installa|chuwi-installa|installa|mounton' "$D/avc-installato-norm.txt" | head -n 8 | sed 's/^/    /'
    else
        ok "nessun avc legato all'installer o ai mount nel sistema installato"
    fi
    if [ -s "$D/avc-installato-norm.txt" ]; then echo "(informativo) avc distinti nel sistema installato: $(wc -l <"$D/avc-installato-norm.txt")"; head -n 6 "$D/avc-installato-norm.txt" | sed 's/^/    /'; fi
    ferma
fi
chiudi_se_problemi
fine SI
