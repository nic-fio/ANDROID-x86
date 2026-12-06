#!/usr/bin/env bash
# Prova in isolamento del binario 3-A (Wi-Fi). Da lanciare sul server come nicfio, senza root.
# Ultima riga: "WIFI: SI" oppure "WIFI: NO (<motivo>)". Porta adb dell'host: 5581 (QEMU_PORTA_ADB).
#
# Metodo: avvia in QEMU l'immagine intera (prodotti della build con la cartella hal/wifi), carica nel
# guest il modulo mac80211_hwsim con tre radio simulate e, su due di esse, due punti d'accesso veri
# (hostapd di Android in modo a riga di comando: uno WPA2-PSK, uno WPA3-SAE) con un server DHCP
# (dnsmasq di Android). La radio rimasta (wlan0) e' quella che usa Android. L'Ethernet di servizio della
# macchina virtuale (eth0, canale di adb) viene rinominata, cosi' Android non la vede e chiede il
# Wi-Fi come su un tablet senza cavo; la stessa interfaccia fa da uscita NAT verso Internet.
# Poi, SOLO con i comandi del sistema ("cmd wifi ..."), controlla in sequenza:
#   1. HAL Wi-Fi registrato, supplicante e hostapd presenti; moduli cfg80211 (caricato all'avvio, prima del
#      framework) e ccm (serve a mac80211 per WPA2) presenti;
#   2. Wi-Fi acceso da "cmd wifi set-wifi-enabled enabled";
#   3. la scansione vede le due reti simulate;
#   4. collegamento WPA2 con password riuscito, IP preso dal DHCP (e contratto visto dal punto d'accesso,
#      cioe' il DHCP e' passato dalla radio); informativo: Internet attraverso il Wi-Fi;
#   5. lo stesso con WPA3 (SAE);
#   6. Wi-Fi spento e riacceso (arresto e riavvio dell'HAL): scansione, collegamento e IP di nuovo a posto;
#   7. nessun rifiuto SELinux che riguardi il Wi-Fi (a parte i comandi della prova, dominio su/shell).
# L'immagine non viene modificata (overlay qcow2 del banco). Non spegne QEMU altrui: ferma solo
# quella della propria porta. I registri e le schermate stanno in <cartella>/risultati/.
set -Eeuo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=${PROVA_WIFI_LOG:-$LAVORO/log}
NOME=prova-wifi
STATO=$LOG/$NOME.stato
PRODOTTI_PREDEFINITI=$LAVORO/lavoro/3-A/prodotti
CARTELLA_PREDEFINITA=$LAVORO/lavoro/3-A
PORTA=${QEMU_PORTA_ADB:-5581}
AVVIO_QEMU=${AVVIO_QEMU:-$LAVORO/script/prove/avvio-qemu.sh}
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb 2>/dev/null || true)

SSID_WPA2=ChuwiProvaWpa2
SSID_WPA3=ChuwiProvaWpa3
PASSWORD=password-di-prova-3A

usage() {
    cat <<'EOF'
uso: prova-wifi.sh [--prodotti <cartella>] [--cartella <cartella di lavoro>] [--tieni] [--carica-ccm]
                   [--senza-p2p-device]
     prova-wifi.sh --stato
     prova-wifi.sh --help

Prova del binario 3-A (Wi-Fi) in QEMU con mac80211_hwsim: accensione, scansione, collegamento WPA2 e
WPA3, DHCP, assenza di rifiuti SELinux, riaccensione. Vedere l'intestazione dello script per il metodo.
  --prodotti DIR   prodotti della build, in sola lettura
                   (predefinito: /media/CHUWI-ANDROID/lavoro/3-A/prodotti, copia dei prodotti di
                   aosp/out/target/product/chuwiandroid_x86_64)
  --cartella DIR   cartella di lavoro (predefinito: /media/CHUWI-ANDROID/lavoro/3-A); risultati in
                   <cartella>/risultati/
  --tieni          non spegnere la macchina virtuale alla fine (per guardare a mano: adb connect
                   127.0.0.1:5581)
  --senza-p2p-device  carica mac80211_hwsim con support_p2p_device=0: le radio simulate non dichiarano
                   l'interfaccia P2P_DEVICE, come molte schede vere (Realtek rtw89, MediaTek, Qualcomm). Il Wi-Fi
                   normale deve funzionare lo stesso; il Wi-Fi Direct non e' disponibile e non si prova.
  --carica-ccm     SOLO DIAGNOSI: se cfg80211/ccm mancano li carica la prova a mano (e riavvia lo zygote) invece di
                   fallire; serve a
                   provare il resto su immagini senza la riga di avvio di chuwi-wifi.rc. Il gate si fa senza.
Registro: /media/CHUWI-ANDROID/log/prova-wifi-<data>.log; stato: log/prova-wifi.stato
Porta adb dell'host: 5581 (QEMU_PORTA_ADB). Mai spegne QEMU altrui: ferma solo quella della propria porta.
EOF
}

errore_uso() {
    echo "prova-wifi.sh: $1" >&2
    echo "provare: prova-wifi.sh --help" >&2
    exit 2
}

prodotti=$PRODOTTI_PREDEFINITI
cartella=$CARTELLA_PREDEFINITA
tieni=0
carica_ccm=0
senza_p2p=0
while [ $# -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --stato)
            if [ -r "$STATO" ]; then cat "$STATO"; else echo "nessuna esecuzione registrata"; fi
            exit 0
            ;;
        --tieni) tieni=1; shift ;;
        --carica-ccm) carica_ccm=1; shift ;;
        --senza-p2p-device) senza_p2p=1; shift ;;
        --prodotti | --cartella)
            [ $# -ge 2 ] || errore_uso "manca il valore dopo $1"
            case "$1" in
                --prodotti) prodotti=$2 ;;
                --cartella) cartella=$2 ;;
            esac
            shift 2
            ;;
        *) errore_uso "parametro sconosciuto: $1" ;;
    esac
done
[ -d "$LOG" ] || { echo "prova-wifi.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
data=$(date +%F-%H%M%S)
REG=$LOG/$NOME-$data.log
RIS=$cartella/risultati
say() {
    echo "$1"
    echo "[$(date +%T)] $1" >>"$REG"
}

S=127.0.0.1:$PORTA
motivo="errore imprevisto"
finale=0
acceso=0
g() { timeout "${GTEMPO:-60}" "$ADB" -s "$S" shell "$@"; } # comando nel guest
spegni() { # ferma solo la QEMU della propria porta
    QEMU_PORTA_ADB=$PORTA bash "$AVVIO_QEMU" --ferma >>"$REG" 2>&1 || true
    if [ -n "$ADB" ]; then timeout 10 "$ADB" disconnect "$S" >/dev/null 2>&1 || true; fi
}
trap 'rc=$?
      if [ "$acceso" -eq 1 ] && [ "$tieni" -eq 0 ]; then spegni; fi
      if [ "$finale" -eq 0 ]; then
          echo "FALLITO: $motivo" >"$STATO"
          say "WIFI: NO ($motivo)"
      fi' EXIT
trap 'motivo="interrotto da segnale"; exit 143' TERM
trap 'motivo="interrotto da segnale"; exit 130' INT

# attendi <secondi> <descrizione> <comando...>: ripete il comando ogni 2 s finche' riesce
attendi() {
    local t=$1 d=$2 fine
    shift 2
    fine=$((SECONDS + t))
    while [ $SECONDS -lt $fine ]; do
        if "$@" >/dev/null 2>&1; then return 0; fi
        sleep 2
    done
    say "  tempo scaduto: $d"
    return 1
}

echo "IN CORSO" >"$STATO"
say "=== prova-wifi.sh: $(date '+%F %T') ==="
motivo="cartella dei prodotti non trovata: $prodotti"
[ -d "$prodotti" ] || exit 1
motivo="adb non trovato"
[ -n "$ADB" ] || exit 1
motivo="impossibile creare $RIS"
mkdir -p "$RIS"
rm -f "$RIS"/*.txt

# ---------- 0. avvio ----------
motivo="avvio della macchina virtuale fallito (vedere $REG)"
acceso=1
uscita_avvio=$(QEMU_PORTA_ADB=$PORTA bash "$AVVIO_QEMU" "$prodotti" 400 2>&1) || true
printf '%s\n' "$uscita_avvio" >>"$REG"
printf '%s\n' "$uscita_avvio" | tail -n 1 | grep -q '^AVVIO: SI' || exit 1
say "Immagine avviata (porta adb $PORTA)"
motivo="adb root non riuscito"
timeout 30 "$ADB" -s "$S" root >>"$REG" 2>&1 || true
sleep 3
timeout 20 "$ADB" connect "$S" >>"$REG" 2>&1 || true
attendi 40 "adb dopo root" g true || exit 1
g id >>"$REG" 2>&1 || true
seliux=$(g getenforce 2>/dev/null | tr -d '\r')
say "SELinux: $seliux"
motivo="SELinux non e' in enforcing ($seliux)"
[ "$seliux" = "Enforcing" ] || exit 1

# ---------- 1. componenti ----------
motivo="HAL Wi-Fi non in esecuzione (init.svc.vendor.wifi_hal_legacy)"
attendi 60 "HAL Wi-Fi in esecuzione" bash -c "[ \"\$($ADB -s $S shell getprop init.svc.vendor.wifi_hal_legacy | tr -d '\r')\" = running ]" || exit 1
motivo="HAL Wi-Fi non registrato (android.hardware.wifi.IWifi/default)"
g "service check android.hardware.wifi.IWifi/default" 2>/dev/null | grep "found" | grep -v "not found" >/dev/null || exit 1
say "1. HAL Wi-Fi in esecuzione e registrato"
motivo="mancano wpa_supplicant/hostapd in /vendor/bin/hw o i modelli di configurazione"
g "ls /vendor/bin/hw/wpa_supplicant /vendor/bin/hw/hostapd /vendor/bin/hw/android.hardware.wifi-service /vendor/etc/wifi/wpa_supplicant.conf" >>"$REG" 2>&1 || exit 1
# ccm e' un "modello" del kernel: l'algoritmo ccm(aes) compare in /proc/crypto solo al primo uso, quindi si
# controlla che il modulo ccm sia caricato (o fisso nel kernel: voce in /proc/crypto o in /sys/module).
ccm_presente='grep -q "^ccm " /proc/modules || grep -q "ccm" /proc/crypto || [ -d /sys/module/ccm ]'
if [ "$carica_ccm" -eq 1 ] && ! g "grep '^cfg80211 ' /proc/modules >/dev/null && { $ccm_presente; }"; then
    say "   ATTENZIONE (--carica-ccm): cfg80211/ccm mancavano all'avvio, li carico a mano e riavvio lo zygote"
    g "modprobe -d /vendor/lib/modules cfg80211; modprobe -d /vendor/lib/modules ccm" >>"$REG" 2>&1 || true
    g "setprop ctl.restart zygote" >>"$REG" 2>&1 || true
    sleep 30
    attendi 120 "avvio dopo il riavvio dello zygote" bash -c "[ \"\$($ADB -s $S shell getprop sys.boot_completed | tr -d '\r')\" = 1 ]" || exit 1
fi
motivo="cfg80211 non caricato all'avvio (senza, il framework non apre nl80211 e il Wi-Fi non si accende: lo carica chuwi-wifi.rc)"
g "grep '^cfg80211 ' /proc/modules" >/dev/null || exit 1
say "   modulo cfg80211 caricato all'avvio (nessuna scheda Wi-Fi presente a quel momento)"
motivo="modulo ccm non caricato (serve a mac80211 per WPA2: lo carica chuwi-wifi.rc, vedere LEGGIMI.md)"
g "$ccm_presente" || exit 1
say "   modulo ccm (ccm(aes)) presente"

# ---------- 2. radio simulate, punti d'accesso, rete di servizio ----------
motivo="caricamento di mac80211_hwsim fallito"
parametri_hwsim="radios=3"
[ "$senza_p2p" -eq 0 ] || parametri_hwsim="$parametri_hwsim support_p2p_device=0"
g "modprobe -d /vendor/lib/modules mac80211_hwsim $parametri_hwsim" >>"$REG" 2>&1 || exit 1
attendi 20 "interfacce wlan0, wlan1, wlan2" g "ip link show wlan0 && ip link show wlan1 && ip link show wlan2" || exit 1
say "2. tre radio simulate ($parametri_hwsim): wlan0 (Android), wlan1 (WPA2), wlan2 (WPA3)"

prep=$cartella/prova
mkdir -p "$prep"
cat >"$prep/ap-wpa2.conf" <<EOF
interface=wlan1
driver=nl80211
ssid=$SSID_WPA2
hw_mode=g
channel=6
wpa=2
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
wpa_passphrase=$PASSWORD
EOF
cat >"$prep/ap-wpa3.conf" <<EOF
interface=wlan2
driver=nl80211
ssid=$SSID_WPA3
hw_mode=g
channel=11
wpa=2
wpa_key_mgmt=SAE
rsn_pairwise=CCMP
ieee80211w=2
sae_require_mfp=1
sae_pwe=2
sae_password=$PASSWORD
EOF
# Rete di servizio: la macchina virtuale di prova ha un'Ethernet (eth0, anche se e' il canale di adb) e
# Android, avendola, non chiede il Wi-Fi (e' cosi' su ogni Android: l'Ethernet ha la precedenza e
# "CMD_START_CONNECT but no requests"). Per provare il Wi-Fi come su un tablet senza cavo, l'interfaccia
# viene rinominata (svc0: non e' piu' "ethN", Android non la vede come Ethernet) mantenendo indirizzo,
# percorso e una regola di instradamento perche' adb continui a rispondere. Poi la stessa interfaccia
# fa da uscita verso Internet per le reti simulate (inoltro + NAT), cosi' si prova anche la
# connettivita'. 10.0.2.2 e 10.0.2.3 sono il router e il DNS della rete utente di QEMU.
cat >"$prep/isola.sh" <<'EOF'
ip link set eth0 down
ip link set eth0 name svc0
sleep 3
ip addr flush dev svc0
ip addr add 10.0.2.15/24 dev svc0
ip link set svc0 up
ip route replace 10.0.2.0/24 dev svc0
ip rule add from all lookup main pref 99
ip route replace default via 10.0.2.2 dev svc0
echo 1 > /proc/sys/net/ipv4/ip_forward
iptables -t nat -A POSTROUTING -o svc0 -j MASQUERADE
echo fatto > /data/local/tmp/isola.out
EOF
motivo="invio dei file di prova al guest fallito"
"$ADB" -s "$S" push "$prep/ap-wpa2.conf" "$prep/ap-wpa3.conf" "$prep/isola.sh" /data/local/tmp/ >>"$REG" 2>&1 || exit 1
motivo="avvio dei punti d'accesso simulati fallito"
g "ip addr add 192.168.77.1/24 dev wlan1; ip addr add 192.168.78.1/24 dev wlan2" >>"$REG" 2>&1 || exit 1
# Le istanze di hostapd leggono anche l'interfaccia AIDL, ma la prova non usa softap: nessun conflitto.
g "setsid /vendor/bin/hw/hostapd -dd /data/local/tmp/ap-wpa2.conf >/dev/null 2>&1 </dev/null &" >>"$REG" 2>&1 || true
g "setsid /vendor/bin/hw/hostapd -dd /data/local/tmp/ap-wpa3.conf >/dev/null 2>&1 </dev/null &" >>"$REG" 2>&1 || true
attendi 20 "punti d'accesso attivi" bash -c "[ \$($ADB -s $S shell 'iw dev wlan1 info; iw dev wlan2 info' | grep -c 'type AP') = 2 ]" || exit 1
# un server DHCP per rete (dnsmasq di Android, solo DHCP: -p 0), con DNS di QEMU
g "setsid dnsmasq --conf-file=/dev/null -p 0 --no-hosts --no-resolv --bind-interfaces -i wlan1 -I lo --dhcp-range=192.168.77.10,192.168.77.50,12h --dhcp-option=6,10.0.2.3 --dhcp-leasefile=/data/local/tmp/leases1 --pid-file=/data/local/tmp/dns1.pid >/dev/null 2>&1 </dev/null &" >>"$REG" 2>&1 || true
g "setsid dnsmasq --conf-file=/dev/null -p 0 --no-hosts --no-resolv --bind-interfaces -i wlan2 -I lo --dhcp-range=192.168.78.10,192.168.78.50,12h --dhcp-option=6,10.0.2.3 --dhcp-leasefile=/data/local/tmp/leases2 --pid-file=/data/local/tmp/dns2.pid >/dev/null 2>&1 </dev/null &" >>"$REG" 2>&1 || true
say "   punti d'accesso simulati attivi ($SSID_WPA2 WPA2 su wlan1, $SSID_WPA3 WPA3 su wlan2) con DHCP"

motivo="isolamento della rete di servizio fallito (adb non torna)"
g "setsid sh /data/local/tmp/isola.sh >/dev/null 2>&1 </dev/null &" >>"$REG" 2>&1 || true
sleep 12
riconnetti() {
    timeout 10 "$ADB" disconnect "$S" >/dev/null 2>&1 || true
    timeout 15 "$ADB" connect "$S" >/dev/null 2>&1 || true
    [ "$(g 'cat /data/local/tmp/isola.out' 2>/dev/null | tr -d '\r')" = fatto ]
}
attendi 90 "adb dopo l'isolamento" riconnetti || exit 1
say "   rete di servizio (eth0 -> svc0) fuori dalla vista di Android, con uscita NAT per le reti simulate"

# ---------- 3. accensione ----------
motivo="il comando 'cmd wifi' non risponde"
g "cmd wifi status" >"$RIS/status-iniziale.txt" 2>&1 || exit 1
motivo="Wi-Fi non si accende (cmd wifi set-wifi-enabled enabled)"
g "cmd wifi set-wifi-enabled enabled" >>"$REG" 2>&1 || exit 1
attendi 60 "Wi-Fi acceso" bash -c "$ADB -s $S shell 'cmd wifi status' | grep -q 'Wifi is enabled'" || exit 1
say "3. Wi-Fi acceso (cmd wifi status: Wifi is enabled)"

# ---------- 4. scansione ----------
scansione_vede() { # $1 = nome della rete
    g "cmd wifi start-scan" >/dev/null 2>&1 || true
    sleep 3
    g "cmd wifi list-scan-results" 2>/dev/null | tee "$RIS/scansione.txt" | grep "$1" >/dev/null
}
motivo="la scansione non vede $SSID_WPA2"
attendi 60 "scansione di $SSID_WPA2" scansione_vede "$SSID_WPA2" || exit 1
motivo="la scansione non vede $SSID_WPA3"
attendi 40 "scansione di $SSID_WPA3" scansione_vede "$SSID_WPA3" || exit 1
say "4. la scansione vede $SSID_WPA2 e $SSID_WPA3"

# ---------- funzioni di verifica del collegamento ----------
collegato_a() { g "cmd wifi status" 2>/dev/null | tee "$RIS/status-collegato.txt" | grep "connected to \"$1\"" >/dev/null; }
ha_ip() { g "ip -4 addr show wlan0" 2>/dev/null | tee "$RIS/ip-wlan0.txt" | grep "inet $1" >/dev/null; }
# il DHCP e' passato davvero dalla radio simulata: il server (su un'altra radio) ha il contratto del MAC di wlan0
ha_contratto() { g "cat /data/local/tmp/$1" 2>/dev/null | tee "$RIS/contratti-$1.txt" | grep "02:00:00:00:00:00" >/dev/null; }
internet_validato() { g "dumpsys connectivity" 2>/dev/null >"$RIS/dumpsys-connectivity.txt"; grep "IS_VALIDATED" "$RIS/dumpsys-connectivity.txt" | grep "WIFI" >/dev/null; }
# informativo: la rete e' stata giudicata "con Internet" da Android e un ping esterno passa dal Wi-Fi
riga_internet() {
    local ris="NO"
    if attendi 60 "convalida Internet" internet_validato; then
        ris="SI (rete validata da Android"
        if g "ping -c 2 -W 3 8.8.8.8" 2>/dev/null | grep " 0% packet loss" >/dev/null; then ris="$ris, ping esterno riuscito)"; else ris="$ris, ping esterno no)"; fi
    fi
    say "   Internet attraverso il Wi-Fi: $ris"
}

# ---------- 5. collegamento WPA2 + DHCP ----------
motivo="collegamento WPA2 non riuscito"
g "cmd wifi connect-network $SSID_WPA2 wpa2 $PASSWORD" >>"$REG" 2>&1 || exit 1
attendi 90 "collegamento a $SSID_WPA2" collegato_a "$SSID_WPA2" || exit 1
motivo="nessun indirizzo IP da DHCP su wlan0 (WPA2)"
attendi 60 "IP di wlan0" ha_ip "192.168.77." || exit 1
motivo="il server DHCP della rete WPA2 non ha il contratto di wlan0"
ha_contratto leases1 || exit 1
say "5. collegato a $SSID_WPA2 (WPA2): $(grep -o 'inet [0-9./]*' "$RIS/ip-wlan0.txt" | head -n 1), contratto DHCP sul punto d'accesso"
riga_internet
g "dumpsys wifi" >"$RIS/dumpsys-wifi.txt" 2>&1 || true

# ---------- 6. collegamento WPA3 + DHCP ----------
motivo="collegamento WPA3 non riuscito"
g "cmd wifi connect-network $SSID_WPA3 wpa3 $PASSWORD" >>"$REG" 2>&1 || exit 1
attendi 90 "collegamento a $SSID_WPA3" collegato_a "$SSID_WPA3" || exit 1
motivo="nessun indirizzo IP da DHCP su wlan0 (WPA3)"
attendi 60 "IP di wlan0" ha_ip "192.168.78." || exit 1
motivo="il server DHCP della rete WPA3 non ha il contratto di wlan0"
ha_contratto leases2 || exit 1
say "6. collegato a $SSID_WPA3 (WPA3-SAE): $(grep -o 'inet [0-9./]*' "$RIS/ip-wlan0.txt" | head -n 1), contratto DHCP sul punto d'accesso"
riga_internet

# ---------- 7. spegnimento e riaccensione (arresto e riavvio dell'HAL) ----------
motivo="Wi-Fi non si spegne"
g "cmd wifi set-wifi-enabled disabled" >>"$REG" 2>&1 || exit 1
attendi 40 "Wi-Fi spento" bash -c "$ADB -s $S shell 'cmd wifi status' | grep -q 'Wifi is disabled'" || exit 1
motivo="Wi-Fi non si riaccende"
g "cmd wifi set-wifi-enabled enabled" >>"$REG" 2>&1 || exit 1
attendi 60 "Wi-Fi riacceso" bash -c "$ADB -s $S shell 'cmd wifi status' | grep -q 'Wifi is enabled'" || exit 1
motivo="dopo la riaccensione il collegamento WPA2 non riesce"
attendi 60 "scansione dopo la riaccensione" scansione_vede "$SSID_WPA2" || exit 1
g "cmd wifi connect-network $SSID_WPA2 wpa2 $PASSWORD" >>"$REG" 2>&1 || exit 1
attendi 90 "collegamento a $SSID_WPA2 dopo la riaccensione" collegato_a "$SSID_WPA2" || exit 1
attendi 60 "IP di wlan0 dopo la riaccensione" ha_ip "192.168.77." || exit 1
say "7. spento e riacceso: scansione, collegamento e IP di nuovo a posto"
g "cmd wifi status" >"$RIS/status-finale.txt" 2>&1 || true

# ---------- 8. SELinux ----------
{ g "logcat -b all -d" 2>/dev/null; g "dmesg" 2>/dev/null; } | tr -d '\r' >"$RIS/log-completo.txt" || true
grep 'avc: *denied' "$RIS/log-completo.txt" | sort -u >"$RIS/rifiuti-tutti.txt" || true
# rifiuti del Wi-Fi: dominio del servizio Wi-Fi, o bersaglio/percorso del Wi-Fi; si escludono i comandi
# della prova (su, shell, adbd: dominio di chi lancia hostapd/dnsmasq a mano)
grep -iE 'wifi|wpa|hostapd|wlan|nl80211|wificond|ccm|cfg80211|modprobe' "$RIS/rifiuti-tutti.txt" \
    | grep -vE 'scontext=u:r:(su|shell|adbd):s0' >"$RIS/rifiuti-wifi.txt" || true
motivo="rifiuti SELinux legati al Wi-Fi: $(wc -l <"$RIS/rifiuti-wifi.txt") (vedere $RIS/rifiuti-wifi.txt)"
if [ -s "$RIS/rifiuti-wifi.txt" ]; then
    head -n 10 "$RIS/rifiuti-wifi.txt" | while IFS= read -r r; do say "  $r"; done
    exit 1
fi
say "8. nessun rifiuto SELinux legato al Wi-Fi ($(wc -l <"$RIS/rifiuti-tutti.txt") rifiuti totali nel registro, di altri componenti: $RIS/rifiuti-tutti.txt)"

finale=1
echo "FINITO OK" >"$STATO"
say "WIFI: SI"
exit 0
