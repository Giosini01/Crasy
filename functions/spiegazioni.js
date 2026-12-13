'use strict';

/**
 * **Il perche' di ogni spesa, in parole e con i numeri veri.**
 *
 * Il pannello scriveva "Stripe · Extra: Connect: Active Account Billing · 1 · €2" e
 * basta: una riga vera, ma muta. Qui ogni voce diventa una frase che dice *hai pagato
 * tanto perche' e' successo questo*: quanti pagamenti, quanti vincitori, quanto a testa.
 * Un posto solo, letto da tutte le pagine (Soldi, Spese, Guadagni).
 *
 * ## Da dove vengono le regole di Stripe (listino italiano, dicembre 2026)
 *
 * - Pagamenti con la carta: circa 1,5% + 0,25 EUR con una carta europea normale, di
 *   piu' con carte premium o non europee (stripe.com/it/pricing).
 * - Connect, "account attivo": 2 EUR al mese per ogni conto collegato che riceve
 *   almeno un bonifico in quel mese; 0,25% + 0,10 EUR per ogni bonifico
 *   (stripe.com/it/connect/pricing: "Un account e' considerato attivo ogni mese in cui
 *   i bonifici vengono inviati al relativo conto bancario o alla relativa carta di
 *   debito").
 * - Radar, l'antifrode, per le piattaforme: 0,05 EUR per pagamento controllato e 1 EUR
 *   al mese per ogni conto collegato attivo, cioe' che riceve almeno un bonifico nel mese
 *   (stripe.com/it/radar/pricing; support.stripe.com, "updates to Radar pricing").
 *
 * Se Stripe cambia il listino, va cambiato qui.
 */

const { TARIFFE_PRELIEVO } = require('./tariffe');

function euro(cents) {
  const segno = cents < 0 ? '-' : '';
  const assoluto = Math.abs(Math.round(cents || 0));
  const interi = Math.floor(assoluto / 100);
  const decimi = assoluto % 100;

  return `${segno}${interi},${String(decimi).padStart(2, '0')} €`;
}

const plurale = (n, uno, tanti) => (n === 1 ? uno : tanti);

/**
 * Chi paga i conti attivi: dal 13 dicembre 2026 chi preleva (vedi `tariffe.js`). Le
 * cifre vengono da li', cosi' se cambiano la frase le segue.
 */
const DAL_13_DICEMBRE =
  `Dal 13 dicembre 2026 li paga chi preleva: al primo prelievo del mese gli si trattengono ` +
  `${euro(TARIFFE_PRELIEVO.contoAttivoCents)} (2 € di Connect e 1 € di Radar) più il costo del bonifico, e ` +
  'tornano qui fra le entrate come spese di prelievo. Chi preleva con l’app di prima paga ancora solo 1 €.';

/** Quanti conti di vincitori sono dietro una cifra, a tanto al conto. */
function conti(cents, aTesta, quante) {
  const stimati = Math.round((cents || 0) / aTesta);

  return stimati > 0 ? stimati : quante || 1;
}

/** **Una voce di Stripe**: `{ nome, quante, cents }` come le scrive `vociStripe`. */
function spiegaStripe({ nome = '', quante = 0, cents = 0 }) {
  const n = Number(quante) || 0;
  const media = n ? Math.round(cents / n) : 0;

  if (/pagamenti con la carta/i.test(nome)) {
    return (
      `Su ${n} ${plurale(n, 'pagamento', 'pagamenti')} con la carta Stripe ha tenuto ${euro(cents)}, ` +
      `in media ${euro(media)} l'uno: circa 0,25 € fissi più l'1,5% con una carta europea normale, ` +
      'di più con carte premium o non europee. Sulle missioni le paga chi lancia, con le spese di ' +
      'incasso aggiunte al premio (una missione da 2 € costa 2,29 €); sulle ricariche del fondo le hai pagate tu.'
    );
  }

  if (/mance/i.test(nome)) {
    return `Le stesse commissioni della carta, su ${n} ${plurale(n, 'mancia', 'mance')}: in media ${euro(media)} l'una.`;
  }

  if (/pagate col saldo/i.test(nome)) {
    return `Commissioni su ${n} ${plurale(n, 'missione pagata', 'missioni pagate')} con i soldi del portafoglio: in media ${euro(media)} l'una.`;
  }

  if (/connect.*active account/i.test(nome)) {
    const k = conti(cents, 200, n);

    return (
      `Hai pagato ${euro(cents)} perché ${k} ${plurale(k, 'vincitore ha', 'vincitori hanno')} ricevuto ` +
      'almeno un bonifico sul proprio conto in banca nel mese: Stripe chiede 2 € al mese per ogni conto ' +
      'che riceve soldi. Aprire il conto è gratis, e se lo stesso vincitore preleva più volte nello stesso ' +
      `mese si paga una volta sola. ${DAL_13_DICEMBRE}`
    );
  }

  if (/radar.*active account/i.test(nome)) {
    const k = conti(cents, 100, n);

    return (
      `Hai pagato ${euro(cents)} perché ${k} ${plurale(k, 'vincitore ha', 'vincitori hanno')} ricevuto ` +
      'almeno un bonifico nel mese. È Radar, l’antifrode di Stripe che controlla i conti dei vincitori: ' +
      `1 € al mese per ogni conto che riceve soldi, insieme ai 2 € di Connect per gli stessi conti. ${DAL_13_DICEMBRE}`
    );
  }

  if (/radar/i.test(nome)) {
    return `Radar, l’antifrode di Stripe: circa 0,05 € per ogni pagamento che controlla. ${n} ${plurale(n, 'riga', 'righe')} nel periodo.`;
  }

  if (/payout|bonifici/i.test(nome)) {
    return (
      `Commissioni sui bonifici: 0,25% + 0,10 € per ogni bonifico a un conto in banca. ${n} ${plurale(n, 'riga', 'righe')} nel periodo. ` +
      'Dal 13 dicembre 2026 le paga chi preleva: gli si trattengono dal prelievo.'
    );
  }

  if (/premi girati/i.test(nome)) {
    return `Commissioni sui premi passati dal saldo di CRASY ai conti dei vincitori (${n}).`;
  }

  if (/rimborsi/i.test(nome)) {
    return 'Quando una missione viene rimborsata, Stripe non restituisce la commissione che aveva già preso.';
  }

  if (/contestazion/i.test(nome)) {
    return `Qualcuno ha contestato un pagamento con la sua banca: Stripe addebita una commissione per ogni contestazione (${n}).`;
  }

  if (/tasse/i.test(nome)) {
    return 'Tasse che Stripe applica sulle proprie commissioni.';
  }

  return `Una voce di Stripe (${n} ${plurale(n, 'riga', 'righe')}). Il dettaglio è nella fattura mensile, su Stripe: Impostazioni → Documenti.`;
}

function spiegaAI({ cents = 0, giudizi = 0 }) {
  return giudizi
    ? `OpenAI: l’AI legge ogni missione nuova prima che esca e le dà un voto. ${giudizi} ${plurale(giudizi, 'giudizio', 'giudizi')} nel periodo, in media ${euro(cents / giudizi)} l’uno. È una stima dai gettoni che dichiara OpenAI.`
    : 'OpenAI: l’AI legge ogni missione nuova prima che esca e le dà un voto. È una stima dai gettoni che dichiara OpenAI.';
}

function spiegaGoogle({ stima }) {
  return (
    'Google, per Firebase: le letture e le scritture del database, le foto salvate e scaricate, le funzioni del server. ' +
    (stima ? 'È una stima dai consumi: la fattura vera è su Google Cloud.' : 'Dalla fattura di Google.')
  );
}

function spiegaFissa({ cents = 0, ogni = '', quanto = 0 }) {
  const ritmo = ogni === 'mese' ? 'al mese' : ogni === 'anno' ? 'all’anno' : 'una volta';

  return `Spesa fissa scritta da te: ${euro(quanto || cents)} ${ritmo}. Qui c’è la parte che tocca al periodo.`;
}

module.exports = { spiegaStripe, spiegaAI, spiegaGoogle, spiegaFissa, euro };
