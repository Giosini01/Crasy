'use strict';

// Il perche' di ogni spesa: le frasi dicono i numeri giusti.

const test = require('node:test');
const assert = require('node:assert/strict');

const { spiegaStripe, spiegaAI, spiegaFissa, euro } = require('../spiegazioni');

test('le commissioni della carta: quanti pagamenti e quanto a testa', () => {
  const frase = spiegaStripe({ nome: 'Commissioni sui pagamenti con la carta', quante: 11, cents: 374 });

  assert.match(frase, /Su 11 pagamenti con la carta/);
  assert.match(frase, /3,74 €/);
  assert.match(frase, /in media 0,34 €/);
  assert.match(frase, /le paga chi lancia/);
});

test('Connect: 2 euro sono un vincitore che ha ricevuto un bonifico, non un conto aperto', () => {
  const uno = spiegaStripe({ nome: 'Extra: Connect: Active Account Billing', quante: 1, cents: 200 });
  const tre = spiegaStripe({ nome: 'Extra: Connect: Active Account Billing', quante: 1, cents: 600 });

  assert.match(uno, /perché 1 vincitore ha ricevuto/);
  assert.match(uno, /Aprire il conto è gratis/);
  assert.match(tre, /perché 3 vincitori hanno ricevuto/);
  // Dal 13 dicembre li paga chi preleva, con la cifra di `tariffe.js`.
  assert.match(uno, /li paga chi preleva/);
  assert.match(uno, /3,00 €/);
});

test('Radar: un euro per ogni conto che riceve soldi nel mese', () => {
  const frase = spiegaStripe({ nome: 'Extra: Radar Active Account Fee', quante: 1, cents: 100 });

  assert.match(frase, /1,00 € perché 1 vincitore ha ricevuto/);
  assert.match(frase, /antifrode/);
});

test('le altre voci hanno sempre una frase', () => {
  assert.match(spiegaStripe({ nome: 'Extra: qualcosa di nuovo', quante: 2, cents: 50 }), /fattura mensile/);
  assert.match(spiegaAI({ cents: 40, giudizi: 8 }), /8 giudizi/);
  assert.match(spiegaFissa({ cents: 27, ogni: 'anno', quanto: 9900 }), /99,00 € all’anno/);
  assert.equal(euro(-150), '-1,50 €');
});
