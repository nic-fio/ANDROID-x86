# Scegliere come avviare dal menu (bozza)

Dal 2026-12-09 il menu di avvio è **nascosto** e ha **una sola voce**, *CHUWI-ANDROID - Avvia live*: all'accensione,
dopo il logo del firmware, parte da sola. Il sistema decide da solo se caricarsi in RAM o restare sulla
chiavetta (memoria disponibile e velocità misurata della chiavetta); a schermo compaiono poche righe
di avanzamento.

## Come si apre il menu e si cambia modalità

- **Apri il menu**: tieni premuto un tasto (per esempio la barra spaziatrice) subito dopo il logo del
  firmware. Il menu non risponde al tocco: serve una tastiera (anche quella del tablet o una USB).
- **Cambia modalità**: con il menu aperto premi **e** sulla voce per modificare la riga di comando,
  vai in fondo e aggiungi uno di questi parametri, poi **Invio** per avviare:
  - `chuwi.live=ram`: copia tutto il sistema nella memoria; poi si può staccare la chiavetta. Serve
    memoria sufficiente.
  - `chuwi.live=chiavetta`: il sistema resta sulla chiavetta, che va lasciata inserita per tutta la sessione.
  - `chuwi.diagnosi=1`: avvio normale più la raccolta dei registri per capire eventuali problemi
    (da usare quando ti viene chiesto).
  Il parametro scritto in fondo vince su quello della voce.

Sotto la voce può comparire "Reboot Into Firmware Interface": riavvia entrando nelle impostazioni del
firmware (BIOS), utile per cambiare l'ordine di avvio.
