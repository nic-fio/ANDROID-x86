#!/usr/bin/env bash
# Prepara libcamera per la build di AOSP (binario 5-B, fase 5.2): scarica i sorgenti al tag fissato, applica le
# patch nostre, genera i file che libcamera produce con meson (intestazioni dei controlli, formati, proxy IPA ...)
# e dispone tutto in prebuilt/ accanto a questo script, dove lo legge Soong (prebuilt/Android.bp).
# Da lanciare sul server come utente nicfio, dalla copia in uso (aosp/vendor/chuwiandroid/libcamera/).
# Si stacca in background e ritorna subito. NON compila libcamera (lo fa Soong, dalla coda di build): usa meson
# solo per GENERARE codice (pochi secondi) e non passa da coda-build.sh.
set -Eeuo pipefail

LAVORO_PROGETTO=/media/CHUWI-ANDROID
LOG=$LAVORO_PROGETTO/log
NOME=prepara-libcamera
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")

# Versioni fissate: stessi valori di LIBCAMERA_* e MESON_LIBCAMERA_* nel file "versioni" [script] (ricostruisci.sh --a-secco
# controllera' che coincidano; se si cambia uno, si cambia l'altro).
LIBCAMERA_TAG="v0.8.0"
LIBCAMERA_COMMIT="df8e348d64b4932a0676256ed24f0da3ee9438bc"
LIBCAMERA_URL="https://git.libcamera.org/libcamera/libcamera.git"
MESON_TAG="1.12.1"  # (in "versioni": MESON_LIBCAMERA_TAG)
MESON_COMMIT="70598bb7825f0f804fb31ec2795de5e79e7692a0"
MESON_URL="https://github.com/mesonbuild/meson.git"

# Cartelle (tutte sovrascrivibili, per le prove):
LIB=${CHUWI_LIBCAMERA_LAVORO:-$LAVORO_PROGETTO/libcamera}   # sorgenti, strumenti e build "da host" (meson)
AOSP=${CHUWI_AOSP:-$LAVORO_PROGETTO/aosp}                    # solo lettura: ninja, moduli python e libyaml di AOSP
DEST=$DIR/prebuilt                                           # prodotto: Android.bp e sorgenti per Soong (non in git)
FASI="strumenti sorgenti patch genera controlla installa"

usage() {
    cat <<'EOF'
uso: prepara-libcamera.sh [--fase NOME] [--destinazione DIR] [--lavoro DIR] [--primo-piano]
     prepara-libcamera.sh --stato
     prepara-libcamera.sh --help

Prepara libcamera v0.8.0 (tag e commit fissati nello script e in "versioni") perche' Soong la compili dentro AOSP.
Fasi, in ordine (ognuna ripetibile; senza --fase le fa tutte):
  strumenti   meson 1.12.1 (git clone del tag da GitHub, commit controllato) in <lavoro>/strumenti; meson e' puro
              Python: niente pip, niente installazioni di sistema, niente sudo. I moduli Python che servono ai
              generatori (jinja2, markupsafe, pyyaml, ply) e ninja sono quelli gia' dentro AOSP.
  sorgenti    clone del tag da git.libcamera.org (--depth 1), commit controllato, copia senza .git in <lavoro>/src
  patch       copia di <lavoro>/src in <lavoro>/lavoro e applicazione di patch/*.patch (patch -p1 -F0)
  genera      meson setup "da host" (solo configurazione) con le opzioni di libcamera per Android (pipeline simple e
              vimc, IPA softisp e vimc, strumento cam, niente GPU/EGL/udev/tracing/HAL Android) e ninja dei soli
              file generati (intestazioni dei controlli e dei formati, proxy e serializzatori IPA, versione):
              pochi secondi, nessuna compilazione di C++
  controlla   controlla-android-bp.py: le liste di sorgenti di modello.bp coincidono con i bersagli di meson
              e ogni sorgente trova le sue intestazioni (preprocessore del compilatore dell'host)
  installa    dispone in <destinazione> (predefinita: prebuilt/ accanto a questo script): include/, src/libcamera,
              src/ipa, src/apps, generato/, libyaml/ (copia di external/libyaml di AOSP, che da fuori
              non e' visibile), LICENSES/, Android.bp (= modello.bp), config/libcamera_config.h,
              libcamera-cam.rc, VERSIONE.txt. La cartella e' uno specchio: cio' che non serve piu' sparisce.
La rete serve solo la prima volta (meson e libcamera); poi tutto sta in <lavoro>.

  --fase NOME          esegue solo una fase (strumenti sorgenti patch genera controlla installa)
  --destinazione DIR   dove installare (predefinita: <questa cartella>/prebuilt)
  --lavoro DIR         cartella di lavoro (predefinita /media/CHUWI-ANDROID/libcamera)
  --primo-piano        non si stacca: scrive sul terminale
  --stato              stampa lo stato attuale e le ultime righe del registro
  -h, --help           mostra questo aiuto
Variabili: CHUWI_LIBCAMERA_LAVORO (come --lavoro), CHUWI_AOSP (albero AOSP, sola lettura, predefinito
/media/CHUWI-ANDROID/aosp).

Registro: /media/CHUWI-ANDROID/log/prepara-libcamera-<AAAA-MM-GG-HHMMSS>.log
Stato (una riga): /media/CHUWI-ANDROID/log/prepara-libcamera.stato   IN CORSO | FINITO OK | FALLITO: <motivo>
Ultima riga del registro: LIBCAMERA SORGENTI: SI | LIBCAMERA SORGENTI: NO (<motivo>)
EOF
}

errore_uso() {
    echo "prepara-libcamera.sh: $1" >&2
    echo "provare: prepara-libcamera.sh --help" >&2
    exit 2
}

in_corso() {
    ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null
}

mostra_stato() {
    if [ -f "$STATO" ]; then
        echo "Stato: $(cat "$STATO")"
    else
        echo "Stato: nessuna preparazione registrata"
    fi
    if [ -d "$LOG" ] && in_corso; then
        echo "Processo: in esecuzione"
    else
        echo "Processo: non in esecuzione"
    fi
    local ultimo
    ultimo=$(ls -1 "$LOG"/$NOME-*.log 2>/dev/null | tail -n 1 || true)
    if [ -n "$ultimo" ]; then
        echo "Registro: $ultimo"
        echo "--- ultime righe ---"
        tail -n 15 "$ultimo"
    fi
}

FASE=""
PRIMO_PIANO=0
INTERNO=0
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --fase)
            [ $# -ge 2 ] || errore_uso "manca il valore di --fase"
            case " $FASI " in *" $2 "*) ;; *) errore_uso "fase sconosciuta: $2 (ammesse: $FASI)" ;; esac
            FASE=$2; shift 2 ;;
        --destinazione) [ $# -ge 2 ] || errore_uso "manca il valore di --destinazione"; DEST=$2; shift 2 ;;
        --lavoro) [ $# -ge 2 ] || errore_uso "manca il valore di --lavoro"; LIB=$2; shift 2 ;;
        --primo-piano) PRIMO_PIANO=1; shift ;;
        --interno) INTERNO=1; PRIMO_PIANO=1; shift ;;
        *) errore_uso "argomento sconosciuto: $1" ;;
    esac
done

mkdir -p "$LOG"
if [ "$PRIMO_PIANO" = 0 ]; then
    REG=$LOG/$NOME-$(date +%F-%H%M%S).log
    echo "IN CORSO" >"$STATO"
    setsid nohup bash "$SELF" --interno ${FASE:+--fase "$FASE"} --destinazione "$DEST" --lavoro "$LIB" >"$REG" 2>&1 </dev/null &
    echo "Preparazione avviata in background (pid $!)."
    echo "Registro: $REG"
    echo "Controllo: $SELF --stato   (ultima riga del registro: LIBCAMERA SORGENTI: SI/NO)"
    exit 0
fi

# ---- da qui in primo piano (o nel processo staccato) ------------------------------------------------------------
if [ "$INTERNO" = 1 ]; then
    exec 8>>"$LUCCHETTO"
    flock -n 8 || { echo "LIBCAMERA SORGENTI: NO (un'altra preparazione e' in corso)"; exit 1; }
fi

passo="avvio"
finale=0
tmp=""
rc=0
trap 'rc=$?
      [ -z "$tmp" ] || rm -rf "$tmp"
      if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
          echo "LIBCAMERA SORGENTI: NO ($passo)"
          echo "FALLITO: $passo" >"$STATO"
      fi' EXIT

SRC=$LIB/src                      # sorgenti del tag, intatti
LAV=$LIB/lavoro                   # sorgenti con le patch nostre (da qui si genera e si copia)
BUILD=$LIB/build                  # meson "da host"
STRUM=$LIB/strumenti
MESON=$STRUM/meson-$MESON_TAG/meson.py
PC=$STRUM/pc                      # finti file pkg-config: servono solo a meson per la configurazione
NINJA=$AOSP/prebuilts/build-tools/linux-x86/bin/ninja
CONTROLLO=$DIR/controlla-android-bp.py
MODELLO=$DIR/modello.bp

PY_AOSP=""
for d in external/python/jinja/src external/python/markupsafe/src external/python/pyyaml/lib external/ply/ply; do
    PY_AOSP=$PY_AOSP${PY_AOSP:+:}$AOSP/$d
done

fase_attiva() { [ -z "$FASE" ] || [ "$FASE" = "$1" ]; }

controlla_prerequisiti() {
    local c
    for c in git rsync patch python3 flock g++; do
        passo="comando mancante: $c (lanciare dopo-riavvio.sh)"
        command -v "$c" >/dev/null 2>&1
    done
    passo="manca $NINJA (albero AOSP in $AOSP incompleto?)"
    [ -x "$NINJA" ]
    local d
    for d in external/python/jinja/src external/python/markupsafe/src external/python/pyyaml/lib external/ply/ply \
             external/libyaml/src external/libyaml/include external/libevent/include; do
        passo="manca $AOSP/$d (albero AOSP incompleto?)"
        [ -d "$AOSP/$d" ]
    done
    passo="manca $MODELLO o $CONTROLLO accanto allo script"
    [ -f "$MODELLO" ] && [ -f "$CONTROLLO" ]
    mkdir -p "$LIB"
}

# Clona un tag in una cartella temporanea, controlla il commit e lo copia (senza .git) in <destinazione>.
scarica_tag() { # <url> <tag> <commit> <destinazione> <etichetta>
    local url=$1 tag=$2 commit=$3 dest=$4 et=$5
    passo="cartella di lavoro $LIB non scrivibile"
    mkdir -p "$LIB"
    tmp=$(mktemp -d "$LIB/tag.XXXXXX")
    passo="clone di $et $tag da $url (rete?)"
    echo "Clono $et $tag da $url (--depth 1)"
    git clone -q --depth 1 -b "$tag" "$url" "$tmp/clone"
    passo="il tag $tag di $et non e' il commit atteso $commit"
    [ "$(git -C "$tmp/clone" rev-parse HEAD)" = "$commit" ]
    passo="copia di $et in $dest"
    mkdir -p "$dest"
    rsync -a --delete --exclude=/.git "$tmp/clone/" "$dest/"
    echo "$commit" >"$dest/.chuwi-commit"
    rm -rf "$tmp"
    tmp=""
}

fase_strumenti() {
    echo "== strumenti: meson $MESON_TAG e finti file pkg-config"
    if [ -f "$MESON" ] && [ "$(git -C "$(dirname "$MESON")" rev-parse HEAD 2>/dev/null || true)" = "$MESON_COMMIT" ]; then
        echo "meson $MESON_TAG gia' presente in $(dirname "$MESON"): lo riuso"
    else
        passo="meson: cartella $(dirname "$MESON") presente ma non e' il tag $MESON_TAG (toglierla a mano)"
        [ ! -e "$(dirname "$MESON")" ]
        mkdir -p "$STRUM"
        tmp=$(mktemp -d "$STRUM/tag.XXXXXX")
        passo="clone di meson $MESON_TAG da $MESON_URL (rete?)"
        git clone -q --depth 1 -b "$MESON_TAG" "$MESON_URL" "$tmp/meson"
        passo="il tag $MESON_TAG di meson non e' il commit atteso $MESON_COMMIT"
        [ "$(git -C "$tmp/meson" rev-parse HEAD)" = "$MESON_COMMIT" ]
        mv "$tmp/meson" "$(dirname "$MESON")"
        rm -rf "$tmp"
        tmp=""
    fi
    # Meson cerca libyaml e libevent con pkg-config. Qui meson serve solo a configurare e a lanciare i generatori:
    # niente si compila ne' si collega con queste librerie (le compila Soong con quelle di AOSP), quindi bastano
    # due file .pc che indicano le intestazioni di AOSP e non cercano nulla sul sistema.
    passo="finti file pkg-config in $PC"
    mkdir -p "$PC"
    printf 'Name: yaml\nDescription: libyaml di AOSP (solo per la configurazione di meson)\nVersion: 0.2.5\nCflags: -I%s/external/libyaml/include\n' \
        "$AOSP" >"$PC/yaml-0.1.pc"
    printf 'Name: libevent_pthreads\nDescription: libevent di AOSP (solo per la configurazione di meson)\nVersion: 2.1.12\nCflags: -I%s/external/libevent/include\n' \
        "$AOSP" >"$PC/libevent_pthreads.pc"
}

fase_sorgenti() {
    echo "== sorgenti: libcamera $LIBCAMERA_TAG"
    if [ -f "$SRC/.chuwi-commit" ] && [ "$(cat "$SRC/.chuwi-commit")" = "$LIBCAMERA_COMMIT" ]; then
        echo "$SRC e' gia' il commit $LIBCAMERA_COMMIT: lo riuso (per ripartire da zero: toglierlo a mano)"
    else
        scarica_tag "$LIBCAMERA_URL" "$LIBCAMERA_TAG" "$LIBCAMERA_COMMIT" "$SRC" libcamera
    fi
}

fase_patch() {
    echo "== patch: $DIR/patch/*.patch"
    passo="mancano i sorgenti in $SRC (fase sorgenti)"
    [ -f "$SRC/.chuwi-commit" ]
    mkdir -p "$LAV"
    rsync -a --delete "$SRC/" "$LAV/"
    local p n=0
    for p in "$DIR"/patch/*.patch; do
        [ -f "$p" ] || continue
        passo="la patch $(basename "$p") non si applica a libcamera $LIBCAMERA_TAG"
        patch -p1 -F0 -d "$LAV" <"$p" >/dev/null
        echo "applicata: $(basename "$p")"
        n=$((n + 1))
    done
    echo "$n patch applicate"
}

ambiente() {
    export PYTHONPATH=$PY_AOSP
    export PYTHONDONTWRITEBYTECODE=1
    export PKG_CONFIG_PATH=$PC
    export PATH=$(dirname "$NINJA"):$PATH
    unset PYTHONHOME PYTHONSTARTUP
}

fase_genera() {
    echo "== genera: meson (solo configurazione) e file generati"
    passo="mancano i sorgenti con le patch in $LAV (fase patch)"
    [ -f "$LAV/meson.build" ]
    passo="manca meson in $MESON (fase strumenti)"
    [ -f "$MESON" ]
    ambiente
    local ric=()
    [ ! -d "$BUILD/meson-private" ] || ric=(--wipe)
    passo="meson setup fallito (vedere il registro)"
    python3 "$MESON" setup "${ric[@]}" "$BUILD" "$LAV" \
        -Dpipelines=simple,vimc -Dipas=softisp,vimc -Dcam=enabled \
        -Dsoftisp-gpu=disabled -Dudev=disabled -Dtracing=disabled -Dandroid=disabled \
        -Dgstreamer=disabled -Dqcam=disabled -Dlc-compliance=disabled -Dpycamera=disabled -Dv4l2=disabled \
        -Ddocumentation=disabled -Dtest=false -Dlibdw=disabled -Dlibunwind=disabled \
        -Dcam-output-kms=disabled -Dcam-output-sdl2=disabled -Dcam-jpeg=disabled -Dapps-output-dng=disabled
    passo="elenco dei file generati (ninja -t targets)"
    local elenco
    elenco=$("$NINJA" -C "$BUILD" -t targets all | awk -F: '/CUSTOM_COMMAND/ { print $1 }' \
        | grep -E '^(include/.*\.(h|mojom-module)|src/libcamera/(control_ids|property_ids|version)\.cpp|src/libcamera/proxy/[a-z0-9_-]+_ipa_proxy\.cpp)$')
    passo="nessun file generato trovato (meson ha cambiato i nomi?)"
    [ -n "$elenco" ]
    echo "$elenco" >"$LIB/generati.txt"
    echo "file generati: $(wc -l <"$LIB/generati.txt")"
    passo="ninja dei file generati fallito (vedere il registro)"
    # shellcheck disable=SC2086
    nice "$NINJA" -C "$BUILD" -j2 $elenco
    passo="meson introspect fallito"
    python3 "$MESON" introspect --targets "$BUILD" >"$LIB/introspect.json"
    # version.h lo scrive meson alla configurazione, non e' un comando di ninja.
    passo="manca include/libcamera/version.h nella cartella di build"
    [ -f "$BUILD/include/libcamera/version.h" ]
    echo "include/libcamera/version.h" >>"$LIB/generati.txt"
}

fase_controlla() {
    echo "== controlla: modello.bp contro meson"
    passo="manca $LIB/introspect.json (fase genera)"
    [ -f "$LIB/introspect.json" ]
    passo="controlla-android-bp.py: modello.bp non coincide con meson (vedere il registro)"
    python3 -I "$CONTROLLO" --bp "$MODELLO" --introspect "$LIB/introspect.json" --sorgenti "$LAV" --build "$BUILD" \
        --lavoro "$LIB" --aosp "$AOSP"
}

fase_installa() {
    echo "== installa: $DEST"
    passo="manca $LIB/generati.txt (fase genera)"
    [ -f "$LIB/generati.txt" ]
    mkdir -p "$DEST/generato" "$DEST/config" "$DEST/libyaml/src" "$DEST/libyaml/include" "$DEST/include" \
        "$DEST/src/libcamera" "$DEST/src/ipa" "$DEST/LICENSES"
    passo="copia dei sorgenti in $DEST"
    rsync -a --delete "$LAV/include/" "$DEST/include/"
    rsync -a --delete --exclude=/pipeline/ --exclude=/proxy/ --exclude=/shaders/ "$LAV/src/libcamera/" "$DEST/src/libcamera/"
    # Solo le pipeline usate (la cartella pipeline/ intera pesa di piu' e non serve).
    mkdir -p "$DEST/src/libcamera/pipeline"
    rsync -a --delete --include=/simple/ --include=/vimc/ --exclude='/*' "$LAV/src/libcamera/pipeline/" "$DEST/src/libcamera/pipeline/"
    rsync -a --delete --exclude=/rpi/ --exclude=/ipu3/ --exclude=/rkisp1/ --exclude=/mali-c55/ "$LAV/src/ipa/" "$DEST/src/ipa/"
    mkdir -p "$DEST/src/apps"
    rsync -a --delete --include=/cam/ --include=/common/ --exclude='/*' "$LAV/src/apps/" "$DEST/src/apps/"
    rsync -a --delete "$LAV/LICENSES/" "$DEST/LICENSES/"
    cp "$LAV/COPYING.rst" "$DEST/COPYING.rst"
    passo="copia dei file generati in $DEST/generato"
    rsync -a --delete --files-from="$LIB/generati.txt" "$BUILD/" "$DEST/generato/"
    passo="copia di libyaml da $AOSP/external/libyaml"
    rsync -a --delete "$AOSP/external/libyaml/src/" "$DEST/libyaml/src/"
    rsync -a --delete "$AOSP/external/libyaml/include/" "$DEST/libyaml/include/"
    cp "$AOSP/external/libyaml/LICENSE" "$DEST/libyaml/LICENSE"
    passo="copia dei file di supporto da $DIR"
    cp "$MODELLO" "$DEST/Android.bp"
    cp "$DIR/config/libcamera_config.h" "$DEST/config/libcamera_config.h"
    cp "$DIR/libcamera-cam.rc" "$DEST/libcamera-cam.rc"
    {
        echo "libcamera $LIBCAMERA_TAG ($LIBCAMERA_COMMIT)"
        echo "generato con meson $MESON_TAG ($MESON_COMMIT), $(date +%F)"
        echo "patch: $(cd "$DIR/patch" && ls -1 ./*.patch 2>/dev/null | tr '\n' ' ')"
    } >"$DEST/VERSIONE.txt"
    # Cartelle che non fanno parte dell'elenco previsto (da versioni precedenti): via.
    local d
    for d in "$DEST"/*/; do
        d=${d%/}
        case ${d##*/} in include | src | generato | libyaml | LICENSES | config) ;; *) rm -rf "$d" ;; esac
    done
    echo "prebuilt pronto: $(du -sh "$DEST" | cut -f1) in $DEST"
}

controlla_prerequisiti
echo "libcamera $LIBCAMERA_TAG, meson $MESON_TAG, lavoro $LIB, destinazione $DEST"
fase_attiva strumenti && fase_strumenti
fase_attiva sorgenti && fase_sorgenti
fase_attiva patch && fase_patch
fase_attiva genera && fase_genera
fase_attiva controlla && fase_controlla
fase_attiva installa && fase_installa
finale=1
echo "FINITO OK" >"$STATO"
echo "LIBCAMERA SORGENTI: SI"
