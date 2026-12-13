'use strict';

// I guadagni di un periodo e i conti del fondo, senza database.

const test = require('node:test');
const assert = require('node:assert/strict');

const g = require('../guadagni_regole');
const { contiDelFondo } = require('../calendario_del_fondo');

const ORA = 60 * 60 * 1000;
// Domenica 6 dicembre 2026, 15:00 in Italia.
const ADESSO = Date.UTC(2026, 11, 6, 14);
const IERI = ADESSO - 24 * ORA;

test('i periodi pronti, in Italia', () => {
  assert.deepEqual(g.periodoPronto('oggi', ADESSO), { da: '2026-12-06', a: '2026-12-06' });
  assert.deepEqual(g.periodoPronto('settimana', ADESSO), { da: '2026-11-30', a: '2026-12-06' });
  assert.deepEqual(g.periodoPronto('mese', ADESSO), { da: '2026-12-01', a: '2026-12-06' });
  assert.deepEqual(g.periodoPronto('anno', ADESSO), { da: '2026-01-01', a: '2026-12-06' });
  assert.equal(g.periodoPronto('boh', ADESSO), null);
  assert.deepEqual(g.giorniFra('2026-10-24', '2026-10-27'), ['2026-10-24', '2026-10-25', '2026-10-26', '2026-10-27']);
  // Mezzanotte e mezza del 6 dicembre in Italia e' ancora il 5 a Londra.
  assert.equal(g.giornoDi(Date.UTC(2026, 11, 5, 23, 30)), '2026-12-06');
});

test('stripe sta a parte: il netto e\' quello che resta dopo di lui', () => {
  // Una missione da 2 euro pagata 2,29: vincitore 1,80, Stripe 0,28, a CRASY 0,21
  // dopo Stripe. Prima di Stripe CRASY ha trattenuto 0,49: le spese di incasso pagate
  // da chi lancia coprono la commissione.
  const r = g.riepilogo({
    da: '2026-12-05',
    a: '2026-12-06',
    adesso: ADESSO,
    righe: [
      { quando: IERI, cosa: 'Missione', stripe: 28, tuo: 21, stato: 'pagata al vincitore' },
      { quando: ADESSO - ORA, cosa: 'Mancia', stripe: 40, tuo: 960, stato: 'incassata' },
      // Una ricarica del fondo: non e' guadagno.
      { quando: ADESSO - ORA, cosa: 'Altro', stripe: 99, tuo: 0, stato: 'non e\' guadagno' },
    ],
    movimenti: [
      { quando: ADESSO - 2 * ORA, voce: 'speseDiPrelievo', amount: 100, fee: 0 },
      { quando: ADESSO - 2 * ORA, voce: 'spesa', amount: -200, fee: 0 },
    ],
  });

  assert.equal(r.giorni, 2);
  assert.equal(r.totali.trattenutoMissioni, 49);
  assert.equal(r.totali.mance, 1000);
  assert.equal(r.totali.speseDiPrelievo, 100);
  assert.equal(r.totali.trattenuto, 1149);
  assert.equal(r.totali.stripe, 28 + 40 + 200);
  assert.equal(r.totali.stripeIncassi, 28 + 40);
  assert.equal(r.totali.stripeAltro, 200);
  assert.equal(r.totali.netto, 1149 - 268);
  // I giorni dal piu' recente.
  assert.deepEqual(r.perGiorno.map((x) => x.giorno), ['2026-12-06', '2026-12-05']);
  assert.equal(r.perGiorno[1].trattenuto, 49);
});

test('i servizi escono dal portafoglio: AI, Google e spese fisse per giorno', () => {
  const r = g.riepilogo({
    da: '2026-12-05',
    a: '2026-12-06',
    adesso: ADESSO,
    ai: [{ giorno: '2026-12-06', dollari: 0.5 }],
    cambio: 0.9,
    google: { alGiorno: 10 },
    fisse: [
      { nome: 'Apple', cents: 9900, ogni: 'anno' },
      { nome: 'Commercialista', cents: 3000, ogni: 'mese' },
      { nome: 'Dominio', cents: 1500, ogni: 'una', quando: '2026-12-05' },
    ],
  });

  assert.equal(r.totali.ai, 45);
  assert.equal(r.totali.google, 20);
  // Apple 99/365 al giorno, commercialista 30/30, dominio tutto il 5.
  assert.equal(r.totali.fisse, Math.round(2 * (9900 / 365) + 2 * 100 + 1500));
  assert.equal(r.totali.servizi, r.totali.ai + r.totali.google + r.totali.fisse);
  // Voce per voce, dalla piu' pesante.
  assert.deepEqual(r.totali.fisseVoci.map((v) => v.nome), ['Dominio', 'Commercialista', 'Apple']);
  assert.equal(r.totali.fisseVoci[0].cents, 1500);
  assert.equal(r.totali.risultato, -r.totali.servizi);
  assert.equal(r.googleStimato, true);
});

test('le missioni lanciate si contano una volta, per strada di pagamento', () => {
  const r = g.riepilogo({
    da: '2026-12-06',
    a: '2026-12-06',
    adesso: ADESSO,
    pagamenti: [
      { at: ADESSO - ORA, source: 'card', amountCents: -500, challengeId: 'a' },
      { at: ADESSO - ORA, source: 'card', amountCents: -500, challengeId: 'a' },
      { at: ADESSO - ORA, source: 'wallet', amountCents: -200, challengeId: 'b' },
      { at: ADESSO - ORA, source: 'fondo', amountCents: -150, challengeId: 'c' },
      // Fuori dal periodo.
      { at: IERI, source: 'card', amountCents: -900, challengeId: 'd' },
    ],
    rimborsi: [{ at: ADESSO - ORA, challengeId: 'b' }],
  });

  assert.equal(r.totali.missioni, 3);
  assert.equal(r.totali.dallaCarta, 1);
  assert.equal(r.totali.dalPortafoglio, 1);
  assert.equal(r.totali.dalFondo, 1);
  assert.equal(r.totali.premiInPalio, 850);
  assert.equal(r.totali.annullate, 1);
  assert.equal(r.missioniContate, true);
});

test('un periodo che finisce domani si ferma a oggi, e i mesi si sommano', () => {
  const r = g.riepilogo({ da: '2026-11-29', a: '2026-12-31', adesso: ADESSO, google: { perGiorno: { '2026-11-30': 7 } } });

  assert.equal(r.a, '2026-12-06');
  assert.equal(r.giorni, 8);
  assert.deepEqual(r.perMese.map((m) => m.giorno), ['2026-12', '2026-11']);
  assert.equal(r.perMese[1].google, 7);
  assert.equal(r.googleStimato, false);
  assert.equal(g.giornoValido('2026-13-40'), false);
  assert.equal(g.giornoValido('2026-12-06'), true);
});

test('i soldi del fondo: dove sono, e la somma torna', () => {
  const conti = contiDelFondo({
    saldo: 63,
    saltate: 4,
    ricariche: [{ lordoCents: 4900, commissioneCents: 99, nettoCents: 4801 }],
    lanciate: [
      { id: 'v1', premioCents: 150, quando: 5 },
      { id: 'v2', premioCents: 100, quando: 4 },
      { id: 't1', premioCents: 150, quando: 3 },
      { id: 'g1', premioCents: 100, quando: 2 },
      ...Array.from({ length: 30 }, (_, i) => ({ id: `x${i}`, premioCents: 150, quando: 1 })),
    ],
    tornate: ['t1'],
    gare: {
      v1: { esiste: true, prizeStatus: 'paidOut', vincitore: 'anna' },
      g1: { esiste: true, prizeStatus: 'held', finita: false },
      t1: { esiste: false },
      v2: { esiste: false },
    },
  });

  assert.equal(conti.ricariche.nettoCents, 4801);
  assert.equal(conti.lanciate.quante, 34);
  assert.equal(conti.tornate.quante, 1);
  assert.equal(conti.inGara.quante, 1);
  // v1, v2 (cancellata dopo il pagamento) e le trenta x.
  assert.equal(conti.vinte.quante, 32);
  assert.equal(conti.vinte.premiCents, 150 + 100 + 30 * 150);
  assert.equal(conti.vinte.restaACrasyCents, 15 + 10 + 30 * 15);
  assert.equal(conti.vinte.aiVincitoriCents, conti.vinte.premiCents - conti.vinte.restaACrasyCents);
  assert.equal(conti.saltate, 4);
  assert.equal(conti.saldoCents + conti.inGara.premiCents + conti.vinte.premiCents + conti.differenzaCents, 4801);
  assert.equal(conti.missioni[0].id, 'v1', 'dalla piu\' recente');
  assert.equal(conti.missioni.find((m) => m.id === 'v1').vincitore, 'anna');
});
