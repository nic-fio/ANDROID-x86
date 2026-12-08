#!/usr/bin/env bash
# Prova sull'host (R-D5a/R-D5b, nessuna VM, qualche secondo): classificazione del verso delle fotocamere USB
# (hal/webcam/verso-usb/include/chuwi/verso_usb.h) e decisione delle funzioni (hal/fotocamera/camere_funzioni.cpp, con --stampa)
# su alberi sysfs FINTI, uno per caso, costruiti in una cartella temporanea. Ultima riga: VERSO USB: SI | VERSO USB: NO (motivo).
# Nessuna dipendenza da AOSP: solo g++ e python3.
set -Eeuo pipefail
AQUI=$(dirname "$(readlink -f "$0")")
PROGETTO=$(cd "$AQUI/../.." && pwd)
LAV=${PROVA_VERSO_USB_DIR:-$(mktemp -d)}
INC=$PROGETTO/hal/webcam/verso-usb/include
usage() { echo "uso: prova-verso-usb.sh   (aiuto: --help) - prova sull'host, alberi sysfs finti; ultima riga VERSO USB: SI/NO"; }
case "${1:-}" in -h | --help) usage; exit 0 ;; esac
mkdir -p "$LAV"
fine() { echo "VERSO USB: $1"; [ "$1" = SI ] || exit 1; }
g++ -std=c++17 -Wall -Wextra -Werror -I"$INC" "$PROGETTO/hal/webcam/verso-usb/prova/verso_usb_cli.cc" -o "$LAV/cli" \
    || fine "NO (compilazione di verso_usb_cli fallita)"
g++ -std=c++17 -Wall -Wextra -Werror -I"$INC" "$PROGETTO/hal/fotocamera/camere_funzioni.cpp" -o "$LAV/funzioni" -pthread \
    || fine "NO (compilazione di camere_funzioni fallita)"

# Costruisce un albero finto. Descrizione dei dispositivi su stdin, una riga per camera USB:
#   usb|removable|panel|interfaccia|nome_v4l2|video(N)   (campi vuoti ammessi; "-" = assente)
# e righe "acpi|NOME|stato" per i sensori ACPI.
COSTRUTTORE='import os, sys
r = sys.argv[1]
def w(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w").write(t + "\n")
os.makedirs(r + "/bus/usb/devices", exist_ok=True)
os.makedirs(r + "/class/video4linux", exist_ok=True)
os.makedirs(r + "/bus/acpi/devices", exist_ok=True)
w(r + "/devices/pci0000:00/usb3/idVendor", "1d6b")          # root hub
os.symlink("../../../devices/pci0000:00/usb3", r + "/bus/usb/devices/usb3")
for riga in sys.stdin.read().splitlines():
    if not riga.strip():
        continue
    c = riga.split("|")
    if c[0] == "acpi":
        d = r + "/devices/LNXSYSTM:00/" + c[1]
        w(d + "/status", c[2])
        os.symlink("../../../devices/LNXSYSTM:00/" + c[1], r + "/bus/acpi/devices/" + c[1])
        continue
    usb, rem, panel, interf, nome, video = c[:6]
    d = r + "/devices/pci0000:00/usb3/" + usb
    w(d + "/idVendor", "1bcf"); w(d + "/idProduct", "2d27"); w(d + "/product", "Camera di prova")
    if rem != "-": w(d + "/removable", rem)
    if panel != "-": w(d + "/physical_location/panel", panel)
    i = d + "/" + usb + ":1.0"
    w(i + "/bInterfaceClass", "0e")
    if interf != "-": w(i + "/interface", interf)
    os.symlink("../../../devices/pci0000:00/usb3/" + usb, r + "/bus/usb/devices/" + usb)
    if video != "-":
        v = i + "/video4linux/" + video
        w(v + "/name", nome)
        os.symlink("../..", v + "/device")
        os.symlink("../../devices/pci0000:00/usb3/" + usb + "/" + usb + ":1.0/video4linux/" + video, r + "/class/video4linux/" + video)
'
costruisci() {
    python3 -I -c "$COSTRUTTORE" "$1"
}

PROBLEMI=0
caso() { # nome, descrizione-albero (stdin), attesi: righe "nodo videoN: verso" e "funzioni: frontale=X posteriore=Y"
    local nome=$1; shift
    local r=$LAV/$nome
    rm -rf "$r"; mkdir -p "$r"
    costruisci "$r"
    "$LAV/cli" "$r" >"$r.verso" 2>&1
    "$LAV/funzioni" --sys "$r" --stampa >"$r.funzioni" 2>/dev/null
    for atteso in "$@"; do
        case $atteso in
            funzioni:*) grep -q "^frontale=${atteso#funzioni:}" "$r.funzioni" || { echo "NO $nome: atteso $atteso, trovato: $(cat "$r.funzioni")"; PROBLEMI=$((PROBLEMI + 1)); } ;;
            *) grep -q "^nodo ${atteso%%=*}: ${atteso#*=} " "$r.verso" || { echo "NO $nome: atteso $atteso, trovato: $(tr '\n' ';' <"$r.verso")"; PROBLEMI=$((PROBLEMI + 1)); } ;;
        esac
    done
    echo "ok  $nome: $(tr '\n' ' ' <"$r.verso") | $(cat "$r.funzioni")"
}

# 1. Hi10 Max (ipotesi): due camere fisse, una con "Front Cam" nel nome V4L2, l'altra senza indizi -> davanti + dietro
caso hi10max-fisse-nome <<'EOS' video0=posteriore video2=frontale "funzioni:1 posteriore=1 fonte=usb:1f1p0e,mipi:0"
3-8|fixed|-|-|HY USB2.0 2MIC: HY 8M 8058 Came|video0
3-9|fixed|-|-|HY QSXGA 8908 Camera: Front Cam|video2
EOS
# 2. due camere con panel esplicito (anche invertito rispetto al nome)
caso panel-esplicito <<'EOS' video0=frontale video2=posteriore "funzioni:1 posteriore=1 fonte=usb:1f1p0e,mipi:0"
3-8|fixed|front|-|Camera A|video0
3-9|fixed|back|-|Camera B Front|video2
EOS
# 3. webcam esterna (removable): resta esterna, nessuna funzione
caso esterna <<'EOS' video0=esterna "funzioni:0 posteriore=0 fonte=usb:0f0p1e,mipi:0"
3-5.4|removable|front|-|Webcam Front|video0
EOS
# 4. removable unknown (hub esterno comune) e removable assente: esterne anche con "Front" nel nome
caso unknown <<'EOS' video0=esterna video2=esterna "funzioni:0 posteriore=0 fonte=usb:0f0p2e,mipi:0"
3-5.1|unknown|-|-|Webcam Front|video0
3-5.2|-|-|-|Webcam|video2
EOS
# 5. una sola camera fissa senza indizi: frontale
caso unica-fissa <<'EOS' video0=frontale "funzioni:1 posteriore=0 fonte=usb:1f0p0e,mipi:0"
3-4|fixed|-|-|USB Camera|video0
EOS
# 6. due camere fisse senza nessun indizio: nessuna rifinitura, entrambe frontali (ripiego deciso)
caso fisse-senza-indizi <<'EOS' video0=frontale video2=frontale "funzioni:1 posteriore=0 fonte=usb:2f0p0e,mipi:0"
3-8|fixed|-|-|Cam uno|video0
3-9|fixed|-|-|Cam due|video2
EOS
# 7. nome "Rear"/"Back"; panel "top" e "unknown" non danno indizio; nome con front e rear insieme: nessun indizio
caso nomi <<'EOS' video0=posteriore video2=frontale "funzioni:1 posteriore=1 fonte=usb:1f1p0e,mipi:0"
3-8|fixed|top|Rear Cam|Camera|video0
3-9|fixed|unknown|-|Camera|video2
EOS
caso nome-ambiguo <<'EOS' video0=frontale "funzioni:1 posteriore=0 fonte=usb:1f0p0e,mipi:0"
3-8|fixed|-|-|Front and Rear Camera|video0
EOS
# 8. camere fisse + una esterna insieme (tablet con webcam attaccata): l'esterna non conta
caso fisse-piu-esterna <<'EOS' video0=posteriore video2=frontale video4=esterna "funzioni:1 posteriore=1 fonte=usb:1f1p1e,mipi:0"
3-8|fixed|-|-|Camera Rear|video0
3-9|fixed|-|-|Camera Front|video2
3-5.4|removable|-|-|Webcam|video4
EOS
# 9. Hi10 X1: due sensori MIPI presenti (status 15) + INT3472 (PMIC) e un sensore con _STA 0: davanti + dietro
caso x1-mipi <<'EOS' "funzioni:1 posteriore=1 fonte=usb:0f0p0e,mipi:2"
acpi|GCTI5035:00|15
acpi|GCTI8034:00|15
acpi|INT3472:00|15
acpi|INT3471:00|0
EOS
# 10. un solo sensore MIPI: solo frontale; sensori con _STA 0 (Hi10 Max): niente
caso un-mipi <<'EOS' "funzioni:1 posteriore=0 fonte=usb:0f0p0e,mipi:1"
acpi|OVTI5675:00|15
EOS
caso mipi-assenti <<'EOS' "funzioni:0 posteriore=0 fonte=usb:0f0p0e,mipi:0"
acpi|INT3471:00|0
acpi|INT3474:00|0
EOS
# 11. nessuna camera
caso niente <<'EOS' "funzioni:0 posteriore=0 fonte=usb:0f0p0e,mipi:0"
EOS
# 12. camera fissa USB + MIPI (due sensori): le due fonti si sommano
caso usb-e-mipi <<'EOS' video0=frontale "funzioni:1 posteriore=1 fonte=usb:1f0p0e,mipi:2"
3-9|fixed|front|-|Camera|video0
acpi|OVTI5675:00|3
acpi|OVTI8856:00|3
EOS
[ "$PROBLEMI" = 0 ] || fine "NO ($PROBLEMI casi sbagliati)"
fine SI
