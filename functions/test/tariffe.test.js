'use strict';

/** **Le spese di un prelievo, pagate da chi preleva.** Senza rete. */
const test = require('node:test');
const assert = require('node:assert/strict');

const { spesePrelievo, meseDi, TARIFFE_PRELIEVO } = require('../tariffe');

test('il primo prelievo del mese paga anche il conto attivo', () => {
  // 3 € di conto attivo e Radar, 0,10 € di bonifico, 0,25% di 10 € arrotondato su.
  assert.equal(spesePrelievo(1000, { primoDelMese: true }), 313);
  assert.equal(spesePrelievo(1080, { primoDelMese: true }), 313);
});

test('gli altri prelievi dello stesso mese pagano solo il bonifico', () => {
  assert.equal(spesePrelievo(1000, { primoDelMese: false }), 13);
  assert.equal(spesePrelievo(10000, { primoDelMese: false }), 35);
});

test('lo 0,25% cresce con l\'importo, il resto no', () => {
  assert.equal(spesePrelievo(100000, { primoDelMese: true }), 300 + 10 + 250);
});

test('il mese e\' quello di Stripe, in UTC', () => {
  assert.equal(meseDi(new Date('2026-12-31T23:30:00Z')), '2026-12');
  // Mezzanotte e mezza del primo gennaio in Italia: per Stripe e' ancora dicembre.
  assert.equal(meseDi(new Date('2026-12-31T23:30:00+00:00')), '2026-12');
  assert.equal(meseDi(new Date('2027-01-01T00:30:00Z')), '2027-01');
});

test('le tariffe non si cambiano per sbaglio', () => {
  assert.throws(() => {
    'use strict';
    TARIFFE_PRELIEVO.contoAttivoCents = 0;
  });
});
