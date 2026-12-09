#!/usr/bin/env bash
# Scarica Firefox ufficiale per Android (Mozilla, APK x86_64) e lo controlla. L'APK sta fuori da git, in
# /media/CHUWI-ANDROID/firefox/<versione>/; lo porta nell'albero AOSP prepara-browser.sh. Come
# scarica-chromium.sh / app/vlc/scarica-vlc.sh. Lavora in primo piano (un minuto). Nessun dato personale
# nella richiesta: User-Agent generico.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AQUI=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
VERSIONE_FILE=$AQUI/VERSIONE-FIREFOX
CERT_FILE=$AQUI/CERTIFICATO-FIREFOX  # impronta SHA-256 del certificato di Mozilla, una sola riga (usata anche da prepara-browser.sh)
# dove --ultima scrive la versione: la cartella app/browser del PROGETTO (non la copia sotto aosp/vendor, che
# sincronizza.sh rifa' da zero)
PROGETTO_BROWSER=${FIREFOX_PROGETTO:-$AQUI}
CARTELLA=${FIREFOX_CARTELLA:-$LAVORO/firefox}
AAPT2=$LAVORO/aosp/out/host/linux-x86/bin/aapt2
APKSIGNER_JAR=$LAVORO/aosp/prebuilts/sdk/tools/linux/lib/apksigner.jar
JAVA=$LAVORO/aosp/prebuilts/jdk/jdk21/linux-x86/bin/java
BASE=https://archive.mozilla.org/pub/fenix/releases
UA="Mozilla/5.0 (X11; Linux x86_64)"
PKG=org.mozilla.firefox

usage() {
    cat <<'EOT'
uso: scarica-firefox.sh [versione]
     scarica-firefox.sh --ultima
     scarica-firefox.sh --help

Scarica da archive.mozilla.org l'APK x86_64 di Firefox per Android (cartella "fenix", il nome in codice
dell'app):
  /pub/fenix/releases/<v>/android/fenix-<v>-android-x86_64/fenix-<v>.multi.android-x86_64.apk
Versione: argomento, altrimenti quella di app/browser/VERSIONE-FIREFOX. Con --ultima si legge la versione
stabile corrente da product-details.mozilla.org (LATEST_FIREFOX_VERSION) e, solo dopo il controllo del formato,
la si scrive in VERSIONE-FIREFOX della cartella app/browser del progetto (la cartella di questo script, oppure
FIREFOX_PROGETTO=<cartella>; si rifiuta la copia sotto aosp/vendor, che sincronizza.sh rifa' da zero) e si
scarica quella (le versioni "esr", beta e nightly non si usano).
Controlli: il file ha l'MD5 che Mozilla dichiara come ETag (Mozilla non pubblica un file di checksum per gli
APK di Android: SHA256SUMS di firefox/releases/ copre solo i desktop); package=org.mozilla.firefox,
native-code solo x86_64 (aapt2); firma valida (apksigner, con la java di AOSP: senza, si ferma) e certificato
uguale all'impronta di Mozilla in CERTIFICATO-FIREFOX (se Mozilla cambiasse certificato la scelta e' dell'utente:
si ferma). Lo sha256 calcolato va in <cartella>/<v>/SHA256.txt, con l'impronta del certificato.
Cartella predefinita /media/CHUWI-ANDROID/firefox (FIREFOX_CARTELLA per un'altra).
Ultima riga: FIREFOX SCARICATO: SI <file> oppure FIREFOX SCARICATO: NO (<motivo>).
EOT
}

passo="avvio"
trap 'rc=$?; if [ "$rc" -ne 0 ]; then echo "FIREFOX SCARICATO: NO ($passo)"; fi' EXIT

case ${1:-} in
    -h | --help) usage; trap - EXIT; exit 0 ;;
    --ultima)
        passo="lettura della versione stabile da product-details.mozilla.org"
        V=$(curl -fsSA "$UA" https://product-details.mozilla.org/1.0/firefox_versions.json |
            sed -nE 's/.*"LATEST_FIREFOX_VERSION": *"([0-9.]+)".*/\1/p')
        passo="versione non valida ($V)"
        [[ "$V" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]
        passo="--ultima: $PROGETTO_BROWSER e' la copia sotto aosp/vendor: lanciare dal progetto o con FIREFOX_PROGETTO"
        case $(readlink -f "$PROGETTO_BROWSER") in "$LAVORO"/aosp/*) false ;; esac
        echo "$V" >"$PROGETTO_BROWSER/VERSIONE-FIREFOX" ;;
    "") V=$(tr -d '[:space:]' <"$VERSIONE_FILE") ;;
    -*) echo "scarica-firefox.sh: argomento sconosciuto: $1 (provare --help)" >&2; trap - EXIT; exit 2 ;;
    *) V=$1 ;;
esac
passo="versione non valida ($V)"
[[ "$V" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]

NOME=fenix-$V.multi.android-x86_64.apk
URL=$BASE/$V/android/fenix-$V-android-x86_64/$NOME
DEST=$CARTELLA/$V
mkdir -p "$DEST"

passo="indirizzo non raggiungibile ($URL)"
intest=$(curl -fsSIA "$UA" "$URL")
atteso=$(printf '%s\n' "$intest" | tr -d '\r' | sed -nE 's/^[Ee][Tt]ag: "?([0-9a-f]{32})"?$/\1/p' | head -n 1)
echo "versione $V, MD5 dichiarato da Mozilla (ETag): ${atteso:-nessuno}"

passo="scaricamento di $URL"
curl -fsSA "$UA" -o "$DEST/$NOME.parziale" "$URL"
mv "$DEST/$NOME.parziale" "$DEST/$NOME"

passo="MD5 diverso da quello dichiarato da Mozilla"
if [ -n "$atteso" ]; then
    [ "$(md5sum "$DEST/$NOME" | cut -d' ' -f1)" = "$atteso" ]
else
    echo "AVVISO: nessun ETag MD5 verificabile"
fi

passo="aapt2 non trovato ($AAPT2)"
[ -x "$AAPT2" ]
passo="pacchetto diverso da $PKG"
badging=$("$AAPT2" dump badging "$DEST/$NOME")
case $badging in "package: name='$PKG' "* | *$'\n'"package: name='$PKG' "*) ;; *) false ;; esac
vn=$(printf '%s\n' "$badging" | sed -nE "s/^package: .* versionName='([^']*)'.*/\1/p" | head -n 1)
vc=$(printf '%s\n' "$badging" | sed -nE "s/^package: .* versionCode='([^']*)'.*/\1/p" | head -n 1)
echo "pacchetto $PKG, versionName $vn, versionCode $vc"
passo="le librerie native non sono solo x86_64"
[ "$(printf '%s\n' "$badging" | grep '^native-code:')" = "native-code: 'x86_64'" ]

passo="apksigner o java di AOSP non trovati: firma non verificabile"
[ -f "$APKSIGNER_JAR" ] && [ -x "$JAVA" ]
passo="firma dell'APK non valida (apksigner verify)"
cert=$("$JAVA" -jar "$APKSIGNER_JAR" verify --print-certs "$DEST/$NOME" |
    sed -nE 's/^Signer #1 certificate SHA-256 digest: //p' | head -n 1)
[ -n "$cert" ]
passo="certificato di firma $cert diverso da quello di Mozilla in CERTIFICATO-FIREFOX"
[ "$cert" = "$(tr -d '[:space:]' <"$CERT_FILE")" ]
echo "certificato di firma SHA-256: $cert (uguale a CERTIFICATO-FIREFOX)"

sha=$(sha256sum "$DEST/$NOME" | cut -d' ' -f1)
{
    echo "Firefox $V ($(date -Iseconds)) da $URL"
    echo "versionName $vn, versionCode $vc"
    echo "certificato di firma SHA-256: $cert"
    echo "$sha  $NOME"
} >"$DEST/SHA256.txt"
echo "sha256 $sha"
trap - EXIT
echo "FIREFOX SCARICATO: SI $DEST/$NOME"
