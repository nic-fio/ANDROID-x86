# hal/wifi/ - binario 3-A (fase 3.1): Wi-Fi generico

Wi-Fi per qualunque scheda con driver nl80211 (Intel, Realtek, MediaTek, Atheros, Broadcom, ...): accensione
da Impostazioni, scansione, collegamento WPA2/WPA3, DHCP, Internet. La cartella viene copiata sul server in
`aosp/vendor/chuwiandroid/wifi/`; il device principale raccoglie da solo `frammento-prodotto.mk` e
`frammento-board.mk` e `sepolicy/`. SELinux (enforcing): per HAL, supplicante e hostapd bastano le regole di
AOSP (verificato con la prova); `sepolicy/chuwi_wifi.te` ha solo due regole per il caricamento dei moduli.

## Strada scelta

Nessun codice del fornitore e nessuna patch ad AOSP. Il kernel espone ogni scheda come interfaccia cfg80211/
nl80211, e Android la usa con i suoi pezzi standard:

| Pezzo | Da dove | Note |
|---|---|---|
| `android.hardware.wifi-service` | AOSP (`hardware/interfaces/wifi/aidl/default`) | HAL AIDL `IWifi`, versione "legacy"; crea le interfacce e le espone al framework |
| `libwifi-hal-desktop` | **nostra** (`libwifi_hal_generica.cpp`) | libreria "del fornitore" minima, vedi sotto |
| `wpa_supplicant`, `hostapd` | AOSP (gia' in `device/hal.mk`) | STA/AP su nl80211; `frammento-board.mk` aggiunge la regola init del supplicante |
| netlink nl80211 | framework (`Nl80211Native`, nel system_server) | in questa versione di Android non c'e' piu' wificond per la scansione |
| modelli `wpa_supplicant.conf` | `etc/` | senza, il supplicante non crea la propria configurazione |
| `regulatory.db` (+ `.p7s`) | AOSP (`external/wireless-regdb`) | canali ammessi per paese, in `/vendor/firmware` |
| `chuwi-wifi.rc` | nostra | cartelle dei dati, caricamento di `cfg80211` e `ccm` |

### La libreria generica (`libwifi_hal_generica.cpp`, ~170 righe)

L'HAL di AOSP non si avvia con la libreria di ripiego (`libwifi-hal-fallback` risponde "non supportato" a tutto:
log `Can not initialize the vendor function pointer table`, `Wifi HAL start failed`, il Wi-Fi non si accende).
I fornitori portano una libreria a testa; la nostra e' una sola e non parla con il chip, perche' scansione,
collegamento e dati passano da wpa_supplicant e dal framework: fa solo cio' che l'HAL pretende (aspettare, fino a
10 s, che esista un'interfaccia senza fili; elencarle da `/sys/class/net/*/phy80211`; un ciclo degli eventi che
si ferma a richiesta). Si aggancia con `BOARD_WLAN_DEVICE := desktop` (`frammento-board.mk`): e' il nome che
`libwifi-hal` cerca (`libwifi-hal-desktop`), assente in AOSP. Per wpa_supplicant e hostapd quel valore equivale al
predefinito.

### Nome dell'interfaccia

L'HAL usa la proprieta' `wifi.interface` (`wlan0`, in `chuwiandroid_x86_64.mk`). Il kernel chiama sempre
`wlanN` le interfacce nl80211 (i nomi "wlp..." li darebbe solo udev, che qui non c'e') e la prima e' `wlan0`:
con piu' schede Android usa la prima. L'elenco delle interfacce per l'HAL non dipende dal nome. Limite noto: se un
driver chiamasse la sua unica interfaccia con un nome diverso da `wlan0`, servirebbe cambiare `wifi.interface`.

### Moduli del kernel caricati all'avvio (due scoperte)

`chuwi-wifi.rc` carica `cfg80211` e `ccm` in `post-fs-data`, prima dello zygote:
- **`cfg80211`**: il framework apre la famiglia netlink `nl80211` una volta sola, alla partenza del
  system_server; se manca (nessuna scheda ancora comparsa: chiavetta Wi-Fi inserita dopo, driver lento) il Wi-Fi
  resta "non inizializzato" e non si accende piu' fino al riavvio (`Nl80211Proxy: Failed to send CTRL_CMD_GETFAMILY`).
  Con i driver Wi-Fi il modulo arriva da solo per dipendenza, ma non basta per il caso senza scheda all'avvio.
- **`ccm`**: mac80211 alloca `ccm(aes)` per ogni chiave CCMP (WPA2), anche con i driver che cifrano in hardware
  (iwlwifi del Chuwi compreso). Nel nostro kernel `CRYPTO_CCM` e' un modulo e il caricamento automatico del kernel
  non funziona su Android: senza, `key addition failed` e WPA2 non parte.
Soluzione piu' pulita, da decidere con chi tocca il kernel: `CONFIG_CRYPTO_CCM=y` (e `CONFIG_CFG80211=y`) in
`kernel/android.config`; allora la riga dell'rc diventa inutile ma innocua.

### Moduli che i driver chiedono con `request_module` (softdep)

Il kernel di Android non puo' lanciare modprobe (`CONFIG_STATIC_USERMODEHELPER_PATH` vuoto), quindi ogni
`request_module` dei driver fallisce. Trovati nel kernel 7.3 (`kernel/prepara-per-aosp.sh` scrive per ciascuno
una riga `softdep` nel `.modinfo` dei moduli; depmod la porta in `modules.softdep`, libmodprobe la legge e la applica
quando ueventd carica il driver per alias):
- `iwlwifi` -> `post: iwlmvm iwldvm iwlmld` (modo operativo; senza, niente `wlan0`);
- `brcmfmac` -> `post: brcmfmac_wcc brcmfmac_cyw brcmfmac_bca` (modulo del fornitore del firmware);
- `mac80211` -> `pre: ccm` (come sopra: la riga dell'rc diventa ridondante).
Non coperti: `mt76` (`airoha-npu`/`airoha-eth`: solo SoC Airoha), `ipw2200` (moduli `libipw_crypt_*`: solo `wext`, che
Android non usa), protocolli Bluetooth (`bt-proto-N`: rfcomm, bnep, hidp; lo stack Bluetooth di Android non li usa).
Prova: `script/prove/prova-softdep.sh <prodotti>` (`SOFTDEP: SI/NO`).

### Ethernet e Wi-Fi

Come su ogni Android, se c'e' un cavo Ethernet attivo il sistema usa quello e non chiede il Wi-Fi
(`CMD_START_CONNECT but no requests`): il Wi-Fi si collega quando il cavo manca o su richiesta esplicita
dell'utente quando manca la rete migliore. La prova (sotto) ne tiene conto.

## Prova

`hal/wifi/prova-wifi.sh` (sul server; ultima riga `WIFI: SI` / `WIFI: NO (motivo)`): avvia l'immagine intera in
QEMU, carica `mac80211_hwsim` con tre radio, mette su due radio due punti d'accesso veri (hostapd di Android:
WPA2 e WPA3-SAE) con DHCP (dnsmasq di Android), toglie dalla vista di Android l'Ethernet di servizio della macchina
virtuale (che fa anche da uscita NAT verso Internet) e, solo con i comandi di sistema (`cmd wifi ...`), controlla:
HAL registrato, moduli `cfg80211`/`ccm`, accensione, scansione, collegamento con password WPA2 e WPA3 con IP e
contratto DHCP visto dal punto d'accesso (il DHCP e' passato dalla radio), Internet attraverso il Wi-Fi
(informativo), spegnimento e riaccensione con nuovo collegamento, e che SELinux (enforcing) non rifiuti nulla che
riguardi il Wi-Fi. `--help` per le opzioni (`--carica-ccm` e' solo per diagnosi su immagini vecchie). Registri in
`/media/CHUWI-ANDROID/log/prova-wifi-*.log`, dettagli in `lavoro/3-A/risultati/`.

## Non fatto / limiti

- Niente funzioni di chip dell'HAL (gscan, statistiche di collegamento, RTT, NAN, ...): l'HAL le dichiara
  "non supportate"; il framework le tollera (`Failed to get chip capabilities from legacy HAL: NOT_SUPPORTED` nel
  registro e' normale). Wi-Fi Aware non c'e'.
- Il softap (hotspot) usa lo stesso HAL e hostapd; la prova in QEMU controlla solo la modalita' stazione.
- Il caricamento dei firmware (iwlwifi, ...) non e' compito di questa cartella: stanno in `/vendor/firmware`
  (componente `moduli`). Un chip con firmware mancante non produce nessuna interfaccia e il Wi-Fi non si accende
  (l'HAL aspetta 10 s e rinuncia).
- `regulatory.db` e' copiato qui in `/vendor/firmware`: se il componente `moduli` lo aggiungesse a sua volta, una
  delle due copie va tolta (stessa destinazione).
- Non provato su hardware vero: la prova e' su radio simulate.
