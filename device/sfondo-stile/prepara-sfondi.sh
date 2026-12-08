#!/usr/bin/env bash
# Sfondi preinstallati (binario 4-H4): scarica gli originali scelti dall'utente (2026-12-08) alla versione fissata,
# ne controlla lo sha256, li converte in WebP a 2560 px sul lato lungo (qualita' 85, miniature da 480 px) e
# scrive in sfondi/res/drawable-nodpi i file che ChuwiSfondi (WallpaperPicker2, partner customization) legge
# tramite l'array partner_wallpapers di sfondi/res/values/sfondi.xml. Rigenera anche sfondi/CREDITI.txt.
# I WebP NON sono nel repository git (.gitignore): si rifanno con questo script prima di sincronizzare e compilare.
# uso: prepara-sfondi.sh [--cache DIR] [--locale DIR]
#   --cache  cartella dei file scaricati (predefinita /media/CHUWI-ANDROID/scaricati/sfondi)
#   --locale cartella con gli originali gia' scaricati (predefinita /media/CHUWI-ANDROID/lavoro/sfondi-candidati/originali):
#            se un file c'e' ed ha lo sha256 giusto non si scarica
# Serve ffmpeg con libjxl e libwebp (Debian: pacchetto ffmpeg). Ultima riga: SFONDI: SI / SFONDI: NO (motivo).
set -Eeuo pipefail
DIR=$(cd "$(dirname "$0")" && pwd)
CACHE=/media/CHUWI-ANDROID/scaricati/sfondi
LOCALE=/media/CHUWI-ANDROID/lavoro/sfondi-candidati/originali
while [ $# -gt 0 ]; do
    case $1 in
        --cache) CACHE=$2; shift 2 ;;
        --locale) LOCALE=$2; shift 2 ;;
        -h | --help) sed -n 2,12p "$0"; exit 0 ;;
        *) echo "uso errato: $1" >&2; exit 2 ;;
    esac
done
trap 'echo "SFONDI: NO (errore alla riga $LINENO)"' ERR

# Revisioni fisse delle fonti (le stesse in `versioni`: SFONDI_KDE_COMMIT, SFONDI_ELEMENTARY_COMMIT) [script]
KDE_COMMIT=54645cb11c8e96be3c4bfcf140a8a59a4c9df4a8
ELEMENTARY_COMMIT=e5d614c1ad9190c2b2568f88ee9614a787c686ed
KDE=https://invent.kde.org/plasma/plasma-workspace-wallpapers/-/raw/$KDE_COMMIT
ELE=https://raw.githubusercontent.com/elementary/wallpapers/$ELEMENTARY_COMMIT

# risorsa|file originale|URL|sha256|titolo|autore|licenza|fonte
SFONDI=(
"sfondo_altai|kde-altai-5120x2880.jxl|$KDE/Altai/contents/images/5120x2880.jxl|ff5a56bd3d05219c13b1044c89185f41999bcaf6310c1b27230d7e0a71c98657|Altai|Alesya Khoteeva|CC-BY-SA-4.0|KDE Plasma Workspace Wallpapers"
"sfondo_evening_glow|kde-eveningglow-2560x1600.jxl|$KDE/EveningGlow/contents/images/2560x1600.jxl|501ba2fec8d21897dfb6e03193ee58db32a132bbed52f80c9e4c5ec7811c8c34|Evening Glow|Ian Hex|LGPL-3.0|KDE Plasma Workspace Wallpapers"
"sfondo_fallen_leaf|kde-fallenleaf-2560x1600.jxl|$KDE/FallenLeaf/contents/images/2560x1600.jxl|1eb36321293bdc17d4ed180c96e43d8bd327825db3bab3f2513b4f3ec2f3a7a4|Fallen Leaf|Martin Klapetek|LGPL-3.0|KDE Plasma Workspace Wallpapers"
"sfondo_honeywave|kde-honeywave-5120x2880.jxl|$KDE/Honeywave/contents/images/5120x2880.jxl|a74c81050ff173d05123d7699feade833b36f45f232a0b416426ec2cc8619eb4|Honeywave|Ken Vermette|CC-BY-SA-4.0|KDE Plasma Workspace Wallpapers"
"sfondo_mountain|kde-mountain-5120x2880.jxl|$KDE/Mountain/contents/images/5120x2880.jxl|69eb356df0951bdf249c3d391abf24f5ac1e40a273bdb432be993516ccc0b285|Mountain|Andy Betts|CC-BY-SA-4.0|KDE Plasma Workspace Wallpapers"
"sfondo_nuvole|kde-nuvole-5120x2880.jxl|$KDE/Nuvole/contents/images/5120x2880.jxl|5d2b895582d290cd642b765e28aadc8db094255c940ad9b773618bdc5713928b|Nuvole|Krystian Zajdel|CC-BY-SA-4.0|KDE Plasma Workspace Wallpapers"
"sfondo_scarlet_tree|kde-scarlettree-5120x2880.jxl|$KDE/ScarletTree/contents/images/5120x2880.jxl|b799136acded073371f128427f98c8244c49ac7b3f9b486e0b27c36639df56aa|Scarlet Tree|axo1otl|CC-BY-SA-4.0|KDE Plasma Workspace Wallpapers"
"sfondo_odin|elementary-odin.jpg|$ELE/backgrounds/odin.jpg|d5664fb17866c01d11f19e8eed41700127bdb9b7fc69de1e8f40d970970525ca|Odin (chiaro)|Ryan Gorley su opera di Brendon Porter|CC-BY-SA-4.0|elementary OS wallpapers"
)
# Varianti verticali dell'autore (-verticale.jxl): non usate. WallpaperPicker2 legge dai partner un solo disegno per
# sfondo (PartnerWallpaperInfo: drawable + miniatura), senza varianti per orientamento; il ritaglio e' scelto dall'utente.

RES=$DIR/sfondi/res/drawable-nodpi
mkdir -p "$CACHE" "$RES"
command -v ffmpeg >/dev/null || { echo "SFONDI: NO (manca ffmpeg)"; exit 1; }
ffmpeg -hide_banner -decoders 2>/dev/null | grep libjxl >/dev/null || { echo "SFONDI: NO (ffmpeg senza libjxl)"; exit 1; }

somma() { sha256sum "$1" | cut -d' ' -f1; }
for riga in "${SFONDI[@]}"; do
    IFS='|' read -r ris file url sha titolo autore lic fonte <<<"$riga"
    f=$CACHE/$file
    if ! { [ -f "$f" ] && [ "$(somma "$f")" = "$sha" ]; }; then
        if [ -f "$LOCALE/$file" ] && [ "$(somma "$LOCALE/$file")" = "$sha" ]; then
            cp "$LOCALE/$file" "$f"
        else
            curl -fL --retry 3 -sS -o "$f.parziale" "$url"
            [ "$(somma "$f.parziale")" = "$sha" ] || { rm -f "$f.parziale"; echo "SFONDI: NO (sha256 di $url diverso da quello fissato)"; exit 1; }
            mv "$f.parziale" "$f"
        fi
    fi
    ffmpeg -v error -y -i "$f" -vf "scale='min(2560,iw)':-2" -c:v libwebp -quality 85 -frames:v 1 "$RES/$ris.webp"
    ffmpeg -v error -y -i "$f" -vf "scale=480:-2" -c:v libwebp -quality 80 -frames:v 1 "$RES/${ris}_small.webp"
    echo "convertito $titolo -> $ris.webp ($(stat -c %s "$RES/$ris.webp") byte)"
done

{
    echo "CREDITI DEGLI SFONDI PREINSTALLATI - CHUWI-ANDROID"
    echo "=================================================="
    echo
    echo "Gli sfondi sotto sono stati convertiti in WebP e ridimensionati (2560 px sul lato lungo al massimo) rispetto agli originali;"
    echo "restano sotto la licenza dell'originale (CC-BY-SA-4.0: condivisione allo stesso modo; LGPL-3.0). Il resto del sistema"
    echo "e' un'opera separata e non diventa CC-BY-SA. Testi completi delle licenze: vedi i file LICENZA-* accanto a questo file"
    echo "(CC-BY-SA-4.0, LGPL-3.0 e GPL-3.0, che l'LGPL-3.0 richiama)."
    echo
    echo "Electric Blue: sfumatura in diagonale #030c1a - #0b3d6b generata per CHUWI-ANDROID (ispirata al tema Electric Blue di YASDE); nessun obbligo di licenza."
    for riga in "${SFONDI[@]}"; do
        IFS='|' read -r ris file url sha titolo autore lic fonte <<<"$riga"
        echo
        echo "Titolo:   $titolo"
        echo "Autore:   $autore"
        echo "Licenza:  $lic"
        echo "Fonte:    $fonte"
        echo "URL:      $url"
        echo "Modifica: convertito in WebP e ridimensionato"
    done
} > "$DIR/sfondi/CREDITI.txt"
echo "SFONDI: SI"
