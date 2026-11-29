'use strict';

// Le regole degli inviti e della promozione, senza database.

const test = require('node:test');
const assert = require('node:assert/strict');

const r = require('../inviti_regole');

const GIORNO = 24 * 60 * 60 * 1000;
const ADESSO = Date.UTC(2026, 10, 29, 12);

test('un codice nuovo ha sei lettere dell\'alfabeto giusto', () => {
  for (let i = 0; i < 200; i += 1) {
    const codice = r.nuovoCodice();

    assert.equal(codice.length, 6);
    assert.equal(r.normalizzaCodice(codice), codice);
    assert.ok(!/[01OIL]/.test(codice), codice);
  }
});

test('un codice scritto da una persona si riporta alla sua forma', () => {
  assert.equal(r.normalizzaCodice(' ab3-k9x '), 'AB3K9X');
  assert.equal(r.normalizzaCodice('ab3 k9 x'), 'AB3K9X');
  assert.equal(r.normalizzaCodice('AB3K9'), null, 'troppo corto');
  assert.equal(r.normalizzaCodice('AB3K9O'), null, 'la O non c\'e\'');
  assert.equal(r.normalizzaCodice(''), null);
});

test('la casella vera dietro un indirizzo', () => {
  assert.equal(r.emailCanonica('Mario.Rossi+crasy@Gmail.com'), 'mariorossi@gmail.com');
  assert.equal(r.emailCanonica('mario.rossi@googlemail.com'), 'mariorossi@gmail.com');
  assert.equal(r.emailCanonica('mario.rossi+2@libero.it'), 'mario.rossi@libero.it');
});

test('la promozione nasce spenta, e dal pannello un valore sbagliato torna indietro', () => {
  assert.deepEqual(r.promozioneDa(null), { attiva: false, bonusCents: 500, invitiRichiesti: 5, premioMinimoCents: 100, posti: 50 });
  assert.deepEqual(r.promozioneDa({ attiva: true, bonusCents: 999999 }), {
    attiva: true,
    bonusCents: 500,
    invitiRichiesti: 5,
    premioMinimoCents: 100,
    posti: 50,
  });
  assert.throws(() => r.promozioneDalPannello({ attiva: true, bonusCents: 0, invitiRichiesti: 5, premioMinimoCents: 100, posti: 50 }), /bonusCents/);
  assert.throws(() => r.promozioneDalPannello({ attiva: true, bonusCents: 500, invitiRichiesti: 5, premioMinimoCents: 100, posti: 0 }), /posti/);
  assert.deepEqual(r.promozioneDalPannello({ attiva: true, bonusCents: 500, invitiRichiesti: 3, premioMinimoCents: 200, posti: 50 }), {
    attiva: true,
    bonusCents: 500,
    invitiRichiesti: 3,
    premioMinimoCents: 200,
    posti: 50,
  });
});

test('i posti sono cinquanta, e finiti quelli non ne restano', () => {
  const promo = r.promozioneDa({ attiva: true });

  assert.equal(r.postiRimasti(promo, 0), 50);
  assert.equal(r.postiRimasti(promo, 49), 1);
  assert.equal(r.postiRimasti(promo, 50), 0);
  assert.equal(r.postiRimasti(promo, 70), 0, 'mai sotto zero');
});

test('chi non puo\' ricevere un invito', () => {
  const invitante = { uid: 'anna', email: 'anna.bianchi@gmail.com' };
  const nuovo = { uid: 'bruno', email: 'bruno@libero.it', natoIl: ADESSO - GIORNO, iscrizioneFinita: false, giaInvitato: false };
  const motivo = (campi, extra = {}) =>
    r.motivoPerNonAttribuire({ invitante, invitato: { ...nuovo, ...campi }, adesso: ADESSO, ...extra });

  assert.equal(motivo({}), null);
  assert.equal(r.motivoPerNonAttribuire({ invitante: null, invitato: nuovo, adesso: ADESSO }), 'codice-inesistente');
  assert.equal(motivo({ uid: 'anna' }), 'auto-invito');
  assert.equal(motivo({ email: 'annabianchi+2@gmail.com' }), 'auto-invito', 'la stessa casella scritta in un altro modo');
  assert.equal(motivo({ giaInvitato: true }), 'gia-attribuito');
  assert.equal(motivo({ iscrizioneFinita: true }), 'troppo-tardi');
  assert.equal(motivo({ natoIl: ADESSO - 8 * GIORNO }), 'troppo-tardi');
  assert.equal(motivo({}, { attribuzioniDiOggi: r.ATTRIBUZIONI_AL_GIORNO }), 'troppi-oggi');
});

test('un invito vale solo a iscrizione finita, e un telefono vale una volta', () => {
  const tutto = { emailConfermata: true, telefonoVerificato: true, iscrizioneFinita: true, telefonoGiaUsato: false };

  assert.deepEqual(r.esitoDellInvito(tutto), { pronto: true, motivo: null });
  assert.deepEqual(r.esitoDellInvito({ ...tutto, telefonoVerificato: false }), { pronto: false, motivo: null });
  assert.deepEqual(r.esitoDellInvito({ ...tutto, emailConfermata: false }), { pronto: false, motivo: null });
  assert.deepEqual(r.esitoDellInvito({ ...tutto, telefonoGiaUsato: true }), { pronto: true, motivo: 'telefono-gia-usato' });
});

test('la missione della promozione: pubblica, pagata davvero, arrivata in fondo', () => {
  const buona = { audience: ['*'], prizeCents: 100, prizeStatus: 'paidOut' };

  assert.equal(r.missioneValida(buona, 'anna', 100), true);
  assert.equal(r.missioneValida({ ...buona, prizeStatus: 'refunded' }, 'anna', 100), false);
  assert.equal(r.missioneValida({ ...buona, prizeStatus: 'held' }, 'anna', 100), false, 'non ancora arrivata in fondo');
  assert.equal(r.missioneValida({ ...buona, audience: ['anna', 'bruno'] }, 'anna', 100), false, 'fra amici');
  assert.equal(r.missioneValida({ ...buona, targetUserId: 'bruno' }, 'anna', 100), false, 'sfida a una persona');
  assert.equal(r.missioneValida({ ...buona, paidByCrasy: true }, 'anna', 100), false, 'pagata da CRASY');
  assert.equal(r.missioneValida({ ...buona, prizeCents: 99 }, 'anna', 100), false, 'sotto il minimo');
});

test('il bonus si da\' una volta sola, e solo con la promozione accesa', () => {
  const promo = r.promozioneDa({ attiva: true });
  const pronto = { validi: 5, missione: { challengeId: 'g1', premio: 100 } };

  assert.equal(r.bonusDaDare(pronto, promo), true);
  assert.equal(r.bonusDaDare({ ...pronto, bonus: { stato: 'accreditato' } }, promo), false, 'gia\' dato');
  assert.equal(r.bonusDaDare(pronto, r.promozioneDa({ attiva: false })), false, 'spenta');
  assert.equal(r.bonusDaDare({ ...pronto, validi: 4 }, promo), false);
  assert.equal(r.bonusDaDare({ validi: 9 }, promo), false, 'senza missione');
  assert.equal(r.bonusDaDare(pronto, r.promozioneDa({ attiva: true, premioMinimoCents: 500 })), false, 'minimo alzato');
});

test('l\'impronta del telefono non dice il numero, e non cambia con gli spazi', () => {
  const a = r.improntaDelTelefono('+39 333 123 4567', 'pepe');
  const b = r.improntaDelTelefono('+393331234567', 'pepe');

  assert.equal(a, b);
  assert.ok(!a.includes('333'));
  assert.notEqual(a, r.improntaDelTelefono('+393331234567', 'altro-pepe'));
});
