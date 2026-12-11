# app/vlc: VLC per Android e file di prova audio/video

Solo per le **build di sviluppo** (userdebug/eng). Servono a provare audio e video sul tablet. Nelle
build `user` non entra nulla. Deciso dall'utente il 2026-12-04.

## Che cosa c'è

| Cosa | Dove finisce nell'immagine | Origine | Licenza |
|---|---|---|---|
| VLC per Android 3.7.1 (`org.videolan.vlc`), APK ufficiale x86_64 (nell'immagine firmato di nuovo con la chiave di sviluppo della build: le librerie JNI di VideoLAN sono compresse e `presigned` non è ammesso) | `/product/app/VLC/VLC.apk` | https://get.videolan.org/vlc-android/3.7.1/VLC-Android-3.7.1-x86_64.apk | GPL-2.0-or-later (libvlc e parti LGPL-2.1-or-later); sorgenti: https://code.videolan.org/videolan/vlc-android |
| Spezzone di Big Buck Bunny, 45 s, H.264 1080p 30 fps + AAC stereo 128 kb/s, 14 MB | `/product/media/prova/Big_Buck_Bunny_prova_1080p.mp4`, copiato all'avvio in `/sdcard/Movies/` | https://download.blender.org/demo/movies/BBB/bbb_sunflower_1080p_30fps_normal.mp4.zip | CC BY 3.0 |

Nessun servizio Google: l'APK di VideoLAN non li usa.

## Somme di controllo (fissate in `scarica-vlc.sh`)

- `VLC-Android-3.7.1-x86_64.apk`: sha256 `4646633ede40c4784c5584087cffc5c60cc45b16966ae0b36cedd784d7c4a11e`
  (uguale a quello che VideoLAN pubblica in `VLC-Android-3.7.1-x86_64.apk.sha256`; lo script lo confronta ogni volta).
- `bbb_sunflower_1080p_30fps_normal.mp4.zip`: sha256 `e320fef389ec749117d0c1583945039266a40f25483881c2ff0d33207e62b362`
  (Blender non pubblica somme di controllo: calcolata sul server il 2026-12-04, poi fissata).
- `Big_Buck_Bunny_prova_1080p.mp4` (risultato del ritaglio): sha256 `f94396fc54210ce89f5fff0f1754c8c2a33a93b4afada792fd0b9fea7253a839`.

## Come si prepara (sul server)

`/media/CHUWI-ANDROID/aosp/vendor/chuwiandroid/vlc/scarica-vlc.sh` (dopo `script/invia-progetto.sh`):
scarica in `/media/CHUWI-ANDROID/scaricati/{vlc,bbb}` (cache), verifica le somme, ritaglia lo spezzone e
mette APK, spezzone e un `Android.bp` generato in `vlc/prebuilt/` (non in git; `sincronizza.sh` non la
tocca). `--stato` e `--help` come gli altri script. Fatto una volta, resta sull'NVMe. Se `prebuilt/` manca,
`frammento-prodotto.mk` salta tutto con un avviso e la build va avanti senza VLC.

Il file di prova è un ritaglio del film intero (`ffmpeg` 7.1, serve solo la prima volta):

    ffmpeg -ss 60 -i bbb_sunflower_1080p_30fps_normal.mp4 -t 45 -map 0:v:0 -map 0:a:0 \
        -c:v copy -c:a aac -b:a 128k -ac 2 -movflags +faststart -map_metadata -1 \
        -fflags +bitexact -flags:v +bitexact -flags:a +bitexact Big_Buck_Bunny_prova_1080p.mp4

(il video non è ricodificato; l'audio originale è MP3 e AC3 5.1, qui AAC stereo.)

## Come entra nella build

- `frammento-prodotto.mk`: se `prebuilt/` esiste, aggiunge a `PRODUCT_PACKAGES` (ogni variante, dal 2026-12-09)
  il modulo `VLC` (`android_app_import`, firmato di nuovo dalla build con la chiave di sviluppo (`default_dev_cert`), in `/product`, con
  precompilazione dex dal 2026-12-10, filtro effettivo verify: AVV-18); se la variante non è `user` e non è l'immagine amici (`CHUWI_IMMAGINE_AMICI=true`) aggiunge a `PRODUCT_PACKAGES_DEBUG` `chuwi-prova-video.rc` e copia lo spezzone in `/product/media/prova/`.
- `chuwi-prova-video.rc`: con `ro.debuggable=1`, a `sys.boot_completed=1`, un servizio `oneshot` nel
  dominio `shell` (come `chuwi_mostra_tocchi`; nessuna regola SELinux nuova, niente permissive) copia lo
  spezzone in `/sdcard/Movies/` (la `/data` della live sta in RAM e parte vuota ogni volta). MediaStore lo
  indicizza e la libreria di VLC lo mostra; al primo avvio VLC chiede il permesso di leggere i video.

## Attribuzione (CC BY 3.0)

"Big Buck Bunny", (c) copyright 2008, Blender Foundation, www.bigbuckbunny.org, licenza Creative
Commons Attribution 3.0 (https://creativecommons.org/licenses/by/3.0/). Modifiche: ritaglio di 45 secondi
(dal minuto 1:00 del film) e audio ricodificato in AAC stereo. Testo breve di tutte le licenze in `LICENZE.txt`.
