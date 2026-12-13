'use strict';

/**
 * **Quanto costa un prelievo, e chi lo paga: chi preleva, tutto.**
 *
 * Deciso il 13 dicembre 2026 da chi tiene CRASY: i costi che Stripe chiede per un
 * prelievo li paga il vincitore che preleva, cosi' CRASY non ci rimette mai. Sono:
 *
 * - **3 € al mese per ogni conto che riceve almeno un bonifico in quel mese**: 2 € di
 *   "conto attivo" di Stripe Connect e 1 € di Radar sul conto. Si pagano una volta al
 *   mese, al primo prelievo; gli altri prelievi dello stesso mese non li pagano;
 * - **il bonifico**: 0,10 € fissi piu' lo 0,25% di quanto si preleva, a ogni prelievo.
 *
 * Su un prelievo da 10 € il primo del mese costa 3,13 €, gli altri 0,13 €.
 *
 * Le cifre stanno qui e basta: il server le applica, e le manda all'app insieme al
 * saldo (`statoConto`), che le mostra prima di confermare. Cambiarle qui non chiede una
 * versione nuova dell'app — solo i Termini, se cambia la regola.
 */
const TARIFFE_PRELIEVO = Object.freeze({
  contoAttivoCents: 300,
  bonificoCents: 10,
  bonificoPerDiecimila: 25,
});

/** Le spese di un prelievo di `importoCents`. */
function spesePrelievo(importoCents, { primoDelMese }, tariffe = TARIFFE_PRELIEVO) {
  const importo = Math.max(0, Math.round(importoCents || 0));

  return (
    (primoDelMese ? tariffe.contoAttivoCents : 0) +
    tariffe.bonificoCents +
    Math.ceil((importo * tariffe.bonificoPerDiecimila) / 10000)
  );
}

/**
 * Il mese di Stripe, `2026-12`. **In UTC**, come conta Stripe i conti attivi: alle
 * 00:30 del primo del mese in Italia e' ancora il mese prima per Stripe.
 */
function meseDi(quando = new Date()) {
  return quando.toISOString().slice(0, 7);
}

module.exports = { TARIFFE_PRELIEVO, spesePrelievo, meseDi };
