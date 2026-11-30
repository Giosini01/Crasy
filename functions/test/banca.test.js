'use strict';

/**
 * **Su quale banca arriva un prelievo.** Senza rete: il conto di Stripe si
 * scrive qui.
 */
const test = require('node:test');
const assert = require('node:assert/strict');

const { bancaDelConto } = require('../banca');

function conto(...esterni) {
  return { external_accounts: { object: 'list', data: esterni } };
}

const intesa = {
  object: 'bank_account',
  bank_name: 'INTESA SANPAOLO',
  last4: '4821',
  account_holder_name: 'Mario Rossi',
  currency: 'eur',
  default_for_currency: true,
};

test('la banca su cui arrivano gli euro, con le ultime quattro cifre', () => {
  assert.deepEqual(bancaDelConto(conto(intesa)), {
    banca: 'INTESA SANPAOLO',
    ultime4: '4821',
    intestatario: 'Mario Rossi',
  });
});

test('con piu\' conti vince quello predefinito per gli euro', () => {
  const vecchio = { ...intesa, last4: '0001', default_for_currency: false };

  assert.equal(bancaDelConto(conto(vecchio, intesa)).ultime4, '4821');
});

test('una carta di debito non e\' una banca', () => {
  const carta = { object: 'card', last4: '9999', default_for_currency: true };

  assert.equal(bancaDelConto(conto(carta, intesa)).ultime4, '4821');
  assert.equal(bancaDelConto(conto(carta)), null);
});

test('senza conti, o senza la lista, non si inventa niente', () => {
  assert.equal(bancaDelConto(conto()), null);
  assert.equal(bancaDelConto({}), null);
  assert.equal(bancaDelConto(null), null);
});

test('nome della banca e intestatario possono mancare: le cifre bastano', () => {
  const nudo = { object: 'bank_account', last4: '7777' };

  assert.deepEqual(bancaDelConto(conto(nudo)), {
    banca: null,
    ultime4: '7777',
    intestatario: null,
  });
});
