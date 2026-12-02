# SPECIFICO DEL CHUWI Hi10 X1 (dichiarato e isolato: l'unico file di tocco legato a un modello).
#
# Touchscreen interno del tablet (USB 1234:abcd, "NYM TCA9537-B32", multitocco standard HID, su una
# porta USB fissa) davanti a un pannello DSI verticale di natura, che il servizio chuwi-schermo-scelta
# ruota di 90 gradi per avere la home in orizzontale (SurfaceFlinger: installOrientation).
#
# device.internal: Android considera "esterno" ogni dispositivo su bus USB; un touchscreen esterno
# viene associato allo schermo ESTERNO e solo se questo non esiste ripiega sull'interno. Con un
# monitor collegato il tocco del tablet finirebbe quindi sul monitor.
device.internal = 1

# touch.orientation: le coordinate del tocco sono quelle del pannello (verticale); il framework NON
# applica da solo la rotazione di installazione dello schermo al tocco (la applica solo a quella
# logica, di Gestione finestre). Provato in QEMU (prova-schermo.sh) con un touchscreen montato come il
# pannello: il tocco e' allineato quando touch.orientation e' uguale all'orientamento dello schermo
# (ORIENTATION_90 con ro.surface_flinger.primary_display_orientation=ORIENTATION_90, 270 con 270).
# ATTENZIONE: il valore deve restare uguale a quello scelto da chuwi-schermo-scelta (predefinito 90).
# Se sul Chuwi il kernel dichiara un orientamento diverso o si forza androidboot.chuwi.rotazione,
# va cambiato anche qui (vedere hal/schermo/LEGGIMI.md, sezione "Il tocco").
touch.orientation = ORIENTATION_90
