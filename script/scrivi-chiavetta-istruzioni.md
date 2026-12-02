# Scrivere la chiavetta live (fase 2.3) — bozza delle istruzioni

Scopo: mettere l'immagine di CHUWI-ANDROID su una chiavetta USB, in Debian sul tablet, e controllare
che sia stata scritta bene. **La scrittura cancella tutto il contenuto della chiavetta.** Serve una
chiavetta da almeno 8 GB (l'immagine pesa circa 4,4 GB).

## Prima di cominciare
1. Il tablet deve vedere il server (`ssh nicfio@192.168.0.2` funziona). Se la chiave ssh non c'è, lo
   script chiede la password del server (una volta sola).
2. Prendi lo script dal progetto (`script/scrivi-chiavetta.sh`) e rendilo eseguibile.
3. Chiedi a chi coordina il **percorso dell'immagine sul server** (è un file `live.img`).
4. Prima di collegare la chiavetta, salva l'elenco dei dischi: `lsblk`.

## Passi
1. Collega la chiavetta. Se Debian la apre da sola, lascia stare: lo script la smonta.
2. Guarda quali dischi lo script considera possibili:
   `./scrivi-chiavetta.sh --elenca`
   Deve comparire **solo la tua chiavetta** (nome tipo `/dev/sdb`, con modello e dimensione giusti).
   I dischi interni (`nvme...`, `mmcblk...`) non compaiono mai: se non vedi la chiavetta, fermati.
3. Scrivi (sostituisci `sdb` col nome visto al passo 2 e il percorso con quello vero):
   `./scrivi-chiavetta.sh --dal-server /media/CHUWI-ANDROID/<percorso>/live.img sdb`
4. Lo script mostra modello e dimensione del disco e chiede di **scrivere il nome del dispositivo**
   (`sdb`). Controlla che modello e dimensione siano quelli della chiavetta, poi scrivilo.
   Chiede anche la password del tablet (serve root solo per scrivere sul dispositivo).
5. Aspetta: scrittura (con barra di avanzamento) e rilettura richiedono qualche minuto.
6. Ultima riga attesa: `CHIAVETTA: SI`. Con `CHIAVETTA: NO (...)` non usare la chiavetta: riporta
   il motivo (e il registro, vedi sotto).
7. Quando compare "puoi estrarre la chiavetta", estraila normalmente.

## Cosa fa lo script, in breve
- Rifiuta tutto ciò che non è una chiavetta: partizioni, dischi non rimovibili, NVMe/eMMC, il disco
  con Debian, qualunque disco con cose montate fuori da `/media`.
- Scrive l'immagine, forza la scrittura fisica (`fsync`), svuota la cache e **rilegge dalla
  chiavetta** i byte dell'immagine: l'impronta (sha256) deve coincidere con quella calcolata sul server.
- Se la chiavetta è più grande dell'immagine, **dopo** la verifica sposta la tabella di partizioni di
  riserva in fondo alla chiavetta (`sgdisk -e`, se il pacchetto `gdisk` è installato). La verifica
  riguarda i byte scritti prima di questa correzione, quindi un secondo controllo dell'impronta fatto
  dopo non coinciderebbe più: è normale. Per saltare la correzione: `--non-correggi-gpt`.

## Registri
Lo script salva il registro in `~/chuwi-log/scrivi-chiavetta-<data>.log` (impronte comprese);
`./scrivi-chiavetta.sh --stato` dice l'esito dell'ultima esecuzione.

## Con un file locale invece del server
Se l'immagine è già sul tablet: `./scrivi-chiavetta.sh /percorso/live.img sdb`.
