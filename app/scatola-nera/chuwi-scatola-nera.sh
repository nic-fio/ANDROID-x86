#!/system/bin/sh
# CHUWI-ANDROID - scatola nera (binario S). Gira sul tablet (vendor, servizio chuwi_nera di
# init.scatola-nera.rc) SOLO nelle build di sviluppo con CHUWI_SCATOLA_NERA=1 (proprieta'
# ro.vendor.chuwi.scatola_nera=1) e registra di continuo cosa succede, per leggerlo dopo la sessione da
# Debian (script/leggi-scatola-nera.sh). Vedi LEGGIMI.md.
#   kmsg-NNN.log     /dev/kmsg di continuo (ogni 30 s lo script vi scrive una riga "chuwi-nera: ORA ..." che
#                    lega il tempo del kernel all'ora vera)
#   logcat-NNN.log   logcat di tutti i buffer, con anno e fuso
#   foto-NNN.txt     una fotografia ogni 60 s: Wi-Fi, rete, audio, ingressi, batteria, temperature, memoria
#   nera-NNN.txt     gli eventi di questo script
#   wifi-NNN.txt     Wi-Fi (SN-5): eventi nl80211 di connessione e disconnessione con il motivo (iw event) e una riga
#                    di stato di wlan0 a ogni risveglio dalla sospensione (stesse righe anche in kmsg, "chuwi-nera: WIFI")
#   segnalibro-N/    cosa si e' registrato al tocco del riquadro (vedi gestisci_marcatore)
# Tutto va prima in RAM (/dev/chuwi-nera), poi per aggiunta sulla partizione GPT "chuwi-log" della chiavetta
# in avvio-<contatore>-<data>-<ora>/, a pezzi di 8 MiB, con sync ogni 15 s.
# Ripetizioni: prima dei pezzi, kmsg e logcat passano da un filtro (filtra_ripetizioni): oltre 20 righe con la
# stessa etichetta e lo stesso testo (data, ora, pid e tid ignorati) in 60 s, le altre si scartano e a fine
# finestra resta una riga "chuwi-nera: scartate N righe uguali a: ..." (LIV-01: 3,5 milioni di righe ashmem in 1,5 h).
# Tetto di spazio (400 MiB, chuwi.scatola_nera.tetto=<MiB>): l'avvio in corso non puo' usare piu' di meta' tetto
# (oltre, si tolgono i suoi pezzi piu' vecchi, mai i segnalibri); poi, se gli avvii in totale superano il tetto,
# si cancella l'avvio vecchio piu' vecchio (l'ordine e' quello del contatore, non della data: l'orologio puo'
# essere sbagliato). Cosi' un avvio che scrive troppo non cancella da solo tutti i precedenti.
# SICUREZZA: si scrive solo in RAM e sulla partizione chuwi-log del disco di avvio (quello con la ESP,
# PARTUUID = androidboot.boot_part_uuid). Mai sul disco interno del tablet. Senza la partizione resta la RAM.
# Parametri della riga di comando del kernel:
#   chuwi.scatola_nera=0              la spegne (non parte nulla)
#   chuwi.scatola_nera.tetto=MIB      tetto di spazio (predefinito 400)
#   chuwi.scatola_nera.boot_part_uuid solo per le prove con -kernel in QEMU (androidboot.* li ignorerebbe)

RAM=/dev/chuwi-nera
PROPRIO=$RAM/log
TAG=ChuwiSegnalibro
TETTO_MB=400
PEZZO_DISCO=8388608
PEZZO_RAM=1048576
FILTRO_SOGLIA=20   # righe uguali ammesse per chiave in ogni finestra
FILTRO_FINESTRA=60 # secondi

cmdline=" $(cat /proc/cmdline) "
case "$cmdline" in
    *" chuwi.scatola_nera=0 "*)
        echo "chuwi-nera: spenta da riga di comando (chuwi.scatola_nera=0)" >/dev/kmsg 2>/dev/null
        exit 0
        ;;
esac
[ "$(getprop ro.vendor.chuwi.scatola_nera)" = 1 ] || exit 0

[ -d $RAM ] || mkdir -m 0700 $RAM || exit 1
mkdir -p $PROPRIO
bpu=
for w in $cmdline; do
    case "$w" in
        chuwi.scatola_nera.tetto=*) TETTO_MB=${w#*=} ;;
        androidboot.boot_part_uuid=*) bpu=${w#*=} ;;
        chuwi.scatola_nera.boot_part_uuid=*) [ -n "$bpu" ] || bpu=${w#*=} ;;
    esac
done
case "$TETTO_MB" in '' | *[!0-9]*) TETTO_MB=400 ;; esac

ev() { echo "$(date '+%F %T') [$(cut -d' ' -f1 /proc/uptime)] $*" >>$RAM/nera.txt; }
dest() { cat $RAM/dest 2>/dev/null; } # cartella dell'avvio sulla partizione, quando c'e'
esegui() { timeout 15 "$@" 2>&1; }    # mai bloccarsi su un comando che non risponde

ev "scatola nera accesa: tetto ${TETTO_MB} MiB, kernel $(cut -d' ' -f1-3 /proc/version)"

# --- flussi in RAM -------------------------------------------------------------------------------------
# >>> filtro
# Filtro delle ripetizioni (stdin -> stdout). $1 = logcat | kmsg. Chiave = etichetta + testo (logcat) o solo testo
# (kmsg): data, ora, pid, tid e priorita' non contano. Per ogni chiave passano le prime $FILTRO_SOGLIA righe di
# ogni finestra di $FILTRO_FINESTRA s (misurata sull'ora delle righe stesse, non sull'orologio: awk di Android non
# ha systime); le altre si contano e a fine finestra (alla prima riga della finestra dopo, o a fine flusso) esce
# "chuwi-nera: scartate N righe uguali a: <chiave, 200 caratteri>". La tabella si svuota a ogni finestra (e se
# supera 20000 chiavi). Si scrive e si svuota il buffer riga per riga. Non si filtrano mai: le righe
# ChuwiSegnalibro, quelle che non hanno il formato atteso (intestazioni "--------- beginning of", seguiti di
# kmsg) e le righe "chuwi-nera:" del kmsg. Solo awk POSIX (niente systime, gensub, delete di array interi).
filtra_ripetizioni() {
    awk -v modo="$1" -v tag="$TAG" -v soglia="$FILTRO_SOGLIA" -v finestra="$FILTRO_FINESTRA" '
    function scarica(   i, k) {
        for (i = 1; i <= nord; i++) {
            k = ordine[i]
            print prefisso "chuwi-nera: scartate " scartate[k] " righe uguali a: " substr(k, 1, 200)
        }
        if (nord > 0) fflush()
        split("", conta); split("", scartate); split("", ordine)
        nord = 0; nchiavi = 0
    }
    {
        riga = $0
        if (modo == "kmsg") {
            if (index(riga, "chuwi-nera:") > 0 || !match(riga, /^[0-9]+,[0-9]+,[0-9]+,[^;]*;/)) { print riga; fflush(); next }
            split(riga, h, ",")
            ora = h[3] / 1000000
            pref = "6,0," h[3] ",-;"
            chiave = substr(riga, RLENGTH + 1)
        } else {
            if (!match(riga, /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] +[0-9:.]+ +[-+][0-9][0-9][0-9][0-9] +[0-9]+ +[0-9]+ +[VDIWEFS] /)) { print riga; fflush(); next }
            split(riga, h, " ")
            split(h[2], tp, ":")
            ora = tp[1] * 3600 + tp[2] * 60 + tp[3]
            pref = h[1] " " h[2] " "
            chiave = substr(riga, RLENGTH + 1)
            if (index(chiave, tag) == 1) { print riga; fflush(); next }
        }
        if (!valido || ora - inizio < 0 || ora - inizio >= finestra || nchiavi >= 20000) {
            scarica()
            inizio = ora
            valido = 1
        }
        prefisso = pref
        chiave = substr(chiave, 1, 300)
        if (!(chiave in conta)) nchiavi++
        conta[chiave]++
        if (conta[chiave] > soglia) {
            if (++scartate[chiave] == 1) ordine[++nord] = chiave
            next
        }
        print riga
        fflush()
    }
    END { scarica() }'
}
# <<< filtro

# Lo standard input si taglia in pezzi di 1 MiB in $RAM/<nome>/<numero>; il numero continua se il lettore riparte.
pezzi() { # $1 = nome
    mkdir -p $RAM/$1
    pz_n=0
    [ -f $RAM/$1.seq ] && read -r pz_n <$RAM/$1.seq
    while :; do
        pz_n=$((pz_n + 1))
        echo $pz_n >$RAM/$1.seq
        head -c $PEZZO_RAM >>$RAM/$1/$pz_n
        [ -s $RAM/$1/$pz_n ] || break # stdin finito: il lettore riparte da fuori
        : >$RAM/$1.dati
    done
}

(
    while :; do
        cat /dev/kmsg 2>>$RAM/nera.txt | filtra_ripetizioni kmsg | pezzi kmsg
        ev "lettura di /dev/kmsg finita, riprendo"
        sleep 1
    done
) &

(
    # logd parte dopo di noi: finche' non c'e' logcat esce subito e si riprova. Alle riprese si ricomincia
    # dalle ultime righe (qualche riga doppia, nessuna persa).
    primo=1
    while :; do
        if [ $primo = 1 ]; then
            logcat -b all -v threadtime -v year -v zone 2>/dev/null | filtra_ripetizioni logcat | pezzi logcat
        else
            logcat -b all -v threadtime -v year -v zone -T 300 2>/dev/null | filtra_ripetizioni logcat | pezzi logcat
        fi
        # se logd non c'era ancora il flusso e' finito senza dati: si resta al primo giro
        [ -f $RAM/logcat.dati ] && primo=0
        sleep 2
    done
) &

# Ora vera dentro il kernel: lega i tempi di kmsg all'orologio (e mostra i salti dell'orologio).
(
    while :; do
        echo "chuwi-nera: ORA $(date '+%F %T %Z') epoch=$(date +%s)" >/dev/kmsg 2>/dev/null
        sleep 30
    done
) &

# --- fotografia --------------------------------------------------------------------------------------
sez() { echo "--- $*"; }
# $1 = breve | completa. Tutto su stdout. Ogni comando ha un tempo massimo.
fotografia() {
    ft_c=$1
    echo "=== FOTOGRAFIA ($ft_c) $(date '+%F %T %Z') epoch=$(date +%s) uptime=$(cut -d' ' -f1 /proc/uptime) avvio=$(cat $RAM/contatore 2>/dev/null) ==="
    sez "wifi: iw dev"
    esegui iw dev
    for ft_i in $(iw dev 2>/dev/null | sed -n 's/^[[:space:]]*Interface //p'); do
        sez "wifi: $ft_i link"
        esegui iw dev $ft_i link
        sez "wifi: $ft_i station dump"
        esegui iw dev $ft_i station dump
        sez "wifi: $ft_i survey dump (canale in uso)"
        esegui iw dev $ft_i survey dump | grep -B1 -A8 'in use' | head -n 12
        if [ "$ft_c" = completa ]; then
            sez "wifi: $ft_i scan dump (risultati in memoria, nessuna scansione nuova)"
            esegui iw dev $ft_i scan dump | head -c 60000
        fi
    done
    sez "wifi: cmd wifi status"
    esegui cmd wifi status | head -n 60
    sez "wifi: dumpsys wifi"
    if [ "$ft_c" = completa ]; then
        esegui dumpsys wifi | head -c 400000
    else
        esegui dumpsys wifi | grep -E "Wi-Fi is|mWifiInfo|Supplicant state|ConnectedMacAddress|rssi|RSSI|linkSpeed|frequency|mLastNetworkId|disconnect|Disconnect|WifiScoreReport|wifi state|WifiState" | head -n 40
    fi
    sez "rete: indirizzi, rotte, regole"
    ip -o addr 2>&1
    ip route 2>&1
    ip -6 route 2>&1 | head -n 20
    ip rule 2>&1 | head -n 30
    sez "rete: /proc/net/wireless"
    cat /proc/net/wireless 2>&1

    sez "audio: schede"
    cat /proc/asound/cards 2>&1
    sez "audio: /dev/snd"
    ls /dev/snd 2>&1 | tr '\n' ' '
    echo
    for ft_c0 in /proc/asound/card[0-9]*; do
        [ -d "$ft_c0" ] || continue
        ft_k=${ft_c0##*card}
        sez "audio: tinymix scheda $ft_k"
        esegui tinymix -D $ft_k | head -n 220
        for ft_p in $ft_c0/pcm*/sub*; do
            [ -d "$ft_p" ] || continue
            sez "audio: $ft_p/status"
            cat $ft_p/status 2>&1
            sez "audio: $ft_p/hw_params"
            cat $ft_p/hw_params 2>&1
        done
    done
    sez "audio: dumpsys media.audio_flinger"
    if [ "$ft_c" = completa ]; then
        esegui dumpsys media.audio_flinger | head -c 300000
    else
        esegui dumpsys media.audio_flinger | grep -iE "underrun|overrun|xrun|glitch|thread type|I/O handle|standby|sample rate|HAL frame|channel mask|format:|latency|frames (read|written)|device|fast|capture|record|input|dropped|timeout|no_data|silen" | head -n 150
    fi
    sez "audio: dumpsys media.audio_policy"
    if [ "$ft_c" = completa ]; then
        esegui dumpsys media.audio_policy | head -c 200000
    else
        esegui dumpsys media.audio_policy | head -n 100
    fi

    sez "ingressi: /proc/bus/input/devices (ridotto)"
    grep -E '^(N:|H:)' /proc/bus/input/devices 2>&1

    sez "batteria"
    esegui dumpsys battery | head -n 25
    for ft_s in /sys/class/power_supply/*; do
        [ -d "$ft_s" ] || continue
        echo "$ft_s: $(for ft_f in type status capacity voltage_now current_now temp online; do [ -r $ft_s/$ft_f ] && echo -n "$ft_f=$(cat $ft_s/$ft_f 2>/dev/null) "; done)"
    done
    sez "temperature (millesimi di grado) e frequenze CPU (kHz)"
    for ft_t in /sys/class/thermal/thermal_zone*; do
        [ -r $ft_t/temp ] && echo "$(cat $ft_t/type 2>/dev/null) $(cat $ft_t/temp 2>/dev/null)"
    done
    echo "freq: $(cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq 2>/dev/null | tr '\n' ' ')"

    sez "memoria e carico"
    cat /proc/loadavg
    grep -E 'MemTotal|MemFree|MemAvailable|^Cached|Dirty|SwapTotal|SwapFree' /proc/meminfo
    for ft_pr in cpu memory io; do
        [ -r /proc/pressure/$ft_pr ] && echo "pressure $ft_pr: $(tr '\n' ' ' </proc/pressure/$ft_pr)"
    done
    esegui top -b -n 1 -m 12 | head -n 22
    echo
}

# Una fotografia ogni 60 s in $RAM/foto.txt (con la nota se l'intervallo e' molto piu' lungo del previsto:
# sospensione o sistema bloccato; /proc/uptime conta anche il tempo di sospensione, sleep no).
(
    sleep 15
    prec=$(cut -d. -f1 /proc/uptime)
    while :; do
        ora=$(cut -d. -f1 /proc/uptime)
        {
            [ $((ora - prec)) -le 150 ] || echo "ATTENZIONE: $((ora - prec)) s dalla fotografia precedente (previsti 60): il tablet era in sospensione o bloccato"
            fotografia breve
        } >$RAM/foto.tmp 2>&1
        cat $RAM/foto.tmp >>$RAM/foto.txt
        prec=$ora
        # senza partizione la RAM non cresce senza fine
        if [ -z "$(dest)" ] && [ "$(stat -c %s $RAM/foto.txt)" -ge 33554432 ]; then : >$RAM/foto.txt; fi
        sleep 60
    done
) &

# --- Wi-Fi: eventi e stato al risveglio (SN-5) ----------------------------------------------------------
# Due righe di cronaca, entrambe in $RAM/wifi.txt (poi wifi-NNN.txt sulla partizione) e, per quanto il kernel lo
# permette (devkmsg ha un limite di scrittura), in kmsg come "chuwi-nera: WIFI ..." (le righe "chuwi-nera:" non si
# filtrano mai: LIV-01). Nessun wakelock e nessun risveglio periodico in piu': lettori fermi su un socket o su kmsg.
#  - EVENTO: "iw event -t" ascolta i messaggi nl80211 del kernel (connected, disconnected con "by AP"/"local request" e
#    reason, deauth/disassoc con reason, auth/assoc, roamed, beacon loss). Non tocca wpa_supplicant ne' il framework.
#  - STATO: a ogni "PM: suspend exit" di kmsg (al massimo una riga ogni 5 s) lo stato di wlan0: collegato/no, BSSID,
#    frequenza, segnale, IP e il motivo del risveglio (irq=, fonti=: vedi motivo_risveglio); la stessa riga, senza il motivo,
#    esce una volta dopo ogni connessione.
# >>> wifi
WIFI=$RAM/wifi.txt
WIFI_ULTIMO=$RAM/wifi.ultimo # "<bssid> <frequenza>" dell'ultimo collegamento visto
riga_wifi() {
    echo "$(date '+%F %T') [$(cut -d' ' -f1 /proc/uptime)] $*" >>$WIFI
    echo "chuwi-nera: WIFI $*" >/dev/kmsg 2>/dev/null
}
# L'interfaccia da guardare: la prima di tipo "managed" (le altre, AP o p2p-dev, non ci interessano); in mancanza, la prima non p2p-dev.
wifi_if() {
    wi_l=$(iw dev 2>/dev/null)
    wi_i=$(echo "$wi_l" | awk '/Interface/ {i = $2} /type managed/ {print i; exit}')
    [ -n "$wi_i" ] || wi_i=$(echo "$wi_l" | sed -n 's/^[[:space:]]*Interface //p' | grep -v '^p2p-dev' | head -n 1)
    echo "$wi_i"
}
# Perche' il tablet si e' svegliato (fonti generiche del kernel, lette solo al risveglio, niente wakelock): /sys/power/pm_wakeup_irq
# (l'IRQ dell'ultimo risveglio, col nome da /proc/interrupts) e le sorgenti di /sys/class/wakeup il cui event_count e' cresciuto
# dal risveglio precedente (al massimo 3 nomi, poi "+N"; la prima lettura fa da riferimento). Stampa "irq=<n>(<nome>) fonti=<a,b,c>",
# con "-" dove non c'e' nulla. (/sys/kernel/wakeup_reasons dei kernel Android non esiste nel nostro kernel.)
motivo_risveglio() {
    mr_irq=$(cat ${WAKEUP_IRQ:-/sys/power/pm_wakeup_irq} 2>/dev/null | head -n 1)
    case "$mr_irq" in '' | *[!0-9]*) mr_irq= ;; esac
    mr_in=
    [ -z "$mr_irq" ] || mr_in=$(awk -v n="$mr_irq" '$1 == n ":" {print $NF; exit}' ${WAKEUP_INTERRUPTS:-/proc/interrupts} 2>/dev/null)
    mr_s=
    mr_k=0
    : >$RAM/wake.nuovo
    for mr_d in ${WAKEUP_DIR:-/sys/class/wakeup}/*; do
        [ -r "$mr_d/event_count" ] || continue
        read -r mr_c 2>/dev/null <"$mr_d/event_count" || continue
        case "$mr_c" in '' | *[!0-9]*) continue ;; esac
        mr_id=${mr_d##*/}
        echo "$mr_id $mr_c" >>$RAM/wake.nuovo
        mr_p=$(awk -v k="$mr_id" '$1 == k {print $2; exit}' $RAM/wake.prec 2>/dev/null)
        if [ -n "$mr_p" ] && [ "$mr_c" -gt "$mr_p" ]; then
            if [ $mr_k -lt 3 ]; then
                read -r mr_nm 2>/dev/null <"$mr_d/name"
                mr_s="$mr_s${mr_s:+,}$(echo "${mr_nm:-$mr_id}" | tr ' ' '_')"
            fi
            mr_k=$((mr_k + 1))
        fi
    done
    mv $RAM/wake.nuovo $RAM/wake.prec 2>/dev/null
    [ $mr_k -le 3 ] || mr_s="$mr_s,+$((mr_k - 3))"
    echo "irq=${mr_irq:--}${mr_in:+($mr_in)} fonti=${mr_s:--}"
}
stato_wifi() { # $1 = etichetta (avvio, risveglio=N, dopo-connessione); $2 = interfaccia (se no, quella managed)
    sw_if=${2:-$(wifi_if)}
    if [ -z "$sw_if" ]; then
        riga_wifi "STATO $1 interfaccia assente${SW_EXTRA:+ $SW_EXTRA}"
        return 0
    fi
    sw_l=$(esegui iw dev $sw_if link)
    sw_ip=$(ip -o -4 addr show dev $sw_if 2>/dev/null | sed -n 's/.* inet \([0-9.]*\).*/\1/p' | head -n 1)
    case "$sw_l" in
        "Connected to "*)
            sw_b=$(echo "$sw_l" | sed -n 's/^Connected to \([0-9a-fA-F:]*\).*/\1/p' | head -n 1)
            sw_f=$(echo "$sw_l" | sed -n 's/^[[:space:]]*freq: *\([0-9]*\).*/\1/p' | head -n 1)
            sw_s=$(echo "$sw_l" | sed -n 's/^[[:space:]]*signal: *\(-*[0-9]*\).*/\1/p' | head -n 1)
            echo "$sw_b ${sw_f:-?}" >$WIFI_ULTIMO
            riga_wifi "STATO $1 $sw_if collegato bssid=$sw_b freq=${sw_f:-?} segnale=${sw_s:-?} ip=${sw_ip:--}${SW_EXTRA:+ $SW_EXTRA}"
            ;;
        *"Not connected"*) riga_wifi "STATO $1 $sw_if scollegato ip=${sw_ip:--}${SW_EXTRA:+ $SW_EXTRA}" ;;
        *) riga_wifi "STATO $1 $sw_if non leggibile: $(echo "$sw_l" | head -n 1 | cut -c1-80)${SW_EXTRA:+ $SW_EXTRA}" ;;
    esac
}
# Eventi nl80211. Si tengono solo quelli utili alla diagnosi (niente scansioni); al massimo 40 righe ogni 60 s (il resto
# si conta). L'ora di "iw event -t" e' quella della lettura: se il tablet era sospeso gli eventi arrivano al risveglio.
wifi_eventi() {
    while :; do
        iw event -t 2>/dev/null | {
            we_fin=0
            we_n=0
            we_sc=0
            while IFS= read -r we_r; do
                we_t=${we_r%%: *}
                case "$we_t" in '' | *[!0-9.]*) continue ;; esac
                we_c=${we_r#*: }
                we_ifc=${we_c%% *}
                we_e=${we_c#*): }
                case "$we_e" in
                    "connected to "* | "failed to connect"* | "roamed"* | "disconnected"* | "deauth "* | "disassoc "* | "unprotected "* | "auth "* | "assoc"* | *"eacon loss"* | "timed out"*) ;;
                    *) continue ;;
                esac
                case "$we_e" in "auth "*"status: 0:"*) continue ;; esac # autenticazione riuscita: la dice gia' assoc
                we_s=${we_t%%.*}
                if [ $((we_s - we_fin)) -ge 60 ] || [ $((we_s - we_fin)) -lt 0 ]; then
                    [ $we_sc -eq 0 ] || riga_wifi "EVENTO scartati $we_sc eventi oltre il limite di 40 ogni 60 s"
                    we_fin=$we_s
                    we_n=0
                    we_sc=0
                fi
                if [ $we_n -ge 40 ]; then
                    we_sc=$((we_sc + 1))
                    continue
                fi
                we_n=$((we_n + 1))
                we_da=
                we_bs=
                we_mo=
                we_conn=0
                # motivo: "reason 3: testo" (deauth, disassoc) oppure "reason: 3: testo" (disconnected)
                case "$we_e" in
                    *"reason"*)
                        we_m=${we_e#*reason}
                        we_m=${we_m#:}
                        we_m=${we_m# }
                        we_mo="${we_m%%:*} (${we_m#*: })"
                        ;;
                esac
                set -- $we_e
                case "$we_e" in
                    "disconnected"*)
                        case "$we_e" in *"(by AP)"*) we_da=ap ;; *) we_da=locale ;; esac
                        ;;
                    "unprotected "* | "deauth "* | "disassoc "* | "auth "* | "assoc "*)
                        [ "$1" != unprotected ] || shift
                        # "<tipo> <mittente> -> <destinatario> ...": l'AP e' il mittente se non siamo noi
                        if [ "$3" = "->" ]; then
                            we_own=$(cat /sys/class/net/$we_ifc/address 2>/dev/null)
                            if [ "$2" = "$we_own" ]; then
                                we_da=locale
                                we_bs=$4
                            else
                                we_da=ap
                                we_bs=$2
                            fi
                        fi
                        case "$we_e" in "assoc "*"status: 0:"*) we_conn=1 ;; esac
                        ;;
                    "connected to "* | "roamed to "*)
                        we_bs=${we_e##* to }
                        we_bs=${we_bs%%[ ,]*}
                        we_conn=1
                        ;;
                esac
                we_f=?
                if read -r we_lb we_lf 2>/dev/null <$WIFI_ULTIMO; then
                    if [ -z "$we_bs" ] || [ "$we_bs" = "$we_lb" ]; then
                        we_f=$we_lf
                        [ -n "$we_bs" ] || we_bs=$we_lb
                    fi
                fi
                riga_wifi "EVENTO $we_ifc ${we_e%% *} ${we_da:+da=$we_da }${we_mo:+motivo=$we_mo }${we_bs:+bssid=$we_bs }freq=$we_f | $(echo "$we_e" | cut -c1-120) | iw=$we_t"
                if [ $we_conn = 1 ]; then
                    (
                        sleep 2
                        stato_wifi dopo-connessione $we_ifc
                    ) </dev/null &
                fi
            done
        }
        ev "wifi: iw event terminato, riprendo"
        sleep 2
    done
}
# Stato a ogni risveglio: "dmesg -W" (toybox, solo righe nuove) e' un lettore fermo che non tiene sveglio il tablet.
wifi_risvegli() {
    stato_wifi avvio
    while :; do
        dmesg -W 2>/dev/null | {
            wk_n=0
            wk_prec=0
            while IFS= read -r wk_r; do
                case "$wk_r" in *"PM: suspend exit"*) ;; *) continue ;; esac
                wk_n=$((wk_n + 1))
                wk_ora=$(cut -d. -f1 /proc/uptime)
                [ $((wk_ora - wk_prec)) -ge 5 ] || continue
                wk_prec=$wk_ora
                SW_EXTRA=$(motivo_risveglio)
                stato_wifi "risveglio=$wk_n"
                SW_EXTRA=
            done
        }
        ev "wifi: dmesg -W terminato, riprendo"
        sleep 2
    done
}
# <<< wifi
wifi_eventi &
wifi_risvegli &

# --- partizione e copia ---------------------------------------------------------------------------------
# Aggiunge a <dest>/<nome>-NNN.<ext> i byte [$4, $4+$5) di un file RAM ($3); passa al pezzo successivo oltre gli 8 MiB.
appendi() { # $1 = nome, $2 = estensione, $3 = file RAM, $4 = da (offset), $5 = quanti byte
    ap_d=$(dest)
    ap_k=1
    [ -f $RAM/dk-$1 ] && read -r ap_k <$RAM/dk-$1
    ap_f=$ap_d/$1-$(printf %03d $ap_k).$2
    if [ -f "$ap_f" ] && [ "$(stat -c %s "$ap_f")" -ge $PEZZO_DISCO ]; then
        ap_k=$((ap_k + 1))
        ap_f=$ap_d/$1-$(printf %03d $ap_k).$2
    fi
    echo $ap_k >$RAM/dk-$1
    tail -c +$(($4 + 1)) "$3" | head -c $5 >>"$ap_f"
}
# Flusso a pezzi (kmsg, logcat): copia tutto cio' che e' nuovo e toglie i pezzi finiti.
copia_pezzi() { # $1 = nome, $2 = estensione
    cp_cur=1
    cp_off=0
    [ -f $RAM/cp-$1 ] && read -r cp_cur cp_off <$RAM/cp-$1
    cp_seq=1
    [ -f $RAM/$1.seq ] && read -r cp_seq <$RAM/$1.seq
    while [ $cp_cur -le $cp_seq ]; do
        cp_f=$RAM/$1/$cp_cur
        if [ -f "$cp_f" ]; then
            cp_dim=$(stat -c %s "$cp_f")
            if [ "$cp_dim" -gt "$cp_off" ]; then
                appendi $1 $2 "$cp_f" $cp_off $((cp_dim - cp_off))
                cp_off=$cp_dim
            fi
            [ $cp_cur -lt $cp_seq ] || break
            rm -f "${cp_f:?}"
        else
            [ $cp_cur -lt $cp_seq ] || break
        fi
        cp_cur=$((cp_cur + 1))
        cp_off=0
    done
    echo "$cp_cur $cp_off" >$RAM/cp-$1
}
# File che cresce per aggiunta (foto.txt, nera.txt).
copia_file() { # $1 = nome (senza estensione), $2 = estensione
    cf_off=0
    [ -f $RAM/cf-$1 ] && read -r cf_off <$RAM/cf-$1
    cf_dim=$(stat -c %s $RAM/$1.$2 2>/dev/null || echo 0)
    if [ "$cf_dim" -lt "$cf_off" ]; then cf_off=0; fi
    if [ "$cf_dim" -gt "$cf_off" ]; then
        appendi $1 $2 $RAM/$1.$2 $cf_off $((cf_dim - cf_off))
        echo $cf_dim >$RAM/cf-$1
    fi
}
# Senza partizione la RAM e' limitata: ultimi 32 pezzi da 1 MiB per ciascuno dei due flussi (kmsg, logcat: 64 MiB),
# foto.txt al piu' 32 MiB (azzerato in fotografia), wifi.txt e nera.txt al piu' 4 MiB ciascuno: in tutto circa 104 MiB.
# >>> limita_ram
limita_ram() {
    for lr_n in kmsg logcat; do
        lr_s=0
        [ -f $RAM/$lr_n.seq ] && read -r lr_s <$RAM/$lr_n.seq
        lr_v=$((lr_s - 32))
        while [ $lr_v -ge 1 ] && [ -f $RAM/$lr_n/$lr_v ]; do
            rm -f "${RAM:?}/${lr_n:?}/${lr_v:?}"
            lr_v=$((lr_v - 1))
        done
    done
    # la cronaca del Wi-Fi e' piccola: se la partizione manca non cresce oltre 4 MiB
    [ "$(stat -c %s $RAM/wifi.txt 2>/dev/null || echo 0)" -lt 4194304 ] || : >$RAM/wifi.txt
    # anche il registro degli eventi del servizio: senza partizione (nessuno lo copia) non cresce oltre 4 MiB
    if [ -z "$(dest)" ] && [ "$(stat -c %s $RAM/nera.txt 2>/dev/null || echo 0)" -ge 4194304 ]; then : >$RAM/nera.txt; fi
}
# <<< limita_ram
# Spazio, in due passi. 1) L'avvio in corso non puo' usare piu' di meta' tetto: oltre, si tolgono i suoi pezzi piu'
# vecchi (mai i segnalibri). 2) Poi, se gli avvii in totale superano il tetto (o c'e' poco spazio libero), si
# cancella l'avvio vecchio piu' vecchio, uno alla volta (mai quello in corso). Cosi' un avvio che scrive troppo
# (LIV-01) consuma solo se stesso e agli avvii vecchi resta almeno meta' tetto.
# >>> potatura
potatura() {
    pt_d=$(dest)
    [ -n "$pt_d" ] || return 0
    pt_mt=$(cat $RAM/monte)
    pt_tetto=$((TETTO_MB * 1024))
    pt_meta=$((pt_tetto / 2))
    pt_cur=$(du -sk "$pt_d" 2>/dev/null | cut -f1)
    pt_giri=0
    while [ "${pt_cur:-0}" -gt $pt_meta ] && [ $pt_giri -lt 20 ]; do
        pt_giri=$((pt_giri + 1))
        pt_tolto=0
        for pt_n in logcat kmsg foto wifi nera; do
            pt_p=$(ls "$pt_d" 2>/dev/null | grep "^$pt_n-[0-9]*\." | sort | head -n 2)
            [ "$(echo "$pt_p" | wc -l)" -ge 2 ] || continue
            pt_p=$(echo "$pt_p" | head -n 1)
            ev "potatura: l'avvio in corso supera meta' del tetto (${pt_cur} KiB su ${pt_meta} KiB), tolgo $pt_p"
            rm -f "${pt_d:?}/${pt_p:?}"
            pt_tolto=1
        done
        [ $pt_tolto = 1 ] || break
        pt_cur=$(du -sk "$pt_d" 2>/dev/null | cut -f1)
    done
    while :; do
        pt_tot=$(du -sk $pt_mt/avvio-* 2>/dev/null | awk '{s += $1} END {print s + 0}')
        pt_lib=$(df -k $pt_mt 2>/dev/null | awk 'NR == 2 {print $4 + 0}')
        pt_vec=$(ls -d $pt_mt/avvio-* 2>/dev/null | sort | head -n 1)
        if [ -n "$pt_vec" ] && [ "$pt_vec" != "$pt_d" ] && { [ "$pt_tot" -gt $pt_tetto ] || [ "${pt_lib:-999999}" -lt 40960 ]; }; then
            ev "potatura: tolgo l'avvio piu' vecchio ${pt_vec##*/} (avvii ${pt_tot} KiB, tetto ${pt_tetto} KiB, liberi ${pt_lib:-?} KiB)"
            rm -rf "${pt_vec:?}"
            continue
        fi
        break
    done
}
# <<< potatura

# Trova e monta la partizione. La si cerca SOLO sul disco della chiavetta, cioe' quello che contiene la partizione
# con PARTUUID = androidboot.boot_part_uuid (la ESP). Una "chuwi-log" di qualunque altro disco non si guarda.
(
    if [ -z "$bpu" ]; then
        ev "partizione: manca androidboot.boot_part_uuid, solo RAM"
        exit 0
    fi
    bpu=$(echo "$bpu" | tr 'A-Z' 'a-z')
    dev=
    tentativi=0
    while [ -z "$dev" ] && [ $tentativi -lt 100 ]; do
        esp=
        for u in /sys/class/block/*/uevent; do
            d=${u%/uevent}
            n=${d##*/}
            case "$n" in loop* | zram* | dm-* | ram*) continue ;; esac
            if grep -qix "PARTUUID=$bpu" "$u" 2>/dev/null; then
                esp=$n
                break
            fi
        done
        if [ -n "$esp" ]; then
            l=$(readlink "/sys/class/block/$esp")
            l=${l%/*}
            disco=${l##*/}
            if [ -n "$disco" ] && [ "$disco" != "$esp" ]; then
                for u in /sys/class/block/$disco/$disco*/uevent; do
                    if grep -qx 'PARTNAME=chuwi-log' "$u" 2>/dev/null; then
                        d=${u%/uevent}
                        dev=${d##*/}
                        break
                    fi
                done
            fi
            if [ -z "$dev" ]; then
                ev "partizione: il disco di avvio ($disco) non ha la partizione chuwi-log: solo RAM"
                exit 0
            fi
        fi
        [ -n "$dev" ] || { tentativi=$((tentativi + 1)); sleep 3; }
    done
    if [ -z "$dev" ]; then
        ev "partizione: disco di avvio (PARTUUID $bpu) non trovato: solo RAM"
        exit 0
    fi
    ev "partizione: trovata chuwi-log ($dev) sul disco di avvio ($disco)"
    # Con la diagnosi accesa la stessa partizione la monta gia' lei (contesto SELinux diverso: un secondo
    # montaggio fallirebbe): si usa il suo punto di montaggio, aspettandolo.
    monte=
    prove=0
    while [ -z "$monte" ] && [ $prove -lt 60 ]; do
        monte=$(awk -v d="/dev/block/$dev" '$1 == d { print $2; exit }' /proc/mounts)
        [ -n "$monte" ] && break
        case "$cmdline" in
            *" chuwi.diagnosi=1 "*)
                ev "partizione: aspetto il montaggio della diagnosi (tentativo $prove)"
                sleep 5
                ;;
            *)
                mount -t ext4 -o nosuid,nodev,noexec,noatime,context=u:object_r:chuwi_nera_file:s0 "/dev/block/$dev" $PROPRIO 2>>$RAM/nera.txt
                grep -q " $PROPRIO " /proc/mounts && monte=$PROPRIO
                [ -n "$monte" ] || { ev "partizione: montaggio non riuscito (tentativo $prove)"; sleep 10; }
                ;;
        esac
        prove=$((prove + 1))
    done
    if [ -z "$monte" ]; then
        ev "partizione: non montata: solo RAM"
        exit 0
    fi
    # Contatore di avvio: l'orologio puo' essere sbagliato, il contatore no.
    cont=0
    [ -f $monte/contatore ] && read -r cont <$monte/contatore
    case "$cont" in '' | *[!0-9]*) cont=0 ;; esac
    for dd in $monte/avvio-*; do
        [ -d "$dd" ] || continue
        nn=${dd##*/avvio-}
        nn=${nn%%-*}
        case "$nn" in '' | *[!0-9]*) continue ;; esac
        [ $((10#$nn)) -le $cont ] || cont=$((10#$nn))
    done
    cont=$((cont + 1))
    echo $cont >$monte/contatore
    CONTATORE=$(printf %04d $cont)
    avvio=$monte/avvio-$CONTATORE-$(date '+%Y%m%d-%H%M%S')
    mkdir -p "$avvio" || { ev "partizione: impossibile creare $avvio: solo RAM"; exit 0; }
    echo "$CONTATORE" >$RAM/contatore
    echo "$monte" >$RAM/monte
    echo "$avvio" >$RAM/dest
    ev "partizione: montata in $monte, registrazione in $avvio (avvio numero $cont, tetto ${TETTO_MB} MiB)"
) &

# Copia in continuo, sync ogni 15 s, potatura ogni 60 s.
(
    giro=0
    while :; do
        if [ -n "$(dest)" ]; then
            copia_pezzi kmsg log
            copia_pezzi logcat log
            copia_file foto txt
            copia_file wifi txt
            copia_file nera txt
            [ $((giro % 3)) -ne 0 ] || sync
            [ $((giro % 12)) -ne 0 ] || potatura
        fi
        limita_ram
        giro=$((giro + 1))
        sleep 5
    done
) &

# --- segnalibro --------------------------------------------------------------------------------------------
# L'app (riquadro nelle impostazioni rapide, SegnalibroActivity) scrive nel logcat righe con l'etichetta
# ChuwiSegnalibro: "SEGNALIBRO <N> INIZIO", poi "SEGNALIBRO <N> FASE2 file=<WAV dell'app> comunicazione=<WAV>" (dopo le sue due
# registrazioni da 10 s dall'HAL: sorgente MIC e sorgente VOICE_COMMUNICATION in MODE_IN_COMMUNICATION),
# oppure "... ERRORE ...". Il servizio le legge qui (nessuna regola SELinux in piu': e' un semplice logcat).
scegli_ingresso() { # primo dispositivo di registrazione ALSA: SC_CARD, SC_DEV
    SC_CARD=0
    SC_DEV=0
    sc_x=$(ls /dev/snd 2>/dev/null | sed -n 's/^pcmC\([0-9]*\)D\([0-9]*\)c$/\1:\2/p' | sort -t: -k1n -k2n | head -n 1)
    if [ -n "$sc_x" ]; then
        SC_CARD=${sc_x%:*}
        SC_DEV=${sc_x#*:}
    fi
}
cartella_segnalibro() { # $1 = N: stampa (e crea) la cartella
    cs_f=$RAM/seg.$1
    if [ -f $cs_f ]; then cat $cs_f; return; fi
    cs_b=$(dest)
    [ -n "$cs_b" ] || cs_b=$RAM
    cs_d=$cs_b/segnalibro-$1
    cs_i=1
    while [ -e "$cs_d" ]; do
        cs_i=$((cs_i + 1))
        cs_d=$cs_b/segnalibro-$1-$cs_i
    done
    mkdir -p "$cs_d"
    echo "$cs_d" >$cs_f
    echo "$cs_d"
}
fase2() { # $1 = N, $2 = WAV dell'app (sorgente MIC), $3 = WAV dell'app (comunicazione vocale)
    f2_d=$(cartella_segnalibro $1)
    ev "segnalibro $1: fase 2, registro dal dispositivo"
    echo "chuwi-nera: SEGNALIBRO $1 FASE2 (registrazione diretta dal dispositivo)" >/dev/kmsg 2>/dev/null
    scegli_ingresso
    f2_ok=0
    f2_t=1
    while [ $f2_t -le 4 ]; do
        timeout 20 tinycap "$f2_d/diretto.wav" -D $SC_CARD -d $SC_DEV -c 2 -r 48000 -b 16 -T 10 >"$f2_d/tinycap.txt" 2>&1
        f2_rc=$?
        echo "tentativo $f2_t: scheda $SC_CARD dispositivo $SC_DEV, 48000 Hz, 2 canali, 16 bit: codice $f2_rc" >>"$f2_d/nota.txt"
        if [ $f2_rc = 0 ] && [ -s "$f2_d/diretto.wav" ]; then
            f2_ok=1
            break
        fi
        # dispositivo occupato (l'HAL non l'ha ancora chiuso): si annota e si riprova
        f2_t=$((f2_t + 1))
        sleep 1
    done
    [ $f2_ok = 1 ] || ev "segnalibro $1: tinycap non e' riuscito (vedere nota.txt e tinycap.txt)"
    # WAV dell'app (registrati dall'HAL). L'app li ha chiusi prima di scrivere FASE2.
    if [ -n "$2" ] && [ -s "$2" ]; then
        cp "$2" "$f2_d/app-hal.wav"
    else
        echo "WAV dell'app non trovato: '$2'" >>"$f2_d/nota.txt"
    fi
    if [ -n "$3" ] && [ -s "$3" ]; then
        cp "$3" "$f2_d/app-comunicazione.wav"
    else
        echo "WAV dell'app (comunicazione) non trovato: '$3'" >>"$f2_d/nota.txt"
    fi
    fotografia completa >"$f2_d/fotografia.txt" 2>&1
    dmesg 2>&1 | tail -n 400 >"$f2_d/dmesg-recente.txt"
    logcat -d -b all -v threadtime -v year -v zone -t 5000 2>&1 | grep -iE "audio|alsa|tinyalsa|record|underrun|overrun|xrun|chuwi" | tail -n 800 >"$f2_d/logcat-audio-recente.txt"
    ev "segnalibro $1: finito ($f2_d)"
    sync
}
gestisci_marcatore() { # una riga di "logcat -v brief"
    gm_m=${1#*): }
    set -- $gm_m
    [ "$1" = SEGNALIBRO ] || return 0
    gm_n=$2
    gm_t=$3
    case "$gm_n" in '' | *[!0-9]*) return 0 ;; esac
    gm_k="$gm_n-$gm_t"
    grep -qx "$gm_k" $RAM/seg-fatti 2>/dev/null && return 0
    echo "$gm_k" >>$RAM/seg-fatti
    gm_d=$(cartella_segnalibro $gm_n)
    echo "$gm_m" >>"$gm_d/marcatori.txt"
    case "$gm_t" in
        INIZIO)
            ev "segnalibro $gm_n: inizio ($gm_d)"
            echo "chuwi-nera: SEGNALIBRO $gm_n INIZIO $(date '+%F %T')" >/dev/kmsg 2>/dev/null
            # a meta' di ognuna delle due registrazioni dell'app (5 s e 16 s dall'inizio): cosa ha aperto l'HAL
            # (formato, frequenza, stato dei flussi)
            (
                gm_prima=0
                for gm_dopo in 5 16; do
                    sleep $((gm_dopo - gm_prima))
                    gm_prima=$gm_dopo
                    {
                        echo "=== durante la registrazione dell'app ($gm_dopo s) $(date '+%F %T') ==="
                        for gm_p in /proc/asound/card[0-9]*/pcm*/sub*; do
                            [ -d "$gm_p" ] || continue
                            echo "--- $gm_p/status"
                            cat $gm_p/status 2>&1
                            echo "--- $gm_p/hw_params"
                            cat $gm_p/hw_params 2>&1
                        done
                        echo "--- processi audio"
                        ps -A 2>/dev/null | grep -iE "audio|tinycap" | head -n 10
                    } >>"$gm_d/durante-app.txt" 2>&1
                done
            ) &
            ;;
        FASE2)
            gm_file=
            gm_com=
            for gm_w in $gm_m; do
                case "$gm_w" in
                    file=*) gm_file=${gm_w#file=} ;;
                    comunicazione=*) gm_com=${gm_w#comunicazione=} ;;
                esac
            done
            fase2 $gm_n "$gm_file" "$gm_com" &
            ;;
        ERRORE*) ev "segnalibro $gm_n: errore dell'app: $gm_m" ;;
    esac
}
(
    while :; do
        logcat -b main -v brief -s $TAG:I 2>/dev/null | while IFS= read -r riga; do
            gestisci_marcatore "$riga"
        done
        sleep 2
    done
) &

wait
