# Da integrare (fuori dai file propri del binario 4-E)

Nessuna modifica ai file comuni e' necessaria per far funzionare il binario: il frammento `device/desktop/frammento-prodotto.mk` e la sepolicy di `device/tastiera/` sono raccolti da soli da `raccolta.mk` / `BoardConfig.mk`, e le patch ad AOSP vengono applicate da `patch-aosp/applica-patch.sh` (nuova cartella `patch-aosp/desktop/`). Nessun commit "INTEGRAZIONE" nel ramo.

Da fare nella sessione principale al momento del merge (documenti comuni, non toccati qui):
- `PIANO.md`: tabellone 4.5 (casella validato) e registro dei gate, a prova passata e dopo la prova sul tablet con tastiera e mouse Bluetooth; la nota sui convertibili (riga "Richiesta dell'utente 2026-12-04") e' implementata (vedi `device/desktop/LEGGIMI.md`).
- `CLAUDE.md`: una riga per `script/prove/prova-finestre.sh` e per il parametro `androidboot.chuwi.finestre=sempre`.
- `analisi/f-desktop.md`: nota che nel ramo 17 i flag `ENABLE_DESKTOP_FIRST_POLICY_IN_LPM` e `ENABLE_DESKTOP_FIRST_TOP_FULLSCREEN_BUGFIX` fanno restare a tutto schermo le NUOVE aperture se un'app a tutto schermo e' gia' in primo piano (regola `desktop-first-but-fullscreen-visible`).
