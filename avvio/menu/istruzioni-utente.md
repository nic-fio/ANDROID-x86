# Scegliere come avviare dal menu (bozza)

Dal 2026-12-11 il menu di avvio è **visibile** e ha **due voci**: *CHUWI-ANDROID* (predefinita: parte da sola dopo
5 secondi) e *Installa CHUWI-ANDROID*. Con la prima il sistema decide da solo se caricarsi in RAM o restare sulla
chiavetta (memoria disponibile e velocità misurata della chiavetta); a schermo compaiono poche righe di avanzamento.
Con la seconda parte la versione a testo dell'installazione su disco (serve la tastiera; vedi `USO.md`, sezione 4).

## Come si usa il menu e si cambia modalità

- **Ferma il conto**: premi un tasto qualsiasi (le frecce scelgono la voce, Invio la avvia). Il menu non risponde
  al tocco: serve una tastiera (anche quella del tablet o una USB).
- **Cambia modalità**: con il menu aperto premi **e** sulla voce per modificare la riga di comando,
  vai in fondo e aggiungi uno di questi parametri, poi **Invio** per avviare:
  - `chuwi.live=ram`: copia tutto il sistema nella memoria; poi si può staccare la chiavetta. Serve
    memoria sufficiente.
  - `chuwi.live=chiavetta`: il sistema resta sulla chiavetta, che va lasciata inserita per tutta la sessione.
  - `chuwi.diagnosi=1`: avvio normale più la raccolta dei registri per capire eventuali problemi
    (da usare quando ti viene chiesto).
  Il parametro scritto in fondo vince su quello della voce.

Sotto le voci può comparire "Reboot Into Firmware Interface": riavvia entrando nelle impostazioni del
firmware (BIOS), utile per cambiare l'ordine di avvio.
