# Scegliere come avviare dal menu (bozza)

All'accensione, dopo il logo del firmware, compare per qualche secondo un menu nero con quattro voci:

1. **CHUWI-ANDROID** (evidenziata): avvio normale. Il sistema decide da solo se caricarsi in RAM o
   restare sulla chiavetta, in base alla memoria disponibile.
2. **CHUWI-ANDROID in RAM**: copia tutto il sistema nella memoria; poi si può staccare la chiavetta.
   Serve memoria sufficiente.
3. **CHUWI-ANDROID dalla chiavetta**: il sistema resta sulla chiavetta, che va lasciata inserita
   per tutta la sessione.
4. **CHUWI-ANDROID con diagnosi**: avvio normale più la raccolta dei registri per capire eventuali
   problemi (da usare quando ti viene chiesto).

Sotto le quattro voci può comparire "Reboot Into Firmware Interface": riavvia entrando nelle
impostazioni del firmware (BIOS), utile per cambiare l'ordine di avvio.

## Come si sceglie

- **Non fare niente**: dopo circa 3 secondi parte la prima voce.
- **Tastiera** (anche quella del tablet o una USB): freccia giù / freccia su per spostare
  l'evidenziazione, **Invio** per avviare. Premere un tasto qualsiasi ferma il conto alla rovescia:
  il menu aspetta finché non scegli.
- Sullo schermo touch il menu non risponde al tocco: serve una tastiera.

Se il menu non compare (parte direttamente il sistema) tieni premuto un tasto, per esempio la barra
spaziatrice, subito dopo il logo del firmware.

Per chi vuole provare un parametro in più: sulla voce evidenziata si preme **e** per modificare la
riga, poi Invio per avviare (non serve nell'uso normale).
