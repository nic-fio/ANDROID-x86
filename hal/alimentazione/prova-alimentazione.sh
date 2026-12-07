#!/usr/bin/env bash
# Prova ripetibile del passo 3.5 (alimentatore, batteria, tasti fisici di accensione e volume) in QEMU. Da
# lanciare sul server come nicfio, senza root. Ultima riga: "ALIMENTAZIONE: SI" oppure
# "ALIMENTAZIONE: NO (<motivo>)". Porta adb dell'host: 5601 (QEMU_PORTA_ADB). Mai spegne QEMU altrui:
# ferma solo quella della propria porta.
#
# Metodo: una sola VM (QEMU normale, prodotti nostri, SELinux enforcing, nessuna batteria: QEMU non ne ha).
#   A. Senza batteria ne' alimentatore (il caso dei PC fissi e della VM): dumpsys battery dice "present:
#      false", il sistema si comporta da dispositivo alimentato (dumpsys power mIsPowered=true: il framework
#      considera alimentato un dispositivo con stato della batteria sconosciuto), il servizio health gira,
#      nessun errore di health/BatteryService (a parte il noto messaggio di AOSP sul file "gcdd") e il
#      sistema resta in piedi.
#   B. Con la batteria e l'alimentatore finti del kernel (modulo test_power, kernel/android.config sezione
#      22; i suoi parametri in /sys/module/test_power/parameters/ lo cambiano a piacere e il kernel manda gli
#      uevent come un alimentatore vero): si ferma il servizio health, si carica il modulo a sistema acceso e si
#      fa ripartire il servizio (batteria e alimentatori gia' presenti all'avvio del servizio, come sul tablet:
#      l'HAL di AOSP li cerca una volta sola, quelli che compaiono dopo si vedono solo con un nuovo avvio del
#      servizio, caso aperto per USB-C/UCSI tardivo, da verificare sul tablet), poi si scollega e ricollega
#      l'alimentatore, si cambiano stato di carica e percentuale, si toglie la batteria; ogni cambiamento
#      deve comparire in dumpsys battery (e in dumpsys power per "alimentato") entro 10 s, e i valori di
#      Android devono coincidere con quelli di /sys/class/power_supply. Alla fine si scarica il modulo
#      (batteria e alimentatore spariscono: di nuovo "alimentato, senza batteria", senza errori).
#   D. Batteria senza alimentatore (tablet come il Chuwi Hi10 Max: il kernel espone solo la batteria, Android non
#      vedrebbe mai il fulmine): dentro B, con test_power, si nascondono test_ac e test_usb (tmpfs montato sulle
#      loro cartelle di sysfs: niente "type", quindi non sono alimentatori) e si riavvia il servizio health.
#      Il nostro servizio (android.hardware.health-service.chuwi, hal/alimentazione/servizio) deve dare "AC
#      powered: true" con battery_status=charging (e con full subito dopo charging), "false" con discharging,
#      not-charging e con full dopo discharging, e scrivere vendor.chuwi.health.alimentatore (dedotto / nessuno).
#      Poi si ripristinano gli alimentatori: la correzione non deve scattare piu' (proprieta' "vero", AC false
#      con alimentatore scollegato anche se la batteria e' in carica).
#   C. Tasti. Dal monitor di QEMU (sendkey) i tasti passano dal vero percorso del kernel (tastiera PS/2:
#      KEY_POWER, KEY_VOLUMEUP, KEY_VOLUMEDOWN); in piu' con il comando uinput di Android si creano
#      dispositivi con i nomi di quelli del Chuwi e dei PC tipici ("Power Button", "Intel HID events",
#      "gpio-keys": soc_button_array, intel-hid, ACPI). Si controlla che arrivino ad Android come
#      KEYCODE_POWER / KEYCODE_VOLUME_UP / KEYCODE_VOLUME_DOWN (EventHub li vede con Generic.kl; il servizio
#      dei volumi riceve alza/abbassa), che la pressione breve del tasto di accensione spenga lo schermo e
#      una seconda lo riaccenda, e che la pressione lunga apra il menu di spegnimento (overlay
#      config_longPressOnPowerBehavior = 1, device/overlay-sistema).
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_ALIMENTAZIONE_LOG:-$LAVORO/log}
NOME=prova-alimentazione
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/aosp/out/target/product/chuwiandroid_x86_64
PORTA=${QEMU_PORTA_ADB:-5601}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)
MON_SOCK=$LOG/avvio-qemu-$PORTA.run/monitor.sock
ATTESA_MAX=10 # secondi entro i quali un cambiamento dell'alimentatore deve vedersi ("pochi secondi")

usage() {
    cat <<'EOS'
uso: prova-alimentazione.sh [--prodotti <cartella>]
     prova-alimentazione.sh --stato
     prova-alimentazione.sh --help

Prova del passo 3.5 in QEMU: senza batteria il sistema e' un dispositivo alimentato; con la batteria e
l'alimentatore finti del kernel (test_power) ogni collegamento/scollegamento e cambio di carica compare in
dumpsys battery entro 10 s e coincide con sysfs; i tasti di accensione e volume (kernel PS/2 e dispositivi
uinput con i nomi di soc_button_array, intel-hid e ACPI) arrivano ad Android; pressione breve = schermo,
lunga = menu di spegnimento. Vedere l'intestazione dello script.
  --prodotti DIR   prodotti della build, in sola lettura, da avviare in QEMU
                   (predefinito: aosp/out/target/product/chuwiandroid_x86_64)
Porta adb della VM: 5601 (QEMU_PORTA_ADB). Registri: /media/CHUWI-ANDROID/log/prova-alimentazione-<data>/.
Stato: log/prova-alimentazione.stato. Ultima riga: ALIMENTAZIONE: SI | ALIMENTAZIONE: NO (<motivo>).
EOS
}

stato() { printf '%s\n' "$1" >"$STATO"; }
finale() { # $1 = SI | NO (motivo)
    echo "ALIMENTAZIONE: $1"
    case $1 in SI) stato "FINITO OK" ;; *) stato "FALLITO: ${1#NO }" ;; esac
}

PRODOTTI=$PRODOTTI_PREDEFINITI
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) cat "$STATO" 2>/dev/null || echo "mai eseguita"; exit 0 ;;
        --prodotti) [ $# -ge 2 ] || { echo "prova-alimentazione.sh: manca il valore di --prodotti" >&2; exit 2; }; PRODOTTI=$2; shift 2 ;;
        *) echo "prova-alimentazione.sh: argomento sconosciuto: $1 (vedere --help)" >&2; exit 2 ;;
    esac
done

[ -n "$ADB" ] || { echo "ALIMENTAZIONE: NO (adb non trovato)"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "ALIMENTAZIONE: NO (manca python3 sul server)"; exit 1; }
mkdir -p "$LOG"
D=$LOG/$NOME-$(date +%F-%H%M%S)
mkdir -p "$D"
stato "IN CORSO"

PRIMA_ACCESA=0
pulizia() {
    set +e
    if [ "$PRIMA_ACCESA" = 1 ]; then
        QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" --ferma >>"$D/spegnimento.txt" 2>&1
    fi
}
trap pulizia EXIT

SERIALE=127.0.0.1:$PORTA
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
# sempre riuscita: il codice d'uscita del comando remoto non interessa (set -e / pipefail)
sh() { A shell "$@" 2>&1 | tr -d '\r' || true; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
NOTE=()
nota() { NOTE+=("$1"); echo "NOTA: $1"; }

# Dialogo col monitor di QEMU (HMP): mon "<comando>"
mon() {
    [ -S "$MON_SOCK" ] || return 1
    timeout 20 python3 -I -c '
import socket, sys
s = socket.socket(socket.AF_UNIX)
s.settimeout(3)
s.connect(sys.argv[1])
def leggi():
    out = b""
    try:
        while True:
            d = s.recv(65536)
            if not d:
                break
            out += d
            if b"(qemu)" in out[-32:]:
                break
    except socket.timeout:
        pass
    return out
leggi()
s.sendall(sys.argv[2].encode() + b"\n")
sys.stdout.write(leggi().decode("utf-8", "replace"))
' "$MON_SOCK" "$1" | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | tr -d '\r'
}

# ---- Strumenti di lettura ----------------------------------------------------------------------
campo() { # <testo di dumpsys battery> <nome del campo>  ->  valore
    printf '%s\n' "$1" | awk -F': *' -v k="$2" '{ s=$1; gsub(/^ +/, "", s) } s == k { print $2; exit }'
}
batt() { sh "dumpsys battery"; }
alimentato() { sh "dumpsys power" | sed -n 's/^ *mIsPowered=\([a-z]*\).*/\1/p' | head -n 1; }
LAT=0
attendi_campo() { # <campo> <valore atteso> [secondi]: aspetta che dumpsys battery lo mostri; LAT = secondi impiegati
    local t0=$SECONDS max=${3:-$ATTESA_MAX} v
    LAT=0
    while :; do
        v=$(campo "$(batt)" "$1")
        if [ "$v" = "$2" ]; then LAT=$((SECONDS - t0)); return 0; fi
        [ $((SECONDS - t0)) -ge "$max" ] && { LAT=$((SECONDS - t0)); return 1; }
        sleep 1
    done
}
attendi_alimentato() { # <true|false> [secondi]: aspetta dumpsys power mIsPowered
    local t0=$SECONDS max=${2:-$ATTESA_MAX}
    LAT=0
    while :; do
        [ "$(alimentato)" = "$1" ] && { LAT=$((SECONDS - t0)); return 0; }
        [ $((SECONDS - t0)) -ge "$max" ] && { LAT=$((SECONDS - t0)); return 1; }
        sleep 1
    done
}
# test_power: param <nome> <valore>. Valori: ac_online e usb_online on|off; battery_present true|false;
# battery_status charging|discharging|not-charging|full; battery_capacity 0-100 (le parole sono quelle del
# modulo, drivers/power/supply/test_power.c: un "1" o "0" al posto di on/off viene rifiutato e non cambia nulla)
param() { sh "echo $2 > /sys/module/test_power/parameters/$1"; }
cambia() { # <campo di dumpsys battery> <valore> <parametro test_power> <valore> <descrizione>: imposta e verifica entro ATTESA_MAX
    param "$3" "$4" >>"$D/test_power.txt"
    if grep -q "Invalid argument\|write error\|Permission" "$D/test_power.txt"; then
        problema "$5: test_power ha rifiutato $3=$4 ($(tail -n 1 "$D/test_power.txt"))"
    fi
    if attendi_campo "$1" "$2"; then
        echo "  $5: dumpsys battery \"$1: $2\" dopo $LAT s"
    else
        problema "$5: dopo $ATTESA_MAX s dumpsys battery mostra \"$1: $(campo "$(batt)" "$1")\" invece di \"$2\""
    fi
}

# Tasti con un dispositivo uinput di nome dato: tasto <nome> <KEY_...> <ms di pressione>
tasto() {
    local nome=$1 tasto=$2 ms=$3
    A shell "uinput -" >>"$D/uinput.txt" 2>&1 <<EOJ || true
{"id":1,"command":"register","name":"$nome","vid":0,"pid":0,"bus":"i2c","configuration":[{"type":"UI_SET_EVBIT","data":["EV_KEY"]},{"type":"UI_SET_KEYBIT","data":["KEY_POWER","KEY_VOLUMEUP","KEY_VOLUMEDOWN"]}]}
{"id":1,"command":"delay","duration":1000}
{"id":1,"command":"inject","events":["EV_KEY","$tasto",1,"EV_SYN","SYN_REPORT",0]}
{"id":1,"command":"delay","duration":$ms}
{"id":1,"command":"inject","events":["EV_KEY","$tasto",0,"EV_SYN","SYN_REPORT",0]}
{"id":1,"command":"delay","duration":700}
EOJ
    sh "logcat -d -b all" | grep 'EventHub: New device' >>"$D/eventhub-raw.txt" || true
}
sveglio() { sh "dumpsys power" | sed -n 's/^ *mWakefulness=\([A-Za-z]*\).*/\1/p' | head -n 1; }
attendi_sveglio() { # <Awake|Asleep> [secondi]
    local t0=$SECONDS max=${2:-8}
    while :; do
        [ "$(sveglio)" = "$1" ] && return 0
        [ $((SECONDS - t0)) -ge "$max" ] && return 1
        sleep 1
    done
}
accendi_schermo() { sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null || true; attendi_sveglio Awake 8 || true; }

# ---- VM ---------------------------------------------------------------------------------------
echo "== 0. VM (nessuna batteria: QEMU non ne ha)"
PRIMA_ACCESA=1
QEMU_PORTA_ADB=$PORTA "$AVVIO_QEMU" "$PRODOTTI" 600 >"$D/avvio-qemu.txt" 2>&1 || true
if ! tail -n 1 "$D/avvio-qemu.txt" | grep -q '^AVVIO: SI'; then
    finale "NO (la VM non si avvia: $(tail -n 1 "$D/avvio-qemu.txt"))"
    exit 1
fi
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
if [ "$(sh getprop sys.boot_completed)" != 1 ]; then
    finale "NO (la VM non risponde su adb $SERIALE o non ha finito l'avvio)"
    exit 1
fi
timeout 40 "$ADB" -s "$SERIALE" root >/dev/null 2>&1 || true
timeout 40 "$ADB" connect "$SERIALE" >/dev/null 2>&1 || true
timeout 40 "$ADB" -s "$SERIALE" wait-for-device >/dev/null 2>&1 || true
sleep 2
sh getenforce | grep -q Enforcing || problema "SELinux non e' in enforcing"
accendi_schermo
SS0=$(sh "pidof system_server" | tr -d ' ')
HEALTH0=$(sh "getprop init.svc.vendor.health-default")
echo "SELinux: $(sh getenforce); system_server pid $SS0; servizio health: $HEALTH0"

echo "== A. Senza batteria ne' alimentatore"
sh "ls /sys/class/power_supply" >"$D/power_supply-0.txt"
echo "/sys/class/power_supply: $(tr '\n' ' ' <"$D/power_supply-0.txt")"
batt >"$D/battery-A.txt"
[ "$(campo "$(cat "$D/battery-A.txt")" present)" = false ] || nota "la VM ha gia' una batteria o un alimentatore in /sys/class/power_supply ($(tr '\n' ' ' <"$D/power_supply-0.txt")): il caso senza batteria non e' provato davvero"
if [ "$(campo "$(cat "$D/battery-A.txt")" present)" = false ]; then
    echo "dumpsys battery: present false, alimentato (mIsPowered): $(alimentato)"
    [ "$(alimentato)" = true ] || problema "senza batteria il sistema non si considera alimentato (dumpsys power mIsPowered=$(alimentato))"
    [ "$(campo "$(cat "$D/battery-A.txt")" level)" -ge 0 ] 2>/dev/null || problema "senza batteria dumpsys battery non da' un livello valido"
fi
[ "$HEALTH0" = running ] || problema "il servizio health non gira (init.svc.vendor.health-default=$HEALTH0)"
sh "logcat -d -b all" >"$D/logcat-A.txt" || true
# esclusi: il noto messaggio di AOSP sul file "gcdd" (percorso di Google, assente su ogni altro hardware) e
# "Power.Stats.HAL" (statistiche per binario, HAL non presente: non riguarda la batteria)
grep -E ' E (healthd|health|android\.hardware\.health[^ ]*|BatteryService|BatteryStatsService|BatteryController)' "$D/logcat-A.txt" | grep -v -e 'gcdd' -e 'Power.Stats.HAL' >"$D/errori-A.txt" || true
if [ -s "$D/errori-A.txt" ]; then
    problema "errori di health o BatteryService senza batteria ($(wc -l <"$D/errori-A.txt")): vedere errori-A.txt"
    head -n 3 "$D/errori-A.txt"
fi

echo "== B. Batteria e alimentatore finti del kernel (test_power)"
sh "ls /vendor/lib/modules/test_power.ko" >"$D/modulo.txt"
if ! grep -q '/vendor/lib/modules/test_power.ko$' "$D/modulo.txt"; then
    problema "manca /vendor/lib/modules/test_power.ko (kernel/android.config sezione 22, poi kernel e prepara-per-aosp.sh)"
else
    # Il servizio health si ferma PRIMA di caricare il modulo e riparte dopo: cosi' si prova lo scenario reale (batteria e
    # alimentatori gia' presenti quando il servizio parte, come i moduli ac/battery nel coldboot del tablet). Con il
    # servizio acceso, l'uevent lo sveglia mentre ueventd non ha ancora applicato l'etichetta sysfs_batteryinfo e il
    # servizio prende rifiuti SELinux su "type" (gara innocua ma rumorosa); in piu' l'HAL di AOSP cerca batteria e
    # alimentatori una volta sola all'avvio, quindi a sistema acceso non li vedrebbe comunque.
    sh "stop vendor.health-default" >>"$D/health-riavvio.txt"
    sleep 1
    sh "insmod /vendor/lib/modules/test_power.ko" >"$D/insmod.txt"
    sleep 2
    sh "ls /sys/class/power_supply" >"$D/power_supply-1.txt"
    echo "/sys/class/power_supply: $(tr '\n' ' ' <"$D/power_supply-1.txt")"
    for n in test_ac test_battery test_usb; do
        grep -q "^$n\$" "$D/power_supply-1.txt" || problema "dopo insmod manca /sys/class/power_supply/$n ($(cat "$D/insmod.txt"))"
    done
    # il servizio riparte con batteria e alimentatori gia' in sysfs (e gia' etichettati: nessuna gara con ueventd)
    sh "start vendor.health-default" >>"$D/health-riavvio.txt"
    if attendi_campo present true; then
        echo "  batteria vista dal servizio ripartito, in dumpsys battery dopo $LAT s"
    else
        # rete di sicurezza informativa: non dovrebbe succedere
        nota "il servizio health ripartito non vede la batteria di test_power (dopo $ATTESA_MAX s present=$(campo "$(batt)" present)): si riavvia ancora il servizio e si prosegue"
        sh "stop vendor.health-default; sleep 1; start vendor.health-default" >>"$D/health-riavvio.txt"
        attendi_campo present true 20 || problema "nemmeno dopo il riavvio del servizio health dumpsys battery vede la batteria di test_power"
    fi
    # i valori iniziali di test_power: capacita' 50, alimentatore e USB collegati
    cambia "AC powered" true ac_online on "alimentatore collegato"
    cambia "USB powered" true usb_online on "USB collegato"
    # scollegato: niente piu' alimentazione
    param battery_status discharging >>"$D/test_power.txt"
    cambia "AC powered" false ac_online off "alimentatore scollegato"
    cambia "USB powered" false usb_online off "USB scollegato"
    if attendi_alimentato false; then
        echo "  dumpsys power mIsPowered=false dopo $LAT s"
    else
        problema "scollegato l'alimentatore dumpsys power mIsPowered resta $(alimentato)"
    fi
    sh "cat /sys/class/power_supply/test_battery/status /sys/class/power_supply/test_ac/online" >"$D/sysfs-scollegato.txt"
    # ricollegato, in carica
    param battery_status charging >>"$D/test_power.txt"
    cambia "AC powered" true ac_online on "alimentatore ricollegato"
    if attendi_campo status 2; then echo "  status: 2 (in carica) dopo $LAT s"; else problema "in carica: dumpsys battery status=$(campo "$(batt)" status) invece di 2"; fi
    if attendi_alimentato true; then
        echo "  dumpsys power mIsPowered=true dopo $LAT s"
    else
        problema "ricollegato l'alimentatore dumpsys power mIsPowered resta $(alimentato)"
    fi
    # percentuale: Android coincide con sysfs
    for c in 80 15 100; do
        cambia level "$c" battery_capacity "$c" "percentuale $c"
        sc=$(sh "cat /sys/class/power_supply/test_battery/capacity" | tr -d ' ')
        [ "$sc" = "$c" ] || problema "sysfs capacity=$sc invece di $c"
    done
    param battery_status full >>"$D/test_power.txt"
    if attendi_campo status 5; then echo "  status: 5 (carica completa) dopo $LAT s"; else problema "carica completa: dumpsys battery status=$(campo "$(batt)" status) invece di 5"; fi
    param battery_status "not-charging" >>"$D/test_power.txt"
    if attendi_campo status 4; then echo "  status: 4 (non in carica) dopo $LAT s"; else problema "non in carica: dumpsys battery status=$(campo "$(batt)" status) invece di 4"; fi
    # batteria tolta con l'alimentatore collegato
    param battery_status charging >>"$D/test_power.txt"
    cambia present false battery_present false "batteria tolta"
    cambia present true battery_present true "batteria rimessa"
    batt >"$D/battery-B.txt"

    echo "== D. Batteria senza alimentatore (alimentatore dedotto dal servizio health)"
    PROP=vendor.chuwi.health.alimentatore
    riavvia_health() {
        sh "stop vendor.health-default; sleep 1; start vendor.health-default" >>"$D/health-riavvio.txt"
        sleep 3
    }
    prop() { sh "getprop $PROP" | tr -d ' '; }
    controlla_prop() { # <valore atteso> <descrizione>
        [ "$(prop)" = "$1" ] && echo "  $PROP=$1 ($2)" || problema "$2: $PROP=$(prop) invece di $1"
    }
    # nasconde test_ac e test_usb: un tmpfs vuoto sulla cartella vera in /sys/devices (i link di
    # /sys/class/power_supply non si possono coprire); il servizio non trova il "type" e non li conta
    NASCOSTI=()
    for n in test_ac test_usb; do
        d=$(sh "readlink -f /sys/class/power_supply/$n" | tr -d ' ')
        case $d in /sys/devices/*) ;; *) continue ;; esac
        sh "mount -t tmpfs -o context=u:object_r:sysfs_batteryinfo:s0 tmpfs $d" >>"$D/mount-D.txt"
        NASCOSTI+=("$d")
    done
    if [ "${#NASCOSTI[@]}" -ne 2 ] || [ -n "$(sh "cat /sys/class/power_supply/test_ac/type 2>/dev/null")" ] || [ -n "$(sh "cat /sys/class/power_supply/test_usb/type 2>/dev/null")" ]; then
        nota "caso D saltato: non riesco a nascondere test_ac e test_usb ($(tr '\n' ' ' <"$D/mount-D.txt" 2>/dev/null))"
        for d in "${NASCOSTI[@]}"; do sh "umount $d" >>"$D/mount-D.txt"; done
    else
        param battery_status charging >>"$D/test_power.txt"
        riavvia_health
        cambia "AC powered" true battery_status charging "senza alimentatore, in carica: AC powered"
        controlla_prop dedotto "senza alimentatore, in carica"
        attendi_campo status 2 || problema "senza alimentatore, in carica: status=$(campo "$(batt)" status) invece di 2"
        sh "logcat -d -b all" >"$D/logcat-D.txt" || true
        grep -q 'No power supply exposed by the kernel' "$D/logcat-D.txt" || nota "nel registro manca la riga della prima attivazione della correzione (No power supply exposed by the kernel)"
        cambia status 5 battery_status full "senza alimentatore, carica completa subito dopo in carica"
        cambia "AC powered" true battery_status full "senza alimentatore, FULL dopo CHARGING resta collegato"
        controlla_prop dedotto "FULL dopo CHARGING"
        cambia "AC powered" false battery_status discharging "senza alimentatore, scarica: AC powered"
        controlla_prop nessuno "senza alimentatore, in scarica"
        cambia status 5 battery_status full "senza alimentatore, FULL dopo DISCHARGING"
        cambia "AC powered" false battery_status full "senza alimentatore, FULL dopo DISCHARGING non e' collegato"
        controlla_prop nessuno "FULL dopo DISCHARGING"
        cambia "AC powered" true battery_status charging "senza alimentatore, di nuovo in carica"
        cambia "AC powered" false battery_status not-charging "senza alimentatore, not-charging: nessuna correzione"
        # alimentatori di nuovo visibili: la correzione non deve scattare (decide il kernel)
        for d in "${NASCOSTI[@]}"; do sh "umount $d" >>"$D/mount-D.txt"; done
        param ac_online off >>"$D/test_power.txt"
        param usb_online off >>"$D/test_power.txt"
        param battery_status charging >>"$D/test_power.txt"
        riavvia_health
        cambia "AC powered" false battery_status charging "con alimentatore scollegato la batteria in carica non da' AC (nessuna correzione)"
        controlla_prop vero "con alimentatore nel kernel"
        cambia "AC powered" true ac_online on "con alimentatore: AC powered dal kernel"
        controlla_prop vero "con alimentatore collegato"
    fi

    # modulo scaricato: batteria e alimentatore spariscono, di nuovo "alimentato senza batteria"
    sh "rmmod test_power" >"$D/rmmod.txt"
    if attendi_campo present false; then
        echo "  batteria sparita dopo $LAT s (rmmod test_power)"
        attendi_alimentato true >/dev/null && echo "  di nuovo alimentato (mIsPowered=true)" || problema "dopo rmmod test_power il sistema non e' alimentato (mIsPowered=$(alimentato))"
    else
        problema "dopo rmmod test_power dumpsys battery mostra ancora present=$(campo "$(batt)" present) ($(cat "$D/rmmod.txt"))"
    fi
fi
[ "$(sh "pidof system_server" | tr -d ' ')" = "$SS0" ] || problema "system_server e' stato riavviato durante la prova della batteria"
sh "logcat -d -b all" >"$D/logcat-B.txt" || true
grep -E ' E (healthd|health|android\.hardware\.health[^ ]*|BatteryService|BatteryStatsService)' "$D/logcat-B.txt" | grep -v -e 'gcdd' -e 'Power.Stats.HAL' | sort -u >"$D/errori-B.txt" || true
if [ -s "$D/errori-B.txt" ]; then
    nota "righe di errore di health/BatteryService durante B ($(wc -l <"$D/errori-B.txt")): vedere errori-B.txt"
    head -n 3 "$D/errori-B.txt"
fi

echo "== C. Tasti di accensione e volume"
accendi_schermo
sh "logcat -c" >/dev/null || true
# C1: dal monitor di QEMU, tastiera PS/2 del kernel (percorso vero: atkbd -> evdev -> EventHub). Prima i volumi
# (con lo schermo spento un tasto volume non fa nulla di utile), poi l'accensione.
( sleep 3; mon "sendkey volumeup"; sleep 1; mon "sendkey volumedown"; sleep 1; mon "sendkey power" ) >>"$D/monitor.txt" 2>&1 &
sh "timeout 9 getevent -l" >"$D/getevent-ps2.txt" || true
wait
for k in KEY_POWER KEY_VOLUMEUP KEY_VOLUMEDOWN; do
    grep -q "EV_KEY *$k *DOWN" "$D/getevent-ps2.txt" || problema "$k dal monitor di QEMU non arriva dal kernel (getevent-ps2.txt)"
done
sleep 1
sh "logcat -d" >"$D/logcat-C1.txt" || true
for k in KEYCODE_VOLUME_UP KEYCODE_VOLUME_DOWN; do
    grep -q "dispatchVolumeKeyEvent.*action=ACTION_DOWN, keyCode=$k" "$D/logcat-C1.txt" || problema "$k dal kernel (PS/2) non arriva al servizio dei volumi di Android"
done
sh "dumpsys audio" >"$D/audio.txt" || true
grep -q 'adjustSuggestedStreamVolume.*ADJUST_RAISE' "$D/audio.txt" || problema "AudioService non ha ricevuto nessun \"alza\" dal tasto volume"
grep -q 'adjustSuggestedStreamVolume.*ADJUST_LOWER' "$D/audio.txt" || problema "AudioService non ha ricevuto nessun \"abbassa\" dal tasto volume"
# la pressione breve (dal monitor) ha spento lo schermo: poi lo si riaccende con una seconda
if attendi_sveglio Asleep 5; then
    echo "  accensione dal kernel (PS/2): schermo spento"
    mon "sendkey power" >>"$D/monitor.txt" 2>&1 || true
    attendi_sveglio Awake 8 && echo "  seconda pressione: schermo acceso" || problema "la seconda pressione di KEY_POWER (PS/2) non ha riacceso lo schermo"
else
    problema "KEY_POWER dal kernel (PS/2) non ha spento lo schermo (mWakefulness=$(sveglio))"
fi
accendi_schermo

# C2: dispositivi con i nomi di quelli del Chuwi e dei PC tipici
sh "logcat -c" >/dev/null || true
tasto "Power Button" KEY_POWER 100
attendi_sveglio Asleep 5 && echo "  \"Power Button\" breve: schermo spento" || problema "\"Power Button\" (ACPI) KEY_POWER breve non ha spento lo schermo"
tasto "Power Button" KEY_POWER 100
attendi_sveglio Awake 8 && echo "  \"Power Button\" breve: schermo acceso" || problema "\"Power Button\" (ACPI) KEY_POWER breve non ha riacceso lo schermo"
accendi_schermo
tasto "gpio-keys" KEY_POWER 100
attendi_sveglio Asleep 5 && echo "  \"gpio-keys\" accensione: schermo spento" || problema "\"gpio-keys\" (soc_button_array) KEY_POWER non ha spento lo schermo"
tasto "gpio-keys" KEY_POWER 100
attendi_sveglio Awake 8 || true
accendi_schermo
for nome in "gpio-keys" "Intel HID events"; do
    sh "logcat -c" >/dev/null || true
    tasto "$nome" KEY_VOLUMEUP 80
    tasto "$nome" KEY_VOLUMEDOWN 80
    sh "logcat -d" >"$D/logcat-volume.txt" || true
    for k in KEYCODE_VOLUME_UP KEYCODE_VOLUME_DOWN; do
        grep -q "dispatchVolumeKeyEvent.*action=ACTION_DOWN, keyCode=$k" "$D/logcat-volume.txt" || problema "\"$nome\": $k non arriva al servizio dei volumi di Android"
    done
    echo "  \"$nome\": volume alza/abbassa arrivati ad Android"
done
sh "logcat -d -b all" >"$D/logcat-C2.txt" || true
grep -E "name='(Power Button|gpio-keys|Intel HID events)'" "$D/eventhub-raw.txt" | sed -e 's/^.*New device: id=[0-9]*, fd=[0-9]*, path=[^,]*, //' | cut -c1-200 | sort -u >"$D/eventhub-tasti.txt" || true
cat "$D/eventhub-tasti.txt"
for nome in "Power Button" "gpio-keys" "Intel HID events"; do
    grep -q "name='$nome'.*KEYBOARD" "$D/eventhub-tasti.txt" || problema "EventHub non classifica \"$nome\" come tastiera"
    grep -q "name='$nome'.*keyLayout='/system/usr/keylayout/[A-Za-z_0-9]*.kl'" "$D/eventhub-tasti.txt" || problema "\"$nome\" non ha un file di mappatura dei tasti (.kl)"
done

# C3: pressione lunga del tasto di accensione = menu di spegnimento
sh "dumpsys window" | grep -E 'mLongPressOnPowerBehavior' | head -n 1 >"$D/long-press.txt" || true
echo "  $(tr -s ' ' <"$D/long-press.txt")"
grep -q 'LONG_PRESS_POWER_GLOBAL_ACTIONS' "$D/long-press.txt" || problema "la pressione lunga di accensione non e' impostata sul menu di spegnimento ($(tr -s ' ' <"$D/long-press.txt"))"
accendi_schermo
( tasto "Power Button" KEY_POWER 6000 ) &
sleep 4
sh "dumpsys window windows" >"$D/finestre-pressione-lunga.txt" || true
sh "dumpsys window" | grep -E 'mCurrentFocus' | head -n 1 >"$D/focus-pressione-lunga.txt" || true
wait
if grep -qi 'GlobalActions' "$D/finestre-pressione-lunga.txt" "$D/focus-pressione-lunga.txt"; then
    echo "  pressione lunga: il menu di spegnimento e' aperto"
else
    problema "la pressione lunga di accensione non ha aperto il menu di spegnimento (finestre in finestre-pressione-lunga.txt)"
fi
sh "input keyevent KEYCODE_BACK" >/dev/null || true
sleep 1

sh "logcat -d -b crash" >"$D/crash.txt" || true
[ -s "$D/crash.txt" ] && problema "processi caduti durante la prova (vedere crash.txt)"
[ "$(sh "pidof system_server" | tr -d ' ')" = "$SS0" ] || problema "system_server e' stato riavviato durante la prova"
sh "dmesg" >"$D/dmesg.txt" || true
grep 'avc:.*denied' "$D/dmesg.txt" "$D/logcat-C2.txt" "$D/logcat-B.txt" \
    | grep -E 'scontext=u:r:(hal_health[a-z_]*|healthd|system_server):.*tcontext=u:object_r:(sysfs_batteryinfo|sysfs_power|sysfs|input_device)[a-z_]*:' \
    | sed -e 's/^[^:]*:[^:]*: *//' | sort -u >"$D/avc-alimentazione.txt" || true
if [ -s "$D/avc-alimentazione.txt" ]; then
    problema "rifiuti SELinux per health/batteria ($(wc -l <"$D/avc-alimentazione.txt")): vedere avc-alimentazione.txt"
    head -n 5 "$D/avc-alimentazione.txt"
else
    echo "nessun rifiuto SELinux per health e batteria"
fi

if [ ${#NOTE[@]} -gt 0 ]; then
    printf '%s\n' "${NOTE[@]}" >"$D/note.txt"
    echo "Note (non bloccanti): ${#NOTE[@]}, vedere note.txt"
fi
if [ ${#PROBLEMI[@]} -eq 0 ]; then
    finale "SI"
    exit 0
fi
finale "NO ($(IFS='; '; echo "${PROBLEMI[*]}"))"
exit 1
