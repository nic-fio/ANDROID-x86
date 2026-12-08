export const meta = {
  name: 'rete-anti-regressione',
  description: 'Rete anti-regressione: controlla nella versione candidata che ogni problema risolto di PROBLEMI.md resti risolto, verifica i sospetti in modo avversario',
  whenToUse: 'Prima di preparare un\'immagine definitiva per i tablet (CHUWI-ANDROID)',
  phases: [
    { title: 'Controllo', detail: 'agenti per aree del catalogo + un agente sulle modifiche' },
    { title: 'Verifica', detail: 'due scettici indipendenti per ogni sospetto' },
  ],
}

const A = args || {}
const WT = A.worktree || '/media/CHUWI-ANDROID/lavoro/integrazione-37/progetto'
const BASE = A.base || 'integrazione-36'
const CAND = A.candidato || 'integrazione-37'

const GRUPPI = [
  { nome: 'avvio-kernel', aree: ['AVV', 'KER'] },
  { nome: 'live-wifi-bt', aree: ['LIV', 'WIF', 'BLU'] },
  { nome: 'grafica-sensori-batteria', aree: ['GRA', 'SEN', 'BAT'] },
  { nome: 'tocco-sospensione-audio', aree: ['TOC', 'SOS', 'AUD'] },
  { nome: 'fotocamere', aree: ['FOT'] },
  { nome: 'app-sicurezza-altro', aree: ['APP', 'SIC', 'COM', 'ALT'] },
  { nome: 'selinux', aree: ['SEL'] },
  { nome: 'compilazione-server-strumenti', aree: ['CMP', 'SRV', 'STR'] },
]

const SOSPETTI = {
  type: 'object',
  properties: {
    schede_controllate: { type: 'integer' },
    schede_saltate: { type: 'array', items: { type: 'string' }, description: 'codici non controllabili sul sorgente (solo hardware, solo storia) con motivo breve' },
    sospetti: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          codice: { type: 'string' },
          titolo: { type: 'string' },
          tipo: { type: 'string', enum: ['correzione-mancante', 'correzione-alterata', 'rischio-da-modifica', 'regola-violata'] },
          file: { type: 'string' },
          dettaglio: { type: 'string', description: 'cosa diceva la soluzione, cosa c\'e\' ora, perche\' potrebbe riaprire il problema' },
          prova: { type: 'string', description: 'righe esatte o comandi git/grep con il loro esito' },
          gravita: { type: 'string', enum: ['alta', 'media', 'bassa'] },
        },
        required: ['codice', 'tipo', 'file', 'dettaglio', 'prova', 'gravita'],
      },
    },
  },
  required: ['schede_controllate', 'sospetti'],
}

const VERDETTO = {
  type: 'object',
  properties: {
    smentito: { type: 'boolean' },
    motivo: { type: 'string' },
    prova: { type: 'string' },
  },
  required: ['smentito', 'motivo'],
}

const COMUNE = `Progetto CHUWI-ANDROID. Versione candidata: ramo ${CAND}, worktree ${WT} (leggi SOLO da li' e dai sorgenti AOSP in /media/CHUWI-ANDROID/aosp, in sola lettura; NON usare /media/CHUWI-ANDROID/aosp/vendor/chuwiandroid ne' aosp/out, che una build sta riscrivendo). Ultima versione provata sui tablet: ${BASE}. Non modificare nulla, non lanciare build, VM, sincronizza.sh o prove; puoi usare git (log, show, diff, grep) e grep/find.`

phase('Controllo')
const lavori = [
  ...GRUPPI.map(g => ({ tipo: 'aree', ...g })),
  { tipo: 'modifiche', nome: 'modifiche' },
]

const risultati = await pipeline(lavori,
  l => l.tipo === 'aree'
    ? agent(`${COMUNE}
Compito: rete anti-regressione per le aree ${l.aree.join(', ')} di ${WT}/PROBLEMI.md.
Per OGNI scheda di quelle aree con Stato risolto/aggirato/corretto (salta quelle solo storiche o "Unita a"): leggi Causa e Soluzione, individua l'elemento concreto che la tiene risolta (file, riga di configurazione, voce di file_contexts/sepolicy, patch in patch-aosp/ o kernel/patch/, overlay, proprieta', parametro di modulo, script di prova) e verifica nel candidato che esista ancora e dica ancora la stessa cosa (grep/git show ${CAND}:percorso). Controlla anche se \`git diff ${BASE} ${CAND}\` tocca quei file o comportamenti e potrebbe riaprire il problema, e se le "Regole per altri dispositivi" in fondo al file collegate a quelle schede sono violate dalle modifiche nuove.
Segnala come sospetto solo cio' che hai controllato con una prova concreta (righe, comando ed esito). Se una soluzione e' verificabile solo sull'hardware, mettila in schede_saltate. Sii preciso: un elemento spostato o rinominato ma equivalente NON e' un sospetto.`,
      { label: `aree:${l.nome}`, phase: 'Controllo', schema: SOSPETTI })
    : agent(`${COMUNE}
Compito: rete anti-regressione dal lato delle modifiche. Elenca \`git diff --stat ${BASE} ${CAND}\` e leggi ogni modifica (git diff). Per ciascun file o comportamento cambiato cerca in ${WT}/PROBLEMI.md (grep per nome di file, componente, proprieta', percorso sysfs, pacchetto) le schede risolte che potrebbe riaprire e le "Regole per altri dispositivi" che potrebbe violare (es. overlay senza targetName giusto WIF-01; etichette sysfs troppo larghe; dontaudit larghi; pacchetti fuori da elenco-approvato; valori legati a un modello; patch AOSP non applicabili con -F0; script senza bit di esecuzione; prove che dipendono da file mancanti nei prodotti copiati). Considera anche cio' che e' stato TOLTO (revert delle icone Kora: rimasti riferimenti? componente launcher di applica-patch vuoto?).
Segnala come sospetto solo cio' che hai controllato con una prova concreta. In codice metti il codice della scheda minacciata (o "NUOVO" se e' un difetto senza scheda).`,
      { label: 'modifiche', phase: 'Controllo', schema: SOSPETTI }),
  (r, l) => {
    if (!r) return []
    return (r.sospetti || []).map(s => ({ ...s, origine: l.nome, controllate: r.schede_controllate, saltate: r.schede_saltate || [] }))
  },
  sospetti => parallel(sospetti.map(s => () =>
    parallel([0, 1].map(i => () => agent(`${COMUNE}
Sei uno scettico indipendente (${i === 0 ? 'lente: il codice e i file del candidato' : 'lente: storia git e comportamento reale di Android/kernel'}). Un controllo anti-regressione sostiene:
scheda ${s.codice} (${s.titolo || ''}), tipo ${s.tipo}, gravita' ${s.gravita}, file ${s.file}
dettaglio: ${s.dettaglio}
prova portata: ${s.prova}
Cerca di SMENTIRLO: ricontrolla tu stesso nel candidato (la correzione e' altrove? e' equivalente? il problema non puo' ripresentarsi per un motivo concreto?). smentito=true solo se trovi una prova concreta che non e' una regressione; se non riesci a smentirlo, smentito=false.`,
      { label: `verifica:${s.codice}:${i}`, phase: 'Verifica', schema: VERDETTO })))
      .then(v => ({ ...s, verdetti: v.filter(Boolean) }))
  )),
)

const tutti = risultati.filter(Boolean).flat().filter(Boolean)
const confermati = tutti.filter(s => s.verdetti.length && s.verdetti.every(v => !v.smentito))
const dubbi = tutti.filter(s => s.verdetti.some(v => !v.smentito) && !s.verdetti.every(v => !v.smentito))
const smentiti = tutti.filter(s => s.verdetti.length && s.verdetti.every(v => v.smentito))
log(`sospetti: ${tutti.length}; confermati: ${confermati.length}; dubbi: ${dubbi.length}; smentiti: ${smentiti.length}`)
return {
  base: BASE, candidato: CAND,
  confermati: confermati.map(s => ({ codice: s.codice, tipo: s.tipo, gravita: s.gravita, file: s.file, dettaglio: s.dettaglio, prova: s.prova, origine: s.origine, verdetti: s.verdetti })),
  dubbi: dubbi.map(s => ({ codice: s.codice, tipo: s.tipo, gravita: s.gravita, file: s.file, dettaglio: s.dettaglio, verdetti: s.verdetti })),
  smentiti: smentiti.map(s => ({ codice: s.codice, motivo: s.verdetti.map(v => v.motivo).join(' | ') })),
}
