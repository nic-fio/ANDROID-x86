#!/usr/bin/env bash
# Collaudo generale (fase 6.5): lancia in sequenza, UNA ALLA VOLTA, tutte le prove automatiche dei capitoli 1-5
# sulla cartella di prodotti indicata, aspettando la fine vera di ognuna, e scrive un riepilogo con una riga per
# prova, la tabella gate -> prove e l'ultima riga "COLLAUDO: SI" oppure "COLLAUDO: NO (<prove fallite>)".
# Accanto c'e' l'elenco delle prove MANUALI (sul tablet, dell'utente): script/prove/collaudo-manuale.md, una
# voce per ogni gate dei capitoli 1-5 di PIANO.md. Da lanciare sul server come utente nicfio, senza sudo;
# si stacca in background (stesso stile di check-capitolo-1.sh e prepara-tablet.sh: lucchetto, --stato, --help).
#
# Come si aspetta la fine di una prova. Gli script del progetto sono di due tipi: alcuni restano in primo piano
# fino alla fine (la riga finale e' sull'uscita), altri si staccano in background e lasciano la riga finale nel
# loro registro (annunciato da "Registro: <file>") e una riga di stato in log/<nome>.stato (IN CORSO | FINITO OK |
# FALLITO: ...; FINITO OK = e' finito, non che sia passato). Un file di stato vecchio puo' restare IN CORSO o
# FINITO OK da prima: per questo, prima di lanciare uno script che si stacca, lo stato viene portato a IN ATTESA;
# poi si aspetta finche' non e' piu' IN ATTESA ne' IN CORSO. Se dopo il lancio resta IN ATTESA lo script non e'
# partito (NO); se resta IN CORSO ma il suo lucchetto e' libero da tre controlli di fila il processo e' morto (NO);
# c'e' comunque un tempo massimo per ogni prova. L'esito si legge SEMPRE dall'ultima riga (uscita o registro), mai
# dal solo stato.
#
# Prima di ogni prova: nessuna build in corso o in coda (lucchetti di log/ occupati), nessuna VM QEMU accesa,
# scheda ALSA Loopback libera; poi una pausa. Se una VM resta accesa dopo una prova il collaudo si ferma.
# Il catalogo delle prove e la tabella dei gate stanno in fondo a questo file (funzioni catalogo e tabella_gate).
set -Euo pipefail

LAVORO=${COLLAUDO_LAVORO:-/media/CHUWI-ANDROID}   # cambiabile solo per provare lo script con un catalogo finto (--catalogo)
LOG=${COLLAUDO_LOG:-$LAVORO/log}
NOME=collaudo
STATO=$LOG/$NOME.stato
LUCCHETTO=$LOG/$NOME.lock
CORRENTE=$LOG/$NOME.corrente
SELF=$(readlink -f "$0")
AQUI=$(dirname "$SELF")
# la copia del progetto con cui si lavora: quella in cui sta questo script se ha hal/ e PIANO.md, altrimenti
# la copia del server (lo script installato in /media/CHUWI-ANDROID/script/ non ha hal/ accanto)
RADICE=$(readlink -f "$AQUI/../..")
if [ -d "$RADICE/hal" ] && [ -f "$RADICE/PIANO.md" ]; then PROGETTO=$RADICE; else PROGETTO=$LAVORO/progetto; fi
PROGETTO=${COLLAUDO_PROGETTO:-$PROGETTO}
MANUALE=$PROGETTO/script/prove/collaudo-manuale.md
[ -f "$MANUALE" ] || MANUALE=$AQUI/collaudo-manuale.md
BERSAGLIO_RIF=sdk_phone64_x86_64-aosp_current-userdebug
BDF_INTEL=0000:00:02.0
SONDAGGIO=${COLLAUDO_SONDAGGIO:-15}   # secondi fra due letture dello stato (abbassabile solo per provare lo script)
AVVIO_MAX=${COLLAUDO_AVVIO_MAX:-120}      # secondi per vedere lo stato uscire da IN ATTESA dopo il lancio (abbassabile solo per provare lo script)
ATTESA_SERVER=7200                    # secondi massimi di attesa di build/VM altrui prima di ogni prova
ATTESA_VM=300                         # secondi massimi per la scomparsa della VM dopo una prova

usage() {
    cat <<'EOF'
uso: collaudo.sh <cartella dei prodotti> [opzioni]
     collaudo.sh <cartella dei prodotti> --a-secco
     collaudo.sh --stato
     collaudo.sh --manuale | --copertura | --tabella
     collaudo.sh <cartella dei prodotti> --catalogo FILE   (solo per provare lo script, vedere sotto)
     collaudo.sh --help

Collaudo generale: tutte le prove automatiche dei capitoli 1-5 in un'unica tornata, in sequenza, una alla
volta, sulla cartella dei prodotti data (<uscita>/target/product/<nome>, per esempio
aosp/out/target/product/chuwiandroid_x86_64). Si stacca in background e ritorna subito. Le prove usano la
copia del progetto in /media/CHUWI-ANDROID/progetto (o quella in cui sta lo script): inviarla prima con
script/invia-progetto.sh. Non lancia compilazioni: gli strumenti di prova che mancano (APK, root-canal,
modulo della webcam finta) si costruiscono prima con le opzioni --compila delle singole prove.

Come funziona (dettagli nell'intestazione dello script):
  - per ogni prova: controlla che non ci sia una build in corso o in coda (lucchetti di log/), che non ci
    sia nessuna VM QEMU accesa e che la scheda ALSA Loopback sia libera; lancia la prova; aspetta la fine VERA
    (uscita dello script in primo piano, oppure log/<nome>.stato dello script che si stacca, portato prima a
    IN ATTESA per non fidarsi di un file di stato vecchio); legge l'esito dall'ultima riga dell'uscita o del
    registro; poi una pausa (--pausa) e il controllo che la VM sia spenta. Se una VM resta accesa il
    collaudo si ferma (NO) senza spegnere nulla che non sia suo;
  - le immagini live (live.img e live-seriale.img) servono a diverse prove: si creano una volta sola, in
    lavoro/collaudo-<data>/, con live/crea-immagine-live.sh (oppure --live DIR);
  - le prove con hardware vero (RX 6800, banco Intel con la grafica del server) sono in una sezione a parte e
    partono solo con --hardware (vedere sotto);
  - cinque prove del browser (prova-microfono-browser, orologio-uscita-qemu, prova-pagina-microfono-qemu,
    prova-sequenza-rete-qemu, prova-pagina-fotocamera-qemu) girano su Firefox (il browser dell'immagine; permessi e
    autoplay dalle preferenze del profilo, firefox-comune.sh) e sono nel collaudo come le altre (dal binario A10);
  - le prove MANUALI (sul tablet, dell'utente) non partono: stanno in script/prove/collaudo-manuale.md, una
    voce per gate, e NON entrano nell'esito. Il riepilogo ricorda quante sono.

Opzioni:
  --a-secco           elenca prove e comandi (e controlla che gli script esistano e che ogni gate abbia almeno
                      una prova), senza lanciare nulla e senza scrivere nulla; ultima riga
                      "COLLAUDO A SECCO: SI" oppure "COLLAUDO A SECCO: NO (<motivi>)". La cartella dei prodotti
                      si puo' omettere
  --stato             stato dell'ultimo collaudo, prova in corso e ultime righe del registro
  --manuale           stampa l'elenco delle prove manuali (collaudo-manuale.md)
  --copertura         tabella gate -> prove e controllo di coerenza con PIANO.md ("COPERTURA: SI/NO (...)")
  --tabella           la stessa tabella in Markdown (e' quella incollata in testa a collaudo-manuale.md: dopo ogni
                      modifica del catalogo si rigenera con questa opzione)
  --solo a,b,...      solo queste prove (nomi come nell'elenco di --a-secco)
  --da <prova>        parte da questa prova (le precedenti dell'elenco non vengono eseguite)
  --salta a,b,...     non esegue queste prove
                      (con prodotti di consegna, cioe' con il file CONSEGNA nella cartella, prova-scatola-nera, prova-diagnostica e
                      prova-live-tablet non si eseguono da sole: NON APPLICABILE, il collaudo resta completo; con prodotti amici, file AMICI,
                      non si eseguono prova-scatola-nera, prova-diagnostica e prova-schermata-vuota; al posto della prima gira prova-scatola-nera-amici,
                      parti B,C,D,E,F senza il riquadro Segnalibro)
  --hardware          include la sezione hardware: banco Intel (grafica integrata del server passata a una VM)
                      e RX 6800; richiede --rx6800 <BDF> e le schede GIA' preparate con sudo
                      (script/prove/scheda-vera-prepara.sh <BDF>, poi una NUOVA sessione ssh); controllare che
                      Remotix non le usi. A fine collaudo l'utente ripristina con
                      "sudo bash script/prove/scheda-vera-prepara.sh <BDF> --ripristina"
  --rx6800 BDF        indirizzo PCI della RX 6800 (per esempio 0000:03:00.0)
  --bdf-intel BDF     indirizzo PCI della grafica Intel integrata (predefinito 0000:00:02.0)
  --live DIR          cartella con live.img e live-seriale.img gia' pronte, invece di crearle
  --riferimento NOME  bersaglio dell'emulatore di riferimento per "avvii-di-fila" (gate 1.0;
                      predefinito sdk_phone64_x86_64-aosp_current-userdebug)
  --pausa S           pausa fra una prova e la successiva, per Loopback e porte adb (predefinito 30)
  --catalogo FILE     usa un catalogo di prove finte al posto di quello vero (stesso formato, vedere la funzione
                      catalogo in questo script; le righe "@gate|numero|titolo|si/no" definiscono i gate finti): serve a provare collaudo.sh stesso, senza VM. Per non toccare
                      il server vero si usano insieme COLLAUDO_LOG=<cartella> e COLLAUDO_LAVORO=<cartella> (registri,
                      stato, lucchetto e cartella di lavoro vanno li'), COLLAUDO_SONDAGGIO=<secondi>, COLLAUDO_AVVIO_MAX=<secondi> e --pausa 0.
                      Con un catalogo finto la copertura controlla solo che ogni prova nomini gate esistenti
  -h, --help          questo aiuto

Registro: /media/CHUWI-ANDROID/log/collaudo-<AAAA-MM-GG-HHMMSS>.log, con l'uscita di ogni prova e RIEPILOGO.txt
nella cartella omonima. Stato (una riga): /media/CHUWI-ANDROID/log/collaudo.stato
  IN CORSO (n/N prova) | FINITO OK | FALLITO: <motivo>   (OK = il collaudo e' finito, non che sia passato:
  leggere l'ultima riga del registro)
Ultima riga del registro: "COLLAUDO: SI" (tutte le prove automatiche selezionate superate, nessuna esclusa)
oppure "COLLAUDO: NO (<prove fallite>)". Con --solo, --da o --salta il collaudo non e' completo e la riga e'
"COLLAUDO PARZIALE: SI (...)" / "COLLAUDO PARZIALE: NO (...)". Senza --hardware il riepilogo avverte che le
prove con hardware vero non sono state eseguite. Uscita 0 = SI, 1 = NO, 2 = uso errato.
Durata: molte ore (la prova piu' lunga, check-capitolo-1, da sola circa un'ora e mezza).
EOF
}

errore_uso() {
    echo "collaudo.sh: $1" >&2
    echo "provare: collaudo.sh --help" >&2
    exit 2
}

in_corso() { # $1 = file lucchetto (se non esiste nessuno lo tiene: non lo crea)
    [ -e "$1" ] || return 1
    ! ( exec 8>>"$1"; flock -n 8 ) 2>/dev/null
}

mostra_stato() {
    if [ -f "$STATO" ]; then echo "Stato: $(cat "$STATO")"; else echo "Stato: nessun collaudo registrato"; fi
    if [ -d "$LOG" ] && in_corso "$LUCCHETTO"; then echo "Processo: in esecuzione"; else echo "Processo: non in esecuzione"; fi
    [ ! -f "$CORRENTE" ] || echo "Prova in corso: $(cat "$CORRENTE")"
    local ultimo
    # shellcheck disable=SC2012
    ultimo=$(ls -1t "$LOG"/$NOME-*.log 2>/dev/null | head -n 1 || true)
    [ -z "$ultimo" ] || { echo "Registro: $ultimo"; tail -n 12 "$ultimo"; }
}

# ------------------------------------------------------------------ catalogo e tabella dei gate
# Una prova per riga, campi separati da | (nessun | dentro i campi):
#   nome | sezione (auto|hw|chromium: richiede Chromium a mano, mai nel collaudo salvo --solo; oggi nessuna prova la usa) | modo (fg = in primo piano, bg = si stacca) | stato | lucchetto (nomi senza estensione
#   in log/, "-" se non c'e') | tempo massimo in secondi | regex dell'ultima riga che vale SI | gate coperti |
#   descrizione | file richiesti (separati da virgola, "-" se nessuno) | comando
# Nel comando e nei file richiesti: @P@ progetto, @PRODOTTI@, @LIVE@ (live.img), @LIVES@ (live-seriale.img),
# @LAV@ cartella di lavoro del collaudo, @D@ cartella dei registri, @RIF@ bersaglio di riferimento,
# @BDF_RX@, @BDF_INTEL@. "@fn:nome" al posto del comando = funzione di questo script. Si divide per spazi: niente
# spazi nei percorsi.
catalogo() {
    cat <<'EOF'
# --- capitolo 1 (e regressione di 5.1: il kernel con le patch delle fotocamere supera ancora 1.2 e 1.3)
check-capitolo-1|auto|bg|check-capitolo-1|check-capitolo-1|10800|^CHECK CAPITOLO 1: SI|1.1,1.2,1.3,1.4,1.5,1.6,5.1|avvio, kernel, moduli, UEFI, grafica in QEMU, pacchetti, misure, Esc, codec|-|@P@/script/prove/check-capitolo-1.sh @PRODOTTI@
avvii-di-fila|auto|fg|-|-|3600|^AVVII DI FILA: SI|1.0|20 avvii di fila dell'emulatore di riferimento|-|@P@/script/prove/avvii-di-fila.sh @RIF@ 20
prova-kernel-qemu|auto|fg|-|-|1800|^KERNEL: SI|1.2,1.3|kernel nostro in QEMU: dischi, simpledrm, firmware|-|@P@/kernel/prova-kernel-qemu.sh
# --- capitolo 2
prova-menu|auto|fg|-|-|3600|^MENU: SI|2.1|menu di avvio: ogni voce porta il suo parametro|-|@P@/avvio/menu/prova-menu.sh --prodotti @PRODOTTI@ --cartella @LAV@/menu
prova-live|auto|fg|-|-|3600|^LIVE: SI|2.1|live da chiavetta virtuale, 8 GB (RAM) e 4 GB, chiavetta staccata|-|@P@/live/prove/prova-live.sh @LIVES@
disco-intatto-8gb|auto|fg|-|-|3600|^DISCO INTATTO: SI|2.1,2.6|impronta del disco interno uguale prima e dopo, 8 GB|-|@P@/script/prove/disco-intatto.sh --live @LIVES@ --memoria 8
disco-intatto-4gb|auto|fg|-|-|3600|^DISCO INTATTO: SI|2.1,2.6|impronta del disco interno uguale prima e dopo, 4 GB|-|@P@/script/prove/disco-intatto.sh --live @LIVES@ --memoria 4
prova-diagnosi|auto|fg|-|-|5400|^DIAGNOSI: SI|2.2|canale di diagnosi: avvio guasto, sano, senza parametro, rete USB tardiva|-|@P@/live/diagnosi/prova-diagnosi.sh
prova-live-tablet|auto|fg|-|-|3600|^LIVE DIAGNOSI: SI|2.2|live vera come sul tablet: registri al ricevitore e sulla chiavetta|-|@P@/live/diagnosi/prova/prova-live-tablet.sh @LIVE@
prova-scatola-nera|auto|fg|-|-|5400|^PROVA SCATOLA NERA: SI|2.2|scatola nera accesa e spenta, registri sulla chiavetta|-|@P@/script/prove/prova-scatola-nera.sh --prodotti @PRODOTTI@
prova-scatola-nera-amici|auto|fg|-|-|3600|^PROVA SCATOLA NERA: SI|2.2|scatola nera delle immagini amici (senza riquadro Segnalibro): spenta da riga di comando, filtro, potatura e limite della RAM, Wi-Fi|-|@P@/script/prove/prova-scatola-nera.sh --prodotti @PRODOTTI@ --solo B,C,D,E,F
prova-scrivi-chiavetta|auto|fg|-|-|900|^PROVA SCRIVI CHIAVETTA: SI|2.3|script che scrive la chiavetta: controlli di sicurezza e verifica|-|@P@/script/prove/prova-scrivi-chiavetta.sh
prova-schermo|auto|fg|-|-|7200|^SCHERMO: SI|2.5|densita', orientamento e tocco con schermi diversi in QEMU|-|@P@/hal/schermo/prova-schermo.sh --prodotti @PRODOTTI@ --cartella @LAV@/schermo
prova-live-schermo|auto|fg|-|-|3600|^LIVE SCHERMO: SI|2.1,2.5|ogni voce del menu live arriva alla home con lo schermo|-|@P@/live/prove/prova-live-schermo.sh @LIVES@
# --- capitolo 3
prova-wifi|auto|fg|-|-|3600|^WIFI: SI|3.1|Wi-Fi in QEMU (mac80211_hwsim): scansione, WPA2, WPA3, DHCP|-|@P@/hal/wifi/prova-wifi.sh --prodotti @PRODOTTI@ --cartella @LAV@/wifi
prova-wifi-senza-p2p|auto|fg|-|-|3600|^WIFI: SI|3.1|Wi-Fi come sul tablet Intel: radio simulate senza P2P-device (support_p2p_device=0)|-|@P@/hal/wifi/prova-wifi.sh --prodotti @PRODOTTI@ --cartella @LAV@/wifi-senza-p2p --senza-p2p-device
prova-analizza-fase|auto|fg|-|-|600|^PROVA ANALIZZA-FASE: SI|3.1|analisi dei "missed beacons" di raccogli-wifi su dati sintetici (nessuna VM)|-|@P@/script/prove/prova-analizza-fase.sh
prova-softdep|auto|fg|-|-|1800|^SOFTDEP: SI|3.1|dipendenze dei moduli del Wi-Fi|-|@P@/script/prove/prova-softdep.sh @PRODOTTI@
prova-bluetooth|auto|fg|-|-|3600|^BLUETOOTH: SI|3.2|Bluetooth con adattatore virtuale|@LAVORO@/lavoro/3-B/strumenti/root-canal,@LAVORO@/lavoro/3-B/strumenti/chuwi-bt-ponte-vhci,@LAVORO@/lavoro/3-B/strumenti/ProvaBluetooth.apk|@P@/hal/bluetooth/prova-bluetooth.sh --prodotti @PRODOTTI@
prova-audio|auto|fg|-|-|3600|^AUDIO: SI|3.3|altoparlanti con scheda HDA virtuale registrata su file|@LAVORO@/lavoro/3-C/strumenti/ProvaAudio.apk|@P@/hal/audio/prova-audio.sh --prodotti @PRODOTTI@
prova-microfono|auto|fg|-|-|3600|^MICROFONO: SI|3.3|microfono incorporato con tono noto|@LAVORO@/lavoro/3-C/strumenti/ProvaMicrofono.apk|@P@/script/prove/prova-microfono.sh --prodotti @PRODOTTI@
prova-microfono-voce|auto|fg|-|-|3600|^MICROFONO VOCE: SI|3.3|microfono con voce parlata (scheda Loopback), sorgenti MIC e VOICE_COMMUNICATION|@LAVORO@/lavoro/3-C/strumenti/ProvaMicrofono.apk|@P@/script/prove/prova-microfono-voce.sh --prodotti @PRODOTTI@
prova-audio-usb|auto|fg|-|-|3600|^AUDIO USB: SI|3.3|scheda audio USB collegata a caldo (modulo usb dell'HAL, UsbAlsaManager), suono sulla scheda USB|@LAVORO@/lavoro/3-C/strumenti/ProvaAudio.apk|@P@/hal/audio/prova-usb.sh --prodotti @PRODOTTI@
prova-jack-simulato|auto|fg|-|-|3600|^JACK SIMULATO: SI|3.3|cuffie col jack simulate con uinput (WiredAccessoryManager, policy)|-|@P@/hal/audio/prova-jack.sh @PRODOTTI@
prova-filtro-apertura|auto|fg|-|-|900|^FILTRO APERTURA: SI|3.3|filtro d'ingresso dell'HAL audio su WAV reali|-|@P@/script/prove/prova-filtro-apertura.sh
prova-sensori|auto|fg|-|-|3600|^SENSORI: SI|3.4|sensori IIO simulati: elenco, rotazione, matrici|-|@P@/hal/sensori/prova-sensori.sh --prodotti @PRODOTTI@
prova-alimentazione|auto|fg|-|-|3600|^ALIMENTAZIONE: SI|3.5|batteria, alimentatore e tasti in QEMU, anche senza batteria|-|@P@/hal/alimentazione/prova-alimentazione.sh --prodotti @PRODOTTI@
prova-retroilluminazione|auto|fg|-|-|1800|^RETROILLUMINAZIONE: SI|3.5|retroilluminazione finta su tutta la scala|-|@P@/grafica/prove/prova-retroilluminazione.sh --prodotti @PRODOTTI@
cicli-sospensione|auto|bg|cicli-sospensione|cicli-sospensione|10800|^CICLI SOSPENSIONE: SI|3.6|20 cicli sospensione/risveglio, riavvio e spegnimento dal menu|@LAVORO@/lavoro/3-C/strumenti/ProvaAudio.apk|@P@/script/prove/cicli-sospensione.sh 20 --disco @LIVES@
prova-host-sospensione|auto|fg|-|-|600|^PROVA HOST SOSPENSIONE: SI|3.6|servizio di sospensione su un finto sysfs|-|@P@/hal/sospensione/prova/prova-host.sh
prova-usb|auto|fg|-|-|3600|^USB: SI|3.7|chiavette, tastiera e mouse USB a caldo|-|@P@/hal/usb/prova-usb.sh --prodotti @PRODOTTI@
# --- capitolo 4
prova-browser|auto|fg|-|-|3600|^BROWSER: SI|4.1,4.2|Firefox e WebView di sistema: pacchetti, WebView attivo, pagina, app di prova|-|@P@/app/browser/prova-browser.sh --avvia @PRODOTTI@ --senza-esterna
prova-tastiera-schermo|auto|bg|prova-tastiera-schermo|prova-tastiera-schermo|3600|^TASTIERA SCHERMO: SI|4.1|tastiera a schermo nei campi di testo, quattro tipi di chassis|-|@P@/script/prove/prova-tastiera-schermo.sh @PRODOTTI@
giro-app|auto|bg|giro-app|giro-app|10800|^GIRO APP: SI|4.3,4.7|app di base, APK di prova, voci di Impostazioni, vicoli ciechi|-|@P@/script/prove/giro-app.sh @PRODOTTI@
prova-primo-avvio|auto|fg|-|-|5400|^PRIMO AVVIO: SI|4.4|maschera di primo avvio: tocco, mouse e tastiera, salta|-|@P@/app/primo-avvio/prova-primo-avvio.sh --prodotti @PRODOTTI@
prova-finestre|auto|bg|prova-finestre|prova-finestre|7200|^FINESTRE: SI|4.5|finestre automatiche con tastiera e mouse a caldo|-|@P@/script/prove/prova-finestre.sh @PRODOTTI@
prova-diagnostica|auto|fg|-|-|5400|^PROVA DIAGNOSTICA: SI|4.6|app Diagnostica: rapporto zip, partizione chuwi-rapporti FAT, niente serial ne' MAC|-|@P@/script/prove/prova-diagnostica.sh --immagine @LIVES@
prova-schermata-vuota|auto|bg|prova-schermata-vuota|prova-schermata-vuota|1800|^PROVA SCHERMATA VUOTA: SI|4.7|home senza icone di serie: overlay del launcher attivo, preferiti vuoti, Firefox browser predefinito|-|@P@/script/prove/prova-schermata-vuota.sh @PRODOTTI@
# --- capitolo 5
prova-libcamera|auto|bg|prova-libcamera|-|3600|^LIBCAMERA: SI|5.2|libcamera: cam elenca e salva fotogrammi dalla fotocamera virtuale vimc, anche nel dominio proprio|-|@P@/script/prove/prova-libcamera.sh --prodotti @PRODOTTI@
prova-fotocamera-hal|auto|bg|prova-fotocamera-hal|-|3600|^FOTOCAMERA HAL: SI|5.3|HAL fotocamera: una fotocamera di tipo libcamera con vimc, anteprima da cameraserver, tre aperture|-|@P@/script/prove/prova-fotocamera-hal.sh --prodotti @PRODOTTI@
prova-webcam|auto|bg|prova-webcam|-|3600|^WEBCAM: SI|5.4|webcam USB finta collegata e staccata a caldo, anteprima|-|@P@/script/prove/prova-webcam.sh --prodotti @PRODOTTI@
# --- prove del browser (Firefox, org.mozilla.firefox; adeguate a Firefox nel binario A10 punto 1: permessi e autoplay con
#     user.js nel profilo, vedere script/prove/firefox-comune.sh)
prova-pagina-microfono-qemu|auto|fg|-|-|5400|^PAGINA MICROFONO QEMU: SI|3.3|pagina del microfono nel browser, voce dalla scheda Loopback|-|@P@/script/prove/prova-pagina-microfono-qemu.sh --prodotti @PRODOTTI@
prova-microfono-browser|auto|fg|-|-|7200|^MICROFONO BROWSER: SI|3.3,4.1|microfono nel browser con elaborazione accesa e spenta|-|@P@/script/prove/prova-microfono-browser.sh --prodotti @PRODOTTI@
orologio-uscita-qemu|auto|bg|orologio-uscita-qemu|orologio-uscita-qemu|3600|^OROLOGIO USCITA: SI|3.3,4.1|orologio di Web Audio nel browser alla velocita' vera|-|@P@/script/prove/orologio-uscita-qemu.sh --prodotti @PRODOTTI@
prova-sequenza-rete-qemu|auto|fg|-|-|5400|^PROVA SEQUENZA RETE QEMU: SI|3.3,4.1|sequenza di rete con voce e audio (la stessa del tablet) in QEMU|-|@P@/script/prove/prova-sequenza-rete-qemu.sh --prodotti @PRODOTTI@
prova-pagina-fotocamera-qemu|auto|bg|prova-pagina-fotocamera-qemu|-|5400|^PAGINA FOTOCAMERA QEMU: SI|5.5|pagina di prova delle fotocamere in Firefox (webcam finta): anteprima, foto, registrazione, videochiamata locale|-|@P@/script/prove/prova-pagina-fotocamera-qemu.sh --prodotti @PRODOTTI@
# --- sezione hardware (solo con --hardware)
prova-banco-intel|hw|fg|-|-|3600|^BANCO INTEL: SI|2.4|grafica Intel vera del server passata a una VM: driver intel, nessun crash|@P@/script/prove/scheda-vera-avvia.sh|@P@/grafica/prove/prova-banco-intel.sh --immagine @LIVE@ --bdf @BDF_INTEL@
prova-scheda-vera|hw|fg|-|-|3600|^SCHEDA VERA: SI|1.5|RX 6800 in passthrough: driver radeon, nessun crash, fotogrammi, codec|@P@/script/prove/scheda-vera-avvia.sh,@P@/grafica/prove/prova-scheda-vera.sh|@fn:scheda_vera
EOF
}

# Gate dei capitoli 1-5 (devono coincidere con le fasi "### N.N" di PIANO.md): numero | titolo | parte manuale
# (si = c'e' una prova manuale vera, anche di sola revisione; no = il gate e' tutto automatico)
tabella_gate() {
    cat <<'EOF'
1.0|Blocco saltuario dell'emulatore|no
1.1|Device tree e banco di prova|si
1.2|Kernel|no
1.3|Moduli e firmware|no
1.4|Avvio UEFI|no
1.5|Grafica|si
1.6|Scrematura|si
2.1|Immagine live|no
2.2|Canale di diagnosi|si
2.3|Primo avvio sul Chuwi|si
2.4|Grafica sul Chuwi|si
2.5|Tocco e schermo|si
2.6|Disco intatto sul tablet|si
3.1|Wi-Fi|si
3.2|Bluetooth|si
3.3|Audio|si
3.4|Sensori e rotazione|si
3.5|Batteria, ricarica, luminosita', tasti|si
3.6|Sospensione e spegnimento|si
3.7|Collegamenti esterni|si
4.1|Browser (Firefox)|si
4.2|WebView di sistema|si
4.3|App di base|si
4.4|Maschera di primo avvio|si
4.5|Finestre automatiche|si
4.6|Altre app ad hoc|si
4.7|Aspetto e personalizzazione|si
5.1|Driver nel kernel|si
5.2|Acquisizione con libcamera|si
5.3|HAL fotocamera|si
5.4|Webcam USB|si
5.5|Uso reale|si
EOF
}

# ------------------------------------------------------------------ dati in memoria
P_ID=(); P_SEZ=(); P_MODO=(); P_STATO=(); P_LOCK=(); P_TO=(); P_RE=(); P_GATE=(); P_DESC=(); P_RICH=(); P_CMD=()
G_ID=(); G_TIT=(); G_MAN=()

carica_dati() {
    local riga id sez modo stato lock to re gate desc rich cmd num tit man
    while IFS= read -r riga; do
        case $riga in '' | '#'*) continue ;; esac
        # solo nei cataloghi finti: "@gate|numero|titolo|si/no" al posto della tabella dei gate vera
        case $riga in '@gate|'*) IFS='|' read -r _ num tit man <<<"$riga"; G_ID+=("$num"); G_TIT+=("$tit"); G_MAN+=("$man"); continue ;; esac
        IFS='|' read -r id sez modo stato lock to re gate desc rich cmd <<<"$riga"
        P_ID+=("$id"); P_SEZ+=("$sez"); P_MODO+=("$modo"); P_STATO+=("$stato"); P_LOCK+=("$lock"); P_TO+=("$to")
        P_RE+=("$re"); P_GATE+=("$gate"); P_DESC+=("$desc"); P_RICH+=("$rich"); P_CMD+=("$cmd")
    done < <(if [ -n "${COLLAUDO_CATALOGO:-}" ]; then cat "$COLLAUDO_CATALOGO"; else catalogo; fi)
    [ "${#G_ID[@]}" -eq 0 ] || return 0
    while IFS='|' read -r num tit man; do
        [ -n "$num" ] || continue
        G_ID+=("$num"); G_TIT+=("$tit"); G_MAN+=("$man")
    done < <(tabella_gate)
}

# ------------------------------------------------------------------ opzioni
ORIG=("$@")
A_SECCO=0; MOSTRA_STATO=0; MOSTRA_MANUALE=0; MOSTRA_COPERTURA=0; MOSTRA_TABELLA=0; INTERNO=0; HARDWARE=0
SOLO=""; DA=""; SALTA=""; BDF_RX=""; LIVE_DIR=""; PAUSA=30; STAMP=""; PRODOTTI=""
while [ $# -gt 0 ]; do
    case $1 in
        -h | --help) usage; exit 0 ;;
        --stato) MOSTRA_STATO=1; shift ;;
        --manuale) MOSTRA_MANUALE=1; shift ;;
        --copertura) MOSTRA_COPERTURA=1; shift ;;
        --tabella) MOSTRA_TABELLA=1; shift ;;
        --a-secco) A_SECCO=1; shift ;;
        --interno) INTERNO=1; shift ;;
        --stamp) [ $# -ge 2 ] || errore_uso "manca il valore di --stamp"; STAMP=$2; shift 2 ;;
        --solo) [ $# -ge 2 ] || errore_uso "manca il valore di --solo"; SOLO=$2; shift 2 ;;
        --da) [ $# -ge 2 ] || errore_uso "manca il valore di --da"; DA=$2; shift 2 ;;
        --salta) [ $# -ge 2 ] || errore_uso "manca il valore di --salta"; SALTA=$2; shift 2 ;;
        --hardware) HARDWARE=1; shift ;;
        --rx6800) [ $# -ge 2 ] || errore_uso "manca il valore di --rx6800"; BDF_RX=$2; shift 2 ;;
        --bdf-intel) [ $# -ge 2 ] || errore_uso "manca il valore di --bdf-intel"; BDF_INTEL=$2; shift 2 ;;
        --live) [ $# -ge 2 ] || errore_uso "manca il valore di --live"; LIVE_DIR=$2; shift 2 ;;
        --riferimento) [ $# -ge 2 ] || errore_uso "manca il valore di --riferimento"; BERSAGLIO_RIF=$2; shift 2 ;;
        --pausa) [ $# -ge 2 ] || errore_uso "manca il valore di --pausa"; PAUSA=$2; shift 2 ;;
        --catalogo) [ $# -ge 2 ] || errore_uso "manca il valore di --catalogo"; COLLAUDO_CATALOGO=$2; shift 2 ;;
        -*) errore_uso "opzione sconosciuta: $1" ;;
        *) [ -z "$PRODOTTI" ] || errore_uso "troppi parametri"; PRODOTTI=$1; shift ;;
    esac
done
[[ "$PAUSA" =~ ^[0-9]+$ ]] || errore_uso "--pausa non valido"
[ -z "${COLLAUDO_CATALOGO:-}" ] || [ -f "$COLLAUDO_CATALOGO" ] || errore_uso "catalogo non trovato: $COLLAUDO_CATALOGO"
[[ "$BDF_INTEL" =~ ^[0-9a-fA-F:.]+$ ]] || errore_uso "--bdf-intel non valido"
[ -z "$BDF_RX" ] || [[ "$BDF_RX" =~ ^[0-9a-fA-F:.]+$ ]] || errore_uso "--rx6800 non valido"
[[ "$BERSAGLIO_RIF" =~ ^[A-Za-z0-9_.-]+$ ]] || errore_uso "--riferimento non valido"

if [ "$MOSTRA_STATO" -eq 1 ]; then mostra_stato; exit 0; fi
carica_dati
[ "${#P_ID[@]}" -gt 0 ] || errore_uso "catalogo delle prove vuoto"

# ------------------------------------------------------------------ selezione
indice_di() { # nome -> indice nel catalogo (stampa niente se manca)
    local i
    for i in "${!P_ID[@]}"; do [ "${P_ID[$i]}" = "$1" ] && { echo "$i"; return 0; }; done
    return 1
}
elenca_nomi() { local i s=""; for i in "${!P_ID[@]}"; do s="$s ${P_ID[$i]}"; done; echo "$s"; }

SEL=()  # indici delle prove da eseguire, nell'ordine del catalogo
# Prodotti di CONSEGNA (CHUWI_CONSEGNA=true: prepara-tablet.sh --consegna scrive il file CONSEGNA nella cartella dei prodotti):
# scatola nera, app Diagnostica e partizione chuwi-log non ci sono, quindi queste prove fallirebbero per costruzione e non si
# eseguono ("NON APPLICABILE" nel riepilogo, senza rendere il collaudo parziale).
PROVE_NON_DI_CONSEGNA=" prova-scatola-nera prova-scatola-nera-amici prova-diagnostica prova-live-tablet "
# Prodotti AMICI (file AMICI nella cartella, scritto da prepara-tablet.sh --amici; F5 di R-F): non hanno l'app Diagnostica ne' il
# riquadro Segnalibro (la scatola nera c'e', invisibile): prova-diagnostica e prova-scatola-nera (che tocca il riquadro) non si applicano.
# prova-scatola-nera (con la parte A, riquadro Segnalibro) e prova-diagnostica non si applicano; al posto della prima gira
# prova-scatola-nera-amici (parti B,C,D,E,F, che non toccano il Segnalibro). prova-schermata-vuota usa adb, chiuso nelle amici.
PROVE_NON_AMICI=" prova-scatola-nera prova-diagnostica prova-schermata-vuota "
# Prove che girano solo con prodotti amici (altrove sono NON APPLICABILI)
PROVE_SOLO_AMICI=" prova-scatola-nera-amici "
NON_APPLICABILI=()
PARZIALE=0
seleziona() {
    local i n lista
    local -A solo=() salta=()
    if [ -n "$SOLO" ]; then
        PARZIALE=1
        IFS=',' read -ra lista <<<"$SOLO"
        for n in "${lista[@]}"; do
            indice_di "$n" >/dev/null || errore_uso "prova sconosciuta in --solo: $n (prove:$(elenca_nomi))"
            solo[$n]=1
        done
    fi
    if [ -n "$SALTA" ]; then
        PARZIALE=1
        IFS=',' read -ra lista <<<"$SALTA"
        for n in "${lista[@]}"; do
            indice_di "$n" >/dev/null || errore_uso "prova sconosciuta in --salta: $n (prove:$(elenca_nomi))"
            salta[$n]=1
        done
    fi
    local da_idx=0
    if [ -n "$DA" ]; then
        PARZIALE=1
        da_idx=$(indice_di "$DA") || errore_uso "prova sconosciuta in --da: $DA (prove:$(elenca_nomi))"
    fi
    for i in "${!P_ID[@]}"; do
        n=${P_ID[$i]}
        [ "$i" -ge "$da_idx" ] || continue
        if [ "${P_SEZ[$i]}" = hw ] && [ "$HARDWARE" -eq 0 ]; then
            [ -z "${solo[$n]:-}" ] || errore_uso "$n e' una prova con hardware vero: serve --hardware"
            continue
        fi
        if [ "${P_SEZ[$i]}" = chromium ] && [ -z "${solo[$n]:-}" ]; then continue; fi   # richiede Chromium a mano: solo con --solo
        if [ -n "$SOLO" ] && [ -z "${solo[$n]:-}" ]; then continue; fi
        [ -z "${salta[$n]:-}" ] || continue
        if [ -n "$PRODOTTI" ] && [ -f "$PRODOTTI/CONSEGNA" ] && [[ "$PROVE_NON_DI_CONSEGNA" == *" $n "* ]]; then
            NON_APPLICABILI+=("$n")
            continue
        fi
        if [ -n "$PRODOTTI" ] && [ -f "$PRODOTTI/AMICI" ] && [[ "$PROVE_NON_AMICI" == *" $n "* ]]; then
            NON_APPLICABILI+=("$n")
            continue
        fi
        if [ -n "$PRODOTTI" ] && [ ! -f "$PRODOTTI/AMICI" ] && [[ "$PROVE_SOLO_AMICI" == *" $n "* ]]; then
            NON_APPLICABILI+=("$n")
            continue
        fi
        SEL+=("$i")
    done
    [ "${#SEL[@]}" -gt 0 ] || errore_uso "nessuna prova selezionata"
}
seleziona
if [ "$HARDWARE" -eq 1 ] && [ -z "$BDF_RX" ] && [ "$A_SECCO" -eq 0 ]; then
    for i in "${SEL[@]}"; do
        [ "${P_ID[$i]}" != prova-scheda-vera ] || errore_uso "--hardware richiede --rx6800 <BDF> (o --salta prova-scheda-vera)"
    done
fi

# ------------------------------------------------------------------ percorsi e segnaposto
[ -z "$PRODOTTI" ] || [[ "$PRODOTTI" != *' '* ]] || errore_uso "niente spazi nei percorsi: $PRODOTTI"
if [ -n "$PRODOTTI" ]; then PRODOTTI=$(readlink -f "$PRODOTTI"); fi
PRODOTTI_MOSTRATI=${PRODOTTI:-<cartella dei prodotti>}
[ -z "$LIVE_DIR" ] || LIVE_DIR=$(readlink -f "$LIVE_DIR")
STAMP=${STAMP:-$(date +%F-%H%M%S)}
REG=$LOG/$NOME-$STAMP.log
D=$LOG/$NOME-$STAMP
LAV=$LAVORO/lavoro/$NOME-$STAMP
if [ -n "$LIVE_DIR" ]; then
    IMG_LIVE=$LIVE_DIR/live.img; IMG_LIVES=$LIVE_DIR/live-seriale.img
else
    IMG_LIVE=$LAV/live.img; IMG_LIVES=$LAV/live-seriale.img
fi

espandi() {
    local s=$1
    s=${s//@P@/$PROGETTO}
    s=${s//@LAVORO@/$LAVORO}
    s=${s//@PRODOTTI@/$PRODOTTI_MOSTRATI}
    s=${s//@LIVES@/$IMG_LIVES}
    s=${s//@LIVE@/$IMG_LIVE}
    s=${s//@LAV@/$LAV}
    s=${s//@D@/$D}
    s=${s//@RIF@/$BERSAGLIO_RIF}
    s=${s//@BDF_RX@/${BDF_RX:-<BDF della RX 6800>}}
    s=${s//@BDF_INTEL@/$BDF_INTEL}
    printf '%s' "$s"
}
usa_live() { case $1 in *@LIVE@* | *@LIVES@*) return 0 ;; *) return 1 ;; esac; }
primo_token() { local c; c=$(espandi "$1"); echo "${c%% *}"; }

# ------------------------------------------------------------------ copertura gate -> prove
# Controlla che: i gate della tabella siano quelli di PIANO.md (fasi "### N.N" dei capitoli 1-5); ogni gate abbia
# almeno una prova (automatica, anche con hardware, o manuale); ogni prova nomini solo gate esistenti; il file
# delle prove manuali abbia una voce per gate. Stampa la tabella gate -> prove. Esito in COPERTURA_ESITO.
COPERTURA_ESITO=""
copertura() {
    local i g n piano manuali v motivi=() auto_tot=0 man_si=0 con_hw=0
    local -A nel_piano=() nel_manuale=() prove_di=() hw_di=() gate_noto=()
    printf '%s\n' "=== TABELLA gate -> prove (auto = automatiche in questo collaudo, hw = con hardware vero, manuale = voce in $(basename "$MANUALE")) ==="
    for g in "${!G_ID[@]}"; do gate_noto[${G_ID[$g]}]=1; done
    for i in "${!P_ID[@]}"; do
        if [ "${P_SEZ[$i]}" = chromium ]; then   # non automatica: richiede Chromium a mano, fuori da tabella e conteggi
            [ -n "${P_GATE[$i]}" ] || motivi+=("la prova ${P_ID[$i]} non ha gate")
            continue
        fi
        auto_tot=$((auto_tot + 1))
        [ "${P_SEZ[$i]}" != hw ] || con_hw=$((con_hw + 1))
        [ -n "${P_GATE[$i]}" ] || motivi+=("la prova ${P_ID[$i]} non ha gate")
        IFS=',' read -ra v <<<"${P_GATE[$i]}"
        for n in "${v[@]}"; do
            [ -n "${gate_noto[$n]:-}" ] || { motivi+=("la prova ${P_ID[$i]} nomina il gate $n, che non esiste nella tabella"); continue; }
            if [ "${P_SEZ[$i]}" = hw ]; then hw_di[$n]="${hw_di[$n]:+${hw_di[$n]},}${P_ID[$i]}"; else prove_di[$n]="${prove_di[$n]:+${prove_di[$n]},}${P_ID[$i]}"; fi
        done
    done
    if [ -n "${COLLAUDO_CATALOGO:-}" ]; then
        echo "(catalogo finto: confronto con PIANO.md e con le prove manuali saltato)"
    elif [ -f "$PROGETTO/PIANO.md" ]; then
        piano=$(grep -E '^### [1-5]\.[0-9] ' "$PROGETTO/PIANO.md" | sed -E 's/^### ([1-5]\.[0-9]) .*/\1/' || true)
        for n in $piano; do nel_piano[$n]=1; done
        for n in "${!nel_piano[@]}"; do [ -n "${gate_noto[$n]:-}" ] || motivi+=("il gate $n di PIANO.md manca nella tabella"); done
        for n in "${!gate_noto[@]}"; do [ -n "${nel_piano[$n]:-}" ] || motivi+=("il gate $n della tabella non e' in PIANO.md"); done
    else
        echo "(PIANO.md non trovato in $PROGETTO: confronto con il piano saltato)"
    fi
    if [ -n "${COLLAUDO_CATALOGO:-}" ]; then
        :
    elif [ -f "$MANUALE" ]; then
        manuali=$(grep -E '^## Gate [1-5]\.[0-9] ' "$MANUALE" | sed -E 's/^## Gate ([1-5]\.[0-9]) .*/\1/' || true)
        for n in $manuali; do nel_manuale[$n]=1; done
        for n in "${!gate_noto[@]}"; do [ -n "${nel_manuale[$n]:-}" ] || motivi+=("manca la voce del gate $n in $(basename "$MANUALE")"); done
        for n in "${!nel_manuale[@]}"; do [ -n "${gate_noto[$n]:-}" ] || motivi+=("la voce $n di $(basename "$MANUALE") non e' un gate"); done
        if grep -q '^<!-- tabella:inizio' "$MANUALE"; then
            if [ "$(sed -n '/^<!-- tabella:inizio/,/^<!-- tabella:fine/p' "$MANUALE" | sed '1d;$d')" != "$(tabella_md)" ]; then
                motivi+=("la tabella in testa a $(basename "$MANUALE") non e' aggiornata (rigenerarla con collaudo.sh --tabella)")
            fi
        else
            motivi+=("manca la tabella gate -> prove in testa a $(basename "$MANUALE")")
        fi
    else
        motivi+=("manca il file delle prove manuali ($MANUALE)")
    fi
    printf '%-5s | %-44s | %-52s | %-18s | %s\n' gate titolo "auto" hw manuale
    for g in "${!G_ID[@]}"; do
        n=${G_ID[$g]}
        [ "${G_MAN[$g]}" != si ] || man_si=$((man_si + 1))
        printf '%-5s | %-44s | %-52s | %-18s | %s\n' "$n" "${G_TIT[$g]}" "${prove_di[$n]:--}" "${hw_di[$n]:--}" "$([ "${G_MAN[$g]}" = si ] && echo si || echo 'no (tutto automatico)')"
        if [ -z "${prove_di[$n]:-}" ] && [ -z "${hw_di[$n]:-}" ] && [ "${G_MAN[$g]}" != si ]; then motivi+=("il gate $n non ha nessuna prova"); fi
    done
    printf '%s\n' "Gate: ${#G_ID[@]}; voci manuali in $(basename "$MANUALE"): ${#nel_manuale[@]} (di cui $man_si con una prova manuale vera, le altre dichiarano che il gate e' tutto automatico); prove automatiche: $((auto_tot - con_hw)) + $con_hw con hardware vero."
    if [ "${#motivi[@]}" -eq 0 ]; then
        COPERTURA_ESITO="COPERTURA: SI (${#G_ID[@]} gate, ${#nel_manuale[@]} voci manuali, $auto_tot prove automatiche, ogni gate ha almeno una prova)"
    else
        COPERTURA_ESITO="COPERTURA: NO ($(IFS=';'; echo "${motivi[*]}"))"
    fi
    echo "$COPERTURA_ESITO"
    [ "${#motivi[@]}" -eq 0 ]
}

# la stessa tabella in Markdown, per la testa di collaudo-manuale.md (nessun controllo: quelli li fa copertura)
tabella_md() {
    local g n i
    local -A prove_di=() hw_di=()
    for i in "${!P_ID[@]}"; do
        [ "${P_SEZ[$i]}" != chromium ] || continue
        for n in ${P_GATE[$i]//,/ }; do
            if [ "${P_SEZ[$i]}" = hw ]; then hw_di[$n]="${hw_di[$n]:+${hw_di[$n]}, }\`${P_ID[$i]}\`"; else prove_di[$n]="${prove_di[$n]:+${prove_di[$n]}, }\`${P_ID[$i]}\`"; fi
        done
    done
    echo "| Gate | Titolo | Prove automatiche (server, QEMU) | Con hardware vero (--hardware) | Prova manuale |"
    echo "|---|---|---|---|---|"
    for g in "${!G_ID[@]}"; do
        n=${G_ID[$g]}
        echo "| $n | ${G_TIT[$g]} | ${prove_di[$n]:--} | ${hw_di[$n]:--} | $([ "${G_MAN[$g]}" = si ] && echo "si (voce Gate $n)" || echo 'no, tutto automatico') |"
    done
}

if [ "$MOSTRA_TABELLA" -eq 1 ]; then
    tabella_md
    exit 0
fi
if [ "$MOSTRA_MANUALE" -eq 1 ]; then
    [ -f "$MANUALE" ] || { echo "collaudo.sh: manca $MANUALE" >&2; exit 1; }
    cat "$MANUALE"
    exit 0
fi
if [ "$MOSTRA_COPERTURA" -eq 1 ]; then
    copertura && exit 0
    exit 1
fi

# ------------------------------------------------------------------ a secco
mostra_prova() { # indice posizione totale
    local i=$1 cmd
    cmd=$(espandi "${P_CMD[$i]}")
    printf '%2s/%-2s %-30s [%s, %s, tempo max %ss]  gate %s\n' "$2" "$3" "${P_ID[$i]}" "${P_SEZ[$i]}" \
        "$([ "${P_MODO[$i]}" = bg ] && echo "si stacca: stato ${P_STATO[$i]}.stato" || echo "in primo piano")" "${P_TO[$i]}" "${P_GATE[$i]}"
    printf '        %s\n        comando: %s\n' "${P_DESC[$i]}" "$cmd"
}
controlla_file() { # indice -> stampa i file mancanti, uno per riga
    local i=$1 f lista t
    case ${P_CMD[$i]} in
        @fn:*) ;;
        *) t=$(primo_token "${P_CMD[$i]}"); [ -f "$t" ] || echo "$t" ;;
    esac
    if [ "${P_RICH[$i]}" != - ]; then
        IFS=',' read -ra lista <<<"${P_RICH[$i]}"
        for f in "${lista[@]}"; do f=$(espandi "$f"); [ -e "$f" ] || echo "$f"; done
    fi
}
if [ "$A_SECCO" -eq 1 ]; then
    echo "=== COLLAUDO A SECCO: nessuna prova viene lanciata, nulla viene scritto ==="
    echo "prodotti: $PRODOTTI_MOSTRATI"
    echo "progetto: $PROGETTO"
    echo "registro: $REG   (cartella: $D)"
    echo "immagini live: $IMG_LIVE, $IMG_LIVES$([ -n "$LIVE_DIR" ] && echo ' (da --live)' || echo ' (create da crea-immagine-live.sh alla prima prova che le usa)')"
    echo "pausa fra le prove: ${PAUSA}s; prima di ogni prova: nessuna build in corso, nessuna VM accesa, Loopback libera"
    [ "$HARDWARE" -eq 1 ] && echo "sezione hardware: ATTIVA (--hardware; RX 6800 ${BDF_RX:-?}, Intel $BDF_INTEL)" || echo "sezione hardware: non attiva (--hardware): prova-banco-intel e prova-scheda-vera non partono"
    echo "prove che richiedono Chromium a mano (non automatiche, solo con --solo):$(for i in "${!P_ID[@]}"; do [ "${P_SEZ[$i]}" != chromium ] || printf ' %s' "${P_ID[$i]}"; done)"
    echo
    mancanti=0
    n_sel=${#SEL[@]}
    pos=0
    echo "=== PROVE AUTOMATICHE (nell'ordine di esecuzione) ==="
    for i in "${SEL[@]}"; do
        pos=$((pos + 1))
        mostra_prova "$i" "$pos" "$n_sel"
        while IFS= read -r f; do
            [ -n "$f" ] || continue
            echo "        ATTENZIONE: manca $f"
            mancanti=$((mancanti + 1))
        done < <(controlla_file "$i")
        if usa_live "${P_CMD[$i]}" && [ -n "$LIVE_DIR" ]; then
            for f in "$IMG_LIVE" "$IMG_LIVES"; do
                case ${P_CMD[$i]} in *@LIVE@* | *@LIVES@*) [ -f "$f" ] || { echo "        ATTENZIONE: manca $f (--live)"; mancanti=$((mancanti + 1)); } ;; esac
            done
        fi
    done
    echo
    if [ -n "$PRODOTTI" ]; then
        if [ -f "$PRODOTTI/super.img" ] && [ -f "$PRODOTTI/kernel" ]; then echo "prodotti: super.img e kernel presenti"; else echo "ATTENZIONE: $PRODOTTI non sembra una cartella di prodotti (mancano super.img o kernel)"; mancanti=$((mancanti + 1)); fi
    fi
    copertura
    cop=$?
    echo
    echo "=== PROVE MANUALI: $(grep -cE '^## Gate ' "$MANUALE" 2>/dev/null || echo 0) voci in $MANUALE (non entrano nell'esito; --manuale le stampa) ==="
    motivi=()
    [ "$mancanti" -eq 0 ] || motivi+=("$mancanti file mancanti")
    [ "$cop" -eq 0 ] || motivi+=("copertura dei gate")
    if [ "${#motivi[@]}" -eq 0 ]; then
        echo "COLLAUDO A SECCO: SI"
        exit 0
    fi
    echo "COLLAUDO A SECCO: NO ($(IFS=';'; echo "${motivi[*]}"))"
    exit 1
fi

# ------------------------------------------------------------------ controlli prima di partire
[ -n "$PRODOTTI" ] || errore_uso "manca la cartella dei prodotti"
if [ ! -f "$PRODOTTI/super.img" ] || [ ! -f "$PRODOTTI/kernel" ]; then errore_uso "$PRODOTTI non sembra una cartella di prodotti (mancano super.img o kernel)"; fi
USCITA=$(readlink -f "$PRODOTTI/../../..")
ADB=$USCITA/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$LAVORO/aosp/out/host/linux-x86/bin/adb
[ -x "$ADB" ] || ADB=$(command -v adb || true)
[ -n "$ADB" ] || errore_uso "adb non trovato"

# Dentro coda-build.sh CHUWI_CODA_BUILD e' il pid della coda (numerico e ancora vivo): il lucchetto build.lock e' del job
# stesso (build e prove nello stesso job, come per prepara-tablet.sh) e non si conta come "build altrui".
in_coda() {
    [[ "${CHUWI_CODA_BUILD:-}" =~ ^[0-9]+$ ]] && kill -0 "$CHUWI_CODA_BUILD" 2>/dev/null
}

# lucchetti di log/ occupati (build, coda, altre prove) e VM QEMU accese: stampa i motivi, uno per riga
server_occupato() {
    local l
    for l in "$LOG"/*.lock; do
        [ -e "$l" ] || continue
        [ "$l" != "$LUCCHETTO" ] || continue
        [ "$l" = "$LOG/build.lock" ] && in_coda && continue
        if in_corso "$l"; then echo "lucchetto occupato: $(basename "$l")"; fi
    done
    if pgrep -x qemu-system-x86_64 >/dev/null 2>&1; then echo "c'e' una VM QEMU accesa"; fi
}
remotix_acceso() { pgrep -af -i remotix | grep -v -e pgrep -e "$NOME" >/dev/null; }

if [ "$INTERNO" -eq 0 ]; then
    mkdir -p "$LOG"
    if in_corso "$LUCCHETTO"; then echo "collaudo.sh: un collaudo e' gia' in corso (--stato)" >&2; exit 1; fi
    occupato=$(server_occupato)
    if [ -n "$occupato" ]; then
        echo "collaudo.sh: il server non e' libero, nessuna prova parte:" >&2
        printf '  %s\n' "${occupato//$'\n'/$'\n  '}" >&2
        echo "(una build in corso o in coda, un'altra prova, una VM accesa: aspettare o fermarle, poi rilanciare)" >&2
        exit 1
    fi
    if [ "$HARDWARE" -eq 1 ] && remotix_acceso; then
        echo "collaudo.sh: c'e' qualcosa di Remotix acceso: non lo spengo, avvisare l'utente" >&2
        exit 1
    fi
    mancanti=0
    for i in "${SEL[@]}"; do
        while IFS= read -r f; do
            [ -n "$f" ] || continue
            # i file che mancano non fermano il collaudo: la prova interessata risulta NO con il motivo
            mancanti=$((mancanti + 1))
            echo "collaudo.sh: attenzione, manca $f (${P_ID[$i]} risultera' NO)" >&2
        done < <(controlla_file "$i")
    done
    if [ -n "$LIVE_DIR" ]; then
        for i in "${SEL[@]}"; do
            if usa_live "${P_CMD[$i]}"; then
                if [ ! -f "$IMG_LIVE" ] || [ ! -f "$IMG_LIVES" ]; then errore_uso "--live: servono live.img e live-seriale.img in $LIVE_DIR"; fi
                break
            fi
        done
    fi
    mkdir -p "$D"
    echo "IN CORSO" >"$STATO"
    rm -f "$CORRENTE"
    setsid nohup bash "$SELF" --interno --stamp "$STAMP" "${ORIG[@]}" >>"$REG" 2>&1 </dev/null 8>&- &
    echo "Collaudo avviato in background (pid $!): ${#SEL[@]} prove. Registro: $REG"
    echo "Controllo: $SELF --stato"
    exit 0
fi

# ------------------------------------------------------------------ lavoratore
exec 8>>"$LUCCHETTO"
flock -n 8 || { echo "un altro collaudo e' in corso"; exit 1; }
# ognuna delle prove usa le sue porte e i suoi predefiniti: niente variabili che li cambino
unset QEMU_SELINUX QEMU_CMDLINE QEMU_VGA QEMU_EXTRA QEMU_DISCO_TIPO QEMU_SVEGLIO QEMU_PORTA_ADB QEMU_MEM QEMU_SMP \
    QEMU_PIDFILE LIVE_PORTA_ADB LIVE_SCHERMO_PORTA LIVE_SCHERMO_CARTELLA
export ADB
# shellcheck source=loopback-comune.sh
# shellcheck disable=SC1091
[ ! -f "$AQUI/loopback-comune.sh" ] || source "$AQUI/loopback-comune.sh"
mkdir -p "$D" "$LAV"

FINALE=0
ABORT=""
inizio=$SECONDS
trap 'rc=$?; rm -f "$CORRENTE"; if [ "$FINALE" -eq 0 ]; then echo "FALLITO: interrotto (codice $rc)" >"$STATO"; echo "COLLAUDO: NO (interrotto, codice $rc)"; fi' EXIT
trap 'exit 143' TERM
trap 'exit 130' INT
trap 'exit 129' HUP

declare -A ESITO=() DETT=() REGF=() SECS=()
ULTIMA_LIVE=""
ultima_riga() { { grep -v '^[[:space:]]*$' "$1" 2>/dev/null || true; } | tail -n 1; }
registra() { # nome esito dettaglio registro secondi
    ESITO[$1]=$2; DETT[$1]=$3; REGF[$1]=$4; SECS[$1]=$5
    printf '[%s] %-30s %-3s  %s\n' "$(date +%T)" "$1" "$2" "$3"
}

# attende che build/VM altrui e altre prove finiscano; 0 = libero, 1 = non si e' liberato in ATTESA_SERVER secondi
attendi_server_libero() {
    local t0=$SECONDS occupato ultimo=-100
    while true; do
        occupato=$(server_occupato | paste -sd ',' -)
        [ -n "$occupato" ] || return 0
        [ $((SECONDS - t0)) -lt "$ATTESA_SERVER" ] || { ULTIMA_LIVE=$occupato; return 1; }
        if [ $((SECONDS - ultimo)) -ge 120 ]; then echo "server occupato ($occupato): aspetto (passati $((SECONDS - t0)) s)"; ultimo=$SECONDS; fi
        sleep 30
    done
}

# dopo ogni prova: adb scollegato dalle VM locali (non dal tablet), VM spenta, Loopback libera, pausa.
# 0 = tutto a posto, 1 = una VM e' rimasta accesa
dopo_prova() {
    local t0=$SECONDS s
    for s in $(timeout 20 "$ADB" devices 2>/dev/null | awk '/^127\.0\.0\.1:/ {print $1}'); do timeout 20 "$ADB" disconnect "$s" >/dev/null 2>&1 || true; done
    while pgrep -x qemu-system-x86_64 >/dev/null 2>&1; do
        if [ $((SECONDS - t0)) -ge "$ATTESA_VM" ]; then return 1; fi
        echo "   VM ancora accesa: aspetto 10 s ($(date +%T))"
        sleep 10
    done
    if declare -F loopback_attendi_libera >/dev/null; then
        loopback_attendi_libera 60 || echo "   ATTENZIONE: scheda Loopback occupata da $LOOPBACK_OCCUPATA_DA"
    fi
    sleep "$PAUSA"
    return 0
}

# immagini live: si creano alla prima prova che le usa (oppure --live)
LIVE_STATO=""   # vuoto = da creare, ok, no
prepara_live() {
    local t0=$SECONDS
    if [ -n "$LIVE_DIR" ]; then return 0; fi
    [ "$LIVE_STATO" != ok ] || return 0
    [ "$LIVE_STATO" != no ] || return 1
    echo "== creazione delle immagini live in $LAV ($(date +%T))"
    local crea=$PROGETTO/live/crea-immagine-live.sh
    if [ ! -f "$crea" ]; then LIVE_STATO=no; registra crea-immagini-live NO "manca $crea" - $((SECONDS - t0)); return 1; fi
    if timeout 1800 bash "$crea" "$PRODOTTI" "$IMG_LIVE" 8>&- >"$D/crea-live.out" 2>&1 \
        && timeout 1800 bash "$crea" "$PRODOTTI" "$IMG_LIVES" --console-seriale 8>&- >"$D/crea-live-seriale.out" 2>&1 \
        && [ -s "$IMG_LIVE" ] && [ -s "$IMG_LIVES" ]; then
        LIVE_STATO=ok
        (cd "$LAV" && sha256sum live.img live-seriale.img >SHA256-live.txt) || true
        registra crea-immagini-live SI "live.img e live-seriale.img create" "$D/crea-live.out" $((SECONDS - t0))
        return 0
    fi
    LIVE_STATO=no
    registra crea-immagini-live NO "$(ultima_riga "$D/crea-live.out" | cut -c1-110)" "$D/crea-live.out" $((SECONDS - t0))
    return 1
}

# RX 6800: avvio con la scheda in passthrough, controlli sulla VM accesa, spegnimento. Ultima riga: SCHEDA VERA: SI/NO
# shellcheck disable=SC2317  # chiamata per nome da esegui ("fn_" + il nome del catalogo)
fn_scheda_vera() {
    local av=$PROGETTO/script/prove/scheda-vera-avvia.sh pr=$PROGETTO/grafica/prove/prova-scheda-vera.sh esito
    echo "== avvio con la RX 6800 ($BDF_RX) in passthrough"
    "$av" "$BDF_RX" --prodotti "$PRODOTTI" 400 >"$D/prova-scheda-vera-avvio.out" 2>&1 || true
    tail -n 5 "$D/prova-scheda-vera-avvio.out"
    esito=$(ultima_riga "$D/prova-scheda-vera-avvio.out")
    if ! grep -q '^AVVIO: SI' <<<"$esito"; then
        "$av" --ferma || true
        echo "SCHEDA VERA: NO (avvio non riuscito: $esito; scheda preparata? sudo bash $PROGETTO/script/prove/scheda-vera-prepara.sh $BDF_RX, poi una NUOVA sessione ssh)"
        return 1
    fi
    "$pr" --atteso radeon >"$D/prova-scheda-vera-interna.out" 2>&1 || true
    tail -n 25 "$D/prova-scheda-vera-interna.out"
    esito=$(ultima_riga "$D/prova-scheda-vera-interna.out")
    "$av" --ferma || true
    case $esito in
        "SCHEDA VERA: "*) echo "$esito" ;;
        *) echo "SCHEDA VERA: NO (nessun esito dalla prova: $esito)" ;;
    esac
}

# attesa della fine di uno script che si stacca: 0 finito, 1 tempo scaduto, 2 mai partito, 3 morto
attendi_bg() { # file-stato lucchetto tempo-massimo
    local f=$1 lock=$2 to=$3 t0=$SECONDS morti=0 s
    while true; do
        s=$(head -n 1 "$f" 2>/dev/null || true)
        case $s in
            "IN ATTESA"*) [ $((SECONDS - t0)) -lt "$AVVIO_MAX" ] || return 2 ;;
            "IN CORSO"*) ;;
            *) return 0 ;;
        esac
        [ $((SECONDS - t0)) -lt "$to" ] || return 1
        if [ "$lock" != - ] && [ $((SECONDS - t0)) -ge 30 ]; then
            if in_corso "$LOG/$lock.lock"; then morti=0; else morti=$((morti + 1)); [ "$morti" -lt 3 ] || return 3; fi
        fi
        sleep "$SONDAGGIO"
    done
}

N_SEL=${#SEL[@]}
POS=0
esegui() { # indice
    local i=$1 id=${P_ID[$1]} modo=${P_MODO[$1]} stato=${P_STATO[$1]} lock=${P_LOCK[$1]} to=${P_TO[$1]} re=${P_RE[$1]}
    local lg=$D/$id.out t0=$SECONDS rc=0 cmd argv=() f lista det="" reg="" ultima="" esito=NO fine=0 sf
    POS=$((POS + 1))
    echo
    echo "== $POS/$N_SEL $id ($(date +%T)): ${P_DESC[$i]}"
    echo "IN CORSO ($POS/$N_SEL $id)" >"$STATO"
    echo "$POS/$N_SEL $id dalle $(date +%T)" >"$CORRENTE"
    if [ "${P_RICH[$i]}" != - ]; then
        IFS=',' read -ra lista <<<"${P_RICH[$i]}"
        for f in "${lista[@]}"; do
            f=$(espandi "$f")
            [ -e "$f" ] || { registra "$id" NO "manca $f (strumento di prova: vedere --compila della prova)" - $((SECONDS - t0)); return 0; }
        done
    fi
    cmd=$(espandi "${P_CMD[$i]}")
    if usa_live "${P_CMD[$i]}" && ! prepara_live; then
        registra "$id" NO "immagini live non disponibili" "$D/crea-live.out" $((SECONDS - t0))
        return 0
    fi
    if [ "${P_SEZ[$i]}" = hw ] && remotix_acceso; then
        registra "$id" NO "c'e' qualcosa di Remotix acceso: non lo spengo, avvisare l'utente" - 0
        return 0
    fi
    if ! attendi_server_libero; then
        ABORT="il server non si e' liberato prima di $id ($ULTIMA_LIVE)"
        return 0
    fi
    echo "comando: $cmd"
    : >"$lg"
    sf=$LOG/$stato.stato
    if [ "$modo" = bg ] && [ "$stato" != - ]; then
        # niente fiducia nello stato di una prova precedente: IN ATTESA, e poi lo cambia solo lo script che parte davvero
        echo "IN ATTESA" >"$sf"
        read -r -a argv <<<"$cmd"
        "${argv[@]}" >"$lg" 2>&1 </dev/null 8>&- || rc=$?
        reg=$(sed -n 's/.*[Rr]egistro: \(\/[^ ]*\).*/\1/p' "$lg" | head -n 1)
        if [ "$rc" -ne 0 ]; then
            det="non partita (codice $rc): $(ultima_riga "$lg" | cut -c1-100)"
        else
            attendi_bg "$sf" "$lock" "$to"
            case $? in
                0) fine=1 ;;
                1) det="tempo scaduto (${to}s): la prova e' ancora in corso"; ABORT="$id ancora in corso allo scadere del tempo" ;;
                2) det="non e' partita: lo stato e' rimasto IN ATTESA dopo ${AVVIO_MAX}s" ;;
                3) det="il processo e' morto con lo stato IN CORSO (lucchetto $lock libero)" ;;
            esac
        fi
        if [ "$fine" -eq 1 ]; then
            if [ -n "$reg" ] && [ -f "$reg" ]; then ultima=$(ultima_riga "$reg"); else ultima=$(ultima_riga "$lg"); det="registro non trovato nell'uscita del lancio"; fi
            if grep -qE -- "$re" <<<"$ultima"; then esito=SI; det=${ultima:-}; else esito=NO; det="${ultima:-(nessuna riga finale)} [stato: $(head -n 1 "$sf" 2>/dev/null | cut -c1-60)]"; fi
        else
            esito=NO
            [ -n "$det" ] || det="(nessun esito)"
        fi
    else
        case $cmd in
            @fn:*) "fn_${cmd#@fn:}" 8>&- >"$lg" 2>&1 </dev/null || rc=$? ;;
            *) read -r -a argv <<<"$cmd"; timeout -k 60 "$to" "${argv[@]}" >"$lg" 2>&1 </dev/null 8>&- || rc=$? ;;
        esac
        reg=$lg
        ultima=$(ultima_riga "$lg")
        if [ "$rc" -eq 124 ]; then
            esito=NO; det="tempo scaduto (${to}s): $(cut -c1-90 <<<"$ultima")"
        elif grep -qE -- "$re" <<<"$ultima"; then
            esito=SI; det=$ultima
        else
            esito=NO; det="${ultima:-(nessun output, codice $rc)}"
        fi
    fi
    registra "$id" "$esito" "$(cut -c1-120 <<<"$det")" "${reg:-$lg}" $((SECONDS - t0))
    [ -n "$ABORT" ] || dopo_prova || ABORT="una VM e' rimasta accesa dopo $id"
    return 0
}

echo "=== collaudo.sh: prodotti $PRODOTTI, inizio $(date '+%F %T') ==="
echo "Progetto: $PROGETTO; registri in $D; lavoro in $LAV"
echo "Prove selezionate: $N_SEL$([ "$PARZIALE" -eq 1 ] && echo ' (collaudo PARZIALE: --solo, --da o --salta)'); hardware: $([ "$HARDWARE" -eq 1 ] && echo attivo || echo 'non attivo')"
copertura | tail -n 1
for i in "${SEL[@]}"; do
    [ -z "$ABORT" ] || break
    esegui "$i"
done

# ------------------------------------------------------------------ riepilogo
durata=$((SECONDS - inizio))
FALLITE=(); NON_ESEGUITE=()
{
    echo
    echo "=== RIEPILOGO COLLAUDO: prova -> esito -> ultima riga -> registro (prodotti $PRODOTTI) ==="
    printf '%-30s | %-14s | %5s | %-60s | %s\n' prova esito sec "ultima riga" registro
    for i in "${!P_ID[@]}"; do
        id=${P_ID[$i]}
        if [ -n "${ESITO[$id]:-}" ]; then
            printf '%-30s | %-14s | %5s | %-60s | %s\n' "$id" "${ESITO[$id]}" "${SECS[$id]}" "$(cut -c1-60 <<<"${DETT[$id]}")" "${REGF[$id]}"
            if [ "${ESITO[$id]}" != SI ]; then FALLITE+=("$id"); echo "                               -> ${DETT[$id]}"; fi
        elif [ "${P_SEZ[$i]}" = hw ] && [ "$HARDWARE" -eq 0 ]; then
            printf '%-30s | %-14s | %5s | %-60s | %s\n' "$id" "NON ESEGUITA" - "sezione hardware: serve --hardware" -
        elif [[ " ${NON_APPLICABILI[*]:-} " == *" $id "* ]]; then
            printf '%-30s | %-14s | %5s | %-60s | %s\n' "$id" "NON APPLICABILE" - "non si applica a questa variante dei prodotti (consegna, amici o sviluppo)" -
        elif [ "${P_SEZ[$i]}" = chromium ]; then
            printf '%-30s | %-14s | %5s | %-60s | %s\n' "$id" "NON ESEGUITA" - "richiede Chromium installato a mano (non automatica)" -
        else
            printf '%-30s | %-14s | %5s | %-60s | %s\n' "$id" "NON ESEGUITA" - "$([ -n "$ABORT" ] && echo "collaudo interrotto" || echo "esclusa con --solo, --da o --salta")" -
            [ "${P_SEZ[$i]}" = hw ] || [ "${P_SEZ[$i]}" = chromium ] || NON_ESEGUITE+=("$id")
        fi
    done
    if [ -n "${ESITO[crea-immagini-live]:-}" ]; then
        printf '%-30s | %-14s | %5s | %-60s | %s\n' crea-immagini-live "${ESITO[crea-immagini-live]}" "${SECS[crea-immagini-live]}" \
            "$(cut -c1-60 <<<"${DETT[crea-immagini-live]}")" "${REGF[crea-immagini-live]}"
        if [ "${ESITO[crea-immagini-live]}" != SI ]; then FALLITE+=(crea-immagini-live); fi
    fi
    echo
    echo "=== GATE dei capitoli 1-5: esito delle prove automatiche (le manuali: collaudo-manuale.md) ==="
    printf '%-5s | %-40s | %-34s | %s\n' gate titolo "prove automatiche" manuale
    for g in "${!G_ID[@]}"; do
        n=${G_ID[$g]}; tot=0; si=0; no=0; non=0; nomi_no=""
        for i in "${!P_ID[@]}"; do
            case ",${P_GATE[$i]}," in *",$n,"*) ;; *) continue ;; esac
            tot=$((tot + 1))
            case ${ESITO[${P_ID[$i]}]:-} in
                SI) si=$((si + 1)) ;;
                "") non=$((non + 1)) ;;
                *) no=$((no + 1)); nomi_no="$nomi_no ${P_ID[$i]}" ;;
            esac
        done
        if [ "$tot" -eq 0 ]; then riga="nessuna (solo manuale)"
        elif [ "$no" -gt 0 ]; then riga="NO:${nomi_no} ($si/$tot SI)"
        elif [ "$non" -gt 0 ]; then riga="$si/$tot SI, $non non eseguite"
        else riga="tutte SI ($si/$tot)"; fi
        printf '%-5s | %-40s | %-34s | %s\n' "$n" "${G_TIT[$g]:0:40}" "${riga:0:60}" "$([ "${G_MAN[$g]}" = si ] && echo da fare || echo 'no')"
    done
    printf 'Tempo totale: %dh %02dm %02ds\n' $((durata / 3600)) $((durata % 3600 / 60)) $((durata % 60))
    echo "PROVE MANUALI: $(grep -cE '^## Gate ' "$MANUALE" 2>/dev/null || echo '?') voci in $MANUALE, NON comprese nell'esito."
    nomi_hw=""
    for i in "${!P_ID[@]}"; do [ "${P_SEZ[$i]}" != hw ] || nomi_hw="${nomi_hw:+$nomi_hw, }${P_ID[$i]}"; done
    if [ -z "$nomi_hw" ]; then
        :
    elif [ "$HARDWARE" -eq 0 ]; then
        echo "ATTENZIONE: prove con hardware vero NON eseguite ($nomi_hw): rilanciare con --hardware --rx6800 <BDF> dopo aver preparato le schede."
    else
        echo "Con le schede in passthrough: a fine collaudo, sudo bash $PROGETTO/script/prove/scheda-vera-prepara.sh <BDF> --ripristina"
    fi
} >"$D/RIEPILOGO.txt"
cat "$D/RIEPILOGO.txt"

FINALE=1
motivo=""
[ "${#FALLITE[@]}" -eq 0 ] || motivo=$(IFS=,; echo "${FALLITE[*]}")
if [ -n "$ABORT" ]; then motivo="interrotto: $ABORT${motivo:+; fallite: $motivo}"; fi
if [ "$PARZIALE" -eq 1 ]; then etichetta="COLLAUDO PARZIALE"; else etichetta="COLLAUDO"; fi
if [ -z "$motivo" ]; then
    echo "FINITO OK" >"$STATO"
    if [ "$PARZIALE" -eq 1 ]; then echo "$etichetta: SI ($N_SEL prove)"; else echo "$etichetta: SI"; fi
    exit 0
fi
echo "FINITO OK" >"$STATO"
[ -z "$ABORT" ] || echo "FALLITO: $ABORT" >"$STATO"
echo "$etichetta: NO ($motivo)"
exit 1
