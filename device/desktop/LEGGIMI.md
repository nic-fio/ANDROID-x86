# Finestre automatiche (device/desktop, binario 4-E, fase 4.5)

Una sola immagine, nessuna voce al menu di avvio. Lo schermo interno e' dichiarato adatto alle finestre (desktop windowing di AOSP 17: WMShell, SystemUI, taskbar di Launcher3QuickStep, gia' nell'immagine). Android parte a tutto schermo (da tablet) e passa da solo a finestre quando trova le condizioni, poi torna a tutto schermo quando spariscono. Base tecnica: `analisi/f-desktop.md` (verificata di nuovo sui sorgenti il 2026-12-05: stesse chiavi, stessi file).

## Cosa c'e'
- `overlay/` + `Android.bp` (`chuwi_overlay_desktop`): overlay statico (RRO, vendor) sul pacchetto `android` con `config_isDesktopModeSupported=true` e `config_canInternalDisplayHostDesktops=true`. Sono i valori che rendono idoneo lo schermo interno (`DesktopStateImpl`/`DesktopModeHelper`); con `aosp_current` i flag aconfig che servono sono gia' accesi in sola lettura (nessun cambio di release config).
- `frammento-prodotto.mk`: installa l'overlay, `chuwi-finestre.rc` e la feature `android.software.freeform_window_management` (`/vendor/etc/permissions/`, copiata da `frameworks/native/data/etc/`). Senza la feature il Shell non puo' creare le scrivanie (provato: SystemUI in crash in loop con "Can't create root task for unsupported windowingMode=5").
- `chuwi-finestre.rc` (system_ext, dominio `init`): parametro di avvio `androidboot.chuwi.finestre=sempre` (init lo esporta come `ro.boot.chuwi.finestre`) -> `persist.wm.debug.force_desktop_first_on_default_display_for_testing=true` in `on load_persist_props_action` (dopo il caricamento di `/data`, prima dello zygote); senza il parametro la stessa proprieta' viene riportata a `false` a ogni avvio, cosi' una forzatura salvata non resta. Sta in system_ext e non in vendor perche' le `persist.wm.debug.*` sono `system_restricted_prop` (vendor_init non puo' scriverle). Nessuna regola SELinux propria serve qui: init scrive la proprieta', SystemUI la legge gia' (`appdomain`).
- `patch-aosp/desktop/0001-wmshell-finestre-mouse-modo-tablet.patch` (un solo file, `DesktopDisplayModeController.kt` del Shell; `applica-patch.sh --componente desktop`): vedi sotto.
- `device/tastiera/` (convertibili): vedi sotto e `device/tastiera/LEGGIMI.md`.
- Prova: `script/prove/prova-finestre.sh` (strumento uinput in `script/prove/finestre/`).

## Criteri del passaggio (DesktopDisplayModeController)
Display interno a FINESTRE se (dopo il controllo di idoneita'): c'e' uno schermo esterno idoneo; oppure una tastiera fisica completa (non virtuale, abilitata) E un touchpad o un mouse (non virtuale, abilitato); oppure `androidboot.chuwi.finestre=sempre`. Altrimenti TUTTO SCHERMO. Ricalcolato a ogni dispositivo di ingresso aggiunto/cambiato/rimosso, all'aggiunta/rimozione di schermi, al cambio utente.
Modifiche nostre (patch):
1. **Mouse**: di serie contava solo `SOURCE_TOUCHPAD`; ora anche `SOURCE_MOUSE` (non virtuale). Un tablet USB tipo `usb-tablet` di QEMU non e' un mouse per Android (`ROTARY_ENCODER`) e non fa scattare nulla; il touchscreen neppure.
2. **Modo tablet** (convertibili, `SW_TABLET_MODE`): il controller si registra come listener (`InputManager.registerOnTabletModeChangedListener`, SystemUI ha il permesso `TABLET_MODE`); con la tastiera rivoltata i dispositivi di ingresso INTERNI (`!isExternal()`) non contano. Tastiera/mouse USB o Bluetooth continuano a contare.
3. **Niente rimbalzo**: il ritorno da finestre a tutto schermo aspetta 1,5 s (un solo Runnable in sospeso, annullato se le condizioni delle finestre tornano). Una tastiera/mouse Bluetooth che si riconnette manda "rimosso" e "aggiunto" a pochi decimi di secondo e non provoca nessun passaggio. Il passaggio a finestre e' immediato.
4. **Registro**: una riga `ChuwiFinestre: display#0 -> finestre|tutto-schermo (tastiera=.. puntatore=.. schermo-esterno=.. modo-tablet=.. forzato=..)` per ogni vero passaggio (`adb logcat -s ChuwiFinestre:I`). Stato corrente: `adb shell dumpsys activity service SystemUIService dump WMShell` (sezione `DesktopDisplayModeController`, riga `Display#0 isDesktopFirst=`).

## Convertibili 2-in-1 (SW_TABLET_MODE)
Verificato nei sorgenti: Android da solo non fa nulla con `SW_TABLET_MODE` (lo legge `InputManagerService`, che lo passa ai listener; l'unico consumatore e' `KeyboardUI`; `InputReader` non disabilita nulla). Quindi:
- `device/tastiera` (servizio `chuwi-tastiera-scelta`, ora residente sulle macchine non-tablet per chassis): segue l'interruttore (qualunque dispositivo evdev con `SW_TABLET_MODE`, nessun nome fisso). Acceso: stacca la porta serio della tastiera interna i8042 (la tastiera sparisce per Android: tastiera a schermo, e le finestre automatiche la vedono assente). Spento: la riattacca.
- Il Shell (patch) ignora comunque le tastiere/touchpad/mouse interni in modo tablet, anche se non sono sulla i8042.

## Decisioni dell'utente (2026-12-06)
Le cinque scelte lasciate da confermare dalla prima consegna di 4-E sono confermate cosi' come sono:
1. attesa di 1,5 s prima di tornare da finestre a tutto schermo;
2. nessun valore "mai" per le finestre (esiste solo `androidboot.chuwi.finestre=sempre`);
3. in modo tablet la tastiera interna i8042 viene staccata del tutto (`device/tastiera`);
4. nessun stato `DeviceState` da portatile (vedi "Limiti noti");
5. il servizio della tastiera resta residente sulle macchine non-tablet (portatili) per seguire `SW_TABLET_MODE`.
Resta aperta solo la prova sul Chuwi con tastiera e mouse Bluetooth (sezione "Da provare sul tablet").

## Limiti noti
- "Dispositivo a forma di portatile" (stato `DeviceState` laptop con cerniera/lid, ramo `enable_desktop_first_laptop_state_bugfix` del controller): NON attivato. Richiederebbe di dichiarare gli stati del dispositivo (`device_state_configuration.xml`, lid switch), che cambiano anche rotazione e display su tutte le macchine; sui portatili veri il segnale tastiera+touchpad c'e' comunque. Da riprendere se un portatile reale non scatta.
- Tastiera interna non i8042 (I2C-HID, USB interna) in modo tablet: le finestre la ignorano, ma il servizio non la stacca, quindi la tastiera a schermo non compare.
- Le finestre gia' aperte quando si passa a tutto schermo seguono il comportamento AOSP (restano nella scrivania; nuove aperture a tutto schermo). Se un'app a tutto schermo e' gia' in primo piano quando compaiono tastiera e mouse, le NUOVE aperture restano a tutto schermo finche' non si torna alla home (regola AOSP `desktop-first-but-fullscreen-visible`).
- Densita' unica (160 dpi in QEMU): sui 600 dp di lato minimo il desktop non e' ammesso (SAC): il pannello del Chuwi a 1200x1920 va provato per densita' e dimensioni.
- La RAM del tablet e' poca: `isLowRam` esclude il desktop (da verificare sul tablet).

## Da provare sul tablet (con tastiera e mouse Bluetooth)
1. Avvio senza periferiche: tutto schermo; poi accoppiare tastiera e mouse Bluetooth: passaggio a finestre (una volta sola, senza sfarfallii); app aperte in finestra, spostamento e ridimensionamento con il mouse; Chromium in finestra.
2. Spegnere tastiera e mouse: ritorno a tutto schermo dopo circa 1,5 s; riaccenderli in meno di 1,5 s: nessun passaggio.
3. Una tastiera Bluetooth da sola (senza mouse/touchpad): resta a tutto schermo; un mouse da solo: resta a tutto schermo.
4. Touchscreen con la tastiera: il tocco continua a funzionare in finestra (trascinamento dalla barra del titolo).
5. Con `androidboot.chuwi.finestre=sempre` sulla riga di comando: finestre subito.
6. Su un convertibile vero (chassis 31 con `SW_TABLET_MODE`): rivoltare la tastiera e controllare tastiera a schermo, tutto schermo, rotazione; poi tornare a portatile.
7. Il Chuwi (chassis 30/32) non e' toccato dal seguire l'interruttore: verificare che la tastiera a schermo e i tasti del volume funzionino come prima (`prova-tastiera-schermo.sh`).
