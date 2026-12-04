# Sesta sessione di prova sul Chuwi (mouse Bluetooth che funziona, Bluetooth dopo un riavvio)

Durante la prova il tablet gira da chiavetta: la sessione di Claude è ferma. Questa pagina si segue da sola, dal telefono.

**Cosa è cambiato rispetto alla quinta volta (immagine `tablet-9`)**
- **Bluetooth**: la quinta volta il mouse si abbinava ma non funzionava, perché in Android erano spenti i "profili" (mouse e tastiere, cuffie). Ora sono accesi; al server la prova lo controlla.
- La quinta volta, dopo il riavvio, il chip Bluetooth è rimasto bloccato (anche Debian non lo vedeva). Oggi si prova se succede ancora.

## A. Prima di spegnere Debian (con la sessione ancora aperta, insieme)
1. Si riscrive la stessa chiavetta: `script/scrivi-chiavetta.sh --elenca` (deve comparire **solo** la chiavetta), poi `script/scrivi-chiavetta.sh --dal-server /media/CHUWI-ANDROID/lavoro/tablet-9/live.img sdX`. Ultima riga attesa: `CHIAVETTA: SI`.
2. Impronta (sha256): `1ba57aea610afe4cb3c9e815c38a3517249ac0457a3a4929ade9d0d307f03e39`.
3. Tieni a portata di mano il **mouse Bluetooth** di ieri. Hub staccato.

## B. Spegnimento completo (sblocca anche il chip Bluetooth)
Spegni Debian con **Spegni** (non Riavvia), aspetta **30 secondi**, poi accendi e premi subito **F7** → chiavetta. Lascia partire da sola la prima voce, **CHUWI-ANDROID**.

## C. Mouse Bluetooth
1. Impostazioni → Dispositivi connessi → Accoppia nuovo dispositivo; mouse in abbinamento; toccalo.
2. Il puntatore **si muove**? I clic funzionano?
3. Lascia il mouse fermo 1 minuto, poi muovilo: funziona ancora?
4. Spegni il mouse e riaccendilo: si ricollega da solo?

**Cosa annotare**: abbinato sì/no; puntatore sì/no; dopo 1 minuto sì/no; si ricollega sì/no.

## D. Riavvio di Android
1. Tieni premuto il tasto di accensione → **Riavvia**. Al riavvio lascia partire di nuovo la prima voce.
2. Il Bluetooth risulta acceso? Il mouse si ricollega da solo (o va riabbinato)? Funziona?

**Cosa annotare**: Bluetooth acceso sì/no; mouse funziona sì/no.

## E. Fine della prova
1. Spegni Android dal menu (tasto di accensione → **Spegni**).
2. Accendi **senza** F7: deve partire Debian. Guarda se il Bluetooth di Debian c'è (icona in alto a destra).
3. **Lascia la chiavetta collegata** e scrivi in sessione **"sono tornato"**, con le annotazioni (anche: Bluetooth di Debian sì/no).

## Se qualcosa va storto
- Il mouse non funziona o il Bluetooth sparisce: annota e vai avanti, i registri sono sulla chiavetta.
- Bluetooth sparito anche in Debian: spegni del tutto, aspetta 30 secondi, riaccendi.
