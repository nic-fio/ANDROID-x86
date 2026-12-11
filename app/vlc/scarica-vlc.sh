#!/usr/bin/env bash
# Scarica e prepara i due file che non stanno in git per le build di sviluppo: l'APK di VLC per
# Android (VideoLAN, x86_64) e lo spezzone di prova di "Big Buck Bunny" (Blender Foundation).
# Da lanciare sul server come utente nicfio. Lavora in primo piano (qualche secondo; ffmpeg serve
# solo la prima volta: il file di prova ritagliato resta in cache).
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
CACHE=$LAVORO/scaricati
DEST=$LAVORO/aosp/vendor/chuwiandroid/vlc/prebuilt
LOG=$LAVORO/log
STATO=$LOG/vlc-scarica.stato

# --- Versioni e somme di controllo fissate (per aggiornare: cambiare qui e rilanciare) -------------
VLC_VERSIONE=3.7.1
VLC_URL=https://get.videolan.org/vlc-android/$VLC_VERSIONE/VLC-Android-$VLC_VERSIONE-x86_64.apk
VLC_SHA256=4646633ede40c4784c5584087cffc5c60cc45b16966ae0b36cedd784d7c4a11e
# Big Buck Bunny "sunflower" 1080p 30 fps (H.264; audio MP3 e AC3 5.1 nell'originale), sito di Blender.
# Il sito non pubblica somme di controllo: queste sono state calcolate sul server il 2026-12-04.
BBB_URL=https://download.blender.org/demo/movies/BBB/bbb_sunflower_1080p_30fps_normal.mp4.zip
BBB_ZIP_SHA256=e320fef389ec749117d0c1583945039266a40f25483881c2ff0d33207e62b362
BBB_MP4=bbb_sunflower_1080p_30fps_normal.mp4
# Ritaglio: 45 s a partire dal minuto 1:00, video copiato (H.264 1080p), audio ricodificato AAC stereo.
BBB_INIZIO=60
BBB_DURATA=45
# Risultato atteso del ritaglio (ffmpeg 7.1.5, bitexact: ripetibile). Se ffmpeg e' diverso e il file
# differisce si avvisa soltanto: l'origine e' gia' verificata.
PROVA_SHA256=f94396fc54210ce89f5fff0f1754c8c2a33a93b4afada792fd0b9fea7253a839
PROVA_NOME=Big_Buck_Bunny_prova_1080p.mp4

usage() {
    cat <<'EOT'
uso: scarica-vlc.sh
     scarica-vlc.sh --stato
     scarica-vlc.sh --help

Prepara in /media/CHUWI-ANDROID/aosp/vendor/chuwiandroid/vlc/prebuilt/ (non in git, non toccata da
sincronizza.sh) quanto serve ai moduli di app/vlc/ nelle build di sviluppo (userdebug/eng):
  1. scarica da VideoLAN VLC-Android-<versione>-x86_64.apk e ne verifica lo sha256 (quello fissato
     nello script e quello pubblicato da VideoLAN accanto al file);
  2. scarica da Blender lo zip di Big Buck Bunny 1080p, ne verifica lo sha256 e ne ritaglia 45 s
     con ffmpeg (video copiato, audio AAC stereo): comando documentato in app/vlc/LEGGIMI.md;
  3. copia l'APK e lo spezzone in prebuilt/ e scrive prebuilt/Android.bp (modulo VLC). Senza questo passo il frammento di prodotto non aggiunge nulla (avviso).
I file scaricati stanno in /media/CHUWI-ANDROID/scaricati/{vlc,bbb} (cache: se lo sha256 e' giusto
non si riscarica nulla). ffmpeg (sudo apt-get install ffmpeg) serve solo se lo spezzone non e' in cache.
Registro: /media/CHUWI-ANDROID/log/vlc-scarica-<AAAA-MM-GG-HHMM>.log; stato: vlc-scarica.stato.
Ultima riga: VLC: SI oppure VLC: NO (<motivo>).
EOT
}

case ${1:-} in
    -h | --help) usage; exit 0 ;;
    --stato)
        [ -f "$STATO" ] && echo "Stato: $(cat "$STATO")" || echo "Stato: nessuna esecuzione registrata"
        ultimo=$(ls -1 "$LOG"/vlc-scarica-*.log 2>/dev/null | tail -n 1 || true)
        [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 15 "$ultimo"; }
        exit 0 ;;
    "") ;;
    *) echo "scarica-vlc.sh: argomento sconosciuto: $1 (provare --help)" >&2; exit 2 ;;
esac

mkdir -p "$LOG" "$CACHE/vlc" "$CACHE/bbb"
REG=$LOG/vlc-scarica-$(date +%F-%H%M).log
exec > >(tee -a "$REG") 2>&1
echo "IN CORSO" >"$STATO"
passo="avvio"
trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "FALLITO: $passo" >"$STATO"; echo "VLC: NO ($passo)"; fi' EXIT

# scarica <url> <file> <sha256>: riusa il file in cache se la somma e' giusta, altrimenti lo riscarica.
scarica() {
    local url=$1 file=$2 sha=$3
    if [ -f "$file" ] && [ "$(sha256sum "$file" | cut -d' ' -f1)" = "$sha" ]; then
        echo "in cache: $file"
        return 0
    fi
    echo "scarico $url"
    curl -fL --retry 3 -sS -o "$file.parziale" "$url"
    if [ "$(sha256sum "$file.parziale" | cut -d' ' -f1)" != "$sha" ]; then
        rm -f "$file.parziale"
        echo "sha256 di $url diverso da quello fissato ($sha)" >&2
        return 1
    fi
    mv "$file.parziale" "$file"
}

# --- VLC ------------------------------------------------------------------------------------------
passo="scaricamento di VLC"
APK=$CACHE/vlc/VLC-Android-$VLC_VERSIONE-x86_64.apk
scarica "$VLC_URL" "$APK" "$VLC_SHA256"
passo="confronto con lo sha256 pubblicato da VideoLAN"
pubblicato=$(curl -fL --retry 3 -sS "$VLC_URL.sha256" | cut -d' ' -f1)
[ "$pubblicato" = "$VLC_SHA256" ] || { echo "VideoLAN pubblica $pubblicato, fissato $VLC_SHA256" >&2; false; }
echo "VLC $VLC_VERSIONE: sha256 $VLC_SHA256 (uguale a quello pubblicato da VideoLAN)"

# --- Big Buck Bunny -------------------------------------------------------------------------------
PROVA=$CACHE/bbb/$PROVA_NOME
if [ -f "$PROVA" ] && [ "$(sha256sum "$PROVA" | cut -d' ' -f1)" = "$PROVA_SHA256" ]; then
    echo "in cache: $PROVA"
else
    passo="scaricamento di Big Buck Bunny"
    scarica "$BBB_URL" "$CACHE/bbb/${BBB_URL##*/}" "$BBB_ZIP_SHA256"
    passo="ritaglio con ffmpeg (sudo apt-get install ffmpeg?)"
    command -v ffmpeg >/dev/null
    unzip -o -q -d "$CACHE/bbb" "$CACHE/bbb/${BBB_URL##*/}" "$BBB_MP4"
    ffmpeg -hide_banner -loglevel error -y -ss "$BBB_INIZIO" -i "$CACHE/bbb/$BBB_MP4" -t "$BBB_DURATA" \
        -map 0:v:0 -map 0:a:0 -c:v copy -c:a aac -b:a 128k -ac 2 -movflags +faststart \
        -map_metadata -1 -fflags +bitexact -flags:v +bitexact -flags:a +bitexact "$PROVA"
    rm -f "$CACHE/bbb/$BBB_MP4"
fi
passo="controllo dello spezzone"
somma=$(sha256sum "$PROVA" | cut -d' ' -f1)
[ "$somma" = "$PROVA_SHA256" ] || echo "AVVISO: spezzone con sha256 $somma (atteso $PROVA_SHA256): ffmpeg diversa?"
dimensione=$(stat -c %s "$PROVA")
[ "$dimensione" -le $((30 * 1024 * 1024)) ] || { echo "spezzone di $dimensione byte, oltre 30 MB" >&2; false; }
echo "spezzone di prova: $PROVA ($dimensione byte, sha256 $somma)"

# --- Integrazione nell'albero AOSP ----------------------------------------------------------------
passo="scrittura di $DEST"
mkdir -p "$DEST"
cp "$APK" "$DEST/VLC.apk"
cp "$PROVA" "$DEST/$PROVA_NOME"
cat >"$DEST/Android.bp" <<EOT
// Generato da app/vlc/scarica-vlc.sh (VLC $VLC_VERSIONE). Non modificare e non mettere in git: si rigenera.
// La licenza sta in ../Android.bp; lo spezzone di prova non ha modulo: lo copia il frammento di prodotto.

android_app_import {
    name: "VLC",
    apk: "VLC.apk",
    // Firmato di nuovo con la chiave di sviluppo della build (non quella di piattaforma): "presigned" non e'
    // possibile, perche' con targetSdk >= 30 vuole "preprocessed" e questo richiede librerie JNI non compresse,
    // che l'APK di VideoLAN non ha. La firma di VideoLAN non serve: niente aggiornamenti dal suo sito.
    default_dev_cert: true,
    product_specific: true,
    privileged: false,
    // Librerie facoltative dichiarate dal manifest di VLC (uses-library required=false): il controllo di dexpreopt
    // (enforce_uses_libraries) altrimenti rifiuta l'APK.
    optional_uses_libs: [
        "androidx.window.extensions",
        "androidx.window.sidecar",
    ],
    // Circa 40 MB di dex: precompilato con il filtro predefinito "quicken" = "verify" per ART (vedi frammento-prodotto.mk, R-A10 punto 3: senza,
    // ART lo verifica a ogni avvio, ~1,2 s); niente compilazione AOT vera, quindi la build non rallenta.
    licenses: ["chuwiandroid_vlc_license"],
}
EOT
echo "FINITO OK" >"$STATO"
echo "scritti $DEST/VLC.apk, $DEST/$PROVA_NOME, $DEST/Android.bp"
echo "VLC: SI"
