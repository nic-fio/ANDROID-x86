# Nona sessione di prova sul Chuwi (tastiera a schermo, microfono, Wi-Fi, prove per chiudere le fasi)

Durante la prova il tablet gira da chiavetta: la sessione di Claude è ferma. Questa pagina si segue da sola, dal telefono. Durata: circa un'ora e mezza; il Wi-Fi viene misurato dal server per tutto il tempo, senza fare nulla.

**Cosa è cambiato rispetto all'ottava volta (immagine `tablet-12`)**
- **Tastiera a schermo**: compare quando si tocca un campo di testo, anche con la tastiera Bluetooth collegata.
- **Microfono**: acceso all'avvio; con le cuffie a filo si passa da solo al loro microfono.
- **Wi-Fi**: il tablet non fa più le ricerche di reti chieste dal router e, da collegato, cerca le reti molto più di rado.

**Materiale**: mouse e tastiera Bluetooth; cuffie Bluetooth e cuffie a filo con microfono (se le hai); una **seconda** chiavetta USB qualsiasi con dentro almeno un file; tastiera o mouse USB; l'alimentatore; un monitor esterno (facoltativo). Hub staccato all'inizio (con l'hub collegato il touchscreen si scollega, anche in Debian).

## A. Prima di spegnere Debian (con la sessione ancora aperta, insieme)
1. Annota la **percentuale della batteria** che mostra Debian: ___ %.
2. Si riscrive la chiavetta: `script/scrivi-chiavetta.sh --elenca` (deve comparire **solo** la chiavetta di avvio), poi `script/scrivi-chiavetta.sh --dal-server /media/CHUWI-ANDROID/lavoro/tablet-12/live.img sdX`. Ultima riga attesa: `CHIAVETTA: SI`. Impronta (sha256): `1ef8206082567c3ec090d1d69d6267677a1403f498c62468defee652aa7e6a09`.
3. La sessione avvia sul server la misura del Wi-Fi (`raccogli-wifi.sh --fase-a 60m --fase-b 0 --fase-c 0`: una sola fase di un'ora con il sistema com'è, così Bluetooth e risparmio energetico non vengono toccati durante le prove; più i dati di sensori, batteria e tastiere): parte da sola appena Android è in rete.

## B. Avvio
Spegni Debian con **Spegni**, accendi e premi subito **F7** → chiavetta. Lascia partire la prima voce, **CHUWI-ANDROID**. Collegati alla rete di casa (quella dell'altra volta).

**Cosa annotare**: percentuale della batteria in Android appena arrivi alla home: ___ % (deve essere vicina a quella di Debian).

## C. Tastiera a schermo (nessuna tastiera Bluetooth collegata)
1. Apri Chromium e tocca la barra degli indirizzi: **compare la tastiera a schermo**? Scrivi un indirizzo e aprilo.
2. Accendi la tastiera Bluetooth: scrivendo da lì, funziona? Toccando di nuovo un campo di testo, si può far comparire anche quella a schermo (icona della tastiera in basso a destra)?

**Cosa annotare**: compare sì/no; con la tastiera Bluetooth: scrive sì/no, quella a schermo disponibile sì/no.

## D. Microfono
Per registrare si usa Chromium (nell'immagine non c'è un registratore): cerca **online voice recorder** e apri uno dei primi risultati; quando Chromium chiede il permesso del microfono, **Consenti**.
1. Registra 10 secondi di voce col microfono del tablet e riascoltala.
2. Se hai cuffie a filo con microfono: inseriscile, registra di nuovo parlando nel loro microfono, riascolta in cuffia. Toglile: il suono torna agli altoparlanti? (Android continuerà a dire "microfono incorporato": il cambio lo fa il kernel da sé, è normale.)
3. Se la voce registrata è troppo bassa o gracchiante, annotalo: i livelli si ritoccano.

**Cosa annotare**: microfono del tablet sì/no, volume giusto / basso / saturo; cuffie a filo: suono in cuffia sì/no, loro microfono sì/no, ritorno agli altoparlanti sì/no.

## E. Tocco e schermo
1. Tocca i **quattro angoli** e il **centro** (per esempio le icone in alto e in basso, o una pagina di Chromium): il tocco cade dove tocchi?
2. Con due dita **allarga e stringi** una pagina in Chromium: si ingrandisce e rimpicciolisce?
3. Scritte e pulsanti: si leggono e si toccano comodamente?

**Cosa annotare**: angoli e centro sì/no; due dita sì/no; misure comode sì/no.

## F. Batteria, alimentatore, tasti
1. Collega l'alimentatore: entro pochi secondi compare "in carica"? Scollegalo: sparisce?
2. Luminosità dal minimo al massimo: cambia su tutta la scala?
3. Tasti del volume: alzano e abbassano?
4. Tasto di accensione **breve**: lo schermo si spegne; di nuovo breve: si riaccende (con la schermata di blocco).
5. Tasto di accensione **lungo**: compare il menu (Spegni, Riavvia)? Chiudilo senza scegliere.

**Cosa annotare**: alimentatore sì/no; luminosità sì/no; volume sì/no; breve sì/no; lungo sì/no.

## G. Sospensione (assaggio: la prova completa verrà dopo)
1. Tasto di accensione breve, aspetta **2 minuti** a schermo spento, poi riaccendi.
2. Subito dopo: tocco, Wi-Fi (una pagina si apre), Bluetooth (mouse o tastiera), audio (un video) funzionano?
3. Ripeti 3 volte.

**Cosa annotare**: per ognuna delle 3 volte, si riaccende sì/no e cosa non va.

## H. Collegamenti esterni
1. Collega la **seconda chiavetta USB**: compare nell'app **Files** (file manager)? Apri il file che contiene; copia un file dal tablet sulla chiavetta (per esempio una foto o il file scaricato), poi espellila.
2. Collega tastiera o mouse USB, direttamente: funzionano subito?
3. (Facoltativo) Monitor esterno: si vede qualcosa? Annota com'è, qualunque cosa succeda.

**Cosa annotare**: chiavetta compare sì/no, lettura sì/no, scrittura sì/no; USB sì/no; monitor: ___.

## I. Bluetooth (solo se hai cuffie Bluetooth)
1. Abbina le cuffie dalle Impostazioni, metti un video su YouTube per 5 minuti: il suono è continuo, senza buchi?
2. Nello stesso tempo il Wi-Fi regge (il video non si ferma)?

**Cosa annotare**: abbinate sì/no; suono continuo sì/no; Wi-Fi regge sì/no.

## L. Wi-Fi (in parallelo a tutto il resto)
1. Usa il tablet normalmente per tutta la sessione, **almeno un'ora** in tutto.
2. A un certo punto apri la pagina **Wi-Fi delle Impostazioni** e lasciala aperta **5 minuti**: le pagine di Chromium continuano ad aprirsi?
3. Scarica con Chromium un file grande (per esempio un video lungo, o un file di prova da 100 MB).

**Cosa annotare**: "offline" visto sì/no (e quando, circa); pagina Wi-Fi aperta: rallenta sì/no; file grande scaricato sì/no.

## M. Fine della prova
1. Tasto di accensione lungo → **Riavvia**: Android riparte? Poi lungo → **Spegni**: si spegne?
2. Accendi **senza** F7: deve partire Debian, come sempre.
3. **Lascia la chiavetta collegata** e scrivi in sessione **"sono tornato"** con le annotazioni. Alla ripresa la sessione controlla da Debian che il disco interno non sia stato toccato.

## Se qualcosa va storto
- Una prova non riesce: annota e vai avanti; i dati li raccoglie il server.
- Il tablet si blocca: tieni premuto il tasto di accensione 10 secondi, riaccendi con F7 e riprendi dal punto in cui eri.
- Il Bluetooth sparisce anche in Debian: spegni del tutto, aspetta 30 secondi, riaccendi.
