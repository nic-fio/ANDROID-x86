# Ricontrolli in rete (27 novembre 2026)

Legenda: VERIFICATO = letto alla fonte il 27/11/2026. DEDOTTO = ricavato da più indizi o da stampa, non da fonte ufficiale.
Nota: le pagine lette da un lettore automatico possono essere in cache (fino a 15 minuti) e, per i ref di git, mostrano date relative.

## 1. Ultimo rilascio AOSP di Android 17 e ramo da usare

Risposta breve
- Ultima versione pubblicata nei sorgenti: Android 17.0.0, build CP2A.260605.016, tag `android-17.0.0_r1`, patch di sicurezza 2026-06-05. VERIFICATO.
- Esistono anche i tag di sicurezza `android-security-17.0.0_r1`, `_r2`, `_r3` (patch 2026-05-05). Nessun tag più recente nella tabella ufficiale. VERIFICATO.
- Il ramo di rilascio è `android17-release`. Il manifest `android-latest-release` ha come revisione predefinita `android17-release`; l'ultimo aggiornamento del manifest ("Update android-latest-release to android17-release") risale a circa 5 mesi fa, cioè giugno 2026. VERIFICATO.
- Data di uscita generale di Android 17: 16 giugno 2026 (Wikipedia, citando Google). Livello API 37, nome trimestrale 26Q2. VERIFICATO (tabella codenames) / Wikipedia per la data.
- Aggiornamento di fine 2026 (QPR2, nome 26Q4): NON ancora pubblicato nei sorgenti. Nella tabella ufficiale non c'è alcuna riga "Android 17 QPR2" (l'ultima è Android 16 QPR2, 25Q4), nessun ramo `android17-qpr*` e nessun tag nuovo. VERIFICATO (assenza al momento della lettura; l'elenco completo dei rami del manifest è molto lungo e non l'ho letto tutto, quindi la parte finale resta non controllata).
- QPR2 esiste già per i Pixel e come GSI sperimentale (build CP41.260831...), ma Google la dichiara "non ancora ufficialmente rilasciata". VERIFICATO.
- Quando uscirà: DEDOTTO, dicembre 2026. Motivi: la regola ufficiale "Q2 e Q4" (vedi domanda 2); lo scorso anno `android16-qpr2-release` è comparso circa 12 mesi fa, cioè dicembre 2025; Android Authority parla di dicembre alla pari con il Pixel Drop. Le API di QPR1 (settembre 2026) non sono in AOSP e arriveranno con QPR2 (stampa, vedi fonti).
- Ramo per `repo init -b`: `android-latest-release` (segue sempre l'ultima release; oggi = `android17-release`). In alternativa `android17-release` fisso; ma è un ramo mobile: per riproducibilità fissare il tag `android-17.0.0_r1` dopo il sync. Il manifest dichiara anche che `aosp-main` è in sola lettura dal 27/3/2025 e che dall'Android 17 l'albero è in sola lettura. VERIFICATO.

Fonti
- https://source.android.com/docs/setup/reference/build-numbers
- https://source.android.com/docs/whatsnew/site-updates
- https://android.googlesource.com/platform/manifest/+/refs/heads/android-latest-release/default.xml
- https://android.googlesource.com/platform/manifest/+log/refs/heads/android-latest-release
- https://android.googlesource.com/platform/manifest/+refs
- https://source.android.com/docs/whatsnew/android-17-release
- https://developer.android.com/about/versions/17/qpr2/gsi-release-notes
- https://en.wikipedia.org/wiki/Android_17
- https://www.androidauthority.com/android-17-3561251/ (previsione QPR2 a dicembre, non letta per intero)
- https://anoni.net/news/en/2026/09/android-17-qpr1-pixel-only-apis/ (API QPR1 non in AOSP; fonte secondaria)

Grado di certezza: alto per ramo, tag e assenza di QPR2; medio per la data di QPR2 (previsione).

## 2. "Android a sorgente chiuso da gennaio 2027"

Risposta breve
- Nessuna fonte attendibile. Il testo "closed-source entro gennaio 2027, e da Android 18 resta closed-source" compare solo come frase attribuita a Wikipedia nei risultati di ricerca; nella pagina Wikipedia "Android 17" (ultima modifica 23/11/2026) e in "Android (operating system)" non l'ho ritrovata (la seconda l'ho letta solo in parte). Nessun annuncio Google, Android Developers Blog, source.android.com o testata seria la conferma. Da trattare come voce non fondata. VERIFICATO (assenza della conferma) / DEDOTTO (che sia vandalismo o errore).
- Cosa è stato davvero annunciato (VERIFICATO):
  - 26 marzo 2025: dal 27 marzo 2025 tutto lo sviluppo di Android avviene nei rami interni; il codice si pubblica solo quando esce un nuovo ramo; `aosp-main` diventa sola lettura. Google dice di restare impegnata a pubblicare i sorgenti (e il kernel in GPLv2).
  - 6 gennaio 2026: dal 2026 i sorgenti vanno su AOSP due volte l'anno, nel Q2 e nel Q4, invece di ogni trimestre. Cioè pubblicazione per la versione base (Q2) e per la QPR2 (Q4); le modifiche di QPR1 e QPR3 arrivano dopo, dentro quei rilasci. Licenza Apache 2.0 invariata; patch di sicurezza mensili su ramo dedicato solo-sicurezza.
  - Testo ufficiale (banner di source.android.com): "to align with our trunk stable development model and ensure platform stability for the ecosystem, we will publish source code to AOSP in Q2 and Q4" e "we recommend utilizing android-latest-release instead of aosp-main".
- Rischio concreto: i sorgenti non spariscono né sono dichiarati chiusi, ma il ritmo è rallentato (due volte l'anno) e lo sviluppo è privato. Critici (OSnews, Pixel Union, opinioni) parlano di "morte graduale di AOSP" e di sorgenti Pixel/device non più pubblicati; sono opinioni. Il rischio di un futuro ritiro è DEDOTTO come non nullo ma non annunciato. Effetti già reali: la QPR1 non è in AOSP, e chi costruisce da AOSP puro avrà aggiornamenti intermedi in ritardo.

Fonti
- https://www.androidauthority.com/google-android-development-aosp-3538503/ (marzo 2025)
- https://www.androidauthority.com/aosp-source-code-schedule-3630018/ (6 gennaio 2026)
- https://www.howtogeek.com/android-source-code-release-schedule-changes/
- https://source.android.com/docs/whatsnew (banner Q2/Q4)
- https://source.android.com/docs/setup/about/faqs (aosp-main sola lettura dal 27/3/2025)
- https://www.opensourceforu.com/2026/01/google-to-cut-android-open-source-releases-to-twice-a-year-from-2026/
- https://en.wikipedia.org/wiki/Android_17 e https://en.wikipedia.org/wiki/Android_(operating_system) (controllate: frase non trovata)
- Opinioni (non prove): https://pixelunion.eu/blog/2026/03/google-closing-android-ecosystem/ ; https://www.osnews.com/story/144140/google-takes-next-big-leap-in-killing-aosp-significantly-scales-back-aosp-contributions/ (non riuscito a leggere: errore di rete, solo il titolo dai risultati)

Grado di certezza: alto che non c'è annuncio di chiusura; alto sul calendario Q2/Q4; il rischio futuro è una valutazione, non un fatto.

## 3. Kernel più recente supportato da Android 17

Risposta breve
- Serie più recente: `android17-6.18` (kernel Linux 6.18), data di lancio 2025-11-30, supporto 4 anni, fine vita 2030-07-01. VERIFICATO.
- Android 17 supporta: android17-6.18, android16-6.12, android15-6.6, android14-6.1, android14-5.15, android13-5.15; `android13-5.10` e `android12-5.10` non sono più supportati da Android 17 QPR1 in poi. VERIFICATO.
- Per Android 17 base valgono quindi 6.18 (consigliato per nuovi dispositivi) e le serie precedenti. L'elenco dei rami GKI cita `android17-6.18` come primo. VERIFICATO.

Fonti
- https://source.android.com/docs/core/architecture/kernel/android-common
- https://source.android.com/docs/core/architecture/kernel/gki-release-builds

Grado di certezza: alto (documentazione ufficiale).

## Raccomandazione

- Ramo da scaricare: `repo init -b android-latest-release` (oggi equivale a `android17-release`, tag `android-17.0.0_r1`, giugno 2026). Subito dopo il sync annotare l'hash/tag per poter ripetere la build. Se si vuole un punto fermo, usare direttamente il tag `android-17.0.0_r1`.
- Attenzione: `android-latest-release` si sposterà alla QPR2 quando verrà pubblicata (probabile dicembre 2026). Se si vuole restare su Android 17 base, fissare `android17-release` o il tag, non il ramo mobile. Da decidere con l'utente se passare alla QPR2 appena esce.
- Kernel: se serve un kernel comune, partire da `android17-6.18`; per il Chuwi Hi10 X1 va comunque verificato che driver e firmware funzionino.
- Urgenza di mettere al sicuro i sorgenti: moderata, non emergenza. Nessun segnale di chiusura, ma la pubblicazione è ridotta a due volte l'anno e `aosp-main` è in sola lettura. Consiglio: appena possibile fare il `repo sync` completo sul server (non su questo tablet) e conservare una copia/mirror con il manifest fissato (tag), prima di dicembre, per non dipendere da cambi di ramo. Inoltre conservare anche il kernel scelto.
