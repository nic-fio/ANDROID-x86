#!/usr/bin/env bash
# Prova delle icone Kora (binario 4-H1): avvia i prodotti in QEMU, controlla che il pacchetto delle icone ci sia,
# salva le schermate della barra delle app e del cassetto, installa due APK di prova (uno con un pacchetto della
# tabella, uno senza) e salva di nuovo il cassetto; raccoglie i rifiuti SELinux.
# Da lanciare sul server come utente nicfio, in primo piano (alcuni minuti).
# uso: prova-icone-kora.sh <cartella dei prodotti> <cartella delle schermate> [--atteso <file di rifiuti SELinux>]
# Variabili: QEMU_PORTA_ADB (porta adb, come avvio-qemu.sh).
# Ultima riga: PROVA ICONE KORA: SI oppure PROVA ICONE KORA: NO (<motivo>). Il giudizio sull'aspetto delle icone
# si da' guardando le schermate (sempre salvate); lo script controlla i fatti: pacchetto presente, APK installati,
# nessun rifiuto SELinux fuori da quelli attesi.
set -Eeuo pipefail

LAVORO=/media/CHUWI-ANDROID
AOSP=$LAVORO/aosp
H=$AOSP/out/host/linux-x86
ADB=$H/bin/adb
export QEMU_PORTA_ADB=${QEMU_PORTA_ADB:-5631}
SER=127.0.0.1:$QEMU_PORTA_ADB
AVVIO=$(dirname "$(readlink -f "$0")")/avvio-qemu.sh
PKG_KORA=org.chuwiandroid.iconekora
PKG_TABELLA=org.mozilla.firefox      # nella tabella di YASDE: deve prendere l'icona Kora "firefox"
PKG_SENZA=it.prova.senzaicona        # non in tabella: deve restare con la sua icona (un quadrato rosso)

usage() { sed -n 2,12p "$0" | sed 's/^# \{0,1\}//'; }
[ "${1:-}" != "--help" ] && [ "${1:-}" != "-h" ] || { usage; exit 0; }
[ $# -ge 2 ] || { usage >&2; exit 2; }
PROD=$1; SCH=$2; shift 2
ATTESO=
while [ $# -gt 0 ]; do
    case $1 in --atteso) ATTESO=$2; shift 2 ;; *) echo "argomento sconosciuto: $1" >&2; exit 2 ;; esac
done
mkdir -p "$SCH"
TMP=$(mktemp -d)
passo=avvio
trap 'rc=$?; rm -rf "$TMP"; [ "$rc" -eq 0 ] || echo "PROVA ICONE KORA: NO ($passo)"' EXIT
a() { "$ADB" -s "$SER" "$@"; }

# --- APK di prova: solo manifesto e un'icona (nessun codice: si installa e compare nel launcher, non si avvia) ---
apk_prova() { # pacchetto colore-rgb(r,g,b) file
    local pkg=$1 rgb=$2 out=$3 d=$TMP/$1
    mkdir -p "$d/res/mipmap-mdpi"
    python3 -I - "$rgb" "$d/res/mipmap-mdpi/ic_launcher.png" <<'PY'
import struct, sys, zlib
r, g, b = (int(x) for x in sys.argv[1].split(","))
w = 96
raw = b"".join(b"\x00" + bytes([r, g, b, 255]) * w for _ in range(w))
def ch(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
open(sys.argv[2], "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, w, 8, 6, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b""))
PY
    cat >"$d/AndroidManifest.xml" <<EOT
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="$pkg">
    <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="34" />
    <application android:icon="@mipmap/ic_launcher" android:label="Prova $pkg" android:hasCode="false">
        <activity android:name="android.app.NativeActivity" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
            </intent-filter>
        </activity>
    </application>
</manifest>
EOT
    "$H/bin/aapt2" compile -o "$d/res.zip" --dir "$d/res"
    "$H/bin/aapt2" link -o "$d/nonfirmato.apk" -I "$AOSP/prebuilts/sdk/current/public/android.jar" \
        --manifest "$d/AndroidManifest.xml" "$d/res.zip"
    "$H/bin/zipalign" -f 4 "$d/nonfirmato.apk" "$d/allineato.apk"   # prima l'allineamento, poi la firma (v2)
    "$AOSP/prebuilts/jdk/jdk21/linux-x86/bin/java" -Djava.library.path="$H/lib64" -jar "$H/framework/signapk.jar" \
        "$AOSP/build/make/target/product/security/testkey.x509.pem" "$AOSP/build/make/target/product/security/testkey.pk8" \
        "$d/allineato.apk" "$out"
}
passo="costruzione degli APK di prova"
apk_prova "$PKG_TABELLA" 0,160,0 "$TMP/tabella.apk"
apk_prova "$PKG_SENZA" 220,0,0 "$TMP/senza.apk"

passo="avvio in QEMU"
"$AVVIO" --ferma >/dev/null 2>&1 || true
"$AVVIO" "$PROD" 400 | tail -n 3
a wait-for-device
a shell 'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; done'
sleep 10

passo="pacchetto delle icone"
a shell pm path "$PKG_KORA" | grep -q "^package:" || { echo "manca $PKG_KORA"; false; }
echo "pacchetto $PKG_KORA presente: $(a shell pm path "$PKG_KORA" | tr -d '\r')"
a shell input keyevent KEYCODE_HOME; sleep 2

passo="schermate prima dell'installazione"
a exec-out screencap -p >"$SCH/10-home.png"
a shell input tap 597 772; sleep 3          # pulsante del cassetto nella barra delle app (schermo 1280x800)
a exec-out screencap -p >"$SCH/11-cassetto.png"
a shell input keyevent KEYCODE_HOME; sleep 1

passo="installazione degli APK di prova"
a install "$TMP/tabella.apk" | tail -n 1
a install "$TMP/senza.apk" | tail -n 1
sleep 5
a shell input tap 597 772; sleep 3
a exec-out screencap -p >"$SCH/12-cassetto-con-app-installate.png"
a shell input keyevent KEYCODE_HOME; sleep 1
a shell pm uninstall "$PKG_TABELLA" >/dev/null; a shell pm uninstall "$PKG_SENZA" >/dev/null

passo="rifiuti SELinux"
a shell logcat -d -b all | grep "avc:.*denied" | sed 's/.*avc: *denied *//; s/ pid=[0-9]*//; s/ ino=[0-9]*//; s/ dev="[^"]*"//; s/ app=[^ ]*//; s/comm="binder:[0-9A-Za-z_]*"/comm="binder"/' \
    | sort | uniq -c | sort -rn >"$SCH/rifiuti-selinux.txt" || true
echo "rifiuti SELinux (voci distinte): $(wc -l <"$SCH/rifiuti-selinux.txt")  -> $SCH/rifiuti-selinux.txt"
if [ -n "$ATTESO" ]; then
    nuovi=$(awk '{ $1=""; print }' "$SCH/rifiuti-selinux.txt" | sort -u | comm -23 - <(awk '{ $1=""; print }' "$ATTESO" | sort -u) || true)
    if [ -n "$nuovi" ]; then echo "RIFIUTI NUOVI rispetto a $ATTESO:"; echo "$nuovi"; passo="rifiuti SELinux nuovi"; false; fi
    echo "nessun rifiuto SELinux nuovo rispetto a $ATTESO"
fi
passo=fine
echo "PROVA ICONE KORA: SI (schermate in $SCH: da guardare per il giudizio sull'aspetto)"
