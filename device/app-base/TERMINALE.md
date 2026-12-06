# Terminale: confronto delle opzioni (fase 4.3)

**Decisione dell'utente del 2026-12-06: il terminale e' adb (opzione D) per ora; Termux (opzione B) resta un APK esterno
facoltativo, installato dal file manager, fuori dall'immagine e dall'elenco dei pacchetti.** Non si include
VmTerminalApp (A) e non si scrive un'app nostra (C) per ora. Il resto del documento e' il confronto che ha portato
alla scelta.

Nel piano il terminale e' "da scegliere alla 4.3". Questo documento NON sceglie: confronta le opzioni reali e
propone una raccomandazione. Tutto cio' che e' verificato sui sorgenti e' indicato con il percorso; cio' che e'
scritto a memoria o da controllare e' marcato **(da verificare)**.

## Il vincolo di partenza
- Sul sistema c'e' gia' una shell (`mksh`, e `toybox` per i comandi): arrivano con il nucleo di AOSP. Si usano con
  `adb shell` (adb e' attivo in partenza, gate 4.3) ma l'immagine non ha nessuna app che mostri una shell
  sullo schermo del tablet. "Terminale" qui significa quindi **un'app con una finestra di testo, una tastiera e
  una shell dentro**.
- Un terminale vero ha bisogno di: emulazione VT100/xterm, una pseudo-console (PTY) e (per essere utile) un
  insieme di comandi. Il sistema offre solo i comandi di toybox: niente `apt`, niente `ssh`, niente `vim`.
- Regola del progetto: niente servizi Google, niente componenti proprietari senza decisione dell'utente.

## Opzione A — app Terminal di AOSP (`VmTerminalApp`)
Esiste ancora nei sorgenti: `packages/modules/Virtualization/android/TerminalApp` (modulo `VmTerminalApp`).
- **Che cos'e'**: non e' una shell di Android. Avvia una **macchina virtuale Debian** con il framework AVF
  (crosvm) e mostra la sua console. La riga di comando e' dentro il Debian guest.
- **Dipendenze (dal manifest e da `Android.bp`)**: funzione `android.software.virtualization_framework`
  dichiarata `required`; permessi `MANAGE_VIRTUAL_MACHINE`, `USE_CUSTOM_VIRTUAL_MACHINE`, `MANAGE_EXTERNAL_STORAGE`,
  `RECORD_AUDIO`; il modulo aggiornabile `com.android.virt` (e' gia' nell'elenco approvato, riga `apex:com.android.virt`,
  "legato al cuore"); servizi `virtualizationservice`/crosvm; **KVM nel kernel** (nel nostro kernel `CONFIG_KVM`,
  `KVM_INTEL`, `KVM_AMD` e `VHOST_VSOCK` sono moduli, quindi la base c'e', ma non e' stato provato). Su QEMU serve
  la virtualizzazione annidata.
- **Disattivata di serie**: nel manifest `android:enabled="false"` per l'applicazione; si accende con un flag
  (`com.android.system.virtualmachine.flags.terminal_newui_jetpack` per la nuova interfaccia, e le proprieta'
  AVF del prodotto). Non e' un'app "pronta".
- **Immagine del guest**: l'app, alla prima apertura, **scarica da internet** l'immagine Debian da
  `https://dl.google.com/android/ferrochrome/<tag>` (`ImageArchive.kt`, `HOST_URL`). E' un download da un
  server Google, di centinaia di MB, che il progetto non vuole (nessun servizio Google); in alternativa si
  puo' mettere un'immagine propria in `/sdcard/linux/images.tar.gz` (solo build debuggable, vedi il README
  dell'app). `assets-x86_64/` contiene solo il disco `cidata.iso` (9 MB).
- **Peso**: l'APK e' piccolo (Compose, Material), ma con l'immagine Debian si arriva a diverse centinaia di MB sul
  disco; RAM del guest da assegnare (centinaia di MB almeno) oltre ad Android.
- **Licenza**: Apache 2.0 (AOSP). L'immagine Debian del guest ha le licenze di Debian (DFSG).
- **Sicurezza**: porta in piu' superficie di attacco (VM, vsock, port forwarding); da valutare.
- **Giudizio**: e' la scelta "ufficiale" ma la meno adatta a un'immagine minimale e senza Google: richiede
  virtualizzazione sul dispositivo (non provata sul Chuwi, N4120/Atom con VT-x da verificare), scarica da Google
  e porta dentro AVF. **Sconsigliata come terminale di base.**

## Opzione B — Termux come APK esterno
Non e' nell'immagine: si installa dal file manager (gate 4.3: l'installazione di un APK funziona) o da F-Droid.
- **Che cos'e'**: terminale con un suo ambiente di pacchetti (`pkg`, bash, ssh, vim, python...), emulatore e PTY
  nativi.
- **Compatibilita' con il nostro Android 17** (verificata sui sorgenti): Termux esegue binari dalla propria
  cartella dati. Questo funziona solo per app con `targetSdk` 26-28: `system/sepolicy/private/seapp_contexts`
  riga 214 assegna loro il dominio `untrusted_app_27`, che in `untrusted_app_27.te` ha
  `allow ... app_data_file:file execute_no_trans`. Le app con `targetSdk >= 29` perdono questo permesso. La
  variante di Termux per questo (build "apt-android-7") ha targetSdk 28; il blocco di installazione dei
  `targetSdk` vecchi parte da 24 (`PackageManagerService.MIN_INSTALLABLE_TARGET_SDK`, N con il flag
  `minTargetSdk24`), quindi l'APK si installa. **Non provato** da noi.
- **Peso**: APK per x86_64 dell'ordine di 30-100 MB **(da verificare)**; con i pacchetti scaricati dopo il primo
  avvio (richiede la rete e i repository di Termux, che non sono i nostri).
- **Licenza**: l'app Termux e' GPLv3; le librerie `terminal-emulator` e `terminal-view` sono sotto licenza
  piu' permissiva (Apache 2.0 per il codice derivato da Android Terminal Emulator) **(da verificare nel
  repository)**. I pacchetti dei repository hanno licenze varie.
- **Giudizio**: l'opzione piu' completa e a costo zero per noi, ma e' un componente esterno non compilato da noi,
  con aggiornamenti e repository di terzi, e fa uso di un trucco di compatibilita' (targetSdk 28). Va bene come
  strumento "per chi lo vuole" ma non come terminale di base dell'immagine.

## Opzione C — app terminale minima nostra
Un'app piccola in `app/terminale/` (stesso schema di `app/prova-esc/`, compilata con Soong), che mostra un
campo di testo con la shell di sistema `/system/bin/sh` (mksh):
- **Livello 1 (semplice, circa 300-500 righe)**: `ProcessBuilder("/system/bin/sh")` con uscita e ingresso
  collegati a una `TextView` e a un `EditText`. **Non e' un vero terminale**: niente PTY, quindi niente colori,
  niente `top`, niente editor a schermo intero, ctrl-C non funziona; vanno bene comandi semplici
  (`ls`, `cat`, `getprop`, `logcat`, `pm`). Si scrive in Java senza codice nativo; licenza nostra.
- **Livello 2 (terminale vero)**: aggiungere un PTY e un emulatore VT100. Si puo' ripartire dalle librerie
  `terminal-emulator`/`terminal-view` di Termux (se la licenza lo consente, **da verificare**) con un piccolo
  JNI per `forkpty`, oppure scrivere l'emulatore (lavoro di giorni). La app resta con `targetSdk` alto, quindi
  esegue solo i comandi di sistema (`/system/bin`), non binari scaricati: nessun conflitto con SELinux.
- **Peso**: pochi MB, nessuna dipendenza esterna, nessun download.
- **SELinux**: un'app normale che avvia `/system/bin/sh` e' permesso (`untrusted_app` ha
  `shell_exec:file rx_file_perms`); le possibilita' sono quelle di un'app normale (non e' una shell `adb`), cioe'
  vede solo i propri dati e `/sdcard`: **utile per diagnosi, non come strumento di amministrazione**.
- **Giudizio**: coerente con la filosofia del progetto (poco, nostro, senza terzi), ma e' lavoro da fare e, per un
  terminale vero, non banale.

## Opzione D — nessuna app, solo `adb shell`
- Costo zero, nessuna superficie in piu'. adb e' attivo in partenza (gate 4.3). Sul tablet si usa da un altro
  computer in rete (`adb connect`, o via USB). E' lo stato attuale.
- Limite: non c'e' modo di avere una shell sul tablet stesso senza un secondo computer.

## Confronto in breve

| | A. VmTerminalApp (AOSP) | B. Termux (APK esterno) | C. App nostra | D. solo adb |
|---|---|---|---|---|
| Nell'immagine | si, ma spenta | no | si | si (gia') |
| Shell sul tablet | si (Debian in VM) | si (suo ambiente) | si (mksh di sistema) | no |
| Rete/download | scarica da `dl.google.com` | repository di Termux | nessuno | nessuno |
| Richiede | KVM, AVF, `com.android.virt` | `targetSdk` 28 (`untrusted_app_27`) | niente di speciale | niente |
| Peso | centinaia di MB | 30-100 MB (da verificare) + pacchetti | pochi MB | 0 |
| Licenza | Apache 2.0 + Debian | GPLv3 (app) | nostra | - |
| Lavoro per noi | accendere AVF e provare (alto, esito incerto) | nessuno (provare) | basso (livello 1) o alto (2) | nessuno |
| Servizi Google | si (download) | no | no | no |

## Raccomandazione
1. **Subito**: tenere **D** (adb gia' attivo) e **non** includere A.
2. **Per chi vuole un terminale sul tablet senza altro lavoro**: **B (Termux)** come APK esterno, installato dal
   file manager; basta documentare la variante e provarla una volta sul Chuwi. Non entra nell'elenco dei
   pacchetti (non e' nell'immagine).
3. **Se si vuole un terminale "di base" dentro l'immagine**: **C livello 1** (shell di sistema in una finestra),
   da aggiungere come app ad hoc alla 4.6 con gate proprio. Costo basso, coerente con il progetto, ma limitato:
   non e' un terminale completo.

Decisioni che servono all'utente: (a) se un terminale deve essere nell'immagine (C) o basta B/D; (b) in caso di C,
se accontentarsi del livello 1 (senza PTY). Aggiungere un'app all'immagine e' una modifica dell'elenco dei pacchetti
(`device/pacchetti/`), che e' una decisione sua: non e' stata toccata.
