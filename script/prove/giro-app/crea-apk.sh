#!/usr/bin/env bash
# Costruisce l'APK di prova minimo del giro delle app (apk-prova/: un'attivita' con un TextView che scrive
# "AVVIATA" nel logcat, pacchetto org.chuwiandroid.provagiro) con i soli strumenti gia' presenti nel
# sorgente AOSP: aapt2, javac (jdk21 dei prebuilts), d8, zipalign, apksigner. Chiave di firma di prova creata
# al volo (keytool). Non serve compilare AOSP.
# uso: crea-apk.sh <file di uscita .apk>
set -Eeuo pipefail
AOSP=${AOSP:-/media/CHUWI-ANDROID/aosp}
DIR=$(dirname "$(readlink -f "$0")")
[ $# -eq 1 ] || { echo "uso: crea-apk.sh <file di uscita .apk>" >&2; exit 2; }
USCITA=$(readlink -f "$1")
JDK=$AOSP/prebuilts/jdk/jdk21/linux-x86
AJ=$AOSP/prebuilts/sdk/current/public/android.jar
AAPT2=$AOSP/out/host/linux-x86/bin/aapt2
[ -x "$AAPT2" ] || AAPT2=$AOSP/prebuilts/sdk/tools/linux/bin/aapt2
D8=$AOSP/out/host/linux-x86/framework/d8.jar
ZIPALIGN=$AOSP/prebuilts/build-tools/linux-x86/bin/zipalign
SIGNER=$AOSP/prebuilts/sdk/tools/linux/lib/apksigner.jar
for f in "$JDK/bin/javac" "$AJ" "$AAPT2" "$D8" "$ZIPALIGN" "$SIGNER"; do
    [ -e "$f" ] || { echo "crea-apk.sh: manca $f" >&2; exit 1; }
done
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export PATH=$JDK/bin:$PATH
"$AAPT2" link -o "$T/base.apk" --manifest "$DIR/apk-prova/AndroidManifest.xml" -I "$AJ" \
    --min-sdk-version 30 --target-sdk-version 35 >"$T/aapt2.log" 2>&1 || { cat "$T/aapt2.log" >&2; exit 1; }
mkdir -p "$T/cls" "$T/dex"
javac -d "$T/cls" -cp "$AJ" "$DIR"/apk-prova/src/org/chuwiandroid/provagiro/*.java
java -cp "$D8" com.android.tools.r8.D8 --min-api 30 --lib "$AJ" --output "$T/dex" $(find "$T/cls" -name '*.class')
(cd "$T/dex" && zip -q "$T/base.apk" classes.dex)
"$ZIPALIGN" -f 4 "$T/base.apk" "$T/al.apk"
keytool -genkeypair -keystore "$T/k.jks" -storepass android -keypass android -alias a -keyalg RSA -keysize 2048 \
    -validity 10000 -dname "CN=giro-app" >/dev/null 2>&1
java -jar "$SIGNER" sign --ks "$T/k.jks" --ks-pass pass:android --key-pass pass:android --out "$USCITA" "$T/al.apk"
java -jar "$SIGNER" verify "$USCITA" >/dev/null
echo "APK di prova: $USCITA"
