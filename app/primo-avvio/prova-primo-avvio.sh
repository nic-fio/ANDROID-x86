#!/usr/bin/env bash
# Prova ripetibile della maschera di primo avvio (binario 4-D, fase 4.4) in QEMU. Da lanciare sul server come
# utente nicfio. Ultima riga: "PRIMO AVVIO: SI" oppure "PRIMO AVVIO: NO (<motivo>)". Uscita 0 = si', 1 = no, 2 = uso errato.
set -uo pipefail
PATH=$PATH:/usr/sbin:/sbin

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
DIR=$(dirname "$(readlink -f "$0")")
UI=$DIR/prova/ui.py
[ -f "$UI" ] || UI=$DIR/ui.py
PORTA=${QEMU_PORTA_ADB:-5593}
PRODOTTI=""
LIVE=""
MODI=""
USA_VM=0
APK=""
LINGUA="Italiano (Italia)"
FUSO_ID=Europe/Rome

usage() {
    cat <<'EOF'
uso: prova-primo-avvio.sh --prodotti DIR [opzioni]
     prova-primo-avvio.sh --live IMMAGINE [opzioni]
     prova-primo-avvio.sh --help

Avvia in QEMU (avvio-qemu.sh, dischi sempre puliti: overlay cancellati allo spegnimento) un'immagine che
contiene la maschera di primo avvio (compilata con CHUWI_PRIMO_AVVIO=1) e prova, per ogni modo, tutto il percorso.
Per ogni modo, partendo da dati puliti:
  1. la maschera compare (e' l'attivita' in primo piano), in inglese, con lo schermo salvato;
  2. si sceglie la lingua "Italiano (Italia)" (il resto lo propone da solo: tastiera italiana, fuso di Roma) e
     si controllano i testi in italiano, la tastiera e il fuso proposti; schermo salvato;
  3. si conferma; si controlla: persist.sys.locale = it-IT e system_locales, persist.sys.timezone =
     Europe/Rome, ora del tablet = ora di Roma, DEVICE_PROVISIONED e USER_SETUP_COMPLETE = 1, la maschera si e'
     disattivata, in primo piano c'e' il launcher, la disposizione della tastiera fisica (input-manager-state.xml),
     le Impostazioni in italiano, la tastiera a schermo (sottotipo italiano) e, con il monitor di QEMU,
     un tasto vero (il tasto a destra della L) che nella disposizione italiana scrive "ò";
  4. si riavvia il framework (stop/start) e si controlla che la maschera non ricompaia;
  5. nessun crash o ANR nel registro di sistema, nessun "avc: denied" dell'app (tutti i rifiuti sono elencati).
Modi (--modo, predefinito: tutti):
  tocco    tutto con il tocco (input tap/swipe)
  mouse    mouse (input mouse tap/scroll) e tastiera (Tab, Invio) senza tocco
  salta    "Salta": resta inglese e UTC, il dispositivo risulta configurato
Con --live l'immagine e' un'immagine disco della live (live/crea-immagine-live.sh, avvio UEFI da chiavetta
virtuale): si prova solo il modo "tocco" e poi si riavvia l'intera VM per documentare che nella live
(dati in RAM) la maschera ricompare a ogni avvio.

  --prodotti DIR   cartella dei prodotti (out/target/product/<nome>), copiata in una cartella propria
  --live IMG       immagine live
  --porta P        porta adb locale di QEMU (predefinita 5593; QEMU_PORTA_ADB)
  --modo M         tocco | mouse | salta | tutti
  --usa-vm         non avvia nulla: usa la VM gia' accesa sulla porta, installa l'APK (--apk) e lancia la maschera
                   a mano dopo aver azzerato gli indicatori (per mettere a punto la prova su un'immagine senza maschera)
  --apk FILE       APK di PrimoAvvio da installare (solo con --usa-vm; senza, si usa quello gia' nell'immagine)
  --registri DIR   cartella dei registri (predefinita: log/prova-primo-avvio-<data>)
Uscite: registri, schermate (.png), dumpsys e logcat in quella cartella.
EOF
}

while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --prodotti) PRODOTTI=$2; shift 2 ;;
        --live) LIVE=$2; shift 2 ;;
        --porta) PORTA=$2; shift 2 ;;
        --modo) MODI=$2; shift 2 ;;
        --usa-vm) USA_VM=1; shift ;;
        --apk) APK=$2; shift 2 ;;
        --registri) D=$2; shift 2 ;;
        *) echo "prova-primo-avvio.sh: argomento sconosciuto: $1 (provare --help)" >&2; exit 2 ;;
    esac
done
[ -n "$PRODOTTI$LIVE" ] || [ "$USA_VM" -eq 1 ] || { echo "prova-primo-avvio.sh: serve --prodotti, --live o --usa-vm (provare --help)" >&2; exit 2; }
case ${MODI:-tutti} in
    tutti) if [ -n "$LIVE" ]; then MODI="tocco"; else MODI="tocco mouse salta"; fi ;;
    tocco | mouse | salta) ;;
    *) echo "prova-primo-avvio.sh: modo sconosciuto: $MODI" >&2; exit 2 ;;
esac

D=${D:-$LOG/prova-primo-avvio-$(date +%F-%H%M%S)}
mkdir -p "$D"
REG=$D/prova.log
SER=127.0.0.1:$PORTA
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "PRIMO AVVIO: NO (adb non trovato)"; exit 1; }
PIDFILE=$LOG/prova-primo-avvio-$PORTA.pid
export QEMU_PORTA_ADB=$PORTA QEMU_PIDFILE=$PIDFILE
RUN=$LOG/avvio-qemu-$PORTA.run
AVVIO=$LAVORO/script/prove/avvio-qemu.sh
[ -x "$AVVIO" ] || AVVIO=$DIR/../../script/prove/avvio-qemu.sh

PROBLEMI=()
say() { echo "$1" | tee -a "$REG"; }
problema() { PROBLEMI+=("$1"); say "PROBLEMA: $1"; }
# adb: testo; se il server adb (condiviso con altre prove sul server) perde la VM si riconnette e riprova
A() {
    local o r i
    for i in 1 2 3; do
        o=$(timeout 60 "$ADB" -s "$SER" "$@" 2>&1); r=$?
        case $o in
            *"not found"* | *offline* | *"no devices"*) timeout 20 "$ADB" connect "$SER" >/dev/null 2>&1; sleep 2 ;;
            *) printf '%s\n' "$o"; return $r ;;
        esac
    done
    printf '%s\n' "$o"
    return 1
}
S() { A shell "$@" | tr -d '\r'; }
shot() {
    timeout 20 "$ADB" connect "$SER" >/dev/null 2>&1 || true
    timeout 60 "$ADB" -s "$SER" exec-out screencap -p >"$D/$1.png" 2>/dev/null || true
    say "schermata: $D/$1.png"
}
ferma() { [ "$USA_VM" -eq 1 ] && return 0; QEMU_PORTA_ADB=$PORTA QEMU_PIDFILE=$PIDFILE "$AVVIO" --ferma >/dev/null 2>&1 || true; }
trap 'ferma' EXIT

# attivita' in primo piano; la riga topResumedActivity manca in certi momenti (dopo stop/start), ripiego su "Resumed:"
top() { S "dumpsys activity activities" | sed -n 's/.*\(topResumedActivity=\|Resumed: \)ActivityRecord{[^ ]* [^ ]* \([^ ]*\) .*/\2/p' | head -n 1; }
dump() { S "uiautomator dump /sdcard/u.xml" >/dev/null 2>&1 || true; A shell "cat /sdcard/u.xml" 2>/dev/null | tr -d '\r' >"$D/ui.xml"; }
# uiq <comando> [argomenti]: domande sull'ultimo dump dell'interfaccia (vedi prova/ui.py)
uiq() { local c=$1; shift; python3 -I "$UI" "$c" "$D/ui.xml" "$@" 2>/dev/null; }

attendi_boot() { # attendi_boot <secondi>
    local t=$1 i
    for ((i = 0; i < t; i++)); do
        [ "$(S getprop sys.boot_completed 2>/dev/null || true)" = 1 ] && return 0
        sleep 1
    done
    return 1
}

avvia_vm() { # avvia_vm <nome>
    ferma
    local log=$D/avvio-$1.log
    if [ -n "$LIVE" ]; then
        QEMU_DISCO_TIPO=usb QEMU_MEM=${QEMU_MEM:-4096} "$AVVIO" --disco "$LIVE" --uefi 420 >"$log" 2>&1 || true
    else
        "$AVVIO" "$PRODOTTI" 300 >"$log" 2>&1 || true
    fi
    if [ "$(tail -n 1 "$log")" != "AVVIO: SI" ]; then
        problema "$1: la VM non e' partita ($(tail -n 1 "$log"); registro $log)"
        return 1
    fi
    timeout 40 "$ADB" -s "$SER" root >/dev/null 2>&1 || true
    sleep 3
    timeout 40 "$ADB" connect "$SER" >/dev/null 2>&1 || true
    A wait-for-device >/dev/null 2>&1 || true
    return 0
}

# Attende che l'attivita' in primo piano contenga il testo (o non lo contenga, con "!").
attendi_top() { # attendi_top <modello> <secondi> ; modello preceduto da ! = assenza
    local m=$1 t=$2 i cur neg=0
    case $m in '!'*) neg=1; m=${m#!} ;; esac
    for ((i = 0; i < t; i++)); do
        cur=$(top || true)
        if [ "$neg" -eq 0 ]; then case $cur in *$m*) return 0 ;; esac; else case $cur in *$m* | "") ;; *) return 0 ;; esac; fi
        sleep 1
    done
    return 1
}

tocca() { # tocca <modo> x y
    case $1 in mouse) S "input mouse tap $2 $3" >/dev/null || true ;; *) S "input tap $2 $3" >/dev/null || true ;; esac
}

# Sceglie la lingua nella finestra a elenco: apre lo Spinner, scorre finche' trova il testo, lo tocca.
scegli_lingua() { # scegli_lingua <modo>
    local modo=$1 xy x y i l lx ly1 ly2
    dump
    xy=$(uiq find id spinner_language) || { problema "$modo: lo Spinner della lingua non e' sullo schermo"; return 1; }
    read -r x y <<<"$xy"
    if [ "$modo" = mouse ]; then
        tocca mouse "$x" "$y"
    else
        tocca tocco "$x" "$y"
    fi
    sleep 1.5
    for ((i = 0; i < 60; i++)); do
        dump
        if xy=$(uiq find text "$LINGUA"); then
            read -r x y <<<"$xy"
            tocca "$modo" "$x" "$y"
            sleep 1.5
            return 0
        fi
        l=$(uiq lista) || { problema "$modo: la finestra con l'elenco delle lingue non si e' aperta"; return 1; }
        read -r lx ly1 ly2 <<<"$l"
        local h=$((ly2 - ly1))
        if [ "$modo" = mouse ]; then
            S "input mouse scroll $lx $(((ly1 + ly2) / 2)) --axis VSCROLL,-4" >/dev/null || true
        else
            S "input swipe $lx $((ly1 + h * 8 / 10)) $lx $((ly1 + h * 2 / 10)) 250" >/dev/null || true
        fi
        sleep 0.6
    done
    problema "$modo: la lingua \"$LINGUA\" non e' nell'elenco"
    return 1
}

# Porta il fuoco sul nodo indicato con Tab (solo tastiera); fallisce dopo 15 tentativi.
fuoco_su() { # fuoco_su <id>
    local i f
    for ((i = 0; i < 15; i++)); do
        dump
        f=$(uiq focused || true)
        [ "$f" = "$1" ] && return 0
        S "input keyevent KEYCODE_TAB" >/dev/null || true
        sleep 0.5
    done
    return 1
}

raccogli() { # raccogli <nome>: dumpsys e registri utili
    S "dumpsys input" >"$D/$1-dumpsys-input.txt" 2>&1 || true
    S "dumpsys input_method" >"$D/$1-dumpsys-ime.txt" 2>&1 || true
    S "cat /data/system/input-manager-state.xml" >"$D/$1-input-manager-state.xml" 2>&1 || true
    S "logcat -d -b all" >"$D/$1-logcat.txt" 2>&1 || true
    S "dmesg" >"$D/$1-dmesg.txt" 2>&1 || true
}

controlla_registri() { # controlla_registri <nome>
    local n=$1 f="$D/$1-logcat.txt" avc tot
    if grep -E "FATAL EXCEPTION|ANR in |Process: org.chuwiandroid.primoavvio.*died|Force finishing activity org.chuwiandroid" "$f" "$D/$n-dmesg.txt" >"$D/$n-crash.txt" 2>/dev/null; then
        problema "$n: crash o ANR nel registro ($(head -n 1 "$D/$n-crash.txt" | cut -c1-160))"
    else
        say "$n: nessun crash o ANR nel registro"
    fi
    cat "$f" "$D/$n-dmesg.txt" | grep -E "avc: +denied" | sort -u >"$D/$n-avc.txt" || true
    tot=$(wc -l <"$D/$n-avc.txt")
    avc=$(grep -ciE "app=org.chuwiandroid|primoavv" "$D/$n-avc.txt" || true)
    say "$n: rifiuti SELinux diversi: $tot (dell'app: $avc); elenco in $D/$n-avc.txt"
    if [ "${avc:-0}" -gt 0 ]; then
        problema "$n: $avc rifiuti SELinux che riguardano l'app ($(grep -iE 'app=org.chuwiandroid|primoavv' "$D/$n-avc.txt" | head -n 1 | cut -c1-200))"
    fi
}

verifica_scelte() { # verifica_scelte <nome> <lingua attesa> <fuso atteso>
    local n=$1 lin=$2 fus=$3 v
    v=$(S "getprop persist.sys.locale")
    say "$n: persist.sys.locale=$v"
    case $v in
        "$lin"*) ;;
        "") [ "$lin" = en ] || problema "$n: persist.sys.locale e' vuoto, atteso '$lin'" ;; # inglese = predefinito, nessuna proprieta'
        *) problema "$n: persist.sys.locale e' '$v', atteso '$lin'" ;;
    esac
    v=$(S "settings get system system_locales")
    say "$n: system_locales=$v"
    case $v in null | "") say "$n: (system_locales vuoto: la lingua sta in persist.sys.locale e nella configurazione)" ;; "$lin"* | *"$lin"*) ;; *) problema "$n: system_locales e' '$v', atteso '$lin'" ;; esac
    v=$(S "getprop persist.sys.timezone")
    say "$n: persist.sys.timezone=$v"
    [ "$v" = "$fus" ] || problema "$n: persist.sys.timezone e' '$v', atteso '$fus'"
    for k in "global device_provisioned" "secure user_setup_complete"; do
        v=$(S "settings get $k")
        say "$n: $k=$v"
        [ "$v" = 1 ] || problema "$n: $k e' '$v', atteso 1"
    done
    v=$(S "settings get global auto_time_zone")
    say "$n: auto_time_zone=$v"
    [ "$v" = 0 ] || problema "$n: auto_time_zone e' '$v', atteso 0"
    # l'ora: quella del tablet (data/ora, fuso) contro quella di Roma / UTC calcolata dal server
    local hh_ora hh_att
    hh_ora=$(S "date +%H")
    hh_att=$(TZ=$fus date +%H)
    say "$n: ora del tablet $(S date) ; ora attesa nel fuso $fus: $hh_att"
    [ "$hh_ora" = "$hh_att" ] || problema "$n: ora del tablet ($hh_ora) diversa da quella attesa nel fuso $fus ($hh_att)"
    v=$(S "dumpsys package org.chuwiandroid.primoavvio" | grep -A4 -i "disabledComponents" | tr -d ' \n' || true)
    say "$n: componenti disattivati: ${v:-nessuno}"
    case $v in *PrimoAvvioActivity*) ;; *) problema "$n: la maschera non si e' disattivata" ;; esac
}

prova_modo() { # prova_modo <modo>
    local modo=$1 n=$1 xy x y v
    say "=== modo: $modo"
    if [ "$USA_VM" -eq 1 ]; then
        if [ -n "$APK" ]; then A install -r "$APK" >"$D/$n-install.txt" 2>&1 || { problema "$n: installazione dell'APK non riuscita"; return 1; }; fi
        S "pm enable org.chuwiandroid.primoavvio/.PrimoAvvioActivity; settings put global device_provisioned 0; settings put secure user_setup_complete 0; setprop persist.sys.timezone UTC" >/dev/null || true
        S "am force-stop org.chuwiandroid.primoavvio; input keyevent KEYCODE_HOME; sleep 1; wm dismiss-keyguard; am start -n org.chuwiandroid.primoavvio/.PrimoAvvioActivity" >/dev/null || true
    else
        avvia_vm "$n" || return 1
    fi
    S "logcat -c" >/dev/null 2>&1 || true
    # 1. la maschera compare
    if ! attendi_top org.chuwiandroid.primoavvio 90; then
        problema "$n: la maschera non e' in primo piano dopo l'avvio (in primo piano: $(top || echo ?))"
        shot "$n-01-non-maschera"
        raccogli "$n"
        return 1
    fi
    say "$n: la maschera e' in primo piano ($(top))"
    v=$(S "settings get global device_provisioned"); say "$n: device_provisioned prima della scelta=$v"
    [ "$v" = 0 ] || [ "$v" = null ] || problema "$n: device_provisioned e' '$v' prima della scelta (atteso 0)"
    sleep 2
    dump
    say "$n: testi iniziali: $(uiq testi | cut -c1-300)"
    uiq find text Welcome >/dev/null || problema "$n: la maschera non e' in inglese all'inizio (manca 'Welcome')"
    shot "$n-01-maschera"

    if [ "$modo" = salta ]; then
        xy=$(uiq find id button_skip) || { problema "$n: manca il pulsante Salta"; return 1; }
        read -r x y <<<"$xy"
        tocca tocco "$x" "$y"
    else
        # 2. lingua
        scegli_lingua "$modo" || { shot "$n-02-errore"; raccogli "$n"; return 1; }
        dump
        say "$n: testi dopo la scelta: $(uiq testi | cut -c1-400)"
        shot "$n-02-scelte"
        uiq find text Benvenuto >/dev/null || problema "$n: dopo la scelta il titolo non e' 'Benvenuto'"
        uiq find ci Continua >/dev/null || problema "$n: dopo la scelta manca il pulsante 'Continua'"
        local tastiera fuso_txt
        tastiera=$(python3 -I - "$D/ui.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
ns = list(ET.parse(sys.argv[1]).getroot().iter("node"))
for i, n in enumerate(ns):
    if n.get("resource-id", "").endswith("spinner_keyboard"):
        for c in ns[i + 1:i + 3]:
            if c.get("text"):
                print(c.get("text")); break
PY
)
        fuso_txt=$(python3 -I - "$D/ui.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
ns = list(ET.parse(sys.argv[1]).getroot().iter("node"))
for i, n in enumerate(ns):
    if n.get("resource-id", "").endswith("spinner_timezone"):
        for c in ns[i + 1:i + 3]:
            if c.get("text"):
                print(c.get("text")); break
PY
)
        say "$n: tastiera proposta: '$tastiera'; fuso proposto: '$fuso_txt'"
        case $tastiera in *Ital*) ;; *) problema "$n: la tastiera proposta non e' italiana ('$tastiera')" ;; esac
        case $fuso_txt in *Roma*) ;; *) problema "$n: il fuso proposto non e' Roma ('$fuso_txt')" ;; esac
        # 3. conferma
        if [ "$modo" = mouse ]; then
            # Tab fino al pulsante e Invio: nessun tocco
            if fuoco_su button_confirm; then
                S "input keyevent KEYCODE_ENTER" >/dev/null || true
            else
                problema "$n: con Tab il fuoco non arriva al pulsante Continua"
                xy=$(uiq find id button_confirm) && { read -r x y <<<"$xy"; tocca mouse "$x" "$y"; }
            fi
        else
            xy=$(uiq find id button_confirm) || { problema "$n: manca il pulsante Continua"; return 1; }
            read -r x y <<<"$xy"
            tocca tocco "$x" "$y"
        fi
    fi
    # 4. fine della maschera
    if ! attendi_top '!org.chuwiandroid.primoavvio' 60; then
        problema "$n: la maschera e' ancora in primo piano 60 secondi dopo la conferma"
        shot "$n-03-bloccata"
        raccogli "$n"
        return 1
    fi
    sleep 3
    say "$n: in primo piano dopo la conferma: $(top)"
    case $(top) in *auncher*) ;; *) problema "$n: dopo la conferma non c'e' il launcher ($(top))" ;; esac
    shot "$n-03-home"
    if [ "$modo" = salta ]; then
        verifica_scelte "$n" en UTC
    else
        verifica_scelte "$n" it "$FUSO_ID"
        verifica_tastiera_fisica "$n"
        verifica_italiano "$n"
        [ "$modo" != tocco ] || verifica_tasto_vero "$n"
    fi
    # 5. non ricompare dopo il riavvio del framework
    S "stop; sleep 3; start" >/dev/null 2>&1 || true
    sleep 5
    timeout 60 "$ADB" connect "$SER" >/dev/null 2>&1 || true
    A wait-for-device >/dev/null 2>&1 || true
    if ! attendi_boot 120; then problema "$n: dopo stop/start il sistema non torna operativo"; else
        for _ in $(seq 60); do [ -n "$(top || true)" ] && break; sleep 1; done
        sleep 5
        S "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null 2>&1 || true
        sleep 2
        say "$n: in primo piano dopo stop/start: $(top)"
        case $(top) in *primoavvio*) problema "$n: la maschera e' ricomparsa dopo il riavvio del framework" ;; esac
        shot "$n-04-dopo-riavvio-framework"
    fi
    raccogli "$n"
    controlla_registri "$n"
}

verifica_tastiera_fisica() { # verifica_tastiera_fisica <nome>
    local n=$1 f
    f=$(S "cat /data/system/input-manager-state.xml" 2>&1 | tr -d '\000' || true)  # file binario (ABX)
    echo "$f" >"$D/$n-input-manager-state.xml"
    say "$n: input-manager-state.xml: $(echo "$f" | tr -d '\n' | cut -c1-500)"
    if echo "$f" | grep -q GLOBAL_OVERRIDE_KEY && echo "$f" | grep -qiE "ital|it_IT|_it"; then
        say "$n: tastiera fisica: disposizione italiana forzata (GLOBAL_OVERRIDE_KEY)"
    else
        problema "$n: input-manager-state.xml non contiene la disposizione italiana forzata"
    fi
}

verifica_italiano() { # verifica_italiano <nome>: Impostazioni in italiano e tastiera a schermo
    local n=$1
    S "am start -a android.settings.SETTINGS" >/dev/null || true
    sleep 4
    dump
    say "$n: testi delle Impostazioni: $(uiq testi | cut -c1-300)"
    if uiq find contiene "Impostazioni" >/dev/null || uiq find contiene "Rete" >/dev/null || uiq find contiene "Sistema" >/dev/null; then
        say "$n: le Impostazioni sono in italiano"
    else
        problema "$n: le Impostazioni non risultano in italiano"
    fi
    shot "$n-05-impostazioni"
    # tastiera a schermo: campo di ricerca delle Impostazioni, poi il sottotipo scelto dal sistema
    local xy x y
    if xy=$(uiq find contiene "Cerca"); then
        read -r x y <<<"$xy"
        S "input tap $x $y" >/dev/null || true
        sleep 3
        S "dumpsys input_method" >"$D/$n-dumpsys-ime.txt" 2>&1 || true
        local st
        st=$(grep -o "mSubtypeName=[A-Za-z]*" "$D/$n-dumpsys-ime.txt" | sort | uniq -c | tr -s ' ' | tr '\n' ';')
        say "$n: sottotipi abilitati della tastiera a schermo: ${st:-?}"
        if echo "$st" | grep -q "mSubtypeName=Italiano" && ! echo "$st" | grep -q "mSubtypeName=English"; then
            say "$n: la tastiera a schermo segue la lingua: solo il sottotipo italiano e' abilitato"
        else
            problema "$n: la tastiera a schermo non risulta italiana ($st)"
        fi
        shot "$n-06-tastiera-schermo"
        S "input keyevent KEYCODE_BACK; input keyevent KEYCODE_BACK; input keyevent KEYCODE_HOME" >/dev/null || true
    else
        say "$n: campo di ricerca non trovato: tastiera a schermo non verificata (annotato)"
    fi
}

# Tasto vero dal monitor di QEMU (tastiera PS/2 virtuale): il tasto a destra della L (in QEMU "semicolon")
# scrive ";" nella disposizione americana e "ò" in quella italiana. Cerca un campo di testo (Impostazioni).
verifica_tasto_vero() { # verifica_tasto_vero <nome>
    local n=$1 mon=$RUN/monitor.sock xy x y t
    [ -S "$mon" ] || { say "$n: monitor di QEMU non disponibile: tasto vero non provato"; return 0; }
    S "am start -a android.settings.SETTINGS" >/dev/null || true
    sleep 3
    dump
    if xy=$(uiq find contiene "Cerca"); then
        read -r x y <<<"$xy"
        S "input tap $x $y" >/dev/null || true
        sleep 2
        python3 -I - "$mon" "sendkey semicolon" <<'PY' >/dev/null 2>&1 || true
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.settimeout(2)
time.sleep(0.2)
try: s.recv(4096)
except Exception: pass
s.send((sys.argv[2] + "\n").encode()); time.sleep(0.5)
PY
        sleep 2
        dump
        t=$(uiq testi)
        say "$n: dopo il tasto vero i testi sono: $(echo "$t" | cut -c1-200)"
        shot "$n-07-tasto-vero"
        if echo "$t" | grep -q "ò"; then
            say "$n: il tasto fisico scrive 'ò': disposizione italiana attiva"
        else
            problema "$n: il tasto fisico a destra della L non ha scritto 'ò'"
        fi
        S "input keyevent KEYCODE_BACK; input keyevent KEYCODE_BACK; input keyevent KEYCODE_HOME" >/dev/null || true
    else
        say "$n: campo di ricerca non trovato: tasto vero non provato"
    fi
}

for m in $MODI; do
    prova_modo "$m" || true
    [ "$USA_VM" -eq 1 ] || ferma
done

if [ -n "$LIVE" ]; then
    say "=== live: secondo avvio della stessa immagine (dati in RAM)"
    if avvia_vm "live-secondo"; then
        if attendi_top org.chuwiandroid.primoavvio 90; then
            say "live: ALLA SECONDA ACCENSIONE LA MASCHERA RICOMPARE (dati in RAM: lo stato non sopravvive allo spegnimento)"
        else
            say "live: alla seconda accensione la maschera NON ricompare (in primo piano: $(top))"
        fi
        shot "live-secondo-avvio"
    fi
fi

say "registri: $D"
if [ "${#PROBLEMI[@]}" -eq 0 ]; then
    echo "PRIMO AVVIO: SI"
    exit 0
fi
echo "PRIMO AVVIO: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri $((${#PROBLEMI[@]} - 1)) problemi})"
exit 1
