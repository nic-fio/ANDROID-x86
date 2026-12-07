#!/usr/bin/env bash
# Procedura di aggiornamento (fase 6.7): cerca le versioni nuove dei componenti esterni DENTRO la stessa
# versione principale, mostra l'elenco "da -> a", e (solo con --esegui, dopo conferma) aggiorna "versioni" e gli
# script che ne ripetono i valori, rifa' la ricostruzione da zero (ricostruisci.sh), lancia il collaudo
# (script/prove/collaudo.sh) e, se COLLAUDO: SI, produce l'immagine con impronta e riepilogo dei cambiamenti.
# Da lanciare sul server come utente nicfio, dalla copia del progetto (/media/CHUWI-ANDROID/progetto).
#   --a-secco (predefinita): solo il controllo delle versioni (in primo piano, qualche secondo, rete in sola
#                            lettura verso le fonti pubbliche gia' usate dagli script scarica-*); non scrive nulla.
#   --esegui: la procedura vera, in background (ORE di build). Chiede conferma PRIMA di staccarsi.
#   --versioni-finte FILE: prova senza rete e senza build (vedere --help).
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
LOG=$LAVORO/log
NOME=aggiorna
STATO=$LOG/$NOME.stato
STATO_SECCO=$LOG/$NOME-a-secco.stato
STATO_PROVA=$LOG/$NOME-prova.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
PROGETTO=$(dirname "$DIR")
VERSIONI=$PROGETTO/versioni
RICOSTRUISCI=$DIR/ricostruisci.sh
# Il collaudo nasce sul ramo binario-6-C (script/prove/collaudo.sh): lo si chiama per nome e se manca ci si ferma.
# AGGIORNA_COLLAUDO serve solo per provare questo script con un altro collaudo.
COLLAUDO=${AGGIORNA_COLLAUDO:-$PROGETTO/script/prove/collaudo.sh}
# shellcheck disable=SC2100 # falso positivo: e' un nome di cartella, non un'operazione aritmetica
USCITA=out-zero            # stessa uscita che usa ricostruisci.sh
PRODOTTO=chuwiandroid_x86_64
KERNEL_STABLE_URL=https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git
FIRMWARE_BASE=https://cdn.kernel.org/pub/linux/kernel/firmware
CHROMIUM_API='https://versionhistory.googleapis.com/v1/chrome/platforms/android/channels/stable/versions?pageSize=1&orderBy=version%20desc'
VLC_BASE=https://get.videolan.org/vlc-android
ATTESA_RICOSTRUZIONE=172800   # secondi massimi di attesa della ricostruzione (48 ore)
ATTESA_COLLAUDO=86400         # secondi massimi di attesa del collaudo (24 ore)
FINTE=""                      # file delle versioni finte (--versioni-finte); vuoto = rete vera
SIMULA=0                      # 1 = prova con versioni finte: niente rete, niente build, niente modifiche vere
FERMA_AL=""                   # in simulazione: passo al quale fermarsi (da FINTO_FERMA_AL_PASSO)

# shellcheck source=/dev/null
. "$VERSIONI"

usage() {
    cat <<'EOF'
uso: aggiorna.sh [--a-secco]
     aggiorna.sh --esegui
     aggiorna.sh --a-secco|--esegui --versioni-finte FILE
     aggiorna.sh --stato
     aggiorna.sh --help

Procedura di aggiornamento (fase 6.7): versioni nuove dei componenti esterni, dentro la stessa versione
principale, e (solo --esegui) ricostruzione, collaudo e immagine da usare.

  --a-secco   (predefinita) controlla le fonti pubbliche (git ls-remote, API delle versioni di Chrome, elenchi
              di kernel.org e videolan.org: solo lettura, nessun dato personale) e stampa una riga per
              componente: "componente: da -> a", oppure "invariato", oppure "salto di versione principale:
              fuori procedura". Poi elenca i passi di --esegui e i loro prerequisiti. Non scrive nulla
              (solo il registro). Ultima riga: AGGIORNA A SECCO: <n> aggiornamenti, <m> fuori procedura,
              <k> errori di rete
  --esegui    procedura vera, in background (ORE di build, centinaia di GB): controlla i prerequisiti, mostra
              la tabella e CHIEDE CONFERMA (solo da terminale); poi, staccato dal terminale:
                1. versioni    aggiorna "versioni" e gli script che ne ripetono i valori, aggiorna il manifest
                               AOSP se il ramo e' avanzato, mette da parte kernel/src se il kernel cambia,
                               committa (ricostruisci.sh vuole la copia pulita)
                2. ricostruzione  script/ricostruisci.sh --esegui
                3. collaudo    script/prove/collaudo.sh (deve esistere: altrimenti si ferma PRIMA di iniziare)
                4. immagine    solo se COLLAUDO: SI: copia in /media/CHUWI-ANDROID/immagini/<nome>/ con sha256
                               e riepilogo dei cambiamenti
              Ultima riga del registro: AGGIORNA: SI | AGGIORNA: NO (passo, motivo)
  --versioni-finte FILE
              prova: al posto della rete usa le "versioni nuove" scritte in FILE, righe CHIAVE="valore" con le
              stesse chiavi di "versioni" (KERNEL_TAG, KERNEL_COMMIT, CHROMIUM_VERSIONE, FIRMWARE_VERSIONE,
              LIBCAMERA_TAG, MESON_VERSIONE, VLC_VERSIONE, AOSP_MANIFEST_COMMIT, MESA_VERSIONE...); una chiave
              mancante = componente invariato; i valori accessori mancanti (commit, sha256) sono inventati.
              Con --esegui la procedura gira in primo piano, in SIMULAZIONE: modifica solo una copia
              temporanea dei file, controlla che "versioni" e gli script restino coerenti, non lancia
              ricostruzione ne' collaudo, e si ferma al passo FINTO_FERMA_AL_PASSO=<versioni|ricostruzione|
              collaudo|immagine> se scritto in FILE (altrimenti si ferma solo se il collaudo non esiste)
  --stato     stato dell'ultima esecuzione (e dell'ultimo a secco) e ultime righe del registro
  -h, --help  mostra questo aiuto

Salti di versione principale (kernel 7.4, Android 18, Chromium 160...) restano FUORI: sono lavori a se'.
Non controllati (non fissati o non versionati): depot_tools, strumento repo, pacchetti Debian, mako/pip/pyyaml/
packaging/markupsafe di Mesa, patch nostre. Dopo un aggiornamento del kernel la stringa di rilascio e il
controllo di check-capitolo-1.sh ("7.3.0-chuwi-android") vanno riguardati a mano.
Formato dell'immagine finale: oggi live.img + sha256; si cambia in un punto solo (funzione produci_immagine).
Registro: /media/CHUWI-ANDROID/log/aggiorna-<AAAA-MM-GG-HHMM>.log (a secco: aggiorna-a-secco-...)
Stato (una riga): /media/CHUWI-ANDROID/log/aggiorna.stato   IN CORSO: ... | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "aggiorna.sh: $1" >&2
    echo "provare: aggiorna.sh --help" >&2
    exit 2
}

dire() { printf '%s\n' "$*"; }

# --- Fonti di rete (solo lettura) e versioni finte ------------------------------------------------------
rete_testo() { curl -fsS -m 40 --retry 2 "$1"; }
git_remoto() { GIT_TERMINAL_PROMPT=0 timeout 90 git ls-remote "$@"; }

finto() { # chiave -> valore scritto nel file delle versioni finte (vuoto se manca)
    sed -n "s/^$1=\"\{0,1\}\([^\"]*\)\"\{0,1\}\$/\1/p" "$FINTE" | tail -n 1
}

dato() { # chiave comando... : valore dal file finto, se c'e', oppure dal comando di rete
    local k=$1
    shift
    if [ -n "$FINTE" ]; then finto "$k"; else "$@"; fi
}

zeri() { printf '%0*d' "$1" 0; }

piu_nuovo() { # A B : vero se la versione A e' strettamente piu' recente di B
    [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" = "$1" ]
}

punta_ramo() { # url-repo -> commit in punta al ramo AOSP
    local c
    c=$(git_remoto "$1" "refs/heads/$AOSP_RAMO" | cut -f1 | head -n 1) || return 1
    [[ "$c" =~ ^[0-9a-f]{40}$ ]] || return 1
    echo "$c"
}

tag_massimo() { # url espressione-regolare-dei-nomi glob : il tag piu' recente (sort -V)
    local t
    t=$(git_remoto --tags "$1" "refs/tags/$3" | sed -n 's|^[0-9a-f]*\trefs/tags/\([^^]*\)$|\1|p' \
        | grep -E "$2" | sort -V | tail -n 1) || return 1
    [ -n "$t" ] || return 1
    echo "$t"
}

commit_tag() { # url tag -> commit a cui punta il tag (non l'oggetto tag)
    local out c
    out=$(git_remoto --tags "$1" "refs/tags/$2" "refs/tags/$2^{}") || return 1
    c=$(sed -n 's|^\([0-9a-f]*\)\trefs/tags/.*\^{}$|\1|p' <<<"$out" | head -n 1)
    [ -n "$c" ] || c=$(cut -f1 <<<"$out" | head -n 1)
    [[ "$c" =~ ^[0-9a-f]{40}$ ]] || return 1
    echo "$c"
}

versione_gitiles() { # url-repo commit -> contenuto del file VERSION
    rete_testo "$1/+/$2/VERSION?format=TEXT" | base64 -d | head -n 1 | tr -d '[:space:]'
}

# --- Tabella dei risultati -----------------------------------------------------------------------------------
declare -A NUOVO=()      # chiave di "versioni" -> valore nuovo, solo per i componenti da aggiornare
R_NOME=() R_DA=() R_A=() R_ESITO=()   # esiti: INV (invariato), AGG, SALTO (fuori procedura), ERR (rete)
IDX_AOSP=-1

riga() { # nome da a esito
    R_NOME+=("$1")
    R_DA+=("$2")
    R_A+=("$3")
    R_ESITO+=("$4")
}

testo_riga() { # indice
    local i=$1
    case ${R_ESITO[$i]} in
        INV) echo "${R_NOME[$i]}: ${R_DA[$i]}: invariato" ;;
        AGG) echo "${R_NOME[$i]}: ${R_DA[$i]} -> ${R_A[$i]}" ;;
        SALTO) echo "${R_NOME[$i]}: ${R_DA[$i]} -> ${R_A[$i]}: salto di versione principale: fuori procedura" ;;
        *) echo "${R_NOME[$i]}: ${R_DA[$i]}: ERRORE (${R_A[$i]})" ;;
    esac
}

# --- Controllo delle versioni --------------------------------------------------------------------------------
controlla_aosp() {
    local url=${AOSP_MANIFEST_URL%/manifest} tip v
    local idx
    # manifest del ramo
    if ! tip=$(dato AOSP_MANIFEST_COMMIT punta_ramo "$AOSP_MANIFEST_URL"); then
        riga "AOSP (manifest $AOSP_RAMO)" "${AOSP_MANIFEST_COMMIT:0:12}" "fonte non raggiungibile" ERR
    elif [ -z "$tip" ] || [ "$tip" = "$AOSP_MANIFEST_COMMIT" ]; then
        riga "AOSP (manifest $AOSP_RAMO)" "${AOSP_MANIFEST_COMMIT:0:12}" "" INV
    else
        riga "AOSP (manifest $AOSP_RAMO)" "${AOSP_MANIFEST_COMMIT:0:12}" "${tip:0:12}" AGG
        NUOVO[AOSP_MANIFEST_COMMIT]=$tip
    fi
    IDX_AOSP=$((${#R_NOME[@]} - 1))
    # Mesa: i sorgenti sono quelli di AOSP (external/mesa3d), la stessa serie
    if ! tip=$(dato MESA_COMMIT punta_ramo "$url/external/mesa3d"); then
        riga "Mesa (external/mesa3d di AOSP)" "$MESA_VERSIONE ${MESA_COMMIT:0:12}" "fonte non raggiungibile" ERR
    elif [ -z "$tip" ] || [ "$tip" = "$MESA_COMMIT" ]; then
        riga "Mesa (external/mesa3d di AOSP)" "$MESA_VERSIONE ${MESA_COMMIT:0:12}" "" INV
    else
        if ! v=$(dato MESA_VERSIONE versione_gitiles "$url/external/mesa3d" "$tip") || [ -z "$v" ]; then v=$MESA_VERSIONE; fi
        [ -n "$v" ] || v=$MESA_VERSIONE
        idx=$(printf '%s' "$v" | cut -d. -f1,2)
        if [ "$idx" = "$(printf '%s' "$MESA_VERSIONE" | cut -d. -f1,2)" ]; then
            riga "Mesa (external/mesa3d di AOSP)" "$MESA_VERSIONE ${MESA_COMMIT:0:12}" "$v ${tip:0:12} (con l'aggiornamento di AOSP)" AGG
        else
            riga "Mesa (external/mesa3d di AOSP)" "$MESA_VERSIONE ${MESA_COMMIT:0:12}" "$v ${tip:0:12}" SALTO
            MESA_SALTO=$v
        fi
    fi
    # linux-firmware di AOSP
    if ! tip=$(dato FIRMWARE_AOSP_COMMIT punta_ramo "$url/external/linux-firmware"); then
        riga "linux-firmware di AOSP (sottoinsieme)" "${FIRMWARE_AOSP_COMMIT:0:12}" "fonte non raggiungibile" ERR
    elif [ -z "$tip" ] || [ "$tip" = "$FIRMWARE_AOSP_COMMIT" ]; then
        riga "linux-firmware di AOSP (sottoinsieme)" "${FIRMWARE_AOSP_COMMIT:0:12}" "" INV
    else
        riga "linux-firmware di AOSP (sottoinsieme)" "${FIRMWARE_AOSP_COMMIT:0:12}" "${tip:0:12} (con l'aggiornamento di AOSP)" AGG
    fi
}

controlla_chromium() {
    local v c
    if ! v=$(dato CHROMIUM_VERSIONE chromium_stabile); then
        riga "Chromium stabile (Android)" "$CHROMIUM_VERSIONE" "fonte non raggiungibile" ERR
    elif [ -z "$v" ] || ! piu_nuovo "$v" "$CHROMIUM_VERSIONE"; then
        riga "Chromium stabile (Android)" "$CHROMIUM_VERSIONE" "" INV
    elif [ "${v%%.*}" != "${CHROMIUM_VERSIONE%%.*}" ]; then
        riga "Chromium stabile (Android)" "$CHROMIUM_VERSIONE" "$v" SALTO
    elif ! c=$(dato CHROMIUM_COMMIT commit_tag "$CHROMIUM_URL" "$v"); then
        riga "Chromium stabile (Android)" "$CHROMIUM_VERSIONE" "tag $v non trovato su $CHROMIUM_URL" ERR
    else
        [ -n "$c" ] || c=$(zeri 40)
        riga "Chromium stabile (Android)" "$CHROMIUM_VERSIONE" "$v" AGG
        NUOVO[CHROMIUM_VERSIONE]=$v
        NUOVO[CHROMIUM_COMMIT]=$c
    fi
}

chromium_stabile() {
    rete_testo "$CHROMIUM_API" | sed -n 's/.*"version": *"\([0-9.]*\)".*/\1/p' | head -n 1
}

controlla_kernel() {
    local serie=${KERNEL_TAG#v} t c cur
    serie=$(printf '%s' "$serie" | cut -d. -f1,2)
    cur=${KERNEL_TAG#v}
    [[ "$cur" == *.*.* ]] || cur=$cur.0
    if ! t=$(dato KERNEL_TAG tag_massimo "$KERNEL_STABLE_URL" "^v${serie//./\\.}\\.[0-9]+\$" "v$serie.*"); then
        riga "kernel Linux $serie.y" "$KERNEL_TAG" "fonte non raggiungibile" ERR
    elif [ -z "$t" ] || ! piu_nuovo "${t#v}" "$cur"; then
        riga "kernel Linux $serie.y" "$KERNEL_TAG" "" INV
    elif [ "$(printf '%s' "${t#v}" | cut -d. -f1,2)" != "$serie" ]; then
        riga "kernel Linux $serie.y" "$KERNEL_TAG" "$t" SALTO
    elif ! c=$(dato KERNEL_COMMIT commit_tag "$KERNEL_STABLE_URL" "$t"); then
        riga "kernel Linux $serie.y" "$KERNEL_TAG" "tag $t non risolto" ERR
    else
        [ -n "$c" ] || c=$(zeri 40)
        riga "kernel Linux $serie.y" "$KERNEL_TAG" "$t" AGG
        NUOVO[KERNEL_TAG]=$t
        NUOVO[KERNEL_COMMIT]=$c
        NUOVO[KERNEL_URL]=$KERNEL_STABLE_URL
    fi
}

firmware_ultimo() {
    rete_testo "$FIRMWARE_BASE/" | grep -o 'linux-firmware-[0-9]\{8\}\.tar\.xz"' | sed 's/linux-firmware-\(.*\)\.tar\.xz"/\1/' \
        | sort -u | tail -n 1
}

firmware_sha256() { # versione -> sha256 dall'elenco firmato accanto all'archivio
    rete_testo "$FIRMWARE_BASE/sha256sums.asc" | sed -n "s/^\([0-9a-f]\{64\}\)  linux-firmware-$1\.tar\.xz\$/\1/p" | head -n 1
}

controlla_firmware() {
    local v s
    if ! v=$(dato FIRMWARE_VERSIONE firmware_ultimo); then
        riga "linux-firmware (kernel.org)" "$FIRMWARE_VERSIONE" "fonte non raggiungibile" ERR
    elif [ -z "$v" ] || ! piu_nuovo "$v" "$FIRMWARE_VERSIONE"; then
        riga "linux-firmware (kernel.org)" "$FIRMWARE_VERSIONE" "" INV
    elif ! s=$(dato FIRMWARE_SHA256 firmware_sha256 "$v") || { [ -z "$FINTE" ] && [ -z "$s" ]; }; then
        riga "linux-firmware (kernel.org)" "$FIRMWARE_VERSIONE" "sha256 di $v non trovato" ERR
    else
        [ -n "$s" ] || s=$(zeri 64)
        riga "linux-firmware (kernel.org)" "$FIRMWARE_VERSIONE" "$v" AGG
        NUOVO[FIRMWARE_VERSIONE]=$v
        NUOVO[FIRMWARE_SHA256]=$s
        NUOVO[FIRMWARE_URL]=$FIRMWARE_BASE/linux-firmware-$v.tar.xz
    fi
}

controlla_libcamera() {
    local serie t c
    serie=$(printf '%s' "${LIBCAMERA_TAG#v}" | cut -d. -f1,2)   # 0.x: la serie e' major.minor
    if ! t=$(dato LIBCAMERA_TAG tag_massimo "$LIBCAMERA_URL" "^v${serie//./\\.}\\.[0-9]+\$" "v$serie.*"); then
        riga "libcamera $serie.y" "$LIBCAMERA_TAG" "fonte non raggiungibile" ERR
    elif [ -z "$t" ] || ! piu_nuovo "${t#v}" "${LIBCAMERA_TAG#v}"; then
        riga "libcamera $serie.y" "$LIBCAMERA_TAG" "" INV
    elif ! c=$(dato LIBCAMERA_COMMIT commit_tag "$LIBCAMERA_URL" "$t"); then
        riga "libcamera $serie.y" "$LIBCAMERA_TAG" "tag $t non risolto" ERR
    else
        [ -n "$c" ] || c=$(zeri 40)
        riga "libcamera $serie.y" "$LIBCAMERA_TAG" "$t" AGG
        NUOVO[LIBCAMERA_TAG]=$t
        NUOVO[LIBCAMERA_COMMIT]=$c
    fi
}

controlla_meson() {
    local mag=${MESON_VERSIONE%%.*} v c
    # solo versioni definitive (niente rc); stessa versione principale (1.x)
    if ! v=$(dato MESON_VERSIONE tag_massimo "$MESON_LIBCAMERA_URL" "^${mag}\\.[0-9]+(\\.[0-9]+)?\$" "$mag.*"); then
        riga "meson (Mesa e libcamera)" "$MESON_VERSIONE" "fonte non raggiungibile" ERR
    elif [ -z "$v" ] || ! piu_nuovo "$v" "$MESON_VERSIONE"; then
        riga "meson (Mesa e libcamera)" "$MESON_VERSIONE" "" INV
    elif ! c=$(dato MESON_LIBCAMERA_COMMIT commit_tag "$MESON_LIBCAMERA_URL" "$v"); then
        riga "meson (Mesa e libcamera)" "$MESON_VERSIONE" "tag $v non risolto" ERR
    else
        [ -n "$c" ] || c=$(zeri 40)
        riga "meson (Mesa e libcamera)" "$MESON_VERSIONE" "$v" AGG
        NUOVO[MESON_VERSIONE]=$v
        NUOVO[MESON_LIBCAMERA_TAG]=$v
        NUOVO[MESON_LIBCAMERA_COMMIT]=$c
    fi
}

vlc_ultimo() { # stessa versione principale
    rete_testo "$VLC_BASE/" | grep -o 'href="[0-9][0-9.]*/"' | sed 's/href="\(.*\)\/"/\1/' | sort -V | tail -n 1
}

vlc_sha256() {
    rete_testo "$VLC_BASE/$1/VLC-Android-$1-x86_64.apk.sha256" | cut -d' ' -f1
}

controlla_vlc() {
    local v s
    [ -n "${VLC_VERSIONE:-}" ] || { riga "VLC per Android" "(non presente)" "" INV; return; }
    if ! v=$(dato VLC_VERSIONE vlc_ultimo); then
        riga "VLC per Android" "$VLC_VERSIONE" "fonte non raggiungibile" ERR
    elif [ -z "$v" ] || ! piu_nuovo "$v" "$VLC_VERSIONE"; then
        riga "VLC per Android" "$VLC_VERSIONE" "" INV
    elif [ "${v%%.*}" != "${VLC_VERSIONE%%.*}" ]; then
        riga "VLC per Android" "$VLC_VERSIONE" "$v" SALTO
    elif ! s=$(dato VLC_SHA256 vlc_sha256 "$v") || { [ -z "$FINTE" ] && [[ ! "$s" =~ ^[0-9a-f]{64}$ ]]; }; then
        riga "VLC per Android" "$VLC_VERSIONE" "sha256 di $v non trovato" ERR
    else
        [ -n "$s" ] || s=$(zeri 64)
        riga "VLC per Android" "$VLC_VERSIONE" "$v" AGG
        NUOVO[VLC_VERSIONE]=$v
        NUOVO[VLC_SHA256]=$s
    fi
}

controllo() {
    MESA_SALTO=""
    controlla_aosp
    controlla_kernel
    controlla_chromium
    controlla_firmware
    controlla_libcamera
    controlla_meson
    controlla_vlc
    # Mesa fa parte di AOSP: se la sua serie cambia, l'aggiornamento di AOSP porterebbe un salto
    if [ -n "$MESA_SALTO" ] && [ -n "${NUOVO[AOSP_MANIFEST_COMMIT]:-}" ]; then
        unset 'NUOVO[AOSP_MANIFEST_COMMIT]'
        R_A[IDX_AOSP]="${R_A[IDX_AOSP]} (porterebbe Mesa $MESA_SALTO, serie diversa)"
        R_ESITO[IDX_AOSP]=SALTO
    fi
}

stampa_tabella() {
    local i agg=0 salti=0 err=0
    for i in "${!R_NOME[@]}"; do
        testo_riga "$i"
        case ${R_ESITO[$i]} in AGG) agg=$((agg + 1)) ;; SALTO) salti=$((salti + 1)) ;; ERR) err=$((err + 1)) ;; esac
    done
    N_AGG=$agg N_SALTI=$salti N_ERR=$err
}

# --- Prerequisiti ----------------------------------------------------------------------------------------------
in_corso() { # nome-lucchetto
    [ -e "$LOG/$1.lock" ] && ! ( exec 8>>"$LOG/$1.lock"; flock -n 8 ) 2>/dev/null
}

prerequisiti() { # riempie PROBLEMI; $1 = secco | esegui
    local c l sporco
    PROBLEMI=()
    for c in git curl flock sha256sum sed sort base64 timeout; do
        command -v "$c" >/dev/null 2>&1 || PROBLEMI+=("comando mancante: $c")
    done
    [ -x "$RICOSTRUISCI" ] || PROBLEMI+=("manca $RICOSTRUISCI (o non e' eseguibile)")
    if [ "$SIMULA" -eq 0 ]; then
        [ -x "$COLLAUDO" ] || PROBLEMI+=("collaudo: $COLLAUDO non esiste (binario 6-C da unire): ci si fermerebbe dopo ore di build")
        [ "$PROGETTO" = "$LAVORO/progetto" ] || PROBLEMI+=("va lanciato dalla copia $LAVORO/progetto (questa e' $PROGETTO)")
        [ -d "$AOSP/.repo" ] || PROBLEMI+=("sorgenti AOSP non trovati in $AOSP")
        [ -d "$LOG" ] || PROBLEMI+=("manca la cartella dei registri $LOG")
        sporco=$(git -C "$PROGETTO" status --porcelain --untracked-files=no 2>/dev/null | wc -l)
        [ "$sporco" -eq 0 ] || PROBLEMI+=("la copia del progetto ha $sporco file modificati non committati")
        for l in ricostruisci scarica collaudo compila; do
            ! in_corso "$l" || PROBLEMI+=("c'e' un lavoro in corso: $l (lucchetto $LOG/$l.lock occupato)")
        done
        [ ! -d "$AOSP/$USCITA" ] || PROBLEMI+=("$AOSP/$USCITA esiste gia': ricostruisci.sh non e' una build da zero (toglierla a mano)")
    fi
}

passi_elenco() {
    cat <<EOF
Passi di --esegui (nome del lavoro: aggiornamento-AAAAMMGG):
  0. prerequisiti    comandi, copia pulita in $LAVORO/progetto, nessun lavoro in corso, collaudo.sh presente
  1. conferma        tabella "da -> a" e domanda (solo da terminale); poi si stacca in background
  2. versioni        aggiorna "versioni" e gli script che ne ripetono i valori; se AOSP avanza: scarica.sh, poi
                     manifest-aosp.xml rigenerato con "repo manifest -r"; se il kernel cambia: kernel/src messo da parte;
                     commit sul ramo corrente (ricostruisci.sh vuole la copia pulita)
  3. ricostruzione   $RICOSTRUISCI --esegui --nome aggiornamento-AAAAMMGG (ore)
  4. collaudo        $COLLAUDO $AOSP/$USCITA/target/product/$PRODOTTO --live lavoro/aggiornamento-AAAAMMGG
  5. immagine        solo se COLLAUDO: SI: $LAVORO/immagini/aggiornamento-AAAAMMGG/ (live.img, .sha256, CAMBIAMENTI.txt)
EOF
}

# --- Modifica dei file di versione ---------------------------------------------------------------------------
imposta() { # file chiave valore : cambia la riga CHIAVE=... lasciando virgolette e commento finale
    local f=$1 k=$2 v=$3 n riga nuova tmp l
    n=$(grep -c "^$k=" "$f" || true)
    [ "$n" -eq 1 ] || { echo "imposta: in $f la chiave $k compare $n volte (attesa 1)" >&2; return 1; }
    riga=$(grep "^$k=" "$f")
    if [[ $riga =~ ^$k=\"[^\"]*\"(.*)$ ]]; then
        nuova="$k=\"$v\"${BASH_REMATCH[1]}"
    elif [[ $riga =~ ^$k=([^[:space:]#]*)(.*)$ ]]; then
        nuova="$k=$v${BASH_REMATCH[2]}"
    else
        echo "imposta: riga di $k in $f non riconosciuta" >&2
        return 1
    fi
    tmp=$(mktemp "$f.XXXXXX")
    while IFS= read -r l || [ -n "$l" ]; do
        if [ "$l" = "$riga" ]; then printf '%s\n' "$nuova"; else printf '%s\n' "$l"; fi
    done <"$f" >"$tmp"
    cat "$tmp" >"$f"   # cat e non mv: si conservano permessi e proprietario
    rm -f "$tmp"
}

# File che ripetono valori di "versioni" (le chiavi marcate [script]); percorsi dalla radice del progetto.
FILE_SCRIPT=(kernel/scarica-sorgenti.sh kernel/prepara-per-aosp.sh grafica/compila-mesa.sh
    hal/libcamera/prepara-libcamera.sh app/vlc/scarica-vlc.sh app/browser/VERSIONE)

applica_versioni() { # radice : applica NUOVO ai file sotto <radice>
    local r=$1 k v
    v=$r/versioni
    for k in "${!NUOVO[@]}"; do
        case $k in AOSP_MANIFEST_COMMIT) continue ;; esac   # il manifest AOSP si tratta a parte
        imposta "$v" "$k" "${NUOVO[$k]}"
    done
    if [ -n "${NUOVO[KERNEL_TAG]:-}" ]; then
        imposta "$r/kernel/scarica-sorgenti.sh" KERNEL_TAG "${NUOVO[KERNEL_TAG]}"
        imposta "$r/kernel/scarica-sorgenti.sh" KERNEL_COMMIT "${NUOVO[KERNEL_COMMIT]}"
        imposta "$r/kernel/scarica-sorgenti.sh" KERNEL_URL "${NUOVO[KERNEL_URL]}"
    fi
    if [ -n "${NUOVO[FIRMWARE_VERSIONE]:-}" ]; then
        imposta "$r/kernel/prepara-per-aosp.sh" FW_VERSIONE "${NUOVO[FIRMWARE_VERSIONE]}"
        imposta "$r/kernel/prepara-per-aosp.sh" FW_SHA256 "${NUOVO[FIRMWARE_SHA256]}"
    fi
    if [ -n "${NUOVO[CHROMIUM_VERSIONE]:-}" ]; then
        printf '%s\n' "${NUOVO[CHROMIUM_VERSIONE]}" >"$r/app/browser/VERSIONE"
    fi
    if [ -n "${NUOVO[LIBCAMERA_TAG]:-}" ]; then
        imposta "$r/hal/libcamera/prepara-libcamera.sh" LIBCAMERA_TAG "${NUOVO[LIBCAMERA_TAG]}"
        imposta "$r/hal/libcamera/prepara-libcamera.sh" LIBCAMERA_COMMIT "${NUOVO[LIBCAMERA_COMMIT]}"
    fi
    if [ -n "${NUOVO[MESON_VERSIONE]:-}" ]; then
        imposta "$r/grafica/compila-mesa.sh" MESON_VERSIONE "${NUOVO[MESON_VERSIONE]}"
        imposta "$r/hal/libcamera/prepara-libcamera.sh" MESON_TAG "${NUOVO[MESON_LIBCAMERA_TAG]}"
        imposta "$r/hal/libcamera/prepara-libcamera.sh" MESON_COMMIT "${NUOVO[MESON_LIBCAMERA_COMMIT]}"
    fi
    if [ -n "${NUOVO[VLC_VERSIONE]:-}" ]; then
        imposta "$r/app/vlc/scarica-vlc.sh" VLC_VERSIONE "${NUOVO[VLC_VERSIONE]}"
        imposta "$r/app/vlc/scarica-vlc.sh" VLC_SHA256 "${NUOVO[VLC_SHA256]}"
    fi
}

valore() { # file chiave
    sed -n "s/^$2=\"\{0,1\}\([^\" #]*\).*/\1/p" "$1" | head -n 1
}

coerenza() { # radice : "versioni" e gli script devono dire le stesse cose; stampa i problemi
    local r=$1 n=0 v
    v=$r/versioni
    controlla() { # etichetta atteso trovato
        [ "$2" = "$3" ] || { echo "DIVERSO $1: versioni '$2', script '$3'"; n=$((n + 1)); }
    }
    controlla "kernel tag" "$(valore "$v" KERNEL_TAG)" "$(valore "$r/kernel/scarica-sorgenti.sh" KERNEL_TAG)"
    controlla "kernel commit" "$(valore "$v" KERNEL_COMMIT)" "$(valore "$r/kernel/scarica-sorgenti.sh" KERNEL_COMMIT)"
    controlla "kernel url" "$(valore "$v" KERNEL_URL)" "$(valore "$r/kernel/scarica-sorgenti.sh" KERNEL_URL)"
    controlla "firmware versione" "$(valore "$v" FIRMWARE_VERSIONE)" "$(valore "$r/kernel/prepara-per-aosp.sh" FW_VERSIONE)"
    controlla "firmware sha256" "$(valore "$v" FIRMWARE_SHA256)" "$(valore "$r/kernel/prepara-per-aosp.sh" FW_SHA256)"
    controlla "chromium" "$(valore "$v" CHROMIUM_VERSIONE)" "$(tr -d '[:space:]' <"$r/app/browser/VERSIONE")"
    controlla "libcamera tag" "$(valore "$v" LIBCAMERA_TAG)" "$(valore "$r/hal/libcamera/prepara-libcamera.sh" LIBCAMERA_TAG)"
    controlla "libcamera commit" "$(valore "$v" LIBCAMERA_COMMIT)" "$(valore "$r/hal/libcamera/prepara-libcamera.sh" LIBCAMERA_COMMIT)"
    controlla "meson (libcamera) tag" "$(valore "$v" MESON_LIBCAMERA_TAG)" "$(valore "$r/hal/libcamera/prepara-libcamera.sh" MESON_TAG)"
    controlla "meson (libcamera) commit" "$(valore "$v" MESON_LIBCAMERA_COMMIT)" "$(valore "$r/hal/libcamera/prepara-libcamera.sh" MESON_COMMIT)"
    controlla "meson (Mesa)" "$(valore "$v" MESON_VERSIONE)" "$(valore "$r/grafica/compila-mesa.sh" MESON_VERSIONE)"
    controlla "VLC versione" "$(valore "$v" VLC_VERSIONE)" "$(valore "$r/app/vlc/scarica-vlc.sh" VLC_VERSIONE)"
    controlla "VLC sha256" "$(valore "$v" VLC_SHA256)" "$(valore "$r/app/vlc/scarica-vlc.sh" VLC_SHA256)"
    return "$n"
}

# --- Piano passato dal primo piano al lavoratore -------------------------------------------------------------
salva_piano() { # file
    local k i
    : >"$1"
    for k in "${!NUOVO[@]}"; do printf '%s=%s\n' "$k" "${NUOVO[$k]}" >>"$1"; done
    for i in "${!R_NOME[@]}"; do printf '#T %s\n' "$(testo_riga "$i")" >>"$1"; done
}

leggi_piano() { # file
    local riga
    while IFS= read -r riga; do
        case $riga in '#'* | '') continue ;; esac
        NUOVO[${riga%%=*}]=${riga#*=}
    done <"$1"
}

# --- Passi del lavoratore ----------------------------------------------------------------------------------------
attendi() { # file-di-stato massimo-secondi : stampa lo stato finale; fallisce allo scadere
    local f=$LOG/$1 max=$2 t=0 s
    sleep 5
    while :; do
        s=$(cat "$f" 2>/dev/null || echo "assente")
        case $s in
            "IN CORSO"* | "IN ATTESA"*) ;;
            *) echo "$s"; return 0 ;;
        esac
        [ "$t" -lt "$max" ] || { echo "tempo scaduto ($max s), stato: $s"; return 1; }
        sleep 60
        t=$((t + 60))
    done
}

riga_finale() { # prefisso-del-registro riga-attesa
    local l ultima
    # shellcheck disable=SC2012 # nomi dei registri con data: ls va bene
    l=$(ls -1t "$LOG"/"$1"-2*.log 2>/dev/null | head -n 1 || true)
    [ -n "$l" ] || { echo "nessun registro $1-2*.log"; return 1; }
    ultima=$(grep -v '^[[:space:]]*$' "$l" | tail -n 1)
    [ "$ultima" = "$2" ] || { echo "ultima riga di $l: '$ultima' (attesa '$2')"; return 1; }
}

fallisci() { # motivo : ferma tutto; il trap di uscita stampa AGGIORNA: NO (passo, motivo)
    MOTIVO=$1
    exit 1
}

ferma_simulata() { # nome-passo : in simulazione, si ferma qui se richiesto dal file delle versioni finte
    [ "$SIMULA" -eq 1 ] && [ "$FERMA_AL" = "$1" ] || return 0
    fallisci "simulazione: fermata al passo $1 come chiesto da FINTO_FERMA_AL_PASSO (nessuna modifica vera)"
}

passo_versioni() {
    local r=$PROGETTO tmp f k
    if [ "$SIMULA" -eq 1 ]; then
        tmp=$(mktemp -d)
        TEMP_SIM=$tmp
        r=$tmp
        for f in versioni "${FILE_SCRIPT[@]}"; do
            mkdir -p "$tmp/$(dirname "$f")"
            cp "$PROGETTO/$f" "$tmp/$f"
        done
        dire "simulazione: lavoro su una copia temporanea ($tmp), il progetto non viene toccato"
    fi
    PRIMA=$(git -C "$PROGETTO" rev-parse HEAD)
    dire "commit di partenza: $PRIMA (per tornare indietro: git -C $PROGETTO reset --hard $PRIMA)"
    if [ -n "${NUOVO[AOSP_MANIFEST_COMMIT]:-}" ]; then
        if [ "$SIMULA" -eq 1 ]; then
            dire "simulazione: AOSP avanza a ${NUOVO[AOSP_MANIFEST_COMMIT]:0:12}: scarica.sh, repo manifest -r e riletture di Mesa/clang/rust non eseguiti"
        else
            aggiorna_aosp
        fi
    fi
    if [ -n "${NUOVO[KERNEL_TAG]:-}" ]; then
        if [ "$SIMULA" -eq 1 ]; then
            dire "simulazione: kernel/src verrebbe messo da parte (kernel/src.prima-<data>) per riscaricare ${NUOVO[KERNEL_TAG]}"
        elif [ -e "$LAVORO/kernel/src" ]; then
            mv "$LAVORO/kernel/src" "$LAVORO/kernel/src.prima-$(date +%Y%m%d-%H%M)"
            dire "kernel/src messo da parte: scarica-sorgenti.sh riscarichera' ${NUOVO[KERNEL_TAG]}"
        fi
    fi
    applica_versioni "$r"
    if ! k=$(coerenza "$r"); then
        printf '%s\n' "$k"
        fallisci "dopo la modifica \"versioni\" e gli script non coincidono"
    fi
    dire "versioni e script coerenti dopo la modifica"
    if [ "$SIMULA" -eq 1 ]; then
        diff -u "$PROGETTO/versioni" "$r/versioni" | grep '^[-+][A-Z]' || true
        dire "simulazione: nessun commit"
    else
        git -C "$PROGETTO" add versioni script/ricostruisci/manifest-aosp.xml "${FILE_SCRIPT[@]}"
        git -C "$PROGETTO" commit -q -m "aggiorna: componenti esterni ($(date +%F))

$(grep '^#T ' "$PIANO" | sed 's/^#T /- /')" || fallisci "git commit fallito"
        dire "committato: $(git -C "$PROGETTO" rev-parse --short HEAD)"
    fi
}

aggiorna_aosp() {
    local atteso=${NUOVO[AOSP_MANIFEST_COMMIT]} m=$PROGETTO/script/ricostruisci/manifest-aosp.xml stato clang rust
    dire "AOSP: repo sync sul ramo $AOSP_RAMO (scarica.sh)"
    echo "IN ATTESA" >"$LOG/scarica.stato"
    "$DIR/scarica.sh" "$AOSP_RAMO" 8>&- || fallisci "scarica.sh non e' partito"
    stato=$(attendi scarica.stato 14400) || fallisci "scarica.sh: $stato"
    [ "$stato" = "FINITO OK" ] || fallisci "scarica.sh: stato '$stato'"
    grep -q 'include name="default.xml"' "$AOSP/.repo/manifest.xml" \
        || fallisci "AOSP: il manifest in uso non e' default.xml (repo init senza -m non l'ha ripristinato)"
    [ "$(git -C "$AOSP/.repo/manifests" rev-parse HEAD)" = "$atteso" ] \
        || fallisci "AOSP: il manifest in punta al ramo non e' ${atteso:0:12} (e' cambiato di nuovo nel frattempo)"
    (cd "$AOSP" && repo manifest -r -o "$m" 8>&-) || fallisci "repo manifest -r fallito"
    [ "$(grep -c '<project ' "$m")" = "$(grep -c 'revision="[0-9a-f]\{40\}"' "$m")" ] \
        || fallisci "manifest-aosp.xml: ci sono progetti senza sha1 completo"
    NUOVO[AOSP_MANIFEST_COMMIT]=$atteso
    imposta "$VERSIONI" AOSP_MANIFEST_COMMIT "$atteso"
    imposta "$VERSIONI" AOSP_PROGETTI "$(grep -c '<project ' "$m")"
    imposta "$VERSIONI" MESA_COMMIT "$(sed -n 's/.*name="platform\/external\/mesa3d".*revision="\([0-9a-f]*\)".*/\1/p' "$m")"
    imposta "$VERSIONI" MESA_VERSIONE "$(head -n 1 "$AOSP/external/mesa3d/VERSION" | tr -d '[:space:]')"
    imposta "$VERSIONI" FIRMWARE_AOSP_COMMIT "$(sed -n 's/.*name="platform\/external\/linux-firmware".*revision="\([0-9a-f]*\)".*/\1/p' "$m")"
    clang=$(sed -n 's/.*ClangDefaultVersion *= *"\(clang-r[0-9a-z]*\)".*/\1/p' "$AOSP/build/soong/cc/config/global.go" | head -n 1)
    rust=$(sed -n 's/.*RustDefaultVersion *= *"\([0-9.]*\)".*/\1/p' "$AOSP/build/soong/rust/config/global.go" | head -n 1)
    [ -z "$clang" ] || imposta "$VERSIONI" AOSP_CLANG "$clang"
    [ -z "$rust" ] || imposta "$VERSIONI" AOSP_RUST "$rust"
    dire "AOSP aggiornato: manifest-aosp.xml rigenerato ($(grep -c '<project ' "$m") progetti)"
}

passo_ricostruzione() {
    local stato r
    ferma_simulata ricostruzione
    if [ "$SIMULA" -eq 1 ]; then
        dire "simulazione: lancerei $RICOSTRUISCI --esegui --nome $NOME_LAVORO e ne aspetterei la fine ($RICOSTRUISCI esiste)"
        return 0
    fi
    "$RICOSTRUISCI" --esegui --nome "$NOME_LAVORO" 8>&- || fallisci "ricostruisci.sh non e' partito"
    stato=$(attendi ricostruisci.stato "$ATTESA_RICOSTRUZIONE") || fallisci "ricostruzione: $stato"
    [ "$stato" = "FINITO OK" ] || fallisci "ricostruzione: stato '$stato' (vedere ricostruisci.sh --stato)"
    r=$(riga_finale ricostruisci "RICOSTRUISCI: SI") || fallisci "ricostruzione: $r"
}

passo_collaudo() {
    local stato r
    ferma_simulata collaudo
    [ -x "$COLLAUDO" ] || fallisci "collaudo: $COLLAUDO non esiste (binario 6-C non unito): nulla da verificare, immagine non prodotta"
    if [ "$SIMULA" -eq 1 ]; then
        dire "simulazione: lancerei $COLLAUDO $AOSP/$USCITA/target/product/$PRODOTTO --live $LAVORO/lavoro/$NOME_LAVORO e ne aspetterei l'esito ($COLLAUDO esiste)"
        return 0
    fi
    "$COLLAUDO" "$AOSP/$USCITA/target/product/$PRODOTTO" --live "$LAVORO/lavoro/$NOME_LAVORO" 8>&- \
        || fallisci "collaudo.sh non e' partito"
    stato=$(attendi collaudo.stato "$ATTESA_COLLAUDO") || fallisci "collaudo: $stato"
    r=$(riga_finale collaudo "COLLAUDO: SI") || fallisci "collaudo: $r"
}

# PUNTO UNICO per il formato dell'immagine finale (scelta ISO/altro dell'utente): oggi live.img + sha256.
# Riceve la cartella di destinazione; deve lasciarci l'immagine e la sua impronta.
produci_immagine() { # destinazione
    local d=$1 sorg=$LAVORO/lavoro/$NOME_LAVORO
    [ -f "$sorg/live.img" ] || fallisci "immagine: manca $sorg/live.img"
    cp "$sorg/live.img" "$d/live.img"
    (cd "$d" && sha256sum live.img >live.img.sha256)
    if [ -f "$sorg/live.img.sha256" ]; then
        [ "$(cut -d' ' -f1 "$sorg/live.img.sha256")" = "$(cut -d' ' -f1 "$d/live.img.sha256")" ] \
            || fallisci "immagine: l'impronta della copia non coincide con quella di prepara-tablet.sh"
    fi
}

passo_immagine() {
    local d=$LAVORO/immagini/$NOME_LAVORO
    ferma_simulata immagine
    if [ "$SIMULA" -eq 1 ]; then
        dire "simulazione: produrrei $d (live.img, live.img.sha256, CAMBIAMENTI.txt)"
        return 0
    fi
    mkdir -p "$d"
    produci_immagine "$d"
    {
        echo "Aggiornamento del $(date '+%F %T')"
        echo "progetto: commit $(git -C "$PROGETTO" rev-parse HEAD) (prima: $PRIMA)"
        echo "immagine: live.img  $(cut -d' ' -f1 "$d/live.img.sha256")"
        echo
        echo "Cambiamenti:"
        grep '^#T ' "$PIANO" | sed 's/^#T /  /'
        echo
        echo "Differenze in versioni:"
        git -C "$PROGETTO" diff "$PRIMA" HEAD -- versioni
    } >"$d/CAMBIAMENTI.txt"
    [ ! -f "$LAVORO/lavoro/$NOME_LAVORO/VERSIONI-USATE.txt" ] || cp "$LAVORO/lavoro/$NOME_LAVORO/VERSIONI-USATE.txt" "$d/"
    dire "immagine pronta: $d/live.img  sha256 $(cut -d' ' -f1 "$d/live.img.sha256")"
}

lavoratore() { # file-del-piano
    local inizio=$SECONDS durata
    PIANO=$1
    passo="errore imprevisto"
    MOTIVO=""
    riga_err=""
    finale=0
    TEMP_SIM=""
    PRIMA=""
    trap 'riga_err=" (riga $LINENO)"' ERR
    trap 'rc=$?; [ -z "$TEMP_SIM" ] || rm -rf "$TEMP_SIM"
          if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
            echo "FALLITO: ${passo}: ${MOTIVO:-errore${riga_err}}" >"$STATO"
            echo "AGGIORNA: NO (${passo}, ${MOTIVO:-errore${riga_err}})"
          fi' EXIT
    leggi_piano "$PIANO"
    echo "=== aggiorna.sh $([ "$SIMULA" -eq 1 ] && echo "(SIMULAZIONE) ")--esegui: $(date '+%F %T'), lavoro $NOME_LAVORO ==="
    grep '^#T ' "$PIANO" | sed 's/^#T /  /'
    local n=0 tot=4 p
    for p in versioni ricostruzione collaudo immagine; do
        n=$((n + 1))
        passo=$p
        echo "IN CORSO: passo $n/$tot $p" >"$STATO"
        echo
        echo "[$(date +%T)] === passo $n/$tot: $p ==="
        "passo_$p"
        echo "[$(date +%T)] passo $p: OK"
    done
    durata=$((SECONDS - inizio))
    printf 'Tempo impiegato: %dh %02dm %02ds\n' $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    finale=1
    echo "FINITO OK" >"$STATO"
    if [ "$SIMULA" -eq 1 ]; then
        echo "AGGIORNA: SI (simulazione: nessuna modifica vera, nessuna build)"
    else
        echo "AGGIORNA: SI"
    fi
}

# --- Comandi -----------------------------------------------------------------------------------------------------
a_secco() {
    local x
    echo "=== aggiorna.sh --a-secco: $(date '+%F %T'), progetto $PROGETTO (commit $(git -C "$PROGETTO" rev-parse --short HEAD))$([ -n "$FINTE" ] && echo ", versioni FINTE da $FINTE") ==="
    controllo
    stampa_tabella
    echo "Non controllati: depot_tools, strumento repo, pacchetti Debian, strumenti Python di Mesa, patch nostre."
    echo
    passi_elenco
    echo
    echo "=== Prerequisiti di --esegui (oggi) ==="
    prerequisiti secco
    if [ "${#PROBLEMI[@]}" -eq 0 ]; then
        echo "  tutti soddisfatti"
    else
        for x in "${PROBLEMI[@]}"; do echo "  AVVISO: $x"; done
        echo "  (--esegui oggi si fermerebbe qui)"
    fi
    echo
    local ris="AGGIORNA A SECCO: $N_AGG aggiornamenti, $N_SALTI fuori procedura, $N_ERR errori di rete"
    echo "$ris"
    echo "$ris" >"$STATO_SECCO"
    [ "$N_ERR" -eq 0 ]
}

conferma() {
    local r
    if [ "$SIMULA" -eq 1 ]; then
        echo "conferma: simulata (versioni finte)"
        return 0
    fi
    [ -t 0 ] || { echo "aggiorna.sh: la conferma si da' da terminale: lanciare --esegui da una shell interattiva" >&2; return 1; }
    read -r -p "Procedo con l'aggiornamento (ore di build, modifica e commit di versioni)? [s/N] " r
    [ "$r" = s ] || [ "$r" = S ]
}

mostra_stato() {
    local f ultimo
    for f in "$STATO" "$STATO_SECCO"; do
        [ -f "$f" ] && echo "$(basename "$f"): $(cat "$f")"
    done
    if [ -d "$LOG" ] && in_corso "$NOME"; then
        echo "Processo: in esecuzione"
    else
        echo "Processo: non in esecuzione"
    fi
    # shellcheck disable=SC2012 # nomi dei registri con data: ls va bene
    ultimo=$(ls -1t "$LOG"/$NOME-2*.log 2>/dev/null | head -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

# --- Avvio -------------------------------------------------------------------------------------------------------
MODO=secco
INTERNO=""
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --a-secco) MODO=secco; shift ;;
        --esegui) MODO=esegui; shift ;;
        --versioni-finte)
            [ $# -ge 2 ] || errore_uso "--versioni-finte vuole un file"
            FINTE=$2
            [ -r "$FINTE" ] || errore_uso "file delle versioni finte non leggibile: $FINTE"
            shift 2 ;;
        --interno) [ $# -ge 2 ] || errore_uso "--interno vuole il file del piano"; INTERNO=$2; shift 2 ;; # uso riservato
        *) errore_uso "argomento sconosciuto: $1" ;;
    esac
done

NOME_LAVORO=aggiornamento-$(date +%Y%m%d)
if [ -n "$FINTE" ]; then
    SIMULA=1
    FERMA_AL=$(finto FINTO_FERMA_AL_PASSO)
    case $FERMA_AL in
        "" | versioni | ricostruzione | collaudo | immagine) ;;
        *) errore_uso "FINTO_FERMA_AL_PASSO non valido: $FERMA_AL (versioni, ricostruzione, collaudo, immagine)" ;;
    esac
    STATO=$STATO_PROVA
fi

if [ -n "$INTERNO" ]; then
    NOME_LAVORO=${AGGIORNA_NOME_LAVORO:-$NOME_LAVORO}
    lavoratore "$INTERNO"
    exit 0
fi

[ -d "$LOG" ] || { echo "aggiorna.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }

if [ "$MODO" = secco ]; then
    REG=$LOG/$NOME-a-secco-$(date +%F-%H%M).log
    rc=0
    a_secco 2>&1 | tee -a "$REG" || true
    rc=${PIPESTATUS[0]}
    exit "$rc"
fi

# --esegui: controlli, tabella e conferma in primo piano; poi il lavoro vero
controllo
stampa_tabella
echo
prerequisiti esegui
if [ "${#PROBLEMI[@]}" -gt 0 ]; then
    for x in "${PROBLEMI[@]}"; do echo "PREREQUISITO: $x" >&2; done
    echo "AGGIORNA: NO (prerequisiti, ${PROBLEMI[0]})"
    exit 1
fi
if [ "$N_ERR" -gt 0 ]; then
    echo "AGGIORNA: NO (controllo, $N_ERR componenti con errore di rete: nessuna decisione presa su dati incompleti)"
    exit 1
fi
if [ "${#NUOVO[@]}" -eq 0 ]; then
    echo "AGGIORNA: NO (controllo, niente da aggiornare dentro le versioni principali attuali)"
    exit 1
fi
conferma || { echo "AGGIORNA: NO (conferma, non data)"; exit 1; }

PIANO=$LOG/$NOME-piano-$(date +%F-%H%M).txt
salva_piano "$PIANO"
if [ "$SIMULA" -eq 1 ]; then
    REG=$LOG/$NOME-prova-$(date +%F-%H%M).log
    rc=0
    lavoratore "$PIANO" 2>&1 | tee -a "$REG" || true
    rc=${PIPESTATUS[0]}
    exit "$rc"
fi

# Il lucchetto resta aperto (fd 8) e viene ereditato dal lavoratore: vale finche' lui vive.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "aggiorna.sh: un aggiornamento e' gia' in corso (vedere: aggiorna.sh --stato)" >&2
    exit 1
fi
REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO: avvio" >"$STATO"
AGGIORNA_NOME_LAVORO=$NOME_LAVORO setsid nohup bash "$SELF" --interno "$PIANO" >>"$REG" 2>&1 </dev/null &
echo "Aggiornamento avviato in background (pid $!, lavoro/$NOME_LAVORO)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
