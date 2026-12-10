#!/usr/bin/env bash
# Funzioni comuni delle prove che aprono una pagina nel browser dell'immagine, Firefox ufficiale (org.mozilla.firefox,
# GeckoView) da R-A8 (binario A10, punto 1). Si include con "source" (non si lancia).
#
# Perche': Chromium si pilotava con /data/local/tmp/chrome-command-line (--use-fake-ui-for-media-stream,
# --autoplay-policy=no-user-gesture-required); Firefox non legge righe di comando. I permessi del microfono e della
# fotocamera e l'autoplay si concedono con le preferenze del profilo: un user.js nella cartella del profilo
# (/data/data/<pacchetto>/files/mozilla/<casuale>.default), che Gecko legge a ogni avvio. Serve root (adb root, build
# userdebug) e il profilo deve esistere (si crea al primo avvio: firefox_prefs_scrivi lo avvia una volta da se').
# Dopo la prova firefox_prefs_togli rimette a posto il profilo (utile sul tablet vero). Limite: toglie dal prefs.js ogni valore di
# quelle preferenze, anche se l'utente li aveva messi a mano prima della prova.
#
# Ogni funzione prende come primo argomento il NOME di una funzione che esegue un comando nella shell del dispositivo
# (ciascuna prova ha la sua: "sh" o "disp"), poi il pacchetto.
#
# Preferenze scritte:
#   media.navigator.permission.disabled = true   getUserMedia non chiede (microfono e fotocamera concessi alla pagina)
#   permissions.default.camera / .microphone = 1   permesso "consentito" di serie per ogni sito: senza, Firefox nasconde
#                                                gli id e i nomi dei dispositivi (enumerateDevices ne da' uno anonimo per
#                                                tipo, deviceId vuoto) e la pagina non puo' scegliere la fotocamera (OverconstrainedError)
#   Il permesso Android (RECORD_AUDIO, CAMERA) resta a "pm grant", fatto dalle prove come prima.
#   media.autoplay.default = 0, media.autoplay.blocking_policy = 0, media.autoplay.block-webaudio = false
#                                                riproduzione e Web Audio senza gesto dell'utente
# media.navigator.streams.fake NON si usa: darebbe flussi finti di Gecko e salterebbe l'HAL che le prove vogliono provare.

FIREFOX_PREFS_MARCA="// chuwi-prova-firefox"
FIREFOX_PREFS_CHIAVI='media\.navigator\.permission\.disabled|permissions\.default\.camera|permissions\.default\.microphone|media\.autoplay\.default|media\.autoplay\.blocking_policy|media\.autoplay\.block-webaudio|media\.navigator\.streams\.fake|media\.cubeb\.backend'
# Pulsanti delle schermate di primo avvio di Firefox e delle richieste di permesso di Android, in inglese e italiano
# (la lingua predefinita dell'immagine e' en_US): benvenuto, onboarding, notifiche, rete locale, microfono, fotocamera.
FIREFOX_RE_PULSANTI='Continue|Continua|Get started|Inizia|Start browsing|Inizia a navigare|Not now|Non ora|Skip|Salta|Maybe later|Forse dopo|No thanks|No,? grazie|Done|Fine|Ok|OK|Allow|Consenti|While using the app|Mentre l.app e. in uso'

# firefox_profilo <runner> <pacchetto>: stampa la cartella del profilo (vuoto se non c'e' ancora)
firefox_profilo() {
    "$1" "ls -d /data/data/$2/files/mozilla/*.default* 2>/dev/null | head -n 1" | tr -d '\r'
}

# firefox_prefs_scrivi <runner> <pacchetto>: scrive user.js nel profilo (avviando Firefox una volta se il profilo non c'e').
# Esito 0 = scritto, 1 = non riuscito (messaggio su stdout). Lascia Firefox fermo.
firefox_prefs_scrivi() {
    local run=$1 pkg=$2 prof i
    prof=$(firefox_profilo "$run" "$pkg")
    if [ -z "$prof" ]; then
        "$run" "monkey -p $pkg -c android.intent.category.LAUNCHER 1" >/dev/null 2>&1 || true
        for i in $(seq 1 30); do
            sleep 3
            prof=$(firefox_profilo "$run" "$pkg")
            [ -z "$prof" ] || break
        done
        sleep 3
        # schermata di benvenuto del primo avvio ("Welcome to Firefox" / "Continue", poi eventuali altre): se resta aperta
        # la pagina si carica dietro di lei e getUserMedia non parte. Serve la funzione tocca_testo della prova.
        if declare -F tocca_testo >/dev/null; then
            for i in 1 2 3 4 5 6; do
                tocca_testo "$FIREFOX_RE_PULSANTI" >/dev/null || break
                sleep 4
            done
        fi
    fi
    if [ -z "$prof" ]; then
        echo "profilo di $pkg non trovato in /data/data/$pkg/files/mozilla (serve adb root e un primo avvio)"
        return 1
    fi
    "$run" "am force-stop $pkg" >/dev/null 2>&1 || true
    # il profilo e' di proprieta' dell'app: stesso utente e stesso contesto SELinux della cartella
    "$run" "printf '%s\n' '$FIREFOX_PREFS_MARCA' 'user_pref(\"media.navigator.permission.disabled\", true);' 'user_pref(\"permissions.default.camera\", 1);' 'user_pref(\"permissions.default.microphone\", 1);' 'user_pref(\"media.autoplay.default\", 0);' 'user_pref(\"media.autoplay.blocking_policy\", 0);' 'user_pref(\"media.autoplay.block-webaudio\", false);' >$prof/user.js; chown \$(stat -c %u:%g $prof) $prof/user.js; chmod 600 $prof/user.js; restorecon $prof/user.js" >/dev/null 2>&1 || true
    # backend audio di Gecko a richiesta (FIREFOX_CUBEB_BACKEND=opensl|aaudio|audiotrack): l'orologio d'uscita lo usa per non
    # passare dall'AAudio MMAP esclusivo, che salta il mixer di AudioFlinger
    if [ -n "${FIREFOX_CUBEB_BACKEND:-}" ]; then
        "$run" "printf 'user_pref(\"media.cubeb.backend\", \"$FIREFOX_CUBEB_BACKEND\");\n' >>$prof/user.js" >/dev/null 2>&1 || true
    fi
    if [ "$("$run" "grep -q permission.disabled $prof/user.js && echo si")" != si ]; then
        echo "non riesco a scrivere $prof/user.js"
        return 1
    fi
    echo "preferenze di Firefox scritte in $prof/user.js"
    return 0
}

# firefox_prefs_togli <runner> <pacchetto>: toglie user.js e, dal prefs.js salvato da Firefox in uscita, le preferenze nostre
firefox_prefs_togli() {
    local run=$1 pkg=$2 prof
    prof=$(firefox_profilo "$run" "$pkg")
    [ -n "$prof" ] || return 0
    "$run" "am force-stop $pkg; rm -f $prof/user.js; [ -f $prof/prefs.js ] && grep -v -E '$FIREFOX_PREFS_CHIAVI' $prof/prefs.js >$prof/prefs.js.nuovo && cat $prof/prefs.js.nuovo >$prof/prefs.js; rm -f $prof/prefs.js.nuovo" >/dev/null 2>&1 || true
}
