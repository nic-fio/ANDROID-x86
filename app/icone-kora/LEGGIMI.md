# app/icone-kora: icone Kora per il launcher (binario 4-H1)

Decisione dell'utente del 2026-11-27: il set di icone predefinito è il tema **Kora** di bikass
(`https://github.com/bikass/kora`, GPL-3, SVG), lo stesso del progetto YASDE. Il launcher resta Launcher3
standard di AOSP. Ripreso da YASDE il metodo (commit del tema fissato, testo della licenza incluso) e la tabella
«pacchetto Android → icona Kora».

## Come funziona

1. `scarica-kora.sh` (sul server, dopo `sincronizza.sh`, da `aosp/vendor/chuwiandroid/icone-kora/`) scarica Kora al
   commit fissato in `scaricati/kora`, legge le due tabelle, converte in PNG 256x256 le icone nominate
   (`converti-svg.py`, librsvg di sistema via ctypes: nessun pacchetto in più) e scrive in `prebuilt/` il pacchetto
   `org.chuwiandroid.iconekora` (modulo `ChuwiIconeKora`: solo risorse, niente codice né attività, niente icona nel
   cassetto). Ogni pacchetto della tabella ha un alias `kora_pkg_<pacchetto in minuscolo, . → _>` che punta al PNG
   dell'icona; gli SVG originali stanno negli asset (`assets/sorgenti/`).
2. `frammento-prodotto.mk` mette `ChuwiIconeKora` nell'immagine (se `prebuilt/` manca: avviso, e le icone restano
   quelle originali).
3. `patch-aosp/launcher/0001-launcher3-icone-kora.patch` (una sola classe di Launcher3, `LauncherIconProviderImpl`):
   prima di caricare l'icona di un pacchetto cerca nel pacchetto Kora il suo alias; se c'è, quella è l'icona.
   La ricerca avviene a ogni caricamento, per nome di pacchetto: vale quindi uguale per le app di sistema e per quelle
   installate dopo. La versione del pacchetto Kora entra nello stato delle icone in cache (tema aggiornato → icone
   rifatte).

Tabelle: `icone-kora.txt` è la copia identica (md5 `ce730acacf4a15ba852938970d37efe4`) di
`/media/YASDE/lavoro/tutto/data/icone-kora.txt` (le 16 copie in `YASDE/lavoro/*/data/` sono identiche; 104 app,
quasi tutte di terzi); `icone-sistema.txt` ha le app di questa immagine che quella non ha (Impostazioni, Files,
Chromium, Diagnostica). **App senza voce in nessuna tabella: icona originale dell'app** (un'icona generica uguale per
tutte toglie informazione e può far scambiare un'app per un'altra; è anche la regola di YASDE).
Per aggiungere un'app: una riga nella tabella, rilanciare `scarica-kora.sh`, ricompilare.

## Alternative valutate (sorgenti in `packages/apps/Launcher3`)

- **Classe o risorsa di configurazione per un IconProvider/icon pack**: non esiste. `IconProvider` legge solo
  `calendar_component_name` e `clock_component_name` (`frameworks/libs/systemui/iconloaderlib/.../IconProvider.java`);
  `LauncherIconProvider` viene da Dagger (`quickstep/src/.../dagger/Modules.kt:156`, lega `LauncherIconProviderImpl`), nessun
  nome di classe da configurare.
- **`grayscale_icon_map` / icone a tema** (`LauncherIconProvider.java:93-122`, flag `USE_LOCAL_ICON_OVERRIDES`): cambia solo lo
  strato monocromatico di un'icona adattiva quando l'utente accende le icone a tema; non tocca l'icona a colori. Scartata.
- **`IconProcessorPlugin`** (`src_plugins/.../IconProcessorPlugin.java`, usato da `LauncherIconProviderImpl.kt`): è un plugin
  in un APK a parte, ma `PluginActionManager.kt:230` non carica plugin non privilegiati nelle build non debuggable e
  `PluginManagerWrapperImpl.java` non dichiara plugin privilegiati: nelle build `user` non girerebbe. Richiede in più codice
  Java nostro in un APK con permesso di firma. Scartata.
- **RRO (overlay) sulle risorse delle singole app**: per le app di sistema funzionerebbe (nomi delle risorse noti), ma serve
  un overlay per app con le risorse della stessa app, e per le app installate dopo non si può: i nomi delle loro risorse non
  si conoscono in anticipo (e il caso principale della tabella sono app di terzi). Scartata.
- **Patch a Launcher3 (scelta)**: una sola classe, circa 40 righe, in `patch-aosp/launcher` come le altre; i dati (icone e
  tabelle) restano fuori da Launcher3, nel pacchetto Kora.

## Limiti

- Il PNG di Kora non è un'icona adattiva: la patch lo avvolge in una `AdaptiveIconDrawable` (primo piano rimpicciolito a 72/108,
  fondo bianco: con fondo trasparente Launcher3 lo disegna nero; vedi `PROBLEMI.md` APP-28). Le icone a tema monocromatiche non si applicano alle icone Kora.
- Le icone di altri punti dell'interfaccia che non passano da Launcher3 (per esempio Recenti di SystemUI, notifiche, Impostazioni
  → App) restano quelle originali delle app.
- Nome di risorsa: pacchetti che differiscono solo per maiuscole, o per `.` contro `_` nello stesso punto, darebbero lo stesso alias
  (lo script lo rifiuta).

## Versione e licenza

Kora commit `ff8ee3ce96b7a7a27fb9db8a2c872840bb05a96e` (2026-11-19), fissato in `scarica-kora.sh` e in `versioni`. Licenza
GPL-3 (versione 3; il repository non dichiara «o successiva»): testo completo in `LICENZE.txt`, collegato al modulo
`license` di `Android.bp` come per Chromium e VLC, quindi nell'avviso delle licenze dell'immagine (`NOTICE.xml.gz`).
Autore: bikass, come dichiarato dal repository.

## Prova

`script/prove/prova-icone-kora.sh <prodotti> <cartella schermate> [--atteso <rifiuti SELinux di base>]` → `PROVA ICONE KORA: SI/NO`.
