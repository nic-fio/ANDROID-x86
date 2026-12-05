# Da integrare fuori da hal/sospensione/ (binario 3-F)

Nessun file comune (PIANO.md, CLAUDE.md, ...) è toccato. Nel ramo `binario-3-F` queste due modifiche sono già applicate in due commit separati
intitolati "INTEGRAZIONE: ..." (per poter provare). Il frammento `hal/sospensione/frammento-prodotto.mk` e le regole `hal/sospensione/sepolicy/`
sono raccolti da soli dal prodotto (`vendor/chuwiandroid/*/`): nessuna riga in `device/hal.mk`.

## 1. Togliere il dontaudit di system_suspend (`device/sepolicy-system-ext/private/system_suspend.te`)

Le statistiche di risveglio ora hanno l'etichetta `sysfs_wakeup` (da `hal/sospensione/sepolicy/file_contexts`): il rifiuto non c'è più e
non va nascosto. Il file resta (la cartella è in `SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS`), ma solo con un commento; tolte le due righe

    dontaudit system_suspend sysfs:dir { open read getattr search };
    dontaudit system_suspend sysfs:file { open read getattr };

(Se non si integra, tutto funziona lo stesso: il `dontaudit` nasconde solo i rifiuti; ma sul sistema di prova la prova
`cicli-sospensione.sh` non vedrebbe più un'eventuale regressione.)

## 2. Smontaggio della partizione dei registri (`app/scatola-nera/sepolicy/chuwi_nera.te`) - DIFETTO TROVATO

Aggiungere alla fine:

    allow init chuwi_nera_file:filesystem unmount;

Senza, allo spegnimento e al riavvio `init` non smonta `/dev/chuwi-nera/log` (`avc: denied { unmount } for pid=1 comm="init"
scontext=u:r:init:s0 tcontext=u:object_r:chuwi_nera_file:s0 tclass=filesystem`; console: `init: Cannot umount
/dev/block/nvme0n1pN:/dev/chuwi-nera/log ... Permission denied` ripetuto ogni 100 ms per circa 6 s): la partizione resta montata e
sporca (journal da ripassare al prossimo avvio) e lo spegnimento è più lento. Riguarda il componente scatola nera (non mio): l'ho solo applicata
nel worktree per verificare che la prova di spegnimento passi. La regola è senza condizioni (il tipo è definito nello stesso file).

## Nota per chi integra: date dei file e build incrementale

`sincronizza.sh` (rsync) conserva la data dei file di origine, che nel checkout e' piu' vecchia dei prodotti dell'ultima build: Soong non vede
il cambiamento e non ricompila (successo con la regola di scatola-nera: build "finita in 1 minuto" senza la regola nell'immagine). Dopo una
modifica a un solo file di sepolicy/rc conviene fare `touch` dei file cambiati nell'albero AOSP, dentro lo stesso comando tenuto dal lucchetto.
Inoltre ogni sincronizzazione di un altro worktree riscrive i componenti comuni (`app/scatola-nera`, `device/`) con la propria versione:
la regola 2 e' in AOSP solo finche' qualcun altro non sincronizza dal suo ramo.
