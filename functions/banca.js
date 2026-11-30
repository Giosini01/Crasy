'use strict';

/**
 * **Su quale banca arrivano i soldi di un prelievo, letto da Stripe.**
 *
 * L'IBAN scritto nell'app viene copiato su Stripe una volta sola, quando il
 * conto nasce (vedi `createPayoutOnboarding`). Da li' in poi il conto vero e'
 * quello che sta su Stripe: chi cambia banca lo fa dalla pagina di Stripe, e la
 * copia nell'app resta quella vecchia. Dire "i soldi vanno su ···· 1234"
 * leggendo la copia vorrebbe dire, il giorno che non coincidono, indicare un
 * conto su cui i soldi non arriveranno mai.
 *
 * Non serve una chiamata in piu': `stripe.accounts.retrieve` restituisce gia' i
 * conti esterni di un conto Express creato da CRASY.
 *
 * Torna `null` quando una banca non c'e' o non si legge: l'app scrive allora
 * "la banca che hai indicato a Stripe", che e' vero comunque.
 */
function bancaDelConto(account) {
  const conti = (
    (account && account.external_accounts && account.external_accounts.data) ||
    []
  ).filter((conto) => conto && conto.object === 'bank_account');

  // **Quella su cui Stripe manda gli euro**, se ce n'e' piu' di una: e' la
  // predefinita per la valuta. Altrimenti la prima, che e' l'unica.
  const conto =
    conti.find((c) => c.default_for_currency === true && c.currency === 'eur') ||
    conti.find((c) => c.default_for_currency === true) ||
    conti[0];

  if (!conto || !conto.last4) {
    return null;
  }

  return {
    banca: conto.bank_name || null,
    ultime4: String(conto.last4),
    intestatario: conto.account_holder_name || null,
  };
}

module.exports = { bancaDelConto };
