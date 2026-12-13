'use strict';

/**
 * **La pagina Guadagni del pannello: le fonti, per un periodo scelto.**
 *
 * Il conto sta in `guadagni_regole.js`; qui si va a prendere quello che serve, per i
 * giorni da `da` ad `a` (in Italia, compresi):
 *
 * - gli incassi di Stripe uno per uno (`guadagniDelPeriodo`, lo stesso di sempre);
 * - il resto del registro di Stripe (commissioni a parte, euro di spese sui prelievi);
 * - le missioni lanciate, dal registro dei movimenti di tutti (`ledger`);
 * - l'AI giorno per giorno (`spese/{giorno}`), Google (la fattura vera se c'e',
 *   altrimenti la media degli ultimi trenta giorni), le spese fisse.
 *
 * Ogni fonte per conto suo: se una non risponde il riepilogo esce lo stesso, e dice
 * quale manca in `mancano`, invece di contarla zero di nascosto.
 */

const { HttpsError } = require('firebase-functions/v2/https');
const logger = require('firebase-functions/logger');
const admin = require('firebase-admin');

const regole = require('./guadagni_regole');
const { mezzanotteARoma } = require('./classifiche_regole');
const { voceDelMovimento } = require('./conto');

const db = admin.firestore();
const GIORNO = 24 * 60 * 60 * 1000;

/** L'istante della mezzanotte italiana di un giorno `2026-12-06`. */
function inizioDelGiorno(giorno) {
  const [a, m, g] = giorno.split('-').map(Number);

  return mezzanotteARoma(Date.UTC(a, m - 1, g, 12));
}

async function senzaFermarsi(lavoro, nome, mancano) {
  try {
    return await lavoro;
  } catch (errore) {
    logger.warn('fonte dei guadagni non letta', { nome, errore: String(errore).slice(0, 200) });
    mancano.push(nome);

    return null;
  }
}

/** Le righe del registro di Stripe che non sono incassi, con il giorno e la voce. */
async function movimentiDiStripe(stripe, inizio, fine) {
  // I nomi delle voci sono quelli della pagina Spese (`spese.js`): la stessa riga si
  // chiama allo stesso modo dappertutto.
  const spese = require('./spese');
  const movimenti = [];

  for await (const movimento of stripe.balanceTransactions.list({
    limit: 100,
    created: { gte: Math.floor(inizio / 1000), lt: Math.floor(fine / 1000) },
    expand: ['data.source'],
  })) {
    const voce = voceDelMovimento(movimento);

    if (voce === 'incasso') {
      continue;
    }

    movimenti.push({
      quando: movimento.created * 1000,
      voce,
      amount: movimento.amount || 0,
      fee: movimento.fee || 0,
      nomeCommissione: movimento.fee ? spese.nomeDellaCommissione(movimento, {}) : '',
      nomeSpesa: voce === 'spesa' ? spese.nomeDellExtra(movimento) : '',
    });
  }

  return movimenti;
}

/** Le missioni lanciate e quelle tornate indietro, dal registro dei movimenti di tutti. */
async function registroDelPeriodo(inizio, fine) {
  const fogli = await db
    .collectionGroup('ledger')
    .where('at', '>=', admin.firestore.Timestamp.fromMillis(inizio))
    .where('at', '<', admin.firestore.Timestamp.fromMillis(fine))
    .get();
  const pagamenti = [];
  const rimborsi = [];

  for (const foglio of fogli.docs) {
    const riga = {
      at: foglio.get('at').toMillis(),
      source: String(foglio.get('source') || ''),
      amountCents: Number(foglio.get('amountCents')) || 0,
      challengeId: String(foglio.get('challengeId') || foglio.id),
    };

    if (foglio.get('kind') === 'challengePayment') {
      pagamenti.push(riga);
    } else if (foglio.get('kind') === 'refund') {
      rimborsi.push(riga);
    }
  }

  return { pagamenti, rimborsi };
}

/**
 * **Google**: la fattura vera giorno per giorno se l'esportazione verso BigQuery e'
 * accesa; altrimenti la media degli ultimi trenta giorni dal monitoraggio, uguale per
 * ogni giorno del periodo. E' una stima, e la pagina lo scrive.
 */
async function googleDelPeriodo(spese, giorniFa) {
  const vero = await spese.contoVero({ giorni: Math.min(Math.max(giorniFa, 1), 400) }).catch(() => null);

  if (vero && vero.attivo && Array.isArray(vero.giorni) && vero.giorni.length) {
    return {
      perGiorno: Object.fromEntries(vero.giorni.map((riga) => [riga.giorno, Math.round(riga.netto * 100)])),
    };
  }

  const consumi = await spese.consumiGoogle({ giorni: 30 });

  return { alGiorno: Math.round((consumi.costo * 100) / 30) };
}

/**
 * **I guadagni da `da` ad `a`**, per la pagina del pannello. Le date sono giorni
 * italiani `2026-12-06`; in alternativa `periodo`: `oggi`, `settimana`, `mese`, `anno`.
 */
async function guadagniDelPeriodoScelto({ da, a, periodo } = {}) {
  const pronto = periodo ? regole.periodoPronto(periodo) : null;
  const dal = pronto ? pronto.da : String(da || '');
  const al = pronto ? pronto.a : String(a || '');

  if (!regole.giornoValido(dal) || !regole.giornoValido(al) || al < dal) {
    throw new HttpsError('invalid-argument', 'Scegli un periodo: da un giorno a un altro, il secondo dopo il primo.');
  }

  // Dalla mezzanotte del primo giorno alla mezzanotte dopo l'ultimo (o adesso, se e'
  // oggi). Il giorno dopo si calcola a mezzogiorno UTC: con l'ora legale le giornate
  // non sono tutte di ventiquattr'ore.
  const [aa, ma, ga] = al.split('-').map(Number);
  const dopo = new Date(Date.UTC(aa, ma - 1, ga, 12) + GIORNO).toISOString().slice(0, 10);
  const inizio = inizioDelGiorno(dal);
  const fine = Math.min(Date.now(), inizioDelGiorno(dopo));

  if (fine - inizio > 400 * GIORNO) {
    throw new HttpsError('invalid-argument', 'Al massimo un anno alla volta.');
  }

  // Lazy: `admin.js` e `payments.js` portano dietro mezzo server.
  const { guadagniDelPeriodo } = require('./admin');
  const payments = require('./payments');
  const spese = require('./spese');
  const missioni = require('./missioni');

  const stripe = payments.stripeClient();
  const giorniFa = Math.ceil((Date.now() - inizio) / GIORNO);
  const mancano = [];

  const [incassi, movimenti, registro, fogliAI, google, foglioFisse] = await Promise.all([
    senzaFermarsi(guadagniDelPeriodo(stripe, giorniFa, { da: inizio, a: fine }), 'incassi di Stripe', mancano),
    senzaFermarsi(movimentiDiStripe(stripe, inizio, fine), 'movimenti di Stripe', mancano),
    senzaFermarsi(registroDelPeriodo(inizio, fine), 'missioni lanciate', mancano),
    senzaFermarsi(
      db.collection(missioni.SPESE).where('giorno', '>=', dal).where('giorno', '<=', al).get(),
      'costi dell\'AI',
      mancano
    ),
    senzaFermarsi(googleDelPeriodo(spese, giorniFa), 'Firebase e Google', mancano),
    senzaFermarsi(db.collection(missioni.IMPOSTAZIONI).doc('speseFisse').get(), 'spese fisse', mancano),
  ]);

  return {
    ...regole.riepilogo({
      da: dal,
      a: al,
      righe: incassi ? incassi.righe : [],
      movimenti: movimenti || [],
      ai: fogliAI
        ? fogliAI.docs.map((foglio) => ({ giorno: foglio.get('giorno') || foglio.id, dollari: foglio.get('dollari') || 0 }))
        : [],
      cambio: spese.DOLLARO_IN_EURO,
      google,
      fisse: (foglioFisse && foglioFisse.get('voci')) || [],
      pagamenti: registro ? registro.pagamenti : null,
      rimborsi: registro ? registro.rimborsi : [],
    }),
    periodo: periodo || '',
    mancano,
  };
}

module.exports = { guadagniDelPeriodoScelto, inizioDelGiorno };
