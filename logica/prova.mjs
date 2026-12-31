// Prova il bundle fuori dall'iPhone: stesso `Nativo` di Logica.swift, in memoria.
//   node ios/logica/prova.mjs
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const qui = path.dirname(fileURLToPath(import.meta.url));
const memoria = new Map();
const timer = new Map();
let prossimo = 1;
const log = [];

const Nativo = {
  leggi: (k) => memoria.get(k),
  scrivi: (k, v) => memoria.set(k, v),
  togli: (k) => memoria.delete(k),
  chiavi: () => JSON.stringify([...memoria.keys()]),
  log: (t) => log.push(t),
  avviso: (t, tipo) => log.push(`avviso ${tipo}: ${t}`),
  copia: () => {},
  uuid: () => crypto.randomUUID(),
  token: () => null,
  utente: () => null, // senza utente: i canali restano spenti, i dati sono solo locali
  configurazione: (k) => (k === 'url' ? 'https://esempio.invalid' : 'chiave'),
  datiCambiati: () => log.push('dati cambiati'),
  tabella: () => '[]',
  scriviRighe: () => {},
  timer: (ms, ripeti, fn) => {
    const id = prossimo++;
    timer.set(id, (ripeti ? setInterval : setTimeout)(fn, ms));
    return id;
  },
  fermaTimer: (id) => {
    clearTimeout(timer.get(id));
    timer.delete(id);
  },
  fetch: (_u, _m, _h, _c, fatto) => fatto(200, '[]', null),
};

const ambiente = { Nativo, Intl, Date, Math, JSON, Promise, Uint8Array, DataView, Int32Array };
ambiente.globalThis = ambiente;
const ctx = vm.createContext(ambiente);
vm.runInContext(readFileSync(path.join(qui, '../Life/Risorse/logica.js'), 'utf8'), ctx);

const chiama = (p, ...a) => {
  const r = JSON.parse(ambiente.__chiama(p, JSON.stringify(a)));
  if (r.errore) throw new Error(`${p}: ${r.errore}`);
  return r.ok;
};

let errori = 0;
const prova = (nome, f) => {
  try {
    const r = f();
    console.log(`ok  ${nome}: ${JSON.stringify(r)?.slice(0, 110)}`);
  } catch (e) {
    errori++;
    console.log(`NO  ${nome}: ${e.message}`);
  }
};

ambiente.__avvia();
prova('parser', () => chiama('parser.parseTask', 'chiamare Luca domani alle 15 !2', {}));
prova('ricorrenze', () => chiama('ricorrenze.describeRrule', 'FREQ=WEEKLY;BYDAY=MO'));
prova('home.oggi', () => Object.keys(chiama('home.oggi')));
prova('home.quadro', () => chiama('home.quadro').verdetto);
prova('finanze: pocket', () => chiama('finanze.calcolo.pocketConSaldi').length);
prova('finanze: cosa sposto', () => chiama('finanze.consigliere.pianoAdesso').piano.mosse.length);
prova('finanze: il quadro del ciclo', () => chiama('finanze.notato.quadroCiclo', chiama('finanze.calcolo.cicloDi')).giorni);
prova('finanze: cosa ho notato', () => chiama('finanze.notato.notato', chiama('finanze.calcolo.cicloDi')).length);
prova('finanze: per giorno della settimana', () => chiama('finanze.notato.perGiornoSettimana').media.length);
prova('finanze: categorie', () => chiama('finanze.notato.categorieConfronto', chiama('finanze.calcolo.cicloDi')).length);
prova('finanze: avvisi', () => chiama('finanze.consigliere.avvisiQualita').length);
prova('finanze: ricarica', () => chiama('finanze.calcolo.finoAllaRicarica').giorni);
prova('finanze: stipendio', () => chiama('finanze.stipendio.stipendioAtteso').importo);
prova('finanze: senza importo vale l’ultimo stipendio registrato', () => {
  chiama('finanze.dati.salvaMovimento', { id: 'm_stip', data: '2026-01-22', tipo: 'in', imp: 123400, nota: 'Stipendio', stip: true, cat: null, sub: null, rif: null, ecc: false, pocket: 'principale', pocketTo: null });
  const v = chiama('finanze.stipendio.stipendioAtteso').importo;
  chiama('finanze.dati.eliminaMovimento', 'm_stip');
  if (v !== 123400) throw new Error(String(v));
  return v;
});
prova('finanze: un ricorrente pagato esce dai prossimi giorni', () => {
  const oggi = chiama('ui.oggiISO');
  chiama('finanze.dati.salvaRicorrente', { id: 'r_prova', nome: 'Prova', imp: 3399, cat: 'fisse', pocket: 'fisse', tipo: 'fissa', cadenza: 'mensile', giorno: Number(oggi.slice(8)), attivo: true });
  const voci = () => chiama('finanze.piano.inArrivoDiviso', 14, oggi).prima.voci.filter((v) => v.id === 'r_prova');
  const prima = voci();
  if (prima.length !== 1) throw new Error(`prima ${prima.length}`);
  chiama('finanze.dati.segnaScadenzaPagata', 'r_prova', prima[0].quando);
  if (voci().length) throw new Error('resta in lista');
  chiama('finanze.dati.eliminaRicorrente', 'r_prova');
  return prima[0].quando;
});
prova('finanze: il travaso segue lo stipendio aggiornato', () => {
  const data = chiama('finanze.calcolo.prossimoStipendio', chiama('ui.oggiISO'));
  const ultimo = (r) => r.righe[r.righe.length - 1].imp;
  chiama('finanze.ponte.meta', ['config', 'importoStipendio'], 200000);
  const prima = ultimo(chiama('finanze.paga.travasiPaga', data));
  chiama('finanze.ponte.meta', ['config', 'importoStipendio'], 210000);
  const dopo = ultimo(chiama('finanze.paga.travasiPaga', data));
  chiama('finanze.ponte.meta', ['config', 'importiStipendio', data], 230000);
  const soloQuesto = ultimo(chiama('finanze.paga.travasiPaga', data));
  if (dopo - prima !== 10000 || soloQuesto - dopo !== 20000) throw new Error(`${prima} ${dopo} ${soloQuesto}`);
  return { prima, dopo, soloQuesto };
});
prova('finanze: nuovo movimento', () => {
  chiama('finanze.dati.salvaMovimento', { id: 'm_prova', data: chiama('ui.oggiISO'), tipo: 'out', imp: 1250, nota: 'Prova', cat: null, sub: null, rif: null, ecc: false, pocket: 'principale', pocketTo: null });
  return chiama('finanze.dati.movimentiVivi').length;
});
prova('abitudini: giornata', () => chiama('abitudini.calcolo.giornataOggi'));
prova('allenamenti: test', () => [chiama('allenamenti.dati.dataTest'), chiama('allenamenti.calcolo.giorniRimasti')]);
prova('allenamenti: analisi', () => chiama('allenamenti.analisi.limitiZone'));
prova('mobilita: sessione', () => chiama('mobilita.sessione.oggiISO'));
prova('pasti: bersagli', () => chiama('pasti.calcolo.bersagli'));
prova('persistenza', () => [...memoria.keys()].filter((k) => k.startsWith('atlas.')));
console.log(log.filter((l) => l.includes('errore')).slice(0, 10).join('\n'));
// Sezione: organico, un'assenza dalle 11:55 alle 13:30, il messaggio delle 07:15
prova('sezione: aggiungi', () => {
  chiama('sezione.dati.aggiungiPax', [{ grado: 'S.Ten.', cognome: 'ROSSI', nome: 'Mario' }, { grado: 'S.Ten.', cognome: "D'ESEMPIO", nome: 'Luca' }]);
  return chiama('sezione.dati.organico').length;
});
prova('sezione: fascia oraria', () => {
  const [p] = chiama('sezione.dati.organico');
  const g = chiama('ui.oggiISO');
  chiama('sezione.dati.impostaStato', p.id, g, 'A', { motivo: 'Altra attività', frase: 'impegnato in altra attività', oraDal: '11:55', oraAl: '13:30', al: g });
  const alle12 = chiama('sezione.dati.forza', g, 12 * 60).assenti.length;
  const alle10 = chiama('sezione.dati.forza', g, 10 * 60).assenti.length;
  if (alle12 !== 1 || alle10 !== 0) throw new Error(`assenti alle 12 ${alle12}, alle 10 ${alle10}`);
  return { alle12, alle10 };
});
prova('sezione: messaggio', () => {
  const m = chiama('sezione.dati.messaggio', chiama('ui.oggiISO'));
  if (!m.includes('Forza presente della sezione: 1 Ufficiale Frequentatore') || !m.includes('ROSSI Mario impegnato in altra attività dalle 11:55 alle 13:30')) throw new Error(m);
  return m.split(String.fromCharCode(10)).slice(9, 11);
});

prova('rank: prova fisica col voto, senza tempo', () => {
  const d = chiama('rank.dati.provaVuota', 'fisica');
  chiama('rank.dati.salvaProva', { ...d, titolo: 'Valutazione 5km', data: '2026-10-01' });
  chiama('rank.registra', d.id, 27, '');
  const q = chiama('rank.quadro');
  if (q.fisiche.media !== 27 || !q.ciSonoFisiche) throw new Error(JSON.stringify(q.fisiche));
  chiama('rank.obiettivo', 27);
  return { media: q.fisiche.media, inArrivo: q.inArrivo.length, obiettivo: chiama('rank.quadro').obiettivo };
});

prova('rank: On track e avanzamento', () => {
  const oggi = chiama('ui.oggiISO');
  const d = chiama('rank.dati.provaVuota', 'accertamento');
  const giorno = chiama('rank.ot.piu', oggi, 6);
  chiama('rank.dati.salvaProva', { ...d, titolo: 'Prova motore', data: giorno, unitaTotali: 40, obiettivo: '30' });
  chiama('rank.avanza', d.id, 5);
  const r = chiama('rank.quadro').ontrack.find((x) => x.id === d.id);
  if (!r || r.fatteOggi !== 5 || !r.frase.startsWith('Per arrivare a 30')) throw new Error(JSON.stringify(r));
  const n = chiama('rank.notifiche');
  if (!Array.isArray(n) || n.length > 4) throw new Error(JSON.stringify(n));
  return { stato: r.nomeStato, oggi: `${r.fatteOggi}/${r.richiesto}`, notifiche: n.length };
});

prova('finanze: il saldo dei pocket conta anche i movimenti retrodatati registrati dopo la correzione', () => {
  const oggi = chiama('ui.oggiISO');
  const ieri = chiama('ui.piuGiorni', oggi, -1);
  const due = chiama('ui.piuGiorni', oggi, -2);
  const saldo = () => chiama('finanze.calcolo.saldoPocket', 'contanti');
  // una spesa vecchia, registrata PRIMA della correzione: il saldo scritto a mano la conosce già
  chiama('finanze.dati.salvaMovimento', { id: 'm_vecchio', data: due, tipo: 'out', imp: 999, nota: 'vecchia', cat: null, sub: null, pocket: 'contanti', pocketTo: null });
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 5); // (nella realtà fra un passo e l'altro passano secondi)
  // correggi a mano: «in contanti ho 50 €»
  chiama('finanze.dati.riancoraPocket', 'contanti', 5000 - chiama('finanze.calcolo.deltaPocket', 'contanti', oggi), oggi);
  const dopoCorrezione = saldo();
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 5); // (nella realtà fra un passo e l'altro passano secondi)
  // la sera segni il gasolio del giorno prima: deve scalare
  chiama('finanze.dati.salvaMovimento', { id: 'm_gasolio', data: ieri, tipo: 'out', imp: 5000, nota: 'gasolio', cat: null, sub: null, pocket: 'contanti', pocketTo: null });
  const dopoGasolio = saldo();
  // e oggi spendi altri 20: si va sotto
  chiama('finanze.dati.salvaMovimento', { id: 'm_oggi', data: oggi, tipo: 'out', imp: 2000, nota: 'spesa', cat: null, sub: null, pocket: 'contanti', pocketTo: null });
  const sotto = saldo();
  // poi un rimborso datato due giorni fa: sistema il pocket da solo
  chiama('finanze.dati.salvaMovimento', { id: 'm_rimborso', data: due, tipo: 'in', imp: 7000, nota: 'rimborso', cat: null, sub: null, pocket: 'contanti', pocketTo: null });
  const finale = saldo();
  if (dopoCorrezione !== 5000 || dopoGasolio !== 0 || sotto !== -2000 || finale !== 5000) throw new Error(JSON.stringify({ dopoCorrezione, dopoGasolio, sotto, finale }));
  return { dopoCorrezione, dopoGasolio, sotto, finale };
});

console.log(errori ? `${errori} prove fallite` : 'tutte le prove passate');
process.exit(errori ? 1 : 0);
