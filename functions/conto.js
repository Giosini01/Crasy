'use strict';

/**
 * **Il conto di CRASY: quanto entra di tuo, quanto esce, e perche'.**
 *
 * Prima il pannello aveva tre numeri "ti resta", su tre pagine, ognuno con le sue
 * sottrazioni: "Guadagno, 30 giorni" in panoramica, "Ti resta" in Soldi, "Ti resta
 * davvero" in Spese. Non tornavano fra loro, e nessuno diceva perche' fossero sotto
 * zero. Adesso il conto si fa qui, una volta, e tutte le pagine lo leggono uguale.
 *
 * ## Cosa e' tuo, cosa no
 *
 * Su Stripe passa tanta roba che **non e' di CRASY**: il premio di chi vince, i
 * rimborsi, le ricariche del fondo (soldi tuoi messi da parte per le missioni
 * automatiche), quello che mandi in banca. Si mostra a parte, nel "giro dei soldi",
 * e non entra nel risultato.
 *
 * Le **entrate tue** sono tre:
 *
 * - la tua parte sulle missioni: quello che resta di ogni pagamento tolto il premio
 *   del vincitore (il dieci per cento, i cinque centesimi di servizio, le spese di
 *   incasso pagate da chi lancia);
 * - le mance;
 * - **le spese di prelievo**: un euro trattenuto a ogni prelievo (`prendiLeSpese`).
 *   Prima finivano fra i premi girati ai vincitori, come un premio in meno, mentre il
 *   costo di Stripe per quel prelievo si contava come spesa: il conto pendeva da una
 *   parte sola.
 *
 * Le **spese** sono tutte quelle vere di Stripe (voce per voce, come le scrive lui),
 * l'AI, Firebase e le spese fisse scritte a mano.
 */

const { spiegaStripe, spiegaAI, spiegaGoogle, spiegaFissa } = require('./spiegazioni');

/** Dove va una riga del registro di Stripe. */
function voceDelMovimento(movimento) {
  const tipo = String(movimento.type || '');

  if (tipo === 'charge' || tipo === 'payment') {
    return 'incasso';
  }

  if (movimento.reporting_category === 'fee' || /(^|_)fee$/.test(tipo)) {
    return 'spesa';
  }

  // **Le spese di un prelievo**: tornano dal conto del vincitore con un
  // annullamento parziale di un suo premio. Lo scrive `prendiLeSpese`, ed e'
  // l'unico posto di CRASY che annulla un trasferimento: **ogni** trasferimento
  // che torna indietro e' questo. Non si guarda la descrizione: Stripe sul
  // registro scrive "REFUND FOR TRANSFER", non quella che gli diamo noi, e cosi'
  // le spese finivano fra i premi girati invece che fra le entrate.
  if (/^transfer/.test(tipo) && (movimento.amount || 0) > 0) {
    return 'speseDiPrelievo';
  }

  if (/refund/.test(tipo) && !/^transfer/.test(tipo)) {
    return 'rimborso';
  }

  if (/^transfer/.test(tipo)) {
    return 'aiVincitori';
  }

  if (/^payout/.test(tipo)) {
    return 'inBanca';
  }

  return 'altro';
}

/**
 * **Tutto quello che passa da Stripe e che non e' un incasso**, sommato per voce. Gli
 * incassi li conta `guadagniDelPeriodo`, uno per uno, con il premio di ognuno.
 */
function sommaIMovimenti(movimenti) {
  const conti = {
    altreSpese: 0,
    rimborsi: 0,
    aiVincitori: 0,
    speseDiPrelievo: 0,
    prelievi: 0,
    inBanca: 0,
    altro: 0,
    voci: {},
  };
  const prelievi = new Set();

  for (const movimento of movimenti) {
    const voce = voceDelMovimento(movimento);

    if (voce === 'incasso') {
      continue;
    }

    const quanto = movimento.amount || 0;

    // La commissione scritta sopra la riga, qualunque riga sia: anche una
    // contestazione ne ha una.
    conti.altreSpese += movimento.fee || 0;

    if (voce === 'spesa') {
      conti.altreSpese += -quanto;
    } else if (voce === 'speseDiPrelievo') {
      conti.speseDiPrelievo += quanto;

      const fonte = movimento.source && typeof movimento.source === 'object' ? movimento.source : {};
      const id = (fonte.metadata && fonte.metadata.movimentoId) || fonte.id || movimento.id;

      prelievi.add(id || `riga-${prelievi.size}`);
    } else if (voce === 'rimborso') {
      conti.rimborsi += -quanto;
    } else if (voce === 'aiVincitori') {
      conti.aiVincitori += -quanto;
    } else if (voce === 'inBanca') {
      conti.inBanca += -quanto;
    } else {
      conti.altro += quanto;
    }

    conti.voci[movimento.type] = (conti.voci[movimento.type] || 0) + 1;
  }

  conti.prelievi = prelievi.size;

  return conti;
}

const somma = (righe, campo) => righe.reduce((totale, riga) => totale + (riga[campo] || 0), 0);

function euro(cents) {
  const segno = cents < 0 ? '-' : '';
  const assoluto = Math.abs(Math.round(cents));

  return `${segno}€${Math.floor(assoluto / 100)},${String(assoluto % 100).padStart(2, '0')}`;
}

/**
 * **Il conto, dalle tre fonti.** `guadagni` e' `guadagniDelPeriodo` (gli incassi uno
 * per uno), `conti` e' `sommaIMovimenti` (il resto di Stripe), `spese` e'
 * `tutteLeSpese` (Stripe voce per voce, AI, Firebase, fisse). Ognuna puo' mancare: il
 * conto lo dice in `mancano`, invece di contarla zero di nascosto.
 */
function contoEconomico({ guadagni, conti, spese }) {
  const righe = (guadagni && guadagni.righe) || [];
  const missioni = righe.filter((riga) => riga.cosa === 'Missione');
  const mance = righe.filter((riga) => riga.cosa === 'Mancia');
  const ricariche = righe.filter((riga) => riga.cosa === 'Altro');
  const mancano = [];

  if (!guadagni) {
    mancano.push('incassi di Stripe');
  }

  if (!conti) {
    mancano.push('movimenti di Stripe');
  }

  // **Prima delle commissioni**: le commissioni stanno tutte fra le spese, cosi'
  // ogni centesimo dato a Stripe si vede in una riga sola.
  const parteMissioni = missioni.reduce((totale, riga) => totale + riga.tuo + riga.stripe, 0);
  const parteMance = mance.reduce((totale, riga) => totale + riga.tuo + riga.stripe, 0);

  const entrate = [
    {
      id: 'missioni',
      nome: 'La tua parte sulle missioni',
      quante: missioni.length,
      cents: parteMissioni,
      nota: 'Il 10% del premio e i 5 centesimi di servizio, più le spese di incasso pagate da chi lancia.',
    },
    {
      id: 'mance',
      nome: 'Mance',
      quante: mance.length,
      cents: parteMance,
      nota: '',
    },
    {
      id: 'speseDiPrelievo',
      nome: 'Spese di prelievo trattenute',
      quante: conti ? conti.prelievi : 0,
      cents: conti ? conti.speseDiPrelievo : 0,
      nota: 'Un euro a prelievo, preso dal conto del vincitore: serve a pagare quello che Stripe chiede per i bonifici.',
    },
  ];

  const uscite = [];

  if (spese && spese.stripe) {
    for (const voce of spese.stripe.voci || []) {
      uscite.push({
        id: `stripe:${voce.nome}`,
        gruppo: 'Stripe',
        nome: voce.nome,
        quante: voce.quante,
        cents: voce.cents,
        tipo: 'vero',
        // Il perche', con i numeri: vedi `spiegazioni.js`.
        nota: spiegaStripe(voce),
      });
    }
  } else {
    mancano.push('spese di Stripe');
  }

  if (spese && spese.parti) {
    if (spese.parti.ai) {
      uscite.push({
        id: 'ai',
        gruppo: 'AI',
        nome: 'Giudizi delle missioni',
        cents: spese.parti.ai,
        tipo: 'stima',
        nota: spiegaAI({ cents: spese.parti.ai, giudizi: spese.ai && spese.ai.giudizi }),
      });
    }

    if (spese.parti.google === null || spese.parti.google === undefined) {
      mancano.push('Firebase e database');
    } else if (spese.parti.google) {
      uscite.push({
        id: 'google',
        gruppo: 'Google',
        nome: 'Firebase e database',
        cents: spese.parti.google,
        tipo: spese.googleVero ? 'vero' : 'stima',
        nota: spiegaGoogle({ stima: !spese.googleVero }),
      });
    }

    for (const fissa of (spese.fisse && spese.fisse.righe) || []) {
      if (fissa.nelPeriodo) {
        uscite.push({
          id: `fissa:${fissa.nome}`,
          gruppo: 'Spese fisse',
          nome: fissa.nome,
          cents: fissa.nelPeriodo,
          tipo: 'scritta da te',
          nota: spiegaFissa({ cents: fissa.nelPeriodo, ogni: fissa.ogni, quanto: fissa.cents }),
        });
      }
    }
  }

  uscite.sort((a, b) => b.cents - a.cents);

  const totaleEntrate = somma(entrate, 'cents');
  const totaleUscite = somma(uscite, 'cents');
  const risultato = totaleEntrate - totaleUscite;
  const stripe = uscite.filter((voce) => voce.gruppo === 'Stripe');
  const totaleStripe = somma(stripe, 'cents');

  return {
    giorni: guadagni ? guadagni.giorni : null,
    entrate: { voci: entrate, totale: totaleEntrate },
    uscite: { voci: uscite, totale: totaleUscite, stripe: totaleStripe },
    risultato,
    // Quello che puo' ancora cambiare: missioni pagate ma non chiuse.
    inAttesa: (guadagni && guadagni.totali && guadagni.totali.guadagnoInAttesa) || 0,
    giro: {
      incassato: somma(righe, 'pagato'),
      ricaricheFondo: somma(ricariche, 'pagato'),
      aiVincitori: conti ? conti.aiVincitori : null,
      rimborsi: conti ? conti.rimborsi : null,
      inBanca: conti ? conti.inBanca : null,
    },
    perche: perche({ risultato, totaleEntrate, uscite, totaleStripe, missioni: missioni.length, parteMissioni }),
    mancano,
  };
}

/** Le frasi che spiegano un risultato sotto zero, con le cifre vere. */
function perche({ risultato, totaleEntrate, uscite, totaleStripe, missioni, parteMissioni }) {
  if (risultato >= 0) {
    return [];
  }

  const frasi = [];
  const grandi = uscite.slice(0, 3).filter((voce) => voce.cents > 0);

  if (grandi.length) {
    frasi.push(
      `Le spese che pesano di più: ${grandi
        .map((voce) => `${voce.gruppo} · ${voce.nome} ${euro(voce.cents)}`)
        .join(', ')}.`
    );
  }

  if (totaleStripe > totaleEntrate) {
    frasi.push(
      `Solo Stripe è costato ${euro(totaleStripe)}, più di tutte le tue entrate (${euro(totaleEntrate)}).`
    );
  }

  if (missioni > 0) {
    frasi.push(
      `${missioni === 1 ? 'Una missione pagata' : `${missioni} missioni pagate`}: in media ti restano ${euro(
        Math.round(parteMissioni / missioni)
      )} a missione, prima delle spese.`
    );
  } else {
    frasi.push('Nessuna missione pagata nel periodo: le spese corrono lo stesso.');
  }

  return frasi;
}

module.exports = { contoEconomico, sommaIMovimenti, voceDelMovimento };
