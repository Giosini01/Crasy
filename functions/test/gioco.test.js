'use strict';

// Il gioco: traguardi, XP e livelli. Qui si prova la logica senza database:
// chi conta cosa, quando un premio si da', e che non si dia mai due volte.
//
// Le sfide del giorno sono state tolte il 29 novembre 2026: le prove qui sotto
// controllano anche che non tornino da una configurazione vecchia.

const test = require('node:test');
const assert = require('node:assert/strict');

const g = require('../gioco_regole');

const REGOLE = g.valida(require('../dati/gioco.json'));
const OGGI = '2026-12-02';
const DOMANI = '2026-12-03';

/** Regole piccole e prevedibili. */
const PICCOLE = g.valida({
  permanenti: [
    { id: 'due_foto', titolo: 'Due foto', descrizione: 'x', metrica: 'foto', obiettivo: 2, xp: 50 },
    { id: 'serie_tre', titolo: 'Serie', descrizione: 'x', metrica: 'serieRecord', obiettivo: 3, xp: 40 },
  ],
  livelli: [
    { nome: 'Novizio', xp: 0 },
    { nome: 'Curioso', xp: 50 },
    { nome: 'Attivo', xp: 200 },
  ],
});

/** Un fatto, come lo passa il server: con la sua chiave e il suo foglio. */
function fatto(stato, eventi, { chiave, metrica, attivo = true, oggi = OGGI, regole = PICCOLE }) {
  const decisione = g.decidi(eventi[chiave] || null, attivo, oggi);

  if (!decisione.delta) {
    return { stato, premi: [] };
  }

  eventi[chiave] = decisione.evento;

  return g.applica({ stato, regole, uid: 'anna', oggi, metrica, delta: decisione.delta, contaOggi: decisione.contaOggi, adesso: 1 });
}

test('le regole di partenza sono valide, e quelle scritte male no', () => {
  assert.equal(REGOLE.livelli.length, 8);
  assert.equal(REGOLE.livelli[0].xp, 0);
  assert.equal(REGOLE.giornaliere, undefined, 'le sfide del giorno non ci sono piu\'');
  assert.ok(REGOLE.permanenti.length >= 10);

  const rotte = [
    [{ ...require('../dati/gioco.json'), livelli: [{ nome: 'A', xp: 0 }, { nome: 'B', xp: 0 }] }, /piu' XP/],
    [{ ...require('../dati/gioco.json'), permanenti: [{ id: 'x1', titolo: 'X', descrizione: 'x', metrica: 'inventata', obiettivo: 1, xp: 1 }] }, /non esiste/],
    [{ ...require('../dati/gioco.json'), permanenti: [
      { id: 'xx', titolo: 'X', descrizione: 'x', metrica: 'foto', obiettivo: 1, xp: 1 },
      { id: 'xx', titolo: 'Y', descrizione: 'y', metrica: 'foto', obiettivo: 2, xp: 1 },
    ] }, /due volte/],
    [{ ...require('../dati/gioco.json'), permanenti: [{ id: 'xy', titolo: 'X', descrizione: 'x', metrica: 'foto', obiettivo: 1, xp: 999999 }] }, /xp/],
  ];

  for (const [regole, errore] of rotte) {
    assert.throws(() => g.valida(regole), errore);
  }
});

test('le sfide del giorno scritte in una configurazione vecchia si ignorano', () => {
  const vecchie = g.valida({
    ...require('../dati/gioco.json'),
    giornaliere: {
      quante: 4,
      elenco: [{ id: 'una_foto', gruppo: 'foto', titolo: 'Una foto', descrizione: 'x', metrica: 'foto', obiettivo: 1, xp: 20 }],
    },
  });

  assert.equal(vecchie.giornaliere, undefined);

  // E una foto non da' piu' i venti XP della sfida del giorno.
  const esito = g.applica({ stato: g.statoIniziale(), regole: vecchie, uid: 'anna', oggi: OGGI, metrica: 'foto', delta: 1 });

  assert.deepEqual(esito.premi, []);
  assert.equal(esito.stato.xp, 0);
  assert.deepEqual(esito.stato.oggi.scelte, []);
});

test('un traguardo da XP una volta sola', () => {
  const eventi = {};
  let stato = g.statoIniziale();
  let esito = fatto(stato, eventi, { chiave: 'foto_g1', metrica: 'foto' });

  assert.equal(esito.premi.length, 0, 'una foto non basta per due');
  stato = esito.stato;

  // Lo stesso fatto che arriva di nuovo (il server riprova): niente.
  esito = fatto(stato, eventi, { chiave: 'foto_g1', metrica: 'foto' });
  assert.equal(esito.premi.length, 0);
  assert.equal((esito.stato || stato).contatori.foto, 1);

  // Una seconda foto in un'altra gara: arriva il traguardo, una volta per sempre.
  esito = fatto(stato, eventi, { chiave: 'foto_g2', metrica: 'foto' });
  assert.deepEqual(esito.premi.map((p) => p.chiave), ['p_due_foto']);
  assert.equal(esito.stato.xp, 50);
  assert.equal(esito.stato.sfideCompletate, 1);
  stato = esito.stato;

  // Una terza: nessun premio nuovo.
  esito = fatto(stato, eventi, { chiave: 'foto_g3', metrica: 'foto' });
  assert.equal(esito.premi.length, 0);
  assert.equal(esito.stato.xp, 50);
});

test('una fiamma tolta e rimessa non conta due volte, ne oggi ne domani', () => {
  const eventi = {};
  let stato = g.statoIniziale();

  for (const foto of ['f1', 'f2']) {
    stato = fatto(stato, eventi, { chiave: `fiamma_${foto}`, metrica: 'fiammeDate' }).stato;
  }

  assert.equal(stato.contatori.fiammeDate, 2);

  // Togliere e rimettere la stessa fiamma: il conto torna dov'era.
  stato = fatto(stato, eventi, { chiave: 'fiamma_f2', metrica: 'fiammeDate', attivo: false }).stato;
  assert.equal(stato.contatori.fiammeDate, 1);
  stato = fatto(stato, eventi, { chiave: 'fiamma_f2', metrica: 'fiammeDate' }).stato;
  assert.equal(stato.contatori.fiammeDate, 2);

  // Il giorno dopo, lo stesso giro: il totale resta giusto.
  stato = fatto(stato, eventi, { chiave: 'fiamma_f2', metrica: 'fiammeDate', attivo: false, oggi: DOMANI }).stato;
  stato = fatto(stato, eventi, { chiave: 'fiamma_f2', metrica: 'fiammeDate', oggi: DOMANI }).stato;
  assert.equal(stato.giorno, DOMANI);
  assert.equal(stato.contatori.fiammeDate, 2, 'il totale resta giusto');
});

test('al cambio di giorno non arriva nessuna sfida del giorno, e i traguardi restano', () => {
  const eventi = {};
  const stato = fatto(g.statoIniziale(), eventi, { chiave: 'foto_g1', metrica: 'foto' }).stato;

  assert.deepEqual(stato.oggi.scelte, []);

  // Una settimana senza aprire l'app: arriva solo il traguardo.
  const fra = '2026-12-09';
  const esito = fatto(stato, eventi, { chiave: 'foto_g2', metrica: 'foto', oggi: fra });

  assert.equal(esito.stato.giorno, fra);
  assert.deepEqual(esito.stato.oggi.scelte, []);
  assert.deepEqual(esito.premi.map((p) => p.chiave), ['p_due_foto']);
  assert.equal(esito.stato.contatori.foto, 2);
});

test('un traguardo fatto resta fatto anche se il conto poi scende', () => {
  const eventi = {};
  let stato = fatto(g.statoIniziale(), eventi, { chiave: 'foto_g1', metrica: 'foto' }).stato;

  stato = fatto(stato, eventi, { chiave: 'foto_g2', metrica: 'foto' }).stato;
  assert.ok(stato.completate.due_foto);

  stato = fatto(stato, eventi, { chiave: 'foto_g2', metrica: 'foto', attivo: false }).stato;

  assert.equal(stato.contatori.foto, 1);
  assert.ok(stato.completate.due_foto);
  assert.equal(stato.xp, 50);

  // E rimandarla non rida' i punti.
  const esito = fatto(stato, eventi, { chiave: 'foto_g2', metrica: 'foto' });

  assert.equal(esito.premi.length, 0);
});

test('il livello sale con gli XP, e dice quanto manca al prossimo', () => {
  assert.deepEqual(g.livelloDi(0, REGOLE.livelli), { numero: 1, nome: 'Novizio', xpDa: 0, xpA: 100, progresso: 0 });
  assert.equal(g.livelloDi(150, REGOLE.livelli).numero, 2);
  assert.equal(g.livelloDi(150, REGOLE.livelli).progresso, 0.25);
  assert.equal(g.livelloDi(12000, REGOLE.livelli).xpA, null);
  assert.equal(g.livelloDi(99999, REGOLE.livelli).nome, 'Leggenda');

  // Il traguardo delle due foto (50) porta a Curioso.
  const eventi = {};
  const stato = fatto(g.statoIniziale(), eventi, { chiave: 'foto_g1', metrica: 'foto' }).stato;
  const esito = fatto(stato, eventi, { chiave: 'foto_g2', metrica: 'foto' });

  assert.equal(esito.livelloPrima, 1);
  assert.equal(esito.livelloDopo, 2);
  assert.equal(esito.stato.livello, 2);
});

test('il record della serie vale il massimo, e il traguardo arriva una volta', () => {
  let esito = g.applica({ stato: g.statoIniziale(), regole: PICCOLE, uid: 'anna', oggi: OGGI, metrica: 'serieRecord', valore: 2 });

  assert.equal(esito.premi.length, 0);
  esito = g.applica({ stato: esito.stato, regole: PICCOLE, uid: 'anna', oggi: OGGI, metrica: 'serieRecord', valore: 3 });
  assert.deepEqual(esito.premi.map((p) => p.chiave), ['p_serie_tre']);

  // Una serie che si rompe e riparte da uno non abbassa il record.
  esito = g.applica({ stato: esito.stato, regole: PICCOLE, uid: 'anna', oggi: OGGI, metrica: 'serieRecord', valore: 1 });
  assert.equal(esito.stato.contatori.serieRecord, 3);
  assert.equal(esito.premi.length, 0);
});

test('il primo arrivo di un fatto conta oggi, il ritorno solo se era di oggi', () => {
  assert.deepEqual(g.decidi(null, true, OGGI), { delta: 1, contaOggi: true, evento: { attivo: true, giorno: OGGI } });
  assert.deepEqual(g.decidi({ attivo: true, giorno: OGGI }, true, OGGI), { delta: 0 });
  assert.deepEqual(g.decidi(null, false, OGGI), { delta: 0 });
  assert.deepEqual(g.decidi({ attivo: true, giorno: OGGI }, false, DOMANI), { delta: -1, contaOggi: false, evento: { attivo: false, giorno: OGGI } });
  assert.deepEqual(g.decidi({ attivo: false, giorno: OGGI }, true, DOMANI), { delta: 1, contaOggi: false, evento: { attivo: true, giorno: OGGI } });
});
