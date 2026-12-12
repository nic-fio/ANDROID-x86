#!/usr/bin/env bash
# Ricostruzione completa dell'immagine live da zero, nell'ordine giusto, con le versioni del file "versioni"
# (fase 6.2). Da lanciare sul server come utente nicfio, dalla copia del progetto
# (/media/CHUWI-ANDROID/progetto). Usa solo gli script gia' esistenti del progetto.
#   --a-secco (predefinita): elenca ogni passo col comando esatto, controlla script, argomenti, prerequisiti,
#                            documentazione e versioni, segnala i passi "a memoria". Non compila nulla.
#   --esegui: fa davvero la ricostruzione (ore di build), in background.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
NOME=ricostruisci
STATO=$LOG/$NOME.stato
STATO_SECCO=$LOG/$NOME-a-secco.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
PROGETTO=$(dirname "$DIR")
VERSIONI=$PROGETTO/versioni
DATI=$DIR/ricostruisci
MANIFEST_FISSATO=$DATI/manifest-aosp.xml
BERSAGLIO=chuwiandroid_x86_64-aosp_current-userdebug
PRODOTTO=chuwiandroid_x86_64
# shellcheck disable=SC2100 # falso positivo: e' un nome di cartella, non un'operazione aritmetica
USCITA=out-zero
LAVORI_AOSP=$(nproc 2>/dev/null || echo 8)
LAVORI_CHROMIUM=16
SPAZIO_MIN_GB=350
KERNEL_SRC=$LAVORO/kernel/src

usage() {
    cat <<'EOF'
uso: ricostruisci.sh [--a-secco]
     ricostruisci.sh --esegui [--nome NOME] [--da PASSO]
     ricostruisci.sh --elenco
     ricostruisci.sh --stato
     ricostruisci.sh --help

Ricostruzione da zero dell'immagine live: allestimento del server, sorgenti AOSP fissati al manifest
salvato, kernel, patch, libcamera, Mesa, Chromium (solo per il WebView), Firefox, VLC, compilazione con OUT_DIR=out-zero, immagine live e prove.
Le versioni dei componenti esterni stanno nel file "versioni" (radice del progetto); il manifest AOSP con le
revisioni esatte in script/ricostruisci/manifest-aosp.xml.

  --a-secco   (predefinita) per ogni passo stampa il comando esatto e controlla: lo script esiste e il suo
              --help contiene gli argomenti usati; i prerequisiti di sistema (comandi, /media montato, KVM,
              spazio libero); lo script e' nominato in CLAUDE.md; poi confronta "versioni" con lo stato
              reale del server e con i valori scritti negli script; cerca i passi fatti a memoria
              (pacchetti installati a mano, passi senza script). Lavora in primo piano (qualche secondo),
              non compila e non scarica nulla. Ultima riga:
              RICOSTRUISCI A SECCO: SI | NO (passi mancanti)
  --esegui    ricostruzione vera, in background (sopravvive alla chiusura di ssh): ORE di build e centinaia di
              GB. Rifiuta di partire se aosp/out-zero esiste (si riprende con --da), se la copia del progetto
              non e' /media/CHUWI-ANDROID/progetto o ha modifiche non committate, se manca sudo per
              dopo-riavvio.sh quando serve. Ultima riga del registro: RICOSTRUISCI: SI | NO (motivo)
  --nome N    nome della cartella lavoro/<N> per prepara-tablet.sh (predefinito ricostruzione-AAAAMMGG)
  --da PASSO  riprende dal passo indicato (id come in --elenco)
  --elenco    stampa gli id dei passi in ordine
  --stato     stato dell'ultima esecuzione (e dell'ultimo a secco) e ultime righe del registro
  -h, --help  mostra questo aiuto

Passi coperti solo da comandi scritti in questo script (nessuno script del progetto li fa): aosp-fissa,
ndk, archivio-versioni. In modalita' a secco aosp-fissa e ndk contano come "passi mancanti" finche' non
diventano script o la loro riga non e' scritta in CLAUDE.md (sezione "Ricostruzione da zero").
Registro: /media/CHUWI-ANDROID/log/ricostruisci-<AAAA-MM-GG-HHMM>.log (a secco: ricostruisci-a-secco-...)
Stato (una riga): /media/CHUWI-ANDROID/log/ricostruisci.stato
  IN CORSO: passo N/M <id> | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "ricostruisci.sh: $1" >&2
    echo "provare: ricostruisci.sh --help" >&2
    exit 2
}

# --- Versioni -------------------------------------------------------------------------------------
[ -r "$VERSIONI" ] || { echo "ricostruisci.sh: manca il file $VERSIONI" >&2; exit 1; }
# shellcheck disable=SC1090
. "$VERSIONI"

# Valore di CHIAVE=valore scritto in un file di script (senza virgolette).
valore() { # file chiave
    sed -n "s/^$2=\"\{0,1\}\([^\" #]*\).*/\1/p" "$1" | head -n 1
}

# --- Definizione dei passi -------------------------------------------------------------------------
# Per ogni passo (id): DESC descrizione; TIPO SCRIPT | INLINE (comando scritto qui) | CONTROLLO (controllo o registrazione, non conta come mancante); SCR script nel progetto (percorso
# relativo, verificato con --help); USO percorso in uso sul server (dopo sincronizza.sh); ATTESI stringhe
# che il --help deve contenere; CMD comando esatto (eseguito da $AOSP con bash -c); MOSTRA testo mostrato al
# posto di CMD per i passi INLINE; ATTESA nome del file di stato da aspettare (script che si staccano);
# RIGA e PREFISSO: riga finale che il registro piu' recente <PREFISSO>-*.log deve avere; PRE funzione dei
# prerequisiti di sistema; DOCUM (passi INLINE) testo che CLAUDE.md deve contenere perche' il passo non
# conti come "a memoria".
declare -A DESC TIPO SCR USO ATTESI CMD MOSTRA ATTESA RIGA PREFISSO PRE DOCUM
PASSI=()
passo_def() { PASSI+=("$1"); DESC[$1]=$2; TIPO[$1]=$3; }

NOME_LAVORO=${RICOSTRUISCI_NOME:-ricostruzione-$(date +%Y%m%d)}
SCRIPT_IN_USO=$LAVORO/script
SCRIPT_KERNEL=$LAVORO/kernel
VENDOR=$AOSP/vendor/chuwiandroid

definisci_passi() {
    local p

    p=progetto
    passo_def $p "controlla la copia del progetto (commit registrato, nessuna modifica non committata)" CONTROLLO
    MOSTRA[$p]="git -C $PROGETTO rev-parse HEAD; git -C $PROGETTO status --porcelain (deve essere vuoto)"
    CMD[$p]=inl_progetto

    p=server
    passo_def $p "server pronto: /media montato, pacchetti, repo, KVM, swap" SCRIPT
    SCR[$p]=script/dopo-riavvio.sh
    USO[$p]=$LAVORO/dopo-riavvio.sh
    PRE[$p]=pre_media
    MOSTRA[$p]="(se non e' gia' pronto) echo <password> | sudo -S bash $LAVORO/dopo-riavvio.sh   -> ultima riga SERVER PRONTO; prima, a mano: sudo mount UUID=53daf650-6732-4c2a-b7b6-ad0b868bf361 /media"
    CMD[$p]=inl_server

    p=aosp-scarica
    passo_def $p "sorgenti AOSP, ramo $AOSP_RAMO (repo init + repo sync)" SCRIPT
    SCR[$p]=script/scarica.sh
    USO[$p]=$SCRIPT_IN_USO/scarica.sh
    ATTESI[$p]="--stato [ramo] repo sync"
    PRE[$p]=pre_server
    CMD[$p]="$PROGETTO/script/scarica.sh $AOSP_RAMO"
    ATTESA[$p]=scarica.stato

    p=aosp-fissa
    passo_def $p "fissa AOSP alle revisioni di manifest-aosp.xml (repo init -m, repo sync) e verifica" INLINE
    MOSTRA[$p]="cp $MANIFEST_FISSATO $AOSP/.repo/manifests/chuwi-fissato.xml; (cd $AOSP && repo init -m chuwi-fissato.xml && repo sync -c --no-tags --no-clone-bundle --force-sync --detach -j8 && repo manifest -r | diff - manifest-aosp.xml)"
    CMD[$p]=inl_aosp_fissa
    DOCUM[$p]="aosp-fissa"
    PRE[$p]=pre_server

    p=sincronizza
    passo_def $p "copia il progetto nelle posizioni in uso (sorgenti AOSP, script/, kernel/) e verifica" SCRIPT
    SCR[$p]=script/sincronizza.sh
    USO[$p]=$SCRIPT_IN_USO/sincronizza.sh
    ATTESI[$p]="--verifica --stato COPIE: [cartella-progetto]"
    CMD[$p]="$PROGETTO/script/sincronizza.sh $PROGETTO && $PROGETTO/script/sincronizza.sh --verifica $PROGETTO"

    p=kernel-sorgenti
    passo_def $p "sorgenti del kernel al tag $KERNEL_TAG (copia pulita in kernel/src)" SCRIPT
    SCR[$p]=kernel/scarica-sorgenti.sh
    USO[$p]=$SCRIPT_KERNEL/scarica-sorgenti.sh
    ATTESI[$p]="[cartella] SORGENTI KERNEL: git.kernel.org"
    CMD[$p]="$SCRIPT_KERNEL/scarica-sorgenti.sh"

    p=kernel-compila
    passo_def $p "compila il kernel (applica kernel/patch/*, configurazione, bzImage, moduli)" SCRIPT
    SCR[$p]=kernel/compila-kernel.sh
    USO[$p]=$SCRIPT_KERNEL/compila-kernel.sh
    ATTESI[$p]="[lavori] --stato kernel/out"
    CMD[$p]="$SCRIPT_KERNEL/compila-kernel.sh 6"
    ATTESA[$p]=compila-kernel.stato

    p=kernel-prepara
    passo_def $p "dispone kernel, moduli e firmware linux-firmware $FIRMWARE_VERSIONE per AOSP" SCRIPT
    SCR[$p]=kernel/prepara-per-aosp.sh
    USO[$p]=$SCRIPT_KERNEL/prepara-per-aosp.sh
    ATTESI[$p]="--senza-firmware --stato OUT_DIR"
    CMD[$p]="OUT_DIR=$USCITA $SCRIPT_KERNEL/prepara-per-aosp.sh"
    ATTESA[$p]=prepara-per-aosp.stato

    p=patch-aosp
    passo_def $p "applica le patch nostre ai sorgenti AOSP" SCRIPT
    SCR[$p]=patch-aosp/applica-patch.sh
    USO[$p]=$VENDOR/patch-aosp/applica-patch.sh
    ATTESI[$p]="--verifica --aosp"
    CMD[$p]="$VENDOR/patch-aosp/applica-patch.sh && $VENDOR/patch-aosp/applica-patch.sh --verifica"

    p=libcamera
    passo_def $p "libcamera $LIBCAMERA_TAG: sorgenti al tag fissato, patch hal/libcamera/patch, codice generato con meson 1.12.1, prebuilt/ per Soong" SCRIPT
    SCR[$p]=hal/libcamera/prepara-libcamera.sh
    USO[$p]=$VENDOR/libcamera/prepara-libcamera.sh
    ATTESI[$p]="--da-zero --stato LIBCAMERA SORGENTI:"
    PRE[$p]=pre_libcamera
    # --da-zero: cartella di lavoro dedicata, azzerata e ricreata (niente cache di /media/CHUWI-ANDROID/libcamera);
    # lo script si stacca in background e scrive prebuilt/ accanto a se' (copia in uso)
    CMD[$p]="$VENDOR/libcamera/prepara-libcamera.sh --da-zero"
    ATTESA[$p]=prepara-libcamera.stato
    PREFISSO[$p]=prepara-libcamera
    RIGA[$p]="LIBCAMERA SORGENTI: SI"

    p=ndk
    passo_def $p "stub e intestazioni NDK di AOSP (m ndk) in $USCITA: Mesa le richiede" INLINE
    MOSTRA[$p]="OUT_DIR=$USCITA $SCRIPT_IN_USO/coda-build.sh ndk-zero -- bash -c 'source build/envsetup.sh && lunch $BERSAGLIO && m -j$LAVORI_AOSP ndk <4 oggetti crt vendor di bionic>'"
    CMD[$p]=inl_ndk
    DOCUM[$p]="m ndk"
    PRE[$p]=pre_spazio

    p=mesa
    passo_def $p "driver Vulkan di Mesa (ANV, RADV, NVK) con la toolchain di AOSP" SCRIPT
    SCR[$p]=grafica/compila-mesa.sh
    USO[$p]=$VENDOR/grafica/compila-mesa.sh
    ATTESI[$p]="--driver --stato OUT_DIR [lavori] --da-zero"
    # --da-zero: cartella di lavoro dedicata, azzerata e ricreata (niente cache di lavoro/1-F)
    CMD[$p]="OUT_DIR=$USCITA $VENDOR/grafica/compila-mesa.sh --da-zero --driver intel,amd,nouveau 8"
    ATTESA[$p]=compila-mesa.stato

    p=chromium-scarica
    passo_def $p "sorgenti di Chromium $CHROMIUM_VERSIONE (tag esatto, da app/browser/VERSIONE)" SCRIPT
    SCR[$p]=app/browser/scarica-chromium.sh
    USO[$p]=$VENDOR/browser/scarica-chromium.sh
    ATTESI[$p]="--stato VERSIONE gclient"
    CMD[$p]="$VENDOR/browser/scarica-chromium.sh"
    ATTESA[$p]=chromium-scarica.stato

    p=chromium-compila
    passo_def $p "compila Chromium (browser e WebView, 64 bit, con codec)" SCRIPT
    SCR[$p]=app/browser/compila-chromium.sh
    USO[$p]=$VENDOR/browser/compila-chromium.sh
    ATTESI[$p]="[lavori] --stato args.gn"
    CMD[$p]="$VENDOR/browser/compila-chromium.sh $LAVORI_CHROMIUM"
    ATTESA[$p]=chromium-compila.stato

    p=firefox-scarica
    passo_def $p "scarica l'APK di Firefox (Mozilla, versione di app/browser/VERSIONE-FIREFOX) per prepara-browser" SCRIPT
    SCR[$p]=app/browser/scarica-firefox.sh
    USO[$p]=$VENDOR/browser/scarica-firefox.sh
    ATTESI[$p]="--ultima --help"
    CMD[$p]="$VENDOR/browser/scarica-firefox.sh"

    p=browser-prepara
    passo_def $p "mette gli APK (Firefox e WebView da Chromium) in vendor/chuwiandroid/browser/prebuilt" SCRIPT
    SCR[$p]=app/browser/prepara-browser.sh
    USO[$p]=$VENDOR/browser/prepara-browser.sh
    ATTESI[$p]="--stato BROWSER PREPARATO"
    CMD[$p]="$VENDOR/browser/prepara-browser.sh"

    p=vlc
    passo_def $p "VLC $VLC_VERSIONE e spezzone di prova (richiede ffmpeg solo senza cache)" SCRIPT
    SCR[$p]=app/vlc/scarica-vlc.sh
    USO[$p]=$VENDOR/vlc/scarica-vlc.sh
    ATTESI[$p]="--stato VLC:"
    CMD[$p]="$VENDOR/vlc/scarica-vlc.sh"
    PRE[$p]=pre_ffmpeg

    p=immagine
    passo_def $p "compila l'immagine ($BERSAGLIO, OUT_DIR=$USCITA, $LAVORI_AOSP lavori)" SCRIPT
    SCR[$p]=script/compila.sh
    USO[$p]=$SCRIPT_IN_USO/compila.sh
    ATTESI[$p]="<bersaglio> [lavori] --stato OUT_DIR"
    PRE[$p]=pre_spazio
    CMD[$p]="OUT_DIR=$USCITA $SCRIPT_IN_USO/compila.sh $BERSAGLIO $LAVORI_AOSP"
    ATTESA[$p]=compila.stato

    p=immagine-live
    passo_def $p "immagine live (live.img, live-seriale.img) e prove di avvio: prepara-tablet.sh" SCRIPT
    SCR[$p]=script/prepara-tablet.sh
    USO[$p]=$SCRIPT_IN_USO/prepara-tablet.sh
    ATTESI[$p]="<nome> --stato PREPARA TABLET: OUT_DIR"
    CMD[$p]="OUT_DIR=$USCITA $SCRIPT_IN_USO/prepara-tablet.sh $NOME_LAVORO"
    ATTESA[$p]=prepara-tablet.stato
    PREFISSO[$p]=prepara-tablet
    RIGA[$p]="PREPARA TABLET: SI"

    p=prova-esc-apk
    passo_def $p "app di prova ProvaEsc (m ProvaEsc) in $USCITA: serve a prova-esc.sh nelle prove del capitolo 1" INLINE
    MOSTRA[$p]="OUT_DIR=$USCITA $SCRIPT_IN_USO/coda-build.sh provaesc-zero -- bash -c 'source build/envsetup.sh && lunch $BERSAGLIO && m -j$LAVORI_AOSP ProvaEsc'; poi rm -rf della copia in system/app/ProvaEsc"
    CMD[$p]=inl_prova_esc
    DOCUM[$p]="m ProvaEsc"

    p=prove-capitolo-1
    passo_def $p "prove del capitolo 1 sui prodotti ricostruiti (circa 1 ora e mezza)" SCRIPT
    SCR[$p]=script/prove/check-capitolo-1.sh
    USO[$p]=$SCRIPT_IN_USO/prove/check-capitolo-1.sh
    ATTESI[$p]="<cartella dei prodotti> --stato --stabilita"
    CMD[$p]="$SCRIPT_IN_USO/prove/check-capitolo-1.sh $AOSP/$USCITA/target/product/$PRODOTTO"
    ATTESA[$p]=check-capitolo-1.stato
    PREFISSO[$p]=check-capitolo-1
    RIGA[$p]="CHECK CAPITOLO 1: SI"

    p=prova-browser
    passo_def $p "prova del browser e del WebView nella VM (sulla copia dei prodotti in lavoro/<nome>)" SCRIPT
    SCR[$p]=app/browser/prova-browser.sh
    USO[$p]=$VENDOR/browser/prova-browser.sh
    ATTESI[$p]="--avvia --porta"
    CMD[$p]="$VENDOR/browser/prova-browser.sh --avvia $LAVORO/lavoro/$NOME_LAVORO/prodotti --senza-esterna"

    p=archivio-versioni
    passo_def $p "scrive lavoro/<nome>/VERSIONI-USATE.txt (versioni, commit del progetto, impronta di live.img)" CONTROLLO
    MOSTRA[$p]="cp $VERSIONI + commit del progetto + sha256 di live.img in $LAVORO/lavoro/$NOME_LAVORO/VERSIONI-USATE.txt"
    CMD[$p]=inl_archivio
}

# --- Prerequisiti di sistema ------------------------------------------------------------------------
pre_media() { # /media montato (lo fa un amministratore, a mano)
    mountpoint -q /media || echo "/media non e' montato (sudo mount UUID=53daf650-6732-4c2a-b7b6-ad0b868bf361 /media)"
}
pre_server() { # comandi e KVM che dopo-riavvio.sh deve aver messo
    local c mancano=()
    PATH=$PATH:/usr/sbin:/sbin # mke2fs sta li' e non sempre e' nel PATH di un utente normale
    for c in git python3 gcc make rsync flock curl repo qemu-system-x86_64 mke2fs mcopy; do
        command -v "$c" >/dev/null 2>&1 || mancano+=("$c")
    done
    [ -r /dev/kvm ] && [ -w /dev/kvm ] || mancano+=("/dev/kvm accessibile")
    mountpoint -q /media || mancano+=("/media montato")
    [ "${#mancano[@]}" -eq 0 ] || echo "mancano: ${mancano[*]}"
}
pre_libcamera() { # comandi usati da prepara-libcamera.sh (ninja e i moduli Python sono quelli dell'albero AOSP)
    local c mancano=()
    for c in git rsync patch python3 flock g++; do
        command -v "$c" >/dev/null 2>&1 || mancano+=("$c")
    done
    [ "${#mancano[@]}" -eq 0 ] || echo "mancano: ${mancano[*]}"
}
pre_spazio() {
    local gb
    gb=$(df -BG --output=avail /media | tail -n 1 | tr -dc '0-9')
    [ "${gb:-0}" -ge "$SPAZIO_MIN_GB" ] || echo "spazio libero su /media ${gb:-?} GB, ne servono $SPAZIO_MIN_GB"
}
pre_ffmpeg() {
    command -v ffmpeg >/dev/null 2>&1 || [ -s "$LAVORO/scaricati/bbb/Big_Buck_Bunny_prova_1080p.mp4" ] || echo "ffmpeg assente e spezzone di prova non in cache"
}

# --- Passi INLINE (non coperti da nessuno script del progetto) ---------------------------------------
inl_progetto() {
    local sporco
    echo "progetto: commit $(git -C "$PROGETTO" rev-parse HEAD)"
    sporco=$(git -C "$PROGETTO" status --porcelain --untracked-files=no | wc -l)
    [ "$sporco" -eq 0 ] || { echo "la copia del progetto ha $sporco file modificati non committati" >&2; return 1; }
}

inl_server() {
    if [ -z "$(pre_server)" ]; then
        echo "server gia' pronto (comandi, KVM, /media): dopo-riavvio.sh non serve"
        return 0
    fi
    [ -z "$(pre_media)" ] || { echo "$(pre_media): va montato a mano da un amministratore" >&2; return 1; }
    if sudo -n true 2>/dev/null; then
        sudo -n bash "$PROGETTO/script/dopo-riavvio.sh" | tee /dev/stderr | tail -n 1 | grep -qx 'SERVER PRONTO'
    else
        echo "server non pronto e sudo chiede la password: lanciare a mano 'echo <password> | sudo -S bash $LAVORO/dopo-riavvio.sh' e poi --da aosp-scarica" >&2
        return 1
    fi
}

inl_aosp_fissa() {
    [ -s "$MANIFEST_FISSATO" ] || { echo "manca $MANIFEST_FISSATO" >&2; return 1; }
    local dst=$AOSP/.repo/manifests/chuwi-fissato.xml tmp
    cp "$MANIFEST_FISSATO" "$dst"
    cd "$AOSP"
    repo init -m chuwi-fissato.xml </dev/null
    repo sync -c --no-tags --no-clone-bundle --force-sync --detach --retry-fetches=5 -j8 </dev/null 2>&1 | tr '\r' '\n'
    tmp=$(mktemp)
    repo manifest -r -o "$tmp"
    if diff -q "$tmp" "$MANIFEST_FISSATO" >/dev/null; then
        echo "AOSP fissato: lo stato dell'albero coincide con manifest-aosp.xml"
        rm -f "$tmp"
    else
        echo "AOSP: lo stato dell'albero DIFFERISCE da manifest-aosp.xml (diff in $tmp)" >&2
        return 1
    fi
}

inl_ndk() {
    # Mesa (compila-mesa.sh, fase sysroot) vuole anche gli oggetti di avvio di bionic nella variante vendor, che "m ndk"
    # da solo non costruisce in una cartella di uscita vuota (scoperto alla ricostruzione del 2026-12-12): si chiedono
    # a ninja per percorso.
    local crt=() f manca=0
    for f in crtbegin_so crtend_so crtbegin_dynamic crtend_android; do
        crt+=("$USCITA/soong/.intermediates/bionic/libc/$f/android_vendor_x86_64/$f.o")
        [ -f "$AOSP/${crt[-1]}" ] || manca=1
    done
    if [ -d "$AOSP/$USCITA/soong/ndk/sysroot/usr/include" ] && [ "$manca" -eq 0 ]; then
        echo "stub NDK e oggetti di avvio vendor gia' presenti in $USCITA"
        return 0
    fi
    OUT_DIR=$USCITA "$SCRIPT_IN_USO/coda-build.sh" ndk-zero -- bash -c "
        source build/envsetup.sh || exit 1
        lunch $BERSAGLIO || exit 1
        m -j$LAVORI_AOSP ndk ${crt[*]}"
}

inl_prova_esc() {
    # ProvaEsc e' un'app di prova (android_test_helper_app) fuori dall'immagine: si compila a parte, e
    # "m ProvaEsc" lascia una copia nella cartella di preparazione system/app, che va tolta (app/prova-esc/Android.bp)
    OUT_DIR=$USCITA "$SCRIPT_IN_USO/coda-build.sh" provaesc-zero -- bash -c "
        source build/envsetup.sh || exit 1
        lunch $BERSAGLIO || exit 1
        m -j$LAVORI_AOSP ProvaEsc" || return 1
    rm -rf "$AOSP/$USCITA/target/product/$PRODOTTO/system/app/ProvaEsc"
    find "$AOSP/$USCITA/soong/.intermediates" -name ProvaEsc.apk -path '*prova-esc*' | grep . >/dev/null ||
        { echo "ProvaEsc.apk non trovato sotto $USCITA/soong dopo m ProvaEsc" >&2; return 1; }
}

inl_archivio() {
    local d=$LAVORO/lavoro/$NOME_LAVORO
    [ -d "$d" ] || { echo "manca $d" >&2; return 1; }
    {
        echo "Ricostruzione del $(date '+%F %T')"
        echo "progetto: commit $(git -C "$PROGETTO" rev-parse HEAD)"
        [ ! -f "$d/live.img.sha256" ] || echo "live.img: $(cat "$d/live.img.sha256")"
        echo
        cat "$VERSIONI"
    } >"$d/VERSIONI-USATE.txt"
    echo "scritto $d/VERSIONI-USATE.txt"
}

# --- Controlli a secco --------------------------------------------------------------------------------
SECCO_PROBLEMI=()   # script/argomenti/prerequisiti/versioni sbagliati
SECCO_MANCANTI=()   # passi senza script, passi a memoria, script non documentati
dire() { echo "$*"; }

# percorso di un file nella copia in uso e confronto con quella del progetto
controlla_script() { # id
    local id=$1 scr=${SCR[$1]} uso=${USO[$1]} out a rc=0 mancano=()
    if [ ! -f "$PROGETTO/$scr" ]; then
        dire "    script: MANCA $PROGETTO/$scr"
        SECCO_PROBLEMI+=("$id: script $scr assente")
        return
    fi
    if [ "$id" = server ]; then
        # dopo-riavvio.sh non ha --help e senza root si ferma subito: si controlla sintassi e riga finale
        if bash -n "$PROGETTO/$scr" && grep -q 'SERVER PRONTO' "$PROGETTO/$scr"; then
            dire "    script: $scr presente, sintassi OK, stampa 'SERVER PRONTO' (nessun --help: non lo prevede)"
        else
            dire "    script: $scr con problemi di sintassi"
            SECCO_PROBLEMI+=("$id: sintassi di $scr")
        fi
    else
        out=$(timeout 30 bash "$PROGETTO/$scr" --help 2>&1) || rc=$?
        if [ "$rc" -ne 0 ] || [ -z "$out" ]; then
            dire "    script: $scr --help NON risponde (codice $rc)"
            SECCO_PROBLEMI+=("$id: $scr --help non risponde")
        else
            for a in ${ATTESI[$id]:-}; do
                grep -qF -- "$a" <<<"$out" || mancano+=("$a")
            done
            if [ "${#mancano[@]}" -eq 0 ]; then
                dire "    script: $scr --help OK, argomenti usati presenti (${ATTESI[$id]:-nessuno})"
            else
                dire "    script: $scr --help non nomina: ${mancano[*]}"
                SECCO_PROBLEMI+=("$id: argomenti non trovati nel --help di $scr: ${mancano[*]}")
            fi
        fi
    fi
    if [ -f "$uso" ]; then
        if cmp -s "$PROGETTO/$scr" "$uso"; then
            dire "    copia in uso: $uso, uguale al progetto"
        else
            dire "    copia in uso: $uso DIVERSA dal progetto (la rimette sincronizza.sh)"
        fi
    else
        dire "    copia in uso: $uso non c'e' (la mette sincronizza.sh, passo \"sincronizza\")"
    fi
    if grep -qF -- "$(basename "$scr")" "$PROGETTO/CLAUDE.md"; then
        dire "    CLAUDE.md: nomina $(basename "$scr")"
    else
        dire "    CLAUDE.md: NON nomina $(basename "$scr") (il passo sta solo nell'aiuto dello script)"
        SECCO_MANCANTI+=("$id: $(basename "$scr") non e' scritto in CLAUDE.md")
    fi
}

stato_oggi() { # id: cosa c'e' oggi sul server
    case $1 in
        aosp-scarica) [ -d "$AOSP/.repo" ] && echo "aosp/.repo presente" || echo "aosp assente" ;;
        kernel-compila) [ -f "$LAVORO/kernel/out/arch/x86/boot/bzImage" ] && echo "kernel/out/bzImage presente" || echo "kernel non compilato" ;;
        chromium-scarica) [ -f "$LAVORO/chromium/src/chrome/VERSION" ] && echo "chromium/src presente" || echo "chromium assente" ;;
        libcamera) [ -f "$VENDOR/libcamera/prebuilt/VERSIONE.txt" ] && echo "prebuilt in uso: $(head -n 1 "$VENDOR/libcamera/prebuilt/VERSIONE.txt")" || echo "libcamera/prebuilt non presente" ;;
        immagine | ndk | mesa) [ -d "$AOSP/$USCITA" ] && echo "$USCITA ESISTE gia' (--esegui rifiuta senza --da)" || echo "$USCITA non esiste" ;;
    esac
}

a_secco_passo() { # numero id
    local n=$1 id=$2 p
    dire ""
    dire "[$n/${#PASSI[@]}] $id - ${DESC[$id]}   [${TIPO[$id]}]"
    if [ -n "${CMD[$id]:-}" ] && [ "${TIPO[$id]}" = SCRIPT ] && [ "$id" != server ]; then
        dire "    comando: ${CMD[$id]}"
    else
        dire "    comando: ${MOSTRA[$id]}"
    fi
    [ -z "${ATTESA[$id]:-}" ] || dire "    attesa: $LOG/${ATTESA[$id]} fino a FINITO OK (lo script si stacca in background)"
    [ -z "${RIGA[$id]:-}" ] || dire "    esito: ultima riga del registro piu' recente = ${RIGA[$id]}"
    if [ -n "${PRE[$id]:-}" ]; then
        p=$("${PRE[$id]}")
        if [ -z "$p" ]; then dire "    prerequisiti di sistema: OK"; else dire "    prerequisiti di sistema: $p"; SECCO_PROBLEMI+=("$id: $p"); fi
    fi
    [ -z "$(stato_oggi "$id")" ] || dire "    oggi: $(stato_oggi "$id")"
    case ${TIPO[$id]} in
        SCRIPT) controlla_script "$id" ;;
        CONTROLLO) dire "    controllo o registrazione interna: non e' un passo di build, nessuno script necessario" ;;
        INLINE)
            if [ -n "${DOCUM[$id]:-}" ] && grep -qF -- "${DOCUM[$id]}" "$PROGETTO/CLAUDE.md"; then
                dire "    nessuno script del progetto fa questo passo: il comando e' scritto qui e descritto in CLAUDE.md (\"${DOCUM[$id]}\")"
            else
                dire "    NESSUNO SCRIPT del progetto fa questo passo: oggi e' un comando scritto qui, non in CLAUDE.md"
                SECCO_MANCANTI+=("$id: passo senza script ne' riga in CLAUDE.md (${DESC[$id]})")
            fi ;;
    esac
}

# Pacchetti installati con apt a mano e non nominati da dopo-riavvio.sh o pacchetti.txt.
controlla_pacchetti_a_mano() {
    local hist=/var/log/apt/history.log noti pk riga trovati=()
    [ -r "$hist" ] || { dire "    (registro apt non leggibile: controllo saltato)"; return; }
    noti=$(cat "$PROGETTO/script/dopo-riavvio.sh" "$PROGETTO/app/browser/pacchetti.txt")
    while read -r riga; do
        for pk in $riga; do
            case $pk in -*) continue ;; esac
            # lo storico ricorda anche i pacchetti poi tolti: contano solo quelli ancora installati
            dpkg-query -W -f='${Status}' "$pk" 2>/dev/null | grep -q 'install ok installed' || continue
            grep -qwF -- "$pk" <<<"$noti" || trovati+=("$pk")
        done
    done < <(sed -n 's/^Commandline: apt\(-get\)\{0,1\} install //p' "$hist")
    if [ "${#trovati[@]}" -eq 0 ]; then
        dire "    nessuno: tutti i pacchetti installati con apt sono in dopo-riavvio.sh o pacchetti.txt"
    else
        dire "    A MEMORIA: pacchetti installati a mano e non in dopo-riavvio.sh/pacchetti.txt: ${trovati[*]}"
        SECCO_MANCANTI+=("pacchetti installati a mano (non in dopo-riavvio.sh): ${trovati[*]}")
    fi
}

confronta() { # componente atteso trovato [avviso]
    if [ "$2" = "$3" ]; then
        dire "    OK     $1: $2"
    elif [ "${4:-}" = avviso ]; then
        dire "    AVVISO $1: versioni dice '$2', trovato '$3'"
    else
        dire "    DIFF   $1: versioni dice '$2', trovato '$3'"
        SECCO_PROBLEMI+=("versioni: $1 non coincide ('$2' contro '$3')")
    fi
}

verifica_versioni() {
    local t v n r
    dire "  - valori scritti negli script del progetto (devono coincidere con \"versioni\")"
    confronta "firmware versione" "$FIRMWARE_VERSIONE" "$(valore "$PROGETTO/kernel/prepara-per-aosp.sh" FW_VERSIONE)"
    confronta "firmware sha256" "$FIRMWARE_SHA256" "$(valore "$PROGETTO/kernel/prepara-per-aosp.sh" FW_SHA256)"
    confronta "meson" "$MESON_VERSIONE" "$(valore "$PROGETTO/grafica/compila-mesa.sh" MESON_VERSIONE)"
    confronta "mako" "$MAKO_VERSIONE" "$(valore "$PROGETTO/grafica/compila-mesa.sh" MAKO_VERSIONE)"
    confronta "pip (Mesa)" "$PIP_VERSIONE" "$(valore "$PROGETTO/grafica/compila-mesa.sh" PIP_VERSIONE)"
    confronta "pyyaml (Mesa)" "$PYYAML_VERSIONE" "$(valore "$PROGETTO/grafica/compila-mesa.sh" PYYAML_VERSIONE)"
    confronta "packaging (Mesa)" "$PACKAGING_VERSIONE" "$(valore "$PROGETTO/grafica/compila-mesa.sh" PACKAGING_VERSIONE)"
    confronta "markupsafe (Mesa)" "$MARKUPSAFE_VERSIONE" "$(valore "$PROGETTO/grafica/compila-mesa.sh" MARKUPSAFE_VERSIONE)"
    confronta "VLC versione" "$VLC_VERSIONE" "$(valore "$PROGETTO/app/vlc/scarica-vlc.sh" VLC_VERSIONE)"
    confronta "VLC sha256" "$VLC_SHA256" "$(valore "$PROGETTO/app/vlc/scarica-vlc.sh" VLC_SHA256)"
    confronta "Big Buck Bunny sha256" "$BBB_ZIP_SHA256" "$(valore "$PROGETTO/app/vlc/scarica-vlc.sh" BBB_ZIP_SHA256)"
    confronta "Sfondi: commit KDE" "$SFONDI_KDE_COMMIT" "$(valore "$PROGETTO/device/sfondo-stile/prepara-sfondi.sh" KDE_COMMIT)"
    confronta "Sfondi: commit elementary" "$SFONDI_ELEMENTARY_COMMIT" "$(valore "$PROGETTO/device/sfondo-stile/prepara-sfondi.sh" ELEMENTARY_COMMIT)"
    confronta "Chromium (app/browser/VERSIONE)" "$CHROMIUM_VERSIONE" "$(tr -d '[:space:]' <"$PROGETTO/app/browser/VERSIONE")"
    confronta "manifest AOSP: progetti" "$AOSP_PROGETTI" "$(grep -c '<project ' "$MANIFEST_FISSATO")"
    confronta "manifest AOSP: progetti con sha1 completo" "$AOSP_PROGETTI" "$(grep -c 'revision="[0-9a-f]\{40\}"' "$MANIFEST_FISSATO")"
    confronta "manifest AOSP: Mesa" "$MESA_COMMIT" "$(sed -n 's/.*name="platform\/external\/mesa3d".*revision="\([0-9a-f]*\)".*/\1/p' "$MANIFEST_FISSATO")"
    confronta "manifest AOSP: linux-firmware di AOSP" "$FIRMWARE_AOSP_COMMIT" "$(sed -n 's/.*name="platform\/external\/linux-firmware".*revision="\([0-9a-f]*\)".*/\1/p' "$MANIFEST_FISSATO")"

    dire "  - stato reale del server"
    if [ -d "$AOSP/.repo" ] && command -v repo >/dev/null 2>&1; then
        t=$(mktemp)
        if (cd "$AOSP" && timeout 120 repo manifest -r -o "$t" >/dev/null 2>&1); then
            if diff -q "$t" "$MANIFEST_FISSATO" >/dev/null; then
                dire "    OK     AOSP: l'albero in uso coincide con manifest-aosp.xml (repo manifest -r)"
            else
                dire "    AVVISO AOSP: l'albero in uso DIFFERISCE dal manifest salvato ($(diff "$t" "$MANIFEST_FISSATO" | grep -c '^<') righe diverse)"
            fi
        else
            dire "    AVVISO AOSP: repo manifest -r non riuscito"
        fi
        rm -f "$t"
        confronta "AOSP external/mesa3d (commit in uso)" "$MESA_COMMIT" "$(git -C "$AOSP/external/mesa3d" rev-parse HEAD 2>/dev/null || echo ?)"
        confronta "Mesa VERSION" "$MESA_VERSIONE" "$(cat "$AOSP/external/mesa3d/VERSION" 2>/dev/null || echo ?)"
        confronta "clang di AOSP" "$AOSP_CLANG" "$(sed -n 's/.*ClangDefaultVersion *= *"\(clang-r[0-9a-z]*\)".*/\1/p' "$AOSP/build/soong/cc/config/global.go" 2>/dev/null | head -n 1)"
        confronta "rust di AOSP" "$AOSP_RUST" "$(sed -n 's/.*RustDefaultVersion *= *"\([0-9.]*\)".*/\1/p' "$AOSP/build/soong/rust/config/global.go" 2>/dev/null | head -n 1)"
    else
        dire "    AVVISO AOSP: albero non presente, controllo saltato"
    fi
    confronta "libcamera tag (hal/libcamera/prepara-libcamera.sh)" "$LIBCAMERA_TAG" "$(valore "$PROGETTO/hal/libcamera/prepara-libcamera.sh" LIBCAMERA_TAG)"
    confronta "libcamera commit (hal/libcamera/prepara-libcamera.sh)" "$LIBCAMERA_COMMIT" "$(valore "$PROGETTO/hal/libcamera/prepara-libcamera.sh" LIBCAMERA_COMMIT)"
    confronta "libcamera URL (hal/libcamera/prepara-libcamera.sh)" "$LIBCAMERA_URL" "$(valore "$PROGETTO/hal/libcamera/prepara-libcamera.sh" LIBCAMERA_URL)"
    confronta "meson di libcamera tag (prepara-libcamera.sh)" "$MESON_LIBCAMERA_TAG" "$(valore "$PROGETTO/hal/libcamera/prepara-libcamera.sh" MESON_TAG)"
    confronta "meson di libcamera commit (prepara-libcamera.sh)" "$MESON_LIBCAMERA_COMMIT" "$(valore "$PROGETTO/hal/libcamera/prepara-libcamera.sh" MESON_COMMIT)"
    confronta "meson di libcamera URL (prepara-libcamera.sh)" "$MESON_LIBCAMERA_URL" "$(valore "$PROGETTO/hal/libcamera/prepara-libcamera.sh" MESON_URL)"
    confronta "provider AIDL Raspberry Vanilla commit (prepara-libcamera.sh)" "$RASPBERRY_VANILLA_COMMIT" "$(valore "$PROGETTO/hal/libcamera/prepara-libcamera.sh" RV_COMMIT)"
    confronta "kernel tag (kernel/scarica-sorgenti.sh)" "$KERNEL_TAG" "$(valore "$PROGETTO/kernel/scarica-sorgenti.sh" KERNEL_TAG)"
    confronta "kernel commit (kernel/scarica-sorgenti.sh)" "$KERNEL_COMMIT" "$(valore "$PROGETTO/kernel/scarica-sorgenti.sh" KERNEL_COMMIT)"
    confronta "kernel URL (kernel/scarica-sorgenti.sh)" "$KERNEL_URL" "$(valore "$PROGETTO/kernel/scarica-sorgenti.sh" KERNEL_URL)"
    if [ -d "$KERNEL_ORIGINE/.git" ]; then
        dire "    INFO   kernel: $KERNEL_ORIGINE (altro progetto) esiste ma compila-kernel.sh non lo usa piu': i sorgenti vengono dal tag (scarica-sorgenti.sh)"
    fi
    if [ -f "$KERNEL_SRC/Makefile" ]; then
        confronta "kernel/src (VERSION.PATCHLEVEL)" "7.3" "$(sed -n 's/^\(VERSION\|PATCHLEVEL\) = //p' "$KERNEL_SRC/Makefile" | head -n 2 | paste -sd.)"
    fi
    r=$(sed -n '1s/^linux-firmware //p' "$AOSP/device/chuwiandroid/x86_64/prebuilt/moduli/firmware.stamp" 2>/dev/null || true)
    if [ -n "$r" ]; then confronta "firmware in uso (firmware.stamp)" "$FIRMWARE_VERSIONE" "$r" avviso; fi
    if [ -d "$LAVORO/chromium/src/.git" ] || [ -f "$LAVORO/chromium/src/chrome/VERSION" ]; then
        confronta "Chromium commit" "$CHROMIUM_COMMIT" "$(git -C "$LAVORO/chromium/src" rev-parse HEAD 2>/dev/null || echo ?)"
        v=$(awk -F= '{x[$1]=$2} END{printf "%s.%s.%s.%s", x["MAJOR"], x["MINOR"], x["BUILD"], x["PATCH"]}' "$LAVORO/chromium/src/chrome/VERSION")
        confronta "Chromium chrome/VERSION" "$CHROMIUM_VERSIONE" "$v"
        v=$(git -C "$LAVORO/chromium/depot_tools" rev-parse HEAD 2>/dev/null || echo ?)
        if [ "$v" = "$DEPOT_TOOLS_COMMIT_VISTO" ]; then
            dire "    AVVISO depot_tools $v: NON fissato (clone del ramo principale); coincide solo per ora"
        else
            dire "    AVVISO depot_tools: era $DEPOT_TOOLS_COMMIT_VISTO, ora $v (non fissato)"
        fi
    fi
    if [ -f "$LAVORO/libcamera/src/.chuwi-commit" ]; then
        confronta "libcamera/src (commit in uso)" "$LIBCAMERA_COMMIT" "$(cat "$LAVORO/libcamera/src/.chuwi-commit")"
    fi
    if [ -f "$VENDOR/libcamera/prebuilt/VERSIONE.txt" ]; then
        confronta "libcamera prebuilt in uso (VERSIONE.txt)" "libcamera $LIBCAMERA_TAG ($LIBCAMERA_COMMIT)" "$(head -n 1 "$VENDOR/libcamera/prebuilt/VERSIONE.txt")"
    fi
    if [ -d "$LAVORO/kernel/esterni/chuwi-hi10x1-cameras/.git" ]; then
        confronta "repository fotocamere" "$CAMERE_COMMIT" "$(git -C "$LAVORO/kernel/esterni/chuwi-hi10x1-cameras" rev-parse HEAD)"
    fi
    confronta "QEMU" "$QEMU_VERSIONE" "$(qemu-system-x86_64 --version 2>/dev/null | sed -n '1s/.*version \([0-9.]*\).*/\1/p')"
    confronta "repo launcher" "$REPO_LAUNCHER" "$(repo --version 2>/dev/null | sed -n 's/^repo launcher version //p')" avviso
    n=0
    while read -r pk ver; do
        case $pk in '#'* | '') continue ;; esac
        [ "$(dpkg-query -W -f='${Version}' "$pk" 2>/dev/null || true)" = "$ver" ] || n=$((n + 1))
    done <"$PROGETTO/$HOST_PACCHETTI_FILE"
    dire "    INFO   pacchetti Debian: $n pacchetti con versione diversa da pacchetti-host.txt (apt non li fissa)"
}

a_secco() {
    local i=0 id
    echo "=== ricostruisci.sh --a-secco: $(date '+%F %T'), progetto $PROGETTO (commit $(git -C "$PROGETTO" rev-parse --short HEAD)) ==="
    echo "bersaglio $BERSAGLIO, uscita OUT_DIR=$USCITA, lavoro lavoro/$NOME_LAVORO, lavori AOSP $LAVORI_AOSP, lavori Chromium $LAVORI_CHROMIUM"
    case $PROGETTO in
        "$LAVORO/progetto") ;;
        *) echo "AVVISO: la copia del progetto e' $PROGETTO, non $LAVORO/progetto: --esegui lo rifiuterebbe" ;;
    esac
    definisci_passi
    for id in "${PASSI[@]}"; do
        i=$((i + 1))
        a_secco_passo "$i" "$id"
    done
    echo
    echo "=== Passi a memoria e dipendenze fuori dal progetto ==="
    echo "  - pacchetti apt"
    controlla_pacchetti_a_mano
    echo "  - cartelle e stato fuori dal progetto che gli script usano"
    if [[ " ${CMD[mesa]} " == *" --da-zero "* ]]; then
        echo "    lavoro/1-F: compila-mesa.sh --da-zero lavora in lavoro/mesa-da-zero, cancellata e ricreata (strumenti pip, .deb, mesa-src, sysroot): la cache di lavoro/1-F non si usa"
    else
        echo "    lavoro/1-F: compila-mesa.sh lavora in una cartella fissa con cache (strumenti pip, .deb, mesa-src): una ricostruzione vera dovrebbe cancellarla"
        SECCO_MANCANTI+=("mesa: il comando non usa compila-mesa.sh --da-zero (cache di lavoro/1-F non ricreata da zero)")
    fi
    echo "    sudo e montaggio di /media: passi manuali (password di nicfio, mount): non automatizzabili"
    echo "    ordine di prepara-per-aosp.sh e ndk con OUT_DIR=$USCITA vuoto: non provato (da confermare alla prima esecuzione)"
    echo "    aosp-fissa: repo sync alle revisioni del manifest salvato non ancora provato (nessun repo sync fatto in questa preparazione)"
    echo
    echo "=== Versioni ==="
    verifica_versioni
    if [ -d "$AOSP/$USCITA" ]; then
        echo "AVVISO: $AOSP/$USCITA esiste gia': --esegui rifiuterebbe di partire senza --da"
    fi
    echo
    echo "=== Riepilogo ==="
    echo "passi: ${#PASSI[@]}; problemi (script, argomenti, prerequisiti, versioni): ${#SECCO_PROBLEMI[@]}; passi mancanti o a memoria: ${#SECCO_MANCANTI[@]}"
    local x
    for x in "${SECCO_PROBLEMI[@]}"; do echo "  PROBLEMA: $x"; done
    for x in "${SECCO_MANCANTI[@]}"; do echo "  MANCANTE: $x"; done
    local tutto=("${SECCO_PROBLEMI[@]}" "${SECCO_MANCANTI[@]}") ris
    if [ "${#tutto[@]}" -eq 0 ]; then
        ris="RICOSTRUISCI A SECCO: SI"
    else
        ris="RICOSTRUISCI A SECCO: NO ($(printf '%s; ' "${tutto[@]}" | sed 's/; $//'))"
    fi
    echo "$ris"
    echo "$ris" >"$STATO_SECCO"
    [ "${#tutto[@]}" -eq 0 ]
}

# --- Esecuzione vera ----------------------------------------------------------------------------------
aspetta() { # file di stato
    local f=$LOG/$1 s
    sleep 5
    while :; do
        s=$(cat "$f" 2>/dev/null || echo "assente")
        case $s in
            "IN CORSO"*) sleep 30 ;;
            "FINITO OK") return 0 ;;
            *) echo "stato $1: $s"; return 1 ;;
        esac
    done
}

riga_finale() { # prefisso atteso
    local l ultima
    l=$(ls -1t "$LOG"/"$1"-*.log 2>/dev/null | head -n 1 || true)
    [ -n "$l" ] || { echo "nessun registro $1-*.log"; return 1; }
    ultima=$(grep -v '^[[:space:]]*$' "$l" | tail -n 1)
    [ "$ultima" = "$2" ] || { echo "ultima riga di $l: '$ultima' (attesa '$2')"; return 1; }
}

lavoratore() {
    local da=${1:-} n=0 id inizio=$SECONDS tot r
    passo="errore imprevisto"
    riga_err=""
    finale=0
    trap 'riga_err=" (riga $LINENO)"' ERR
    trap 'rc=$?; if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
            echo "FALLITO: ${passo}${riga_err}" >"$STATO"
            echo "[$(date +%T)] FALLITO: ${passo}${riga_err}"
            echo "RICOSTRUISCI: NO (${passo}${riga_err})"
          fi' EXIT
    definisci_passi
    tot=${#PASSI[@]}
    echo "=== ricostruisci.sh --esegui: $(date '+%F %T'), lavoro lavoro/$NOME_LAVORO, uscita $USCITA ==="
    [ -z "$da" ] || echo "riparto dal passo $da"
    local trovato=0
    [ -n "$da" ] || trovato=1
    for id in "${PASSI[@]}"; do
        n=$((n + 1))
        [ "$trovato" -eq 1 ] || { [ "$id" = "$da" ] && trovato=1 || continue; }
        passo="passo $n/$tot $id"
        echo "IN CORSO: passo $n/$tot $id" >"$STATO"
        echo
        echo "[$(date +%T)] === passo $n/$tot: $id - ${DESC[$id]} ==="
        if [ -n "${PRE[$id]:-}" ]; then
            local p
            p=$("${PRE[$id]}")
            [ -z "$p" ] || { passo="passo $id: prerequisito: $p"; return 1; }
        fi
        echo "comando: ${MOSTRA[$id]:-${CMD[$id]}}"
        (cd "$AOSP" && export OUT_DIR=$USCITA && eval "${CMD[$id]}" 8>&-) || { passo="passo $id: comando fallito"; return 1; }
        if [ -n "${ATTESA[$id]:-}" ]; then
            aspetta "${ATTESA[$id]}" || { passo="passo $id: lo script ha fallito (stato ${ATTESA[$id]})"; return 1; }
        fi
        if [ -n "${RIGA[$id]:-}" ]; then
            r=$(riga_finale "${PREFISSO[$id]}" "${RIGA[$id]}") || { passo="passo $id: $r"; return 1; }
        fi
        echo "[$(date +%T)] passo $id: OK"
    done
    local durata=$((SECONDS - inizio))
    printf 'Tempo impiegato: %dh %02dm %02ds\n' $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    finale=1
    echo "FINITO OK" >"$STATO"
    echo "RICOSTRUISCI: SI"
}

mostra_stato() {
    local f ultimo
    for f in "$STATO" "$STATO_SECCO"; do
        [ -f "$f" ] && echo "$(basename "$f"): $(cat "$f")"
    done
    if [ -d "$LOG" ] && ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null; then
        echo "Processo: in esecuzione"
    else
        echo "Processo: non in esecuzione"
    fi
    ultimo=$(ls -1t "$LOG"/$NOME-2*.log 2>/dev/null | head -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

# --- Avvio ----------------------------------------------------------------------------------------------
MODO=secco
DA=""
INTERNO=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --elenco) definisci_passi; printf '%s\n' "${PASSI[@]}"; exit 0 ;;
        --a-secco) MODO=secco; shift ;;
        --esegui) MODO=esegui; shift ;;
        --interno) INTERNO=1; shift ;; # uso riservato: lo passa lo script a se stesso
        --nome) [ $# -ge 2 ] || errore_uso "--nome vuole un valore"; NOME_LAVORO=$2; shift 2 ;;
        --da) [ $# -ge 2 ] || errore_uso "--da vuole un valore"; DA=$2; shift 2 ;;
        *) errore_uso "argomento sconosciuto: $1" ;;
    esac
done
[[ "$NOME_LAVORO" =~ ^[A-Za-z0-9._-]+$ ]] || errore_uso "nome non valido: $NOME_LAVORO"
export RICOSTRUISCI_NOME=$NOME_LAVORO

[ -d "$LOG" ] || { echo "ricostruisci.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }

if [ "$MODO" = secco ]; then
    REG=$LOG/$NOME-a-secco-$(date +%F-%H%M).log
    rc=0
    a_secco 2>&1 | tee -a "$REG" || true
    rc=${PIPESTATUS[0]}
    exit "$rc"
fi

if [ "$INTERNO" -eq 1 ]; then
    lavoratore "$DA"
    exit 0
fi

# --esegui: controlli prima di staccarsi
definisci_passi
if [ -n "$DA" ]; then
    ok=0
    for id in "${PASSI[@]}"; do [ "$id" != "$DA" ] || ok=1; done
    [ "$ok" -eq 1 ] || errore_uso "passo sconosciuto: $DA (vedere --elenco)"
fi
[ "$PROGETTO" = "$LAVORO/progetto" ] || { echo "ricostruisci.sh: --esegui va lanciato dalla copia $LAVORO/progetto (questa e' $PROGETTO)" >&2; exit 1; }
inl_progetto || exit 1
if [ -z "$DA" ] && [ -d "$AOSP/$USCITA" ]; then
    echo "ricostruisci.sh: $AOSP/$USCITA esiste gia': non e' una build da zero. Per riprendere: --da <passo>; per ripartire: toglierla a mano." >&2
    exit 1
fi
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "ricostruisci.sh: una ricostruzione e' gia' in corso (vedere: ricostruisci.sh --stato)" >&2
    exit 1
fi
REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO: avvio" >"$STATO"
setsid nohup bash "$SELF" --esegui --interno --nome "$NOME_LAVORO" ${DA:+--da "$DA"} >>"$REG" 2>&1 </dev/null &
echo "Ricostruzione avviata in background (pid $!, lavoro/$NOME_LAVORO)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
