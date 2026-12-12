#!/usr/bin/env bash
# Compila i driver Vulkan di Mesa (ANV, RADV, NVK) per Android x86_64 fuori da AOSP e li prepara
# come binari precompilati per il frammento della grafica (binario 1-F).
# Da lanciare sul server come utente nicfio. Si stacca in background e ritorna subito.
# NON passa da coda-build.sh: lavora in una cartella propria, con al massimo 8 lavori e nice.
set -Eeuo pipefail

LAVORO_PROGETTO=/media/CHUWI-ANDROID
AOSP=$LAVORO_PROGETTO/aosp
# Cartella di uscita di AOSP da cui si prendono intestazioni NDK e librerie stub (soong/): OUT_DIR (come
# in AOSP, relativa a aosp/ o assoluta), predefinita out. Mesa si compila PRIMA dell'immagine, quindi
# serve una cartella di uscita gia' costruita (anche solo con "m ndk"): per una build da zero in
# un'altra cartella si lascia quella di riferimento (le stub dell'NDK non dipendono dal prodotto).
USCITA_AOSP=${OUT_DIR:-out}
case $USCITA_AOSP in /*) ;; *) USCITA_AOSP=$AOSP/$USCITA_AOSP ;; esac
LAV=$LAVORO_PROGETTO/lavoro/1-F
# Cartella di lavoro di --da-zero: dedicata, si cancella e si ricrea a ogni lancio (lavoro/1-F non si tocca).
LAV_DA_ZERO=$LAVORO_PROGETTO/lavoro/mesa-da-zero
MARCA_DA_ZERO=.compila-mesa-da-zero # file che dice "questa cartella la gestisce --da-zero, si puo' cancellare"
LOG=$LAVORO_PROGETTO/log
NOME=compila-mesa
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
LAVORI_PREDEFINITI=8
LAVORI_MAX=8
DRIVER_PREDEFINITI=intel,amd,nouveau
SELF=$(readlink -f "$0")
DIR=$(dirname "$SELF")
DEST=$DIR/prebuilt # prodotti: binari, Android.bp e pacchetti.mk generati (non in git)

# Strumenti locali: nulla viene installato nel sistema, tutto sta in $LAV.
DEBS="llvm-19 llvm-19-dev llvm-19-tools libllvm19 libclang-19-dev libclang1-19 libclang-cpp19 \
libclang-cpp19-dev libclang-common-19-dev libllvmspirvlib-19-dev libllvmspirvlib19.1 \
libclc-19-dev libclc-19 spirv-tools spirv-headers glslang-tools bindgen cbindgen patchelf"
MESON_VERSIONE=1.12.1
MAKO_VERSIONE=1.4.3
# Altri pacchetti pip, fissati alle versioni gia' in uso (le stesse che pip sceglieva finora; vedi "versioni")
PIP_VERSIONE=26.3
PYYAML_VERSIONE=6.0.4
PACKAGING_VERSIONE=26.4
MARKUPSAFE_VERSIONE=3.0.4

# I nomi dei driver Vulkan come li vuole il caricatore di Android: vulkan.<nome>.so
nome_android() { # nome meson -> nome Android
    case $1 in
        intel) echo intel ;;
        amd) echo radeon ;;
        nouveau) echo nouveau ;;
        *) return 1 ;;
    esac
}
libreria_meson() { # nome meson -> libreria prodotta da meson
    case $1 in
        intel) echo libvulkan_intel.so ;;
        amd) echo libvulkan_radeon.so ;;
        nouveau) echo libvulkan_nouveau.so ;;
        *) return 1 ;;
    esac
}

usage() {
    cat <<'EOF'
uso: compila-mesa.sh [opzioni] [lavori]
     compila-mesa.sh --da-zero [opzioni] [lavori]
     compila-mesa.sh --verifica [opzioni]
     compila-mesa.sh --stato
     compila-mesa.sh --help

Compila i driver Vulkan di Mesa per Android x86_64 (ANV = vulkan.intel, RADV = vulkan.radeon,
NVK = vulkan.nouveau) con la toolchain gia' presente nell'albero AOSP, fuori dall'albero:
  1. strumenti    meson, mako, pyyaml (pip) e pacchetti Debian estratti (LLVM 19, libclc,
                  SPIRV, bindgen, cbindgen, patchelf) in <lavoro>/tools e <lavoro>/host;
                  nulla viene installato nel sistema, niente sudo;
  2. sysroot      un sysroot "stile NDK" assemblato dai prodotti della build di AOSP
                  (out/soong: intestazioni NDK, librerie stub, crt) e da libc++ statica
                  del clang di AOSP;
  3. sorgenti     copia di external/mesa3d in <lavoro>/mesa-src (AOSP non si tocca);
  4. nativo       mesa_clc e vtn_bindgen2 per il computer di compilazione (servono ad ANV e NVK);
  5. configura    meson, cross-compilazione verso x86_64-linux-android (clang e rustc di AOSP);
  6. compila      ninja -j<lavori> a priorita' nice;
  7. installa     meson install, strip, SONAME e nome vulkan.<nome>.so con patchelf, e scrive in
                  <questa cartella>/prebuilt/: x86_64/vulkan.<nome>.so, Android.bp, pacchetti.mk;
  8. verifica     SONAME, nessun RUNPATH, simbolo HMI (HAL), NEEDED solo di librerie presenti
                  su Android.

  [lavori]            lavori paralleli (predefinito 8, massimo 8)
  --driver LISTA      driver da compilare, fra intel,amd,nouveau (predefinito intel,amd,nouveau);
                      senza nouveau non serve Rust
  --lavoro DIR        cartella di lavoro (predefinito /media/CHUWI-ANDROID/lavoro/1-F; con --da-zero
                      /media/CHUWI-ANDROID/lavoro/mesa-da-zero)
  --da-zero           ricostruzione da zero, senza cache: usa una cartella di lavoro dedicata (vedi
                      --lavoro), la cancella e la ricrea vuota all'inizio, toglie anche i vecchi
                      <questa cartella>/prebuilt e non usa la cache di pip; poi esegue tutte le fasi,
                      scaricando di nuovo meson/mako/pyyaml/packaging (versioni fissate nello script) e
                      i pacchetti Debian, e copiando di nuovo i sorgenti da external/mesa3d. Rifiuta di
                      cancellare una cartella non vuota che non sia stata creata da --da-zero (in
                      particolare lavoro/1-F). Non si combina con --fase e --verifica. Senza questa
                      opzione il comportamento e' quello di sempre (con cache)
  --aosp DIR          albero AOSP (predefinito /media/CHUWI-ANDROID/aosp), usato in sola lettura
  --fase NOME         esegue solo una fase: strumenti sysroot sorgenti nativo configura compila
                      installa verifica (le altre si ripetono solo se serve)
  --verifica          esegue solo la verifica dei prodotti gia' installati (in primo piano)
  --stato             stampa lo stato attuale e le ultime righe del registro
  -h, --help          mostra questo aiuto
  OUT_DIR             variabile (come in AOSP; relativa a aosp/ o assoluta; predefinita out): cartella di
                      uscita di AOSP da cui si prendono le stub dell'NDK (soong/) e l'elenco delle librerie
                      di Android (target/product/*); deve essere gia' costruita (m ndk)

Servono la rete (pip, apt-get download, crates di Rust per NVK) solo la prima volta (con --da-zero ogni
volta); le cartelle scaricate restano in <lavoro>. Ogni fase e' ripetibile.
Registro: /media/CHUWI-ANDROID/log/compila-mesa-<AAAA-MM-GG-HHMM>.log
Stato (una riga): /media/CHUWI-ANDROID/log/compila-mesa.stato
  IN CORSO | FINITO OK | FALLITO: <motivo>
EOF
}

errore_uso() {
    echo "compila-mesa.sh: $1" >&2
    echo "provare: compila-mesa.sh --help" >&2
    exit 2
}

in_corso() {
    ! ( exec 8>>"$LUCCHETTO"; flock -n 8 ) 2>/dev/null
}

mostra_stato() {
    if [ -f "$STATO" ]; then
        echo "Stato: $(cat "$STATO")"
    else
        echo "Stato: nessuna compilazione registrata"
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

# --- Parametri derivati dall'albero AOSP (nessun valore scritto a mano) ---

parametri_aosp() {
    local g
    g=$AOSP/build/soong/cc/config/global.go
    [ -f "$g" ] || { echo "manca $g: albero AOSP non valido" >&2; return 1; }
    CLANG_VERSIONE=$(sed -n 's/.*ClangDefaultVersion *= *"\(clang-r[0-9a-z]*\)".*/\1/p' "$g" | head -n 1)
    [ -n "$CLANG_VERSIONE" ] || { echo "versione di clang non trovata in $g" >&2; return 1; }
    CLANG=$AOSP/prebuilts/clang/host/linux-x86/$CLANG_VERSIONE
    g=$AOSP/build/soong/rust/config/global.go
    RUST_VERSIONE=$(sed -n 's/.*RustDefaultVersion *= *"\([0-9.]*\)".*/\1/p' "$g" | head -n 1)
    [ -n "$RUST_VERSIONE" ] || { echo "versione di Rust non trovata in $g" >&2; return 1; }
    RUST=$AOSP/prebuilts/rust-toolchain/linux-x86/$RUST_VERSIONE
    # livello API: il piu' alto fra le librerie stub NDK costruite (Android 17 = 37)
    API=$(ls -1 "$USCITA_AOSP/soong/.intermediates/bionic/libc/libc.ndk" 2>/dev/null |
        sed -n 's/^android_x86_64_sdk_shared_\([0-9][0-9]*\)$/\1/p' | sort -n | tail -n 1)
    [ -n "$API" ] || { echo "librerie NDK non trovate in $USCITA_AOSP/soong: serve una build di AOSP (m ndk)" >&2; return 1; }
    CLANG_RISORSE=$(ls -1 "$CLANG/lib/clang" | sort -n | tail -n 1)
    TRIPLA=x86_64-linux-android$API
    SYSROOT=$LAV/sysroot
    PYLIB=$LAV/tools/pylib
    HOST=$LAV/host
    SRC=$LAV/mesa-src
    NATIVO_INSTALL=$LAV/native-install
    BUILD_NATIVO=$LAV/build-native
    BUILD_ANDROID=$LAV/build-android
    STAGING=$LAV/staging
    NINJA=$AOSP/prebuilts/build-tools/linux-x86/bin/ninja
}

# Ambiente per gli strumenti del computer di compilazione (meson, mesa_clc, bindgen...).
# LIBRARY_PATH serve solo alla compilazione nativa: nella cross-compilazione farebbe vedere
# a clang librerie del computer di compilazione.
ambiente() {
    export PYTHONPATH=$PYLIB
    export PATH=$NATIVO_INSTALL/bin:$LAV/tools/bin:$PYLIB/bin:$RUST/bin:$HOST/usr/lib/llvm-19/bin:$HOST/usr/bin:$PATH
    export LD_LIBRARY_PATH=$HOST/usr/lib/x86_64-linux-gnu:$HOST/usr/lib/llvm-19/lib
    unset LIBRARY_PATH CPATH PKG_CONFIG_PATH
    export LIBCLANG_PATH=$HOST/usr/lib/llvm-19/lib
    # bindgen (NVK) deve vedere il sysroot Android, non le intestazioni del computer di compilazione
    export BINDGEN_EXTRA_CLANG_ARGS="--target=$TRIPLA --sysroot=$SYSROOT -resource-dir $HOST/usr/lib/llvm-19/lib/clang/19"
}

meson() {
    python3 -m mesonbuild.mesonmain "$@"
}

# --- Fasi ---

fase_strumenti() {
    mkdir -p "$LAV/dl/debs" "$LAV/tools/bin" "$HOST"
    # ninja di AOSP (prebuilts/build-tools), in una cartella a parte: la sua cartella d'origine
    # contiene anche make, sh, bison, ... che non devono oscurare quelli del sistema
    [ -x "$NINJA" ] || { echo "strumenti: manca $NINJA" >&2; return 1; }
    ln -sfn "$NINJA" "$LAV/tools/bin/ninja"
    if ! PYTHONPATH=$PYLIB python3 -c 'import mesonbuild, mako, yaml, packaging' 2>/dev/null; then
        echo "strumenti: installo meson, mako, pyyaml in $PYLIB (ambiente Python locale)"
        curl -fsSL -o "$LAV/dl/get-pip.py" https://bootstrap.pypa.io/get-pip.py
        python3 "$LAV/dl/get-pip.py" --target "$PYLIB" --no-warn-script-location -q "pip==$PIP_VERSIONE"
        PYTHONPATH=$PYLIB python3 -m pip install --target "$PYLIB" --no-warn-script-location -q \
            "meson==$MESON_VERSIONE" "mako==$MAKO_VERSIONE" "pyyaml==$PYYAML_VERSIONE" \
            "packaging==$PACKAGING_VERSIONE" "markupsafe==$MARKUPSAFE_VERSIONE"
    fi
    if [ "$(cat "$HOST/.debs" 2>/dev/null || true)" != "$DEBS" ]; then
        echo "strumenti: scarico ed estraggo in $HOST i pacchetti Debian (nulla viene installato)"
        # shellcheck disable=SC2086 # elenco di nomi separati da spazio
        (cd "$LAV/dl/debs" && apt-get download $DEBS)
        local d
        for d in "$LAV"/dl/debs/*.deb; do
            dpkg -x "$d" "$HOST"
        done
        # i file .pc puntano a /usr: li riportiamo alla cartella di estrazione
        find "$HOST" -name '*.pc' -print0 | xargs -0 sed -i \
            -e "s#^prefix=/usr#prefix=$HOST/usr#" -e "s#^libdir=/usr#libdir=$HOST/usr#" \
            -e "s#^includedir=/usr#includedir=$HOST/usr#" -e "s#^libexecdir=/usr#libexecdir=$HOST/usr#"
        printf '%s' "$DEBS" >"$HOST/.debs"
    fi
    PYTHONPATH=$PYLIB python3 -m mesonbuild.mesonmain --version | sed 's/^/strumenti: meson /'
    "$HOST/usr/bin/patchelf" --version | sed 's/^/strumenti: /'
}

# Sysroot "stile NDK": intestazioni e librerie stub prodotte dalla build di AOSP (le stesse con
# cui Soong compila i moduli NDK), libc++ statica e runtime del clang di AOSP.
fase_sysroot() {
    local marca="$CLANG_VERSIONE $API" I=$USCITA_AOSP/soong/.intermediates
    if [ "$(cat "$SYSROOT/.marca" 2>/dev/null || true)" = "$marca" ]; then
        echo "sysroot: gia' pronto ($marca)"
        return 0
    fi
    [ -d "$USCITA_AOSP/soong/ndk/sysroot/usr/include" ] || {
        echo "sysroot: mancano le intestazioni NDK in $USCITA_AOSP/soong/ndk/sysroot: serve una build di AOSP con 'm ndk' (via coda-build.sh)" >&2
        return 1
    }
    local lib="$SYSROOT/usr/lib/x86_64-linux-android" libapi n d f
    libapi=$lib/$API
    rm -rf "$SYSROOT"
    mkdir -p "$libapi" "$SYSROOT/usr/lib/pkgconfig"
    cp -a "$USCITA_AOSP/soong/ndk/sysroot/usr/include" "$SYSROOT/usr/"
    for n in libc libm libdl liblog libz libnativewindow libsync libandroid libvulkan libstdc++; do
        d=$(find "$I" -maxdepth 6 -type d -name "$n.ndk" | head -n 2)
        [ "$(echo "$d" | wc -l)" -eq 1 ] && [ -n "$d" ] || { echo "sysroot: modulo $n.ndk non trovato o ambiguo in $I" >&2; return 1; }
        f=$d/android_x86_64_sdk_shared_$API/$n.so
        [ -f "$f" ] || { echo "sysroot: manca $f" >&2; return 1; }
        cp "$f" "$libapi/"
    done
    # oggetti di avvio (variante vendor, come per i moduli vendor di Soong)
    for f in crtbegin_so crtend_so crtbegin_dynamic crtend_android; do
        n=$(find "$I/bionic/libc/$f/android_vendor_x86_64" -maxdepth 1 -name "$f.o" | head -n 1)
        [ -n "$n" ] || { echo "sysroot: manca $f.o (variante vendor) in $I/bionic/libc/$f" >&2; return 1; }
        cp "$n" "$libapi/"
    done
    # libc++ statica (nome come in un NDK: -static-libstdc++ cerca libc++.a) e unwinder
    cp --remove-destination "$CLANG/android_libc++/ndk/x86_64/lib/libc++_static.a" \
        "$CLANG/android_libc++/ndk/x86_64/lib/libc++abi.a" "$lib/"
    cp "$CLANG/lib/clang/$CLANG_RISORSE/lib/linux/x86_64/libunwind.a" "$lib/"
    printf 'INPUT(-lc++_static -lc++abi -lunwind)\n' >"$lib/libc++.a"
    mkdir -p "$SYSROOT/usr/include/c++"
    cp -a "$CLANG/include/c++/v1" "$SYSROOT/usr/include/c++/"
    cp --remove-destination "$CLANG/android_libc++/ndk/x86_64/include/c++/v1/__config_site" \
        "$SYSROOT/usr/include/c++/v1/__config_site"
    # zlib come libreria di sistema (stub NDK libz.so): serve il .pc per meson
    printf 'Name: zlib\nDescription: zlib (stub NDK)\nVersion: 1.3.1\nLibs: -lz\nCflags:\n' \
        >"$SYSROOT/usr/lib/pkgconfig/zlib.pc"
    printf '%s' "$marca" >"$SYSROOT/.marca"
    echo "sysroot: pronto in $SYSROOT (API $API, $CLANG_VERSIONE)"
}

fase_sorgenti() {
    local o=$AOSP/external/mesa3d
    [ -f "$o/VERSION" ] || { echo "sorgenti: $o non trovato" >&2; return 1; }
    mkdir -p "$SRC"
    if [ -n "$(rsync -a --dry-run --itemize-changes --exclude=/.git "$o/" "$SRC/")" ]; then
        echo "sorgenti: copio $o in $SRC"
        rsync -a --exclude=/.git "$o/" "$SRC/"
    else
        echo "sorgenti: $SRC gia' allineata a $o"
    fi
    # libdrm di AOSP (2.4.124, basta: Mesa vuole >= 2.4.121) al posto della wrap in rete
    [ -f "$AOSP/external/libdrm/meson.build" ] || { echo "sorgenti: manca external/libdrm" >&2; return 1; }
    ln -sfn "$AOSP/external/libdrm" "$SRC/subprojects/libdrm-2.4.123"
    echo "sorgenti: Mesa $(cat "$SRC/VERSION")"
}

fase_nativo() {
    if [ -x "$NATIVO_INSTALL/bin/mesa_clc" ] && [ -x "$NATIVO_INSTALL/bin/vtn_bindgen2" ] &&
        [ "$(cat "$NATIVO_INSTALL/.marca" 2>/dev/null || true)" = "$(cat "$SRC/VERSION") $DEBS" ]; then
        echo "nativo: mesa_clc e vtn_bindgen2 gia' pronti"
        return 0
    fi
    (
        # compilazione per il computer di compilazione: qui LIBRARY_PATH serve
        export LIBRARY_PATH=$HOST/usr/lib/x86_64-linux-gnu:$HOST/usr/lib/llvm-19/lib
        export PKG_CONFIG_PATH=$HOST/usr/lib/pkgconfig:$HOST/usr/lib/x86_64-linux-gnu/pkgconfig:$HOST/usr/share/pkgconfig
        cd "$SRC"
        rm -rf "$BUILD_NATIVO"
        meson setup "$BUILD_NATIVO" --prefix="$NATIVO_INSTALL" --buildtype=release \
            -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled -Dgles1=disabled \
            -Dgles2=disabled -Dopengl=false -Dgallium-drivers= -Dvulkan-drivers= \
            -Dvulkan-layers= -Dllvm=enabled -Dshared-llvm=enabled -Dmesa-clc=enabled \
            -Dinstall-mesa-clc=true -Dprecomp-compiler=enabled -Dinstall-precomp-compiler=true \
            -Dvalgrind=disabled -Dlibunwind=disabled -Dtools= -Dxlib-lease=disabled -Dzstd=disabled
        nice -n 10 "$NINJA" -C "$BUILD_NATIVO" -j"$LAVORI" install
    )
    printf '%s' "$(cat "$SRC/VERSION") $DEBS" >"$NATIVO_INSTALL/.marca"
    ls -l "$NATIVO_INSTALL/bin"
}

scrivi_file_meson() {
    local rust_cross="" rust_native=""
    if [[ ",$DRIVER," == *,nouveau,* ]]; then
        # Il std di Rust di AOSP per Android e' costruito solo con panic=abort (come Soong).
        rust_cross="rust = ['$RUST/bin/rustc', '--target', 'x86_64-linux-android', '-C', 'panic=abort']"
        rust_native="rust = ['$RUST/bin/rustc']"
    fi
    cat >"$LAV/cross.ini" <<EOF
[binaries]
c = ['$CLANG/bin/clang', '--target=$TRIPLA', '--sysroot=$SYSROOT']
cpp = ['$CLANG/bin/clang++', '--target=$TRIPLA', '--sysroot=$SYSROOT']
ar = '$CLANG/bin/llvm-ar'
strip = '$CLANG/bin/llvm-strip'
objcopy = '$CLANG/bin/llvm-objcopy'
pkg-config = 'pkg-config'
$rust_cross

[host_machine]
system = 'android'
subsystem = 'android'
kernel = 'linux'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'

[built-in options]
c_args = ['-fPIC']
cpp_args = ['-fPIC']
c_link_args = ['-fuse-ld=lld', '-Wl,--exclude-libs,libc++_static.a', '-Wl,--exclude-libs,libc++abi.a', '-Wl,--exclude-libs,libunwind.a']
cpp_link_args = ['-fuse-ld=lld', '-static-libstdc++', '-Wl,--exclude-libs,libc++_static.a', '-Wl,--exclude-libs,libc++abi.a', '-Wl,--exclude-libs,libunwind.a']
rust_link_args = ['-fuse-ld=lld']

[properties]
needs_exe_wrapper = true
sys_root = '$SYSROOT'
pkg_config_libdir = '$SYSROOT/usr/lib/pkgconfig'
EOF
    cat >"$LAV/native.ini" <<EOF
[binaries]
mesa_clc = '$NATIVO_INSTALL/bin/mesa_clc'
vtn_bindgen2 = '$NATIVO_INSTALL/bin/vtn_bindgen2'
$rust_native
EOF
}

fase_configura() {
    scrivi_file_meson
    # SPIRV-Tools disattivato: serve solo per mesa_clc; nessun GL, nessuna piattaforma oltre Android
    OPZIONI_MESA=(
        --prefix=/vendor --buildtype=release -Db_ndebug=true
        -Dallow-fallback-for=libdrm -Dlibdrm:default_library=static
        -Dplatforms=android "-Dplatform-sdk-version=$API" -Dandroid-stub=true
        "-Dvulkan-drivers=$DRIVER" -Dgallium-drivers= -Dvulkan-layers= -Dllvm=disabled
        -Dmesa-clc=system -Dprecomp-compiler=system
        -Degl=disabled -Dgbm=disabled -Dgles1=disabled -Dgles2=disabled -Dopengl=false -Dglx=disabled
        -Dvalgrind=disabled -Dlibunwind=disabled -Dzstd=disabled -Dtools= -Dvideo-codecs=
        -Dspirv-tools=disabled
    )
    local firma
    firma=$( (cat "$LAV/cross.ini" "$LAV/native.ini"; printf '%s\n' "${OPZIONI_MESA[@]}"; cat "$SRC/VERSION") | md5sum | cut -d' ' -f1)
    if [ "$(cat "$BUILD_ANDROID/.firma" 2>/dev/null || true)" = "$firma" ]; then
        echo "configura: gia' configurato (firma $firma)"
        return 0
    fi
    rm -rf "$BUILD_ANDROID"
    (
        cd "$SRC"
        meson setup "$BUILD_ANDROID" --cross-file "$LAV/cross.ini" --native-file "$LAV/native.ini" "${OPZIONI_MESA[@]}"
    )
    printf '%s' "$firma" >"$BUILD_ANDROID/.firma"
}

fase_compila() {
    echo "compila: ninja -j$LAVORI (nice) in $BUILD_ANDROID"
    nice -n 10 "$NINJA" -C "$BUILD_ANDROID" -j"$LAVORI"
}

# Scrive prebuilt/Android.bp e prebuilt/pacchetti.mk per i driver installati.
genera_integrazione() { # nomi Android dei driver installati
    local n elenco="" nomi_mk="" dipendenze
    {
        echo "// Generato da compila-mesa.sh (Mesa $(cat "$SRC/VERSION"), clang $CLANG_VERSIONE, API $API)."
        echo "// Non modificare e non mettere in git: si rigenera."
        for n in "$@"; do
            # le librerie da cui dipende, come moduli (Soong controlla che coincidano coi NEEDED)
            dipendenze=$("$CLANG/bin/llvm-readelf" -d "$DEST/x86_64/vulkan.$n.so" |
                sed -n 's/.*Shared library: \[\(.*\)\.so\]/        "\1",/p' | sort)
            cat <<EOF

cc_prebuilt_library_shared {
    name: "vulkan.$n",
    srcs: ["x86_64/vulkan.$n.so"],
    vendor: true,
    relative_install_path: "hw",
    compile_multilib: "64",
    strip: {
        none: true, // gia' strippata da meson install
    },
    shared_libs: [
$dipendenze
    ],
}
EOF
        done
    } >"$DEST/Android.bp"
    for n in "$@"; do
        nomi_mk="$nomi_mk vulkan.$n"
        elenco="$elenco $n"
    done
    {
        echo "# Generato da compila-mesa.sh: driver Vulkan di Mesa installati ($elenco )."
        echo "PRODUCT_PACKAGES +=$nomi_mk"
    } >"$DEST/pacchetti.mk"
}

fase_installa() {
    local d n lib trovate=() installati=()
    rm -rf "$STAGING"
    "$HOST/usr/bin/patchelf" --version >/dev/null
    meson install -C "$BUILD_ANDROID" --destdir "$STAGING" --no-rebuild --strip >/dev/null
    rm -rf "$DEST"
    mkdir -p "$DEST/x86_64"
    for d in ${DRIVER//,/ }; do
        n=$(nome_android "$d")
        lib=$(libreria_meson "$d")
        mapfile -t trovate < <(find "$STAGING" -name "$lib" -type f)
        [ "${#trovate[@]}" -eq 1 ] || { echo "installa: $lib non trovata (o ambigua) in $STAGING" >&2; return 1; }
        cp "${trovate[0]}" "$DEST/x86_64/vulkan.$n.so"
        # nome di file e SONAME come li vuole il caricatore Vulkan; nessun percorso di ricerca
        "$HOST/usr/bin/patchelf" --set-soname "vulkan.$n.so" --remove-rpath "$DEST/x86_64/vulkan.$n.so"
        echo "installa: vulkan.$n.so ($(du -h "$DEST/x86_64/vulkan.$n.so" | cut -f1))"
        installati+=("$n")
    done
    genera_integrazione "${installati[@]}"
    echo "installa: scritti $DEST/Android.bp e $DEST/pacchetti.mk"
}

# Controlla i prodotti installati. Esce con errore alla prima anomalia, dopo averle elencate.
fase_verifica() {
    local readelf=$CLANG/bin/llvm-readelf errori=0 d n f needed permesse
    local intest dinamica simboli soname elenco
    permesse=$(mktemp)
    # librerie ammesse: stub NDK del sysroot piu' le librerie di piattaforma che Mesa (con
    # android-stub) dichiara e che esistono nell'immagine di riferimento (system o vendor)
    {
        ls -1 "$SYSROOT/usr/lib/x86_64-linux-android/$API"
        local p
        for p in "$USCITA_AOSP"/target/product/*/; do
            ls -1 "$p/system/lib64" "$p/vendor/lib64" 2>/dev/null || true
        done
        # Ricostruzione da zero (out-zero vuoto): l'immagine di riferimento non esiste ancora, Mesa si compila prima di
        # lei. Si ammettono allora solo le due librerie di piattaforma che Mesa (android-stub) usa oltre agli stub NDK;
        # il controllo vero contro l'immagine lo rifa' Soong alla build (check_elf_files sui shared_libs dichiarati
        # nell'Android.bp generato).
        if ! compgen -G "$USCITA_AOSP/target/product/*/system/lib64" >/dev/null; then
            echo "verifica: nessuna immagine in $USCITA_AOSP/target/product: ammesse libcutils e libhardware (le ricontrolla Soong alla build)" >&2
            printf '%s\n' libcutils.so libhardware.so
        fi
    } | grep '\.so$' | sort -u >"$permesse"
    [ "$(wc -l <"$permesse")" -gt 5 ] || { echo "verifica: elenco delle librerie ammesse troppo corto" >&2; rm -f "$permesse"; return 1; }
    for d in ${DRIVER//,/ }; do
        n=$(nome_android "$d")
        f=$DEST/x86_64/vulkan.$n.so
        if [ ! -f "$f" ]; then
            echo "verifica: MANCA $f"; errori=$((errori + 1)); continue
        fi
        # l'uscita di readelf si cattura in una variabile: grep -q in una pipeline chiuderebbe la
        # pipe prima della fine (SIGPIPE) e con pipefail la prova darebbe un falso errore
        intest=$("$readelf" -h "$f")
        dinamica=$("$readelf" -d "$f")
        simboli=$("$readelf" --dyn-syms "$f")
        grep -q 'Machine: *Advanced Micro Devices X86-64' <<<"$intest" || { echo "verifica: $f non e' x86-64"; errori=$((errori + 1)); }
        grep -q 'Class: *ELF64' <<<"$intest" || { echo "verifica: $f non e' a 64 bit"; errori=$((errori + 1)); }
        soname=$(sed -n 's/.*Library soname: \[\(.*\)\]/\1/p' <<<"$dinamica")
        [ "$soname" = "vulkan.$n.so" ] || { echo "verifica: $f: SONAME '$soname' diverso da vulkan.$n.so"; errori=$((errori + 1)); }
        if grep -q -E '\((RPATH|RUNPATH)\)' <<<"$dinamica"; then
            echo "verifica: $f: contiene RPATH/RUNPATH"; errori=$((errori + 1))
        fi
        grep -q ' HMI$' <<<"$simboli" || { echo "verifica: $f: manca il simbolo HMI (HAL_MODULE_INFO_SYM)"; errori=$((errori + 1)); }
        elenco=$(sed -n 's/.*Shared library: \[\(.*\)\]/\1/p' <<<"$dinamica")
        for needed in $elenco; do
            if ! grep -qx "$needed" "$permesse"; then
                echo "verifica: $f: dipende da $needed, che non esiste su Android"; errori=$((errori + 1))
            fi
        done
        echo "verifica: vulkan.$n.so: SONAME $soname, NEEDED: $(echo "$elenco" | tr '\n' ' ')"
    done
    rm -f "$permesse"
    [ "$errori" -eq 0 ] || { echo "verifica: $errori anomalie"; return 1; }
    echo "verifica: OK"
}

FASI="strumenti sysroot sorgenti nativo configura compila installa verifica"

# --da-zero: svuota la cartella di lavoro (e i vecchi prodotti) cosi' che nessuna cache sopravviva.
# Cancella solo una cartella che non esiste, e' vuota o porta la marca di --da-zero.
azzera_lavoro() {
    if [ -e "$LAV" ] && [ -n "$(ls -A "$LAV" 2>/dev/null)" ] && [ ! -f "$LAV/$MARCA_DA_ZERO" ]; then
        echo "da-zero: $LAV non e' vuota e non e' stata creata da --da-zero: non la cancello (indicare un'altra cartella con --lavoro o toglierla a mano)" >&2
        return 1
    fi
    echo "da-zero: cancello $LAV e $DEST, ricreo tutto da sorgenti e versioni fissate"
    rm -rf "$LAV" "$DEST"
    mkdir -p "$LAV"
    : >"$LAV/$MARCA_DA_ZERO"
    export PIP_NO_CACHE_DIR=1 # niente cache di pip fuori da <lavoro>
}

# --- Lavoratore (parte staccato in background) ---
lavoratore() {
    local inizio=$SECONDS f
    passo="errore imprevisto"
    riga_err=""
    finale=0
    trap 'riga_err=" (riga $LINENO)"' ERR
    rc=0
    trap 'rc=$?
          if [ "$rc" -ne 0 ] && [ "$finale" -eq 0 ]; then
              echo "FALLITO: ${passo}${riga_err}" >"$STATO"
              echo "[$(date +%T)] FALLITO: ${passo}${riga_err}"
          fi' EXIT

    echo "=== compila-mesa.sh: driver $DRIVER, lavori $LAVORI, fase ${FASE:-tutte}${DA_ZERO:+, DA ZERO}, inizio $(date '+%F %T') ==="
    passo="parametri dall'albero AOSP"
    parametri_aosp
    echo "clang $CLANG_VERSIONE (risorse $CLANG_RISORSE), rust $RUST_VERSIONE, API $API"
    if [ -n "$DA_ZERO" ]; then
        passo="da-zero: azzeramento della cartella di lavoro"
        azzera_lavoro
    fi
    mkdir -p "$LAV"
    ambiente
    for f in $FASI; do
        if [ -n "$FASE" ] && [ "$FASE" != "$f" ]; then
            continue
        fi
        passo="fase $f"
        echo "=== fase $f: $(date +%T) ==="
        "fase_$f"
    done

    local durata=$((SECONDS - inizio))
    echo "=== FINE ==="
    printf 'Tempo impiegato: %dh %02dm %02ds\n' $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    finale=1
    echo "FINITO OK" >"$STATO"
    echo "[$(date +%T)] FINITO OK"
}

# --- Avvio ---
ARGOMENTI=("$@")
DRIVER=$DRIVER_PREDEFINITI
FASE=""
DA_ZERO=""
LAV_DATA=""
SOLO_VERIFICA=0
INTERNO=0
LAVORI=""
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) mostra_stato; exit 0 ;;
        --interno) INTERNO=1; shift ;; # uso riservato: lo passa lo script a se stesso
        --driver) [ $# -ge 2 ] || errore_uso "manca il valore di --driver"; DRIVER=$2; shift 2 ;;
        --lavoro) [ $# -ge 2 ] || errore_uso "manca il valore di --lavoro"; LAV=$2; LAV_DATA=1; shift 2 ;;
        --aosp) [ $# -ge 2 ] || errore_uso "manca il valore di --aosp"; AOSP=$2; shift 2 ;;
        --fase) [ $# -ge 2 ] || errore_uso "manca il valore di --fase"; FASE=$2; shift 2 ;;
        --da-zero) DA_ZERO=1; shift ;;
        --verifica) SOLO_VERIFICA=1; shift ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [ -z "$LAVORI" ] || errore_uso "troppi parametri"; LAVORI=$1; shift ;;
    esac
done

LAVORI=${LAVORI:-$LAVORI_PREDEFINITI}
[[ "$LAVORI" =~ ^[0-9]+$ ]] && [ "$LAVORI" -ge 1 ] || errore_uso "numero di lavori non valido: $LAVORI"
[ "$LAVORI" -le "$LAVORI_MAX" ] || errore_uso "al massimo $LAVORI_MAX lavori (server condiviso)"
for d in ${DRIVER//,/ }; do
    nome_android "$d" >/dev/null || errore_uso "driver sconosciuto: $d (validi: intel, amd, nouveau)"
done
[ -n "$DRIVER" ] || errore_uso "elenco dei driver vuoto"
if [ -n "$FASE" ]; then
    case " $FASI " in *" $FASE "*) ;; *) errore_uso "fase sconosciuta: $FASE (valide: $FASI)" ;; esac
fi

if [ -n "$DA_ZERO" ]; then
    [ -z "$FASE" ] || errore_uso "--da-zero esegue tutte le fasi: non si combina con --fase"
    [ "$SOLO_VERIFICA" -eq 0 ] || errore_uso "--da-zero non si combina con --verifica"
    [ -n "$LAV_DATA" ] || LAV=$LAV_DA_ZERO
    case $LAV in "" | /) errore_uso "cartella di lavoro non valida con --da-zero" ;; esac
fi

if [ "$SOLO_VERIFICA" -eq 1 ]; then
    parametri_aosp
    ambiente
    fase_verifica
    exit $?
fi

if [ "$INTERNO" -eq 1 ]; then
    lavoratore
    exit 0
fi

[ -d "$LOG" ] || { echo "compila-mesa.sh: cartella $LOG non trovata (lanciare dopo-riavvio.sh)" >&2; exit 1; }
for c in curl rsync flock md5sum python3 gcc g++ pkg-config git; do
    command -v "$c" >/dev/null 2>&1 || { echo "compila-mesa.sh: comando mancante: $c" >&2; exit 1; }
done

# Il lucchetto resta aperto (fd 8) e viene ereditato dal lavoratore: vale finche' lui vive.
exec 8>>"$LUCCHETTO"
if ! flock -n 8; then
    echo "compila-mesa.sh: una compilazione di Mesa e' gia' in corso (vedere: compila-mesa.sh --stato)" >&2
    exit 1
fi

REG=$LOG/$NOME-$(date +%F-%H%M).log
echo "IN CORSO" >"$STATO"
setsid nohup bash "$SELF" --interno "${ARGOMENTI[@]}" >>"$REG" 2>&1 </dev/null &
echo "Compilazione di Mesa avviata in background (driver $DRIVER, lavori $LAVORI, pid $!)."
echo "Registro: $REG"
echo "Controllo: $SELF --stato"
