#!/usr/bin/env bash
# Giro delle app di base (binario 4-C, gate 4.3): su una cartella di prodotti (o su un'immagine disco) avvia la
# nostra immagine in QEMU (avvio-qemu.sh) e verifica, via adb e uiautomator, che
#   - adb sia attivo in partenza;
#   - ogni app con icona nel launcher si apra (attivita' in primo piano, nessun crash/ANR, schermata salvata);
#   - un APK di prova si installi dal file manager (DocumentsUI -> PackageInstaller) e si avvii;
#   - il menu reale delle Impostazioni (livelli 1 e 2, tocco su ogni voce) non porti a crash ne' a vicoli ciechi;
#   - tutte le attivita' esportate di com.android.settings e tutte le azioni android.settings.* o si aprano, o
#     non siano risolvibili (da segnalare come "vicolo cieco" solo se una voce di menu le usa), o diano un crash;
#   - l'elenco dei pacchetti coincida con quello approvato nella 1.6 (controllo-pacchetti.sh).
# Il motore sta in giro-app/motore.py (con giro-app/manifest.py, azioni-standard.txt, crea-apk.sh, apk-prova/).
# Da lanciare sul server come utente nicfio; si stacca in background. Porta adb di default: 5594 (--porta).
# Ultima riga del registro: "GIRO APP: SI" oppure "GIRO APP: NO (motivo)".
set -Euo pipefail

LAVORO=/media/CHUWI-ANDROID
LOG=$LAVORO/log
NOME=giro-app
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
DIRSCRIPT=$(dirname "$SELF")
MOTORE=$DIRSCRIPT/giro-app/motore.py
BANCO=$DIRSCRIPT/avvio-qemu.sh
PORTA=${QEMU_PORTA_ADB:-5594}
ATTESA=300
PRODOTTI=
PACCHETTI_DIR=
SENZA_PACCHETTI=0
AUTOVERIFICA=0
TIENI_VM=0
LIVELLI=2
SALTA_FASI=
VICOLI_NOTI=

usage() {
    cat <<'EOF'
uso: giro-app.sh <cartella dei prodotti | immagine disco> [opzioni]
     giro-app.sh --stato
     giro-app.sh --help

<cartella dei prodotti>  <uscita>/target/product/<nome>, con super.img (come per avvio-qemu.sh);
<immagine disco>         immagine UEFI (live.img): si avvia con avvio-qemu.sh --disco <immagine> --uefi.

Fasi (tutte in QEMU sulla porta adb --porta, predefinita 5594, SELinux come da immagine):
  0. avvio e controllo "adb attivo in partenza" (adbd in esecuzione, dispositivo visibile)
  1. pacchetti: controllo-pacchetti.sh (serve installed-files*.txt e il database di conformita' della build):
     sulla cartella data, oppure su quella indicata con --pacchetti DIR, oppure si legge l'esito che
     giro-app/costruisci.sh ha registrato accanto ai prodotti (controllo-pacchetti.out); se non c'e' niente
     di tutto questo la fase da NO, a meno di --senza-pacchetti
  2. app con icona nel launcher: si aprono una per una (primo piano, nessun crash/ANR, schermata salvata)
  3. APK di prova (giro-app/crea-apk.sh, nessuna build di AOSP): copiato in Download, aperto dal file manager,
     confermato in PackageInstaller (compresa la richiesta "origini sconosciute"), installato, avviato
  4. menu reale di Impostazioni (uiautomator): ogni voce del primo e del secondo livello viene toccata;
     si controlla che si apra qualcosa e che non ci sia crash, messaggio d'errore o pagina vuota
     (interruttori e caselle non si toccano)
  5. attivita' esportate di com.android.settings (elenco dal manifest, aapt2 sull'APK preso dalla VM)
  6. azioni standard android.settings.* (giro-app/azioni-standard.txt)
  7. RIEPILOGO.txt: tabella voce -> esito, con l'elenco dei vicoli ciechi e dei crash

Opzioni:
  --porta P           porta adb locale della VM (predefinita QEMU_PORTA_ADB oppure 5594)
  --attesa S          secondi massimi di attesa dell'avvio (predefinito 300)
  --pacchetti DIR     cartella dei prodotti della build per il controllo dei pacchetti
  --senza-pacchetti   salta la fase 1 (non e' una prova del gate: lo dice il registro)
  --livelli N         livelli del menu da percorrere (1 o 2; predefinito 2)
  --salta FASI        fasi da saltare, separate da virgole: pacchetti,app,apk,menu,attivita,azioni
  --vicoli-noti FILE  voci accettate, una per riga "voce<TAB>motivo" (vicoli ciechi o crash che si sono
                      giudicati non rilevanti, ognuno col suo motivo); predefinito device/app-base/voci-accettate.txt
  --tieni-vm          non spegne la VM alla fine
  --autoverifica      prova la prova: aggiunge all'elenco una app, un'attivita' di Impostazioni, un'azione e
                      una voce di menu inesistenti e verifica che il giro dica NO per ognuna (versione
                      ridotta, senza APK ne' pacchetti); la riga finale e' "AUTOVERIFICA GIRO APP: SI"
                      se il giro ha saputo dire NO
  --stato             stampa lo stato dell'ultima esecuzione e le ultime righe del registro
Registro: /media/CHUWI-ANDROID/log/giro-app-<AAAA-MM-GG-HHMMSS>.log; risultati (TSV, schermate, RIEPILOGO.txt)
nella cartella .../giro-app-<data>/. Stato (una riga): IN CORSO | FINITO OK | FALLITO: <motivo>
Ultima riga del registro: "GIRO APP: SI" oppure "GIRO APP: NO (motivo)".
EOF
}

errore_uso() {
    echo "giro-app.sh: $1" >&2
    echo "provare: giro-app.sh --help" >&2
    exit 2
}

in_corso() { ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null; }

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessuna prova registrata"; fi
    if in_corso; then echo "Processo: in esecuzione"; else echo "Processo: non in esecuzione"; fi
    local ultimo
    ultimo=$(ls -1t "$LOG"/$NOME-*.log 2>/dev/null | head -n 1 || true)
    [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 12 "$ultimo"; }
}

INTERNO=0
REGISTRO=
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --interno) INTERNO=1; shift ;;
        --registro) [ $# -ge 2 ] || errore_uso "manca il valore di --registro"; REGISTRO=$2; shift 2 ;;
        --porta) [ $# -ge 2 ] || errore_uso "manca il valore di --porta"; PORTA=$2; shift 2 ;;
        --attesa) [ $# -ge 2 ] || errore_uso "manca il valore di --attesa"; ATTESA=$2; shift 2 ;;
        --pacchetti) [ $# -ge 2 ] || errore_uso "manca il valore di --pacchetti"; PACCHETTI_DIR=$2; shift 2 ;;
        --senza-pacchetti) SENZA_PACCHETTI=1; shift ;;
        --livelli) [ $# -ge 2 ] || errore_uso "manca il valore di --livelli"; LIVELLI=$2; shift 2 ;;
        --salta) [ $# -ge 2 ] || errore_uso "manca il valore di --salta"; SALTA_FASI=$2; shift 2 ;;
        --vicoli-noti) [ $# -ge 2 ] || errore_uso "manca il valore di --vicoli-noti"; VICOLI_NOTI=$2; shift 2 ;;
        --tieni-vm) TIENI_VM=1; shift ;;
        --autoverifica) AUTOVERIFICA=1; shift ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [ -z "$PRODOTTI" ] || errore_uso "troppi parametri"; PRODOTTI=$1; shift ;;
    esac
done
[ -n "$PRODOTTI" ] || errore_uso "manca la cartella dei prodotti (o l'immagine)"
[[ "$PORTA" =~ ^[0-9]+$ ]] || errore_uso "--porta non valida"
[[ "$ATTESA" =~ ^[0-9]+$ ]] || errore_uso "--attesa non valido"
[[ "$LIVELLI" =~ ^[12]$ ]] || errore_uso "--livelli deve essere 1 o 2"
PRODOTTI=$(readlink -f "$PRODOTTI")
if [ -d "$PRODOTTI" ]; then
    MODO=cartella
    [ -f "$PRODOTTI/super.img" ] && [ -f "$PRODOTTI/kernel" ] || errore_uso "$PRODOTTI non sembra una cartella di prodotti (mancano super.img o kernel)"
elif [ -f "$PRODOTTI" ]; then
    MODO=immagine
else
    errore_uso "$PRODOTTI non esiste"
fi
[ -z "$PACCHETTI_DIR" ] || PACCHETTI_DIR=$(readlink -f "$PACCHETTI_DIR")
[ -z "$VICOLI_NOTI" ] || VICOLI_NOTI=$(readlink -f "$VICOLI_NOTI")
# elenco predefinito delle voci accettate (ognuna con il suo motivo): device/app-base/voci-accettate.txt
[ -n "$VICOLI_NOTI" ] || [ ! -f "$DIRSCRIPT/../../device/app-base/voci-accettate.txt" ] || VICOLI_NOTI=$(readlink -f "$DIRSCRIPT/../../device/app-base/voci-accettate.txt")

if [ "$INTERNO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso; then echo "giro-app.sh: un giro e' gia' in corso (--stato)" >&2; exit 1; fi
    REGISTRO=$LOG/$NOME-$(date +%F-%H%M%S).log
    echo "IN CORSO" >"$STATO"
    argomenti=(--interno --registro "$REGISTRO" --porta "$PORTA" --attesa "$ATTESA" --livelli "$LIVELLI")
    [ -z "$PACCHETTI_DIR" ] || argomenti+=(--pacchetti "$PACCHETTI_DIR")
    [ "$SENZA_PACCHETTI" -eq 0 ] || argomenti+=(--senza-pacchetti)
    [ -z "$SALTA_FASI" ] || argomenti+=(--salta "$SALTA_FASI")
    [ -z "$VICOLI_NOTI" ] || argomenti+=(--vicoli-noti "$VICOLI_NOTI")
    [ "$TIENI_VM" -eq 0 ] || argomenti+=(--tieni-vm)
    [ "$AUTOVERIFICA" -eq 0 ] || argomenti+=(--autoverifica)
    setsid nohup bash "$SELF" "${argomenti[@]}" "$PRODOTTI" >>"$REGISTRO" 2>&1 </dev/null &
    echo "Giro avviato in background (pid $!). Registro: $REGISTRO"
    echo "Controllo: $SELF --stato"
    exit 0
fi

# ------------------------------------------------------------------ lavoratore
# Tutto il lavoratore sta in un unico blocco: bash lo legge per intero prima di eseguirlo, cosi' modificare
# questo file mentre un giro e' in corso non lo rovina.
{
exec 8>>"$LUCCHETTO"
flock -n 8 || { echo "un altro giro e' in corso"; exit 1; }
unset QEMU_SELINUX QEMU_CMDLINE QEMU_VGA QEMU_DISCO_TIPO
D=${REGISTRO%.log}
mkdir -p "$D"
trap 'rc=$?; [ "$rc" -eq 0 ] || echo "FALLITO: interrotto (codice $rc)" >"$STATO"' EXIT
export QEMU_PORTA_ADB=$PORTA
SERIALE=127.0.0.1:$PORTA
ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || { echo "GIRO APP: NO (adb non trovato)"; echo "FALLITO: adb non trovato" >"$STATO"; exit 1; }
AOSP=$LAVORO/aosp
A() { timeout 90 "$ADB" -s "$SERIALE" "$@"; }
sh() { A shell "$@" | tr -d '\r'; }
PROBLEMI=()
problema() { PROBLEMI+=("$1"); echo "PROBLEMA: $1"; }
ferma() { [ "$TIENI_VM" -eq 1 ] || { "$BANCO" --ferma >/dev/null 2>&1 || true; sleep 3; }; }
salta() { case ",$SALTA_FASI," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }
motore() { python3 -I "$MOTORE" "$1" --adb "$ADB" --seriale "$SERIALE" --out "$D" "${@:2}"; }
fine() { # <riga finale>
    ferma
    echo "FINITO OK" >"$STATO"
    echo "$1"
    [[ "$1" == *": SI"* ]] && exit 0
    exit 1
}

echo "=== giro-app.sh: $PRODOTTI ($MODO), porta $PORTA, inizio $(date '+%F %T') ==="
echo "Risultati in $D"
[ "$AUTOVERIFICA" -eq 0 ] || echo "(modo AUTOVERIFICA: elenchi ridotti con voci inesistenti, ci si aspetta NO)"

echo "-- 0. avvio e adb in partenza"
"$BANCO" --ferma >/dev/null 2>&1 || true # solo la nostra porta (QEMU_PORTA_ADB)
sleep 2
if [ "$MODO" = cartella ]; then
    "$BANCO" "$PRODOTTI" "$ATTESA" >"$D/avvio.txt" 2>&1 || true
else
    "$BANCO" --disco "$PRODOTTI" --uefi "$ATTESA" >"$D/avvio.txt" 2>&1 || true
fi
tail -n 4 "$D/avvio.txt"
if ! tail -n 1 "$D/avvio.txt" | grep -q '^AVVIO: SI'; then
    fine "GIRO APP: NO (avvio non riuscito: $(tail -n 1 "$D/avvio.txt"))"
fi
adbd=$(sh "getprop init.svc.adbd")
avviato=$(sh "getprop sys.boot_completed")
echo "init.svc.adbd=$adbd sys.boot_completed=$avviato; compilazione: $(sh 'getprop ro.build.fingerprint')"
if [ "$adbd" != running ] || [ "$avviato" != 1 ]; then
    problema "adb non e' attivo in partenza (init.svc.adbd=${adbd:-?}, boot_completed=${avviato:-?})"
fi
sh "getprop ro.build.type" >"$D/build-type.txt"
sh "pm list packages" | sort >"$D/pacchetti-vm.txt"
echo "pacchetti nella VM: $(wc -l <"$D/pacchetti-vm.txt")"

if [ "$AUTOVERIFICA" -eq 0 ]; then
    echo "-- 1. pacchetti (controllo-pacchetti.sh)"
    if salta pacchetti || [ "$SENZA_PACCHETTI" -eq 1 ]; then
        echo "SALTATA su richiesta: il gate dei pacchetti NON e' coperto da questo giro"
        echo "SALTATA	su richiesta	" >"$D/pacchetti.tsv"
    else
        CP=${PACCHETTI_DIR:-$PRODOTTI}
        if ls "$CP"/installed-files*.txt >/dev/null 2>&1; then
            bash "$DIRSCRIPT/controllo-pacchetti.sh" --richiedi-approvato --registro "$D/controllo-pacchetti.log" "$CP" >"$D/controllo-pacchetti.out" 2>&1 || true
            tail -n 3 "$D/controllo-pacchetti.out"
            if tail -n 1 "$D/controllo-pacchetti.out" | grep -q '^PACCHETTI: SI'; then
                echo "PACCHETTI: SI (controllo su $CP)" >"$D/pacchetti.txt"
            else
                problema "elenco dei pacchetti non coincide con quello approvato ($(tail -n 1 "$D/controllo-pacchetti.out"))"
            fi
        elif [ -z "$PACCHETTI_DIR" ] && [ -f "$PRODOTTI/controllo-pacchetti.out" ]; then
            # esito registrato da costruisci.sh sulla cartella della build, al momento della copia dei prodotti
            echo "uso l'esito registrato alla build: $PRODOTTI/controllo-pacchetti.out"
            tail -n 3 "$PRODOTTI/controllo-pacchetti.out"
            cp "$PRODOTTI/controllo-pacchetti.out" "$D/controllo-pacchetti.out"
            if tail -n 1 "$PRODOTTI/controllo-pacchetti.out" | grep -q '^PACCHETTI: SI'; then
                echo "PACCHETTI: SI (esito registrato alla build)" >"$D/pacchetti.txt"
            else
                problema "elenco dei pacchetti non coincide con quello approvato ($(tail -n 1 "$PRODOTTI/controllo-pacchetti.out"))"
            fi
        else
            problema "controllo pacchetti impossibile: $CP non ha installed-files*.txt (usare --pacchetti DIR)"
        fi
    fi
fi

EXTRA_APP=() EXTRA_AZ=() EXTRA_VOCE=()
if [ "$AUTOVERIFICA" -eq 1 ]; then
    EXTRA_APP=(--extra org.finto.inesistente/.Nulla)
    EXTRA_AZ=(--extra android.settings.AZIONE_INESISTENTE_FINTA)
    EXTRA_VOCE=(--extra-voce "Voce inesistente finta")
fi

rc_motore() { # <fase> <rc>
    if [ "$2" -eq 3 ]; then
        problema "fase $1: la VM non risponde piu' (adb)"
        echo "VM non raggiungibile: il giro si ferma qui"
        riepilogo_e_fine
    elif [ "$2" -ne 0 ]; then
        problema "fase $1: il motore e' uscito con codice $2"
    fi
}

riepilogo_e_fine() {
    local rc=0
    vn=()
    [ -z "$VICOLI_NOTI" ] || vn=(--vicoli-noti "$VICOLI_NOTI")
    # azioni usate da voci del menu (dai sorgenti di Impostazioni, se presenti)
    USI=$D/azioni-usate-dal-menu.tsv
    : >"$USI"
    [ "$AUTOVERIFICA" -eq 0 ] || printf 'android.settings.AZIONE_INESISTENTE_FINTA\tres/xml/finto.xml\n' >"$USI"
    if [ -d "$AOSP/packages/apps/Settings/res/xml" ]; then
        grep -rhoE 'android:action="android\.settings\.[A-Za-z_.]+"' "$AOSP/packages/apps/Settings/res/xml" 2>/dev/null |
            sed -E 's/android:action="(.*)"/\1/' | sort -u | while read -r az; do
            f=$(grep -rlF "android:action=\"$az\"" "$AOSP/packages/apps/Settings/res/xml" | head -n 1)
            printf '%s\t%s\n' "$az" "res/xml/$(basename "$f")"
        done >>"$USI" || true
    fi
    motore riepilogo --usi-azioni "$USI" "${vn[@]}" || rc=$?
    [ "$rc" -eq 0 ] || problema "riepilogo: il motore e' uscito con codice $rc"
    if [ -s "$D/problemi.txt" ]; then
        while IFS= read -r p; do PROBLEMI+=("$p"); done <"$D/problemi.txt"
    fi
    echo "Riepilogo: $D/RIEPILOGO.txt"
    if [ "$AUTOVERIFICA" -eq 1 ]; then
        # ogni voce finta deve comparire fra i problemi
        mancanti=()
        grep -q 'org.finto.inesistente' "$D/problemi.txt" || mancanti+=("app inesistente nel launcher")
        grep -q 'AZIONE_INESISTENTE_FINTA' "$D/problemi.txt" || mancanti+=("azione inesistente usata dal menu")
        grep -q 'Voce inesistente finta' "$D/problemi.txt" || mancanti+=("voce di menu inesistente")
        echo "GIRO APP: NO (autoverifica: ${PROBLEMI[0]:-nessun problema}${PROBLEMI[1]:+; altri $((${#PROBLEMI[@]} - 1)) problemi})"
        if [ "${#mancanti[@]}" -eq 0 ] && [ "${#PROBLEMI[@]}" -gt 0 ]; then
            fine "AUTOVERIFICA GIRO APP: SI (il giro ha detto NO per le voci finte: ${#PROBLEMI[@]} problemi)"
        fi
        fine "AUTOVERIFICA GIRO APP: NO (il giro non ha segnalato: ${mancanti[*]:-nessun problema})"
    fi
    if [ "${#PROBLEMI[@]}" -eq 0 ]; then
        fine "GIRO APP: SI"
    fi
    fine "GIRO APP: NO (${PROBLEMI[0]}${PROBLEMI[1]:+; altri $((${#PROBLEMI[@]} - 1)) problemi}; vedere $D/RIEPILOGO.txt)"
}

echo "-- 2. app con icona nel launcher"
if salta app; then echo "saltata"; else
    motore app "${EXTRA_APP[@]}"
    rc_motore app $?
fi

echo "-- 3. APK di prova dal file manager"
if [ "$AUTOVERIFICA" -eq 1 ] || salta apk; then echo "saltata"; else
    if bash "$DIRSCRIPT/giro-app/crea-apk.sh" "$D/ProvaGiro.apk" >"$D/crea-apk.txt" 2>&1; then
        motore apk --apk "$D/ProvaGiro.apk"
        rc_motore apk $?
    else
        problema "APK di prova non costruito (vedere $D/crea-apk.txt)"
        tail -n 5 "$D/crea-apk.txt"
    fi
fi

echo "-- 4. menu reale di Impostazioni"
if salta menu; then echo "saltata"; else
    if [ "$AUTOVERIFICA" -eq 1 ]; then
        # versione ridotta: solo un paio di voci reali piu' quella finta
        motore menu --livelli 1 --limite-l1 2 "${EXTRA_VOCE[@]}"
    else
        motore menu --livelli "$LIVELLI"
    fi
    rc_motore menu $?
fi

echo "-- 5. attivita' esportate di com.android.settings"
if salta attivita; then echo "saltata"; else
    A pull /system_ext/priv-app/Settings/Settings.apk "$D/Settings.apk" >/dev/null 2>&1 || A pull "$(sh 'pm path com.android.settings' | head -n 1 | sed 's/^package://')" "$D/Settings.apk" >/dev/null 2>&1 || true
    AAPT2=$AOSP/out/host/linux-x86/bin/aapt2
    [ -x "$AAPT2" ] || AAPT2=$AOSP/prebuilts/sdk/tools/linux/bin/aapt2
    if [ -s "$D/Settings.apk" ] && "$AAPT2" dump xmltree --file AndroidManifest.xml "$D/Settings.apk" >"$D/manifest-settings.txt" 2>/dev/null; then
        python3 -I "$DIRSCRIPT/giro-app/manifest.py" "$D/manifest-settings.txt" >"$D/attivita-settings.tsv"
        echo "attivita' nel manifest: $(wc -l <"$D/attivita-settings.tsv"), esportate: $(awk -F'\t' '$3==1' "$D/attivita-settings.tsv" | wc -l)"
        if [ "$AUTOVERIFICA" -eq 1 ]; then
            # versione ridotta: nessuna attivita' (basta la riga di intestazione dei risultati)
            awk -F'\t' '$3==1 && $4==1' "$D/attivita-settings.tsv" | head -n 3 >"$D/attivita-ridotte.tsv"
            mv "$D/attivita-ridotte.tsv" "$D/attivita-settings.tsv"
        fi
        motore attivita --elenco "$D/attivita-settings.tsv"
        rc_motore attivita $?
    else
        problema "manifest di Impostazioni non leggibile (APK non copiato o aapt2 assente)"
    fi
fi

echo "-- 6. azioni standard android.settings.*"
if salta azioni; then echo "saltata"; else
    if [ "$AUTOVERIFICA" -eq 1 ]; then
        : >"$D/azioni-ridotte.txt"
        motore azioni --elenco "$D/azioni-ridotte.txt" "${EXTRA_AZ[@]}"
    else
        motore azioni --elenco "$DIRSCRIPT/giro-app/azioni-standard.txt"
    fi
    rc_motore azioni $?
fi

echo "-- 7. riepilogo"
riepilogo_e_fine
}
exit $?
