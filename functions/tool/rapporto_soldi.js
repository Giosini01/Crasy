/**
 * **Il rapporto dei soldi: tutto quello che serve a capire guadagni e spese, in un file.**
 *
 * Legge, senza scrivere niente:
 *
 * - il fondo delle missioni automatiche: saldo, ricariche, e ogni missione lanciata con
 *   il suo esito (vinta e pagata, rimborsata, ancora in gara, senza vincitore);
 * - le missioni proposte e pagate dagli utenti nel periodo;
 * - i saldi nei portafogli e i prelievi a mano;
 * - Stripe: il conto del periodo (lo stesso del pannello, `conto.js`), e ogni riga del
 *   registro raggruppata per tipo.
 *
 * Gira dalla procedura manuale "Rapporto dei soldi" su GitHub, con le chiavi del deploy:
 *
 *     STRIPE_SECRET_KEY=... node tool/rapporto_soldi.js --chiave chiave.json --giorni 30 --uscita rapporto.json
 *
 * Il file che esce contiene dati economici e nomi utente: resta un artefatto privato
 * della procedura, che GitHub cancella dopo un giorno.
 */

'use strict';

const fs = require('fs');
const admin = require('firebase-admin');

const argomenti = process.argv.slice(2);
const valore = (nome, predefinito) => {
  const posto = argomenti.indexOf(nome);

  return posto >= 0 ? argomenti[posto + 1] : predefinito;
};

const chiave = valore('--chiave');
const giorni = Math.min(Math.max(Number(valore('--giorni', '30')) || 30, 1), 365);
const uscita = valore('--uscita', 'rapporto.json');

if (!chiave || !process.env.STRIPE_SECRET_KEY) {
  console.error('Servono --chiave <file json> e STRIPE_SECRET_KEY.');
  process.exit(1);
}

admin.initializeApp({ credential: admin.credential.cert(require(chiave)) });

const db = admin.firestore();
const ms = (t) => (t && t.toMillis ? t.toMillis() : null);
const daQuando = Date.now() - giorni * 24 * 60 * 60 * 1000;

/** Ogni sezione per conto suo: se una non riesce, le altre arrivano lo stesso. */
async function provando(nome, lavoro, errori) {
  try {
    return await lavoro();
  } catch (errore) {
    errori.push(`${nome}: ${String((errore && errore.message) || errore).slice(0, 300)}`);

    return null;
  }
}

async function fondi() {
  const salvadanai = await db.collection('salvadanai').get();
  const risultato = [];

  for (const salvadanaio of salvadanai.docs) {
    const [lanciate, ricariche] = await Promise.all([
      salvadanaio.ref.collection('lanciate').get(),
      salvadanaio.ref.collection('ricariche').get(),
    ]);
    const gare = lanciate.empty
      ? []
      : await db.getAll(...lanciate.docs.map((d) => db.collection('challenges').doc(d.id)));
    const garaDi = new Map(gare.map((g) => [g.id, g]));
    const vincitori = new Map();

    for (const gara of gare) {
      const uid = gara.exists && gara.get('winnerUserId');

      if (uid && !vincitori.has(uid)) {
        const profilo = await db.collection('users').doc(uid).get();

        vincitori.set(uid, profilo.get('username') || uid);
      }
    }

    risultato.push({
      id: salvadanaio.id,
      stato: (({ fondoCents, spesiCents, lanciate: quante, saltate, alGiorno, acceso, oreDiGara, maxPartecipanti }) => ({
        fondoCents,
        spesiCents,
        lanciate: quante,
        saltate,
        alGiorno,
        acceso,
        oreDiGara,
        maxPartecipanti,
      }))(salvadanaio.data()),
      ricariche: ricariche.docs.map((r) => ({
        id: r.id,
        quando: ms(r.get('quando')),
        cents: r.get('cents') || r.get('importoCents') || r.get('amountCents') || 0,
        nettoCents: r.get('nettoCents') || null,
        dati: Object.fromEntries(
          Object.entries(r.data()).filter(([k]) => !/email|nome|chi/i.test(k))
        ),
      })),
      lanciate: lanciate.docs.map((d) => {
        const gara = garaDi.get(d.id);
        const c = gara && gara.exists ? gara.data() : null;

        return {
          id: d.id,
          titolo: d.get('titolo') || '',
          premioCents: d.get('premioCents') || 0,
          autore: d.get('autoreUsername') || '',
          quando: ms(d.get('quando')),
          garaEsiste: Boolean(c),
          prizeStatus: c ? c.prizeStatus || '' : null,
          partecipanti: c ? c.participantsCount || 0 : null,
          vincitore: c && c.winnerUserId ? vincitori.get(c.winnerUserId) || c.winnerUserId : null,
          finisce: c ? ms(c.endsAt) : null,
          pagataIl: c ? ms(c.paidOutAt) : null,
        };
      }),
    });
  }

  return risultato;
}

async function proposte() {
  const fogli = await db
    .collection('missioniProposte')
    .where('createdAt', '>=', admin.firestore.Timestamp.fromMillis(daQuando))
    .get();

  return fogli.docs.map((d) => ({
    id: d.id,
    titolo: d.get('title') || '',
    stato: d.get('stato') || '',
    fonte: d.get('fonte') || '',
    username: d.get('username') || '',
    premioCents: d.get('prizeCents') || 0,
    pagatoCents: d.get('pagatoCents') || 0,
    rimborsatiCents: d.get('rimborsatiCents') || 0,
    rimborsatiDove: d.get('rimborsatiDove') || '',
    challengeId: d.get('challengeId') || null,
    quando: ms(d.get('createdAt')),
  }));
}

async function garePagate() {
  const fogli = await db
    .collection('challenges')
    .where('createdAt', '>=', admin.firestore.Timestamp.fromMillis(daQuando))
    .get();

  return fogli.docs
    .filter((d) => (d.get('prizeCents') || 0) > 0)
    .map((d) => ({
      id: d.id,
      titolo: d.get('title') || '',
      premioCents: d.get('prizeCents') || 0,
      prizeStatus: d.get('prizeStatus') || '',
      dalFondo: d.get('pagataDalFondo') === true,
      dalPortafoglio: d.get('paidFromWallet') === true,
      conCarta: Boolean(d.get('stripePaymentIntentId')),
      autore: d.get('createdByUsername') || '',
      partecipanti: d.get('participantsCount') || 0,
      haVincitore: Boolean(d.get('winnerUserId')),
      quando: ms(d.get('createdAt')),
    }));
}

async function portafogli() {
  const fogli = await db.collection('portafogli').get();
  const somma = (campo) => fogli.docs.reduce((t, d) => t + (d.get(campo) || 0), 0);
  const richieste = await db.collection('payoutRequests').get();

  return {
    persone: fogli.size,
    conConto: fogli.docs.filter((d) => d.get('stripeAccountId')).length,
    custodiaCents: somma('walletCents'),
    suiContiCents: somma('stripeCents'),
    inViaggioCents: somma('spostandoCents'),
    prelieviAManoCents: somma('withdrawingCents'),
    richieste: richieste.docs.map((r) => ({
      stato: r.get('status') || '',
      cents: r.get('amountCents') || 0,
      quando: ms(r.get('createdAt')),
    })),
  };
}

async function stripe() {
  const cliente = require('stripe')(process.env.STRIPE_SECRET_KEY.trim());
  const conto = require('../conto');
  const { guadagniDelPeriodo } = require('../admin');
  const { vociStripe } = require('../spese');

  const movimenti = [];

  for await (const movimento of cliente.balanceTransactions.list({
    limit: 100,
    created: { gte: Math.floor(daQuando / 1000) },
    expand: ['data.source'],
  })) {
    movimenti.push(movimento);
  }

  const perTipo = {};

  for (const m of movimenti) {
    const voce = `${m.type} / ${m.reporting_category || ''}`;
    const riga = perTipo[voce] || { quante: 0, importoCents: 0, commissioniCents: 0, descrizioni: {} };

    riga.quante += 1;
    riga.importoCents += m.amount || 0;
    riga.commissioniCents += m.fee || 0;

    if (m.description) {
      const d = String(m.description).replace(/\s*\([^)]*\)/g, '').slice(0, 80);

      riga.descrizioni[d] = (riga.descrizioni[d] || 0) + 1;
    }

    perTipo[voce] = riga;
  }

  const guadagni = await guadagniDelPeriodo(cliente, giorni);
  const conti = conto.sommaIMovimenti(movimenti);
  const voci = vociStripe(movimenti);
  const fisse = await db.collection('impostazioni').doc('speseFisse').get();
  const spese = require('../spese');
  const fissePeriodo = spese.fissePerIlPeriodo(fisse.get('voci'), giorni);
  const ai = await db
    .collection('spese')
    .where('giorno', '>=', new Date(daQuando).toISOString().slice(0, 10))
    .get();
  const dollariAI = ai.docs.reduce((t, d) => t + (d.get('dollari') || 0), 0);

  const economico = conto.contoEconomico({
    guadagni,
    conti,
    spese: {
      stripe: voci,
      parti: {
        stripe: voci.totale,
        ai: Math.round(dollariAI * spese.DOLLARO_IN_EURO * 100),
        google: 0,
        fisse: fissePeriodo.totale,
      },
      googleVero: false,
      fisse: fissePeriodo,
    },
  });
  const saldo = await cliente.balance.retrieve();
  const inEuro = (righe) =>
    (righe || []).filter((r) => r.currency === 'eur').reduce((t, r) => t + (r.amount || 0), 0);

  return {
    saldo: { disponibileCents: inEuro(saldo.available), inArrivoCents: inEuro(saldo.pending) },
    conto: economico,
    incassi: guadagni.righe,
    totaliIncassi: guadagni.totali,
    altriMovimenti: conti,
    perTipo,
    aiDollari: dollariAI,
    nota: 'Firebase non e\' compreso: si legge dal pannello (pagina Spese).',
  };
}

async function main() {
  const errori = [];
  const rapporto = {
    generato: new Date().toISOString(),
    giorni,
    fondi: await provando('fondi', fondi, errori),
    garePagate: await provando('gare', garePagate, errori),
    proposte: await provando('proposte', proposte, errori),
    portafogli: await provando('portafogli', portafogli, errori),
    stripe: await provando('stripe', stripe, errori),
  };

  rapporto.errori = errori;
  fs.writeFileSync(uscita, JSON.stringify(rapporto, null, 2));

  // Nel registro della procedura solo i conteggi: i dati stanno nel file.
  console.log('Rapporto scritto.', {
    fondi: rapporto.fondi ? rapporto.fondi.length : null,
    lanciate: rapporto.fondi ? rapporto.fondi.reduce((t, f) => t + f.lanciate.length, 0) : null,
    gare: rapporto.garePagate ? rapporto.garePagate.length : null,
    proposte: rapporto.proposte ? rapporto.proposte.length : null,
    errori: errori.length,
  });
}

main().then(
  () => process.exit(0),
  (errore) => {
    console.error(errore);
    process.exit(1);
  }
);
