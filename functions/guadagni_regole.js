'use strict';

/**
 * **I guadagni di un periodo, giorno per giorno, senza Firebase.**
 *
 * La domanda a cui risponde e' una sola: *in questo periodo, quanto mi e' rimasto
 * davvero?* E la risposta si legge dall'alto in basso:
 *
 *     missioni lanciate
 *     -> quanto abbiamo trattenuto (la parte di CRASY su ogni pagamento, le mance,
 *        l'euro di spese a ogni prelievo)
 *     -> quanto se n'e' preso Stripe  (informazione: lo toglie lui dal saldo Stripe,
 *        non esce dal tuo portafoglio)
 *     =  netto su Stripe
 *     -> quanto sono costati i servizi (AI, Firebase/Google, spese fisse): questi si'
 *        che escono dal tuo portafoglio
 *     =  risultato
 *
 * ## Perche' Stripe sta a parte
 *
 * Su ogni missione pagata con la carta chi lancia paga il premio **piu'** le spese di
 * incasso; Stripe si prende la sua commissione da quell'incasso, prima che i soldi
 * arrivino sul saldo. Il pannello di prima contava le spese di incasso fra le entrate
 * e la commissione fra le uscite: le due cose si annullano, ma a vederle scritte
 * sembrava che Stripe fosse la spesa piu' grande, e il risultato pendeva sotto zero.
 * Qui Stripe c'e', su una riga sua, ma il numero da guardare e' il **netto**: quello
 * che resta sul saldo dopo che Stripe ha preso la sua parte.
 *
 * ## Cosa non e' tuo, e non entra
 *
 * I premi (vanno ai vincitori), le ricariche del fondo (soldi tuoi messi da parte per
 * le missioni automatiche), i rimborsi, i bonifici in banca. Le missioni pagate dal
 * fondo si contano fra le lanciate, ma non fanno guadagno: il premio e' tuo.
 */

const { spiegaStripe } = require('./spiegazioni');

const GIORNO = 24 * 60 * 60 * 1000;

/** Il giorno italiano di un istante: `2026-12-06`. */
function giornoDi(ms) {
  return new Date(ms).toLocaleDateString('sv-SE', { timeZone: 'Europe/Rome' });
}

/** I giorni da `da` ad `a` compresi, come testi `2026-12-06`. */
function giorniFra(da, a) {
  const [ad, md, gd] = da.split('-').map(Number);
  const [aa, ma, ga] = a.split('-').map(Number);
  const giorni = [];

  for (let t = Date.UTC(ad, md - 1, gd, 12); t <= Date.UTC(aa, ma - 1, ga, 12); t += GIORNO) {
    giorni.push(new Date(t).toISOString().slice(0, 10));
  }

  return giorni;
}

function giornoValido(testo) {
  return /^\d{4}-\d{2}-\d{2}$/.test(String(testo || '')) && !Number.isNaN(Date.parse(`${testo}T12:00:00Z`));
}

/** Quanto costa al giorno una spesa fissa: la stessa regola di `fissePerIlPeriodo`. */
function fissaDelGiorno(voce, giorno) {
  const cents = Number(voce.cents) || 0;

  if (voce.ogni === 'mese') {
    return cents / 30;
  }

  if (voce.ogni === 'anno') {
    return cents / 365;
  }

  return voce.quando === giorno ? cents : 0;
}

function vuoto(giorno) {
  return {
    giorno,
    missioni: 0,
    dallaCarta: 0,
    dalPortafoglio: 0,
    dalFondo: 0,
    annullate: 0,
    premiInPalio: 0,
    trattenutoMissioni: 0,
    mance: 0,
    speseDiPrelievo: 0,
    stripe: 0,
    // Di cui: le commissioni sugli incassi (le coprono le spese di incasso pagate da
    // chi lancia) e tutto il resto (i conti Connect dei vincitori, gli extra).
    stripeIncassi: 0,
    stripeAltro: 0,
    ai: 0,
    google: 0,
    fisse: 0,
  };
}

/**
 * **Il riepilogo.**
 *
 * - `righe`: gli incassi uno per uno (`guadagniDelPeriodo` in `admin.js`):
 *   `{ quando, cosa, stripe, tuo, stato }`. Per missioni e mance quello che resta a
 *   CRASY prima di Stripe e' `tuo + stripe`;
 * - `movimenti`: il resto del registro di Stripe nel periodo (commissioni a parte,
 *   euro di spese sui prelievi), con `voce` gia' decisa da `voceDelMovimento`;
 * - `ai`: `[{ giorno, dollari }]`, con `cambio` dollari -> euro;
 * - `google`: `{ perGiorno: { giorno: cents } }` se c'e' la fattura vera, altrimenti
 *   `{ alGiorno: cents }`, una stima uguale per tutti i giorni;
 * - `fisse`: le spese scritte a mano (`{ cents, ogni, quando }`);
 * - `pagamenti`: le righe `challengePayment` del registro dei movimenti, una per
 *   missione lanciata con un premio (`{ at, source, amountCents, challengeId }`);
 *   `rimborsi`: le righe `refund`.
 */
function riepilogo({
  da,
  a,
  adesso = Date.now(),
  righe = [],
  movimenti = [],
  ai = [],
  cambio = 1,
  google = null,
  fisse = [],
  pagamenti = null,
  rimborsi = [],
}) {
  const oggi = giornoDi(adesso);
  const fine = a > oggi ? oggi : a;
  const giorni = da <= fine ? giorniFra(da, fine) : [];
  const perGiorno = new Map(giorni.map((g) => [g, vuoto(g)]));
  const del = (ms) => perGiorno.get(giornoDi(ms));
  let inAttesa = 0;

  // **Stripe voce per voce**, con i nomi della pagina Spese: quanti pagamenti, quanti
  // conti, quanto. E' da qui che esce il perche' di ogni euro (`spiegazioni.js`).
  const vociStripe = new Map();
  const aggiungi = (nome, cents) => {
    if (!nome || !cents) {
      return;
    }

    const voce = vociStripe.get(nome) || { nome, quante: 0, cents: 0 };

    voce.quante += 1;
    voce.cents += cents;
    vociStripe.set(nome, voce);
  };

  for (const riga of righe) {
    const giorno = del(riga.quando);

    if (!giorno || (riga.cosa !== 'Missione' && riga.cosa !== 'Mancia')) {
      continue;
    }

    const trattenuto = (riga.tuo || 0) + (riga.stripe || 0);

    if (riga.cosa === 'Mancia') {
      giorno.mance += trattenuto;
    } else {
      giorno.trattenutoMissioni += trattenuto;
    }

    giorno.stripe += riga.stripe || 0;
    giorno.stripeIncassi += riga.stripe || 0;
    aggiungi(riga.cosa === 'Mancia' ? 'Commissioni sulle mance' : 'Commissioni sui pagamenti con la carta', riga.stripe || 0);

    if (riga.stato === 'in gara / da pagare' || riga.stato === 'pagata, in revisione') {
      inAttesa += trattenuto;
    }
  }

  for (const movimento of movimenti) {
    const giorno = del(movimento.quando);

    if (!giorno) {
      continue;
    }

    giorno.stripe += movimento.fee || 0;
    giorno.stripeAltro += movimento.fee || 0;
    aggiungi(movimento.nomeCommissione || 'Altre commissioni di Stripe', movimento.fee || 0);

    if (movimento.voce === 'spesa') {
      giorno.stripe += -(movimento.amount || 0);
      giorno.stripeAltro += -(movimento.amount || 0);
      aggiungi(movimento.nomeSpesa || 'Extra di Stripe', -(movimento.amount || 0));
    } else if (movimento.voce === 'speseDiPrelievo') {
      giorno.speseDiPrelievo += movimento.amount || 0;
    }
  }

  // **Le missioni lanciate, dal registro dei movimenti**: e' l'unico posto in cui
  // restano anche dopo che la gara si cancella, e ci stanno tutte e tre le strade
  // con cui si paga un premio — carta, portafoglio, fondo.
  const contate = new Set();

  for (const pagamento of pagamenti || []) {
    const giorno = del(pagamento.at);

    if (!giorno || contate.has(pagamento.challengeId)) {
      continue;
    }

    contate.add(pagamento.challengeId);
    giorno.missioni += 1;
    giorno.premiInPalio += Math.abs(pagamento.amountCents || 0);

    if (pagamento.source === 'fondo') {
      giorno.dalFondo += 1;
    } else if (pagamento.source === 'wallet') {
      giorno.dalPortafoglio += 1;
    } else {
      giorno.dallaCarta += 1;
    }
  }

  for (const rimborso of rimborsi || []) {
    const giorno = del(rimborso.at);

    if (giorno) {
      giorno.annullate += 1;
    }
  }

  const aiPerGiorno = new Map(ai.map((riga) => [riga.giorno, (riga.dollari || 0) * cambio * 100]));

  for (const giorno of perGiorno.values()) {
    giorno.ai = aiPerGiorno.get(giorno.giorno) || 0;
    giorno.google = google
      ? google.perGiorno
        ? google.perGiorno[giorno.giorno] || 0
        : google.alGiorno || 0
      : 0;
    giorno.fisse = fisse.reduce((somma, voce) => somma + fissaDelGiorno(voce, giorno.giorno), 0);
  }

  const chiudi = (r) => {
    const trattenuto = r.trattenutoMissioni + r.mance + r.speseDiPrelievo;
    const netto = trattenuto - r.stripe;
    const servizi = r.ai + r.google + r.fisse;

    return {
      ...r,
      trattenuto: Math.round(trattenuto),
      stripe: Math.round(r.stripe),
      stripeIncassi: Math.round(r.stripeIncassi),
      stripeAltro: Math.round(r.stripeAltro),
      netto: Math.round(netto),
      ai: Math.round(r.ai),
      google: Math.round(r.google),
      fisse: Math.round(r.fisse),
      servizi: Math.round(servizi),
      risultato: Math.round(netto - servizi),
    };
  };

  const somma = (righeDaSommare, chiave) => {
    const totale = vuoto(chiave);

    for (const r of righeDaSommare) {
      for (const campo of Object.keys(totale)) {
        if (campo !== 'giorno') {
          totale[campo] += r[campo];
        }
      }
    }

    return totale;
  };

  const giornaliere = [...perGiorno.values()];
  const mesi = new Map();

  // **Ogni spesa fissa per conto suo**, per dire a chi vanno i soldi: Apple, il
  // dominio, il commercialista. Lo stesso conto di `fisse`, voce per voce.
  const fissePerVoce = new Map();

  for (const giorno of giornaliere) {
    for (const voce of fisse) {
      const quota = fissaDelGiorno(voce, giorno.giorno);

      if (quota) {
        fissePerVoce.set(voce.nome || 'Spesa fissa', (fissePerVoce.get(voce.nome || 'Spesa fissa') || 0) + quota);
      }
    }
  }

  for (const r of giornaliere) {
    const mese = r.giorno.slice(0, 7);

    mesi.set(mese, [...(mesi.get(mese) || []), r]);
  }

  return {
    da,
    a: fine,
    giorni: giornaliere.length,
    totali: {
      ...chiudi(somma(giornaliere, 'totale')),
      inAttesa: Math.round(inAttesa),
      fisseVoci: [...fissePerVoce.entries()]
        .map(([nome, cents]) => ({ nome, cents: Math.round(cents) }))
        .filter((voce) => voce.cents > 0)
        .sort((x, y) => y.cents - x.cents),
      stripeVoci: [...vociStripe.values()]
        .filter((voce) => voce.cents > 0)
        .map((voce) => ({ ...voce, cents: Math.round(voce.cents), perche: spiegaStripe(voce) }))
        .sort((x, y) => y.cents - x.cents),
    },
    perGiorno: giornaliere.map(chiudi).reverse(),
    perMese: [...mesi.entries()].map(([mese, r]) => chiudi(somma(r, mese))).reverse(),
    googleStimato: Boolean(google && !google.perGiorno),
    missioniContate: pagamenti !== null,
  };
}

/** I periodi pronti: oggi, sette giorni, questo mese, quest'anno. */
function periodoPronto(quale, adesso = Date.now()) {
  const oggi = giornoDi(adesso);

  switch (quale) {
    case 'oggi':
      return { da: oggi, a: oggi };
    case 'settimana':
      return { da: giornoDi(adesso - 6 * GIORNO), a: oggi };
    case 'mese':
      return { da: `${oggi.slice(0, 7)}-01`, a: oggi };
    case 'anno':
      return { da: `${oggi.slice(0, 4)}-01-01`, a: oggi };
    default:
      return null;
  }
}

module.exports = { giornoDi, giorniFra, giornoValido, riepilogo, periodoPronto, fissaDelGiorno };
