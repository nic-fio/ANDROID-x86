# hal/wifi/ - binario 3-A (fase 3.1): Wi-Fi generico

Wi-Fi per qualunque scheda con driver nl80211 (Intel, Realtek, MediaTek, Atheros, Broadcom, ...): accensione
da Impostazioni, scansione, collegamento WPA2/WPA3, DHCP. La cartella viene copiata sul server in
`aosp/vendor/chuwiandroid/wifi/`; il device principale raccoglie da solo `frammento-prodotto.mk`,
`frammento-board.mk` e `sepolicy/`.

## Strada scelta

Nessun codice del fornitore e nessuna patch ad AOSP. Il kernel espone ogni scheda come interfaccia cfg80211/
nl80211, e Android la usa con i suoi pezzi standard:

| Pezzo | Da dove | Note |
|---|---|---|
| `android.hardware.wifi-service` | AOSP (`hardware/interfaces/wifi/aidl/default`) | HAL AIDL `IWifi`, versione "legacy"; crea le interfacce e le espone al framework |
| `libwifi-hal-desktop` | **nostra** (`libwifi_hal_generica.cpp`) | libreria "del fornitore" minima, vedi sotto |
| `wpa_supplicant`, `hostapd` | AOSP (gia' in `device/hal.mk`) | STA/AP su nl80211; `frammento-board.mk` aggiunge la regola init del supplicante |
| `wificond` | AOSP (system_ext, gia' nell'immagine) | scansione e nl80211 per il framework |
| modelli `wpa_supplicant.conf` | `etc/` | senza, il supplicante non crea la propria configurazione |
| `chuwi-wifi.rc` | nostra | cartelle dei dati, caricamento del modulo `ccm` |

### La libreria generica (`libwifi_hal_generica.cpp`, ~170 righe)

L'HAL di AOSP non si avvia con la libreria di ripiego (`libwifi-hal-fallback` risponde "non supportato" a tutto:
log `Can not initialize the vendor function pointer table`, `Wifi HAL start failed`, il Wi-Fi non si accende).
I fornitori portano una libreria a testa; la nostra e' una sola e non parla con il chip, perche' scansione,
collegamento e dati passano da wpa_supplicant e wificond: fa solo cio' che l'HAL pretende (aspettare che esista
un'interfaccia senza fili, elencarle, un ciclo degli eventi che si ferma a richiesta). Si aggancia con
`BOARD_WLAN_DEVICE := desktop`: e' il nome che `libwifi-hal` cerca (`libwifi-hal-desktop`), assente in AOSP.

### Nome dell'interfaccia

L'HAL usa la proprieta' `wifi.interface` (`wlan0`, in `chuwiandroid_x86_64.mk`). Il kernel chiama sempre
`wlanN` le interfacce nl80211 (i nomi "wlp..." li dara' solo udev, che qui non c'e') e la prima e' `wlan0`:
con piu' schede Android usa la prima. L'elenco delle interfacce per l'HAL (`/sys/class/net/*/phy80211`) non
dipende dal nome. Limite noto: se il driver di una scheda chiamasse la sua interfaccia con un nome diverso da
`wlan0` e fosse l'unica, servirebbe cambiare `wifi.interface`.

### Il modulo `ccm` (scoperta importante)

mac80211 alloca `ccm(aes)` per ogni chiave CCMP (WPA2), anche con i driver che cifrano in hardware
(iwlwifi del Chuwi compreso). Nel nostro kernel `CRYPTO_CCM` e' un **modulo** (`ccm.ko`) e il caricamento
automatico del kernel non funziona su Android: senza il modulo hostapd dava `key addition failed` e WPA2 non
parte. `chuwi-wifi.rc` lo carica a `early-boot`. Soluzione piu' pulita, da decidere con chi tocca il kernel:
`CONFIG_CRYPTO_CCM=y` in `kernel/android.config` (allora la riga dell'rc diventa inutile ma innocua).

## Prova

`hal/wifi/prova-wifi.sh` (sul server; ultima riga `WIFI: SI` / `WIFI: NO (motivo)`): avvia l'immagine intera in
QEMU, carica `mac80211_hwsim` con tre radio, mette su due radio due punti d'accesso veri (hostapd di Android:
WPA2 e WPA3-SAE) con DHCP (dnsmasq di Android) e, solo con i comandi di sistema (`cmd wifi ...`), controlla:
accensione, scansione, collegamento con password, IP, ping al punto d'accesso, spegnimento e riaccensione con
ricollegamento automatico, e che SELinux (enforcing) non rifiuti nulla che riguardi il Wi-Fi. `--help` per le
opzioni. Registri in `/media/CHUWI-ANDROID/log/prova-wifi-*.log`, dettagli in `lavoro/3-A/risultati/`.

## Non fatto / limiti

- Niente funzioni di chip dell'HAL (gscan, statistiche di collegamento, RTT, NAN, ...): l'HAL le dichiara
  "non supportate". Wi-Fi Aware (NAN) non c'e'.
- Il softap (hotspot) usa lo stesso HAL e hostapd; la prova in QEMU controlla solo la modalita' stazione.
- Il caricamento dei firmware (iwlwifi, ...) non e' compito di questa cartella: stanno in `/vendor/firmware`
  (componente `moduli`). Un chip con firmware mancante non produce nessuna interfaccia e il Wi-Fi non si accende
  (l'HAL aspetta 10 s e rinuncia).
- Non provato su hardware vero: la prova e' su radio simulate.
