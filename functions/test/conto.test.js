'use strict';

/**
 * **Il conto di CRASY.** Senza rete: le righe di Stripe e le spese si scrivono qui.
 */
const test = require('node:test');
const assert = require('node:assert/strict');

const { contoEconomico, sommaIMovimenti, voceDelMovimento } = require('../conto');

const commissione = (amount, description) => ({
  type: 'stripe_fee',
  reporting_category: 'fee',
  amount: -amount,
  fee: 0,
  description,
});

test('le spese di prelievo trattenute sono un\'entrata, non un premio in meno', () => {
  const ripresa = {
    type: 'transfer_refund',
    amount: 100,
    fee: 0,
    description: 'Spese di prelievo CRASY',
    source: { object: 'transfer_reversal', metadata: { userId: 'u', movimentoId: 'm1' } },
  };

  assert.equal(voceDelMovimento(ripresa), 'speseDiPrelievo');
  // Com'e' scritta davvero sul registro di Stripe: senza la nostra descrizione.
  assert.equal(
    voceDelMovimento({ type: 'transfer_refund', amount: 100, fee: 0, description: 'REFUND FOR TRANSFER' }),
    'speseDiPrelievo'
  );

  // Due pezzi dello stesso prelievo (le spese prese da due premi) contano un prelievo solo.
  const conti = sommaIMovimenti([
    ripresa,
    { ...ripresa, amount: 40, source: { metadata: { movimentoId: 'm1' } } },
    { ...ripresa, amount: 100, source: { metadata: { movimentoId: 'm2' } } },
    { type: 'transfer', amount: -900, fee: 0 },
  ]);

  assert.equal(conti.speseDiPrelievo, 240);
  assert.equal(conti.prelievi, 2);
  assert.equal(conti.aiVincitori, 900, 'i premi girati restano interi');
});

test('ogni riga di Stripe finisce in un posto solo', () => {
  const conti = sommaIMovimenti([
    { type: 'charge', amount: 229, fee: 28 },
    commissione(200, 'Connect (2026-11-01 - 2026-11-30): Active account billing'),
    commissione(5, 'Radar'),
    { type: 'refund', amount: -100, fee: 0 },
    { type: 'payout', amount: -5000, fee: 0 },
    { type: 'transfer', amount: -180, fee: 0 },
    { type: 'adjustment', amount: -1500, fee: 1500 },
  ]);

  assert.equal(conti.altreSpese, 205 + 1500, 'le spese a parte, compresa quella sulla contestazione');
  assert.equal(conti.rimborsi, 100);
  assert.equal(conti.inBanca, 5000);
  assert.equal(conti.aiVincitori, 180);
  assert.equal(conti.altro, -1500);
  assert.equal(conti.speseDiPrelievo, 0);
});

function guadagni(righe) {
  return { giorni: 30, totali: { guadagnoInAttesa: 0 }, righe };
}

function missione(pagato, stripe, alVincitore, altro = {}) {
  return {
    cosa: 'Missione',
    pagato,
    reso: 0,
    stripe,
    alVincitore,
    tuo: pagato - alVincitore - stripe,
    ...altro,
  };
}

const speseVuote = {
  stripe: { totale: 0, voci: [] },
  parti: { stripe: 0, ai: 0, google: 0, fisse: 0 },
  googleVero: false,
  fisse: { righe: [] },
};

test('entrate, spese e risultato tornano al centesimo', () => {
  const conto = contoEconomico({
    guadagni: guadagni([
      // Una missione da 2 euro: paga 2,29, Stripe 0,28, al vincitore 1,80.
      missione(229, 28, 180),
      { cosa: 'Mancia', pagato: 500, reso: 0, stripe: 33, alVincitore: 0, tuo: 467 },
      // Una ricarica del fondo: soldi tuoi, non un guadagno.
      { cosa: 'Altro', pagato: 10000, reso: 0, stripe: 175, alVincitore: 0, tuo: 0 },
    ]),
    conti: { speseDiPrelievo: 100, prelievi: 1, aiVincitori: 1800, rimborsi: 0, inBanca: 0 },
    spese: {
      ...speseVuote,
      stripe: {
        totale: 28 + 33 + 175 + 200,
        voci: [
          { nome: 'Commissioni sui pagamenti con la carta', quante: 2, cents: 203 },
          { nome: 'Extra: Connect: Active account billing', quante: 1, cents: 200 },
          { nome: 'Commissioni sulle mance', quante: 1, cents: 33 },
        ],
      },
      parti: { stripe: 436, ai: 50, google: 120, fisse: 825 },
      fisse: { righe: [{ nome: 'Apple Developer', nelPeriodo: 825 }] },
    },
  });

  // La tua parte prima delle commissioni: 2,29 - 1,80 = 0,49.
  assert.equal(conto.entrate.voci.find((v) => v.id === 'missioni').cents, 49);
  assert.equal(conto.entrate.voci.find((v) => v.id === 'mance').cents, 500);
  assert.equal(conto.entrate.voci.find((v) => v.id === 'speseDiPrelievo').cents, 100);
  assert.equal(conto.entrate.totale, 649);

  assert.equal(conto.uscite.totale, 436 + 50 + 120 + 825);
  assert.equal(conto.risultato, 649 - (436 + 50 + 120 + 825));

  // Il fondo si vede, e si dice che non e' contato.
  assert.equal(conto.giro.ricaricheFondo, 10000);
});

test('in negativo, il conto dice perche\' con le cifre', () => {
  const conto = contoEconomico({
    guadagni: guadagni([missione(229, 28, 180), missione(229, 28, 180)]),
    conti: { speseDiPrelievo: 0, prelievi: 0, aiVincitori: 360, rimborsi: 0, inBanca: 0 },
    spese: {
      ...speseVuote,
      stripe: {
        totale: 56 + 400,
        voci: [
          { nome: 'Extra: Connect: Active account billing', quante: 2, cents: 400 },
          { nome: 'Commissioni sui pagamenti con la carta', quante: 2, cents: 56 },
        ],
      },
      parti: { stripe: 456, ai: 0, google: 0, fisse: 0 },
    },
  });

  assert.ok(conto.risultato < 0);
  assert.ok(conto.perche.length > 0);
  // La voce che pesa di piu' e' la prima nominata.
  assert.match(conto.perche.join(' '), /Connect/);
  // In media, quanto resta a missione.
  assert.match(conto.perche.join(' '), /a missione/);
});

test('se una fonte non risponde, il conto lo dice invece di inventare uno zero', () => {
  const conto = contoEconomico({
    guadagni: guadagni([missione(229, 28, 180)]),
    conti: null,
    spese: { ...speseVuote, stripe: null, parti: { stripe: null, ai: 0, google: null, fisse: 0 } },
  });

  assert.deepEqual(conto.mancano.sort(), ['Firebase e database', 'movimenti di Stripe', 'spese di Stripe'].sort());
});
