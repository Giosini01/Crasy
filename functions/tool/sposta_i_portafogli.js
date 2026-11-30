/**
 * **I saldi escono dal profilo e vanno nel portafoglio.**
 *
 * Saldo, custodia, soldi in viaggio e conto Stripe stavano in `users/{uid}`, che
 * legge chiunque abbia un account. Adesso stanno in `portafogli/{uid}`, che
 * legge solo il proprietario (vedi `portafoglioDi` in payments.js). Questo
 * script sposta quelli di chi li aveva gia'.
 *
 * Per ogni profilo con uno di quei campi, in una transazione sola:
 *
 * - **i centesimi si sommano** a quelli gia' nel portafoglio. Fra il deploy
 *   delle funzioni e questo script passano dei minuti, e un premio vinto in
 *   quei minuti e' gia' finito nel portafoglio: sovrascrivere lo cancellerebbe;
 * - gli altri campi (conto Stripe, conto pronto, spostamento in corso) si
 *   copiano se nel portafoglio non ci sono ancora;
 * - poi **si tolgono dal profilo**.
 *
 * Si puo' rilanciare quante volte si vuole: un profilo gia' spostato non ha
 * piu' quei campi, e non si tocca. L'unico caso che non decide da solo sono due
 * spostamenti verso Stripe in corso nello stesso momento, uno per parte: lo
 * lascia com'e' e lo scrive, perche' sommarli alla cieca potrebbe voler dire
 * pagare due volte.
 *
 *     node tool/sposta_i_portafogli.js --chiave C:/percorso/chiave.json
 *     node tool/sposta_i_portafogli.js --chiave C:/percorso/chiave.json --scrivi
 *
 * Senza `--scrivi` conta soltanto.
 */

'use strict';

const admin = require('firebase-admin');

/** I campi che si sommano: sono soldi. */
const CENTESIMI = ['walletCents', 'stripeCents', 'spostandoCents', 'withdrawingCents'];

/** I campi che si copiano, se nel portafoglio mancano. */
const ALTRI = ['spostamentoId', 'stripeAccountId', 'payoutReady'];

const CAMPI = [...CENTESIMI, ...ALTRI];

const haSoldiNelProfilo = (dati) => CAMPI.some((campo) => campo in (dati || {}));

/** Sposta un profilo. Torna `spostato`, `gia` o `conflitto`. */
async function spostaUno(db, profiloRef) {
  const portafoglioRef = db.collection('portafogli').doc(profiloRef.id);

  return db.runTransaction(async (transaction) => {
    const [profilo, portafoglio] = await Promise.all([
      transaction.get(profiloRef),
      transaction.get(portafoglioRef),
    ]);
    const vecchio = profilo.data() || {};
    const nuovo = portafoglio.exists ? portafoglio.data() : {};

    if (!haSoldiNelProfilo(vecchio)) {
      return 'gia';
    }

    if (
      vecchio.spostamentoId &&
      nuovo.spostamentoId &&
      vecchio.spostamentoId !== nuovo.spostamentoId
    ) {
      return 'conflitto';
    }

    const scrittura = {};

    for (const campo of CENTESIMI) {
      if (campo in vecchio) {
        scrittura[campo] = (Number(nuovo[campo]) || 0) + (Number(vecchio[campo]) || 0);
      }
    }

    for (const campo of ALTRI) {
      if (campo in vecchio && !(campo in nuovo)) {
        scrittura[campo] = vecchio[campo];
      }
    }

    // Due conti Stripe diversi: vale quello nuovo, ma il vecchio non si perde.
    if (
      vecchio.stripeAccountId &&
      nuovo.stripeAccountId &&
      vecchio.stripeAccountId !== nuovo.stripeAccountId
    ) {
      scrittura.stripeAccountIdPrecedente = vecchio.stripeAccountId;
    }

    const via = {};

    for (const campo of CAMPI) {
      if (campo in vecchio) {
        via[campo] = admin.firestore.FieldValue.delete();
      }
    }

    transaction.set(portafoglioRef, scrittura, { merge: true });
    transaction.update(profiloRef, via);

    return 'spostato';
  });
}

/** Tutti i profili, a pagine. Con `scrivi` falso conta e basta. */
async function spostaIPortafogli(db, { scrivi = false } = {}) {
  const conto = { profili: 0, daSpostare: 0, spostati: 0, conflitti: [] };
  let ultimo = null;

  for (;;) {
    let pagina = db
      .collection('users')
      .orderBy(admin.firestore.FieldPath.documentId())
      .limit(300);

    if (ultimo) {
      pagina = pagina.startAfter(ultimo);
    }

    const profili = await pagina.get();

    if (profili.empty) {
      break;
    }

    for (const profilo of profili.docs) {
      conto.profili += 1;

      if (!haSoldiNelProfilo(profilo.data())) {
        continue;
      }

      conto.daSpostare += 1;

      if (!scrivi) {
        continue;
      }

      const esito = await spostaUno(db, profilo.ref);

      if (esito === 'spostato') {
        conto.spostati += 1;
      } else if (esito === 'conflitto') {
        conto.conflitti.push(profilo.id);
      }
    }

    ultimo = profili.docs[profili.docs.length - 1];
  }

  return conto;
}

module.exports = { spostaIPortafogli, CAMPI };

if (require.main === module) {
  const argomenti = process.argv.slice(2);
  const posto = argomenti.indexOf('--chiave');
  const chiave = posto >= 0 ? argomenti[posto + 1] : null;
  const scrivi = argomenti.includes('--scrivi');

  if (!chiave) {
    console.error('Serve --chiave <file json>.');
    process.exit(1);
  }

  admin.initializeApp({ credential: admin.credential.cert(require(chiave)) });

  spostaIPortafogli(admin.firestore(), { scrivi }).then(
    (conto) => {
      console.log(scrivi ? 'Fatto:' : 'Prova (niente scritto):', conto);

      // Un conflitto non e' un guasto dello script, ma va guardato a mano:
      // il passo del deploy diventa rosso, cosi' non passa inosservato.
      process.exit(conto.conflitti.length > 0 ? 1 : 0);
    },
    (errore) => {
      console.error(errore);
      process.exit(1);
    }
  );
}
