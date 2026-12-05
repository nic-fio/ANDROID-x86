#!/system/bin/sh
# Lato "guest" della prova delle webcam (script/prove/prova-webcam.sh): crea e comanda un gadget USB UVC
# (configfs, funzione uvc) collegato al controller finto dummy_hcd. Da lanciare da root dentro la VM.
#   gadget.sh moduli      carica dummy_hcd e usb_f_uvc (il caricamento per richiesta del kernel e' spento)
#   gadget.sh crea        crea il gadget webcam0 con un formato MJPEG (640x480 e 1280x720, 30 fps e 15 fps)
#   gadget.sh collega     lo collega al controller (come infilare la webcam nella presa)
#   gadget.sh scollega    lo scollega (come staccarla)
#   gadget.sh stato       stampa il nome del controller e se e' collegato
#   gadget.sh rimuovi     scollega e smonta il gadget
G=/config/usb_gadget/webcam0
F=$G/functions/uvc.0

udc() { ls /sys/class/udc 2>/dev/null | head -n 1; }

case "$1" in
moduli)
    modprobe -d /vendor/lib/modules dummy_hcd || echo "dummy_hcd: modprobe fallito ($?)"
    modprobe -d /vendor/lib/modules usb_f_uvc || echo "usb_f_uvc: modprobe fallito ($?)"
    echo "udc: $(udc)"
    ;;
crea)
    mount | grep -q ' /config ' || mount -t configfs none /config
    [ -d $G ] && { echo "gadget gia' creato"; exit 0; }
    mkdir $G || exit 1
    echo 0x1d6b >$G/idVendor
    echo 0x0104 >$G/idProduct
    mkdir -p $G/strings/0x409
    echo "Webcam finta" >$G/strings/0x409/product
    echo "CHUWI-ANDROID prova" >$G/strings/0x409/manufacturer
    echo "0001" >$G/strings/0x409/serialnumber
    mkdir -p $G/configs/c.1/strings/0x409
    echo "UVC" >$G/configs/c.1/strings/0x409/configuration
    mkdir $F || exit 1
    # nessun controllo di fotocamera/elaborazione: il programma finto li stalla comunque
    echo 0 >$F/control/processing/default/bmControls
    echo 0 >$F/control/terminal/camera/default/bmControls
    mkdir -p $F/control/header/h
    ln -s $F/control/header/h $F/control/class/fs/h
    ln -s $F/control/header/h $F/control/class/ss/h
    for dim in "480p 640 480" "720p 1280 720"; do
        set -- $dim
        d=$F/streaming/mjpeg/m/$1
        mkdir -p $d
        echo $2 >$d/wWidth
        echo $3 >$d/wHeight
        echo $(($2 * $3 * 2)) >$d/dwMaxVideoFrameBufferSize
        printf '333333\n666666\n' >$d/dwFrameInterval
    done
    mkdir -p $F/streaming/header/h
    ln -s $F/streaming/mjpeg/m $F/streaming/header/h/m
    ln -s $F/streaming/header/h $F/streaming/class/fs/h
    ln -s $F/streaming/header/h $F/streaming/class/hs/h
    ln -s $F/streaming/header/h $F/streaming/class/ss/h
    echo 1024 >$F/streaming_maxpacket
    ln -s $F $G/configs/c.1/uvc.0
    echo "gadget creato"
    ;;
collega)
    u=$(udc)
    [ -n "$u" ] || { echo "nessun controller UDC (dummy_hcd non caricato?)"; exit 1; }
    echo "$u" >$G/UDC && echo "collegato a $u"
    ;;
scollega)
    printf '\n' >$G/UDC && echo "scollegato"
    ;;
stato)
    echo "udc=$(udc) collegato=$(cat $G/UDC 2>/dev/null)"
    ;;
rimuovi)
    printf '\n' >$G/UDC 2>/dev/null
    rm $G/configs/c.1/uvc.0 2>/dev/null
    rmdir $G/configs/c.1/strings/0x409 $G/configs/c.1 2>/dev/null
    for l in $F/control/class/fs/h $F/control/class/ss/h $F/streaming/class/fs/h $F/streaming/class/hs/h $F/streaming/class/ss/h $F/streaming/header/h/m; do rm $l 2>/dev/null; done
    rmdir $F/streaming/header/h $F/control/header/h $F/streaming/mjpeg/m/480p $F/streaming/mjpeg/m/720p $F/streaming/mjpeg/m $F 2>/dev/null
    rmdir $G/strings/0x409 $G 2>/dev/null
    echo "gadget rimosso"
    ;;
*)
    echo "uso: gadget.sh moduli|crea|collega|scollega|stato|rimuovi"
    exit 2
    ;;
esac
