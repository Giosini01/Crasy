'use strict';

// Il trend del momento e le classifiche di un periodo, senza database.

const test = require('node:test');
const assert = require('node:assert/strict');

const c = require('../classifiche_regole');

const ORA = 60 * 60 * 1000;
const ADESSO = Date.UTC(2026, 10, 29, 12); // domenica 29 novembre 2026, 13:00 a Roma

function foto(chi, oreFa) {
  return { tipo: 'foto', chi, quando: ADESSO - oreFa * ORA };
}

function fiamma(chi, aChi, oreFa) {
  return { tipo: 'fiamma', chi, foto: aChi, quando: ADESSO - oreFa * ORA };
}

test('una gara che cresce adesso sta sopra una grande che si e\' fermata', () => {
  const calda = c.punteggioDiTendenza({
    fatti: [foto('a', 0.2), foto('b', 0.5), fiamma('c', 'a', 0.1), fiamma('d', 'b', 0.3)],
    adesso: ADESSO,
    nataIl: ADESSO - 2 * ORA,
  });
  const ferma = c.punteggioDiTendenza({
    // Tanta roba, ma di cinque ore fa, in una gara di tre giorni.
    fatti: ['a', 'b', 'c', 'd', 'e', 'f'].map((chi) => foto(chi, 5)),
    adesso: ADESSO,
    nataIl: ADESSO - 72 * ORA,
  });

  assert.ok(calda.punteggio > ferma.punteggio, `${calda.punteggio} <= ${ferma.punteggio}`);
});

test('fuori dalla finestra di sei ore non conta niente', () => {
  const esito = c.punteggioDiTendenza({
    fatti: [foto('a', 7), fiamma('b', 'a', 9)],
    adesso: ADESSO,
    nataIl: ADESSO - 10 * ORA,
  });

  assert.deepEqual(esito, { punteggio: 0, fatti: 0, persone: 0 });
});

test('le fiamme alla propria foto e quelle di chi ha lanciato non contano', () => {
  const esito = c.punteggioDiTendenza({
    fatti: [fiamma('a', 'a', 0.1), fiamma('capo', 'b', 0.1)],
    adesso: ADESSO,
    nataIl: ADESSO - ORA,
    creatore: 'capo',
  });

  assert.equal(esito.fatti, 0);
});

test('oltre tre fiamme a persona per gara non conta, e pochi account valgono meno', () => {
  const spinta = c.punteggioDiTendenza({
    fatti: ['b', 'c', 'd', 'e', 'f', 'g'].map((aChi) => fiamma('furbo', aChi, 0.1)),
    adesso: ADESSO,
    nataIl: ADESSO - ORA,
  });

  assert.equal(spinta.fatti, 3, 'il tetto delle tre fiamme');
  assert.equal(spinta.persone, 1);

  const varia = c.punteggioDiTendenza({
    fatti: ['p1', 'p2', 'p3'].map((chi) => fiamma(chi, 'b', 0.1)),
    adesso: ADESSO,
    nataIl: ADESSO - ORA,
  });

  assert.ok(varia.punteggio > spinta.punteggio, 'tre persone valgono piu\' di una che spinge');
});

test('i periodi in Italia: giorno, settimana ISO, mezzanotte', () => {
  const p = c.periodiDi(ADESSO);

  assert.equal(p.giorno, '2026-11-29');
  assert.equal(p.settimana, '2026-W48');
  assert.equal(new Date(p.inizioSettimana).toISOString(), '2026-11-22T23:00:00.000Z');
  assert.equal(new Date(p.inizioGiorno).toISOString(), '2026-11-28T23:00:00.000Z');

  // A cavallo d'anno: il primo gennaio 2027 e' nella 53esima del 2026.
  assert.equal(c.periodiDi(Date.UTC(2027, 0, 1, 10)).settimana, '2026-W53');
  // Con l'ora legale: il 30 giugno la mezzanotte italiana sono le 22 UTC.
  assert.equal(new Date(c.periodiDi(Date.UTC(2026, 5, 30, 12)).inizioGiorno).toISOString(), '2026-06-29T22:00:00.000Z');
});

function gara(id, campi) {
  return c.fotoDellaGara(
    id,
    {
      title: id,
      audience: ['*'],
      createdByUserId: 'lanciatore',
      createdByUsername: 'lanciatore',
      prizeCents: 1000,
      prizeStatus: 'paidOut',
      participantsCount: 5,
      winnerUserId: 'vince',
      winnerUsername: 'vince',
      startsAt: ADESSO - 30 * ORA,
      endsAt: ADESSO - 6 * ORA,
      ...campi,
    },
    { fiamme: campi.fiamme || 0, autore: campi.autore }
  );
}

test('le classifiche del periodo: soldi netti, vittorie vere, creator onesti', () => {
  const da = ADESSO - 7 * 24 * ORA;
  const esito = c.classificheDel({
    adesso: ADESSO,
    da,
    a: ADESSO + ORA,
    gare: [
      gara('uno', {}),
      gara('due', { prizeCents: 500 }),
      // Vinta da soli: non e' una vittoria.
      gara('sola', { participantsCount: 1, winnerUserId: 'solo', winnerUsername: 'solo', prizeCents: 0 }),
      // Fra amici: fuori da tutte.
      gara('amici', { audience: ['lanciatore', 'x'], winnerUserId: 'amico', winnerUsername: 'amico' }),
      // Anonima e pagata da CRASY: non fanno salire chi l'ha firmata.
      gara('anonima', { anonimo: true, createdByUsername: '', autore: 'nascosto', winnerUserId: 'altro', winnerUsername: 'altro' }),
      gara('fondo', { paidByCrasy: true, createdByUserId: 'faccia', createdByUsername: 'faccia', winnerUserId: 'altro', winnerUsername: 'altro' }),
      // Rimborsata: niente vincitore e niente creator.
      gara('vuota', { prizeStatus: 'refunded', winnerUserId: '', winnerUsername: '', participantsCount: 0 }),
    ],
  });

  assert.deepEqual(esito.vincitori.map((r) => [r.userId, r.cents, r.count]), [
    ['vince', 900 + 450, 2],
    ['altro', 1800, 2],
  ].sort((x, y) => y[1] - x[1]));
  assert.ok(!esito.vittorie.some((r) => r.userId === 'solo'));
  assert.ok(!esito.vincitori.some((r) => r.userId === 'amico'));
  assert.deepEqual(esito.creator.map((r) => [r.userId, r.cents, r.count]), [['lanciatore', 1500, 2]]);
});

test('le missioni piu\' partecipate e piu\' popolari, e le gare aperte contano', () => {
  const esito = c.classificheDel({
    adesso: ADESSO,
    da: ADESSO - 24 * ORA,
    a: ADESSO + ORA,
    gare: [
      gara('piena', { participantsCount: 20, fiamme: 3 }),
      gara('calda', { participantsCount: 4, fiamme: 40, endsAt: ADESSO + 5 * ORA, winnerUserId: '', prizeStatus: 'held' }),
      gara('vecchia', { startsAt: ADESSO - 90 * ORA, endsAt: ADESSO - 60 * ORA, participantsCount: 99 }),
    ],
  });

  assert.deepEqual(esito.partecipate.map((m) => m.challengeId), ['piena', 'calda']);
  assert.deepEqual(esito.popolari.map((m) => m.challengeId), ['calda', 'piena']);
  // Una gara aperta non ha ancora un vincitore da mettere in classifica.
  assert.ok(!esito.vincitori.some((r) => r.userId === ''));
});
