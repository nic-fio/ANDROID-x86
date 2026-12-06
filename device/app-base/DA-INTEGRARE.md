# Da integrare (binario 4-C, App di base)

Modifiche che servono ma stanno FUORI dai file del binario 4-C: non sono state fatte (salvo la riga di prova
indicata sotto). Le decide chi integra.

## 1. Elenco dei pacchetti (`device/pacchetti/elenco-approvato.txt`): decisione dell'utente
Il gate 4.3 chiede che l'elenco delle app coincida ancora con quello approvato nella 1.6. Il controllo
(`script/prove/controllo-pacchetti.sh`, eseguito da `giro-app.sh`) trova nell'immagine di partenza
(tablet-21) **4 voci installate e non nell'elenco**, tutte portate da altri binari, nessuna da 4-C:

| Voce | Che cos'e' | Da dove viene |
|---|---|---|
| `apk:ScatolaNeraSegnalibro` | riquadro Segnalibro della scatola nera (`/system_ext/priv-app`) | `app/scatola-nera/` |
| `apk:chuwi_overlay_scatola_nera_qs` | overlay di SystemUI per il riquadro nelle impostazioni rapide | `app/scatola-nera/overlay-qs/` |
| `apk:chuwi_overlay_wifi` | overlay del modulo Wi-Fi (`com.android.wifi.resources`) | `device/overlay-wifi/` |
| `hal:android.hardware.camera.provider-V1-external-service` | HAL fotocamera esterna | solo nell'albero `out/` in lavorazione (binario 5-D): **non** e' nell'immagine di partenza |

Riga proposta (la decisione se aggiungerle e' dell'utente): in `elenco-approvato.txt`

    apk:ScatolaNeraSegnalibro                 # app Segnalibro della scatola nera (app/scatola-nera)
    apk:chuwi_overlay_scatola_nera_qs         # overlay SystemUI per il riquadro Segnalibro
    apk:chuwi_overlay_wifi                    # overlay Wi-Fi nostro (device/overlay-wifi)

e in `ELENCO.md` le tre righe corrispondenti. L'overlay di Impostazioni di 4-C NON richiede nulla: la build lo
genera come `Settings__<prodotto>__auto_generated_rro_product.apk`, coperto da `apk:*__auto_generated_*` (`@opz`).

## 2. `CLAUDE.md` (radice del progetto)
Aggiungere alla riga "Prove ripetibili (in `script/prove/`)":

    `giro-app.sh <cartella dei prodotti | immagine>` (in background, `--stato`/`--help`: apre ogni app, installa un APK
    dal file manager, tocca ogni voce del menu di Impostazioni, avvia le attivita' esportate e le azioni
    `android.settings.*` → `GIRO APP: SI/NO`; `--autoverifica` prova che sa dire NO).

e, fra i comandi di build, quello per provare una modifica del binario 4-C:

    `script/coda-build.sh 4-C -- bash <worktree>/script/prove/giro-app/costruisci.sh` (sincronizza, patch, `m`, copia i
    prodotti in `<worktree>/../prodotti/`, controllo pacchetti). Nota: `compila.sh` non si puo' chiamare da dentro
    `coda-build.sh` (passa a sua volta dalla coda e si bloccherebbe): `costruisci.sh` usa gli stessi comandi di `m`.

## 3. `PIANO.md`, sezione 4.3 e questioni aperte
- "terminale da scegliere alla 4.3": deciso il 2026-12-06, vedi `TERMINALE.md` (adb ora, Termux come APK esterno facoltativo).
- "voci di Impostazioni che non aprono nulla": chiuse per le voci trovate dal giro (vedi `LEGGIMI.md`); restano
  le voci elencate in "difetti non risolti" nel rapporto.

## 4. Nessuna patch ad AOSP
Tutte le correzioni stanno in `device/app-base/` (overlay di prodotto e file sysconfig): nessuna modifica ai sorgenti
di AOSP, nessun pacchetto in piu' o in meno.

## 5. Effetto collaterale della procedura di build (da sapere)
`sincronizza.sh` e' uno specchio con `--delete`: lanciato da un worktree che non ha i file piu' recenti di un altro
binario, cancella dalla copia in uso (`/media/CHUWI-ANDROID/script/`, `aosp/device/…`, `aosp/vendor/…`) i file che quel
worktree non ha. Il 2026-12-06 alle 00:03 il passo di sincronizzazione della build di 4-C ha cancellato da
`/media/CHUWI-ANDROID/script/prove/` il file `cicli-sospensione.sh` (di un altro binario, presente solo nel suo
worktree) e ha riportato ogni cartella sincronizzata allo stato di `main` + 4-C. Chi ne aveva bisogno deve ri-sincronizzare
il proprio worktree prima della propria prova.

## 6. Patch ad AOSP: riga "System > System updates" (FATTA, da provare dopo la build)
Nel giro DOPO la riga "System updates" (System > Update device) era ancora nel menu e il tocco non apriva nulla: il flag
`config_show_system_update_settings=false` e' nell'overlay (verificato con `cmd overlay dump`: mappato e a `false`) ma il
controller `SystemUpdatePreferenceController` non viene istanziato (logcat `PrefCtrlListHelper: Cannot instantiate
controller from reflection`), quindi nessuno nascondeva la riga. Un overlay xml non e' una strada: l'overlay generato
dalla build non vede le risorse di Impostazioni e non compila (provato: errori "resource ... not found").
Scelto il rimedio (a) (decisione dell'utente del 2026-12-06): `patch-aosp/impostazioni/0001-settings-senza-system-updates.patch`
toglie la categoria `software_update_category` (e le due voci che contiene) da
`packages/apps/Settings/res/xml/system_dashboard_fragment.xml` e `system_dashboard_fragment_desktop.xml`
(`git apply --check` sul progetto AOSP `packages/apps/Settings`: OK). L'overlay resta com'e'.
Il rimedio (b) (capire perche' il costruttore del controller non e' raggiungibile, R8/proguard o Kotlin) non e' stato fatto.
Da provare dopo la build: `giro-app.sh` non deve piu' elencare "System updates" fra i vicoli ciechi (nessuna modifica allo
script: non lo prevedeva come atteso, lo segnalava come vicolo cieco); in System la prima categoria e' "Languages & input".
