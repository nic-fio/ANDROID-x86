# Prove di schermo e tocco sul Chuwi (bozza, fase 2.5)

Servono circa 15 minuti, il tablet acceso dalla chiavetta fino alla schermata iniziale (la home) e un righello.
Le prove si fanno a tablet **scollegato dalla base e senza hub o monitor** (con la base collegata il tocco
interno potrebbe non esserci: vedi `ANALISI-TABLET.md`). Per ogni prova scrivi "ok" oppure descrivi che cosa
vedi (basta una frase; se possibile una foto del tablet).

## 1. Immagine dritta

Tieni il tablet **in orizzontale**, come lo useresti per guardare un video, con la telecamera frontale (se
c'e') sul lato corto in alto.

- La home deve essere **dritta**: l'orologio in alto a sinistra, i tre pulsanti di navigazione (indietro,
  home, recenti) in basso, le scritte leggibili senza girare la testa.
- Non serve provare la rotazione automatica (non e' richiesta): ci interessa solo che, con il tablet
  orizzontale, la home sia dritta.

Se la home e' **capovolta** (sottosopra) oppure **coricata su un fianco**: non e' un guasto, e' la direzione
di montaggio del pannello, che il sistema non puo' indovinare dai dati dichiarati. Scrivilo e ci pensiamo noi
(il verso si corregge con la voce del Chuwi nel kernel o, per provare, con il parametro
`androidboot.chuwi.rotazione=270` all'avvio; il tocco segue da solo l'immagine, senza altre modifiche).

## 2. Tocco ai quattro angoli e al centro

Con il tablet orizzontale e la home dritta serve il puntatore del tocco. Nelle immagini di prova e' gia'
acceso (parametro `androidboot.chuwi.mostra_tocchi=1`, `crea-immagine-live.sh --mostra-tocchi`: oltre ai
cerchi compare la barra con le coordinate in alto). Altrimenti: **Impostazioni, Sistema, Opzioni sviluppatore,
"Mostra tocchi"** (acceso; se le Opzioni sviluppatore non ci sono: Informazioni sul tablet, sette tocchi su
"Numero build"). Ogni volta che appoggi un dito compare un piccolo cerchio.

Appoggia **un dito alla volta** e osserva dove compare il cerchio:

| Dove tocchi | Il cerchio deve comparire |
|---|---|
| angolo in alto a sinistra (a un dito dal bordo) | sotto il dito, entro mezzo centimetro |
| angolo in alto a destra | idem |
| angolo in basso a sinistra | idem |
| angolo in basso a destra | idem |
| centro dello schermo | idem |

Poi **trascina** lentamente il dito dal centro verso destra: il cerchio deve seguirlo restando sotto il dito,
senza andare in una direzione diversa (se va in alto o in basso mentre tu vai a destra, il tocco e' ruotato).

Scrivi per ogni punto "sotto il dito" oppure di quanto e in che direzione e' sfalsato.

## 3. Gesti a piu' dita

- **Due dita**: appoggiane due insieme: devono comparire **due** cerchi, ognuno sotto il suo dito.
- **Pizzico**: apri **Chrome** (o il browser), carica una pagina qualunque e allarga/stringi due dita sul
  testo: la pagina deve ingrandirsi e rimpicciolirsi in modo fluido.
- **Tre dita**: appoggiane tre: devono comparire tre cerchi.
- **Dieci dita** (se ti va): appoggia tutte le dita; scrivi quanti cerchi vedi (il pannello potrebbe
  riconoscerne meno).

## 4. Misura di scritte e pulsanti

Il sistema sceglie da solo la dimensione di scritte e pulsanti guardando le misure dichiarate dal pannello.
Con il righello sullo schermo misura:

- l'altezza del **pulsante home** (il cerchio al centro della barra in basso) o, meglio, di un'icona delle app;
- l'altezza di una riga di testo piccolo, per esempio quella delle Impostazioni.

Valori attesi per un tablet da 10": **icone delle app circa 1 cm**, pulsanti della barra di navigazione circa
7-9 mm, **riga di impostazioni circa 1,5 cm**, testo corrente alto circa 2,5 mm. Va bene tutto cio' che si legge
e si tocca comodamente senza strizzare gli occhi; dimmi se e' **troppo piccolo**, **troppo grande** o
**giusto**. Se puoi, apri Impostazioni, Schermo, "Dimensione dello schermo": a destra del cursore c'e' il
numero di punti per pollice scelto (anche detto densita'); scrivilo.

## 5. Se qualcosa non va

- **Immagine capovolta o su un fianco**: indica quale lato del tablet (quello con la telecamera, se la
  riconosci) e' in alto quando l'immagine e' dritta.
- **Tocco sfalsato o ruotato**: indica quale tocco finisce dove (per esempio: tocco in alto a sinistra, cerchio
  in basso a sinistra).
- **Il tocco non risponde**: scollega ogni cavo, spegni e riaccendi il tablet; se nemmeno cosi' risponde,
  collega una tastiera USB per continuare (il menu di avvio e la tastiera funzionano senza il tocco).
