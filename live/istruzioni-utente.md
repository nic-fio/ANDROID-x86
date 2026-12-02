# Live su chiavetta: come funziona e come si sceglie (bozza)

## Che cosa fa
Il sistema parte dalla chiavetta e lavora in memoria (RAM). Il disco interno del tablet non viene mai
montato né scritto. I dati dell'utente (app installate, file, impostazioni) stanno in RAM e si
perdono allo spegnimento.

## Le due modalità
- **In RAM**: all'avvio il sistema (circa 2,9 GB) viene copiato in memoria. L'avvio è un po' più
  lungo (la copia dipende dalla velocità della chiavetta), poi il sistema è più reattivo e la
  chiavetta si può staccare.
- **Dalla chiavetta**: il sistema resta sulla chiavetta e viene letto man mano. Parte subito, ma la
  chiavetta **non si può togliere** finché il sistema è acceso.

## Come si sceglie
Nel menu di avvio (compare per qualche secondo) ci sono le voci:
- *CHUWI-ANDROID* (predefinita): sceglie da sola. Va in RAM se la memoria basta (serve la
  dimensione del sistema più 2 GB di margine, circa 5 GB), altrimenti legge dalla chiavetta.
  Con 4 GB di RAM leggerà quindi dalla chiavetta; con 6 GB o più copierà in RAM.
- *in RAM*: forza la RAM (se la memoria non basta il sistema non parte e lo dice).
- *dalla chiavetta*: forza la lettura dalla chiavetta.

Il momento giusto per staccare la chiavetta: quando compare la schermata iniziale. Se la voce scelta
era "dalla chiavetta", non staccarla.

## Se qualcosa non va
Se lo "stadio zero" trova un errore (chiavetta non trovata, memoria insufficiente per la voce
"in RAM"), scrive un messaggio sullo schermo/console, aspetta 60 secondi perché si possa leggere e
riavvia. Il messaggio resta anche nel registro del kernel (righe che iniziano con `chuwi-live:`).

## Da sapere
- La RAM che resta a disposizione di Android in modalità RAM è quella oltre il sistema copiato;
  userdata è compressa (circa metà della memoria al massimo).
- Il disco interno non viene mai toccato: è la promessa della live, verificata in prova con
  un disco virtuale (impronta identica prima e dopo).
