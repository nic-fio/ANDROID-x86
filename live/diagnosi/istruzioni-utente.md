# Diagnosi del primo avvio: leggere i registri del tablet dal server

A cosa serve: se il tablet non arriva alla home (schermo nero, blocco), i registri dell'avvio
arrivano comunque al server, attraverso il telefono collegato al tablet con un cavo USB.
Vale per la voce di menu **CHUWI-ANDROID con diagnosi**. Con le altre voci non parte nulla.

Nota: la diagnosi è uno strumento di debug e funziona solo nelle immagini userdebug (quelle di
oggi). In un'immagine "user" futura il servizio non parte e la diagnosi non c'è: va bene così.

## Cosa serve
- Il telefono Samsung Galaxy S23+ collegato al Wi-Fi di casa (lo stesso rete del server).
- Un cavo USB tra il telefono e il tablet (con una porta USB-C, o un adattatore).
- La chiavetta con la partizione dei registri (la prepara lo script di scrittura della chiavetta).
  Senza, i registri arrivano solo via rete.

## Passi
1. **Sul server** (prima di accendere il tablet), da un terminale:
   `ssh 192.168.0.2` poi `/media/CHUWI-ANDROID/script/ricevitore-diagnosi.sh`
   Risponde "ricevitore avviato". Per controllare in qualsiasi momento: `ricevitore-diagnosi.sh --stato`.
2. **Sul telefono**: collegalo al tablet con il cavo. Sul telefono compare la notifica "USB";
   toccala e scegli **Tethering USB** (oppure Impostazioni, Connessioni, Hotspot e tethering,
   Tethering USB: interruttore acceso). Lascia il telefono sbloccato e collegato al Wi-Fi.
   Il tethering USB si accende solo con il cavo già inserito: se lo spegni, riaccendilo.
3. **Sul tablet**: avvia dalla chiavetta e nel menu scegli **CHUWI-ANDROID con diagnosi**.
4. **Cosa vedere**: nulla di speciale sul tablet. Sul server, dopo pochi secondi, compare una
   cartella `/media/CHUWI-ANDROID/log/tablet/<data-ora>/` (una per ogni avvio del tablet) con
   i file `kmsg.log` (kernel e init), `logcat.log` (sistema, quando parte), `stato.log`
   (istantanee ogni 15 secondi), `diag.log` (cosa fa la diagnosi: se vi trovi "dhcp bound" la
   rete va, se vi trovi "riserva: montata" funziona anche la copia sulla chiavetta).
   I file crescono finché il tablet è acceso, anche se la home non arriva.
5. Se la rete non funziona (nessuna cartella dopo un minuto): i registri sono comunque sulla
   chiavetta, nella partizione `chuwi-log`, cartella con data e ora. Si leggono dal Debian del
   tablet (o da qualsiasi Linux) montando quella partizione.
6. Facoltativo: se il sistema è arrivato abbastanza avanti da avere adb in rete, dal server
   `adb connect 127.0.0.1:5586` permette di entrare nel tablet (il tablet si collega da solo al
   ricevitore, perché dal server non si può raggiungere dietro il telefono).
7. A fine prova, sul server: `ricevitore-diagnosi.sh --ferma`.

## Se qualcosa non va
- Il tablet non compare: controlla che il telefono abbia il tethering USB acceso e il Wi-Fi
  collegato, e che il ricevitore sul server sia in ascolto (`--stato`).
- Se il server non è 192.168.0.2 o la porta 8765 è occupata, avvisa: l'indirizzo si cambia
  con il parametro del kernel `chuwi.diagnosi.server=IP:PORTA` (voce di menu da modificare).
